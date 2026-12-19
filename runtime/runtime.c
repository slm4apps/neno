/* Neno runtime, M0-M4 and M3 storage. C, Linux (also builds on macOS for host pre-checks), no dependencies
 * beyond libc. It is to a Neno app what libc is to a normal app: it owns sockets, HTTP parsing,
 * dispatch, the cursors and the replied flag; the model-emitted units call it through the function
 * table. Ops of later milestones point at a function that names itself and exits 70.
 *
 * Build: cc -O2 -static runtime.c units.s -o app    (units.s and ops_gen.h come from the assembler)
 */
#if defined(__APPLE__)               /* 0.2 loop: ucontext (tasks) needs these on macOS; on Linux _GNU_SOURCE gives it */
#define _XOPEN_SOURCE 600
#define _DARWIN_C_SOURCE
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#else
#define _GNU_SOURCE
#endif
#include <arpa/inet.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/mman.h>
#include <ucontext.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#include "ops_gen.h"

typedef struct unit { const unsigned char *code; const char *strings; const struct unit *const *kids; } unit;
typedef struct frame { const unit *u; const char *sp; int ci; int last_if; struct frame *prev; } frame;

/* ---- settings: every limit below is read once at startup from an environment variable (NENO_*), the
 * default is the value the runtime always had. A bad value (not a whole number, zero, negative, too big,
 * not an address) prints one line on stderr and the default is used. Zero is never "unlimited".
 * The list with what each one limits is in README.md ("Settings") and docs/limits.md. */
static long set_max_body = 1L << 20, set_max_header_bytes = 16384, set_max_headers = 128, set_max_params = 32;
static long set_max_url = 2048, set_max_reply_headers = 2048, set_max_stack = 16, set_max_held = 65536, set_max_json_values = 256;
#define HELD_START 24                           /* held names a request starts with room for; the list grows up to NENO_MAX_HELD */
static long set_max_befores = 256, set_max_cors_origin = 256, set_max_secret = 64, set_max_rows = 0;
static long set_backlog = 128, set_timeout_secs = 5, set_token_days = 30, set_db_busy_ms = 2000, set_pbkdf_iterations = 10000;
static long set_request_secs = 60, set_max_password = 1024, set_min_secret = 16, set_static_max_age = 0;
static const char *set_bind = "0.0.0.0";
static long cfg_num(const char *name, long def, long max) {
    const char *e = getenv(name);
    if (!e) return def;
    char *end; errno = 0;
    long v = strtol(e, &end, 10);
    if (end == e || *end || errno || v < 1 || v > max) {
        fprintf(stderr, "neno: %s=\"%s\" is not a whole number from 1 to %ld, using the default %ld\n", name, e, max, def);
        return def;
    }
    return v;
}
static void load_settings(void) {
    set_max_body = cfg_num("NENO_MAX_BODY", set_max_body, 1L << 30);
    set_max_header_bytes = cfg_num("NENO_MAX_HEADER_BYTES", set_max_header_bytes, 1L << 26);
    set_max_headers = cfg_num("NENO_MAX_HEADERS", set_max_headers, 1L << 20);
    set_max_params = cfg_num("NENO_MAX_PARAMS", set_max_params, 1L << 16);
    set_max_url = cfg_num("NENO_MAX_URL", set_max_url, 1L << 20);
    set_max_reply_headers = cfg_num("NENO_MAX_REPLY_HEADER_BYTES", set_max_reply_headers, 1L << 24);
    set_max_stack = cfg_num("NENO_MAX_STACK", set_max_stack, 1L << 16);
    set_max_held = cfg_num("NENO_MAX_HELD", set_max_held, 1L << 16);
    set_max_json_values = cfg_num("NENO_MAX_JSON_VALUES", set_max_json_values, 1L << 24);
    set_max_befores = cfg_num("NENO_MAX_BEFORES", set_max_befores, 1L << 20);
    set_max_cors_origin = cfg_num("NENO_MAX_CORS_ORIGIN", set_max_cors_origin, 1L << 20);
    set_max_secret = cfg_num("NENO_MAX_SECRET", set_max_secret, 1L << 20);
    set_max_rows = cfg_num("NENO_MAX_ROWS", set_max_rows, 1L << 30);      /* default 0 inside = no cap, as before; a set value caps rows per find */
    set_backlog = cfg_num("NENO_BACKLOG", set_backlog, 1L << 20);
    set_timeout_secs = cfg_num("NENO_TIMEOUT_SECS", set_timeout_secs, 86400);
    set_token_days = cfg_num("NENO_TOKEN_DAYS", set_token_days, 36500);
    set_db_busy_ms = cfg_num("NENO_DB_BUSY_MS", set_db_busy_ms, 3600000);
    set_pbkdf_iterations = cfg_num("NENO_PBKDF_ITERATIONS", set_pbkdf_iterations, 1000000);
    set_request_secs = cfg_num("NENO_REQUEST_SECS", set_request_secs, 86400);          /* total time for reading one request and for writing its reply */
    set_max_password = cfg_num("NENO_MAX_PASSWORD", set_max_password, 1L << 20);
    set_min_secret = cfg_num("NENO_MIN_SECRET", set_min_secret, 1L << 20);
    set_static_max_age = cfg_num("NENO_STATIC_MAX_AGE", set_static_max_age, 31536000);   /* default 0 inside = "Cache-Control: no-cache" on files */
    const char *b = getenv("NENO_BIND");
    if (b) {
        struct in_addr probe;
        if (inet_pton(AF_INET, b, &probe) == 1) set_bind = b;
        else fprintf(stderr, "neno: NENO_BIND=\"%s\" is not an IPv4 address, using the default %s\n", b, set_bind);
    }
}

struct wtest { char field[48]; const char *val; int mode, join; };     /* 0.2 where list: mode 0 is, 1 less, 2 more, 3 has; join 0 and, 1 or (how it joins the tests before it) */
typedef struct ctx {
    frame *f;
    int replied, status, flag, nv, failed;
    const char **vs;                        /* value stack (NENO_MAX_STACK); NULL = missing */
    char method[16], *target, *query;       /* target (NENO_MAX_URL) is cut at '?', query points after it */
    struct { const char *name; size_t nl; const char *vp; size_t vl; } *params; int nparams, pcap;   /* point into the route and the target */
    struct { char *name; char *value; } *hdrs; int nhdrs, hcap;
    char *body; size_t bodylen;
    char *reply_hdrs; size_t rhn;          /* response headers set by the unit (NENO_MAX_REPLY_HEADER_BYTES) */
    int fd;
    char **allocs; int nallocs, acap;         /* unescaped strings, freed after the request (no limit) */
    /* M3: held values, the last find / add, rows made as JSON (see m3.inc) */
    struct { char name[32], table[48]; const char *json; long long id; int found; } *held; int nheld;
    const char *last_new, **jv; int njv, cjv, none;
    char fheld[32], ftable[48], ffield[48];
    /* language v3: a second find condition, the flag stack of and/or */
    struct wtest *wt; int nwt, cwt, wor;           /* 0.2 where list: the further tests of the pending find (grows without a cap), and a pending where_or */
    int fst[8], nfs;                              /* the 0.1.x c_push flag stack (ABI v1 chains only; the 0.2 format never emits c_push) */
    int wmode;                                    /* 0.2 req: 0 field = value, 1 less than, 2 more than, 3 contains (where_less, where_more, where_has) */
    int pend_flag, pend_kind;                     /* 0.2 chain: the flag kept by c_and_next / c_or_next, and 0 none, 1 and, 2 or */
    const char **bfn, **bfv; int nbf, cbf;       /* body fields already read (json_field); grows, so a body field is always recognised */
    const char *hash_src, *hash_out;              /* the last value hashed and its hash */
    /* 0.1.1: buffers (pointer, length), own phrase calls, the row being built, held names allowed (0 = the setting) */
    struct { const char *p; size_t n; } *bufs; int nbufs, bcap;
    const char *cargs[64], *ret;     /* MAX_DEF_PARAMS in m6.inc */ int ncargs, indef, returning, depth; char callname[48];
    void *rowb; int rown; int maxheld;
    /* 0.2 loop: the connection was taken over, waits made so far, the caller address, the phrases running in this call chain (own recursion check) */
    int taken; long waits; char caddr[64]; const void *dact[64];
} ctx;
static void track(ctx *c, char *p) {
    if (c->nallocs == c->acap) {
        int nc = c->acap ? c->acap * 2 : 64;
        char **g = realloc(c->allocs, sizeof *g * (size_t)nc);
        if (!g) { fprintf(stderr, "neno: out of memory\n"); return; }
        c->allocs = g; c->acap = nc;
    }
    c->allocs[c->nallocs++] = p;
}

static ctx *ctx_new(void) {
    ctx *c = calloc(1, sizeof *c);
    c->vs = calloc((size_t)set_max_stack, sizeof *c->vs);
    c->held = calloc((size_t)HELD_START, sizeof *c->held); c->maxheld = HELD_START;
    c->jv = calloc((size_t)set_max_json_values, sizeof *c->jv); c->cjv = (int)set_max_json_values;
    c->reply_hdrs = calloc((size_t)set_max_reply_headers, 1);
    c->target = calloc((size_t)set_max_url, 1);
    if (!c->vs || !c->held || !c->jv || !c->reply_hdrs || !c->target) { fprintf(stderr, "neno: out of memory for a request\n"); _exit(75); }
    return c;
}
static void ctx_free(ctx *c) {
    for (int i = 0; i < c->nallocs; i++) free(c->allocs[i]);
    free(c->allocs); free(c->bufs); free(c->rowb); free(c->body); free(c->vs); free(c->held); free(c->jv); free(c->bfn); free(c->bfv); free(c->reply_hdrs); free(c->target); free(c->params); free(c->hdrs); free(c);
}

typedef void (*op_fn)(ctx *);

extern const unit *const neno_units[];
extern const long neno_unit_count;
extern const long neno_abi_version;

static op_fn optable[NENO_OP_COUNT];
static int port;
static struct route { char method[8]; const char *path; const unit *handler; } *routes;
static int nroutes, rcap;

/* ---- cursors and the value stack (no operand arithmetic: strings are read in order) */
static const char *take_str(ctx *c) { const char *s = c->f->sp; c->f->sp += strlen(s) + 1; return s; }
static const unit *take_kid(ctx *c) { return c->f->u->kids[c->f->ci++]; }
static void finish(ctx *c, const char *body, const char *ctype);
/* a value past NENO_MAX_STACK fails the request (500), it is never dropped: a dropped value could be an access check */
static void push(ctx *c, const char *v) {
    if (c->nv < set_max_stack) { c->vs[c->nv++] = v; return; }
    if (c->replied) return;
    c->status = 500; finish(c, "internal error: a handler holds more values than NENO_MAX_STACK allows", "text/plain; charset=utf-8");
}
static const char *pop(ctx *c) { return c->nv > 0 ? c->vs[--c->nv] : NULL; }
static void run_unit(ctx *c, const unit *u) {
    frame fr = { u, u->strings, 0, 0, c->f };
    c->f = &fr;
    ((void (*)(ctx *, op_fn *))u->code)(c, optable);
    c->f = fr.prev;
}

/* ---- replies */
static const char *reason(int s) {
    switch (s) {
    case 200: return "OK"; case 201: return "Created"; case 202: return "Accepted"; case 204: return "No Content";
    case 301: return "Moved Permanently"; case 302: return "Found"; case 304: return "Not Modified";
    case 400: return "Bad Request"; case 401: return "Unauthorized"; case 403: return "Forbidden";
    case 404: return "Not Found"; case 405: return "Method Not Allowed"; case 409: return "Conflict";
    case 408: return "Request Timeout"; case 410: return "Gone"; case 413: return "Payload Too Large"; case 414: return "URI Too Long"; case 422: return "Unprocessable Entity";
    case 431: return "Request Header Fields Too Large"; case 500: return "Internal Server Error"; case 501: return "Not Implemented";
    default: return "Status";
    }
}
/* One request gets NENO_REQUEST_SECS in total for reading it, and the same for writing the reply. NENO_TIMEOUT_SECS alone
 * restarts on every byte, so a client sending one byte every few seconds could hold the only worker for ever. */
static double mono_now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (double)t.tv_sec + (double)t.tv_nsec / 1e9; }
static double read_deadline, write_deadline;
static int arm_timeout(int fd, int opt, double deadline) {          /* 0 = the deadline has passed */
    double left = deadline - mono_now();
    if (left <= 0) return 0;
    if (left > (double)set_timeout_secs) left = (double)set_timeout_secs;
    if (left < 0.001) left = 0.001;                                  /* a zero timeval would mean no timeout */
    struct timeval tv = { .tv_sec = (time_t)left, .tv_usec = (suseconds_t)((left - (double)(time_t)left) * 1e6) };
    if (!tv.tv_sec && !tv.tv_usec) tv.tv_usec = 1000;
    setsockopt(fd, SOL_SOCKET, opt, &tv, sizeof tv);
    return 1;
}
static void send_all(int fd, const char *p, size_t n) {
    while (n) {
        if (!arm_timeout(fd, SO_SNDTIMEO, write_deadline)) return;
        ssize_t w = write(fd, p, n); if (w < 0) { if (errno == EINTR) continue; return; } p += w; n -= (size_t)w;
    }
}
static void cors_headers(ctx *c);
static void finish_n(ctx *c, const char *body, size_t bl, const char *ctype) {
    if (c->replied) return;
    if (c->taken) { c->replied = 1; return; }        /* 0.2 loop: the program has the connection, the core sends nothing */
    c->replied = 1;
    write_deadline = mono_now() + (double)set_request_secs;
    if (!c->status) c->status = 200;
    int nobody = c->status == 204 || c->status == 304;
    if (nobody || !body) bl = 0;
    cors_headers(c);
    /* 0.1.1: a Content-Type the unit set replaces the default one (never two) */
    int own_ct = 0;
    for (size_t at = 0; at < c->rhn && !own_ct; ) {
        char *eol = memchr(c->reply_hdrs + at, '\n', c->rhn - at);
        size_t ln = eol ? (size_t)(eol - (c->reply_hdrs + at)) + 1 : c->rhn - at;
        if (ln > 13 && strncasecmp(c->reply_hdrs + at, "Content-Type:", 13) == 0) own_ct = 1;
        at += ln;
    }
    /* reply headers set by the unit go before the blank line */
    const char *fmt = "HTTP/1.1 %d %s\r\n%s%s%s%sContent-Length: %zu\r\nConnection: close\r\n\r\n";
    int n = snprintf(NULL, 0, fmt, c->status, reason(c->status), (nobody || own_ct) ? "" : "Content-Type: ", (nobody || own_ct) ? "" : ctype,
                     (nobody || own_ct) ? "" : "\r\n", c->reply_hdrs, bl);
    char *head = malloc((size_t)n + 1);
    if (head) {
        snprintf(head, (size_t)n + 1, fmt, c->status, reason(c->status), (nobody || own_ct) ? "" : "Content-Type: ", (nobody || own_ct) ? "" : ctype,
                 (nobody || own_ct) ? "" : "\r\n", c->reply_hdrs, bl);
        send_all(c->fd, head, (size_t)n);
        free(head);
    }
    if (bl) send_all(c->fd, body, bl);
}
static void finish(ctx *c, const char *body, const char *ctype) { finish_n(c, body, body ? strlen(body) : 0, ctype); }

/* Escapes in source strings: \" \\ \n \t; any other backslash stays as written. */
static const char *unesc(ctx *c, const char *s) {
    if (!strchr(s, '\\')) return s;
    char *o = malloc(strlen(s) + 1); size_t n = 0;
    for (const char *p = s; *p; p++) {
        if (*p == '\\' && p[1]) {
            switch (p[1]) {
            case '"': o[n++] = '"'; p++; break;
            case '\\': o[n++] = '\\'; p++; break;
            case 'n': o[n++] = '\n'; p++; break;
            case 't': o[n++] = '\t'; p++; break;
            default: o[n++] = '\\';
            }
        } else o[n++] = *p;
    }
    o[n] = 0;
    track(c, o);
    return o;
}

/* ---- ops of M0 and M1 */
static void op_d_port(ctx *c) { port = atoi(take_str(c)); }
static void op_d_route(ctx *c) {
    const char *m = take_str(c), *p = take_str(c);
    const unit *h = take_kid(c);
    static const struct { const char *word, *name; } M[] = { {"GETs","GET"}, {"POSTs","POST"}, {"PUTs","PUT"}, {"PATCHes","PATCH"}, {"DELETEs","DELETE"} };
    if (nroutes == rcap) {
        struct route *g = realloc(routes, sizeof *g * (size_t)(rcap ? rcap * 2 : 64));
        if (!g) { fprintf(stderr, "neno: out of memory registering route %s\n", p); return; }
        routes = g; rcap = rcap ? rcap * 2 : 64;
    }
    for (unsigned i = 0; i < sizeof M / sizeof *M; i++)
        if (!strcmp(m, M[i].word)) { strcpy(routes[nroutes].method, M[i].name); routes[nroutes].path = p; routes[nroutes++].handler = h; return; }
    fprintf(stderr, "neno: unknown method word '%s'\n", m);
}
static void op_v_str(ctx *c) { push(c, unesc(c, take_str(c))); }
static void op_v_num(ctx *c) { push(c, take_str(c)); }
static void op_status(ctx *c) { const char *s = take_str(c); if (!c->replied) c->status = atoi(s); }
static void op_reply_text(ctx *c) { const char *v = pop(c); finish(c, v ? v : "", "text/plain; charset=utf-8"); }
static void op_reply_empty(ctx *c) { finish(c, "", "text/plain; charset=utf-8"); }
static void op_header_set(ctx *c) {
    const char *n = unesc(c, take_str(c)), *v = unesc(c, take_str(c));
    if (c->replied) return;
    char *name = strdup(n), *val = strdup(v);   /* CR and LF never reach the wire from a header: replaced by a space */
    if (!name || !val) { free(name); free(val); return; }
    for (char *q = name; *q; q++) if (*q == '\r' || *q == '\n') *q = ' ';
    for (char *q = val; *q; q++) if (*q == '\r' || *q == '\n') *q = ' ';
    /* 0.1.1: setting a header again replaces the earlier line of the same name (case-insensitive) */
    size_t nl = strlen(name);
    for (size_t at = 0; at < c->rhn; ) {
        char *eol = memchr(c->reply_hdrs + at, '\n', c->rhn - at);
        size_t ln = eol ? (size_t)(eol - (c->reply_hdrs + at)) + 1 : c->rhn - at;
        if (ln > nl && c->reply_hdrs[at + nl] == ':' && strncasecmp(c->reply_hdrs + at, name, nl) == 0) {
            memmove(c->reply_hdrs + at, c->reply_hdrs + at + ln, c->rhn - at - ln);
            c->rhn -= ln; c->reply_hdrs[c->rhn] = 0;
        } else at += ln;
    }
    int w = snprintf(c->reply_hdrs + c->rhn, (size_t)set_max_reply_headers - c->rhn, "%s: %s\r\n", name, val);
    if (w > 0 && c->rhn + (size_t)w < (size_t)set_max_reply_headers) c->rhn += (size_t)w;
    free(name); free(val);
}

/* ---- ops of M2: request values, conditions, if / otherwise, must have.
 * Every op consumes its strings, children and popped values even after a reply (cursors stay right) and then does
 * nothing else. A missing value is NULL on the value stack. */
static const char *own(ctx *c, char *s) { track(c, s); return s; }
static int hexv(int ch) { return ch >= '0' && ch <= '9' ? ch - '0' : ch >= 'a' && ch <= 'f' ? ch - 'a' + 10 : ch >= 'A' && ch <= 'F' ? ch - 'A' + 10 : -1; }
static size_t pdecode(char *o, const char *s, size_t n) {          /* %XX and + in a query string */
    size_t k = 0;
    for (size_t i = 0; i < n; i++) {
        if (s[i] == '+') o[k++] = ' ';
        else if (s[i] == '%' && i + 2 < n && hexv(s[i + 1]) >= 0 && hexv(s[i + 2]) >= 0) { o[k++] = (char)(hexv(s[i + 1]) * 16 + hexv(s[i + 2])); i += 2; }
        else o[k++] = s[i];
    }
    o[k] = 0; return k;
}
static void op_v_path(ctx *c) {
    const char *n = take_str(c);
    for (int i = 0; i < c->nparams; i++)
        if (strlen(n) == c->params[i].nl && !strncmp(c->params[i].name, n, c->params[i].nl)) { push(c, own(c, strndup(c->params[i].vp, c->params[i].vl))); return; }
    push(c, NULL);
}
static void op_v_query(ctx *c) {
    const char *n = take_str(c);
    for (const char *p = c->query; p && *p;) {
        const char *amp = strchr(p, '&'), *end = amp ? amp : p + strlen(p), *eq = memchr(p, '=', (size_t)(end - p));
        size_t kl = eq ? (size_t)(eq - p) : (size_t)(end - p);
        char *key = malloc(kl + 1); pdecode(key, p, kl);
        int hit = !strcmp(key, n); free(key);
        if (hit) {
            size_t vl = eq ? (size_t)(end - eq - 1) : 0;
            char *v = malloc(vl + 1); pdecode(v, eq ? eq + 1 : end, vl);
            push(c, own(c, v)); return;
        }
        p = amp ? amp + 1 : end;
    }
    push(c, NULL);
}
static void op_v_header(ctx *c) {
    const char *n = unesc(c, take_str(c)); char *low = strdup(n); size_t i = 0;
    if (!low) { push(c, NULL); return; }
    for (; low[i]; i++) low[i] = (char)tolower((unsigned char)low[i]);
    for (int k = 0; k < c->nhdrs; k++) if (!strcmp(c->hdrs[k].name, low)) { free(low); push(c, c->hdrs[k].value); return; }
    free(low);
    push(c, NULL);
}
static void op_v_body(ctx *c) { push(c, c->body && c->bodylen ? c->body : NULL); }

/* a top-level field of a JSON object body, as text: strings unescaped, other scalars as written, null = missing */
static const char *jskip(const char *p) { while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++; return p; }
static const char *jstring_end(const char *p) {                    /* p at the opening quote; returns just after the closing one */
    for (p++; *p && *p != '"'; p++) if (*p == '\\' && p[1]) p++;
    return *p == '"' ? p + 1 : NULL;
}
static int jnul;                                                   /* set by junescape when the text had \u0000 */
static char *junescape(const char *s, size_t n) {                  /* s = text between the quotes */
    char *o = malloc(n * 2 + 1); size_t k = 0;
    for (size_t i = 0; i < n; i++) {
        if (s[i] != '\\' || i + 1 >= n) { o[k++] = s[i]; continue; }
        i++;
        switch (s[i]) {
        case 'n': o[k++] = '\n'; break; case 't': o[k++] = '\t'; break; case 'r': o[k++] = '\r'; break;
        case 'b': o[k++] = '\b'; break; case 'f': o[k++] = '\f'; break;
        case 'u': if (i + 4 < n && hexv(s[i+1]) >= 0 && hexv(s[i+2]) >= 0 && hexv(s[i+3]) >= 0 && hexv(s[i+4]) >= 0) {
                unsigned cp = (unsigned)(hexv(s[i+1]) << 12 | hexv(s[i+2]) << 8 | hexv(s[i+3]) << 4 | hexv(s[i+4])); i += 4;
                if (cp >= 0xD800 && cp <= 0xDBFF && i + 6 < n && s[i+1] == '\\' && s[i+2] == 'u' && hexv(s[i+3]) >= 0 && hexv(s[i+4]) >= 0 && hexv(s[i+5]) >= 0 && hexv(s[i+6]) >= 0) {
                    unsigned lo = (unsigned)(hexv(s[i+3]) << 12 | hexv(s[i+4]) << 8 | hexv(s[i+5]) << 4 | hexv(s[i+6]));
                    if (lo >= 0xDC00 && lo <= 0xDFFF) { cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00); i += 6; }
                }
                if (cp >= 0xD800 && cp <= 0xDFFF) cp = 0xFFFD;                  /* a lone surrogate is not text */
                if (cp == 0) jnul = 1;                                          /* a NUL would cut the value short: the field is refused */
                else if (cp < 0x80) o[k++] = (char)cp;
                else if (cp < 0x800) { o[k++] = (char)(0xC0 | cp >> 6); o[k++] = (char)(0x80 | (cp & 63)); }
                else if (cp < 0x10000) { o[k++] = (char)(0xE0 | cp >> 12); o[k++] = (char)(0x80 | ((cp >> 6) & 63)); o[k++] = (char)(0x80 | (cp & 63)); }
                else { o[k++] = (char)(0xF0 | cp >> 18); o[k++] = (char)(0x80 | ((cp >> 12) & 63)); o[k++] = (char)(0x80 | ((cp >> 6) & 63)); o[k++] = (char)(0x80 | (cp & 63)); }
            } else o[k++] = 'u';
            break;
        default: o[k++] = s[i];
        }
    }
    o[k] = 0; return o;
}
static char *json_key(const char *json, const char *name) {          /* malloc'd text of a top-level field, NULL = missing or null */
    /* A key that appears twice is refused (NULL, so "must have" answers 400): parsers disagree on which one wins, and that
     * is how a check and a store can read different values. A value with \u0000 is refused too. */
    const char *p = json ? jskip(json) : NULL; size_t nl = strlen(name);
    char *found = NULL; int hits = 0;
    if (!p || *p != '{') return NULL;
    p = jskip(p + 1);
    while (*p && *p != '}') {
        if (*p != '"') break;
        const char *ke = jstring_end(p); if (!ke) break;
        char *key = junescape(p + 1, (size_t)(ke - p - 2)); int hit = strlen(key) == nl && !strcmp(key, name); free(key);
        p = jskip(ke); if (*p != ':') break;
        p = jskip(p + 1);
        const char *vs = p, *ve;
        if (*p == '"') { ve = jstring_end(p); if (!ve) break; }
        else if (*p == '{' || *p == '[') {
            int depth = 0, bad = 0; ve = p;
            for (; *ve; ve++) {
                if (*ve == '"') { const char *e = jstring_end(ve); if (!e) { bad = 1; break; } ve = e - 1; }
                else if (*ve == '{' || *ve == '[') depth++;
                else if (*ve == '}' || *ve == ']') { if (--depth == 0) { ve++; break; } }
            }
            if (bad) break;
        } else { ve = p; while (*ve && *ve != ',' && *ve != '}' && *ve != ' ' && *ve != '\n' && *ve != '\r' && *ve != '\t') ve++; }
        if (hit) {
            if (++hits == 1) {
                if (*vs == '"') { jnul = 0; found = junescape(vs + 1, (size_t)(ve - vs - 2)); if (jnul) { free(found); found = NULL; } }
                else if (ve - vs == 4 && !strncmp(vs, "null", 4)) found = NULL;
                else { found = malloc((size_t)(ve - vs) + 1); memcpy(found, vs, (size_t)(ve - vs)); found[ve - vs] = 0; }
            }
        }
        p = jskip(ve); if (*p == ',') p = jskip(p + 1);
    }
    if (hits > 1) { free(found); return NULL; }
    return found;
}
static const char *json_field_in(ctx *c, const char *json, const char *name) { char *k = json_key(json, name); return k ? own(c, k) : NULL; }
/* The same body field read twice in one request gives the same pointer (every name), so a value that was hashed
 * can be recognised when the body is stored (see op_hash_as and add_row): the plain password is never written to the database. */
static const char *json_field(ctx *c, const char *name) {
    for (int i = 0; i < c->nbf; i++) if (!strcmp(c->bfn[i], name)) return c->bfv[i];
    const char *v = json_field_in(c, c->body, name);
    if (v) {
        if (c->nbf >= c->cbf) {
            int nc = c->cbf ? c->cbf * 2 : 16; const char **a = realloc(c->bfn, sizeof *a * (size_t)nc), **b = realloc(c->bfv, sizeof *b * (size_t)nc);
            if (a) c->bfn = a;
            if (b) c->bfv = b;
            if (!a || !b) { c->failed = 1; return v; }
            c->cbf = nc;
        }
        c->bfn[c->nbf] = name; c->bfv[c->nbf++] = v;
    }
    return v;
}
static void op_v_body_field(ctx *c) { push(c, json_field(c, unesc(c, take_str(c)))); }

static int numeric(const char *s, double *d) {          /* a plain decimal: 18, -3, 2.5 (no spaces, exponent, hex, inf, nan) */
    const char *p = s;
    if (!p || !*p) return 0;
    if (*p == '-') p++;
    if (!isdigit((unsigned char)*p)) return 0;
    while (isdigit((unsigned char)*p)) p++;
    if (*p == '.') { p++; if (!isdigit((unsigned char)*p)) return 0; while (isdigit((unsigned char)*p)) p++; }
    if (*p) return 0;
    *d = strtod(s, NULL); return 1;
}
static void op_c_missing(ctx *c) { c->flag = pop(c) == NULL; }
static void op_c_empty(ctx *c) { const char *v = pop(c); c->flag = v && !*v; }
static void op_c_equal(ctx *c) { const char *b = pop(c), *a = pop(c); c->flag = a && b && !strcmp(a, b); }
static void op_c_not_equal(ctx *c) { const char *b = pop(c), *a = pop(c); c->flag = !(a && b && !strcmp(a, b)); }
static void op_c_more(ctx *c) { const char *b = pop(c), *a = pop(c); double x, y; c->flag = numeric(a, &x) && numeric(b, &y) && x > y; }
static void op_c_less(ctx *c) { const char *b = pop(c), *a = pop(c); double x, y; c->flag = numeric(a, &x) && numeric(b, &y) && x < y; }
static void op_c_contains(ctx *c) { const char *b = pop(c), *a = pop(c); c->flag = a && b && strstr(a, b) != NULL; }
/* 0.2 chain: fold the join kept by the last c_and_next / c_or_next into the flag (the test that came after it) */
static void fold_join(ctx *c) {
    if (c->pend_kind) c->flag = c->pend_kind == 1 ? (c->pend_flag && c->flag) : (c->pend_flag || c->flag);
    c->pend_kind = 0;
}
static void op_if_then(ctx *c) {
    const unit *k = take_kid(c);
    fold_join(c);
    c->f->last_if = c->flag;
    if (c->flag && !c->replied) run_unit(c, k);
}
static void op_otherwise_then(ctx *c) {
    const unit *k = take_kid(c);
    if (!c->f->last_if && !c->replied) run_unit(c, k);
}
static void op_must_have_field(ctx *c) {
    const char *n = unesc(c, take_str(c));
    if (c->replied || json_field(c, n)) return;
    char *msg = malloc(strlen(n) + 32); sprintf(msg, "missing field: %s", n);
    c->status = 400; finish(c, msg, "text/plain; charset=utf-8"); free(msg);
}

/* ---- ops of later milestones: say which one and stop (never silently wrong) */
/* ---- M4: before rules, the error handler, log */
static struct before { const char *path; const unit *handler; } *befores;   /* path NULL = every request; at most NENO_MAX_BEFORES */
static int nbefores, bcap;
static int before_room(void) {       /* a before rule is often an access check: if one cannot be kept the program does not start */
    if (nbefores >= set_max_befores) { fprintf(stderr, "neno: this program has more than NENO_MAX_BEFORES (%ld) before rules; raise NENO_MAX_BEFORES, it will not start without all of them\n", set_max_befores); _exit(76); }
    if (nbefores == bcap) {
        struct before *g = realloc(befores, sizeof *g * (size_t)(bcap ? bcap * 2 : 16));
        if (!g) { fprintf(stderr, "neno: out of memory registering a before rule\n"); _exit(75); }
        befores = g; bcap = bcap ? bcap * 2 : 16;
    }
    return 1;
}
static const unit *error_handler;
static void op_d_before_all(ctx *c) { if (before_room()) { befores[nbefores].path = NULL; befores[nbefores++].handler = take_kid(c); } }
static void op_d_before_path(ctx *c) {
    const char *p = take_str(c);
    if (before_room()) { befores[nbefores].path = p; befores[nbefores++].handler = take_kid(c); }
}
static void op_d_on_error(ctx *c) { error_handler = take_kid(c); }
static void op_log_pop(ctx *c) { const char *v = pop(c); printf("%s\n", v ? v : ""); fflush(stdout); }
/* a before path covers that path and everything below it ("/secret" covers "/secret" and "/secret/x", not "/secretive") */
static int under(const char *pat, const char *path) {
    size_t n = strlen(pat);
    while (n > 1 && pat[n - 1] == '/') n--;
    if (n == 1 && pat[0] == '/') return 1;
    return !strncmp(pat, path, n) && (path[n] == 0 || path[n] == '/');
}

#include "m3.inc"
#include "m5.inc"
#include "m6.inc"
#include "loop.inc"

#define X(name) static void unimpl_##name(ctx *c) { (void)c; fprintf(stderr, "neno runtime: op '" #name "' is not implemented in this runtime\n"); _exit(70); }
NENO_OPS(X)
#undef X

/* ---- request handling */
static int match(const char *pat, const char *path, ctx *c) {
    c->nparams = 0;
    while (*pat && *path) {
        if (*pat == ':') {
            if (c->nparams >= set_max_params) return 0;      /* a route with more than NENO_MAX_PARAMS (32) parameters never matches */
            if (c->nparams == c->pcap) {
                int nc = c->pcap ? c->pcap * 2 : 8;
                void *g = realloc(c->params, sizeof *c->params * (size_t)nc);
                if (!g) return 0;
                c->params = g; c->pcap = nc;
            }
            pat++; c->params[c->nparams].name = pat;
            while (*pat && *pat != '/') pat++;
            c->params[c->nparams].nl = (size_t)(pat - c->params[c->nparams].name);
            c->params[c->nparams].vp = path;
            while (*path && *path != '/') path++;
            c->params[c->nparams].vl = (size_t)(path - c->params[c->nparams].vp);
            c->nparams++;
        } else if (*pat++ != *path++) return 0;
    }
    return !*pat && !*path;
}

static int read_request(int fd, ctx *c) {
    static char *buf; static size_t bufsz;      /* the header buffer, allocated once at NENO_MAX_HEADER_BYTES */
    if (!buf) { bufsz = (size_t)set_max_header_bytes; buf = malloc(bufsz); if (!buf) { fprintf(stderr, "neno: out of memory for the header buffer\n"); _exit(75); } }
    size_t have = 0; char *end = NULL;
    while (!(end = memmem(buf, have, "\r\n\r\n", 4))) {
        if (have == bufsz - 1) return -2;       /* the header block is over NENO_MAX_HEADER_BYTES (16 KB) */
        if (!arm_timeout(fd, SO_RCVTIMEO, read_deadline)) return -7;
        ssize_t r = read(fd, buf + have, bufsz - 1 - have);
        if (r <= 0) return have && errno != EINTR && (errno == EAGAIN || errno == EWOULDBLOCK) ? -7 : -1;
        have += (size_t)r;
    }
    buf[have] = 0;
    *end = 0;
    char *line = buf, *nl = strstr(buf, "\r\n");
    if (nl) *nl = 0;
    char scan[48]; snprintf(scan, sizeof scan, "%%15s %%%lds", set_max_url - 1);
    if (sscanf(line, scan, c->method, c->target) != 2) return -1;
    if (strlen(c->target) >= (size_t)set_max_url - 1) return -4;       /* cut by the scan above: say 414, do not route a shortened path */
    c->query = strchr(c->target, '?');
    if (c->query) *c->query++ = 0;
    size_t clen = 0; int seen_clen = 0;
    for (char *h = nl ? nl + 2 : NULL; h && *h;) {
        char *e = strstr(h, "\r\n"); if (e) *e = 0;
        char *colon = strchr(h, ':');
        if (colon) {
            *colon = 0; char *v = colon + 1; while (*v == ' ') v++;
            for (char *p = h; *p; p++) if ((unsigned char)*p <= ' ' || *p == 0x7f) return -8;   /* space before the colon, or a folded line: proxies read these differently (smuggling) */
            for (char *p = h; *p; p++) *p = (char)tolower((unsigned char)*p);
            if (c->nhdrs >= set_max_headers) return -2;          /* more than NENO_MAX_HEADERS (128) headers: 431, never ignore the later ones */
            if (c->nhdrs == c->hcap) {
                int nc = c->hcap ? c->hcap * 2 : 32;
                void *g = realloc(c->hdrs, sizeof *c->hdrs * (size_t)nc);
                if (!g) return -2;
                c->hdrs = g; c->hcap = nc;
            }
            if (!strcmp(h, "transfer-encoding")) { for (char *p = v; *p; p++) *p = (char)tolower((unsigned char)*p); if (strstr(v, "chunked")) return -5; }
            c->hdrs[c->nhdrs].name = h; c->hdrs[c->nhdrs++].value = v;
            if (!strcmp(h, "content-length")) {
                if (seen_clen) return -8;                                 /* two Content-Length headers: refused, not "last one wins" */
                seen_clen = 1;
                size_t vl = strlen(v); while (vl && (v[vl - 1] == ' ' || v[vl - 1] == '\t')) vl--;
                if (!vl) return -8;
                for (size_t q = 0; q < vl; q++) if (v[q] < '0' || v[q] > '9') return -8;
                if (vl > 18) return -6;
                clen = (size_t)strtoul(v, NULL, 10);
            }
        }
        h = e ? e + 2 : NULL;
    }
    size_t got = have - (size_t)(end + 4 - buf);
    if (clen > (size_t)set_max_body) return -6;
    c->body = malloc(clen + 1);
    memcpy(c->body, end + 4, got > clen ? clen : got);
    while (got < clen) {
        if (!arm_timeout(fd, SO_RCVTIMEO, read_deadline)) return -7;
        ssize_t r = read(fd, c->body + got, clen - got);
        if (r < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) return -7;
        if (r <= 0) return -1;
        got += (size_t)r;
    }
    c->body[clen] = 0; c->bodylen = clen;
    return 0;
}

static int logging;     /* --log: one line per request on standard output */

static void reject(ctx *c, int why) {
    switch (why) {
    case -2: c->status = 431; finish(c, "the request headers are too large or too many", "text/plain; charset=utf-8"); break;
    case -4: c->status = 414; finish(c, "the request path is too long", "text/plain; charset=utf-8"); break;
    case -7: c->status = 408; finish(c, "the request took too long to arrive", "text/plain; charset=utf-8"); break;
    case -8: c->status = 400; finish(c, "the request headers are not valid (a repeated or malformed Content-Length, or a bad header name)", "text/plain; charset=utf-8"); break;
    case -5: c->status = 501; finish(c, "chunked request bodies are not supported; send a Content-Length", "text/plain; charset=utf-8"); break;
    case -6: {
        char m[96]; snprintf(m, sizeof m, "the request body is over %ld bytes", set_max_body);
        c->status = 413; finish(c, m, "text/plain; charset=utf-8"); break; }
    default: break;                              /* -1: not an HTTP request or the connection broke: nothing to answer */
    }
}

static int serve_one(int fd, const char *addr) {      /* -> 1 when the connection was taken over (the caller must not close it) */
    ctx *c = ctx_new();
    c->fd = fd; snprintf(c->caddr, sizeof c->caddr, "%s", addr);
    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    const char *matched = NULL;
    read_deadline = mono_now() + (double)set_request_secs;
    int rr = read_request(fd, c);
    copy_globals(c);
    if (rr != 0) reject(c, rr);
    if (rr == 0) {
        for (int i = 0; i < nbefores && !c->replied; i++)
            if (!befores[i].path || under(befores[i].path, c->target)) run_unit(c, befores[i].handler);
        for (int i = 0; i < nroutes && !c->replied; i++)
            if (!strcmp(routes[i].method, c->method) && match(routes[i].path, c->target, c)) { matched = routes[i].path; run_unit(c, routes[i].handler); }
        if (!c->replied && !matched && !strcmp(c->method, "OPTIONS") && *cors_origin) { c->status = 204; finish(c, "", "text/plain"); }
        if (!c->replied && !matched && try_files(c)) matched = "(file)";
        if (!c->replied && !matched) try_405(c);
        if (c->failed && !c->replied) {                 /* a handler failed (M3 storage errors set the flag) */
            if (c->taken) shutdown(c->fd, SHUT_RDWR);     /* 0.2 loop: the program has the connection, the core cannot answer 500; the end of the stream tells the client */
            c->status = 0; c->nv = 0; c->flag = 0; c->pend_kind = 0;
            if (error_handler) run_unit(c, error_handler);
            if (!c->replied) { c->status = 500; finish(c, "internal error", "text/plain; charset=utf-8"); }
        }
        if (!c->replied) { c->status = 404; finish(c, "not found", "text/plain; charset=utf-8"); }
    }
    if (logging) {
        clock_gettime(CLOCK_MONOTONIC, &t1);
        long us = (t1.tv_sec - t0.tv_sec) * 1000000L + (t1.tv_nsec - t0.tv_nsec) / 1000L;
        printf("%s %s -> %d  route %s  %ld us\n", c->method, c->target, c->status, matched ? matched : "(none)", us);
        fflush(stdout);
    }
    int was_taken = c->taken;
    ctx_free(c);
    return was_taken;
}

int main(int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--log")) logging = 1;
        else if (!strcmp(argv[i], "--")) { prog_argc = argc - i - 1; prog_argv = argv + i + 1; break; }      /* 0.1.1: what follows is for `the argument N` */
        else { fprintf(stderr, "usage: %s [--log]\n  --log  print one line per request: method path -> status, the matching route, microseconds\n", argv[0]); return 64; }
    }
    load_settings();
    load_settings_011();
    load_settings_loop();
    check_secret();
    signal(SIGPIPE, SIG_IGN);
#define X(name) optable[OP_##name] = unimpl_##name;
    NENO_OPS(X)
#undef X
    optable[OP_d_port] = op_d_port; optable[OP_d_route] = op_d_route; optable[OP_v_str] = op_v_str; optable[OP_v_num] = op_v_num;
    optable[OP_status] = op_status; optable[OP_reply_text] = op_reply_text; optable[OP_reply_empty] = op_reply_empty;
    optable[OP_header_set] = op_header_set;
    optable[OP_v_path] = op_v_path; optable[OP_v_query] = op_v_query; optable[OP_v_body_field] = op_v_body_field;
    optable[OP_v_body] = op_v_body; optable[OP_v_header] = op_v_header;
    optable[OP_c_missing] = op_c_missing; optable[OP_c_empty] = op_c_empty; optable[OP_c_equal] = op_c_equal;
    optable[OP_c_not_equal] = op_c_not_equal; optable[OP_c_more] = op_c_more; optable[OP_c_less] = op_c_less;
    optable[OP_c_contains] = op_c_contains; optable[OP_if_then] = op_if_then; optable[OP_otherwise_then] = op_otherwise_then;
    optable[OP_must_have_field] = op_must_have_field;
    optable[OP_d_before_all] = op_d_before_all; optable[OP_d_before_path] = op_d_before_path; optable[OP_d_on_error] = op_d_on_error;
    optable[OP_log_pop] = op_log_pop;
    optable[OP_d_table] = op_d_table; optable[OP_d_field] = op_d_field; optable[OP_v_held] = op_v_held; optable[OP_v_new] = op_v_new;
    optable[OP_v_it] = op_v_it; optable[OP_c_none] = op_c_none; optable[OP_reply_json] = op_reply_json;
    optable[OP_find_one_begin] = op_find_one_begin; optable[OP_find_one_end] = op_find_one_end; optable[OP_find_all] = op_find_all;
    optable[OP_find_all_begin] = op_find_all_begin; optable[OP_find_all_end] = op_find_all_end; optable[OP_add_to] = op_add_to;
    register_m5(); register_m6(); register_loop();
    optable[OP_update_begin] = op_update_begin; optable[OP_update_end] = op_update_end; optable[OP_remove_held] = op_remove_held;
    if (neno_abi_version != NENO_ABI_VERSION) { fprintf(stderr, "neno runtime: ABI version mismatch\n"); return 70; }
    ctx *boot = ctx_new();
    boot->held = realloc(boot->held, sizeof *boot->held * 4096); boot->maxheld = 4096; boot->fd = -1; boot_ctx = boot;     /* program level names live here (0.1.1) */
    for (long i = 0; i < neno_unit_count; i++) run_unit(boot, neno_units[i]);
    for (int i = 0; i < nstarts; i++) {         /* `when the program starts`: once, in order, after every declaration */
        boot->nv = 0; boot->replied = 0;
        task *st = task_new(K_START);        /* 0.2 loop: a start block is a task, so it can wait; the next block starts when it has ended */
        if (!st) { fprintf(stderr, "neno: out of memory for a task\n"); return 75; }
        st->c = boot; st->u = starts[i];
        sched_run(-1, st);
        if (boot->failed) { fflush(stdout); fprintf(stderr, "neno: a step of the program failed (see above)\n"); return 1; }
    }
    boot->nv = 0;
    if (!port && nstarts) { sched_run(-1, NULL); fflush(stdout); return 0; }      /* 0.2 loop: ends when the background tasks have ended too */
    if (!port) { fprintf(stderr, "neno: no 'serve on port' sentence\n"); return 72; }
    if (port < 1 || port > 65535) { fprintf(stderr, "neno: port %d is not between 1 and 65535\n", port); return 73; }
    int s = socket(AF_INET, SOCK_STREAM, 0), one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((unsigned short)port), .sin_addr.s_addr = htonl(INADDR_ANY) };
    inet_pton(AF_INET, set_bind, &a.sin_addr);       /* checked in load_settings */
    if (bind(s, (void *)&a, sizeof a) || listen(s, (int)set_backlog)) { perror("neno: bind"); return 71; }
    printf("neno: %d routes on port %d\n", nroutes, port); fflush(stdout);
    fcntl(s, F_SETFL, fcntl(s, F_GETFL, 0) | O_NONBLOCK);
    sched_run(s, NULL);                  /* 0.2 loop: accept, read and answer through the event loop (a request that never waits runs to its end at once, as before) */
    return 0;
}
