#!/usr/bin/env python3
"""Fill a running showcase app with the same sample data the in-app buttons use.

    python3 seed.py todo|notes|shortener|petstore http://localhost:8090

Only the standard library is used. Run it on an empty app: it adds, it never deletes.
"""
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

APPS = Path(__file__).resolve().parent / "src" / "apps"


def load(app, name):
    return json.loads((APPS / app / name).read_text())


def call(base, method, path, data=None, token=None):
    headers = {}
    body = None
    if data is not None:
        headers["Content-Type"] = "application/json"
        body = json.dumps(data).encode()
    if token:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(base + path, data=body, method=method, headers=headers)
    with urllib.request.urlopen(req, timeout=10) as res:
        raw = res.read().decode().strip()
    try:
        return json.loads(raw)
    except ValueError:
        return raw


def seed_todo(base):
    for item in reversed(load("todo", "sample.json")):
        t = call(base, "POST", "/api/todos", {"title": item["title"]})
        if item["done"]:
            call(base, "PUT", "/api/todos/%s" % t["id"], {"done": True})


def seed_notes(base):
    demo = load("notes", "demo.json")
    try:
        call(base, "POST", "/api/signup", {"email": demo["email"], "password": demo["password"]})
    except urllib.error.HTTPError:
        sys.exit("The demo account already exists: seed an empty app.")
    token = call(base, "POST", "/api/login", {"email": demo["email"], "password": demo["password"]})
    token = token.strip('"') if isinstance(token, str) else str(token)
    for n in reversed(demo["notes"]):
        call(base, "POST", "/api/notes", n, token)
    print("log in as %s / %s" % (demo["email"], demo["password"]))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def seed_shortener(base):
    opener = urllib.request.build_opener(NoRedirect)
    for item in reversed(load("shortener", "sample.json")):
        link = call(base, "POST", "/api/links", {"url": item["url"]})
        for _ in range(item["hits"]):
            try:
                opener.open(base + "/go/" + link["code"], timeout=10)
            except urllib.error.HTTPError:
                pass  # the redirect answer is the visit we wanted to count


def seed_petstore(base):
    for item in load("petstore", "sample.json"):
        call(base, "POST", "/api/pets", item)


SEEDERS = {"todo": seed_todo, "notes": seed_notes, "shortener": seed_shortener, "petstore": seed_petstore}

if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in SEEDERS:
        sys.exit("usage: seed.py %s BASE_URL" % "|".join(SEEDERS))
    SEEDERS[sys.argv[1]](sys.argv[2].rstrip("/"))
    print("seeded", sys.argv[1])
