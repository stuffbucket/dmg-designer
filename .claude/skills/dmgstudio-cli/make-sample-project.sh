#!/usr/bin/env bash
# Writes a minimal, valid .dmgstudio package (solid background, app + Applications link) so the
# CLI/builder can be smoke-tested without saving a project from the GUI.
# Usage: make-sample-project.sh <out-dir> [volume-name]   -> prints <out-dir>/Sample.dmgstudio
set -euo pipefail
OUT_DIR="${1:?usage: make-sample-project.sh <out-dir> [volume-name]}"
VOLUME="${2:-Sample App}"
PROJECT="$OUT_DIR/Sample.dmgstudio"
rm -rf "$PROJECT"
mkdir -p "$PROJECT"
cat > "$PROJECT/manifest.json" <<JSON
{
  "formatVersion" : 1,
  "generator" : "DMG Studio",
  "project" : { "name" : "Sample" },
  "application" : { "rule" : "pathOrCLIOverride", "path" : null },
  "diskImage" : {
    "volumeName" : "$VOLUME",
    "outputFilename" : "Sample.dmg",
    "filesystem" : "apfs",
    "format" : "compressedReadOnly",
    "compression" : "lzfse",
    "volumeIcon" : { "rule" : "system" }
  },
  "finder" : {
    "window" : { "width" : 660, "height" : 400 },
    "iconSize" : 112,
    "textSize" : 13,
    "background" : { "type" : "color", "hex" : "#2B4C7E" },
    "items" : [
      { "id" : "app", "kind" : "application", "name" : "Sample.app", "x" : 180, "y" : 200,
        "source" : { "rule" : "application" }, "icon" : { "rule" : "applicationBundle" } },
      { "id" : "apps", "kind" : "applicationsLink", "name" : "Applications", "x" : 480, "y" : 200,
        "source" : { "rule" : "applicationsDirectory" }, "icon" : { "rule" : "system" } }
    ]
  },
  "assets" : [],
  "design" : {}
}
JSON
printf '%s\n' "$PROJECT"
