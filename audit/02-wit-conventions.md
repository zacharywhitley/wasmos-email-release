# WIT Conventions — E0 Substrate Audit

## Executive summary

WasmOS WIT follows a tightly consistent set of conventions: packages
are named `wasmos:<name>@x.y.z`, each package lives at `wit/deps/<name>/`
with one `.wit` file per interface, and a package typically carries
one `types` interface plus several sibling capability/admin interfaces
and one or more worlds that mix-and-match them. Resource-typed handles
with `borrow<T>` scoping, `use`-imported shared types, and
per-interface error variants are the baseline. There is no single
canonical `wasmos:types` package yet; `tegmentum:common@0.1.0`
supplies a shared `error-category` enum but timestamps, pagination,
and retry metadata are re-defined per package. Versioning policy is
"single @0.1.0; additive evolution; breaking changes rename the
interface" — opposed to WASI's bump-on-additive pattern. Host bindgen
is a mix of `wasmtime::component::bindgen!` and the in-tree
`wasmos-runtime-bindgen`; guests use `wit_bindgen::generate!` v0.44
(Rust), `wit-js-bindgen` (JS/TS), and the emerging
`wasmos-fiji-java-codegen` (Java). The directive's proposed
`wasmos:email@0.1.0` package with many sibling interfaces fits the
house style; mismatches are concentrated in common types (timestamps)
and the lack of an existing streams/pagination import point.

## Package & versioning conventions

- Package id grammar: `wasmos:<kebab>@<semver>` on a `package …;`
  statement. Examples: `package wasmos:browser@0.1.0;`
  (`wit/browser-primitives/_package.wit:9`), `package
  wasmos:native@0.1.0;` (`wit/native-primitives/_package.wit:13`),
  `package wasmos:continuity@0.1.0;`
  (`wit/deps/wasmos-continuity/types.wit:1`), `package
  wasmos:sqlite@1.0.0;` (`wit/deps/wasmos-sqlite/sqlite.wit:20`),
  `package wasmos:chronos@0.1.0;`
  (`wit/deps/wasmos-chronos/chronos.wit:39`), `package
  wasmos:runtime@0.3.0;` (`wit/deps/wasmos-runtime/types.wit:1`),
  `package wasmos:data@1.0.0;` (`wit/deps/wasmos-data/data.wit:17`).
- Non-`wasmos:` namespaces exist for layered concerns:
  `host:wasmtime@0.10.0` (`wit/world.wit:1`), `tegmentum:common@0.1.0`
  (`wit/deps/tegmentum-common/common.wit:1`),
  `fortunecookie:admission-config@0.1.0`, `secure-log:log@0.1.0`
  (`wit/deps/wasmos-audit/audit.wit:210`).
- Package layout: one directory under `wit/deps/<namespace-pkg>/`
  with sibling `.wit` files; each sibling file repeats the package
  header (`wit/deps/wasmos-continuity/substrate.wit:1`,
  `.../freeze.wit:1`). Primary-package sets (not under deps/) use a
  `_package.wit` file that carries just the `package` declaration and
  any top-level doc comments
  (`wit/browser-primitives/_package.wit:1-9`); see `wit/README.md:3-9`
  for the wit-parser layout constraint.
- Versioning policy is spelled out in
  `wit/browser-primitives/design-decisions.md:77-100`: "single
  `@0.1.0` per interface; additive evolution; breaking changes get a
  new interface name." Rationale: WIT version resolution is strict,
  so additive bumps break composed artifacts; wasi:*'s
  `@0.2.3`/`@0.2.12`/… proliferation is explicitly the pattern they
  avoid. Observed exceptions: `wasmos:data@1.0.0`, `wasmos:sqlite@1.0.0`,
  `wasmos:sql@1.0.0`, `wasmos:runtime@0.3.0` — mature packages are
  allowed to carry a non-0.1 version, but an incompatible bump is the
  exception, not the rule.
- Proposed `wasmos:email@0.1.0`: matches naming + versioning
  conventions exactly.

## World composition

- One `.wit` package can declare multiple `world`s. See
  `wit/deps/wasmos-audit/audit.wit:209,217` (`world provider` for
  the audit-provider component, `world guest` for a consumer),
  `wit/deps/wasmos-continuity/workload.wit:21` (`world workload`) +
  `.../counter-workload.wit:23` (`world counter-workload` that
  re-declares the base wiring plus a domain export),
  `wit/deps/wasmos-sqlite/sqlite.wit:158` (`world sqlite`),
  `wit/deps/wasmos-sql/sql.wit:131` (`world sql-client`),
  `wit/deps/wasmos-chronos/chronos.wit:543` (`world chronos`).
- Worlds explicitly import/export each interface they need by fully
  qualified id. Host worlds aggregate a long list of per-feature
  interfaces (`wit/world.wit:5-50` `runtime-host` with 20+ imports
  including `wasmos:host/timers@0.1.0`, `wasmos:host/http@0.1.0`,
  `wasmos:host/http-streaming@0.1.0`, `wasmos:host/websocket@0.1.0`).
- Native vs. browser primitives are symmetric parallel packages, not
  a single composed world. `wasmos:native@0.1.0`
  (`wit/native-primitives/README.md:13-22`) is a mirror of
  `wasmos:browser@0.1.0` and a composed `.wasm` picks one at `wac
  compose` time (`wit/native-primitives/README.md:44-47`).
- A "loader" world sometimes exists purely as a bindgen aggregation
  point rather than a portable contract — see
  `wit/admission-world/world.wit:15` `world fc-admission` whose
  docstring states "this world is a wasmos-side host-loader concern;
  it is NOT a portable contract."

## Resource patterns

- `resource`-typed handles with methods are the baseline, e.g.
  `wit/deps/wasmos-sqlite/sqlite.wit:62-97` (`resource database` with
  `connect: func() -> result<connection, …>`, `resource connection`
  with `execute`/`query`/`prepare`/`begin`, `resource statement`,
  `resource transaction` scoped to its connection).
- Context binding happens by returning a child resource from a parent
  method, not by threading an id — `database.connect() → connection`,
  `connection.prepare() → statement`,
  `connection.begin() → transaction`
  (`sqlite.wit:64,90,96`). Dropping the parent finalizes children
  (`sqlite.wit:99-102` statement lifetime note,
  `sqlite.wit:125-126` transaction rollback-on-drop invariant).
- `borrow<T>` is used for read/mutate without taking ownership
  (`wit/native-primitives/fetch.wit:47,53`
  `response-info: func(handle: borrow<response-handle>)`;
  `wit/browser-primitives/fetch.wit:59,66` same pattern).
- Constructors appear as resource methods or free functions; see
  `wit/deps/wasmos-sqlite/sqlite.wit:32`'s free `open: func() ->
  result<database, database-error>` ("the host constructs the
  underlying database above this interface … this free function is
  the entry point").
- Resource vs. raw-u32 handle convention is documented in
  `wit/deps/tegmentum-common/common.wit:28-37`: "prefer WIT
  `resource` for handles crossing a component-shaped boundary; use
  raw `u32` only when the consumer is a bare-core wasm module."
- Email directive's "message resource scoped to an account resource"
  is idiomatic — it mirrors sqlite's database→connection→statement
  nesting and sql's session→connection→statement chain
  (`wit/deps/wasmos-sql/sql.wit:86,111`).

## Streams, pagination, timestamps, common types

- Pinned WASI: wasi:io, wasi:clocks, wasi:filesystem, wasi:http,
  wasi:random, wasi:cli at `@0.2.12` under
  `wit/wasi-pinned/0.2.12/deps/`; the anchor world at
  `wit/wasi-pinned/0.2.12/world.wit:18-41` lists every imported
  interface, with `wasi:io/streams@0.2.12` on line 37. The `README`
  (`wit/wasi-pinned/README.md:66-73`) commits to `@0.2.12` as the
  stability bar and permits later `@0.2.x` as sibling snapshots.
- Two streaming shapes coexist. Legacy/buffered interfaces use
  per-handle chunked readers (`read-response-chunk` in
  `wit/native-primitives/fetch.wit:52-54`,
  `wit/browser-primitives/fetch.wit:65-67`) or a resource with
  `next-batch` (`wit/deps/wasmos-data/data.wit:253` on `result-set`).
  Modern interfaces use component-model `stream<T>`:
  `wit/deps/wasmos-data/data.wit:265`
  (`stream: func() -> result<stream<batch>, database-error>`) and
  `wit/deps/wasmos-runtime/http-streaming.wit:97,110-113` (streaming
  request/response bodies, `async func`). Design decision at
  `http-streaming.wit:13-35` (`stream<u8>` is required, matches
  `wasi:http@0.3` and wit-bindgen 0.60).
- Pagination convention: `record page-request { cursor:
  option<string>, limit: u32 }` + `record page-info { next-cursor:
  option<string> }` in
  `wit/deps/wasmos-chronos/chronos.wit:70-78`, used on
  `list-jobs`/`list-occurrences` (`chronos.wit:466,497`). Page
  result records wrap `items + page: page-info`
  (`chronos.wit:438-446`). This is the only reusable cursor shape in
  the repo; nothing else defines one.
- Timestamps — no shared package. Competing shapes:
  - `wit/deps/wasmos-chronos/chronos.wit:50-53` `record datetime {
    seconds: s64, nanoseconds: u32 }` (wasip3-style split).
  - `wit/deps/wasmos-data/data.wit:39-51` `timestamp-value` +
    `timestamp-tz-value` (date+time record with optional offset).
  - `wasi:clocks/wall-clock@0.2.12` from the pinned WASI tree.
- Shared types that DO exist: `tegmentum:common@0.1.0` provides
  `error-category` + `error` record
  (`wit/deps/tegmentum-common/common.wit:7-26`), re-exported by
  `wasmos:runtime/types` at
  `wit/deps/wasmos-runtime/types.wit:17`.

## Error handling convention

Three co-existing patterns; there is no single repo-wide rule:

1. **Shared classification**: `tegmentum:common/errors.error-category`
   with values `not-found`, `already-exists`, `permission-denied`,
   `invalid-argument`, `resource-exhausted`, `io`, `unsupported`,
   `internal` (`wit/deps/tegmentum-common/common.wit:8-17`). Wrapped
   into `record error { category, message }` (same file, line 22).
   Used by `wasmos:runtime/types.error` (re-export at
   `wit/deps/wasmos-runtime/types.wit:17`) and all its siblings
   (`.../http.wit:31,60`).
2. **Per-package `variant <name>-error`** with domain-specific arms:
   `scheduler-error` has 12 arms (`chronos.wit:400-414`,
   e.g. `invalid-schedule`, `conflict`, `capability-revoked`,
   `interface-hash-mismatch`), `sql-error` has 7 arms
   (`wit/deps/wasmos-sql/sql.wit:45-68`), `continuity-error` has 10
   arms (`wit/deps/wasmos-continuity/types.wit:265-294`),
   `database-error` + `error-category` enum
   (`wit/deps/wasmos-data/data.wit:174-227`, 18 categories).
3. **Record with `category` + `message` + engine-specific detail**:
   `wasmos:data/database-error` (`data.wit:174-179`) adds
   `engine-code: option<string>` and `detail: option<string>` so
   engine-specific fidelity survives for logs.

Retry convention: NO `retryable`/`retry-after-ms` field on any error
record. Retry policy lives on the *call site* (chronos
`retry-policy` + `exponential-backoff` at `chronos.wit:264-269`),
not on the error. Error categories that implicitly mean "retryable"
are `busy`, `locked`, `unavailable`, `conflict`, `cancelled`,
`timeout` (`data.wit:193-220`). Provider-vs-domain is informal:
chronos uses `invalid-*` arms for policy/input errors and
`storage-error`/`internal-error` for provider faults
(`chronos.wit:410-413`).

## Bindgen pipeline (host + guest)

- Rust host-side: both `wasmtime::component::bindgen!` and an in-tree
  `wasmos-runtime-bindgen` crate.
  - `wasmtime::component::bindgen!` is used by
    `crates/wasmos-chronos-admin-client/src/lib.rs:146`,
    `crates/wasmos-chronos-admin-client/src/provider.rs:69`,
    `crates/wasmos-image-host/src/lib.rs:31`.
  - `runtime/bindgen/` is the wasmos-native equivalent whose job is
    codegen from WIT to Rust coupled to `wasmos-runtime-api::Runtime`,
    cross-adapter by construction
    (`runtime/bindgen/Cargo.toml:6`,
    `runtime/bindgen/src/lib.rs:1-15`). Companion proc-macro at
    `runtime/bindgen-macro/src/lib.rs:1-45` exposes
    `bindgen!({ path, world })`. Slices:
    types+trait emission landed; resources at Slice 4
    (`runtime/bindgen/src/lib.rs:16-40`).
- Rust guest-side: `wit_bindgen::generate!` v0.44 pinned across all
  guests (`crates/wasmos-chronos-guest/Cargo.toml:65`,
  `crates/wasmos-chronos-guest/src/lib.rs:126-130` calls
  `generate!({ path: "wit", world: "chronos-guest-impl",
  generate_all })`).
- JavaScript/TypeScript: `wit-js-bindgen` under
  `/Users/zacharywhitley/git/wasmos/wit-js-bindgen/` (CLI
  `wit-js-bindgen <WIT_PATH> --world … --role consumer|implementer|
  runtime-guest --out <OUT_DIR>`, `wit-js-bindgen/README.md:24-45`).
  Emits `.mjs` + `.d.ts`. Three roles — Consumer (calls a wasm),
  Implementer (satisfies an import bag), Runtime-guest (drives via
  wasmos-browser runtime-guest codec). Covers resources, `future<T>`,
  `stream<T>` as `AsyncIterable<T>` (`README.md:9-21`).
- Java (Fiji): `crates/wasmos-fiji-java-codegen/` is the planned
  parallel emitter for Java bindings; the integration plan is in
  `docs/design/wasmos-fiji-integration.md:1-45` (Fiji VM exports
  `fiji:jvm/jvm@0.2.0`; wasmos capabilities are consumed via WIT).
- JS (Mohabi) refers to the SpiderMonkey-based runtime integration;
  reference monitor touchpoints appear in
  `wit/deps/wasmos-security/security.wit:9-13` ("Rust
  `AuthorizedHostCall` + Mohabi `Registry.#dispatch` reference
  monitors"). Fiji = Java/JVM, Mohabi = SpiderMonkey/JS, Sapera =
  CPython (`docs/design/wasmos-fiji-integration.md:3-5`).

## Example packages (3 representative, with how-they-look)

### `wasmos:sqlite@1.0.0` — storage capability

- File: `wit/deps/wasmos-sqlite/sqlite.wit` (160 lines, one package,
  one interface `session`, one world `sqlite`).
- One free `open: func() -> result<database, database-error>`
  (line 32).
- Resource chain: `database` → `connection` → (`statement` |
  `transaction`) (lines 62, 73, 103, 126).
- Reuses `wasmos:data/types` for values and errors (`use
  wasmos:data/types@1.0.0.{database-error, schema, value};` line 23).
- Streams query results via `wasmos:data/result-set.result-set`
  (lines 24, 84-87).
- Explicit non-goals in header comments (lines 11-15) — SQLite PRAGMA,
  WAL, extensions excluded.

### `wasmos:chronos@0.1.0` — scheduler with admin surface

- File: `wit/deps/wasmos-chronos/chronos.wit` (547 lines, one package,
  three interfaces `types` / `scheduler` / `scheduler-admin`, one
  world `chronos`). Separate `chronos-admin.wit` defines the
  downstream-provider world.
- Shared `types` interface holds datetime/duration/schedule/
  invocation-target/policies/job/occurrence/error records (lines
  45-414). Caller interfaces `use types.{…}` by name.
- Caller interface `scheduler` (line 427) has CRUD + pagination
  (`list-jobs` with `page-request`, line 465). Admin interface
  `scheduler-admin` (line 514) carries privileged ops. Both are
  exported by `world chronos` (line 543). This per-interface split is
  the pattern the email directive's "individually grantable
  interfaces" needs.
- Capability naming for grants follows ADR-0012 and is spelled
  inline: `wasmos:chronos/admin`, `wasmos:chronos/read`,
  `wasmos:chronos/dispatch@target=…` (lines 33-36, 422-425).

### `wasmos:continuity@0.1.0` — multi-interface protocol

- Directory: `wit/deps/wasmos-continuity/` (9 files, one per
  interface/world).
- `types.wit` (386 lines) is the shared vocabulary (workload-id,
  generation, envelope, continuity-error, continuity-event).
- Four guest-exported interfaces (`safe-point`, `freeze`, `restore`,
  `thaw`) and two host-imported (`substrate`, `kv`) compose into a
  base `world workload` (`workload.wit:21-30`); concrete workloads
  `include` by re-declaring and adding domain exports
  (`counter-workload.wit:23-33`).
- Documents a known WIT-codec limitation inline — host-import return
  types temporarily collapsed to `u32` codes pending wasm-cm memfull
  support (`substrate.wit:2-16`, `kv.wit:3-29`). Relevant if email
  services need rich result types on host imports.

## Gaps / conflicts with the email directive's proposed WIT

1. **No shared `wasmos:types` package for timestamps/addresses.**
   Email will need either a new `wasmos:types@0.1.0`, re-use
   `wasmos:chronos/types.datetime`, re-use
   `wasmos:data/types.timestamp-value`, or import
   `wasi:clocks/wall-clock@0.2.12`. Each existing option has drawbacks
   (chronos is a scheduler-owned package; data is tabular; wasi:clocks
   pins the whole WASI version). Decide up front — once addresses or
   timestamps are defined in-package, extraction later is a breaking
   rename.
2. **Error shape drift risk.** Email must decide between the
   `tegmentum:common/errors.{error-category, error}` shape (used by
   wasmos:runtime) and a per-package `variant email-error { … }`
   (used by chronos/sql/continuity/data). The directive's
   `retryable` + `retry-after-ms` fields do NOT exist on any current
   error record; they would be new conventions. Options: add them to
   the per-package variant arms as payload records, or extend
   `tegmentum:common/error` (which requires coordination with that
   package).
3. **Pagination has exactly one reference shape**
   (`wasmos:chronos/types.page-request/page-info`,
   `chronos.wit:70-78`). If email wants compatibility it should import
   that or lift the identical shape into a new shared package. The
   directive's "cursor/opaque-token" matches the existing `cursor:
   option<string>` convention verbatim.
4. **Streaming decision deferred.** Repo is mid-transition: legacy
   `next-batch` on a resource (data.result-set, sqlite), chunked
   reads via a `response-handle` resource (browser/native fetch), and
   component-model `stream<T>` (http-streaming, data.result-set's
   newer `stream()` method). Email streaming of message bodies /
   attachments should pick `stream<u8>` to match http-streaming's
   direction of travel, acknowledging a dependency on wit-bindgen
   0.60+ and `async func` on the WIT side (see
   `wit/deps/wasmos-runtime/http-streaming.wit:33-37`).
5. **Interface-granularity matches, but capability-naming grammar is
   under-specified for the email directive.** Chronos spells out
   `wasmos:chronos/admin`, `.../read`,
   `.../dispatch@target=…` (ADR-0012). Email's "individually
   grantable interfaces" will need the same treatment — one grant
   name per interface, with scope syntax.
6. **No standard "provider vs. domain error" split.** Chronos folds
   both into one variant with different arms (`chronos.wit:400-414`
   mixes `invalid-schedule` with `storage-error`/`internal-error`).
   If email wants them distinguished, it introduces new precedent.
7. **Resource construction style varies.** sqlite uses a top-level
   `open: func()`; sql uses `session.connection` as a transport-
   injected resource (`sql.wit:82-86`); chronos has no "session"
   resource at all (free functions on `scheduler`). Email's
   `account` → `message` nesting fits the sqlite style; pick that
   and stay consistent.
8. **Primitive-package split (native vs. browser) is per-substrate,
   not per-capability.** Email is a capability package, not a
   primitive; it should NOT be split into `wasmos:email-native` and
   `wasmos:email-browser`. One portable `wasmos:email@0.1.0`
   importing either `wasi:*` or `wasmos:host/*` primitives
   depending on host is correct.

## Open questions

- Should `wasmos:email` use the shared `tegmentum:common/error` or a
  package-local `variant email-error` — and where do
  `retryable` / `retry-after-ms` live on either?
- Is it acceptable to import `wasmos:chronos/types.{page-request,
  page-info}` across packages, or is there appetite to lift them
  into a `wasmos:types` or `tegmentum:common/pagination` package
  first? Chronos is the only current definition site and nothing
  else imports it as a pagination type.
- Timestamp representation: adopt `wasi:clocks/wall-clock.datetime`
  (ties email to WASI @0.2.12 pin), mirror `wasmos:chronos/datetime`
  (ties to scheduler package), or define email's own? Repo has no
  precedent for a dedicated common-time package.
- Streaming body/attachment bytes: commit to `stream<u8>` (requires
  wit-bindgen 0.60 + async-func-everywhere) or ship with a
  `next-chunk` resource today and migrate later?
- Capability-naming grammar for grantable interfaces — does email
  follow chronos's `wasmos:email/<area>` + optional
  `@folder=…`/`@account=…` scope syntax, and where is that ADR
  (ADR-0012 equivalent) recorded?
- Host vs. guest bindgen target: which of
  `wasmtime::component::bindgen!`, `wasmos-runtime-bindgen`,
  `wit-js-bindgen`, and `wasmos-fiji-java-codegen` must the email
  package be validated against in E0 before it is considered ready?
