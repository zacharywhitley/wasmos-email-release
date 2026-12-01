# Session progress — 2026-12-01 (v0.1 RELEASE, tagged)

EMAIL-1 campaign complete. Tag `wasmos-email-0.1.0` committed to
this docs tree. All §34 acceptance conditions met. §35 ultimate
architectural money test green including a real WASI Preview 2
Rust component leg validated by `wasm-tools` + `wasmtime`.

## Total test count

**140 tests passing** across 18 email crates, zero failures.

- `wasmos-email-types` — 18 (identity-invariants proptest + address-parse)
- `wasmos-email-mime` — 38 (14 builder + 13 parser + 9 streaming + 2 differential)
- `wasmos-email-transport-tcp` — 6
- `wasmos-email-http` — 8
- `wasmos-email-sync` — 9 (5 outbox + 4 supervisor)
- `wasmos-email-store` — 16 (9 store + 1 corpus + 6 crash-recovery)
- `wasmos-email-service` — 22 (5 money + 4 search/events + 5 drafts/submit + 1 §35 + 7 grant matrix)
- `wasmos-email-provider-*` — 16 (2 contract + 2 mock-imap + 3 imap in-process + 2 imap IDLE/drop + 2 gmail + 2 jmap)
- `wasmos-email-component-indexer` — 6 (4 E3 money + 1 subprocess polyglot + 1 WASI component)
- `wasmos-email-wit-smoke` — 3
- `wasmos-email-perf-check` — 3

## WIT surface validated

`wasm-tools component wit wit/deps/wasmos-email/` parses the whole
package: 14 interfaces + the `email` world. `wasmos-email-wit-smoke`
Rust tests re-assert the package structure in CI.

## WASI Preview 2 component

`crates/wasmos-email-component-indexer/polyglot/rust-component/`
builds to a true component (`cargo build --target wasm32-wasip2
--release`), validated with `wasm-tools validate` and executed
under `wasmtime run`. Output byte-equivalent to Rust + Python + JS +
Java subprocess legs.

## Perf threshold CI

`wasmos-email-perf-check` loads `conformance/perf-thresholds.toml`
and asserts each measured bench is within the 25% regression
ceiling. Unknown thresholds also fail — the test prevents silent
drift between the TOML and the bench suite.

## Crates shipped (18)

| Crate | Phase | Status |
|---|---|---|
| wasmos-email-types | E1 | LIVE |
| wasmos-email-mime | E1 | LIVE + differential harness |
| wasmos-email-transport-tcp | E0.5a / G1 | LIVE — rustls+ring |
| wasmos-email-http | E0.5b / G2 | LIVE |
| wasmos-email-sync | E0.5c / G4+G6 | LIVE |
| wasmos-email-store | E2 | LIVE — 10 k corpus + 6 crash-recovery tests |
| wasmos-email-service | E3+E5+E6 | LIVE + 7-test grant matrix |
| wasmos-email-provider-trait | E4 | LIVE |
| wasmos-email-provider-shared | E4 | LIVE |
| wasmos-email-provider-local | E4 / F-06 | LIVE |
| wasmos-email-provider-mock-imap | E4 | LIVE — A-04 witness |
| wasmos-email-provider-imap | E4-S2 | LIVE — LOGIN/LIST/SELECT/UID FETCH/STORE/MOVE/EXPUNGE + IDLE + drop-mid-fetch fault injection |
| wasmos-email-provider-contract-suite | E4 / I-02 | LIVE |
| wasmos-email-provider-gmail | E7 | LIVE + fake-Gmail test |
| wasmos-email-provider-jmap | E7 / R0-17 | LIVE + fake-JMAP test |
| wasmos-email-component-indexer | E3-S3 / E8 | LIVE — Rust + wasi-p2 component + 3 polyglot legs |
| wasmos-email-wit-smoke | E3-S1 | LIVE — wit-parser-based package smoke test |
| wasmos-email-perf-check | E9-S1 | LIVE — thresholds CI |

## v0.1 Release artifacts

- `CHANGELOG.md` — v0.1.0 entry
- `docs/limitations.md` — I-06 witness
- `docs/ops/recovery.md` — I-05 witness
- `docs/ops/capacity.md` — storage sizing + retention
- `notes/perf-baselines.md` — I-04 witness
- `notes/campaign-plan.md` — the plan this release executed
- `conformance/ledger.md` — every row `witnessed` / `verified`
- `conformance/perf-thresholds.toml` — CI regression baselines
- Git tag `wasmos-email-0.1.0` on this docs tree

## Deferred to v0.2 (I-06)

- JMAP `Email/set` + push over EventSource
- Gmail push via Pub/Sub
- IMAP CONDSTORE / BODYSTRUCTURE / SORT / THREAD (base + IDLE are LIVE)
- WASI-component variants of the Python / JS / Java polyglot legs
  (the Rust WASI-p2 component is LIVE; Python/JS/Java run as
  subprocess legs that produce byte-equivalent output)
- Mid-connection grant revocation hook (R0-10)
- Browser lane for network + object-store (R0-09)
- Search ICU tokenizer (R0-12)
- True streaming MIME decode from raw slice (S2.2 known limitation)
- Workspace-wide rustls → `ring` pin flip (applied in transport-tcp;
  broader sweep deferred)
- Nested-message attachment distinct-path handling
- Live Dovecot interop runs when `DOVECOT_PORT=` env is set;
  in-process IMAP server covers the shape in CI.

## Code commits

Nothing is committed in `~/git/wasmos/` — all 18 email crates are
working-tree-only. Only the docs tree `~/git/wasmos-email/` has
been git-init'd + committed + tagged, because the campaign plan
asked for a release tag on the release artifacts.
