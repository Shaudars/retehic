// Application state + all graph operations (port of GraphViewModel.swift).

import { clamp, uid, fmtCoord, fmtCoordNS } from "./util.js";
import {
  T,
  POINT_TYPES,
  makeNode,
  makeEdge,
  makeMeta,
  hasExplicitCoordinates,
  parsedMetadataCoordinate,
  lookupKnownPlace,
  sampleGraph,
  typeInfo,
} from "./model.js";

const ZOOM_MIN = 0.35;
const ZOOM_MAX = 2.75;

const EMPTY_ARRAY = Object.freeze([]);
const EMPTY_SET = Object.freeze(new Set());
const NAME_COLLATOR = new Intl.Collator(undefined, { sensitivity: "base" });

class Store {
  constructor() {
    this.listeners = new Set();

    // Derived-data cache state (initialised before first graph ops)
    this._structDirty = true;
    this._typePropsDirty = true;
    this._structGraphRef = null;
    this._structNodesRef = null;
    this._structEdgesRef = null;
    this._structNodesLen = -1;
    this._structEdgesLen = -1;
    this._dataVersion = 1;

    this._nodeById = new Map();
    this._nodeIndexById = new Map();
    this._edgesByNodeId = new Map();
    this._neighborsByNodeId = new Map();
    this._edgeById = new Map();
    this._resolvedEdges = [];
    this._groups = [];
    this._folders = [];

    // Pre-resolved physics typed buffers (reused across frames, zero per-frame allocations)
    this._physEdgeCount = 0;
    this._physEdgeSrc = new Int32Array(32);
    this._physEdgeTgt = new Int32Array(32);
    this._physEdgeRest = new Float64Array(32);
    this._physCap = 32;
    this._physPx = new Float64Array(32);
    this._physPy = new Float64Array(32);
    this._physFx = new Float64Array(32);
    this._physFy = new Float64Array(32);
    this.physicsSettled = false;

    // Geolocation & search/filter caches
    this._geoVersion = -1;
    this._geoByNode = new WeakMap();
    this._explicitGeoByNode = new WeakMap();
    this._geotaggedCount = -1;

    this._searchBlobVersion = -1;
    this._searchBlobByNode = new WeakMap();
    this._cachedRawSearch = "";
    this._cachedNormQuery = "";
    this._filterCacheVer = -1;
    this._filterCachedGeo = false;
    this._filterCachedType = null;
    this._filterCachedQuery = "";
    this._filterMatchByNode = new WeakMap();

    this.graph = sampleGraph();
    this.selectedId = this.graph.nodes.find((n) => n.type === T.base)?.id ?? null;
    this.hoveredId = null;
    this.connectingFromId = null;

    // view state
    this.viewMode = "graph"; // "graph" | "globe"
    this.globeProvider = "globe"; // "globe" | "osm" | "satellite"
    this.placingLocation = false;
    this.globeFocus = { lat: 56.9496, lon: 24.1052, street: false, n: 0 };

    // directory filters
    this.searchText = "";
    this.typeFilter = null;
    this.onlyGeotagged = false;
    this.sortOrder = "category"; // category | alphabetical | connections | geotagged

    // graph canvas
    this.physics = true;
    this.edgeLabels = true;
    this.zoom = 1;
    this.pan = { x: 0, y: 0 };
    this.anim = null;
    this.draggedId = null;

    this.resetGlobeCamera(false);
  }

  // ---- cache management ----------------------------------------------------------------

  invalidateStructure() {
    this._structDirty = true;
    this._typePropsDirty = true;
    this._dataVersion++;
    this.physicsSettled = false;
  }

  invalidateProps() {
    this._typePropsDirty = true;
    this._dataVersion++;
  }

  _ensureStructure() {
    const g = this.graph;
    const nodes = g.nodes;
    const edges = g.edges;
    const structChanged =
      this._structDirty ||
      this._structGraphRef !== g ||
      this._structNodesRef !== nodes ||
      this._structEdgesRef !== edges ||
      this._structNodesLen !== nodes.length ||
      this._structEdgesLen !== edges.length;

    if (!structChanged && !this._typePropsDirty) return;

    if (structChanged) {
      this._structDirty = false;
      this._typePropsDirty = false;
      this._structGraphRef = g;
      this._structNodesRef = nodes;
      this._structEdgesRef = edges;
      this._structNodesLen = nodes.length;
      this._structEdgesLen = edges.length;
      this._dataVersion++;

      const nodeById = this._nodeById;
      const nodeIndexById = this._nodeIndexById;
      const edgesByNodeId = this._edgesByNodeId;
      const neighborsByNodeId = this._neighborsByNodeId;
      const edgeById = this._edgeById;
      nodeById.clear();
      nodeIndexById.clear();
      edgesByNodeId.clear();
      neighborsByNodeId.clear();
      edgeById.clear();

      const groups = [];
      const folders = [];
      for (let i = 0; i < nodes.length; i++) {
        const n = nodes[i];
        nodeById.set(n.id, n);
        nodeIndexById.set(n.id, i);
        if (n.type === T.group) groups.push(n);
        else if (n.type === T.folder) folders.push(n);
      }
      this._groups = groups;
      this._folders = folders;

      const eLen = edges.length;
      if (eLen > this._physEdgeSrc.length) {
        let cap = this._physEdgeSrc.length || 32;
        while (cap < eLen) cap <<= 1;
        this._physEdgeSrc = new Int32Array(cap);
        this._physEdgeTgt = new Int32Array(cap);
        this._physEdgeRest = new Float64Array(cap);
      }

      const resolved = [];
      let validCount = 0;
      const srcArr = this._physEdgeSrc;
      const tgtArr = this._physEdgeTgt;
      const restArr = this._physEdgeRest;

      for (let k = 0; k < eLen; k++) {
        const e = edges[k];
        edgeById.set(e.id, e);
        const si = nodeIndexById.get(e.sourceId);
        const ti = nodeIndexById.get(e.targetId);
        let listS = edgesByNodeId.get(e.sourceId);
        if (!listS) {
          listS = [];
          edgesByNodeId.set(e.sourceId, listS);
        }
        listS.push(e);
        if (e.targetId !== e.sourceId) {
          let listT = edgesByNodeId.get(e.targetId);
          if (!listT) {
            listT = [];
            edgesByNodeId.set(e.targetId, listT);
          }
          listT.push(e);
        }

        if (si === undefined || ti === undefined) continue;

        let nbS = neighborsByNodeId.get(e.sourceId);
        if (!nbS) {
          nbS = new Set();
          neighborsByNodeId.set(e.sourceId, nbS);
        }
        nbS.add(e.targetId);

        let nbT = neighborsByNodeId.get(e.targetId);
        if (!nbT) {
          nbT = new Set();
          neighborsByNodeId.set(e.targetId, nbT);
        }
        nbT.add(e.sourceId);

        const sn = nodes[si];
        const tn = nodes[ti];
        srcArr[validCount] = si;
        tgtArr[validCount] = ti;
        restArr[validCount] = sn.type === T.base || tn.type === T.base ? 175 : 140;
        validCount++;
        resolved.push({ edge: e, source: sn, target: tn, srcIdx: si, tgtIdx: ti });
      }
      this._physEdgeCount = validCount;
      this._resolvedEdges = resolved;
      return;
    }

    // Only node properties (potentially type) changed without structural array change
    this._typePropsDirty = false;
    const groups = [];
    const folders = [];
    for (let i = 0; i < nodes.length; i++) {
      const n = nodes[i];
      if (n.type === T.group) groups.push(n);
      else if (n.type === T.folder) folders.push(n);
    }
    this._groups = groups;
    this._folders = folders;

    const srcArr = this._physEdgeSrc;
    const tgtArr = this._physEdgeTgt;
    const restArr = this._physEdgeRest;
    for (let k = 0; k < this._physEdgeCount; k++) {
      const sn = nodes[srcArr[k]];
      const tn = nodes[tgtArr[k]];
      restArr[k] = sn.type === T.base || tn.type === T.base ? 175 : 140;
    }
  }

  _ensureGeoCache() {
    this._ensureStructure();
    if (this._geoVersion !== this._dataVersion) {
      this._geoVersion = this._dataVersion;
      this._geoByNode = new WeakMap();
      this._explicitGeoByNode = new WeakMap();
      this._geotaggedCount = -1;
    }
  }

  _nodeSearchBlob(node) {
    if (this._searchBlobVersion !== this._dataVersion) {
      this._searchBlobVersion = this._dataVersion;
      this._searchBlobByNode = new WeakMap();
    }
    let blob = this._searchBlobByNode.get(node);
    if (blob !== undefined) return blob;

    let parts = `${node.label}\0${node.subtitle}\0${node.locationName}\0${node.notes}\0${node.type}`;
    const meta = node.metadata;
    for (let i = 0; i < meta.length; i++) {
      parts += `\0${meta[i].key}\0${meta[i].value}`;
    }
    const pics = node.pictures;
    for (let i = 0; i < pics.length; i++) {
      parts += `\0${pics[i].title}`;
    }
    const grouped = node.groupedNodes;
    for (let i = 0; i < grouped.length; i++) {
      parts += `\0${grouped[i].label}\0${grouped[i].subtitle}`;
    }
    blob = parts.toLowerCase();
    this._searchBlobByNode.set(node, blob);
    return blob;
  }

  // ---- events --------------------------------------------------------------------------

  on(fn) {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  }

  notify(reason = "structure") {
    if (reason === "structure") {
      this.invalidateStructure();
    } else if (reason === "props") {
      this.invalidateProps();
      this.physicsSettled = false;
    } else if (reason === "mode" || reason === "view") {
      if (this.physics) this.physicsSettled = false;
    }
    for (const fn of this.listeners) fn(reason);
  }

  // ---- lookups -------------------------------------------------------------------------

  get selectedNode() {
    return this.selectedId ? this.node(this.selectedId) : null;
  }

  node(id) {
    if (!id) return null;
    this._ensureStructure();
    return this._nodeById.get(id) || null;
  }

  select(id) {
    if (this.selectedId === id) return;
    this.selectedId = id;
    this.notify("select");
  }

  connectedEdges(id) {
    if (!id) return EMPTY_ARRAY;
    this._ensureStructure();
    return this._edgesByNodeId.get(id) || EMPTY_ARRAY;
  }

  degree(id) {
    if (!id) return 0;
    this._ensureStructure();
    const list = this._edgesByNodeId.get(id);
    return list ? list.length : 0;
  }

  neighborSet(id) {
    if (!id) return EMPTY_SET;
    this._ensureStructure();
    return this._neighborsByNodeId.get(id) || EMPTY_SET;
  }

  resolvedEdges() {
    this._ensureStructure();
    return this._resolvedEdges;
  }

  otherNode(edge, fromId) {
    return this.node(edge.sourceId === fromId ? edge.targetId : edge.sourceId);
  }

  areNeighbours(a, b) {
    if (!a || !b) return false;
    this._ensureStructure();
    const set = this._neighborsByNodeId.get(a);
    return set ? set.has(b) : false;
  }

  get availableGroups() {
    this._ensureStructure();
    return this._groups;
  }

  get availableFolders() {
    this._ensureStructure();
    return this._folders;
  }

  hasExplicitCoords(node) {
    this._ensureGeoCache();
    let v = this._explicitGeoByNode.get(node);
    if (v === undefined) {
      v = hasExplicitCoordinates(node);
      this._explicitGeoByNode.set(node, v);
    }
    return v;
  }

  get geotaggedCount() {
    this._ensureGeoCache();
    if (this._geotaggedCount < 0) {
      let c = 0;
      const nodes = this.graph.nodes;
      for (let i = 0; i < nodes.length; i++) {
        if (this.hasExplicitCoords(nodes[i])) c++;
      }
      this._geotaggedCount = c;
    }
    return this._geotaggedCount;
  }

  // ---- directory filtering ---------------------------------------------------------------

  _normalizedQuery() {
    if (this._cachedRawSearch !== this.searchText) {
      this._cachedRawSearch = this.searchText;
      this._cachedNormQuery = this.searchText.trim().toLowerCase();
    }
    return this._cachedNormQuery;
  }

  get hasActiveFilter() {
    return !!(this.onlyGeotagged || this.typeFilter || this._normalizedQuery());
  }

  matchesFilter(node) {
    const q = this._normalizedQuery();
    const onlyGeo = this.onlyGeotagged;
    const tf = this.typeFilter;
    if (!onlyGeo && !tf && !q) return true;

    if (this._structDirty || this._typePropsDirty || this._structGraphRef !== this.graph) {
      this._ensureStructure();
    }
    if (
      this._filterCacheVer !== this._dataVersion ||
      this._filterCachedGeo !== onlyGeo ||
      this._filterCachedType !== tf ||
      this._filterCachedQuery !== q
    ) {
      this._filterCacheVer = this._dataVersion;
      this._filterCachedGeo = onlyGeo;
      this._filterCachedType = tf;
      this._filterCachedQuery = q;
      this._filterMatchByNode = new WeakMap();
    }

    let hit = this._filterMatchByNode.get(node);
    if (hit !== undefined) return hit;

    if (onlyGeo && !this.hasExplicitCoords(node)) {
      hit = false;
    } else if (tf && node.type !== tf) {
      hit = false;
    } else if (!q) {
      hit = true;
    } else if (!q.includes("\0")) {
      hit = this._nodeSearchBlob(node).includes(q);
    } else {
      const has = (s) => String(s).toLowerCase().includes(q);
      hit =
        has(node.label) ||
        has(node.subtitle) ||
        has(node.locationName) ||
        has(node.notes) ||
        has(node.type) ||
        node.metadata.some((m) => has(m.key) || has(m.value)) ||
        node.pictures.some((p) => has(p.title)) ||
        node.groupedNodes.some((g) => has(g.label) || has(g.subtitle));
    }
    this._filterMatchByNode.set(node, hit);
    return hit;
  }

  sortedNodes(nodes) {
    switch (this.sortOrder) {
      case "alphabetical":
        return [...nodes].sort((a, b) => NAME_COLLATOR.compare(a.label, b.label));
      case "connections":
        this._ensureStructure();
        return [...nodes].sort((a, b) => this.degree(b.id) - this.degree(a.id));
      case "geotagged":
        this._ensureGeoCache();
        return [...nodes].sort((a, b) => {
          const ga = this.hasExplicitCoords(a);
          const gb = this.hasExplicitCoords(b);
          if (ga !== gb) return ga ? -1 : 1;
          return NAME_COLLATOR.compare(a.label, b.label);
        });
      default:
        return nodes;
    }
  }

  setFilter(patch) {
    Object.assign(this, patch);
    this.notify("filters");
  }

  // ---- mutation: nodes -------------------------------------------------------------------

  addNode({
    type,
    label = "",
    subtitle = "",
    notes = "",
    metadata = [],
    latitude = null,
    longitude = null,
    locationName = "",
    attachTo = null,
    relationship = "connected to",
  }) {
    const anchorId = attachTo ?? this.selectedId ?? this.graph.nodes.find((n) => n.type === T.base)?.id ?? null;
    const anchor = anchorId ? this.node(anchorId) : null;
    const ax = anchor ? anchor.x : 0;
    const ay = anchor ? anchor.y : 0;

    const angle = Math.random() * Math.PI * 2;
    const distance = type === T.base ? 260 : 175;

    let defaultLabel = label;
    if (!defaultLabel) {
      defaultLabel =
        type === T.base
          ? "New Base Target"
          : type === T.group
            ? "New Node Group"
            : type === T.folder
              ? "New Picture Folder"
              : `New ${type}`;
    }
    let defaultSubtitle = subtitle;
    if (!defaultSubtitle) {
      defaultSubtitle =
        type === T.base
          ? "Primary Subject"
          : type === T.group
            ? "Combined Node Collection"
            : type === T.folder
              ? "Picture Folder"
              : "";
    }

    const node = makeNode({
      label: defaultLabel,
      subtitle: defaultSubtitle,
      type,
      notes,
      metadata,
      x: ax + Math.cos(angle) * distance,
      y: ay + Math.sin(angle) * distance,
      isPinned: type === T.base,
      latitude,
      longitude,
      locationName,
    });
    this.graph.nodes.push(node);

    if (anchorId && anchorId !== node.id && (type !== T.base || attachTo)) {
      this.graph.edges.push(makeEdge(anchorId, node.id, relationship));
    }
    this.selectedId = node.id;
    this.notify("structure");
    return node;
  }

  deleteNode(id) {
    this.graph.nodes = this.graph.nodes.filter((n) => n.id !== id);
    this.graph.edges = this.graph.edges.filter((e) => e.sourceId !== id && e.targetId !== id);
    if (this.selectedId === id) this.selectedId = this.graph.nodes[0]?.id ?? null;
    if (this.connectingFromId === id) this.connectingFromId = null;
    if (this.hoveredId === id) this.hoveredId = null;
    this.notify("structure");
  }

  togglePin(id) {
    const n = this.node(id);
    if (!n) return;
    n.isPinned = !n.isPinned;
    this.physicsSettled = false;
    this.notify("props");
  }

  // ---- mutation: groups ------------------------------------------------------------------

  combineNode(nodeId, groupId, emit = true) {
    if (nodeId === groupId) return;
    const moving = this.node(nodeId);
    const group = this.node(groupId);
    if (!moving || !group) return;

    const members = [moving];
    if (moving.groupedNodes.length) {
      members.push(...moving.groupedNodes);
      moving.groupedNodes = [];
    }
    group.groupedNodes.push(...members);

    const updated = [];
    const seenPairs = new Set();
    for (const original of this.graph.edges) {
      const src = original.sourceId === nodeId ? groupId : original.sourceId;
      const tgt = original.targetId === nodeId ? groupId : original.targetId;
      if (src === tgt) continue;
      const pairKey = src < tgt ? `${src}\0${tgt}` : `${tgt}\0${src}`;
      if (seenPairs.has(pairKey)) continue;
      seenPairs.add(pairKey);
      updated.push(src === original.sourceId && tgt === original.targetId ? { ...original } : { ...original, sourceId: src, targetId: tgt });
    }
    this.graph.edges = updated;
    this.graph.nodes = this.graph.nodes.filter((n) => n.id !== nodeId);
    this.selectedId = groupId;
    this.invalidateStructure();
    if (emit) this.notify("structure");
  }

  createGroup(nodeIds, title = "Combined Group") {
    const valid = nodeIds.map((id) => this.node(id)).filter(Boolean);
    if (!valid.length) {
      this.addNode({ type: T.group, label: title, subtitle: "Combined Node Group", relationship: "group" });
      return;
    }
    const avgX = valid.reduce((s, n) => s + n.x, 0) / valid.length;
    const avgY = valid.reduce((s, n) => s + n.y, 0) / valid.length;
    const group = makeNode({
      label: title,
      subtitle: "Combined Node Group",
      type: T.group,
      notes: `Combined group containing ${valid.length} node(s).`,
      x: avgX,
      y: avgY,
    });
    this.graph.nodes.push(group);
    this.invalidateStructure();
    for (const id of nodeIds) this.combineNode(id, group.id, false);
    this.selectedId = group.id;
    this.notify("structure");
  }

  extractNodeFromGroup(memberId, groupId) {
    const group = this.node(groupId);
    if (!group) return;
    const idx = group.groupedNodes.findIndex((m) => m.id === memberId);
    if (idx < 0) return;
    const [extracted] = group.groupedNodes.splice(idx, 1);
    const angle = Math.random() * Math.PI * 2;
    extracted.x = group.x + Math.cos(angle) * 145;
    extracted.y = group.y + Math.sin(angle) * 145;
    extracted.vx = 0;
    extracted.vy = 0;
    this.graph.nodes.push(extracted);
    this.graph.edges.push(makeEdge(groupId, extracted.id, "member"));
    this.notify("structure");
  }

  ungroupAll(groupId) {
    const group = this.node(groupId);
    if (!group || !group.groupedNodes.length) return;
    const members = group.groupedNodes;
    const neighbourIds = this.connectedEdges(groupId).map((e) => (e.sourceId === groupId ? e.targetId : e.sourceId));
    members.forEach((member, i) => {
      const angle = ((2 * Math.PI) / Math.max(members.length, 1)) * i;
      member.x = group.x + Math.cos(angle) * 130;
      member.y = group.y + Math.sin(angle) * 130;
      member.vx = 0;
      member.vy = 0;
      this.graph.nodes.push(member);
      if (neighbourIds.length) this.graph.edges.push(makeEdge(neighbourIds[0], member.id, "ungrouped"));
    });
    group.groupedNodes = [];
    this.deleteNode(groupId);
  }

  // ---- mutation: pictures ------------------------------------------------------------------

  addPictures(nodeId, pics) {
    const n = this.node(nodeId);
    if (!n) return;
    for (const p of pics) n.pictures.push({ id: uid(), title: p.title, imageData: p.imageData });
    this.notify("structure");
  }

  removePicture(pictureId, nodeId) {
    const n = this.node(nodeId);
    if (!n) return;
    n.pictures = n.pictures.filter((p) => p.id !== pictureId);
    this.notify("structure");
  }

  updatePictureTitle(pictureId, nodeId, title) {
    const p = this.node(nodeId)?.pictures.find((x) => x.id === pictureId);
    if (p) {
      p.title = title;
      this.notify("props");
    }
  }

  setPrimaryPicture(pictureId, nodeId) {
    const n = this.node(nodeId);
    if (!n) return;
    const i = n.pictures.findIndex((p) => p.id === pictureId);
    if (i < 0) return;
    const [pic] = n.pictures.splice(i, 1);
    n.pictures.unshift(pic);
    this.notify("structure");
  }

  sendPictureToFolder(picture, sourceNodeId, targetFolderId, move) {
    let destId;
    if (targetFolderId && this.node(targetFolderId)) {
      destId = targetFolderId;
    } else {
      const src = this.node(sourceNodeId);
      const folder = makeNode({
        label: "Pictures Folder",
        subtitle: "Picture Folder",
        type: T.folder,
        x: (src?.x ?? 0) + 150,
        y: (src?.y ?? 0) + 90,
      });
      this.graph.nodes.push(folder);
      this.graph.edges.push(makeEdge(sourceNodeId, folder.id, "pictures folder"));
      destId = folder.id;
    }
    this.invalidateStructure();
    const dest = this.node(destId);
    if (dest) dest.pictures.push({ id: uid(), title: picture.title, imageData: picture.imageData });
    if (move) this.removePicture(picture.id, sourceNodeId);
    else this.notify("structure");
  }

  // ---- mutation: edges ---------------------------------------------------------------------

  toggleConnection(sourceId, targetId, label = "linked") {
    if (sourceId === targetId) return;
    const idx = this.graph.edges.findIndex(
      (e) =>
        (e.sourceId === sourceId && e.targetId === targetId) || (e.sourceId === targetId && e.targetId === sourceId),
    );
    if (idx >= 0) this.graph.edges.splice(idx, 1);
    else this.graph.edges.push(makeEdge(sourceId, targetId, label));
    this.notify("structure");
  }

  updateEdgeLabel(edgeId, label) {
    this._ensureStructure();
    const e = this._edgeById.get(edgeId) || this.graph.edges.find((x) => x.id === edgeId);
    if (e) {
      e.label = label;
      this.notify("props");
    }
  }

  removeEdge(edgeId) {
    this.graph.edges = this.graph.edges.filter((e) => e.id !== edgeId);
    this.notify("structure");
  }

  // ---- dragging (physics pauses for the dragged node) ----------------------------------------

  dragNode(id, x, y) {
    const n = this.node(id);
    if (!n) return;
    this.draggedId = id;
    n.x = x;
    n.y = y;
    n.vx = 0;
    n.vy = 0;
    this.physicsSettled = false;
  }

  endDrag(id) {
    if (this.draggedId === id) {
      this.draggedId = null;
      this.physicsSettled = false;
    }
  }

  // ---- view / zoom -------------------------------------------------------------------------

  animateView(zoom, pan, ms = 350) {
    this.anim = {
      from: { zoom: this.zoom, pan: { x: this.pan.x, y: this.pan.y } },
      to: { zoom, pan: { x: pan.x, y: pan.y } },
      t0: performance.now(),
      ms,
    };
    this.notify("anim");
  }

  tickAnim(now) {
    if (!this.anim) return false;
    const { from, to, t0, ms } = this.anim;
    const t = clamp((now - t0) / ms, 0, 1);
    const omt = 1 - t;
    const e = 1 - omt * omt * omt;
    const nextZoom = from.zoom + (to.zoom - from.zoom) * e;
    const zoomChanged = nextZoom !== this.zoom;
    this.zoom = nextZoom;
    this.pan.x = from.pan.x + (to.pan.x - from.pan.x) * e;
    this.pan.y = from.pan.y + (to.pan.y - from.pan.y) * e;
    if (t >= 1) this.anim = null;
    if (zoomChanged) this.notify("zoom");
    return true;
  }

  setZoom(z) {
    this.zoom = clamp(z, ZOOM_MIN, ZOOM_MAX);
    this.notify("view");
  }

  zoomIn() {
    if (this.viewMode === "graph") this.animateView(Math.min(ZOOM_MAX, this.zoom + 0.15), this.pan, 150);
    else this.notify("globe-zoom-in");
  }

  zoomOut() {
    if (this.viewMode === "graph") this.animateView(Math.max(ZOOM_MIN, this.zoom - 0.15), this.pan, 150);
    else this.notify("globe-zoom-out");
  }

  resetActiveView() {
    if (this.viewMode === "graph") this.animateView(1, { x: 0, y: 0 });
    else this.resetGlobeCamera();
  }

  resetView() {
    this.animateView(1, { x: 0, y: 0 });
    this.resetGlobeCamera();
  }

  resetGlobeCamera(emit = true) {
    const base = this.graph.nodes.find((n) => n.type === T.base) ?? this.graph.nodes[0];
    let lat = 56.9496;
    let lon = 24.1052;
    if (base) {
      const loc = this.resolvedLocation(base);
      lat = loc.latitude;
      lon = loc.longitude;
    }
    this.globeFocus = { lat, lon, street: false, reset: true, k: 2.6, n: (this.globeFocus?.n ?? 0) + 1 };
    if (emit) this.notify("globe-focus");
  }

  focusOnNode(id, street = false) {
    const target = this.node(id);
    if (!target) return;
    const prevSel = this.selectedId;
    this.selectedId = id;
    if (this.viewMode === "graph") {
      const zoom = street ? Math.max(this.zoom, 1.35) : this.zoom;
      this.animateView(zoom, { x: -target.x * zoom, y: -target.y * zoom });
      if (prevSel !== id) this.notify("select");
    } else {
      const loc = this.resolvedLocation(target);
      const switchedProvider = street && this.globeProvider === "globe";
      if (switchedProvider) this.globeProvider = "osm";
      this.globeFocus = { lat: loc.latitude, lon: loc.longitude, street, k: 4.5, n: this.globeFocus.n + 1 };
      if (switchedProvider) this.notify("provider");
      this.notify("globe-focus");
      if (prevSel !== id) this.notify("select");
    }
  }

  setViewMode(mode) {
    if (this.viewMode === mode) return;
    this.viewMode = mode;
    if (mode === "globe") {
      // keep selection in sync: fly to the selected node
      const sel = this.selectedNode;
      if (sel) {
        const loc = this.resolvedLocation(sel);
        this.globeFocus = { lat: loc.latitude, lon: loc.longitude, street: false, k: null, n: this.globeFocus.n + 1 };
      }
    }
    this.placingLocation = false;
    this.notify("mode");
  }

  setProvider(p) {
    if (this.globeProvider === p) return;
    this.globeProvider = p;
    this.notify("provider");
  }

  // ---- geolocation -------------------------------------------------------------------------

  setNodeLocation(id, latitude, longitude, locationName = null) {
    const n = this.node(id);
    if (!n) return;
    const lat = clamp(latitude, -85, 85);
    const lon = clamp(longitude, -180, 180);
    n.latitude = lat;
    n.longitude = lon;
    if (locationName) n.locationName = locationName;
    else if (!n.locationName) n.locationName = `${lat.toFixed(4)}°, ${lon.toFixed(4)}°`;
    const coordString = fmtCoordNS(lat, lon);
    const meta = n.metadata.find((m) => m.key.toLowerCase() === "coordinates");
    if (meta) meta.value = coordString;
    else n.metadata.push(makeMeta("Coordinates", coordString));
    this.notify("structure");
  }

  clearNodeLocation(id) {
    const n = this.node(id);
    if (!n) return;
    n.latitude = null;
    n.longitude = null;
    n.locationName = "";
    this.notify("structure");
  }

  /** A coordinate for EVERY node so all nodes and links are visible on the globe. */
  resolvedLocation(node) {
    this._ensureGeoCache();
    let entry = this._geoByNode.get(node);
    if (!entry) {
      if (node.latitude != null && node.longitude != null) {
        const label = node.locationName || fmtCoord(node.latitude, node.longitude);
        entry = {
          isExact: true,
          result: { latitude: node.latitude, longitude: node.longitude, isExact: true, locationLabel: label },
        };
      } else {
        const parsed = parsedMetadataCoordinate(node);
        if (parsed) {
          entry = {
            isExact: true,
            result: {
              latitude: parsed.lat,
              longitude: parsed.lon,
              isExact: true,
              locationLabel: node.locationName || fmtCoord(parsed.lat, parsed.lon),
            },
          };
        } else {
          const known = lookupKnownPlace(`${node.label} ${node.subtitle} ${node.locationName}`);
          if (known) {
            entry = {
              isExact: true,
              result: { latitude: known.lat, longitude: known.lon, isExact: true, locationLabel: known.name },
            };
          } else {
            let anchorLat = 56.9496;
            let anchorLon = 24.1052;
            const edges = this.connectedEdges(node.id);
            for (let i = 0; i < edges.length; i++) {
              const nb = this.otherNode(edges[i], node.id);
              if (!nb) continue;
              if (nb.latitude != null && nb.longitude != null) {
                anchorLat = nb.latitude;
                anchorLon = nb.longitude;
                break;
              }
              const np = parsedMetadataCoordinate(nb);
              if (np) {
                anchorLat = np.lat;
                anchorLon = np.lon;
                break;
              }
            }
            entry = {
              isExact: false,
              anchorLat,
              anchorLon,
              baseLabel: node.locationName || "Cluster Estimate (Unpinned)",
              x: NaN,
              y: NaN,
              result: null,
            };
          }
        }
      }
      this._geoByNode.set(node, entry);
    }

    if (entry.isExact) return entry.result;

    if (entry.x !== node.x || entry.y !== node.y || !entry.result) {
      const latOffset = clamp(-node.y * 0.012, -18, 18);
      const lonOffset = clamp(node.x * 0.022, -28, 28);
      const lat = clamp(entry.anchorLat + latOffset, -72, 78);
      let lon = entry.anchorLon + lonOffset;
      if (lon > 180) lon -= 360;
      if (lon < -180) lon += 360;
      entry.x = node.x;
      entry.y = node.y;
      entry.result = {
        latitude: lat,
        longitude: lon,
        isExact: false,
        locationLabel: entry.baseLabel,
      };
    }
    return entry.result;
  }

  externalMapURL(service, node = null) {
    const target = node || this.selectedNode;
    let lat;
    let lon;
    let label;
    if (target) {
      const loc = this.resolvedLocation(target);
      lat = loc.latitude;
      lon = loc.longitude;
      label = target.label;
    } else {
      lat = this.globeFocus.lat;
      lon = this.globeFocus.lon;
      label = this.graph.title;
    }
    const q = encodeURIComponent(label);
    switch (service) {
      case "apple":
        return `https://maps.apple.com/?ll=${lat},${lon}&q=${q}&z=14`;
      case "google":
        return `https://www.google.com/maps/search/?api=1&query=${lat},${lon}`;
      default:
        return `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lon}#map=14/${lat}/${lon}`;
    }
  }

  // ---- whole-graph ops -----------------------------------------------------------------------

  loadGraph(graph) {
    this.graph = graph;
    this.invalidateStructure();
    this.selectedId = graph.nodes[0]?.id ?? null;
    this.connectingFromId = null;
    this.hoveredId = null;
    this.resetView();
    this.notify("structure");
  }

  loadSample() {
    const g = sampleGraph();
    this.loadGraph(g);
    const baseId = g.nodes.find((n) => n.type === T.base)?.id ?? null;
    if (this.selectedId !== baseId) {
      this.selectedId = baseId;
      this.notify("select");
    }
  }

  clearGraph() {
    const base = makeNode({
      label: "Primary Target",
      subtitle: "Base Node",
      type: T.base,
      notes: "Central target of the investigation.",
      isPinned: true,
      latitude: 56.9496,
      longitude: 24.1052,
      locationName: "Riga, Latvia",
    });
    this.graph = { title: "New Investigation", nodes: [base], edges: [] };
    this.invalidateStructure();
    this.selectedId = base.id;
    this.connectingFromId = null;
    this.hoveredId = null;
    this.resetView();
    this.notify("structure");
  }

  // ---- force-directed layout (same constants as the macOS app) -------------------------------------

  stepPhysics() {
    if (!this.physics || this.viewMode !== "graph") return false;
    const nodes = this.graph.nodes;
    const count = nodes.length;
    if (count < 2) {
      this.physicsSettled = true;
      return false;
    }

    this._ensureStructure();

    if (count > this._physCap) {
      let cap = this._physCap || 32;
      while (cap < count) cap <<= 1;
      this._physCap = cap;
      this._physPx = new Float64Array(cap);
      this._physPy = new Float64Array(cap);
      this._physFx = new Float64Array(cap);
      this._physFy = new Float64Array(cap);
    }

    const px = this._physPx;
    const py = this._physPy;
    const fx = this._physFx;
    const fy = this._physFy;

    const repulsion = 9500;
    const spring = 0.038;
    const gravity = 0.004;
    const damping = 0.8;

    for (let i = 0; i < count; i++) {
      const n = nodes[i];
      px[i] = n.x;
      py[i] = n.y;
    }
    fx.fill(0, 0, count);
    fy.fill(0, 0, count);

    // O(N^2) pairwise Coulomb repulsion on unboxed Float64Arrays
    for (let i = 0; i < count; i++) {
      const xi = px[i];
      const yi = py[i];
      let fxi = fx[i];
      let fyi = fy[i];
      for (let j = i + 1; j < count; j++) {
        const dx = px[j] - xi;
        const dy = py[j] - yi;
        const rawSq = dx * dx + dy * dy;
        const distSq = rawSq > 400 ? rawSq : 400;
        const f = repulsion / (distSq * Math.sqrt(distSq));
        const fxij = dx * f;
        const fyij = dy * f;
        fxi -= fxij;
        fyi -= fyij;
        fx[j] += fxij;
        fy[j] += fyij;
      }
      fx[i] = fxi;
      fy[i] = fyi;
    }

    // Pre-resolved edge Hooke springs (zero Map allocations)
    const edgeCount = this._physEdgeCount;
    const edgeSrc = this._physEdgeSrc;
    const edgeTgt = this._physEdgeTgt;
    const edgeRest = this._physEdgeRest;
    for (let k = 0; k < edgeCount; k++) {
      const i = edgeSrc[k];
      const j = edgeTgt[k];
      const dx = px[j] - px[i];
      const dy = py[j] - py[i];
      const dSq = dx * dx + dy * dy;
      const dist = dSq > 1 ? Math.sqrt(dSq) : 1;
      const f = (spring * (dist - edgeRest[k])) / dist;
      const fxij = dx * f;
      const fyij = dy * f;
      fx[i] += fxij;
      fy[i] += fyij;
      fx[j] -= fxij;
      fy[j] -= fyij;
    }

    const draggedIdx = this.draggedId ? (this._nodeIndexById.get(this.draggedId) ?? -1) : -1;
    let moved = false;
    for (let i = 0; i < count; i++) {
      const n = nodes[i];
      if (n.isPinned || i === draggedIdx) {
        n.vx = 0;
        n.vy = 0;
        continue;
      }
      let vx = (n.vx + (fx[i] - px[i] * gravity)) * damping;
      let vy = (n.vy + (fy[i] - py[i] * gravity)) * damping;
      const speedSq = vx * vx + vy * vy;
      if (speedSq < 0.0016) {
        // speed < 0.04
        n.vx = 0;
        n.vy = 0;
        continue;
      }
      if (speedSq > 144) {
        // speed > 12
        const scale = 12 / Math.sqrt(speedSq);
        vx *= scale;
        vy *= scale;
      }
      n.vx = vx;
      n.vy = vy;
      n.x = px[i] + vx;
      n.y = py[i] + vy;
      moved = true;
    }

    this.physicsSettled = !moved && draggedIdx < 0;
    return moved;
  }
}

export const store = new Store();
export { ZOOM_MIN, ZOOM_MAX, POINT_TYPES, typeInfo };
