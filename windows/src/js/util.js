// Small shared helpers (no dependencies).

export function uid() {
  // Uppercase UUID, same shape as Swift's UUID().uuidString so exported files look identical.
  let id;
  if (globalThis.crypto && typeof crypto.randomUUID === "function") {
    id = crypto.randomUUID();
  } else {
    id = "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
      const r = (Math.random() * 16) | 0;
      return (c === "x" ? r : (r & 0x3) | 0x8).toString(16);
    });
  }
  return id.toUpperCase();
}

export const clamp = (v, lo, hi) => (v < lo ? lo : v > hi ? hi : v);

const ESC_TEST = /[&<>"']/;
const ESC_ALL = /[&<>"']/g;
const ESC_MAP = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" };

export function esc(value) {
  if (value === null || value === undefined || value === "") return "";
  const s = typeof value === "string" ? value : String(value);
  return ESC_TEST.test(s) ? s.replace(ESC_ALL, (c) => ESC_MAP[c]) : s;
}

const hexACache = new Map();

/** Cached `#rrggbb` + alpha -> `rgba(r,g,b,a)` string (zero per-frame hex parsing). */
export function hexA(hex, a) {
  const key = `${hex}|${a}`;
  let out = hexACache.get(key);
  if (out === undefined) {
    const n = parseInt(hex.slice(1), 16);
    out = `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
    hexACache.set(key, out);
  }
  return out;
}

export function $(selector, root = document) {
  return root.querySelector(selector);
}

export function $$(selector, root = document) {
  return Array.from(root.querySelectorAll(selector));
}

/** Create an element from an HTML string (single root). */
export function html(markup) {
  const t = document.createElement("template");
  t.innerHTML = markup.trim();
  return t.content.firstElementChild;
}

export function debounce(fn, ms) {
  let t = null;
  let lastArgs = null;
  const wrapped = (...args) => {
    lastArgs = args;
    if (t !== null) clearTimeout(t);
    t = setTimeout(() => {
      t = null;
      const a = lastArgs;
      lastArgs = null;
      fn(...a);
    }, ms);
  };
  wrapped.flush = () => {
    if (t !== null) {
      clearTimeout(t);
      t = null;
      const a = lastArgs;
      lastArgs = null;
      fn(...a);
    }
  };
  wrapped.cancel = () => {
    if (t !== null) {
      clearTimeout(t);
      t = null;
      lastArgs = null;
    }
  };
  return wrapped;
}

export function fmtCoord(lat, lon) {
  return `${lat.toFixed(3)}°, ${lon.toFixed(3)}°`;
}

export function fmtCoordNS(lat, lon) {
  return `${Math.abs(lat).toFixed(4)}° ${lat >= 0 ? "N" : "S"}, ${Math.abs(lon).toFixed(4)}° ${lon >= 0 ? "E" : "W"}`;
}

/** Stable JSON with sorted keys, 2-space indent (matches Swift's .prettyPrinted + .sortedKeys closely). */
export function stableStringify(value) {
  const sort = (v) => {
    if (Array.isArray(v)) return v.map(sort);
    if (v && typeof v === "object") {
      const out = {};
      for (const k of Object.keys(v).sort()) out[k] = sort(v[k]);
      return out;
    }
    return v;
  };
  return JSON.stringify(sort(value), null, 2);
}

let toastTimer = null;
let toastHost = null;
export function toast(message, kind = "ok") {
  if (!toastHost || !toastHost.isConnected) toastHost = document.getElementById("toast");
  if (!toastHost) return;
  toastHost.textContent = message;
  toastHost.className = `toast show ${kind}`;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    if (toastHost) toastHost.className = "toast";
  }, 2600);
}
