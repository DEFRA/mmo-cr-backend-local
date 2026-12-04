#!/bin/bash
# Uploads every reference-data collection file in datafiles/ to the running
# reference-data service, replacing the matching dataset's collection.
#
# Reads dataset/schemaVersion/version from each file's own envelope (jq),
# so it works for any file dropped into datafiles/ without hardcoding names.
#
# Usage:
#   scripts/upload-datafiles.sh            # upload everything
#   scripts/upload-datafiles.sh gears      # upload only one file (gears, ports, species,
#                                          # vessels, map-land, map-statistical-areas)
#
# Requires: WRITE_TOKEN and BASE_URL exported first, e.g.
#   export WRITE_TOKEN=write-token
#   export BASE_URL=http://localhost:3002
set -euo pipefail

# export READ_TOKEN=read-token
# export WRITE_TOKEN=write-token
# export NO_PERMISSION_TOKEN=no-permission-token
# export BASE_URL=http://localhost:3002

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
DATA_DIR="${DATA_DIR:-$REPO_ROOT/datafiles}"

usage() {
  cat <<EOF
Usage: $(basename "$0") [help|-h|--help] [NAME]

Uploads reference-data files from datafiles/ to the reference-data service.

Arguments:
  NAME   Upload only this file (case-insensitive, without extension):
         gears, ports, species, vessels, map-land, map-statistical-areas
         Omit to upload every file.
  help   Show this message (also -h, --help).

Environment:
  WRITE_TOKEN  Required. Bearer token with write permission.
  BASE_URL     Required. e.g. http://localhost:3002
  DATA_DIR     Optional. Override the datafiles directory.

Examples:
  $(basename "$0")
  $(basename "$0") gears
EOF
}

case "${1:-}" in
  help | -h | --help) usage; exit 0 ;;
esac

FILTER="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
MATCHED=0

: "${WRITE_TOKEN:?WRITE_TOKEN must be exported (see docs/manual-testing.md §2)}"
: "${BASE_URL:?BASE_URL must be exported, e.g. http://localhost:3002}"

for file in "$DATA_DIR"/*.json "$DATA_DIR"/*.geojson; do
  [ -e "$file" ] || continue

  if [ -n "$FILTER" ]; then
    name="$(basename "${file%.*}" | tr '[:upper:]' '[:lower:]')"
    [ "$name" = "$FILTER" ] || continue
    MATCHED=1
  fi

  dataset=$(jq -r '.dataset' "$file")
  schema_version=$(jq -r '.schemaVersion' "$file")
  version=$(jq -r '.version' "$file")

  # Server enforces application/geo+json for GeoJSON datasets (map-land, map-statistical-areas).
  case "$file" in
    *.geojson) content_type="application/geo+json" ;;
    *) content_type="application/json" ;;
  esac

  echo "Uploading $file -> dataset=$dataset schemaVersion=$schema_version version=$version (content-type=$content_type)"

  curl -s -X PUT "$BASE_URL/api/v1/reference-data/$dataset" \
    -H "Authorization: Bearer $WRITE_TOKEN" \
    -F "file=@${file};type=${content_type}" \
    -F "schemaVersion=${schema_version}" \
    -F "version=${version}" | jq

  echo
done

if [ -n "$FILTER" ] && [ "$MATCHED" -eq 0 ]; then
  echo "No datafile named '$FILTER' found in $DATA_DIR" >&2
  exit 1
fi
