#!/bin/bash
#
# CRmanual.sh - Manual curl helper for the Catch Recording Service, based on
# docs/running-locally-with-docker-compose.md (mmo-cr-catch-recording-service).
#
# Usage:
#   scripts/CRmanual.sh <Action> [submission-version]
#   (the optional submission-version is only used by PdfDownload; default 1)
#
# Actions:
#   Health        Health probe
#   WebCreate     Create the first persistent DRAFT Catch Record for a vessel
#   MobCreate     Same as WebCreate, plus an explicit catchRecordReference
#                 (GBR-{RSS}-{DDMMYY}-{HHMMSS})
#   GetCR         Retrieve one Catch Record
#   GetCrAll      List your own Catch Records (no limit param; server default applies)
#   GetCrAllHistory  Combined lifecycle/audit history for $CATCH_RECORD_ID (no limit param)
#   GetBasics     List/Get/History curl commands that read catch records
#   SaveTrip      PATCH trip — a complete section object
#   SavePairing   PATCH pairFishing — enabled
#   SaveGears     PATCH gears — an array
#   SaveNoLanded  PATCH speciesNotLanded
#   SaveWeb       Runs WebCreate, SaveTrip, SavePairing, SaveGears, SaveNoLanded in sequence
#   SaveMob       Complete mobile replacement (PUT)
#   Submit        Lifecycle transitions and submission artifacts, up to retrieving
#                 an immutable artifact body (json/pdf) as an attachment download
#   PdfDownload [N]  Download submission version N (default 1) of the PDF for
#                 $CATCH_RECORD_ID to catchRecord.pdf
#   Amend         Start an in-place amendment (SUBMITTED/COMPLETE -> DRAFT)
#   FavAddGears      Add a favourite gear
#   FavListGears     List favourite gears
#   FavDelGears      Remove a favourite gear
#   FavAddSpecies    Add a favourite species
#   FavListSpecies   List favourite species
#   FavDelSpecies    Remove a favourite species
#   FavAddPorts      Add a favourite port
#   FavListPorts     List favourite ports
#   FavDelPorts      Remove a favourite port
#   FavAddSkippers   Add a vessel-owned skipper (captures its "id" as SKIPPER_ID)
#   FavListSkippers  List vessel-owned skippers
#   FavDelSkippers   Remove a vessel-owned skipper (uses SKIPPER_ID)
#   FavAddAll        Runs FavAddGears, FavAddSpecies, FavAddPorts, FavAddSkippers
#   FavDelAll        Runs FavDelGears, FavDelSpecies, FavDelPorts, FavDelSkippers
#   FavListAll       Runs FavListGears, FavListSpecies, FavListPorts, FavListSkippers
#   RunAll           Runs every command implemented above, in a sensible order
#
# Environment variables (defaults shown) may be overridden before running:
#   TOKEN, VESSEL_ID, VERSION, PORT_ID, CR_URL, GEAR_ID, CHARACTERISTIC_ID,
#   STATISTICAL_AREA_ID, SPECIES_ID, RSS, CATCH_RECORD_ID, SKIPPER_ID

set -euo pipefail

# ---- State persistence -------------------------------------------------------
# Each invocation of this script is a separate process, so a plain `export`
# only lives for that single run. To let CATCH_RECORD_ID/VERSION persist
# across separate commands (e.g. `CRmanual.sh WebCreate` followed later by
# `CRmanual.sh GetCR`), they are also written to and reloaded from a small
# state file sitting next to this script.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="${SCRIPT_DIR}/.CRmanual.state"

if [ -f "$STATE_FILE" ]; then
  # shellcheck disable=SC1090
  source "$STATE_FILE"
fi

# Persists the given VAR=value env assignment to disk (replacing any existing
# entry for that var) and exports it in the current process.
save_state() {
  local var="$1" value="$2"
  export "${var}=${value}"
  touch "$STATE_FILE"
  grep -v "^export ${var}=" "$STATE_FILE" > "${STATE_FILE}.tmp" 2>/dev/null || true
  mv "${STATE_FILE}.tmp" "$STATE_FILE"
  echo "export ${var}=\"${value}\"" >> "$STATE_FILE"
}

# ---- Defaults --------------------------------------------------------------
: "${TOKEN:=Bearer write-token}"
: "${VESSEL_ID:=00000000-0000-4000-8000-000000000012}"
: "${VERSION:=1}"
: "${PORT_ID:=4e9d942b-ca2e-4983-a38d-6fdfc960ef88}"
: "${CR_URL:=http://localhost:3003}"
: "${GEAR_ID:=F3C85F59-1196-43DA-B74B-909F7D7BE451}"
: "${CHARACTERISTIC_ID:=75059cf6-a23c-5612-80e6-c7f5031c9519}"
: "${STATISTICAL_AREA_ID:=50640}"
: "${SPECIES_ID:=F7C56C89-DC86-490E-82AB-637BB1B40F0C}"
: "${RSS:=BM45}"
: "${CATCH_RECORD_ID:=}"
: "${SKIPPER_ID:=}"

usage() {
  sed -n '2,48p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  usage
fi

ACTION="$1"
ARG2="${2:-}"
if [ -n "$ARG2" ]; then
  if [ "$ACTION" != "PdfDownload" ]; then
    echo "Error: '$ACTION' does not accept an extra parameter" >&2
    usage
  fi
  if ! [[ "$ARG2" =~ ^[1-9][0-9]*$ ]]; then
    echo "Error: submission version must be a positive integer" >&2
    usage
  fi
fi

# ---- Individual actions -----------------------------------------------------

# Pretty-print a JSON response body via jq; falls back gracefully when the
# body is empty (e.g. 204 No Content from DELETE endpoints).
print_json() {
  local body
  body="$(cat)"
  if [ -z "$body" ]; then
    echo "(no content)"
  else
    echo "$body" | jq . 2>/dev/null || echo "$body"
  fi
}

# Extracts "version" from a PATCH/PUT JSON response and persists it, so the
# next chained save in this script (or a later invocation) uses the
# up-to-date If-Match value instead of a stale one.
update_version_from() {
  local response="$1" new_version
  new_version=$(echo "$response" | jq -r '.version // empty' 2>/dev/null || true)
  if [ -n "${new_version:-}" ]; then
    save_state VERSION "$new_version"
    echo ">>> VERSION updated to $VERSION"
  fi
}

do_Health() {
  echo "# Health probe"
  curl -s "$CR_URL/health" | print_json
}

do_WebCreate() {
  echo "# Create the first persistent DRAFT Catch Record for a vessel."
  local response
  response=$(curl -s -X POST "$CR_URL/v1/catch-records" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -H "Idempotency-Key: $(uuidgen)" \
    -d "{\"vesselId\": \"$VESSEL_ID\"}")

  echo "$response" | print_json

  local new_id new_version
  new_id=$(echo "$response" | jq -r '.id // empty')
  new_version=$(echo "$response" | jq -r '.version // empty')

  if [ -n "${new_id:-}" ]; then
    save_state CATCH_RECORD_ID "$new_id"
    echo ">>> CATCH_RECORD_ID updated to $CATCH_RECORD_ID"
  fi
  if [ -n "${new_version:-}" ]; then
    save_state VERSION "$new_version"
    echo ">>> VERSION updated to $VERSION"
  fi
}

do_MobCreate() {
  echo "# Create the first persistent DRAFT Catch Record for a vessel, with an"
  echo "# explicit catchRecordReference (GBR-{RSS}-{DDMMYY}-{HHMMSS})."
  local catch_record_reference
  catch_record_reference="GBR-${RSS}-$(date +%d%m%y)-$(date +%H%M%S)"

  local response
  response=$(curl -s -X POST "$CR_URL/v1/catch-records" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -H "Idempotency-Key: $(uuidgen)" \
    -d "{\"vesselId\": \"$VESSEL_ID\", \"catchRecordReference\": \"$catch_record_reference\"}")

  echo "$response" | print_json

  local new_id new_version
  new_id=$(echo "$response" | jq -r '.id // empty')
  new_version=$(echo "$response" | jq -r '.version // empty')

  if [ -n "${new_id:-}" ]; then
    save_state CATCH_RECORD_ID "$new_id"
    echo ">>> CATCH_RECORD_ID updated to $CATCH_RECORD_ID"
  fi
  if [ -n "${new_version:-}" ]; then
    save_state VERSION "$new_version"
    echo ">>> VERSION updated to $VERSION"
  fi
}

do_GetCR() {
  echo "# Retrieve one Catch Record "
  curl -s "$CR_URL/v1/catch-records/$CATCH_RECORD_ID" \
    -H "Authorization: $TOKEN" | print_json
}

do_GetCrAll() {
  echo "# List your own Catch Records"
  curl -s "$CR_URL/v1/catch-records" \
    -H "Authorization: $TOKEN" | print_json
}

do_GetCrAllHistory() {
  echo "# Combined lifecycle/audit history"
  curl -s "$CR_URL/v1/catch-records/$CATCH_RECORD_ID/history" \
    -H "Authorization: $TOKEN" | print_json
}

do_GetBasics() {
  echo "# List your own Catch Records"
  curl -s "$CR_URL/v1/catch-records?limit=20" \
    -H "Authorization: $TOKEN" | print_json

  echo
  echo "# Retrieve one Catch Record"
  curl -s "$CR_URL/v1/catch-records/$CATCH_RECORD_ID" \
    -H "Authorization: $TOKEN" | print_json

  echo
  echo "# Combined lifecycle/audit history"
  curl -s "$CR_URL/v1/catch-records/$CATCH_RECORD_ID/history?limit=20" \
    -H "Authorization: $TOKEN" | print_json
}

do_SaveTrip() {
  echo "# trip — a complete section object"
  local response
  response=$(curl -s -X PATCH "$CR_URL/v1/catch-records/$CATCH_RECORD_ID" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -H "If-Match: $VERSION" \
    -d "{
      \"section\": \"trip\",
      \"data\": {
        \"startedAndFinishedToday\": true,
        \"departurePort\": { \"id\": \"$PORT_ID\" },
        \"returnPort\": { \"id\": \"$PORT_ID\" }
      }
    }")
  echo "$response" | print_json
  update_version_from "$response"
}

do_SavePairing() {
  echo "# pairFishing — enabled"
  local response
  response=$(curl -s -X PATCH "$CR_URL/v1/catch-records/$CATCH_RECORD_ID" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -H "If-Match: $VERSION" \
    -d '{
      "section": "pairFishing",
      "data": { "enabled": false, "pairVessel": null, "pairSkipperName": null }
    }')
  echo "$response" | print_json
  update_version_from "$response"
}

do_SaveGears() {
  echo "# gears — an array"
  local response
  response=$(curl -s -X PATCH "$CR_URL/v1/catch-records/$CATCH_RECORD_ID" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -H "If-Match: $VERSION" \
    -d "{
      \"section\": \"gears\",
      \"data\": [
        {
          \"gear\": { \"id\": \"$GEAR_ID\" },
          \"statisticalArea\": { \"id\": \"$STATISTICAL_AREA_ID\" },
          \"characteristics\": [
            { \"characteristicId\": \"$CHARACTERISTIC_ID\", \"value\": 9 }
          ],
          \"speciesCaught\": [
            {
              \"id\": \"$SPECIES_ID\",
              \"weightAboveMinimumKg\": 120.5,
              \"weightBelowMinimumKg\": 4,
              \"weightLegallyDiscardedKg\": null,
              \"weightPrecision\": \"oneDecimalPlace\"
            }
          ]
        }
      ]
    }")
  echo "$response" | print_json
  update_version_from "$response"
}

do_SaveNoLanded() {
  echo "# speciesNotLanded — a root-level, trip-wide array"
  local response
  response=$(curl -s -X PATCH "$CR_URL/v1/catch-records/$CATCH_RECORD_ID" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -H "If-Match: $VERSION" \
    -d "{
      \"section\": \"speciesNotLanded\",
      \"data\": [
        {
          \"id\": \"$SPECIES_ID\",
          \"weightAboveMinimumKg\": null,
          \"weightBelowMinimumKg\": 2.5,
          \"weightLegallyDiscardedKg\": null,
          \"weightPrecision\": \"oneDecimalPlace\"
        }
      ]
    }")
  echo "$response" | print_json
  update_version_from "$response"
}

do_SaveWeb() {
  do_WebCreate
  echo
  do_SaveTrip
  echo
  do_SavePairing
  echo
  do_SaveGears
  echo
  do_SaveNoLanded
}

do_SaveMob() {
  echo "# Complete mobile replacement (PUT)"
  local response
  response=$(curl -s -X PUT "$CR_URL/v1/catch-records/$CATCH_RECORD_ID" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -H "If-Match: $VERSION" \
    -d "{
      \"vessel\": { \"id\": \"$VESSEL_ID\" },
      \"trip\": {
        \"startedAndFinishedToday\": true,
        \"departurePort\": { \"id\": \"$PORT_ID\" },
        \"returnPort\": { \"id\": \"$PORT_ID\" }
      },
      \"pairFishing\": { \"enabled\": false, \"pairVessel\": null, \"pairSkipperName\": null },
      \"gears\": [
        {
          \"gear\": { \"id\": \"$GEAR_ID\" },
          \"statisticalArea\": { \"id\": \"$STATISTICAL_AREA_ID\" },
          \"characteristics\": [
            { \"characteristicId\": \"$CHARACTERISTIC_ID\", \"value\": 9 }
          ],
          \"speciesCaught\": []
        }
      ],
      \"speciesNotLanded\": []
    }")
  echo "$response" | print_json
  update_version_from "$response"
}

do_Submit() {
  echo "# Submit — generates the immutable JSON snapshot and PDF receipt"
  local response
  response=$(curl -s -X POST "$CR_URL/v1/catch-records/$CATCH_RECORD_ID/submission" \
    -H "Authorization: $TOKEN" \
    -H "If-Match: $VERSION" \
    -H "Idempotency-Key: $(uuidgen)")
  echo "$response" | print_json
  update_version_from "$response"

  echo
  echo "# List every submission version's artifact metadata (no artifact body)"
  curl -s "$CR_URL/v1/catch-records/$CATCH_RECORD_ID/submissions" \
    -H "Authorization: $TOKEN" | print_json

  echo
  echo "# Retrieve one immutable artifact body (json) as an attachment download"
  curl -s "$CR_URL/v1/catch-records/$CATCH_RECORD_ID/submissions/1/json" \
    -H "Authorization: $TOKEN" \
    -o snapshot.json

  echo
  echo "# Retrieve one immutable artifact body (pdf) as an attachment download"
  curl -s "$CR_URL/v1/catch-records/$CATCH_RECORD_ID/submissions/1/pdf" \
    -H "Authorization: $TOKEN" \
    -o receipt.pdf
}

do_PdfDownload() {
  echo "# Download the PDF CR ($CATCH_RECORD_ID submission version ${1:-1}) to catchRecord.pdf"
  curl -s "$CR_URL/v1/catch-records/$CATCH_RECORD_ID/submissions/${1:-1}/pdf" \
    -H "Authorization: $TOKEN" \
    -o catchRecord.pdf
}

do_Amend() {
  echo "# Start an in-place amendment (SUBMITTED/COMPLETE -> DRAFT)"
  local response
  response=$(curl -s -X POST "$CR_URL/v1/catch-records/$CATCH_RECORD_ID/edit-start" \
    -H "Authorization: $TOKEN" \
    -H "If-Match: $VERSION" \
    -H "Idempotency-Key: $(uuidgen)" \
    -H "Content-Type: application/json" \
    -d "{\"amendmentReason\":\"${AMEND_REASON:-Need to amend record}\"}")
  echo "$response" | print_json
  update_version_from "$response"
}

do_FavListGears() {
  echo "# Favourite gears — list"
  curl -s "$CR_URL/v1/vessels/$VESSEL_ID/favourite-gears" \
    -H "Authorization: $TOKEN" | print_json
}

do_FavAddGears() {
  echo "# Add a favourite gear"
  curl -s -X POST "$CR_URL/v1/vessels/$VESSEL_ID/favourite-gears" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -d "{\"gearId\": \"$GEAR_ID\"}" | print_json
}

do_FavDelGears() {
  echo "# Remove the favourite gear"
  curl -s -X DELETE "$CR_URL/v1/vessels/$VESSEL_ID/favourite-gears/$GEAR_ID" \
    -H "Authorization: $TOKEN" | print_json
}

do_FavListSpecies() {
  echo "# Favourite species — list"
  curl -s "$CR_URL/v1/vessels/$VESSEL_ID/favourite-species" \
    -H "Authorization: $TOKEN" | print_json
}

do_FavAddSpecies() {
  echo "# Add a favourite species"
  curl -s -X POST "$CR_URL/v1/vessels/$VESSEL_ID/favourite-species" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -d "{\"speciesId\": \"$SPECIES_ID\"}" | print_json
}

do_FavDelSpecies() {
  echo "# Remove the favourite species"
  curl -s -X DELETE "$CR_URL/v1/vessels/$VESSEL_ID/favourite-species/$SPECIES_ID" \
    -H "Authorization: $TOKEN" | print_json
}

do_FavListPorts() {
  echo "# Favourite ports — list"
  curl -s "$CR_URL/v1/vessels/$VESSEL_ID/favourite-ports" \
    -H "Authorization: $TOKEN" | print_json
}

do_FavAddPorts() {
  echo "# Add a favourite port"
  curl -s -X POST "$CR_URL/v1/vessels/$VESSEL_ID/favourite-ports" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -d "{\"portId\": \"$PORT_ID\"}" | print_json
}

do_FavDelPorts() {
  echo "# Remove the favourite port"
  curl -s -X DELETE "$CR_URL/v1/vessels/$VESSEL_ID/favourite-ports/$PORT_ID" \
    -H "Authorization: $TOKEN" | print_json
}

do_FavListSkippers() {
  echo "# Vessel-owned skippers — list"
  curl -s "$CR_URL/v1/vessels/$VESSEL_ID/skippers" \
    -H "Authorization: $TOKEN" | print_json
}

do_FavAddSkippers() {
  echo "# Add a vessel-owned skipper — name is required; phoneNumber/email are each optional"
  local response
  response=$(curl -s -X POST "$CR_URL/v1/vessels/$VESSEL_ID/skippers" \
    -H "Authorization: $TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"name": "Jane Doe", "phoneNumber": "01234 567890", "email": "jane.doe@example.com"}')

  echo "$response" | print_json

  local new_skipper_id
  new_skipper_id=$(echo "$response" | jq -r '.id // .skippers[-1].id // empty')
  if [ -n "${new_skipper_id:-}" ]; then
    save_state SKIPPER_ID "$new_skipper_id"
    echo ">>> SKIPPER_ID updated to $SKIPPER_ID"
  fi
}

do_FavDelSkippers() {
  echo "# Remove the vessel-owned skipper"
  curl -s -X DELETE "$CR_URL/v1/vessels/$VESSEL_ID/skippers/$SKIPPER_ID" \
    -H "Authorization: $TOKEN" | print_json
}

do_FavAddAll() {
  do_FavAddGears
  echo
  do_FavAddSpecies
  echo
  do_FavAddPorts
  echo
  do_FavAddSkippers
}

do_FavDelAll() {
  do_FavDelGears
  echo
  do_FavDelSpecies
  echo
  do_FavDelPorts
  echo
  do_FavDelSkippers
}

do_FavListAll() {
  do_FavListGears
  echo
  do_FavListSpecies
  echo
  do_FavListPorts
  echo
  do_FavListSkippers
}

do_RunAll() {
  do_Health
  echo
  do_SaveWeb
  echo
  do_SaveMob
  echo
  do_Submit
  echo
  do_MobCreate
  echo
  do_GetBasics
  echo
  do_FavAddAll
  echo
  do_FavListAll
  echo
  do_FavDelAll
}

# ---- Dispatch ---------------------------------------------------------------

case "$ACTION" in
  Health)       do_Health ;;
  WebCreate)    do_WebCreate ;;
  MobCreate)    do_MobCreate ;;
  GetCR)        do_GetCR ;;
  GetCrAll)     do_GetCrAll ;;
  GetCrAllHistory) do_GetCrAllHistory ;;
  GetBasics)    do_GetBasics ;;
  SaveTrip)     do_SaveTrip ;;
  SavePairing)  do_SavePairing ;;
  SaveGears)    do_SaveGears ;;
  SaveNoLanded) do_SaveNoLanded ;;
  SaveWeb)      do_SaveWeb ;;
  SaveMob)      do_SaveMob ;;
  Submit)       do_Submit ;;
  PdfDownload)  do_PdfDownload "$ARG2" ;;
  Amend)        do_Amend ;;
  FavAddGears)     do_FavAddGears ;;
  FavListGears)    do_FavListGears ;;
  FavDelGears)     do_FavDelGears ;;
  FavAddSpecies)   do_FavAddSpecies ;;
  FavListSpecies)  do_FavListSpecies ;;
  FavDelSpecies)   do_FavDelSpecies ;;
  FavAddPorts)     do_FavAddPorts ;;
  FavListPorts)    do_FavListPorts ;;
  FavDelPorts)     do_FavDelPorts ;;
  FavAddSkippers)  do_FavAddSkippers ;;
  FavListSkippers) do_FavListSkippers ;;
  FavDelSkippers)  do_FavDelSkippers ;;
  FavAddAll)       do_FavAddAll ;;
  FavDelAll)       do_FavDelAll ;;
  FavListAll)      do_FavListAll ;;
  RunAll)          do_RunAll ;;
  *)
    echo "Error: unknown parameter '$ACTION'" >&2
    usage
    ;;
esac
