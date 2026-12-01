# EMAIL-ADR-010 — Local-first materialization and search

**Status:** Accepted (pending audit 03 for FTS5)
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

Three classes of consumer want different trade-offs:
- **Interactive** readers (Vela, a mail client): want sub-second list and
  search even when the provider is slow or offline.
- **Agents / integration workflows**: want deterministic re-reads, replay,
  and offline-safe processing.
- **Analytics / ingest**: want bulk access without hammering the provider.

Satisfying all three from the provider on every call is impossible
(latency, rate limits, availability, privacy of query strings).

## Decision

Synchronized email is **materialized locally** (per the chosen policy,
§10.7) and search runs primarily against the local corpus. Specifically:

- Default materialization: metadata (headers, identities, memberships,
  flags) for everything in-scope, plus body content for a configurable
  recency window; large attachments on demand.
- Alternative policies (full-content, full-archive, on-demand,
  metadata-only) are selectable per account.
- Structured filtering and full-text search use local indexes (SQLite
  FTS5 in the reference implementation). The search API returns results
  "complete relative to the locally indexed corpus" — not "complete over
  all remote email" (§7.4).
- Provider-side search is an **optional explicit** operation, not a silent
  fallback (§14.4). Mixing it with local search would change latency,
  availability, privacy, and completeness without the caller's knowledge.
- Index state (lag, materialized-vs-indexed status) is inspectable so
  callers can tell apart "no matches" from "not yet indexed" (§14.3).

## Consequences

Positive:
- Fast list/search independent of provider health.
- Agents / TIE channels work offline.
- Query strings never hit the provider (privacy benefit).
- Explicit index-lag reporting avoids the "ghost message" problem.

Negative / to manage:
- Local storage grows; retention policies (§12.6) must be configurable.
- Initial-sync materialization policy must not accidentally turn account
  registration into a surprise multi-GB download. Default avoids that.
- FTS5 must be present in the shipped SQLite build (audit 03 confirms).
  If not, two options: (a) escalate as a substrate gap, (b) fall back to
  structured-only search with full-text clearly flagged `unsupported`
  until the substrate ships FTS5. No ad-hoc email-specific indexing
  layer.

## Evidence required

- Audit 03: FTS5 compiled into shipped SQLite? Tokenizer options?
  Transactional index updates?

## References

- Directive §1.1 (local-first principle), §10.7 (initial sync policies),
  §12.6 (retention), §14 (search architecture), §14.4 (remote search)
- Audit `03-persistence.md`
