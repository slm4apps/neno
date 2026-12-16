/* nonet: run a command with a seccomp filter that forbids starting outbound traffic.
 *   nonet CMD [ARGS...]
 * Denied (EPERM): connect, sendmsg, sendmmsg, sendto with a destination address, io_uring_*.
 * socket() only for AF_UNIX, AF_INET, AF_INET6. A program can still bind, listen, accept and
 * reply on accepted connections; it cannot connect out. Rootless: used because this host
 * (Ubuntu 24.04, AppArmor) gives bwrap no CAP_NET_ADMIN, so a private network namespace has no
 * loopback. Built natively (x86_64 or aarch64) with plain gcc, no libseccomp. */
#include <errno.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <stddef.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>
#if defined(__x86_64__)
#define ARCH AUDIT_ARCH_X86_64
#elif defined(__aarch64__)
#define ARCH AUDIT_ARCH_AARCH64
#else
#error unsupported arch
#endif
#define LD(off) BPF_STMT(BPF_LD | BPF_W | BPF_ABS, off)
#define RET(v) BPF_STMT(BPF_RET | BPF_K, v)
#define JEQ(k, jt, jf) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, k, jt, jf)
#define ARG(n, hi) (offsetof(struct seccomp_data, args) + 8 * (n) + (hi) * 4)
int main(int argc, char **argv) {
  if (argc < 2) { fprintf(stderr, "usage: nonet CMD [ARGS...]\n"); return 2; }
  struct sock_filter f[] = {
    /* 0 */ LD(offsetof(struct seccomp_data, arch)),
    /* 1 */ JEQ(ARCH, 0, 20),                      /* wrong arch -> KILL (22) */
    /* 2 */ LD(offsetof(struct seccomp_data, nr)),
    /* 3 */ BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, 0x40000000, 18, 0), /* x32 ABI -> KILL */
    /* 4 */ JEQ(__NR_connect, 12, 0),              /* -> DENY (17) */
    /* 5 */ JEQ(__NR_sendmsg, 11, 0),
    /* 6 */ JEQ(__NR_sendmmsg, 10, 0),
    /* 7 */ JEQ(__NR_io_uring_setup, 9, 0),
    /* 8 */ JEQ(__NR_io_uring_enter, 8, 0),
    /* 9 */ JEQ(__NR_io_uring_register, 7, 0),
    /* 10 */ JEQ(__NR_socket, 2, 0),               /* -> SOCK (13) */
    /* 11 */ JEQ(__NR_sendto, 6, 0),               /* -> SEND (18) */
    /* 12 */ RET(SECCOMP_RET_ALLOW),
    /* 13 */ LD(ARG(0, 0)),                        /* SOCK: domain */
    /* 14 */ JEQ(1, 8, 0),                         /* AF_UNIX -> ALLOW (23) */
    /* 15 */ JEQ(2, 7, 0),                         /* AF_INET */
    /* 16 */ JEQ(10, 6, 0),                        /* AF_INET6 */
    /* 17 */ RET(SECCOMP_RET_ERRNO | EPERM),       /* DENY */
    /* 18 */ LD(ARG(4, 0)),                        /* SEND: dest address pointer, low word */
    /* 19 */ JEQ(0, 0, 4),                         /* nonzero -> DENY2 (24) */
    /* 20 */ LD(ARG(4, 1)),                        /* high word */
    /* 21 */ JEQ(0, 1, 2),                         /* zero -> ALLOW (23), else DENY2 */
    /* 22 */ RET(SECCOMP_RET_KILL_PROCESS),
    /* 23 */ RET(SECCOMP_RET_ALLOW),
    /* 24 */ RET(SECCOMP_RET_ERRNO | EPERM),
  };
  struct sock_fprog p = {.len = sizeof f / sizeof f[0], .filter = f};
  if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) || prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &p)) {
    perror("nonet: seccomp"); return 126;
  }
  execvp(argv[1], argv + 1);
  perror("nonet: exec"); return 127;
}
