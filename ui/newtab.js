(() => {
  "use strict";

  const KEY_LINKS = "null_native_ntp_links_v1";
  const KEY_PREFS = "null_native_ntp_prefs_v1";

  const IS_RU = /^ru\b/i.test(navigator.language || "");
  const T = IS_RU
    ? {
        remove: "Удалить",
        addTitle: "Добавить ярлык",
        newShortcut: "Новый ярлык"
      }
    : {
        remove: "Remove",
        addTitle: "Add shortcut",
        newShortcut: "Add shortcut"
      };

  const DEFAULT_PREFS = {
    tone: "white",
    showClock: false,
    showTiles: true,
    showSeconds: false
  };

  const $ = (id) => document.getElementById(id);
  const SVG_NS = "http://www.w3.org/2000/svg";

  const clockWrap = $("clockWrap");
  const clockEl = $("clock");
  const dateEl = $("date");
  const tilesGrid = $("tilesGrid");
  const fab = $("fab");
  const pop = $("pop");
  const optClock = $("optClock");
  const optTiles = $("optTiles");
  const toneBtns = Array.from(document.querySelectorAll(".tone-btn"));
  const modal = $("modal");
  const modalForm = $("modalForm");
  const inName = $("inName");
  const inUrl = $("inUrl");
  const btnCancel = $("btnCancel");
  const btnUploadBg = $("btnUploadBg");
  const btnClearBg = $("btnClearBg");
  const inBgFile = $("inBgFile");

  const BG_DB_NAME = "cat_ntp_bg_db";
  const BG_STORE = "bg";
  let currentBgObjectUrl = null;

  function openBgDb() {
    return new Promise((resolve, reject) => {
      const req = indexedDB.open(BG_DB_NAME, 1);
      req.onupgradeneeded = () => {
        if (!req.result.objectStoreNames.contains(BG_STORE)) {
          req.result.createObjectStore(BG_STORE);
        }
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
  }

  async function saveBgBlob(blob) {
    const db = await openBgDb();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(BG_STORE, "readwrite");
      tx.objectStore(BG_STORE).put(blob, "wallpaper");
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
  }

  async function loadBgBlob() {
    try {
      const db = await openBgDb();
      return await new Promise((resolve, reject) => {
        const tx = db.transaction(BG_STORE, "readonly");
        const req = tx.objectStore(BG_STORE).get("wallpaper");
        req.onsuccess = () => resolve(req.result || null);
        req.onerror = () => reject(req.error);
      });
    } catch {
      return null;
    }
  }

  async function clearBgBlob() {
    try {
      const db = await openBgDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction(BG_STORE, "readwrite");
        tx.objectStore(BG_STORE).delete("wallpaper");
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error);
      });
    } catch {}
  }

  function applyBgBlob(blob) {
    if (currentBgObjectUrl) {
      URL.revokeObjectURL(currentBgObjectUrl);
      currentBgObjectUrl = null;
    }
    if (blob) {
      currentBgObjectUrl = URL.createObjectURL(blob);
      document.body.style.backgroundImage = `url("${currentBgObjectUrl}")`;
      document.body.classList.add("has-bg");
    } else {
      document.body.style.backgroundImage = "";
      document.body.classList.remove("has-bg");
    }
  }

  function loadPrefs() {
    try {
      const raw = localStorage.getItem(KEY_PREFS);
      return raw ? { ...DEFAULT_PREFS, ...JSON.parse(raw) } : { ...DEFAULT_PREFS };
    } catch {
      return { ...DEFAULT_PREFS };
    }
  }

  function loadLinks() {
    try {
      const raw = localStorage.getItem(KEY_LINKS);
      if (!raw) return [];
      const parsed = JSON.parse(raw);
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }

  let prefs = loadPrefs();

  function savePrefs() {
    try { localStorage.setItem(KEY_PREFS, JSON.stringify(prefs)); } catch {}
  }

  function saveLinks(links) {
    try { localStorage.setItem(KEY_LINKS, JSON.stringify(links)); } catch {}
  }

  function normalizeUrl(raw) {
    const v = raw.trim();
    if (!v) return "";
    if (/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(v)) return v;
    return "https://" + v;
  }

  function monogram(name) {
    const clean = (name || "?").trim();
    const parts = clean.split(/\s+/).filter(Boolean);
    if (parts.length >= 2) return (parts[0][0] + parts[1][0]).toUpperCase();
    return clean.slice(0, 2).toUpperCase();
  }

  function makePlusSvg() {
    const svg = document.createElementNS(SVG_NS, "svg");
    svg.setAttribute("width", "16");
    svg.setAttribute("height", "16");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "2");
    svg.setAttribute("stroke-linecap", "round");

    const l1 = document.createElementNS(SVG_NS, "line");
    l1.setAttribute("x1", "12");
    l1.setAttribute("y1", "5");
    l1.setAttribute("x2", "12");
    l1.setAttribute("y2", "19");

    const l2 = document.createElementNS(SVG_NS, "line");
    l2.setAttribute("x1", "5");
    l2.setAttribute("y1", "12");
    l2.setAttribute("x2", "19");
    l2.setAttribute("y2", "12");

    svg.appendChild(l1);
    svg.appendChild(l2);
    return svg;
  }

  function renderClock() {
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    const ss = String(now.getSeconds()).padStart(2, "0");
    clockEl.textContent = prefs.showSeconds ? `${hh}:${mm}:${ss}` : `${hh}:${mm}`;
    dateEl.textContent = new Intl.DateTimeFormat(navigator.language || "ru-RU", {
      weekday: "short",
      day: "numeric",
      month: "long"
    }).format(now);
  }

  function applyPrefs() {
    document.body.dataset.tone = prefs.tone;
    clockWrap.classList.toggle("is-hidden", !prefs.showClock);
    tilesGrid.classList.toggle("is-hidden", !prefs.showTiles);
    optClock.checked = prefs.showClock;
    optTiles.checked = prefs.showTiles;
    toneBtns.forEach((b) => b.classList.toggle("is-active", b.dataset.tone === prefs.tone));
    savePrefs();
  }

  function openModal() {
    inName.value = "";
    inUrl.value = "";
    modal.showModal();
    inName.focus();
  }

  function renderTiles() {
    const links = loadLinks();
    tilesGrid.textContent = "";

    links.forEach((item, idx) => {
      const a = document.createElement("a");
      a.className = "tile";
      a.href = item.url;
      a.rel = "noopener noreferrer";

      const box = document.createElement("span");
      box.className = "tile-box";

      const fallbackText = monogram(item.name);
      const img = document.createElement("img");
      img.className = "tile-fav";
      img.alt = "";
      let triedDirect = false;
      img.addEventListener("error", () => {
        if (!triedDirect) {
          triedDirect = true;
          try {
            const u = new URL(item.url);
            img.src = `${u.origin}/favicon.ico`;
            return;
          } catch {}
        }
        img.remove();
        box.textContent = fallbackText;
      });
      img.src = `chrome://favicon2/?size=32&scaleFactor=2x&pageUrl=${encodeURIComponent(item.url)}`;
      box.appendChild(img);

      const label = document.createElement("span");
      label.className = "tile-label";
      label.textContent = item.name;

      const rm = document.createElement("button");
      rm.type = "button";
      rm.className = "tile-rm";
      rm.title = T.remove;
      rm.textContent = "×";
      rm.addEventListener("click", (ev) => {
        ev.preventDefault();
        ev.stopPropagation();
        saveLinks(loadLinks().filter((_, i) => i !== idx));
        renderTiles();
      });

      a.append(box, label, rm);
      tilesGrid.appendChild(a);
    });

    const addBtn = document.createElement("button");
    addBtn.type = "button";
    addBtn.className = "tile";
    addBtn.title = T.addTitle;

    const addBox = document.createElement("span");
    addBox.className = "tile-box";
    addBox.appendChild(makePlusSvg());

    const addLabel = document.createElement("span");
    addLabel.className = "tile-label";
    addLabel.textContent = T.newShortcut;

    addBtn.append(addBox, addLabel);
    addBtn.addEventListener("click", openModal);
    tilesGrid.appendChild(addBtn);
  }

  clockWrap.addEventListener("click", () => {
    prefs.showSeconds = !prefs.showSeconds;
    savePrefs();
    renderClock();
  });

  fab.addEventListener("click", (ev) => {
    ev.stopPropagation();
    pop.hidden = !pop.hidden;
  });

  document.addEventListener("click", (ev) => {
    if (!pop.hidden && !pop.contains(ev.target) && !fab.contains(ev.target)) {
      pop.hidden = true;
    }
  });

  toneBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      prefs.tone = btn.dataset.tone;
      applyPrefs();
    });
  });

  optClock.addEventListener("change", () => {
    prefs.showClock = optClock.checked;
    applyPrefs();
  });

  optTiles.addEventListener("change", () => {
    prefs.showTiles = optTiles.checked;
    applyPrefs();
  });

  btnCancel.addEventListener("click", () => modal.close());

  modalForm.addEventListener("submit", (ev) => {
    ev.preventDefault();
    const name = inName.value.trim();
    const url = normalizeUrl(inUrl.value);
    if (!name || !url) return;
    const links = loadLinks();
    links.push({ name, url });
    saveLinks(links);
    renderTiles();
    modal.close();
  });

  if (btnUploadBg && inBgFile) {
    btnUploadBg.addEventListener("click", () => inBgFile.click());
    inBgFile.addEventListener("change", async () => {
      const file = inBgFile.files && inBgFile.files[0];
      if (!file) return;
      try {
        await saveBgBlob(file);
        applyBgBlob(file);
      } catch {}
      inBgFile.value = "";
    });
  }

  if (btnClearBg) {
    btnClearBg.addEventListener("click", async () => {
      await clearBgBlob();
      applyBgBlob(null);
    });
  }

  document.addEventListener("keydown", (ev) => {
    if (ev.key === "Escape" && !pop.hidden) pop.hidden = true;
  });

  applyPrefs();
  loadBgBlob().then(applyBgBlob);
  renderClock();
  setInterval(renderClock, 1000);
  renderTiles();
})();
