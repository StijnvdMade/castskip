# CastSkip (Flutter / Android / OxygenOS 16)

A small local-only Flutter app that attaches to an **already running YouTube session** on a Chromecast and mirrors the working Python PoC:

1. TLS Cast V2 connection to Chromecast port `8009`.
2. Read active receiver status; do **not** launch or replace the current Cast app.
3. Send `getMdxSessionStatus` on `urn:x-cast:com.google.youtube.mdx`.
4. Read YouTube `screenId`.
5. Bind to the undocumented YouTube Lounge API.
6. Long-poll `onAdStateChange`.
7. Only send `skipAd` when `isSkipEnabled == true`.

Default Chromecast IP: `10.0.0.2`. It is editable in the app and stored across foreground-service restarts.

## Requirements

- Flutter **3.44.0+** / Dart 3.12+ (required by `flutter_foreground_task 11.x`).
- Android SDK 36 installed.
- Java 17.
- Phone and Chromecast on the same LAN/Wi-Fi.
- Start casting YouTube **before** starting CastSkip monitoring.

## Build (Windows)

Omdat deze bronbundel in een omgeving zonder Flutter SDK is gegenereerd, staat de binaire `gradle-wrapper.jar` niet in de zip. Het meegeleverde script maakt die **lokaal uit jouw Flutter-installatie** en haalt daarna de packages op:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\bootstrap_windows.ps1
flutter run
```

Release APK:

```powershell
flutter build apk --release
```

APK:

```text
build/app/outputs/flutter-apk/app-release.apk
```

For a quick development install:

```bash
flutter run
```

## OxygenOS 16

The app uses an Android `connectedDevice` foreground service and keeps a wake lock + Wi-Fi lock. A persistent notification is expected while monitoring is active.

For best reliability on OnePlus/OxygenOS:

- allow notification permission;
- tap **Sta achtergrondactiviteit toe** in the app and exempt CastSkip from battery optimization;
- if your OxygenOS build exposes it, enable **Allow background activity** / **Auto launch** for CastSkip;
- optionally lock CastSkip in Recents if OxygenOS still kills it.

Swiping/force-stopping the app from Android Settings can still terminate the service.

## Android 16 local LAN access

The project targets SDK 36. Android 16 local-network protection is currently opt-in, so normal builds can still open the direct TCP connection to `10.0.0.2` with `INTERNET`. The manifest also declares `NEARBY_WIFI_DEVICES` for compatibility/testing. Android 17 changes this model and will require the newer local-network permission when targeting SDK 37+.

## UI

- **Start monitoring**: start foreground monitor.
- **Stop monitoring**: stop it.
- **Skip ad now**: manually send Lounge `skipAd` if the app already has a bound YouTube Lounge session.
- Notification also has **Skip ad** and **Stop** buttons.
- Log shows connection state, ad-state events, retries, and successful skip sends.

## Important

YouTube Lounge is undocumented/private and can change without notice. HTTP 2xx only proves YouTube accepted the Lounge request; the TV is the final authority on whether the ad actually changed.

The app deliberately does **not** print Lounge tokens, SID, gsessionid, full Lounge URLs, or response bodies to logs.
