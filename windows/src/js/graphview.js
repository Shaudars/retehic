// 2D force-directed canvas: rendering, hit-testing, pan/zoom/drag, hover highlight, context menu.

import { store, ZOOM_MIN, ZOOM_MAX } from "./store.js";
import { T, POINT_TYPES, typeInfo, isGroupContainer } from "./model.js";
import { drawIcon } from "./icons.js";
import { clamp } from "./util.js";
import { showMenu } from "./ui.js";
import { pickAndAddPictures } from "./io.js";

const BG = "#121420";

function hexA(hex, a) {
  const n = parseInt(hex.slice(1), 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
}

function sniffMime(b64) {
  if (b64.startsWith("iVBOR")) return "image/png";
  if (b64.startsWith("R0lG")) return "image/gif";
  if (b64.startsWith("UklG")) return "image/webp";
  if (b64.startsWith("Qk")) return "image/bmp";
  return "image/jpeg";
}

const imageCache = new Map();
export function pictureSrc(pic) {
  return `data:${sniffMime(pic.imageData)};base64,${pic.imageData}`;
}

function cachedImage(pic, onLoad) {
  let entry = imageCache.get(pic.id);
  if (!entry || entry.len !== pic.imageData.length) {
    const img = new Image();
    entry = { img, ready: false, len: pic.imageData.length };
    img.onload = () => {
      entry.ready = true;
      onLoad();
    };
    img.src = pictureSrc(pic);
    imageCache.set(pic.id, entry);
  }
  return entry.ready ? entry.img : null;
}

export class GraphView {
  constructor(container) {
    this.el = container;
    this.canvas = document.createElement("canvas");
    this.canvas.className = "graph-canvas";
    this.el.appendChild(this.canvas);
    this.ctx = this.canvas.getContext("2d");
    this.w = 1;
    this.h = 1;
    this.dpr = 1;
    this.dirty = true;
    this.active = true;
    this.drag = null;

    this.ro = new ResizeObserver(() => this.resize());
    this.ro.observe(this.el);
    this.resize();

    this.bind();
    store.on((reason) => {
      if (reason !== "globe-focus") this.dirty = true;
    });
    requestAnimationFrame((t) => this.loop(t));
  }

  setActive(on) {
    this.active = on;
    if (on) {
      this.resize();
      this.dirty = true;
    }
  }

  resize() {
    const rect = this.el.getBoundingClientRect();
    if (rect.width < 2 || rect.height < 2) return;
    this.dpr = window.devicePixelRatio || 1;
    this.w = rect.width;
    this.h = rect.height;
    this.canvas.width = Math.round(rect.width * this.dpr);
    this.canvas.height = Math.round(rect.height * this.dpr);
    this.canvas.style.width = `${rect.width}px`;
    this.canvas.style.height = `${rect.height}px`;
    this.dirty = true;
  }

  /** The inspector can dock over the right side; keep the logical centre of the visible area. */
  get cx() {
    return this.w / 2;
  }
  get cy() {
    return this.h / 2;
  }

  toScreen(x, y) {
    return { x: this.cx + store.pan.x + x * store.zoom, y: this.cy + store.pan.y + y * store.zoom };
  }

  toWorld(sx, sy) {
    return { x: (sx - this.cx - store.pan.x) / store.zoom, y: (sy - this.cy - store.pan.y) / store.zoom };
  }

  // ---- loop -----------------------------------------------------------------------------

  loop(now) {
    if (this.active) {
      if (store.tickAnim(now)) this.dirty = true;
      if (store.stepPhysics()) this.dirty = true;
      if (this.dirty) {
        this.dirty = false;
        this.draw();
      }
    }
    requestAnimationFrame((t) => this.loop(t));
  }

  // ---- interaction ----------------------------------------------------------------------

  bind() {
    const c = this.canvas;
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

  pos(e) {
    const r = this.canvas.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }

  hitTest(sx, sy) {
    const nodes = store.graph.nodes;
    for (let i = nodes.length - 1; i >= 0; i--) {
      const n = nodes[i];
      const p = this.toScreen(n.x, n.y);
      const r = typeInfo(n.type).radius * store.zoom * 1.15;
      const dx = sx - p.x;
      const dy = sy - p.y;
      if (dx * dx + dy * dy <= r * r) return n;
    }
    return null;
  }

  onDown(e) {
    if (e.button === 2) return;
    this.canvas.setPointerCapture(e.pointerId);
    const p = this.pos(e);
    const hit = this.hitTest(p.x, p.y);
    store.anim = null;
    if (hit) {
      this.drag = { kind: "node", id: hit.id, start: p, origin: { x: hit.x, y: hit.y }, moved: false };
    } else {
      this.drag = { kind: "pan", start: p, origin: { ...store.pan }, moved: false };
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
      this.canvas.style.cursor = hit ? "pointer" : store.connectingFromId ? "crosshair" : "grab";
      return;
    }
    const d = this.drag;
    const dx = p.x - d.start.x;
    const dy = p.y - d.start.y;
    if (!d.moved && Math.hypot(dx, dy) < (d.kind === "node" ? 2 : 4)) return;
    d.moved = true;
    if (d.kind === "node") {
      if (store.selectedId !== d.id) store.select(d.id);
      store.dragNode(d.id, d.origin.x + dx / store.zoom, d.origin.y + dy / store.zoom);
    } else {
      store.pan = { x: d.origin.x + dx, y: d.origin.y + dy };
      this.canvas.style.cursor = "grabbing";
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
    this.canvas.style.cursor = "grab";
    this.dirty = true;
  }

  tapNode(id) {
    if (store.connectingFromId) {
      const src = store.connectingFromId;
      if (src !== id) store.toggleConnection(src, id, "linked");
      store.connectingFromId = null;
      store.selectedId = id;
      store.notify("select");
      store.notify("view");
    } else {
      store.select(id);
    }
  }

  onWheel(e) {
    e.preventDefault();
    const p = this.pos(e);
    const factor = Math.exp(-e.deltaY * (e.ctrlKey ? 0.01 : 0.0015));
    const next = clamp(store.zoom * factor, ZOOM_MIN, ZOOM_MAX);
    const w = this.toWorld(p.x, p.y);
    store.anim = null;
    store.zoom = next;
    store.pan = { x: p.x - this.cx - w.x * next, y: p.y - this.cy - w.y * next };
    this.dirty = true;
    store.notify("zoom");
  }

  onContext(e) {
    e.preventDefault();
    const p = this.pos(e);
    const hit = this.hitTest(p.x, p.y);
    if (!hit) return;
    store.selectedId = hit.id;
    store.notify("select");
    showMenu(e.clientX, e.clientY, nodeMenu(hit));
  }

  // ---- drawing --------------------------------------------------------------------------

  draw() {
    const ctx = this.ctx;
    const z = store.zoom;
    ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    ctx.fillStyle = BG;
    ctx.fillRect(0, 0, this.w, this.h);

    this.drawGrid(ctx);
    this.drawEdges(ctx);

    const nodes = store.graph.nodes;
    const active = store.hoveredId ?? store.selectedId;
    // selected + hovered on top
    const order = [...nodes].sort((a, b) => {
      const ra = a.id === store.selectedId ? 2 : a.id === store.hoveredId ? 1 : 0;
      const rb = b.id === store.selectedId ? 2 : b.id === store.hoveredId ? 1 : 0;
      return ra - rb;
    });
    for (const n of order) {
      const p = this.toScreen(n.x, n.y);
      const pad = 140 * z;
      if (p.x < -pad || p.y < -pad || p.x > this.w + pad || p.y > this.h + pad) continue;
      this.drawNode(ctx, n, p, z, active);
    }
  }

  drawGrid(ctx) {
    const step = 44 * store.zoom;
    if (step <= 12) return;
    const ox = (this.cx + store.pan.x) % step;
    const oy = (this.cy + store.pan.y) % step;
    ctx.fillStyle = "rgba(255,255,255,0.08)";
    ctx.beginPath();
    for (let x = ox; x < this.w; x += step) {
      for (let y = oy; y < this.h; y += step) {
        ctx.rect(x - 1, y - 1, 2, 2);
      }
    }
    ctx.fill();
  }

  drawEdges(ctx) {
    const z = store.zoom;
    const byId = new Map(store.graph.nodes.map((n) => [n.id, n]));
    const focusId = store.hoveredId ?? store.selectedId;
    for (const e of store.graph.edges) {
      const s = byId.get(e.sourceId);
      const t = byId.get(e.targetId);
      if (!s || !t) continue;
      const p1 = this.toScreen(s.x, s.y);
      const p2 = this.toScreen(t.x, t.y);
      const focused = focusId === s.id || focusId === t.id;
      const bothMatch = store.matchesFilter(s) && store.matchesFilter(t);

      let stroke;
      let lw;
      if (focused) {
        stroke = hexA(typeInfo(s.type).color, 0.9);
        lw = 2.5 * z;
      } else if (bothMatch) {
        stroke = "rgba(255,255,255,0.24)";
        lw = 1.4 * z;
      } else {
        stroke = "rgba(255,255,255,0.06)";
        lw = 1.0 * z;
      }
      ctx.strokeStyle = stroke;
      ctx.lineWidth = Math.max(lw, 0.8);
      ctx.beginPath();
      ctx.moveTo(p1.x, p1.y);
      ctx.lineTo(p2.x, p2.y);
      ctx.stroke();

      if (store.edgeLabels && e.label && bothMatch && z > 0.65) {
        const mx = (p1.x + p2.x) / 2;
        const my = (p1.y + p2.y) / 2;
        ctx.font = `500 ${Math.max(9, 10 * z)}px "Segoe UI", system-ui, sans-serif`;
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.lineWidth = 3;
        ctx.strokeStyle = "rgba(18,20,32,0.9)";
        ctx.strokeText(e.label, mx, my);
        ctx.fillStyle = focused ? "rgba(255,255,255,0.95)" : "rgba(255,255,255,0.55)";
        ctx.fillText(e.label, mx, my);
      }
    }
  }

  drawNode(ctx, n, p, z, activeId) {
    const info = typeInfo(n.type);
    const color = info.color;
    const r = info.radius * z;
    const isSelected = store.selectedId === n.id;
    const isHovered = store.hoveredId === n.id;
    const isConnecting = store.connectingFromId === n.id;
    const isNeighbor = activeId && activeId !== n.id && store.areNeighbours(activeId, n.id);
    const dimmed = !store.matchesFilter(n);
    const scale = isHovered ? 1.09 : isSelected ? 1.04 : 1;

    ctx.save();
    ctx.globalAlpha = dimmed ? 0.2 : 1;
    ctx.translate(p.x, p.y);
    ctx.scale(scale, scale);

    // base target halo
    if (n.type === T.base) {
      ctx.setLineDash([5 * z, 3 * z]);
      ctx.lineWidth = 2 * z;
      ctx.strokeStyle = hexA(color, isSelected || isHovered ? 0.9 : 0.45);
      ctx.beginPath();
      ctx.arc(0, 0, r * 1.275, 0, Math.PI * 2);
      ctx.stroke();
      ctx.setLineDash([]);
    }
    // group ring
    if (n.type === T.group) {
      ctx.setLineDash([3 * z, 2 * z]);
      ctx.lineWidth = 1.6 * z;
      ctx.strokeStyle = hexA(color, isSelected || isHovered ? 0.85 : 0.4);
      ctx.beginPath();
      ctx.arc(0, 0, r * 1.2, 0, Math.PI * 2);
      ctx.stroke();
      ctx.setLineDash([]);
    }
    // selection / hover / connect glow
    if (isSelected || isConnecting || isHovered) {
      ctx.save();
      ctx.shadowColor = hexA(color, isSelected ? 0.85 : 0.55);
      ctx.shadowBlur = isSelected ? 10 : 6;
      ctx.lineWidth = (isSelected || isConnecting ? 2.5 : 1.6) * z;
      ctx.strokeStyle = isConnecting ? "#ffd60a" : isSelected ? "#ffffff" : hexA(color, 0.8);
      ctx.beginPath();
      ctx.arc(0, 0, r * 1.125, 0, Math.PI * 2);
      ctx.stroke();
      ctx.restore();
    }

    const primary = n.pictures[0];
    const img = primary && n.type !== T.folder ? cachedImage(primary, () => (this.dirty = true)) : null;

    if (n.type === T.folder) {
      const w = r * 2.15;
      const h = r * 1.9;
      const g = ctx.createRadialGradient(0, 0, 2, 0, 0, r * 1.5);
      g.addColorStop(0, hexA(color, 0.32));
      g.addColorStop(1, hexA(color, 0.14));
      ctx.fillStyle = g;
      ctx.strokeStyle = hexA(color, isSelected || isHovered ? 0.95 : 0.55);
      ctx.lineWidth = 1.6 * z;
      roundRect(ctx, -w / 2, -h / 2, w, h, r * 0.45);
      ctx.fill();
      ctx.stroke();
      drawIcon(ctx, "folder", 0, 0, r * 1.25, color, 1.9);
    } else if (img) {
      ctx.save();
      ctx.shadowColor = hexA(color, 0.45);
      ctx.shadowBlur = 8;
      ctx.beginPath();
      ctx.arc(0, 0, r, 0, Math.PI * 2);
      ctx.fillStyle = BG;
      ctx.fill();
      ctx.restore();
      ctx.save();
      ctx.beginPath();
      ctx.arc(0, 0, r, 0, Math.PI * 2);
      ctx.clip();
      const side = Math.min(img.width, img.height);
      ctx.drawImage(img, (img.width - side) / 2, (img.height - side) / 2, side, side, -r, -r, r * 2, r * 2);
      ctx.restore();
      ctx.lineWidth = 2.4 * z;
      ctx.strokeStyle = color;
      ctx.beginPath();
      ctx.arc(0, 0, r, 0, Math.PI * 2);
      ctx.stroke();
      // corner type badge
      const br = Math.max(6, r * 0.39);
      ctx.fillStyle = color;
      ctx.beginPath();
      ctx.arc(r * 0.72 + 2 * z, r * 0.72 + 2 * z, br, 0, Math.PI * 2);
      ctx.fill();
      drawIcon(ctx, info.icon, r * 0.72 + 2 * z, r * 0.72 + 2 * z, Math.max(7, r * 0.5), "#fff", 2.2);
    } else {
      ctx.save();
      ctx.shadowColor = hexA(color, n.type === T.base ? 0.55 : 0.3);
      ctx.shadowBlur = n.type === T.base ? 12 : 6;
      const g = ctx.createRadialGradient(-r * 0.5, -r * 0.5, 2, 0, 0, r * 1.6);
      g.addColorStop(0, hexA(color, 0.95));
      g.addColorStop(1, hexA(color, 0.65));
      ctx.fillStyle = g;
      ctx.beginPath();
      ctx.arc(0, 0, r, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
      ctx.lineWidth = (n.type === T.base ? 2.2 : 1.2) * z;
      ctx.strokeStyle = `rgba(255,255,255,${isSelected || isHovered || isNeighbor ? 0.92 : 0.35})`;
      ctx.beginPath();
      ctx.arc(0, 0, r, 0, Math.PI * 2);
      ctx.stroke();
      drawIcon(ctx, info.icon, 0, 0, r * 1.1, "#fff", 2);
    }

    // count badges
    const badge = (text, ox, oy) => {
      ctx.font = `700 ${Math.max(8, 9 * z)}px "Segoe UI", system-ui, sans-serif`;
      const tw = ctx.measureText(text).width;
      const bw = tw + 8 * z;
      const bh = Math.max(11, 13 * z);
      ctx.fillStyle = color;
      roundRect(ctx, ox - bw / 2, oy - bh / 2, bw, bh, bh / 2);
      ctx.fill();
      ctx.fillStyle = "#000";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(text, ox, oy + 0.5);
    };
    if (n.type === T.group && n.groupedNodes.length) badge(String(n.groupedNodes.length), r * 0.85, -r * 0.85);
    else if (n.type === T.folder && n.pictures.length) badge(String(n.pictures.length), r * 0.9, -r * 0.78);

    if (n.isPinned) {
      ctx.fillStyle = "#fff";
      ctx.beginPath();
      ctx.arc(-r * 0.72, -r * 0.72, Math.max(2.5, 3 * z), 0, Math.PI * 2);
      ctx.fill();
    }

    // label
    if (z > 0.5) {
      const labelSize = Math.max(10, (n.type === T.base ? 13 : 11) * z);
      const subSize = Math.max(8, 9.5 * z);
      const showSub = n.subtitle && (z > 0.75 || isHovered || isSelected);
      const title = clip(n.label, 38);
      ctx.font = `${n.type === T.base ? 700 : 600} ${labelSize}px "Segoe UI", system-ui, sans-serif`;
      const tw = ctx.measureText(title).width;
      let sub = "";
      let sw = 0;
      if (showSub) {
        sub = clip(n.subtitle, 44);
        ctx.font = `400 ${subSize}px "Segoe UI", system-ui, sans-serif`;
        sw = ctx.measureText(sub).width;
      }
      const padX = 6 * z;
      const padY = 2 * z;
      const bw = Math.max(tw, sw) + padX * 2;
      const bh = labelSize * 1.25 + (showSub ? subSize * 1.25 + 1 : 0) + padY * 2;
      const top = r + 4 * z + (n.type === T.base ? r * 0.2 : 0);
      ctx.fillStyle = `rgba(0,0,0,${isSelected || isHovered ? 0.82 : 0.48})`;
      roundRect(ctx, -bw / 2, top, bw, bh, 5 * z);
      ctx.fill();
      ctx.textAlign = "center";
      ctx.textBaseline = "top";
      ctx.fillStyle = "#fff";
      ctx.font = `${n.type === T.base ? 700 : 600} ${labelSize}px "Segoe UI", system-ui, sans-serif`;
      ctx.fillText(title, 0, top + padY);
      if (showSub) {
        ctx.fillStyle = "rgba(255,255,255,0.72)";
        ctx.font = `400 ${subSize}px "Segoe UI", system-ui, sans-serif`;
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
  const rr = Math.min(r, w / 2, h / 2);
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
