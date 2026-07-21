<#
.SYNOPSIS
    Pester tests for AzureBackupPostureToolkit.

.DESCRIPTION
    Structural and logic tests that run without an Azure connection.
    Tier assignment and finding generation are pure functions and are
    tested directly.

    Run: Invoke-Pester ./tests

.NOTES
    Author : Shannon Eldridge-Kuehn
#>

BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..' 'src' 'AzureBackupPostureToolkit.psd1'
    Import-Module $modulePath -Force

    # Dot-source private helpers directly for unit testing
    . (Join-Path $PSScriptRoot '..' 'src' 'Private' 'Helpers.ps1')
}

Describe 'Module manifest' {
    It 'is a valid manifest' {
        $manifest = Test-ModuleManifest -Path (Join-Path $PSScriptRoot '..' 'src' 'AzureBackupPostureToolkit.psd1') -ErrorAction Stop
        $manifest | Should -Not -BeNullOrEmpty
    }

    It 'exports the expected public surface' {
        $expected = @(
            'Get-AbptVaultInventory'
            'Get-AbptSoftDeleteAudit'
            'Get-AbptResourceGuardStatus'
            'Get-AbptPostureReport'
            'Set-AbptImmutability'
        )
        $exported = (Get-Module AzureBackupPostureToolkit).ExportedFunctions.Keys
        foreach ($fn in $expected) {
            $exported | Should -Contain $fn
        }
    }
}

Describe 'Get-AbptPostureTier' {
    It 'returns Strong for locked immutability, AlwaysOn soft delete, retention at floor' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 30
            ResourceGuardConfigured = $false
        }
        Get-AbptPostureTier -Signals $signals | Should -Be 'Strong'
    }

    It 'returns Moderate for enabled but reversible immutability' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'Enabled'
            SoftDeleteState         = 'Enabled'
            SoftDeleteRetentionDays = 14
            ResourceGuardConfigured = $false
        }
        Get-AbptPostureTier -Signals $signals | Should -Be 'Moderate'
    }

    It 'returns Weak when immutability is not configured' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'NotConfigured'
            SoftDeleteState         = 'Enabled'
            SoftDeleteRetentionDays = 14
            ResourceGuardConfigured = $false
        }
        Get-AbptPostureTier -Signals $signals | Should -Be 'Weak'
    }

    It 'returns Weak when soft delete is disabled, regardless of immutability' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'Disabled'
            SoftDeleteRetentionDays = $null
            ResourceGuardConfigured = $true
        }
        Get-AbptPostureTier -Signals $signals | Should -Be 'Weak'
    }

    It 'demotes Strong to Moderate when retention is below a custom floor' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 30
            ResourceGuardConfigured = $false
        }
        Get-AbptPostureTier -Signals $signals -SoftDeleteFloorDays 45 | Should -Be 'Moderate'
    }

    It 'does not factor Resource Guard into the tier' {
        $withGuard = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 30
            ResourceGuardConfigured = $true
        }
        $withoutGuard = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 30
            ResourceGuardConfigured = $false
        }
        (Get-AbptPostureTier -Signals $withGuard) | Should -Be (Get-AbptPostureTier -Signals $withoutGuard)
    }
}

Describe 'Get-AbptFinding' {
    It 'flags missing immutability' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'NotConfigured'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 30
            ResourceGuardConfigured = $true
        }
        Get-AbptFinding -Signals $signals | Should -Match 'Immutability not configured'
    }

    It 'flags retention below floor with the floor value in the message' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 14
            ResourceGuardConfigured = $true
        }
        Get-AbptFinding -Signals $signals -SoftDeleteFloorDays 30 | Should -Match '30 day floor'
    }

    It 'flags missing Resource Guard' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 30
            ResourceGuardConfigured = $false
        }
        Get-AbptFinding -Signals $signals | Should -Match 'Resource Guard'
    }

    It 'returns No findings for a fully configured vault' {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 90
            ResourceGuardConfigured = $true
        }
        Get-AbptFinding -Signals $signals | Should -Be 'No findings'
    }
}
