<#
.SYNOPSIS
    Example: soft delete audit scoped to specific subscriptions with a
    custom retention floor.

.NOTES
    Author : Shannon Eldridge-Kuehn
    Blog   : https://wrongroadsworthtaking.com
#>

Import-Module "$PSScriptRoot/../src/AzureBackupPostureToolkit.psd1" -Force

$productionSubs = @(
    '00000000-0000-0000-0000-000000000001'
    '00000000-0000-0000-0000-000000000002'
)

# Production gets a 45 day floor; adjust to your detection window
Get-AbptSoftDeleteAudit -SubscriptionId $productionSubs -FloorDays 45 |
    Sort-Object Compliant, VaultName |
    Format-Table Subscription, VaultType, VaultName, SoftDeleteState, SoftDeleteRetentionDays, RecommendedAction -Wrap
