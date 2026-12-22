# QuotaLens

An Android app that shows how much of your Claude, ChatGPT and Antigravity subscription quota is left, and when each window resets.

## Features

- Session and weekly limits for each provider, with reset countdowns
- History, analytics and a depletion estimate
- Small, medium and large home-screen widgets
- Low-quota, reset and stale-reading alerts
- CSV and JSON export
- Light and dark themes with three accent colors

## How quotas are read

| Provider | On the phone | With the optional companion |
| --- | --- | --- |
| Claude | Sign in on claude.ai inside the app | Claude Code Status Line |
| ChatGPT and Codex | Sign in on chatgpt.com inside the app | Codex App Server |
| Antigravity | Enter readings by hand | Antigravity CLI Status Line |

To connect a provider, open **Providers**, tap **Sign in**, and sign in on the provider's own website. Use your email, because Google blocks its sign-in button inside other apps. To set up the desktop companion, see [companion/README.md](companion/README.md).

### Privacy and risk

- Readings, an account ID and an account label are stored on the phone. Your sign-in session stays in the app's WebView, and QuotaLens never sees your password.
- Phone sign-in uses undocumented endpoints that can change at any time.
- Anthropic's and OpenAI's consumer terms restrict automated access. A provider could limit or suspend an account used this way.

QuotaLens is not affiliated with Anthropic, OpenAI or Google.

## Build and test

You need Flutter with Dart 3.13.7 or later and the Android SDK.

```sh
flutter pub get
flutter run
flutter analyze
flutter test
flutter build apk --release
python -m unittest discover -s companion -v
```

## Project layout

| Path | Contents |
| --- | --- |
| `lib/` | App screens, state and theme |
| `lib/sync/` | Sign-in, usage parsing, storage and companion sync |
| `android/` | Home-screen widgets, background refresh and notifications |
| `companion/` | Optional desktop collector and server |
| `test/` | Unit and layout tests |
| `quotalens_design_system.md` | Design tokens and component rules |
