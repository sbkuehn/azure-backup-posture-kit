# Azure Backup Posture Toolkit

[![PowerShell](https://img.shields.io/badge/PowerShell-7.2%2B-blue.svg)](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell)
[![Az Module](https://img.shields.io/badge/Az.RecoveryServices-Required-0078D4.svg)](https://learn.microsoft.com/en-us/powershell/azure/install-azure-powershell)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Version](https://img.shields.io/badge/Version-1.2.0-informational.svg)](CHANGELOG.md)

Cross-subscription auditing and posture assessment for Azure Backup security capabilities across **both vault types**, Recovery Services Vaults and Backup Vaults: Immutable Vaults, Multi-User Authorization (Resource Guard), soft delete, and enhanced backup policies.

Companion repository for the Wrong Roads Worth Taking blog post: **[Maybe I Owe Azure Backup an Apology](https://wrongroadsworthtaking.com/post/maybe-i-owe-azure-backup-an-apology/)**

## Why This Exists

Azure Backup has quietly matured into a platform with real enterprise cyber recovery capabilities: locked immutability, separation of duties through Resource Guard, always-on soft delete, and four-hour recovery point frequency for VMs. The problem is that most environments were deployed before these capabilities existed, and nobody went back to apply them.

The gap in most environments is not Azure Backup's feature set. It is the configuration that never got applied after the initial deployment.

This toolkit answers one question at tenant scale: **what is my actual backup security posture, and where do I fix it first?**

And it answers it for the whole Azure Backup estate. Recovery Services Vaults protect Azure VMs, SQL in VMs, SAP HANA, and Azure Files. Backup Vaults protect Azure Blobs, Managed Disks, PostgreSQL, and AKS. Both support immutability, soft delete, and Multi-User Authorization, and both are covered here. (v1.0 covered Recovery Services Vaults only; v1.1 closed the gap. See the CHANGELOG.)

## What It Does

| Capability | Function | What You Learn |
|---|---|---|
| Vault inventory | `Get-AbptVaultInventory` | Every Recovery Services Vault AND Backup Vault across every subscription, with normalized immutability and soft delete state |
| Soft delete audit | `Get-AbptSoftDeleteAudit` | Vaults where soft delete is disabled, reversible, or under your retention floor |
| Resource Guard status | `Get-AbptResourceGuardStatus` | Which vaults have Multi-User Authorization protecting destructive operations |
| Posture report | `Get-AbptPostureReport` | Tiered Strong / Moderate / Weak assessment with prioritized findings, exportable to CSV, JSON, or HTML |
| Enhanced policy coverage | `Get-AbptEnhancedPolicyCoverage` | Which protected VMs are on enhanced policies (four-hour capable) versus standard, with migration candidates flagged |
| Immutability remediation | `Set-AbptImmutability` | Enable (and optionally lock) immutability on target vaults, with WhatIf support |

Azure CLI equivalents for the read-only operations live in [`azcli-scripts`](azcli-scripts) for teams standardized on bash pipelines. Azure Resource Graph queries live in [`queries`](queries) for instant tenant-wide visibility without subscription iteration.

## Quick Start

### Prerequisites

- PowerShell 7.2 or later
- Az PowerShell modules: `Az.Accounts`, `Az.RecoveryServices`, `Az.DataProtection`, `Az.ResourceGraph`
- Reader access (minimum) on target subscriptions; Backup Contributor or higher for remediation functions

```powershell
Install-Module Az.Accounts, Az.RecoveryServices, Az.DataProtection, Az.ResourceGraph -Scope CurrentUser
```

### Install

```powershell
git clone https://github.com/sbkuehn/azure-backup-posture-kit.git
cd azure-backup-posture-kit
Import-Module ./src/AzureBackupPostureToolkit.psd1
```

### Run Your First Posture Report

```powershell
Connect-AzAccount

# Full tenant posture report to console
Get-AbptPostureReport

# Export findings for stakeholders
Get-AbptPostureReport -ExportPath ./backup-posture.html -Format Html

# Scope to specific subscriptions
Get-AbptPostureReport -SubscriptionId "00000000-0000-0000-0000-000000000000"

# Scope to one vault type
Get-AbptPostureReport -VaultType BackupVault
```

### Sample Output

```text
=== Azure Backup Posture Summary ===

Strong   :  2 vault(s)
Moderate :  5 vault(s)
Weak     : 14 vault(s)

Top findings:
  [Weak] RecoveryServicesVault  vault-prod-eastus2      Immutability not configured; soft delete at 14 days
  [Weak] BackupVault            bvault-blobs-eastus2    Soft delete disabled
  [Weak] RecoveryServicesVault  vault-dr-westus3        No Resource Guard association; immutability reversible
```

## Posture Tiers

The report assigns each vault a tier based on the controls that matter in a credential compromise scenario:

| Tier | Criteria |
|---|---|
| **Strong** | Immutability `Locked`, soft delete `AlwaysOn`, retention at or above the floor (default 30 days) |
| **Moderate** | Immutability `Enabled` or `Locked`, soft delete not disabled |
| **Weak** | Everything else |

The retention floor is configurable via `-SoftDeleteFloorDays` if your recovery window requirements differ.

Tier criteria are evaluated on normalized states, so a Backup Vault reporting `Unlocked` immutability and a Recovery Services Vault reporting `Enabled` land in the same place: active but reversible. The normalization mapping lives in `src/Private/Helpers.ps1`.

Resource Guard (MUA) status is reported as a separate signal rather than folded into the tier, because MUA deployment requires a cross-team architectural decision (separate subscription, separate administrative domain) that a scoring model should surface, not silently penalize.

## Repository Layout

```text
azure-backup-posture-kit/
├── src/
│   ├── AzureBackupPostureToolkit.psd1    # Module manifest
│   ├── AzureBackupPostureToolkit.psm1    # Module loader
│   ├── Public/                           # Exported functions
│   └── Private/                          # Internal helpers
├── azcli-scripts/                        # Azure CLI + bash equivalents
├── queries/                              # Azure Resource Graph (KQL)
├── docs/                                 # Concepts and remediation guidance
├── examples/                             # Usage scenarios
├── tests/                                # Pester tests
├── CHANGELOG.md
└── LICENSE
```

## Azure CLI Path

If PowerShell is not your pipeline of choice:

```bash
# Tenant-wide vault inventory with security signals
./azcli-scripts/get-vault-inventory.sh

# Soft delete audit with configurable retention floor
./azcli-scripts/audit-soft-delete.sh --floor-days 30
```

## Resource Graph Path

For the fastest possible tenant-wide read, paste the queries in [`queries`](queries) into Azure Resource Graph Explorer, or run them from the CLI:

```bash
az graph query -q "$(cat queries/vault-immutability-state.kql)" --output table
```

## Remediation Philosophy

The read functions in this toolkit are safe to run anywhere with Reader access. The remediation function (`Set-AbptImmutability`) follows deliberate guardrails:

- `-WhatIf` and `-Confirm` supported on every state change
- Locking immutability requires an explicit `-Lock` switch plus interactive confirmation, because **locked immutability is irreversible by design**
- No function in this toolkit will ever disable a security control

Locked immutability is the point, not a side effect. Do not lock a vault until retention policies are validated, because you cannot walk it back.

## Roadmap

- [x] Backup Vault coverage via Az.DataProtection (shipped in v1.1.0)
- [x] `Get-AbptEnhancedPolicyCoverage`: identify VMs on standard policies that qualify for four-hour recovery points (shipped in v1.2.0)
- [ ] `New-AbptResourceGuard`: scaffold a Resource Guard deployment with cross-subscription role assignments
- [ ] Bicep and Terraform samples for vault deployment with security controls as default
- [ ] Azure DevOps and GitHub Actions pipeline samples for continuous posture reporting

## Contributing

Issues and pull requests welcome. If you find a posture signal this toolkit should be checking and is not, open an issue describing the control and the compromise scenario it mitigates.

## Author

**Shannon Eldridge-Kuehn**
Principal Architect, Cloud & AI @ Myriad360 | Cloud architecture, security, and FinOps
Blog: [Wrong Roads Worth Taking](https://wrongroadsworthtaking.com) | GitHub: [@sbkuehn](https://github.com/sbkuehn)

## License

MIT. See [LICENSE](LICENSE).

## Additional Reading

- [Immutable Vault Concept](https://learn.microsoft.com/en-us/azure/backup/backup-azure-immutable-vault-concept)
- [Multi-User Authorization (Resource Guard)](https://learn.microsoft.com/en-us/azure/backup/multi-user-authorization-concept)
- [Azure Backup Security Features](https://learn.microsoft.com/en-us/azure/backup/security-overview)
- [Backup Vault Overview](https://learn.microsoft.com/en-us/azure/backup/backup-vault-overview)
