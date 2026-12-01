# Risk Register

Copied verbatim from directive §32, with a status column that evolves across
the campaign. At E0 every risk's status is `open` — no mitigation has yet
shipped.

| ID | Risk | Severity | Mitigation | Status |
|---|---|---|---|---|
| R01 | IMAP semantic complexity | High | UID-based model, provider fixtures, independent server tests (E4) | open |
| R02 | Provider-specific leakage into canonical model | High | Adapter contracts + common conformance suite (E1, E4) | open |
| R03 | Duplicate outbound email | High | Durable outbox + explicit unknown outcomes (E6) | open |
| R04 | MIME security vulnerabilities | High | Mature libraries, resource limits, fuzzing (E1, E9) | open |
| R05 | Credential exposure | High | Exclusive authorized-connections integration (E0, E3) | open |
| R06 | Cross-account data leakage | High | Scoped resources, queries, blobs, events (E3, E5) | open |
| R07 | Synchronization inconsistency | High | Transactional checkpoints + formal modeling + fault injection (E4, E9) | open |
| R08 | Blob and metadata inconsistency | High | Staged durable writes + recovery (E2) | open |
| R09 | Excessive storage growth | Medium | Materialization policies, retention, quotas (E2) | open |
| R10 | Search index inconsistency | Medium | Explicit index state + rebuild capability (E5) | open |
| R11 | Browser networking limitations | Medium | Deployment-aware authorized networking (E0 audit → E3) | open |
| R12 | Provider API changes | Medium | Isolated adapters + versioned fixtures (E7) | open |
| R13 | Dependency footprint | Medium | Dependency audit + selective features (E0) | open |
| R14 | Workspace build overhead | Medium | Consolidated modules + cached targeted builds (§30.2) | open |
| R15 | Premature generic synchronization framework | Medium | Extract abstractions only after demonstrated reuse (§28.2) | open |

## E0 substrate-gap register (confirmed by audits 01–07)

Each gap was surfaced by one or more audits; the "Severity" column reflects
how much of EMAIL-1 is blocked without the gap being filled, and the
"Resolution path" column lists the four decisions the user needs to make
at the E0 gate (see `audit/00-e0-synthesis.md`).

### Blockers for E4+ (remote providers) and E5 (events)

| ID | Gap | Severity | Audit | Resolution path |
|---|---|---|---|---|
| R0-01 | No TCP+TLS transport provider. `wasmos-transport-trait` ships `iroh` (QUIC) and `wss://` (WebSocket) only. IMAP (143/993), SMTP submission (587/465) both require bare TCP + STARTTLS or implicit TLS. | **Blocker** | 01 | (a) extend substrate / (b) parallel substrate track / (c) ship local-provider-only until it lands / (d) email-owned narrow adapter earmarked for extraction |
| R0-02 | No host-side `AuthorizedHttpsClient`. `wasmos-tokens` has OAuth2 with `RefreshingProvider` + `CredentialStore` but it is **not wired** to `wasmos:host/http*`. Gmail, Graph, and JMAP all need this. | **Blocker** | 01 | same four options |
| R0-03 | No `Account` aggregate binding grants + credentials + connections. Each piece exists in isolation. | **Blocker** | 01 | email can own this aggregate initially (ADR-012 pattern), then extract when a second capability needs it |
| R0-04 | No canonical durable event bus. Chronos is a time-triggered **scheduler**, not an event bus; audit is write-only; `wasmos:relational-projection.subscribe` is stubbed. | **Blocker** | 05 | email ships a transactional-outbox inside `wasmos-email-sync` that writes to its own `email_events` table (works per audit 03), per ADR-012 — public bus deferred |
| R0-05 | No transactional outbox pattern in substrate. | Medium | 05 | subsumed by R0-04 resolution |

### Blockers for E2 (durable local store) and E3 (capability integration)

| ID | Gap | Severity | Audit | Resolution path |
|---|---|---|---|---|
| R0-06 | Three overlapping, mutually incompatible blob abstractions (`zerofs:component/object-store@0.1.0` [non-CAS, non-streaming], `wasmos-artifact-cache` CAS [blake3/sha-256 but whole-buffer], `wasmos:blob-store@0.1.0` [Vela, non-streaming]). None meets email's needs on its own. | **Blocker** | 04 | consolidate on ZeroFS filesystem (which exports `wasi:io/streams` + `wasi:filesystem`) + add a staged-finalize + CAS layer inside `wasmos-email-store`; defer a general blob-store unification to a separate campaign |
| R0-07 | No garbage collection in any blob substrate. | Medium | 04 | email owns reference-counted sweep for its own blobs |
| R0-08 | No per-tenant blob isolation (by convention only). | Medium | 04 | email enforces account-scoped path prefixes + authorization-checked reads at the service layer |
| R0-09 | Browser lane for `wasmos:host/network` and `object-store` is deferred (per ADR-0025 S5). | Medium (deployment-restricted) | 01, 04 | §3.2 already permits "browser deployment shall not imply unrestricted TCP" — this restricts browser deployment, doesn't block server/desktop |

### Blockers for E4 (IMAP sync) specifically

| ID | Gap | Severity | Audit | Resolution path |
|---|---|---|---|---|
| R0-10 | No mid-connection revocation. Per-op cache valid-until-close. IMAP IDLE holds a socket for 29 minutes. | Medium | 01 | email closes IDLE connections proactively on grant-revocation events from the capability system; add a `watch_revocation` hook if the substrate exposes one |
| R0-11 | No long-lived connection lifecycle pattern (reconnect, backoff, auth-refresh). Chronos jobs are discrete firings. | Medium | 05 | email ships this inside `wasmos-email-sync` as a provider-shared primitive, earmarked for extraction per ADR-012 |

### Degrade-but-don't-block

| ID | Gap | Severity | Audit | Resolution path |
|---|---|---|---|---|
| R0-12 | FTS5 compiled into `libsqlite3-sys` bundled build but has zero tests, no WIT surface, no ICU tokenizer. | Low | 03 | email adds a scoped FTS5 wiring (host-side only; guests see email search WIT, not raw FTS5) and bundles an ASCII + simple Unicode tokenizer for v0.1 |
| R0-13 | No schema-migration framework. Chronos tracks `schema_version` in a meta table by hand. | Low | 03 | email does the same |
| R0-14 | Prepared statements re-prepare on each call. | Low (perf) | 03 | track for E9 perf baseline; not a correctness issue |
| R0-15 | `mail-parser` is whole-buffer. Needs ~250 LOC framing to stream large attachments. | Low (planned) | 07 | planned adaptation, ADR-005 compatible |
| R0-16 | `rustls` default provider `aws-lc-rs` breaks `wasm32-wasip2` builds. | Low | 07 | force workspace-wide `ring` provider |
| R0-17 | `jmap-client` commits to `reqwest` native connector — incompatible with authorized-HTTP. | Low | 07 | roll our own JMAP (~400 LOC over authorized HTTP) |

### Polyglot

| ID | Gap | Severity | Audit | Resolution path |
|---|---|---|---|---|
| R0-18 | Mohabi lives in an external repo (`~/git/mohabi-wasm`), not in wasmos. JS doesn't compile to a component — all WIT calls go via one `__sqlite_call_export` host-callback shim. The Starling-wasip2 rebuild (true component) is blocked. | Medium | 06 | treat Mohabi as an external dependency; polyglot SDK for JS writes against the shim protocol and ships inside wasmos |
| R0-19 | Python (Sapera CPython 3.14) and Java (Fiji JVM) are also in external repos. Java in particular cannot cross the component-model linker; every call is proxied through a WASI preopen "mailbox" on a hand-rolled line protocol. | Medium | 06 | same as R0-18; CI pins external repo revisions |
| R0-20 | No four-language shared-service polyglot test exists in the repo today. | Medium | 06 | the E8 money test (§29.9) builds it |

### Legend

- **Blocker** = EMAIL-1 cannot reach the §34 definition of done without resolving this gap. The four resolution options (user decision required) are:
  - **(a) extend substrate** — fill the gap as a dedicated substrate change inside the host repo, as part of EMAIL-1 scope
  - **(b) parallel substrate track** — pause EMAIL-1, open a sibling campaign to fill the gap, resume after
  - **(c) descope** — ship a subset (e.g., local-only + Gmail HTTP initially) that doesn't need the gap
  - **(d) email-owned narrow adapter** — build inside `wasmos-email-*`, deliberately not generalized, per ADR-012, with an explicit extraction hook for later
