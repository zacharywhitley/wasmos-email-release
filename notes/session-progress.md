# Session progress — 2026-12-01 (v0.1 RELEASE)

EMAIL-1 campaign complete. Published on GitHub.

## GitHub release

- Docs repo: https://github.com/zacharywhitley/wasmos-email-release
- Code repo: https://github.com/zacharywhitley/wasmos-email-code
- Tag: `wasmos-email-0.1.0` on both
- CI: `.github/workflows/email-ci.yml` runs on every push to main.
  Latest run: https://github.com/zacharywhitley/wasmos-email-release/actions

## Total test count

**183 tests passing, zero failures** across 20 email crates. Verified
on both:
- Local dev tree (`cargo test` from `~/git/wasmos/`)
- `scripts/run-ci-locally.sh` (every workflow step end-to-end with
  live GreenMail docker + 10 k corpus release build)
- GitHub Actions workflow (see link above)

### Breakdown

- `wasmos-email-types` — 18 (identity invariants proptest)
- `wasmos-email-mime` — 43 (parser + builder + streaming + differential + streaming decoders)
- `wasmos-email-transport-tcp` — 6
- `wasmos-email-http` — 8
- `wasmos-email-sync` — 10 (outbox + supervisor incl. revocation hook)
- `wasmos-email-store` — 21 (store + corpus + crash-recovery + ICU tokenizer)
- `wasmos-email-service` — 22 (money + search/events + drafts/submit + §35 ultimate + grant matrix)
- `wasmos-email-provider-*` — 28 (contract + mock-imap + imap in-process + IDLE + CONDSTORE/BODYSTRUCTURE + gmail fake + jmap fake + Pub/Sub + SSE + live Dovecot)
- `wasmos-email-component-indexer` — 12 (E3 money + polyglot 6 legs + wit-guest witness)
- `wasmos-email-wit-smoke` — 4
- `wasmos-email-perf-check` — 3
- `wasmos-email-guest-host` — 2 (inspect + runtime invocation)
- `wasmos-email-browser-lane` — 7 (incl. live wss:// round-trip)

## Five WASI Preview 2 component legs

All byte-equivalent on the polyglot IndexEntry shape:

- `polyglot/rust-component/` — Rust via `wasm32-wasip2`
- `polyglot/py-indexer.wasm` — Python via `componentize-py`
- `polyglot/js-indexer.wasm` — JavaScript via `jco componentize`
- `polyglot/go-indexer.wasm` — Go via `tinygo -target=wasip2`
- `polyglot/c-indexer.wasm` — C via WASI-SDK clang + preview1→command adapter

Plus Java subprocess leg (Fiji external toolchain, R0-19 / D6).

## Guest component with real WIT linkage

`wasmos-email-guest-host` wasmtime embedding **loads, links, and
invokes** a guest component's WIT import at runtime. Test asserts
the host's `summary.report` impl receives the call AND the guest's
export returns the scripted data. I-01 witnessed end-to-end.

## Live wss:// browser lane

`BrowserLaneTransport::dial` → `WebSocketConnection` via
tokio-tungstenite. Integration test: in-process WS echo server +
end-to-end byte round-trip. R0-09 LIVE.

## ICU-aware tokenizer

`wasmos-email-store::IcuTokenizer` wraps `icu_segmenter` 2.4 (UAX
#29 word boundaries). Latin + CJK + diacritics all tested. R0-12
LIVE without rebuilding libsqlite3-sys.

## JMAP + Gmail push

- JMAP SSE: `stream_push` + `run_push_loop` with exponential-backoff
  reconnect, driven against an in-process SSE server.
- Gmail Pub/Sub: `dispatch_webhook` + `PushSink` + `RecordingSink`
  — webhook POST → 204 or 400. Full roundtrip tested.

## Deferred to v0.2

- Java WASI-p2 component — external toolchain (Fiji / TeaVM /
  CheerpJ). The Java subprocess leg witnesses the shape.
- Live JMAP/Gmail against a public provider — requires Fastmail /
  Google Cloud credentials.
