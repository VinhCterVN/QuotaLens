# QuotaLens

An Android app that shows how much of your Claude, ChatGPT and Antigravity subscription quota is left, and when each window resets.

<p align="center">
  <img src="docs/images/overview.png" width="30%" alt="Overview page with quota rings for each provider">
  <img src="docs/images/analytics.png" width="30%" alt="Analytics page with quota history charts">
  <img src="docs/images/settings.png" width="30%" alt="Settings page with a live card preview">
</p>

## Features

- Session and weekly limits for each account, with reset countdowns
- Several Claude or ChatGPT accounts side by side
- History, analytics and an optional estimate of when quota reaches 0%, with every account on one chart and a switch for each line
- Charts you can zoom and drag with two fingers, or open in a large popup
- Overview cards as bars, progress rings, a double ring in your own colors, pie charts or a line chart
- Strip, small, medium and large home-screen widgets that adapt when resized, with a live reset countdown and light, dark or automatic theme
- Low-quota, reset and stale-reading alerts
- CSV and JSON export
- Light and dark themes with three accent colors and adjustable page title weight

## How quotas are read

| Provider | How |
| --- | --- |
| Claude | Sign in on claude.ai inside the app |
| ChatGPT and Codex | Sign in on chatgpt.com inside the app |
| Antigravity | Connect your own server that runs the Antigravity CLI, or enter readings by hand |

To connect a provider, open **Providers**, tap **Sign in** (or **Add account** for another one), and sign in on the provider's own website. Use your email, because Google blocks its sign-in button inside other apps.  Each account gets its own browser session. A second account needs a recent Android System WebView.

Antigravity has no website QuotaLens can read, and [its terms](https://antigravity.google/terms) treat using its sign-in tokens in other tools as grounds for suspension. Instead, a small script on your server shares the quota that the official CLI prints. See [companion/README.md](companion/README.md).

### Privacy and risk

- Readings, an account ID and an account label are stored on the phone. Your sign-in session stays in the app's WebView, and QuotaLens never sees your password.
- Phone sign-in uses undocumented endpoints that can change at any time.
- Anthropic's and OpenAI's consumer terms restrict automated access. A provider could limit or suspend an account used this way.

QuotaLens is not affiliated with Anthropic, OpenAI or Google. Provider logos are trademarks of their owners; the image files come from [LobeHub Icons](https://github.com/lobehub/lobe-icons) (MIT).

## Build and test

You need Flutter with Dart 3.13.7 or later and the Android SDK.

```sh
flutter pub get
flutter run
flutter analyze
flutter test
flutter build apk --release
python -m unittest discover -s companion

```

## Project layout

| Path | Contents |
| --- | --- |
| `lib/` | App screens, state and theme |
| `lib/sync/` | Sign-in, usage parsing, and storage |
| `android/` | Home-screen widgets, background refresh and notifications |

| `companion/` | Antigravity script for your server |
| `test/` | Unit and layout tests |
| `quotalens_design_system.md` | Design tokens and component rules |
