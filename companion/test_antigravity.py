import io
import json
import pathlib
import tempfile
import threading
import unittest
import urllib.error
import urllib.request

import antigravity

USAGE = {"command": {"name": "usage", "data": {"groups": [
    {"name": "Gemini Models", "buckets": [
        {"id": "gemini-weekly", "remaining_fraction": 0.79, "reset_time": "2026-12-27T08:52:47Z"},
        {"id": "gemini-5h", "remaining_fraction": 1}]},
    {"name": "Claude and GPT models", "buckets": [{"id": "3p-5h", "remaining_fraction": 0}]}]}}}


class AntigravityTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        antigravity.HOME = pathlib.Path(folder.name) / "quotalens"

    def test_both_official_formats(self):
        found = antigravity.buckets(USAGE)
        self.assertEqual(found["gemini-weekly"], {"remaining": 0.79, "resetsAt": "2026-12-27T08:52:47Z"})
        self.assertEqual(found["3p-5h"], {"remaining": 0})
        status = {"quota": {"gemini-5h": {"remaining_fraction": 0.5},
                            "old": {"remaining_fraction": 1, "disabled": True},
                            "count": {"remaining_amount": 3}}}
        self.assertEqual(antigravity.buckets(status), {"gemini-5h": {"remaining": 0.5}})

    def test_bad_input_keeps_the_last_reading(self):
        antigravity.save(io.StringIO(json.dumps(USAGE)))
        before = (antigravity.HOME / "quota.json").read_text()
        for text in ("", "[]", "{}", '{"quota": {"a": 1}}'):
            self.assertIn("no quota", antigravity.save(io.StringIO(text)))
        self.assertEqual((antigravity.HOME / "quota.json").read_text(), before)

    def test_server_needs_the_token(self):
        server = antigravity.http.server.ThreadingHTTPServer(("127.0.0.1", 0), antigravity.Handler)
        antigravity.Handler.log_message = lambda *_: None
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

        def get(token):
            return urllib.request.urlopen(urllib.request.Request(
                "http://127.0.0.1:%d/quota" % server.server_port, headers={"Authorization": "Bearer " + token}))

        with self.assertRaises(urllib.error.HTTPError) as denied:
            get("wrong")
        self.assertEqual(denied.exception.code, 401)
        denied.exception.close()
        with get(antigravity.token()) as empty:
            self.assertEqual(empty.status, 204)
        antigravity.save(io.StringIO(json.dumps(USAGE)))
        with get(antigravity.token()) as answer:
            self.assertEqual(json.load(answer)["buckets"]["3p-5h"]["remaining"], 0)


if __name__ == "__main__":
    unittest.main()
