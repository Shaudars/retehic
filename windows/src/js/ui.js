// Tiny UI toolkit: context menus, dropdowns, modals.

import { esc } from "./util.js";
import { svg } from "./icons.js";

let openMenus = [];

export function closeMenus() {
  for (const m of openMenus) m.remove();
  openMenus = [];
}

function buildMenu(items, depth = 0) {
  const menu = document.createElement("div");
  menu.className = "menu";
  menu.setAttribute("role", "menu");
  for (const item of items) {
    if (item.divider) {
      const hr = document.createElement("div");
      hr.className = "menu-sep";
      menu.appendChild(hr);
      continue;
    }
    const row = document.createElement("button");
    row.type = "button";
    row.className = `menu-item${item.danger ? " danger" : ""}${item.checked ? " checked" : ""}`;
    row.setAttribute("role", "menuitem");
    row.innerHTML = `<span class="menu-ico">${item.icon ? svg(item.icon, 15) : ""}</span><span class="menu-label">${esc(item.label)}</span>${
      item.submenu ? `<span class="menu-arrow">${svg("chevron", 13)}</span>` : item.hint ? `<span class="menu-hint">${esc(item.hint)}</span>` : ""
    }`;
    if (item.disabled) row.disabled = true;

    if (item.submenu) {
      let sub = null;
      const openSub = () => {
        if (sub && sub.isConnected) return;
        sub = buildMenu(item.submenu, depth + 1);
        document.body.appendChild(sub);
        openMenus.push(sub);
        const r = row.getBoundingClientRect();
        placeMenu(sub, r.right - 4, r.top - 4, r.left + 4);
      };
      row.addEventListener("mouseenter", () => {
        closeDeeper(menu);
        openSub();
        row._sub = () => sub;
      });
      row.addEventListener("click", openSub);
    } else {
      row.addEventListener("mouseenter", () => closeDeeper(menu));
      row.addEventListener("click", () => {
        closeMenus();
        item.run?.();
      });
    }
    menu.appendChild(row);
  }
  menu._depth = depth;
  return menu;
}

function closeDeeper(menu) {
  const d = menu._depth ?? 0;
  openMenus = openMenus.filter((m) => {
    if ((m._depth ?? 0) > d) {
      m.remove();
      return false;
    }
    return true;
  });
  for (const row of menu.querySelectorAll(".menu-item")) row._sub = null;
}

function placeMenu(menu, x, y, altRight) {
  menu.style.left = "0px";
  menu.style.top = "0px";
  const r = menu.getBoundingClientRect();
  let left = x;
  let top = y;
  if (left + r.width > window.innerWidth - 6) left = Math.max(6, (altRight ?? x) - r.width);
  if (top + r.height > window.innerHeight - 6) top = Math.max(6, window.innerHeight - r.height - 6);
  menu.style.left = `${left}px`;
  menu.style.top = `${top}px`;
}

export function showMenu(x, y, items) {
  closeMenus();
  const menu = buildMenu(items);
  document.body.appendChild(menu);
  openMenus.push(menu);
  placeMenu(menu, x, y);
  // close on next outside interaction
  setTimeout(() => {
    const off = (e) => {
      if (openMenus.some((m) => m.contains(e.target))) return;
      closeMenus();
      window.removeEventListener("pointerdown", off, true);
      window.removeEventListener("keydown", key, true);
      window.removeEventListener("blur", blur);
    };
    const key = (e) => {
      if (e.key === "Escape") {
        closeMenus();
        window.removeEventListener("pointerdown", off, true);
        window.removeEventListener("keydown", key, true);
        window.removeEventListener("blur", blur);
      }
    };
    const blur = () => {
      closeMenus();
      window.removeEventListener("pointerdown", off, true);
      window.removeEventListener("keydown", key, true);
      window.removeEventListener("blur", blur);
    };
    window.addEventListener("pointerdown", off, true);
    window.addEventListener("keydown", key, true);
    window.addEventListener("blur", blur);
  }, 0);
}

/** Open a dropdown menu anchored below an element. */
export function dropdown(anchor, items) {
  const r = anchor.getBoundingClientRect();
  showMenu(r.left, r.bottom + 4, items);
}

/** Simple modal. Returns { el, close }. */
export function modal({ title, body, wide = false, onClose } = {}) {
  const overlay = document.createElement("div");
  overlay.className = "modal-overlay";
  overlay.innerHTML = `<div class="modal${wide ? " wide" : ""}" role="dialog" aria-modal="true">
    <div class="modal-head"><h3>${esc(title || "")}</h3><button class="icon-btn modal-close" aria-label="Close">${svg("x", 16)}</button></div>
    <div class="modal-body"></div></div>`;
  const bodyEl = overlay.querySelector(".modal-body");
  if (typeof body === "string") bodyEl.innerHTML = body;
  else if (body) bodyEl.appendChild(body);
  const close = () => {
    overlay.remove();
    window.removeEventListener("keydown", onKey, true);
    onClose?.();
  };
  const onKey = (e) => {
    if (e.key === "Escape") {
      e.stopPropagation();
      close();
    }
  };
  overlay.addEventListener("pointerdown", (e) => {
    if (e.target === overlay) close();
  });
  overlay.querySelector(".modal-close").addEventListener("click", close);
  window.addEventListener("keydown", onKey, true);
  document.body.appendChild(overlay);
  return { el: overlay, body: bodyEl, close };
}
