# Remediation Runbook

A practitioner sequence for moving vaults from Weak to Strong. Order matters.

## Phase 0: Assess

```powershell
Import-Module ./src/AzureBackupPostureToolkit.psd1
Connect-AzAccount

Get-AbptPostureReport -ExportPath ./baseline.csv -Format Csv -PassThru |
    Where-Object Tier -eq 'Weak' |
    Sort-Object Subscription, VaultName
```

Keep the baseline export. It is your before picture, and stakeholders like before pictures.

## Phase 1: Soft Delete First

Soft delete is the lowest-risk change and the fastest win. Enabling it changes nothing about existing backups; it only adds a recovery window for future deletions.

```powershell
# Identify the gap
Get-AbptSoftDeleteAudit -FloorDays 30

# Remediate per vault (Az native, until the toolkit wraps this)
Set-AzRecoveryServicesVaultProperty `
    -VaultId $vault.ID `
    -SoftDeleteFeatureState 'AlwaysOn'
```

Sequence within this phase:

1. Enable soft delete where disabled
2. Raise retention to your floor
3. Move to AlwaysOn last, after confirming nobody has an operational dependency on disabling it (if they do, that dependency is itself a finding)

## Phase 2: Immutability, Enabled

Enable reversible immutability across the estate. This is also low risk: it prevents destructive operations but can be reversed if a retention policy problem surfaces.

```powershell
# Preview first, always
Set-AbptImmutability -VaultName 'vault-prod' -ResourceGroupName 'rg-backup' -WhatIf

# Apply
Set-AbptImmutability -VaultName 'vault-prod' -ResourceGroupName 'rg-backup'
```

Now soak. Run with Enabled for a full retention cycle (at least one complete backup retention period). Any policy misconfiguration will surface as a blocked operation while you can still fix it.

## Phase 3: Resource Guard

Before locking anything, deploy MUA. The order is deliberate: you want the second authorization boundary in place before you make immutability permanent, so future exception handling has a governed path.

Checklist:

- [ ] Resource Guard deployed in a subscription owned by security or platform, not backup operations
- [ ] No identity holds privileged roles on both the guard and the vaults
- [ ] Guard access wrapped in PIM with approval and time limits
- [ ] Alerting on guard role assignment changes
- [ ] Vault-to-guard association tested with a non-destructive protected operation

Verify coverage:

```powershell
Get-AbptResourceGuardStatus -UnprotectedOnly
```

## Phase 4: Lock

Only after Phases 1 through 3 have soaked, lock immutability on production vaults.

```powershell
Set-AbptImmutability -VaultName 'vault-prod' -ResourceGroupName 'rg-backup' -Lock
```

The function requires you to type the vault name to confirm, because this is the one change in this runbook you cannot undo. That is the point.

## Phase 5: Continuous Posture

Assessment is a snapshot; posture is a practice. Schedule the report:

- Run `Get-AbptPostureReport -ExportPath ... -Format Csv` from a pipeline on a weekly cadence
- Diff against the previous run; new vaults arrive Weak by default and should be caught within one cycle
- Feed the Resource Graph queries in `queries/` into your existing dashboard tooling if you have it

New vault deployments should never start Weak. Bake immutability and AlwaysOn soft delete into your Bicep or Terraform vault modules so posture is the default, not the remediation.
