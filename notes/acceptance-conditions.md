# Release 0.1 Acceptance Conditions

Copied from directive §34. 22 conditions. At E0 all are `not met`. Each row
links to the campaign phase that primarily delivers evidence for it.

## Architecture (4)

- [ ] **A-01** — Email is registered as a native WasmOS capability family. _(E3)_
- [ ] **A-02** — All provider connectivity uses authorized connections. _(E3, E4)_
- [ ] **A-03** — No SMTP receiving server or mail transfer agent is introduced. _(§31.1 CI check)_
- [ ] **A-04** — Provider adapters share the canonical email domain engine. _(E4, E7)_

## Functionality (6)

- [ ] **F-01** — A real IMAP account can be synchronized and recovered after restart. _(E4)_
- [ ] **F-02** — Messages, MIME parts, and attachments are durably stored. _(E2)_
- [ ] **F-03** — Local structured and full-text search operate correctly. _(E5)_
- [ ] **F-04** — Authorized components can receive and replay email events. _(E5)_
- [ ] **F-05** — Drafts and outbound SMTP submissions are supported. _(E6)_
- [ ] **F-06** — Local-only email accounts and EML import work. _(E2)_

## Security and correctness (6)

- [ ] **S-01** — Cross-account and cross-tenant access is denied. _(E3, SEC-01/02)_
- [ ] **S-02** — Credentials remain inaccessible to guest components. _(E3, SEC-13)_
- [ ] **S-03** — Read, mutation, purge, and send authority are independently enforced. _(E3/E6, SEC-03/04/15, SEND-02)_
- [ ] **S-04** — Checkpoint and crash-recovery invariants pass. _(E4, SYNC-09/10/11)_
- [ ] **S-05** — Ambiguous outbound outcomes are preserved. _(E6, SEND-11)_
- [ ] **S-06** — MIME parsing and content streaming are resource-bounded. _(E1, SEC-08/09)_

## Integration and evidence (6)

- [ ] **I-01** — At least one guest component consumes the actual email WIT capability. _(E3)_
- [ ] **I-02** — The provider contract suite is operational. _(E4)_
- [ ] **I-03** — Required conformance and regression witnesses pass. _(E9)_
- [ ] **I-04** — Performance and scaling baselines are recorded. _(E9, §23.5)_
- [ ] **I-05** — Operational documentation and recovery procedures exist. _(E9, §27)_
- [ ] **I-06** — Deferred features and remaining limitations are explicitly documented. _(E9)_

---

## Ultimate architectural acceptance test (§35)

> An authorized WebAssembly component, implemented in any supported language,
> can discover, search, retrieve, process, compose, and submit email through
> WasmOS without possessing provider credentials, direct network authority,
> provider-specific protocol knowledge, or unrestricted filesystem access.

This is the E8 polyglot money test plus the §29.4 E3 money test combined.
Status: **not met**.
