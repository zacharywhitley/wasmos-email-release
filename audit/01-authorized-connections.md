---
title: Authorized Connections — E0 Substrate Audit
scope: wasmos repo as of 2026-11-30
wasmos_repo: /Users/zacharywhitley/git/wasmos
---

# Authorized Connections — E0 Substrate Audit

## Executive summary

What exists today is an **identity-addressed byte-stream substrate** (ADR-0025 `wasmos:host/network`) plus a **grant-enforcement authority** (ADR-0011 `wasmos-capability-authority`) and a **host HTTP primitive** (ADR-0003 `wasmos:host/http` / `http-streaming`). A host-side Rust capability dials a peer by handing a cap-string identity to a `TransportRegistry`; the authority check (`check_network_connect`) runs first and emits an audit record. There is no type named "AuthorizedConnection" and no unified handle that bundles (transport + credentials + refresh + revocation): credentials (`wasmos-credentials` for signing, `wasmos-tokens` for OAuth) and the transport substrate are **parallel, unwired** today. For email, roughly 60% of the substrate is reusable (connect-authorization, grant audit, iroh/ws providers) and ~40% must be built: a TCP+TLS provider for IMAP/SMTP origins, an `AuthorizedHttpsClient` host capability that marries `wasmos-tokens` refresh to `wasmos:host/http-streaming`, SMTP recipient-level result shape, long-lived IDLE mid-connection revocation, and an `Account` concept scoping grants.

## Canonical types and traits

There is no `AuthorizedConnection` type in the tree — `grep -riE "AuthorizedConnection|authorized_connection|authorized-connection"` returns zero hits across the whole wasmos repo. The nearest substrate surfaces are:

- **`wasmos_transport_trait::Connection`** — the canonical boxed async byte-stream trait. `send(&[u8])`, `recv() -> Vec<u8>`, `close()`; all `Send + Sync`. Defined at `/Users/zacharywhitley/git/wasmos/crates/wasmos-transport-trait/src/lib.rs:85-105`. `BoxConnection = Box<dyn Connection>` at `lib.rs:108`.

- **`wasmos_transport_trait::TransportProvider`** — the "claim an identity, return a Connection" seam. `dial(peer, protocol) -> Option<Result<BoxConnection, NetworkError>>`. Returning `None` means "I decline this identity, fall through to the next provider." `/Users/zacharywhitley/git/wasmos/crates/wasmos-transport-trait/src/lib.rs:119-131`.

- **`wasmos_transport_trait::TransportRegistry`** — ordered list of providers; `dial(peer, protocol)` walks providers in registration order, first match wins (ADR-0025 §Decision). `/Users/zacharywhitley/git/wasmos/crates/wasmos-transport-trait/src/lib.rs:141-181`.

- **`wasmos_host_network::NetworkConnection`** — the **sync** mirror used by the `#[host_iface(sync)]` wasmtime bridge. `/Users/zacharywhitley/git/wasmos/crates/wasmos-host-network/src/lib.rs:113-129`. Bridged to the async `Connection` by `TransportRegistryBackend` via `tokio::task::block_in_place` at `transport_registry.rs:66-90`.

- **`wasmos::src::host_network::HostNetworkConnection`** — the wasmtime resource-table entry that carries the authorized session: it snapshots `peer`, `protocol`, `principal`, `authority`, `audit`, and a per-op decision cache (`send_cache`, `recv_cache`). This is the closest thing today to an "authorized connection resource." `/Users/zacharywhitley/git/wasmos/wasmos/src/host_network.rs:234-291`. Note there are two mirror copies at `/Users/zacharywhitley/git/wasmos/wasmos/src/host_network.rs` and `/Users/zacharywhitley/git/wasmos/src/host_network.rs` (the latter looks like an extracted-but-still-present duplicate, 1140 lines each, identical by line-count).

- **`wasmos_capability_authority::CapabilityAuthority`** — the grant store + checker. For the network triad it exposes `check_network_connect`, `check_network_send`, `check_network_recv`, each returning `Decision::Permit { grant_id } | Decision::Deny(reason)`. Defined at `/Users/zacharywhitley/git/wasmos/crates/wasmos-capability-authority/src/authority/handle.rs:911-1034`. The grant capability ids are the three string constants `wasmos:host-network/{connect,send,recv}` at `crates/wasmos-capability-authority/src/authority/mod.rs:173-190`; grant constraints `identity-pattern` + `protocol` are keyed at `mod.rs:202,210`.

- **`wasmos_authority_model::NetworkGrant`** — read-model row with `{ display, host_match, ports: Vec<u16>, granted_by: Vec<Layer> }`. This is the **Inspector read model only** (no runtime enforcement). `/Users/zacharywhitley/git/wasmos/crates/wasmos-authority-model/src/lib.rs:213-221`.

## How a host-side capability acquires an authorized connection

Step-by-step, in the sync-bridge shape used by every wasmtime-hosted embedder today (`wdp-runtime-wasmos`, `-wasmos-linked` CLIs — see `/Users/zacharywhitley/git/wasmos/crates/wasmos-host-network/src/transport_registry.rs:24-31`):

1. **At boot**, the embedder constructs a `TransportRegistry` and registers providers in match order: typically `IrohTransportProvider` first, `HttpTunnelTransportProvider` second. Example at `/Users/zacharywhitley/git/wasmos/crates/wasmos-transport-iroh/examples/end_to_end.rs:67-209`.

2. Wraps the registry with `TransportRegistryBackend::new(registry)` and installs it on the wasmtime `HostImports` via `wasmos_host_network::install_matching(imports, &component, backend)` (`crates/wasmos-host-network/src/abstraction.rs:85-102`), which registers only when the guest imports `wasmos:host/network@0.1.0`.

3. Attaches an `HostNetworkCtx { registry, authority: Some(Arc<CapabilityAuthority>), audit: Some(Arc<dyn AuditSink>) }` to `HostState` via `with_host_network` (`wasmos/src/host_network.rs:161-203`). Without `authority`, the connect gate is **permissive** — explicit by design to match the S7 pre-flip default.

4. **At call time**, a guest calls `wasmos:host/network.connect(peer, protocol)`. The host impl at `wasmos/src/host_network.rs:297-338` derives the calling principal from the ambient `InvocationScope` (ADR-0018), then calls `authority.check_network_connect(&principal, &peer, &protocol)`. `Decision::Deny` returns `NetworkError::Unauthorized` and emits a `network.connect.denied` audit; `Decision::Permit` falls through to the dial.

5. The handler calls `registry.dial(peer, protocol).await` — the first `TransportProvider` that claims the identity returns `BoxConnection`. For TCP+TLS today the only shipped provider is `HttpTunnelTransportProvider` (`crates/wasmos-transport-http-tunnel/src/lib.rs:30-69`), which only claims `ws://` / `wss://` URL identities (TCP+TLS underneath, but the identity has to be a WebSocket URL).

6. The handler wraps the dialed `BoxConnection` in a `HostNetworkConnection` carrying `(peer, protocol, principal, authority, audit)` and hands it to the guest as a WIT `connection` resource.

7. Subsequent `.send(bytes)` / `.recv()` on the connection resource each invoke `CapabilityAuthority::check_network_send` / `check_network_recv` on first use, cache the decision on the resource, and reuse it for the connection's lifetime (`wasmos/src/host_network.rs:40-50`).

**TCP vs TLS vs HTTPS:**
- **Plain TCP** — not a shipped provider. Would be a new `TcpTransportProvider` implementing `TransportProvider` for identities like `tcp://imap.gmail.com:993`.
- **TCP+TLS** — not a shipped provider. The WSS path in `wasmos-transport-http-tunnel` uses `tokio_tungstenite::connect_async` which runs TLS under the hood, but the identity must be a WebSocket URL. For bare IMAP-over-TLS this must be added.
- **HTTPS** — exposed at the WIT level by `wasmos:host/http` (buffered) at `wit/deps/wasmos-host/http.wit:22-51` and `wasmos:host/http-streaming` at `wit/deps/wasmos-host/http-streaming.wit:50-84`. Each host (wasmtime/WAMR/JS/JVM) ships its own thin wrapper over `reqwest` / `fetch()` / `java.net.http.HttpClient`. A **host-side Rust** capability has no equivalent dial-for-HTTPS seam today; it would either (a) reach for `reqwest` directly (bypassing the substrate — not what the directive allows), or (b) go through `TransportRegistry` with an HTTP-shaped provider that does not exist yet.

**Async / sync / runtime:** The underlying trait is `async` (`Pin<Box<dyn Future<...> + Send>>`). The sync bridge (`TransportRegistryBackend` at `crates/wasmos-host-network/src/transport_registry.rs:66-89`) requires a `multi_thread` tokio runtime and uses `block_in_place` + `Handle::current().block_on`. Embedders on `current_thread` tokio or no tokio at all must build their own backend.

## Credential model

**Two parallel, unwired substrates** — neither one is plumbed into the network path today.

- **`wasmos-credentials`** at `/Users/zacharywhitley/git/wasmos/identity-wasm/wasmos-credentials/src/lib.rs` is **signing-only**: `CredentialProvider::open(reference) -> CredentialHandle` (`lib.rs:326-338`), handle methods are `sign`, `public_key`, `attest` (`lib.rs:247-265`). Reference schemes today: `memory:`, `file:`. Hardware schemes (`pkcs11:`, `tpm:`, `keystore:`) have adapter stubs in sibling crates (`wasmos-credentials-keyring`, `-pkcs11`, `-tpm`). This substrate **cannot** hold an IMAP app password or an SMTP SASL PLAIN credential — the `CredentialHandleInner` trait has no "give me the bytes" method, by design (`lib.rs:267-274`: "never exposes the raw private material").

- **`wasmos-tokens`** at `/Users/zacharywhitley/git/wasmos/identity-wasm/wasmos-tokens/src/lib.rs` is the **OAuth2 substrate**: `AccessToken` wraps the bearer value in `SecretString` (`lib.rs:72-88`), `TokenCache` enforces skew-safe validity (`lib.rs:17-28`), `ClientCredentialsProvider` / `RefreshingProvider` / `TokenExchangeProvider` acquire + refresh tokens, and `credential_store::CredentialStore` persists `PersistedCredential` records (`identity-wasm/wasmos-tokens/src/credential_store.rs:1-100`). Durable adapters: `MemoryStore` (default, ephemeral), and per the credential-store doc, `wasmos-credentials-keyring` wraps the OS secret facility (`credential_store.rs:15-23`).

- **`wasmos-cli-login`** (`identity-wasm/wasmos-cli-login/src/flow.rs:1-60`) is the Authorization-Code+PKCE loopback flow that lands a `PersistedCredential` into a `CredentialStore`. Public clients only; browser-side authorization-code is a separate follow-on.

**Refresh** is in the OAuth substrate (`RefreshingProvider` at `wasmos-tokens/src/lib.rs:32-38`); refresh-token rotation (RFC 6749 §6) is supported. **Nothing wires refresh into a live connection today** — the connection has no awareness of the token's lifecycle.

**Injection into a connection:** not automated. A capability that has both a `CredentialStore` lookup and a `Connection` must manually (a) acquire an `AccessToken`, (b) format the bearer header or SASL XOAUTH2 blob, (c) write it to the connection. No helper, no decorator, no interceptor exists in the substrate.

**Revocation:** `CredentialStore` has no `revoke`; token revocation is the `wasmos-tokens::ClientCredentialsProvider`'s `revoke` RFC 7009 call (not persisted as substrate state). Grant revocation (`CapabilityAuthority::revoke`) propagates to new connections only — see §Revocation below.

**Owner:** `wasmos-credentials-keyring` owns the OS vault wrapper; `wasmos-tokens::credential_store` owns the OAuth abstraction. No single "vault" service; each embedder composes.

## WIT exposure

A guest sees the byte-stream abstraction, never credentials:

- **`wasmos:host/network@0.1.0`** (`/Users/zacharywhitley/git/wasmos/wit/deps/wasmos-host/network.wit:1-96`) — `connect(identity, protocol) -> connection`; `connection.{send, recv, close}`. `identity` is an ADR-0012 cap-string; `protocol` is an opaque guest/peer-agreed label. Errors: `unresolved | unauthorized | transport(string) | closed` (`network.wit:50-66`).

- **`wasmos:host/http@0.1.0`** (`wit/deps/wasmos-host/http.wit:22-51`) — one-shot `fetch(request) -> response`, buffered bodies.

- **`wasmos:host/http-streaming@0.1.0`** (`wit/deps/wasmos-host/http-streaming.wit:50-84`) — `fetch(streaming-request, body: stream<u8>) -> result<streaming-response, error>`. Response body is `stream<u8>`.

- **`wasmos:host/websocket@0.1.0`** (`wit/deps/wasmos-host/websocket.wit:21-56`) — `connection.open(url, subprotocols, headers) -> result<connection, error>`, frame-based `send` / `recv`.

- **`host:caps@0.1.0`** (`wit/deps/caps/caps.wit:23-36`) — guest introspection of cap names granted.

- **`host:grants@0.1.0`** (`wit/deps/grants/grants.wit:30-103`) — guest introspection of structured per-interface `effective-grant` records (operations, typed constraints, expiry, provenance). **Read-only introspection**; a guest cannot request a connection through this interface — it only tells the guest what grants are in scope.

A guest never sees a credential record, an OAuth token, or any secret bytes. Credential handling is exclusively **host-side**; what a guest gets is a cap-string identity it hands back to `connect` or an HTTP request shape — the host decorates with auth before dialling.

**Browser-primitives** (`wit/browser-primitives/fetch.wit`) and **native-primitives** (`wit/native-primitives/fetch.wit`) are separate low-level HTTP primitives below wasi-http — not part of the wasmos-host surface.

## Reference consumers

- **`wasmos-transport-iroh`** — `TransportProvider` over iroh QUIC. Native: `/Users/zacharywhitley/git/wasmos/crates/wasmos-transport-iroh/src/native.rs:119-124`. Wasm (browser): `/Users/zacharywhitley/git/wasmos/crates/wasmos-transport-iroh/src/wasm.rs:138-143`. End-to-end wasmtime+HostState example at `crates/wasmos-transport-iroh/examples/end_to_end.rs:67-209`.

- **`wasmos-transport-http-tunnel`** — WSS fallback `TransportProvider`. `/Users/zacharywhitley/git/wasmos/crates/wasmos-transport-http-tunnel/src/lib.rs:30-69`. Hermetic loopback echo test at `crates/wasmos-transport-http-tunnel/tests/roundtrip.rs:37`.

- **`wasmos-transport-zenoh`** — zenoh key-expression `TransportProvider` at `/Users/zacharywhitley/git/wasmos/crates/wasmos-transport-zenoh/src/lib.rs:208-213`.

- **`s3-wasm`** (`/Users/zacharywhitley/git/wasmos/s3-wasm/`) — does **not** consume the authorized-connection substrate. It takes a `credentials` record via WIT (`s3-wasm/wit/s3-types.wit:24-29`) directly from the caller — not a reference model for email.

- **`identity-wasm` / `wasmos-cli-login`** — reference OAuth2 Auth-Code+PKCE consumer that lands a `PersistedCredential` into a `CredentialStore` (`identity-wasm/wasmos-cli-login/src/flow.rs:28-37`). This is the closest existing shape to the Gmail/Graph token-acquisition flow email will need.

## Gaps for email

- **No bare TCP+TLS provider for outbound origins.** IMAP (`imaps://imap.gmail.com:993`), SMTP submission (`smtps://smtp.gmail.com:465` or STARTTLS on `:587`) require a provider that dials TCP and does a TLS handshake against a user-named origin. The HTTP-tunnel provider at `crates/wasmos-transport-http-tunnel/src/lib.rs:30-69` claims only `ws://`/`wss://`. **Adaptation: new crate `wasmos-transport-tls` implementing `TransportProvider` for a `tls://<host>:<port>` URI scheme.** Reuses `TransportRegistry`, `CapabilityAuthority::check_network_connect` gate, and audit path unchanged.

- **No `AuthorizedHttpsClient` host-side Rust seam.** `wasmos:host/http` is a **guest-facing** WIT primitive. A host-side Rust capability (the email adapter proper) that wants to call Gmail REST / Graph HTTP / JMAP needs a trait that (a) accepts a token source (`wasmos_tokens::AccessToken` provider), (b) dials through the same authority-gated path as `wasmos:host/network`, (c) auto-refreshes on `401`. **Adaptation: new substrate crate `wasmos-authorized-https` combining `wasmos-tokens::RefreshingProvider` + an HTTPS provider.** Explicit substrate gap.

- **No OAuth-refresh-to-connection binding.** `wasmos-tokens` can refresh (`RefreshingProvider` at `wasmos-tokens/src/lib.rs:32-38`), but nothing writes the new bearer into a live IMAP/SMTP SASL exchange or an in-flight HTTP client's header. **Adaptation: email adapter owns the glue, but a reusable `TokenSource → AuthorizedHttpsClient::with_token_source` decorator pattern belongs in the substrate** so later consumers (JMAP, CalDAV) do not re-invent it.

- **No `Account` / connection-group concept.** Grants are keyed by `(principal, capability, identity-pattern, protocol)` (`crates/wasmos-capability-authority/src/authority/mod.rs:200-210`); there is no object grouping "all grants + all credentials + all transports for `alice@gmail.com`." Email will need this to let a user say "disconnect this account" and have IMAP IDLE + SMTP submission + Gmail REST sessions all tear down together. **Adaptation: email-owned `EmailAccount` aggregate that holds (a) the grant ids it depends on, (b) the `StoreKey` of its `PersistedCredential`, (c) live connection handles.** Explicit substrate gap; probably stays email-local for now, but the `wasmos_authority_model::NetworkGrant` read-model at `crates/wasmos-authority-model/src/lib.rs:213-221` should grow a parallel `AccountGrant` or similar when a second consumer appears.

- **No mid-connection revocation.** `wasmos/src/host_network.rs:46-50` documents the "revoke takes effect on next connect" tradeoff explicitly. Email's IMAP IDLE connections are long-lived (default 29 min, often held open hours). When a user revokes an account's grant, in-flight IDLE must tear down. **Adaptation: extend `HostNetworkConnection` with a weak subscription to the authority's revocation stream, or add a `CapabilityAuthority::subscribe_revocations(grant_id)` seam.** Substrate change. The cache at `host_network.rs:234-291` would need to invalidate on revoke rather than cache-until-close.

- **No SMTP recipient-level result shape.** SMTP submission returns per-recipient responses (`MAIL FROM`/`RCPT TO` codes, 5xx vs 4xx, enhanced status codes). The `Connection` trait at `crates/wasmos-transport-trait/src/lib.rs:85-105` is a pure byte-stream — no structured result. **Adaptation: email-local SMTP state machine on top of the byte-stream connection.** This is the normal application-layer expectation of the substrate; not a substrate gap.

- **No long-lived IDLE lifecycle hooks.** Nothing in the substrate signals "I expect this connection open for hours; wake me on network state change / sleep / resume / link change." **Adaptation: likely out of scope for E0; document as a follow-on for the email runtime.**

- **No browser-lane `wasmos:host/network`.** ADR-0025 S5 (browser lane) is marked pending in the ADR status line. `wasmos-transport-iroh/src/wasm.rs:138-143` ships a browser-targeted provider but the host-side `wasmos-host-network` crate is native-only (`Send + 'static` bounds at `crates/wasmos-host-network/src/lib.rs:109`). **Adaptation: email-in-browser is not viable on the substrate today; defer or add a parallel `wasmos-host-network-browser` crate.** Substrate gap.

- **JMAP/CalDAV long-poll + push over WebSocket.** `wasmos:host/websocket` exists (`wit/deps/wasmos-host/websocket.wit:21-56`) but is guest-facing; a host-side Rust capability has no authorized-WebSocket client seam. Same gap shape as the HTTPS one.

## Open questions

- Is the "second copy" of `host_network.rs` at `/Users/zacharywhitley/git/wasmos/src/host_network.rs` (identical 1140 lines) an active duplicate or a stale extraction? Email bootstrap wiring must know which path is canonical. The `src/` copy also appears at `/Users/zacharywhitley/git/wasmos/wasmos/src/host_network.rs`; the crate paths referenced elsewhere (`wasmos_runtime::host_network`) suggest the `wasmos/src/` copy is the live one but I did not verify the `Cargo.toml` wiring.

- What is the intended **host-side** entry point for a capability that wants to make an HTTPS call? Every `wasmos:host/http*` primitive is a **guest import**; there is no analogue to `TransportRegistry::dial` for HTTP that a host-side Rust crate calls. If email's Gmail-API adapter is itself a guest component, this is non-issue (it imports `wasmos:host/http-streaming`). If it is host-side Rust, substrate work is required. The directive is ambiguous on this point.

- Where should OAuth tokens for IMAP/SMTP SASL XOAUTH2 live — in `wasmos-tokens::CredentialStore` (same persistence as Gmail REST) or a new email-specific vault? The former is consistent with the substrate but requires a `StoreKey` scheme that scales to per-mailbox tokens.

- Is `CAP_NETWORK_SEND` / `CAP_NETWORK_RECV` the right granularity for a protocol like IMAP where thousands of commands flow over one connection, or does email need a coarser `wasmos:email/imap-session` capability? The per-op cache at `wasmos/src/host_network.rs:231-243` already makes this cheap, so the finer grain is probably fine — but confirm with the authority team.

- The `grants-introspect.wit` surface (`wit/deps/wasmos-host/grants-introspect.wit`) was not read in this pass. It may expose host-side (not guest-side) grant introspection suitable for an `EmailAccount` aggregate to self-report.

- `host:grants::effective-grant.provenance` is "admission-system-specific opaque CBOR" (`wit/deps/grants/grants.wit:73-83`). When FortuneCookie is the admission system, does the provenance carry a "which account" discriminator the substrate can key on, or will email need to add one?
