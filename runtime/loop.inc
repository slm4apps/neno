/* ---- 0.2 loop: the event loop with tasks, `wait`, `ask the system for call N`,
 * `start P in the background` and `take over the connection as C`. Included by runtime.c after m6.inc.
 *
 * A task is one run of Neno code on its own stack (ucontext): a start block, a request, or a background phrase. Tasks never run at the same
 * time: one task runs until it ends or steps aside (a wait), then the loop below serves the others (poll on the listening socket and on the
 * connections that tasks wait for). One process, one thread, no locks. A task that never waits runs to its end exactly as before.
 * Time: every wait and every limit in seconds here is measured on one clock, real seconds times NENO_TIME_SCALE (default 1; a test aid so
 * that a program that waits 86400 seconds can be run in a moment). */

#include <stdint.h>
#include <sys/stat.h>
#ifndef __APPLE__
#include <sys/random.h>
#endif

/* ---- settings */
#if defined(__APPLE__)
#define NENO_STACK_KB_DEFAULT 1024L        /* the macOS C library clears a whole new stack, so a host pre-check uses a small one */
#else
#define NENO_STACK_KB_DEFAULT 8192L
#endif
static long set_max_tasks = 1024, set_idle_secs = 300, set_max_taken = 1024, set_task_stack_kb = NENO_STACK_KB_DEFAULT, set_max_wait = 86400, set_time_scale = 1;
static void load_settings_loop(void) {
    set_max_tasks = cfg_num("NENO_MAX_TASKS", set_max_tasks, 1L << 20);
    set_idle_secs = cfg_num("NENO_IDLE_SECS", set_idle_secs, 86400 * 30);
    set_max_taken = cfg_num("NENO_MAX_TAKEN", set_max_taken, 1L << 16);
    set_task_stack_kb = cfg_num("NENO_TASK_STACK_KB", set_task_stack_kb, 1L << 20);
    set_max_wait = cfg_num("NENO_MAX_WAIT_SECS", set_max_wait, 86400L * 366);
    set_time_scale = cfg_num("NENO_TIME_SCALE", set_time_scale, 1000000);
}
static double vnow(void) { return mono_now() * (double)set_time_scale; }

/* ---- connections and files the program owns (opened by a system call or taken over): only these can be read, written, closed or waited for */
#define OWN_MAX 65536
static unsigned char own_fd[OWN_MAX / 8];
static int owned(long long fd) { return (fd >= 0 && fd < 3) || (fd >= 3 && fd < OWN_MAX && (own_fd[fd >> 3] >> (fd & 7)) & 1); }
static void own_set(int fd, int on) { if (fd >= 3 && fd < OWN_MAX) { if (on) own_fd[fd >> 3] |= (unsigned char)(1 << (fd & 7)); else own_fd[fd >> 3] &= (unsigned char)~(1 << (fd & 7)); } }
static struct taken_fd { int fd; double last; int shut; } *taken; static int ntaken;      /* taken over connections, for the idle limit (G22) */
static void taken_touch(long long fd) { for (int i = 0; i < ntaken; i++) if (taken[i].fd == fd) { taken[i].last = vnow(); return; } }
static void taken_drop(long long fd) { for (int i = 0; i < ntaken; i++) if (taken[i].fd == fd) { taken[i] = taken[--ntaken]; return; } }

/* ---- tasks */
enum { T_READY, T_WAIT, T_DONE };
enum { K_START, K_BG, K_CONN };
typedef struct task {
    struct task *next;
    ucontext_t uc; char *stack; size_t stacksz;
    int state, kind, wfd, wevents; double wake;       /* wait: the connection (-1 none), POLLIN or POLLOUT, the time to give up */
    ctx *c; const unit *u; int fd; char addr[64], name[48];
    unsigned long seq;                                /* creation order: the tie break when two tasks are ready at the same time */
} task;
static task *tasks_head, *cur_task, *entry_task; static int ntasks; static unsigned long task_seq;
static ucontext_t sched_uc;
static char *stack_cache[64]; static int nstack_cache;
static int serve_one(int fd, const char *addr);

static void task_entry(void) {
    task *t = entry_task;
    switch (t->kind) {
    case K_START: run_unit(t->c, t->u); break;
    case K_BG:
        (void)do_call(t->c);
        if (t->c->failed) { fflush(stdout); fprintf(stderr, "neno: the background task of the phrase \"%s\" stopped with an error (see above)\n", t->name); fflush(stderr); }
        break;
    case K_CONN: if (!serve_one(t->fd, t->addr)) close(t->fd); break;
    }
    t->state = T_DONE;                  /* returning resumes sched_uc (uc_link) */
}
static task *task_new(int kind) {
    if (ntasks >= set_max_tasks) return NULL;
    task *t = calloc(1, sizeof *t);
    if (!t) return NULL;
    t->stacksz = (size_t)set_task_stack_kb * 1024;
    if (nstack_cache) t->stack = stack_cache[--nstack_cache];
    else {
        void *m = mmap(NULL, t->stacksz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0);
        if (m == MAP_FAILED) { free(t); return NULL; }
        t->stack = m;
    }
    getcontext(&t->uc);
    t->uc.uc_stack.ss_sp = t->stack; t->uc.uc_stack.ss_size = t->stacksz; t->uc.uc_link = &sched_uc;
    mprotect(t->stack, 4096, PROT_READ | PROT_WRITE);      /* macOS makecontext clears the whole stack, so the guard page goes on after it */
    makecontext(&t->uc, task_entry, 0);
    mprotect(t->stack, 4096, PROT_NONE);                  /* a guard page: a runaway recursion stops here instead of in another task's memory */
    t->kind = kind; t->state = T_READY; t->wfd = -1; t->wake = vnow(); t->seq = ++task_seq;
    t->next = tasks_head; tasks_head = t; ntasks++;
    return t;
}
static void task_free(task *t) {
    if (nstack_cache < 64) stack_cache[nstack_cache++] = t->stack; else munmap(t->stack, t->stacksz);
    if (t->kind == K_BG && t->c) ctx_free(t->c);
    free(t); ntasks--;
}
/* the running task steps aside until fd is ready for `events` (fd -1: only the time), or `secs` have passed; then the loop runs it again */
static void task_wait(ctx *c, int fd, int events, double secs) {
    task *t = cur_task;
    if (!t) { fail_msg(c, "wait: this step does not run inside a task"); return; }
    t->wfd = fd; t->wevents = events; t->wake = vnow() + secs; t->state = T_WAIT;
    c->waits++;                          /* a loop's pass count starts again after a wait (BOOTSTRAP G22) */
    swapcontext(&t->uc, &sched_uc);
}

static void accept_ready(int lfd) {
    for (int i = 0; i < 64 && ntasks < set_max_tasks; i++) {
        struct sockaddr_in pa; socklen_t pl = sizeof pa;
        int k = accept(lfd, (void *)&pa, &pl);
        if (k < 0) break;
        task *t = task_new(K_CONN);
        if (!t) { close(k); break; }
        fcntl(k, F_SETFL, fcntl(k, F_GETFL, 0) & ~O_NONBLOCK);       /* an accepted socket may inherit the listener's flag on some systems; the request code reads blocking */
        t->addr[0] = 0;
        if (pl >= sizeof pa && pa.sin_family == AF_INET) inet_ntop(AF_INET, &pa.sin_addr, t->addr, sizeof t->addr);
        struct timeval tv = { .tv_sec = (time_t)set_timeout_secs, .tv_usec = 0 };      /* one idle or slow client must not freeze the server */
        setsockopt(k, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
        setsockopt(k, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
        t->fd = k; t->wfd = k; t->wevents = POLLIN; t->wake = vnow() + (double)set_timeout_secs * (double)set_time_scale; t->state = T_WAIT;
    }
}

/* Run the tasks. lfd >= 0: also accept connections. until: return when that task has ended; NULL: return when no task is left (with a listening
 * socket never). Called only from the main stack. */
static int ready_cmp(const void *x, const void *y) {
    const task *a = *(task *const *)x, *b = *(task *const *)y;
    return a->wake < b->wake ? -1 : a->wake > b->wake ? 1 : a->seq < b->seq ? -1 : a->seq > b->seq;
}
static void sched_run(int lfd, task *until) {
    struct pollfd *pf = NULL; int pcap = 0; double last_sweep = 0;
    for (;;) {
        {   /* the ready tasks run in the order of their times (a late wake up does not let a later wait go first), then in the order they were made */
            int nr = 0; for (task *t = tasks_head; t; t = t->next) nr += t->state == T_READY;
            task **rt = nr ? malloc(sizeof *rt * (size_t)nr) : NULL; if (nr && !rt) { fprintf(stderr, "neno: out of memory\n"); _exit(75); }
            int k = 0; for (task *t = tasks_head; t; t = t->next) if (t->state == T_READY) rt[k++] = t;
            qsort(rt, (size_t)nr, sizeof *rt, ready_cmp);
            for (int i = 0; i < nr; i++) { task *t = rt[i]; cur_task = t; entry_task = t; swapcontext(&sched_uc, &t->uc); cur_task = NULL; }
            free(rt);
        }
        int until_done = until && until->state == T_DONE, anyready = 0;
        for (task **pp = &tasks_head; *pp;) {                  /* reap the ended tasks */
            task *t = *pp;
            if (t->state == T_DONE) { *pp = t->next; task_free(t); } else { anyready |= t->state == T_READY; pp = &t->next; }
        }
        if (until_done || (!until && lfd < 0 && !ntasks)) { free(pf); return; }
        int need = ntasks + 1;
        if (need > pcap) { struct pollfd *g = realloc(pf, sizeof *g * (size_t)need); if (!g) { fprintf(stderr, "neno: out of memory\n"); _exit(75); } pf = g; pcap = need; }
        int n = 0; double soon = -1;
        task **who = malloc(sizeof *who * (size_t)need); if (!who) { fprintf(stderr, "neno: out of memory\n"); _exit(75); }
        int listening = lfd >= 0 && ntasks < set_max_tasks;
        if (listening) { pf[n].fd = lfd; pf[n].events = POLLIN; pf[n].revents = 0; who[n++] = NULL; }
        for (task *t = tasks_head; t; t = t->next) if (t->state == T_WAIT) {
            if (soon < 0 || t->wake < soon) soon = t->wake;
            if (t->wfd >= 0) { pf[n].fd = t->wfd; pf[n].events = (short)t->wevents; pf[n].revents = 0; who[n++] = t; }
        }
        int ms = -1;
        if (anyready) ms = 0;
        else if (soon >= 0) { double d = (soon - vnow()) / (double)set_time_scale * 1000.0; ms = d <= 0 ? 0 : d > 3.6e6 ? 3600000 : (int)d + 1; }
        if (ntaken && (ms < 0 || ms > 500)) ms = 500;                  /* wake now and then to look at the idle limit of taken over connections */
        int r = poll(pf, (nfds_t)n, ms);
        if (r > 0) for (int i = 0; i < n; i++) {
            if (!pf[i].revents) continue;
            if (!who[i]) accept_ready(lfd); else { who[i]->state = T_READY; who[i]->wake = vnow(); }
        }
        double now = vnow();
        for (task *t = tasks_head; t; t = t->next) if (t->state == T_WAIT && now >= t->wake) t->state = T_READY;
        free(who);
        if (ntaken && mono_now() - last_sweep >= 0.25) {              /* idle limit (G22): a quiet taken over connection is shut down; the program's own close frees the number */
            last_sweep = mono_now();
            for (int i = 0; i < ntaken; i++) if (!taken[i].shut && now - taken[i].last > (double)set_idle_secs * (double)set_time_scale) { shutdown(taken[i].fd, SHUT_RDWR); taken[i].shut = 1; }
        }
    }
}

/* ---- wait */
static int wait_secs(ctx *c, const char *v, double *out) {
    long long n;
    if (!whole_signed(v, &n) || n < 0 || n > set_max_wait) { fail_msg(c, "wait: the seconds must be a whole number from 0 to NENO_MAX_WAIT_SECS"); return 0; }
    *out = (double)n; return 1;
}
static void op_wait_seconds(ctx *c) { const char *v = pop(c); double s; if (c->replied) return; if (wait_secs(c, v, &s)) task_wait(c, -1, 0, s); }
static void wait_conn(ctx *c, int events) {
    const char *s = pop(c), *f = pop(c); double secs; long long fd;
    if (c->replied) return;
    if (!wait_secs(c, s, &secs)) return;
    if (!whole_signed(f, &fd) || !owned(fd)) { fail_msg(c, "wait until: that number is not a connection or file this program opened or took over"); return; }
    taken_touch(fd);
    task_wait(c, (int)fd, events, secs);
    taken_touch(fd);
}
static void op_wait_read(ctx *c) { wait_conn(c, POLLIN); }
static void op_wait_write(ctx *c) { wait_conn(c, POLLOUT); }

/* ---- ask the system for call N (G10): a fixed list of calls, named by their Linux aarch64 numbers, run through the C library so the same
 * program means the same on every host. Values: a whole number is passed as it is, a buffer or text as its address; a buffer is never
 * touched past its length (a call that would is answered with -14). The answer is the call's result, or minus its Linux error number. */
static long long lerr(int e) {
    switch (e) {
    case EPERM: return -1; case ENOENT: return -2; case EINTR: return -4; case EIO: return -5; case EBADF: return -9; case EAGAIN: return -11;
    case ENOMEM: return -12; case EACCES: return -13; case EFAULT: return -14; case EEXIST: return -17; case ENOTDIR: return -20; case EISDIR: return -21;
    case EINVAL: return -22; case EMFILE: return -24; case ENOTSOCK: return -88; case EPIPE: return -32; case EAFNOSUPPORT: return -97;
    case EADDRINUSE: return -98; case ENETUNREACH: return -101; case ECONNRESET: return -104; case ENOTCONN: return -107; case ETIMEDOUT: return -110;
    case ECONNREFUSED: return -111; case EINPROGRESS: return -115; case EALREADY: return -114; case EISCONN: return -106; case EPROTONOSUPPORT: return -93;
    case EBUSY: return -16; case EXDEV: return -18; case ENOTTY: return -25; case EFBIG: return -27; case ENOSPC: return -28; case ESPIPE: return -29;
    case EROFS: return -30; case ENAMETOOLONG: return -36; case ENOTEMPTY: return -39; case ECONNABORTED: return -103;
    default: return -(long long)e;
    }
}
#define SYS_FAULT (-14)
#define SYS_INVAL (-22)
#define SYS_BADF (-9)
/* a pointer argument that must be a buffer (or, for `readable`, a text) with at least n bytes behind it; 0 = not allowed */
static const char *sys_mem(ctx *c, const char *v, long long n, int text_ok) {
    size_t len;
    if (!v || n < 0) return NULL;
    if (buf_find(c, v, &len)) return (unsigned long long)n <= len ? v : NULL;
    if (text_ok && (unsigned long long)n <= strlen(v)) return v;
    return NULL;
}
static void put_le(unsigned char *p, unsigned long long v, int n) { for (int k = 0; k < n; k++) p[k] = (unsigned char)(v >> (8 * k)); }
static unsigned long long get_le(const unsigned char *p, int n) { unsigned long long v = 0; for (int k = 0; k < n; k++) v |= (unsigned long long)p[k] << (8 * k); return v; }
/* a path for a call: a text, or a buffer that holds a zero byte (so it ends inside it) */
static int sys_path(ctx *c, const char *p) { size_t len; if (!p) return 0; if (buf_find(c, p, &len) && !memchr(p, 0, len)) return 0; return 1; }
static int whole_arg(const char *v, long long *out) { return whole_signed(v, out); }
static long long sys_dispatch(ctx *c, long no, const char **a, int na, int *known) {
    long long x[6] = { 0 }; (void)na;
    for (int i = 0; i < 6 && i < na; i++) if (!whole_arg(a[i], &x[i])) x[i] = LLONG_MIN;      /* not a number: an address argument, read from a[i] */
    *known = 1;
    switch (no) {
    case 172: return (long long)getpid();
    case 57: {                                                             /* close(fd) */
        if (x[0] < 3 || !owned(x[0])) return SYS_BADF;
        int rc = close((int)x[0]); own_set((int)x[0], 0); taken_drop(x[0]);
        return rc ? lerr(errno) : 0;
    }
    case 59: {                                                             /* pipe2(int fds[2], flags): two little endian 32 bit numbers into a buffer of at least 8 bytes */
        const char *b = sys_mem(c, a[0], 8, 0); int fds[2];
        if (!b || (x[1] != 0 && x[1] != 2048)) return !b ? SYS_FAULT : SYS_INVAL;
        if (pipe(fds)) return lerr(errno);
        if (fds[0] >= OWN_MAX || fds[1] >= OWN_MAX) { close(fds[0]); close(fds[1]); return -24; }
        if (x[1] == 2048) { fcntl(fds[0], F_SETFL, O_NONBLOCK); fcntl(fds[1], F_SETFL, O_NONBLOCK); }
        own_set(fds[0], 1); own_set(fds[1], 1);
        for (int i = 0; i < 2; i++) for (int k = 0; k < 4; k++) ((unsigned char *)b)[i * 4 + k] = (unsigned char)((unsigned)fds[i] >> (8 * k));
        return 0;
    }
    case 63: {                                                             /* read(fd, buf, n) */
        const char *b = sys_mem(c, a[1], x[2], 0);
        if (!owned(x[0])) return SYS_BADF;
        if (!b) return SYS_FAULT;
        ssize_t r = read((int)x[0], (char *)b, (size_t)x[2]); taken_touch(x[0]);
        return r < 0 ? lerr(errno) : r;
    }
    case 64: {                                                             /* write(fd, buf, n) */
        const char *b = sys_mem(c, a[1], x[2], 1);
        if (!owned(x[0])) return SYS_BADF;
        if (!b) return SYS_FAULT;
        if (x[0] == 1) fflush(stdout);
        if (x[0] == 2) fflush(stderr);
        ssize_t r = write((int)x[0], b, (size_t)x[2]); taken_touch(x[0]);
        return r < 0 ? lerr(errno) : r;
    }
    case 56: {                                                             /* openat(-100, path, flags, mode): the current folder only */
        if (x[0] != -100) return SYS_BADF;
        size_t len; const char *p = a[1]; if (!p) return SYS_FAULT;
        if (buf_find(c, p, &len) && !memchr(p, 0, len)) return SYS_FAULT;
        long long fl = x[2], md = x[3]; int nf = 0;
        if ((fl & ~(3LL | 64 | 128 | 512 | 1024 | 2048)) || (fl & 3) == 3) return SYS_INVAL;
        nf = (int)(fl & 3);
        if (fl & 64) nf |= O_CREAT;
        if (fl & 128) nf |= O_EXCL;
        if (fl & 512) nf |= O_TRUNC;
        if (fl & 1024) nf |= O_APPEND;
        if (fl & 2048) nf |= O_NONBLOCK;
        if (md < 0 || md > 07777) return SYS_INVAL;
        int fd = open(p, nf, (mode_t)md);
        if (fd < 0) return lerr(errno);
        if (fd >= OWN_MAX) { close(fd); return -24; }
        own_set(fd, 1);
        return fd;
    }
    case 113: {                                                            /* clock_gettime(0 or 1, timespec of two 64 bit numbers into a buffer of at least 16 bytes) */
        const char *b = sys_mem(c, a[1], 16, 0); struct timespec ts;
        if (!b) return SYS_FAULT;
        if (x[0] != 0 && x[0] != 1) return SYS_INVAL;
        clock_gettime(x[0] ? CLOCK_MONOTONIC : CLOCK_REALTIME, &ts);
        unsigned long long sec = (unsigned long long)ts.tv_sec, ns = (unsigned long long)ts.tv_nsec;
        for (int k = 0; k < 8; k++) { ((unsigned char *)b)[k] = (unsigned char)(sec >> (8 * k)); ((unsigned char *)b)[8 + k] = (unsigned char)(ns >> (8 * k)); }
        return 0;
    }
    case 198: {                                                            /* socket(2, 1 or 2, 0) with the flag 2048 for non blocking and 524288 for close on exec */
        long long ty = x[1] & ~(2048LL | 524288LL);
        if (x[0] != 2) return -97;
        if ((ty != 1 && ty != 2) || x[2] != 0 || (x[1] & ~(3LL | 2048 | 524288))) return SYS_INVAL;
        int fd = socket(AF_INET, ty == 1 ? SOCK_STREAM : SOCK_DGRAM, 0);
        if (fd < 0) return lerr(errno);
        if (fd >= OWN_MAX) { close(fd); return -24; }
        if (x[1] & 2048) fcntl(fd, F_SETFL, O_NONBLOCK);
        fcntl(fd, F_SETFD, FD_CLOEXEC);
        own_set(fd, 1);
        return fd;
    }
    case 203: {                                                            /* connect(fd, sockaddr_in as the Linux bytes: family 2, port, address; length 16) */
        const unsigned char *s = (const unsigned char *)sys_mem(c, a[1], 16, 0);
        if (!owned(x[0]) || x[0] < 3) return SYS_BADF;
        if (!s) return SYS_FAULT;
        if (x[2] != 16 || s[0] != 2 || s[1] != 0) return SYS_INVAL;
        struct sockaddr_in sa; memset(&sa, 0, sizeof sa);
        sa.sin_family = AF_INET; memcpy(&sa.sin_port, s + 2, 2); memcpy(&sa.sin_addr, s + 4, 4);
        int rc = connect((int)x[0], (void *)&sa, sizeof sa);
        return rc ? lerr(errno) : 0;
    }
    case 206:                                                              /* sendto(fd, buf, n, 0, 0, 0): a connected socket, no flags, no address */
    case 207: {                                                            /* recvfrom(fd, buf, n, 0, 0, 0) */
        const char *b = sys_mem(c, a[1], x[2], no == 206);
        if (!owned(x[0]) || x[0] < 3) return SYS_BADF;
        if (!b) return SYS_FAULT;
        if (x[3] != 0 || x[4] != 0 || x[5] != 0) return SYS_INVAL;
        ssize_t r = no == 206 ? send((int)x[0], b, (size_t)x[2], 0) : recv((int)x[0], (char *)b, (size_t)x[2], 0);
        taken_touch(x[0]);
        return r < 0 ? lerr(errno) : r;
    }
    case 208: {                                                            /* setsockopt(fd, level, name, value, 4): SOL_SOCKET (1) with SO_REUSEADDR 2, SO_SNDBUF 7, SO_RCVBUF 8, SO_KEEPALIVE 9; IPPROTO_TCP (6) TCP_NODELAY 1 */
        const char *v = sys_mem(c, a[3], 4, 0); int lvl, nm;
        if (!owned(x[0]) || x[0] < 3) return SYS_BADF;
        if (!v || x[4] != 4) return !v ? SYS_FAULT : SYS_INVAL;
        if (x[1] == 1 && (x[2] == 2 || x[2] == 7 || x[2] == 8 || x[2] == 9)) { lvl = SOL_SOCKET; nm = x[2] == 2 ? SO_REUSEADDR : x[2] == 7 ? SO_SNDBUF : x[2] == 8 ? SO_RCVBUF : SO_KEEPALIVE; }
        else if (x[1] == 6 && x[2] == 1) { lvl = IPPROTO_TCP; nm = TCP_NODELAY; }
        else return SYS_INVAL;
        int val; memcpy(&val, v, 4);
        return setsockopt((int)x[0], lvl, nm, &val, sizeof val) ? lerr(errno) : 0;
    }
    case 62: {                                                             /* lseek(fd, offset, whence 0, 1 or 2) */
        if (!owned(x[0])) return SYS_BADF;
        if (x[1] == LLONG_MIN || x[2] < 0 || x[2] > 2) return SYS_INVAL;
        off_t r = lseek((int)x[0], (off_t)x[1], x[2] == 0 ? SEEK_SET : x[2] == 1 ? SEEK_CUR : SEEK_END);
        return r < 0 ? lerr(errno) : (long long)r;
    }
    case 80: {                                                             /* fstat(fd, buffer of at least 128 bytes): the Linux aarch64 struct stat, little endian */
        unsigned char *b = (unsigned char *)sys_mem(c, a[1], 128, 0); struct stat st;
        if (!owned(x[0])) return SYS_BADF;
        if (!b) return SYS_FAULT;
        if (fstat((int)x[0], &st)) return lerr(errno);
        memset(b, 0, 128);
        put_le(b + 0, (unsigned long long)st.st_dev, 8); put_le(b + 8, (unsigned long long)st.st_ino, 8); put_le(b + 16, (unsigned long long)st.st_mode, 4);
        put_le(b + 20, (unsigned long long)st.st_nlink, 4); put_le(b + 24, (unsigned long long)st.st_uid, 4); put_le(b + 28, (unsigned long long)st.st_gid, 4);
        put_le(b + 32, (unsigned long long)st.st_rdev, 8); put_le(b + 48, (unsigned long long)st.st_size, 8); put_le(b + 56, (unsigned long long)st.st_blksize, 4);
        put_le(b + 64, (unsigned long long)st.st_blocks, 8);
        put_le(b + 72, (unsigned long long)st.st_atime, 8); put_le(b + 88, (unsigned long long)st.st_mtime, 8); put_le(b + 104, (unsigned long long)st.st_ctime, 8);
        return 0;
    }
    case 67:                                                               /* pread64(fd, buf, n, offset) */
    case 68: {                                                             /* pwrite64(fd, buf, n, offset) */
        const char *b = sys_mem(c, a[1], x[2], no == 68);
        if (!owned(x[0])) return SYS_BADF;
        if (!b) return SYS_FAULT;
        if (x[3] < 0) return SYS_INVAL;
        if (no == 68 && x[0] == 1) fflush(stdout);
        if (no == 68 && x[0] == 2) fflush(stderr);
        ssize_t r = no == 68 ? pwrite((int)x[0], b, (size_t)x[2], (off_t)x[3]) : pread((int)x[0], (char *)b, (size_t)x[2], (off_t)x[3]);
        return r < 0 ? lerr(errno) : r;
    }
    case 82:                                                               /* fsync(fd) */
        if (!owned(x[0])) return SYS_BADF;
        if (x[0] == 1) fflush(stdout);
        if (x[0] == 2) fflush(stderr);
        return fsync((int)x[0]) ? lerr(errno) : 0;
    case 38: {                                                             /* renameat(-100, old, -100, new): the current folder only */
        if (x[0] != -100 || x[2] != -100) return SYS_BADF;
        if (!sys_path(c, a[1]) || !sys_path(c, a[3])) return SYS_FAULT;
        return renameat(AT_FDCWD, a[1], AT_FDCWD, a[3]) ? lerr(errno) : 0;
    }
    case 35: {                                                             /* unlinkat(-100, path, flags 0 or 512 for a folder): the current folder only */
        struct stat st;
        if (x[0] != -100) return SYS_BADF;
        if (!sys_path(c, a[1])) return SYS_FAULT;
        if (x[2] != 0 && x[2] != 512) return SYS_INVAL;
        if (x[2] == 0 && lstat(a[1], &st) == 0 && S_ISDIR(st.st_mode)) return -21;          /* Linux: a folder is not removed without the flag (EISDIR) */
        return unlinkat(AT_FDCWD, a[1], x[2] ? AT_REMOVEDIR : 0) ? lerr(errno) : 0;
    }
    case 278: {                                                            /* getrandom(buf, n, flags): fills the whole buffer */
        unsigned char *b = (unsigned char *)sys_mem(c, a[0], x[1], 0);
        if (!b) return SYS_FAULT;
        if (x[2] < 0 || x[2] > 7) return SYS_INVAL;
#ifdef __APPLE__
        arc4random_buf(b, (size_t)x[1]);
#else
        for (long long got = 0; got < x[1]; ) { ssize_t r = getrandom(b + got, (size_t)(x[1] - got), 0); if (r < 0) { if (errno == EINTR) continue; return lerr(errno); } got += r; }
#endif
        return x[1];
    }
    case 73: {                                                             /* ppoll(pollfds, count, timeout or 0, 0, 0 or 8): 8 bytes per entry (number of 4 bytes, events 2, answer 2), little endian */
        struct pollfd pf[64]; unsigned char *b = NULL; long long ms = -1;
        if (x[1] < 0 || x[1] > 64) return SYS_INVAL;
        if (x[1] > 0 && !(b = (unsigned char *)sys_mem(c, a[0], x[1] * 8, 0))) return SYS_FAULT;
        if (x[3] != 0 || (x[4] != 0 && x[4] != 8)) return SYS_INVAL;
        if (x[2] != 0) {
            const unsigned char *t = (const unsigned char *)sys_mem(c, a[2], 16, 0);
            if (!t) return SYS_FAULT;
            long long sec = (long long)get_le(t, 8), ns = (long long)get_le(t + 8, 8);
            if (sec < 0 || ns < 0 || ns >= 1000000000LL) return SYS_INVAL;
            ms = sec > 2000000 ? 2000000000LL : sec * 1000 + (ns + 999999) / 1000000;
        }
        for (int i = 0; i < x[1]; i++) {
            long long fd = (int)get_le(b + i * 8, 4);
            if (fd >= 0 && !owned(fd)) return SYS_BADF;
            pf[i].fd = (int)fd; pf[i].events = (short)(get_le(b + i * 8 + 4, 2) & (POLLIN | POLLPRI | POLLOUT)); pf[i].revents = 0;
        }
        int r = poll(pf, (nfds_t)x[1], (int)ms);
        if (r < 0) return lerr(errno);
        for (int i = 0; i < x[1]; i++) put_le(b + i * 8 + 6, (unsigned short)pf[i].revents, 2);
        return r;
    }
    case 200: {                                                            /* bind(fd, sockaddr_in as the Linux bytes: family 2, port, address; length 16) */
        const unsigned char *s = (const unsigned char *)sys_mem(c, a[1], 16, 0);
        if (!owned(x[0]) || x[0] < 3) return SYS_BADF;
        if (!s) return SYS_FAULT;
        if (x[2] != 16 || s[0] != 2 || s[1] != 0) return SYS_INVAL;
        struct sockaddr_in sa; memset(&sa, 0, sizeof sa);
        sa.sin_family = AF_INET; memcpy(&sa.sin_port, s + 2, 2); memcpy(&sa.sin_addr, s + 4, 4);
        return bind((int)x[0], (void *)&sa, sizeof sa) ? lerr(errno) : 0;
    }
    case 201:                                                              /* listen(fd, backlog 0 to 4096) */
        if (!owned(x[0]) || x[0] < 3) return SYS_BADF;
        if (x[1] < 0 || x[1] > 4096) return SYS_INVAL;
        return listen((int)x[0], (int)x[1]) ? lerr(errno) : 0;
    case 204: {                                                            /* getsockname(fd, address buffer of 16 bytes, length buffer of 4 bytes holding 16 or more) */
        struct sockaddr_in sa; socklen_t sl = sizeof sa;
        unsigned char *ad = (unsigned char *)sys_mem(c, a[1], 16, 0), *ln = (unsigned char *)sys_mem(c, a[2], 4, 0);
        if (!owned(x[0]) || x[0] < 3) return SYS_BADF;
        if (!ad || !ln) return SYS_FAULT;
        if (get_le(ln, 4) < 16) return SYS_INVAL;
        if (getsockname((int)x[0], (void *)&sa, &sl)) return lerr(errno);
        if (sa.sin_family != AF_INET) return -97;
        memset(ad, 0, 16); put_le(ad, 2, 2); memcpy(ad + 2, &sa.sin_port, 2); memcpy(ad + 4, &sa.sin_addr, 4); put_le(ln, 16, 4);
        return 0;
    }
    case 202:                                                              /* accept(fd, address buffer of 16 bytes or 0, length buffer of 4 bytes or 0): accept4 with the flags 0 */
    case 242: {                                                            /* accept4(fd, address buffer of 16 bytes or 0, length buffer of 4 bytes or 0, flags 0, 2048, 524288 or both) */
        struct sockaddr_in sa; socklen_t sl = sizeof sa; unsigned char *ad = NULL, *ln = NULL; int none = x[1] == 0 && x[2] == 0;
        if (!owned(x[0]) || x[0] < 3) return SYS_BADF;
        if (x[3] < 0 || (x[3] & ~(2048LL | 524288))) return SYS_INVAL;
        if (!none) {
            ad = (unsigned char *)sys_mem(c, a[1], 16, 0); ln = (unsigned char *)sys_mem(c, a[2], 4, 0);
            if (!ad || !ln) return SYS_FAULT;
            if (get_le(ln, 4) < 16) return SYS_INVAL;
        }
        int fd = accept((int)x[0], (void *)&sa, &sl);
        if (fd < 0) return lerr(errno);
        if (fd >= OWN_MAX) { close(fd); return -24; }
        if (x[3] & 2048) fcntl(fd, F_SETFL, O_NONBLOCK);
        if (x[3] & 524288) fcntl(fd, F_SETFD, FD_CLOEXEC);
        own_set(fd, 1);
        if (!none) { memset(ad, 0, 16); put_le(ad, 2, 2); memcpy(ad + 2, &sa.sin_port, 2); memcpy(ad + 4, &sa.sin_addr, 4); put_le(ln, 16, 4); }
        return fd;
    }
    case 25: {                                                            /* fcntl(fd, 1 get close on exec, 2 set it with 0 or 1, 3 get the flags, 4 set them with 1024 and 2048 only) */
        int fl;
        if (!owned(x[0])) return SYS_BADF;
        if (x[1] == 1) { fl = fcntl((int)x[0], F_GETFD); return fl < 0 ? lerr(errno) : (fl & FD_CLOEXEC) ? 1 : 0; }
        if (x[1] == 2) { if (x[2] != 0 && x[2] != 1) return SYS_INVAL; return fcntl((int)x[0], F_SETFD, x[2] ? FD_CLOEXEC : 0) < 0 ? lerr(errno) : 0; }
        if (x[1] == 3) { fl = fcntl((int)x[0], F_GETFL); return fl < 0 ? lerr(errno) : (long long)((fl & O_ACCMODE) | ((fl & O_APPEND) ? 1024 : 0) | ((fl & O_NONBLOCK) ? 2048 : 0)); }
        if (x[1] == 4) {
            if (x[2] < 0 || (x[2] & ~(1024LL | 2048))) return SYS_INVAL;
            fl = fcntl((int)x[0], F_GETFL); if (fl < 0) return lerr(errno);
            fl = (fl & ~(O_APPEND | O_NONBLOCK)) | ((x[2] & 1024) ? O_APPEND : 0) | ((x[2] & 2048) ? O_NONBLOCK : 0);
            return fcntl((int)x[0], F_SETFL, fl) < 0 ? lerr(errno) : 0;
        }
        return SYS_INVAL;
    }
    case 210:                                                              /* shutdown(fd, 0, 1 or 2) */
        if (!owned(x[0]) || x[0] < 3) return SYS_BADF;
        if (x[1] < 0 || x[1] > 2) return SYS_INVAL;
        return shutdown((int)x[0], (int)x[1]) ? lerr(errno) : 0;
    case 226: {                                                            /* mprotect(buffer, length, 0, 1 or 3): a whole number of pages of the buffer, starting on a page; never executable */
        size_t bl; long pg = sysconf(_SC_PAGESIZE);
        if (!buf_find(c, a[0], &bl)) return SYS_FAULT;
        if (x[1] < 0 || (unsigned long long)x[1] > bl || (x[2] != 0 && x[2] != 1 && x[2] != 3)) return SYS_INVAL;
        if ((uintptr_t)a[0] % (uintptr_t)pg || x[1] % pg || x[1] == 0) return SYS_INVAL;
        return mprotect((void *)a[0], (size_t)x[1], x[2] == 0 ? PROT_NONE : x[2] == 1 ? PROT_READ : PROT_READ | PROT_WRITE) ? lerr(errno) : 0;
    }
    default: *known = 0; return 0;
    }
}
static void op_sys_begin(ctx *c) { snprintf(c->callname, sizeof c->callname, "%s", take_str(c)); c->ncargs = 0; }
static void op_sys_with(ctx *c) { const char *v = pop(c); if (c->ncargs < 16) c->cargs[c->ncargs++] = v; }
static void op_sys_end_as(ctx *c) {
    const char *name = take_str(c); const char *args[16]; int na = c->ncargs; char no[48];
    memcpy(args, c->cargs, sizeof args); snprintf(no, sizeof no, "%s", c->callname);
    if (c->replied) return;
    static const struct { long no; int arity; } T[] = { {56,4}, {57,1}, {59,2}, {63,3}, {64,3}, {113,2}, {172,0}, {198,3}, {200,3}, {201,2}, {202,3}, {203,3}, {204,3}, {206,6}, {207,6}, {208,5}, {62,3}, {80,2}, {67,4}, {68,4}, {82,1}, {38,4}, {35,3}, {278,3}, {73,5}, {242,4}, {25,3}, {210,2}, {226,3} };
    char *end; long n = strtol(no, &end, 10); int known = 0, arity = -1;
    if (*end) n = -1;
    for (unsigned i = 0; i < sizeof T / sizeof *T; i++) if (T[i].no == n) { arity = T[i].arity; known = 1; }
    if (!known) { fail_msg(c, "ask the system: that call number is not in the core's list of calls (25 35 38 56 57 59 62 63 64 67 68 73 80 82 113 172 198 200 201 202 203 204 206 207 208 210 226 242 278)"); return; }
    if (na != arity) { char m[96]; snprintf(m, sizeof m, "ask the system: call %ld takes %d value(s), not %d", n, arity, na); fail_msg(c, m); return; }
    int k = 0; long long ans = sys_dispatch(c, n, args, na, &k);
    hold_text(c, name, fmt_i64(c, ans));
}

/* ---- start P in the background (G12): the arguments are copied (a buffer is copied as a buffer); the task has its own values, the program level
 * names as they are now, and runs when the starting task steps aside or ends. Nothing comes back. */
static void op_bg_begin(ctx *c) { snprintf(c->callname, sizeof c->callname, "%s", take_str(c)); c->ncargs = 0; }
static void op_bg_with(ctx *c) { const char *v = pop(c); if (c->ncargs < 16) c->cargs[c->ncargs++] = v; }
static void op_bg_end(ctx *c) {
    if (c->replied) return;
    struct defn *d = NULL;
    for (int i = 0; i < ndefs; i++) if (!strcmp(defs[i]->name, c->callname)) d = defs[i];
    if (!d) { fail_msg(c, "start in the background: there is no phrase with that name (define it before it is used)"); return; }
    task *t = task_new(K_BG);
    if (!t) { fail_msg(c, "start in the background: more tasks than NENO_MAX_TASKS"); return; }
    ctx *b = ctx_new(); b->fd = -1; copy_globals(b);
    for (int i = 0; i < c->ncargs; i++) {
        const char *v = c->cargs[i]; size_t n;
        if (!v) b->cargs[i] = NULL;
        else if (buf_find(c, v, &n)) { char *p = (char *)new_buffer(b, n); memcpy(p, v, n); b->cargs[i] = p; }
        else b->cargs[i] = own(b, strdup(v));
    }
    b->ncargs = c->ncargs; snprintf(b->callname, sizeof b->callname, "%s", c->callname);
    t->c = b; snprintf(t->name, sizeof t->name, "%s", c->callname);
}

/* ---- take over the connection as C (G13) */
static void op_take_over(ctx *c) {
    const char *name = take_str(c);
    if (c->replied) return;
    if (c == boot_ctx || c->fd < 0) { fail_msg(c, "take over the connection: there is no connection here (only a request has one)"); return; }
    if (c->taken) { fail_msg(c, "take over the connection: it is already taken over"); return; }
    if (c->fd >= OWN_MAX || ntaken >= set_max_taken) { fail_msg(c, "take over the connection: more connections than NENO_MAX_TAKEN"); return; }
    struct taken_fd *g = realloc(taken, sizeof *g * (size_t)(ntaken + 1));
    if (!g) { fail_msg(c, "take over the connection: out of memory"); return; }
    taken = g;
    c->taken = 1;
    fcntl(c->fd, F_SETFL, fcntl(c->fd, F_GETFL, 0) | O_NONBLOCK);
    struct timeval none = { 0, 0 };
    setsockopt(c->fd, SOL_SOCKET, SO_RCVTIMEO, &none, sizeof none);
    setsockopt(c->fd, SOL_SOCKET, SO_SNDTIMEO, &none, sizeof none);
    own_set(c->fd, 1);
    taken[ntaken].fd = c->fd; taken[ntaken].last = vnow(); taken[ntaken].shut = 0; ntaken++;
    hold_text(c, name, fmt_i64(c, c->fd));
}

/* ---- make a stack of N bytes [for "PHRASE"] as S | switch from the stack in A to the stack in B
 * A stack is a held whole number (its handle). `for "PHRASE"` makes a stack of N bytes that runs the own phrase when it is first switched to; without
 * it the stack is only a place to save the running code into (the main stack, or any stack that will be switched away from). A switch saves the
 * running code in A and continues B. When the phrase of a stack ends, the stack that last switched to it continues. */
#define STK_MAX 256
enum { S_SAVE, S_FRESH, S_LIVE, S_END };
typedef struct nstk { ucontext_t uc; char *mem; size_t sz; ctx *c; int state; struct nstk *from; char name[48]; } nstk;
static nstk *stks[STK_MAX]; static int nstks; static nstk *cur_stk, *entry_stk;
static void stk_entry(void) {
    nstk *s = entry_stk;
    (void)do_call(s->c);
    if (s->c->failed) { fflush(stdout); fprintf(stderr, "neno: the stack of the phrase \"%s\" stopped with an error (see above)\n", s->name); fflush(stderr); }
    s->state = S_END; cur_stk = s->from;
    setcontext(&s->from->uc);
}
static void stk_reap(void) {
    for (int i = 0; i < nstks; i++) if (stks[i] && stks[i]->state == S_END && stks[i] != cur_stk && stks[i]->mem) {
        munmap(stks[i]->mem, stks[i]->sz); stks[i]->mem = NULL; if (stks[i]->c) { ctx_free(stks[i]->c); stks[i]->c = NULL; }
    }
}
static nstk *stk_get(ctx *c, const char *name, const char *what) {
    int k = get_held(c, name); const char *v = k >= 0 && c->held[k].found ? c->held[k].json : NULL; unsigned long long h;
    if (!v || !whole64(v, &h) || h < 1 || h > (unsigned long long)nstks || !stks[h - 1]) { fail_msg(c, what); return NULL; }
    return stks[h - 1];
}
static void stk_make(ctx *c, const char *phrase, const char *name, const char *size) {
    unsigned long long n; nstk *s;
    if (c->replied) return;
    if (!whole64(size, &n) || (long long)n < 0 || n > (1ULL << 30)) { fail_msg(c, "make a stack: the size is not a whole number from 0 to 1073741824"); return; }
    if (phrase && n < 16384) { fail_msg(c, "make a stack: a stack that runs a phrase needs at least 16384 bytes"); return; }
    struct defn *d = NULL;
    if (phrase) {
        for (int i = 0; i < ndefs; i++) if (!strcmp(defs[i]->name, phrase)) d = defs[i];
        if (!d) { fail_msg(c, "make a stack: there is no phrase with that name (define it before it is used)"); return; }
    }
    stk_reap();
    if (nstks >= STK_MAX) { fail_msg(c, "make a stack: more stacks than 256"); return; }
    s = calloc(1, sizeof *s);
    if (!s) { fprintf(stderr, "neno: out of memory\n"); _exit(75); }
    s->state = phrase ? S_FRESH : S_SAVE;
    if (phrase) {
        void *m = mmap(NULL, (size_t)n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0);
        if (m == MAP_FAILED) { free(s); fail_msg(c, "make a stack: out of memory"); return; }
        s->mem = m; s->sz = (size_t)n;
        getcontext(&s->uc);
        s->uc.uc_stack.ss_sp = s->mem; s->uc.uc_stack.ss_size = s->sz; s->uc.uc_link = NULL;
        mprotect(s->mem, 4096, PROT_READ | PROT_WRITE);
        makecontext(&s->uc, stk_entry, 0);
        mprotect(s->mem, 4096, PROT_NONE);
        s->c = ctx_new(); s->c->fd = -1; copy_globals(s->c); s->c->ncargs = 0;
        snprintf(s->c->callname, sizeof s->c->callname, "%s", phrase); snprintf(s->name, sizeof s->name, "%s", phrase);
    }
    int slot = -1; for (int i = 0; i < nstks; i++) if (!stks[i]) { slot = i; break; }
    if (slot < 0) slot = nstks++;
    stks[slot] = s;
    hold_text(c, name, fmt_i64(c, slot + 1));
}
static void op_make_stack(ctx *c) { const char *name = take_str(c), *n = pop(c); stk_make(c, NULL, name, n); }
static void op_make_stack_for(ctx *c) { const char *phrase = take_str(c), *name = take_str(c), *n = pop(c); stk_make(c, phrase, name, n); }
static void op_switch_stack(ctx *c) {
    const char *an = take_str(c), *bn = take_str(c);
    if (c->replied) return;
    nstk *a = stk_get(c, an, "switch stacks: the first name does not hold a stack"); if (!a) return;
    nstk *b = stk_get(c, bn, "switch stacks: the second name does not hold a stack"); if (!b) return;
    if (a == b) { fail_msg(c, "switch stacks: from and to are the same stack"); return; }
    if (a->state != S_SAVE && a != cur_stk) { fail_msg(c, "switch stacks: the first stack is not the one running"); return; }
    if (b->state == S_END) { fail_msg(c, "switch stacks: the stack has ended"); return; }
    if (b->state == S_LIVE && b == cur_stk) { fail_msg(c, "switch stacks: the stack is running"); return; }
    if (b->state != S_SAVE) b->from = a;        /* the stack that last switched to a phrase stack is where it goes when its phrase ends */
    if (b->state == S_FRESH) { b->state = S_LIVE; entry_stk = b; }
    cur_stk = b;
    swapcontext(&a->uc, &b->uc);
}

static void op_fail_with(ctx *c) { const char *m = pop(c); if (c->replied) return; fail_msg(c, m ? m : ""); }   /* the core's own failure: see fail_msg */

static void register_loop(void) {
    optable[OP_sys_begin] = op_sys_begin; optable[OP_sys_with] = op_sys_with; optable[OP_sys_end_as] = op_sys_end_as;
    optable[OP_wait_seconds] = op_wait_seconds; optable[OP_wait_read] = op_wait_read; optable[OP_wait_write] = op_wait_write;
    optable[OP_take_over] = op_take_over;
    optable[OP_make_stack] = op_make_stack; optable[OP_make_stack_for] = op_make_stack_for; optable[OP_switch_stack] = op_switch_stack; optable[OP_fail_with] = op_fail_with;
    optable[OP_bg_begin] = op_bg_begin; optable[OP_bg_with] = op_bg_with; optable[OP_bg_end] = op_bg_end;
}
