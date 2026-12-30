function Get-AbptResourceGuardStatus {
    <#
    .SYNOPSIS
        Reports Multi-User Authorization (Resource Guard) coverage across vaults.

    .DESCRIPTION
        Identifies which Recovery Services Vaults have a Resource Guard
        association protecting destructive operations, and which are relying
        on single-admin authorization alone.

        Resource Guard establishes a separate administrative boundary: critical
        operations require permissions on both the vault and the Resource
        Guard, which should live in a different subscription managed by a
        different team. A compromised backup admin account operating alone
        cannot bypass it.

    .PARAMETER SubscriptionId
        One or more subscription IDs to scope the report. Defaults to all
        enabled subscriptions.

    .PARAMETER UnprotectedOnly
        Return only vaults without a Resource Guard association.

    .EXAMPLE
        Get-AbptResourceGuardStatus -UnprotectedOnly

        Exception list of vaults where destructive operations require only a
        single administrator.

    .NOTES
        Author : Shannon Eldridge-Kuehn
        Blog   : https://wrongroadsworthtaking.com
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter()]
        [string[]]$SubscriptionId,

        [Parameter()]
        [ValidateSet('RecoveryServicesVault', 'BackupVault', 'All')]
        [string]$VaultType = 'All',

        [Parameter()]
        [switch]$UnprotectedOnly
    )

    $inventory = Get-AbptVaultInventory -SubscriptionId $SubscriptionId -VaultType $VaultType

    foreach ($vault in $inventory) {
        if ($UnprotectedOnly -and $vault.ResourceGuardConfigured) {
            continue
        }

        [PSCustomObject]@{
            PSTypeName              = 'Abpt.ResourceGuardStatusItem'
            Subscription            = $vault.Subscription
            VaultType               = $vault.VaultType
            VaultName               = $vault.VaultName
            ResourceGroup           = $vault.ResourceGroup
            Location                = $vault.Location
            ResourceGuardConfigured = $vault.ResourceGuardConfigured
            RiskNote                = if ($vault.ResourceGuardConfigured) {
                'MUA protects destructive operations'
            }
            else {
                'Single compromised admin can perform destructive operations'
            }
        }
    }
}
