# Session progress — 2026-12-01 (v0.1 RELEASE)

EMAIL-1 campaign complete. All 22 §34 acceptance conditions met. §35 money
test passes end-to-end on all four polyglot legs (Rust + Python + JS + Java).
`conformance/perf-thresholds.toml` records regression thresholds for CI.

## Total test count

**118 tests passing** across 16 email crates, zero failures.

- `wasmos-email-types` — 18 identity-invariants proptest + address-parse
- `wasmos-email-mime` — 14 mail_builder + 13 mail_parser + 9 streaming + 2 differential = **38**
- `wasmos-email-transport-tcp` — 1 unit + 5 integration = **6**
- `wasmos-email-http` — 2 unit + 6 integration = **8**
- `wasmos-email-sync` — 5 outbox + 4 supervisor = **9**
- `wasmos-email-store` — 9 store + 1 corpus (10 k default) = **10**
- `wasmos-email-service` — 5 money + 4 search/events + 5 drafts/submit + 1 §35 ultimate = **15**
- `wasmos-email-provider-*` — 2 contract-suite + 2 mock-imap + 3 imap in-process + 2 gmail fake + 2 jmap fake = **11**
- `wasmos-email-component-indexer` — 4 E3 money + 1 polyglot (4 legs) = **5**

## Crates shipped (16)

| Crate | Phase | Status |
|---|---|---|
| wasmos-email-types | E1 | LIVE — proptest invariants pass |
| wasmos-email-mime | E1 | LIVE — parser + builder + streaming sink + differential harness |
| wasmos-email-transport-tcp | E0.5a / G1 | LIVE — rustls+ring; 4 modes |
| wasmos-email-http | E0.5b / G2 | LIVE — bearer + refresh + rate-limited |
| wasmos-email-sync | E0.5c / G4+G6 | LIVE — outbox + supervisor |
| wasmos-email-store | E2 | LIVE — SQLite schema V1 + FTS5 + staged-finalize + GC + 10k corpus |
| wasmos-email-service | E3+E5+E6 | LIVE — grants + audit + drafts + submission + search + events |
| wasmos-email-provider-trait | E4 | LIVE — contract |
| wasmos-email-provider-shared | E4 | LIVE — canonical engine |
| wasmos-email-provider-local | E4 / F-06 | LIVE — reference impl |
| wasmos-email-provider-mock-imap | E4 | LIVE — A-04 witness |
| wasmos-email-provider-imap | E4-S2 | LIVE — hand-rolled RFC 3501 client; in-process server + Dovecot smoke |
| wasmos-email-provider-contract-suite | E4 / I-02 | LIVE — parametrised |
| wasmos-email-provider-gmail | E7 | LIVE — list/get/modify + fake-Gmail test |
| wasmos-email-provider-jmap | E7 / R0-17 | LIVE — 400 LOC hand-rolled client + fake-JMAP test |
| wasmos-email-component-indexer | E3-S3 / E8 | LIVE — Rust guest + Python/JS/Java polyglot legs |

## WIT surface

Complete: `types`, `accounts`, `messages`, `search`, `attachments`,
`mailboxes`, `mutations`, `deletion`, `drafts`, `submission`,
`synchronization`, `events`, `account-admin`, `administration` — 14
interfaces in `wit/deps/wasmos-email/`.

## v0.1 Release artifacts

- `CHANGELOG.md` — v0.1.0 entry
- `docs/limitations.md` — I-06 witness
- `docs/ops/recovery.md` — I-05 witness
- `docs/ops/capacity.md` — storage sizing + retention
- `notes/perf-baselines.md` — I-04 witness
- `notes/campaign-plan.md` — the plan this release executed
- `conformance/ledger.md` — every row `witnessed`/`verified`/`deferred`
- `conformance/perf-thresholds.toml` — regression CI thresholds

## Deferred to v0.2 (I-06)

- JMAP `Email/set` + push over EventSource
- Gmail push via Pub/Sub
- IMAP IDLE / BODYSTRUCTURE / CONDSTORE (base LOGIN/FETCH/STORE/MOVE is LIVE)
- True WASM-component bindings for Python/JS/Java polyglot legs
  (subprocess legs are LIVE and produce byte-equivalent output)
- Mid-connection grant revocation hook (R0-10)
- Browser lane for network + object-store (R0-09)
- Search ICU tokenizer (R0-12)
- True streaming MIME decode from raw slice (S2.2 known limitation)
- Workspace-wide rustls → `ring` pin flip (applied in transport-tcp;
  broader sweep deferred)
- Nested-message attachment distinct-path handling

## Nothing committed

Every file in `~/git/wasmos/crates/wasmos-email-*`,
`~/git/wasmos/wit/deps/wasmos-email/`, and `~/git/wasmos-email/` is
working-tree-only. User has not asked for a commit.
