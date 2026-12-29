function Get-AbptVaultInventory {
    <#
    .SYNOPSIS
        Enumerates Recovery Services Vaults AND Backup Vaults across
        subscriptions with normalized security signals.

    .DESCRIPTION
        Iterates every enabled subscription in the current context (or a
        supplied subset) and returns one object per vault, covering both
        Azure Backup vault types:

          - Recovery Services Vaults (microsoft.recoveryservices/vaults)
            via Az.RecoveryServices
          - Backup Vaults (microsoft.dataprotection/backupvaults)
            via Az.DataProtection

        Immutability and soft delete states are normalized to a common
        vocabulary so both vault types report and tier identically. See
        ConvertTo-AbptImmutabilityState and ConvertTo-AbptSoftDeleteState.

        Requires Reader access on target subscriptions. This function makes
        no changes to any resource.

    .PARAMETER SubscriptionId
        One or more subscription IDs to scope the inventory. Defaults to all
        enabled subscriptions visible to the current context.

    .PARAMETER VaultType
        Restrict the inventory to one vault type. Valid values:
        RecoveryServicesVault, BackupVault, All. Defaults to All.

    .EXAMPLE
        Get-AbptVaultInventory

        Full tenant inventory across both vault types.

    .EXAMPLE
        Get-AbptVaultInventory -VaultType BackupVault

        Backup Vaults only.

    .EXAMPLE
        Get-AbptVaultInventory | Group-Object VaultType | Select-Object Name, Count

        Quick count by vault type.

    .NOTES
        Author : Shannon Eldridge-Kuehn
        Blog   : https://wrongroadsworthtaking.com

        Backup Vault support added in v1.1.0.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter()]
        [string[]]$SubscriptionId,

        [Parameter()]
        [ValidateSet('RecoveryServicesVault', 'BackupVault', 'All')]
        [string]$VaultType = 'All'
    )

    begin {
        $originalContext = Get-AzContext
        $subscriptions = Resolve-AbptSubscription -SubscriptionId $SubscriptionId

        $includeRsv = $VaultType -in @('RecoveryServicesVault', 'All')
        $includeBv  = $VaultType -in @('BackupVault', 'All')

        $dataProtectionAvailable = $null -ne (Get-Command Get-AzDataProtectionBackupVault -ErrorAction SilentlyContinue)
        if ($includeBv -and -not $dataProtectionAvailable) {
            Write-Warning 'Az.DataProtection is not available; Backup Vaults will be skipped. Install with: Install-Module Az.DataProtection'
            $includeBv = $false
        }

        Write-Verbose "Scanning $(@($subscriptions).Count) subscription(s). RSV: $includeRsv, BackupVault: $includeBv"
    }

    process {
        foreach ($sub in $subscriptions) {
            Write-Verbose "Subscription: $($sub.Name) ($($sub.Id))"
            try {
                Set-AzContext -SubscriptionId $sub.Id -ErrorAction Stop | Out-Null
            }
            catch {
                Write-Warning "Could not set context for subscription '$($sub.Name)': $_"
                continue
            }

            # Recovery Services Vaults
            if ($includeRsv) {
                $rsvVaults = @()
                try {
                    $rsvVaults = Get-AzRecoveryServicesVault -ErrorAction Stop
                }
                catch {
                    Write-Warning "Failed to enumerate Recovery Services Vaults in '$($sub.Name)': $_"
                }

                foreach ($vault in $rsvVaults) {
                    $signals = Get-AbptRsvSecuritySignals -Vault $vault

                    [PSCustomObject]@{
                        PSTypeName              = 'Abpt.VaultInventoryItem'
                        Subscription            = $sub.Name
                        SubscriptionId          = $sub.Id
                        VaultType               = $signals.VaultType
                        VaultName               = $vault.Name
                        ResourceGroup           = $vault.ResourceGroupName
                        Location                = $vault.Location
                        VaultId                 = $vault.ID
                        ImmutabilityState       = $signals.ImmutabilityState
                        SoftDeleteState         = $signals.SoftDeleteState
                        SoftDeleteRetentionDays = $signals.SoftDeleteRetentionDays
                        ResourceGuardConfigured = $signals.ResourceGuardConfigured
                    }
                }
            }

            # Backup Vaults
            if ($includeBv) {
                $backupVaults = @()
                try {
                    $backupVaults = Get-AzDataProtectionBackupVault -SubscriptionId $sub.Id -ErrorAction Stop
                }
                catch {
                    Write-Warning "Failed to enumerate Backup Vaults in '$($sub.Name)': $_"
                }

                foreach ($vault in $backupVaults) {
                    $signals = Get-AbptBackupVaultSecuritySignals -Vault $vault

                    # Az.DataProtection exposes resource group via the Id;
                    # parse defensively rather than assuming a property name.
                    $rgName = $null
                    if ($vault.PSObject.Properties.Name -contains 'ResourceGroupName' -and $vault.ResourceGroupName) {
                        $rgName = $vault.ResourceGroupName
                    }
                    elseif ($vault.Id -match '/resource[Gg]roups/([^/]+)/') {
                        $rgName = $Matches[1]
                    }

                    [PSCustomObject]@{
                        PSTypeName              = 'Abpt.VaultInventoryItem'
                        Subscription            = $sub.Name
                        SubscriptionId          = $sub.Id
                        VaultType               = $signals.VaultType
                        VaultName               = $vault.Name
                        ResourceGroup           = $rgName
                        Location                = $vault.Location
                        VaultId                 = $vault.Id
                        ImmutabilityState       = $signals.ImmutabilityState
                        SoftDeleteState         = $signals.SoftDeleteState
                        SoftDeleteRetentionDays = $signals.SoftDeleteRetentionDays
                        ResourceGuardConfigured = $signals.ResourceGuardConfigured
                    }
                }
            }
        }
    }

    end {
        if ($originalContext) {
            Set-AzContext -Context $originalContext -ErrorAction SilentlyContinue | Out-Null
        }
    }
}
