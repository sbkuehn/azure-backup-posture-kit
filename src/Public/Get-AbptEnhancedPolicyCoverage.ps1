function Get-AbptEnhancedPolicyCoverage {
    <#
    .SYNOPSIS
        Reports which protected Azure VMs are on enhanced backup policies
        versus standard policies.

    .DESCRIPTION
        Enhanced backup policies support Azure VM backup as frequently as
        every four hours, versus daily on standard policies. This function
        enumerates Recovery Services Vaults, inventories their VM backup
        policies and protected VM items, and reports each protected VM with
        its policy sub type.

        VMs on standard policies are flagged as candidates for enhanced
        policy migration. This is an eligibility signal, not a mandate:
        whether a workload needs four hour recovery points is a recovery
        objective conversation, not a checkbox. But you cannot have that
        conversation without knowing where you stand.

        Note: migrating a VM from a standard to an enhanced policy is
        currently a one way move in the platform. Treat migration decisions
        with the same care as any other irreversible backup change.

        This function reads Recovery Services Vaults only, because enhanced
        VM backup policies are an RSV concept. Backup Vaults protect other
        workload types with their own policy model.

        Requires Reader access. This function makes no changes to any
        resource.

    .PARAMETER SubscriptionId
        One or more subscription IDs to scope the report. Defaults to all
        enabled subscriptions.

    .PARAMETER StandardOnly
        Return only VMs on standard policies (the migration candidates).

    .EXAMPLE
        Get-AbptEnhancedPolicyCoverage

        Full report of protected VMs and their policy sub types.

    .EXAMPLE
        Get-AbptEnhancedPolicyCoverage -StandardOnly |
            Export-Csv ./enhanced-policy-candidates.csv -NoTypeInformation

        Migration candidate list for a recovery objectives review.

    .EXAMPLE
        Get-AbptEnhancedPolicyCoverage | Group-Object PolicySubType | Select-Object Name, Count

        Quick coverage summary.

    .NOTES
        Author : Shannon Eldridge-Kuehn
        Blog   : https://wrongroadsworthtaking.com

        Added in v1.2.0.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter()]
        [string[]]$SubscriptionId,

        [Parameter()]
        [switch]$StandardOnly
    )

    begin {
        $originalContext = Get-AzContext
        $subscriptions = Resolve-AbptSubscription -SubscriptionId $SubscriptionId
        Write-Verbose "Scanning $(@($subscriptions).Count) subscription(s) for VM backup policy coverage."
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
                try {
                    Set-AzRecoveryServicesVaultContext -Vault $vault -ErrorAction Stop
                }
                catch {
                    Write-Warning "Could not set vault context for '$($vault.Name)': $_"
                    continue
                }

                # Build policy name -> sub type lookup for this vault
                $policyLookup = @{}
                try {
                    $policies = Get-AzRecoveryServicesBackupProtectionPolicy `
                        -VaultId $vault.ID `
                        -ErrorAction Stop |
                        Where-Object { $_.WorkloadType -eq 'AzureVM' }

                    foreach ($policy in $policies) {
                        $policyLookup[$policy.Name] = [PSCustomObject]@{
                            SubType   = ConvertTo-AbptPolicySubType -Policy $policy
                            Frequency = Get-AbptPolicyFrequency -Policy $policy
                        }
                    }
                }
                catch {
                    Write-Warning "Failed to enumerate policies in vault '$($vault.Name)': $_"
                }

                # Protected VM items
                $items = @()
                try {
                    $containers = Get-AzRecoveryServicesBackupContainer `
                        -ContainerType AzureVM `
                        -VaultId $vault.ID `
                        -ErrorAction Stop

                    foreach ($container in $containers) {
                        $items += Get-AzRecoveryServicesBackupItem `
                            -Container $container `
                            -WorkloadType AzureVM `
                            -VaultId $vault.ID `
                            -ErrorAction Stop
                    }
                }
                catch {
                    Write-Warning "Failed to enumerate protected VMs in vault '$($vault.Name)': $_"
                    continue
                }

                foreach ($item in $items) {
                    $policyName = $item.ProtectionPolicyName
                    $policyInfo = $null
                    if ($policyName -and $policyLookup.ContainsKey($policyName)) {
                        $policyInfo = $policyLookup[$policyName]
                    }

                    $subType = if ($policyInfo) { $policyInfo.SubType } else { 'Unknown' }

                    $record = [PSCustomObject]@{
                        PSTypeName            = 'Abpt.EnhancedPolicyCoverageItem'
                        Subscription          = $sub.Name
                        SubscriptionId        = $sub.Id
                        VaultName             = $vault.Name
                        ResourceGroup         = $vault.ResourceGroupName
                        VMName                = ($item.Name -split ';')[-1]
                        PolicyName            = $policyName
                        PolicySubType         = $subType
                        ScheduleFrequency     = if ($policyInfo) { $policyInfo.Frequency } else { $null }
                        ProtectionState       = [string]$item.ProtectionState
                        EnhancedEligible      = ($subType -eq 'Standard')
                        Note                  = switch ($subType) {
                            'Standard' { 'Candidate for enhanced policy; review RPO requirements. Migration is one way.' }
                            'Enhanced' { 'Already on enhanced policy' }
                            default    { 'Policy sub type could not be determined' }
                        }
                    }

                    if ($StandardOnly -and -not $record.EnhancedEligible) {
                        continue
                    }

                    $record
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
