# Posture Concepts

Background on the security controls this toolkit audits, and why they matter in a credential compromise scenario.

## Two Vault Types, One Posture

Azure Backup spans two vault resource types, and a posture assessment that covers only one is answering an incomplete question:

| | Recovery Services Vault | Backup Vault |
|---|---|---|
| Resource type | microsoft.recoveryservices/vaults | microsoft.dataprotection/backupvaults |
| PowerShell module | Az.RecoveryServices | Az.DataProtection |
| Protects | Azure VMs, SQL in VMs, SAP HANA, Azure Files | Azure Blobs, Managed Disks, PostgreSQL, AKS |
| Immutability | Yes | Yes |
| Soft delete | Yes | Yes |
| Multi-User Authorization | Yes | Yes |

The two APIs use different vocabulary for the same states (Unlocked vs Enabled for reversible immutability; On/Off vs Enabled/Disabled for soft delete). The toolkit normalizes both to a canonical set so tiering applies identically. If your AKS and Blob backups live in Backup Vaults with no immutability while your RSVs are locked down, your posture report should say so.

## The Threat Model

Modern ransomware operations do not just encrypt production data. They target backups first, because backups are the recovery path. If an attacker compromises administrative credentials, the destructive sequence is predictable:

1. Disable or shorten backup retention
2. Delete existing recovery points
3. Encrypt production
4. Demand payment, knowing recovery is impossible

Every control below exists to break one or more steps in that sequence.

## Immutable Vaults

Immutability prevents operations that could result in the loss of recovery points. The setting has three states:

| State | Behavior |
|---|---|
| Disabled / NotConfigured | No protection |
| Enabled | Protection active, but a privileged admin can reverse it |
| Locked | Protection active and **permanently irreversible** |

The Enabled state is meaningfully weaker than Locked. In a compromise scenario, an attacker with sufficient privilege simply disables immutability first, then deletes. Locked closes that path entirely.

**Locked is irreversible by design.** Validate your retention policies before locking, because there is no support ticket that undoes it. That permanence is the security property, not a limitation.

WORM (Write Once, Read Many) storage semantics are supported in eligible regions, which matters for compliance frameworks and cyber insurance requirements that call for immutable storage in writing.

Reference: [Immutable Vault Concept](https://learn.microsoft.com/en-us/azure/backup/backup-azure-immutable-vault-concept)

## Multi-User Authorization (Resource Guard)

MUA introduces a second administrative boundary around destructive vault operations. The architecture:

- A **Resource Guard** resource is deployed in a **different subscription**, ideally managed by a **different team**
- The vault is associated with the Resource Guard
- Critical operations (disabling soft delete, disabling immutability, deleting protection, modifying policies) require permissions on **both** the vault and the guard

The practical effect: a single compromised backup administrator cannot complete a destructive operation alone. They need access controlled by a second team in a second subscription.

Deployment guidance:

- Place the Resource Guard in a subscription owned by the security or platform team, not the operations team that manages vaults day to day
- Do not grant the same identities privileged access to both sides; that defeats the boundary
- Treat guard access as break-glass adjacent: audited, alerted, and time-bound where possible (PIM works well here)

Reference: [Multi-User Authorization Concept](https://learn.microsoft.com/en-us/azure/backup/multi-user-authorization-concept)

## Soft Delete

Soft delete retains deleted backup data for an additional retention period (configurable up to 180 days), providing a recovery window even after malicious or accidental deletion.

The state that matters is **AlwaysOn**. Standard enabled soft delete can be disabled by an administrator before deletion, which is exactly what an attacker does. AlwaysOn prevents the disable operation itself.

Retention floor guidance: 14 days is the platform default. This toolkit defaults its audit floor to 30 days. Your floor should reflect your realistic detection window: how long a compromise could persist before you notice and respond.

Reference: [Azure Backup Security Features](https://learn.microsoft.com/en-us/azure/backup/security-overview)

## Enhanced Backup Policies

Enhanced policies support Azure VM backup as frequently as every four hours, versus daily on standard policies. Not a replacement for replication where sub-hour RPO is required, but a meaningful improvement for workloads previously forced into more complex architectures just to beat a daily snapshot.

## Why Resource Guard Is Not in the Tier Score

The toolkit's posture tiers (Strong, Moderate, Weak) are based on immutability and soft delete, both of which are vault-level settings a single team can remediate.

Resource Guard is different. Deploying it correctly requires a cross-team architectural decision: a separate subscription, a separate administrative domain, and role assignment discipline. Folding it into a scoring model would either penalize teams for a decision outside their control or incentivize a checkbox deployment (guard in the same subscription, same admins) that provides no real separation.

So it is reported as its own signal. The report tells you where it is missing; the deployment conversation belongs in your architecture review.
