#!/bin/bash
#
# RDmanual.sh - Manual curl helper for the Reference Data Service, based on
# docs/manual-testing.md (mmo-cr-reference-data-service), in the same style
# as CRmanual.sh.
#
# Usage:
#   scripts/RDmanual.sh <Action> [arg1] [arg2]
#
# Actions that read a collection take one optional argument:
#   <Action> [query]      query string, e.g. "view=mobile&limit=5"
#
# Actions that read a single item (suffix "Item") take two optional arguments:
#   <Action> [id] [query] id appended to the path (as "/$id"; a leading "/" is
#                         accepted), overriding the env var/default; query
#                         string as above. Use "" to keep the default id.
#
# Actions (no auth):
#   Health            /health, /health/ready and /health/dependencies
#   OpenApi           /openapi.json (summary), /openapi.yaml (head) and the
#                     status codes of both without a token
#
# Actions (authenticated):
#   Manifest [query]            All datasets, e.g. "include=vessels,ports"
#   ManifestEtag                Conditional manifest request (expects 304)
#   Vessels [query]             Collection, e.g. "query=achilles", "cfr=...",
#                               "mmsi=...", "ids=...", "includeInactive=true",
#                               "sort=-lengthOverallMetres", "offset=0&limit=1"
#   VesselsItem [id] [query]    Item, e.g. "view=mobile"
#   Gears [query]               Collection, e.g. "query=trawl", "code=OTB",
#                               "categoryCode=TOWED", "pairFishing=false",
#                               "view=mobile&vesselLengthMetres=9.5"
#   GearsItem [id] [query]      Item, e.g. "view=mobile"
#   Ports [query]               Collection, e.g. "query=plymouth", "code=GB007",
#                               "countryCode=GBR",
#                               "latitude=50.3&longitude=-4.2&radiusKm=10"
#   PortsItem [id] [query]      Item
#   Species [query]             Collection, e.g. "query=cod", "faoCode=COD",
#                               "scientificName=Gadus%20morhua", "languageCode=cy"
#   SpeciesItem [id] [query]    Item, e.g. "view=mobile" (sends Accept-Language)
#   MapLand [query]             e.g. "query=Looe", "bbox=-6,49,-3,51"
#   MapAreas [query]            Statistical areas, e.g. "query=27D8",
#                               "sub_code=27D86", "ICESNAME=27D8"
#   MapAreasItem [id] [query]   Statistical area by raw integer OBJECTID
#   MapPorts [query]            Derived layer; only supports "bbox=-6,49,-3,51"
#   RunAll                      Runs every action above with default values
#
# Environment variables (defaults shown) may be overridden before running:
#   TOKEN, RD_URL, VESSEL_ID, GEAR_ID, PORT_ID, SPECIES_ID, AREA_OBJECT_ID,
#   ACCEPT_LANGUAGE

set -euo pipefail

# ---- Defaults --------------------------------------------------------------
: "${TOKEN:=Bearer read-token}"
: "${RD_URL:=http://localhost:3002}"
: "${VESSEL_ID:=00000000-0000-4000-8000-000000000011}"
: "${GEAR_ID:=F3C85F59-1196-43DA-B74B-909F7D7BE451}"
: "${PORT_ID:=4e9d942b-ca2e-4983-a38d-6fdfc960ef88}"
: "${SPECIES_ID:=F7C56C89-DC86-490E-82AB-637BB1B40F0C}"
: "${AREA_OBJECT_ID:=25719}"
: "${ACCEPT_LANGUAGE:=cy}"

API="$RD_URL/api/v1/reference-data"

usage() {
  sed -n '2,56p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

if [ "$#" -lt 1 ] || [ "$#" -gt 3 ]; then
  usage
fi

ACTION="$1"
ARG1="${2:-}"
ARG2="${3:-}"

# ---- Helpers ----------------------------------------------------------------

# Pretty-print a JSON response body via jq; falls back gracefully when the
# body is empty or not JSON.
print_json() {
  local body
  body="$(cat)"
  if [ -z "$body" ]; then
    echo "(no content)"
  else
    echo "$body" | jq . 2>/dev/null || echo "$body"
  fi
}

# get <path> <query> [extra curl args...] - authenticated GET, pretty-printed.
get() {
  local path="$1" query="$2" url
  shift 2
  url="${API}${path}"
  if [ -n "$query" ]; then
    url="${url}?${query}"
  fi
  echo "# GET ${url}"
  curl -s "$url" -H "Authorization: $TOKEN" "$@" | print_json
}

# Collection actions: the only optional argument is the query string.
collection() {
  get "$1" "$ARG1"
}

# Item actions: first optional argument is the id (overriding the default),
# second is the query string.
item() {
  local path="$1" default_id="$2" id="${ARG1:-$2}"
  id="${id#/}"
  get "${path}/${id}" "$ARG2" "${@:3}"
}

# ---- Individual actions -----------------------------------------------------

do_Health() {
  echo "# Health and readiness (no auth)"
  local p
  for p in health health/ready health/dependencies; do
    echo "# GET $RD_URL/$p"
    curl -s "$RD_URL/$p" | print_json
  done
}

do_OpenApi() {
  echo "# OpenAPI specification (no auth)"
  curl -s "$RD_URL/openapi.json" | jq '{openapi, title: .info.title}'
  curl -s "$RD_URL/openapi.yaml" | head -5
  echo "# Status codes without a token (expect 200)"
  curl -s -o /dev/null -w "%{http_code}\n" "$RD_URL/openapi.json"
  curl -s -o /dev/null -w "%{http_code}\n" "$RD_URL/openapi.yaml"
  echo "# Documented paths"
  curl -s "$RD_URL/openapi.json" | jq -r '.paths | keys[]'
}

do_Manifest() { collection /manifest; }

do_ManifestEtag() {
  echo "# Conditional manifest request (expect 304)"
  local etag
  etag=$(curl -s -D - -o /dev/null "$API/manifest" \
    -H "Authorization: $TOKEN" | grep -i '^etag:' | cut -d' ' -f2 | tr -d '\r')
  echo ">>> ETag: $etag"
  curl -s -D - -o /dev/null "$API/manifest" \
    -H "Authorization: $TOKEN" \
    -H "If-None-Match: $etag"
}

do_Vessels()      { collection /vessels; }
do_VesselsItem()  { item /vessels "$VESSEL_ID"; }
do_Gears()        { collection /gears; }
do_GearsItem()    { item /gears "$GEAR_ID"; }
do_Ports()        { collection /ports; }
do_PortsItem()    { item /ports "$PORT_ID"; }
do_Species()      { collection /species; }
do_SpeciesItem()  { item /species "$SPECIES_ID" -H "Accept-Language: $ACCEPT_LANGUAGE"; }
do_MapLand()      { collection /map/land; }
do_MapAreas()     { collection /map/statistical-areas; }
do_MapAreasItem() { item /map/statistical-areas "$AREA_OBJECT_ID"; }
do_MapPorts()     { collection /map/ports; }

do_RunAll() {
  ARG1="" ARG2=""
  local action
  for action in Health OpenApi Manifest ManifestEtag \
    Vessels VesselsItem Gears GearsItem Ports PortsItem Species SpeciesItem \
    MapLand MapAreas MapAreasItem MapPorts; do
    "do_${action}"
    echo
  done
}

# ---- Dispatch ---------------------------------------------------------------

case "$ACTION" in
  Health)       do_Health ;;
  OpenApi)      do_OpenApi ;;
  Manifest)     do_Manifest ;;
  ManifestEtag) do_ManifestEtag ;;
  Vessels)      do_Vessels ;;
  VesselsItem)  do_VesselsItem ;;
  Gears)        do_Gears ;;
  GearsItem)    do_GearsItem ;;
  Ports)        do_Ports ;;
  PortsItem)    do_PortsItem ;;
  Species)      do_Species ;;
  SpeciesItem)  do_SpeciesItem ;;
  MapLand)      do_MapLand ;;
  MapAreas)     do_MapAreas ;;
  MapAreasItem) do_MapAreasItem ;;
  MapPorts)     do_MapPorts ;;
  RunAll)       do_RunAll ;;
  *)
    echo "Error: unknown parameter '$ACTION'" >&2
    usage
    ;;
esac
