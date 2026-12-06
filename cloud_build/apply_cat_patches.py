#!/usr/bin/env python3
"""
Применяет серию C++ патчей Cat Browser (chromium_patches/series) к дереву исходников Chromium.
Использует git apply --ignore-whitespace --reject с подробным отчётом по каждому патчу.

Использование:
    python cloud_build/apply_cat_patches.py <path_to_chromium_src>
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) < 2:
        print("Использование: python apply_cat_patches.py <chromium_src_dir>")
        return 2

    src_dir = Path(sys.argv[1]).resolve()
    repo_root = Path(__file__).resolve().parent.parent
    patches_dir = repo_root / "chromium_patches"
    series_file = patches_dir / "series"

    if not src_dir.is_dir():
        print(f"[ОШИБКА] Директория исходников не найдена: {src_dir}")
        return 1
    if not series_file.is_file():
        print(f"[ОШИБКА] Не найден файл серии патчей: {series_file}")
        return 1

    patch_names = [
        line.strip()
        for line in series_file.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]

    print(f"[CAT PATCHES] Применение {len(patch_names)} C++ патчей в {src_dir}...")
    failed = []

    for name in patch_names:
        patch_path = patches_dir / name
        if not patch_path.is_file():
            print(f"  [!] Файл патча отсутствует: {patch_path}")
            failed.append(name)
            continue

        # Проверяем чистоту применения
        check = subprocess.run(
            ["git", "apply", "--check", "--ignore-whitespace", str(patch_path)],
            cwd=str(src_dir),
            capture_output=True,
            text=True,
        )
        if check.returncode == 0:
            subprocess.run(
                ["git", "apply", "--ignore-whitespace", str(patch_path)],
                cwd=str(src_dir),
                check=True,
            )
            print(f"  [OK] {name}")
        else:
            # Пробуем с --reject (или GNU patch -F3) для смещённых строк между версиями Chromium
            print(f"  [~] {name}: точный контекст смещён, пробую нечёткое применение (-F3)...")
            fuzzy = subprocess.run(
                ["patch", "-p1", "--fuzz=3", "--ignore-whitespace", "-i", str(patch_path)],
                cwd=str(src_dir),
                capture_output=True,
                text=True,
            )
            if fuzzy.returncode == 0:
                print(f"  [OK/FUZZ] {name}")
            else:
                print(f"  [FAIL] {name}:\n{check.stderr}\n{fuzzy.stdout}\n{fuzzy.stderr}")
                failed.append(name)

    if failed:
        print(f"\n[ОШИБКА] Не удалось применить патчи ({len(failed)}): {', '.join(failed)}")
        print("Проверьте контекст соответствующих .cc файлов для выбранной версии Chromium.")
        return 1

    print("\n[CAT PATCHES] Все C++ патчи верхней панели успешно применены!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
