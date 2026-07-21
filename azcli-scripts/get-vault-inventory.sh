#!/usr/bin/env bash
#
# get-vault-inventory.sh
#
# Tenant-wide Recovery Services Vault inventory with security signals,
# using Azure Resource Graph for speed (no subscription iteration).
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
# Blog   : https://shankuehn.io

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

QUERY=$(cat <<'KQL'
resources
| where type =~ "microsoft.recoveryservices/vaults"
| extend
    ImmutabilityState = coalesce(tostring(properties.immutabilitySettings.immutabilityState), "NotConfigured"),
    SoftDeleteState   = coalesce(tostring(properties.securitySettings.softDeleteSettings.softDeleteState), "Unknown"),
    SoftDeleteDays    = tostring(properties.securitySettings.softDeleteSettings.softDeleteRetentionPeriodInDays)
| project
    VaultName      = name,
    ResourceGroup  = resourceGroup,
    SubscriptionId = subscriptionId,
    Location       = location,
    ImmutabilityState,
    SoftDeleteState,
    SoftDeleteDays
| order by VaultName asc
KQL
)

az graph query -q "$QUERY" --first 1000 --output "$OUTPUT" \
  --query "data" 2>/dev/null || az graph query -q "$QUERY" --first 1000 --output "$OUTPUT"
