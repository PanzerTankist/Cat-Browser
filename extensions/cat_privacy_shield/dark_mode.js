(() => {
  'use strict';

  const STYLE_ID = 'cat-browser-force-dark-style';
  const DARK_CSS = `
    html {
      filter: invert(0.92) hue-rotate(180deg) !important;
      background-color: #111216 !important;
    }
    img, video, picture, canvas, svg image, iframe, [style*="background-image"] {
      filter: invert(1) hue-rotate(180deg) !important;
    }
  `;

  function setDark(enabled) {
    let el = document.getElementById(STYLE_ID);
    if (enabled) {
      if (!el) {
        el = document.createElement('style');
        el.id = STYLE_ID;
        el.textContent = DARK_CSS;
        (document.head || document.documentElement).appendChild(el);
      }
    } else if (el) {
      el.remove();
    }
  }

  const host = location.hostname;
  if (!host) return;

  chrome.storage.local.get({ darkSites: {} }, (data) => {
    if (data.darkSites && data.darkSites[host]) {
      setDark(true);
    }
  });

  chrome.storage.onChanged.addListener((changes, area) => {
    if (area === 'local' && changes.darkSites) {
      const map = changes.darkSites.newValue || {};
      setDark(Boolean(map[host]));
    }
  });
})();
