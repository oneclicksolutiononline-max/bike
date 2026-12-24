#!/bin/bash
# Draws the pictures of the booklet again, from the app as it is now, in its three languages.
# Needed after every change to what a page looks like and with every new page:
#   scripts/make_book_pictures.sh [topic,topic]
# It needs Flutter, Python with Pillow, and the Noto fonts for Devanagari and Arabic.
set -euo pipefail
cd "$(dirname "$0")/../flutter_app"
only="${1:-}"; version=$(sed -n 's/^version: \([0-9.]*\)+.*/\1/p' pubspec.yaml); tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export FLUTTER_ROOT="${FLUTTER_ROOT:-$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")}"
flutter pub get > /dev/null
for l in en hi mr; do
  mkdir -p "$tmp/$l"
  (flutter test --no-pub tool/book/pictures_test.dart --dart-define=OUT="$tmp/$l" --dart-define=LANG_CODE=$l --dart-define=APP="$version" --dart-define=ONLY="$only" > "$tmp/$l.log" 2>&1 \
    || { grep -E "\[E\]|Expected|Actual|Error" "$tmp/$l.log" | head -20; echo "$l: not every picture could be drawn"; touch "$tmp/failed"; }) &
done
wait
"${PYTHON:-python3}" - "$tmp" "$only" <<'P'
import sys, pathlib
from PIL import Image, ImageChops, ImageStat
tmp, only = pathlib.Path(sys.argv[1]), sys.argv[2]
for l in ("en", "hi", "mr"):
    out = pathlib.Path("assets/book") / l
    out.mkdir(parents=True, exist_ok=True)
    made = {p.stem for p in (tmp / l).glob("*.png")}
    if not only and made:
        for old in out.glob("*.webp"):
            if old.stem not in made: old.unlink()
    for p in sorted((tmp / l).glob("*.png")):
        new, to = Image.open(p).convert("RGB").resize((620, 1343), Image.LANCZOS), out / f"{p.stem}.webp"
        # Only another date on it: the old one stays, so that an update of the app stays small.
        # The page of the updates shows the version itself.
        if p.stem != "updates" and to.exists() and max(ImageStat.Stat(ImageChops.difference(new, Image.open(to).convert("RGB"))).mean) < 0.9:
            continue
        new.save(to, quality=74, method=6)
    print(l, len(made), "pictures,", sum(f.stat().st_size for f in out.glob("*.webp")) // 1024, "KB in all")
P
[ ! -e "$tmp/failed" ]
# Every x.y version has pictures of its own; test/book_test.dart asks for this.
[ -n "$only" ] || echo "${version%.*}" > assets/book/made.txt
