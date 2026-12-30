function Set-AbptImmutability {
    <#
    .SYNOPSIS
        Enables (and optionally locks) immutability on a Recovery Services
        Vault or a Backup Vault.

    .DESCRIPTION
        Enables the immutability setting on a target vault of either type:

          - RecoveryServicesVault via Update-AzRecoveryServicesVault
          - BackupVault via Update-AzDataProtectionBackupVault

        With the -Lock switch, the setting is made irreversible.

        Guardrails:
          - SupportsShouldProcess: -WhatIf and -Confirm work on every change
          - Locking requires the explicit -Lock switch AND interactive
            type-to-confirm, because locked immutability cannot be reversed
          - This function will never disable a security control

        Validate your retention policies before locking. Once locked, the
        vault will refuse operations that could result in loss of recovery
        points, permanently.

    .PARAMETER VaultName
        Name of the target vault.

    .PARAMETER ResourceGroupName
        Resource group containing the vault.

    .PARAMETER VaultType
        The vault type: RecoveryServicesVault or BackupVault.

    .PARAMETER SubscriptionId
        Subscription containing the vault. Defaults to the current context.

    .PARAMETER Lock
        Lock the immutability setting, making it irreversible. Requires
        additional interactive confirmation.

    .EXAMPLE
        Set-AbptImmutability -VaultName 'vault-prod' -ResourceGroupName 'rg-backup' -VaultType RecoveryServicesVault -WhatIf

        Preview the change on a Recovery Services Vault without applying it.

    .EXAMPLE
        Set-AbptImmutability -VaultName 'bvault-blobs' -ResourceGroupName 'rg-backup' -VaultType BackupVault

        Enable reversible immutability on a Backup Vault.

    .EXAMPLE
        Set-AbptImmutability -VaultName 'vault-prod' -ResourceGroupName 'rg-backup' -VaultType RecoveryServicesVault -Lock

        Enable and lock immutability after interactive confirmation.

    .NOTES
        Author : Shannon Eldridge-Kuehn
        Blog   : https://wrongroadsworthtaking.com

        The reversible state is named differently per API surface (Enabled
        vs Unlocked). This function handles the mapping; you always get the
        reversible state unless -Lock is specified.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param (
        [Parameter(Mandatory)]
        [string]$VaultName,

        [Parameter(Mandatory)]
        [string]$ResourceGroupName,

        [Parameter(Mandatory)]
        [ValidateSet('RecoveryServicesVault', 'BackupVault')]
        [string]$VaultType,

        [Parameter()]
        [string]$SubscriptionId,

        [Parameter()]
        [switch]$Lock
    )

    if ($SubscriptionId) {
        Set-AzContext -SubscriptionId $SubscriptionId -ErrorAction Stop | Out-Null
    }

    # Resolve current state per vault type
    $currentState = $null
    switch ($VaultType) {
        'RecoveryServicesVault' {
            $vault = Get-AzRecoveryServicesVault -Name $VaultName -ResourceGroupName $ResourceGroupName -ErrorAction Stop
            $signals = Get-AbptRsvSecuritySignals -Vault $vault
            $currentState = $signals.ImmutabilityState
        }
        'BackupVault' {
            if (-not (Get-Command Get-AzDataProtectionBackupVault -ErrorAction SilentlyContinue)) {
                throw 'Az.DataProtection is required for Backup Vault operations. Install with: Install-Module Az.DataProtection'
            }
            $vault = Get-AzDataProtectionBackupVault -VaultName $VaultName -ResourceGroupName $ResourceGroupName -ErrorAction Stop
            $signals = Get-AbptBackupVaultSecuritySignals -Vault $vault
            $currentState = $signals.ImmutabilityState
        }
    }

    if ($currentState -eq 'Locked') {
        Write-Warning "Vault '$VaultName' immutability is already Locked. No action possible or required."
        return
    }

    if ($Lock) {
        Write-Host ''
        Write-Host 'WARNING: Locking immutability is IRREVERSIBLE.' -ForegroundColor Red
        Write-Host "Vault: $VaultName ($ResourceGroupName) [$VaultType]" -ForegroundColor Yellow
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

    $targetLabel = if ($Lock) { 'Locked' } else { 'Enabled (reversible)' }

    if ($PSCmdlet.ShouldProcess("$VaultName ($ResourceGroupName) [$VaultType]", "Set immutability to $targetLabel")) {
        try {
            switch ($VaultType) {
                'RecoveryServicesVault' {
                    # Az.RecoveryServices uses Unlocked for the reversible state
                    $apiState = if ($Lock) { 'Locked' } else { 'Unlocked' }
                    Update-AzRecoveryServicesVault `
                        -Name $VaultName `
                        -ResourceGroupName $ResourceGroupName `
                        -ImmutabilityState $apiState `
                        -ErrorAction Stop | Out-Null
                }
                'BackupVault' {
                    # Az.DataProtection also uses Unlocked for the reversible state
                    $apiState = if ($Lock) { 'Locked' } else { 'Unlocked' }
                    Update-AzDataProtectionBackupVault `
                        -VaultName $VaultName `
                        -ResourceGroupName $ResourceGroupName `
                        -ImmutabilityState $apiState `
                        -ErrorAction Stop | Out-Null
                }
            }

            Write-Host "Immutability set to $targetLabel on $VaultType '$VaultName'." -ForegroundColor Green
        }
        catch {
            Write-Error "Failed to update immutability on '$VaultName': $_"
        }
    }
}
