# EMAIL-ADR-004 — Content, identity, membership, and mutable state are distinct

**Status:** Accepted
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

Many naive email stores conflate what-the-message-is with where-it-lives and
what-flags-are-on-it. This breaks under common real-world conditions:
- Gmail: one message, many labels — "move" has no analogue
- IMAP: UIDVALIDITY reset reassigns UIDs without changing content
- Message-ID collisions and duplicates across accounts
- Local flag changes concurrent with remote label changes

Treating a message as a single mutable row leads to last-write-wins conflict
resolution that silently destroys remote state (directive §11.3).

## Decision

The canonical model separates four orthogonal concerns, each in its own
entity family:

| Concern | Entity | Mutability |
|---|---|---|
| **Content** (bytes, MIME tree, decoded bodies) | `MessageContent`, `MimePart`, `ContentBlob` | immutable (new version → new record) |
| **Identity** (local id, provider id, Message-ID, content digest) | `EmailMessage` + `ProviderMessage` | append-only mapping |
| **Membership** (which mailboxes/labels contain this message) | `MailboxMembership` (many-to-many) | mutable |
| **State** (read/unread, flagged, custom flags) | `MessageState` | mutable |

Four identities distinguished in `EmailMessage`:
1. Local message ID (stable WasmOS reference)
2. Provider message ID (scoped by account; IMAP: account+mailbox+uidvalidity+uid)
3. RFC Message-ID header (nullable, non-unique)
4. Content digest (identity of specific byte representation)

The RFC Message-ID is **never** the primary key.

## Consequences

Positive:
- Marking a message read does not overwrite an unrelated label change.
- Content deduplication (within tenant boundaries) is possible without
  conflating identity.
- UIDVALIDITY reset invalidates provider-identity mappings while preserving
  content and local references.
- Threading (ADR tbd) operates on identity, not content.

Negative / to manage:
- Schema has more joins than a flat table.
- Operations like "show my inbox" require joining message + membership +
  state; indexes must cover this path.

## Enforcement

- Schema migration tests verify no table conflates two of the four
  concerns.
- Property-based test: reducing permissions never increases the set of
  messages a component can see (authorization monotonicity — §26.7).

## References

- Directive §6 (canonical model), §6.3 (message identity), §6.4 (mailbox
  semantics), §11.3 (conflict resolution)
