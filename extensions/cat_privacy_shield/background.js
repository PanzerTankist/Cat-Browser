'use strict';

function applyProxyMode(torEnabled) {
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

function initProxy() {
  chrome.storage.local.get({ torEnabled: true }, (data) => {
    applyProxyMode(Boolean(data.torEnabled));
  });
}

chrome.runtime.onInstalled.addListener(initProxy);
chrome.runtime.onStartup.addListener(initProxy);
initProxy();

chrome.storage.onChanged.addListener((changes, area) => {
  if (area === 'local' && changes.torEnabled) {
    applyProxyMode(Boolean(changes.torEnabled.newValue));
  }
});
