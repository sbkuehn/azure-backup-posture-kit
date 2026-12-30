@{
    RootModule        = 'AzureBackupPostureToolkit.psm1'
    ModuleVersion     = '1.2.0'
    GUID              = '3f8c1a72-9b4e-4d61-a5c8-2e7d90f4b6aa'
    Author            = 'Shannon Eldridge-Kuehn'
    CompanyName       = 'Wrong Roads Worth Taking'
    Copyright         = '(c) 2026 Shannon Eldridge-Kuehn. Licensed under MIT.'
    Description       = 'Cross-subscription auditing and posture assessment for Azure Backup security capabilities across BOTH vault types (Recovery Services Vaults and Backup Vaults): Immutable Vaults, Multi-User Authorization (Resource Guard), soft delete, and enhanced backup policies.'

    PowerShellVersion = '7.2'

    RequiredModules   = @(
        @{ ModuleName = 'Az.Accounts';         ModuleVersion = '2.12.0' }
        @{ ModuleName = 'Az.RecoveryServices'; ModuleVersion = '6.5.0'  }
        @{ ModuleName = 'Az.DataProtection';   ModuleVersion = '2.3.0'  }
    )

    FunctionsToExport = @(
        'Get-AbptVaultInventory'
        'Get-AbptSoftDeleteAudit'
        'Get-AbptResourceGuardStatus'
        'Get-AbptPostureReport'
        'Get-AbptEnhancedPolicyCoverage'
        'Set-AbptImmutability'
    )

    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()

    PrivateData       = @{
        PSData = @{
            Tags         = @('Azure', 'AzureBackup', 'Security', 'CyberRecovery', 'Immutability', 'ResourceGuard', 'FinOps', 'Governance')
            LicenseUri   = 'https://github.com/sbkuehn/azure-backup-posture-kit/blob/main/LICENSE'
            ProjectUri   = 'https://github.com/sbkuehn/azure-backup-posture-kit'
            ReleaseNotes = 'v1.2.0: Enhanced policy coverage reporting. See CHANGELOG.md.'
        }
    }
}
