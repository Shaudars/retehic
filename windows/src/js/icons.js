// Minimal stroke icon set on a 24x24 grid. Used as inline SVG (HTML) and as Path2D (canvas).

const C = (cx, cy, r) => `M${cx - r} ${cy}a${r} ${r} 0 1 0 ${r * 2} 0a${r} ${r} 0 1 0 ${-r * 2} 0`;

export const ICONS = {
  // node types
  base: [C(12, 12, 8), C(12, 12, 2.2), "M12 1.5v5M12 17.5v5M1.5 12h5M17.5 12h5"],
  group: ["M3 4h8v7H3z", "M13 4h8v7h-8z", "M8 13h8v7H8z"],
  folder: ["M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"],
  account: [C(12, 12, 3.6), "M15.6 8.5v5a2.6 2.6 0 0 0 5.2 0V12a8.8 8.8 0 1 0-3.4 7"],
  person: [C(12, 7.5, 3.8), "M4.5 21v-1a5.5 5.5 0 0 1 5.5-5.5h4a5.5 5.5 0 0 1 5.5 5.5v1"],
  place: ["M12 22s7-6 7-12a7 7 0 1 0-14 0c0 6 7 12 7 12z", C(12, 10, 2.5)],
  name: ["M3 12V4h8l10 10-8 8z", C(7.5, 8.5, 1.1)],
  event: ["M4 5h16v16H4z", "M4 10h16M8 3v4M16 3v4"],
  custom: [C(12, 12, 3), "M12 3.5v5M12 15.5v5M3.5 12h5M15.5 12h5"],

  // ui
  graph: [C(5, 6, 2), C(19, 6, 2), C(12, 18, 2), "M6.8 7l4 9M17.2 7l-4 9M7 6h10"],
  globe: [C(12, 12, 9), "M3 12h18", "M12 3c3 3.2 3 14.8 0 18M12 3c-3 3.2-3 14.8 0 18"],
  plus: ["M12 5v14M5 12h14"],
  minus: ["M5 12h14"],
  x: ["M6 6l12 12M18 6L6 18"],
  link: ["M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1", "M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"],
  search: [C(11, 11, 7), "M16.5 16.5L21 21"],
  trash: ["M4 7h16M10 4h4M6 7l1 13h10l1-13M10 11v6M14 11v6"],
  pin: ["M9 3h6l-1 6 3 3H7l3-3z", "M12 12v9"],
  pinoff: ["M9 3h6l-1 6 3 3H7l3-3z", "M12 12v9", "M3 3l18 18"],
  center: [C(12, 12, 7), C(12, 12, 1.5), "M12 2v4M12 18v4M2 12h4M18 12h4"],
  save: ["M12 4v11M7.5 10.5L12 15l4.5-4.5", "M5 20h14"],
  open: ["M12 15V4M7.5 8.5L12 4l4.5 4.5", "M5 20h14"],
  sparkle: ["M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8z", "M19 16l.7 2 2 .7-2 .7-.7 2-.7-2-2-.7 2-.7z"],
  newdoc: ["M6 3h8l4 4v14H6z", "M14 3v4h4", "M12 11v6M9 14h6"],
  image: ["M4 5h16v14H4z", C(9, 10, 1.6), "M4 17l5-4 4 3 3-2 4 3"],
  addimage: ["M4 5h12v12H4z", C(8.5, 9.5, 1.4), "M4 14l4-3 3 2 2-1.5", "M19 12v8M15 16h8"],
  crosshair: [C(12, 12, 8), "M12 2v6M12 16v6M2 12h6M16 12h6"],
  external: ["M14 4h6v6", "M20 4l-9 9", "M18 14v5H5V6h5"],
  copy: ["M9 9h11v11H9z", "M5 15V4h11"],
  chevron: ["M9 6l6 6-6 6"],
  down: ["M6 9l6 6 6-6"],
  menu: ["M4 7h16M4 12h16M4 17h16"],
  sidebar: ["M3 5h18v14H3z", "M9 5v14"],
  inspector: ["M3 5h18v14H3z", "M15 5v14"],
  focus: [C(12, 12, 4), "M3 8V3h5M16 3h5v5M21 16v5h-5M8 21H3v-5"],
  bolt: ["M13 3L5 13h6l-1 8 8-10h-6z"],
  clock: [C(12, 12, 9), "M12 7v5l3 2"],
  server: ["M4 4h16v6H4z", "M4 14h16v6H4z", "M7 7h.01M7 17h.01"],
  code: ["M8 7l-5 5 5 5M16 7l5 5-5 5M14 4l-4 16"],
  lock: ["M5 11h14v10H5z", "M8 11V8a4 4 0 0 1 8 0v3"],
  key: [C(8, 15, 4), "M11 12l9-9M16 7l3 3"],
  map: ["M3 6l6-2 6 2 6-2v14l-6 2-6-2-6 2z", "M9 4v14M15 6v14"],
  doc: ["M6 3h9l4 4v14H6z", "M9 12h7M9 16h7"],
  at: [C(12, 12, 4), "M16 8v5a3 3 0 0 0 6 0v-1a10 10 0 1 0-4 8"],
  mail: ["M3 5h18v14H3z", "M3 6l9 7 9-7"],
  user: [C(12, 8, 4), "M4 21a8 8 0 0 1 16 0"],
  check: ["M5 12.5l4.5 4.5L19 7.5"],
  arrowup: ["M12 19V5M6 11l6-6 6 6"],
  swap: ["M7 4L3 8l4 4M3 8h14M17 20l4-4-4-4M21 16H7"],
  refresh: ["M21 4v6h-6", "M3 20v-6h6", "M20.5 9A9 9 0 0 0 5.6 5.6L21 10M3 14l15.4 4.4A9 9 0 0 1 3.5 15"],
  download: [C(12, 12, 9), "M12 7.5v8M8.5 12.5L12 16l3.5-3.5"],
  layers: ["M12 3l9 5-9 5-9-5z", "M3 13l9 5 9-5"],
  ungroup: ["M3 3h7v7H3z", "M14 14h7v7h-7z", "M14 10l7-7M17 3h4v4"],
};

const combinedPathCache = new Map();
const pathListCache = new Map();
const svgCache = new Map();

function singlePath2d(name) {
  let p = combinedPathCache.get(name);
  if (!p) {
    p = new Path2D((ICONS[name] || ICONS.custom).join(" "));
    combinedPathCache.set(name, p);
  }
  return p;
}

/** Path2D list for canvas drawing (24x24 coordinate space). */
export function paths2d(name) {
  let list = pathListCache.get(name);
  if (!list) {
    list = [singlePath2d(name)];
    pathListCache.set(name, list);
  }
  return list;
}

/** Draw an icon centered at (cx, cy) with the given pixel size. */
export function drawIcon(ctx, name, cx, cy, size, color, lineWidth = 1.8) {
  const s = size / 24;
  ctx.save();
  ctx.translate(cx - size / 2, cy - size / 2);
  ctx.scale(s, s);
  ctx.strokeStyle = color;
  ctx.lineWidth = lineWidth;
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  ctx.stroke(singlePath2d(name));
  ctx.restore();
}

/** Cached inline SVG markup. */
export function svg(name, size = 16, color = "currentColor", width = 1.9) {
  const key = `${name}|${size}|${color}|${width}`;
  let out = svgCache.get(key);
  if (out === undefined) {
    const body = (ICONS[name] || ICONS.custom).map((d) => `<path d="${d}"/>`).join("");
    out = `<svg class="ico" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;
    svgCache.set(key, out);
  }
  return out;
}
