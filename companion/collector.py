"""Read quota-only fields from official desktop runtimes and upload to QuotaLens."""
import argparse
import datetime as dt
import getpass
import json
import os
import pathlib
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

from server import AUTH, SLUG, normalize_snapshot, stamp, utc_now


def ratio(value, maximum=100):
    if type(value) in (int, float) and 0 <= value <= maximum:
        return value
    return None


def amount(value):
    return ratio(value, 1e30)


def epoch(value):
    if type(value) not in (int, float) or not 0 < value < 253402300799:
        return None
    return dt.datetime.fromtimestamp(value, dt.timezone.utc).isoformat()


def snapshot(provider, source, account, bucket, label, captured, **fields):
    return {
        "id": uuid.uuid4().hex, "providerId": provider, "source": source,
        "accountId": account, "accountLabel": account, "bucketId": bucket, "label": label,
        "kind": fields.pop("kind", "subscription"), "capturedAt": captured.isoformat(),
        **{key: value for key, value in fields.items() if value is not None},
    }


def claude_snapshots(payload, account, captured):
    windows = payload.get("rate_limits")
    rows = []
    if not isinstance(windows, dict):
        return rows
    for key, label, seconds in (("five_hour", "5-hour window", 18000), ("seven_day", "7-day window", 604800)):
        window = windows.get(key)
        if not isinstance(window, dict):
            continue
        used = ratio(window.get("used_percentage"))
        reset = epoch(window.get("resets_at"))
        if used is None and reset is None:
            continue
        rows.append(snapshot("claude", "claudeStatus", account, key, label, captured,
                             usedPercent=used, remainingPercent=None if used is None else 100 - used,
                             windowSeconds=seconds, resetsAt=reset, sharedGroup="claude-subscription"))
    return rows


def antigravity_snapshots(payload, account, captured):
    quotas = payload.get("quota")
    if not isinstance(quotas, dict):
        return []
    rows = []
    for key, value in quotas.items():
        if not isinstance(value, dict):
            continue
        fraction = ratio(value.get("remaining_fraction"), 1)
        remaining = amount(value.get("remaining_amount"))
        reset = None
        try:
            if value.get("reset_time") is not None:
                reset = stamp(value["reset_time"])
        except ValueError:
            pass
        if reset is None:
            seconds = ratio(value.get("reset_in_seconds"), 315576000)
            if seconds is not None:
                reset = (captured + dt.timedelta(seconds=seconds)).isoformat()
        plan = payload.get("plan_tier")
        rows.append(snapshot("antigravity", "antigravityStatus", account, key, key, captured,
                             plan=plan if isinstance(plan, str) and plan.strip() else None,
                             remainingPercent=None if fraction is None else fraction * 100,
                             remainingAmount=remaining, resetsAt=reset, disabled=value.get("disabled") is True))
    return rows


def codex_snapshots(payload, account, captured, plan=None):
    buckets = payload.get("rateLimitsByLimitId")
    if not isinstance(buckets, dict) or not buckets:
        single = payload.get("rateLimits")
        buckets = {single.get("limitId") or "codex": single} if isinstance(single, dict) else {}
    rows = []
    for key, bucket in buckets.items():
        if not isinstance(bucket, dict):
            continue
        label = bucket.get("limitName") or key
        for name in ("primary", "secondary"):
            window = bucket.get(name)
            if not isinstance(window, dict):
                continue
            used = ratio(window.get("usedPercent"))
            minutes = window.get("windowDurationMins")
            seconds = minutes * 60 if type(minutes) is int and 0 < minutes <= 5259600 else None
            rows.append(snapshot("chatgpt", "codex", account, f"{key}/{name}", f"{label} · {name}", captured,
                                 plan=plan, usedPercent=used, remainingPercent=None if used is None else 100 - used,
                                 windowSeconds=seconds, resetsAt=epoch(window.get("resetsAt"))))
        credits = bucket.get("credits")
        if isinstance(credits, dict):
            value = credits.get("balance")
            if isinstance(value, str) and len(value) <= 40:
                try:
                    value = float(value)
                except ValueError:
                    value = None
            balance = amount(value)
            if balance is not None:
                rows.append(snapshot("chatgpt", "codex", account, f"{key}/credits", "Workspace credits",
                                     captured, kind="credits", remainingAmount=balance, unit="credits", plan=plan))
    reset_credits = payload.get("rateLimitResetCredits")
    if isinstance(reset_credits, dict) and amount(reset_credits.get("availableCount")) is not None:
        rows.append(snapshot("chatgpt", "codex", account, "earned-resets", "Earned quota resets", captured,
                             kind="credits", remainingAmount=reset_credits["availableCount"], unit="resets", plan=plan))
    return rows


class CodexError(Exception):
    pass


class CodexAdapter:
    def __init__(self, executable, home=None):
        self.executable = executable
        self.home = home

    def fetch(self, account):
        environment = {key: value for key, value in os.environ.items() if key != "QUOTALENS_COLLECTOR_TOKEN"}
        if self.home:
            environment["CODEX_HOME"] = self.home
        with subprocess.Popen(
            [self.executable, "app-server", "--listen", "stdio://"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            encoding="utf-8", env=environment,
        ) as process:
            messages = queue.Queue(maxsize=128)

            def receive():
                for line in process.stdout:
                    try:
                        response = json.loads(line)
                        if isinstance(response, dict):
                            messages.put_nowait(response)
                    except (ValueError, queue.Full):
                        continue

            threading.Thread(target=receive, daemon=True).start()

            def send(method, request_id=None, params=None):
                message = {"method": method}
                if request_id is not None:
                    message["id"] = request_id
                if params is not None:
                    message["params"] = params
                process.stdin.write(json.dumps(message) + "\n")
                process.stdin.flush()
                if request_id is None:
                    return
                deadline = time.monotonic() + 12
                while time.monotonic() < deadline:
                    try:
                        reply = messages.get(timeout=max(0, deadline - time.monotonic()))
                    except queue.Empty as exc:
                        raise CodexError(f"Codex did not answer {method}") from exc
                    if reply.get("id") == request_id:
                        result = reply.get("result")
                        if not isinstance(result, dict):
                            error = reply.get("error")
                            code = error.get("code") if isinstance(error, dict) else None
                            suffix = f" ({code})" if type(code) is int else ""
                            raise CodexError(f"Codex rejected {method}{suffix}")
                        return result
                raise CodexError(f"Codex timed out during {method}")

            try:
                send("initialize", 1, {"clientInfo": {"name": "quotalens", "title": "QuotaLens", "version": "0.1.0"}})
                send("initialized")
                identity = send("account/read", 2, {"refreshToken": False}).get("account")
                if not isinstance(identity, dict) or identity.get("type") != "chatgpt":
                    return "authExpired", []
                limits = send("account/rateLimits/read", 3)
                plan = identity.get("planType")
                return "connected", codex_snapshots(limits, account, utc_now(), plan if isinstance(plan, str) else None)
            finally:
                process.terminate()
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    process.kill()


def _series_values(rows):
    return sorted(({
        key: value for key, value in row.items() if key not in ("id", "capturedAt", "syncedAt")
    } for row in rows), key=lambda row: row["bucketId"])


def _capture_status(input_stream, provider, account, spool):
    data = input_stream.read(1024 * 1024 + 1)
    if len(data) > 1024 * 1024:
        return
    extractor = claude_snapshots if provider == "claude" else antigravity_snapshots
    payload = json.loads(data)
    if not isinstance(payload, dict):
        return
    rows = extractor(payload, account, utc_now())
    if not rows:
        return
    rows = [normalize_snapshot(row) for row in rows]
    for row in rows:
        row.pop("syncedAt", None)
    spool.mkdir(mode=0o700, parents=True, exist_ok=True)
    path = spool / f"{provider}-{account}.json"
    try:
        if _series_values(json.loads(path.read_text("utf-8"))) == _series_values(rows):
            return
    except (OSError, ValueError, TypeError, KeyError):
        pass
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=spool, delete=False) as temporary:
        json.dump(rows, temporary, allow_nan=False)
        name = temporary.name
    try:
        os.replace(name, path)
    finally:
        pathlib.Path(name).unlink(missing_ok=True)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_):
        return None


class Transport:
    def __init__(self, endpoint, token=None):
        uri = urllib.parse.urlsplit(endpoint)
        if (uri.scheme != "https" or not uri.hostname or uri.username is not None or
                uri.query or uri.fragment):
            raise ValueError("a trusted HTTPS companion URL is required")
        self.endpoint = endpoint.rstrip("/") + "/api/v1/"
        self.token = token
        self.opener = urllib.request.build_opener(NoRedirect())

    def send(self, path, payload=None):
        headers = {"Accept": "application/json"}
        if self.token:
            headers["Authorization"] = "Bearer " + self.token
        body = None if payload is None else json.dumps(payload, allow_nan=False).encode()
        if body is not None:
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(self.endpoint + path, data=body, headers=headers)
        with self.opener.open(request, timeout=12) as response:
            data = response.read(2 * 1024 * 1024 + 1)
            if len(data) > 2 * 1024 * 1024:
                raise ValueError("response too large")
            return json.loads(data)


def run_collector(transport, spool, codex, profiles, interval, once):
    uploaded = {}
    codex_values = {}
    states = {}
    last_codex = None
    last_request = None
    delay = 15
    while True:
        try:
            status = transport.send("companions/heartbeat", {"accounts": states})
            requested = status.get("requestedAt")
            target = status.get("refreshTarget") or {}
            due = last_codex is None or time.monotonic() - last_codex >= interval
            requested_now = (requested != last_request and target.get("providerId") in (None, "chatgpt")
                             and last_codex is not None and time.monotonic() - last_codex >= 60)
            if due or requested_now:
                last_request = requested
                last_codex = time.monotonic()
                for account, home in profiles:
                    if not due and target.get("accountId") not in (None, account):
                        continue
                    try:
                        result, rows = CodexAdapter(codex, home).fetch(account)
                        states[f"chatgpt/{account}"] = result
                        values = _series_values(rows)
                        previous = codex_values.get(account)
                        if rows and (previous is None or previous[0] != values or
                                     time.monotonic() - previous[1] >= 3600):
                            transport.send("snapshots", {"snapshots": rows})
                            codex_values[account] = (values, time.monotonic())
                    except urllib.error.HTTPError:
                        raise
                    except (CodexError, OSError, ValueError):
                        states[f"chatgpt/{account}"] = "unavailable"
            for path in spool.glob("*.json"):
                try:
                    rows = json.loads(path.read_text("utf-8"))
                    if not isinstance(rows, list) or not rows:
                        continue
                    for row in rows:
                        normalize_snapshot(row)
                    first = rows[0]
                    captured = dt.datetime.fromisoformat(first["capturedAt"])
                    states[f'{first["providerId"]}/{first["accountId"]}'] = (
                        "connected" if utc_now() - captured < dt.timedelta(hours=2) else "waiting"
                    )
                    if uploaded.get(path) != first["id"]:
                        transport.send("snapshots", {"snapshots": rows})
                        uploaded[path] = first["id"]
                except urllib.error.HTTPError:
                    raise
                except (OSError, ValueError, TypeError, KeyError):
                    continue
            transport.send("companions/heartbeat", {"accounts": states})
            delay = 15
            if once:
                return
            time.sleep(60)
        except urllib.error.HTTPError as exc:
            if exc.code in (401, 403):
                raise SystemExit("Collector authorization expired. Pair the collector again.") from None
            if once:
                raise SystemExit(f"Companion request failed ({exc.code}).") from None
            retry = exc.headers.get("Retry-After", "")
            time.sleep(max(delay, min(int(retry), 86400)) if retry.isascii() and retry.isdecimal() and len(retry) <= 6 else delay)
            delay = min(delay * 2, 300)
        except (OSError, ValueError):
            if once:
                raise SystemExit("Could not reach the companion securely.") from None
            time.sleep(delay)
            delay = min(delay * 2, 300)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="mode", required=True)
    status = commands.add_parser("statusline")
    status.add_argument("provider", choices=("claude", "antigravity"))
    status.add_argument("--account", required=True)
    status.add_argument("--spool", type=pathlib.Path, required=True)
    pair = commands.add_parser("pair")
    pair.add_argument("--url", required=True)
    run = commands.add_parser("run")
    run.add_argument("--url", required=True)
    run.add_argument("--spool", type=pathlib.Path, required=True)
    run.add_argument("--codex-account", action="append", default=[], metavar="ALIAS[=CODEX_HOME]")
    run.add_argument("--codex", default=shutil.which("codex.exe") or shutil.which("codex"))
    run.add_argument("--interval", type=int, default=300)
    run.add_argument("--once", action="store_true")
    args = parser.parse_args()
    if args.mode == "statusline":
        if not SLUG.fullmatch(args.account):
            parser.error("account must be an ASCII identifier")
        try:
            _capture_status(sys.stdin, args.provider, args.account, args.spool)
        except (ValueError, OSError, TypeError):
            pass
        print("QuotaLens")
    elif args.mode == "pair":
        try:
            data = Transport(args.url).send("companions/pair",
                                            {"code": getpass.getpass("Pairing code: "), "role": "collector"})
        except (OSError, ValueError):
            raise SystemExit("Collector pairing failed.") from None
        print(f'Device ID: {data["deviceId"]}\nCollector token (store in your password manager): {data["token"]}')
    else:
        value = os.environ.get("QUOTALENS_COLLECTOR_TOKEN") or getpass.getpass("Collector token: ")
        if not AUTH.fullmatch(value):
            parser.error("invalid collector token")
        profiles = []
        for entry in args.codex_account:
            name, _, home = entry.partition("=")
            if not SLUG.fullmatch(name):
                parser.error("Codex account aliases must be ASCII identifiers")
            profiles.append((name, home or None))
        if profiles and not args.codex:
            parser.error("Codex is unavailable. Pass its official executable with --codex.")
        run_collector(Transport(args.url, value), args.spool, args.codex, profiles, max(120, args.interval), args.once)


if __name__ == "__main__":
    main()
