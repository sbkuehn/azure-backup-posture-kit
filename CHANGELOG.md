# Changelog

All notable changes to this project will be documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning follows [Semantic Versioning](https://semver.org/).

## [1.2.0] - 2026-07-22

### Added

- `Get-AbptEnhancedPolicyCoverage`: enumerates protected Azure VMs across Recovery Services Vaults and reports each VM's backup policy sub type (Standard or Enhanced), schedule frequency, and enhanced-eligibility flag. `-StandardOnly` returns the migration candidate list. Policy sub type detection handles property name drift across Az.RecoveryServices versions, with a schedule-shape inference fallback (V2 and hourly schedules imply enhanced policies)
- Resource Graph query (`vm-policy-subtype.kql`) for a fast tenant-wide view of VM backup policy sub types
- Pester coverage for policy sub type classification and frequency extraction

### Changed

- README companion link now points directly at the blog post
- Roadmap updated: enhanced policy coverage shipped

## [1.1.0] - 2026-07-22

### Added

- **Backup Vault support** (microsoft.dataprotection/backupvaults) via Az.DataProtection, across the entire toolkit: inventory, soft delete audit, Resource Guard status, posture report, and immutability remediation
- `VaultType` column on all output objects and report formats (console, CSV, JSON, HTML)
- `-VaultType` parameter (RecoveryServicesVault, BackupVault, All) on all reporting functions for scoped runs
- State normalization helpers (`ConvertTo-AbptImmutabilityState`, `ConvertTo-AbptSoftDeleteState`) mapping the differing vocabularies of the two vault APIs (Unlocked vs Enabled, On/Off vs Enabled/Disabled) to a canonical set, so tiering logic applies identically to both vault types
- KQL queries rewritten as unions across both resource types with in-query state normalization
- Azure CLI scripts updated for dual vault coverage
- Pester coverage for state normalization and Backup Vault signal extraction

### Fixed

- v1.0 covered Recovery Services Vaults only, despite the companion blog post discussing immutability for both vault types. Backup Vaults hold Azure Blobs, Managed Disks, PostgreSQL, and AKS backups, so a posture report that skipped them was answering an incomplete question.

## [1.0.0] - 2026-07-21

### Added

- Initial release, companion to the Wrong Roads Worth Taking post "Maybe I Owe Azure Backup an Apology"
- `Get-AbptVaultInventory`: cross-subscription vault enumeration with immutability, soft delete, and Resource Guard signals
- `Get-AbptSoftDeleteAudit`: exception reporting against a configurable retention floor with recommended actions
- `Get-AbptResourceGuardStatus`: Multi-User Authorization coverage reporting
- `Get-AbptPostureReport`: tiered Strong / Moderate / Weak assessment with CSV, JSON, and HTML export
- `Set-AbptImmutability`: guarded remediation with WhatIf support and type-to-confirm locking
- Azure CLI script equivalents for read-only operations (`scripts/azcli`)
- Azure Resource Graph queries including single-query posture tiering (`queries`)
- Pester tests covering tier assignment and finding generation logic
- Documentation: posture concepts and phased remediation runbook

### Design Notes

- Resource Guard status is reported as a separate signal rather than folded into the posture tier; see `docs/posture-concepts.md` for the reasoning
- No function in this toolkit will ever disable a security control
