'use strict';

const MACOS_UA =
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36';
const MACOS_RULE_ID = 9001;
const MACOS_SCRIPT_ID = 'cat_macos_spoof_main';

function applyProxyMode(torEnabled) {
  if (!chrome.proxy || !chrome.proxy.settings) return;
  if (torEnabled) {
    chrome.proxy.settings.set({
      value: {
        mode: 'fixed_servers',
        rules: {
          singleProxy: {
            scheme: 'socks5',
            host: '127.0.0.1',
            port: 9050
          },
          bypassList: ['127.0.0.1', 'localhost', '<local>']
        }
      },
      scope: 'regular'
    });
  } else {
    chrome.proxy.settings.set({
      value: { mode: 'direct' },
      scope: 'regular'
    });
  }
}

async function applyMacosSpoof(enabled) {
  try {
    if (enabled) {
      await chrome.declarativeNetRequest.updateDynamicRules({
        removeRuleIds: [MACOS_RULE_ID],
        addRules: [
          {
            id: MACOS_RULE_ID,
            priority: 10,
            action: {
              type: 'modifyHeaders',
              requestHeaders: [
                { header: 'User-Agent', operation: 'set', value: MACOS_UA },
                { header: 'Sec-CH-UA-Platform', operation: 'set', value: '"macOS"' },
                { header: 'Sec-CH-UA-Platform-Version', operation: 'set', value: '"15.4.0"' },
                { header: 'Sec-CH-UA-Arch', operation: 'set', value: '"arm"' }
              ]
            },
            condition: {
              urlFilter: '*',
              resourceTypes: [
                'main_frame', 'sub_frame', 'xmlhttprequest', 'script',
                'stylesheet', 'image', 'font', 'media', 'websocket', 'other'
              ]
            }
          }
        ]
      });

      try {
        await chrome.scripting.unregisterContentScripts({ ids: [MACOS_SCRIPT_ID] });
      } catch (_) {}

      await chrome.scripting.registerContentScripts([
        {
          id: MACOS_SCRIPT_ID,
          matches: ['<all_urls>'],
          js: ['macos_spoof.js'],
          runAt: 'document_start',
          world: 'MAIN',
          allFrames: true,
          persistAcrossSessions: true
        }
      ]);
    } else {
      await chrome.declarativeNetRequest.updateDynamicRules({
        removeRuleIds: [MACOS_RULE_ID]
      });
      try {
        await chrome.scripting.unregisterContentScripts({ ids: [MACOS_SCRIPT_ID] });
      } catch (_) {}
    }
  } catch (e) {
    console.warn('[Cat Shield] applyMacosSpoof error:', e);
  }
}

function initAll() {
  chrome.storage.local.get({ torEnabled: null, macosSpoof: false }, (data) => {
    // Only override proxy if user explicitly saved a toggle state here,
    // so cat://settings Built-in Tor toggle stays in sync!
    if (typeof data.torEnabled === 'boolean') {
      applyProxyMode(data.torEnabled);
    }
    applyMacosSpoof(Boolean(data.macosSpoof));
  });
}

chrome.runtime.onInstalled.addListener(initAll);
chrome.runtime.onStartup.addListener(initAll);
initAll();

chrome.storage.onChanged.addListener((changes, area) => {
  if (area !== 'local') return;
  if (changes.torEnabled && typeof changes.torEnabled.newValue === 'boolean') {
    applyProxyMode(changes.torEnabled.newValue);
  }
  if (changes.macosSpoof) {
    applyMacosSpoof(Boolean(changes.macosSpoof.newValue));
  }
});

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (!msg || !msg.type) return;
  if (msg.type === 'SET_TOR') {
    const val = Boolean(msg.enabled);
    applyProxyMode(val);
    chrome.storage.local.set({ torEnabled: val }, () => sendResponse({ ok: true }));
    return true;
  }
  if (msg.type === 'GET_TOR_STATE') {
    chrome.proxy.settings.get({ incognito: false }, (details) => {
      const v = details && details.value ? details.value : {};
      const isTor =
        v.mode === 'fixed_servers' &&
        v.rules &&
        v.rules.singleProxy &&
        v.rules.singleProxy.port === 9050;
      sendResponse({ enabled: Boolean(isTor) });
    });
    return true;
  }
  if (msg.type === 'SET_MACOS_SPOOF') {
    const val = Boolean(msg.enabled);
    chrome.storage.local.set({ macosSpoof: val }, async () => {
      await applyMacosSpoof(val);
      sendResponse({ ok: true });
    });
    return true;
  }
  if (msg.type === 'CLEAR_SITE_DATA' && msg.origin) {
    chrome.browsingData.remove(
      { origins: [msg.origin] },
      {
        cookies: true,
        localStorage: true,
        cacheStorage: true,
        indexedDB: true,
        serviceWorkers: true
      },
      () => sendResponse({ ok: true })
    );
    return true;
  }
});

chrome.runtime.onInstalled.addListener((details) => {
  if (details.reason === "install") {
    chrome.storage.local.get({ welcomeShown: false }, (res) => {
      if (!res.welcomeShown) {
        chrome.storage.local.set({ welcomeShown: true });
        chrome.tabs.create({ url: chrome.runtime.getURL("welcome.html") });
      }
    });
  }
});
