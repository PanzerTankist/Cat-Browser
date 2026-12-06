'use strict';

const toggle = document.getElementById('torToggle');
const statusEl = document.getElementById('status');

function updateStatus(enabled) {
  statusEl.textContent = enabled
    ? '● Tor is ON (IP & location hidden)'
    : '○ Tor is OFF (Direct connection, max speed)';
  statusEl.style.color = enabled ? '#16a34a' : '#666666';
}

chrome.storage.local.get({ torEnabled: true }, (data) => {
  toggle.checked = Boolean(data.torEnabled);
  updateStatus(toggle.checked);
});

toggle.addEventListener('change', () => {
  const enabled = toggle.checked;
  chrome.storage.local.set({ torEnabled: enabled }, () => {
    updateStatus(enabled);
  });
});
