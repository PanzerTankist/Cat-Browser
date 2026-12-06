#!/usr/bin/env python3
"""
Cat Browser — бинарный патчер Chromium DataPack (.pak v4/v5):
  1. locales: патчит локализации (locales/*.pak) -> "Cat Browser"
  2. ntp:     вшивает нативную минималистичную Новую вкладку прямо в resources.pak
  3. logos:   заменяет все внутренние логотипы Chromium (Настройки, О браузере,
              chrome://theme/current-channel-logo, images/product-logo.svg и
              векторную иконку cr:chrome-product) на наш логотип Cat Browser!

Использование:
    python scripts/patch_resources.py locales "dist/CatBrowser/locales"
    python scripts/patch_resources.py ntp "dist/CatBrowser/resources.pak" "ui/newtab.html" "ui/newtab.js"
    python scripts/patch_resources.py logos "dist/CatBrowser" "assets/icons/cat.ico" "assets/icons/cat_logo.svg"
"""

from __future__ import annotations

import gzip
import re
import struct
import sys
import zlib
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

ENC_BINARY = 0
ENC_UTF8 = 1
ENC_UTF16 = 2

SKIP_SUBSTRINGS = (
    "http://",
    "https://",
    "chrome://",
    "chromium.org",
    "googlesource.com",
    "Mozilla/",
)

REPLACEMENTS: List[Tuple[re.Pattern[str], str]] = [
    (re.compile(r"\bUngoogled\s+Chromium\b", re.IGNORECASE), "Cat Browser"),
    (re.compile(r"\bungoogled-chromium\b", re.IGNORECASE), "Cat Browser"),
    (re.compile(r"\bChromium\b"), "Cat Browser"),
    (re.compile(r"\bGoogle\s+Chrome\b"), "Cat Browser"),
    (re.compile(r"Запуск\s+Chrome\b"), "Запуск Cat Browser"),
]

# Векторный силуэт кота 24x24 для <g id="chrome-product"> (поддерживает currentColor в светлой и тёмной теме)
CAT_CR_ICON_GROUP = (
    '<g id="chrome-product">'
    '<path d="M5 14c0 4 3 6 7 6s7-2 7-6V7c0-1-1-1.5-1.8-.8L14.8 8.3'
    'c-.8-.3-1.8-.5-2.8-.5s-2 .2-2.8.5L6.8 6.2C6 5.5 5 6 5 7v7z'
    'm4.6-1.5a1.2 1.2 0 1 1 0 2.4 1.2 1.2 0 0 1 0-2.4z'
    'm4.8 0a1.2 1.2 0 1 1 0 2.4 1.2 1.2 0 0 1 0-2.4z" fill-rule="evenodd"></path>'
    "</g>"
)

RE_CHROME_PRODUCT_G = re.compile(r'<g id="chrome-product">.*?</g>', re.DOTALL)


def read_pak(data: bytes) -> Tuple[int, int, List[Tuple[int, bytes]], List[Tuple[int, int]]]:
    if len(data) < 12:
        raise ValueError("Файл слишком мал для Chromium DataPack")

    version = struct.unpack_from("<I", data, 0)[0]

    if version == 5:
        encoding, resource_count, alias_count = struct.unpack_from("<B3xHH", data, 4)
        table_offset = 12
    elif version == 4:
        resource_count, encoding = struct.unpack_from("<IB", data, 4)
        alias_count = 0
        table_offset = 9
    else:
        raise ValueError(f"Неподдерживаемая версия DataPack: {version}")

    entries_raw: List[Tuple[int, int]] = []
    pos = table_offset
    for _ in range(resource_count + 1):
        res_id, offset = struct.unpack_from("<HI", data, pos)
        entries_raw.append((res_id, offset))
        pos += 6

    aliases: List[Tuple[int, int]] = []
    for _ in range(alias_count):
        alias_id, entry_index = struct.unpack_from("<HH", data, pos)
        aliases.append((alias_id, entry_index))
        pos += 4

    resources: List[Tuple[int, bytes]] = []
    for i in range(resource_count):
        res_id, start = entries_raw[i]
        _, end = entries_raw[i + 1]
        if end < start or end > len(data):
            raise ValueError(f"Повреждённый offset для ресурса {res_id}: {start}..{end}")
        resources.append((res_id, data[start:end]))

    return version, encoding, resources, aliases


def write_pak(
    version: int,
    encoding: int,
    resources: List[Tuple[int, bytes]],
    aliases: List[Tuple[int, int]],
) -> bytes:
    resource_count = len(resources)
    alias_count = len(aliases)

    if version == 5:
        header = struct.pack("<IB3xHH", 5, encoding, resource_count, alias_count)
        data_offset = 12 + (resource_count + 1) * 6 + alias_count * 4
    elif version == 4:
        header = struct.pack("<IIB", 4, resource_count, encoding)
        data_offset = 9 + (resource_count + 1) * 6
    else:
        raise ValueError(f"Неподдерживаемая версия DataPack: {version}")

    table_chunks = bytearray()
    payload_chunks = bytearray()
    cursor = data_offset

    for res_id, blob in resources:
        table_chunks += struct.pack("<HI", res_id, cursor)
        payload_chunks += blob
        cursor += len(blob)

    table_chunks += struct.pack("<HI", 0, cursor)

    alias_chunks = bytearray()
    if version == 5:
        for alias_id, entry_index in aliases:
            alias_chunks += struct.pack("<HH", alias_id, entry_index)

    return bytes(header) + bytes(table_chunks) + bytes(alias_chunks) + bytes(payload_chunks)


def encode_like(raw_text: str, was_gzip: bool) -> bytes:
    payload = raw_text.encode("utf-8")
    return gzip.compress(payload, compresslevel=6) if was_gzip else payload


# ---------------------------------------------------------------------------
# 1. Локализации (.pak)
# ---------------------------------------------------------------------------
def patch_string(text: str) -> Tuple[str, bool]:
    low = text.lower()
    if "chromium" not in low and "chrome" not in low:
        return text, False
    for skip in SKIP_SUBSTRINGS:
        if skip in text:
            return text, False

    updated = text
    for pattern, repl in REPLACEMENTS:
        updated = pattern.sub(repl, updated)

    return updated, (updated != text)


def patch_locale_file(pak_path: Path) -> int:
    raw = pak_path.read_bytes()
    version, encoding, resources, aliases = read_pak(raw)

    if encoding not in (ENC_UTF8, ENC_UTF16):
        return 0

    codec = "utf-8" if encoding == ENC_UTF8 else "utf-16-le"
    patched_count = 0
    new_resources: List[Tuple[int, bytes]] = []

    for res_id, blob in resources:
        try:
            text = blob.decode(codec)
        except UnicodeDecodeError:
            new_resources.append((res_id, blob))
            continue

        new_text, changed = patch_string(text)
        if changed:
            patched_count += 1
            new_resources.append((res_id, new_text.encode(codec)))
        else:
            new_resources.append((res_id, blob))

    if patched_count > 0:
        pak_path.write_bytes(write_pak(version, encoding, new_resources, aliases))

    return patched_count


# ---------------------------------------------------------------------------
# 2. Нативная Новая вкладка (resources.pak)
# ---------------------------------------------------------------------------
def patch_native_ntp(resources_pak: Path, html_path: Path, js_path: Path) -> int:
    html_tpl = html_path.read_text(encoding="utf-8")
    js_src = js_path.read_text(encoding="utf-8")

    data = resources_pak.read_bytes()
    version, encoding, resources, aliases = read_pak(data)

    patched_ids: List[str] = []
    new_resources: List[Tuple[int, bytes]] = []

    for res_id, blob in resources:
        is_gz = len(blob) >= 2 and blob[0] == 0x1F and blob[1] == 0x8B
        raw = blob
        if is_gz:
            try:
                raw = gzip.decompress(blob)
            except Exception:
                new_resources.append((res_id, blob))
                continue

        head = raw[:2048].decode("utf-8", "ignore")
        head_low = head.lower()

        if "<!doctype html>" in head_low and 'src="new_tab_page_third_party.js"' in head:
            patched_html = html_tpl.replace("__NULL_NTP_JS__", "new_tab_page_third_party.js")
            new_resources.append((res_id, encode_like(patched_html, is_gz)))
            patched_ids.append(f"{res_id}:ntp_3p.html")
            continue

        if (
            "chrome://resources/cr_components/most_visited/most_visited.js" in head
            and len(raw) < 5000
            and "new_tab_page_third_party" in raw.decode("utf-8", "ignore")
        ):
            new_resources.append((res_id, encode_like(js_src, is_gz)))
            patched_ids.append(f"{res_id}:ntp_3p.js")
            continue

        if "<!doctype html>" in head_low and "<ntp-app></ntp-app>" in head and 'src="new_tab_page.js"' in head:
            patched_html = html_tpl.replace("__NULL_NTP_JS__", "new_tab_page.js")
            new_resources.append((res_id, encode_like(patched_html, is_gz)))
            patched_ids.append(f"{res_id}:ntp.html")
            continue

        if b"customElements.define(AppElement.is" in raw or (
            b"ntp-app" in raw[:4000] and b"new_tab_page.mojom" in raw
        ):
            if b"ntp-app" in raw and len(raw) > 50000:
                new_resources.append((res_id, encode_like(js_src, is_gz)))
                patched_ids.append(f"{res_id}:ntp.js")
                continue

        new_resources.append((res_id, blob))

    if patched_ids:
        resources_pak.write_bytes(write_pak(version, encoding, new_resources, aliases))
        print(f"  -> resources.pak: встроен нативный Cat NTP ({', '.join(patched_ids)})")
    else:
        print("  [!] resources.pak: сигнатуры NTP не найдены.")

    return len(patched_ids)


# ---------------------------------------------------------------------------
# 3. Замена всех логотипов Chromium в chrome_100/200_percent.pak и resources.pak
# ---------------------------------------------------------------------------
def extract_pngs_from_ico(ico_path: Path) -> Dict[int, bytes]:
    data = ico_path.read_bytes()
    count = struct.unpack_from("<H", data, 4)[0]
    out: Dict[int, bytes] = {}
    for i in range(count):
        off = 6 + i * 16
        w_byte = data[off]
        size = 256 if w_byte == 0 else w_byte
        length, img_off = struct.unpack_from("<II", data, off + 8)
        blob = data[img_off : img_off + length]
        if blob[:8] == b"\x89PNG\r\n\x1a\n":
            out[size] = blob
    return out


def decode_png_rgba(png_bytes: bytes) -> Optional[Tuple[int, int, List[bytearray]]]:
    if png_bytes[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    w, h = struct.unpack(">II", png_bytes[16:24])
    bit_depth = png_bytes[24]
    ctype = png_bytes[25]
    if bit_depth != 8 or ctype not in (3, 6):
        return None

    pos = 8
    idat = bytearray()
    plte = b""
    trns = b""
    while pos + 8 <= len(png_bytes):
        ln, typ = struct.unpack(">I4s", png_bytes[pos : pos + 8])
        chunk = png_bytes[pos + 8 : pos + 8 + ln]
        if typ == b"IDAT":
            idat += chunk
        elif typ == b"PLTE":
            plte = chunk
        elif typ == b"tRNS":
            trns = chunk
        pos += 12 + ln

    try:
        raw = zlib.decompress(bytes(idat))
    except Exception:
        return None

    bpp = 4 if ctype == 6 else 1
    stride = w * bpp
    if len(raw) < h * (stride + 1):
        return None

    prev = bytearray(stride)
    rows: List[bytearray] = []
    idx = 0
    for _ in range(h):
        ft = raw[idx]
        idx += 1
        row = bytearray(raw[idx : idx + stride])
        idx += stride
        for x in range(stride):
            a = row[x - bpp] if x >= bpp else 0
            u = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if ft == 1:
                row[x] = (row[x] + a) & 255
            elif ft == 2:
                row[x] = (row[x] + u) & 255
            elif ft == 3:
                row[x] = (row[x] + ((a + u) >> 1)) & 255
            elif ft == 4:
                p = a + u - c
                pa, pu, pc = abs(p - a), abs(p - u), abs(p - c)
                pr_v = a if (pa <= pu and pa <= pc) else (u if pu <= pc else c)
                row[x] = (row[x] + pr_v) & 255
        prev = row
        if ctype == 6:
            rows.append(row)
        else:
            rgba = bytearray(w * 4)
            for px in range(w):
                ci = row[px]
                if ci * 3 + 3 <= len(plte):
                    rgba[px * 4] = plte[ci * 3]
                    rgba[px * 4 + 1] = plte[ci * 3 + 1]
                    rgba[px * 4 + 2] = plte[ci * 3 + 2]
                    rgba[px * 4 + 3] = trns[ci] if ci < len(trns) else 255
            rows.append(rgba)
    return w, h, rows


def is_chromium_logo_png(png_bytes: bytes) -> Optional[int]:
    decoded = decode_png_rgba(png_bytes)
    if not decoded:
        return None
    w, h, rows = decoded
    if w != h or w not in (16, 24, 32, 48, 64, 128, 256):
        return None

    # Углы должны быть прозрачными (круглый логотип)
    if rows[0][3] > 20 or rows[0][(w - 1) * 4 + 3] > 20:
        return None

    cy, cx = h // 2, w // 2
    cr, cg, cb, ca = rows[cy][cx * 4 : cx * 4 + 4]
    if not (ca > 200 and cb > cr + 35 and cb > 140 and cr < 140):
        return None

    white_ring = 0
    top_blue = 0
    for y in range(h):
        row = rows[y]
        for x in range(w):
            r, g, bl, a = row[x * 4 : x * 4 + 4]
            dx = (x - cx) / (w / 2.0)
            dy = (y - cy) / (h / 2.0)
            dist = (dx * dx + dy * dy) ** 0.5
            if 0.35 <= dist <= 0.55 and a > 200 and r > 200 and g > 210 and bl > 220:
                white_ring += 1
            if 0.60 <= dist <= 0.92 and dy < -0.2 and a > 200 and bl > r + 40 and bl > 150:
                top_blue += 1

    return w if (white_ring > 0 and top_blue > 0) else None


def patch_all_logos(dist_dir: Path, ico_path: Path, svg_path: Path) -> int:
    cat_pngs = extract_pngs_from_ico(ico_path)
    cat_svg = svg_path.read_text(encoding="utf-8")

    pak_100 = dist_dir / "chrome_100_percent.pak"
    pak_200 = dist_dir / "chrome_200_percent.pak"
    res_pak = dist_dir / "resources.pak"

    # Сначала находим все ID синего логотипа Chromium в обоих DPI-паках (чтобы 1x и 2x были синхронны)
    detected_ids: Set[int] = set()
    for p in (pak_100, pak_200):
        if not p.exists():
            continue
        _, _, resources, _ = read_pak(p.read_bytes())
        for rid, blob in resources:
            if is_chromium_logo_png(blob) is not None:
                detected_ids.add(rid)

    total_changes = 0

    for p in (pak_100, pak_200):
        if not p.exists():
            continue
        version, encoding, resources, aliases = read_pak(p.read_bytes())
        new_res: List[Tuple[int, bytes]] = []
        replaced = 0
        for rid, blob in resources:
            if rid in detected_ids and blob[:8] == b"\x89PNG\r\n\x1a\n":
                w, h = struct.unpack(">II", blob[16:24])
                if w == h and w in cat_pngs:
                    new_res.append((rid, cat_pngs[w]))
                    replaced += 1
                    continue
            new_res.append((rid, blob))
        if replaced > 0:
            p.write_bytes(write_pak(version, encoding, new_res, aliases))
            print(f"  -> {p.name}: заменено PNG-логотипов = {replaced}")
            total_changes += replaced

    if res_pak.exists():
        version, encoding, resources, aliases = read_pak(res_pak.read_bytes())
        new_res = []
        svg_replaced = 0
        icon_replaced = 0

        for rid, blob in resources:
            is_gz = len(blob) >= 2 and blob[0] == 0x1F and blob[1] == 0x8B
            raw = blob
            if is_gz:
                try:
                    raw = gzip.decompress(blob)
                except Exception:
                    new_res.append((rid, blob))
                    continue

            # A) Главный цветной SVG логотип Chromium (images/product-logo.svg)
            if (
                b"<svg" in raw[:120].lower()
                and b'viewBox="0 0 256 256"' in raw[:200]
                and b"#669DF6" in raw
                and b"#1A73E8" in raw
                and b"#1967D2" in raw
            ):
                new_res.append((rid, encode_like(cat_svg, is_gz)))
                svg_replaced += 1
                continue

            # B) Векторная иконка cr:chrome-product (боковая панель "О Cat Browser" и др.)
            if b'id="chrome-product"' in raw:
                text = raw.decode("utf-8", "ignore")
                patched_text, n = RE_CHROME_PRODUCT_G.subn(CAT_CR_ICON_GROUP, text)
                if n > 0:
                    new_res.append((rid, encode_like(patched_text, is_gz)))
                    icon_replaced += n
                    continue

            new_res.append((rid, blob))

        if svg_replaced > 0 or icon_replaced > 0:
            res_pak.write_bytes(write_pak(version, encoding, new_res, aliases))
            print(f"  -> resources.pak: заменено SVG-логотипов = {svg_replaced}, иконок cr:chrome-product = {icon_replaced}")
            total_changes += svg_replaced + icon_replaced

    return total_changes


def main() -> int:
    if len(sys.argv) < 2:
        print(
            "Использование:\n"
            "  patch_resources.py locales <dir>\n"
            "  patch_resources.py ntp <resources.pak> <newtab.html> <newtab.js>\n"
            "  patch_resources.py logos <dist_dir> <cat.ico> <cat_logo.svg>"
        )
        return 2

    mode = sys.argv[1]

    if mode == "locales":
        target = Path(sys.argv[2])
        pak_files = [target] if target.is_file() else sorted(target.glob("*.pak"))
        total = 0
        for pak in pak_files:
            c = patch_locale_file(pak)
            total += c
            print(f"  -> {pak.name}: заменено строк = {c}")
        print(f"[CAT PAK] Готово. Всего пропатчено строк: {total}")
        return 0

    if mode == "ntp":
        count = patch_native_ntp(Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]))
        return 0 if count > 0 else 1

    if mode == "logos":
        count = patch_all_logos(Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]))
        print(f"[CAT LOGOS] Всего заменено логотипов в .pak: {count}")
        return 0 if count > 0 else 1

    # Обратная совместимость
    target = Path(mode)
    pak_files = [target] if target.is_file() else sorted(target.glob("*.pak"))
    total = sum(patch_locale_file(p) for p in pak_files)
    print(f"[CAT PAK] Локали пропатчены, заменено строк: {total}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
