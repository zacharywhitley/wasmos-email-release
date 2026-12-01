# EMAIL-ADR-011 — Language-neutral provider and consumer interfaces

**Status:** Proposed (pending audits 02 and 06)
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

The directive requires that email capabilities be consumable identically
from Rust, JavaScript (Mohabi), Python, and Java (Fiji), and that provider
adapters themselves eventually be implementable as components in multiple
languages without rebuilding the email domain engine (§8.5).

A capability that silently has different behaviour in different languages
breaks the portability promise and doubles the test matrix.

## Decision

- The application-facing surface is defined entirely in **WIT**
  (`wasmos:email` package). Language SDKs are convenience layers over the
  generated bindings. SDKs may not implement independent protocol clients,
  independent authorization, or any other behaviour not reducible to the
  WIT calls.
- The provider adapter contract is also WIT-first. The initial native-Rust
  adapters remain the reference, but the adapter interface is designed so
  that a conforming adapter can be built as a wasm component in any
  supported language.
- A conformance test, run in all four language bindings, exercises the
  same set of email operations and asserts equivalent results (§19.4,
  §26.1).
- Error, pagination, timestamp, and stream types are drawn from a shared
  `wasmos:email/types` interface (and ideally from a wider shared types
  package if audit 02 identifies one).

## Consequences

Positive:
- A Vela JS UI, a TIE Python transform, and a Fiji Java extractor all
  work against the same API.
- Provider-adapter community can grow without touching the wasmos
  substrate.
- Enforcement of security invariants happens at the WIT boundary — one
  place for every language.

Negative / to manage:
- Resource-lifetime idioms differ across languages. Audit 06 identifies
  the current wasmos patterns for resource drop and stream consumption so
  email follows them, not invents them.
- Mohabi, Fiji, and Python runtimes have different async stories; the
  WIT interfaces must avoid shapes that are elegant in one and painful in
  another.
- Polyglot money-test (§19.5) is a hard gate — passing it costs real
  integration effort.

## Evidence required

- Audit 02: WIT conventions (package layout, world composition, resources,
  streams, errors) — email must conform.
- Audit 06: how Rust / JS-Mohabi / Python / Java-Fiji guests actually
  consume existing wasmos capabilities; whether "Mohabi" as named exists
  in the repo.

## References

- Directive §4.1 (capability family), §7 (WIT interface design), §8
  (provider adapter architecture), §19 (polyglot integration), §19.5
  (polyglot money test), §26.1 (test layers)
- Audits `02-wit-conventions.md`, `06-language-bindings.md`
