# QuotaLens companion

The reference HTTPS API sits between the Android app and collectors. The collector runs under the account that already uses the official provider runtime. Keep the database and collector measurement directory accessible only to that user or service account.

## Host and pair

1. Use Python 3.11 or later with SQLite 3.35 or later. From the project root, start the API with `python companion/server.py --db quotalens.sqlite3 serve`.
2. Put a trusted TLS reverse proxy in front of the loopback listener. [Caddyfile.example](Caddyfile.example) shows the expected layout. Keep port 8787 bound to loopback. Use the resulting HTTPS origin on both devices.
3. Issue distinct one-time codes for each role. Use the same owner name on both commands. Codes expire after ten minutes.

   ```powershell
   python companion/server.py --db quotalens.sqlite3 issue personal collector
   python companion/server.py --db quotalens.sqlite3 issue personal mobile
   ```

4. Run `python companion/collector.py pair --url https://quota.example.com` and enter the collector code. Keep the resulting collector token in a password manager or inject it through a service secret manager as `QUOTALENS_COLLECTOR_TOKEN`. The run command prompts for the token when the environment variable is absent. Save the device ID if you need to revoke it.
5. Enter the mobile code in **Settings → Desktop companion** on Android.

Pairing codes are redeemed once. Device credentials are role-scoped, expire after 90 days, and can be revoked with `python companion/server.py --db quotalens.sqlite3 revoke DEVICE_ID`. Phones store their pairing credential in Android Keystore-backed storage. The API stores credential digests. When the phone disconnects offline, revoke the device on the server when reachable.

## Configure the collectors

**Codex.** Sign into the official Codex CLI with the desired ChatGPT account. Set `--codex` to its official executable if it is absent from PATH. A collector can poll multiple explicitly configured local profiles by repeating `--codex-account ALIAS=CODEX_HOME`. Use a distinct alias for each account:

```powershell
python companion/collector.py run --url https://quota.example.com --spool quota-spool --codex-account personal
```

The collector starts Codex App Server with its stdio transport and uses account and rate-limit reads. It leaves provider authentication in Codex, and polls without sending model prompts. Add `--once` to check reachability and upload the currently available measurements.

**Claude Code and Antigravity.** Set the runtime’s documented Status Line command to the corresponding command below. Use absolute script and spool paths. Choose a stable account alias. The spool directory must match the one used by `run`.

```text
python /path/to/quotalens/companion/collector.py statusline claude --account personal --spool /private/path/quota-spool
python /path/to/quotalens/companion/collector.py statusline antigravity --account personal --spool /private/path/quota-spool
```

The scripts extract allowed quota fields from stdin, retain the latest changed measurement per provider account, and print a short status line. They never write the raw input. The collector retries uploads and reuses snapshot IDs across retries. A snapshot may be unavailable until the provider reports it during regular use. See [Claude Code configuration](https://code.claude.com/docs/en/statusline) and [Antigravity configuration](https://antigravity.google/docs/cli/statusline/).

## API and data boundaries

Endpoints use `/api/v1`. Except pairing, requests require a role-scoped `Authorization: Bearer` credential. The API derives ownership from the credential. A provider ID or account alias never grants access.

| Role | Endpoints |
| --- | --- |
| One-time code | `POST /companions/pair` |
| Phone | `GET /providers`, `GET /accounts`, `GET /quotas`, `GET /quotas/{providerId}`, `GET /history`, `GET /resets`, `POST /sync` |
| Collector | `POST /snapshots`, `POST /companions/heartbeat` |
| Either paired device | `GET /sync/status`, `POST /companions/revoke` |

Quota and history reads return `{snapshots, cursor, more}`. Supply an inclusive starting position of `after=0` to bootstrap, then reuse the returned cursor as the next exclusive starting position. `GET /resets` returns measurements that include a reset schedule, while the Android app independently detects a new window using a later provider measurement. `POST /sync` records a refresh request and returns before a collector produces any new readings.

Snapshot uploads carry a stable event identifier, provider and account keys, bucket ID, capture time, source and measurement kind. Each timestamp includes a timezone. Optional measurements, reset time, model group, unit, and plan are omitted when unknown. The backend validates and allowlists fields. Provider credentials, prompts, conversation paths, and raw responses stay on the device that runs the provider.

The reference service uses SQLite and a loopback listener. Terminate TLS at the reverse proxy, protect database backups, and keep pairing administration on the server. The mobile retention setting controls the mobile cache. Server-side retention and deployment monitoring are operator responsibilities.

## Add a provider

1. Verify the provider’s documented quota-reading or Status Line interface.
2. Register its identifier, supported capabilities, and source in `lib/sync/model.dart` and the API allowlist.
3. Add a collector adapter for that interface, converting only verified fields to the snapshot contract. Add fixtures for missing values, multiple buckets, and resets.
4. Register its display name, usage link, and screen entry in QuotaLens. The synchronization cursor, database, and account scoping use provider-independent identifiers.
