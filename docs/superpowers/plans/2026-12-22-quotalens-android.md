# QuotaLens Android implementation plan

**Goal**  
Build the approved Android quota dashboard and track manually recorded readings on the phone.

**Architecture**  
GoRouter owns tab and detail navigation. Riverpod manages a persisted collection of quota snapshots and settings. Flutter owns the connected screens and Android renders launcher widgets from a local projection of the same data.

**Design**  
Use Figma canvas 168:2 and the palettes and typography in `quotalens_design_system.md`.

## Tasks

- [x] Define the on-device snapshot store in `lib/quota.dart`. Preserve the difference between unavailable and zero, timestamp manual readings, flag expired windows, and keep sample metrics separate from saved readings.
- [x] Implement the routes in `lib/main.dart` and compose the Figma screens with shared components. Verify indexed motion in both directions, provider detail navigation, and light and dark rendering at phone widths. Disable custom transitions when the system requests reduced motion.
- [x] Wire provider links, quota entry, historical charts and export, in-app alert rules, and persisted appearance settings. Verify manual readers can save and reload readings.
- [x] Project current readings into small, medium and large Android launcher widgets. Compile Android resources and native Kotlin.
- [ ] Verify the APK build and launcher behavior on Android. The local Gradle environment could not complete the APK build.

## Validation

Run Flutter tests, static analysis, and an Android APK build. Focus tests on zero versus missing values, expired snapshots, preserving local readings when sample mode is toggled, tab direction, and opening provider detail from the overview.
