const I18N = {
  en: {
    title: "Welcome to Cat Browser",
    sub: "Minimal, fast, and private by default. Zero telemetry, full uBlock Origin, and built-in Tor.",
    langLabel: "Language",
    importLabel: "Bring your data",
    importTitle: "Import from another browser",
    importDesc: "Chrome, Edge, Firefox, Brave — bookmarks, history & passwords",
    importBtn: "Import",
    p1: "uBlock Origin MV2",
    p2: "Zero Telemetry",
    p3: "Built-in Tor",
    start: "Start Browsing",
    hint: "You can change language & appearance anytime in Settings"
  },
  ru: {
    title: "Добро пожаловать в Cat Browser",
    sub: "Минималистичный, быстрый и приватный браузер. Ноль телеметрии, полный uBlock Origin и встроенный Tor.",
    langLabel: "Язык интерфейса",
    importLabel: "Перенос данных",
    importTitle: "Импорт из другого браузера",
    importDesc: "Chrome, Edge, Firefox, Brave — закладки, история и пароли",
    importBtn: "Импорт",
    p1: "uBlock Origin MV2",
    p2: "Ноль телеметрии",
    p3: "Встроенный Tor",
    start: "Начать работу",
    hint: "Язык и внешний вид можно изменить в любой момент в Настройках"
  },
  uk: {
    title: "Ласкаво просимо до Cat Browser",
    sub: "Мінімалістичний, швидкий та приватний браузер. Нуль телеметрії, повний uBlock Origin і вбудований Tor.",
    langLabel: "Мова інтерфейсу",
    importLabel: "Перенесення даних",
    importTitle: "Імпорт з іншого браузера",
    importDesc: "Chrome, Edge, Firefox, Brave — закладки, історія та паролі",
    importBtn: "Імпорт",
    p1: "uBlock Origin MV2",
    p2: "Нуль телеметрії",
    p3: "Вбудований Tor",
    start: "Почати роботу",
    hint: "Мову та вигляд можна змінити будь-коли в Налаштуваннях"
  },
  de: {
    title: "Willkommen bei Cat Browser",
    sub: "Minimalistisch, schnell und privat. Keine Telemetrie, volles uBlock Origin und integriertes Tor.",
    langLabel: "Sprache",
    importLabel: "Daten übernehmen",
    importTitle: "Aus anderem Browser importieren",
    importDesc: "Chrome, Edge, Firefox, Brave — Lesezeichen, Verlauf & Passwörter",
    importBtn: "Importieren",
    p1: "uBlock Origin MV2",
    p2: "Keine Telemetrie",
    p3: "Integriertes Tor",
    start: "Loslegen",
    hint: "Sprache und Design lassen sich jederzeit in den Einstellungen ändern"
  }
};

function applyLang(code) {
  const t = I18N[code] || I18N.en;
  document.documentElement.lang = code;
  document.getElementById('t-title').textContent = t.title;
  document.getElementById('t-sub').textContent = t.sub;
  document.getElementById('t-lang-label').textContent = t.langLabel;
  document.getElementById('t-import-label').textContent = t.importLabel;
  document.getElementById('t-import-title').textContent = t.importTitle;
  document.getElementById('t-import-desc').textContent = t.importDesc;
  document.getElementById('btnImport').textContent = t.importBtn;
  document.getElementById('t-p1').textContent = t.p1;
  document.getElementById('t-p2').textContent = t.p2;
  document.getElementById('t-p3').textContent = t.p3;
  document.getElementById('btnStart').textContent = t.start;
  document.getElementById('t-hint').textContent = t.hint;
  document.querySelectorAll('.lang-btn').forEach(b => {
    b.classList.toggle('active', b.dataset.lang === code);
  });
}

const navLang = (navigator.language || 'en').slice(0, 2).toLowerCase();
applyLang(I18N[navLang] ? navLang : 'en');

document.getElementById('langGrid').addEventListener('click', e => {
  const btn = e.target.closest('.lang-btn');
  if (!btn) return;
  applyLang(btn.dataset.lang);
});

document.getElementById('btnImport').addEventListener('click', () => {
  chrome.tabs.create({ url: 'chrome://settings/importData' });
});

document.getElementById('btnStart').addEventListener('click', () => {
  chrome.tabs.getCurrent(tab => {
    if (tab && tab.id) {
      chrome.tabs.update(tab.id, { url: 'chrome://newtab/' });
    } else {
      chrome.tabs.create({ url: 'chrome://newtab/' });
    }
  });
});
