function Get-AbptSoftDeleteAudit {
    <#
    .SYNOPSIS
        Identifies vaults with weak or missing soft delete configuration.

    .DESCRIPTION
        Audits soft delete state across all vaults in scope and returns only
        those that fail the policy check: soft delete not AlwaysOn, or
        retention below the configured floor.

        The AlwaysOn state matters because it prevents administrators from
        disabling soft delete on the vault, closing the disable-first attack
        path used in credential compromise scenarios.

    .PARAMETER SubscriptionId
        One or more subscription IDs to scope the audit. Defaults to all
        enabled subscriptions.

    .PARAMETER FloorDays
        Minimum acceptable soft delete retention in days. Defaults to 30.
        Configurable up to 180 in the platform.

    .PARAMETER IncludeCompliant
        Include vaults that pass the check, with a Compliant status, for full
        reporting rather than exception reporting.

    .EXAMPLE
        Get-AbptSoftDeleteAudit -FloorDays 45

        Exception report for all vaults below a 45 day retention floor.

    .EXAMPLE
        Get-AbptSoftDeleteAudit -IncludeCompliant | Export-Csv ./soft-delete-audit.csv -NoTypeInformation

        Full audit including compliant vaults.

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
        [ValidateRange(14, 180)]
        [int]$FloorDays = 30,

        [Parameter()]
        [switch]$IncludeCompliant
    )

    $inventory = Get-AbptVaultInventory -SubscriptionId $SubscriptionId -VaultType $VaultType

    foreach ($vault in $inventory) {
        $isAlwaysOn   = $vault.SoftDeleteState -eq 'AlwaysOn'
        $meetsFloor   = ($null -ne $vault.SoftDeleteRetentionDays) -and ($vault.SoftDeleteRetentionDays -ge $FloorDays)
        $isCompliant  = $isAlwaysOn -and $meetsFloor

        if ($isCompliant -and -not $IncludeCompliant) {
            continue
        }

        $action = if (-not $isAlwaysOn -and $vault.SoftDeleteState -eq 'Disabled') {
            'Enable soft delete, then move to AlwaysOn'
        }
        elseif (-not $isAlwaysOn) {
            'Move soft delete to AlwaysOn'
        }
        elseif (-not $meetsFloor) {
            "Increase retention to at least $FloorDays days"
        }
        else {
            'None'
        }

        [PSCustomObject]@{
            PSTypeName              = 'Abpt.SoftDeleteAuditItem'
            Subscription            = $vault.Subscription
            VaultType               = $vault.VaultType
            VaultName               = $vault.VaultName
            ResourceGroup           = $vault.ResourceGroup
            SoftDeleteState         = $vault.SoftDeleteState
            SoftDeleteRetentionDays = $vault.SoftDeleteRetentionDays
            FloorDays               = $FloorDays
            Compliant               = $isCompliant
            RecommendedAction       = $action
        }
    }
}
