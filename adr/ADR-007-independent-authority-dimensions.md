# EMAIL-ADR-007 — Independent read, mutation, deletion, and submission authority

**Status:** Accepted (binding on audit 01 for mechanism)
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

A single "email access" permission would conflate several very different
powers: reading someone's correspondence, changing it, deleting it, and
sending mail as them. Each power has different risk, revocation profile,
and audit need. The directive gives 18 permission identifiers (§4.3), with
clear separations.

## Decision

Authority is granted along orthogonal dimensions, per §4.3. Any grant is
the union of specific permissions, and no permission implies another unless
stated:

- **Read**: `email.message.list`, `email.message.read`, `email.message.raw`,
  `email.attachment.read`, `email.search`, `email.mailbox.read`
- **Mutate (non-destructive)**: `email.message.flag`,
  `email.message.move`, `email.mailbox.manage`
- **Deletion**: `email.message.delete` (recoverable) vs
  `email.message.purge` (permanent, independent)
- **Compose / send**: `email.draft.write` vs `email.send` — write never
  implies send (SEND-02 witness)
- **Sync / events**: `email.sync.request`, `email.event.subscribe`
- **Account admin**: `email.account.manage`

Grants carry **constraints** (§4.4): account, mailbox, sender identity,
recipient domain, attachment-size, message-count, date range, storage
quota, network budget, expiration. Constraints are enforced on every
operation, not merely at grant time.

Resource handles are **context-bound** (§4.2): a `message` resource obtained
under account A cannot access account B even if the caller later acquires
an account-B account resource. Handles are not globally transferable bearer
tokens.

Authority is **revalidated** per operation (§7.2), not cached forever on
the resource. This supports revocation of in-flight resources (SEC-05).

## Consequences

Positive:
- A notification service can be granted only send-from-one-sender, matching
  real-world principle of least privilege.
- A document-extractor component can read messages but can't send,
  mutate, or delete.
- Revocation at any dimension immediately affects in-flight handles.

Negative / to manage:
- 18 permission identifiers is a lot; documentation must make grant
  templates (restricted-grant examples per §4.4) easy to compose.
- Permissions must adapt to the existing wasmos policy vocabulary (per
  §4.3: "Implementation must adapt them to the existing WasmOS policy
  vocabulary rather than introducing a competing authorization system").
  Audit 01 identifies that vocabulary.

## Evidence required

- Audit 01: existing wasmos permission namespace, how permissions are
  expressed in grants, how handles bind authority, how revocation
  propagates.

## References

- Directive §4.3 (granularity), §4.4 (restrictions), §7.2 (account resource
  revalidation), §22.2 EMAIL-I3/I4/I5/I6/I16
- Witnesses: SEC-01, SEC-03, SEC-04, SEC-05, SEC-13, SEC-15, SEND-02
