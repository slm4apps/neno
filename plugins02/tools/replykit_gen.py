"""Capture script for plugins02/reply.test.neno: builds a routed Neno program on the real runtime, sends every case as a raw HTTP request over a socket, reads the raw reply bytes
until the connection closes, and writes the test file with the C's answers as the expected values (percent-encoded: %HH is one byte). Usage: python3 -I gen.py OUT.test.neno [--check]"""
import json, os, re, socket, subprocess, sys, tempfile, time
from pathlib import Path
ROOT = Path(os.environ.get("NENO_ROOT", "."))
sys.path[:0] = [str(ROOT / "tools" / d) for d in ("assemble", "refc")]
import assemble, refc
PORT = 18731
STATUSES = [200, 201, 202, 204, 301, 302, 304, 400, 401, 403, 404, 405, 408, 409, 410, 413, 414, 422, 431, 500, 501, 418, 599, 100, 302]
SRC = 'there is a table notes with label, size\n\nwhen someone POSTs /json\n  reply with the body as JSON\n\nwhen someone POSTs /jsonin\n  reply with the body as JSON in "k"\n\n' \
      'when someone POSTs /jsons\n  reply 201 with the body as JSON\n\nwhen someone POSTs /nb204\n  reply 204\n\nwhen someone POSTs /nb304\n  reply 304 with the body\n\n' \
      'when someone POSTs /hdr\n  set the header "X-A" to "b c"\n  set the header "X-B" to "d"\n  reply 201 with the body\n\n' \
      'when someone POSTs /ct\n  set the header "content-type" to "text/html"\n  reply with the body\n\n' \
      'when someone POSTs /ct2\n  set the header "X-A" to "1"\n  set the header "CONTENT-TYPE" to "a/b"\n  set the header "X-B" to "2"\n  reply 404 with the body\n\n' \
      'when someone POSTs /err\n  reply 422 with the error "must be a number" for "age"\n\nwhen someone POSTs /notes\n  add it to notes\n  reply 201 with the new note as JSON\n\n' \
      'when someone GETs /notes\n  find all the rows in notes\n  reply with the rows as JSON\n\nwhen someone GETs /wrap\n  find all the rows in notes\n  reply with the rows as JSON in "list"\n\n' + \
      "".join(f"when someone POSTs /s{n}\n  reply {n} with the body\n\n" for n in sorted(set(STATUSES)))
PLAIN = set(b"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,:;_/{}[]()+*=-")
def enc(b): return "".join(chr(c) if c in PLAIN else "%%%02X" % c for c in b)
def raw(method, path, body=b""):
    for _ in range(80):
        try:
            s = socket.create_connection(("127.0.0.1", PORT), timeout=5)
            s.sendall(f"{method} {path} HTTP/1.1\r\nHost: x\r\nContent-Type: text/plain\r\nContent-Length: {len(body)}\r\nConnection: close\r\n\r\n".encode() + body)
            out = b""
            while True:
                d = s.recv(65536)
                if not d: break
                out += d
            s.close(); return out
        except OSError: time.sleep(0.1)
    raise SystemExit("no answer from the program")
def bodyof(r): return r.split(b"\r\n\r\n", 1)[1]
LONG = (b'a"b\\c\n\r\t\x01\x1f\x7f\xc3\xa9\xff ' * 12)
JSON_IN = [b"", b"hello", b"hello world", b'say "hi"', b"back\\slash", b"line1\nline2", b"cr\rtab\tend", b"\x01\x02\x08\x0b\x0c\x0e\x1f", b"del\x7fdel", b"caf\xc3\xa9", b"\xe2\x82\xac\xf0\x9f\x98\x80", b"bad\xff\xfe\x80\xc0",
           b"18", b"-3", b"2.5", b"007", b"1e5", b"+5", b".5", b"5.", b"0x1F", b"0x", b"0x.8", b"0x1p3", b"0x1.8P-2", b"0X1f", b"0xg", b"inf", b"-inf", b"+Inf", b"Infinity", b"infinity ", b"INF", b"infx", b"nan", b"NaN", b"-nan", b"nan(abc)", b"nan(abc",
           b"nan()", b"nanx", b"  42", b" 42", b"42 ", b"\t7", b"\n7", b"42\n", b"1e", b"1e+", b"1e+5", b"1.5e3", b"1E-3", b"--1", b"-", b"+", b".", b"- 1", b"1,5", b"true", b"false", b"null", b"TRUE", b"12abc", b"0.1e-2", b"1_000", b"\xd9\xa1", b".e5", b"-.5", b"1..2", b"1.2.3", b"0", b"-0", b"00.00", b"   ", b"1e5e5", b"123456789012345678901234567890", LONG]
JSONIN = [b"", b"hello", b"18", b"-3", b"2.5", b"007", b"1e5", b"+5", b".5", b"5.", b"-.5", b"true", b"false", b"null", b"True", b"0x1F", b"inf", b"nan", b"-0", b"1.2.3", b"  4", b'q"q', b"a\nb", LONG]
cases = []   # (kind, name, args..., want bytes)
def add(*a): cases.append(a)
def main():
    out = Path(sys.argv[1]); work = Path(tempfile.mkdtemp(prefix="reply-gen-"))
    blocks = refc.compile_source(f"serve on port {PORT}\n\n") + refc.compile_source(SRC)
    app = assemble.assemble([b.unit for b in blocks], work / "app")
    p = subprocess.Popen([str(app)], env=dict(os.environ, NENO_DB=":memory:", NENO_PORT=str(PORT)), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for i, b in enumerate(JSON_IN):
            r = raw("POST", "/json", b); add("json", f"json {i}", b, bodyof(r))
        for i, b in enumerate(JSONIN):
            r = raw("POST", "/jsonin", b); add("jsonin", f"json in {i}", b, bodyof(r))
        for n in sorted(set(STATUSES)):
            for j, b in enumerate([b"hi", b"", b"a\r\nb"]):
                add("bytes", f"text {n} {j}", n, "text/plain; charset=utf-8", b, b"", raw("POST", f"/s{n}", b))
        add("bytes", "nobody 204 bare", 204, "text/plain; charset=utf-8", None, b"", raw("POST", "/nb204"))
        add("bytes", "nobody 304 body", 304, "text/plain; charset=utf-8", b"data", b"", raw("POST", "/nb304", b"data"))
        add("bytes", "json 201", 201, "application/json", b'"x"', b"", raw("POST", "/jsons", b"x"))
        add("bytes", "json 201 number", 201, "application/json", b"12", b"", raw("POST", "/jsons", b"12"))
        add("bytes", "headers", 201, "text/plain; charset=utf-8", b"body", b"X-A: b c\r\nX-B: d\r\n", raw("POST", "/hdr", b"body"))
        add("bytes", "own type", 200, "text/plain; charset=utf-8", b"<p>", b"content-type: text/html\r\n", raw("POST", "/ct", b"<p>"))
        add("bytes", "own type middle", 404, "text/plain; charset=utf-8", b"nf", b"X-A: 1\r\nCONTENT-TYPE: a/b\r\nX-B: 2\r\n", raw("POST", "/ct2", b"nf"))
        add("bytes", "status zero", 0, "text/plain; charset=utf-8", b"z", b"", raw("POST", "/s200", b"z"))
        r = raw("POST", "/err"); add("error", "error 1", "must be a number", "age", bodyof(r))
        raw("POST", "/notes", json.dumps({"label": 'say "hi"\n', "size": "5"}).encode()); raw("POST", "/notes", json.dumps({"label": "b", "size": "7"}).encode())
        add("rows", "rows", bodyof(raw("GET", "/notes")), bodyof(raw("GET", "/wrap")))
        add("reason", "reason", [(n, re.match(rb"HTTP/1.1 \d+ ([^\r]*)", raw("POST", f"/s{n}", b"x"))[1]) for n in sorted(set(STATUSES))])
    finally:
        p.kill(); p.wait()
    L = ["# Test of the reply plugin. The expected values were captured from the real C runtime (reply bytes read from a socket, see the capture script described in the report);",
         "# %HH in a text below is one byte (a text cannot hold a quote, a backslash, a new line or a byte above 127). Every result is compared and an ok or bad line is printed;",
         "# the stand in program (no plugin, see CHECKS in run.py) prints ok for every case, so the plugin must print exactly the same ok lines and nothing else.",
         "use the reply plugin", "",
         'define "same" taking name, got and want', "  if the got is the want", '    join "ok " and the name as line', "    log the line", "  otherwise", '    join "bad " and the name as line',
         "    log the line", "    log the got", "  give back 1", "",
         'define "hexval" taking c', "  if the c is more than 96", "    calculate the c minus 87 as v", "    give back the v",
         "  if the c is more than 64", "    calculate the c minus 55 as v", "    give back the v", "  calculate the c minus 48 as v", "  give back the v", "",
         '# mk: the bytes of a text where %HH stands for one byte', 'define "mk" taking src', "  remember the length of the src as len", "  remember 0 as pct",
         "  if the len is more than 0", "    calculate the len minus 1 as last", "    for each i from 0 to the last", "      if the byte at the i of src is 37, calculate the pct plus 1 as pct",
         "  calculate the pct times 2 as drop", "  calculate the len minus the drop as size", "  make a buffer of the size bytes as out", "  remember 0 as i", "  remember 0 as o",
         "  repeat while the i is less than the len", "    remember the byte at the i of src as c", "    if the c is 37", "      calculate the i plus 1 as i1", "      calculate the i plus 2 as i2",
         '      do "hexval" with the byte at the i1 of src as hi', '      do "hexval" with the byte at the i2 of src as lo', "      calculate the hi times 16 as c", "      calculate the c plus the lo as c",
         "      calculate the i plus 2 as i", "    put the byte the c at the o of out", "    calculate the o plus 1 as o", "    calculate the i plus 1 as i", "  give back the out", "",
         "# a text from mk", 'define "txt" taking src', '  do "mk" with the src as m', '  join "" and the m as t', "  give back the t", "", "when the program starts"]
    def T(var, b):
        L.append(f'  do "txt" with "{enc(b)}" as {var}')
    k = 0
    for c in cases:
        k += 1
        kind, name = c[0], c[1] if len(c) > 1 else ""
        if kind == "json":
            T("i", c[2]); T("w", c[3])
            if c[2] == b"":
                L.append("  remember the unset as i"); 
            L.append('  do "reply.json" with the i as g'); L.append(f'  do "same" with "{name}", the g and the w as r')
        elif kind == "jsonin":
            T("i", c[2]); T("w", c[3])
            if c[2] == b"": L.append("  remember the unset as i")
            L.append('  do "reply.member" with "", "k" and the i as g'); L.append('  do "reply.object" with the g as g')
            L.append(f'  do "same" with "{name}", the g and the w as r')
        elif kind == "bytes":
            n, ct, body, extra, want = c[2], c[3], c[4], c[5], c[6]
            T("w", want); T("x", extra)
            if body is None: L.append("  remember the unset as i")
            else: T("i", body)
            L.append(f'  do "reply.bytes" with {n}, "{ct}", the i and the x as g'); L.append(f'  do "same" with "{name}", the g and the w as r')
        elif kind == "error":
            T("w", c[4]); L.append(f'  do "reply.error" with "{c[2]}" and "{c[3]}" as g'); L.append(f'  do "same" with "{name}", the g and the w as r')
        elif kind == "rows":
            # two notes: id 1 label say "hi"<nl> size "5"; id 2 label b size "7" (size is a text column: a string; id is a number)
            T("w", c[2]); T("w2", c[3]); T("l1", b'say "hi"\n'); T("s1", b"5"); T("l2", b"b"); T("s2", b"7")
            for n, (lab, sz) in enumerate([("l1", "s1"), ("l2", "s2")], 1):
                L += [f'  do "reply.string" with the {sz} as q{n}', f'  join "" and the q{n} as qs{n}', f'  do "reply.member" with "", "id" and {n} as m{n}', f'  do "reply.member" with the m{n}, "label" and the {lab} as m{n}',
                      f'  do "reply.raw member" with the m{n}, "size" and the qs{n} as m{n}', f'  do "reply.object" with the m{n} as o{n}']
            L += ['  do "reply.raw item" with "", the o1 as li', '  do "reply.raw item" with the li, the o2 as li', '  do "reply.list" with the li as g', '  do "same" with "rows list", the g and the w as r',
                  '  do "reply.raw member" with "", "list" and the g as wm', '  do "reply.object" with the wm as g2', '  do "same" with "rows wrapped in a name", the g2 and the w2 as r']
        elif kind == "reason":
            for n, why in c[2]:
                L.append(f'  do "reply.reason" with {n} as g'); L.append(f'  do "same" with "reason {n}", the g and "{why.decode()}" as r')
    out.write_text("\n".join(L) + "\n")
    print(len(cases), "cases,", len(L), "lines")
main()
