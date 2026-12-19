// Geospatial view.
//   "globe"     : offline orthographic globe (d3-geo + Natural Earth country shapes), geodesic link arcs
//   "osm"       : OpenStreetMap tiles (Leaflet)
//   "satellite" : Esri World Imagery tiles (Leaflet)

import { store } from "./store.js";
import { typeInfo } from "./model.js";
import { clamp, esc } from "./util.js";
import { svg } from "./icons.js";
import { showMenu } from "./ui.js";
import { nodeMenu } from "./graphview.js";

const RAD = Math.PI / 180;

/** Points along the great circle between two coordinates, longitudes kept continuous. */
export function greatCircle(lat1, lon1, lat2, lon2, steps = 48) {
  const p1 = lat1 * RAD;
  const l1 = lon1 * RAD;
  const p2 = lat2 * RAD;
  const l2 = lon2 * RAD;
  const d = 2 * Math.asin(Math.sqrt(Math.sin((p2 - p1) / 2) ** 2 + Math.cos(p1) * Math.cos(p2) * Math.sin((l2 - l1) / 2) ** 2));
  if (!d || Number.isNaN(d)) return [[lat1, lon1], [lat2, lon2]];
  const pts = [];
  let prevLon = lon1;
  for (let i = 0; i <= steps; i++) {
    const f = i / steps;
    const A = Math.sin((1 - f) * d) / Math.sin(d);
    const B = Math.sin(f * d) / Math.sin(d);
    const x = A * Math.cos(p1) * Math.cos(l1) + B * Math.cos(p2) * Math.cos(l2);
    const y = A * Math.cos(p1) * Math.sin(l1) + B * Math.cos(p2) * Math.sin(l2);
    const z = A * Math.sin(p1) + B * Math.sin(p2);
    const lat = Math.atan2(z, Math.sqrt(x * x + y * y)) / RAD;
    let lon = Math.atan2(y, x) / RAD;
    while (lon - prevLon > 180) lon -= 360;
    while (lon - prevLon < -180) lon += 360;
    prevLon = lon;
    pts.push([lat, lon]);
  }
  return pts;
}

function hexA(hex, a) {
  const n = parseInt(hex.slice(1), 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
}

export class GlobeView {
  constructor(container) {
    this.el = container;
    this.el.innerHTML = `
      <div class="globe-wrap"><canvas class="globe-canvas"></canvas></div>
      <div class="map-wrap"><div class="map-el"></div></div>
      <div class="map-hint" hidden></div>`;
    this.wrap = this.el.querySelector(".globe-wrap");
    this.canvas = this.el.querySelector(".globe-canvas");
    this.ctx = this.canvas.getContext("2d");
    this.mapWrap = this.el.querySelector(".map-wrap");
    this.mapEl = this.el.querySelector(".map-el");
    this.hint = this.el.querySelector(".map-hint");

    this.active = false;
    this.w = 1;
    this.h = 1;
    this.dpr = 1;
    this.center = { lon: store.globeFocus.lon, lat: store.globeFocus.lat };
    this.k = 2.6;
    this.anim = null;
    this.drag = null;
    this.hoverId = null;
    this.world = null;
    this.land = null;
    this.borders = null;
    this.dirty = true;
    this.pins = [];

    this.map = null;
    this.tileLayer = null;
    this.markers = new Map();
    this.lines = [];
    this.tileErrors = 0;
    this.lastFocusN = store.globeFocus.n;

    this.loadWorld();
    this.ro = new ResizeObserver(() => this.resize());
    this.ro.observe(this.el);
    this.bindGlobe();

    store.on((reason) => this.onStore(reason));
    requestAnimationFrame((t) => this.loop(t));
  }

  async loadWorld() {
    try {
      const res = await fetch("vendor/countries-110m.json");
      this.world = await res.json();
      this.land = topojson.feature(this.world, this.world.objects.countries);
      this.borders = topojson.mesh(this.world, this.world.objects.countries, (a, b) => a !== b);
      this.dirty = true;
    } catch (err) {
      console.warn("world data unavailable", err);
    }
  }

  get provider() {
    return store.globeProvider;
  }

  setActive(on) {
    this.active = on;
    this.el.style.display = on ? "" : "none";
    if (!on) return;
    this.resize();
    this.applyProvider();
    this.dirty = true;
  }

  resize() {
    const r = this.el.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) return;
    this.dpr = window.devicePixelRatio || 1;
    this.w = r.width;
    this.h = r.height;
    this.canvas.width = Math.round(r.width * this.dpr);
    this.canvas.height = Math.round(r.height * this.dpr);
    this.canvas.style.width = `${r.width}px`;
    this.canvas.style.height = `${r.height}px`;
    this.dirty = true;
    this.map?.invalidateSize();
  }

  // ---- store events -----------------------------------------------------------------------

  onStore(reason) {
    if (!this.active) return;
    if (reason === "globe-zoom-in") return this.zoomBy(1);
    if (reason === "globe-zoom-out") return this.zoomBy(-1);
    if (reason === "provider" || reason === "mode") this.applyProvider();
    if (reason === "globe-focus") this.applyFocus();
    if (reason === "view" || reason === "provider" || reason === "mode") this.updateCursor();
    this.dirty = true;
    if (this.provider !== "globe") this.scheduleMapRefresh();
  }

  applyProvider() {
    const isGlobe = this.provider === "globe";
    this.wrap.style.display = isGlobe ? "" : "none";
    this.mapWrap.style.display = isGlobe ? "none" : "";
    this.hint.hidden = true;
    if (!isGlobe) {
      this.ensureMap();
      this.setTiles();
      this.map.invalidateSize();
      this.scheduleMapRefresh();
      if (!this._mapPositioned) {
        this._mapPositioned = true;
        this.map.setView([store.globeFocus.lat, store.globeFocus.lon], store.globeFocus.street ? 16 : 5, { animate: false });
      }
    } else {
      this.resize();
    }
    this.updateCursor();
  }

  applyFocus() {
    const f = store.globeFocus;
    if (f.n === this.lastFocusN && !f.reset) return;
    this.lastFocusN = f.n;
    if (this.provider === "globe") {
      this.flyGlobe(f.lat, f.lon, f.k ?? null);
    } else {
      if (this.mapWrap.style.display === "none" || !this.tileLayer) {
        this.applyProvider();
      } else {
        this.ensureMap();
      }
      const zoom = f.street ? 16 : f.reset ? 5 : Math.max(this._mapPositioned ? this.map.getZoom() : 5, 6);
      if (!this._mapPositioned) {
        this._mapPositioned = true;
        this.map.setView([f.lat, f.lon], zoom, { animate: false });
      } else {
        this.map.flyTo([f.lat, f.lon], zoom, { duration: 0.8 });
      }
    }
  }

  updateCursor() {
    const placing = store.placingLocation;
    this.canvas.style.cursor = placing ? "crosshair" : "grab";
    if (this.mapEl) this.mapEl.style.cursor = placing ? "crosshair" : "";
    this.el.classList.toggle("placing", placing);
  }

  zoomLabel() {
    if (this.provider === "globe") return `${Math.round(this.k * 100)}%`;
    return this.map ? `z${this.map.getZoom()}` : "";
  }

  zoomBy(dir) {
    if (this.provider === "globe") {
      this.k = clamp(this.k * (dir > 0 ? 1.35 : 1 / 1.35), 0.55, 14);
      this.dirty = true;
      store.notify("zoom");
    } else if (this.map) {
      dir > 0 ? this.map.zoomIn() : this.map.zoomOut();
    }
  }

  // ---- orthographic globe -----------------------------------------------------------------------

  makeProjection() {
    const R = (Math.min(this.w, this.h) / 2) * 0.92 * this.k;
    return d3
      .geoOrthographic()
      .translate([this.w / 2, this.h / 2])
      .scale(R)
      .clipAngle(90)
      .rotate([-this.center.lon, -this.center.lat, 0])
      .precision(0.4);
  }

  flyGlobe(lat, lon, k = null) {
    const from = { ...this.center, k: this.k };
    let dLon = lon - from.lon;
    while (dLon > 180) dLon -= 360;
    while (dLon < -180) dLon += 360;
    this.anim = { from, to: { lon: from.lon + dLon, lat, k: k ?? this.k }, t0: performance.now(), ms: 700 };
  }

  loop(now) {
    if (this.active && this.provider === "globe") {
      if (this.anim) {
        const a = this.anim;
        const t = clamp((now - a.t0) / a.ms, 0, 1);
        const e = 1 - Math.pow(1 - t, 3);
        this.center = { lon: a.from.lon + (a.to.lon - a.from.lon) * e, lat: a.from.lat + (a.to.lat - a.from.lat) * e };
        this.k = a.from.k + (a.to.k - a.from.k) * e;
        this.dirty = true;
        if (t >= 1) this.anim = null;
      }
      if (this.dirty) {
        this.dirty = false;
        this.drawGlobe();
      }
    }
    requestAnimationFrame((t) => this.loop(t));
  }

  drawGlobe() {
    const ctx = this.ctx;
    ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    ctx.fillStyle = "#0b0d14";
    ctx.fillRect(0, 0, this.w, this.h);

    const proj = this.makeProjection();
    const path = d3.geoPath(proj, ctx);
    const R = proj.scale();
    const cx = this.w / 2;
    const cy = this.h / 2;

    // atmosphere glow
    const glow = ctx.createRadialGradient(cx, cy, R * 0.96, cx, cy, R * 1.14);
    glow.addColorStop(0, "rgba(64,217,224,0.22)");
    glow.addColorStop(1, "rgba(64,217,224,0)");
    ctx.fillStyle = glow;
    ctx.beginPath();
    ctx.arc(cx, cy, R * 1.14, 0, Math.PI * 2);
    ctx.fill();

    // ocean
    const ocean = ctx.createRadialGradient(cx - R * 0.35, cy - R * 0.4, R * 0.1, cx, cy, R);
    ocean.addColorStop(0, "#17324f");
    ocean.addColorStop(1, "#0b1a2e");
    ctx.fillStyle = ocean;
    ctx.beginPath();
    path({ type: "Sphere" });
    ctx.fill();

    // graticule
    ctx.beginPath();
    path(d3.geoGraticule10());
    ctx.strokeStyle = "rgba(120,180,220,0.14)";
    ctx.lineWidth = 0.6;
    ctx.stroke();

    // land + borders
    if (this.land) {
      ctx.beginPath();
      path(this.land);
      ctx.fillStyle = "#24473a";
      ctx.fill();
      ctx.beginPath();
      path(this.borders);
      ctx.strokeStyle = "rgba(190,230,210,0.35)";
      ctx.lineWidth = 0.6;
      ctx.stroke();
      ctx.beginPath();
      path(this.land);
      ctx.strokeStyle = "rgba(190,230,210,0.5)";
      ctx.lineWidth = 0.8;
      ctx.stroke();
    }

    // rim
    ctx.beginPath();
    path({ type: "Sphere" });
    ctx.strokeStyle = "rgba(160,210,255,0.45)";
    ctx.lineWidth = 1.2;
    ctx.stroke();

    // links (geodesic arcs)
    const nodes = store.graph.nodes;
    const byId = new Map(nodes.map((n) => [n.id, n]));
    const locs = new Map(nodes.map((n) => [n.id, store.resolvedLocation(n)]));
    const focus = store.hoveredId ?? store.selectedId;
    for (const e of store.graph.edges) {
      const sn = byId.get(e.sourceId);
      const tn = byId.get(e.targetId);
      const a = locs.get(e.sourceId);
      const b = locs.get(e.targetId);
      if (!a || !b || !sn || !tn) continue;
      const focused = focus === e.sourceId || focus === e.targetId;
      const bothMatch = store.matchesFilter(sn) && store.matchesFilter(tn);
      ctx.beginPath();
      path({ type: "LineString", coordinates: [[a.longitude, a.latitude], [b.longitude, b.latitude]] });
      ctx.strokeStyle = focused
        ? "rgba(64,217,224,0.95)"
        : bothMatch
          ? "rgba(64,217,224,0.4)"
          : "rgba(64,217,224,0.1)";
      ctx.lineWidth = focused ? 2.2 : 1.3;
      ctx.stroke();
    }

    // pins
    this.pins = [];
    const center = [this.center.lon, this.center.lat];
    const labelAll = nodes.length <= 14 || this.k > 1.8;
    const ordered = [...nodes].sort((a, b) => (a.id === store.selectedId) - (b.id === store.selectedId));
    for (const n of ordered) {
      const loc = locs.get(n.id);
      if (d3.geoDistance(center, [loc.longitude, loc.latitude]) > Math.PI / 2 - 0.02) continue;
      const pt = proj([loc.longitude, loc.latitude]);
      if (!pt) continue;
      const info = typeInfo(n.type);
      const sel = n.id === store.selectedId;
      const hov = n.id === this.hoverId;
      const dimmed = !store.matchesFilter(n);
      const r = sel ? 8.5 : hov ? 8 : 6.5;
      this.pins.push({ id: n.id, x: pt[0], y: pt[1], r: r + 4 });

      ctx.save();
      ctx.globalAlpha = dimmed ? 0.24 : 1;
      if (sel) {
        ctx.shadowColor = hexA(info.color, 0.9);
        ctx.shadowBlur = 14;
      }
      ctx.beginPath();
      ctx.arc(pt[0], pt[1], r, 0, Math.PI * 2);
      ctx.fillStyle = loc.isExact ? info.color : hexA(info.color, 0.35);
      ctx.fill();
      ctx.shadowBlur = 0;
      ctx.lineWidth = sel ? 2.4 : 1.6;
      ctx.strokeStyle = sel ? "#fff" : "rgba(255,255,255,0.85)";
      if (!loc.isExact) ctx.setLineDash([2.5, 2.5]);
      ctx.beginPath();
      ctx.arc(pt[0], pt[1], r, 0, Math.PI * 2);
      ctx.stroke();
      ctx.setLineDash([]);

      if (labelAll || sel || hov || n.type === "Base Target") {
        const text = n.label.length > 32 ? `${n.label.slice(0, 31)}…` : n.label;
        ctx.font = `${sel ? 600 : 500} 11px "Segoe UI", system-ui, sans-serif`;
        const tw = ctx.measureText(text).width;
        ctx.fillStyle = `rgba(0,0,0,${sel || hov ? 0.82 : 0.55})`;
        const bx = pt[0] - tw / 2 - 5;
        const by = pt[1] - r - 21;
        ctx.beginPath();
        ctx.roundRect(bx, by, tw + 10, 17, 5);
        ctx.fill();
        ctx.fillStyle = "#fff";
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.fillText(text, pt[0], by + 9);
      }
      ctx.restore();
    }

    this._proj = proj;
  }

  bindGlobe() {
    const c = this.canvas;
    c.addEventListener("pointerdown", (e) => {
      if (e.button === 2) return;
      c.setPointerCapture(e.pointerId);
      this.anim = null;
      const p = this.pos(e);
      this.drag = { start: p, last: p, moved: false };
    });
    c.addEventListener("pointermove", (e) => {
      const p = this.pos(e);
      if (!this.drag) {
        const hit = this.pinAt(p);
        const id = hit?.id ?? null;
        if (id !== this.hoverId) {
          this.hoverId = id;
          store.hoveredId = id;
          this.dirty = true;
        }
        c.style.cursor = store.placingLocation ? "crosshair" : hit ? "pointer" : "grab";
        return;
      }
      const d = this.drag;
      if (!d.moved && Math.hypot(p.x - d.start.x, p.y - d.start.y) < 4) return;
      d.moved = true;
      const sens = 0.28 / this.k;
      this.center.lon -= (p.x - d.last.x) * sens;
      this.center.lat = clamp(this.center.lat + (p.y - d.last.y) * sens, -85, 85);
      d.last = p;
      c.style.cursor = "grabbing";
      this.dirty = true;
    });
    c.addEventListener("pointerup", (e) => {
      const d = this.drag;
      this.drag = null;
      try {
        c.releasePointerCapture(e.pointerId);
      } catch {
        /* released */
      }
      if (!d || d.moved) return;
      const p = this.pos(e);
      if (store.placingLocation) return this.placeAt(p);
      const hit = this.pinAt(p);
      if (hit) {
        if (store.connectingFromId) {
          if (store.connectingFromId !== hit.id) store.toggleConnection(store.connectingFromId, hit.id, "linked");
          store.connectingFromId = null;
        }
        store.select(hit.id);
      } else {
        store.select(null);
      }
    });
    c.addEventListener(
      "wheel",
      (e) => {
        e.preventDefault();
        this.k = clamp(this.k * Math.exp(-e.deltaY * 0.0015), 0.55, 14);
        this.dirty = true;
        store.notify("zoom");
      },
      { passive: false },
    );
    c.addEventListener("contextmenu", (e) => {
      e.preventDefault();
      const hit = this.pinAt(this.pos(e));
      if (!hit) return;
      store.select(hit.id);
      showMenu(e.clientX, e.clientY, nodeMenu(store.node(hit.id)));
    });
  }

  pos(e) {
    const r = this.canvas.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }

  pinAt(p) {
    for (let i = this.pins.length - 1; i >= 0; i--) {
      const pin = this.pins[i];
      if (Math.hypot(p.x - pin.x, p.y - pin.y) <= pin.r) return pin;
    }
    return null;
  }

  placeAt(p) {
    const proj = this._proj;
    if (!proj?.invert) return;
    const ll = proj.invert([p.x, p.y]);
    if (!ll || Number.isNaN(ll[0]) || Number.isNaN(ll[1])) return;
    // reject clicks outside the sphere
    const dist = Math.hypot(p.x - this.w / 2, p.y - this.h / 2);
    if (dist > proj.scale()) return;
    this.commitPlacement(ll[1], ll[0]);
  }

  commitPlacement(lat, lon) {
    if (!store.selectedId) return;
    store.setNodeLocation(store.selectedId, lat, lon);
    store.placingLocation = false;
    store.notify("view");
  }

  // ---- Leaflet maps -----------------------------------------------------------------------------

  ensureMap() {
    if (this.map) return;
    this.map = L.map(this.mapEl, { zoomControl: false, worldCopyJump: true, minZoom: 2, maxZoom: 19, zoomSnap: 1 });
    this.map.on("click", (e) => {
      if (store.placingLocation) {
        this.commitPlacement(e.latlng.lat, ((e.latlng.lng + 540) % 360) - 180);
      } else {
        store.select(null);
      }
    });
    this.map.on("zoomend", () => store.notify("zoom"));
    this.map.attributionControl.setPrefix('<a href="https://leafletjs.com" target="_blank" rel="noopener">Leaflet</a>');
    this.markerLayer = L.layerGroup().addTo(this.map);
    this.lineLayer = L.layerGroup().addTo(this.map);
  }

  setTiles() {
    const key = this.provider;
    if (this._tileKey === key) return;
    this._tileKey = key;
    if (this.tileLayer) this.map.removeLayer(this.tileLayer);
    if (key === "satellite") {
      this.tileLayer = L.tileLayer(
        "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
        { maxZoom: 19, attribution: "Imagery © Esri, Maxar, Earthstar Geographics" },
      );
    } else {
      this.tileLayer = L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
        maxZoom: 19,
        attribution: "© OpenStreetMap contributors",
      });
    }
    this.tileErrors = 0;
    this.tileLayer.on("tileerror", () => {
      this.tileErrors++;
      if (this.tileErrors === 4) {
        this.hint.hidden = false;
        this.hint.textContent = "Map tiles could not be loaded. Check your internet connection, or switch to the offline 3D Globe.";
      }
    });
    this.tileLayer.on("tileload", () => {
      if (!this.hint.hidden) this.hint.hidden = true;
    });
    this.tileLayer.addTo(this.map);
  }

  scheduleMapRefresh() {
    if (this._mapRaf) return;
    this._mapRaf = requestAnimationFrame(() => {
      this._mapRaf = null;
      this.refreshMap();
    });
  }

  refreshMap() {
    if (!this.map || this.provider === "globe") return;
    this.markerLayer.clearLayers();
    this.lineLayer.clearLayers();
    const nodes = store.graph.nodes;
    const byId = new Map(nodes.map((n) => [n.id, n]));
    const locs = new Map(nodes.map((n) => [n.id, store.resolvedLocation(n)]));
    const focus = store.selectedId;

    for (const e of store.graph.edges) {
      const sn = byId.get(e.sourceId);
      const tn = byId.get(e.targetId);
      const a = locs.get(e.sourceId);
      const b = locs.get(e.targetId);
      if (!a || !b || !sn || !tn) continue;
      const focused = focus === e.sourceId || focus === e.targetId;
      const bothMatch = store.matchesFilter(sn) && store.matchesFilter(tn);
      L.polyline(greatCircle(a.latitude, a.longitude, b.latitude, b.longitude), {
        color: "#40d9e0",
        weight: focused ? 3 : 1.8,
        opacity: focused ? 0.95 : bothMatch ? 0.5 : 0.14,
        interactive: false,
      }).addTo(this.lineLayer);
    }

    for (const n of nodes) {
      const loc = locs.get(n.id);
      const info = typeInfo(n.type);
      const sel = n.id === store.selectedId;
      const dim = !store.matchesFilter(n);
      const icon = L.divIcon({
        className: "",
        iconSize: [30, 30],
        iconAnchor: [15, 15],
        html: `<div class="map-pin${sel ? " sel" : ""}${loc.isExact ? "" : " est"}${dim ? " dim" : ""}" style="--c:${info.color}">${svg(info.icon, 15, "#fff", 2.1)}</div>`,
      });
      const m = L.marker([loc.latitude, loc.longitude], { icon, zIndexOffset: sel ? 1000 : 0, keyboard: false });
      // Leaflet renders tooltip strings as HTML.
      m.bindTooltip(esc(`${n.label}${loc.locationLabel ? ` — ${loc.locationLabel}` : ""}`), {
        direction: "top",
        offset: [0, -14],
        permanent: sel,
        className: "map-tip",
      });
      m.on("click", (ev) => {
        L.DomEvent.stopPropagation(ev);
        if (store.placingLocation) {
          this.commitPlacement(ev.latlng.lat, ((ev.latlng.lng + 540) % 360) - 180);
          return;
        }
        if (store.connectingFromId) {
          if (store.connectingFromId !== n.id) store.toggleConnection(store.connectingFromId, n.id, "linked");
          store.connectingFromId = null;
        }
        store.select(n.id);
      });
      m.on("contextmenu", (ev) => {
        L.DomEvent.preventDefault(ev);
        store.select(n.id);
        showMenu(ev.originalEvent.clientX, ev.originalEvent.clientY, nodeMenu(store.node(n.id)));
      });
      m.addTo(this.markerLayer);
    }
  }
}
