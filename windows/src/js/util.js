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

export const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);

export function esc(value) {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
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
  return (...args) => {
    clearTimeout(t);
    t = setTimeout(() => fn(...args), ms);
  };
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
export function toast(message, kind = "ok") {
  let host = document.getElementById("toast");
  if (!host) return;
  host.textContent = message;
  host.className = `toast show ${kind}`;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    host.className = "toast";
  }, 2600);
}
