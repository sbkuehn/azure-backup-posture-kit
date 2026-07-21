function Get-AbptVaultInventory {
    <#
    .SYNOPSIS
        Enumerates Recovery Services Vaults across subscriptions with security signals.

    .DESCRIPTION
        Iterates every enabled subscription in the current context (or a
        supplied subset) and returns one object per vault with immutability
        state, soft delete configuration, and Resource Guard association.

        Requires Reader access on target subscriptions. This function makes no
        changes to any resource.

    .PARAMETER SubscriptionId
        One or more subscription IDs to scope the inventory. Defaults to all
        enabled subscriptions visible to the current context.

    .EXAMPLE
        Get-AbptVaultInventory

        Full tenant inventory to the pipeline.

    .EXAMPLE
        Get-AbptVaultInventory -SubscriptionId 'xxxx-xxxx' | Export-Csv ./vaults.csv -NoTypeInformation

        Scoped inventory exported to CSV.

    .NOTES
        Author : Shannon Eldridge-Kuehn
        Blog   : https://shankuehn.io
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter()]
        [string[]]$SubscriptionId
    )

    begin {
        $originalContext = Get-AzContext
        $subscriptions = Resolve-AbptSubscription -SubscriptionId $SubscriptionId
        Write-Verbose "Scanning $(@($subscriptions).Count) subscription(s)."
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

            $vaults = @()
            try {
                $vaults = Get-AzRecoveryServicesVault -ErrorAction Stop
            }
            catch {
                Write-Warning "Failed to enumerate vaults in '$($sub.Name)': $_"
                continue
            }

            foreach ($vault in $vaults) {
                $signals = Get-AbptVaultSecuritySignals -Vault $vault

                [PSCustomObject]@{
                    PSTypeName              = 'Abpt.VaultInventoryItem'
                    Subscription            = $sub.Name
                    SubscriptionId          = $sub.Id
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
    }

    end {
        if ($originalContext) {
            Set-AzContext -Context $originalContext -ErrorAction SilentlyContinue | Out-Null
        }
    }
}
