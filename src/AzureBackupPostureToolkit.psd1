@{
    RootModule        = 'AzureBackupPostureToolkit.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = '3f8c1a72-9b4e-4d61-a5c8-2e7d90f4b6aa'
    Author            = 'Shannon Eldridge-Kuehn'
    CompanyName       = 'Cloudy Musings'
    Copyright         = '(c) 2026 Shannon Eldridge-Kuehn. Licensed under MIT.'
    Description       = 'Cross-subscription auditing and posture assessment for Azure Backup security capabilities: Immutable Vaults, Multi-User Authorization (Resource Guard), soft delete, and enhanced backup policies.'

    PowerShellVersion = '7.2'

    RequiredModules   = @(
        @{ ModuleName = 'Az.Accounts';         ModuleVersion = '2.12.0' }
        @{ ModuleName = 'Az.RecoveryServices'; ModuleVersion = '6.5.0'  }
    )

    FunctionsToExport = @(
        'Get-AbptVaultInventory'
        'Get-AbptSoftDeleteAudit'
        'Get-AbptResourceGuardStatus'
        'Get-AbptPostureReport'
        'Set-AbptImmutability'
    )

    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()

    PrivateData       = @{
        PSData = @{
            Tags         = @('Azure', 'AzureBackup', 'Security', 'CyberRecovery', 'Immutability', 'ResourceGuard', 'FinOps', 'Governance')
            LicenseUri   = 'https://github.com/sbkuehn/AzureBackupPostureToolkit/blob/main/LICENSE'
            ProjectUri   = 'https://github.com/sbkuehn/AzureBackupPostureToolkit'
            ReleaseNotes = 'Initial release. See CHANGELOG.md.'
        }
    }
}
