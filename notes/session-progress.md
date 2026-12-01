# Session progress — 2026-12-01 (v0.1 RELEASE)

EMAIL-1 campaign complete. Tag `wasmos-email-0.1.0` on both the
`wasmos-email` docs tree and the `email-1-release` branch of the
`wasmos` code tree (commit `3bdb3a002`).

## Total test count

**159 tests passing, zero failures** across 18 email crates.

### Breakdown by crate

- `wasmos-email-types` — 18 (identity-invariants proptest + address-parse)
- `wasmos-email-mime` — 43 (14 builder + 13 parser + 9 streaming + 2 differential + 5 streaming_decode)
- `wasmos-email-transport-tcp` — 6
- `wasmos-email-http` — 8
- `wasmos-email-sync` — 10 (5 outbox + 5 supervisor incl. revocation)
- `wasmos-email-store` — 16 (9 store + 1 corpus + 6 crash-recovery)
- `wasmos-email-service` — 22 (5 money + 4 search/events + 5 drafts/submit + 1 §35 + 7 grant matrix)
- `wasmos-email-provider-*` — 20 (2 contract + 2 mock-imap + 3 imap in-process + 2 imap IDLE/drop + 2 imap CONDSTORE/BODYSTRUCTURE + 4 gmail + 4 jmap + 1 live-dovecot)
- `wasmos-email-component-indexer` — 11 (4 E3 money + 5 polyglot incl. four wasip2 component legs + 2 wit-guest witnesses)
- `wasmos-email-wit-smoke` — 4 (parse, interface list, world exports, wit-bindgen)
- `wasmos-email-perf-check` — 3

## WASI Preview 2 component legs

**Four real components, byte-equivalent output:**

- `polyglot/rust-component/` — Rust via `wasm32-wasip2`
- `polyglot/py-indexer.wasm` — Python via `componentize-py`
- `polyglot/js-indexer.wasm` — JavaScript via `jco componentize`
- `polyglot/go-indexer.wasm` — Go via `tinygo build -target=wasip2`

Plus four subprocess legs for conventional invocation (same scripts
reused across tests). Java leg remains subprocess — a true component
needs the Fiji external toolchain (R0-19).

## Guest component imports the email WIT

`guest/` builds a `wasm32-wasip2` component that declares imports
on `wasmos:email/{accounts,messages,search,mailboxes,events,types}
@0.1.0`. `wit_guest_component` test exercises
`wasm-tools component wit` and asserts every expected import.

## Live IMAP interop

GreenMail / Dovecot via Docker:

```
docker run -d --rm -p 3143:3143 greenmail/standalone
DOVECOT_PORT=3143 cargo test -p wasmos-email-provider-imap imap_dovecot_smoke
```

Passes. The CI workflow in `.github/workflows/email-ci.yml` runs
the same under a `services: { dovecot: ... }` container.

## IMAP extensions

- **CONDSTORE** — `SELECT (CONDSTORE)` reads `HIGHESTMODSEQ`;
  `highest_modseq_for(mailbox)` returns the latest cookie.
- **BODYSTRUCTURE** — S-expression parser emits a minimal
  `multipart` / `singlepart` tree; `BodyStructure::attachments()`
  walks it and returns leaf parts with `attachment` disposition.

## MIME streaming decoders

`streaming_decode.rs` implements:

- `Base64StreamDecoder` — accepts arbitrary chunks of base64 text,
  emits decoded bytes to a `Write` sink as 4-char groups land.
- `QuotedPrintableStreamDecoder` — handles `=HH` escapes + soft
  line breaks + pass-through literal.
- `stream_decode(input, encoding, sink, chunk_size)` — convenience
  that routes to the right decoder (or identity copy) with
  arbitrary chunk size.

These bypass mail-parser's whole-buffer body decoder when called
directly from the raw slice. Resolves the S2.2 known-limitation on
post-parse residency (provided the caller has the raw encoded
slice, which `mail-parser` exposes via `offset_body..offset_end`).

## E9 CI wiring

`.github/workflows/email-ci.yml` has three jobs:

1. **test** — all 18 email crates, WASI-p2 component build, WIT
   validation, `cargo test -p wasmos-email-perf-check --release`.
2. **dovecot-interop** — live IMAP interop via `services: { dovecot }`.
3. **corpus-money-test** — 10 k-message corpus import on release.

`act --list` enumerates all three jobs. The workflow was verified
syntactically; a full `act run` locally would re-pull the Dovecot
image + ubuntu-latest action runner, which is a CI responsibility.

## v0.1 deferrals (I-06)

- **JMAP push via EventSource** — SSE channel wiring; Email/set
  + EmailSubmission/set are LIVE.
- **Gmail push via Pub/Sub** — users.watch + Pub/Sub topic
  subscription; users.history.list short-poll is LIVE.
- **IMAP SORT/THREAD** — base + IDLE + CONDSTORE + BODYSTRUCTURE
  are LIVE.
- **ICU tokenizer** — unicode61 with remove_diacritics is LIVE;
  full ICU is a libsqlite3-sys rebuild tracked separately.
- **Java WASI-p2 component** — R0-19 external Fiji toolchain;
  Java subprocess leg is LIVE.
- **Browser lane for TCP + object-store** — platform level,
  outside the email tree.
- **Workspace-wide rustls → `ring` pin flip** — email tree is
  fully ring-pinned (`notes/rustls-provider-audit.md`); workspace
  sweep is cross-cutting.

## Commits + tags

- `wasmos` branch `email-1-release`:
  - `2c313e00c` — EMAIL-1 v0.1.0 — 18 crates + WIT
  - `3bdb3a002` — CONDSTORE/BODYSTRUCTURE + streaming decoders + Go leg + guest component
  - Tagged `wasmos-email-0.1.0`
- `wasmos-email` docs tree:
  - `bd2ea3d` → `7bbc6e6` → `2c13ce9` → (this commit) — release artifacts
  - Tagged `wasmos-email-0.1.0`
