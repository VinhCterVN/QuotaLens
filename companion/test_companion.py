import datetime as dt
import io
import json
import pathlib
import types
import tempfile
import unittest
from unittest import mock

from collector import _capture_status, antigravity_snapshots, claude_snapshots, codex_snapshots
from server import Api, Store, normalize_snapshot, utc_now


class CompanionTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = pathlib.Path(temporary.name)
        self.store = Store(self.root / "test.sqlite3")

    def test_one_time_role_scoped_pairing_and_revocation(self):
        code = self.store.issue("owner", "mobile")
        self.assertIsNone(self.store.pair(code, "collector"))
        session = self.store.pair(code, "mobile")
        self.assertIsNone(self.store.pair(code, "mobile"))
        device = self.store.auth(session["token"])
        self.assertEqual(device["role"], "mobile")
        self.store.revoke(device["id"])
        self.assertIsNone(self.store.auth(session["token"]))

    def test_expired_pairing(self):
        code = self.store.issue("owner", "collector")
        with mock.patch("server.time.time", return_value=4_000_000_000):
            self.assertIsNone(self.store.pair(code, "collector"))

    def test_ingestion_is_replay_safe_and_owner_scoped(self):
        rows = codex_snapshots({
            "rateLimitsByLimitId": {
                "codex": {"primary": {"usedPercent": 100, "windowDurationMins": 180}},
                "extra": {"secondary": {"usedPercent": 21, "windowDurationMins": 43200}},
            },
            "rateLimitResetCredits": {"availableCount": 0},
        }, "personal", utc_now(), "pro")
        self.assertEqual(self.store.ingest("owner", rows), 3)
        self.assertEqual(self.store.ingest("owner", rows), 0)
        page = self.store.page("owner", 0)
        self.assertEqual(page["snapshots"][0]["remainingPercent"], 0)
        self.assertEqual(page["snapshots"][0]["windowSeconds"], 10800)
        self.assertEqual(page["snapshots"][2]["kind"], "credits")
        self.assertEqual(self.store.page("owner", page["cursor"])["snapshots"], [])
        self.assertEqual(self.store.page("other", 0)["snapshots"], [])

    def test_missing_claude_windows_and_separate_gateway_spend(self):
        self.assertEqual(claude_snapshots({}, "personal", utc_now()), [])
        rows = claude_snapshots({"rate_limits": {
            "five_hour": {"resets_at": 1800000000},
            "seven_day": {"used_percentage": 75.5},
            "spend_limit": {"used_percentage": 45, "used_usd": 90},
        }}, "personal", utc_now())
        self.assertNotIn("remainingPercent", rows[0])
        self.assertEqual(rows[1]["remainingPercent"], 24.5)
        self.assertEqual(rows[0]["sharedGroup"], rows[1]["sharedGroup"])
        self.assertEqual(len(rows), 2)

    def test_antigravity_dynamic_amounts_and_reset(self):
        now = utc_now()
        rows = antigravity_snapshots({"quota": {
            "dynamic-limit": {"remaining_amount": 120, "reset_in_seconds": 30},
            "disabled-bucket": {"remaining_fraction": 0.4, "disabled": True},
        }}, "personal", now)
        self.assertEqual(rows[0]["remainingAmount"], 120)
        self.assertNotIn("remainingPercent", rows[0])
        self.assertEqual(dt.datetime.fromisoformat(rows[0]["resetsAt"]), now + dt.timedelta(seconds=30))
        self.assertEqual(rows[1]["remainingPercent"], 40)
        self.assertTrue(rows[1]["disabled"])

    def test_statusline_keeps_only_normalized_quota(self):
        data = json.dumps({"transcript_path": "secret-path", "email": "secret-email",
                           "cwd": "secret-project", "quota": {"dynamic": {"remaining_fraction": 0.2}}})
        _capture_status(io.StringIO(data), "antigravity", "personal", self.root)
        path = self.root / "antigravity-personal.json"
        first = path.read_text("utf-8")
        self.assertNotIn("secret", first)
        _capture_status(io.StringIO(data), "antigravity", "personal", self.root)
        self.assertEqual(path.read_text("utf-8"), first)
        row = json.loads(first)[0]
        self.assertEqual(normalize_snapshot({**row, "untrusted_extra": "secret"})["remainingPercent"], 20)

    def test_api_sync_is_paginated_and_enforces_roles_and_owner(self):
        mobile = self.store.pair(self.store.issue("owner", "mobile"), "mobile")["token"]
        collector = self.store.pair(self.store.issue("owner", "collector"), "collector")["token"]
        other = self.store.pair(self.store.issue("other", "mobile"), "mobile")["token"]
        row = antigravity_snapshots({"quota": {"dynamic": {"remaining_fraction": 0.3}}}, "primary", utc_now())[0]
        batch = {"snapshots": [row]}
        self.assertEqual(self.call("POST", "snapshots", mobile, batch)[0], 403)
        self.assertEqual(self.call("POST", "snapshots", collector, batch), (200, {"accepted": 1}))
        self.assertEqual(self.call("GET", "quotas?after=0", collector)[0], 403)
        code, value = self.call("GET", "quotas?after=0", mobile)
        self.assertEqual(code, 200)
        self.assertEqual(value["snapshots"][0]["remainingPercent"], 30)
        self.assertEqual(self.call("GET", "quotas?after=0", other)[1]["snapshots"], [])
        self.assertEqual(self.call("POST", "sync", mobile, {"providerId": "chatgpt", "accountId": "my-profile"})[0], 202)
        self.assertEqual(self.call("GET", "sync/status", collector)[1]["refreshTarget"]["accountId"], "my-profile")

    def call(self, method, path, token, data=None):
        body = b"" if data is None else json.dumps(data).encode()
        request = (
            f"{method} /api/v1/{path} HTTP/1.0\r\nAuthorization: Bearer {token}\r\n"
            f"Content-Length: {len(body)}\r\n\r\n"
        ).encode() + body

        class BufferedHandler(Api):
            def setup(self):
                self.rfile = io.BytesIO(request)
                self.wfile = io.BytesIO()

            def finish(self):
                pass

        response = BufferedHandler(None, ("127.0.0.1", 0), types.SimpleNamespace(store=self.store))
        headers, raw = response.wfile.getvalue().split(b"\r\n\r\n", 1)
        return int(headers.split()[1]), json.loads(raw)


if __name__ == "__main__":
    unittest.main()
