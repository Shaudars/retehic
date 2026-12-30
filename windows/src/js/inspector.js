// Right inspector: profile editor for the selected node.

import { store } from "./store.js";
import { NODE_TYPES, T, POINT_TYPES, typeInfo, isGroupContainer, makeMeta } from "./model.js";
import { svg } from "./icons.js";
import { esc, fmtCoordNS, debounce } from "./util.js";
import { dropdown, modal, showMenu } from "./ui.js";
import { pickAndAddPictures, addPictureFiles, openExternal } from "./io.js";
import { pictureSrc, startConnect } from "./graphview.js";
import { openSearchEngine } from "./search.js";

export function initInspector(root) {
  let lastScroll = 0;
  let renderedNodeId = null;

  const notifyPropsDebounced = debounce(() => {
    store.notify("props");
  }, 45);

  function syncPlaceButton() {
    const placeBtn = root.querySelector('[data-a="place"]');
    if (!placeBtn) return;
    placeBtn.classList.toggle("primary", store.placingLocation);
    const span = placeBtn.querySelector("span");
    if (span) span.textContent = store.placingLocation ? "Click the map…" : "Place on Map";
  }

  function syncLocationStatus(node) {
    const stateEl = root.querySelector(".loc-state");
    if (!stateEl) return;
    const exact = store.hasExplicitCoords(node);
    const loc = store.resolvedLocation(node);
    stateEl.className = `loc-state ${exact ? "ok" : "est"}`;
    stateEl.innerHTML = exact
      ? `${svg("check", 12, "#30d158")}<span>Geotagged — ${esc(fmtCoordNS(loc.latitude, loc.longitude))}</span>`
      : `<span>Not geotagged — shown as a cluster estimate on the globe.</span>`;
    const clearBtn = root.querySelector('[data-a="clearloc"]');
    if (clearBtn) clearBtn.disabled = node.latitude == null && node.longitude == null && !node.locationName;
  }

  function render() {
    notifyPropsDebounced.flush();
    const scroller = root.querySelector(".insp-scroll");
    const node = store.selectedNode;
    if (scroller && node?.id === renderedNodeId) {
      lastScroll = scroller.scrollTop;
    } else {
      lastScroll = 0;
    }
    renderedNodeId = node?.id ?? null;

    if (!node) {
      root.innerHTML = `<div class="insp-empty">${svg("focus", 34)}<h3>No Node Selected</h3><p>Select a Base, Group, Folder, or Point node on the canvas to inspect its profile pictures, combined nodes, metadata, and connections.</p></div>`;
      return;
    }
    const info = typeInfo(node.type);
    const edges = store.connectedEdges(node.id);
    const loc = store.resolvedLocation(node);

    root.innerHTML = `
      <div class="insp-head" style="--c:${info.color}">
        <div class="insp-badge">${svg(info.icon, 22, "#fff", 2)}</div>
        <div class="insp-title"><div class="insp-name">${esc(node.label)}</div><div class="insp-type">${esc(node.type)}${node.subtitle ? ` • ${esc(node.subtitle)}` : ""}</div></div>
      </div>
      <div class="insp-actions">
        <button class="icon-btn" data-a="center" title="Center on graph canvas">${svg("center", 16)}</button>
        <button class="icon-btn" data-a="fly" title="Fly to node on globe / map">${svg("globe", 16)}</button>
        <button class="icon-btn" data-a="search" title="Investigate in OSINT Search Engine">${svg("search", 16)}</button>
        <button class="icon-btn" data-a="connect" title="Connect to another node">${svg("link", 16)}</button>
        <button class="icon-btn${node.isPinned ? " on" : ""}" data-a="pin" title="${node.isPinned ? "Unpin position" : "Pin position"}">${svg(node.isPinned ? "pinoff" : "pin", 16)}</button>
        <span class="grow"></span>
        <button class="icon-btn danger" data-a="delete" title="Delete node">${svg("trash", 16)}</button>
      </div>
      <div class="insp-scroll">
        ${picturesSection(node)}
        ${node.type === T.group ? groupSection(node) : nonGroupGrouping(node)}
        ${attachSection(node)}
        ${identitySection(node)}
        ${locationSection(node, loc)}
        ${metadataSection(node)}
        ${notesSection(node)}
        ${connectionsSection(node, edges)}
      </div>`;
    root.querySelector(".insp-scroll").scrollTop = lastScroll;
    wire(node);
  }

  // ---- sections -----------------------------------------------------------------------------

  function picturesSection(node) {
    const isFolder = node.type === T.folder;
    const grid = node.pictures.length
      ? `<div class="pic-grid">${node.pictures
          .map(
            (p, i) => `<button class="pic" data-pic="${p.id}" title="${esc(p.title)}"><img src="${pictureSrc(p)}" alt="${esc(p.title)}" loading="lazy" decoding="async" />${i === 0 && !isFolder ? `<span class="pic-badge">Avatar</span>` : ""}<span class="pic-cap">${esc(p.title)}</span></button>`,
          )
          .join("")}</div>`
      : `<div class="drop muted">${isFolder ? "Drop evidence screenshots here, or use Add Picture." : "No profile pictures yet. Drop images here or use Add Picture."}</div>`;
    return `<section class="sec-block" data-sec="pictures">
      <div class="sec-title">${svg("image", 14)}<span>${isFolder ? "Picture Folder" : "Profile Pictures"} (${node.pictures.length})</span><span class="grow"></span><button class="btn small" data-a="addpic">${svg("addimage", 13)}<span>Add Picture</span></button></div>
      ${grid}</section>`;
  }

  function groupSection(node) {
    const members = node.groupedNodes;
    return `<section class="sec-block" data-sec="group">
      <div class="sec-title">${svg("group", 14, "#40d9e0")}<span>Combined Nodes (${members.length})</span><span class="grow"></span>
        <button class="btn small" data-a="group-add">${svg("plus", 13)}<span>Add Node</span></button>
        <button class="btn small danger" data-a="ungroup" ${members.length ? "" : "disabled"}>${svg("ungroup", 13)}<span>Ungroup All</span></button></div>
      ${
        members.length
          ? members
              .map((m) => {
                const mi = typeInfo(m.type);
                return `<div class="member" style="--c:${mi.color}"><span class="member-ico">${svg(mi.icon, 14, "#fff", 2)}</span><div class="member-main"><b>${esc(m.label)}</b><small>${esc(m.type)}${m.subtitle ? ` • ${esc(m.subtitle)}` : ""}</small></div><button class="btn small" data-a="extract" data-id="${m.id}" title="Extract back onto the canvas">${svg("arrowup", 13)}<span>Extract</span></button></div>`;
              })
              .join("")
          : `<p class="muted small-p">No nodes combined into this group yet. Use “Add Node” above or right-click any node on the canvas to combine it into this group.</p>`
      }</section>`;
  }

  function nonGroupGrouping(node) {
    if (node.type === T.base) return "";
    return `<section class="sec-block" data-sec="grouping"><div class="sec-title">${svg("layers", 14)}<span>Node Grouping</span><span class="grow"></span><button class="btn small" data-a="combine">${svg("group", 13)}<span>Combine into Group</span></button></div></section>`;
  }

  function attachSection() {
    return `<section class="sec-block" data-sec="attach">
      <div class="sec-title">${svg("plus", 14)}<span>Attach Node / Folder</span><span class="grow"></span><button class="btn small" data-a="link-existing">${svg("link", 13)}<span>Link Existing</span></button></div>
      <div class="attach-grid">
        <button class="btn small" data-a="attach" data-type="${T.folder}" style="--c:${typeInfo(T.folder).color}">${svg("folder", 13, typeInfo(T.folder).color)}<span>+ Picture Folder</span></button>
        <button class="btn small" data-a="attach" data-type="${T.group}" style="--c:${typeInfo(T.group).color}">${svg("group", 13, typeInfo(T.group).color)}<span>+ Node Group</span></button>
        ${POINT_TYPES.map((t) => `<button class="btn small" data-a="attach" data-type="${esc(t)}">${svg(typeInfo(t).icon, 13, typeInfo(t).color)}<span>+ ${esc(t)}</span></button>`).join("")}
      </div></section>`;
  }

  function identitySection(node) {
    return `<section class="sec-block" data-sec="identity">
      <div class="sec-title"><span>Identity &amp; Classification</span></div>
      <label class="field"><span>Type</span><select data-f="type">${NODE_TYPES.map((t) => `<option ${t.key === node.type ? "selected" : ""}>${esc(t.key)}</option>`).join("")}</select></label>
      <label class="field"><span>Label / Identifier</span><input data-f="label" value="${esc(node.label)}" spellcheck="false" /></label>
      <label class="field"><span>Subtitle / Platform / Role</span><input data-f="subtitle" value="${esc(node.subtitle)}" spellcheck="false" /></label>
    </section>`;
  }

  function locationSection(node, loc) {
    const exact = store.hasExplicitCoords(node);
    return `<section class="sec-block" data-sec="location">
      <div class="sec-title">${svg("globe", 14, "#40d9e0")}<span>Globe &amp; Map Location</span><span class="grow"></span><button class="btn small" data-a="viewglobe">${svg("globe", 13)}<span>View on Globe</span></button></div>
      <div class="coords">
        <label class="field"><span>Latitude</span><input data-f="lat" inputmode="decimal" value="${node.latitude ?? ""}" placeholder="56.9496" /></label>
        <label class="field"><span>Longitude</span><input data-f="lon" inputmode="decimal" value="${node.longitude ?? ""}" placeholder="24.1052" /></label>
      </div>
      <label class="field"><span>Location Label / City</span><input data-f="locname" value="${esc(node.locationName)}" placeholder="City, Country" spellcheck="false" /></label>
      <div class="loc-state ${exact ? "ok" : "est"}">${exact ? `${svg("check", 12, "#30d158")}<span>Geotagged — ${esc(fmtCoordNS(loc.latitude, loc.longitude))}</span>` : `<span>Not geotagged — shown as a cluster estimate on the globe.</span>`}</div>
      <div class="btn-row">
        <button class="btn small${store.placingLocation ? " primary" : ""}" data-a="place">${svg("crosshair", 13)}<span>${store.placingLocation ? "Click the map…" : "Place on Map"}</span></button>
        <button class="btn small" data-a="clearloc" ${node.latitude == null && node.longitude == null && !node.locationName ? "disabled" : ""}>${svg("x", 13)}<span>Clear</span></button>
        <button class="btn small" data-a="extmap">${svg("external", 13)}<span>Open in Maps…</span></button>
      </div></section>`;
  }

  function metadataSection(node) {
    return `<section class="sec-block" data-sec="meta">
      <div class="sec-title"><span>OSINT Attributes</span><span class="grow"></span><button class="btn small" data-a="addmeta">${svg("plus", 13)}<span>Add Attribute</span></button></div>
      ${
        node.metadata.length
          ? node.metadata
              .map(
                (m) => `<div class="meta-row" data-mid="${m.id}"><input data-mf="key" value="${esc(m.key)}" placeholder="Key" spellcheck="false" /><input data-mf="value" value="${esc(m.value)}" placeholder="Value" spellcheck="false" /><button class="icon-btn small danger" data-a="delmeta" title="Remove">${svg("x", 13)}</button></div>`,
              )
              .join("")
          : `<p class="muted small-p">No attributes added yet (e.g., IP, Email, PGP, URL).</p>`
      }</section>`;
  }

  function notesSection(node) {
    return `<section class="sec-block" data-sec="notes"><div class="sec-title"><span>Investigation Notes</span></div><textarea data-f="notes" rows="5" placeholder="Analyst notes, sources, confidence…" spellcheck="false">${esc(node.notes)}</textarea></section>`;
  }

  function connectionsSection(node, edges) {
    return `<section class="sec-block" data-sec="conns"><div class="sec-title"><span>Connections (${edges.length})</span></div>
      ${
        edges.length
          ? edges
              .map((e) => {
                const other = store.otherNode(e, node.id);
                if (!other) return "";
                const oi = typeInfo(other.type);
                const outgoing = e.sourceId === node.id;
                return `<div class="conn-row" data-eid="${e.id}" style="--c:${oi.color}">
                  <button class="conn-go" data-a="goto" data-id="${other.id}" title="Select ${esc(other.label)}"><span class="member-ico">${svg(oi.icon, 13, "#fff", 2)}</span><span class="conn-name">${esc(other.label)}</span></button>
                  <span class="dir muted" title="${outgoing ? "outgoing" : "incoming"}">${outgoing ? "→" : "←"}</span>
                  <input data-ef="label" value="${esc(e.label)}" placeholder="relationship" spellcheck="false" />
                  <button class="icon-btn small danger" data-a="deledge" title="Remove link">${svg("x", 13)}</button></div>`;
              })
              .join("")
          : `<p class="muted small-p">Not connected to any nodes.</p>`
      }</section>`;
  }

  // ---- wiring ----------------------------------------------------------------------------------

  function wire(node) {
    const id = node.id;

    root.querySelector(".insp-actions").addEventListener("click", (e) => {
      const b = e.target.closest("[data-a]");
      if (!b) return;
      switch (b.dataset.a) {
        case "center":
          store.setViewMode("graph");
          store.focusOnNode(id);
          break;
        case "fly":
          store.setViewMode("globe");
          store.focusOnNode(id, false);
          break;
        case "search":
          openSearchEngine({ query: node.label });
          break;
        case "connect":
          startConnect(id);
          break;
        case "pin":
          store.togglePin(id);
          break;
        case "delete":
          store.deleteNode(id);
          break;
      }
    });

    const scroll = root.querySelector(".insp-scroll");
    const nameEl = root.querySelector(".insp-name");
    const typeEl = root.querySelector(".insp-type");

    // text fields: mutate model + invalidate store caches synchronously, coalesce DOM/canvas notifications
    scroll.addEventListener("input", (e) => {
      const t = e.target;
      const n = store.node(id);
      if (!n) return;
      if (t.dataset.f === "label") {
        n.label = t.value;
        if (nameEl) nameEl.textContent = t.value;
        store.invalidateProps();
        syncLocationStatus(n);
        notifyPropsDebounced();
      } else if (t.dataset.f === "subtitle") {
        n.subtitle = t.value;
        if (typeEl) typeEl.textContent = `${n.type}${n.subtitle ? ` • ${n.subtitle}` : ""}`;
        store.invalidateProps();
        syncLocationStatus(n);
        notifyPropsDebounced();
      } else if (t.dataset.f === "notes") {
        n.notes = t.value;
        store.invalidateProps();
        notifyPropsDebounced();
      } else if (t.dataset.f === "locname") {
        n.locationName = t.value;
        store.invalidateProps();
        syncLocationStatus(n);
        notifyPropsDebounced();
      } else if (t.dataset.mf) {
        const row = t.closest(".meta-row");
        const m = n.metadata.find((x) => x.id === row.dataset.mid);
        if (m) m[t.dataset.mf] = t.value;
        store.invalidateProps();
        syncLocationStatus(n);
        notifyPropsDebounced();
      } else if (t.dataset.ef) {
        const eid = t.closest(".conn-row").dataset.eid;
        const edge = store.graph.edges.find((x) => x.id === eid);
        if (edge) {
          edge.label = t.value;
          store.invalidateProps();
          notifyPropsDebounced();
        }
      }
    });

    scroll.addEventListener("focusout", () => {
      notifyPropsDebounced.flush();
    });

    scroll.addEventListener("change", (e) => {
      const t = e.target;
      const n = store.node(id);
      if (!n) return;
      if (t.dataset.f === "type") {
        n.type = t.value;
        store.notify("structure");
      } else if (t.dataset.f === "lat" || t.dataset.f === "lon") {
        const latEl = scroll.querySelector('[data-f="lat"]');
        const lonEl = scroll.querySelector('[data-f="lon"]');
        const lat = parseFloat(latEl.value.replace(",", "."));
        const lon = parseFloat(lonEl.value.replace(",", "."));
        if (Number.isFinite(lat) && Number.isFinite(lon)) {
          store.setNodeLocation(id, lat, lon);
        }
      }
    });

    // pictures drag & drop
    const pics = scroll.querySelector('[data-sec="pictures"]');
    pics.addEventListener("dragover", (e) => {
      e.preventDefault();
      pics.classList.add("dragging");
    });
    pics.addEventListener("dragleave", () => pics.classList.remove("dragging"));
    pics.addEventListener("drop", (e) => {
      e.preventDefault();
      pics.classList.remove("dragging");
      const files = Array.from(e.dataTransfer?.files || []).filter((f) => f.type.startsWith("image/"));
      if (files.length) addPictureFiles(id, files);
    });

    scroll.addEventListener("click", (e) => {
      const picBtn = e.target.closest(".pic");
      if (picBtn) return previewPicture(id, picBtn.dataset.pic);
      const b = e.target.closest("[data-a]");
      if (!b || b.disabled) return;
      const n = store.node(id);
      if (!n) return;
      switch (b.dataset.a) {
        case "addpic":
          pickAndAddPictures(id);
          break;
        case "viewglobe":
          store.setViewMode("globe");
          store.focusOnNode(id, true);
          break;
        case "place":
          if (store.viewMode !== "globe") store.setViewMode("globe");
          store.placingLocation = !store.placingLocation;
          store.notify("view");
          syncPlaceButton();
          break;
        case "clearloc":
          store.clearNodeLocation(id);
          break;
        case "extmap":
          dropdown(b, [
            { label: "Google Maps", icon: "globe", run: () => openExternal(store.externalMapURL("google", n)) },
            { label: "OpenStreetMap", icon: "map", run: () => openExternal(store.externalMapURL("osm", n)) },
          ]);
          break;
        case "addmeta":
          n.metadata.push(makeMeta("", ""));
          store.notify("structure");
          setTimeout(() => {
            const rows = root.querySelectorAll(".meta-row");
            rows[rows.length - 1]?.querySelector("input")?.focus();
          }, 0);
          break;
        case "delmeta": {
          const mid = b.closest(".meta-row").dataset.mid;
          n.metadata = n.metadata.filter((m) => m.id !== mid);
          store.notify("structure");
          break;
        }
        case "attach":
          store.addNode({
            type: b.dataset.type,
            attachTo: id,
            relationship: b.dataset.type === T.folder ? "pictures folder" : b.dataset.type === T.group ? "group" : "connected to",
          });
          break;
        case "link-existing": {
          const others = store.graph.nodes.filter((o) => o.id !== id);
          const nbs = store.neighborSet(id);
          dropdown(
            b,
            others.length
              ? others.map((o) => ({
                  label: o.label,
                  icon: typeInfo(o.type).icon,
                  checked: nbs.has(o.id),
                  hint: nbs.has(o.id) ? "linked" : "",
                  run: () => store.toggleConnection(id, o.id, "linked"),
                }))
              : [{ label: "No other nodes", disabled: true }],
          );
          break;
        }
        case "combine": {
          const groups = store.availableGroups.filter((g) => g.id !== id);
          dropdown(b, [
            { label: "Create New Group with This Node", icon: "group", run: () => store.createGroup([id], `${n.label} Group`) },
            ...(groups.length ? [{ divider: true }] : []),
            ...groups.map((g) => ({ label: `Combine into “${g.label}”`, icon: "group", run: () => store.combineNode(id, g.id) })),
          ]);
          break;
        }
        case "group-add": {
          const candidates = store.graph.nodes.filter((c) => c.id !== id && c.type !== T.base);
          dropdown(
            b,
            candidates.length
              ? candidates.map((c) => ({
                  label: `Combine “${c.label}” (${c.type})`,
                  icon: typeInfo(c.type).icon,
                  run: () => store.combineNode(c.id, id),
                }))
              : [{ label: "No nodes available to combine", disabled: true }],
          );
          break;
        }
        case "ungroup":
          store.ungroupAll(id);
          break;
        case "extract":
          store.extractNodeFromGroup(b.dataset.id, id);
          break;
        case "goto":
          store.select(b.dataset.id);
          break;
        case "deledge":
          store.removeEdge(b.closest(".conn-row").dataset.eid);
          break;
      }
    });
  }

  function previewPicture(nodeId, picId) {
    const n = store.node(nodeId);
    const pic = n?.pictures.find((p) => p.id === picId);
    if (!pic) return;
    const body = document.createElement("div");
    body.className = "preview";
    const isFolder = n.type === T.folder;
    body.innerHTML = `<img src="${pictureSrc(pic)}" alt="" decoding="async" />
      <label class="field"><span>Caption</span><input id="pv-title" value="${esc(pic.title)}" spellcheck="false" /></label>
      <div class="btn-row">
        ${isFolder ? "" : `<button class="btn small" data-p="primary">${svg("user", 13)}<span>Use as Node Profile Avatar</span></button>`}
        <button class="btn small" data-p="move">${svg("folder", 13)}<span>Move to Picture Folder</span></button>
        <button class="btn small" data-p="copy">${svg("copy", 13)}<span>Copy to Picture Folder</span></button>
        <span class="grow"></span>
        <button class="btn small danger" data-p="delete">${svg("trash", 13)}<span>Delete Picture</span></button>
      </div>`;
    const m = modal({ title: n.label, body, wide: true });
    body.querySelector("#pv-title").addEventListener("input", (e) => store.updatePictureTitle(picId, nodeId, e.target.value));
    body.addEventListener("click", (e) => {
      const b = e.target.closest("[data-p]");
      if (!b) return;
      const folderMenu = (move) => {
        const folders = store.availableFolders.filter((f) => f.id !== nodeId);
        const r = b.getBoundingClientRect();
        showMenu(r.left, r.bottom + 4, [
          {
            label: "New Picture Folder",
            icon: "folder",
            run: () => {
              store.sendPictureToFolder(pic, nodeId, null, move);
              m.close();
            },
          },
          ...(folders.length ? [{ divider: true }] : []),
          ...folders.map((f) => ({
            label: f.label,
            icon: "folder",
            run: () => {
              store.sendPictureToFolder(pic, nodeId, f.id, move);
              m.close();
            },
          })),
        ]);
      };
      switch (b.dataset.p) {
        case "primary":
          store.setPrimaryPicture(picId, nodeId);
          m.close();
          break;
        case "move":
          folderMenu(true);
          break;
        case "copy":
          folderMenu(false);
          break;
        case "delete":
          store.removePicture(picId, nodeId);
          m.close();
          break;
      }
    });
  }

  store.on((reason) => {
    switch (reason) {
      case "select":
      case "structure":
        render();
        break;
      case "mode":
      case "view":
        syncPlaceButton();
        break;
      case "props":
        if (!root.contains(document.activeElement) || !/INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName)) {
          render();
        }
        break;
      default:
        // Ignore zoom, anim, physics, provider, filters, title, globe-focus
        break;
    }
  });
  render();
}
