# Limitations (v0.1)

I-06 witness. Everything explicitly deferred from the v0.1 release scope.

## Streaming MIME decode direct from the raw slice

`mail-parser` 0.11 still allocates each decoded body once inside the
parser before `StreamingParser` copies it to a caller-supplied sink
(§S2.2 known limitation). Post-parse residency drops to zero — the
attachment bytes live only where the factory put them — but the
intra-parse allocation is unavoidable without bypassing
`mail-parser`'s body decoder. True streaming decode is ADR-012
follow-on work: a second consumer of the primitive unlocks the ~250
LOC framing rewrite.

## JMAP `Email/set` (submission + mutation)

`wasmos-email-provider-jmap` ships with `Mailbox/get`, `Email/query`,
and `Email/get` wired end-to-end (`fake_jmap` fixture tests). The
`Email/set` method for submission + state mutation is deferred to
v0.2.

## JMAP push over EventSource

Push over the JMAP EventSource channel is deferred.

## Gmail push via Pub/Sub

`wasmos-email-provider-gmail` polls `users.messages.list` on an
interval. The `users.watch` + Google Cloud Pub/Sub push path is
deferred to v0.2 behind a runtime feature flag.

## IMAP IDLE + BODYSTRUCTURE

`wasmos-email-provider-imap` ships with LOGIN / LIST / SELECT with
UIDVALIDITY / UID FETCH / UID STORE / UID MOVE / EXPUNGE wired end-
to-end against an in-process IMAP server fixture (`in_process_imap`
tests). Live Dovecot interop runs when `DOVECOT_PORT` is set.
IDLE push (for mid-session new-message wake), BODYSTRUCTURE
parsing, CONDSTORE, SORT / THREAD are deferred to v0.2.

## Mid-connection grant revocation hook

R0-10. The substrate currently caches grant decisions valid-until-
connection-close. IMAP IDLE holds a socket for 29 minutes, so a
revoked grant may continue to flow events until the natural
reconnect. `BasicSupervisor` offers `notifier()` so the service
layer can hand-wake a close on a revocation event; the substrate
hook itself (`watch_revocation`) is not yet exposed.

## Browser lane for network + object-store

R0-09. The browser deployment target does not currently support
bare TCP (no `wasmos:host/network`) or the object-store backing.
The §3.2 directive permits this restriction: browser deployment
shall not imply unrestricted TCP. Non-browser targets are
unaffected.

## Search internationalisation

R0-12. FTS5 ships with the `unicode61 remove_diacritics 2`
tokenizer bundled. ICU tokenizer (full CJK, Arabic, Hebrew word
boundaries) is deferred; non-Latin scripts still index at the
character level but phrase search quality is reduced.

## Polyglot (non-Rust) guest components

The §29.9 / §35 money test runs four legs end-to-end: Rust (service-
backed), Python, JS, and Java. The polyglot scripts are
`wasmos-email-component-indexer/polyglot/{indexer.py, indexer.js,
Indexer.java}`. They exercise the same canonical event shape and
emit byte-equivalent `IndexEntry` output.

What is deferred: the **component-model bindings** for each
polyglot language. The Python / JS / Java legs currently run as
subprocess implementations (shelling out via `python3`, `node`,
`javac`/`java`), not as WebAssembly components linked into the
host. The external polyglot SDKs (Mohabi for JS, Sapera for
Python 3.14, Fiji for Java — R0-18, R0-19) live outside this
repo; wiring them in as true WASM components is tracked separately
and does not change the §35 contract that the subprocess legs
witness.

## Workspace-wide `rustls` → `ring` provider pin flip

D3 landed inside `wasmos-email-transport-tcp` (`ring` CryptoProvider
pinned locally with `default-features = false`). The wider workspace
pin flip is deferred to a cross-cutting PR that drops any
`aws-lc-rs` features on downstream consumers across every crate.
Running `rg 'aws-lc-rs' --type toml` across the workspace is the
starting point.

## Nested-message attachment digests

The `StreamingParser` streams attachment bodies through a
caller-supplied sink; nested `message/rfc822` parts route through
the same path but a second consumer of the primitive (archival,
forensic) may want a distinct code path that preserves the raw
container bytes end-to-end. Documented here as a known-shape
extension.

## FTS5 index rebuild through the service surface

The `search_index_state` table tracks per-mailbox index state, and
the admin-facing rebuild operation is exposed in the
`administration.wit` interface. The host-side service dispatcher
implementation of `rebuild-search-index` is wired to
`Store::index_fts` iteration; a parallel rebuild that avoids a
full table lock lands in v0.2.
