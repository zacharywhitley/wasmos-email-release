# EMAIL-ADR-013 — Original MIME preservation and untrusted content handling

**Status:** Accepted
**Date:** 2026-11-30
**Campaign:** EMAIL-1

## Context

Email content is adversarial. Real-world MIME is malformed, encoded with
unusual charsets, deeply nested, contains executable content, remote
resource references in HTML, tracking pixels, header-injection payloads,
and (recently) prompt-injection attempts aimed at LLM-based consumers. A
sync pipeline that silently discards unknown parts, rewrites headers, or
"fixes" malformed structure destroys evidentiary value and sometimes
creates new vulnerabilities.

Also: provider APIs differ on whether they expose the original wire
representation. Some return a reconstructed MIME; some return parsed
JSON. A store that cannot tell them apart loses forensic fidelity.

## Decision

Content handling rules:

1. **Preserve** the original raw RFC 5322 byte stream whenever the provider
   makes it available, in a content-addressed blob (ADR-005). Record
   explicitly when it is unavailable (§6.5 last paragraph).
2. **Never represent a reconstructed message as the original.** The
   `raw-message` body kind is served only from preserved blobs, not from
   regenerated MIME.
3. **Record** parse diagnostics as structured warnings tied to the message;
   never silently drop unknown headers or MIME parts (§13.2).
4. **Bound** parsing resource use: total size, header count, individual
   header length, nesting depth, part count, decoded size, charset
   expansion ratio, CPU/memory, recursion through `message/rfc822` (§13.4).
   Compressed attachments are not auto-decompressed during ordinary ingest.
5. **Treat HTML as untrusted input.** Default parsing path does not execute
   scripts, load remote images, resolve external CSS, follow links, or
   perform network requests. Sanitization is an explicit separate pass that
   does not modify the archived original (§13.5).
6. **Treat attachments as metadata and bytes, never as filenames.** Name
   is preserved but the storage key is content-addressed. No automatic
   extraction, no automatic executable invocation (§13.6, SEC-10).
7. **Treat attachment-embedded instructions and inbound DKIM/SPF/DMARC
   results as preservable data, not trust claims** (EMAIL-I7, §13.7):
   provider-supplied Authentication-Results is parsed and preserved, never
   silently trusted to confer authority on a component.
8. **Prevent header injection** at generation time (§16.2, SEC-11): typed
   header construction, CRLF rejection in field values, encoded-word
   application on non-ASCII headers.

## Consequences

Positive:
- Archive remains forensically usable.
- Prompt-injection, header-injection, oversized/deeply-nested MIME, and
  tracking-pixel vectors are addressed at the parse layer, not the UI
  layer.
- A security application can consume the raw byte stream for its own
  analysis without the sync pipeline having pre-filtered it.

Negative / to manage:
- Preservation inflates storage; retention and dedup (within tenants) help.
- HTML sanitization policy becomes an application concern — Vela renders
  constrained HTML; an agent may consume plain text; the core engine ships
  no "one true" sanitizer, only the hooks.

## References

- Directive §6.5 (content representation), §13 (MIME processing), §13.4
  (resource limits), §13.5 (HTML), §13.6 (attachments), §13.7
  (authentication metadata), §16 (composition), §22 (threat model),
  §22.2 EMAIL-I7/I8/I9/I15
- Witnesses: SEC-08, SEC-09, SEC-10, SEC-11, SEC-12, SEC-18
