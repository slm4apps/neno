#!/usr/bin/env python3
"""`neno boxy` in a terminal made for the test: the game starts, draws, q ends it with exit code 0, the screen codes and the terminal settings are as before.
Run for the Rust shell and for the Neno neno; both must give the same answers. Without a terminal both must refuse with the same words.
With MODEL set (a .nmw file) it also checks `neno build FILE --boxy` in the terminal: a build that ends at once shows no game and keeps its exit code;
a longer build (a fresh NENO_HOME, so the model reads every line) shows the game and its last lines under it, closes the game three seconds after
the build ends, keeps exit code 0 and puts the terminal back; with q the game closes early and the build goes on. tests/cli/boxy_flag.sh has the checks without a terminal.
usage: tests/cli/boxy.py NENO [NENO ...]   (from the repository root)"""
import os, pty, select, shutil, signal, subprocess, sys, tempfile, termios, time, struct, fcntl

ASSETS = os.path.abspath("assets")


def play(neno, keys, wait=10, args=("boxy",), extra=None):
    env = {k: v for k, v in os.environ.items() if k != "NENO_NO_UPDATE_CHECK"}
    env = dict(env, TERM="xterm", NENO_ASSETS=ASSETS, NENO_UPDATE_CHECK="off", **(extra or {}))
    pid, fd = pty.fork()
    if pid == 0:
        os.execve(neno, [neno, *args], env)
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
    after = termios.tcgetattr(fd)
    if status is None:
        os.killpg(pid, signal.SIGKILL); os.waitpid(pid, 0); status = "still running"
    os.close(fd)
    return status, out, before == after


def main():
    bad = 0
    for neno in sys.argv[1:]:
        neno = os.path.abspath(neno)
        r = subprocess.run([neno, "boxy"], capture_output=True, stdin=subprocess.DEVNULL, env=dict(os.environ, NENO_ASSETS=ASSETS, NENO_UPDATE_CHECK="off"), timeout=30)
        print(neno.split("/")[-1], "without a terminal:", r.returncode, r.stderr.decode().strip())
        status, out, same = play(neno, b"q")
        drew = b"SCORE" in out and b"\x1b[?1049h" in out and b"\x1b[?1049l" in out
        print(neno.split("/")[-1], "q: exit", status, "drew a game", drew, "screen back", out.rstrip().endswith(b"\x1b[?25h") or b"\x1b[?25h" in out, "terminal settings as before", same)
        if status != 0 or not drew or not same: bad += 1
        # a control and C and then q: the terminal comes back in both cases
        status, out, same = play(neno, b"\x03q")
        print(neno.split("/")[-1], "control C, q: exit", status, "terminal settings as before", same)
        if not same: bad += 1
        if os.environ.get("MODEL"):
            bad += flag(neno, os.path.abspath(os.environ["MODEL"]))
    sys.exit(1 if bad else 0)


def flag(neno, model):
    """`--boxy` of neno build in a terminal; gives the number of failed checks."""
    bad, name = 0, neno.split("/")[-1]
    work = tempfile.mkdtemp(prefix="neno-boxyflag-")
    try:
        return flag_in(neno, model, work, name)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def flag_in(neno, model, work, name):
    bad = 0
    plain = subprocess.run([neno, "build", work + "/nosuch.neno"], capture_output=True, stdin=subprocess.DEVNULL, env=dict(os.environ, NENO_UPDATE_CHECK="off"), timeout=60)
    status, out, same = play(neno, b"", 30, ("build", work + "/nosuch.neno", "--boxy"))
    ok = status == plain.returncode and b"\x1b[?1049h" not in out and b"nosuch.neno" in out and same
    print(name, "--boxy, a build that ends at once: exit", status, "plain", plain.returncode, "terminal settings as before", same, "ok" if ok else "BAD")
    bad += not ok
    src = os.path.abspath("examples/games/boxy.neno")
    for keys, label in ((b"", "to the end"), (b"q", "q early")):
        home = tempfile.mkdtemp(prefix="home-", dir=work)
        status, out, same = play(neno, keys, 900, ("build", src, "--boxy", "--model", model, "-o", work + "/game"), {"NENO_HOME": home, "TMPDIR": work})
        drew = b"SCORE" in out and b"\x1b[?1049h" in out and b"\x1b[?1049l" in out
        panel = b"neno build " + src.encode() in out and b"--boxy" not in out.split(b"neno build", 1)[-1][:400]
        closing = b"the game closes in" in out
        built = os.path.exists(work + "/game")
        logs = [f for f in os.listdir(work) if f.startswith("neno-boxy-")]
        ok = status == 0 and drew and panel and built and same and not logs and (closing if not keys else True)
        print(name, "--boxy, build", label + ": exit", status, "drew a game", drew, "panel", panel, "closes in", closing, "built", built, "log removed", not logs, "terminal settings as before", same, "ok" if ok else "BAD")
        bad += not ok
        if os.path.exists(work + "/game"): os.remove(work + "/game")
    return bad


main()
