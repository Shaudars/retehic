// Geospatial view.
//   "globe"     : offline orthographic globe (d3-geo + Natural Earth country shapes), geodesic link arcs
//   "osm"       : OpenStreetMap tiles (Leaflet)
//   "satellite" : Esri World Imagery tiles (Leaflet)

import { store } from "./store.js";
import { typeInfo } from "./model.js";
import { clamp, esc, hexA } from "./util.js";
import { svg } from "./icons.js";
import { showMenu } from "./ui.js";
import { nodeMenu } from "./graphview.js";

const RAD = Math.PI / 180;
const TAU = Math.PI * 2;
const SIN_HORIZON_CLIP = Math.sin(0.02); // cos(PI/2 - 0.02), exact match for geoDistance <= PI/2 - 0.02

const arcCache = new Map();

/** Points along the great circle between two coordinates, longitudes kept continuous (cached). */
export function greatCircle(lat1, lon1, lat2, lon2, steps = 48) {
  const key = `${lat1},${lon1},${lat2},${lon2},${steps}`;
  const cached = arcCache.get(key);
  if (cached) return cached;

  const p1 = lat1 * RAD;
  const l1 = lon1 * RAD;
  const p2 = lat2 * RAD;
  const l2 = lon2 * RAD;
  const sinDp = Math.sin((p2 - p1) * 0.5);
  const sinDl = Math.sin((l2 - l1) * 0.5);
  const cosP1 = Math.cos(p1);
  const cosP2 = Math.cos(p2);
  const d = 2 * Math.asin(Math.sqrt(sinDp * sinDp + cosP1 * cosP2 * sinDl * sinDl));
  if (!d || Number.isNaN(d)) return [[lat1, lon1], [lat2, lon2]];

  const sinD = Math.sin(d);
  const invSinD = 1 / sinD;
  const x1 = cosP1 * Math.cos(l1);
  const y1 = cosP1 * Math.sin(l1);
  const z1 = Math.sin(p1);
  const x2 = cosP2 * Math.cos(l2);
  const y2 = cosP2 * Math.sin(l2);
  const z2 = Math.sin(p2);

  const pts = new Array(steps + 1);
  let prevLon = lon1;
  for (let i = 0; i <= steps; i++) {
    const f = i / steps;
    const A = Math.sin((1 - f) * d) * invSinD;
    const B = Math.sin(f * d) * invSinD;
    const x = A * x1 + B * x2;
    const y = A * y1 + B * y2;
    const z = A * z1 + B * z2;
    const lat = Math.atan2(z, Math.sqrt(x * x + y * y)) / RAD;
    let lon = Math.atan2(y, x) / RAD;
    while (lon - prevLon > 180) lon -= 360;
    while (lon - prevLon < -180) lon += 360;
    prevLon = lon;
    pts[i] = [lat, lon];
  }

  if (arcCache.size >= 4096) arcCache.clear();
  arcCache.set(key, pts);
  return pts;
}

// Singleton pre-converted world geometry (parsed and merged once across the session)
let worldCache = null;
let worldPromise = null;

function ensureWorldData() {
  if (worldCache) return Promise.resolve(worldCache);
  if (worldPromise) return worldPromise;
  if (typeof fetch !== "function") return Promise.resolve(null);
  worldPromise = fetch("vendor/countries-110m.json")
    .then((res) => res.json())
    .then((world) => {
      // Merge country polygons once to eliminate duplicate internal-border clipping during fill,
      // and extract interior borders once as a single MultiLineString mesh.
      const landMerged = topojson.merge(world, world.objects.countries.geometries);
      const borders = topojson.mesh(world, world.objects.countries, (a, b) => a !== b);
      const graticule = d3.geoGraticule10();
      worldCache = { world, landMerged, borders, graticule };
      return worldCache;
    })
    .catch((err) => {
      worldPromise = null;
      console.warn("world data unavailable", err);
      return null;
    });
  return worldPromise;
}

function makePinIcon(pinClass, info) {
  return L.divIcon({
    className: "",
    iconSize: [30, 30],
    iconAnchor: [15, 15],
    html: `<div class="${pinClass}" style="--c:${info.color}">${svg(info.icon, 15, "#fff", 2.1)}</div>`,
  });
}

// Reusable GeoJSON LineString wrapper to avoid per-edge allocations during 3D globe rendering
const SHARED_ARC = {
  type: "LineString",
  coordinates: [
    [0, 0],
    [0, 0],
  ],
};

export class GlobeView {
  constructor(container) {
    this.el = container;
    this.el.innerHTML = `
      <div class="globe-wrap"><canvas class="globe-canvas"></canvas></div>
      <div class="map-wrap"><div class="map-el"></div></div>
      <div class="map-hint" hidden></div>`;
    this.wrap = this.el.querySelector(".globe-wrap");
    this.canvas = this.el.querySelector(".globe-canvas");
    this.ctx = this.canvas.getContext("2d", { alpha: false });
    this.mapWrap = this.el.querySelector(".map-wrap");
    this.mapEl = this.el.querySelector(".map-el");
    this.hint = this.el.querySelector(".map-hint");

    this.active = false;
    this.w = 1;
    this.h = 1;
    this.dpr = 1;
    this._rectLeft = 0;
    this._rectTop = 0;
    this._rectValid = false;
    this._cursor = "grab";
    this.center = { lon: store.globeFocus.lon, lat: store.globeFocus.lat };
    this.k = 2.6;
    this.anim = null;
    this.drag = null;
    this.hoverId = null;
    this.world = null;
    this.landMerged = null;
    this.borders = null;
    this.graticule = null;
    this._dirty = true;
    this._raf = 0;
    this.pins = [];

    // Cached projected Path2D layers for static camera frames (hover/select/filter changes)
    this._camKey = "";
    this._gratPath2D = null;
    this._landPath2D = null;
    this._bordersPath2D = null;
    this._arcsKey = "";
    this._matchArcsPath2D = null;
    this._dimArcsPath2D = null;
    this._textWidths = new Map();

    this.map = null;
    this.tileLayer = null;
    this._markerEntries = new Map();
    this._lineEntries = new Map();
    this.tileErrors = 0;
    this.lastFocusN = store.globeFocus.n;

    // Warm world geometry during idle time after initial 2D graph startup
    const warm = () => this.loadWorld();
    if (typeof requestIdleCallback === "function") requestIdleCallback(warm, { timeout: 800 });
    else setTimeout(warm, 300);

    this.ro = new ResizeObserver(() => this.resize());
    this.ro.observe(this.el);
    this.bindGlobe();

    store.on((reason) => this.onStore(reason));
  }

  get dirty() {
    return this._dirty;
  }

  set dirty(v) {
    this._dirty = !!v;
    if (v) this.scheduleFrame();
  }

  scheduleFrame() {
    if (!this.active || this.provider !== "globe" || this._raf) return;
    this._raf = requestAnimationFrame((t) => this.loop(t));
  }

  cancelFrame() {
    if (this._raf) {
      cancelAnimationFrame(this._raf);
      this._raf = 0;
    }
  }

  setCursor(c) {
    if (this._cursor !== c) {
      this._cursor = c;
      this.canvas.style.cursor = c;
    }
  }

  async loadWorld() {
    if (this.landMerged) return;
    const data = await ensureWorldData();
    if (!data) return;
    this.world = data.world;
    this.landMerged = data.landMerged;
    this.borders = data.borders;
    this.graticule = data.graticule;
    this._camKey = "";
    this.dirty = true;
  }

  get provider() {
    return store.globeProvider;
  }

  setActive(on) {
    this.active = on;
    this.el.style.display = on ? "" : "none";
    if (!on) {
      this.cancelFrame();
      return;
    }
    this.loadWorld();
    this._arcsKey = "";
    this.resize();
    this.applyProvider();
    this.dirty = true;
  }

  resize() {
    const r = this.el.getBoundingClientRect();
    this._rectLeft = r.left;
    this._rectTop = r.top;
    this._rectValid = true;
    if (r.width < 2 || r.height < 2) return;
    const dpr = window.devicePixelRatio || 1;
    const cw = Math.round(r.width * dpr);
    const ch = Math.round(r.height * dpr);
    const sizeChanged = r.width !== this.w || r.height !== this.h || dpr !== this.dpr;
    this.dpr = dpr;
    this.w = r.width;
    this.h = r.height;
    if (cw !== this.canvas.width || ch !== this.canvas.height) {
      this.canvas.width = cw;
      this.canvas.height = ch;
      this.canvas.style.width = `${r.width}px`;
      this.canvas.style.height = `${r.height}px`;
      this._camKey = "";
    }
    if (sizeChanged) {
      this.dirty = true;
      if (this.active && this.provider !== "globe" && this.map) {
        this.map.invalidateSize({ pan: false });
      }
    }
  }

  // ---- store events -----------------------------------------------------------------------

  onStore(reason) {
    if (!this.active) return;
    if (reason === "anim" || reason === "title" || reason === "zoom") return;
    if (reason === "globe-zoom-in") return this.zoomBy(1);
    if (reason === "globe-zoom-out") return this.zoomBy(-1);
    if (reason === "provider" || reason === "mode") this.applyProvider();
    if (reason === "globe-focus") this.applyFocus();
    if (reason === "view" || reason === "provider" || reason === "mode") this.updateCursor();
    if (this.provider === "globe") this.dirty = true;
    else this.scheduleMapRefresh();
  }

  applyProvider() {
    const isGlobe = this.provider === "globe";
    this.wrap.style.display = isGlobe ? "" : "none";
    this.mapWrap.style.display = isGlobe ? "none" : "";
    this.hint.hidden = true;
    if (!isGlobe) {
      this.cancelFrame();
      this.ensureMap();
      this.setTiles();
      this.map.invalidateSize({ pan: false });
      this.scheduleMapRefresh();
      if (!this._mapPositioned) {
        this._mapPositioned = true;
        this.map.setView([store.globeFocus.lat, store.globeFocus.lon], store.globeFocus.street ? 16 : 5, { animate: false });
      }
    } else {
      this.loadWorld();
      this.resize();
      this.dirty = true;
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
    this.setCursor(placing ? "crosshair" : "grab");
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

  makeProjection(precision = 0.4) {
    const R = (Math.min(this.w, this.h) * 0.5) * 0.92 * this.k;
    return d3
      .geoOrthographic()
      .translate([this.w * 0.5, this.h * 0.5])
      .scale(R)
      .clipAngle(90)
      .rotate([-this.center.lon, -this.center.lat, 0])
      .precision(precision);
  }

  flyGlobe(lat, lon, k = null) {
    const from = { lon: this.center.lon, lat: this.center.lat, k: this.k };
    let dLon = lon - from.lon;
    while (dLon > 180) dLon -= 360;
    while (dLon < -180) dLon += 360;
    this.anim = { from, to: { lon: from.lon + dLon, lat, k: k ?? this.k }, t0: performance.now(), ms: 700 };
    this.scheduleFrame();
  }

  loop(now) {
    this._raf = 0;
    if (!this.active || this.provider !== "globe") return;

    if (this.anim) {
      const a = this.anim;
      const t = clamp((now - a.t0) / a.ms, 0, 1);
      const omt = 1 - t;
      const e = 1 - omt * omt * omt;
      this.center.lon = a.from.lon + (a.to.lon - a.from.lon) * e;
      this.center.lat = a.from.lat + (a.to.lat - a.from.lat) * e;
      const nextK = a.from.k + (a.to.k - a.from.k) * e;
      const kChanged = nextK !== this.k;
      this.k = nextK;
      this._dirty = true;
      if (t >= 1) this.anim = null;
      if (kChanged) store.notify("zoom");
    }

    if (this._dirty) {
      this._dirty = false;
      this.drawGlobe();
    }

    if (this.anim || this._dirty) {
      this.scheduleFrame();
    }
  }

  measureCached(ctx, font, text) {
    const key = `${font}\0${text}`;
    let w = this._textWidths.get(key);
    if (w === undefined) {
      if (this._textWidths.size > 4096) this._textWidths.clear();
      ctx.font = font;
      w = ctx.measureText(text).width;
      this._textWidths.set(key, w);
    }
    return w;
  }

  drawGlobe() {
    const ctx = this.ctx;
    ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    ctx.fillStyle = "#0b0d14";
    ctx.fillRect(0, 0, this.w, this.h);

    const proj = this.makeProjection(0.4);
    const R = proj.scale();
    const cx = this.w * 0.5;
    const cy = this.h * 0.5;

    // atmosphere glow
    const glow = ctx.createRadialGradient(cx, cy, R * 0.96, cx, cy, R * 1.14);
    glow.addColorStop(0, "rgba(64,217,224,0.22)");
    glow.addColorStop(1, "rgba(64,217,224,0)");
    ctx.fillStyle = glow;
    ctx.beginPath();
    ctx.arc(cx, cy, R * 1.14, 0, TAU);
    ctx.fill();

    // ocean (exact orthographic sphere circle)
    const ocean = ctx.createRadialGradient(cx - R * 0.35, cy - R * 0.4, R * 0.1, cx, cy, R);
    ocean.addColorStop(0, "#17324f");
    ocean.addColorStop(1, "#0b1a2e");
    ctx.fillStyle = ocean;
    ctx.beginPath();
    ctx.arc(cx, cy, R, 0, TAU);
    ctx.fill();

    // graticule + land + borders (cached as Path2D when camera is unchanged; single-pass land projection)
    const graticule = this.graticule || (this.graticule = d3.geoGraticule10());
    const camKey = `${this.center.lon.toFixed(5)}|${this.center.lat.toFixed(5)}|${this.k.toFixed(5)}|${this.w}|${this.h}|${this.landMerged ? 1 : 0}`;
    if (typeof Path2D === "function") {
      if (this._camKey !== camKey) {
        this._camKey = camKey;
        const gratP = new Path2D();
        d3.geoPath(proj, gratP)(graticule);
        this._gratPath2D = gratP;

        if (this.landMerged) {
          // Country vertices in 110m Natural Earth are already ~1° apart; precision(0) skips redundant binary subdivision
          proj.precision(0);
          const landP = new Path2D();
          d3.geoPath(proj, landP)(this.landMerged);
          this._landPath2D = landP;

          const bordP = new Path2D();
          d3.geoPath(proj, bordP)(this.borders);
          this._bordersPath2D = bordP;
          proj.precision(0.4);
        } else {
          this._landPath2D = null;
          this._bordersPath2D = null;
        }
      }

      ctx.strokeStyle = "rgba(120,180,220,0.14)";
      ctx.lineWidth = 0.6;
      ctx.stroke(this._gratPath2D);

      if (this._landPath2D) {
        ctx.fillStyle = "#24473a";
        ctx.fill(this._landPath2D);
        ctx.strokeStyle = "rgba(190,230,210,0.52)";
        ctx.lineWidth = 0.65;
        ctx.stroke(this._bordersPath2D);
        ctx.strokeStyle = "rgba(190,230,210,0.5)";
        ctx.lineWidth = 0.8;
        ctx.stroke(this._landPath2D);
      }
    } else {
      const pathGen = d3.geoPath(proj, ctx);
      ctx.beginPath();
      pathGen(graticule);
      ctx.strokeStyle = "rgba(120,180,220,0.14)";
      ctx.lineWidth = 0.6;
      ctx.stroke();
      if (this.landMerged) {
        proj.precision(0);
        ctx.beginPath();
        pathGen(this.landMerged);
        ctx.fillStyle = "#24473a";
        ctx.fill();
        ctx.strokeStyle = "rgba(190,230,210,0.5)";
        ctx.lineWidth = 0.8;
        ctx.stroke();
        ctx.beginPath();
        pathGen(this.borders);
        ctx.strokeStyle = "rgba(190,230,210,0.52)";
        ctx.lineWidth = 0.65;
        ctx.stroke();
        proj.precision(0.4);
      }
    }

    // rim
    ctx.beginPath();
    ctx.arc(cx, cy, R, 0, TAU);
    ctx.strokeStyle = "rgba(160,210,255,0.45)";
    ctx.lineWidth = 1.2;
    ctx.stroke();

    // links (cached Path2D base geodesic arcs + O(degree) focused highlight overlay)
    const resolved = store.resolvedEdges();
    const eCount = resolved.length;
    const focus = store.hoveredId ?? store.selectedId;
    const hasFilter = store.hasActiveFilter;

    if (eCount) {
      const coords = SHARED_ARC.coordinates;
      const isMoving = !!(this.drag?.moved || this.anim);
      const linkPrec = isMoving && eCount > 150 ? 2.0 : 0.4;

      if (typeof Path2D === "function") {
        const arcsKey = `${camKey}|${linkPrec}|${store._dataVersion}|${store.onlyGeotagged ? 1 : 0}|${store.typeFilter || ""}|${store.searchText}`;
        if (this._arcsKey !== arcsKey) {
          this._arcsKey = arcsKey;
          proj.precision(linkPrec);
          const matchP = new Path2D();
          const matchGen = d3.geoPath(proj, matchP);
          let hasMatch = false;
          let dimP = null;
          let dimGen = null;

          for (let i = 0; i < eCount; i++) {
            const r = resolved[i];
            const sn = r.source;
            const tn = r.target;
            const a = store.resolvedLocation(sn);
            const b = store.resolvedLocation(tn);
            coords[0][0] = a.longitude;
            coords[0][1] = a.latitude;
            coords[1][0] = b.longitude;
            coords[1][1] = b.latitude;
            if (!hasFilter || (store.matchesFilter(sn) && store.matchesFilter(tn))) {
              matchGen(SHARED_ARC);
              hasMatch = true;
            } else {
              if (!dimP) {
                dimP = new Path2D();
                dimGen = d3.geoPath(proj, dimP);
              }
              dimGen(SHARED_ARC);
            }
          }
          this._matchArcsPath2D = hasMatch ? matchP : null;
          this._dimArcsPath2D = dimP;
          proj.precision(0.4);
        }

        if (this._dimArcsPath2D) {
          ctx.strokeStyle = "rgba(64,217,224,0.1)";
          ctx.lineWidth = 1.3;
          ctx.stroke(this._dimArcsPath2D);
        }
        if (this._matchArcsPath2D) {
          ctx.strokeStyle = "rgba(64,217,224,0.4)";
          ctx.lineWidth = 1.3;
          ctx.stroke(this._matchArcsPath2D);
        }
        if (focus) {
          const focusEdges = store.connectedEdges(focus);
          if (focusEdges.length) {
            const path = d3.geoPath(proj, ctx);
            ctx.beginPath();
            let drewFocus = false;
            for (let i = 0; i < focusEdges.length; i++) {
              const fe = focusEdges[i];
              const sn = store.node(fe.sourceId);
              const tn = store.node(fe.targetId);
              if (!sn || !tn) continue;
              const a = store.resolvedLocation(sn);
              const b = store.resolvedLocation(tn);
              coords[0][0] = a.longitude;
              coords[0][1] = a.latitude;
              coords[1][0] = b.longitude;
              coords[1][1] = b.latitude;
              path(SHARED_ARC);
              drewFocus = true;
            }
            if (drewFocus) {
              ctx.strokeStyle = "rgba(64,217,224,0.95)";
              ctx.lineWidth = 2.2;
              ctx.stroke();
            }
          }
        }
      } else {
        proj.precision(linkPrec);
        const path = d3.geoPath(proj, ctx);
        ctx.beginPath();
        for (let i = 0; i < eCount; i++) {
          const r = resolved[i];
          const a = store.resolvedLocation(r.source);
          const b = store.resolvedLocation(r.target);
          coords[0][0] = a.longitude;
          coords[0][1] = a.latitude;
          coords[1][0] = b.longitude;
          coords[1][1] = b.latitude;
          path(SHARED_ARC);
        }
        ctx.strokeStyle = "rgba(64,217,224,0.4)";
        ctx.lineWidth = 1.3;
        ctx.stroke();
        proj.precision(0.4);
      }
    }

    // pins (single pass without array sort, fast spherical dot-product horizon cull)
    const nodes = store.graph.nodes;
    const nCount = nodes.length;
    this.pins.length = 0;
    const cLon = this.center.lon;
    const cLatRad = this.center.lat * RAD;
    const sinLat0 = Math.sin(cLatRad);
    const cosLat0 = Math.cos(cLatRad);
    const labelAll = nCount <= 14 || this.k > 1.8;
    const selId = store.selectedId;
    let selNode = null;

    for (let i = 0; i < nCount; i++) {
      const n = nodes[i];
      if (n.id === selId) {
        selNode = n;
        continue;
      }
      this.drawPin(ctx, proj, n, cLon, sinLat0, cosLat0, labelAll, false);
    }
    if (selNode) {
      this.drawPin(ctx, proj, selNode, cLon, sinLat0, cosLat0, labelAll, true);
    }

    this._proj = proj;
  }

  drawPin(ctx, proj, n, cLon, sinLat0, cosLat0, labelAll, sel) {
    const loc = store.resolvedLocation(n);
    const latRad = loc.latitude * RAD;
    const cosDist = sinLat0 * Math.sin(latRad) + cosLat0 * Math.cos(latRad) * Math.cos((loc.longitude - cLon) * RAD);
    if (cosDist < SIN_HORIZON_CLIP) return;

    const pt = proj([loc.longitude, loc.latitude]);
    if (!pt) return;
    const px = pt[0];
    const py = pt[1];
    const info = typeInfo(n.type);
    const hov = n.id === this.hoverId;
    const dimmed = !store.matchesFilter(n);
    const r = sel ? 8.5 : hov ? 8 : 6.5;
    this.pins.push({ id: n.id, x: px, y: py, r: r + 4 });

    ctx.save();
    if (dimmed) ctx.globalAlpha = 0.24;
    if (sel) {
      ctx.shadowColor = hexA(info.color, 0.9);
      ctx.shadowBlur = 14;
    }
    ctx.beginPath();
    ctx.arc(px, py, r, 0, TAU);
    ctx.fillStyle = loc.isExact ? info.color : hexA(info.color, 0.35);
    ctx.fill();
    if (sel) ctx.shadowBlur = 0;
    ctx.lineWidth = sel ? 2.4 : 1.6;
    ctx.strokeStyle = sel ? "#fff" : "rgba(255,255,255,0.85)";
    if (!loc.isExact) ctx.setLineDash([2.5, 2.5]);
    ctx.beginPath();
    ctx.arc(px, py, r, 0, TAU);
    ctx.stroke();
    if (!loc.isExact) ctx.setLineDash([]);

    if (labelAll || sel || hov || n.type === "Base Target") {
      const text = n.label.length > 32 ? `${n.label.slice(0, 31)}…` : n.label;
      const font = `${sel ? 600 : 500} 11px "Segoe UI", system-ui, sans-serif`;
      const tw = this.measureCached(ctx, font, text);
      ctx.fillStyle = sel || hov ? "rgba(0,0,0,0.82)" : "rgba(0,0,0,0.55)";
      const bx = px - tw * 0.5 - 5;
      const by = py - r - 21;
      ctx.beginPath();
      ctx.roundRect(bx, by, tw + 10, 17, 5);
      ctx.fill();
      ctx.font = font;
      ctx.fillStyle = "#fff";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(text, px, by + 9);
    }
    ctx.restore();
  }

  bindGlobe() {
    const c = this.canvas;
    window.addEventListener(
      "scroll",
      () => {
        this._rectValid = false;
      },
      { passive: true },
    );
    c.addEventListener("pointerdown", (e) => {
      if (e.button === 2) return;
      this.refreshRect();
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
        this.setCursor(store.placingLocation ? "crosshair" : hit ? "pointer" : "grab");
        return;
      }
      const d = this.drag;
      const dx0 = p.x - d.start.x;
      const dy0 = p.y - d.start.y;
      if (!d.moved && dx0 * dx0 + dy0 * dy0 < 16) return;
      d.moved = true;
      const sens = 0.28 / this.k;
      this.center.lon -= (p.x - d.last.x) * sens;
      this.center.lat = clamp(this.center.lat + (p.y - d.last.y) * sens, -85, 85);
      d.last = p;
      this.setCursor("grabbing");
      this.dirty = true;
    });
    c.addEventListener("pointerleave", () => {
      if (!this.drag && this.hoverId) {
        this.hoverId = null;
        store.hoveredId = null;
        this.dirty = true;
      }
    });
    c.addEventListener("pointerup", (e) => {
      const d = this.drag;
      this.drag = null;
      try {
        c.releasePointerCapture(e.pointerId);
      } catch {
        /* released */
      }
      this.setCursor(store.placingLocation ? "crosshair" : "grab");
      if (!d) return;
      if (d.moved) {
        this.dirty = true;
        return;
      }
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
        const nextK = clamp(this.k * Math.exp(-e.deltaY * 0.0015), 0.55, 14);
        if (nextK === this.k) return;
        this.k = nextK;
        this.dirty = true;
        store.notify("zoom");
      },
      { passive: false },
    );
    c.addEventListener("contextmenu", (e) => {
      e.preventDefault();
      this.refreshRect();
      const hit = this.pinAt(this.pos(e));
      if (!hit) return;
      store.select(hit.id);
      showMenu(e.clientX, e.clientY, nodeMenu(store.node(hit.id)));
    });
  }

  refreshRect() {
    const r = this.canvas.getBoundingClientRect();
    this._rectLeft = r.left;
    this._rectTop = r.top;
    this._rectValid = true;
  }

  pos(e) {
    if (!this._rectValid) this.refreshRect();
    return { x: e.clientX - this._rectLeft, y: e.clientY - this._rectTop };
  }

  pinAt(p) {
    for (let i = this.pins.length - 1; i >= 0; i--) {
      const pin = this.pins[i];
      const dx = p.x - pin.x;
      const dy = p.y - pin.y;
      if (dx * dx + dy * dy <= pin.r * pin.r) return pin;
    }
    return null;
  }

  placeAt(p) {
    const proj = this._proj;
    if (!proj?.invert) return;
    const ll = proj.invert([p.x, p.y]);
    if (!ll || Number.isNaN(ll[0]) || Number.isNaN(ll[1])) return;
    // reject clicks outside the sphere
    const dist = Math.hypot(p.x - this.w * 0.5, p.y - this.h * 0.5);
    if (dist > proj.scale()) return;
    this.commitPlacement(ll[1], ll[0]);
  }

  commitPlacement(lat, lon) {
    if (!store.selectedId) return;
    store.setNodeLocation(store.selectedId, lat, lon);
    store.placingLocation = false;
    store.notify("view");
  }

  // ---- Leaflet maps (in-place layer diffing) ----------------------------------------------------

  ensureMap() {
    if (this.map) return;
    this.map = L.map(this.mapEl, {
      zoomControl: false,
      worldCopyJump: true,
      minZoom: 2,
      maxZoom: 19,
      zoomSnap: 1,
      preferCanvas: true,
    });
    this.map.on("click", (e) => {
      if (store.placingLocation) {
        this.commitPlacement(e.latlng.lat, ((e.latlng.lng + 540) % 360) - 180);
      } else {
        store.select(null);
      }
    });
    this.map.on("zoomend", () => store.notify("zoom"));
    this.map.attributionControl.setPrefix('<a href="https://leafletjs.com" target="_blank" rel="noopener">Leaflet</a>');
    this.lineLayer = L.layerGroup().addTo(this.map);
    this.markerLayer = L.layerGroup().addTo(this.map);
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

    const nodes = store.graph.nodes;
    const resolved = store.resolvedEdges();
    const focus = store.selectedId;

    // 1. Diff & update polylines in place
    const liveEdges = new Set();
    for (let i = 0; i < resolved.length; i++) {
      const r = resolved[i];
      const eid = r.edge.id;
      liveEdges.add(eid);
      const a = store.resolvedLocation(r.source);
      const b = store.resolvedLocation(r.target);
      const arcKey = `${a.latitude},${a.longitude},${b.latitude},${b.longitude}`;
      const focused = focus === r.source.id || focus === r.target.id;
      const bothMatch = store.matchesFilter(r.source) && store.matchesFilter(r.target);
      const weight = focused ? 3 : 1.8;
      const opacity = focused ? 0.95 : bothMatch ? 0.5 : 0.14;

      const existing = this._lineEntries.get(eid);
      if (existing) {
        if (existing.arcKey !== arcKey) {
          existing.line.setLatLngs(greatCircle(a.latitude, a.longitude, b.latitude, b.longitude));
          existing.arcKey = arcKey;
        }
        if (existing.weight !== weight || existing.opacity !== opacity) {
          existing.line.setStyle({ weight, opacity });
          existing.weight = weight;
          existing.opacity = opacity;
        }
      } else {
        const line = L.polyline(greatCircle(a.latitude, a.longitude, b.latitude, b.longitude), {
          color: "#40d9e0",
          weight,
          opacity,
          interactive: false,
        }).addTo(this.lineLayer);
        this._lineEntries.set(eid, { line, arcKey, weight, opacity });
      }
    }
    for (const [eid, entry] of this._lineEntries) {
      if (!liveEdges.has(eid)) {
        this.lineLayer.removeLayer(entry.line);
        this._lineEntries.delete(eid);
      }
    }

    // 2. Diff & update DOM markers in place
    const liveNodes = new Set();
    for (let i = 0; i < nodes.length; i++) {
      const n = nodes[i];
      const nid = n.id;
      liveNodes.add(nid);
      const loc = store.resolvedLocation(n);
      const info = typeInfo(n.type);
      const sel = nid === focus;
      const dim = !store.matchesFilter(n);
      const pinClass = `map-pin${sel ? " sel" : ""}${loc.isExact ? "" : " est"}${dim ? " dim" : ""}`;
      const iconKey = `${info.icon}|${info.color}`;
      const tipHtml = esc(`${n.label}${loc.locationLabel ? ` — ${loc.locationLabel}` : ""}`);

      const existing = this._markerEntries.get(nid);
      if (existing) {
        if (existing.lat !== loc.latitude || existing.lon !== loc.longitude) {
          existing.marker.setLatLng([loc.latitude, loc.longitude]);
          existing.lat = loc.latitude;
          existing.lon = loc.longitude;
        }
        if (existing.iconKey !== iconKey) {
          existing.marker.setIcon(makePinIcon(pinClass, info));
          existing.iconKey = iconKey;
          existing.pinClass = pinClass;
        } else if (existing.pinClass !== pinClass) {
          const pinEl = existing.marker.getElement()?.firstElementChild;
          if (pinEl) pinEl.className = pinClass;
          else existing.marker.setIcon(makePinIcon(pinClass, info));
          existing.pinClass = pinClass;
        }
        if (existing.sel !== sel) {
          existing.marker.setZIndexOffset(sel ? 1000 : 0);
          existing.marker.unbindTooltip();
          existing.marker.bindTooltip(tipHtml, {
            direction: "top",
            offset: [0, -14],
            permanent: sel,
            className: "map-tip",
          });
          existing.sel = sel;
          existing.tipHtml = tipHtml;
        } else if (existing.tipHtml !== tipHtml) {
          existing.marker.setTooltipContent(tipHtml);
          existing.tipHtml = tipHtml;
        }
      } else {
        const m = L.marker([loc.latitude, loc.longitude], {
          icon: makePinIcon(pinClass, info),
          zIndexOffset: sel ? 1000 : 0,
          keyboard: false,
        });
        // Leaflet renders tooltip strings as HTML.
        m.bindTooltip(tipHtml, {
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
            if (store.connectingFromId !== nid) store.toggleConnection(store.connectingFromId, nid, "linked");
            store.connectingFromId = null;
          }
          store.select(nid);
        });
        m.on("contextmenu", (ev) => {
          L.DomEvent.preventDefault(ev);
          store.select(nid);
          const cur = store.node(nid);
          if (cur) showMenu(ev.originalEvent.clientX, ev.originalEvent.clientY, nodeMenu(cur));
        });
        m.addTo(this.markerLayer);
        this._markerEntries.set(nid, {
          marker: m,
          lat: loc.latitude,
          lon: loc.longitude,
          iconKey,
          pinClass,
          tipHtml,
          sel,
        });
      }
    }
    for (const [nid, entry] of this._markerEntries) {
      if (!liveNodes.has(nid)) {
        this.markerLayer.removeLayer(entry.marker);
        this._markerEntries.delete(nid);
      }
    }
  }
}
