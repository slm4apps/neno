"""Plays a Neno terminal program in this terminal, inside the emulator: it can read keys, write to the screen, wait and get random bytes, nothing else.
  play.py FILE.neno                                        play it
  play.py FILE.neno --keys "....  .." [--frames 5,40]      test: one character per read (a dot is no key), no waiting; prints the screens asked for"""
import os, select, sys, time, tempfile
from pathlib import Path
sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE)] + [str(HERE.parent / d) for d in ("assemble", "refc", "format", "grammar", "validate")]
import emu, serve_test
emu.SYSCALL_NAMES.update({29: "ioctl", 101: "nanosleep", 278: "getrandom"})


def play(text, keys=None, max_insns=3 * 10 ** 9):
    """keys: None plays in this terminal; else a function (screens so far) -> the next key, "" for no key, None to stop. Returns (result, screens, codes, waits in ms)"""
    serve_test.STAGE = list(dict.fromkeys(list(serve_test.STAGE) + ["terminal", "assembler"]))
    L, blob = serve_test.build(text, tempfile.mkdtemp(prefix="neno-play-"))
    shots, codes, waits = [], [], []
    left = bytearray()

    class Play(serve_test.Native):
        def sys_ioctl(self, fd, req, p, *_):
            if req == 21505: self._wr(p, bytes(36))
            if req == 21523:
                c, l = os.get_terminal_size(1) if keys is None and os.isatty(1) else (80, 24)
                self._wr(p, l.to_bytes(2, "little") + c.to_bytes(2, "little") + bytes(4))
            return 0

        def sys_read(self, fd, buf, count, *_):
            if fd != 0: return -9
            if keys is None:
                if not select.select([0], [], [], 0)[0]: return 0
                d = os.read(0, count); self._wr(buf, d); return len(d)
            if not left:                                  # an arrow key is three bytes: the rest stays for the next read, as in a terminal
                c = keys(shots)
                if c is None: return self.sys_exit(0)
                left.extend(c.encode())
            d = bytes(left[:count]); del left[:count]
            if d: self._wr(buf, d)
            return len(d)

        def sys_write(self, fd, buf, count, *_):
            d = self._rd(buf, count)
            if keys is None: os.write(1, d)
            else: (codes if d.startswith(b"\x1b") else shots).append(d.decode("latin-1"))
            return count

        def sys_nanosleep(self, req, rem, *_):
            b = self._rd(req, 16); ms = int.from_bytes(b[:8], "little") * 1000 + int.from_bytes(b[8:], "little") / 1e6
            if keys is None: time.sleep(min(ms / 1000, 2))
            else: waits.append(ms)
            return 0

        def sys_getrandom(self, buf, n, flags, *_): self._wr(buf, os.urandom(n)); return n

    e = Play(blob, L.phr.get("\0main", L.phr.get("\0start")), [], scratch=tempfile.mkdtemp(prefix="neno-play-"), max_insns=10 ** 15 if keys is None else max_insns, wall_s=86400 if keys is None else 60)
    old = r = None
    if keys is None and os.isatty(0):
        import termios, tty; old = termios.tcgetattr(0); tty.setcbreak(0)
    try: r = e.run()
    except KeyboardInterrupt: pass
    finally:
        if old: termios.tcsetattr(0, termios.TCSADRAIN, old); os.write(1, b"\x1b[?7h\x1b[?1049l\x1b[?25h")
    return r, shots, codes, waits


def main():
    args = sys.argv[1:]; opt = lambda n: args[args.index(n) + 1] if n in args else None
    if not args: sys.exit(__doc__)
    text = Path(args[0]).read_text()
    if opt("--keys") is None:
        r = play(text)[0]
        if r and r.fault: print("the program stopped with a fault:", r.fault)
        return
    q = list(opt("--keys")); r, shots, codes, waits = play(text, lambda s: q.pop(0).replace(".", "") if q else None)
    for i in [int(x) for x in (opt("--frames") or "1").split(",")]:
        if i <= len(shots): print(f"--- screen {i} of {len(shots)}\n" + shots[i - 1].rstrip("\n"))
    print(f"--- end: {r.reason}, fault {r.fault}, unknown calls {sorted(set(map(str, r.unknown_syscalls)))}, screens {len(shots)}, waits {len(waits)}; last screen:")
    print(shots[-1].rstrip("\n") if shots else "none")


if __name__ == "__main__": main()
