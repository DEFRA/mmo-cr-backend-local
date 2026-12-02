#!/bin/bash
#
# UPmanual.sh - Manual curl helper for the User Profile Service (mock), in the
# same style as CRmanual.sh.
#
# Usage:
#   scripts/UPmanual.sh <Action> [value]
#
# Actions:
#   Health                      Health probe
#   UserRoles [entraObjectId]   GET /users/{entraObjectId}/roles
#   RoleDefs  [serviceId]       GET /roles-definitions/services/{serviceId}
#   RunAll                      Runs Health, UserRoles and RoleDefs (using the
#                               env var / default values)
#
# The optional [value] argument overrides the matching environment variable
# for that run; the variable (or its default) is used when it is omitted.
#
# Environment variables (defaults shown) may be overridden before running:
#   UP_URL, ENTRA_OBJECT_ID, SERVICE_ID

set -euo pipefail

# ---- Defaults --------------------------------------------------------------
: "${UP_URL:=http://localhost:3005}"
: "${ENTRA_OBJECT_ID:=11111111-2222-3333-4444-555555555555}"
: "${SERVICE_ID:=catch-recording}"

usage() {
  sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  usage
fi

ACTION="$1"
ARG="${2:-}"

# ---- Individual actions -----------------------------------------------------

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

do_Health() {
  echo "# Health probe"
  curl -s "$UP_URL/health" | print_json
}

do_UserRoles() {
  local id="${ARG:-$ENTRA_OBJECT_ID}"
  echo "# Roles assigned to user $id"
  curl -s "$UP_URL/users/$id/roles" | print_json
}

do_RoleDefs() {
  local id="${ARG:-$SERVICE_ID}"
  echo "# Role definitions for service $id"
  curl -s "$UP_URL/roles-definitions/services/$id" | print_json
}

do_RunAll() {
  ARG=""
  do_Health
  echo
  do_UserRoles
  echo
  do_RoleDefs
}

# ---- Dispatch ---------------------------------------------------------------

case "$ACTION" in
  Health)    do_Health ;;
  UserRoles) do_UserRoles ;;
  RoleDefs)  do_RoleDefs ;;
  RunAll)    do_RunAll ;;
  *)
    echo "Error: unknown parameter '$ACTION'" >&2
    usage
    ;;
esac
