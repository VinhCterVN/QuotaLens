# Antigravity companion

Shows the Antigravity quota from your Linux server in QuotaLens. It is one Python file with no dependencies (Python 3.8 or later).

```
agy on your server ──status line──▶ antigravity.py save ──▶ ~/.quotalens/quota.json
QuotaLens on your phone ──HTTPS + token──▶ antigravity.py serve ──reads──┘
```

It never runs `agy` and never reads your Google sign-in. It only shares the last quota that Antigravity itself printed, so **the numbers change when you use `agy` on the server**, not when the phone refreshes.

## Set up

Run these on the server, as the user that runs `agy`.

1. Install the Antigravity CLI and sign in, if you have not already:

   ```sh
   curl -fsSL https://antigravity.google/cli/install.sh | bash
   agy login --no-browser
   ```

2. Copy the script to the server. From this folder on your computer:

   ```sh
   ssh you@server mkdir -p quotalens
   scp antigravity.py you@server:quotalens/
   ```

3. Add this to `~/.gemini/antigravity-cli/settings.json`, keeping any settings already there:

   ```json
   {
     "statusLine": {
       "type": "command",
       "command": "python3 ~/quotalens/antigravity.py save",
       "stack_with_default": true
     }
   }
   ```

4. Save a first reading, then check it:

   ```sh
   agy usage --json | python3 ~/quotalens/antigravity.py save
   ```

   It should print something like `QuotaLens: gemini-5h 100% · gemini-weekly 79%`. `agy usage` needs CLI 1.5.22 or later.

5. Keep the server part running. Create `~/.config/systemd/user/quotalens.service`:

   ```ini
   [Unit]
   Description=QuotaLens Antigravity companion

   [Service]
   ExecStart=/usr/bin/python3 %h/quotalens/antigravity.py serve
   Restart=on-failure

   [Install]
   WantedBy=default.target
   ```

   Then start it, also after reboots:

   ```sh
   systemctl --user daemon-reload
   systemctl --user enable --now quotalens
   sudo loginctl enable-linger "$USER"
   ```

6. Add HTTPS. The script listens on `127.0.0.1:8787` only, so pick one:

   - **Tailscale** (no domain, nothing public): install it on the server and the phone, then run `sudo tailscale serve --bg 8787`. It prints an `https://….ts.net` address.
   - **Caddy** (needs a domain pointing at the server and ports 80 and 443 open): add this to `/etc/caddy/Caddyfile`, then run `sudo systemctl reload caddy`.

     ```
     quota.example.com {
         reverse_proxy 127.0.0.1:8787
     }
     ```

7. Print the link for the app, using your own address:

   ```sh
   python3 ~/quotalens/antigravity.py link https://quota.example.com
   ```

8. In QuotaLens, open **Providers → Google Antigravity → Connect server** and paste the whole link.

The link contains the token, so treat it like a password. If it leaks, run the `link` command again with `--new` and paste the new link.

## If something is wrong

| The app says | Check |
| --- | --- |
| Nothing is saved yet | Step 4. Does `~/.quotalens/quota.json` exist? |
| The server could not be reached | `systemctl --user status quotalens`, then `curl -i http://127.0.0.1:8787/quota` on the server. `401` means it is running. |
| No valid HTTPS certificate | Step 6. With Tailscale, enable HTTPS certificates in its admin console. |
| The server refused this link | Run `link` again and paste the new output. |

## Google's rules

A [November 2026 forum answer](https://discuss.ai.google.dev/t/policy-clarification-using-agy-p-usage-output-format-json-for-a-personal-local-dashboard-google-ai-pro/203369) says that apps that wrap `agy`, or loops that poll it, are not supported and risk action under the Terms of Service. It says that running the command yourself and reading a file you saved is fine. This companion is built around that: do not put step 4 in cron. The answer does not cover the status line, so some risk remains.

## Test

```sh
python -m unittest discover -s companion
```
