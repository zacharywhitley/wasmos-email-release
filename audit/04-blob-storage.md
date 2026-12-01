# Blob & Object Storage — E0 Substrate Audit

Scope: wasmos tree at `/Users/zacharywhitley/git/wasmos`. Evidence is
file + line. No code is reproduced; see the citations to inspect the
prose/signature in situ.

## Executive summary

Two incompatible blob/object abstractions live in-tree side by side,
and *neither one, on its own, meets every WasmOS Email directive
requirement*:

1. **`zerofs:component/object-store@0.1.0`** — a 14-verb key→bytes WIT
   interface (`zerofs-wasm/guest/wit/world.wit:7-111`) implemented by
   two first-party host-side crates (`crates/wasmos-object-store-memory`
   and `crates/wasmos-object-store-disk`), plus a native driver over
   the `object_store` crate in `zerofs-wasm/zerofs-host/`. **Not**
   content-addressed. **Not** streaming (every verb moves
   `list<u8>` through the wire). **No** tenant isolation, **no** GC,
   **no** encryption at this layer. Range reads *are* in the ABI but
   both reference hosts read the full row and slice on the host side.

2. **CAS layer (two independent copies).** `crates/compose-core/src/
   blobs.rs` and `crates/wasmos-artifact-cache/src/fs_cache.rs` both
   implement SHA-256 / blake3 content-addressed filesystem stores with
   temp-file-plus-rename "staging → finalize", digest-verify-on-read,
   two-char dir sharding. `wit/deps/sys-compose/blobs.wit` declares the
   WIT shape (digest is SHA-256 in `types.wit:6`). Neither has
   streaming; neither has GC; neither has tenant namespacing.

3. **`wasmos:blob-store@0.1.0`** (Vela) — a third, key-addressed
   (not digest-addressed) six-verb ABI
   (`vela-wasm/wit/deps/wasmos-blob-store/blob-store.wit:106-236`) with
   an in-memory reference impl. Explicitly non-streaming, non-versioned,
   no CAS, no GC, documented as a Phase-4 streaming revision.

ZeroFS+slatedb fronts the object-store interface and exports
`wasi:filesystem` with streaming `input-stream`/`output-stream`
resources, so a guest *reading an attachment* through ZeroFS gets real
WASI streams even though the underlying object-store hop is whole-buffer.

## Canonical API (object-store + content addressing)

- **WIT (14 verbs):** `zerofs-wasm/guest/wit/world.wit:7-111` declares
  `interface object-store`: `get`, `get-range`, `head`, `put`,
  `delete`, `list-objects`, `copy`, `copy-if-not-exists`, plus a batch
  twin for each (`get-many`, `get-range-many`, `head-many`, `put-many`,
  `delete-many`, `list-many`). `put-mode` variant supports
  `overwrite` / `create` / `update(precondition{e-tag,version})`
  (lines 19-30). `object-meta` has `location`, `size`,
  `last-modified-ns`, `e-tag`, `version` (lines 9-16).
- **Rust `HostCall` trait, in-memory:**
  `crates/wasmos-object-store-memory/src/lib.rs:298-485` with
  `MemoryObjectStore::install_on()` at line 204 registering at
  `INTERFACE_NAME = "zerofs:component/object-store@0.1.0"`
  (line 46).
- **Rust `HostCall` trait, disk-backed:**
  `crates/wasmos-object-store-disk/src/lib.rs:388-585` with identical
  14-verb surface; one file per row under a caller-supplied root, path
  components percent-encoded (lines 141-156).
- **Native host driver:**
  `zerofs-wasm/zerofs-host/src/object_store_impl.rs` wraps the
  `object_store` crate's `Arc<dyn ObjectStore>` so the same WIT
  interface can be satisfied by `object_store::memory::InMemory` or
  by `AmazonS3Builder` (selected from env in
  `zerofs-wasm/zerofs-host/src/backends/config.rs:38-50`).
- **No content-addressing at the object-store layer.** Keys are plain
  path strings; the only places digests are computed are the
  separate CAS stores:
  - `crates/compose-core/src/blobs.rs:84` (SHA-256 via `sha2` on
    `put`, dir-sharded under `root/<AB>/<CDEF…>` at line 205-210).
  - `crates/wasmos-artifact-cache/src/digest.rs:111-117` supports
    both blake3 and SHA-256; `fs_cache.rs:74-93` implements the
    temp-file-then-rename write path with `blake3/<hex>` and
    `sha256/<hex>` subdirs (lines 42-49).
  - `wit/deps/sys-compose/types.wit:5-6` — `type digest = list<u8>`
    documented as "Content-addressed digest (SHA-256)".
  - `wit/deps/sys-compose/blobs.wit:1-22` — six-verb CAS WIT
    (`put`, `get`, `has`, `size`, `delete`, `list-all`).
  - `wasm-machine/crates/v86-component/src/storage/blob_store.rs:1-56`
    — yet another (in-memory, SHA-256) `BlobStore` trait with
    `digest_of()` returning `"sha256:<hex>"`.
- **Vela ABI (not digest-based):**
  `vela-wasm/wit/deps/wasmos-blob-store/blob-store.wit:106-236` —
  `put`, `put-strict`, `get`, `head`, `delete`, `list-blobs`; keys
  are opaque ≤1024-byte UTF-8 strings, no CAS.

## Streaming reads & writes

- **Object-store WIT: no streams.** Every verb is `list<u8>` end-to-end
  — `get: list<u8>`, `put: list<u8>`, `get-range: list<u8>` — see
  `zerofs-wasm/guest/wit/world.wit:47,49,53`. No `input-stream`
  or `output-stream` resource on the interface.
- **Range read is advertised but not stream-backed:** the disk impl
  loads the entire file then slices
  (`crates/wasmos-object-store-disk/src/lib.rs:317-329`, with the
  comment "no pread primitive on top of `std::fs`"). Memory impl does
  the same (`wasmos-object-store-memory/src/lib.rs:289-294`). The
  native `object_store`-crate driver *does* set
  `GetRange::Bounded(offset..offset+length)` and does a real HTTP
  Range request
  (`zerofs-wasm/zerofs-host/src/object_store_impl.rs:120-133`), so S3
  range reads are genuine on the native host.
- **Guest-visible streaming comes only through ZeroFS +
  `wasi:filesystem`.** The ZeroFS guest exports `wasi:io/streams@0.2.12`
  and backs `descriptor.read-via-stream` / `write-via-stream` with
  ZeroFS (`zerofs-wasm/guest/wit/world.wit:159-167`), so a consumer
  attached through `wac plug` sees the standard
  `input-stream`/`output-stream` pair. Under the hood each object-store
  hop is still whole-buffer; ZeroFS+slatedb amortises that via
  memtables + segmented writes (README §Key design decisions,
  `zerofs-wasm/README.md:160-168`).
- **Vela blob-store explicitly non-streaming:** see
  `vela-wasm/wit/deps/wasmos-blob-store/blob-store.wit:33-39`
  ("Non-streaming payloads … bytes is `list<u8>` … A Phase-4 revision
  may add a streaming surface").
- **CAS put is non-streaming:**
  `crates/wasmos-artifact-cache/src/fs_cache.rs:74-93` takes `&[u8]`
  and calls `digest.verify(content)` on the full buffer.
  `crates/compose-core/src/blobs.rs:72-113` also takes `&[u8]`.

## Staged-finalize / crash-safety pattern

- **CAS layer DOES stage-then-rename:**
  - `crates/compose-core/src/blobs.rs:97-111` — writes to
    `path.with_extension("tmp")` then `fs::rename`.
  - `crates/wasmos-artifact-cache/src/fs_cache.rs:85-91` — opens
    `.tmp-<pid>`, writes, `sync_all()`, then `fs::rename`. This is the
    textbook staged-finalize pattern SYNC-I3/I7 asks for; it is
    content-addressed and digest-verified on the way in
    (`fs_cache.rs:75`).
- **Object-store layer does NOT stage-finalize.**
  `crates/wasmos-object-store-disk/src/lib.rs:283` calls `std::fs::
  write()` directly; the crate's own docstring (lines 15-22) flags
  this ("`fs::write` is atomic within a single call … For strict
  multi-writer semantics with generational versions, layer a real
  object store"). No temp file, no fsync.
- **Durability barrier exists one layer up:** the ZeroFS guest's
  `sync`/`sync-data` descriptor methods map to `client_fsync` (seal
  the open segment, PUT it, commit manifest) —
  `zerofs-wasm/README.md:159-163`. That gives the email submission
  pipeline a POSIX-style "staged write then commit" semantic as long
  as it is composed onto ZeroFS; it does NOT help a bare
  object-store consumer.

## Garbage collection

- **No GC in any object-store or blob-store crate.** No
  reference-counting, no mark-and-sweep, no "list unreferenced" scan.
  Verified by grep: no match on `garbage|refcount|reference.count|
  sweep` in `crates/wasmos-object-store-*`,
  `vela-wasm/crates/wasmos-blob-store`, `compose-core/src/blobs.rs`,
  or `wasmos-artifact-cache/src`.
- **`delete` is per-key and caller-driven** on every store
  (`object-store.delete` in `zerofs-wasm/guest/wit/world.wit:54-55`;
  `blob-store.delete` at `blob-store.wit:216-220`;
  `FsBlobStore::delete` at `compose-core/src/blobs.rs:161-176`).
  `list-all`/`list-objects` exists on every store so a caller COULD
  implement mark-and-sweep in a higher layer, but no crate does.
- **`compose-core`'s `max_size` is a per-put size cap, not a GC
  budget** (`blobs.rs:72-82`).

## Tenant / namespace isolation

- **No first-class tenant scoping on any store.** No `tenant_id`
  parameter on any verb, no per-tenant key-prefix enforcement.
- **Partition-by-convention only.** Keys are opaque strings and
  `list-objects(prefix)` filters by exact-prefix match
  (`zerofs-wasm/guest/wit/world.wit:56-57`;
  `wasmos-object-store-memory/src/lib.rs:278-287`). An email layer
  could route per-account into `t/<tenant>/…` prefixes but nothing in
  the storage layer enforces that cross-tenant reads are impossible.
- **Vela blob-store: documented non-concern.**
  `wasmos-blob-store/blob-store.wit:52-59` — "The variant
  (`permission-denied`) is here so a wrapping provider … CAN
  propagate a denial … The reference impl … trusts its caller".
- **Compose-core `types.wit:11` defines `tenant-id = string`** but it
  is used for policy records (`policy.tenant` at `types.wit:132`),
  not wired into the blobs interface.
- **S3 backend scope is per-bucket.** One `ZEROFS_S3_BUCKET` env var
  (`zerofs-wasm/zerofs-host/src/backends/config.rs:40-47`), so
  separate buckets = separate deployments, not something a single
  running process can switch between per-request.

## ZeroFS, s3-wasm, wasi-fs-overlay roles

- **ZeroFS = POSIX-style filesystem over an object store.**
  `zerofs-wasm/README.md:1-28` — "log-structured filesystem that makes
  S3 your primary storage", compiled to `wasm32-wasip2`, exports
  `wasi:filesystem/{types,preopens}@0.2.12` and imports the generic
  `zerofs:component/object-store` interface. It is NOT itself an
  object store (that is the imported seam).
- **ZeroFS component: guest + host.**
  `zerofs-wasm/zerofs-host/src/lib.rs:10-20` lists the modules —
  `object_store_impl.rs`, `aead_host.rs` (AEAD provider),
  `compression_host.rs`, `state.rs`, `backends/` (incl. the S3 config
  and the read-only s3ro view). `zerofs-cli/` ships a `zerofs`
  binary with `demo` / `bench` / `stdfs` subcommands.
- **Browser deployment of ZeroFS: implied, not implemented here.**
  `zerofs-wasm/README.md:11-28` describes a wasmtime embedded host;
  the component can be run under the browser-wasi path via
  `browser-wasi/` but no explicit ZeroFS-in-browser integration is
  in-tree.
- **s3-wasm = S3 client in WASM.**
  `s3-wasm/wit/world.wit:12-29` — the `s3-lib` world exports
  `s3-types`, `s3-base`, `s3-aws`, imports `wasi:http/outgoing-handler`
  + SigV4 signer. The interface shape (`s3-wasm/wit/s3-base.wit:1-69`)
  passes `endpoint-config`/`credentials`/`bucket`/`key` on every verb
  — it is not drop-in-compatible with the generic object-store
  interface, but a bridge exists.
- **The bridge: `zerofs-wasm/s3-adapter`.**
  `zerofs-wasm/s3-adapter/wit/world.wit:5-16` — exports
  `zerofs:component/object-store@0.1.0`, imports
  `component:s3-wasm/s3-base`, reads bucket/endpoint/credentials via
  `wasi:cli/environment`. This is how a fully-WASM ZeroFS-on-S3
  composition is wired, though the README notes it "composes cleanly;
  see its README for why it doesn't run yet"
  (`zerofs-wasm/README.md:60-62`).
- **wasi-fs-overlay = COW union over `wasi:filesystem`.**
  `wasi-fs-overlay/README.md:1-27` — reads fall through overlay →
  base, writes always land in overlay, deletions use `.wh.<name>`
  whiteout markers. The overlay WIT
  (`wasi-fs-overlay/crates/overlay/wit/world.wit:14-39`) imports two
  `overlay-fs:backing` interfaces and exports `wasi:filesystem`. This
  is the natural place to layer a per-tenant overlay above a shared
  ZeroFS base, though no email-specific config ships.

## Browser storage path

- **`wit/deps/browser-storage/storage.wit:16-60`** — the
  `browser:storage` interface: `get`, `set`, `remove`, `has`, `keys`,
  `clear`, `size`, and `set-string` / `get-string` text-oriented
  helpers; values are opaque bytes, ≤10 MiB per value (line 13-15),
  keys are UTF-8 strings. Backed by IndexedDB with an optional
  TTL-ms on `set` (line 11).
- **Reference JS impl: `browser-storage-js/`.**
  `browser-storage-js/package.json` — `@tegmentum/browser-storage-js
  0.1.0`, Apache-2.0. The current version ships only a *probe*
  (`src/probe.mjs:12-48`) that detects browser `StorageManager`
  capabilities (basic, estimate, estimate-values, usage-details,
  persist, directory). `src/index.mjs:1` exports just `probe` — a
  full key/value store implementation is not yet present. (The
  package description, `package.json:3`, calls it a "Reference JS
  probe (and future impl)".)
- **No digest layer, no streaming, no bucket semantics in
  `browser:storage`.** For email in-browser, this is too thin to be
  the primary blob store — expect to use OPFS (via
  `wasi:filesystem` behind an overlay, or the browser's
  `StorageManager.getDirectory()` the probe detects) or a ZeroFS
  wasm instance fronted by IndexedDB.

## Encryption

- **At the object-store layer: NONE.** No key management, no
  per-tenant keys, no transparent encryption. All three object-store
  impls store cleartext bytes.
- **At the ZeroFS layer: XChaCha20-Poly1305 AEAD on segments.**
  `zerofs-wasm/zerofs-host/src/aead_host.rs:1-82` — native host impl
  of `tegmentum:aead-algorithm/cipher-provider`, hard-coded to
  XChaCha20-Poly1305 (key size 32, line 48-51). The guest declares
  this as an import in `guest/wit/world.wit:121-123`. ZeroFS's own
  `FrameCodec::with_wasm_aead` wires the WIT-imported provider in;
  without a plug the guest's built-in `chacha20poly1305` crate runs
  in-wasm. **This is per-component encryption of the on-disk frame
  format**, not per-tenant key management — ZeroFS derives frame
  keys from its own filesystem keyring, not from caller-supplied
  tenant IDs.
- **No KMS/HSM integration in-tree for the storage path.** The
  broader `pkcs11-wasm/` and `tpm-wasm/` directories exist but are
  not referenced from the blob/object stores (verified by grep for
  `pkcs11|tpm|kms` returning no hits in the object-store crates).
- **In-browser subtle-crypto path**
  (`wit/deps/browser-crypto/crypto.wit`) is available and already
  used elsewhere, but not currently wired into any blob store.

## Guest WIT surface

A guest (wasip2 component) consuming the object-store interface sees
**only `list<u8>` payloads and record/variant values** — no
`resource`, no `input-stream`, no `output-stream` declared on
`zerofs:component/object-store`
(`zerofs-wasm/guest/wit/world.wit:7-111`). An attachment read is
therefore one WIT hop of the full body or N hops of `get-range`.

Streaming is available only by composing in front of the ZeroFS
guest: that component exports `wasi:io/error`, `wasi:io/poll`,
`wasi:io/streams`, `wasi:filesystem/types`, `wasi:filesystem/preopens`
(all 0.2.12) — `guest/wit/world.wit:163-169`. The ZeroFS component
owns those stream resources (line 158-168 comment: "to make the
descriptor's *-via-stream methods work, the component must OWN the
wasi:io stream resources"). A consumer that imports
`wasi:filesystem` sees `input-stream` on `read-via-stream` /
`output-stream` on `write-via-stream` and processes a MIME part
chunk-by-chunk at the WASI boundary.

The Vela blob-store interface exposes the same non-resource shape —
all verbs take/return `list<u8>` and plain records
(`wasmos-blob-store/blob-store.wit:196-235`).

## Deployment variants

The 14-verb `zerofs:component/object-store` is the canonical seam.
The impls that drop in behind it today:

| Backend | Crate / path | Target |
|---|---|---|
| In-memory `BTreeMap` | `crates/wasmos-object-store-memory/src/lib.rs:195-287` | native + browser |
| One-file-per-row disk | `crates/wasmos-object-store-disk/src/lib.rs:213-585` | native only (uses `std::fs`) |
| `object_store` crate (memory / AmazonS3 / any `Arc<dyn ObjectStore>`) | `zerofs-wasm/zerofs-host/src/object_store_impl.rs` + `backends/config.rs:38-50` | native (tokio + reqwest) |
| Fully WASM S3 via `s3-wasm` | `zerofs-wasm/s3-adapter/wit/world.wit:5-16` + `s3-wasm/src/` | WASM composition (noted as "composes cleanly; doesn't run yet", `zerofs-wasm/README.md:38`) |
| Zenoh | Called out as a future provider in `vela-wasm/crates/wasmos-blob-store/src/lib.rs:21-25` ("a Zenoh-fronted distributed store") but no crate in-tree today |
| Browser IndexedDB | Via `browser:storage` (`wit/deps/browser-storage/storage.wit`), not yet wired into the object-store interface |

The multi-backend story is strong *for the generic key→bytes
interface*, but there is no crate today that fronts a browser
IndexedDB with the `zerofs:component/object-store` ABI.

## Gaps for email

Checked against the SYNC-I3/I7 and content-addressed requirements:

- **Streaming write-then-verify (digest computed server side):**
  **not supported** at the object-store ABI. Digests are computed
  caller-side (CAS layers at `compose-core/src/blobs.rs:84` and
  `wasmos-artifact-cache/src/fs_cache.rs:75`) on a fully materialised
  `&[u8]` buffer. No `put-stream(stream<u8>) -> digest` verb
  anywhere in-tree. Big attachments must be buffered whole or
  chunked by a layer the email service builds itself.
- **Multi-part / range reads:** `get-range(path, offset, length) ->
  list<u8>` IS in the WIT
  (`zerofs-wasm/guest/wit/world.wit:49`); `get-range-many` fans N
  ranges into one WIT hop (lines 85-87). But the two reference host
  impls load the whole file and slice
  (`wasmos-object-store-disk/src/lib.rs:317-329`,
  `wasmos-object-store-memory/src/lib.rs:289-294`), so range reads are
  only *really* ranged against the `object_store`-crate driver
  (S3 / native memory), not against the disk reference. For email —
  reading one MIME part out of a 50 MB message — this is a
  **correctness-OK / IO-bad** gap on local storage.
- **Staged-finalize without cross-system transaction:** the CAS
  stores already do temp-file-then-rename
  (`compose-core/src/blobs.rs:97-111`,
  `wasmos-artifact-cache/src/fs_cache.rs:85-91`) — the digest IS the
  cross-system key, so a SQLite row recording `digest` after the
  rename is a valid staged-finalize protocol. But at the
  object-store ABI (which is where ZeroFS lives) there is **no
  two-phase put**: `put` is a single verb that writes-and-names in
  one hop, and the staging path is implicit in ZeroFS's slatedb
  memtable + explicit `fsync` (which seals a segment), not in a
  caller-visible "write to tmp, then rename" API. An email
  submission that wants "written to disk but not yet linked into the
  mailbox" has to invent its own temp-key convention
  (`put("tmp/<uuid>")` then `copy(…)` then `delete(…)`).
- **Size / chunk limits:**
  - `wasmos-object-store-memory` and `wasmos-object-store-disk`:
    **no cap** (bytes flow through `Vec<u8>`/`Bytes`, bounded by RAM
    / disk).
  - `compose-core/FsBlobStore`: per-put cap at
    `blobs.rs:72-82` (`max_size: u64`), caller-configured.
  - `wasmos-artifact-cache/FsCache`: per-artifact cap at
    `fs_cache.rs:52-59` (`with_max_bytes`).
  - `vela-wasm/wasmos-blob-store`:
    `InMemoryBlobStore::with_max_blob_size` (`src/lib.rs:231-244`);
    WIT docs explicitly do NOT enumerate a limit
    (`blob-store.wit:97-103`).
  - `browser:storage`: 10 MiB per value
    (`wit/deps/browser-storage/storage.wit:14-15`).
- **Content-type tagging:** absent from `zerofs:component/
  object-store`; present on `wasmos:blob-store/blob-store` and on
  `s3-wasm` (`s3-base.wit:33` passes `put-object-options`). For an
  email layer that needs to distinguish "raw RFC 5322 bytes" from
  "decoded body" at read time, the primary object-store interface
  alone is insufficient — a sidecar metadata record is required.
- **GC:** nothing in-tree. The email layer must drive its own
  reference-count or mark-sweep against `list-objects` / `list-blobs`.

## Open questions

1. **Which interface wins for email?** Three overlap:
   `zerofs:component/object-store` (14-verb, path-keyed, streams-free),
   `wasmos:blob-store` (six-verb, key-opaque, explicitly non-streaming,
   non-versioned), and the implicit CAS layer under
   `compose-core`/`wasmos-artifact-cache`. The email directive wants
   "content-addressed references, streaming read/write, staged
   finalize" — no single existing interface covers all three. Is the
   expected move to extend `zerofs:component/object-store` with
   `put-stream(stream<u8>) -> digest` + `get-stream(path) ->
   stream<u8>` verbs, or to build a new email-specific ABI?
2. **Where does the digest get computed?** `compose-core` uses
   SHA-256 (`types.wit:6`); `wasmos-artifact-cache` uses blake3 as the
   default (`digest.rs:7`); `v86-component/storage/blob_store.rs:25-28`
   uses SHA-256. Does the email layer standardise on blake3 (faster,
   streams nicely with the `blake3` crate's `Hasher` incremental API)
   or SHA-256 (universal, but no streaming with `sha2::Sha256` without
   per-chunk feeds — which is doable)?
3. **Tenant isolation strategy:** per-tenant key prefix (`t/<id>/…`)
   enforced by a wrapping provider, per-tenant S3 bucket, or per-tenant
   `wasi-fs-overlay` on a shared ZeroFS base? Each has latency / cost /
   operational trade-offs not resolved in-tree.
4. **Browser deployment:** no `zerofs:component/object-store` impl
   targets `browser:storage` today. Does the email service compose
   `wasi-fs-overlay` over a browser-OPFS backing, or ship a
   browser-side ZeroFS that recreates the native stack in-wasm?
5. **Encryption key scope:** ZeroFS's AEAD is per-filesystem; the
   email directive asks for per-tenant keys. Does ZeroFS get one
   filesystem instance per tenant, or does the email layer encrypt
   each attachment envelope independently before `put`?
6. **s3-adapter viability:** `zerofs-wasm/README.md:38` flags that the
   fully-WASM S3 path "composes but is runtime-blocked". What is the
   block, and is it on the email deployment's critical path?
