function Set-AbptImmutability {
    <#
    .SYNOPSIS
        Enables (and optionally locks) immutability on a Recovery Services Vault.

    .DESCRIPTION
        Enables the immutability setting on a target vault. With the -Lock
        switch, the setting is made irreversible.

        Guardrails:
          - SupportsShouldProcess: -WhatIf and -Confirm work on every change
          - Locking requires the explicit -Lock switch AND interactive
            confirmation, because locked immutability cannot be reversed
          - This function will never disable a security control

        Validate your retention policies before locking. Once locked, the
        vault will refuse operations that could result in loss of recovery
        points, permanently.

    .PARAMETER VaultName
        Name of the target Recovery Services Vault.

    .PARAMETER ResourceGroupName
        Resource group containing the vault.

    .PARAMETER SubscriptionId
        Subscription containing the vault. Defaults to the current context.

    .PARAMETER Lock
        Lock the immutability setting, making it irreversible. Requires
        additional interactive confirmation.

    .EXAMPLE
        Set-AbptImmutability -VaultName 'vault-prod' -ResourceGroupName 'rg-backup' -WhatIf

        Preview the change without applying it.

    .EXAMPLE
        Set-AbptImmutability -VaultName 'vault-prod' -ResourceGroupName 'rg-backup'

        Enable reversible immutability.

    .EXAMPLE
        Set-AbptImmutability -VaultName 'vault-prod' -ResourceGroupName 'rg-backup' -Lock

        Enable and lock immutability after interactive confirmation.

    .NOTES
        Author : Shannon Eldridge-Kuehn
        Blog   : https://shankuehn.io
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param (
        [Parameter(Mandatory)]
        [string]$VaultName,

        [Parameter(Mandatory)]
        [string]$ResourceGroupName,

        [Parameter()]
        [string]$SubscriptionId,

        [Parameter()]
        [switch]$Lock
    )

    if ($SubscriptionId) {
        Set-AzContext -SubscriptionId $SubscriptionId -ErrorAction Stop | Out-Null
    }

    $vault = Get-AzRecoveryServicesVault -Name $VaultName -ResourceGroupName $ResourceGroupName -ErrorAction Stop
    $signals = Get-AbptVaultSecuritySignals -Vault $vault

    if ($signals.ImmutabilityState -eq 'Locked') {
        Write-Warning "Vault '$VaultName' immutability is already Locked. No action possible or required."
        return
    }

    $targetState = if ($Lock) { 'Locked' } else { 'Enabled' }

    if ($Lock) {
        Write-Host ''
        Write-Host 'WARNING: Locking immutability is IRREVERSIBLE.' -ForegroundColor Red
        Write-Host "Vault: $VaultName ($ResourceGroupName)" -ForegroundColor Yellow
        Write-Host 'Once locked, this vault will permanently refuse operations that' -ForegroundColor Yellow
        Write-Host 'could result in loss of recovery points. Validate retention' -ForegroundColor Yellow
        Write-Host 'policies before proceeding.' -ForegroundColor Yellow
        Write-Host ''

        $confirmation = Read-Host "Type the vault name '$VaultName' to confirm the lock"
        if ($confirmation -ne $VaultName) {
            Write-Warning 'Confirmation did not match. Aborting without changes.'
            return
        }
    }

    if ($PSCmdlet.ShouldProcess("$VaultName ($ResourceGroupName)", "Set immutability to $targetState")) {
        try {
            Update-AzRecoveryServicesVault `
                -Name $VaultName `
                -ResourceGroupName $ResourceGroupName `
                -ImmutabilityState $targetState `
                -ErrorAction Stop | Out-Null

            Write-Host "Immutability set to $targetState on vault '$VaultName'." -ForegroundColor Green
        }
        catch {
            Write-Error "Failed to update immutability on '$VaultName': $_"
        }
    }
}
