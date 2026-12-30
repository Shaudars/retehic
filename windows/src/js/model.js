// Data model. The JSON layout is intentionally identical to the macOS app's Codable output
// so investigation files open on both platforms.

import { uid } from "./util.js";

export const NODE_TYPES = [
  { key: "Base Target", icon: "base", color: "#f55c5c", radius: 30 },
  { key: "Group", icon: "group", color: "#40d9e0", radius: 24 },
  { key: "Folder", icon: "folder", color: "#fac738", radius: 24 },
  { key: "Account", icon: "account", color: "#59a6fa", radius: 18 },
  { key: "Person", icon: "person", color: "#ad7afa", radius: 18 },
  { key: "Place", icon: "place", color: "#47d194", radius: 18 },
  { key: "Name / Alias", icon: "name", color: "#f59e40", radius: 18 },
  { key: "Event", icon: "event", color: "#f27ab8", radius: 18 },
  { key: "Point / Note", icon: "custom", color: "#94a8c2", radius: 18 },
];

export const TYPE_BY_KEY = Object.fromEntries(NODE_TYPES.map((t) => [t.key, t]));
export const POINT_TYPES = ["Account", "Person", "Place", "Name / Alias", "Event", "Point / Note"];

export const T = {
  base: "Base Target",
  group: "Group",
  folder: "Folder",
  account: "Account",
  person: "Person",
  place: "Place",
  name: "Name / Alias",
  event: "Event",
  custom: "Point / Note",
};

export const typeInfo = (key) => TYPE_BY_KEY[key] || TYPE_BY_KEY[T.custom];
export const isGroupContainer = (n) => n.type === T.group || n.type === T.folder;

// ---- Coordinates -----------------------------------------------------------------------

function parseCoordComponent(rawPart) {
  const str = rawPart.trim();
  if (!str) return null;
  let negative = str.charCodeAt(0) === 45; // '-'
  let cleaned = "";
  for (let i = 0; i < str.length; i++) {
    const c = str.charCodeAt(i);
    if ((c >= 48 && c <= 57) || c === 46) {
      cleaned += str[i];
    } else if (c === 83 || c === 115 || c === 87 || c === 119) {
      // S, s, W, w
      negative = true;
    }
  }
  if (cleaned === "") return null;
  const val = Number(cleaned);
  if (Number.isNaN(val)) return null;
  return negative ? -Math.abs(val) : val;
}

/** Same rules as OSINTNode.parseCoordinatePair in the Swift app. */
export function parseCoordinatePair(raw) {
  if (raw === null || raw === undefined || raw === "") return null;
  const s = typeof raw === "string" ? raw : String(raw);
  const c1 = s.indexOf(",");
  if (c1 < 0) return null;
  const c2 = s.indexOf(",", c1 + 1);
  const lat = parseCoordComponent(s.slice(0, c1));
  if (lat === null || lat < -90 || lat > 90) return null;
  const lon = parseCoordComponent(c2 < 0 ? s.slice(c1 + 1) : s.slice(c1 + 1, c2));
  if (lon === null || lon < -180 || lon > 180) return null;
  return { lat, lon };
}

const META_COORD_KEY_RE = /coord|lat|gps|loc/i;

export function parsedMetadataCoordinate(node) {
  const meta = node.metadata;
  for (let i = 0; i < meta.length; i++) {
    const item = meta[i];
    if (META_COORD_KEY_RE.test(item.key)) {
      const parsed = parseCoordinatePair(item.value);
      if (parsed) return parsed;
    }
  }
  return null;
}

export function hasExplicitCoordinates(node) {
  if (node.latitude != null && node.longitude != null) return true;
  return parsedMetadataCoordinate(node) !== null;
}

export const BUILT_IN_CITIES = [
  ["Riga, Latvia", ["riga", "latvia"], 56.9496, 24.1052],
  ["Tallinn, Estonia", ["tallinn", "estonia"], 59.437, 24.7536],
  ["Vilnius, Lithuania", ["vilnius", "lithuania"], 54.6872, 25.2797],
  ["Helsinki, Finland", ["helsinki", "finland"], 60.1699, 24.9384],
  ["Stockholm, Sweden", ["stockholm", "sweden"], 59.3293, 18.0686],
  ["Oslo, Norway", ["oslo", "norway"], 59.9139, 10.7522],
  ["Warsaw, Poland", ["warsaw", "poland"], 52.2297, 21.0122],
  ["Berlin, Germany", ["berlin", "germany"], 52.52, 13.405],
  ["Frankfurt, Germany", ["frankfurt"], 50.1109, 8.6821],
  ["Amsterdam, Netherlands", ["amsterdam", "netherlands"], 52.3676, 4.9041],
  ["London, United Kingdom", ["london", "uk", "united kingdom"], 51.5072, -0.1276],
  ["Paris, France", ["paris", "france"], 48.8566, 2.3522],
  ["Geneva, Switzerland", ["geneva", "switzerland", "zurich"], 46.2044, 6.1432],
  ["Kyiv, Ukraine", ["kyiv", "kiev", "ukraine"], 50.4501, 30.5234],
  ["New York, USA", ["new york", "nyc"], 40.7128, -74.006],
  ["San Francisco, USA", ["san francisco", "silicon valley"], 37.7749, -122.4194],
  ["Washington, D.C., USA", ["washington"], 38.9072, -77.0369],
  ["Tokyo, Japan", ["tokyo", "japan"], 35.6762, 139.6503],
  ["Singapore", ["singapore"], 1.3521, 103.8198],
  ["Sydney, Australia", ["sydney", "australia"], -33.8688, 151.2093],
].map(([name, keywords, lat, lon]) => ({
  name,
  keywords,
  lat,
  lon,
  // Whole-word matching so short keywords such as "uk" or "nyc" don't fire inside other words.
  patterns: keywords.map((k) => new RegExp(`(^|[^a-z0-9])${k.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}([^a-z0-9]|$)`)),
}));

export function lookupKnownPlace(text) {
  if (!text) return null;
  const lower = String(text).toLowerCase();
  for (let i = 0; i < BUILT_IN_CITIES.length; i++) {
    const city = BUILT_IN_CITIES[i];
    const kw = city.keywords;
    for (let j = 0; j < kw.length; j++) {
      if (lower.includes(kw[j]) && city.patterns[j].test(lower)) {
        return { name: city.name, lat: city.lat, lon: city.lon };
      }
    }
  }
  return null;
}

// ---- Constructors ----------------------------------------------------------------------

export function makeNode(partial) {
  return {
    id: uid(),
    label: "",
    subtitle: "",
    type: T.custom,
    notes: "",
    metadata: [],
    pictures: [],
    groupedNodes: [],
    x: 0,
    y: 0,
    vx: 0,
    vy: 0,
    isPinned: false,
    latitude: null,
    longitude: null,
    locationName: "",
    ...partial,
  };
}

export const makeMeta = (key, value) => ({ id: uid(), key, value });
export const makeEdge = (sourceId, targetId, label = "") => ({ id: uid(), sourceId, targetId, label });

// ---- JSON (de)serialisation -----------------------------------------------------------

// Investigation files can come from other people, and these two fields end up inside HTML attributes.
const safeId = (v) => String(v).toUpperCase().replace(/[^A-Z0-9_-]/g, "");
const safeBase64 = (v) => String(v).replace(/[^A-Za-z0-9+/=]/g, "");

/** Normalise a decoded node, tolerating missing optional keys exactly like the Swift decoder. */
function normaliseNode(raw) {
  if (!raw || typeof raw.label !== "string") throw new Error("Node is missing a label");
  if (!TYPE_BY_KEY[raw.type]) throw new Error(`Unknown node type: ${raw.type}`);
  const num = (v, d = 0) => (typeof v === "number" && Number.isFinite(v) ? v : d);
  const optNum = (v) => (typeof v === "number" && Number.isFinite(v) ? v : null);
  return {
    id: (typeof raw.id === "string" && safeId(raw.id)) || uid(),
    label: raw.label,
    subtitle: raw.subtitle ?? "",
    type: raw.type,
    notes: raw.notes ?? "",
    metadata: (raw.metadata ?? []).map((m) => ({
      id: (typeof m.id === "string" && safeId(m.id)) || uid(),
      key: String(m.key ?? ""),
      value: String(m.value ?? ""),
    })),
    pictures: (raw.pictures ?? []).map((p) => ({
      id: (typeof p.id === "string" && safeId(p.id)) || uid(),
      title: String(p.title ?? ""),
      imageData: safeBase64(p.imageData ?? ""),
    })),
    groupedNodes: (raw.groupedNodes ?? []).map(normaliseNode),
    x: num(raw.x),
    y: num(raw.y),
    vx: num(raw.vx),
    vy: num(raw.vy),
    isPinned: !!raw.isPinned,
    latitude: optNum(raw.latitude),
    longitude: optNum(raw.longitude),
    locationName: raw.locationName ?? "",
  };
}

export function graphFromJSON(text) {
  const raw = JSON.parse(text);
  if (!raw || typeof raw !== "object" || !Array.isArray(raw.nodes)) {
    throw new Error("Not a retehic investigation file");
  }
  const nodes = raw.nodes.map(normaliseNode);
  const edges = (raw.edges ?? []).map((e) => {
    if (!e.sourceId || !e.targetId) throw new Error("Edge is missing sourceId/targetId");
    return {
      id: (typeof e.id === "string" && safeId(e.id)) || uid(),
      sourceId: safeId(e.sourceId),
      targetId: safeId(e.targetId),
      label: e.label ?? "",
    };
  });
  return { title: raw.title ?? "Imported Investigation", nodes, edges };
}

/** Shape the graph for export: optional coordinates are omitted when unset (as Swift does). */
export function graphToJSONObject(graph) {
  const outNode = (n) => {
    const o = {
      id: n.id,
      label: n.label,
      subtitle: n.subtitle,
      type: n.type,
      notes: n.notes,
      metadata: n.metadata.map((m) => ({ id: m.id, key: m.key, value: m.value })),
      pictures: n.pictures.map((p) => ({ id: p.id, title: p.title, imageData: p.imageData })),
      groupedNodes: n.groupedNodes.map(outNode),
      x: n.x,
      y: n.y,
      vx: n.vx,
      vy: n.vy,
      isPinned: n.isPinned,
      locationName: n.locationName,
    };
    if (n.latitude != null) o.latitude = n.latitude;
    if (n.longitude != null) o.longitude = n.longitude;
    return o;
  };
  return {
    title: graph.title,
    nodes: graph.nodes.map(outNode),
    edges: graph.edges.map((e) => ({ id: e.id, sourceId: e.sourceId, targetId: e.targetId, label: e.label })),
  };
}

// ---- Sample case -----------------------------------------------------------------------

export function sampleGraph() {
  const baseId = uid();
  const acc1Id = uid();
  const acc2Id = uid();
  const name1Id = uid();
  const place1Id = uid();
  const group1Id = uid();
  const folder1Id = uid();

  const member1 = makeNode({
    label: "M. Kovalenko",
    subtitle: "Frequent Collaborator",
    type: T.person,
    notes: "Co-authored 3 repositories and interacted frequently on security mailing lists.",
    metadata: [makeMeta("Role", "Co-maintainer")],
    latitude: 59.3293,
    longitude: 18.0686,
    locationName: "Stockholm, Sweden",
  });
  const member2 = makeNode({
    label: "zc99@proton.me",
    subtitle: "PGP Contact Email",
    type: T.account,
    notes: "Listed in Git commit metadata and keyserver entry.",
    metadata: [makeMeta("Key ID", "0x8F92A1C4")],
    latitude: 46.2044,
    longitude: 6.1432,
    locationName: "Geneva, Switzerland",
  });

  const nodes = [
    makeNode({
      id: baseId,
      label: 'Target: "ZeroCool"',
      subtitle: "Primary Subject",
      type: T.base,
      notes: "Main target of investigation. Linked across multiple developer forums and social handles.",
      metadata: [makeMeta("Status", "Active"), makeMeta("Confidence", "High")],
      x: 0,
      y: 0,
      isPinned: true,
      latitude: 56.9496,
      longitude: 24.1052,
      locationName: "Riga, Latvia (Primary Ops)",
    }),
    makeNode({
      id: acc1Id,
      label: "github.com/zc-dev99",
      subtitle: "GitHub Account",
      type: T.account,
      notes: "Public commit history reveals timezone UTC+2 and personal email in early commits.",
      metadata: [makeMeta("Platform", "GitHub"), makeMeta("Created", "2021-04-12")],
      x: -180,
      y: -110,
      latitude: 59.437,
      longitude: 24.7536,
      locationName: "Tallinn, Estonia (SSH Relay)",
    }),
    makeNode({
      id: acc2Id,
      label: "@zerocool_sec",
      subtitle: "X / Twitter",
      type: T.account,
      notes: "Bio references same PGP fingerprint as GitHub profile.",
      metadata: [makeMeta("Platform", "X"), makeMeta("Followers", "1,420")],
      x: 190,
      y: -95,
      latitude: 50.1109,
      longitude: 8.6821,
      locationName: "Frankfurt, Germany (Exit Node)",
    }),
    makeNode({
      id: name1Id,
      label: "Alex V. Mercer",
      subtitle: "Possible Legal Name",
      type: T.name,
      notes: "Found in domain WHOIS archive from 2020 before privacy guard was enabled.",
      metadata: [makeMeta("Source", "Historical WHOIS")],
      x: -170,
      y: 120,
      latitude: 54.6872,
      longitude: 25.2797,
      locationName: "Vilnius, Lithuania (WHOIS Record)",
    }),
    makeNode({
      id: place1Id,
      label: "Riga, Latvia",
      subtitle: "Location / Timezone",
      type: T.place,
      notes: "Matched via photo EXIF landmarks and consistent UTC+2 activity window.",
      metadata: [makeMeta("Coordinates", "56.9496° N, 24.1052° E")],
      x: 185,
      y: 135,
      latitude: 56.9475,
      longitude: 24.1064,
      locationName: "Riga Old Town, Latvia",
    }),
    makeNode({
      id: group1Id,
      label: "Known Associates & Contacts",
      subtitle: "Combined Node Group",
      type: T.group,
      notes: "Collection of linked contributor identities and contact endpoints combined into one group.",
      groupedNodes: [member1, member2],
      x: -20,
      y: -210,
      latitude: 59.3293,
      longitude: 18.0686,
      locationName: "Stockholm Cluster, Sweden",
    }),
    makeNode({
      id: folder1Id,
      label: "Evidence Screenshots",
      subtitle: "Picture Folder",
      type: T.folder,
      notes: "Folder containing captured profile screenshots, avatars, and EXIF landmark photos.",
      x: 20,
      y: 215,
      latitude: 60.1699,
      longitude: 24.9384,
      locationName: "Helsinki Archive Server, Finland",
    }),
  ];

  const edges = [
    makeEdge(baseId, acc1Id, "owns"),
    makeEdge(baseId, acc2Id, "operates"),
    makeEdge(baseId, name1Id, "alias / identity"),
    makeEdge(baseId, place1Id, "located in"),
    makeEdge(baseId, group1Id, "network cluster"),
    makeEdge(baseId, folder1Id, "evidence folder"),
    makeEdge(acc1Id, group1Id, "linked contacts"),
  ];

  return { title: "Operation ZeroCool", nodes, edges };
}
