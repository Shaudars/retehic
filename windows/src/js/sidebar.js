// Left directory: counters, search/filters/sort, grouped node list.

import { store } from "./store.js";
import { NODE_TYPES, T, typeInfo, hasExplicitCoordinates } from "./model.js";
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

  title.addEventListener("input", () => {
    store.graph.title = title.value;
    store.notify("title");
  });
  search.addEventListener("input", () => store.setFilter({ searchText: search.value }));
  clear.addEventListener("click", () => {
    search.value = "";
    store.setFilter({ searchText: "" });
  });
  geo.addEventListener("click", () => store.setFilter({ onlyGeotagged: !store.onlyGeotagged }));
  sort.addEventListener("change", () => store.setFilter({ sortOrder: sort.value }));
  root.querySelector("#sb-open-search").addEventListener("click", () => openSearchEngine({}));

  typeSel.addEventListener("change", () => store.setFilter({ typeFilter: typeSel.value || null }));

  function nodeRow(n) {
    const info = typeInfo(n.type);
    const edgeCount = store.connectedEdges(n.id).length;
    const bits = [];
    if (n.groupedNodes.length) bits.push(`${n.groupedNodes.length} nodes`);
    if (n.pictures.length) bits.push(`${n.pictures.length} pics`);
    if (n.locationName) bits.push(n.locationName);
    else if (n.subtitle) bits.push(n.subtitle);
    const geoTag = hasExplicitCoordinates(n) ? `<span class="geo-dot" title="Geotagged">${svg("globe", 11, "#40d9e0")}</span>` : "";
    return `<div class="row${store.selectedId === n.id ? " sel" : ""}" data-id="${n.id}" style="--c:${info.color}">
      <span class="row-ico">${svg(info.icon, 14, "#fff", 2)}</span>
      <span class="row-main"><span class="row-title">${esc(n.label)}</span><span class="row-sub">${esc(bits.join(" • "))}</span></span>
      ${geoTag}<span class="row-count" title="${edgeCount} connection${edgeCount === 1 ? "" : "s"}">${edgeCount}</span>
    </div>`;
  }

  function renderList() {
    const all = store.graph.nodes;
    const matched = all.filter((n) => store.matchesFilter(n));
    let out = "";
    if (store.sortOrder === "category") {
      for (const t of NODE_TYPES) {
        const group = matched.filter((n) => n.type === t.key);
        if (!group.length) continue;
        const closed = collapsed.has(t.key);
        out += `<div class="sec" data-sec="${esc(t.key)}" style="--c:${t.color}">
          <button class="sec-head">${svg(closed ? "chevron" : "down", 12)}<span class="sec-ico">${svg(t.icon, 13, t.color)}</span><span>${esc(t.key)} (${group.length})</span></button>
          ${closed ? "" : group.map(nodeRow).join("")}
        </div>`;
      }
    } else {
      out = store.sortedNodes(matched).map(nodeRow).join("");
    }
    if (!matched.length) {
      out = `<div class="empty-list">${svg("search", 22)}<div>No nodes match the current filters.</div></div>`;
    }
    list.innerHTML = out;
  }

  function renderStatic() {
    if (document.activeElement !== title) title.value = store.graph.title;
    counts.innerHTML = `<span>${store.graph.nodes.length} nodes</span><span>•</span><span>${store.graph.edges.length} links</span><span>•</span><span class="cy">${store.geotaggedCount} geotagged</span>`;
    clear.hidden = !store.searchText;
    geo.classList.toggle("on", store.onlyGeotagged);
    sort.value = store.sortOrder;
    typeSel.value = store.typeFilter || "";
    const filtering = store.searchText || store.typeFilter || store.onlyGeotagged;
    footMeta.innerHTML = filtering
      ? `<button class="link-btn" id="sb-reset">Reset Filters</button>`
      : `<span>${store.graph.nodes.length} nodes • ${store.graph.edges.length} links</span>`;
    footMeta.querySelector("#sb-reset")?.addEventListener("click", () => {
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
    showMenu(e.clientX, e.clientY, sidebarMenu(store.node(row.dataset.id)));
  });

  const refresh = debounce(() => {
    renderStatic();
    renderList();
  }, 16);

  store.on((reason) => {
    if (reason === "physics" || reason === "zoom" || reason === "globe-focus" || reason === "globe-zoom-in" || reason === "globe-zoom-out") return;
    if (reason === "select") {
      renderList();
      list.querySelector(".row.sel")?.scrollIntoView({ block: "nearest" });
      return;
    }
    refresh();
  });
  renderStatic();
  renderList();
}
