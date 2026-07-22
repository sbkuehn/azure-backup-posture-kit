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
            'Get-AbptEnhancedPolicyCoverage'
            'Set-AbptImmutability'
        )
        $exported = (Get-Module AzureBackupPostureToolkit).ExportedFunctions.Keys
        foreach ($fn in $expected) {
            $exported | Should -Contain $fn
        }
    }
}

Describe 'State normalization' {
    It 'maps Unlocked to Enabled for immutability (Backup Vault vocabulary)' {
        ConvertTo-AbptImmutabilityState -State 'Unlocked' | Should -Be 'Enabled'
    }

    It 'maps empty immutability to NotConfigured' {
        ConvertTo-AbptImmutabilityState -State '' | Should -Be 'NotConfigured'
        ConvertTo-AbptImmutabilityState -State $null | Should -Be 'NotConfigured'
    }

    It 'passes Locked through unchanged' {
        ConvertTo-AbptImmutabilityState -State 'Locked' | Should -Be 'Locked'
    }

    It 'maps On/Off to Enabled/Disabled for soft delete (Backup Vault vocabulary)' {
        ConvertTo-AbptSoftDeleteState -State 'On'  | Should -Be 'Enabled'
        ConvertTo-AbptSoftDeleteState -State 'Off' | Should -Be 'Disabled'
    }

    It 'passes AlwaysOn through unchanged' {
        ConvertTo-AbptSoftDeleteState -State 'AlwaysOn' | Should -Be 'AlwaysOn'
    }
}

Describe 'Get-AbptBackupVaultSecuritySignals' {
    It 'extracts signals from a flattened Backup Vault object shape' {
        $vault = [PSCustomObject]@{
            Name                             = 'bvault-test'
            ImmutabilityState                = 'Unlocked'
            SoftDeleteState                  = 'AlwaysOn'
            SoftDeleteRetentionDurationInDay = 45
        }
        $signals = Get-AbptBackupVaultSecuritySignals -Vault $vault
        $signals.VaultType               | Should -Be 'BackupVault'
        $signals.ImmutabilityState       | Should -Be 'Enabled'
        $signals.SoftDeleteState         | Should -Be 'AlwaysOn'
        $signals.SoftDeleteRetentionDays | Should -Be 45
    }

    It 'tiers a well-configured Backup Vault identically to an RSV' {
        $bvSignals = [PSCustomObject]@{
            ImmutabilityState       = 'Locked'
            SoftDeleteState         = 'AlwaysOn'
            SoftDeleteRetentionDays = 30
            ResourceGuardConfigured = $false
        }
        Get-AbptPostureTier -Signals $bvSignals | Should -Be 'Strong'
    }
}

Describe 'ConvertTo-AbptPolicySubType' {
    It 'reads an explicit Enhanced sub type property' {
        $policy = [PSCustomObject]@{ Name = 'p1'; PolicySubType = 'Enhanced' }
        ConvertTo-AbptPolicySubType -Policy $policy | Should -Be 'Enhanced'
    }

    It 'reads an explicit Standard sub type property' {
        $policy = [PSCustomObject]@{ Name = 'p2'; PolicySubType = 'Standard' }
        ConvertTo-AbptPolicySubType -Policy $policy | Should -Be 'Standard'
    }

    It 'infers Enhanced from an hourly schedule when the property is absent' {
        $policy = [PSCustomObject]@{
            Name           = 'p3'
            SchedulePolicy = [PSCustomObject]@{ ScheduleRunFrequency = 'Hourly' }
        }
        ConvertTo-AbptPolicySubType -Policy $policy | Should -Be 'Enhanced'
    }

    It 'infers Standard from a daily schedule when the property is absent' {
        $policy = [PSCustomObject]@{
            Name           = 'p4'
            SchedulePolicy = [PSCustomObject]@{ ScheduleRunFrequency = 'Daily' }
        }
        ConvertTo-AbptPolicySubType -Policy $policy | Should -Be 'Standard'
    }

    It 'returns Unknown when nothing is determinable' {
        $policy = [PSCustomObject]@{ Name = 'p5' }
        ConvertTo-AbptPolicySubType -Policy $policy | Should -Be 'Unknown'
    }
}

Describe 'Get-AbptPolicyFrequency' {
    It 'formats an hourly interval' {
        $policy = [PSCustomObject]@{
            SchedulePolicy = [PSCustomObject]@{
                ScheduleRunFrequency = 'Hourly'
                HourlySchedule       = [PSCustomObject]@{ Interval = 4 }
            }
        }
        Get-AbptPolicyFrequency -Policy $policy | Should -Be 'Hourly (every 4h)'
    }

    It 'passes Daily through' {
        $policy = [PSCustomObject]@{
            SchedulePolicy = [PSCustomObject]@{ ScheduleRunFrequency = 'Daily' }
        }
        Get-AbptPolicyFrequency -Policy $policy | Should -Be 'Daily'
    }

    It 'returns Unknown for missing schedule' {
        $policy = [PSCustomObject]@{ Name = 'p' }
        Get-AbptPolicyFrequency -Policy $policy | Should -Be 'Unknown'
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
