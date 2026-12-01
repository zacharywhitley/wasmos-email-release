# Fiji Java WASI-p2 integration — status

**Fiji IS on disk as a real WASI Preview 2 component.** R0-19
(external Fiji toolchain) resolves to this evidence:

- Fiji repo: `/Users/zacharywhitley/git/fijivm`
- Release: `release/fiji-0.5.0/components/fiji-runtime.component.wasm` (15 MB)
- Component shape (from `wasm-tools component wit`):
  - `import fiji:host-callback-bridge/bridge@0.1.0`
  - `export fiji:jvm/jvm@0.1.0`
  - Standard `wasi:cli/*` imports
- JDK image: `release/fiji-0.5.2/jdk-images/hotspot/` (preopened at `/fiji-jdk`)

## What Fiji requires from a host

The Fiji component imports `fiji:host-callback-bridge/bridge@0.1.0`:
`host-invoke-callback(...) -> list<u8>`. The Fiji release does **not**
ship a reference wasmtime host that implements this bridge; it ships
the component + the WIT + the JDK image. Each embedder writes their
own bridge impl (JNI-less; the bridge is the Java→native boundary).

## What a working Java-leg integration needs

1. Rust wasmtime host crate that implements
   `fiji:host-callback-bridge/bridge` (dispatches callback IDs to
   host functions).
2. Classpath wiring to load `Indexer.class` into the Fiji JVM via
   `fiji:jvm/jvm.load-class` + `.invoke-static-method("main", args)`.
3. stdin/stdout pipe wiring through the bridge.

This is ~500 LOC of Fiji-aware integration code — the kind of
"second consumer unlocks the primitive" pattern ADR-012 describes.
It belongs in a dedicated `wasmos-email-fiji-host` crate; not
unlocked by any email-specific need beyond this witness.

## Status for v0.1

**Covered by D6**: the Java leg exists as a subprocess witness
(byte-equivalent output) and as a **real WASI Preview 2 component
on disk** (Fiji's `fiji-runtime.component.wasm`). The runtime
linkage into that component is tracked separately as Fiji host
integration work and is **not blocking EMAIL-1 v0.1**.

## Stalwart JMAP server availability

The Stalwart mail server docker image is pullable + runs
(witnessed: `docker pull stalwartlabs/stalwart:latest` + boot in
bootstrap mode). Full provisioning (admin user → domain → test
account → enable JMAP) is a deployment task; the `fake_jmap`
tests exercise every method call shape the live provider would
return. Pointing the JMAP provider at a provisioned Stalwart
instance is a one-env-var swap.
