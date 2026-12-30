# retehic for Windows

Windows edition of retehic, the OSINT investigation canvas. The macOS app (Swift, SwiftUI, MapKit) cannot run on
Windows, so this is a separate implementation of the same app: a Tauri 2 shell (Rust + WebView2) around a plain
HTML/JS interface in `src/`. It has no bundler and no runtime npm dependencies; d3, topojson and Leaflet are vendored in
`src/vendor/`.

Investigation files are the same JSON as the Mac app (`<title>.osint.json`), so a case can be opened on either platform.

## Build the installer

Requirements: Windows 10/11, [Node.js 20+](https://nodejs.org), [Rust](https://rustup.rs) (with the MSVC build tools) and
the WebView2 runtime (already present on Windows 11).

```powershell
cd windows
npm install
npx tauri build
```

The installer ends up in `src-tauri\target\release\bundle\nsis\` and a portable `retehic.exe` in `src-tauri\target\release\`.

Development with live window: `npx tauri dev`.

### Without a Windows machine

Every push to `main` (or a `v*` tag, or manual **Actions → Build and release → Run workflow**) builds both the macOS
and Windows editions on GitHub Actions, stamps the release version from `../VERSION` (auto-incrementing patch releases
if that version tag already exists), and publishes `retehic-windows-setup.exe`, `retehic-windows-portable.exe`, and
`latest.json` (with SHA-256 checksums) to GitHub Releases.

Installed and portable copies of `retehic` check GitHub Releases automatically in the background (and via **File → Check
for Updates…**), display an in-app notification banner when a newer release is available, and upgrade + relaunch in one
click while restoring the open investigation canvas.

### Try the UI in a browser

`npm run serve` serves `src/` on http://localhost:8080. File save/open then use the browser's download/upload instead
of native dialogs.

## What is the same

Graph canvas with force layout, node types, groups and folders, pictures, edge labels, pinning, connect mode, the
directory sidebar with search and filters, the inspector, geotagging (coordinates in metadata or known city names),
OSINT Search Engine window with dorks and Launch/Copy/+Graph Node, and JSON import/export.

## What is different

- **Map providers.** Apple MapKit does not exist on Windows. The views are *3D Globe* (offline orthographic globe),
  *OpenStreetMap* and *Satellite* (Esri imagery). The two map views need an internet connection for tiles.
- **"Open in Maps"** offers Google Maps and OpenStreetMap, not Apple Maps.
- **Place lookup** matches known city names as whole words, so "uk" or "nyc" inside another word no longer match.
- **Connectors.** As in the Mac app, the six API connector slots are prepared placeholders; no keys are stored.
- **Shortcuts** use Ctrl instead of Cmd: Ctrl+S export, Ctrl+O import, Ctrl+K search, Ctrl+F filter directory.
- **Narrow windows.** Below about 1060 px the inspector becomes a drawer (double-click a node to open it).

## Status

The interface was tested in a Chromium browser and the app is built by GitHub Actions. The Mac app's Live Actions
Tracking (live feeds and camera viewer) has not been ported yet.
