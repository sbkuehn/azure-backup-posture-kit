#!/usr/bin/env bash
#
# check-resource-guard.sh
#
# Reports Multi-User Authorization (Resource Guard) coverage. Vaults without
# a Resource Guard association allow a single administrator to perform
# destructive operations: disabling immutability, deleting backup data,
# and modifying protection policies.
#
# Also enumerates Resource Guard resources themselves, so you can verify
# they live in a separate subscription from the vaults they protect.
#
# Requirements:
#   - Azure CLI with the resource-graph extension
#   - jq
#
# Usage:
#   ./check-resource-guard.sh
#
# Author : Shannon Eldridge-Kuehn
# Blog   : https://wrongroadsworthtaking.com

set -euo pipefail

command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

echo "=== Resource Guard Resources in Tenant ==="
echo ""

GUARD_QUERY='resources
| where type =~ "microsoft.dataprotection/resourceguards"
| project GuardName = name, ResourceGroup = resourceGroup, SubscriptionId = subscriptionId, Location = location'

GUARDS=$(az graph query -q "$GUARD_QUERY" --first 1000 --output json)
GUARD_COUNT=$(echo "$GUARDS" | jq '.data | length')

if [[ "$GUARD_COUNT" -eq 0 ]]; then
  echo "No Resource Guard resources found in the tenant."
  echo "Every vault is relying on single-admin authorization for destructive operations."
else
  echo "$GUARDS" | jq -r '
    .data[] |
    [.GuardName, .ResourceGroup, .SubscriptionId, .Location] |
    @tsv' | column -t -s $'\t' -N "GUARD,RESOURCE_GROUP,SUBSCRIPTION,LOCATION"
fi

echo ""
echo "=== Vault MUA Association Status ==="
echo ""

VAULT_QUERY='resources
| where type =~ "microsoft.recoveryservices/vaults"
| extend VaultType = "RecoveryServicesVault", GuardRequests = tostring(properties.resourceGuardOperationRequests)
| union (
    resources
    | where type =~ "microsoft.dataprotection/backupvaults"
    | extend VaultType = "BackupVault", GuardRequests = tostring(properties.resourceGuardOperationRequests)
    )
| extend MUAConfigured = iff(isnotempty(GuardRequests) and GuardRequests != "[]", "Yes", "No")
| project VaultType, VaultName = name, ResourceGroup = resourceGroup, SubscriptionId = subscriptionId, MUAConfigured
| order by MUAConfigured asc, VaultType asc, VaultName asc'

az graph query -q "$VAULT_QUERY" --first 1000 --output json | jq -r '
  .data[] |
  [.VaultType, .VaultName, .ResourceGroup, .MUAConfigured] |
  @tsv' | column -t -s $'\t' -N "TYPE,VAULT,RESOURCE_GROUP,MUA"
