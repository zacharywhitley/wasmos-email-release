# Architecture Decision Records — WasmOS Email Services (EMAIL-1)

Index of ADRs defined by directive §31. At E0 these are stubs that record
the decisions already taken by the directive and the evidence still needed.
After the E0 audits land, each ADR moves to `Accepted` or `Blocked by <gap>`
with substrate-specific detail filled in.

| ADR | Decision | Status | Depends on audit |
|---|---|---|---|
| [EMAIL-ADR-001](ADR-001-capability-family-not-mail-server.md) | Email is a WasmOS capability family, not a mail server | Accepted | — |
| [EMAIL-ADR-002](ADR-002-authorized-connections-exclusive.md) | Authorized connections exclusively own provider connection authority | Proposed | 01 |
| [EMAIL-ADR-003](ADR-003-provider-independent-canonical-model.md) | Canonical email model is provider-independent | Accepted | — |
| [EMAIL-ADR-004](ADR-004-identity-content-membership-state-distinct.md) | Content, identity, membership, and mutable state are distinct | Accepted | — |
| [EMAIL-ADR-005](ADR-005-sqlite-metadata-blob-content.md) | SQLite metadata with existing WasmOS blob storage | Proposed | 03, 04 |
| [EMAIL-ADR-006](ADR-006-durable-checkpoint-transactional-events.md) | Durable checkpoint and transactional event semantics | Proposed | 03, 05 |
| [EMAIL-ADR-007](ADR-007-independent-authority-dimensions.md) | Independent read, mutation, deletion, and submission authority | Accepted | 01 |
| [EMAIL-ADR-008](ADR-008-smtp-submission-no-server.md) | SMTP submission without SMTP server operation | Accepted | — |
| [EMAIL-ADR-009](ADR-009-ambiguous-submission-outcomes.md) | Explicit ambiguous submission outcomes | Accepted | — |
| [EMAIL-ADR-010](ADR-010-local-first-materialization.md) | Local-first materialization and search | Accepted | 03 |
| [EMAIL-ADR-011](ADR-011-language-neutral-interfaces.md) | Language-neutral provider and consumer interfaces | Proposed | 02, 06 |
| [EMAIL-ADR-012](ADR-012-no-premature-sync-framework.md) | Reusable synchronization primitives without premature generalization | Accepted | 05 |
| [EMAIL-ADR-013](ADR-013-mime-preservation-untrusted-content.md) | Original MIME preservation and untrusted content handling | Accepted | — |
| [EMAIL-ADR-014](ADR-014-application-owns-workflow-presentation.md) | Application ownership of workflow and presentation | Accepted | — |

## ADR states

- **Proposed** — decision captured; substrate evidence still pending
- **Accepted** — decision approved and either independent of substrate or
  substrate-compatibility confirmed
- **Blocked by gap** — a substrate gap means the decision cannot stand
  without a larger change (requires escalation per §30.4)
- **Superseded** — replaced by a later ADR
- **Withdrawn** — abandoned
