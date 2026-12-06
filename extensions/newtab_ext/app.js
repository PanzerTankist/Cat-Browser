(() => {
  "use strict";

  const STORAGE = {
    links: "null_ntp_links_v3",
    prefs: "null_ntp_prefs_v3",
    focus: "null_ntp_focus_v3"
  };

  const ENGINES = [
    { id: "ddg", label: "DuckDuckGo", url: "https://duckduckgo.com/?q=" },
    { id: "brave", label: "Brave", url: "https://search.brave.com/search?q=" },
    { id: "sp", label: "Startpage", url: "https://www.startpage.com/do/search?q=" }
  ];

  const DEFAULT_LINKS = [
    { name: "GitHub", url: "https://github.com" },
    { name: "YouTube", url: "https://www.youtube.com" },
    { name: "Wikipedia", url: "https://ru.wikipedia.org" },
    { name: "Telegram", url: "https://web.telegram.org" }
  ];

  const DEFAULT_PREFS = {
    surface: "paper",
    engine: "ddg",
    showTopbar: true,
    showClock: true,
    showSearch: true,
    showFocus: false,
    showTiles: true,
    showSeconds: false
  };

  const $ = (id) => document.getElementById(id);

  const topbar = $("topbar");
  const clockWrap = $("clockWrap");
  const clockEl = $("clock");
  const dateEl = $("date");
  const searchForm = $("searchForm");
  const searchInput = $("searchInput");
  const engineBtn = $("engineBtn");
  const focusWrap = $("focusWrap");
  const focusInput = $("focusInput");
  const tilesWrap = $("tilesWrap");
  const tilesGrid = $("tilesGrid");
  const settingsBtn = $("settingsBtn");
  const settingsPopover = $("settingsPopover");
  const optTopbar = $("optTopbar");
  const optClock = $("optClock");
  const optSearch = $("optSearch");
  const optFocus = $("optFocus");
  const optTiles = $("optTiles");
  const toneBtns = Array.from(document.querySelectorAll(".tone-btn"));
  const linkModal = $("linkModal");
  const linkModalForm = $("linkModalForm");
  const linkNameInput = $("linkName");
  const linkUrlInput = $("linkUrl");
  const cancelModalBtn = $("cancelModalBtn");

  function loadPrefs() {
    try {
      const raw = localStorage.getItem(STORAGE.prefs);
      return raw ? { ...DEFAULT_PREFS, ...JSON.parse(raw) } : { ...DEFAULT_PREFS };
    } catch {
      return { ...DEFAULT_PREFS };
    }
  }

  function savePrefs() {
    localStorage.setItem(STORAGE.prefs, JSON.stringify(prefs));
  }

  function loadLinks() {
    try {
      const raw = localStorage.getItem(STORAGE.links);
      if (!raw) return [...DEFAULT_LINKS];
      const parsed = JSON.parse(raw);
      return Array.isArray(parsed) ? parsed : [...DEFAULT_LINKS];
    } catch {
      return [...DEFAULT_LINKS];
    }
  }

  function saveLinks(links) {
    localStorage.setItem(STORAGE.links, JSON.stringify(links));
  }

  let prefs = loadPrefs();

  function normalizeUrl(raw) {
    const value = raw.trim();
    if (!value) return "";
    if (/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(value)) return value;
    return "https://" + value;
  }

  function looksLikeUrl(query) {
    if (/\s/.test(query)) return false;
    if (/^(https?:\/\/|file:\/\/|chrome:\/\/)/i.test(query)) return true;
    if (/^localhost(:\d+)?(\/.*)?$/i.test(query)) return true;
    if (/^\d{1,3}(\.\d{1,3}){3}(:\d+)?(\/.*)?$/.test(query)) return true;
    return /^[a-zA-Z0-9-]+(\.[a-zA-Z]{2,})(:\d+)?(\/.*)?$/.test(query);
  }

  function getMonogram(name) {
    const clean = (name || "?").trim();
    const words = clean.split(/\s+/).filter(Boolean);
    if (words.length >= 2) {
      return (words[0][0] + words[1][0]).toUpperCase();
    }
    return clean.slice(0, 2).toUpperCase();
  }

  function renderClock() {
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    const ss = String(now.getSeconds()).padStart(2, "0");

    clockEl.textContent = prefs.showSeconds ? `${hh}:${mm}:${ss}` : `${hh}:${mm}`;
    clockEl.setAttribute("datetime", now.toISOString());

    dateEl.textContent = new Intl.DateTimeFormat(navigator.language || "ru-RU", {
      weekday: "short",
      day: "numeric",
      month: "long"
    }).format(now);
  }

  function applyPrefs() {
    document.body.dataset.surface = prefs.surface;
    topbar.classList.toggle("is-hidden", !prefs.showTopbar);
    clockWrap.classList.toggle("is-hidden", !prefs.showClock);
    searchForm.classList.toggle("is-hidden", !prefs.showSearch);
    focusWrap.classList.toggle("is-hidden", !prefs.showFocus);
    tilesWrap.classList.toggle("is-hidden", !prefs.showTiles);

    optTopbar.checked = prefs.showTopbar;
    optClock.checked = prefs.showClock;
    optSearch.checked = prefs.showSearch;
    optFocus.checked = prefs.showFocus;
    optTiles.checked = prefs.showTiles;

    toneBtns.forEach((btn) => {
      btn.classList.toggle("is-active", btn.dataset.tone === prefs.surface);
    });

    const engine = ENGINES.find((e) => e.id === prefs.engine) || ENGINES[0];
    engineBtn.textContent = engine.label;
    savePrefs();
  }

  function openAddModal() {
    linkNameInput.value = "";
    linkUrlInput.value = "";
    linkModal.showModal();
    linkNameInput.focus();
  }

  function renderTiles() {
    const links = loadLinks();
    tilesGrid.textContent = "";

    links.forEach((item, idx) => {
      const tile = document.createElement("a");
      tile.className = "tile";
      tile.href = item.url;
      tile.rel = "noopener noreferrer";

      if (idx < 9) {
        const keyHint = document.createElement("span");
        keyHint.className = "tile-key";
        keyHint.textContent = String(idx + 1);
        tile.appendChild(keyHint);
      }

      const icon = document.createElement("span");
      icon.className = "tile-icon";
      icon.textContent = getMonogram(item.name);

      const label = document.createElement("span");
      label.className = "tile-label";
      label.textContent = item.name;

      const rm = document.createElement("button");
      rm.type = "button";
      rm.className = "tile-remove";
      rm.title = "Удалить";
      rm.textContent = "×";
      rm.addEventListener("click", (ev) => {
        ev.preventDefault();
        ev.stopPropagation();
        saveLinks(loadLinks().filter((_, i) => i !== idx));
        renderTiles();
      });

      tile.append(icon, label, rm);
      tilesGrid.appendChild(tile);
    });

    const addBtn = document.createElement("button");
    addBtn.type = "button";
    addBtn.className = "tile tile-add";
    addBtn.title = "Добавить ярлык";

    const addIcon = document.createElement("span");
    addIcon.className = "tile-icon";
    addIcon.innerHTML =
      '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>';

    const addLabel = document.createElement("span");
    addLabel.className = "tile-label";
    addLabel.textContent = "Добавить";

    addBtn.append(addIcon, addLabel);
    addBtn.addEventListener("click", openAddModal);
    tilesGrid.appendChild(addBtn);
  }

  searchForm.addEventListener("submit", (ev) => {
    ev.preventDefault();
    const raw = searchInput.value.trim();
    if (!raw) return;

    const bang = raw.match(/^!([bds])\s+(.+)$/i);
    if (bang) {
      const map = { d: ENGINES[0].url, b: ENGINES[1].url, s: ENGINES[2].url };
      window.location.href = map[bang[1].toLowerCase()] + encodeURIComponent(bang[2]);
      return;
    }

    if (looksLikeUrl(raw)) {
      window.location.href = normalizeUrl(raw);
      return;
    }

    const active = ENGINES.find((e) => e.id === prefs.engine) || ENGINES[0];
    window.location.href = active.url + encodeURIComponent(raw);
  });

  engineBtn.addEventListener("click", () => {
    const idx = ENGINES.findIndex((e) => e.id === prefs.engine);
    prefs.engine = ENGINES[(idx + 1) % ENGINES.length].id;
    applyPrefs();
    searchInput.focus();
  });

  clockWrap.addEventListener("click", () => {
    prefs.showSeconds = !prefs.showSeconds;
    savePrefs();
    renderClock();
  });

  focusInput.value = localStorage.getItem(STORAGE.focus) || "";
  focusInput.addEventListener("input", () => {
    localStorage.setItem(STORAGE.focus, focusInput.value);
  });

  settingsBtn.addEventListener("click", (ev) => {
    ev.stopPropagation();
    settingsPopover.hidden = !settingsPopover.hidden;
  });

  document.addEventListener("click", (ev) => {
    if (!settingsPopover.hidden && !settingsPopover.contains(ev.target) && !settingsBtn.contains(ev.target)) {
      settingsPopover.hidden = true;
    }
  });

  toneBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      prefs.surface = btn.dataset.tone;
      applyPrefs();
    });
  });

  optTopbar.addEventListener("change", () => { prefs.showTopbar = optTopbar.checked; applyPrefs(); });
  optClock.addEventListener("change", () => { prefs.showClock = optClock.checked; applyPrefs(); });
  optSearch.addEventListener("change", () => { prefs.showSearch = optSearch.checked; applyPrefs(); });
  optFocus.addEventListener("change", () => { prefs.showFocus = optFocus.checked; applyPrefs(); });
  optTiles.addEventListener("change", () => { prefs.showTiles = optTiles.checked; applyPrefs(); });

  cancelModalBtn.addEventListener("click", () => linkModal.close());

  linkModalForm.addEventListener("submit", (ev) => {
    ev.preventDefault();
    const name = linkNameInput.value.trim();
    const url = normalizeUrl(linkUrlInput.value);
    if (!name || !url) return;

    const links = loadLinks();
    links.push({ name, url });
    saveLinks(links);
    renderTiles();
    linkModal.close();
  });

  document.addEventListener("keydown", (ev) => {
    if (ev.key === "/" && prefs.showSearch && document.activeElement !== searchInput && document.activeElement !== focusInput && !linkModal.open) {
      ev.preventDefault();
      searchInput.focus();
      searchInput.select();
    } else if (ev.key === "Escape" && !settingsPopover.hidden) {
      settingsPopover.hidden = true;
    } else if (ev.altKey && /^[1-9]$/.test(ev.key) && !linkModal.open) {
      const links = loadLinks();
      const target = links[Number(ev.key) - 1];
      if (target) {
        ev.preventDefault();
        window.location.href = target.url;
      }
    }
  });

  applyPrefs();
  renderClock();
  setInterval(renderClock, 1000);
  renderTiles();
})();
