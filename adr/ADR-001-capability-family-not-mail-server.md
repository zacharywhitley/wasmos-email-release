# EMAIL-ADR-001 — Email is a WasmOS capability family, not a mail server

**Status:** Accepted
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

WasmOS serves as foundational platform infrastructure for applications and
WebAssembly components. Email is a widely consumed external information
system, but the organization already owns separate applications that take on
mail-server responsibilities (inbound SMTP, MX hosting, relay policy, webmail
UIs). Mixing those into WasmOS itself would both bloat the platform and
couple it to a specific operational posture.

The directive (§2.2) is explicit about this boundary and permanent (§2.3):

> WasmOS shall not become an internet-facing mail server.
>
> WasmOS must not acquire a production dependency on a complete external
> mail server.

## Decision

WasmOS ships **email client infrastructure as a capability family** named
`wasmos:email`, consumable by authorized WebAssembly components through WIT
interfaces. It does not ship any of the following:

- Inbound SMTP listener
- Internet mail routing / MTA behaviour
- Public IMAP, JMAP, or SMTP server
- MX hosting or DNS mail administration
- Webmail UI, email marketing, mailing-list management

Applications built on top (Vela, TIE, future mail-server apps) own those
responsibilities and may consume WasmOS email capabilities to implement them.

## Consequences

Positive:
- Clear ownership boundary; platform stays small.
- Lets a future "Vela mail client" or "wasmos mail server application" use
  the same email storage, MIME, search, submission, and authorization
  machinery WasmOS already provides.
- Avoids hostile internet-facing surface in the platform itself.

Negative / to manage:
- The term "email" is often conflated with "mail server"; documentation and
  release notes must be explicit about the scope.
- SMTP submission capability (allowed) looks superficially like SMTP server
  capability (forbidden); the distinction is enforced in §2.3 and
  ADR-008.

## Enforcement

Per §31.1, CI performs architecture checks for:
- No inbound SMTP listener in the service-registration graph
- No general MTA behaviour (MX resolution for autonomous delivery)
- No unrestricted relay path

The CI rule must not simply prohibit the substring `smtp` — SMTP submission
is permitted. The check targets service registration and dependency graph
shape, not token-level grep.

## References

- Directive §1 (executive summary), §2.1 (in scope), §2.2 (out of scope),
  §2.3 (SMTP boundary), §31.1 (permanent CI enforcement)
- ADR-008 — SMTP submission without SMTP server
