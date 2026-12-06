# Cat Browser — C++ патчи верхней панели и облачная сборка

В этой папке и в `chromium_patches/` лежит настоящий набор C++ патчей для исходного кода Chromium Views (в стиле Helium / Arc) и пайплайн облачной компиляции, чтобы на вашем локальном ПК тратилось **0 ГБ** под исходники Chromium.

## Что меняют 5 C++ патчей в `chromium_patches/`

1. **`001-cat-floating-pill-tabs.patch`** (`tab_style.cc`, `tab_style_views.cc`)
   - Убирает классические «уши» вкладок Chrome и заменяет геометрию Skia (`SkPath`) на **парящие скруглённые пилюли** (`10dp` на всех 4 углах, `overlap = 0`, отступы `4dp` сверху/снизу и `3dp` между вкладками, тонкая `1px` обводка у активной вкладки, без вертикальных разделителей).
2. **`002-cat-compact-topbar-layout.patch`** (`layout_constants.cc`)
   - Делает верхнюю часть компактной и воздушной: панель вкладок `42dp`, высота вкладки `38dp`, омнибокс `30dp`, кнопки тулбара `30dp`, аккуратные интервалы `6dp`.
3. **`003-cat-clean-omnibox.patch`** (`location_bar_view.cc`, `toolbar_view.cc`)
   - Меняет форму адресной строки на чистый `10dp` скворкл с тонкой `1px` рамкой и компактными полями тулбара (`4dp × 10dp`).
4. **`004-cat-remove-tabsearch-and-clutter.patch`** (`tab_strip_region_view.cc`, `toolbar_view.cc`)
   - Полностью вырезает на уровне C++ стрелку поиска вкладок (`v`) слева вверху, кнопку профиля и Cast/Media Router.
5. **`005-cat-branding-user-agent.patch`** (`user_agent_utils.cc`)
   - Вшивает бренд **`Cat Browser`** напрямую в нативный C++ генератор `User-Agent` и `Sec-CH-UA` / `navigator.userAgentData` (без расширений).

## Как собрать в облаке (без 100 ГБ на своём ПК)

Бесплатный раннер GitHub Actions имеет всего ~14 ГБ свободного диска — этого недостаточно для Chromium (~130–150 ГБ). Два рабочих варианта:

1. **Временная облачная Windows-машина (самый дешёвый способ — ~1–2 часа аренды):**
   - Арендуйте Windows Server / Windows 11 VM (16+ vCPU, 32 ГБ RAM, 160+ ГБ NVMe — например, Hetzner / AWS / Azure / Vultr).
   - Установите Visual Studio 2022 (C++ Desktop + Windows 11 SDK), Git, Python 3 и `depot_tools`.
   - Склонируйте ваш репозиторий `Cat Browser` и выполните:
     ```powershell
     .\cloud_build\build_in_cloud.ps1 -WorkDir "D:\cat_build"
     ```
   - Заберите готовый `D:\cat_build\CatBrowser-CustomUI-win64.zip` (~110 МБ) и удалите VM.
2. **GitHub Actions (Larger Runner или Self-Hosted Runner):**
   - Запустите вручную workflow `.github/workflows/build-chromium-source.yml` → укажите метку вашего раннера → скачайте готовый ZIP из артефактов.
