"use strict";

const NEWTAB_URL = chrome.runtime.getURL("newtab.html");

function isStockBlankTab(tab) {
  const url = (tab.url || tab.pendingUrl || "").toLowerCase();
  return (
    url === "chrome://newtab/" ||
    url === "chrome://newtab" ||
    url === "chrome://new-tab-page/" ||
    url === "chrome://new-tab-page" ||
    url === "about:blank"
  );
}

async function replaceStartupBlankTabs() {
  try {
    const tabs = await chrome.tabs.query({});
    for (const tab of tabs) {
      if (tab.id != null && isStockBlankTab(tab)) {
        await chrome.tabs.update(tab.id, { url: NEWTAB_URL });
      }
    }
  } catch {
    // Окно ещё не создано или вкладка уже закрыта — безопасно игнорируем
  }
}

chrome.runtime.onInstalled.addListener(() => {
  replaceStartupBlankTabs();
});

chrome.runtime.onStartup.addListener(() => {
  replaceStartupBlankTabs();
});

// Немедленный прогон при старте service worker (--load-extension грузится чуть позже первой вкладки)
replaceStartupBlankTabs();
setTimeout(replaceStartupBlankTabs, 250);
