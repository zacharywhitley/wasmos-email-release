# wasmos-email — E0 working directory

This directory holds the **E0 Architecture and Substrate Audit** for the WasmOS
Email Services campaign (campaign identifier `EMAIL-1`). Nothing is implemented
here. The deliverable is a set of markdown documents that record what the
existing wasmos repo at `../wasmos` already provides for each substrate email
depends on, what adaptations are required, and what gaps (if any) block the
campaign.

Once E0 is signed off, the actual implementation (new crates and WIT package)
will live inside the wasmos workspace at `../wasmos/crates/wasmos-email-*` and
`../wasmos/wit/email/`, per directive §24.1. This directory stays as the
audit / ADR / conformance-ledger home.

## Layout

| Path | Contents |
|---|---|
| `audit/` | Per-substrate audit documents (one file per area) |
| `adr/` | Architecture Decision Records (EMAIL-ADR-001..014 per §31) |
| `conformance/` | Conformance ledger (requirements + witness status) |
| `deps/` | Dependency audits (Rust crates evaluated per §24.3) |
| `notes/` | Supporting material: standards ledger, risks, acceptance checklist |

## E0 acceptance gate

Per directive §29.1:

> Every required substrate capability has an identified existing
> implementation, a justified adaptation, or a documented substrate gap.
> A substrate gap must not be silently bypassed through an email-specific
> implementation.

## Audit index

| # | Area | File | Status |
|---|---|---|---|
| 01 | Authorized connections | `audit/01-authorized-connections.md` | drafted |
| 02 | WIT conventions & bindgen | `audit/02-wit-conventions.md` | drafted |
| 03 | Persistence (SQLite / FTS5 / DuckDB / Arrow) | `audit/03-persistence.md` | drafted |
| 04 | Blob & object storage | `audit/04-blob-storage.md` | drafted |
| 05 | Events, scheduling, streaming | `audit/05-events-scheduling-streaming.md` | drafted |
| 06 | Language bindings (Rust, JS/Mohabi, Python, Java/Fiji) | `audit/06-language-bindings.md` | drafted |
| 07 | Rust email dependency audit | `deps/01-rust-email-dep-audit.md` | drafted |
| 08 | E0 synthesis + gate decision | `audit/00-e0-synthesis.md` | **awaiting user decision (D1–D3)** |

Statuses: `pending`, `in progress`, `drafted`, `reviewed`, `accepted`, `gap-documented`.

## Deliverables due at E0 gate

Per §29.1 acceptance:
1. Each audit file above complete.
2. Each ADR stub in `adr/` either accepted, deferred, or marked
   "requires E1+ evidence" with a clear reason.
3. `conformance/ledger.md` populated with the invariant IDs defined in the
   directive (EMAIL-I1..I16, SYNC-I1..I10, SYNC-01..SYNC-20, SEND-01..SEND-16,
   SEC-01..SEC-18) at status `not started`.
4. `notes/standards-ledger.md` records the applicable RFCs from §9.1 with
   verification-pending markers — pinning happens during E1+.
5. `notes/risks.md` mirrors §32 risks with current status.
6. `audit/00-e0-synthesis.md` summarizes findings and either passes the gate
   or lists blocking gaps.

## Escalation policy (per §30.4)

Routine implementation and documentation decisions proceed without check-in.
Halt and ask only on:
- material architectural conflict with existing wasmos substrate
- missing substrate capability that cannot be safely adapted
- significant security issue
- licensing restriction on a candidate dependency
- destructive migration requirement
- external dependency requiring unavailable credentials / infrastructure
