#!/usr/bin/env bash
#
# get-vault-inventory.sh
#
# Tenant-wide vault inventory with security signals, covering BOTH Azure
# Backup vault types: Recovery Services Vaults and Backup Vaults.
# Uses Azure Resource Graph for speed (no subscription iteration).
#
# Requirements:
#   - Azure CLI with the resource-graph extension
#     az extension add --name resource-graph
#   - Reader access on target subscriptions
#
# Usage:
#   ./get-vault-inventory.sh                 # table output
#   ./get-vault-inventory.sh --output json   # json output
#
# Author : Shannon Eldridge-Kuehn
# Blog   : https://wrongroadsworthtaking.com

set -euo pipefail

OUTPUT="table"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output)
      OUTPUT="$2"
      shift 2
      ;;
    -h|--help)
      grep '^#' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if ! az extension show --name resource-graph >/dev/null 2>&1; then
  echo "The resource-graph extension is required. Install with:" >&2
  echo "  az extension add --name resource-graph" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QUERY_FILE="${SCRIPT_DIR}/../queries/vault-immutability-state.kql"

if [[ ! -f "$QUERY_FILE" ]]; then
  echo "Query file not found: $QUERY_FILE" >&2
  exit 1
fi

az graph query -q "$(cat "$QUERY_FILE")" --first 1000 --output "$OUTPUT"
