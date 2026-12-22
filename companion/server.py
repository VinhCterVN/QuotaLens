"""QuotaLens reference API. Bind to loopback behind a trusted TLS reverse proxy."""
import argparse
import collections
import datetime as dt
import hashlib
import http.server
import json
import math
import re
import secrets
import sqlite3
import threading
import time
import urllib.parse
from contextlib import closing

PROVIDERS = {
    "chatgpt": ("OpenAI ChatGPT and Codex", "codex"),
    "claude": ("Anthropic Claude and Claude Code", "claudeStatus"),
    "antigravity": ("Google Antigravity", "antigravityStatus"),
}
KINDS = {"subscription", "apiUsage", "rateLimit", "credits", "billing"}
SLUG = re.compile(r"[A-Za-z0-9_-]{1,100}$")
AUTH = re.compile(r"[A-Za-z0-9_-]{16,150}$")
PAGE = 150


def utc_now():
    return dt.datetime.now(dt.timezone.utc)


def stamp(value):
    if not isinstance(value, str) or len(value) > 40:
        raise ValueError("invalid timestamp")
    date = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    if date.tzinfo is None:
        raise ValueError("timestamp must include timezone")
    return date.astimezone(dt.timezone.utc).isoformat()


def string(value, limit=200):
    if not isinstance(value, str) or not value.strip() or len(value) > limit:
        raise ValueError("invalid text field")
    if any(ord(char) < 32 or ord(char) == 127 for char in value):
        raise ValueError("invalid text field")
    return value


def digest(secret):
    return hashlib.sha256(secret.encode()).hexdigest()


def normalize_snapshot(raw):
    if not isinstance(raw, dict):
        raise ValueError("snapshot must be an object")
    result = {key: string(raw.get(key)) for key in
              ("id", "providerId", "accountId", "bucketId", "label", "source", "kind")}
    provider = PROVIDERS.get(result["providerId"])
    if (not provider or provider[1] != result["source"] or result["kind"] not in KINDS
            or not SLUG.fullmatch(result["accountId"])):
        raise ValueError("unsupported snapshot identity")
    result["capturedAt"] = stamp(raw.get("capturedAt"))
    if dt.datetime.fromisoformat(result["capturedAt"]) > utc_now() + dt.timedelta(minutes=5):
        raise ValueError("capture time is in the future")
    if raw.get("resetsAt") is not None:
        result["resetsAt"] = stamp(raw["resetsAt"])
    for key in ("accountLabel", "subscriptionId", "plan", "model", "sharedGroup", "unit"):
        if raw.get(key) is not None:
            result[key] = string(raw[key])
    for key in ("usedPercent", "remainingPercent", "usedAmount", "remainingAmount", "totalAmount"):
        value = raw.get(key)
        if value is not None:
            limit = 100 if key.endswith("Percent") else 1e30
            if type(value) not in (int, float) or not math.isfinite(value) or not 0 <= value <= limit:
                raise ValueError("invalid measurement")
            result[key] = value
    if raw.get("windowSeconds") is not None:
        seconds = raw["windowSeconds"]
        if type(seconds) is not int or not 0 < seconds <= 315576000:
            raise ValueError("invalid window duration")
        result["windowSeconds"] = seconds
    for key in ("estimated", "disabled"):
        if key in raw:
            if type(raw[key]) is not bool:
                raise ValueError("invalid snapshot flag")
            result[key] = raw[key]
    result["syncedAt"] = utc_now().isoformat()
    return result


class Store:
    def __init__(self, path):
        self.path = path
        with closing(self.open()) as db:
            db.executescript("""
                PRAGMA journal_mode=WAL;
                CREATE TABLE IF NOT EXISTS owners (id TEXT PRIMARY KEY, dataset TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS codes (
                    hash TEXT PRIMARY KEY, owner TEXT NOT NULL, role TEXT NOT NULL, expires INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS devices (
                    hash TEXT PRIMARY KEY, id TEXT NOT NULL UNIQUE, owner TEXT NOT NULL, role TEXT NOT NULL,
                    expires INTEGER NOT NULL, heartbeat TEXT, accounts TEXT
                );
                CREATE TABLE IF NOT EXISTS snapshots (
                    seq INTEGER PRIMARY KEY AUTOINCREMENT, owner TEXT NOT NULL, id TEXT NOT NULL,
                    provider TEXT NOT NULL, account TEXT NOT NULL, captured TEXT NOT NULL, payload TEXT NOT NULL,
                    UNIQUE(owner, id)
                );
                CREATE INDEX IF NOT EXISTS owner_seq ON snapshots(owner, seq);
                CREATE INDEX IF NOT EXISTS owner_provider ON snapshots(owner, provider, seq);
                CREATE TABLE IF NOT EXISTS refresh (owner TEXT PRIMARY KEY, requested TEXT NOT NULL, target TEXT);
            """)

    def open(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.row_factory = sqlite3.Row
        return db

    def issue(self, owner, role):
        if not SLUG.fullmatch(owner) or role not in ("mobile", "collector"):
            raise ValueError("invalid owner or role")
        code = secrets.token_urlsafe(24)
        with closing(self.open()) as db, db:
            db.execute("INSERT OR IGNORE INTO owners VALUES (?, ?)", (owner, secrets.token_urlsafe(24)))
            db.execute("DELETE FROM codes WHERE expires <= ?", (int(time.time()),))
            db.execute("INSERT INTO codes VALUES (?, ?, ?, ?)",
                       (digest(code), owner, role, int(time.time()) + 600))
        return code

    def pair(self, code, role):
        if not isinstance(code, str) or not AUTH.fullmatch(code) or role not in ("mobile", "collector"):
            return None
        with closing(self.open()) as db, db:
            row = db.execute(
                "DELETE FROM codes WHERE hash = ? AND role = ? AND expires > ? RETURNING owner",
                (digest(code), role, int(time.time())),
            ).fetchone()
            if row is None:
                return None
            owner = row["owner"]
            token = secrets.token_urlsafe(36)
            device = secrets.token_urlsafe(12)
            db.execute("INSERT INTO devices VALUES (?, ?, ?, ?, ?, NULL, NULL)",
                       (digest(token), device, owner, role, int(time.time()) + 90 * 86400))
            dataset = db.execute("SELECT dataset FROM owners WHERE id = ?", (owner,)).fetchone()["dataset"]
            return {"token": token, "dataset": dataset, "deviceId": device}

    def auth(self, token):
        if not isinstance(token, str) or not AUTH.fullmatch(token):
            return None
        with closing(self.open()) as db:
            return db.execute("SELECT * FROM devices WHERE hash = ? AND expires > ?",
                              (digest(token), int(time.time()))).fetchone()

    def revoke(self, device):
        with closing(self.open()) as db, db:
            db.execute("DELETE FROM devices WHERE id = ?", (device,))

    def ingest(self, owner, batch):
        if not isinstance(batch, list) or not 0 < len(batch) <= 150:
            raise ValueError("invalid snapshot batch")
        rows = [normalize_snapshot(item) for item in batch]
        with closing(self.open()) as db, db:
            changed = db.executemany(
                "INSERT OR IGNORE INTO snapshots(owner, id, provider, account, captured, payload) VALUES (?, ?, ?, ?, ?, ?)",
                [(owner, row["id"], row["providerId"], row["accountId"], row["capturedAt"],
                  json.dumps(row, allow_nan=False)) for row in rows],
            ).rowcount
        return changed

    def page(self, owner, cursor, provider=None):
        args = [owner, cursor]
        query = "SELECT seq, payload FROM snapshots WHERE owner = ? AND seq > ?"
        if provider:
            query += " AND provider = ?"
            args.append(provider)
        with closing(self.open()) as db:
            rows = db.execute(query + " ORDER BY seq LIMIT ?", args + [PAGE + 1]).fetchall()
        page = rows[:PAGE]
        return {"snapshots": [json.loads(row["payload"]) for row in page],
                "cursor": page[-1]["seq"] if page else cursor, "more": len(rows) > PAGE}

    def heartbeat(self, device, accounts):
        if not isinstance(accounts, dict) or len(accounts) > 100:
            raise ValueError("invalid heartbeat")
        for key, value in accounts.items():
            provider, _, account = key.partition("/")
            if provider not in PROVIDERS or not SLUG.fullmatch(account) or value not in (
                    "connected", "authExpired", "unavailable", "waiting", "failed"):
                raise ValueError("invalid connection state")
        with closing(self.open()) as db, db:
            db.execute("UPDATE devices SET heartbeat = ?, accounts = ? WHERE id = ?",
                       (utc_now().isoformat(), json.dumps(accounts), device))

    def status(self, owner):
        with closing(self.open()) as db:
            collectors = db.execute(
                "SELECT heartbeat, accounts FROM devices WHERE owner = ? AND role = 'collector' AND expires > ? "
                "AND heartbeat IS NOT NULL ORDER BY heartbeat", (owner, int(time.time())),
            ).fetchall()
            refresh = db.execute("SELECT requested, target FROM refresh WHERE owner = ?", (owner,)).fetchone()
        accounts = {}
        for row in collectors:
            accounts.update(json.loads(row["accounts"]))
        return {"lastHeartbeat": collectors[-1]["heartbeat"] if collectors else None, "accounts": accounts,
                "requestedAt": refresh["requested"] if refresh else None,
                "refreshTarget": json.loads(refresh["target"]) if refresh and refresh["target"] else None}

    def request_refresh(self, owner, payload):
        provider = payload.get("providerId")
        account = payload.get("accountId")
        if provider is not None and (not isinstance(provider, str) or provider not in PROVIDERS):
            raise ValueError("unknown refresh provider")
        if account is not None and (not isinstance(account, str) or not SLUG.fullmatch(account) or provider is None):
            raise ValueError("invalid refresh account")
        with closing(self.open()) as db, db:
            db.execute("INSERT OR REPLACE INTO refresh VALUES (?, ?, ?)", (owner, utc_now().isoformat(),
                       json.dumps({"providerId": provider, "accountId": account}) if provider else None))


class Api(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"
    server_version = "QuotaLens/1"
    pair_attempts = collections.deque()
    rate_lock = threading.Lock()

    def log_message(self, *_):
        # The reference service does not log URLs, bodies, or credentials.
        pass

    def setup(self):
        super().setup()
        self.connection.settimeout(15)

    def reply(self, status, data, headers=()):
        body = json.dumps(data, allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for key, value in headers:
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body)

    def payload(self):
        length = int(self.headers.get("Content-Length", "0"))
        if not 0 < length <= 512 * 1024:
            raise ValueError("invalid request size")
        value = json.loads(self.rfile.read(length))
        if not isinstance(value, dict):
            raise ValueError("expected object")
        return value

    def do_GET(self):
        self.dispatch("GET")

    def do_POST(self):
        self.dispatch("POST")

    def dispatch(self, method):
        uri = urllib.parse.urlsplit(self.path)
        path = uri.path.removeprefix("/api/v1/") if uri.path.startswith("/api/v1/") else ""
        store = self.server.store
        try:
            if method == "POST" and path == "companions/pair":
                with self.rate_lock:
                    now = time.monotonic()
                    while self.pair_attempts and self.pair_attempts[0] < now - 60:
                        self.pair_attempts.popleft()
                    if len(self.pair_attempts) >= 20:
                        self.reply(429, {"error": "rate_limited"}, (("Retry-After", "60"),))
                        return
                    self.pair_attempts.append(now)
                payload = self.payload()
                session = store.pair(payload.get("code"), payload.get("role"))
                self.reply(200 if session else 401, session or {"error": "invalid_pairing"})
                return
            authorization = self.headers.get("Authorization", "")
            device = store.auth(authorization[7:]) if authorization.startswith("Bearer ") else None
            if not device:
                self.reply(401, {"error": "unauthorized"})
                return
            owner, role = device["owner"], device["role"]
            if method == "POST" and path == "companions/revoke":
                store.revoke(device["id"])
                self.reply(200, {})
            elif method == "GET" and path == "sync/status":
                self.reply(200, store.status(owner))
            elif method == "POST" and path == "companions/heartbeat" and role == "collector":
                store.heartbeat(device["id"], self.payload().get("accounts"))
                self.reply(200, store.status(owner))
            elif method == "POST" and path == "snapshots" and role == "collector":
                self.reply(200, {"accepted": store.ingest(owner, self.payload().get("snapshots"))})
            elif method == "POST" and path == "sync" and role == "mobile":
                store.request_refresh(owner, self.payload())
                self.reply(202, {})
            elif method == "GET" and role == "mobile" and (
                    path in ("quotas", "history", "resets", "providers", "accounts") or path.startswith("quotas/")):
                self.read_mobile(store, owner, path, uri.query)
            else:
                self.reply(403, {"error": "forbidden"})
        except (ValueError, OverflowError):
            self.reply(400, {"error": "invalid_input"})
        except sqlite3.Error:
            self.reply(503, {"error": "storage_unavailable"})
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            pass

    def read_mobile(self, store, owner, path, query):
        after = max(0, int(urllib.parse.parse_qs(query, max_num_fields=8).get("after", ["0"])[0]))
        if after > 2**63 - 1:
            raise ValueError("invalid cursor")
        if path == "providers":
            self.reply(200, {"providers": [{"id": key, "name": value[0], "companion": True}
                                           for key, value in PROVIDERS.items()]})
            return
        if path == "accounts":
            self.reply(200, {"accounts": store.status(owner)["accounts"]})
            return
        provider = path.partition("/")[2] if path.startswith("quotas/") else None
        if provider and provider not in PROVIDERS:
            self.reply(404, {"error": "unknown_provider"})
            return
        result = store.page(owner, after, provider)
        if path == "resets":
            result["snapshots"] = [row for row in result["snapshots"] if row.get("resetsAt")]
        self.reply(200, result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", default="quotalens.sqlite3")
    commands = parser.add_subparsers(dest="command", required=True)
    serve = commands.add_parser("serve")
    serve.add_argument("--port", type=int, default=8787)
    issue = commands.add_parser("issue")
    issue.add_argument("owner")
    issue.add_argument("role", choices=("mobile", "collector"))
    revoke = commands.add_parser("revoke")
    revoke.add_argument("device")
    args = parser.parse_args()
    store = Store(args.db)
    if args.command == "issue":
        print(store.issue(args.owner, args.role))
    elif args.command == "revoke":
        store.revoke(args.device)
    else:
        with http.server.ThreadingHTTPServer(("127.0.0.1", args.port), Api) as server:
            server.store = store
            print(f"QuotaLens API listening on 127.0.0.1:{args.port}", flush=True)
            server.serve_forever()


if __name__ == "__main__":
    main()
