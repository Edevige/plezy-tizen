<h1>
  <img src="assets/plezy.png" alt="Plezy Logo" height="24" style="vertical-align: middle;" />
  Plezy
</h1>

A modern client for Plex, Jellyfin, and Emby on desktop, mobile, and TV. Built with Flutter for native performance and a clean interface.

<p>
  <a href="https://plezy.app">Website</a> ·
  <a href="https://plezy.app/#screenshots">Screenshots</a> ·
  <a href="#download">Download</a> ·
  <a href="CONTRIBUTING.md">Contributing</a> ·
  <a href="LICENSE">License</a> ·
  <a href="#tizen-100-port--tv-sideloading-guide">Tizen TV Sideloading</a>
</p>

> **Tizen 10.0 Port (`Edevige/plezy-tizen`):** This fork adds a native **Samsung Smart TV (Tizen 10.0)** target for the **Samsung QE65S90FATXZT** (2025 65" S90F QD-OLED, `api-version="10.0"`, `arm`/`armel`, TV profile) powered by `flutter-tizen` and `video_player_avplay`. See **[`TIZEN.md`](TIZEN.md)** for full technical reference and **[`docs/TIZEN_PORT_PLAN.md`](docs/TIZEN_PORT_PLAN.md)** for the saved port plan and implementation corrections.

## Tizen 10.0 Port & TV Sideloading Guide

Follow these steps to sideload Plezy onto a **Samsung QE65S90FATXZT** running **Tizen 10.0**.

### 1. Prerequisites

- Host PC and Samsung TV connected to the **same local network (LAN)**.
- A built **`.tpk`** package:
  - **Prebuilt from CI:** Download the `plezy-tizen-10-arm-tpk` artifact from the latest run of [`.github/workflows/tizen-build.yml`](.github/workflows/tizen-build.yml) (unzip to get `*.tpk`). CI signs with an ephemeral CI-only certificate, so you **must** re-sign it with your own Samsung certificate in Step 6.
  - **Built locally:** See Step 6 below for `./scripts/tizen/build_tpk.sh` (requires `flutter-tizen` `3.50.1-tizen.1.0.2` or compatible on `PATH`).
- **VS Code Extension for Tizen** (recommended; Tizen Studio 6.1 has ended maintenance) or the legacy Tizen CLI tools, with both `sdb` and `tizen` on your `PATH`:
  - VS Code Extension default (Linux/macOS): `~/.tizen-extension-platform/server/sdktools/data/tools` (plus `ide/bin`)
  - Legacy Tizen Studio default: `~/tizen-studio/tools` and `~/tizen-studio/tools/ide/bin`

### 2. Enable Developer Mode on the TV

1. Open **Apps** on the Samsung TV.
2. Open **App Settings** (settings gear icon).
3. Enter **`12345`** using the remote or on-screen number pad.
4. Set **Developer mode** to **On**.
5. Enter your **Host PC's current LAN IPv4 address** and select **OK**.
6. **Restart the TV** (hold the **Power** button on the remote for 3–5 seconds, or unplug/power-cycle) so the `sdb` daemon starts on port `26101`.

> *Note:* Samsung's official Flutter-Tizen screenshots are taken on Tizen 9.0; exact menu label wording on One UI Tizen 10.0 may vary slightly.

### 3. Connect with `sdb`

From your host PC:

```bash
sdb connect <TV_IP>
sdb devices
```

`sdb` connects over TCP port `26101` (`<TV_IP>:26101`) and should list your TV in the `device` state.

> **Single SDB client limit:** Samsung TVs only allow **one SDB client connection at a time**. Close other tools holding a connection (such as Certificate Manager or a second terminal's `sdb` session) before running the install script.

### 4. Get the TV's DUID

You need the TV's **DUID** (Device Unique ID) to create a valid Distributor certificate. Use any of these methods:

1. **Certificate Manager auto-detection (recommended):** While connected via `sdb`, Certificate Manager populates the connected TV's DUID automatically.
2. **CLI (if permitted by firmware):**
   ```bash
   sdb shell 0 getduid
   ```
   *(Locked-down retail Tizen 9.0/10.0 firmwares may deny `sdb shell`.)*
3. **TV Menu:** **Menu → Support → About This TV** (look for **Unique Device ID** / **DUID**).

### 5. Create a Samsung Certificate Profile

Create a **Samsung Certificate** — **not** a generic *Tizen Certificate* — using Certificate Manager (in the VS Code Extension for Tizen or Tizen Studio):

1. Select device type: **TV**.
2. Create an **Author certificate** (sign in with a free Samsung account).
3. Create a **Public** **Distributor certificate** and add your TV's **DUID** from Step 4.
4. Save/register the security profile, then verify it is visible on the CLI:

```bash
tizen security-profiles list
```

*(You can also register existing `.p12` files manually with `tizen security-profiles add -n <profile> -a <author.p12> -p <author-pwd> -d <distributor.p12> -dp <dist-pwd>`.)*

### 6. Build (Optional), Sign & Install the `.tpk`

**Option A — Sign & install a downloaded CI artifact (or existing `.tpk`):**

```bash
./scripts/tizen/sign_and_install.sh <path-to.tpk> <TV_IP> <security-profile>
```

What the script does:
- Copies the `.tpk` into a writable temporary directory (leaving your original artifact untouched).
- Runs `sdb connect <TV_IP>:26101` and verifies the TV is in `device` state.
- Re-signs the copy with `tizen package -t tpk -s <security-profile> -- <work.tpk>`.
- Installs via `sdb -s <TV_IP>:26101 install <signed.tpk>`.

Useful flags on `scripts/tizen/sign_and_install.sh`:
- `--no-sign` — skip re-signing if the `.tpk` is already signed with your TV DUID profile (makes `<security-profile>` optional).
- `--use-tizen-install` — install via `tizen install -n <file.tpk> -s <TV_IP>:26101 -- <dir>` instead of `sdb install`.
- `-h` / `--help` — show full usage.

**Option B — Build locally first:**

```bash
./scripts/tizen/build_tpk.sh -s <security-profile>
./scripts/tizen/sign_and_install.sh --no-sign build/tizen/tpk/com.edde746.plezy-2.26.0.tpk <TV_IP>
```

Useful flags on `scripts/tizen/build_tpk.sh`:
- `--release` (default), `--profile`, or `--debug`
- `-s, --security-profile <name>` — sign during the build
- `--transcode-protocol <dash|hls>` — set `TIZEN_TRANSCODE_PROTOCOL` (defaults to `dash`; use `hls` only with a Partner-level Samsung cert)
- `--no-pub` — skip `flutter-tizen pub get`
- `-h, --help` — show full usage

`build_tpk.sh` automatically passes `--device-profile tv --target-arch arm --dart-define=TIZEN_BUILD=true --dart-define=ENABLE_SENTRY=false`.

### 7. First Launch & Plex Sign-In

1. Launch **Plezy** from your TV's **Apps** row.
2. Select **Sign in with Plex** — on TV, Plezy automatically opens the **QR code / 4-character PIN** sign-in flow (`plex_pin_auth_flow.dart`).
3. Scan the QR code or visit `plex.tv/link` on your phone/PC to authorize the TV.

### 8. Important Notes & Quick Troubleshooting

- **MPEG-DASH transcoding default:** Samsung confirmed (`flutter-tizen/plugins#1206`) that even clear (non-DRM) **HLS** playback in `video_player_avplay` requires a **Partner-level** Samsung certificate. Public-signed sideloads therefore default to **MPEG-DASH** (`protocol=dash`, `start.mpd`) for Plex transcodes. See [`TIZEN.md`](TIZEN.md#4-video-backend-video_player_avplay-0824) for details.
- **Telemetry disabled:** `ENABLE_SENTRY=false` is set by default in `build_tpk.sh` so crash reports are never sent to upstream `bugs.plezy.app`.
- **v1 Scope:** **Plex** and **Watch Together** (`openwatchparty`) are enabled. **Live TV**, **Music / audio-only playback**, **Offline Downloads**, and **external scrobblers** (Trakt, Simkl, MAL, AniList) are cleanly disabled/hidden on Tizen v1.
- **Troubleshooting:**
  - **`Author certificate not match`:** The TV already has Plezy installed with a different Author certificate. Uninstall the existing app from the TV first, then re-run `sign_and_install.sh`.
  - **`intershell_support:disabled` / empty `sdb shell` or `sdb dlog`:** Expected on retail Tizen 9.0/10.0 TVs (`secure_protocol:enabled`). For live Dart console logs during development, run `flutter-tizen -d <TV_IP>:26101 run` in the foreground.
  - **`sdb connect` fails or times out:** Confirm your Host PC's LAN IPv4 address did not change, re-enter it in Developer Mode (`12345`), restart the TV, and close any other `sdb` clients (e.g., Certificate Manager).
  - **`tizen install` fails in a read-only directory:** `tizen install` unpacks the manifest beside the `.tpk`. `sign_and_install.sh` avoids this automatically by copying to a writable `mktemp -d` directory.
  - **`signature is invalid` / `not authorized`:** Verify your Samsung **Distributor** certificate is a **TV** profile containing this TV's exact DUID and that the TV's date/time is correct.

---

<p align="center">
  <img src="assets/readme-showcase.webp" alt="Plezy mobile screenshots" width="900" />
</p>

## Download

<a href='https://apps.apple.com/app/apple-store/id6754315964?pt=128238902&ct=GitHub&mt=8'><img height='60' alt='Download on the App Store' src='./assets/app-store-badge.png'/></a>
<a href='https://play.google.com/store/apps/details?id=com.edde746.plezy&referrer=utm_source%3Dgithub%26utm_campaign%3Dreadme_badge'><img height='60' alt='Get it on Google Play' src='./assets/play-store-badge.png'/></a>
<a href='https://www.amazon.com/gp/product/B0GK65CVS1'><img height='60' alt='Available at the Amazon App Store' src='./assets/amazon-badge.png'/></a>
<a href='https://get.microsoft.com/installer/download/9n5r1s1t68h7?referrer=appbadge&cid=github'><img height='60' alt='Get it from Microsoft' src='./assets/microsoft-badge.png'/></a>

| Platform | Download |
| --- | --- |
| macOS | [DMG (x64, arm64)](https://github.com/edde746/plezy/releases/latest/download/plezy-macos.dmg) |
| Linux x64 | [.deb](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-x64.deb) · [.rpm](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-x64.rpm) · [.pkg.tar.zst](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-x64.pkg.tar.zst) · [.flatpak](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-x64.flatpak) · [.AppImage](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-x64.AppImage) · [portable tar.gz](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-x64.tar.gz) |
| Linux arm64 | [.deb](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-arm64.deb) · [.rpm](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-arm64.rpm) · [.pkg.tar.zst](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-arm64.pkg.tar.zst) · [.flatpak](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-arm64.flatpak) · [.AppImage](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-arm64.AppImage) · [portable tar.gz](https://github.com/edde746/plezy/releases/latest/download/plezy-linux-arm64.tar.gz) |

<details>
<summary>Install with a package manager</summary>

### macOS — Homebrew

```bash
brew install --cask plezy
```

Installed from the old `edde746/plezy` tap? After `brew update` moves Plezy to the official cask, run `brew untap edde746/plezy`.

### Windows — WinGet

```bash
winget install edde746.Plezy
```

### Linux — Flatpak

Install Flatpak with your distribution's package manager, download the bundle for your architecture above, then run:

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./plezy-linux-x64.flatpak
flatpak run com.edde746.plezy
```

On arm64, install `plezy-linux-arm64.flatpak`.

<details>
<summary>Sandbox, playback, and folder access</summary>

- Not on Flathub — the remote supplies the Freedesktop runtime only.
- Video playback needs a Wayland session; a pure X11 session shows the interface but cannot create the video plane.
- No host or home filesystem access; app data lives in `~/.var/app/com.edde746.plezy/`. Add host folders through the desktop file chooser portal, and keep download folders writable.
- Network, display, audio, and device access are enabled. `--device=all` (Flatpak 1.14 compatibility) exposes more than GPUs and controllers; session-bus access stays filtered.

</details>

### Linux — AppImage

Download the AppImage for your architecture above, then run:

```bash
chmod +x plezy-linux-x64.AppImage
./plezy-linux-x64.AppImage
```

[Gear Lever](https://flathub.org/apps/it.mijorus.gearlever) and AppImageUpdate update it from the latest release. Without FUSE, add `--appimage-extract-and-run`.

### Arch Linux — Pacman

[Distribution package](https://archlinux.org/packages/extra/x86_64/plezy/).

```bash
sudo pacman -S plezy
```

### Fedora / Red Hat — DNF

[Installation instructions](https://github.com/aldobarr/plezy-rpm) · Community repository by [@aldobarr](https://github.com/aldobarr).

### Nix

[Community package](https://search.nixos.org/packages?channel=unstable&query=plezy) maintained by [@mio-19](https://github.com/mio-19) and [@MiniHarinn](https://github.com/MiniHarinn).

### aerynOS — Moss

[Distribution package](https://github.com/aerynOS/recipes/tree/main/p/plezy).

```bash
sudo moss pad plezy
```

</details>

## Features

### <img src="assets/readme_icons/browse.svg" height="20" alt="" align="center" /> Browse & Discover
- Libraries, collections, and playlists — video and audio
- Shuffle a whole movie or TV library
- Discover hub — Continue Watching, Next Up, trending, and recommendations
- Continue Watching shows a title held in several libraries or on several servers once, and asks which copy to play
- Cross-server search across every connected Plex, Jellyfin, and Emby server, including actors and directors
- Filtering, sorting, and alphabetical jump navigation
- Folder browsing and folder playback — home-video libraries open in folder view
- Resolution, HDR/Dolby Vision, and audio-format badges on cards and detail pages
- Favorites and unwatched library filters[^mb]
- Extras — trailers, deleted scenes, behind-the-scenes

### <img src="assets/readme_icons/explore.svg" height="20" alt="" align="center" /> Explore & Requests
- Explore tab — watchlist, trending, popular, and recommendation rows from Plex Discover[^plex], Trakt, MyAnimeList, AniList, Simkl, and Seerr[^connect]
- Search any connected catalog source
- Catalog titles matched back to your own libraries by external ID
- Seerr — request movies and shows with per-season, 4K, and advanced destination options, and see request status inline
- Watchlist sync — add and remove titles on Plex, Trakt, MyAnimeList, AniList, and Simkl from anywhere in the app

### <img src="assets/readme_icons/playback.svg" height="20" alt="" align="center" /> Playback
- Wide codec support (HEVC, AV1, VP9, and more)
- HDR and Dolby Vision[^hdr]
- Direct play, or transcode presets from 240p/320 kbps to 1080p/20 Mbps
- Multi-version switching with per-version file details
- Full ASS/SSA subtitles with customizable styling
- Online subtitle search & download[^plex]
- Audio & subtitle choices remembered per title, or follow the server's per-episode selections
- Progress sync and resume
- Auto-play next episode with skip intro / skip credits
- Chapter navigation with thumbnail scrub previews
- Playback speed from 0.25x to 8x, audio sync offset, sleep timer (fixed durations or end of video)
- Video zoom 50-200% with pinch, presets, and hotkeys
- Audio passthrough[^pass], output channel limit (5.1 or stereo, with center-channel boost), and loudness normalization
- File Info sheet — every version, file, and stream the server reports
- Ambient lighting and GLSL shader presets[^mpv]
- Picture-in-Picture[^pip]
- Refresh-rate matching[^rrm]
- External player launch (VLC, MX Player, etc.) with progress sync back[^android]

### <img src="assets/readme_icons/music.svg" height="20" alt="" align="center" /> Music
- Music libraries — artist, album, and track browsing with square artwork
- Album and artist screens with play, shuffle, and Instant Mix
- Gapless playback with a full play queue — reorder, remove, play next, add to queue
- Now Playing with synced lyrics[^lyrics], persistent mini-player, and sleep timer
- Background playback with lock-screen, media-key, and notification controls[^bgaudio]
- Offline playback of downloaded albums and tracks
- Streaming quality presets — Original, 320, 192, or 128 kbps

### <img src="assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> Live TV & DVR
- Live TV channel browsing, tuning, and favorites
- EPG guide with What's On and per-show schedules
- DVR recording rules, scheduled recordings, and a rememberable recording target library[^plex]
- Multi-server Live TV support where available

### <img src="assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> Downloads & Offline
- Download movies, shows, and music for offline playback[^dl]
- Background queue with pause / resume
- Sync rules for automatic downloads, with per-show "Include Specials"
- Offline browsing with watch state sync-back on reconnect

### <img src="assets/readme_icons/watch-together.svg" height="20" alt="" align="center" /> Watch Together
- Rooms on [Open Watch Party](https://openwatch.party) — share a six-character code; friends join from Plezy or another Open Watch Party app
- Everyone plays their own copy from their own server — Plex, Jellyfin, or Emby — matched by catalogue IDs, with a picker when several copies fit
- Synchronized play / pause / seek, host or shared control, room lock, and host handoff
- Public relays by default, or point Plezy at your own self-hosted relay

### <img src="assets/readme_icons/integrations.svg" height="20" alt="" align="center" /> Integrations
- Discord Rich Presence[^desktop]
- Trakt, MyAnimeList, AniList, and Simkl — ratings, watched sync, and real-time scrobbling[^rt]
- Scores from connected trackers on detail pages — Trakt, Simkl, MyAnimeList, and AniList, plus Rotten Tomatoes, Metacritic, Letterboxd, IMDb, and TMDB through MDBList
- Plezy Remote — control desktop and TV from mobile
- Watch Next row and tvOS Top Shelf[^shelf]
- [`plezy://` links](#plezy-links) to open a profile, play a title, or tune a channel from Home Assistant, launchers, or an NFC tag; any movie, show, or episode menu shows its link[^links]

### <img src="assets/readme_icons/customization.svg" height="20" alt="" align="center" /> Platform & Customization
- Desktop, mobile, and TV — full D-pad, keyboard, and gamepad support
- Multiple servers at once — Plex, Jellyfin, and Emby side by side
- Profiles with per-profile downloads, watch state, and settings; Plex Home switching with PIN
- Jellyfin and Emby local-server discovery and multiple URLs per server; Quick Connect sign-in[^jf]
- TV layout options — corner spotlight backdrop, full-card artwork, and Force TV mode on desktop
- Customizable keyboard shortcuts[^desktop]
- Metadata and artwork editing
- Settings import/export
- Localized in English plus 21 translations

[^jf]: Jellyfin only.
[^mb]: Jellyfin and Emby only.
[^plex]: Plex only.
[^connect]: Requires connecting the service under Settings > Services.
[^hdr]: In-app HDR toggle on Windows, macOS, iOS, tvOS, and Linux — Linux needs a colour-managed Wayland compositor. Dolby Vision on Android, macOS, and Apple TV.
[^pass]: Desktop, Android TV, and Apple TV.
[^mpv]: Requires the mpv player backend — Android defaults to ExoPlayer. Not applied to Dolby Vision on Apple platforms.
[^pip]: Android, iOS, and macOS — not on Android TV or Apple TV.
[^rrm]: Windows, Android, and tvOS.
[^android]: Progress sync on Android.
[^lyrics]: Where your server provides lyrics.
[^bgaudio]: tvOS pauses music when the app is backgrounded.
[^dl]: Not available on tvOS.
[^desktop]: Desktop only.
[^rt]: Real-time scrobbling on Trakt and Simkl; MyAnimeList and AniList update on completion.
[^shelf]: Android TV / Fire TV and tvOS.
[^links]: Android, iOS, macOS, and tvOS.

## plezy:// links

Links start Plezy from outside the app. Any link may add `profile=<profile>`: a profile id, a Plex Home user UUID, or a display name (ignoring case; it must match one profile). Plezy switches to that profile first, and a protected profile still asks for its PIN. A link replaces whatever is playing.

| Link | Does |
|---|---|
| `plezy://open` | Opens Plezy |
| `plezy://play?server=<server>&id=<item>` | Plays one item on one server, any backend |
| `plezy://play?type=movie\|show&tmdb=<n>` | Plays a title from whichever server has it. Use `tmdb`, `tvdb`, `imdb=tt<n>`, or `plex=<hash>` (the Plex GUID without `plex://movie/`) |
| `plezy://live?channel=<channel>` | Tunes a Live TV channel by key, number, or call sign. Optional `server=<server>` and `start=beginning\|live` |

For a show, `mode=next` (the default) plays the next episode to watch, and `mode=shuffle` plays the show shuffled. The menu of any movie, show, or episode has **Show link**, and each profile's menu in **Switch Profile** has **Show profile link**. Both show the link as text and a QR code.

```sh
# Android / Android TV, over adb (Home Assistant: remote.turn_on with activity: plezy://...)
adb shell am start -a android.intent.action.VIEW -d "plezy://play?type=show\&tvdb=81189\&profile=Kids"
# macOS
open "plezy://play?type=movie&tmdb=603"
```

On iOS, use the Open URLs action in Shortcuts.

## Building from Source

### Prerequisites
- Flutter SDK 3.47.0+
- A Plex account, or a Jellyfin or Emby server with user credentials

### Setup

```bash
git clone https://github.com/edde746/plezy.git
cd plezy
flutter pub get
scripts/codegen.sh
flutter run
```

<details>
<summary>Code generation</summary>

After modifying model classes or other generated sources:

```bash
scripts/codegen.sh
```

After modifying translations:

```bash
dart run slang
```

</details>

<details>
<summary>Packaging a Flatpak bundle</summary>

Packages an **already fully resolved Linux release bundle** — pinned libmpv and bundled libraries included, not a Flathub source-build manifest. Run it on Linux, on the same architecture as the bundle, after following the bundle preparation steps in [the Linux release workflow](.github/workflows/build.yml): `flutter build linux` alone does not produce all the required bundled libraries.

Install the packaging tools (Debian/Ubuntu shown) plus the native-architecture SDK and runtime:

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

That writes `plezy-linux-x64.flatpak`, installable with the Flatpak commands above; on arm64, use the prepared arm64 bundle directory and `--arch arm64`. Package from the checkout matching the bundle, since the version comes from `pubspec.yaml`.

Cross-architecture packaging needs native Flatpak tools, a registered binfmt interpreter, and the target SDK/runtime installed with `flatpak install --user --arch=x86_64` (or `aarch64`) — never run Flatpak's namespace tools under emulation. Pass `--arch x64` or `--arch arm64` to the checker and the matching Flatpak architecture to `flatpak run --arch=...`.

Check the installed package against the runtime (not just the SDK), then launch it on a Wayland desktop and exercise streaming, audio, downloads/offline playback, and file chooser portals:

```bash
python3 linux/packaging/check-flatpak.py
```

The check fails on a non-executable entry point or an unresolved bundled ELF dependency. A container without a GPU can use `flatpak run --env=GALLIUM_DRIVER=softpipe com.edde746.plezy` for software-rendered verification; this is not a hardware-decoding or HDR test.

</details>

<details>
<summary>Local checks</summary>

```bash
scripts/ci_checks.sh
```

To install the same pre-commit checks locally:

```bash
scripts/setup_hooks.sh
```

End-to-end tests (Android emulator plus a Dockerized Jellyfin fixture):

```bash
python3 scripts/maestro/run_maestro.py basic
```

</details>

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for development workflow, formatting, tests, and translation guidelines.

## License

Plezy is licensed under [GPL-3.0](LICENSE). The license covers the code, not the Plezy name or logo; forks distributed beyond personal use must follow [TRADEMARKS.md](TRADEMARKS.md).

## Acknowledgments

- Built with [Flutter](https://flutter.dev)
- Supports [Plex Media Server](https://www.plex.tv), [Jellyfin](https://jellyfin.org), and [Emby](https://emby.media)
- Playback powered by [mpv](https://mpv.io) via our [mpv-build](https://github.com/edde746/mpv-build) pipeline (started as a fork of [MPVKit](https://github.com/mpvkit/MPVKit); on Android through its mpv-android library, whose Kotlin/JNI glue descends from [libmpv-android](https://github.com/jarnedemeulemeester/libmpv-android)), Android [ExoPlayer](https://developer.android.com/media/media3/exoplayer), and [libass-android](https://github.com/peerless2012/libass-android)
