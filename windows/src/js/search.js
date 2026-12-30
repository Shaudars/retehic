// OSINT Search Engine window: recon & dork matrix, graph correlation, connector slots.

import { store } from "./store.js";
import { T, typeInfo, lookupKnownPlace, parseCoordinatePair, makeMeta } from "./model.js";
import { esc, debounce } from "./util.js";
import { svg } from "./icons.js";
import { modal } from "./ui.js";
import { openExternal, copyText } from "./io.js";

const ENTITY_TYPES = [
  { key: "Username / Handle", icon: "at", node: T.account },
  { key: "Email Address", icon: "mail", node: T.account },
  { key: "Domain / Host", icon: "server", node: T.account },
  { key: "Person / Real Name", icon: "user", node: T.person },
  { key: "Location / Coordinates", icon: "globe", node: T.place },
  { key: "General Dork", icon: "code", node: T.custom },
];

const CATEGORIES = [
  { key: "All Sources", icon: "layers" },
  { key: "Identity & Social", icon: "user" },
  { key: "Domains & Infra", icon: "server" },
  { key: "Code & Leaks", icon: "code" },
  { key: "Geolocation & Maps", icon: "map" },
];

const TABS = [
  { key: "recon", label: "OSINT Recon & Dorks", icon: "search" },
  { key: "correlation", label: "Graph Correlation", icon: "graph" },
  { key: "connectors", label: "Engine Connectors (Prep)", icon: "layers" },
];

const state = {
  query: "",
  entity: ENTITY_TYPES[0].key,
  category: "All Sources",
  tab: "recon",
  recent: ["zc-dev99", "zc99@proton.me", "Alex V. Mercer", "56.9496, 24.1052"],
  connectors: [
    { name: "GitHub Public Recon API", category: "Code & Commits", endpoint: "https://api.github.com/search/users?q={query}", needsKey: false, on: true, note: "Optional PAT for higher rate limit" },
    { name: "CRT.sh Certificate Transparency", category: "Domains & Subdomains", endpoint: "https://crt.sh/?q={query}&output=json", needsKey: false, on: true, note: "No API Key Required (Open)" },
    { name: "OpenStreetMap Nominatim Geocoder", category: "Geolocation", endpoint: "https://nominatim.openstreetmap.org/search?format=json&q={query}", needsKey: false, on: true, note: "No API Key Required (Open-Source)" },
    { name: "PGP OpenPGP Keyserver", category: "Identity & Keys", endpoint: "https://keys.openpgp.org/vks/v1/by-email/{query}", needsKey: false, on: true, note: "No API Key Required" },
    { name: "Shodan Host & Banner Index", category: "Infrastructure", endpoint: "https://api.shodan.io/shodan/host/search?query={query}", needsKey: true, on: false, note: "SHODAN_API_KEY (Prepared Slot)" },
    { name: "Hunter / Breach Intelligence", category: "Email & Domain OSINT", endpoint: "https://api.hunter.io/v2/domain-search?domain={query}", needsKey: true, on: false, note: "HUNTER_API_KEY (Prepared Slot)" },
  ],
};

let current = null; // { modal, render }

export function recordQuery(q) {
  const t = q.trim();
  if (!t) return;
  state.recent = [t, ...state.recent.filter((r) => r.toLowerCase() !== t.toLowerCase())].slice(0, 10);
}

export function buildProviderCards(raw) {
  const enc = encodeURIComponent(raw);
  return [
    { name: "GitHub User & Commit Recon", subtitle: "Repositories, commits, SSH/PGP keys", category: "Code & Leaks", icon: "code", color: "#0a84ff", dork: `site:github.com "${raw}" OR author:${raw}`, url: `https://github.com/search?q=${enc}&type=users`, node: T.account },
    { name: "X / Social Handle Footprint", subtitle: "Public profile mentions & handle cross-check", category: "Identity & Social", icon: "at", color: "#bf5af2", dork: `"${raw}" (site:x.com OR site:twitter.com OR site:reddit.com)`, url: `https://duckduckgo.com/?q=%22${enc}%22+(site%3Ax.com+OR+site%3Areddit.com)`, node: T.account },
    { name: "CRT.sh Certificate Transparency", subtitle: "SSL/TLS certificates & subdomain discovery", category: "Domains & Infra", icon: "lock", color: "#30d158", dork: `https://crt.sh/?q=%25.${raw}`, url: `https://crt.sh/?q=${enc}`, node: T.account },
    { name: "OpenPGP Keyserver Lookup", subtitle: "Cryptographic identity & email verification", category: "Identity & Social", icon: "key", color: "#ff9f0a", dork: `keys.openpgp.org/search?q=${raw}`, url: `https://keys.openpgp.org/search?q=${enc}`, node: T.account },
    { name: "Wayback Machine Historical Archive", subtitle: "Archived web captures & historical WHOIS pages", category: "Domains & Infra", icon: "clock", color: "#40c8e0", dork: `web.archive.org/web/*/${raw}`, url: `https://web.archive.org/web/*/${enc}`, node: T.event },
    { name: "Google / DuckDuckGo OSINT Dork", subtitle: "Document metadata, pastes, & public directories", category: "Code & Leaks", icon: "doc", color: "#ff375f", dork: `"${raw}" (ext:pdf OR ext:txt OR ext:json OR site:pastebin.com)`, url: `https://duckduckgo.com/?q=%22${enc}%22+(filetype%3Apdf+OR+site%3Apastebin.com)`, node: T.custom },
    { name: "OpenStreetMap / Nominatim Geo Search", subtitle: "Open-source global street & landmark lookup", category: "Geolocation & Maps", icon: "globe", color: "#63e6e2", dork: `nominatim.openstreetmap.org/ui/search.html?q=${raw}`, url: `https://www.openstreetmap.org/search?query=${enc}`, node: T.place },
    { name: "Google Maps Satellite & Street Recon", subtitle: "Satellite imagery & street-view verification", category: "Geolocation & Maps", icon: "map", color: "#ffd60a", dork: `google.com/maps/search/?api=1&query=${raw}`, url: `https://www.google.com/maps/search/?api=1&query=${enc}`, node: T.place },
  ];
}

export function openSearchEngine({ query, tab } = {}) {
  if (query) {
    state.query = query;
    recordQuery(query);
  } else if (!state.query && store.selectedNode) {
    state.query = store.selectedNode.label;
  }
  if (tab) state.tab = tab;

  if (current) {
    current.render();
    return;
  }

  const root = document.createElement("div");
  root.className = "se";
  let debouncedInput = null;
  const m = modal({
    title: "retehic — OSINT Search Engine",
    body: root,
    wide: true,
    onClose: () => {
      debouncedInput?.cancel();
      current = null;
    },
  });
  m.el.querySelector(".modal").classList.add("xl");

  let banner = null;
  let bannerTimer = null;
  const showBanner = (text) => {
    banner = text;
    clearTimeout(bannerTimer);
    bannerTimer = setTimeout(() => {
      banner = null;
      renderBanner();
    }, 2500);
    renderBanner();
  };

  root.innerHTML = `
    <aside class="se-side">
      <div class="se-side-head">
        <div class="sb-brand">${svg("search", 12, "#40d9e0")} RETEHIC • SEARCH ENGINE</div>
        <div class="se-h">OSINT Recon &amp; Discovery</div>
        <div class="se-linked" id="se-linked"></div>
      </div>
      <div class="se-side-scroll" id="se-side"></div>
      <div class="se-ready" id="se-ready"></div>
    </aside>
    <section class="se-main">
      <div class="se-top">
        <div class="se-bar">
          <select id="se-entity" aria-label="Target type">${ENTITY_TYPES.map((t) => `<option>${esc(t.key)}</option>`).join("")}</select>
          <div class="se-input">${svg("search", 15, "#40d9e0")}<input id="se-q" spellcheck="false" placeholder="Enter handle, email, domain, name, or coordinates…" /><button id="se-clear" class="icon-btn small" aria-label="Clear" hidden>${svg("x", 12)}</button></div>
          <button id="se-run" class="btn primary">${svg("bolt", 14)}<span>Run Recon</span></button>
          <button id="se-sel" class="btn" title="Populate query from selected graph node"></button>
        </div>
        <div class="se-target" id="se-target"></div>
      </div>
      <div class="se-banner" id="se-banner" hidden></div>
      <div class="se-work" id="se-work"></div>
    </section>`;

  const q = root.querySelector("#se-q");
  const entity = root.querySelector("#se-entity");
  const clearBtn = root.querySelector("#se-clear");
  const selBtn = root.querySelector("#se-sel");

  function renderBanner() {
    const b = root.querySelector("#se-banner");
    b.hidden = !banner;
    b.innerHTML = banner ? `${svg("check", 14, "#30d158")}<span>${esc(banner)}</span>` : "";
  }

  function renderSide() {
    root.querySelector("#se-linked").textContent = `Linked to: ${store.graph.title}`;
    root.querySelector("#se-side").innerHTML = `
      <div class="se-sec">Workspace Mode</div>
      ${TABS.map((t) => `<button class="se-nav${state.tab === t.key ? " on" : ""}" data-tab="${t.key}">${svg(t.icon, 15, state.tab === t.key ? "#40d9e0" : "currentColor")}<span>${esc(t.label)}</span></button>`).join("")}
      <div class="se-sec">Source Categories</div>
      ${CATEGORIES.map((c) => `<button class="se-nav${state.category === c.key && state.tab === "recon" ? " on" : ""}" data-cat="${esc(c.key)}">${svg(c.icon, 15)}<span>${esc(c.key)}</span></button>`).join("")}
      ${
        state.recent.length
          ? `<div class="se-sec">Recent Queries</div>${state.recent.map((r) => `<button class="se-recent" data-q="${esc(r)}">${svg("clock", 12)}<span>${esc(r)}</span></button>`).join("")}`
          : ""
      }`;
    root.querySelector("#se-ready").innerHTML = `<span class="dot"></span>Engine Ready • ${state.connectors.filter((c) => c.on).length} Active Modules`;
  }

  function renderHeader() {
    if (document.activeElement !== q) q.value = state.query;
    entity.value = state.entity;
    clearBtn.hidden = !state.query;
    const sel = store.selectedNode;
    selBtn.hidden = !sel;
    selBtn.innerHTML = sel ? `${svg("focus", 14)}<span>Use Selected Node</span>` : "";
    const trimmed = state.query.trim();
    const tgt = root.querySelector("#se-target");
    tgt.innerHTML = trimmed
      ? `<span class="se-lbl">Target:</span><span class="se-pill">${esc(trimmed)}</span><span class="grow"></span><button class="btn small" id="se-add">${svg("plus", 13)}<span>Add Target to Graph</span></button>`
      : "";
    tgt.querySelector("#se-add")?.addEventListener("click", () => {
      const et = ENTITY_TYPES.find((t) => t.key === state.entity);
      const node = store.addNode({
        type: et.node,
        label: trimmed,
        subtitle: `OSINT Search Target (${state.entity})`,
        notes: "Created from retehic OSINT Search Engine window.",
        metadata: [makeMeta("Search Type", state.entity)],
        attachTo: store.selectedId,
        relationship: "discovered via search",
      });
      const known = lookupKnownPlace(trimmed);
      const parsed = parseCoordinatePair(trimmed);
      if (known) store.setNodeLocation(node.id, known.lat, known.lon, known.name);
      else if (parsed) store.setNodeLocation(node.id, parsed.lat, parsed.lon, trimmed);
      showBanner(`Added “${trimmed}” to Investigation Graph`);
    });
  }

  function renderWork() {
    const work = root.querySelector("#se-work");
    const query = state.query.trim();
    work.onchange = null;
    if (state.tab === "recon") {
      const effective = query || "zerocool";
      const cards = buildProviderCards(effective).filter((c) => state.category === "All Sources" || c.category === state.category);
      work.innerHTML = `<div class="se-pad">
        <h4>Prepared OSINT Search Providers &amp; Dorks (${cards.length})</h4>
        <p class="muted">Launch targeted queries in your browser or ingest findings directly as nodes into the active investigation graph.</p>
        <div class="se-grid">${cards
          .map(
            (c, i) => `<div class="pcard" style="--c:${c.color}">
              <div class="pcard-head"><span class="pcard-ico">${svg(c.icon, 17, c.color)}</span><div class="pcard-t"><b>${esc(c.name)}</b><small>${esc(c.subtitle)}</small></div><span class="tag">${esc(c.category)}</span></div>
              <code class="dork">${esc(c.dork)}</code>
              <div class="pcard-actions">
                <button class="btn primary small" data-act="launch" data-i="${i}">${svg("external", 13)}<span>Launch Search</span></button>
                <button class="btn small" data-act="copy" data-i="${i}">${svg("copy", 13)}<span>Copy Dork</span></button>
                <span class="grow"></span>
                <button class="btn small" data-act="add" data-i="${i}">${svg("plus", 13)}<span>Graph Node</span></button>
              </div></div>`,
          )
          .join("")}</div></div>`;
      work.onclick = (e) => {
        const b = e.target.closest("button[data-act]");
        if (!b) return;
        const c = cards[Number(b.dataset.i)];
        if (b.dataset.act === "launch") {
          recordQuery(effective);
          renderSide();
          openExternal(c.url);
        } else if (b.dataset.act === "copy") {
          copyText(c.dork).then(() => showBanner(`Copied query dork for ${c.name}`));
        } else if (b.dataset.act === "add") {
          const node = store.addNode({
            type: c.node,
            label: `${effective} (${c.name})`,
            subtitle: c.subtitle,
            notes: `Generated via ${c.name}\nQuery: ${c.dork}\nURL: ${c.url}`,
            metadata: [makeMeta("Source Engine", c.name), makeMeta("Query", effective), makeMeta("URL", c.url)],
            attachTo: store.selectedId,
            relationship: c.name.toLowerCase(),
          });
          const known = lookupKnownPlace(effective);
          if (known) store.setNodeLocation(node.id, known.lat, known.lon, known.name);
          showBanner(`Added “${node.label}” node to Graph`);
        }
      };
    } else if (state.tab === "correlation") {
      const ql = query.toLowerCase();
      const matches = !ql
        ? store.graph.nodes
        : store.graph.nodes.filter((n) => {
            if (!ql.includes("\0") && store._nodeSearchBlob(n).includes(ql)) return true;
            const has = (s) => String(s).toLowerCase().includes(ql);
            return (
              has(n.label) ||
              has(n.subtitle) ||
              has(n.locationName) ||
              has(n.notes) ||
              n.metadata.some((m) => has(m.key) || has(m.value)) ||
              n.groupedNodes.some((g) => has(g.label) || has(g.subtitle) || has(g.notes))
            );
          });
      const globeSvg = svg("globe", 11, "#40d9e0");
      const graphSvg = svg("graph", 13);
      const flySvg = svg("globe", 13);
      work.innerHTML = `<div class="se-pad">
        <h4>Active Graph Correlation (${matches.length} matching nodes)</h4>
        <p class="muted">Cross-reference your search query against existing nodes, metadata attributes, notes, and geotagged locations in the open investigation.</p>
        ${matches
          .map((n) => {
            const info = typeInfo(n.type);
            const loc = store.resolvedLocation(n);
            const deg = store.degree(n.id);
            return `<div class="corr" style="--c:${info.color}">
              <span class="corr-ico">${svg(info.icon, 18, info.color)}</span>
              <div class="corr-main"><div><b>${esc(n.label)}</b><span class="tag" style="--c:${info.color}">${esc(n.type)}</span></div>
              <div class="muted clamp2">${esc(n.notes || n.subtitle)}</div>
              <div class="corr-meta"><span class="cy">${globeSvg} ${esc(loc.locationLabel)}</span><span class="muted">• ${deg} connections</span></div></div>
              <button class="btn small" data-act="focus" data-id="${n.id}">${graphSvg}<span>Focus on Graph</span></button>
              <button class="btn primary small" data-act="fly" data-id="${n.id}">${flySvg}<span>Fly on Globe</span></button></div>`;
          })
          .join("")}</div>`;
      work.onclick = (e) => {
        const b = e.target.closest("button[data-act]");
        if (!b) return;
        m.close();
        if (b.dataset.act === "focus") {
          store.setViewMode("graph");
          store.focusOnNode(b.dataset.id);
        } else {
          store.setViewMode("globe");
          store.focusOnNode(b.dataset.id, true);
        }
      };
    } else {
      work.innerHTML = `<div class="se-pad">
        <h4>Search Engine Connector Pipeline (Prepared Architecture)</h4>
        <p class="muted">Configure open-source OSINT endpoints and optional API keys for automated entity enrichment.</p>
        ${state.connectors
          .map(
            (c, i) => `<div class="conn"><label class="switch"><input type="checkbox" data-i="${i}" ${c.on ? "checked" : ""}/><span></span></label>
              <div class="conn-main"><div><b>${esc(c.name)}</b><span class="tag cy">${esc(c.category)}</span></div><code class="muted">${esc(c.endpoint)}</code></div>
              <span class="key ${c.needsKey ? "warn" : "ok"}">${esc(c.note)}</span></div>`,
          )
          .join("")}</div>`;
      work.onclick = null;
      work.onchange = (e) => {
        const cb = e.target.closest("input[type=checkbox][data-i]");
        if (!cb) return;
        state.connectors[Number(cb.dataset.i)].on = cb.checked;
        renderSide();
      };
    }
  }

  function render() {
    debouncedInput?.cancel();
    renderSide();
    renderHeader();
    renderWork();
    renderBanner();
  }

  debouncedInput = debounce(() => {
    renderHeader();
    renderWork();
  }, 55);

  root.querySelector("#se-side").addEventListener("click", (e) => {
    const tab = e.target.closest("[data-tab]");
    const cat = e.target.closest("[data-cat]");
    const rec = e.target.closest("[data-q]");
    if (tab) state.tab = tab.dataset.tab;
    else if (cat) {
      state.category = cat.dataset.cat;
      state.tab = "recon";
    } else if (rec) {
      state.query = rec.dataset.q;
    } else return;
    render();
  });
  q.addEventListener("input", () => {
    state.query = q.value;
    clearBtn.hidden = !state.query;
    debouncedInput();
  });
  q.addEventListener("keydown", (e) => {
    if (e.key === "Enter") {
      debouncedInput.flush();
      recordQuery(state.query);
      renderSide();
    }
  });
  entity.addEventListener("change", () => (state.entity = entity.value));
  clearBtn.addEventListener("click", () => {
    debouncedInput.cancel();
    state.query = "";
    q.value = "";
    renderHeader();
    renderWork();
    q.focus();
  });
  root.querySelector("#se-run").addEventListener("click", () => {
    debouncedInput.cancel();
    recordQuery(state.query);
    state.tab = "recon";
    render();
  });
  selBtn.addEventListener("click", () => {
    const sel = store.selectedNode;
    if (!sel) return;
    debouncedInput.cancel();
    state.query = sel.label;
    recordQuery(sel.label);
    render();
  });

  current = { modal: m, render };
  render();
  setTimeout(() => q.focus(), 30);
}
