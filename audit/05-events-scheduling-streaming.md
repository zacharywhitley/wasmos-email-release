# Events, Scheduling, Streaming — E0 Substrate Audit

## Executive summary

There is **no canonical durable event bus** in the wasmos substrate today. The three nearest things each cover a different slice and none of them is a general domain-event system with at-least-once delivery + per-tenant ordering + replay + guest-authorized subscription:

- **Chronos** (`/Users/zacharywhitley/git/wasmos/crates/wasmos-chronos/`) is a durable **time-triggered scheduler** — jobs, occurrences, executions, claims — not an event bus. It fires work on cron/interval/once schedules with at-least-once delivery, retry/backoff/jitter, retention, and optional OpenRaft replication of its store. Occurrence IDs are deterministic (UUIDv5 over `(job_id, revision, scheduled_at)`) so dedup survives restart and leader change (`crates/wasmos-chronos/src/types.rs:76`).
- **`wasmos:audit`** is an append-only, hash-chained, fail-closed audit log; guests have `append` only — no read, no subscribe — and the trait traps on backend failure (`wit/deps/wasmos-audit/audit.wit:131`, `wit/deps/wasmos-audit/audit.wit:27`). Not usable as a domain-event bus.
- **`wasmos:relational-projection`** has a `subscribe()` func on event-log relations, but it is a Slice 1 stub returning an opaque handle; Rust default returns `Unsupported` (`wit/deps/wasmos-relational-projection/projection.wit:143`, `crates/wasmos-sql-types/src/projections.rs:211`).
- **Zenoh** is wired as a **byte-stream transport** under `wasmos:host/network` (`crates/wasmos-transport-zenoh/src/lib.rs:1-68`) and as a Chronos **worker-discovery** pub/sub channel (`crates/wasmos-chronos-zenoh-workers/src/lib.rs:34-47`). Not used as a durable event bus for domain events.

For a WasmOS Email service this means the event-system, transactional-outbox, authorization-aware subscription, and the push-notification/long-lived-connection patterns all have to be built; Chronos gives the scheduler half, and `wasi:io@0.2.12`/`stream<u8>` give the streaming half.

## Event system (durability, delivery, replay)

**No central event bus.** Each subsystem publishes to its own substrate:

- **Chronos** persists Jobs + JobRevisions + Occurrences + Executions + Attempts + Claims in its `ChronosStore` (SQLite native, SQLite-via-WIT on wasm32, or OpenRaft). Schema: `crates/wasmos-chronos/src/store_sqlite/schema.rs:14-89`. Occurrence IDs are deterministic via `uuid_v5` over `(job_id, revision, scheduled_at)` — `crates/wasmos-chronos/src/types.rs:76-83`. Claims carry a monotonic `lease_epoch` for fencing (`crates/wasmos-chronos/src/types.rs:56`). Retention is policy-driven per job (`successful_executions` + `failed_executions` durations + `maximum_executions` cap, `crates/wasmos-chronos/src/types.rs:616-625`) and enforced by a separate retention tokio task on a long cadence (`crates/wasmos-chronos/src/retention.rs:1-41`). Cursor-based pagination on `list-jobs` / `list-occurrences` via `PageRequest.cursor` (`crates/wasmos-chronos/src/types.rs:180-195`).
- **wasmos-audit** is a hash-chained `secure-log` write-only surface (`wit/deps/wasmos-audit/audit.wit:131`); guests see only `append`, the runtime fills `invocation-id` / `capability-id` / `producer`, and the secure-log stamps `seqno`/`prev-entry-hash`/`entry-hash` (`wit/deps/wasmos-audit/audit.wit:19-28`, `:138-170`). Reads live in a privileged control plane and are **never** granted to application components (`wit/deps/wasmos-audit/audit.wit:11-15`).
- **`wasm-continuity-service`** defines a "persistent-service" resource profile that models a workload's durable subscription (service URL + subscription id + `last_acked_offset`) with at-least-once redelivery on restore (`wasm-continuity/crates/wasm-continuity-service/src/lib.rs:26-30`, `:81-100`). That is substrate migration plumbing, not a shared operational bus.

Delivery guarantee enum exists on Chronos: `AtMostOnce | AtLeastOnce` (`crates/wasmos-chronos/src/types.rs:593-603`, mirrored in WIT at `wit/deps/wasmos-chronos/chronos.wit:271-274`). No `exactly-once` is claimed — Chronos's doc comment pins at-least-once as the spec invariant (`crates/wasmos-chronos-continuity/src/lib.rs:14-16`, `crates/wasmos-chronos-browser-delegate/src/lib.rs:8-11`).

## Transactional publication pattern

**No transactional-outbox helper exists.** Chronos has a `BEGIN;` / `COMMIT;` RAII guard in `crates/wasmos-chronos/src/store_sqlite/tx.rs:19-32`, but it covers only the Chronos-owned tables. Audit emission goes through an `Arc<dyn AuditSink>` handle whose `record_with_context` is **outside** the SQLite transaction (`crates/wasmos-audit/src/secure_log_sink.rs:235`, `crates/wasmos-chronos/src/procedures.rs:42`, `:82`). ADR-0015 notes "Chronos emits its own `wasmos:audit` events for job lifecycle transitions until the authority closes its audit-sink gap" (`crates/wasmos-chronos/src/lib.rs:77-79`) — this is a best-effort side-effect, not a transactional outbox: if the audit append succeeds and the domain tx rolls back (or vice versa), there is no reconciliation. Every capability currently rolls its own publication path.

## Guest subscription WIT

**No guest-facing event-bus subscribe interface exists.** Candidates and their shape:

- `wasmos:relational-projection/provider.subscribe(subscription-request) -> result<event-stream, projection-error>` is defined (`wit/deps/wasmos-relational-projection/projection.wit:189`), but `event-stream` is an opaque `stream-id: string` stub and the Rust trait's default is `Unsupported` (`wit/deps/wasmos-relational-projection/projection.wit:143-149`, `crates/wasmos-sql-types/src/projections.rs:211-215`). WIT comment at `projection.wit:14-16`: "Slice 1 lands the shape and a batch-only `row-stream`. Slice 3 grows this to a real cursor + event subscription."
- `zenoh:runtime/session.subscription` (`zenoh-wasm/wit/session.wit`) exposes a **poll-model** `next-sample: func() -> option<sample>` (`zenoh-wasm/wit/session.wit:205-220` region; declared earlier). Pure Zenoh key-expression pub/sub, no durability, no replay, no authorization scoping.
- `wasmos:workflow/workflow-handle.wait(timeout-ms)` (`wit/deps/wasmos-workflow/workflow.wit:230-240`) is a bounded long-poll for a single workflow id; comment at `:207` explicitly calls out that a "deferred subscribe channel" is listed under ADR-0014 open questions.

Email event subscription has to be designed from scratch.

## Scheduler (recurring jobs, backoff, restart survival)

Chronos is the scheduler:

- **Schedules**: `Schedule::Once | Interval(every, mode=FixedRate|FixedDelay, anchor) | Cron(expression, dialect, timezone)` with IANA-only timezones (`crates/wasmos-chronos/src/types.rs:217-243`, `wit/deps/wasmos-chronos/chronos.wit:99-122`).
- **Backoff**: `BackoffPolicy::None | Fixed(Duration) | Exponential(ExponentialBackoff { initial_delay, multiplier, maximum_delay, jitter })` with `JitterPolicy::None | Full | Equal | Bounded(Duration)` (`crates/wasmos-chronos/src/types.rs:545-576`). Retry-delay math at `crates/wasmos-chronos/src/core.rs:100-140` applies the jitter policy and returns `RetryDecision::RetryAfter | GiveUp`.
- **Concurrency / misfire / timeout / queue overflow**: `ConcurrencyPolicy` (`AllowOverlap | ForbidOverlap | Replace | Queue(QueuePolicy)`), `MisfirePolicy` (`Skip | FireOnce | CatchUp(CatchUpPolicy) | Coalesce`), `TimeoutPolicy { start_timeout, execution_timeout, cancellation_grace_period }` (`crates/wasmos-chronos/src/types.rs:605-614`, `wit/deps/wasmos-chronos/chronos.wit:213-280`).
- **Host-side API** (native Rust): `ChronosService::create_job(spec)` / `pause-job` / `resume-job` / `delete-job` / `trigger-now` / `list-jobs` / `list-occurrences` / `cancel-execution` via the `ProcedureProvider` (`crates/wasmos-chronos/src/procedures.rs:1-46`) under the SQL schema `wasmos.chronos`. Required capabilities: `wasmos:chronos/admin` / `wasmos:chronos/read` / `wasmos:chronos/dispatch@target=…` (`crates/wasmos-chronos/src/lib.rs:53-61`).
- **Driver (periodic pump)**: `ChronosDriver::spawn` runs a single tokio task with two `sleep` futures — planner 30s, dispatcher 10s — plus a retention task on 1h cadence (`crates/wasmos-chronos/src/driver.rs:1-87`, `:63-86`, `crates/wasmos-chronos/src/retention.rs:1-16`).
- **Restart survival**: yes. Store is SQLite with `CREATE TABLE IF NOT EXISTS` so re-open is idempotent (`crates/wasmos-chronos/src/store_sqlite/schema.rs:14-18`). Deterministic occurrence IDs (`crates/wasmos-chronos/src/types.rs:76-83`) + monotonic `lease_epoch` fencing on `Claim` (`crates/wasmos-chronos/src/types.rs:54-56`) + leader-view gating on the planner tick (`crates/wasmos-chronos/src/leader.rs:1-43`) together ensure the same execution resumes on the next tick without duplicating work.
- **Who runs it on restart**: single-node — whichever process opens the store and spawns `ChronosDriver`. Multi-node — the OpenRaft-backed `OpenRaftChronosStore` publishes a `LeaderView`, followers short-circuit their planner tick (`crates/wasmos-chronos-openraft-store/src/lib.rs:40-47`).

There is **no API** for "sync IMAP for account X every N seconds with adaptive backoff". The closest shape is a per-account `Job` with `IntervalSchedule` + retry policy; adaptive cadence (grow interval when the account is quiet, shrink on burst) is not expressible — `update-job` can be called externally to change the interval but Chronos does not reshape its own schedule.

## Chronos & continuity

- **Chronos** is cron + interval + once dispatch for component/actor/service targets, with a full policy record (misfire, concurrency, retry, timeout, delivery, retention, placement) — see docs/lead-in at `crates/wasmos-chronos/src/lib.rs:8-36`.
- **Continuity of execution** is a separate substrate (`wasm-continuity/`, re-exported by `crates/wasmos-continuity-provider/src/lib.rs:62-66`): freeze/thaw/restore of a workload's logical state, resource profiles, and effect journal. It is **not** a scheduler.
- **`wasmos-chronos-continuity`** (`crates/wasmos-chronos-continuity/src/lib.rs:1-110`) bridges the two: when a Chronos execution hot-migrates between workers it freezes the per-execution lifecycle (`execution_id`, `attempt_number`, `next_attempt_at`, cancel flag) into a `ContinuityEnvelope` and restores on the destination, so the SAME attempt resumes rather than a fresh one starting. ADR-0015 §Rollout S7; the dispatcher-side "accept a migrated execution" path is still a follow-up (`crates/wasmos-chronos-continuity/src/lib.rs:97-109`).
- **`wasm-continuity-service`** (`wasm-continuity/crates/wasm-continuity-service/src/lib.rs:1-50`) is a resource profile for "re-subscribe to a service after restore from offset N" — not an operational event bus, but relevant as the only place that models at-least-once delivery + ack offsets in-tree.

## Zenoh role

- **Transport, not event bus.** `wasmos-transport-zenoh` implements the host-side `TransportProvider` trait under `wasmos:host/network`: the `zenoh://` URI scheme carves `<keyexpr>/c2s` and `<keyexpr>/s2c` sub-keyexprs into a bidirectional byte-stream `connection` (`crates/wasmos-transport-zenoh/src/lib.rs:5-67`, `:52-67`). Guests never see Zenoh vocabulary (`:5-9`).
- **Chronos worker discovery.** `wasmos-chronos-zenoh-workers` publishes worker registrations at `wasmos/chronos/workers/<node_id>` and subscribes to `wasmos/chronos/workers/*` as JSON (`crates/wasmos-chronos-zenoh-workers/src/lib.rs:34-47`). Purely for Chronos placement.
- **At-least-once QoS is explicitly not there yet.** Design note at `zenoh-wasm/docs/milestone-32-remote-router-design.md:352` + `:632` calls out that Zenoh's `put_with_ack` would be a "separate protocol-level at-least-once QoS" milestone. Current wrapper polish doc at `zenoh-wasm/docs/milestone-19-wrapper-polish-2.md:163` states "exactly-once must embed a correlation ID in the payload" — nothing is exactly-once at the protocol layer.
- **Guest-facing zenoh**: `zenoh:runtime/session` (`zenoh-wasm/wit/session.wit:40-80`) with `put` / `declare-publisher` / `subscribe` / `next-sample` poll model (`zenoh-wasm/wit/session.wit:380-460` publisher resource, `:200-224` subscription resource). Also `liveliness-token` at `:400-420` (handy for "this peer is alive" semantics).

## Streaming primitives (wasi:io/streams version, byte budgets)

- **Pinned wasi:io version**: `wasi:io@0.2.12` — both `wit/deps/wasi-io/io.wit:1` and the pinned snapshot at `wit/wasi-pinned/0.2.12/deps/wasi-io/wasi-io.wit:1`. Full streams resource surface (`input-stream`, `output-stream`, `blocking-read`, `splice`, `blocking-splice`) is at `wit/deps/wasi-io/io.wit:86-298`. `subscribe: func() -> pollable` on both `input-stream` and `output-stream` (`:167`, `:249`).
- **Native `stream<u8>` (wasi-p3-style)** is used in two newer host primitives:
  - `wasmos:host/http-streaming.fetch(req, body: stream<u8>) -> result<streaming-response, error>` with `streaming-response.body: stream<u8>` (`wit/deps/wasmos-host/http-streaming.wit:60-83`). The doc note at `:36-40` confirms the body-stream path is designed to handle multi-hundred-MB payloads — relevant for attachments.
  - `wasmos:runtime/http-streaming` mirrors it capability-side (`wit/deps/wasmos-runtime/http-streaming.wit:1-30`).
- **Byte budgets**: no explicit per-operation byte/time/CPU budget type. `streaming-request.timeout-ns` applies to connect + first-byte only and is "no longer enforced" once the body pump starts (`wit/deps/wasmos-host/http-streaming.wit:55-65`). The `wasmos:host/network.connection` is single-stream with no byte cap (`wit/deps/wasmos-host/network.wit:70-94`).
- **Buffered KV (small values only)**: `wasmos:host/kv` is documented as "Small buffered payloads (JSON envelopes, byte values); streaming is a follow-up capability sibling if a real large-value caller surfaces" (`wit/deps/wasmos-host/kv.wit:5-11`).

## Resource quotas

Essentially absent as a first-class substrate feature:

- **Chronos retry budget**: "retry budget exhausted" is counted via `RetryPolicy.maximum_attempts` + `BackoffPolicy` (`crates/wasmos-chronos/src/types.rs:581-591`, `:593-603`). This is per-execution attempt count, not a resource budget.
- **Chronos timeout policy**: `start_timeout` / `execution_timeout` / `cancellation_grace_period` on a Job (`crates/wasmos-chronos/src/types.rs:605-614`). The girder-dispatcher deliberately does NOT enforce `execution_timeout` today — "backend policy" is the chosen option (`crates/wasmos-chronos-girder-dispatcher/src/lib.rs:36-48`).
- **No crate exposes** `ResourceBudget`, `RateLimit`, `ConcurrencyLimit`, memory cap, bytes cap, or a per-tenant/per-account quota — a grep across `/Users/zacharywhitley/git/wasmos/crates` for `ResourceBudget|ResourceQuota|RateLimit|rate_limit|concurrency_limit` returns only a mention in `crates/wasmos-transport-wireguard/README.md:212` (reusing boringtun's rate limiter inside the transport, not a WasmOS primitive).
- **HTTP streaming**: no per-stream byte cap; chunk-size is the only bound (`wit/deps/wasmos-runtime/http-streaming.wit:15-23`).

## IMAP IDLE / push-notification integration

No in-tree pattern for "subscribe to an external push notification channel and translate into internal events":

- `wasmos:host/network.connection` gives a bidirectional byte-stream but is called out as "single-stream in S1" (`wit/deps/wasmos-host/network.wit:70-77`). Blocking `recv: func() -> result<list<u8>, network-error>` could underpin an IMAP IDLE connection, but there is no reconnect / auth-refresh / keep-alive helper.
- `wasmos:host/websocket.connection` has `open` / `send` / `recv` / `close` (`wit/deps/wasmos-host/websocket.wit:32-53`); same story — raw socket, no long-lived lifecycle helper.
- No existing crate holds a long-lived socket and emits events. Chronos can fire a job periodically (and that job can open a connection), but Chronos cannot be told "keep this component alive until I tell you to stop" — a `Job` is a schedule of discrete firings. An email agent needing IDLE wakeups either needs a bespoke daemon component or a Chronos-adjacent "persistent service" substrate that does not yet exist.
- `zenoh:runtime/session.subscription.next-sample` (`zenoh-wasm/wit/session.wit:200-224`) is poll-model; a guest component can hold it open but Zenoh subscriptions are not for external push protocols.
- `wasm-continuity-service` records a subscription's `last_acked_offset` so it survives migration (`wasm-continuity/crates/wasm-continuity-service/src/lib.rs:81-100`) — a shape worth borrowing for "IMAP UIDVALIDITY/UIDNEXT cursor across restarts", but no live-connection substrate under it.

## Gaps for email

- **Durable event system is missing.** No `publish` / `subscribe` host surface, no per-account partition for ordering, no retention window beyond audit's hash chain (and audit is write-only). `wasmos:relational-projection.subscribe` is the shape that could grow into this but is a Slice-1 stub (`wit/deps/wasmos-relational-projection/projection.wit:143-149`).
- **Transactional outbox is missing.** Chronos's own domain writes commit in a SQLite tx (`crates/wasmos-chronos/src/store_sqlite/tx.rs:19-32`), but audit emission is outside that tx (`crates/wasmos-chronos/src/procedures.rs:82`, `crates/wasmos-chronos/src/install.rs:347-349`). Nothing ships an "insert domain row + insert outbox row atomically; separate pump drains outbox to subscribers" helper.
- **Event authorization scoping.** No per-account subscription enforcement exists because no subscription substrate exists. `wasmos:relational-projection.scan` does per-row authorization via `principal + capabilities` in `ScanRequest` (`wit/deps/wasmos-relational-projection/projection.wit:104-123`, `crates/wasmos-sql-types/src/projections.rs:140-146`) — this is the right shape to copy, but `subscribe` has not landed it.
- **Push-notification integration.** No Gmail watch / Microsoft Graph change-notification / IMAP IDLE helper. The byte-stream primitives exist (`wasmos:host/network.connection`, `wasmos:host/websocket`, `wasmos:host/http-streaming`) but there is no "externally push → emit a `wasmos:event` internally" wrapper.
- **Long-lived connection lifecycle.** No reconnect / backoff / auth-refresh helper is in-tree. `BackoffPolicy` is Chronos-internal for retry delays (`crates/wasmos-chronos/src/types.rs:566-576`) — reusable logically but not exposed as a connection-manager primitive.
- **Per-account rate limits & global budgets.** Neither exist as substrate features (see Resource quotas above).
- **Adaptive polling API.** Chronos cannot adjust a job's own interval; the user must externally `update-job` with a new `JobSpec` (`wit/deps/wasmos-chronos/chronos.wit:457-461`). For email we would want a backoff knob that inside-the-job can say "next fire in X" rather than resetting the schedule.
- **Byte/CPU budgets on streams.** `wasi:io/streams` + `stream<u8>` are available but no budget wrapper; a 50 MB attachment fetch has no built-in byte-ceiling or time-ceiling except the pre-body `timeout-ns` (`wit/deps/wasmos-host/http-streaming.wit:62-65`).

## Open questions

- Will `wasmos:relational-projection.subscribe` be grown into the general event bus (Slice 3 per `wit/deps/wasmos-relational-projection/projection.wit:14-16`), or does email need a parallel `wasmos:events` surface?
- Is Zenoh an acceptable transport for a durable event bus if we add an at-least-once-QoS layer, or is a purpose-built outbox on SQLite the better fit (the design note at `zenoh-wasm/docs/milestone-32-remote-router-design.md:612-632` leans toward the latter)?
- Can Chronos be extended with a "persistent service" job kind (long-lived, not time-triggered) for IMAP IDLE, or does that belong in a sibling substrate (e.g. extending `wasm-continuity-service`)?
- Does the Chronos `execution-identity.grants` model (`wit/deps/wasmos-chronos/chronos.wit:199-209`) map cleanly to per-account subscription scoping, or is a separate per-event authorization check needed at subscribe time?
- Where should per-account ordering guarantees live — in the outbox table's clustering key, in a Chronos-style `Claim.lease_epoch`, or in Zenoh key-expression partitioning?
- Is `wasmos:host/network.connection` (byte-stream, no reconnect) the right foundation for IMAP IDLE, or should a new `wasmos:host/long-lived-connection` resource with built-in reconnect+backoff be proposed?
