#!/usr/bin/env python3
"""Share Antigravity quota from a VPS with the QuotaLens app.

This never runs Antigravity or touches its sign-in. `save` stores the quota
numbers that Antigravity's own output pipes in, and `serve` shares that file.
"""
import argparse
import datetime
import hmac
import http.server
import json
import os
import pathlib
import secrets
import sys
import tempfile

HOME = pathlib.Path(os.environ.get("QUOTALENS_HOME", "~/.quotalens")).expanduser()


def write(name, text):
    HOME.mkdir(mode=0o700, parents=True, exist_ok=True)
    # mkstemp files are private to this user; replace() keeps readers safe.
    handle, path = tempfile.mkstemp(dir=str(HOME))
    with os.fdopen(handle, "w", encoding="utf-8") as file:
        file.write(text)
    os.replace(path, str(HOME / name))


def token():
    try:
        return (HOME / "token").read_text("utf-8").strip()
    except FileNotFoundError:
        write("token", secrets.token_urlsafe(32))
        return token()


def buckets(payload):
    """Quota by bucket from a status line payload or `agy usage --json`."""
    found = payload.get("quota")
    if not isinstance(found, dict):
        groups = payload["command"]["data"]["groups"]
        found = {item["id"]: item for group in groups for item in group["buckets"]}
    result = {}
    for key, item in found.items():
        left = item.get("remaining_fraction")
        if item.get("disabled") is True or type(left) not in (int, float) or not 0 <= left <= 1:
            continue
        result[key] = {"remaining": left}
        if isinstance(item.get("reset_time"), str):
            result[key]["resetsAt"] = item["reset_time"]
    return result


def save(stream):
    try:
        payload = json.load(stream)
        found = buckets(payload)
    except (ValueError, KeyError, TypeError, AttributeError):
        found = {}
    if not found:
        return "QuotaLens: no quota in this output"
    plan = payload.get("plan_tier")
    write("quota.json", json.dumps({
        "capturedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "plan": plan if isinstance(plan, str) else None,
        "buckets": found,
    }))
    return "QuotaLens: " + " · ".join(
        "{} {:.0f}%".format(key, item["remaining"] * 100) for key, item in sorted(found.items()))


class Handler(http.server.BaseHTTPRequestHandler):
    timeout = 10

    def do_GET(self):
        given = self.headers.get("Authorization", "").encode("utf-8", "replace")
        if not hmac.compare_digest(given, ("Bearer " + token()).encode()):
            return self.reply(401, b"{}")
        if self.path != "/quota":
            return self.reply(404, b"{}")
        try:
            self.reply(200, (HOME / "quota.json").read_bytes())
        except FileNotFoundError:
            self.reply(204, b"")

    def reply(self, status, body):
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="mode")
    commands.required = True
    commands.add_parser("save", help="store quota piped in from Antigravity")
    serve = commands.add_parser("serve", help="share the saved quota on localhost")
    serve.add_argument("--port", type=int, default=8787)
    link = commands.add_parser("link", help="print the link to paste into the app")
    link.add_argument("url", help="public address, such as https://quota.example.com")
    link.add_argument("--new", action="store_true", help="replace the old token first")
    args = parser.parse_args()
    if args.mode == "save":
        for stream in (sys.stdin, sys.stdout):
            stream.reconfigure(encoding="utf-8")
        print(save(sys.stdin))
    elif args.mode == "serve":
        token()
        # HTTPS is added by the proxy in front, so stay off the public network.
        http.server.ThreadingHTTPServer(("127.0.0.1", args.port), Handler).serve_forever()
    else:
        if not args.url.startswith("https://"):
            parser.error("the address must start with https://")
        if args.new:
            write("token", secrets.token_urlsafe(32))
        print(args.url.rstrip("/") + "#" + token())


if __name__ == "__main__":
    main()
