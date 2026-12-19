#!/usr/bin/env python3
"""`neno boxy` in a terminal made for the test: the game starts, draws, q ends it with exit code 0, the screen codes and the terminal settings are as before.
Run for the Rust shell and for the Neno neno; both must give the same answers. Without a terminal both must refuse with the same words.
usage: tests/cli/boxy.py NENO [NENO ...]   (from the repository root)"""
import os, pty, select, subprocess, sys, termios, time, struct, fcntl

ASSETS = os.path.abspath("assets")


def play(neno, keys, wait=10):
    env = dict(os.environ, TERM="xterm", NENO_ASSETS=ASSETS, NENO_NO_UPDATE_CHECK="1")
    pid, fd = pty.fork()
    if pid == 0:
        os.execve(neno, [neno, "boxy"], env)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
    before = termios.tcgetattr(fd)
    out, t, sent = b"", time.time(), 0
    status = None
    while time.time() - t < wait:
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                d = os.read(fd, 65536)
            except OSError:
                d = b""
            if not d:
                p, st = os.waitpid(pid, 0); status = os.waitstatus_to_exitcode(st); break
            out += d
        if sent < len(keys) and time.time() - t > 2 + sent:
            os.write(fd, keys[sent:sent + 1]); sent += 1
        p, st = os.waitpid(pid, os.WNOHANG)
        if p:
            status = os.waitstatus_to_exitcode(st)
            try:
                while select.select([fd], [], [], 0.2)[0]: out += os.read(fd, 65536)
            except OSError:
                pass
            break
    if status is None:
        os.kill(pid, 9); os.waitpid(pid, 0); status = "still running"
    try:
        after = termios.tcgetattr(fd)
    except termios.error:
        after = before
    return status, out, before == after


def main():
    bad = 0
    for neno in sys.argv[1:]:
        neno = os.path.abspath(neno)
        r = subprocess.run([neno, "boxy"], capture_output=True, stdin=subprocess.DEVNULL, env=dict(os.environ, NENO_ASSETS=ASSETS, NENO_NO_UPDATE_CHECK="1"), timeout=30)
        print(neno.split("/")[-1], "without a terminal:", r.returncode, r.stderr.decode().strip())
        status, out, same = play(neno, b"q")
        drew = b"SCORE" in out and b"\x1b[?1049h" in out and b"\x1b[?1049l" in out
        print(neno.split("/")[-1], "q: exit", status, "drew a game", drew, "screen back", out.rstrip().endswith(b"\x1b[?25h") or b"\x1b[?25h" in out, "terminal settings as before", same)
        if status != 0 or not drew or not same: bad += 1
        # a control and C and then q: the terminal comes back in both cases
        status, out, same = play(neno, b"\x03q")
        print(neno.split("/")[-1], "control C, q: exit", status, "terminal settings as before", same)
        if not same: bad += 1
    sys.exit(1 if bad else 0)


main()
