// Left directory: counters, search/filters/sort, grouped node list.

import { store } from "./store.js";
import { NODE_TYPES, typeInfo } from "./model.js";
import { svg } from "./icons.js";
import { esc, debounce } from "./util.js";
import { showMenu } from "./ui.js";
import { startConnect } from "./graphview.js";
import { openSearchEngine } from "./search.js";

const SORTS = [
  ["category", "Category", "layers"],
  ["alphabetical", "Name (A–Z)", "doc"],
  ["connections", "Most Linked", "graph"],
  ["geotagged", "Geotagged First", "globe"],
];

const collapsed = new Set();

export function sidebarMenu(node) {
  return [
    {
      label: "Center on Graph Canvas",
      icon: "center",
      run: () => {
        store.setViewMode("graph");
        store.focusOnNode(node.id);
      },
    },
    {
      label: "Fly to Node on Globe / Map",
      icon: "globe",
      run: () => {
        store.setViewMode("globe");
        store.focusOnNode(node.id, false);
      },
    },
    { label: "Investigate in OSINT Search Engine…", icon: "search", run: () => openSearchEngine({ query: node.label }) },
    { label: "Connect to Another Node…", icon: "link", run: () => startConnect(node.id) },
    { divider: true },
    { label: "Delete Node", icon: "trash", danger: true, run: () => store.deleteNode(node.id) },
  ];
}

export function initSidebar(root) {
  root.innerHTML = `
    <div class="sb-head">
      <div class="sb-brand">RETEHIC • DIRECTORY</div>
      <input id="sb-title" class="sb-title" spellcheck="false" aria-label="Investigation title" />
      <div class="sb-counts" id="sb-counts"></div>
    </div>
    <div class="sb-tools">
      <div class="search-field">${svg("search", 14)}<input id="sb-search" placeholder="Search labels, notes, metadata…" spellcheck="false" /><button id="sb-clear" class="icon-btn small" hidden aria-label="Clear search">${svg("x", 12)}</button></div>
      <div class="sb-row">
        <button id="sb-geo" class="chip-btn" title="Show only nodes with explicit coordinates">${svg("globe", 13)}<span>Geotagged</span></button>
        <select id="sb-sort" aria-label="Sort order">${SORTS.map(([v, l]) => `<option value="${v}">${l}</option>`).join("")}</select>
      </div>
      <select id="sb-type" aria-label="Filter by node type"><option value="">All node types</option>${NODE_TYPES.map((t) => `<option value="${esc(t.key)}">${esc(t.key)}</option>`).join("")}</select>
    </div>
    <div class="sb-list" id="sb-list"></div>
    <div class="sb-foot">
      <button id="sb-open-search" class="btn primary block">${svg("search", 14)}<span>OSINT Search</span></button>
      <div class="sb-foot-meta" id="sb-foot-meta"></div>
    </div>`;

  const title = root.querySelector("#sb-title");
  const counts = root.querySelector("#sb-counts");
  const search = root.querySelector("#sb-search");
  const clear = root.querySelector("#sb-clear");
  const geo = root.querySelector("#sb-geo");
  const sort = root.querySelector("#sb-sort");
  const typeSel = root.querySelector("#sb-type");
  const list = root.querySelector("#sb-list");
  const footMeta = root.querySelector("#sb-foot-meta");

  let rowById = new Map();
  let activeRow = null;
  let refreshRaf = 0;

  const applySearch = debounce((val) => {
    store.setFilter({ searchText: val });
  }, 50);

  title.addEventListener("input", () => {
    store.graph.title = title.value;
    store.notify("title");
  });
  search.addEventListener("input", () => {
    clear.hidden = !search.value;
    applySearch(search.value);
  });
  search.addEventListener("keydown", (e) => {
    if (e.key === "Enter") applySearch.flush();
  });
  clear.addEventListener("click", () => {
    applySearch.cancel();
    search.value = "";
    clear.hidden = true;
    store.setFilter({ searchText: "" });
  });
  geo.addEventListener("click", () => store.setFilter({ onlyGeotagged: !store.onlyGeotagged }));
  sort.addEventListener("change", () => store.setFilter({ sortOrder: sort.value }));
  root.querySelector("#sb-open-search").addEventListener("click", () => openSearchEngine({}));
  typeSel.addEventListener("change", () => store.setFilter({ typeFilter: typeSel.value || null }));

  const geoBadgeHtml = `<span class="geo-dot" title="Geotagged">${svg("globe", 11, "#40d9e0")}</span>`;

  function nodeRow(n) {
    const info = typeInfo(n.type);
    const edgeCount = store.degree(n.id);
    const bits = [];
    if (n.groupedNodes.length) bits.push(`${n.groupedNodes.length} nodes`);
    if (n.pictures.length) bits.push(`${n.pictures.length} pics`);
    if (n.locationName) bits.push(n.locationName);
    else if (n.subtitle) bits.push(n.subtitle);
    const geoTag = store.hasExplicitCoords(n) ? geoBadgeHtml : "";
    return `<div class="row${store.selectedId === n.id ? " sel" : ""}" data-id="${n.id}" style="--c:${info.color}">
      <span class="row-ico">${svg(info.icon, 14, "#fff", 2)}</span>
      <span class="row-main"><span class="row-title">${esc(n.label)}</span><span class="row-sub">${esc(bits.join(" • "))}</span></span>
      ${geoTag}<span class="row-count" title="${edgeCount} connection${edgeCount === 1 ? "" : "s"}">${edgeCount}</span>
    </div>`;
  }

  function indexRows() {
    rowById.clear();
    activeRow = null;
    const rows = list.querySelectorAll(".row");
    const selId = store.selectedId;
    for (let i = 0; i < rows.length; i++) {
      const r = rows[i];
      const id = r.dataset.id;
      rowById.set(id, r);
      if (id === selId) activeRow = r;
    }
  }

  function updateSelectionInPlace() {
    if (activeRow) {
      activeRow.classList.remove("sel");
      activeRow = null;
    }
    const next = store.selectedId ? rowById.get(store.selectedId) || null : null;
    if (next) {
      next.classList.add("sel");
      activeRow = next;
      next.scrollIntoView({ block: "nearest" });
    }
  }

  function renderList() {
    const all = store.graph.nodes;
    const hasFilter = store.hasActiveFilter;
    const matched = hasFilter ? all.filter((n) => store.matchesFilter(n)) : all;
    let out = "";
    if (!matched.length) {
      out = `<div class="empty-list">${svg("search", 22)}<div>No nodes match the current filters.</div></div>`;
    } else if (store.sortOrder === "category") {
      // Single-pass bucket by node type instead of 9 repeated filter scans
      const buckets = new Map();
      for (let i = 0; i < matched.length; i++) {
        const n = matched[i];
        let b = buckets.get(n.type);
        if (!b) {
          b = [];
          buckets.set(n.type, b);
        }
        b.push(n);
      }
      for (let i = 0; i < NODE_TYPES.length; i++) {
        const t = NODE_TYPES[i];
        const group = buckets.get(t.key);
        if (!group || !group.length) continue;
        const closed = collapsed.has(t.key);
        out += `<div class="sec" data-sec="${esc(t.key)}" style="--c:${t.color}">
          <button class="sec-head">${svg(closed ? "chevron" : "down", 12)}<span class="sec-ico">${svg(t.icon, 13, t.color)}</span><span>${esc(t.key)} (${group.length})</span></button>
          ${closed ? "" : group.map(nodeRow).join("")}
        </div>`;
      }
    } else {
      out = store.sortedNodes(matched).map(nodeRow).join("");
    }
    list.innerHTML = out;
    indexRows();
  }

  function renderStatic() {
    if (document.activeElement !== title && title.value !== store.graph.title) {
      title.value = store.graph.title;
    }
    if (document.activeElement !== search && search.value !== store.searchText) {
      search.value = store.searchText;
    }
    const nLen = store.graph.nodes.length;
    const eLen = store.graph.edges.length;
    counts.innerHTML = `<span>${nLen} nodes</span><span>•</span><span>${eLen} links</span><span>•</span><span class="cy">${store.geotaggedCount} geotagged</span>`;
    clear.hidden = !store.searchText;
    geo.classList.toggle("on", store.onlyGeotagged);
    if (sort.value !== store.sortOrder) sort.value = store.sortOrder;
    const nextType = store.typeFilter || "";
    if (typeSel.value !== nextType) typeSel.value = nextType;
    const filtering = store.searchText || store.typeFilter || store.onlyGeotagged;
    footMeta.innerHTML = filtering
      ? `<button class="link-btn" id="sb-reset">Reset Filters</button>`
      : `<span>${nLen} nodes • ${eLen} links</span>`;
    footMeta.querySelector("#sb-reset")?.addEventListener("click", () => {
      applySearch.cancel();
      search.value = "";
      store.setFilter({ searchText: "", typeFilter: null, onlyGeotagged: false });
    });
  }

  list.addEventListener("click", (e) => {
    const head = e.target.closest(".sec-head");
    if (head) {
      const key = head.parentElement.dataset.sec;
      if (collapsed.has(key)) collapsed.delete(key);
      else collapsed.add(key);
      renderList();
      return;
    }
    const row = e.target.closest(".row");
    if (row) store.select(row.dataset.id);
  });
  list.addEventListener("dblclick", (e) => {
    const row = e.target.closest(".row");
    if (row) store.focusOnNode(row.dataset.id);
  });
  list.addEventListener("contextmenu", (e) => {
    const row = e.target.closest(".row");
    if (!row) return;
    e.preventDefault();
    store.select(row.dataset.id);
    const target = store.node(row.dataset.id);
    if (target) showMenu(e.clientX, e.clientY, sidebarMenu(target));
  });

  function scheduleRefresh() {
    if (refreshRaf) return;
    refreshRaf = requestAnimationFrame(() => {
      refreshRaf = 0;
      renderStatic();
      renderList();
    });
  }

  store.on((reason) => {
    switch (reason) {
      case "select":
        if (refreshRaf) {
          cancelAnimationFrame(refreshRaf);
          refreshRaf = 0;
          renderStatic();
          renderList();
        } else {
          updateSelectionInPlace();
        }
        return;
      case "title":
        if (document.activeElement !== title && title.value !== store.graph.title) {
          title.value = store.graph.title;
        }
        return;
      case "structure":
      case "props":
      case "filters":
        scheduleRefresh();
        return;
      default:
        // Ignore physics, zoom, anim, view, mode, provider, globe-focus, hover
        return;
    }
  });
  renderStatic();
  renderList();
}
