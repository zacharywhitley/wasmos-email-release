# Rust Email Dependency Audit — E0

**Scope:** directive §24.3 greenfield dependency evaluation for `wasmos-email`.
**Date:** 2026-11-30.
**Target constraints:** WebAssembly Component Model world. No direct `std::net::TcpStream` — all network I/O must flow through an "authorized connections" substrate. Host-side crates compile to native `x86_64` / `aarch64` and must additionally be buildable on `wasm32-wasip2`. MIME must be streamable because attachment payloads can be many MB.
**Workspace reference:** `/Users/zacharywhitley/git/wasmos/Cargo.lock` grepped for every candidate.

---

## Executive summary

| Area | Primary pick | Verdict |
|---|---|---|
| MIME parse | `mail-parser` (Stalwart) | adopt-with-adaptation (chunked framing on top; the crate itself is a whole-buffer parser) |
| MIME generate | `mail-builder` (Stalwart) | adopt |
| Alternative parser | `mailparse` | defer (strictly simpler, slower, ~same whole-buffer constraint; keep as a fuzz oracle) |
| IMAP client | `async-imap` | adopt-with-adaptation (connect-on-port-993 pattern over authorized TLS stream; avoid built-in STARTTLS path) |
| IMAP sync `imap` crate | — | reject (hardcodes `std::net::TcpStream` in 2.4 and still assumes a std-synchronous `Read+Write+Send` in 3.0 alpha; no WASI story) |
| IMAP parser | `imap-proto` | adopt (use beneath our own authorized-stream framing layer) |
| SMTP submission | `lettre` | adopt-with-adaptation (use `AsyncSmtpConnection::connect_with_transport` with a futures-io adapter over our authorized stream) |
| JMAP | roll-our-own over authorized HTTP | defer `jmap-client` (it pulls reqwest/hyper and a tokio runtime; our HTTP path is already a wasmos capability) |
| Char set | `encoding_rs` | adopt (already in the wasmos workspace at 0.8.35) |
| TLS | `rustls` | adopt (already in wasmos at 0.23.43; use `ring` provider for WASI compatibility, not `aws-lc-rs`) |
| Large set ops | `roaring` | defer (no evidence we routinely hit >10k UIDs/mailbox in the E0 cut; revisit if sync sets grow) |
| Property testing | `proptest` | adopt |
| Coverage fuzzing | `cargo-fuzz` | adopt-with-adaptation (host-only: libFuzzer is x86_64/aarch64 Linux + nightly; cannot target the WASM component) |

---

## Primary selections

| Area | Crate | Version | License | In workspace? | Adaptation LOC estimate |
|---|---|---|---|---|---|
| MIME parse | `mail-parser` | 0.11.7 | Apache-2.0 OR MIT | no | ~250 LOC framing + attachment-release shim |
| MIME generate | `mail-builder` | 0.4.4 | Apache-2.0 OR MIT | no | ~0 (pure data-in, bytes-out) |
| IMAP (async) | `async-imap` | 0.11.x (confirm on crates.io) | Apache-2.0 OR MIT | no | ~300 LOC `AsyncRead+AsyncWrite` adapter over wasmos `authorized-stream` handle |
| IMAP parser | `imap-proto` | 0.16.7 | Apache-2.0 OR MIT | no | ~0 (used as a library) |
| SMTP | `lettre` | 0.11.24 | Apache-2.0 OR MIT | no | ~200 LOC futures-io adapter + `connect_with_transport` wiring; implicit TLS only (RFC 8314 465/993) |
| JMAP | roll-our-own | — | n/a | n/a | ~400 LOC HTTP+JSON over existing wasmos HTTP capability |
| Char set | `encoding_rs` | 0.8.35 (workspace) / 0.8.42 (upstream) | Apache-2.0 OR MIT | **yes** (0.8.35) | 0 |
| TLS | `rustls` | 0.23.43 (workspace) | Apache-2.0 OR ISC OR MIT | **yes** (0.23.43) | 0; ensure `ring` provider, not default `aws-lc-rs` |
| Property tests | `proptest` | 1.9.0 | Apache-2.0 OR MIT | no | 0 for host; wasm32 requires explicit `getrandom/js` feature |
| Coverage fuzz | `cargo-fuzz` | 0.13.2 | Apache-2.0 OR MIT | no | 0 for host harnesses; **no** wasm target |

---

## Per-candidate detail

### mail-parser
- **Latest stable:** 0.11.7 (series tagged throughout 2026; 0.11.3 published 2026-05-02, 0.11.5 on docs.rs "latest" alias, 0.11.7 is the highest version page served). Entry point is `MessageParser` (introduced in 0.9.0), which supports header-only parsing via `parse_headers`.
- **License:** Apache-2.0 OR MIT. Clean.
- **Maintenance:** Stalwart Labs (LLC), active — this is the parser Stalwart's own mail server uses in production.
- **Transport abstraction:** n/a (byte-slice parser). Input is `&[u8]`. No I/O.
- **WASM / no_std:** `std` crate; builds for `wasm32-wasip2` because it does no I/O and does not touch platform intrinsics. Not `no_std`. The optional `full_encoding` feature pulls in `encoding_rs` (fine — we already have it).
- **Streaming:** **No.** Parses a whole message out of a single `&[u8]`. `parse_headers` lets you parse just the header block from a short prefix, but the body/attachment path is whole-buffer. For a >10 MB message this means we buffer. **This is the critical adaptation point** — see below.
- **Already in wasmos:** No.
- **CVEs:** None indexed in RustSec as of Nov 2026 for the 0.11.x line.
- **Recommendation:** **adopt-with-adaptation.** The adaptation is a framing/chunking layer: for messages above a size threshold, we (a) stream the raw octets to temporary R2/object storage via the authorized connection, (b) run `parse_headers` on the first N KiB for routing/indexing, and (c) only materialize full bodies on-demand with `MessageParser::parse`. We do **not** try to make `mail-parser` itself streaming — upstream has declined that design.

### mail-builder
- **Latest stable:** 0.4.4.
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** Stalwart; last push observed 2025-03-09. Low churn is appropriate — MIME generation is a stable surface.
- **Transport abstraction:** n/a — writes into a `Vec<u8>` or any `Write`. Easy to redirect into the authorized-stream sink in chunks.
- **WASM / no_std:** `std`, but no platform I/O; builds for `wasm32-wasip2`.
- **Streaming:** The builder emits to any `std::io::Write`. If we hand it a `Write` impl that forwards to our authorized stream we effectively stream the composed message outbound.
- **Already in wasmos:** No.
- **CVEs:** None.
- **Recommendation:** **adopt.** Pair with `mail-parser`.

### mailparse
- **Latest stable:** 0.16.1 (pub. Feb 2025); Debian tracker lists 0.18.0 on upstream track for 2026.
- **License:** 0BSD. Permissive, BSD family — acceptable per the Apache/MIT/BSD gate. Flag it in a compliance review only because 0BSD is less common than 2-clause BSD but functionally more permissive.
- **Maintenance:** staktrace/mailparse; commits into 2026 (pushed_at 2026-02-02), slower pace than Stalwart.
- **Transport abstraction:** n/a — whole-buffer parser.
- **WASM / no_std:** `std`, builds on `wasm32-wasip2`. Not `no_std`.
- **Streaming:** **No.** Same whole-buffer model as `mail-parser`.
- **Already in wasmos:** No.
- **CVEs:** None indexed.
- **Recommendation:** **defer.** Strictly worse than `mail-parser` on feature completeness (no HTML body inference, weaker filename handling, no built-in MessagePart tree). Keep in mind as a **differential fuzz oracle** against `mail-parser` for property tests.

### lettre
- **Latest stable:** 0.11.24 (Renovate PRs across Nov 2026 pinning this version).
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** Very active, MSRV 1.74.
- **Transport abstraction:** Uses a `Transport` / `AsyncTransport` trait pair. Critically, in 0.11, `AsyncSmtpConnection::connect_with_transport` accepts an **already-connected** stream rather than opening its own TCP. That stream must implement the **futures-io** `AsyncRead`+`AsyncWrite` (not tokio's), per third-party integration PRs on `lettre/lettre`. This is exactly the hook we need. The caveat: lettre insists on driving STARTTLS itself if STARTTLS is required on a stream it did not open, so we must use implicit TLS (submission-over-TLS on port 465 per RFC 8314) and present lettre with an already-TLS-wrapped stream.
- **WASM / no_std:** `std`. Buildable on `wasm32-wasip2` when we disable the tokio features that pull in platform sockets. Pure-SMTP state machine portion does not require real sockets if we feed it our own stream.
- **Streaming:** N/A (SMTP). Writes commands and message body to the stream in frames.
- **Already in wasmos:** No. But its transitive TLS (`rustls`) and `tokio` dependencies are already pinned in the workspace.
- **CVEs:** None indexed for 0.11.x. The 0.11.24 changelog includes a hardening fix to redact credentials from `Debug` output of the SMTP `AUTH` command.
- **Recommendation:** **adopt-with-adaptation.** Write ~200 LOC that (a) exposes the wasmos authorized stream as a `futures-io::AsyncRead+AsyncWrite`, (b) wraps it in a `rustls` client stream, (c) hands it to `AsyncSmtpConnection::connect_with_transport`. Expose only the `tokio1-rustls` feature; do **not** enable `smtp-transport`'s TCP connectors, `tokio1-native-tls`, or `boring-tls`.

### imap (synchronous)
- **Latest stable:** 2.4.1. A 3.0.0-alpha.13 line exists but is not released as stable.
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** Quiet on stable, active on 3.x alpha.
- **Transport abstraction:** **Hostile.** 2.4.1 imports `std::net::{TcpStream, ToSocketAddrs}` directly and consumes a concrete `TcpStream`. 3.0.0-alpha.13 is generic `C: Read + Write + Send`, which is better but still synchronous and still presumes a std-shaped stream. No tokio generic.
- **WASM / no_std:** No. Relies on `std::net`.
- **Streaming:** Fetches arrive as whole responses.
- **Already in wasmos:** No.
- **CVEs:** None indexed.
- **Recommendation:** **reject.** Sync blocking I/O is a poor fit for Component Model host dispatch, and the 3.x alpha doesn't buy us enough to adopt an unreleased API.

### async-imap
- **Latest stable:** 0.11.x (confirm exact patch on crates.io; netvl/async-imap, published through 2025–2026).
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** Active, used in production by Delta Chat.
- **Transport abstraction:** Good. The client is generic over `AsyncRead + AsyncWrite + Unpin`. The STARTTLS upgrade path hands the raw stream back to the caller — the caller wraps it in TLS (rustls or native-tls) and constructs a new client on top. This means **nothing in async-imap insists on managing the socket itself**. We can connect to port 993 over our authorized stream, drive TLS externally with `tokio-rustls`, and hand the TLS stream directly to `Client::new`.
- **WASM / no_std:** `std`. Builds on `wasm32-wasip2` provided the executor is one the component world can dispatch (e.g. a cooperative executor on top of the host's authorized-connection poll handles).
- **Streaming:** FETCH responses are streamed as a `Stream` of `Fetch` messages. Body literals arrive as bytes; large bodies can be routed into object storage as they land.
- **Already in wasmos:** No.
- **CVEs:** None indexed for recent 0.11.x.
- **Recommendation:** **adopt-with-adaptation.** Prefer implicit TLS (993) over STARTTLS; this sidesteps the STARTTLS plumbing and keeps the stream wrapping linear.

### imap-proto
- **Latest stable:** 0.16.7.
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** Dirkjan Ochtman (active). Already used by `async-imap`.
- **Transport abstraction:** n/a — pure parser over `&[u8]`, nom 7-based. Produces typed response structures.
- **WASM / no_std:** `std` by default; builds on `wasm32-wasip2`. Not strictly `no_std` but trivially portable.
- **Streaming:** Parser can be driven incrementally with partial-input handling (nom's `Incomplete` variant). This is exactly what we want behind an authorized-stream reader.
- **Already in wasmos:** No.
- **CVEs:** None indexed.
- **Recommendation:** **adopt** as a transitive, and consider using it directly if we ever need to replace `async-imap`'s framing with our own loop over the authorized stream (e.g. for IDLE semantics the higher-level crate fumbles).

### jmap-client
- **Latest stable:** 0.4.2.
- **License:** Apache-2.0 OR MIT. Stalwart.
- **Maintenance:** Low churn. `async` is the default, `blocking` and `websockets` are feature flags.
- **Transport abstraction:** Uses `reqwest` internally (confirmed by the crate's examples and Cargo.toml dep list). This brings in `reqwest`'s own TCP/TLS stack — hostile to our authorized-connection substrate. There is no pluggable HTTP backend hook.
- **WASM / no_std:** `reqwest` has a `wasm` feature path (for `wasm32-unknown-unknown`+browser `fetch`), but on `wasm32-wasip2` it falls back to its tokio-driven native backend. Awkward.
- **Streaming:** JMAP method chains return JSON documents; nothing special beyond HTTP-level streaming.
- **Already in wasmos:** No. (`reqwest` 0.12.28 and 0.13.4 are present, so jmap-client's primary dep is actually in the tree already.)
- **CVEs:** None indexed.
- **Recommendation:** **defer.** JMAP is HTTP+JSON. Rolling our own thin client over the wasmos HTTP capability is ~400 LOC and gives us end-to-end control over the connection substrate. `jmap-client` would force us to adapt `reqwest`'s internals, which is more work than writing a JMAP method dispatch directly. Keep `jmap-client`'s types module in mind as a schema reference.

### encoding_rs
- **Latest stable:** 0.8.42 upstream; 0.8.35 pinned in the wasmos workspace.
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** hsivonen (Mozilla); authoritative and stable.
- **Transport abstraction:** n/a.
- **WASM / no_std:** Builds for `wasm32-wasip2`; `no_std` with `alloc` is supported via feature flags. Firefox ships this on every target, so wasm is covered by extension.
- **Streaming:** Encoder/decoder APIs are chunk-oriented by design.
- **Already in wasmos:** **Yes** (0.8.35).
- **CVEs:** None.
- **Recommendation:** **adopt** — confirmed. Keep the workspace pin; bump only if `mail-parser`'s `full_encoding` feature demands it.

### rustls
- **Latest stable:** 0.23.43 (pinned in wasmos workspace); 0.23.38 is the current docs.rs "latest" alias.
- **License:** Apache-2.0 OR ISC OR MIT.
- **Maintenance:** Rustls team (ISRG-backed), very active.
- **Transport abstraction:** `rustls::ClientConnection` is byte-pump I/O. `tokio-rustls` wraps any `AsyncRead+AsyncWrite`. Perfect fit.
- **WASM / no_std:** Builds for `wasm32-wasip2` with the **`ring`** crypto provider feature. The default `aws-lc-rs` provider has aws-lc build-system constraints that make wasm builds painful; `ring` is the portable choice. Must set `default-features = false` and enable `ring`.
- **Streaming:** Record-oriented.
- **Already in wasmos:** **Yes** (0.23.43).
- **CVEs:** None open against 0.23.x as of Nov 2026.
- **Recommendation:** **adopt** — confirmed. Add a workspace-level guard that `aws-lc-rs` is **not** enabled transitively via `lettre`/`async-imap`/`reqwest`; force `ring` everywhere.

### roaring
- **Latest stable:** 0.11.4. MSRV 1.90.
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** Active.
- **Transport abstraction:** n/a.
- **WASM / no_std:** Can build `no_std` (switches on `cfg_attr(not(feature = "std"), no_std)`), but the `serde` feature re-enables `std`. For in-memory use `no_std` works; for persisted sets we need `std`.
- **Streaming:** n/a.
- **Already in wasmos:** No.
- **CVEs:** None.
- **Recommendation:** **defer.** For E0 our index worst-case is one mailbox with <10k UIDs; a `HashSet<u32>` or sorted `Vec<u32>` is cheaper and avoids the dep. Revisit when (a) any single mailbox routinely exceeds 50k UIDs or (b) we implement server-side search that needs set intersection across tags.

### proptest
- **Latest stable:** 1.9.0.
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** Active.
- **Transport abstraction:** n/a (dev-dep).
- **WASM / no_std:** Works on `wasm32-unknown-unknown` **only if** the consuming crate adds `getrandom` as a direct dep with its `js` (or `custom`) feature enabled. On `wasm32-wasip2`, WASI preview2 random is wired by default. Confirmed per proptest 1.0 CHANGELOG.
- **Streaming:** n/a.
- **Already in wasmos:** No.
- **CVEs:** None.
- **Recommendation:** **adopt.** Add as `dev-dependency` only.

### cargo-fuzz
- **Latest stable:** 0.13.2.
- **License:** Apache-2.0 OR MIT.
- **Maintenance:** rust-fuzz group, active.
- **Transport abstraction:** n/a.
- **WASM / no_std:** **Native-only.** `libfuzzer-sys` requires the LLVM libFuzzer sanitizer runtime, which is x86_64/aarch64 Linux + nightly Rust. **Cannot fuzz the WASM component build directly**; we fuzz the MIME/IMAP parsers in a native "host-shaped" build.
- **Streaming:** n/a.
- **Already in wasmos:** No.
- **CVEs:** None.
- **Recommendation:** **adopt-with-adaptation.** Fuzz target lives in a separate `fuzz/` directory, builds the parser crates in a native cargo profile, and treats WASM target coverage as out of scope for fuzzing. For WASM-specific fuzzing use `AFL.rs` + `wasmtime` as a later milestone.

---

## Critical risks

### 1. `async-imap` TLS layer
**Risk:** does async-imap's TLS insist on managing the socket itself?
**Answer: no.** `async-imap::Client::new(stream)` is generic over `AsyncRead + AsyncWrite + Unpin`. The STARTTLS path explicitly hands the raw stream back to the caller — the caller is expected to wrap it in `tokio-rustls` / `async-native-tls` externally and construct a new `Client` on the wrapped stream. For implicit TLS (port 993) we just connect our authorized stream to port 993, drive TLS externally, and hand the TLS stream to `Client::new`. **This is the clean path.** Source: `docs.rs/async-imap` documentation of `into_inner` / STARTTLS flow.

### 2. Candidates insisting on `tokio::net::TcpStream` as a concrete type
**None found.**
- `lettre` 0.11 accepts a `futures-io` `AsyncRead+AsyncWrite` via `AsyncSmtpConnection::connect_with_transport`, not a concrete `tokio::net::TcpStream`.
- `async-imap` is generic over `AsyncRead+AsyncWrite+Unpin` (which includes both tokio and futures-io flavors via adapter crates).
- `imap` (sync, 2.4) does insist on `std::net::TcpStream`, but we are rejecting that crate.
- `jmap-client` indirectly commits to `reqwest`'s native connector, which under the hood uses `tokio::net::TcpStream`. The commitment is behind two layers of abstraction we would have to break through. This is the reason to **defer** jmap-client in favor of rolling our own HTTP+JSON over the authorized HTTP capability.

**Secondary risk — rustls crypto provider.** If any transitive dep pulls `rustls` with its default `aws-lc-rs` provider, our `wasm32-wasip2` build breaks (aws-lc build requires `cmake`, `go`, and native toolchain features Component Model builds don't have). **Mitigation:** add workspace-level `default-features = false` on `rustls`, pin `ring` provider, and add a CI check that `aws-lc-sys` does not appear in `cargo tree`.

---

## Adaptation work estimate (per primary selection)

| Component | Task | LOC | Risk |
|---|---|---|---|
| `mail-parser` | Chunked framing wrapper: stream raw octets to object store, parse headers from prefix, materialize bodies on demand with `MessageParser::parse`. | ~250 | medium — depends on object-store cursor semantics |
| `mail-builder` | None (direct use). Possibly a `Write`-impl shim to our authorized sink. | ~30 | low |
| `lettre` | futures-io `AsyncRead+AsyncWrite` adapter over wasmos authorized stream; wire `AsyncSmtpConnection::connect_with_transport`; disable native connectors; implicit TLS on 465 only. | ~200 | low-medium — needs futures-io-vs-tokio-io translation |
| `async-imap` | Same adapter as lettre (tokio-io flavor); connect-to-993 helper; externally-driven `tokio-rustls` wrap; shared with lettre if we expose both flavors. | ~300 | medium — IDLE and literal-size handling on top of the adapter |
| `imap-proto` | Direct use inside custom framing when we need to implement something async-imap gets wrong (likely for IDLE and UIDPLUS extensions). | ~0 initially | low |
| JMAP (roll-our-own) | HTTP+JSON method dispatcher over wasmos HTTP capability; type structs borrowed in spirit from `jmap-client`. | ~400 | medium — JMAP method-chain semantics are non-trivial |
| `encoding_rs` | None. | 0 | none |
| `rustls` | Workspace guard: force `ring` provider, forbid `aws-lc-rs`. CI check on `cargo tree`. | ~20 config LOC | low |
| `proptest` | Dev-dep wiring; wasm32 `getrandom` feature flag only if we run proptests inside the component. | 0 for host | low |
| `cargo-fuzz` | Separate `fuzz/` workspace member, native-only; three initial fuzz targets (MIME header, MIME multipart, IMAP response parser). | ~200 harness code | low |

**Total new-code estimate:** ~1,400 LOC adaptation layer + fuzz harnesses, excluding the JMAP client itself.

---

## Open questions

1. **Authorized-stream polling model.** Does the wasmos authorized-connection WIT export a `poll`-shaped interface that maps cleanly onto `futures-io::AsyncRead`? If it only exposes a request/response RPC, the lettre/async-imap adapter cost goes up. Check `wasmos/components/*-wit/` for the relevant interface before committing LOC estimates.
2. **STARTTLS vs implicit TLS at submission.** We've recommended implicit TLS (465/993). Some enterprise SMTP relays still require STARTTLS on 587. If we must support those, lettre needs a second code path that drives STARTTLS externally and hands lettre a pre-wrapped stream — add ~100 LOC.
3. **Rustls provider in the workspace today.** The `Cargo.lock` shows `rustls 0.23.43`, but we haven't verified whether `aws-lc-rs` or `ring` is the active provider across the existing crates in `/Users/zacharywhitley/git/wasmos`. Run `cargo tree -p rustls --features` across the workspace before committing to `ring`-only.
4. **Attachment storage sink.** `mail-parser`'s chunking adaptation presumes we have a stream-to-object-store sink available via the authorized-connection substrate. Confirm whether that's wired through R2/Basin or expected via a separate `object-store` capability.
5. **`mailparse` 0.18.0 status.** Debian tracker signals an upstream 0.18.0 that hasn't surfaced on crates.io as of this audit. If it lands with a materially different API (e.g. streaming), reopen the parser decision.
6. **`imap-codec` as an alternative.** Not in the directive's candidate list but worth noting: `imap-codec` (0.8.x) covers both commands and responses with typed state machines. If `async-imap` later proves limiting around extensions we care about (CONDSTORE, QRESYNC), it's the migration target. Not a decision for E0.

---

## Sources

- [mail-parser on docs.rs](https://docs.rs/crate/mail-parser/latest) — 0.11.5/0.11.7 line
- [mail-parser releases on GitHub](https://github.com/stalwartlabs/mail-parser/releases)
- [mail-builder 0.4.4 source](https://docs.rs/crate/mail-builder/0.4.4/source/src/lib.rs) — license + API
- [mailparse 0.16.1 on docs.rs](https://docs.rs/crate/mailparse/latest) and [Debian mailparse tracker](https://tracker.debian.org/pkg/rust-mailparse) for 0.18.0 signal
- [lettre on crates.io](https://crates.io/crates/lettre) and [AsyncTransport on docs.rs](https://docs.rs/lettre/latest/lettre/trait.AsyncTransport.html)
- [lettre async_transport.rs on GitHub](https://github.com/lettre/lettre/blob/master/src/transport/smtp/async_transport.rs) — `connect_with_transport` signature
- [async-imap on docs.rs](https://docs.rs/async-imap/) — STARTTLS flow, stream generics
- [async-imap on GitHub (netvl)](https://github.com/netvl/async-imap)
- [imap 3.0.0-alpha.13 source](https://docs.rs/crate/imap/3.0.0-alpha.13/source/src/client_builder.rs) and [imap 2.4.1 client.rs](https://docs.rs/crate/imap/2.4.1/source/src/client.rs)
- [imap-proto 0.16.7 on docs.rs](https://docs.rs/crate/imap-proto/0.16.7/source/README.md)
- [jmap-client 0.4.2 on docs.rs](https://docs.rs/crate/jmap-client/latest)
- [encoding_rs 0.8.42 on docs.rs](https://docs.rs/encoding_rs/=0.8.42/)
- [rustls on docs.rs](https://docs.rs/crate/rustls/latest) — provider options
- [wasm32-wasip2 Tier 2 announcement](https://blog.rust-lang.org/2024/11/26/wasip2-tier-2/)
- [roaring 0.11.4 on docs.rs](https://docs.rs/crate/roaring/0.11.4/source/Cargo.toml)
- [proptest 1.0 CHANGELOG](https://docs.rs/crate/proptest/1.0.0/source/CHANGELOG.md) — wasm32 getrandom note
- [cargo-fuzz 0.13.2 on docs.rs](https://docs.rs/crate/cargo-fuzz/0.13.2/source/README.md)
- [rust-fuzz/libfuzzer on GitHub](https://github.com/rust-fuzz/libfuzzer) — platform support
