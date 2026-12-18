#!/bin/zsh
# Capture the app in an isolated build with example data and simulated backgrounds.
set -euo pipefail
cd "${0:A:h}/../.."
python3 Scripts/gallery/prepare.py
export NOTCHEST_PREVIEWS=$(mktemp -d "$PWD/.build/previews.XXXXXX")
swift test --package-path .build/gallery-source --scratch-path "${NOTCHEST_GALLERY_BUILD:-.build/gallery-build}" --filter PreviewTests
echo "Inspect captures in $NOTCHEST_PREVIEWS"
if [[ "${1:-}" == "--update" ]]; then
  target=site/assets/screenshots
  cp "$NOTCHEST_PREVIEWS/en-758-home.jpg" "$target/overview.jpg"
  cp "$NOTCHEST_PREVIEWS/ar-758-home.jpg" "$target/arabic.jpg"
  for lang in en ar; do
    suffix=""
    if [[ "$lang" == "ar" ]]; then suffix="-ar"; fi
    cp "$NOTCHEST_PREVIEWS/$lang-758-tasks.jpg" "$target/tasks-home$suffix.jpg"
    cp "$NOTCHEST_PREVIEWS/$lang-758-planner.jpg" "$target/planner-today$suffix.jpg"
    cp "$NOTCHEST_PREVIEWS/$lang-758-week.jpg" "$target/planner-week$suffix.jpg"
    cp "$NOTCHEST_PREVIEWS/$lang-758-settings.jpg" "$target/settings$suffix.jpg"
    cp "$NOTCHEST_PREVIEWS/$lang-1200-usage.jpg" "$target/ai$suffix.jpg"
  done
fi
