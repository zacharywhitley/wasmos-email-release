# Persistence Substrate — E0 Audit (SQLite, FTS5, DuckDB, Arrow)

Scope: audit the *relational* persistence substrate — SQLite + FTS5
+ DuckDB + Arrow — for the WasmOS Email Services campaign. Blob
storage, event-log substrate, and the "audit log for email domain
events" question are intentionally in their own audits. Every claim
here is tied to a file:line in the wasmos repo (`/Users/zacharywhitley/git/wasmos`).

## Executive summary

The relational substrate is a Phase-5 asset that is production-shaped
for what it supports and deliberately narrow about what it does not.
Email can land on it as-is for the canonical metadata + mutation
pipeline — a single `wasmos:sqlite/session@1.0.0` service, each
guest-side account getting its own `connection` resource, transactions
as first-class WIT resources with drop-rollback — but the substrate
does not currently answer four of the email directive's needs:

1. **No cross-schema transaction primitive.** A SQLite `transaction`
   is scoped to one connection on one database; the substrate has no
   "metadata + event log commit atomically across two databases"
   story. The *same* SQLite db does give that atomicity trivially —
   see §Transactions and §Gaps.
2. **No migration framework.** Consumers (`wasmos-chronos`) run
   `CREATE TABLE IF NOT EXISTS` DDL at bootstrap and track
   `schema_version` in a meta table themselves. There is no shared
   versioned-migration primitive.
3. **FTS5 is compiled into the C library on the wasm build and
   bundled-on for the native build, but there is zero test coverage
   and no tokenizer surface from WIT.** Shape is "works at the SQL
   level, nobody has exercised it". See §FTS5 availability.
4. **No encryption at rest, no backup API.** The WIT interface
   deliberately excludes the SQLite backup / serialize APIs, and the
   underlying `sqlite-component-core` is built on vanilla
   `libsqlite3-sys` with no SQLCipher. See §Encryption / backup.

Everything else — streaming result sets, prepared statements, WAL on
native, multi-connection reader semantics, DuckDB-side analytics over
SQLite data via the `wasmos_source` table function — is in place.

## SQLite WIT interface (guest-facing)

Package: `wasmos:sqlite@1.0.0`, single interface `session`.

- Entry point `open: func() -> result<database, database-error>` at
  `/Users/zacharywhitley/git/wasmos/wit/deps/wasmos-sqlite/sqlite.wit:32`.
  Comment at `sqlite.wit:26-31` says the host constructs the
  underlying database above the interface (from config or capability);
  this free function hands the guest a handle to it. Capability-driven
  `sqlite.open(storage-capability)` variants are called out as a later
  addition, not shipped.
- Five WIT resources all live on the one interface: `database`,
  `connection`, `statement`, `transaction` (`sqlite.wit:62-152`), plus
  the `result-set` resource `use`-imported from
  `wasmos:data/result-set@1.0.0` (`sqlite.wit:23-24`).
- Resource methods:
  - `database.connect() -> result<connection, _>` (`sqlite.wit:64`).
    Multiple connect() calls MAY return distinct connections
    (`sqlite.wit:60-61`).
  - `connection.execute(sql, parameters) -> execution-result`
    (`sqlite.wit:76-79`); `connection.query(sql, parameters) ->
    result-set` streaming (`sqlite.wit:84-87`);
    `connection.prepare(sql) -> statement` (`sqlite.wit:90`);
    `connection.begin(mode) -> transaction` (`sqlite.wit:96`).
  - `statement.parameter-count`, `statement.schema`,
    `statement.execute`, `statement.query` (`sqlite.wit:105-121`). The
    schema may be `none` even for a query statement
    (`sqlite.wit:110-113`).
  - `transaction.execute`, `transaction.query`, `transaction.prepare`,
    `transaction.commit`, `transaction.rollback`
    (`sqlite.wit:127-152`). Statements prepared inside a tx finalise
    on commit/rollback (`sqlite.wit:140-143`).
- `execution-result` carries `rows-affected: u64` and
  `last-insert-id: option<s64>` (`sqlite.wit:48-53`).
- The interface deliberately excludes PRAGMA, WAL checkpointing,
  backup, serialize/deserialize, update hooks, authorizer, and the
  SQLite extension APIs — explicit at `sqlite.wit:10-14` and in the
  design at `docs/design/database-api/design.md:455-459`. Email
  cannot reach those from inside a guest.
- Guest usage example — the e2e fixture in
  `crates/wasmos-sqlite/tests/e2e/guest/src/lib.rs:12-33` opens, CRUDs
  3 rows, and drains `rs.next_batch()`; its WIT world imports both
  `wasmos:sqlite/session@1.0.0` and `wasmos:data/result-set@1.0.0`
  (`tests/e2e/guest/wit/world.wit:19-21`).

Related (not what email should pick) is `wasmos:sql@1.0.0` at
`/Users/zacharywhitley/git/wasmos/wit/deps/wasmos-sql/sql.wit:17-69`:
engine-agnostic SQL client ABI with its own error taxonomy
(`syntax`/`not-found`/`unauthorized`/`invalid-argument`/`conflict`/
`resource-exhausted`/`internal`). That is for cross-engine clients
(Postgres wire, HTTP endpoints) and routes through the
`wasmos-sql-compat` schema router — it materialises rows (no
streaming) and currently refuses `prepare` with `internal`
(`crates/wasmos-sql-compat/src/host.rs:12-20`). Email does not want
that layer.

## Host-side SQLite access

Host code reaches the substrate through the native Rust API, not the
WIT guest interface. Primary types in
`/Users/zacharywhitley/git/wasmos/crates/wasmos-sqlite/src/lib.rs`:

- `SqliteConfig { source: SqliteSource }` with `InMemory` or
  `File(PathBuf)` (`lib.rs:84-120`). No capability-driven
  construction surface in the Rust API either.
- `SqliteBackend::open(&SqliteConfig)` (`lib.rs:172-178`) opens a
  single `sqlite_component_core::Connection` behind an
  `Arc<Mutex<Connection>>` (`lib.rs:165-168`). `OpenFlags::DEFAULT`
  (`lib.rs:628`) is the only path; there is no read-only or
  `OPEN_CREATE`-off variant surfaced.
- Host-facing methods on the backend: `execute`, `query`, and
  `begin_transaction(TransactionMode)` returning a
  `Transaction<'_>` (`lib.rs:310-322`). The Rust `Transaction` holds
  a `MutexGuard` over the backend's single connection, so it is
  `!Send` / `!Sync` (`lib.rs:362-374`, verified by a compile-time
  `assert_not_send::<Transaction<'_>>()` at `lib.rs:1224-1225`).
- `SqliteService::open(&SqliteConfig)` (`lib.rs:561-563`) is the
  one-liner a host uses to register with a `ServiceRegistry`; it
  implements `wasmos_runtime_api::Service` (`lib.rs:584-614`) and
  binds under *two* interface names —
  `wasmos:sqlite/session@1.0.0` *and*
  `wasmos:data/result-set@1.0.0` (`lib.rs:586-589`).

What this means for email: an email service running as a host-side
capability has two shapes available.

1. **Shared with guests.** Register one `SqliteService` on the
   `ExecutionContext`; both the email host and any guest component see
   the same backend. The guest reaches it via WIT; the host reads the
   backend handle through `SqliteService::backend()` (`lib.rs:567-569`).
2. **Host-only.** Open a `SqliteBackend` directly and never register
   it as a service. The host has the full Rust API (including the
   Rust-level `Transaction`) and nothing else can see the database.

Either way, the host's open path is the same — `OpenFlags::DEFAULT`
to a filesystem path. There is no host-only "attach another database
file" surface and no second preopened-path convention.

The two e2e tests (`tests/e2e_wasm.rs:40-115` and
`tests/e2e_wasm_authorized.rs:143-181`) show the full wiring: a
`SelectedRuntime`, a `ServiceRegistry` holding `SqliteService`, an
`ExecutionContext::with_services(&registry)`, and `instantiate`. A
host-side capability can additionally install a `CapabilityPolicy`
decorator over the SQLite interface via
`ExecutionContext::with_authority(SQLITE_IFACE, Arc::new(policy))`
(`tests/e2e_wasm_authorized.rs:159-162`) — useful for email if the
account-level principal needs to filter by a JWT claim before the SQL
runs.

## Transactions & prepared statements

Transactions are first-class WIT resources; this is the single most
important property email will lean on.

- `connection.begin(mode: transaction-mode)` returns a `transaction`
  resource (`sqlite.wit:96`). Mode enum is `deferred` / `immediate` /
  `exclusive` (`sqlite.wit:38-42`) with begin SQL mapped at
  `crates/wasmos-sqlite/src/lib.rs:346-354`.
- Commit consumes the resource on success
  (`sqlite.wit:145-148`); rollback likewise (`sqlite.wit:150-151`).
- **Drop-rollback invariant.** Dropping the resource without
  committing rolls back. The design marks this invariant explicit at
  `design.md:449`; the Rust `Transaction::drop` honours it
  (`lib.rs:490-506`); the WIT host's
  `SqliteHost::remove_transaction` matches it
  (`crates/wasmos-sqlite/src/host.rs:442-465`). Tested at
  `lib.rs:1156-1179` (commit-then-visible and drop-rolls-back).
- Prepared statements are `connection.prepare(sql) -> statement`
  resources (`sqlite.wit:90`, `sqlite.wit:103-121`).
  `transaction.prepare` statements are scoped to the transaction and
  finalise on commit/rollback (`sqlite.wit:140-143`). Implementation
  caveat for email planners: the WIT host re-prepares the SQL on each
  `statement.execute` / `statement.query` call
  (`host.rs:46-48`: "Re-prepared on each execute/query call; Slice B
  tradeoff"). The compile step is not amortised across calls yet, so
  prepared statements are a convenience for parameter arity +
  column-schema introspection, not a hot-path perf win.
- `connection.begin` is the whole transaction surface. There are no
  savepoint / nested-transaction primitives on WIT (the Rust test
  `tests/batch_executor.rs` uses `SAVEPOINT` directly against a
  rusqlite connection, but the WIT interface does not expose it —
  `lib.rs:344-354` only maps the three BEGIN modes).

### Email's transactional outbox (Q4)

Required pattern: "metadata + events commit atomically". Shape:

- If the domain events table lives *in the same SQLite database* as
  the metadata tables, a single `transaction` resource covers both
  (confirmed by design §22 / `design.md:437-451` — transactions are
  per-connection; a connection owns all tables on its database). This
  is the standard transactional-outbox recipe and it works today
  without changes to the substrate.
- If email wants events to go to a *separate* durable journal (e.g.
  `wasmos-audit-secure-log`, which is a *different* SQLite database
  behind the `SecureLogBackend` trait —
  `crates/wasmos-audit-secure-log/src/lib.rs:32-41`), there is **no**
  two-database atomic commit primitive. The substrate exposes no
  `ATTACH DATABASE` on WIT (and ATTACH would not help across process
  boundaries); the `secure-log` crate's connection is held inside its
  own `Mutex` behind the audit trait. Email would need either (a) keep
  both in the same SQLite file and use one transaction, or (b)
  implement the outbox at the application level (write an outbox row
  in the same tx as the metadata, drain it to the external sink on a
  separate pass, which is the classic pattern anyway).

### Transaction / statement lifecycle in the WIT host

Documented in `crates/wasmos-sqlite/src/host.rs:1-60`:

- Per-instance maps keyed by u32 reps for every resource type
  (`host.rs:36-53`).
- Dropping a connection cascades: every outstanding statement,
  transaction, and result-set opened through it is destroyed
  (`host.rs:466-486`, design §7 at `design.md:220-224`). Email guests
  do not need to track statement handles across connection drops.

## Migrations

**There is no shared migration framework.** The substrate exposes DDL
through `connection.execute`/`transaction.execute` and nothing else.

What current consumers do:

- `wasmos-chronos` bootstraps with a single `SCHEMA_V1` constant of
  `CREATE TABLE IF NOT EXISTS` statements
  (`crates/wasmos-chronos/src/store_sqlite/schema.rs:13-50`).
  `SqliteStore::finish_open` runs it on every open
  (`crates/wasmos-chronos/src/store_sqlite/store.rs:46-60`). The
  schema version is tracked by writing
  `INSERT OR IGNORE INTO chronos_meta(key, value) VALUES
  ('schema_version', '1')` at bootstrap
  (`store_sqlite/schema.rs:92`, mirrored in
  `store_sqlite_wit.rs:142`). No forward-migration machinery exists —
  the comment at `chronos/src/types.rs:59` notes the type is "stable
  — do not change without a migration story".
- The design document explicitly lists "database migration framework"
  as an **explicit non-goal** for v1
  (`docs/design/database-api/design.md:664`).

What this means for email: email will have to implement its own
`PRAGMA user_version` (or email-meta-table) based migration and run
its DDL in a bootstrap step. There is no cross-crate "register this
schema with the sqlite service and it will apply migrations" hook.

## FTS5 availability

**Compiled in, SQL-level functional, zero tests, zero WIT surface.**

- The SQLite backing is `sqlite-component-core` from
  `https://github.com/tegmentum/sqlite-wasm.git` tag `v0.1.0`
  (`crates/wasmos-sqlite/Cargo.toml:28`), which depends on
  `libsqlite3-sys = { version = "0.38", features = ["bundled"] }`
  (`~/.cargo/git/checkouts/sqlite-wasm-6909371b9e693b0f/44e71fe/core/Cargo.toml:23`).
  `libsqlite3-sys`'s `bundled` compile ships FTS5 on by default (plus
  JSON1, RTREE, and GEOPOLY per the wasm-target config template's
  commentary at
  `sqlite-wasm-6909371b9e693b0f/44e71fe/.cargo/config.toml.template:22-26`
  which reads "The bundled flag set covers FTS5 + RTREE + JSON1 + a
  few others").
- For wasm-target builds the same repo adds a `LIBSQLITE3_FLAGS`
  override listing GEOPOLY/DBSTAT_VTAB/STMTVTAB/BYTECODE_VTAB/SESSION
  /PREUPDATE_HOOK/DESERIALIZE (`config.toml.template:59`) — FTS5 is
  *not* in that list because it's already on by default.
- Dedicated FTS5 pieces live under `sqlink/` but are for a different
  build path (the WASM-component dispatch runtime, not
  `wasmos-sqlite`): `sqlink/extensions/fts5/fts5_ext.c:1-150`,
  `sqlink/extensions/sqlite-utils-fts/Cargo.toml:6`,
  `sqlink/wit/wasm-slots.wit:12`. These are not reached by
  `wasmos-sqlite`'s dispatch; `wasmos-sqlite` talks straight to
  bundled `libsqlite3-sys`.
- No reference to FTS5 anywhere in `crates/wasmos-sqlite/` or
  `wit/deps/wasmos-sqlite/` — the grep from the directive comes back
  with only incidental matches (`fts5`/`full text` on unrelated
  paths). Zero tests exercise an `fts5` virtual table.
- Tokenizer story: no custom tokenizer is registered. Available
  tokenizers are whatever `libsqlite3-sys`'s bundled SQLite ships —
  `unicode61` (default) and `porter`/`ascii`. The ICU tokenizer is
  **not** compiled in (no `SQLITE_ENABLE_ICU` in the native build
  path, and no ICU dependency in the Cargo manifest for
  `sqlite-component-core`).
- There is a `stemmer` extension crate at
  `sqlink/extensions/stemmer/Cargo.toml:7` (docstring: "FTS5 /
  text-search rankings can normalize tokens"), but it is for the
  sqlink dispatch runtime, not reachable from `wasmos:sqlite/session`.

Bottom line for email's local FTS: the SQL `CREATE VIRTUAL TABLE
messages_fts USING fts5(...)` will compile and run against the shared
backend; email owns the schema and the tokenizer choice at the SQL
level; the substrate adds no first-class conformance tests, so email
will own the FTS5 regression suite too.

## Concurrency & WAL

- **WAL is a native-only optimisation and must be enabled by the
  host.** The WIT interface does not expose a PRAGMA path
  (`sqlite.wit:10-14`). Example of a host that opts in:
  `crates/wasmos-chronos/src/store_sqlite/store.rs:46-55` — it runs
  `PRAGMA journal_mode=WAL;` in `finish_open` for file-backed stores,
  skips it on in-memory, and the comment at `store.rs:49-52` notes
  "Best-effort: not all VFSes support WAL (memvfs doesn't). A failure
  here just falls back to rollback-journal mode." Chronos also sets a
  5-second busy timeout (`store.rs:48`) and `PRAGMA foreign_keys=ON`
  (`store.rs:54`). Email will need to run the same three PRAGMAs on
  open — the substrate does not do it for you.
- On wasm (`wasm32-wasip2`) the SQLite VFS is `memvfs` /
  `vfs_wasi.c` from the sqlite-wasm repo
  (`sqlite-wasm/44e71fe/core/build.rs:14-50`). The chronos comment
  (`store.rs:31`) says WAL is "skipped on wasm32-wasip2 where memvfs
  lacks WAL". For email running as a host-side capability on native,
  this is not a constraint.
- **Multiple connections.** `database.connect()` is explicitly
  allowed to return distinct connections (`sqlite.wit:60-61`), and
  the WIT host's implementation opens a fresh
  `sqlite_component_core::Connection` on every call
  (`crates/wasmos-sqlite/src/host.rs:505-535`). SQLite + WAL gives
  you readers-concurrent-with-one-writer semantics across those
  connections.
- **But: the backend's own Rust-facing `execute` / `query` /
  `begin_transaction` all share a single `Arc<Mutex<Connection>>`**
  (`lib.rs:165-168`, 201, 237, 314). Host-side callers that want
  reader/writer concurrency must open fresh connections through
  `SqliteBackend::open_fresh_connection` (`lib.rs:191-193`) and
  manage their own `Mutex`es, or route through the WIT host which
  does give per-rep connections.
- **Streaming is thread-per-query.** `connection.query` spawns an
  OS thread that owns the connection mutex for the query's lifetime
  (`host.rs:1242-1383`); the batch size is fixed at 1024 rows
  (`host.rs:79`) with a 1-slot sync channel. The contract is
  "consume-before-interleave": a guest cannot run a second statement
  on the same connection while a result-set is still draining
  (`host.rs:1246-1254`). Email must either fully drain each
  result-set before the next call on the same connection, or hold
  one connection per concurrent cursor.
- **`sqlite_component_core::Connection` is `Send + !Sync`**
  (noted in `crates/wasmos-chronos/src/store_sqlite/mod.rs:40`). The
  wasm build is further configured as `THREADSAFE=0` in the
  sqlite-wasm config template (`config.toml.template:59`) — fine
  here because wasm tasks are single-threaded; on native the mutex
  does the work.

## Query budgets / resource limits

- **None at the substrate level.** No grep hit for "budget" /
  "row_limit" / "resource-exhausted" in `crates/wasmos-sqlite/`. The
  WIT error taxonomy in `wasmos:data/types` has no
  `ResourceExhausted` category reached by this crate's error mapper
  (`crates/wasmos-sqlite/src/lib.rs:646-692`). Cancellation surfaces
  only as `SQLITE_INTERRUPT` / `SQLITE_ABORT` mapping to
  `ErrorCategory::Cancelled` (`lib.rs:680`), with no WIT method to
  trigger the interrupt from outside.
- The streaming worker thread cannot be cancelled from a guest
  (`host.rs:1256-1260` — "In-flight cancellation needs plumbing
  through the streaming worker + wasmtime store, which isn't cheap";
  the compat layer explicitly says "`cancel` is a no-op"
  `crates/wasmos-sql-compat/src/host.rs:15-20`).
- The `wasmos:sql/session` compatibility ABI has a
  `resource-exhausted` error variant
  (`wit/deps/wasmos-sql/sql.wit:63-64`), but nothing in
  `wasmos-sqlite` or `wasmos-sql-compat` maps to it.
- Authority / capability policies can intercept and deny per-call at
  the HostCall boundary (`tests/e2e_wasm_authorized.rs:42-122`). This
  is the only place email can enforce "this account cannot write" or
  "no SELECT without a WHERE clause" kinds of caps — and it operates
  on argument strings, not query cost.

## DuckDB & Arrow roles

- `wasmos:duckdb@1.0.0` is a *peer* of `wasmos:sqlite`, not a client
  of it (`docs/design/database-api/design.md:463-491`,
  `wit/deps/wasmos-duckdb/duckdb.wit:17-20`). Same resource shape
  plus a DuckDB-specific `connection.create-appender` for bulk-load
  (`duckdb.wit:85-94`).
- `DuckdbBackend` has the same Rust shape as `SqliteBackend`
  (`crates/wasmos-duckdb/src/lib.rs:174-201`). `DuckdbService`
  registers under `wasmos:duckdb/session@1.0.0` and the shared
  `wasmos:data/result-set@1.0.0` (same cross-backend router caveat
  as SQLite — `lib.rs:17-20`).
- **Can DuckDB query SQLite tables directly?** No DuckDB extension
  manager is available (explicit non-goal,
  `design.md:664`), and nothing in
  `/Users/zacharywhitley/git/wasmos/crates/wasmos-duckdb/` registers
  the `sqlite_scanner` extension or runs
  `ATTACH 'path.db' AS s (TYPE sqlite)`. DuckDB cannot read the
  SQLite file directly.
- **What DuckDB can do** is read a `wasmos:data`-shaped `TabularSource`
  that email provides, via the `wasmos_source` table function
  registered at connection setup
  (`crates/wasmos-duckdb/src/tabular_source.rs:1-45`). Shape is
  `SELECT ... FROM wasmos_source('name') t`. Scope is *scalar columns
  only* — temporal, decimal, and UUID columns reject at bind time
  (`tabular_source.rs:9-15`); no projection or predicate pushdown
  (`tabular_source.rs:22-27`). Email would wrap its own queries as a
  `TabularSource` and let DuckDB run analytical joins over the
  resulting stream.
- The `wasmos-sql-compat` crate owns the schema-based routing
  primitive — `chronos.` → SQLite, `analytics.` → DuckDB
  (`crates/wasmos-sql-compat/src/lib.rs:1-70`). A `default_registry()`
  helper preloads both services
  (`crates/wasmos-sql-compat/src/lib.rs:43-50`). This is the hook if
  email wants "canonical in SQLite, analytics in DuckDB, routed by
  schema prefix" — but as noted earlier, the compat path forces row
  materialisation and refuses prepared statements.
- **Arrow** is explicitly *not* mandatory (`design.md:493-497`).
  `wasmos-arrow` (`crates/wasmos-arrow/src/lib.rs:1-45`) exposes
  `ArrowBatch` + explicit `data_batch_to_arrow` / `arrow_to_data_batch`
  conversions — perf-critical consumers only. It covers scalar Arrow
  types only (struct/list/map/union/dictionary rejected —
  `arrow/src/lib.rs:30-44`). DuckDB-side Arrow interchange via
  duckdb-rs's `arrow_stream` is listed as future work
  (`arrow/src/lib.rs:26-32`). Email can ignore Arrow in v1.

## Encryption / backup / export

- **No encryption at rest.** No reference to SQLCipher, SEE, sqleet,
  or `SQLITE_HAS_CODEC` anywhere in `wasmos-sqlite`,
  `sqlite-component-core`, or the sqlite-wasm config template. The
  `libsqlite3-sys` dep has no `sqlcipher` feature enabled
  (`sqlite-wasm/44e71fe/core/Cargo.toml:23`). Email needing at-rest
  encryption lands on application-level encryption of blob payloads
  (out of scope here) or filesystem-level encryption of the database
  file.
- **No backup / snapshot WIT API.** Explicit exclusion at
  `wit/deps/wasmos-sqlite/sqlite.wit:10-14` ("backup,
  serialize/deserialize") and design at `design.md:457`. The Rust
  `SqliteBackend` does not expose `sqlite3_backup_init` either —
  no reference in `/Users/zacharywhitley/git/wasmos/crates/wasmos-sqlite/src/lib.rs`.
  The sqlite-wasm config template does compile in
  `SQLITE_ENABLE_DESERIALIZE` (`config.toml.template:59`) but only on
  the wasm target, and no wasmos-side caller reaches it.
- **No export surface.** DuckDB's native `COPY ... TO 'file.parquet'`
  is a SQL-level feature that runs through the DuckDB connection, so
  it will work against a DuckDB database (not against SQLite data
  unless email routes through a `TabularSource`).

## Gaps for email

Enumerated against the directive:

- **FTS5 shipping status.** FTS5 is bundled on by default in the
  native `libsqlite3-sys` build (see §FTS5). But: no tests, no WIT
  surface, no conformance commitment. If email treats local FTS as a
  requirement, email owns the regression bar. The `unicode61` default
  tokenizer is fine for most mail; `porter` is on; ICU is not
  compiled in.
- **Event-journal pattern.** There is a close-shaped prior art —
  `wasmos-audit-secure-log` (`crates/wasmos-audit-secure-log/src/lib.rs:1-45`)
  — which runs chain-hashed, boot/session-stamped, CBOR-canonicalised
  append entries over `SqliteSecureLogStore`. It is a *different*
  SQLite database behind a `SecureLogBackend` trait, so it does *not*
  compose atomically with an email metadata transaction (see
  §Transactions / Q4). Email's choices are (a) keep domain events as
  an outbox table in the same SQLite file as metadata and drain
  outbound, (b) write to the audit log outside the metadata
  transaction and accept async propagation, or (c) a hybrid: outbox
  in the mail db, projection into the audit log by a drainer.
- **Database size, open-connection count, path.** No enforcement
  layer in the substrate. The host supplies a `PathBuf` directly
  (`crates/wasmos-sqlite/src/lib.rs:112-119`) with
  `OpenFlags::DEFAULT` (`lib.rs:628`) — there is no sandboxed-path
  check, no per-account database quota, no connection-count cap. On
  wasm, path resolution runs through the `wasivfs`
  (`sqlite-wasm/44e71fe/core/build.rs:5-9`) under a host-preopened
  directory; on native it is whatever the host-side capability was
  handed. Email's account isolation story has to live above this
  (one `SqliteBackend` per account, path derived from the account
  id, is the straightforward shape).
- **Cross-crate schema registration.** No mechanism exists.
  `wasmos-chronos` bootstraps its own DDL
  (`chronos/src/store_sqlite/schema.rs:7-13`). There is no
  "register this schema with the sqlite service" trait or hook. Email
  will bootstrap its own DDL and own the `user_version` /
  schema-meta table, same pattern as chronos. The substrate's single
  `SqliteBackend` can hold multiple schemas side by side — that's
  just SQL — but migrations across them coordinate at the application
  level.
- **Migration framework.** None (design non-goal,
  `design.md:664`). Email runs `CREATE TABLE IF NOT EXISTS` at
  bootstrap plus a hand-rolled version ladder — same shape as
  chronos (`schema.rs:92`).
- **Prepared-statement caching.** Compile is per-call
  (`host.rs:46-48`). A workload that submits the same SQL in a tight
  loop pays the parse cost each time through the WIT path. Not
  blocking for correctness; may matter for the hot path (index
  inserts from a sync delta). The Rust-direct `Transaction::execute`
  path (`lib.rs:386-416`) also re-prepares per call.
- **In-flight query cancellation from a guest.** Not wired
  (`host.rs:1256-1260`; `sql-compat/src/host.rs:17-19`). A runaway
  SELECT can only be stopped by dropping the result-set resource (the
  streaming worker exits when its send fails —
  `host.rs:1261-1264`). Email watchdogs need to own this.
- **At-rest encryption, backup API.** Neither shipped; if email's
  threat model needs them, both are new work outside the substrate's
  current scope.

## Open questions

- **Account isolation.** Does email want one SQLite file per account
  (clean isolation, N file descriptors, M databases to back up) or
  one shared file with account-scoped row-level filters (one fd, one
  backup, requires a cap-check on every query)? The substrate
  supports either; the WIT `session.open` free function returns the
  host's *default* database (`sqlite.wit:26-32`), so "one db per
  guest instance" is the already-paved path if email registers a
  separate `SqliteService` per account.
- **Which database holds the outbox.** Answering Q4 at substrate
  level: same-SQLite-file outbox is the only atomic option (no
  cross-db WIT tx). Does email already know whether the audit log
  must be cryptographically chained (push to
  `wasmos-audit-secure-log`) or whether a locally-signed hash chain
  on an outbox table suffices?
- **FTS5 tokenizer upstreaming.** If email picks ICU tokenization,
  that is a `sqlite-component-core` change (a new
  `SQLITE_ENABLE_ICU` compile flag and an ICU dep), not a
  `wasmos-sqlite` change — scope implications for the campaign.
- **Prepared-statement caching.** If email's write throughput
  matters, is "cache the compiled statement across calls on the same
  connection" worth a `host.rs` upgrade? The B.3.b plan note at
  `host.rs:46-48` leaves this as a tradeoff for a profiled need.
- **In-flight cancellation.** Is a per-query deadline something email
  needs at the substrate level, or can it be approximated by having
  the drainer thread drop the result-set after a timeout?
