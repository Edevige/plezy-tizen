# Plezy for Samsung Tizen 10.0 — Technical Reference

Technical documentation for the **`Edevige/plezy-tizen`** fork of [`edde746/plezy`](https://github.com/edde746/plezy) targeting Samsung Smart TVs running Tizen 10.0. For step-by-step sideloading instructions, see [`README.md`](README.md#tizen-100-port--tv-sideloading-guide). For the original design plan and implementation addendum, see [`docs/TIZEN_PORT_PLAN.md`](docs/TIZEN_PORT_PLAN.md).

---

## 1. Target Hardware & OS

| Property | Value |
|---|---|
| Model | Samsung **QE65S90FATXZT** (2025 65" S90F QD-OLED, European model) |
| Operating System | **Tizen 10.0** (One UI Tizen; shipped with Tizen 9.0, OTA upgraded to 10.0) |
| Manifest `api-version` | `10.0` (`tizen/tizen-manifest.xml`) |
| Profile | `<profile name="tv"/>` |
| Architecture | 32-bit `arm` (`armel`) — Tizen TV native plugins (including `video_player_videohole`) target `armel` |
| Package ID / App ID | `com.edde746.plezy` (matches `android/app/build.gradle.kts`) |
| Version | `2.26.0` (matches `pubspec.yaml` `2.26.0+160`) |
| GCC Toolchain Note | Samsung TVs through **2025 models** use **GCC 9.2.0**; **2026 models** introduced **GCC 14.2.0**. Because the S90F is a 2025 model upgraded via OTA to Tizen 10.0, CI installs `NativeToolchain-Gcc-9.2` and runtime behavior should be verified on device. |

---

## 2. Architecture Overview & Key Files

The port keeps upstream Plezy diffs surgical so upstream updates stay straightforward to merge.

### Added Files

| Path | Purpose |
|---|---|
| `tizen/App.cs` | Minimal C# `FlutterApplication` entry point |
| `tizen/Runner.csproj` | `Tizen.NET.Sdk/1.1.7` host project (`TargetFramework=tizen80`) |
| `tizen/tizen-manifest.xml` | Tizen 10.0 TV manifest with public-level privileges only |
| `tizen/shared/res/ic_launcher.png` | 512×512 launcher icon resized from `assets/plezy.png` |
| `tizen/.gitignore` | Excludes ephemeral build files (including `tizen_dotnet_project.yaml`) |
| `scripts/tizen/build_tpk.sh` | Local `.tpk` build wrapper (`flutter-tizen build tpk`) |
| `scripts/tizen/sign_and_install.sh` | Re-sign (optional) and sideload `.tpk` via `sdb` / `tizen` |
| `.github/workflows/tizen-build.yml` | SHA-pinned GitHub Actions workflow building Tizen 10.0 `.tpk` |
| `lib/mpv/player/platform/player_tizen.dart` | `PlayerTizen` (`video_player_videohole`) implementing Plezy's `Player` interface + `PlayerTizen.audio()` no-op stub |
| `lib/services/tizen_subtitle_parser.dart` | Pure-Dart parser for external `.srt`, `.vtt`, and `.ass`/`.ssa` plain-text cues |
| `lib/widgets/tizen_subtitle_overlay.dart` | Flutter overlay rendering embedded text captions and external sidecars with live Plezy subtitle styling |
| `lib/services/tizen_playback_profile.dart` | QE65S90F Direct Play capability profile, `TizenPlaybackMode`, `TizenTranscodeProtocol` (`hls` default) |
| `test/mpv/player_tizen_test.dart` | Unit tests for `PlayerTizen` state, track selection, subtitles, Watch Together sync, timeout, surface layout, and errors |
| `test/services/tizen_subtitle_parser_test.dart` | Unit tests for SRT/VTT/ASS parsing and overlap cue lookup |
| `test/services/tizen_playback_profile_test.dart` | Unit tests for S90F video/container/DV/audio/subtitle evaluation |
| `test/focus/transport_keys_test.dart` | Unit tests for media transport, stop, channel, and `XF86Exit` keys |

### Key Modified Files

| Path | Change |
|---|---|
| `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml` | Add `video_player_videohole` + 7 `*_tizen` plugins; exclude `tizen/**` from analyzer |
| `lib/utils/platform_detector.dart` | `PlatformDetector.isTizen()` (`TIZEN_BUILD` dart-define or `TIZEN_API_VERSION` env var); forces `isTV() == true`, `isDesktopOS() == false`, `supportsExternalPlayers() == false`, `supportsAudioPassthrough() == false`, `supportsPictureInPicture() == false` |
| `lib/database/app_database.dart` | Guard `migrateLegacyDesktopDatabase` on Tizen; document `sqlite3 3.5.0` build-hook contract |
| `lib/main.dart` | Guard `_sentryNativeDatabasePath`, skip `DownloadStorageService` and `TrackerCoordinator` init on Tizen |
| `lib/mpv/models.dart` | Add `PlayerError.decodeFailed = 'decode-failed'` |
| `lib/mpv/player/player.dart`, `lib/mpv/player/player_native.dart` | Route `Player()` / `Player.audio()` to `PlayerTizen` when `PlatformDetector.isTizen()`; exclude Tizen from Linux video plane |
| `lib/mpv/video.dart` | Render `player.buildVideoSurface()` + `TizenSubtitleOverlay(player: player)` behind controls when `player is PlayerTizen` |
| `lib/screens/video_player/tv_background_suspend_policy.dart`, `lib/screens/video_player/parts/lifecycle.dart`, `lib/screens/video_player/media_controls_screen_controller.dart` | Extend TV background suspend/resume policy to Tizen |
| `lib/widgets/video_controls/widgets/performance_overlay/performance_stats.dart` | Label `'AVPlay'` in performance overlay |
| `lib/services/settings_service.dart`, `lib/screens/settings/playback_settings_screen.dart`, `lib/i18n/**` | Add `tizenPlaybackMode` and `tizenBurnComplexSubtitles` prefs, Settings tiles, and localized strings (23 locales synced) |
| `lib/services/plex_client.dart` | Support HLS (default) and optional MPEG-DASH (`start.mpd`, `protocol=dash`) transcode on Tizen, gate burn-in on `tizenDecision.burnSubtitle`, and ensure direct-play URLs include `?X-Plex-Token=` (idempotent guard) |
| `lib/screens/video_player/parts/errors.dart`, `lib/screens/video_player_screen.dart` | Automatic decode-error fallback latch (`_tizenDecodeFallbackUsed`) on `PlayerError.decodeFailed` with preserved error details (`_tizenDecodeFallbackError`); guard `hdr-enabled`; channel/stop/exit key handling |
| `lib/focus/transport_keys.dart`, `lib/focus/key_event_utils.dart`, `lib/focus/dpad_navigator.dart` | Add `isMediaStopKey`, `classifyChannelKey`, `isTizenExitKey`; down-only `XF86Back` handling for `backkey_handled_` |
| `lib/screens/libraries/tabs/library_browse_tab.dart` | Channel Up/Down & Page Up/Down library scrolling (`±0.8 × viewportDimension`) |
| `lib/screens/main_screen.dart` | Root Back / `XF86Exit` confirmation dialog calling `AppExitService.requestExit()` |
| Guards & v1 feature hiding | `theme_provider.dart`, `gamepad_service.dart`, `media_controls_manager.dart`, `prefs_recovery.dart`, `device_identity.dart`, `logs_screen.dart`, `linux_keep_alive.dart`, `side_navigation_rail.dart`, `download_manager_service.dart`, `navigation_tabs.dart`, `settings_screen.dart`, `action_buttons.dart`, `media_context_menu.dart`, `download_status_icon.dart`, `download_utils.dart`, `multi_server_provider.dart`, `libraries_provider.dart`, `media_navigation_helper.dart`, `profile_session_screen.dart`, `tracker_coordinator.dart`, `services_settings_screen.dart` |

---

## 3. `flutter-tizen` `3.50.1-tizen.1.0.2` & C# Host Template

- **Always use `flutter-tizen`** (not plain `flutter`) for `pub get`, `build`, `run`, and `test` when building Tizen targets — plain `flutter pub get` skips generating Tizen plugin registrants and causes `MissingPluginException` at runtime.
- **C# host required:** Samsung Smart TVs require the default C# (.NET) host template (`--tizen-language cpp` is incompatible with TV devices).
- **`tizen/Runner.csproj`:** Uses `<Project Sdk="Tizen.NET.Sdk/1.1.7">` and `<TargetFramework>tizen80</TargetFramework>` because `Tizen.Flutter.Embedding` `1.3.0` targets `netstandard2.0;tizen40;tizen80;tizen90` (referencing `Tizen.NET` `9.0.0.16760`). Do **not** set `tizen100` until `Tizen.Flutter.Embedding` adds that TFM.
- **`tizen/App.cs`:** Subclasses `Tizen.Flutter.Embedding.FlutterApplication`, sets `IsPointingDeviceSupport = true` and `IsFloatingMenuSupport = true` before `base.OnCreate()`, calls `GeneratedPluginRegistrant.RegisterPlugins(this)`, and promotes `libflutter_plugins.so` to `RTLD_GLOBAL` (because .NET `DllImport` loads it with `RTLD_LOCAL` while `video_player_videohole` resolves `ffi_*` symbols via `DynamicLibrary.process()`).
- **No `Tizen.TV.InputDevice` C# API:** `tizen.tvinputdevice.registerKey(...)` is strictly a Web/JavaScript API. In `flutter-tizen`, `FlutterTizenView` automatically grabs all 28 `XF86*` TV keys via `ecore_wl2_window_keygrab_set(..., ECORE_WL2_WINDOW_KEYGRAB_TOPMOST)` and dispatches them directly to Flutter.
- **`tizen/tizen-manifest.xml` public privileges (no Partner-only `drmplay`):**
  - `http://tizen.org/privilege/internet`
  - `http://tizen.org/privilege/network.get`
  - `http://tizen.org/privilege/display`
  - `http://tizen.org/privilege/mediastorage`
  - `http://tizen.org/privilege/externalstorage`
  - `http://tizen.org/privilege/appmanager.launch`
  - `http://tizen.org/privilege/tv.inputdevice`

---

## 4. Video Backend (`video_player_videohole` `0.6.3`)

`video_player_videohole` uses Tizen's public CAPI MediaPlayer (`libcapi-media-player.so.0`) with a hardware videohole overlay (`PLAYER_DISPLAY_TYPE_OVERLAY`) instead of `video_player_avplay`'s private `PlusPlayer` GStreamer stack:

- **Why not `video_player_avplay`:** Under a Samsung Public developer certificate, `PlusPlayer` fails to prepare clear Direct Play MP4/MKV and HLS streams (`libclearkey.so.0: Operation not permitted`, `flutter-tizen/plugins#1206`) and hangs silently for 30 s because `OnPrepareDone(false)` never emits an error event.
- **Public-cert compatible:** Non-DRM MP4/MKV Direct Play, HLS (default), and MPEG-DASH all play without a Partner certificate while keeping hardware overlay decoding for 4K/HDR content and omitting the 18 PlusPlayer/GStreamer `.so` files and per-OS `api-version` binary lock.
- **Separate platform-interface import:** Import `package:video_player_videohole/video_player_platform_interface.dart` alongside `package:video_player_videohole/video_player.dart` for `VideoFormat`, `DurationRange`, and `VideoPlayerOptions`.
- **No `.networkUrl()` constructor:** Use `VideoPlayerController.network(dataSource, ...)`. `VideoPlayerValue.duration` is `DurationRange` (use `.end`), `value.caption` is a singular `Caption`, `value.buffered` is `int`, and `videoTracks` / `audioTracks` / `textTracks` are async getters returning `Track` subclasses without `mimetype`.
- **HTTP headers (`media_player.cc`):** `video_player_videohole` reads only exact-case `"Cookie"` and `"User-Agent"` keys from `httpHeaders`. `PlayerTizen.buildHttpHeaders` canonicalizes those keys, and `PlexClient` keeps `X-Plex-Token` in the URL query string (`?X-Plex-Token=...`).
- **Layout & `boxFitMode`:** `video_player_videohole` sizes the overlay from the `VideoPlayer` widget's `RenderBox` bounds (`PLAYER_DISPLAY_MODE_DST_ROI`). `PlayerTizen.buildVideoSurface()` listens to a `_surfaceRevision` notifier and applies contain/cover/fill sizing using `AspectRatio` and `LayoutBuilder` + `OverflowBox` (never `FittedBox`, which hides scaled dimensions from `RenderBox.size`).
- **Initialize timeout & error reporting:** `PlayerTizen.open()` wraps `backend.initialize()` in a 20 s timeout and emits `PlayerError.decodeFailed` with diagnostic details on failure or timeout.
- **Control limitations:**
  - `seekTo()` temporarily resets speed to `1.0` when `rate != 1.0`, then restores it.
  - `setPlaybackSpeed()` may be rejected within the final 3 seconds of a video.
- **Transcode protocol default (HLS):** `defaultTizenTranscodeProtocol()` in `lib/services/tizen_playback_profile.dart` defaults to `TizenTranscodeProtocol.hls`. Pass `--transcode-protocol dash` to `scripts/tizen/build_tpk.sh` (which sets `--dart-define=TIZEN_TRANSCODE_PROTOCOL=dash`) to request MPEG-DASH instead.

---

## 5. QE65S90F Direct Play Profile Matrix

Evaluated in `lib/services/tizen_playback_profile.dart` (`TizenPlaybackProfile.evaluate`):

| Dimension | Direct Play | Transcoded (Default: HLS) |
|---|---|---|
| **Video Codecs** | `h264`/`avc`/`avc1`, `h265`/`hevc`/`hev1`/`hvc1`, `av1`/`av01`, `vp9`/`vp09` | Any other non-empty codec |
| **Containers** | `mkv`, `matroska`, `mp4`, `mov`, `m4v`, `webm`, `ts`, `mpegts`, `avi`, `mpg`, `mpeg`, `vob`, `ps`, `3gp`, `flv`, `asf` | Unknown/exotic containers |
| **HEVC Container Rule** (Samsung 2025 spec) | `mkv`, `matroska`, `mp4`, `ts`, `mpegts` only | HEVC inside `mov`, `avi`, `webm`, `flv`, etc. |
| **HDR / Dolby Vision** | `HDR10`, `HDR10+`, `HLG`; DV **Profile 7 / 8** (HDR10 base layer) | DV **Profile 5** (no HDR10 base layer; Samsung TVs lack Dolby Vision) |
| **Audio Codecs** | `aac`, `ac3`, `eac3`/`ec3`/`eac3joc`/`ec3joc` (Atmos via DD+), `flac`, `opus`, `mp3`, `pcm`/`lpcm`/`pcm_s16le`/`pcm_s24le`/`pcm_s32le`/`pcm_f32le`, `vorbis` | `dts`, `dca`, `dtshd`, `dtsx`, `truehd`, `mlp`, `mlpa`, `wma*`, `amr*`, `qcelp`, or any unknown codec |
| **Subtitles** | External sidecars (`.srt`, `.vtt`, `.ass`) and embedded text rendered by `TizenSubtitleOverlay` | Embedded `ass`/`ssa` or image (`PGS`, etc.) **only when** *"Burn in complex subtitles (ASS/PGS)"* is enabled in Settings |

**Settings overrides** (`Settings > Video Playback`, device-local and registered in `_resetOnlyPrefs`):
- **Playback Mode (`tizen_playback_mode`):** `Auto (S90F Profile)` (default) / `Force Direct Play` / `Force Transcode`
- **Burn in complex subtitles (ASS/PGS) (`tizen_burn_complex_subtitles`):** `false` (default)

**Tizen decode-error fallback:** When `PlayerTizen` emits `PlayerError.decodeFailed` (`'decode-failed'`), `lib/screens/video_player/parts/errors.dart` automatically retries once via server transcode (per-item latch `_tizenDecodeFallbackUsed`), unless playing live/offline, already transcoding, or set to `Force Direct Play`. If the retry also fails, the fallback error detail (or original error) is surfaced on screen instead of being discarded.

---

## 6. Samsung Smart Remote Key Mapping

`flutter-tizen/embedder` (`key_mapping.cc`, `flutter_tizen_view.cc`) translates Tizen `XF86*` symbols to Flutter events:

| Remote Key / Tizen Symbol | Flutter Mapping | Plezy Action |
|---|---|---|
| `XF86Back` (Return/Back) | `LogicalKeyboardKey.escape` (`0x0010000001b`, **not** `goBack`) | Handled **on key-down** so `FlutterTizenView::OnKey` latches `backkey_handled_` and avoids premature double-`PopRoute()`. Root screen opens localized **Exit Plezy?** confirmation dialog. |
| `XF86Exit` (scan `0x000000b6`) | `PhysicalKeyboardKey.usbHidUsage == 0x000c0094` (absent from logical map; `isTizenExitKey`) | Exits player if playing; opens **Exit Plezy?** confirmation dialog on root screen (`AppExitService.requestExit()`). |
| `Return` / `Select` | `enter` / `select` | Activate focused item |
| `XF86PlayBack` | `LogicalKeyboardKey.mediaPlayPause` | Toggle play/pause (`TransportCommand.toggle`) |
| `XF86AudioPlay` / `XF86AudioPause` | `mediaPlay` / `mediaPause` | Directed play / pause |
| `XF86AudioStop` | `mediaStop` (`isMediaStopKey`) | Stop & exit player back to detail/library screen |
| `XF86AudioForward` / `XF86AudioRewind` | `mediaFastForward` / `mediaRewind` | Skip forward / backward |
| `XF86AudioNext` / `XF86AudioPrev` | `mediaTrackNext` / `mediaTrackPrevious` | Chapter / skip |
| `XF86ChannelUp` / `XF86RaiseChannel` | `channelUp` (`classifyChannelKey`) | Playback: next chapter (else next episode / skip). Library browse: scroll up `0.8 × viewportDimension`. |
| `XF86ChannelDown` / `XF86LowerChannel` | `channelDown` (`classifyChannelKey`) | Playback: previous chapter (else previous episode / skip). Library browse: scroll down `0.8 × viewportDimension`. |

---

## 7. Plugin Dependency Pins & `sqlite3 3.5.0`

All 7 companion `*_tizen` plugins are **non-endorsed** (`Endorsed = No`) and must be declared explicitly in `pubspec.yaml`:

| Package | Constraint | Notes |
|---|---|---|
| `video_player_videohole` | `^0.6.3` | Tizen CAPI MediaPlayer with hardware videohole overlay (`PLAYER_DISPLAY_TYPE_OVERLAY`) |
| `shared_preferences_tizen` | `^2.3.5` | Preferences storage |
| `path_provider_tizen` | `^2.3.3` | App directories |
| `connectivity_plus_tizen` | `^1.3.3` | **Warning:** Upstream README notes incorrect connection status on TV; no VPN/multi-connection/satellite support |
| `device_info_plus_tizen` | `^1.4.3` | Device info plugin |
| `package_info_plus_tizen` | `^1.1.2` | **Pinned:** `1.2.0+` requires `package_info_plus_platform_interface ^4.1.0`, while `package_info_plus ^9.0.0` requires `^3.2.1` |
| `wakelock_plus_tizen` | `^2.0.0` | **Pinned:** `2.1.x+` requires `wakelock_plus_platform_interface ^1.5.0+`, while vendored `packages/wakelock_plus` pins `1.4.0` |
| `url_launcher_tizen` | `^2.1.9` | Requires `http://tizen.org/privilege/appmanager.launch` |

**Drift / `sqlite3 3.5.0` build hooks:** `sqlite3 3.5.0` (required by `drift`) removed `package:sqlite3/open.dart` in `3.0.0` in favor of Dart build hooks. Do **not** add `open.overrideFor`. By default, `sqlite3` downloads a prebuilt Linux ARM `armhf` binary (`ld-linux-armhf.so.3`) and `flutter-tizen`'s `rewriteNativeAssetsManifest()` rewrites bundled asset paths to `/opt/usr/globalapps/<packageId>/lib/`, which both breaks on retail Samsung TVs (different install path) and mismatches Tizen's `armel` (`ld-linux.so.3`) ABI. To keep desktop Linux builds and `flutter test` unaffected, `scripts/tizen/build_tpk.sh` temporarily injects `hooks.user_defines.sqlite3` (`source: system`, **absolute** `name_linux: /usr/lib/libsqlite3.so.0` — relative `'libsqlite3.so.0'` gets wrapped into `'liblibsqlite3.so.0.so'`) into `pubspec.yaml` during TPK builds, restores `pubspec.yaml` byte-for-byte on exit, clears stale native-asset hook caches, and verifies that the output `.tpk` omits `lib/libsqlite3.so` and maps `package:sqlite3/src/ffi/libsqlite3.g.dart` to `["system", "/usr/lib/libsqlite3.so.0"]`.

---

## 8. Building Locally, CI Workflow & Testing

### Local Build

```bash
./scripts/tizen/build_tpk.sh [-s <security-profile>] [--release|--profile|--debug] [--transcode-protocol dash|hls] [--no-pub]
./scripts/tizen/sign_and_install.sh [--no-sign] [--use-tizen-install] <path-to.tpk> <TV_IP> [security-profile]
```

Only `scripts/tizen/build_tpk.sh` passes `--dart-define=TIZEN_BUILD=true` and `--dart-define=ENABLE_SENTRY=false` automatically (`sign_and_install.sh` signs and installs an existing `.tpk`).

### GitHub Actions CI (`.github/workflows/tizen-build.yml`)

- Runs on `ubuntu-22.04` (required by Tizen SDK CLI packages such as `libncurses5` and `python3.8`).
- All external actions and `flutter-tizen` (`3.50.1-tizen.1.0.2`, commit `c4ba92f671c599550d677777cde50c43fa4bfe44`) are **40-char SHA-pinned**; `permissions: contents: read` and `persist-credentials: false` pass `scripts/checks/check_workflow_security.py` and `scripts/checks/check_workflow_action_pins.py`.
- Installs .NET 8.0, `web-cli_Tizen_SDK_10.0_ubuntu-64.bin`, `NativeToolchain-Gcc-9.2`, `IOT-Headed-6.0-NativeAppDevelopment-CLI`, `IOT-Headed-6.5-NativeAppDevelopment-CLI`, and attempts `TIZEN-10.0-NativeAppDevelopment-CLI`.
- Creates an **ephemeral CI-only certificate** inside `dbus-run-session` + `gnome-keyring-daemon` so the build succeeds without secrets. The uploaded artifact **`plezy-tizen-10-arm-tpk`** **must be re-signed locally** with your Samsung Distributor certificate (containing your TV's DUID) via `scripts/tizen/sign_and_install.sh`.

### Verification & Unit Tests

```bash
bash scripts/run_tests.sh \
  test/utils/platform_detector_test.dart \
  test/mpv/player_tizen_test.dart \
  test/services/tizen_subtitle_parser_test.dart \
  test/screens/video_player/tv_background_suspend_policy_test.dart \
  test/services/tizen_playback_profile_test.dart \
  test/focus/transport_keys_test.dart

python3 scripts/checks/check_workflow_security.py
python3 scripts/checks/check_workflow_action_pins.py
python3 scripts/checks/check_hardcoded_strings.py
python3 scripts/checks/clean_translations.py --check --strict
```

### Explicitly Unverified on Physical Hardware

Because neither the Tizen SDK nor a physical QE65S90FATXZT is attached to the development sandbox, validate these items once sideloaded:

1. Exact `TIZEN-10.0-NativeAppDevelopment-CLI` package availability on headless `ubuntu-22.04` CI runners.
2. Whether `sqlite3 3.5.0`'s bundled `libsqlite3.arm.linux.so` loads cleanly on Tizen 10.0 `armel` (or needs `hooks.user_defines.sqlite3` with `/usr/lib/libsqlite3.so.0`).
3. Whether clear **MP4/MKV direct play** and **MPEG-DASH transcode** succeed under a Public developer certificate on Tizen 10.0 S90F (and whether HLS is strictly blocked without a Partner cert).
4. Exact QE65S90F One UI Tizen 10.0 Developer Mode menu wording and `sdb shell 0 getduid` behavior.
5. Whether the physical S90F remote emits `XF86PlayBack` vs. unmapped `XF86AudioPlayPause`, and whether Samsung displays a "Not Available" toast on dedicated media keys.
6. Runtime compatibility of `TargetFramework=tizen80` and `NativeToolchain-Gcc-9.2` on the 2025 S90F running Tizen 10.0 OTA firmware.
7. Exact per-codec bitrate/audio limits (`FLAC`, `Opus`, `PCM`, `VP9`) and live AVPlay `decodeFailed` auto-fallback behavior.

---

## 9. Licensing & Branding

- Code is licensed under **GPL-3.0** (see [`LICENSE`](LICENSE)).
- The Plezy name and logo are covered by [`TRADEMARKS.md`](TRADEMARKS.md). Personal-use builds sideloaded onto your own TV do not require rebranding.
- `scripts/tizen/build_tpk.sh` passes `--dart-define=ENABLE_SENTRY=false` so crash reports are never sent to upstream `bugs.plezy.app`.

---

## 10. Merging Upstream Plezy Updates

This repository preserves the full `edde746/plezy` git history with remotes configured as `upstream` (`https://github.com/edde746/plezy.git`) and `origin` (`https://github.com/Edevige/plezy-tizen.git`).

```bash
git fetch upstream
git merge upstream/main
```

After merging, double-check:
1. `tizen/tizen-manifest.xml` version matches `pubspec.yaml`.
2. `wakelock_plus_tizen` and `package_info_plus_tizen` pins remain compatible if upstream updates `packages/wakelock_plus` or `package_info_plus`.
3. `lib/i18n/` changes keep Tizen keys via `python3 scripts/checks/clean_translations.py && dart run slang`.
4. All Tizen unit tests and CI workflow checks pass.
