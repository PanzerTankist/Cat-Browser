'use strict';

const TRACKING_PARAMS = new Set([
  'utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content', 'utm_id',
  'fbclid', 'gclid', 'dclid', 'yclid', 'msclkid', 'mc_cid', 'mc_eid',
  'si', 'igshid', 'ref', 'ref_src', 'ref_url', 'spm', '_hsenc', '_hsmi', 'mkt_tok'
]);

const torToggle = document.getElementById('torToggle');
const macosToggle = document.getElementById('macosToggle');
const darkToggle = document.getElementById('darkToggle');
const siteHostEl = document.getElementById('siteHost');
const cleanCopyBtn = document.getElementById('cleanCopyBtn');
const clearSiteBtn = document.getElementById('clearSiteBtn');
const toastEl = document.getElementById('toast');

let activeTab = null;
let activeUrl = null;

function showToast(msg) {
  toastEl.textContent = msg;
  setTimeout(() => {
    if (toastEl.textContent === msg) toastEl.textContent = '';
  }, 2200);
}

function cleanTrackingUrl(rawUrl) {
  try {
    const u = new URL(rawUrl);
    let removed = 0;
    for (const key of Array.from(u.searchParams.keys())) {
      if (TRACKING_PARAMS.has(key.toLowerCase()) || key.toLowerCase().startsWith('utm_')) {
        u.searchParams.delete(key);
        removed++;
      }
    }
    return { url: u.toString(), removed };
  } catch (_) {
    return { url: rawUrl, removed: 0 };
  }
}

async function init() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  activeTab = tab || null;

  let isHttp = false;
  if (activeTab && activeTab.url) {
    try {
      const parsed = new URL(activeTab.url);
      if (parsed.protocol === 'http:' || parsed.protocol === 'https:') {
        activeUrl = parsed;
        isHttp = true;
        siteHostEl.textContent = parsed.hostname;
      } else {
        siteHostEl.textContent = 'Cat Browser internal page';
      }
    } catch (_) {}
  }

  darkToggle.disabled = !isHttp;
  cleanCopyBtn.disabled = !isHttp;
  clearSiteBtn.disabled = !isHttp;

  chrome.runtime.sendMessage({ type: 'GET_TOR_STATE' }, (resp) => {
    if (resp) torToggle.checked = Boolean(resp.enabled);
  });

  chrome.storage.local.get({ macosSpoof: false, darkSites: {} }, (data) => {
    macosToggle.checked = Boolean(data.macosSpoof);
    if (isHttp && activeUrl) {
      darkToggle.checked = Boolean(data.darkSites && data.darkSites[activeUrl.hostname]);
    }
  });
}

torToggle.addEventListener('change', () => {
  const enabled = torToggle.checked;
  chrome.runtime.sendMessage({ type: 'SET_TOR', enabled }, () => {
    showToast(enabled ? 'Built-in Tor enabled' : 'Direct connection enabled');
  });
});

macosToggle.addEventListener('change', () => {
  const enabled = macosToggle.checked;
  chrome.runtime.sendMessage({ type: 'SET_MACOS_SPOOF', enabled }, () => {
    showToast(enabled ? 'macOS spoof active — reloading tab' : 'Native OS restored — reloading tab');
    if (activeTab && activeUrl) {
      chrome.tabs.reload(activeTab.id);
    }
  });
});

darkToggle.addEventListener('change', () => {
  if (!activeUrl) return;
  const host = activeUrl.hostname;
  const enabled = darkToggle.checked;
  chrome.storage.local.get({ darkSites: {} }, (data) => {
    const map = Object.assign({}, data.darkSites || {});
    if (enabled) map[host] = true;
    else delete map[host];
    chrome.storage.local.set({ darkSites: map }, () => {
      showToast(enabled ? `Dark mode ON for ${host}` : `Dark mode OFF for ${host}`);
    });
  });
});

cleanCopyBtn.addEventListener('click', async () => {
  if (!activeTab || !activeTab.url) return;
  const { url, removed } = cleanTrackingUrl(activeTab.url);
  try {
    await navigator.clipboard.writeText(url);
    showToast(removed > 0 ? `Copied clean URL (-${removed} trackers)` : 'Copied clean URL!');
  } catch (_) {
    showToast('Clipboard blocked');
  }
});

clearSiteBtn.addEventListener('click', () => {
  if (!activeUrl || !activeTab) return;
  chrome.runtime.sendMessage({ type: 'CLEAR_SITE_DATA', origin: activeUrl.origin }, () => {
    showToast(`Cleared cookies & storage for ${activeUrl.hostname}`);
    chrome.tabs.reload(activeTab.id);
  });
});

init();
