<div align="center">

<p>
  <img src="docs/logo.png" alt="retehic app icon" width="112" />
</p>

<h1>retehic</h1>

<p>
  <strong>An OSINT investigation canvas, link-analysis graph, and 3D geospatial workspace for macOS and Windows.</strong>
</p>

<p>
  <em>Map targets, identities, infrastructure, media evidence, and global coordinates in one fast, local-first desktop app.</em>
</p>

<p>
  <a href="https://github.com/Shaudars/retehic/stargazers"><img src="https://img.shields.io/github/stars/Shaudars/retehic?style=flat-square&color=4fe3ff" alt="GitHub stars" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-1e293b?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/platform-Windows%2010%2F11-1e293b?style=flat-square&logo=windows&logoColor=white" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/macOS-Swift%205.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/Windows-Tauri%202%20%2F%20Rust-FFC131?style=flat-square&logo=tauri&logoColor=black" alt="Tauri 2 / Rust" />
  <img src="https://img.shields.io/badge/storage-local%20JSON-38bdf8?style=flat-square" alt="Local JSON" />
</p>

<h3>
  <a href="https://github.com/Shaudars/retehic/releases/latest/download/retehic-macos-apple-silicon.zip">⬇ Download for macOS</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/Shaudars/retehic/releases/latest/download/retehic-windows-setup.exe">⬇ Download for Windows</a>
</h3>

<p>
  <a href="#download">Download</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#capabilities">Capabilities</a> ·
  <a href="#live-actions-tracking">Live Actions Tracking</a> ·
  <a href="#entity-taxonomy">Entity Taxonomy</a> ·
  <a href="#osint-search-engine">OSINT Search</a> ·
  <a href="#the-first-five-minutes">First Five Minutes</a> ·
  <a href="#architecture">Architecture</a>
</p>

</div>

---

## Why retehic

Open-source intelligence work usually ends up scattered across browser tabs, spreadsheets, note apps, and map pins. **retehic** brings link analysis, visual evidence, and 3D geospatial context into a single fast desktop workspace—built natively with **SwiftUI, AppKit, and MapKit** on macOS and **Tauri 2 (Rust + WebView2)** on Windows.

> Zero cloud accounts. No Electron bloat. Every investigation lives in a self-contained `.osint.json` archive that opens identically on macOS and Windows.

<table>
<tr>
<td width="33%" valign="top">
<strong>Lightweight &amp; Fast</strong><br />
<sub>Zero third-party dependencies on macOS (pure Swift) and zero runtime npm dependencies on Windows (Tauri 2 + Rust with vendored assets)—launches straight into a dark-mode canvas.</sub>
</td>
<td width="33%" valign="top">
<strong>Dual 2D + 3D Workspace</strong><br />
<sub>Move seamlessly between a live force-directed link graph and an interactive 3D Earth globe / street map with geodesic arcs connecting geotagged entities.</sub>
</td>
<td width="33%" valign="top">
<strong>Local-First &amp; Cross-Platform</strong><br />
<sub>Export entire cases—nodes, edges, grouped clusters, coordinates, and embedded image galleries—into one portable JSON file interchangeable between macOS and Windows.</sub>
</td>
</tr>
</table>

---

## Download

| Platform | File | First launch |
| :--- | :--- | :--- |
| **macOS 14+** (Apple Silicon) | [`retehic-macos-apple-silicon.zip`](https://github.com/Shaudars/retehic/releases/latest/download/retehic-macos-apple-silicon.zip) | Unzip and move `retehic.app` to Applications. The app is not notarized, so allow it in **System Settings → Privacy & Security → Open Anyway**. |
| **Windows 10/11** installer | [`retehic-windows-setup.exe`](https://github.com/Shaudars/retehic/releases/latest/download/retehic-windows-setup.exe) | Not code-signed: in SmartScreen choose **More info → Run anyway**. |
| **Windows 10/11** portable | [`retehic-windows-portable.exe`](https://github.com/Shaudars/retehic/releases/latest/download/retehic-windows-portable.exe) | Same as above; runs directly without installing. |

All builds are listed on the [Releases page](https://github.com/Shaudars/retehic/releases).

### macOS vs. Windows Editions

Both editions share the exact same `.osint.json` case format and core investigation workflow:

| Feature | macOS (`Sources/OSINTCanva/`) | Windows ([`windows/`](windows/)) |
| :--- | :--- | :--- |
| **Stack** | Native Swift 5.9+, SwiftUI, AppKit, MapKit (zero dependencies) | Tauri 2 (Rust + WebView2) + plain HTML/JS (no bundler, vendored libs) |
| **2D Graph, Groups, Folders & Media Galleries** | Full support | Full support |
| **3D Globe & Map Providers** | Apple 3D Globe (*Hybrid*, *Standard*, *Satellite*) + OpenStreetMap | Offline 3D Orthographic Globe (`d3-geo`) + OpenStreetMap + Esri Satellite (`Leaflet`) |
| **Live Actions Tracking & Public Camera Viewer** | Included (9 keyless global feeds + live camera viewer) | Not yet ported |
| **OSINT Search Engine & Dork Matrix** | Included | Included |
| **In-App Auto-Updater** | Included (GitHub Release notification + 1-click `.app` swap & relaunch) | Included (GitHub Release notification + 1-click NSIS / portable self-update & relaunch) |
| **Keyboard Shortcuts** | `⌘` (`Cmd`) shortcuts | `Ctrl` shortcuts (`Ctrl+S`, `Ctrl+O`, `Ctrl+K`, `Ctrl+F`) |

See [`windows/README.md`](windows/README.md) for detailed notes on the Windows implementation.

---

## Quick Start

### macOS (Build from Source)

**Requirements:** macOS 14.0 (Sonoma) or later, Swift 5.9+ (Xcode or Command Line Tools), Apple Silicon (`arm64`) for `./build.sh` (or any macOS architecture via Swift Package Manager).

**Option 1 — Build the standalone `.app` bundle *(Recommended)*:**

```zsh
git clone https://github.com/Shaudars/retehic.git
cd retehic
chmod +x build.sh
./build.sh
open retehic.app
```

**Option 2 — Run with Swift Package Manager:**

```zsh
git clone https://github.com/Shaudars/retehic.git
cd retehic
swift run
```

### Windows (Build from Source)

**Requirements:** Windows 10/11, [Node.js 20+](https://nodejs.org), [Rust](https://rustup.rs) (MSVC toolchain), and WebView2 runtime (built into Windows 11).

```powershell
git clone https://github.com/Shaudars/retehic.git
cd retehic\windows
npm install
npx tauri build
```

- Installer output: `windows\src-tauri\target\release\bundle\nsis\`
- Portable executable: `windows\src-tauri\target\release\retehic.exe`
- Development live window: `npx tauri dev` (or `npm run serve` to preview `src/` in a browser at `http://localhost:8080`)

### CI, Automated Releases & Zero-Terminal In-App Updates

[`.github/workflows/build.yml`](.github/workflows/build.yml) automatically builds both the **macOS** (`macos-15`) and **Windows** (`windows-latest`) apps on every push to `main` (or `v*` tag), stamps the resolved version into both app manifests, generates SHA-256 checksums in `latest.json`, and publishes a new GitHub Release automatically:

- **Commit directly on GitHub (no terminal required):** Pushing any commit to `main` auto-increments the patch release (e.g., `v1.0.1`, `v1.0.2`), or you can edit [`VERSION`](VERSION) (e.g., `1.1.0`) in your commit to set a specific version.
- **In-app notification & 1-click upgrade:** Running copies of `retehic` on macOS and Windows check GitHub Releases automatically on launch, on window focus, and every 15 minutes in the background (or manually via **File → Check for Updates…**). When a new release is detected, a notification banner pops up—clicking **Update & Relaunch** verifies the SHA-256 checksum, preserves your open investigation canvas, installs the update in place (replacing `retehic.app` on macOS, running the silent user-level NSIS updater or swapping the portable `.exe` on Windows), and relaunches automatically.

---

## Capabilities

### Force-Directed Investigation Graph
- **Live Physics Simulation** — Toggleable force-directed layout with smooth node dragging, pan/zoom gestures, node pinning, and hover neighborhood highlighting.
- **Directional Link Analysis** — Connect any two entities via toolbar or context menu, customize relationship labels inline, and toggle edge labels on the canvas.
- **Dynamic Grouping & Collapsing** — Combine related nodes into a single **Group** container that automatically redirects external edges; inspect members, extract individual nodes, or ungroup everything at any time.
- **Evidence & Media Galleries** — Attach profile pictures or evidence screenshots to any node, set a primary avatar, or organize media inside dedicated **Folder** nodes with one-click copy/move routing.

### 3D Globe & Geospatial Intelligence
- **Instant View Switching** — Flip between the **2D Graph Canvas** and **3D Globe / Street Map** from the sidebar pill or floating HUD while keeping selection synchronized.
- **Multiple Map Providers** — Switch on the fly between **Apple 3D Globe** (*Hybrid*, *Standard*, *Satellite*) and **OpenStreetMap (OSM)** on macOS, or **Offline 3D Orthographic Globe**, **OpenStreetMap**, and **Esri Satellite** on Windows.
- **Geodesic Link Arcs** — Automatically plots entities with explicit `latitude`/`longitude` coordinates, parsed coordinate metadata (`coord`, `lat`, `gps`, `loc`), or known place names, drawing curved geodesic links between connected nodes.
- **Crosshair Placement & Handoff** — Click directly on the map to pin a node's coordinates, fly smoothly to street level, or hand off coordinates to **Google Maps**, **OpenStreetMap**, or **Apple Maps** (macOS).
- **Live Actions Tracking *(macOS)*** — Activate real-time keyless global telemetry feeds (public traffic & city cameras, flights, orbital stations, seismic events, and natural hazards), proximity radar sweeps, a live public camera viewer, and one-click signal/snapshot capture directly on the 3D globe.

### Directory, Adaptive Inspector & Portability
- **Investigation Directory** — Live counters (nodes, links, geotagged entities), full-text search across labels/notes/metadata/members, category & geotag filter chips, and multi-mode sorting (*Category*, *Name A–Z*, *Most Linked*, *Geotagged First*).
- **Adaptive Inspector Layout** — Automatically docks side-by-side on wide windows and transitions into a floating glass drawer on compact windows (`< 780pt`).
- **Self-Contained Archives** — Save and restore full workspaces as portable `.json` files with embedded JPEG-compressed images. Includes a preloaded sample case (**Operation ZeroCool**) so you can explore every view immediately.

---

## Live Actions Tracking

> [!NOTE]
> **Live Actions Tracking** and the **Live Public Camera Viewer** are currently available in the **macOS** edition and have not yet been ported to the Windows edition.

Toggle **Live Actions** in the 3D Globe toolbar to overlay real-time, keyless public telemetry feeds and live public cameras directly onto your geospatial investigation:

- **5 Real-Time Global Signal Layers** — Enable or refresh live feeds independently, with automatic 25-second background polling and dynamic viewport updates as you pan across the globe:
  - **Public Cameras (`TfL JamCams`, `Fintraffic Finland`, `Caltrans D04`, `Austin Mobility`, `Singapore LTA`)** — Over 2,500 indexed public roadway, intersection, and weather cameras across Europe, North America, and Asia. Click any camera pin (or pick a region from **Cam Hubs**) to open the built-in **Live Camera Viewer** with auto-refreshing JPEG snapshots (10s interval), looping native **AVKit MP4 video clips** (for supported feeds like London JamCams), expandable Cinema mode, next/previous nearby camera cycling, and **Save Snapshot to Graph** to embed live captured frames straight into an investigation node's evidence gallery.
  - **Flights (`ADSB.lol`)** — Live aircraft within 250 NM of the camera center with heading-aligned icons, rolling motion trails, altitude/speed readouts, and emergency squawk alerts (`7700` / `7600` / `7500`).
  - **Satellites (`WhereTheISS.at` + `CelesTrak GP`)** — Live ISS telemetry and notable LEO space stations propagated with Keplerian + J2 orbital math and projected orbital ground tracks.
  - **Quakes (`USGS Seismic`)** — Past 24 hours of M2.5+ seismic activity scaled by magnitude, with depth telemetry and tsunami alert flags.
  - **Events (`NASA EONET`)** — Active wildfires, cyclones, severe storms, and volcanic events with multi-point movement paths.
- **Lightweight Telemetry HUD** — Toggleable vector HUD displaying live Zulu (UTC) time, DMS coordinates, camera altitude, heading, active signal counts, and target track locks with smooth 60fps MapKit performance.
- **Proximity Radar Sweep** — Draw configurable concentric radar rings (`25 km` to `1000 km`) anchored on your selected investigation node (or camera center) and browse a distance-sorted hit drawer.
- **Target Lock, Camera Controls & 1-Click Graph Import** — Lock the 3D camera onto any moving target, toggle **45° Oblique Tilt** or **North-Up** alignment, inspect live distance from your selected node, and promote any live signal (or live camera snapshot) directly into your investigation graph.

<details>
<summary><strong>Live Actions Keyless Feed Endpoints (9 Open Sources)</strong></summary>
<br />

| Layer | Provider | Data | Auth |
| :--- | :--- | :--- | :--- |
| **Cameras (UK)** | `TfL JamCams` | ~890 London traffic cameras (live JPEG + MP4 video clips) | Keyless (Open) |
| **Cameras (Nordics)** | `Fintraffic Digitraffic` | ~800 Finland road & weather cameras (live JPEG) | Keyless (Open) |
| **Cameras (US West)** | `Caltrans D04 CCTV` | ~770 San Francisco Bay Area highway cameras (live JPEG) | Keyless (Open) |
| **Cameras (US South)** | `Austin Mobility SODA` | Austin roadway & intersection cameras (live JPEG) | Keyless (Open) |
| **Cameras (Asia)** | `Singapore LTA` | Full-HD expressway & checkpoint cameras (live JPEG) | Keyless (Open) |
| **Flights** | `ADSB.lol v2` | Regional ADS-B aircraft within 250 NM radius | Keyless (Open) |
| **Satellites** | `WhereTheISS.at` & `CelesTrak GP` | Live ISS position & NORAD orbital elements (J2 propagated) | Keyless (Open) |
| **Quakes** | `USGS GeoJSON` | Global M2.5+ earthquakes from the past 24 hours | Keyless (Open) |
| **Events** | `NASA EONET v3` | Open wildfires, severe storms, cyclones & volcanoes | Keyless (Open) |

</details>

---

## Entity Taxonomy

`retehic` models investigations using nine purpose-built node types, each with distinct visual hierarchy and behavior:

| Node Type | Role | Behavior |
| :--- | :--- | :--- |
| **Base Target** | Primary subject of investigation | Largest node radius (`30pt`), crimson accent, pinned by default |
| **Group** | Collapsible entity cluster | Combines multiple nodes and redirects relationships; supports extraction & ungrouping |
| **Folder** | Visual evidence & screenshot container | Dedicated media gallery hub; receives images moved/copied from other nodes |
| **Account** | Handles, emails, domains, profiles | Standard point node for online identities and digital footprints |
| **Person** | Individuals, associates, analysts | Tracks human subjects, collaborators, and contacts |
| **Place** | Physical locations, offices, relays | Geotaggable anchor for 3D globe plotting and external map handoff |
| **Name / Alias** | Legal names, callsigns, WHOIS names | Links identities across pseudonyms and historical records |
| **Event** | Incidents, timestamps, meetings | Captures chronological milestones and operational activity |
| **Point / Note** | Freeform indicators & observations | Flexible catch-all entity for artifacts, leads, or analyst notes |

---

## OSINT Search Engine

Launch the dedicated **OSINT Search Engine** window from the toolbar to pivot straight from any selected graph node into structured reconnaissance:

- **Entity-Aware Recon & Dork Matrix** — Pre-fills from your active node and tailors queries across 6 modes: *Username / Handle*, *Email Address*, *Domain / Host*, *Person / Real Name*, *Location / Coordinates*, and *General Dork*.
- **Built-In Pivot Sources** — Launches targeted lookups across *GitHub User & Commit Recon*, *X / Social Handle Footprint*, *CRT.sh Certificate Transparency*, *OpenPGP Keyserver*, *Wayback Machine*, *Google / DuckDuckGo OSINT Dorks*, *OpenStreetMap / Nominatim*, and *Google Maps Satellite & Street Recon*.
- **Workspace Graph Correlation** — Cross-references any query against existing nodes, custom metadata, notes, and nested group members in your active graph.

<details>
<summary><strong>Prepared API Connector Pipeline (6 Endpoints)</strong></summary>
<br />

| Connector | Category | Endpoint Pattern | Auth |
| :--- | :--- | :--- | :--- |
| **GitHub Public Recon API** | Code & Commits | `https://api.github.com/search/users?q={query}` | Optional PAT |
| **CRT.sh Certificate Transparency** | Domains & Subdomains | `https://crt.sh/?q={query}&output=json` | Keyless (Open) |
| **OSM Nominatim Geocoder** | Geolocation | `https://nominatim.openstreetmap.org/search?format=json&q={query}` | Keyless (Open) |
| **OpenPGP Keyserver** | Identity & Keys | `https://keys.openpgp.org/vks/v1/by-email/{query}` | Keyless (Open) |
| **Shodan Host & Banner Index** | Infrastructure | `https://api.shodan.io/shodan/host/search?query={query}` | `SHODAN_API_KEY` |
| **Hunter / Breach Intelligence** | Email & Domain OSINT | `https://api.hunter.io/v2/domain-search?domain={query}` | `HUNTER_API_KEY` |

</details>

---

## The First Five Minutes

`retehic` launches with **Operation ZeroCool**, a built-in sample investigation spanning Riga, Tallinn, Frankfurt, Vilnius, Stockholm, and Geneva:

1. **Explore the Force Graph** — Drag nodes around, hover over any entity to isolate its immediate neighborhood, and toggle physics or edge labels from the top toolbar.
2. **Inspect & Enrich** — Click any node to edit its metadata key-value pairs, analyst notes, coordinates, relationships, or attached evidence images in the right Inspector.
3. **Collapse & Expand Clusters** — Inspect the pre-built **Group** node to see how member entities collapse cleanly while retaining external links, or combine two nodes of your own.
4. **Switch to the 3D Globe & Live Actions** — Click **Globe** in the sidebar to see the investigation projected across Earth with geodesic arcs. Switch between Apple 3D Satellite/Hybrid and OpenStreetMap, drop a pin with crosshair click-to-place, or toggle **Live Actions** to watch live public traffic cameras, flights, satellites, quakes, and natural events—and save any hit or live camera snapshot straight into your graph.
5. **Pivot with OSINT Search** — Open the **Search Engine** window to run entity-aware dorks on your selected node, correlate hits against your graph, and export your case via **File Menu → Export Investigation (.json)…**.

<details>
<summary><strong>Preview portable investigation <code>.json</code> format</strong></summary>
<br />

```json
{
  "title": "Operation ZeroCool",
  "nodes": [
    {
      "id": "E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
      "label": "Target: \"ZeroCool\"",
      "subtitle": "Primary Subject",
      "type": "Base Target",
      "notes": "Main target of investigation.",
      "metadata": [
        { "key": "Status", "value": "Active" },
        { "key": "Confidence", "value": "High" }
      ],
      "pictures": [],
      "groupedNodes": [],
      "x": 0,
      "y": 0,
      "isPinned": true,
      "latitude": 56.9496,
      "longitude": 24.1052,
      "locationName": "Riga, Latvia (Primary Ops)"
    }
  ],
  "edges": [
    {
      "sourceId": "E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
      "targetId": "9C5B94B1-35FD-49BB-A110-8E6FC0226625",
      "label": "owns account"
    }
  ]
}
```

</details>

---

## Architecture

### macOS Edition (`Sources/OSINTCanva/`)

A compact, dependency-free Swift target built on Apple system frameworks:

| Module | Responsibility |
| :--- | :--- |
| `OSINTCanvaApp.swift` | macOS app entry point, `AppDelegate`, window sizing, and `--generate-icon` CLI hook |
| `Models.swift` | `OSINTNode`, `OSINTEdge`, `InvestigationGraph`, coordinate parser, and sample dataset |
| `GraphViewModel.swift` | Shared observable state, force-directed physics loop, group operations, and JSON I/O |
| `ContentView.swift` | Split-view shell, directory sidebar, search/sort/filter controls, and adaptive Inspector |
| `GraphCanvasView.swift` | 2D interactive canvas, pan/zoom transforms, node/edge rendering, and hover highlighting |
| `GlobeMapView.swift` | `MKMapView` 3D globe bridge, OSM tile overlays, geodesic arcs, click-to-place HUD, and live signal annotations |
| `LiveActionsEngine.swift` | Live Actions Tracking store, 5 public camera open-data fetchers + live flight/satellite/seismic/event feeds, J2 orbital propagation, and graph snapshot promotion |
| `LiveActionsOverlaysView.swift` | Live Public Camera Viewer (JPEG auto-refresh + native `AVKit` video clips + expandable cinema view), lightweight telemetry HUD, control strip, and proximity radar drawer |
| `InspectorSidebarView.swift` | Entity editor, evidence gallery, metadata manager, geolocation tools, and edge links |
| `SearchEngineWindowView.swift` | Floating OSINT Recon & Dork Matrix window, graph correlation, and connector pipeline |
| `AppIconRenderer.swift` | Programmatic Dark Mode macOS squircle iconset generator from `OSINTcanva.icon` |
| `DelayedHoverName.swift` | Delayed inline toolbar hover label helpers |

### Windows Edition (`windows/`)

A lightweight **Tauri 2** (Rust + WebView2) shell wrapping a bundler-free HTML/CSS/JS frontend with hardened `.osint.json` import sanitization and vendored offline map libraries:

| Module | Responsibility |
| :--- | :--- |
| `src-tauri/src/lib.rs` | Thin Rust backend exposing native file dialog, browser opener, and `read_text_file` / `write_text_file` commands |
| `src/js/model.js` & `store.js` | Cross-platform `.osint.json` schema, sanitized import parser, physics simulation, and shared reactive state |
| `src/js/graphview.js` | 2D interactive force-directed link canvas, grouping, dragging, and hover highlighting |
| `src/js/globeview.js` | Offline orthographic 3D globe (`d3-geo` + `countries-110m.json`), OpenStreetMap & Esri Satellite (`Leaflet`), and geodesic links |
| `src/js/sidebar.js` & `inspector.js` | Investigation directory, search/filter/sort controls, adaptive Inspector drawer, and evidence media galleries |
| `src/js/search.js` & `io.js` | OSINT Search Engine dork matrix, graph correlation, and native/browser JSON export & import |

<details>
<summary><strong>Repository Layout</strong></summary>
<br />

```text
retehic/
├── Package.swift                             # Swift Package Manager manifest (macOS 14+)
├── build.sh                                  # Native macOS .app bundle & icon build script
├── .github/workflows/build.yml               # CI builds (macOS + Windows) & v* GitHub Releases
├── docs/
│   └── logo.png                              # Rendered macOS Dark Mode app icon
├── OSINTcanva.icon/                          # Icon source assets & metadata
├── retehic.app/
│   └── Contents/
│       └── Info.plist                        # macOS app bundle manifest
├── Sources/
│   └── OSINTCanva/
│       ├── OSINTCanvaApp.swift
│       ├── Models.swift
│       ├── GraphViewModel.swift
│       ├── ContentView.swift
│       ├── GraphCanvasView.swift
│       ├── GlobeMapView.swift
│       ├── LiveActionsEngine.swift
│       ├── LiveActionsOverlaysView.swift
│       ├── InspectorSidebarView.swift
│       ├── SearchEngineWindowView.swift
│       ├── AppIconRenderer.swift
│       └── DelayedHoverName.swift
└── windows/                                  # Windows edition (Tauri 2 + Rust + WebView2)
    ├── README.md                             # Windows build instructions & platform differences
    ├── package.json                          # Tauri CLI & local preview script
    ├── scripts/serve.mjs                     # Local HTTP dev server for browser preview
    ├── src-tauri/
    │   ├── Cargo.toml                        # Rust Tauri 2 dependencies
    │   ├── tauri.conf.json                   # Window, security & NSIS installer config
    │   └── src/
    │       ├── main.rs
    │       └── lib.rs                        # Native file I/O & dialog commands
    └── src/
        ├── index.html                        # CSP-hardened app shell
        ├── style.css
        ├── js/                               # model, store, graphview, globeview, inspector, sidebar, search, io, ui, main
        └── vendor/                           # Vendored d3-geo, topojson-client, Leaflet, countries-110m.json
```

</details>

---

> [!NOTE]
> **Disclaimer:** `retehic` is intended for lawful Open-Source Intelligence (OSINT) research, cybersecurity investigations, journalism, and educational link analysis. Users are responsible for complying with all applicable laws and third-party platform terms of service.
