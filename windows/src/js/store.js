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

class Store {
  constructor() {
    this.listeners = new Set();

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

  // ---- events --------------------------------------------------------------------------

  on(fn) {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  }

  notify(reason = "structure") {
    for (const fn of this.listeners) fn(reason);
  }

  // ---- lookups -------------------------------------------------------------------------

  get selectedNode() {
    return this.selectedId ? this.node(this.selectedId) : null;
  }

  node(id) {
    return this.graph.nodes.find((n) => n.id === id) || null;
  }

  select(id) {
    this.selectedId = id;
    this.notify("select");
  }

  connectedEdges(id) {
    return this.graph.edges.filter((e) => e.sourceId === id || e.targetId === id);
  }

  otherNode(edge, fromId) {
    return this.node(edge.sourceId === fromId ? edge.targetId : edge.sourceId);
  }

  areNeighbours(a, b) {
    return this.graph.edges.some(
      (e) => (e.sourceId === a && e.targetId === b) || (e.sourceId === b && e.targetId === a),
    );
  }

  get availableGroups() {
    return this.graph.nodes.filter((n) => n.type === T.group);
  }

  get availableFolders() {
    return this.graph.nodes.filter((n) => n.type === T.folder);
  }

  get geotaggedCount() {
    return this.graph.nodes.filter(hasExplicitCoordinates).length;
  }

  // ---- directory filtering ---------------------------------------------------------------

  matchesFilter(node) {
    if (this.onlyGeotagged && !hasExplicitCoordinates(node)) return false;
    if (this.typeFilter && node.type !== this.typeFilter) return false;
    const q = this.searchText.trim().toLowerCase();
    if (!q) return true;
    const has = (s) => String(s).toLowerCase().includes(q);
    if (has(node.label) || has(node.subtitle) || has(node.locationName) || has(node.notes) || has(node.type)) {
      return true;
    }
    if (node.metadata.some((m) => has(m.key) || has(m.value))) return true;
    if (node.pictures.some((p) => has(p.title))) return true;
    if (node.groupedNodes.some((g) => has(g.label) || has(g.subtitle))) return true;
    return false;
  }

  sortedNodes(nodes) {
    const byName = (a, b) => a.label.localeCompare(b.label, undefined, { sensitivity: "base" });
    switch (this.sortOrder) {
      case "alphabetical":
        return [...nodes].sort(byName);
      case "connections":
        return [...nodes].sort((a, b) => this.connectedEdges(b.id).length - this.connectedEdges(a.id).length);
      case "geotagged":
        return [...nodes].sort((a, b) => {
          const ga = hasExplicitCoordinates(a);
          const gb = hasExplicitCoordinates(b);
          if (ga !== gb) return ga ? -1 : 1;
          return byName(a, b);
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
    this.notify("props");
  }

  // ---- mutation: groups ------------------------------------------------------------------

  combineNode(nodeId, groupId) {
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
    for (const original of this.graph.edges) {
      const edge = { ...original };
      if (edge.sourceId === nodeId) edge.sourceId = groupId;
      if (edge.targetId === nodeId) edge.targetId = groupId;
      if (edge.sourceId === edge.targetId) continue;
      const exists = updated.some(
        (u) =>
          (u.sourceId === edge.sourceId && u.targetId === edge.targetId) ||
          (u.sourceId === edge.targetId && u.targetId === edge.sourceId),
      );
      if (!exists) updated.push(edge);
    }
    this.graph.edges = updated;
    this.graph.nodes = this.graph.nodes.filter((n) => n.id !== nodeId);
    this.selectedId = groupId;
    this.notify("structure");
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
    for (const id of nodeIds) this.combineNode(id, group.id);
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
    const e = this.graph.edges.find((x) => x.id === edgeId);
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
  }

  endDrag(id) {
    if (this.draggedId === id) this.draggedId = null;
  }

  // ---- view / zoom -------------------------------------------------------------------------

  animateView(zoom, pan, ms = 350) {
    this.anim = { from: { zoom: this.zoom, pan: { ...this.pan } }, to: { zoom, pan }, t0: performance.now(), ms };
  }

  tickAnim(now) {
    if (!this.anim) return false;
    const { from, to, t0, ms } = this.anim;
    const t = clamp((now - t0) / ms, 0, 1);
    const e = 1 - Math.pow(1 - t, 3);
    this.zoom = from.zoom + (to.zoom - from.zoom) * e;
    this.pan = { x: from.pan.x + (to.pan.x - from.pan.x) * e, y: from.pan.y + (to.pan.y - from.pan.y) * e };
    if (t >= 1) this.anim = null;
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
    this.selectedId = id;
    if (this.viewMode === "graph") {
      const zoom = street ? Math.max(this.zoom, 1.35) : this.zoom;
      this.animateView(zoom, { x: -target.x * zoom, y: -target.y * zoom });
      this.notify("select");
    } else {
      const loc = this.resolvedLocation(target);
      const switchedProvider = street && this.globeProvider === "globe";
      if (switchedProvider) this.globeProvider = "osm";
      this.globeFocus = { lat: loc.latitude, lon: loc.longitude, street, k: 4.5, n: this.globeFocus.n + 1 };
      if (switchedProvider) this.notify("provider");
      this.notify("globe-focus");
      this.notify("select");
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
    if (node.latitude != null && node.longitude != null) {
      const label = node.locationName || fmtCoord(node.latitude, node.longitude);
      return { latitude: node.latitude, longitude: node.longitude, isExact: true, locationLabel: label };
    }
    const parsed = parsedMetadataCoordinate(node);
    if (parsed) {
      return {
        latitude: parsed.lat,
        longitude: parsed.lon,
        isExact: true,
        locationLabel: node.locationName || fmtCoord(parsed.lat, parsed.lon),
      };
    }
    const known = lookupKnownPlace(`${node.label} ${node.subtitle} ${node.locationName}`);
    if (known) return { latitude: known.lat, longitude: known.lon, isExact: true, locationLabel: known.name };

    let anchorLat = 56.9496;
    let anchorLon = 24.1052;
    for (const edge of this.connectedEdges(node.id)) {
      const nb = this.otherNode(edge, node.id);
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
    const latOffset = clamp(-node.y * 0.012, -18, 18);
    const lonOffset = clamp(node.x * 0.022, -28, 28);
    const lat = clamp(anchorLat + latOffset, -72, 78);
    let lon = anchorLon + lonOffset;
    if (lon > 180) lon -= 360;
    if (lon < -180) lon += 360;
    return {
      latitude: lat,
      longitude: lon,
      isExact: false,
      locationLabel: node.locationName || "Cluster Estimate (Unpinned)",
    };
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
    this.selectedId = graph.nodes[0]?.id ?? null;
    this.connectingFromId = null;
    this.hoveredId = null;
    this.resetView();
    this.notify("structure");
  }

  loadSample() {
    const g = sampleGraph();
    this.loadGraph(g);
    this.selectedId = g.nodes.find((n) => n.type === T.base)?.id ?? null;
    this.notify("select");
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
    this.selectedId = base.id;
    this.connectingFromId = null;
    this.resetView();
    this.notify("structure");
  }

  // ---- force-directed layout (same constants as the macOS app) -------------------------------------

  stepPhysics() {
    if (!this.physics || this.viewMode !== "graph") return false;
    const nodes = this.graph.nodes;
    const count = nodes.length;
    if (count < 2) return false;

    const repulsion = 9500;
    const spring = 0.038;
    const idealBase = 175;
    const idealPoint = 140;
    const gravity = 0.004;
    const damping = 0.8;

    const fx = new Float64Array(count);
    const fy = new Float64Array(count);

    for (let i = 0; i < count; i++) {
      for (let j = i + 1; j < count; j++) {
        const dx = nodes[j].x - nodes[i].x;
        const dy = nodes[j].y - nodes[i].y;
        const distSq = Math.max(dx * dx + dy * dy, 400);
        const dist = Math.sqrt(distSq);
        const force = repulsion / distSq;
        const ux = dx / dist;
        const uy = dy / dist;
        fx[i] -= ux * force;
        fy[i] -= uy * force;
        fx[j] += ux * force;
        fy[j] += uy * force;
      }
    }

    const index = new Map(nodes.map((n, i) => [n.id, i]));
    for (const edge of this.graph.edges) {
      const i = index.get(edge.sourceId);
      const j = index.get(edge.targetId);
      if (i === undefined || j === undefined) continue;
      const dx = nodes[j].x - nodes[i].x;
      const dy = nodes[j].y - nodes[i].y;
      const dist = Math.max(Math.sqrt(dx * dx + dy * dy), 1);
      const touchesBase = nodes[i].type === T.base || nodes[j].type === T.base;
      const rest = touchesBase ? idealBase : idealPoint;
      const force = spring * (dist - rest);
      const ux = dx / dist;
      const uy = dy / dist;
      fx[i] += ux * force;
      fy[i] += uy * force;
      fx[j] -= ux * force;
      fy[j] -= uy * force;
    }

    for (let i = 0; i < count; i++) {
      fx[i] -= nodes[i].x * gravity;
      fy[i] -= nodes[i].y * gravity;
    }

    let moved = false;
    for (let i = 0; i < count; i++) {
      const n = nodes[i];
      if (n.isPinned || n.id === this.draggedId) {
        n.vx = 0;
        n.vy = 0;
        continue;
      }
      let vx = (n.vx + fx[i]) * damping;
      let vy = (n.vy + fy[i]) * damping;
      const speed = Math.sqrt(vx * vx + vy * vy);
      if (speed > 12) {
        vx = (vx / speed) * 12;
        vy = (vy / speed) * 12;
      }
      if (speed < 0.04) {
        n.vx = 0;
        n.vy = 0;
        continue;
      }
      n.vx = vx;
      n.vy = vy;
      n.x += vx;
      n.y += vy;
      moved = true;
    }
    return moved;
  }
}

export const store = new Store();
export { ZOOM_MIN, ZOOM_MAX, POINT_TYPES, typeInfo };
