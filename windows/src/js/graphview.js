// 2D force-directed canvas: rendering, hit-testing, pan/zoom/drag, hover highlight, context menu.

import { store, ZOOM_MIN, ZOOM_MAX } from "./store.js";
import { T, POINT_TYPES, typeInfo, isGroupContainer } from "./model.js";
import { drawIcon } from "./icons.js";
import { clamp, hexA } from "./util.js";
import { showMenu } from "./ui.js";
import { pickAndAddPictures } from "./io.js";

const BG = "#121420";
const TAU = Math.PI * 2;

function sniffMime(b64) {
  if (b64.startsWith("iVBOR")) return "image/png";
  if (b64.startsWith("R0lG")) return "image/gif";
  if (b64.startsWith("UklG")) return "image/webp";
  if (b64.startsWith("Qk")) return "image/bmp";
  return "image/jpeg";
}

function base64ToBytes(b64) {
  const bin = atob(b64);
  const len = bin.length;
  const bytes = new Uint8Array(len);
  for (let i = 0; i < len; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

const picUrlCache = new Map(); // pic.id -> { dataRef, len, url, isBlob }
const imageCache = new Map(); // pic.id -> { img, circle, ready, len, dataRef }

/** Returns a short cached blob: URL (falling back to data: URL in headless environments). */
export function pictureSrc(pic) {
  if (!pic || !pic.imageData) return "";
  let entry = picUrlCache.get(pic.id);
  if (entry && entry.len === pic.imageData.length && entry.dataRef === pic.imageData) {
    return entry.url;
  }
  if (entry?.isBlob) {
    try {
      URL.revokeObjectURL(entry.url);
    } catch {
      /* ignore */
    }
  }
  const mime = sniffMime(pic.imageData);
  let url;
  let isBlob = false;
  if (
    typeof URL !== "undefined" &&
    typeof URL.createObjectURL === "function" &&
    typeof Blob !== "undefined" &&
    typeof atob === "function"
  ) {
    try {
      const blob = new Blob([base64ToBytes(pic.imageData)], { type: mime });
      url = URL.createObjectURL(blob);
      isBlob = true;
    } catch {
      url = `data:${mime};base64,${pic.imageData}`;
    }
  } else {
    url = `data:${mime};base64,${pic.imageData}`;
  }
  picUrlCache.set(pic.id, { dataRef: pic.imageData, len: pic.imageData.length, url, isBlob });
  return url;
}

function collectLivePicIds(nodes, out) {
  for (let i = 0; i < nodes.length; i++) {
    const n = nodes[i];
    const pics = n.pictures;
    for (let j = 0; j < pics.length; j++) out.add(pics[j].id);
    if (n.groupedNodes?.length) collectLivePicIds(n.groupedNodes, out);
  }
}

function prunePictureCaches(graph) {
  if (!picUrlCache.size && !imageCache.size) return;
  const live = new Set();
  collectLivePicIds(graph.nodes, live);
  for (const [id, entry] of picUrlCache) {
    if (!live.has(id)) {
      if (entry.isBlob) {
        try {
          URL.revokeObjectURL(entry.url);
        } catch {
          /* ignore */
        }
      }
      picUrlCache.delete(id);
    }
  }
  for (const id of imageCache.keys()) {
    if (!live.has(id)) imageCache.delete(id);
  }
}

function buildCircularThumb(img) {
  const iw = img.naturalWidth || img.width;
  const ih = img.naturalHeight || img.height;
  const side = Math.min(iw, ih);
  if (!side || typeof document === "undefined") return null;
  const ts = Math.min(384, side);
  const tc = document.createElement("canvas");
  tc.width = ts;
  tc.height = ts;
  const tctx = tc.getContext("2d");
  if (!tctx) return null;
  tctx.beginPath();
  tctx.arc(ts / 2, ts / 2, ts / 2, 0, TAU);
  tctx.closePath();
  tctx.clip();
  tctx.drawImage(img, (iw - side) / 2, (ih - side) / 2, side, side, 0, 0, ts, ts);
  return tc;
}

function cachedImage(pic, onLoad) {
  let entry = imageCache.get(pic.id);
  if (!entry || entry.len !== pic.imageData.length || entry.dataRef !== pic.imageData) {
    const img = new Image();
    entry = { img, circle: null, ready: false, len: pic.imageData.length, dataRef: pic.imageData };
    img.onload = () => {
      entry.circle = buildCircularThumb(img);
      entry.ready = true;
      onLoad();
    };
    img.src = pictureSrc(pic);
    imageCache.set(pic.id, entry);
  }
  return entry.ready ? entry : null;
}

export class GraphView {
  constructor(container) {
    this.el = container;
    this.canvas = document.createElement("canvas");
    this.canvas.className = "graph-canvas";
    this.el.appendChild(this.canvas);
    this.ctx = this.canvas.getContext("2d", { alpha: false });
    this.w = 1;
    this.h = 1;
    this.dpr = 1;
    this._rectLeft = 0;
    this._rectTop = 0;
    this._rectValid = false;
    this._cursor = "grab";
    this._dirty = true;
    this._raf = 0;
    this.active = true;
    this.drag = null;

    // Reusable screen-coordinate buffers
    this._coordCap = 64;
    this._sx = new Float64Array(64);
    this._sy = new Float64Array(64);

    // Offscreen node sprite cache (invalidated when zoom or dpr changes)
    this._spriteZoom = -1;
    this._spriteDpr = -1;
    this._sprites = new Map();

    // Text-width measurement cache
    this._textWidths = new Map();

    this.ro = new ResizeObserver(() => this.resize());
    this.ro.observe(this.el);
    this.resize();

    this.bind();
    store.on((reason) => {
      if (reason === "structure") prunePictureCaches(store.graph);
      if (reason === "globe-focus" || reason === "globe-zoom-in" || reason === "globe-zoom-out" || reason === "title") {
        return;
      }
      if (reason === "anim") {
        this.scheduleFrame();
        return;
      }
      this.dirty = true;
    });
    this.scheduleFrame();
  }

  get dirty() {
    return this._dirty;
  }

  set dirty(v) {
    this._dirty = !!v;
    if (v) this.scheduleFrame();
  }

  scheduleFrame() {
    if (!this.active || this._raf) return;
    this._raf = requestAnimationFrame((t) => this.loop(t));
  }

  setCursor(c) {
    if (this._cursor !== c) {
      this._cursor = c;
      this.canvas.style.cursor = c;
    }
  }

  setActive(on) {
    this.active = on;
    if (!on) {
      if (this._raf) {
        cancelAnimationFrame(this._raf);
        this._raf = 0;
      }
      return;
    }
    this.resize();
    this.dirty = true;
  }

  resize() {
    const rect = this.el.getBoundingClientRect();
    this._rectLeft = rect.left;
    this._rectTop = rect.top;
    this._rectValid = true;
    if (rect.width < 2 || rect.height < 2) return;
    const dpr = window.devicePixelRatio || 1;
    const cw = Math.round(rect.width * dpr);
    const ch = Math.round(rect.height * dpr);
    if (cw === this.canvas.width && ch === this.canvas.height && this.dpr === dpr) {
      this.w = rect.width;
      this.h = rect.height;
      return;
    }
    this.dpr = dpr;
    this.w = rect.width;
    this.h = rect.height;
    this.canvas.width = cw;
    this.canvas.height = ch;
    this.canvas.style.width = `${rect.width}px`;
    this.canvas.style.height = `${rect.height}px`;
    this.dirty = true;
  }

  /** The inspector can dock over the right side; keep the logical centre of the visible area. */
  get cx() {
    return this.w * 0.5;
  }
  get cy() {
    return this.h * 0.5;
  }

  toScreen(x, y) {
    return { x: this.cx + store.pan.x + x * store.zoom, y: this.cy + store.pan.y + y * store.zoom };
  }

  toWorld(sx, sy) {
    return { x: (sx - this.cx - store.pan.x) / store.zoom, y: (sy - this.cy - store.pan.y) / store.zoom };
  }

  // ---- demand-driven frame loop (0% CPU when settled & idle) ----------------------------

  loop(now) {
    this._raf = 0;
    if (!this.active) return;

    const animating = store.tickAnim(now);
    if (animating) this._dirty = true;

    let physicsMoved = false;
    if (store.physics && !store.physicsSettled) {
      physicsMoved = store.stepPhysics();
      if (physicsMoved) this._dirty = true;
    }

    if (this._dirty) {
      this._dirty = false;
      this.draw();
    }

    if (animating || physicsMoved || (store.physics && (!store.physicsSettled || store.draggedId)) || this._dirty) {
      this.scheduleFrame();
    }
  }

  // ---- interaction ----------------------------------------------------------------------

  bind() {
    const c = this.canvas;
    window.addEventListener(
      "scroll",
      () => {
        this._rectValid = false;
      },
      { passive: true },
    );
    c.addEventListener("pointerdown", (e) => this.onDown(e));
    c.addEventListener("pointermove", (e) => this.onMove(e));
    c.addEventListener("pointerup", (e) => this.onUp(e));
    c.addEventListener("pointercancel", (e) => this.onUp(e, true));
    c.addEventListener("pointerleave", () => {
      if (!this.drag && store.hoveredId) {
        store.hoveredId = null;
        this.dirty = true;
      }
    });
    c.addEventListener("wheel", (e) => this.onWheel(e), { passive: false });
    c.addEventListener("contextmenu", (e) => this.onContext(e));
    c.addEventListener("dblclick", (e) => {
      const p = this.pos(e);
      if (this.hitTest(p.x, p.y)) window.dispatchEvent(new CustomEvent("retehic:open-inspector"));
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

  /** Fast world-space hit-test (1 transform + zero per-node object allocations). */
  hitTest(sx, sy) {
    const z = store.zoom;
    const wx = (sx - this.cx - store.pan.x) / z;
    const wy = (sy - this.cy - store.pan.y) / z;
    const nodes = store.graph.nodes;
    for (let i = nodes.length - 1; i >= 0; i--) {
      const n = nodes[i];
      const rWorld = typeInfo(n.type).radius * 1.15;
      const dx = wx - n.x;
      if (dx > rWorld || dx < -rWorld) continue;
      const dy = wy - n.y;
      if (dy > rWorld || dy < -rWorld) continue;
      if (dx * dx + dy * dy <= rWorld * rWorld) return n;
    }
    return null;
  }

  onDown(e) {
    if (e.button === 2) return;
    this.refreshRect();
    this.canvas.setPointerCapture(e.pointerId);
    const p = this.pos(e);
    const hit = this.hitTest(p.x, p.y);
    store.anim = null;
    if (hit) {
      this.drag = { kind: "node", id: hit.id, start: p, origin: { x: hit.x, y: hit.y }, moved: false };
    } else {
      this.drag = { kind: "pan", start: p, origin: { x: store.pan.x, y: store.pan.y }, moved: false };
    }
  }

  onMove(e) {
    const p = this.pos(e);
    if (!this.drag) {
      const hit = this.hitTest(p.x, p.y);
      const id = hit ? hit.id : null;
      if (id !== store.hoveredId) {
        store.hoveredId = id;
        this.dirty = true;
      }
      this.setCursor(hit ? "pointer" : store.connectingFromId ? "crosshair" : "grab");
      return;
    }
    const d = this.drag;
    const dx = p.x - d.start.x;
    const dy = p.y - d.start.y;
    const threshSq = d.kind === "node" ? 4 : 16;
    if (!d.moved && dx * dx + dy * dy < threshSq) return;
    d.moved = true;
    if (d.kind === "node") {
      if (store.selectedId !== d.id) store.select(d.id);
      store.dragNode(d.id, d.origin.x + dx / store.zoom, d.origin.y + dy / store.zoom);
    } else {
      store.pan.x = d.origin.x + dx;
      store.pan.y = d.origin.y + dy;
      this.setCursor("grabbing");
    }
    this.dirty = true;
  }

  onUp(e, cancelled = false) {
    const d = this.drag;
    this.drag = null;
    if (!d) return;
    try {
      this.canvas.releasePointerCapture(e.pointerId);
    } catch {
      /* already released */
    }
    if (d.kind === "node") {
      store.endDrag(d.id);
      if (!d.moved && !cancelled) this.tapNode(d.id);
    } else if (!d.moved && !cancelled) {
      if (store.connectingFromId) {
        store.connectingFromId = null;
        store.notify("view");
      } else if (store.selectedId) {
        store.select(null);
      }
    }
    this.setCursor(store.connectingFromId ? "crosshair" : "grab");
    this.dirty = true;
  }

  tapNode(id) {
    if (store.connectingFromId) {
      const src = store.connectingFromId;
      if (src !== id) store.toggleConnection(src, id, "linked");
      store.connectingFromId = null;
      store.select(id);
      store.notify("view");
    } else {
      store.select(id);
    }
  }

  onWheel(e) {
    e.preventDefault();
    this.refreshRect();
    const p = this.pos(e);
    const factor = Math.exp(-e.deltaY * (e.ctrlKey ? 0.01 : 0.0015));
    const next = clamp(store.zoom * factor, ZOOM_MIN, ZOOM_MAX);
    if (next === store.zoom) return;
    const wx = (p.x - this.cx - store.pan.x) / store.zoom;
    const wy = (p.y - this.cy - store.pan.y) / store.zoom;
    store.anim = null;
    store.zoom = next;
    store.pan.x = p.x - this.cx - wx * next;
    store.pan.y = p.y - this.cy - wy * next;
    this.dirty = true;
    store.notify("zoom");
  }

  onContext(e) {
    e.preventDefault();
    this.refreshRect();
    const p = this.pos(e);
    const hit = this.hitTest(p.x, p.y);
    if (!hit) return;
    store.select(hit.id);
    showMenu(e.clientX, e.clientY, nodeMenu(hit));
  }

  // ---- drawing --------------------------------------------------------------------------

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

  getSprite(type, isNeighbor, z) {
    if (this._spriteZoom !== z || this._spriteDpr !== this.dpr) {
      this._spriteZoom = z;
      this._spriteDpr = this.dpr;
      this._sprites.clear();
    }
    const key = type === T.folder ? T.folder : `${type}|${isNeighbor ? 1 : 0}`;
    let sp = this._sprites.get(key);
    if (sp) return sp;

    const info = typeInfo(type);
    const color = info.color;
    const r = info.radius * z;
    const dpr = this.dpr;

    let half;
    if (type === T.folder) {
      half = Math.ceil(r * 1.15 + 4 * z + 4);
    } else if (type === T.base) {
      half = Math.ceil(r * 1.32 + 2 * z + 18);
    } else if (type === T.group) {
      half = Math.ceil(r * 1.25 + 2 * z + 12);
    } else {
      half = Math.ceil(r + 2 * z + 12);
    }
    const cssSize = half * 2;
    const c = document.createElement("canvas");
    c.width = Math.max(2, Math.ceil(cssSize * dpr));
    c.height = Math.max(2, Math.ceil(cssSize * dpr));
    const sctx = c.getContext("2d");
    sctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    sctx.translate(half, half);

    if (type === T.base) {
      sctx.setLineDash([5 * z, 3 * z]);
      sctx.lineWidth = 2 * z;
      sctx.strokeStyle = hexA(color, 0.45);
      sctx.beginPath();
      sctx.arc(0, 0, r * 1.275, 0, TAU);
      sctx.stroke();
      sctx.setLineDash([]);
    } else if (type === T.group) {
      sctx.setLineDash([3 * z, 2 * z]);
      sctx.lineWidth = 1.6 * z;
      sctx.strokeStyle = hexA(color, 0.4);
      sctx.beginPath();
      sctx.arc(0, 0, r * 1.2, 0, TAU);
      sctx.stroke();
      sctx.setLineDash([]);
    }

    if (type === T.folder) {
      const w = r * 2.15;
      const h = r * 1.9;
      const g = sctx.createRadialGradient(0, 0, 2, 0, 0, r * 1.5);
      g.addColorStop(0, hexA(color, 0.32));
      g.addColorStop(1, hexA(color, 0.14));
      sctx.fillStyle = g;
      sctx.strokeStyle = hexA(color, 0.55);
      sctx.lineWidth = 1.6 * z;
      roundRect(sctx, -w * 0.5, -h * 0.5, w, h, r * 0.45);
      sctx.fill();
      sctx.stroke();
      drawIcon(sctx, "folder", 0, 0, r * 1.25, color, 1.9);
    } else {
      sctx.save();
      sctx.shadowColor = hexA(color, type === T.base ? 0.55 : 0.3);
      sctx.shadowBlur = type === T.base ? 12 : 6;
      const g = sctx.createRadialGradient(-r * 0.5, -r * 0.5, 2, 0, 0, r * 1.6);
      g.addColorStop(0, hexA(color, 0.95));
      g.addColorStop(1, hexA(color, 0.65));
      sctx.fillStyle = g;
      sctx.beginPath();
      sctx.arc(0, 0, r, 0, TAU);
      sctx.fill();
      sctx.restore();

      sctx.lineWidth = (type === T.base ? 2.2 : 1.2) * z;
      sctx.strokeStyle = isNeighbor ? "rgba(255,255,255,0.92)" : "rgba(255,255,255,0.35)";
      sctx.beginPath();
      sctx.arc(0, 0, r, 0, TAU);
      sctx.stroke();
      drawIcon(sctx, info.icon, 0, 0, r * 1.1, "#fff", 2);
    }

    sp = { canvas: c, half, cssSize };
    this._sprites.set(key, sp);
    return sp;
  }

  draw() {
    const ctx = this.ctx;
    const z = store.zoom;
    const w = this.w;
    const h = this.h;
    ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    ctx.fillStyle = BG;
    ctx.fillRect(0, 0, w, h);

    this.drawGrid(ctx);

    const nodes = store.graph.nodes;
    const count = nodes.length;
    if (count > this._coordCap) {
      let cap = this._coordCap;
      while (cap < count) cap <<= 1;
      this._coordCap = cap;
      this._sx = new Float64Array(cap);
      this._sy = new Float64Array(cap);
    }
    const sxArr = this._sx;
    const syArr = this._sy;
    const tx = this.cx + store.pan.x;
    const ty = this.cy + store.pan.y;
    for (let i = 0; i < count; i++) {
      const n = nodes[i];
      sxArr[i] = tx + n.x * z;
      syArr[i] = ty + n.y * z;
    }

    this.drawEdges(ctx, sxArr, syArr);

    const selId = store.selectedId;
    const hovId = store.hoveredId;
    const activeId = hovId ?? selId;
    const activeNeighbors = activeId ? store.neighborSet(activeId) : null;
    const pad = 140 * z;

    let selIdx = -1;
    let hovIdx = -1;

    // Draw non-hovered / non-selected nodes in stable array order, then hovered, then selected on top
    for (let i = 0; i < count; i++) {
      const n = nodes[i];
      if (n.id === selId) {
        selIdx = i;
        continue;
      }
      if (n.id === hovId) {
        hovIdx = i;
        continue;
      }
      const px = sxArr[i];
      const py = syArr[i];
      if (px < -pad || py < -pad || px > w + pad || py > h + pad) continue;
      this.drawNode(ctx, n, px, py, z, activeId, activeNeighbors);
    }
    if (hovIdx >= 0) {
      const px = sxArr[hovIdx];
      const py = syArr[hovIdx];
      if (px >= -pad && py >= -pad && px <= w + pad && py <= h + pad) {
        this.drawNode(ctx, nodes[hovIdx], px, py, z, activeId, activeNeighbors);
      }
    }
    if (selIdx >= 0) {
      const px = sxArr[selIdx];
      const py = syArr[selIdx];
      if (px >= -pad && py >= -pad && px <= w + pad && py <= h + pad) {
        this.drawNode(ctx, nodes[selIdx], px, py, z, activeId, activeNeighbors);
      }
    }
  }

  drawGrid(ctx) {
    const step = 44 * store.zoom;
    if (step <= 12) return;
    let ox = (this.cx + store.pan.x) % step;
    let oy = (this.cy + store.pan.y) % step;
    if (ox < -1) ox += step;
    if (oy < -1) oy += step;
    const w = this.w;
    const h = this.h;
    ctx.fillStyle = "rgba(255,255,255,0.08)";
    ctx.beginPath();
    for (let x = ox; x < w; x += step) {
      for (let y = oy; y < h; y += step) {
        ctx.rect(x - 1, y - 1, 2, 2);
      }
    }
    ctx.fill();
  }

  drawEdges(ctx, sxArr, syArr) {
    const resolved = store.resolvedEdges();
    const eCount = resolved.length;
    if (!eCount) return;

    const z = store.zoom;
    const w = this.w;
    const h = this.h;
    const focusId = store.hoveredId ?? store.selectedId;
    const showLabels = store.edgeLabels && z > 0.65;
    const cullPad = showLabels ? 70 : 8;
    const hasFilter = store.hasActiveFilter;

    // Batch unfocused dimmed and unfocused matching edges into single compound paths
    let hasDimPath = false;
    if (hasFilter) {
      ctx.beginPath();
      for (let i = 0; i < eCount; i++) {
        const r = resolved[i];
        const s = r.source;
        const t = r.target;
        if (focusId === s.id || focusId === t.id) continue;
        if (store.matchesFilter(s) && store.matchesFilter(t)) continue;
        const x1 = sxArr[r.srcIdx];
        const y1 = syArr[r.srcIdx];
        const x2 = sxArr[r.tgtIdx];
        const y2 = syArr[r.tgtIdx];
        if (
          (x1 < -cullPad && x2 < -cullPad) ||
          (x1 > w + cullPad && x2 > w + cullPad) ||
          (y1 < -cullPad && y2 < -cullPad) ||
          (y1 > h + cullPad && y2 > h + cullPad)
        ) {
          continue;
        }
        ctx.moveTo(x1, y1);
        ctx.lineTo(x2, y2);
        hasDimPath = true;
      }
      if (hasDimPath) {
        ctx.strokeStyle = "rgba(255,255,255,0.06)";
        ctx.lineWidth = Math.max(1.0 * z, 0.8);
        ctx.stroke();
      }
    }

    let hasMatchPath = false;
    const focusedList = focusId ? [] : null;
    const labelList = showLabels ? [] : null;

    ctx.beginPath();
    for (let i = 0; i < eCount; i++) {
      const r = resolved[i];
      const s = r.source;
      const t = r.target;
      const x1 = sxArr[r.srcIdx];
      const y1 = syArr[r.srcIdx];
      const x2 = sxArr[r.tgtIdx];
      const y2 = syArr[r.tgtIdx];
      if (
        (x1 < -cullPad && x2 < -cullPad) ||
        (x1 > w + cullPad && x2 > w + cullPad) ||
        (y1 < -cullPad && y2 < -cullPad) ||
        (y1 > h + cullPad && y2 > h + cullPad)
      ) {
        continue;
      }
      const focused = focusId === s.id || focusId === t.id;
      const bothMatch = !hasFilter || (store.matchesFilter(s) && store.matchesFilter(t));

      if (focused) {
        focusedList.push(r);
      } else if (bothMatch) {
        ctx.moveTo(x1, y1);
        ctx.lineTo(x2, y2);
        hasMatchPath = true;
      }

      if (showLabels && bothMatch && r.edge.label) {
        const mx = (x1 + x2) * 0.5;
        const my = (y1 + y2) * 0.5;
        if (mx >= -90 && mx <= w + 90 && my >= -24 && my <= h + 24) {
          labelList.push({ label: r.edge.label, mx, my, focused });
        }
      }
    }
    if (hasMatchPath) {
      ctx.strokeStyle = "rgba(255,255,255,0.24)";
      ctx.lineWidth = Math.max(1.4 * z, 0.8);
      ctx.stroke();
    }

    if (focusedList && focusedList.length) {
      ctx.lineWidth = Math.max(2.5 * z, 0.8);
      for (let i = 0; i < focusedList.length; i++) {
        const r = focusedList[i];
        ctx.strokeStyle = hexA(typeInfo(r.source.type).color, 0.9);
        ctx.beginPath();
        ctx.moveTo(sxArr[r.srcIdx], syArr[r.srcIdx]);
        ctx.lineTo(sxArr[r.tgtIdx], syArr[r.tgtIdx]);
        ctx.stroke();
      }
    }

    if (labelList && labelList.length) {
      ctx.font = `500 ${Math.max(9, 10 * z)}px "Segoe UI", system-ui, sans-serif`;
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.lineWidth = 3;
      ctx.strokeStyle = "rgba(18,20,32,0.9)";
      for (let i = 0; i < labelList.length; i++) {
        const item = labelList[i];
        ctx.strokeText(item.label, item.mx, item.my);
        ctx.fillStyle = item.focused ? "rgba(255,255,255,0.95)" : "rgba(255,255,255,0.55)";
        ctx.fillText(item.label, item.mx, item.my);
      }
    }
  }

  drawNode(ctx, n, px, py, z, activeId, activeNeighbors) {
    const info = typeInfo(n.type);
    const color = info.color;
    const r = info.radius * z;
    const isSelected = store.selectedId === n.id;
    const isHovered = store.hoveredId === n.id;
    const isConnecting = store.connectingFromId === n.id;
    const isNeighbor = !!(activeNeighbors && activeId !== n.id && activeNeighbors.has(n.id));
    const dimmed = !store.matchesFilter(n);
    const scale = isHovered ? 1.09 : isSelected ? 1.04 : 1;

    ctx.save();
    if (dimmed) ctx.globalAlpha = 0.2;
    ctx.translate(px, py);
    if (scale !== 1) ctx.scale(scale, scale);

    const primary = n.pictures[0];
    const imgEntry = primary && n.type !== T.folder ? cachedImage(primary, () => (this.dirty = true)) : null;

    if (!isSelected && !isHovered && !isConnecting && !imgEntry) {
      // Fast path: blit pre-rendered HiDPI vector+shadow sprite
      const sp = this.getSprite(n.type, isNeighbor, z);
      ctx.drawImage(sp.canvas, -sp.half, -sp.half, sp.cssSize, sp.cssSize);
    } else {
      // Active / picture node direct vector draw
      if (n.type === T.base) {
        ctx.setLineDash([5 * z, 3 * z]);
        ctx.lineWidth = 2 * z;
        ctx.strokeStyle = hexA(color, isSelected || isHovered ? 0.9 : 0.45);
        ctx.beginPath();
        ctx.arc(0, 0, r * 1.275, 0, TAU);
        ctx.stroke();
        ctx.setLineDash([]);
      } else if (n.type === T.group) {
        ctx.setLineDash([3 * z, 2 * z]);
        ctx.lineWidth = 1.6 * z;
        ctx.strokeStyle = hexA(color, isSelected || isHovered ? 0.85 : 0.4);
        ctx.beginPath();
        ctx.arc(0, 0, r * 1.2, 0, TAU);
        ctx.stroke();
        ctx.setLineDash([]);
      }

      if (isSelected || isConnecting || isHovered) {
        ctx.save();
        ctx.shadowColor = hexA(color, isSelected ? 0.85 : 0.55);
        ctx.shadowBlur = isSelected ? 10 : 6;
        ctx.lineWidth = (isSelected || isConnecting ? 2.5 : 1.6) * z;
        ctx.strokeStyle = isConnecting ? "#ffd60a" : isSelected ? "#ffffff" : hexA(color, 0.8);
        ctx.beginPath();
        ctx.arc(0, 0, r * 1.125, 0, TAU);
        ctx.stroke();
        ctx.restore();
      }

      if (n.type === T.folder) {
        const w = r * 2.15;
        const h = r * 1.9;
        const g = ctx.createRadialGradient(0, 0, 2, 0, 0, r * 1.5);
        g.addColorStop(0, hexA(color, 0.32));
        g.addColorStop(1, hexA(color, 0.14));
        ctx.fillStyle = g;
        ctx.strokeStyle = hexA(color, isSelected || isHovered ? 0.95 : 0.55);
        ctx.lineWidth = 1.6 * z;
        roundRect(ctx, -w * 0.5, -h * 0.5, w, h, r * 0.45);
        ctx.fill();
        ctx.stroke();
        drawIcon(ctx, "folder", 0, 0, r * 1.25, color, 1.9);
      } else if (imgEntry) {
        ctx.save();
        ctx.shadowColor = hexA(color, 0.45);
        ctx.shadowBlur = 8;
        ctx.beginPath();
        ctx.arc(0, 0, r, 0, TAU);
        ctx.fillStyle = BG;
        ctx.fill();
        ctx.restore();

        if (imgEntry.circle) {
          ctx.drawImage(imgEntry.circle, -r, -r, r * 2, r * 2);
        } else {
          const img = imgEntry.img;
          ctx.save();
          ctx.beginPath();
          ctx.arc(0, 0, r, 0, TAU);
          ctx.clip();
          const side = Math.min(img.width, img.height);
          ctx.drawImage(img, (img.width - side) / 2, (img.height - side) / 2, side, side, -r, -r, r * 2, r * 2);
          ctx.restore();
        }

        ctx.lineWidth = 2.4 * z;
        ctx.strokeStyle = color;
        ctx.beginPath();
        ctx.arc(0, 0, r, 0, TAU);
        ctx.stroke();

        // corner type badge
        const br = Math.max(6, r * 0.39);
        const bx = r * 0.72 + 2 * z;
        ctx.fillStyle = color;
        ctx.beginPath();
        ctx.arc(bx, bx, br, 0, TAU);
        ctx.fill();
        drawIcon(ctx, info.icon, bx, bx, Math.max(7, r * 0.5), "#fff", 2.2);
      } else {
        ctx.save();
        ctx.shadowColor = hexA(color, n.type === T.base ? 0.55 : 0.3);
        ctx.shadowBlur = n.type === T.base ? 12 : 6;
        const g = ctx.createRadialGradient(-r * 0.5, -r * 0.5, 2, 0, 0, r * 1.6);
        g.addColorStop(0, hexA(color, 0.95));
        g.addColorStop(1, hexA(color, 0.65));
        ctx.fillStyle = g;
        ctx.beginPath();
        ctx.arc(0, 0, r, 0, TAU);
        ctx.fill();
        ctx.restore();
        ctx.lineWidth = (n.type === T.base ? 2.2 : 1.2) * z;
        ctx.strokeStyle = isSelected || isHovered || isNeighbor ? "rgba(255,255,255,0.92)" : "rgba(255,255,255,0.35)";
        ctx.beginPath();
        ctx.arc(0, 0, r, 0, TAU);
        ctx.stroke();
        drawIcon(ctx, info.icon, 0, 0, r * 1.1, "#fff", 2);
      }
    }

    // count badges
    if ((n.type === T.group && n.groupedNodes.length) || (n.type === T.folder && n.pictures.length)) {
      const text = String(n.type === T.group ? n.groupedNodes.length : n.pictures.length);
      const ox = n.type === T.group ? r * 0.85 : r * 0.9;
      const oy = n.type === T.group ? -r * 0.85 : -r * 0.78;
      const bFont = `700 ${Math.max(8, 9 * z)}px "Segoe UI", system-ui, sans-serif`;
      const tw = this.measureCached(ctx, bFont, text);
      const bw = tw + 8 * z;
      const bh = Math.max(11, 13 * z);
      ctx.fillStyle = color;
      roundRect(ctx, ox - bw * 0.5, oy - bh * 0.5, bw, bh, bh * 0.5);
      ctx.fill();
      ctx.font = bFont;
      ctx.fillStyle = "#000";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(text, ox, oy + 0.5);
    }

    if (n.isPinned) {
      ctx.fillStyle = "#fff";
      ctx.beginPath();
      ctx.arc(-r * 0.72, -r * 0.72, Math.max(2.5, 3 * z), 0, TAU);
      ctx.fill();
    }

    // label
    if (z > 0.5) {
      const labelSize = Math.max(10, (n.type === T.base ? 13 : 11) * z);
      const subSize = Math.max(8, 9.5 * z);
      const showSub = !!(n.subtitle && (z > 0.75 || isHovered || isSelected));
      const title = clip(n.label, 38);
      const titleFont = `${n.type === T.base ? 700 : 600} ${labelSize}px "Segoe UI", system-ui, sans-serif`;
      const tw = this.measureCached(ctx, titleFont, title);
      let sub = "";
      let subFont = "";
      let sw = 0;
      if (showSub) {
        sub = clip(n.subtitle, 44);
        subFont = `400 ${subSize}px "Segoe UI", system-ui, sans-serif`;
        sw = this.measureCached(ctx, subFont, sub);
      }
      const padX = 6 * z;
      const padY = 2 * z;
      const bw = Math.max(tw, sw) + padX * 2;
      const bh = labelSize * 1.25 + (showSub ? subSize * 1.25 + 1 : 0) + padY * 2;
      const top = r + 4 * z + (n.type === T.base ? r * 0.2 : 0);
      ctx.fillStyle = isSelected || isHovered ? "rgba(0,0,0,0.82)" : "rgba(0,0,0,0.48)";
      roundRect(ctx, -bw * 0.5, top, bw, bh, 5 * z);
      ctx.fill();
      ctx.textAlign = "center";
      ctx.textBaseline = "top";
      ctx.fillStyle = "#fff";
      ctx.font = titleFont;
      ctx.fillText(title, 0, top + padY);
      if (showSub) {
        ctx.fillStyle = "rgba(255,255,255,0.72)";
        ctx.font = subFont;
        ctx.fillText(sub, 0, top + padY + labelSize * 1.25 + 1);
      }
    }
    ctx.restore();
  }
}

function clip(s, n) {
  return s.length > n ? `${s.slice(0, n - 1)}…` : s;
}

function roundRect(ctx, x, y, w, h, r) {
  const rr = Math.min(r, w * 0.5, h * 0.5);
  ctx.beginPath();
  ctx.moveTo(x + rr, y);
  ctx.arcTo(x + w, y, x + w, y + h, rr);
  ctx.arcTo(x + w, y + h, x, y + h, rr);
  ctx.arcTo(x, y + h, x, y, rr);
  ctx.arcTo(x, y, x + w, y, rr);
  ctx.closePath();
}

// ---- Context menu (shared with the directory sidebar) ---------------------------------------

export function nodeMenu(node) {
  const items = [
    { label: "Connect to Another Node…", icon: "link", run: () => startConnect(node.id) },
    {
      label: "View on Globe / Street Map",
      icon: "globe",
      run: () => {
        store.setViewMode("globe");
        store.focusOnNode(node.id, true);
      },
    },
    {
      label: node.type === T.folder ? "Add Pictures to Folder…" : "Add Picture to Node Profile…",
      icon: "addimage",
      run: () => pickAndAddPictures(node.id),
    },
    {
      label: "Attach New Node / Folder",
      icon: "plus",
      submenu: [
        { label: "Picture Folder", icon: "folder", run: () => store.addNode({ type: T.folder, attachTo: node.id, relationship: "pictures folder" }) },
        { label: "Node Group", icon: "group", run: () => store.addNode({ type: T.group, attachTo: node.id, relationship: "group" }) },
        { divider: true },
        ...POINT_TYPES.map((t) => ({
          label: t,
          icon: typeInfo(t).icon,
          run: () => store.addNode({ type: t, attachTo: node.id }),
        })),
      ],
    },
  ];

  if (node.type !== T.base) {
    const groups = store.availableGroups.filter((g) => g.id !== node.id);
    items.push({
      label: "Combine into Group",
      icon: "layers",
      submenu: [
        {
          label: "Create New Group with This Node",
          icon: "group",
          run: () => store.createGroup([node.id], `${node.label} Group`),
        },
        ...(groups.length ? [{ divider: true }] : []),
        ...groups.map((g) => ({
          label: `Add to “${g.label}”`,
          icon: "group",
          run: () => store.combineNode(node.id, g.id),
        })),
      ],
    });
  }

  if (node.type === T.group && node.groupedNodes.length) {
    items.push({
      label: `Ungroup All (${node.groupedNodes.length} Nodes)`,
      icon: "ungroup",
      run: () => store.ungroupAll(node.id),
    });
  }

  items.push({
    label: node.isPinned ? "Unpin Position" : "Pin Position",
    icon: node.isPinned ? "pinoff" : "pin",
    run: () => store.togglePin(node.id),
  });
  items.push({ divider: true });
  items.push({ label: "Delete Node", icon: "trash", danger: true, run: () => store.deleteNode(node.id) });
  return items;
}

export function startConnect(id) {
  store.connectingFromId = id;
  if (store.viewMode !== "graph") store.setViewMode("graph");
  store.notify("view");
}

export { isGroupContainer };
