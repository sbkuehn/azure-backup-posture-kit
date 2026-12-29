#!/usr/bin/env bash
#
# audit-soft-delete.sh
#
# Exception report covering BOTH vault types: vaults where soft delete is
# not AlwaysOn or retention is below a configurable floor. AlwaysOn matters
# because it prevents administrators from disabling soft delete, closing
# the disable-first attack path in credential compromise scenarios.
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
# Blog   : https://wrongroadsworthtaking.com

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
| extend VaultType = "RecoveryServicesVault",
         SoftDeleteRaw  = tostring(properties.securitySettings.softDeleteSettings.softDeleteState),
         SoftDeleteDays = toint(properties.securitySettings.softDeleteSettings.softDeleteRetentionPeriodInDays)
| union (
    resources
    | where type =~ "microsoft.dataprotection/backupvaults"
    | extend VaultType = "BackupVault",
             SoftDeleteRaw  = tostring(properties.securitySettings.softDeleteSettings.state),
             SoftDeleteDays = toint(properties.securitySettings.softDeleteSettings.retentionDurationInDays)
    )
| extend SoftDeleteState = case(
    SoftDeleteRaw == "AlwaysOn", "AlwaysOn",
    SoftDeleteRaw in ("Enabled", "On"), "Enabled",
    SoftDeleteRaw in ("Disabled", "Off"), "Disabled",
    "Unknown")
| where SoftDeleteState != "AlwaysOn" or isnull(SoftDeleteDays) or SoftDeleteDays < ${FLOOR_DAYS}
| project
    VaultType,
    VaultName      = name,
    ResourceGroup  = resourceGroup,
    SubscriptionId = subscriptionId,
    SoftDeleteState,
    SoftDeleteDays
| order by VaultType asc, SoftDeleteState asc, VaultName asc
KQL
)

echo "=== Soft Delete Audit, both vault types (floor: ${FLOOR_DAYS} days) ==="
echo ""

RESULT=$(az graph query -q "$QUERY" --first 1000 --output json)
COUNT=$(echo "$RESULT" | jq '.data | length')

if [[ "$COUNT" -eq 0 ]]; then
  echo "All vaults pass: soft delete AlwaysOn with retention at or above ${FLOOR_DAYS} days."
  exit 0
fi

echo "$RESULT" | jq -r '
  .data[] |
  [.VaultType, .VaultName, .ResourceGroup, .SoftDeleteState, (.SoftDeleteDays // "n/a" | tostring)] |
  @tsv' | column -t -s $'\t' -N "TYPE,VAULT,RESOURCE_GROUP,STATE,RETENTION_DAYS"

echo ""
echo "${COUNT} vault(s) require attention."
