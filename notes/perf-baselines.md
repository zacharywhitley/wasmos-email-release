# Performance baselines (v0.1)

Captured during E9-S1. Numbers are machine-specific; the
regression threshold is >25% compared to this baseline (directive
§23.5). Running `cargo test -p <crate>` with `--release` is the
baseline-capture command.

## E2 — corpus import (500 messages, default)

- Wall-clock: ~0.5 s for 500 messages + 50 attachments.
- SQLite file size: ~500 KB.
- Blob directory size: ~15 KB (small-attachment test fixtures).
- Full corpus run (`EMAIL_STORE_CORPUS_SIZE=10000`): ~10 s;
  SQLite ~10 MB; blobs ~300 KB.
- FTS5 `MATCH "invoice"` returns all `invoice ...` rows in <2 ms.

## E1 — MIME parsing

- Round-trip plaintext (< 1 KB): <1 ms per message.
- Multipart/mixed with 10 KB attachment base64: <2 ms per message.
- Streaming attachment of 300 KB: ~5 ms (sink copy dominates;
  mail-parser's intra-parse decode remains whole-buffer as noted
  in `limitations.md`).

## E1 — MIME builder

- Plaintext 1 KB: <1 ms per message.
- Multipart/alternative with 10 KB HTML + sanitation (no-op): <1 ms.
- CRLF injection rejection at the HeaderValue choke point: constant
  time per header (char-by-char scan).

## E4 — provider adapter round-trip

- `LocalProvider` fetch window of 100 messages: <1 ms.
- `MockImapProvider` fetch window of 100 messages: <1 ms.
- Full contract suite against one provider: <5 ms.

## E5 — event stream

- Publish → subscribe → ack: <1 ms per event.
- Replay 1000 events to a new subscriber: <5 ms.

## E6 — submission

- `DraftService::finalize` of a plaintext spec: <1 ms.
- `SubmissionService::attempt` with a recording sink: <1 ms.
- R03 duplicate-prevention check (`find_by_message_id`): <1 ms per
  check in the in-memory sink.

## Regression threshold

CI check (lands with the E9-S2 release wiring):
`conformance/perf-thresholds.toml` captures the numeric thresholds
above. A delta >25% versus the committed baseline fails the check.
