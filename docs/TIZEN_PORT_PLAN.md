# Plezy → Tizen OS 10.0 Port Plan

> **Target device:** Samsung **QE65S90FATXZT** (2025 65" S90F QD-OLED) running **Tizen 10.0** (`api-version="10.0"`, `arm`/`armel`, TV profile)  
> **Upstream repository:** [edde746/plezy](https://github.com/edde746/plezy) (GPL-3.0)  
> **Dedicated port repository:** [Edevige/plezy-tizen](https://github.com/Edevige/plezy-tizen)  
> **Primary docs reference:** [Samsung Tizen OS Docs](https://samsungtizenos.com/docs/) (`Samsung/tizen-docs`, `flutter-tizen/flutter-tizen`, `flutter-tizen/plugins`)

---

## 1. Settled Design Decisions (`/grill-me` Rounds 1–3)

| Dimension | Agreed Decision |
|---|---|
| **Architecture** | **Flutter-Tizen port** — fork `edde746/plezy` and add an additive `tizen/` C# (.NET) TV runner target via `flutter-tizen` (Flutter 3.47+ / 3.50.x). Keep upstream diffs minimal and surgical so upstream Plezy updates stay easy to merge. |
| **Target Device & OS** | **Samsung QE65S90FATXZT** (2025 65" S90F QD-OLED) running **Tizen 10.0 only** (`api-version="10.0"`, `arm`/`armel`, TV profile). |
| **Video Backend** | **Samsung native AVPlay / PlusPlayer** (`video_player_avplay: ^0.8.15`) implemented as `PlayerTizen` behind Plezy's `Player` interface (4K UHD / HDR10+ / Dolby Atmos hardware decode, audio & subtitle track switching, extensible for `libmpv` later). |
| **Direct Play & Transcoding** | **Smart S90F capability profile + auto-fallback + Settings override**: Direct Play `H.264`, `HEVC`, `AV1`, `VP9` + `HDR10`/`HDR10+`/`HLG` + `AAC`, `AC3`, `EAC3`/Atmos, `FLAC`, `Opus`, `MP3`, `PCM`; auto-transcode unsupported audio/containers (e.g., `DTS`, `DTS-HD`, `TrueHD`) via Plex; automatic HLS transcode fallback on AVPlay decode errors. Settings override: `Auto (S90F Profile)` / `Force Direct Play` / `Force Transcode`. |
| **Subtitles** | **Flutter-rendered subtitle overlay** for both embedded AVPlay `SubtitlesInfo` (text & bitmap) and Dart-parsed external `.srt` / `.vtt` / `.ass` (plain-text cues) sidecars (zero transcode), plus an optional Settings toggle: **"Burn in complex subtitles (ASS/PGS)"** via Plex transcode. |
| **Media Servers & v1 Scope** | **Plex** prioritized & verified (PIN/QR sign-in via `plex_pin_auth_flow.dart`, direct play + transcode fallback, profiles, libraries) + **Watch Together** (`openwatchparty`). Live TV, Music/audio-only playback, external scrobbling (Trakt, Simkl, MAL, AniList), and offline downloads cleanly disabled/stubbed on Tizen v1. |
| **Remote & Navigation** | Full Samsung TV remote integration on top of Plezy's TV D-pad focus engine: Back/Return (with root exit confirmation dialog), Play/Pause/FF/RW/Stop transport keys, Channel Up/Down page/chapter jumps, plus explicit TV input key registration in `tizen/App.cs`. |
| **Distribution & Branding** | Personal use / developer-mode sideloading onto own TV(s) (no rebrand required under `TRADEMARKS.md`; keep `ENABLE_SENTRY=false` so crash reports never hit `bugs.plezy.app`). |
| **Repo, CI & Docs** | Public repo **`Edevige/plezy-tizen`** preserving `edde746/plezy` git history. Include local `scripts/tizen/build_tpk.sh` + `scripts/tizen/sign_and_install.sh`, GitHub Actions CI (`.github/workflows/tizen-build.yml`) compiling Tizen 10.0 `.tpk` artifacts, a **step-by-step TV sideloading guide directly in `README.md`** (plus detailed `TIZEN.md`), and this saved plan at `docs/TIZEN_PORT_PLAN.md`. |

---

## 2. Verified Technical Findings

- **Toolchain & SDK compatibility:**
  - `flutter-tizen` latest release is `3.50.1-tizen.1.0.2` (compatible with Plezy's `flutter: >=3.47.0` and `sdk: ">=3.12.0 <4.0.0"`).
  - Preinstalled in VM: Flutter `3.50.0` (Dart `3.14.0`), `.NET` SDK, Java, CMake, Ninja, Clang, GCC. (`flutter-tizen`, `tizen`, and `sdb` are not preinstalled.)
  - **Critical TV requirement:** Samsung Smart TVs **require** the **C# (.NET)** `flutter-tizen` host template (`flutter-tizen create` default). The `--tizen-language cpp` template is **not compatible** with TV devices.
- **`video_player_avplay` (`^0.8.15`):**
  - Ships `tizen/lib/armel/10.0` (32-bit `arm`/`armel` dynamic libraries for Tizen 10.0 TVs — no `aarch64` directory exists in the plugin).
  - Supports `httpHeaders`, `videoTracks`, `audioTracks`, `textTracks`, `setTrackSelection(Track)`, `setDisplayMode(DisplayMode)`, `StreamingPropertyType.setMode4K = 'TRUE'`, `StreamingPropertyType.isLive`, `StreamingPropertyType.adaptiveInfo`, and `VideoEventType.subtitleUpdate` (`SubtitlesInfo` with text + picture info).
  - Requires `api-version="10.0"` in `tizen/tizen-manifest.xml` to package the Tizen 10.0 dynamic libraries.
  - For DASH/HLS adaptive streams, pass the appropriate `VideoFormat` hint (`VideoFormat.hls` for Plex transcode streams).
- **Official `flutter-tizen/plugins` versions:**
  - `video_player_avplay: ^0.8.15`
  - `shared_preferences_tizen: ^2.3.4`
  - `path_provider_tizen: ^2.3.1`
  - `connectivity_plus_tizen: ^1.3.1`
  - `device_info_plus_tizen: ^1.4.1`
  - `package_info_plus_tizen: ^1.1.1`
  - `wakelock_plus_tizen: ^2.1.2`
  - `url_launcher_tizen: ^2.1.6`
- **Critical Dart/Linux & SQLite3 pitfalls:**
  - On Tizen, Dart reports `Platform.isLinux == true`. Therefore `PlatformDetector.isTizen()` **must** exclude Tizen from `isDesktopOS()` and force `isTV() == true` (mirroring Plezy's `TVOS_BUILD` pattern with `bool.fromEnvironment('TIZEN_BUILD')` plus a runtime env check).
  - For Drift (`sqlite3`), override `open.overrideFor(OperatingSystem.linux, ...)` on Tizen to load `/usr/lib/libsqlite3.so.0` (Tizen's system SQLite3).
- **Key Plezy upstream files:**
  - `lib/utils/platform_detector.dart`
  - `lib/mpv/player/player.dart`
  - `lib/mpv/player/player_base.dart`
  - `lib/mpv/video.dart`
  - `lib/database/app_database.dart`
  - `lib/main.dart`
  - `lib/services/playback_source_resolver.dart`
  - `lib/services/plex_playback_mapper.dart`
  - `lib/focus/key_event_utils.dart`
  - `lib/focus/transport_keys.dart`
  - `lib/focus/dpad_navigator.dart`
  - `lib/screens/video_player/tv_background_suspend_policy.dart`
  - `lib/screens/auth/plex_pin_auth_flow.dart`
- **Licensing / Trademarks (`TRADEMARKS.md`):**
  - Plezy is licensed under GPL-3.0. Personal-use builds/sideloading may keep the name/logo. Keep `ENABLE_SENTRY=false` so crash reports are never sent to `bugs.plezy.app`, and avoid calling Plezy-hosted OAuth/proxy services unnecessarily.
- **TV Sideloading Workflow (from `Samsung/tizen-docs`):**
  1. Ensure host PC and TV are on the same LAN.
  2. On TV (Tizen 9.0/10.0): **Apps → App Settings →** enter **`12345`** → enable **Developer mode** → enter host PC IP → restart TV.
  3. Install VS Code Extension for Tizen / Tizen CLI (`sdb` in PATH) and create a Samsung TV Certificate profile containing the TV's DUID.
  4. Connect: `sdb connect <TV_IP>` → verify with `sdb devices`.
  5. Sign (if using a CI-built `.tpk`) and install via `scripts/tizen/sign_and_install.sh <path-to.tpk> <TV_IP> <profile>`.

---

## 3. Implementation Plan (Steps 1–7)

### Step 1: Repository & Project Setup (`Edevige/plezy-tizen`)
- Clone `https://github.com/edde746/plezy.git` into `/home/antigravity/plezy-tizen` preserving full git history.
- Set remotes:
  - `upstream` → `https://github.com/edde746/plezy.git`
  - `origin` → `https://github.com/Edevige/plezy-tizen.git`
- Preserve `LICENSE` (GPL-3.0) and `TRADEMARKS.md`.
- Save this plan in the repository at `docs/TIZEN_PORT_PLAN.md`.

### Step 2: Tizen 10.0 Host App & Manifest (`tizen/`)
- Scaffold the Tizen **C# (.NET)** host application (`tizen/`) per `https://samsungtizenos.com/docs/application/flutter/overview` (C# is required for Samsung Smart TVs).
- Configure `tizen/tizen-manifest.xml`:
  - `api-version="10.0"`
  - `<profile name="tv"/>`
  - Landscape TV orientation
  - Privileges: `http://tizen.org/privilege/internet`, `http://tizen.org/privilege/network.get`, `http://tizen.org/privilege/display`, `http://tizen.org/privilege/mediastorage`
- Configure TV input key registration in `tizen/App.cs` so Samsung Smart Remote media keys (`MediaPlay`, `MediaPause`, `MediaPlayPause`, `MediaFastForward`, `MediaRewind`, `MediaStop`, `ChannelUp`, `ChannelDown`) reach Flutter instead of being intercepted by Tizen.

### Step 3: Platform Detection, Plugin Wiring & Storage Guards
- **`lib/utils/platform_detector.dart`**: Add `PlatformDetector.isTizen()` (`bool.fromEnvironment('TIZEN_BUILD')` + runtime Tizen env detection). Ensure Tizen returns `isTV() == true` and `isDesktopOS() == false` (since Dart reports `Platform.isLinux == true` on Tizen).
- **`pubspec.yaml`**: Add official `flutter-tizen/plugins` implementations alongside Plezy's dependencies (`video_player_avplay`, `shared_preferences_tizen`, `path_provider_tizen`, `connectivity_plus_tizen`, `device_info_plus_tizen`, `package_info_plus_tizen`, `wakelock_plus_tizen`, `url_launcher_tizen`).
- **`lib/database/app_database.dart`**: Configure `sqlite3` `open.overrideFor` on Tizen to load `/usr/lib/libsqlite3.so.0` cleanly for Drift.
- **Desktop/mobile plugin guards**: Bypass `window_manager`, `dart_discord_presence`, `auto_updater`, `in_app_purchase`, `file_picker`/`saf_*`, `os_media_controls`, `universal_gamepad`, and `background_downloader` on Tizen; hide downloads, Live TV, Music, and external scrobbler entry points cleanly on Tizen v1; keep `ENABLE_SENTRY=false`.

### Step 4: `PlayerTizen` (`video_player_avplay`) & Subtitle Overlay
- **`lib/mpv/player/platform/player_tizen.dart`**: Implement `PlayerTizen` conforming to Plezy's `Player` interface (`lib/mpv/player/player.dart`), wired into `factory Player()` when `PlatformDetector.isTizen()` is true (plus a safe no-op `Player.audio()` stub on Tizen):
  - Set `StreamingPropertyType.setMode4K = 'TRUE'`, pass Plex `httpHeaders`, set `VideoFormat.hls` for Plex transcode streams.
  - Wire play/pause/stop/seek, position/duration/buffering/completed/error streams, `audioTracks` / `textTracks` / `setTrackSelection()`, and `setBoxFitMode()` → AVPlay `DisplayMode`.
  - Support **Watch Together** (`openwatchparty`) sync via `currentPosition`, `seek`, `play`/`pause`, and safe rate-clamping/seek fallback if AVPlay rejects fractional sync speeds.
  - Integrate Tizen lifecycle (`AppLifecycleListener` + `tv_background_suspend_policy.dart`) for clean suspend/resume when switching away via the Home button.
- **`lib/mpv/video.dart`**: Render AVPlay's `VideoPlayer(controller)` videohole surface behind Plezy's controls and `TizenSubtitleOverlay`.
- **Subtitles (`lib/services/tizen_subtitle_parser.dart` & `lib/widgets/tizen_subtitle_overlay.dart`)**:
  - Render AVPlay `SubtitlesInfo` (text + bitmap) events.
  - Fetch & parse external Plex `.srt` / `.vtt` / `.ass` (plain-text cues) sidecars in Dart synchronized to `currentPosition`, styled with Plezy's subtitle preferences.

### Step 5: Smart QE65S90F Direct Play Profile & Plex Transcode Fallback
- **`lib/services/tizen_playback_profile.dart`**:
  - Evaluate stream codecs/containers against QE65S90F hardware capabilities (`H.264`, `HEVC`, `AV1`, `VP9`, HDR10/HDR10+/HLG; `AAC`, `AC3`, `EAC3`/Atmos, `FLAC`, `Opus`, `MP3`, `PCM`) and route unsupported streams (e.g., `DTS`, `TrueHD`, incompatible containers, or ASS/PGS when burn-in is enabled) to Plex HLS transcode.
  - Hook into Plezy's playback failure path to automatically fall back from Direct Play to Plex HLS transcode on AVPlay decode errors.
  - Add Tizen playback settings (`Auto (S90F Profile)` / `Force Direct Play` / `Force Transcode` + `Burn in complex subtitles (ASS/PGS)`).

### Step 6: Samsung Smart Remote Input Mapping
- Extend `lib/focus/key_event_utils.dart`, `lib/focus/transport_keys.dart`, and `lib/focus/dpad_navigator.dart` for Tizen key codes:
  - Back/Return handling with root exit confirmation dialog.
  - Media transport keys (`Play`, `Pause`, `PlayPause`, `FastForward`, `Rewind`, `Stop`).
  - Channel Up/Down mapped to page/list jumps in libraries and chapter/episode jumps during playback.

### Step 7: Build Scripts, GitHub Actions CI, Tests & Docs
- **`scripts/tizen/build_tpk.sh`**: Builds Tizen 10.0 `arm` `.tpk` via `flutter-tizen build tpk --device-profile tv --target-arch arm --dart-define=TIZEN_BUILD=true`.
- **`scripts/tizen/sign_and_install.sh`**: Re-signs a `.tpk` with a local Samsung TV Distributor certificate profile and installs it to the TV IP over `sdb`.
- **`.github/workflows/tizen-build.yml`**: Installs .NET SDK + Tizen Baseline CLI + `flutter-tizen`, runs `dart analyze` + `flutter test`, builds the Tizen 10.0 `.tpk`, and uploads it as a CI artifact.
- **Unit Tests**: Cover `PlatformDetector.isTizen()`, `TizenPlaybackProfile` (Direct Play vs DTS/TrueHD/ASS/PGS transcode decisions & fallback), `TizenSubtitleParser` (SRT/VTT/ASS cues), Samsung remote key mappings, and `PlayerTizen` state/track mapping.
- **`README.md`**: Include a clear, step-by-step **TV Sideloading Guide** for Samsung QE65S90FATXZT (Developer Mode `12345`, Samsung certificate profile & DUID, `sdb connect`, signing & installing the `.tpk`).
- **`TIZEN.md`**: Detailed technical reference for building, troubleshooting, certificates, key codes, AVPlay capabilities, and merging upstream Plezy updates.
- **`docs/TIZEN_PORT_PLAN.md`**: Copy of this plan committed directly to the repository for future reference.

---

## 4. Addendum: Verified Technical Corrections During Implementation (2026-12-29)

The original plan above (lines 1–129) is preserved verbatim for reference. During specification mining and implementation, the following verified real-world differences were discovered and applied:

1. **`video_player_avplay` upgraded from `^0.8.15` to `^0.8.24`:**
   - `video_player.dart` does not re-export enums/types (`StreamingPropertyType`, `DisplayMode`, `VideoFormat`, `DurationRange`, `SubtitlesInfo`, `VideoEventType`, `VideoPlayerOptions`); callers must also import `package:video_player_avplay/video_player_platform_interface.dart`.
   - `VideoPlayerController.networkUrl(...)` does not exist — use `VideoPlayerController.network(...)`.
   - `VideoPlayerValue.duration` is `DurationRange` (use `.end`), `value.captions` is `Captions`, `value.buffered` is `int`, and `videoTracks` / `audioTracks` / `textTracks` are async getters on `VideoPlayerController`.
   - `setLooping()` is a silent no-op on network streams (`PlusPlayer`); `seekTo()` requires playback speed `1.0` and snaps to keyframes; `setPlaybackSpeed()` fails in the final 3 seconds.
2. **HLS Partner-certificate restriction → MPEG-DASH default (`flutter-tizen/plugins#1206` / PR `#1227`):**
   - Samsung confirmed even clear (non-DRM) HLS playback in `video_player_avplay` requires a **Partner-level** Samsung certificate (`libgsthls.so` → `libclearkey.so.0: Operation not permitted` on Public certs).
   - **MPEG-DASH (`VideoFormat.dash`)** works under Public developer certificates, so Tizen Plex transcoding defaults to **DASH** (`protocol=dash`, `start.mpd`). Partner-signed builds can opt back into HLS with `--dart-define=TIZEN_TRANSCODE_PROTOCOL=hls` (or `./scripts/tizen/build_tpk.sh --transcode-protocol hls`).
3. **No `Tizen.TV.InputDevice` C# API exists:**
   - `tizen.tvinputdevice.registerKey(...)` is strictly a Web/JavaScript API. In `flutter-tizen`, `FlutterTizenView` automatically grabs all 28 `XF86*` TV keys via `ecore_wl2_window_keygrab_set` and dispatches them to Flutter.
   - `tizen/App.cs` stays minimal (`IsPointingDeviceSupport = true`, `IsFloatingMenuSupport = true`, `GeneratedPluginRegistrant.RegisterPlugins(this)`).
4. **`httpHeaders` ignored in native C++ (`plus_player.cc`):**
   - `httpHeaders` passed to `VideoPlayerController.network(...)` is never read in `PlusPlayer` or `MediaPlayer`. `X-Plex-Token` must be passed via URL query string (`?X-Plex-Token=...`), and `Cookie`/`User-Agent` via `StreamingPropertyType`.
5. **`SET_MODE_4K` deprecated since Tizen 5.0:**
   - `PlayerTizen.buildStreamingProperties` uses `StreamingPropertyType.adaptiveInfo: 'FIXED_MAX_RESOLUTION=3840X2160'` instead of relying on deprecated `SET_MODE_4K`.
6. **Samsung Smart Remote `XF86Back` / `XF86Exit` mappings:**
   - `flutter-tizen/embedder` maps `XF86Back` to `LogicalKeyboardKey.escape` (`0x0010000001b`), **not** `goBack`. Handling `XF86Back` on key-down latches `backkey_handled_` and prevents double-`PopRoute()`.
   - `XF86Exit` (scan code `0x000000b6`) is absent from `kSymbolToLogicalKeyCode` and is matched via `physicalKey.usbHidUsage == 0x000c0094` (plus `LogicalKeyboardKey.exit`).
   - `XF86PlayBack` maps to `mediaPlayPause`; `XF86ChannelUp`/`XF86RaiseChannel` and `XF86ChannelDown`/`XF86LowerChannel` map to `channelUp`/`channelDown`; `XF86AudioStop` maps to `mediaStop`.
7. **Runtime detection env var (`TIZEN_API_VERSION`):**
   - `package:flutter_tizen/flutter_tizen.dart` checks `Platform.environment.containsKey('TIZEN_API_VERSION')` (not `TIZEN_PLATFORM`). `PlatformDetector.isTizen()` matches this alongside `bool.fromEnvironment('TIZEN_BUILD')`.
8. **`sqlite3 3.5.0` removed `package:sqlite3/open.dart`:**
   - `sqlite3 3.5.0` (required by `drift 2.34.2`) uses Dart build hooks instead of `open.overrideFor` and bundles `libsqlite3.arm.linux.so` automatically. If Tizen 10.0 `armel` ever needs system SQLite, configure `hooks.user_defines.sqlite3` with `source: system` and an absolute path `name_linux: /usr/lib/libsqlite3.so.0` for Tizen builds only.
9. **Official `*_tizen` plugin compatibility pins:**
   - All 7 companion `*_tizen` plugins are non-endorsed and explicitly declared in `pubspec.yaml`: `shared_preferences_tizen: ^2.3.5`, `path_provider_tizen: ^2.3.3`, `connectivity_plus_tizen: ^1.3.3` (upstream warns of incorrect TV status), `device_info_plus_tizen: ^1.4.3`, `url_launcher_tizen: ^2.1.9`.
   - `wakelock_plus_tizen` is pinned to **`^2.0.0`** (matching vendored `packages/wakelock_plus`'s `wakelock_plus_platform_interface: 1.4.0`).
   - `package_info_plus_tizen` is pinned to **`^1.1.2`** (matching `package_info_plus ^9.0.0`'s `package_info_plus_platform_interface ^3.2.1`).
10. **Additional verified implementation notes:**
    - `tizen/Runner.csproj` keeps `<TargetFramework>tizen80</TargetFramework>` (`Tizen.Flutter.Embedding` `1.3.0` supports `netstandard2.0;tizen40;tizen80;tizen90`).
    - Samsung 2025 TV specs restrict `HEVC` direct play to `mkv`, `mp4`, and `ts` containers; Dolby Vision Profile 5 is transcoded while Profile 7/8 direct plays the HDR10 base layer.
    - While verbatim Section 2 above notes "no `aarch64` directory", `video_player_avplay` `0.8.24` ships `tizen/lib/aarch64/` containing only a ~15 KB wrapper `.so` (no `10.0/` PlusPlayer subdirectory). `armel` / `arm` remains required for Tizen 10.0 TV builds, matching [`TIZEN.md`](../TIZEN.md).
    - See [`TIZEN.md`](../TIZEN.md) for the complete reference and explicitly unverified on-device checklist.
