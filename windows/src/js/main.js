// App shell: toolbar, HUD, view switching, shortcuts.

import { store } from "./store.js";
import { NODE_TYPES, T, POINT_TYPES, typeInfo } from "./model.js";
import { svg } from "./icons.js";
import { esc, $, toast } from "./util.js";
import { dropdown, modal, closeMenus } from "./ui.js";
import { GraphView, startConnect } from "./graphview.js";
import { GlobeView } from "./globeview.js";
import { initSidebar } from "./sidebar.js";
import { initInspector } from "./inspector.js";
import { openSearchEngine } from "./search.js";
import { exportInvestigation, importInvestigation } from "./io.js";
import { updater } from "./updater.js";

const toolbar = $("#toolbar");
const stage = $("#stage");

// ---- Toolbar -------------------------------------------------------------------------------------

toolbar.innerHTML = `
  <button class="icon-btn" id="tb-sidebar" title="Toggle directory">${svg("sidebar", 17)}</button>
  <div class="tb-brand"><img src="icon.png" alt="" width="22" height="22" /><b>retehic</b></div>
  <div class="seg" id="tb-view" role="tablist">
    <button data-v="graph" role="tab">${svg("graph", 15)}<span>Graph</span></button>
    <button data-v="globe" role="tab">${svg("globe", 15)}<span>Globe</span></button>
  </div>
  <span class="tb-sep"></span>
  <button class="btn" id="tb-add" title="Add a node (attaches to the selected node)">${svg("plus", 15)}<span>Add</span>${svg("down", 12)}</button>
  <button class="btn" id="tb-connect" title="Connect the selected node to another node (C)">${svg("link", 15)}<span>Connect</span></button>
  <button class="btn toggle" id="tb-physics" title="Toggle live force simulation">${svg("bolt", 15)}<span>Physics</span></button>
  <button class="btn toggle" id="tb-labels" title="Toggle edge labels">${svg("doc", 15)}<span>Edge labels</span></button>
  <span class="grow"></span>
  <button class="btn uc-pill" id="tb-update" hidden></button>
  <button class="btn primary" id="tb-search" title="OSINT Search Engine (Ctrl+K)">${svg("search", 15)}<span>Search Engine</span></button>
  <button class="btn" id="tb-file" title="File">${svg("menu", 15)}<span>File</span>${svg("down", 12)}</button>
  <button class="icon-btn" id="tb-inspector" title="Toggle inspector">${svg("inspector", 17)}</button>`;

const graphHost = $("#graph-host");
const globeHost = $("#globe-host");
const graphView = new GraphView(graphHost);
const globeView = new GlobeView(globeHost);
initSidebar($("#sidebar"));
initInspector($("#inspector"));
updater.init({ cardEl: $("#update-card"), toolbarBtnEl: $("#tb-update") });

// ---- Confirm helper ------------------------------------------------------------------------------

function confirmDialog(title, message, okLabel, onOk) {
  const body = document.createElement("div");
  body.innerHTML = `<p class="muted" style="margin:0 0 16px">${esc(message)}</p><div class="btn-row"><span class="grow"></span><button class="btn" data-c="no">Cancel</button><button class="btn primary danger-fill" data-c="yes">${esc(okLabel)}</button></div>`;
  const m = modal({ title, body });
  body.addEventListener("click", (e) => {
    const b = e.target.closest("[data-c]");
    if (!b) return;
    m.close();
    if (b.dataset.c === "yes") onOk();
  });
}

// ---- Toolbar actions -----------------------------------------------------------------------------

const tbView = $("#tb-view");
const tbConnect = $("#tb-connect");
const tbPhysics = $("#tb-physics");
const tbLabels = $("#tb-labels");

tbView.addEventListener("click", (e) => {
  const b = e.target.closest("button[data-v]");
  if (b) store.setViewMode(b.dataset.v);
});

$("#tb-add").addEventListener("click", (e) => {
  dropdown(e.currentTarget, [
    { label: "New Base Target", icon: "base", run: () => store.addNode({ type: T.base, attachTo: store.selectedId }) },
    { label: "New Node Group", icon: "group", run: () => store.addNode({ type: T.group }) },
    { label: "New Picture Folder", icon: "folder", run: () => store.addNode({ type: T.folder }) },
    { divider: true },
    ...POINT_TYPES.map((t) => ({ label: `New ${t}`, icon: typeInfo(t).icon, run: () => store.addNode({ type: t }) })),
  ]);
});

tbConnect.addEventListener("click", () => {
  if (store.connectingFromId) {
    store.connectingFromId = null;
    store.notify("view");
  } else if (store.selectedId) {
    startConnect(store.selectedId);
  } else {
    toast("Select a node first, then click Connect", "err");
  }
});

tbPhysics.addEventListener("click", () => {
  store.physics = !store.physics;
  store.notify("view");
});
tbLabels.addEventListener("click", () => {
  store.edgeLabels = !store.edgeLabels;
  store.notify("view");
  graphView.dirty = true;
});
$("#tb-search").addEventListener("click", () => openSearchEngine({}));

$("#tb-file").addEventListener("click", (e) => {
  const updLabel = updater.availableUpdate
    ? `Update Available (${updater.availableUpdate.tag})…`
    : `Check for Updates… (v${updater.currentVersion})`;
  dropdown(e.currentTarget, [
    { label: "Export Investigation (.json)…", icon: "save", hint: "Ctrl+S", run: exportInvestigation },
    { label: "Import Investigation (.json)…", icon: "open", hint: "Ctrl+O", run: importInvestigation },
    { divider: true },
    { label: updLabel, icon: "refresh", run: () => updater.checkForUpdates(true) },
    { divider: true },
    {
      label: "Load Sample Investigation",
      icon: "sparkle",
      run: () => confirmDialog("Load sample investigation?", "The current investigation will be replaced. Export it first if you want to keep it.", "Load sample", () => store.loadSample()),
    },
    {
      label: "New Blank Investigation",
      icon: "newdoc",
      run: () => confirmDialog("Start a new investigation?", "The current investigation will be replaced. Export it first if you want to keep it.", "Start new", () => store.clearGraph()),
    },
  ]);
});

// panel toggles
const app = $("#app");
const FLOAT_W = 1060;
const state = { sidebar: window.innerWidth >= 1000, inspector: window.innerWidth >= FLOAT_W };
let wasFloat = window.innerWidth < FLOAT_W;
let resizeRaf = 0;

function scheduleViewResize() {
  if (resizeRaf) return;
  resizeRaf = requestAnimationFrame(() => {
    resizeRaf = 0;
    graphView.resize();
    globeView.resize();
  });
}

function applyPanels() {
  const isFloat = window.innerWidth < FLOAT_W;
  if (isFloat !== wasFloat) {
    // crossing the breakpoint: docked inspector <-> floating drawer (closed until asked for)
    state.inspector = !isFloat;
    wasFloat = isFloat;
  }
  app.classList.toggle("no-sidebar", !state.sidebar);
  app.classList.toggle("no-inspector", !state.inspector);
  app.classList.toggle("float-inspector", isFloat);
  scheduleViewResize();
}
$("#tb-sidebar").addEventListener("click", () => {
  state.sidebar = !state.sidebar;
  applyPanels();
});
$("#tb-inspector").addEventListener("click", () => {
  state.inspector = !state.inspector;
  applyPanels();
});
window.addEventListener("resize", applyPanels, { passive: true });
window.addEventListener("retehic:open-inspector", () => {
  if (!state.inspector) {
    state.inspector = true;
    applyPanels();
  }
});
applyPanels();

// ---- HUD -----------------------------------------------------------------------------------------

const legend = $("#legend");
const zoomHud = $("#zoom-hud");
const hudTop = $("#hud-top");
const hudProvider = $("#hud-provider");

legend.innerHTML = NODE_TYPES.map(
  (t) => `<button class="chip" data-type="${esc(t.key)}" style="--c:${t.color}" title="Filter by ${esc(t.key)}">${svg(t.icon, 12, t.color)}<span>${esc(t.key)}</span></button>`,
).join("");
legend.addEventListener("click", (e) => {
  const b = e.target.closest(".chip");
  if (b) store.setFilter({ typeFilter: store.typeFilter === b.dataset.type ? null : b.dataset.type });
});

zoomHud.innerHTML = `
  <button class="icon-btn small" data-z="out" title="Zoom out (−)">${svg("minus", 15)}</button>
  <span class="zpct" id="zpct">100%</span>
  <button class="icon-btn small" data-z="in" title="Zoom in (+)">${svg("plus", 15)}</button>
  <span class="vsep"></span>
  <button class="icon-btn small" data-z="reset" title="Center canvas (0)">${svg("center", 15)}</button>`;
zoomHud.addEventListener("click", (e) => {
  const b = e.target.closest("[data-z]");
  if (!b) return;
  if (b.dataset.z === "in") store.zoomIn();
  else if (b.dataset.z === "out") store.zoomOut();
  else store.resetActiveView();
});

const PROVIDERS = [
  ["globe", "3D Globe", "globe"],
  ["osm", "OpenStreetMap", "map"],
  ["satellite", "Satellite", "layers"],
];
hudProvider.innerHTML = `
  <div class="seg small" id="prov-seg">${PROVIDERS.map(([k, l, ic]) => `<button data-p="${k}">${svg(ic, 13)}<span>${l}</span></button>`).join("")}</div>
  <span class="vsep"></span>
  <button class="btn small" id="prov-place" title="Click on the map to set the selected node's coordinates">${svg("crosshair", 14)}<span>Place node</span></button>`;
hudProvider.addEventListener("click", (e) => {
  const p = e.target.closest("[data-p]");
  if (p) return store.setProvider(p.dataset.p);
  if (e.target.closest("#prov-place")) {
    if (!store.selectedId) return toast("Select a node first", "err");
    store.placingLocation = !store.placingLocation;
    store.notify("view");
  }
});

// Cached HUD element references to avoid querySelectorAll on high-frequency zoom/view events
const viewBtns = Array.from(tbView.querySelectorAll("button"));
const legendChips = Array.from(legend.querySelectorAll(".chip"));
const provBtns = Array.from(hudProvider.querySelectorAll("[data-p]"));
const elZpct = $("#zpct");
const elProvPlace = $("#prov-place");
const elProvPlaceSpan = $("#prov-place span");
let lastZpct = "";
let lastBanner = "";
let lastTitle = "";

function renderZoomPct() {
  const next = store.viewMode === "graph" ? `${Math.round(store.zoom * 100)}%` : globeView.zoomLabel();
  if (next !== lastZpct) {
    lastZpct = next;
    elZpct.textContent = next;
  }
}

function renderTitle() {
  const next = `${store.graph.title} — retehic`;
  if (next !== lastTitle) {
    lastTitle = next;
    document.title = next;
  }
}

function renderHud() {
  const isGraph = store.viewMode === "graph";
  for (let i = 0; i < viewBtns.length; i++) {
    const b = viewBtns[i];
    b.classList.toggle("on", b.dataset.v === store.viewMode);
  }
  tbPhysics.classList.toggle("on", store.physics);
  tbPhysics.hidden = !isGraph;
  tbLabels.classList.toggle("on", store.edgeLabels);
  tbLabels.hidden = !isGraph;
  tbConnect.classList.toggle("on", !!store.connectingFromId);

  const tf = store.typeFilter;
  for (let i = 0; i < legendChips.length; i++) {
    const b = legendChips[i];
    const dt = b.dataset.type;
    b.classList.toggle("on", tf === dt);
    b.classList.toggle("faded", !!tf && tf !== dt);
  }
  legend.hidden = !isGraph;
  renderZoomPct();

  hudProvider.hidden = isGraph;
  for (let i = 0; i < provBtns.length; i++) {
    const b = provBtns[i];
    b.classList.toggle("on", b.dataset.p === store.globeProvider);
  }
  elProvPlace.classList.toggle("primary", store.placingLocation);
  elProvPlaceSpan.textContent = store.placingLocation ? "Click the map…" : "Place node";

  let banner = "";
  const src = store.connectingFromId ? store.node(store.connectingFromId) : null;
  if (src) {
    banner = `<div class="banner glass warn">${svg("link", 15, "#ffd60a")}<span>Connecting from <b>${esc(src.label)}</b> — click a node to link</span><button class="btn small" id="b-cancel">Cancel</button></div>`;
  } else if (store.placingLocation) {
    const n = store.selectedNode;
    banner = `<div class="banner glass warn">${svg("crosshair", 15, "#ffd60a")}<span>Click the ${store.globeProvider === "globe" ? "globe" : "map"} to place <b>${esc(n?.label ?? "node")}</b></span><button class="btn small" id="b-cancel">Cancel</button></div>`;
  }
  if (banner !== lastBanner) {
    lastBanner = banner;
    hudTop.innerHTML = banner;
    hudTop.querySelector("#b-cancel")?.addEventListener("click", () => {
      store.connectingFromId = null;
      store.placingLocation = false;
      store.notify("view");
    });
  }

  renderTitle();
}

function applyMode() {
  const isGraph = store.viewMode === "graph";
  graphHost.style.display = isGraph ? "" : "none";
  globeHost.style.display = isGraph ? "none" : "";
  graphView.setActive(isGraph);
  globeView.setActive(!isGraph);
  if (!isGraph) globeView.applyFocus();
  stage.classList.toggle("globe-mode", !isGraph);
}

store.on((reason) => {
  if (reason === "anim") return;
  if (reason === "zoom") {
    renderZoomPct();
    return;
  }
  if (reason === "title") {
    renderTitle();
    return;
  }
  if (reason === "mode") applyMode();
  renderHud();
});
applyMode();
renderHud();

// ---- Keyboard ------------------------------------------------------------------------------------

function typing(e) {
  const t = e.target;
  return t && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.tagName === "SELECT" || t.isContentEditable);
}

window.addEventListener("keydown", (e) => {
  const mod = e.ctrlKey || e.metaKey;
  if (mod && e.key.toLowerCase() === "s") {
    e.preventDefault();
    exportInvestigation();
  } else if (mod && e.key.toLowerCase() === "o") {
    e.preventDefault();
    importInvestigation();
  } else if (mod && e.key.toLowerCase() === "k") {
    e.preventDefault();
    openSearchEngine({});
  } else if (mod && e.key.toLowerCase() === "f") {
    e.preventDefault();
    if (!state.sidebar) {
      state.sidebar = true;
      applyPanels();
    }
    $("#sb-search")?.focus();
  } else if (e.key === "Escape") {
    closeMenus();
    if (store.connectingFromId || store.placingLocation) {
      store.connectingFromId = null;
      store.placingLocation = false;
      store.notify("view");
    }
  } else if (!typing(e) && !mod && !document.querySelector(".modal-overlay")) {
    if (e.key === "Delete" && store.selectedId) {
      e.preventDefault();
      store.deleteNode(store.selectedId);
    } else if (e.key === "+" || e.key === "=") {
      store.zoomIn();
    } else if (e.key === "-" || e.key === "_") {
      store.zoomOut();
    } else if (e.key === "0") {
      store.resetActiveView();
    } else if (e.key.toLowerCase() === "g") {
      store.setViewMode(store.viewMode === "graph" ? "globe" : "graph");
    } else if (e.key.toLowerCase() === "c" && store.selectedId) {
      startConnect(store.selectedId);
    }
  }
});

// Block the browser's own context menu everywhere except text fields.
window.addEventListener("contextmenu", (e) => {
  if (!typing(e)) e.preventDefault();
});

// Test / debugging hook (harmless in production).
window.retehic = { store, graphView, globeView, updater };
