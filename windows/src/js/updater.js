// In-app GitHub Release update checker, notification banner, and 1-click zero-terminal installer.
// Uses native Tauri Rust commands for SHA-256-verified in-place update & automatic relaunch,
// with a pure-fetch fallback when previewing in a standalone browser (`npm run serve`).

import { store } from "./store.js";
import { graphFromJSON, graphToJSONObject } from "./model.js";
import { svg } from "./icons.js";
import { esc, stableStringify, toast } from "./util.js";
import { openExternal } from "./io.js";

const GITHUB_REPO = "Shaudars/retehic";
const SKIPPED_KEY = "retehic.updater.skippedVersion";
const FALLBACK_VERSION = "1.1.0";
const POLL_INTERVAL_MS = 15 * 60 * 1000; // 15 minutes
const FOCUS_RECHECK_MS = 10 * 60 * 1000; // 10 minutes

const tauri = () => globalThis.__TAURI__ || null;

export function parseSemverParts(raw) {
  const s = String(raw || "")
    .trim()
    .replace(/^[vV]/, "")
    .split("-")[0];
  return s.split(".").map((p) => Number.parseInt(p, 10) || 0);
}

export function isNewerVersion(remote, local) {
  const r = parseSemverParts(remote);
  const l = parseSemverParts(local);
  const len = Math.max(r.length, l.length, 3);
  for (let i = 0; i < len; i++) {
    const rv = r[i] || 0;
    const lv = l[i] || 0;
    if (rv !== lv) return rv > lv;
  }
  return false;
}

function summarizeNotes(raw) {
  const lines = String(raw || "")
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter((l) => l && !l.startsWith(">") && !l.startsWith("**macOS") && !l.startsWith("**Windows"));
  if (!lines.length) return "New release available on GitHub.";
  const clean = lines[0].replace(/\*\*/g, "").replace(/`/g, "");
  return clean.length > 160 ? `${clean.slice(0, 157)}…` : clean;
}

async function checkViaBrowserFetch(localVersion) {
  const bust = Date.now();
  try {
    const res = await fetch(`https://github.com/${GITHUB_REPO}/releases/latest/download/latest.json?t=${bust}`, {
      cache: "no-store",
      headers: { Accept: "application/json" },
    });
    if (res.ok) {
      const m = await res.json();
      if (!isNewerVersion(m.version, localVersion)) {
        return { currentVersion: localVersion, installMode: "browser", available: false };
      }
      const asset = m.windowsInstaller || m.windowsPortable;
      if (asset?.url) {
        return {
          currentVersion: localVersion,
          installMode: "browser",
          available: true,
          version: m.version,
          tag: m.tag || `v${m.version}`,
          notes: (m.notes || "").trim(),
          publishedAt: m.publishedAt || null,
          commit: m.commit || null,
          releasePageUrl: m.htmlUrl || `https://github.com/${GITHUB_REPO}/releases/latest`,
          downloadUrl: asset.url,
          sha256: asset.sha256 || null,
        };
      }
    }
  } catch {
    /* fallback to GitHub REST API */
  }

  const res = await fetch(`https://api.github.com/repos/${GITHUB_REPO}/releases/latest`, {
    cache: "no-store",
    headers: { Accept: "application/vnd.github+json" },
  });
  if (res.status === 404) {
    return { currentVersion: localVersion, installMode: "browser", available: false };
  }
  if (!res.ok) {
    throw new Error(`GitHub update check returned HTTP ${res.status}`);
  }
  const rel = await res.json();
  if (rel.draft) {
    return { currentVersion: localVersion, installMode: "browser", available: false };
  }
  const remoteVer = String(rel.tag_name || "").replace(/^[vV]/, "");
  if (!isNewerVersion(remoteVer, localVersion)) {
    return { currentVersion: localVersion, installMode: "browser", available: false };
  }
  const assets = Array.isArray(rel.assets) ? rel.assets : [];
  const winAsset =
    assets.find((a) => /setup\.exe$/i.test(a.name)) ||
    assets.find((a) => /\.exe$/i.test(a.name));
  if (!winAsset) {
    return { currentVersion: localVersion, installMode: "browser", available: false };
  }
  return {
    currentVersion: localVersion,
    installMode: "browser",
    available: true,
    version: remoteVer,
    tag: rel.tag_name,
    notes: summarizeNotes(rel.body || rel.name || ""),
    publishedAt: rel.published_at || null,
    commit: null,
    releasePageUrl: rel.html_url || `https://github.com/${GITHUB_REPO}/releases/latest`,
    downloadUrl: winAsset.browser_download_url,
    sha256: null,
  };
}

class UpdaterController {
  constructor() {
    this.currentVersion = FALLBACK_VERSION;
    this.installMode = "portable";
    this.availableUpdate = null;
    this.phase = "idle"; // idle | checking | available | up-to-date | downloading | installing | error
    this.progressPct = 0;
    this.errorMessage = "";
    this.visible = false;
    this.busy = false;
    this.dismissedSessionVersion = null;
    this.lastCheckedAt = 0;
    this.autoHideTimer = null;

    this.cardEl = null;
    this.toolbarBtnEl = null;
    this._progressUnlisten = null;
  }

  get skippedVersion() {
    try {
      return localStorage.getItem(SKIPPED_KEY) || null;
    } catch {
      return null;
    }
  }

  set skippedVersion(v) {
    try {
      if (v) localStorage.setItem(SKIPPED_KEY, v);
      else localStorage.removeItem(SKIPPED_KEY);
    } catch {
      /* ignore storage restrictions */
    }
  }

  async init({ cardEl, toolbarBtnEl }) {
    this.cardEl = cardEl;
    this.toolbarBtnEl = toolbarBtnEl;

    if (this.toolbarBtnEl) {
      this.toolbarBtnEl.addEventListener("click", () => this.showBanner());
    }
    if (this.cardEl) {
      this.cardEl.addEventListener("click", (e) => this.onCardClick(e));
    }

    // Subscribe to Tauri streaming download progress events if running natively
    const t = tauri();
    if (t?.event?.listen) {
      try {
        this._progressUnlisten = await t.event.listen("retehic://update-progress", (ev) => {
          const p = ev?.payload;
          if (!p) return;
          this.progressPct = Number(p.percent) || 0;
          if (p.stage === "installing" || p.stage === "verifying") {
            this.phase = "installing";
          } else if (this.phase === "downloading" || this.phase === "installing") {
            this.phase = "downloading";
          }
          this.render();
        });
      } catch {
        /* ignore if unavailable */
      }
    }

    // Restore workspace snapshot if we just relaunched from an in-app self-update
    await this.restorePendingSessionIfPresent();

    // Delayed startup check + periodic 15-min check + window focus check
    setTimeout(() => {
      this.checkForUpdates(false);
    }, 2500);

    setInterval(() => {
      this.checkForUpdates(false);
    }, POLL_INTERVAL_MS);

    window.addEventListener("focus", () => {
      if (Date.now() - this.lastCheckedAt >= FOCUS_RECHECK_MS) {
        this.checkForUpdates(false);
      }
    });
  }

  async restorePendingSessionIfPresent() {
    const t = tauri();
    if (!t?.core?.invoke) return;
    try {
      const savedJson = await t.core.invoke("consume_pending_update_session");
      if (savedJson) {
        const restoredGraph = graphFromJSON(savedJson);
        store.loadGraph(restoredGraph);
        toast("Update complete — restored your active investigation");
      }
    } catch (err) {
      console.warn("Could not restore pending update session", err);
    }
  }

  showBanner() {
    if (this.availableUpdate) {
      this.phase = "available";
      this.visible = true;
      this.render();
    } else {
      this.checkForUpdates(true);
    }
  }

  dismissForNow() {
    if (this.availableUpdate?.version) {
      this.dismissedSessionVersion = this.availableUpdate.version;
    }
    this.visible = false;
    this.render();
  }

  skipCurrentUpdate() {
    if (this.availableUpdate?.version) {
      this.skippedVersion = this.availableUpdate.version;
      this.dismissedSessionVersion = this.availableUpdate.version;
    }
    this.visible = false;
    this.render();
  }

  async checkForUpdates(userInitiated = false) {
    if (this.busy) return;
    this.busy = true;
    clearTimeout(this.autoHideTimer);

    if (userInitiated) {
      this.phase = "checking";
      this.visible = true;
      this.render();
    }

    try {
      const t = tauri();
      const info = t?.core?.invoke
        ? await t.core.invoke("check_for_updates")
        : await checkViaBrowserFetch(this.currentVersion);

      this.lastCheckedAt = Date.now();
      if (info.currentVersion) this.currentVersion = info.currentVersion;
      if (info.installMode) this.installMode = info.installMode;

      if (info.available && info.version && info.downloadUrl) {
        const prevNotified = this.availableUpdate?.version === info.version;
        this.availableUpdate = {
          version: info.version,
          tag: info.tag || `v${info.version}`,
          notes: info.notes || "",
          publishedAt: info.publishedAt || null,
          commit: info.commit || null,
          releasePageUrl: info.releasePageUrl || `https://github.com/${GITHUB_REPO}/releases/latest`,
          downloadUrl: info.downloadUrl,
          sha256: info.sha256 || null,
        };
        this.phase = "available";

        const shouldPopup =
          userInitiated ||
          (this.dismissedSessionVersion !== info.version && this.skippedVersion !== info.version);

        if (shouldPopup) {
          this.visible = true;
          if (!userInitiated && !prevNotified) {
            this.tryDesktopNotification(this.availableUpdate);
          }
        }
      } else {
        this.availableUpdate = null;
        if (userInitiated) {
          this.phase = "up-to-date";
          this.visible = true;
          this.autoHideTimer = setTimeout(() => {
            if (this.phase === "up-to-date") {
              this.visible = false;
              this.phase = "idle";
              this.render();
            }
          }, 3500);
        } else if (this.phase === "checking") {
          this.phase = "idle";
        }
      }
    } catch (err) {
      if (userInitiated) {
        this.errorMessage = String(err?.message || err);
        this.phase = "error";
        this.visible = true;
      }
    } finally {
      this.busy = false;
      this.render();
    }
  }

  tryDesktopNotification(update) {
    try {
      if (typeof Notification !== "undefined" && Notification.permission === "granted") {
        const n = new Notification(`retehic ${update.tag} Available`, {
          body: update.notes || "Click Update & Relaunch inside retehic to upgrade without the terminal.",
        });
        n.onclick = () => {
          window.focus();
          this.showBanner();
        };
      }
    } catch {
      /* ignore */
    }
  }

  async installUpdate() {
    if (!this.availableUpdate || this.busy) return;
    const t = tauri();
    if (!t?.core?.invoke) {
      // Browser preview fallback: download installer directly
      openExternal(this.availableUpdate.downloadUrl);
      return;
    }

    this.busy = true;
    clearTimeout(this.autoHideTimer);
    this.progressPct = 0;
    this.phase = "downloading";
    this.visible = true;
    this.render();

    try {
      const sessionJson = stableStringify(graphToJSONObject(store.graph));
      await t.core.invoke("install_update", {
        downloadUrl: this.availableUpdate.downloadUrl,
        expectedSha256: this.availableUpdate.sha256,
        sessionJson,
      });
      this.phase = "installing";
      this.render();
    } catch (err) {
      this.busy = false;
      this.errorMessage = String(err?.message || err);
      this.phase = "error";
      this.render();
    }
  }

  onCardClick(e) {
    const btn = e.target.closest("[data-u]");
    if (!btn) return;
    switch (btn.dataset.u) {
      case "close":
        this.dismissForNow();
        break;
      case "skip":
        this.skipCurrentUpdate();
        break;
      case "install":
        this.installUpdate();
        break;
      case "notes":
        if (this.availableUpdate?.releasePageUrl) openExternal(this.availableUpdate.releasePageUrl);
        break;
      case "retry":
        if (this.availableUpdate) this.installUpdate();
        else this.checkForUpdates(true);
        break;
    }
  }

  render() {
    if (this.toolbarBtnEl) {
      if (this.availableUpdate) {
        this.toolbarBtnEl.hidden = false;
        this.toolbarBtnEl.innerHTML = `${svg("download", 14, "#081018", 2.2)}<span>Update ${esc(this.availableUpdate.tag)}</span>`;
        this.toolbarBtnEl.title = `Install retehic ${this.availableUpdate.tag}`;
      } else {
        this.toolbarBtnEl.hidden = true;
      }
    }

    if (!this.cardEl) return;
    if (!this.visible || this.phase === "idle") {
      this.cardEl.hidden = true;
      this.cardEl.className = "update-card glass";
      return;
    }

    this.cardEl.hidden = false;
    const tone = this.phase === "error" ? " is-err" : this.phase === "up-to-date" ? " is-ok" : "";
    this.cardEl.className = `update-card glass${tone}`;

    const closeBtn = `<button class="icon-btn small" data-u="close" aria-label="Dismiss">${svg("x", 13)}</button>`;

    if (this.phase === "checking") {
      this.cardEl.innerHTML = `
        <div class="uc-row">
          <span class="uc-spin">${svg("refresh", 16, "#40d9e0")}</span>
          <div class="uc-col"><b>Checking GitHub for Updates…</b><small class="muted">Current version: v${esc(this.currentVersion)}</small></div>
          ${closeBtn}
        </div>`;
      return;
    }

    if (this.phase === "up-to-date") {
      this.cardEl.innerHTML = `
        <div class="uc-row">
          <span class="uc-ico ok">${svg("check", 16, "#30d158", 2.3)}</span>
          <div class="uc-col"><b>retehic is Up to Date</b><small class="muted">Running latest version v${esc(this.currentVersion)}</small></div>
          ${closeBtn}
        </div>`;
      return;
    }

    if (this.phase === "downloading") {
      const pct = Math.max(0, Math.min(100, Math.round(this.progressPct)));
      this.cardEl.innerHTML = `
        <div class="uc-head">
          <span class="uc-ico">${svg("download", 16, "#40d9e0")}</span>
          <b>Downloading Update…</b>
          <span class="grow"></span>
          <span class="uc-pct">${pct}%</span>
        </div>
        <div class="uc-bar"><div class="uc-bar-fill" style="width:${pct}%"></div></div>
        <small class="muted">Your open investigation will be restored automatically after relaunch.</small>`;
      return;
    }

    if (this.phase === "installing") {
      this.cardEl.innerHTML = `
        <div class="uc-row">
          <span class="uc-spin">${svg("refresh", 16, "#40d9e0")}</span>
          <div class="uc-col"><b>Installing &amp; Relaunching…</b><small class="muted">Verifying SHA-256 checksum and applying update</small></div>
        </div>`;
      return;
    }

    if (this.phase === "error") {
      this.cardEl.innerHTML = `
        <div class="uc-row">
          <span class="uc-ico err">${svg("x", 15, "#ff5d5d", 2.2)}</span>
          <div class="uc-col"><b>Update Failed</b><small class="muted">${esc(this.errorMessage)}</small></div>
          ${closeBtn}
        </div>
        <div class="uc-actions">
          <button class="btn primary small" data-u="retry">${svg("refresh", 13)}<span>Retry</span></button>
          ${this.availableUpdate ? `<button class="btn small" data-u="notes">${svg("external", 13)}<span>Download in Browser</span></button>` : ""}
        </div>`;
      return;
    }

    const u = this.availableUpdate;
    if (!u) return;
    const isNative = !!tauri()?.core?.invoke;
    const commitSuffix = u.commit ? ` • Commit ${esc(u.commit)}` : "";
    this.cardEl.innerHTML = `
      <div class="uc-row">
        <span class="uc-ico">${svg("download", 17, "#40d9e0")}</span>
        <div class="uc-col">
          <div class="uc-title-row"><b>Update Available</b><span class="uc-tag">${esc(u.tag)}</span></div>
          <small class="muted">Installed: v${esc(this.currentVersion)}${commitSuffix}</small>
        </div>
        ${closeBtn}
      </div>
      ${u.notes ? `<div class="uc-notes">${esc(u.notes)}</div>` : ""}
      <div class="uc-actions">
        <button class="btn uc-install small" data-u="install">${svg(isNative ? "refresh" : "download", 13, "#081018", 2.2)}<span>${isNative ? "Update &amp; Relaunch" : "Download Update"}</span></button>
        <button class="btn small" data-u="notes"><span>Notes</span></button>
        <span class="grow"></span>
        <button class="link-btn" data-u="skip">Skip</button>
      </div>`;
  }
}

export const updater = new UpdaterController();
