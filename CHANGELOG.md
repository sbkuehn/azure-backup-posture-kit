# Changelog

All notable changes to this project will be documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning follows [Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-07-21

### Added

- Initial release, companion to the Cloudy Musings post "Maybe I Owe Azure Backup an Apology"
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
