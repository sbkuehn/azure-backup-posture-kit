#!/usr/bin/env bash
#
# audit-soft-delete.sh
#
# Exception report: vaults where soft delete is not AlwaysOn or retention
# is below a configurable floor. AlwaysOn matters because it prevents
# administrators from disabling soft delete, closing the disable-first
# attack path in credential compromise scenarios.
#
# Requirements:
#   - Azure CLI with the resource-graph extension
#   - jq
#
# Usage:
#   ./audit-soft-delete.sh                    # default 30 day floor
#   ./audit-soft-delete.sh --floor-days 45    # custom floor
#
# Author : Shannon Eldridge-Kuehn
# Blog   : https://shankuehn.io

set -euo pipefail

FLOOR_DAYS=30

while [[ $# -gt 0 ]]; do
  case "$1" in
    --floor-days)
      FLOOR_DAYS="$2"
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

command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

QUERY=$(cat <<KQL
resources
| where type =~ "microsoft.recoveryservices/vaults"
| extend
    SoftDeleteState = coalesce(tostring(properties.securitySettings.softDeleteSettings.softDeleteState), "Unknown"),
    SoftDeleteDays  = toint(properties.securitySettings.softDeleteSettings.softDeleteRetentionPeriodInDays)
| where SoftDeleteState != "AlwaysOn" or isnull(SoftDeleteDays) or SoftDeleteDays < ${FLOOR_DAYS}
| project
    VaultName      = name,
    ResourceGroup  = resourceGroup,
    SubscriptionId = subscriptionId,
    SoftDeleteState,
    SoftDeleteDays
| order by SoftDeleteState asc, VaultName asc
KQL
)

echo "=== Soft Delete Audit (floor: ${FLOOR_DAYS} days) ==="
echo ""

RESULT=$(az graph query -q "$QUERY" --first 1000 --output json)
COUNT=$(echo "$RESULT" | jq '.data | length')

if [[ "$COUNT" -eq 0 ]]; then
  echo "All vaults pass: soft delete AlwaysOn with retention at or above ${FLOOR_DAYS} days."
  exit 0
fi

echo "$RESULT" | jq -r '
  .data[] |
  [.VaultName, .ResourceGroup, .SoftDeleteState, (.SoftDeleteDays // "n/a" | tostring)] |
  @tsv' | column -t -s $'\t' -N "VAULT,RESOURCE_GROUP,STATE,RETENTION_DAYS"

echo ""
echo "${COUNT} vault(s) require attention."
