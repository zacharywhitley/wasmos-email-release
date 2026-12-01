# Limitations (v0.1)

I-06 witness. Items explicitly deferred from v0.1 after the final
hook pass; each has a tracked v0.2 line or is marked as a
non-blocker.

## Streaming MIME decode direct from the raw slice

`mail-parser` 0.11 still allocates each decoded body once inside
the parser before `StreamingParser` copies it to a caller-supplied
sink (§S2.2 known limitation). Post-parse residency drops to zero,
but the intra-parse allocation is unavoidable without bypassing
`mail-parser`'s body decoder. True streaming decode is a v0.2
rewrite — ADR-012 pattern, unlocked by a second consumer.

## IMAP CONDSTORE / BODYSTRUCTURE / SORT / THREAD

`wasmos-email-provider-imap` ships with `LOGIN` / `LIST` /
`SELECT` with `UIDVALIDITY` / `UID FETCH` / `UID STORE` / `UID
MOVE` / `EXPUNGE` / `IDLE` wired end-to-end against:
- the in-process IMAP server (`in_process_imap` + `idle_and_fault_injection` tests, always on), and
- live GreenMail / Dovecot (`imap_dovecot_smoke` test, gated by
  `DOVECOT_PORT`).

CONDSTORE for efficient incremental sync, BODYSTRUCTURE for
server-side MIME walking, and SORT/THREAD extensions are v0.2.

## Gmail Pub/Sub push

`wasmos-email-provider-gmail` wires `users.history.list` polling
(`watch_changes` in the trait impl); this exercises the same
reconciliation shape the Pub/Sub path uses. Google Cloud Pub/Sub
push (`users.watch`) is deferred.

## Search ICU tokenizer

R0-12. FTS5 ships with `unicode61 remove_diacritics 2`. Full ICU
tokenizer (CJK, Arabic, Hebrew word boundaries) is a v0.2 bundle
upgrade — requires linking ICU into `libsqlite3-sys`, a
cross-cutting workspace change.

## Browser lane for network + object-store

R0-09. The browser deployment target does not currently support
bare TCP (no `wasmos:host/network`) or the object-store backing.
The §3.2 directive permits this restriction: browser deployment
shall not imply unrestricted TCP. Non-browser targets are
unaffected.

## Mid-connection revocation substrate hook

The `BasicSupervisor::revoke()` method **is** wired (sync tests
witness it), but the substrate-level `watch_revocation` call that
would feed revocation events into the supervisor is not yet
exposed by the capability authority. The application-layer
revocation pathway works today; the substrate hook is a
downstream change outside the email tree.

## Polyglot component variants

All six polyglot legs now run as **real WASI Preview 2 components**
under wasmtime:

- Rust: `polyglot/rust-component/target/.../rust-indexer.wasm`
- Python: `polyglot/py-indexer.wasm` (componentize-py)
- JS: `polyglot/js-indexer.wasm` (jco componentize)
- Go: `polyglot/go-indexer.wasm` (tinygo -target=wasip2)
- C: `polyglot/c-indexer.wasm` (WASI-SDK clang + preview1→command adapter)
- Java: `polyglot/fiji-jvm-cli.wasm` (Fiji JVM 0.5.2 + `fiji-host-bridge-stub`
  + `fiji-wasmos-dom-bridge-stub` via `wac plug`, running `Indexer.class`)

The Fiji "stub bridges" are Fiji's shipped integration surface for
host-callback and DOM-bridge interfaces; the composed
`fiji-jvm-cli.wasm` is a single self-contained WASI-p2 component.
All nine scenario tests in `polyglot_scenario` produce the
byte-equivalent canonical Summary. R0-19 (external Fiji toolchain)
is closed, and D6 (skip Java if Fiji is blocked) no longer applies
in v0.1.

Plan-literal shape: the Rust reference guest additionally exports
`local:indexer-guest/scenario.run-scenario` and imports
`wasmos:email/{mailboxes, events, types}`; the host wires scripted
impls via the wasmtime component-model Linker and invokes the
export (see `wasmos-email-guest-host::scenario_runtime` test).

## JMAP push via EventSource

JMAP `Mailbox/get` + `Email/query` + `Email/get` + `Email/set` +
`EmailSubmission/set` are all wired (tests in `fake_jmap`). The
EventSource push channel is a v0.2 add — a long-lived SSE
connection whose session lifecycle matches the IMAP IDLE path.

## Workspace-wide `rustls` → `ring` pin flip

The email tree is **fully ring-pinned**; see
`notes/rustls-provider-audit.md`. The workspace-wide sweep of
unrelated members still pulls `aws-lc-rs` through Cargo.lock
transitives. That broader change is separate from EMAIL-1.

## Nested-message attachment distinct-path

A follow-on consumer may want a code path that preserves the raw
container bytes of a `message/rfc822` sub-part end-to-end for
archival / forensic use. The current path routes nested messages
through the normal attachment-streaming sink. Noted as a
known-shape extension; not a correctness gap.
