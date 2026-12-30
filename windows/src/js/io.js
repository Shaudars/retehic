// File I/O, external links, clipboard. Uses Tauri when present, browser APIs otherwise
// (so the same frontend can be opened in a normal browser for testing).

import { store } from "./store.js";
import { graphFromJSON, graphToJSONObject } from "./model.js";
import { stableStringify, toast } from "./util.js";

const tauri = () => globalThis.__TAURI__ || null;

export const isTauri = () => !!tauri();

export async function openExternal(url) {
  try {
    const t = tauri();
    if (t?.opener?.openUrl) {
      await t.opener.openUrl(url);
      return;
    }
  } catch (err) {
    console.warn("opener failed, falling back", err);
  }
  window.open(url, "_blank", "noopener");
}

export async function copyText(text) {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    let ok = false;
    try {
      ok = document.execCommand("copy");
    } catch {
      ok = false;
    }
    ta.remove();
    return ok;
  }
}

function downloadBlob(text, filename, type = "application/json") {
  const blob = new Blob([text], { type });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 5000);
}

export async function exportInvestigation() {
  const text = stableStringify(graphToJSONObject(store.graph));
  const filename = `${store.graph.title.replace(/ /g, "_")}.osint.json`;
  const t = tauri();
  try {
    if (t?.dialog?.save && t?.core?.invoke) {
      const path = await t.dialog.save({
        title: "Save OSINT Investigation Graph",
        defaultPath: filename,
        filters: [{ name: "Investigation (JSON)", extensions: ["json"] }],
      });
      if (!path) return;
      await t.core.invoke("write_text_file", { path, contents: text });
      toast(`Saved ${path.split(/[\\/]/).pop()}`);
    } else {
      downloadBlob(text, filename);
      toast(`Exported ${filename}`);
    }
  } catch (err) {
    console.error(err);
    toast(`Could not save: ${err}`, "err");
  }
}

function pickFile(accept, multiple = false) {
  return new Promise((resolve) => {
    const input = document.createElement("input");
    input.type = "file";
    input.accept = accept;
    input.multiple = multiple;
    input.style.display = "none";
    input.addEventListener("change", () => {
      resolve(Array.from(input.files || []));
      input.remove();
    });
    input.addEventListener("cancel", () => {
      resolve([]);
      input.remove();
    });
    document.body.appendChild(input);
    input.click();
  });
}

export async function importInvestigation() {
  const t = tauri();
  try {
    let text;
    if (t?.dialog?.open && t?.core?.invoke) {
      const path = await t.dialog.open({
        title: "Open OSINT Investigation Graph",
        multiple: false,
        directory: false,
        filters: [{ name: "Investigation (JSON)", extensions: ["json"] }],
      });
      if (!path) return;
      text = await t.core.invoke("read_text_file", { path });
    } else {
      const [file] = await pickFile(".json,application/json");
      if (!file) return;
      text = await file.text();
    }
    const graph = graphFromJSON(text);
    store.loadGraph(graph);
    toast(`Opened “${graph.title}” — ${graph.nodes.length} nodes, ${graph.edges.length} links`);
  } catch (err) {
    console.error(err);
    toast(`Could not open file: ${err.message || err}`, "err");
  }
}

// ---- pictures ---------------------------------------------------------------------------------

function loadImage(file) {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(file);
    const img = new Image();
    img.onload = () => {
      URL.revokeObjectURL(url);
      resolve(img);
    };
    img.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error(`Cannot read image ${file.name}`));
    };
    img.src = url;
  });
}

/** Re-encode to JPEG (quality 0.82, like the macOS app) and cap the longest side to keep files small. */
async function compressToJPEGBase64(file, maxSide = 2048) {
  let source;
  let nw;
  let nh;
  let bitmap = null;
  if (typeof createImageBitmap === "function") {
    try {
      bitmap = await createImageBitmap(file);
      source = bitmap;
      nw = bitmap.width;
      nh = bitmap.height;
    } catch {
      bitmap = null;
    }
  }
  if (!source) {
    const img = await loadImage(file);
    source = img;
    nw = img.naturalWidth;
    nh = img.naturalHeight;
  }
  const scale = Math.min(1, maxSide / Math.max(nw, nh));
  const w = Math.max(1, Math.round(nw * scale));
  const h = Math.max(1, Math.round(nh * scale));
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext("2d", { alpha: false });
  ctx.fillStyle = "#fff";
  ctx.fillRect(0, 0, w, h);
  ctx.drawImage(source, 0, 0, w, h);
  if (bitmap) bitmap.close();
  const dataUrl = canvas.toDataURL("image/jpeg", 0.82);
  canvas.width = 0;
  canvas.height = 0;
  return dataUrl.slice(dataUrl.indexOf(",") + 1);
}

export async function addPictureFiles(nodeId, files) {
  const pics = [];
  for (const f of files) {
    try {
      pics.push({ title: f.name.replace(/\.[^.]+$/, ""), imageData: await compressToJPEGBase64(f) });
    } catch (err) {
      toast(String(err.message || err), "err");
    }
  }
  if (pics.length) {
    store.addPictures(nodeId, pics);
    toast(`Added ${pics.length} picture${pics.length > 1 ? "s" : ""}`);
  }
}

export async function pickAndAddPictures(nodeId) {
  const files = await pickFile("image/*", true);
  if (files.length) await addPictureFiles(nodeId, files);
}
