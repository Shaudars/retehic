# retehic

**retehic** is a native macOS Open-Source Intelligence (OSINT) investigation canvas, link-analysis graph, and 3D geospatial workspace built with SwiftUI, AppKit, and MapKit.

Designed with zero third-party dependencies, `retehic` lets analysts map targets, identities, infrastructure, media evidence, and geographic footprints across an interactive force-directed graph and a 3D Earth globe—all inside a fast, dark-mode native desktop app.

---

## Features

### Interactive Force-Directed Investigation Graph
- **Rich OSINT Entity Taxonomy** — Model investigations using specialized node types:
  - **Base Target** (primary subject, pinned by default)
  - **Group** (collapsible container that combines multiple nodes and redirects their relationships, with single-node extraction and full ungrouping)
  - **Folder** (dedicated evidence & screenshot gallery container)
  - **Account**, **Person**, **Place**, **Name / Alias**, **Event**, and **Point / Note**
- **Live Physics & Canvas Controls** — Toggleable force-directed layout simulation, pan & zoom gestures, node pinning, hover neighborhood highlighting, relationship connection mode, and toggleable edge labels.
- **Evidence & Metadata** — Attach profile pictures or evidence galleries, custom key-value metadata, freeform analyst notes, and labeled directional relationships.

### 3D Globe & Geospatial Intelligence
- **Dual Workspace Modes** — Seamlessly switch between the **2D Graph Canvas** and an interactive **3D Globe / Street Map**.
- **Multiple Map Providers** — Choose between **Apple 3D Globe** (*Hybrid*, *Standard*, *Satellite*) and **OpenStreetMap (OSM)** tile overlays.
- **Geodesic Link Visualization** — Automatically plots geotagged entities (from explicit latitude/longitude or parsed coordinate metadata) and renders geodesic arcs between connected nodes.
- **Click-to-Place & External Map Handoff** — Place node coordinates directly on the map with a crosshair cursor, fly smoothly to street level, or open locations in Apple Maps, Google Maps, or OpenStreetMap.

### OSINT Search Engine Window
- **Recon & Dork Matrix** — Dedicated floating window linked to your active investigation graph with entity-aware search builders (*Username / Handle*, *Email*, *Domain / Host*, *Person*, *Location / Coordinates*, *General Dork*) grouped across Identity & Social, Domains & Infra, Code & Leaks, and Geolocation.
- **Graph Correlation** — Cross-reference queries against existing nodes, metadata, notes, and grouped members in the current workspace.
- **Engine Connectors (Prepared Pipeline)** — Configurable connector architecture prepared for open and API-backed endpoints (GitHub Public Recon, CRT.sh Certificate Transparency, OSM Nominatim, OpenPGP Keyserver, Shodan, Hunter).

### Directory, Adaptive Inspector & Portability
- **Directory Sidebar** — Live node/link/geotagged metrics, full-text search, category & geotag filter chips, and multi-mode sorting (*Category*, *Name A–Z*, *Most Linked*, *Geotagged First*).
- **Adaptive Inspector** — Docked side panel on wide windows that automatically transitions into a floating glass drawer in compact windows.
- **Self-Contained JSON Export / Import** — Save and restore full investigations—including embedded images, grouped nodes, coordinates, and edges—as portable `.json` files. Ships with a built-in sample investigation (*Operation ZeroCool*).

---

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Swift 5.9+** (Xcode or macOS Command Line Tools)
- **Apple Silicon (`arm64`)** for the default `build.sh` bundle script (or any supported macOS architecture via Swift Package Manager)

---

## Getting Started

### Build the Native `.app` Bundle (Recommended)

The included build script compiles the Swift sources directly with `swiftc`, packages the macOS Dark Mode app icon from `OSINTcanva.icon`, and outputs a runnable `retehic.app` bundle:

```zsh
chmod +x build.sh
./build.sh
open retehic.app
```

### Run via Swift Package Manager

You can also build and run `retehic` directly with SwiftPM:

```zsh
swift run
```

---

## Project Structure

```text
retehic/
├── Package.swift                             # Swift Package Manager manifest (macOS 14+)
├── build.sh                                  # Native .app bundle & icon build script
├── OSINTcanva.icon/                          # App icon source assets & metadata
├── retehic.app/
│   └── Contents/
│       └── Info.plist                        # macOS app bundle manifest
└── Sources/
    └── OSINTCanva/
        ├── OSINTCanvaApp.swift               # App entry point, AppDelegate & icon CLI hook
        ├── Models.swift                      # Node, Edge, Graph models & sample dataset
        ├── GraphViewModel.swift              # State, physics simulation, groups & JSON I/O
        ├── ContentView.swift                 # Main split view, toolbar & directory sidebar
        ├── GraphCanvasView.swift             # 2D interactive force-directed graph canvas
        ├── GlobeMapView.swift                # 3D MapKit globe, OSM tiles & geodesic edges
        ├── InspectorSidebarView.swift        # Node inspector, galleries, metadata & links
        ├── SearchEngineWindowView.swift      # OSINT Search Engine & correlation window
        ├── AppIconRenderer.swift             # Programmatic macOS squircle icon generator
        └── DelayedHoverName.swift            # Delayed inline hover tooltip helpers
```

---

## Usage Overview

1. **Create Entities** — Use the top toolbar or sidebar quick-add buttons to add a **Base Target**, **Group**, **Folder**, or **Point Node**.
2. **Connect Relationships** — Select a node and click **Connect Node** (or use the node context menu) to link it to another entity, then edit the relationship label in the Inspector.
3. **Group & Organize** — Combine related nodes into a **Group** node to simplify dense graphs while preserving edges; expand or extract members anytime.
4. **Geolocate & Explore in 3D** — Switch to **Globe** mode from the sidebar pill or bottom-right HUD to inspect spatial connections, click to place coordinates, and switch between Apple 3D Globe and OpenStreetMap.
5. **Run OSINT Recon** — Open the **Search Engine** window from the toolbar to generate targeted recon queries from your selected node and correlate findings back into the graph.
6. **Save & Share** — Use **File Menu → Export Investigation (.json)…** to archive or transfer your workspace.

---

## Disclaimer

`retehic` is intended for lawful Open-Source Intelligence (OSINT) research, cybersecurity investigations, journalism, and educational link analysis. Users are responsible for complying with all applicable laws and platform terms of service.
