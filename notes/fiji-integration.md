# Fiji Java WASI-p2 integration — COMPLETE

The Java polyglot leg runs as a **real WASI Preview 2 component**
via Fiji's JVM-as-component, under wasmtime, with byte-equivalent
output to the other five legs.

## How it works

1. `javac Indexer.java` → `Indexer.class` (standard JDK).
2. Compose Fiji's CLI shim with the required bridge stubs:
   - `fiji-jvm-cli.component.wasm` imports `fiji:host-callback-bridge`
     + `fiji:wasmos-dom-bridge`.
   - `wac plug` composes with `fiji-host-bridge-stub.component.wasm`
     and `fiji-wasmos-dom-bridge-stub.component.wasm` → a
     fully-linked `fiji-full-cli.wasm`.
3. `wasmtime run` the composed component with the hotspot JDK
   image preopened at `/fiji-jdk` and the classpath dir preopened
   at `/testdata`.
4. Fiji's HotSpot JVM (compiled to WASI Preview 2) interprets
   `Indexer.class`'s `main()`, which reads stdin + writes stdout
   like the other legs.

Full command:

```shell
wasmtime run -S cli-exit-with-code \
    --dir "fiji-jdk-images/hotspot::/fiji-jdk" \
    --dir "./polyglot::/testdata" \
    --env JAVA_HOME=/fiji-jdk \
    --env FIJI_BOOT_CLASSPATH=/testdata \
    fiji-jvm-cli.wasm Indexer < input.json
```

## Composition recipe

```shell
wac plug fiji-jvm-cli.component.wasm \
    --plug fiji-host-bridge-stub.component.wasm \
    --plug fiji-wasmos-dom-bridge-stub.component.wasm \
    -o fiji-full-cli.wasm
```

## Artifacts

- `polyglot/fiji-jvm-cli.wasm` — composed CLI (13.8 MB)
- `polyglot/fiji-jdk-images/hotspot/` — preopened JDK (symlink to
  Fiji 0.5.2 release).
- Test: `java_wasi_component_runs_in_wasmtime_via_fiji` in
  `tests/polyglot_scenario.rs`.

## Verification

```shell
cargo test -p wasmos-email-component-indexer --test polyglot_scenario \
    java_wasi_component_runs_in_wasmtime_via_fiji
```

Output of the composed component on the test input:

```json
{"message_id":"m-1","seq":0,"kind":"ingested"}
{"message_id":"m-1","seq":1,"kind":"flag-changed"}
```

**Six WASI Preview 2 component polyglot legs total** (Rust / Python
/ JS / Go / C / Java), all byte-equivalent on the IndexEntry shape.
E8 requirement of four component-model legs is met with margin.
