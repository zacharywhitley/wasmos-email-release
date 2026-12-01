# Standards Ledger

Per directive §9.1: before claiming conformance to any of the following, the
implementation team must verify current errata, extensions, and obsolescence
relationships, and pin the specific published version.

At E0 every row is `unverified` — pinning happens during E1+ as each
subsystem lands.

## Baseline specifications

| Standard | Subject | Status | Pinned revision |
|---|---|---|---|
| RFC 5322 | Internet Message Format | unverified | — |
| RFC 5321 | SMTP protocol semantics | unverified | — |
| RFC 2045 | MIME Part 1: Format of Internet Message Bodies | unverified | — |
| RFC 2046 | MIME Part 2: Media Types | unverified | — |
| RFC 2047 | MIME Part 3: Message Header Extensions (encoded words) | unverified | — |
| RFC 2048 | MIME Part 4: Registration Procedures | unverified | — |
| RFC 2049 | MIME Part 5: Conformance Criteria and Examples | unverified | — |
| RFC 2183 | Content-Disposition | unverified | — |
| RFC 2231 | MIME parameter encoding (extended / continued parameters) | unverified | — |
| RFC 6531 | SMTPUTF8 | unverified | — |
| RFC 6532 | Internationalized email headers | unverified | — |
| RFC 3501 | IMAP4rev1 | unverified | — |
| RFC 9051 | IMAP4rev2 | unverified | — |
| RFC 7162 | IMAP CONDSTORE and QRESYNC | unverified | — |
| RFC 2177 | IMAP IDLE | unverified | — |
| RFC 6154 | IMAP special-use mailboxes | unverified | — |
| RFC 6851 | IMAP MOVE | unverified | — |
| RFC 6409 | Message Submission | unverified | — |
| RFC 8314 | TLS for email submission and access | unverified | — |
| RFC 4422 | SASL | unverified | — |
| RFC 7628 | OAuth SASL mechanisms (XOAUTH2 superseded) | unverified | — |
| RFC 8620 | JMAP Core | unverified | — |
| RFC 8621 | JMAP Mail | unverified | — |
| RFC 1939 | POP3 (deferred) | deferred | — |

## Authentication-related standards (preserve, don't verify independently at E0)

Per §13.7 the service preserves provider-supplied DKIM/SPF/DMARC/ARC results
but does not do independent verification in the baseline. These standards are
recorded here for clarity on what the engine must represent but not evaluate.

| Standard | Subject | Baseline treatment |
|---|---|---|
| RFC 6376 | DKIM | preserve provider result |
| RFC 7208 | SPF | preserve provider result |
| RFC 7489 | DMARC | preserve provider result |
| RFC 8617 | ARC | preserve provider result |
| RFC 8601 | Authentication-Results header | parse, preserve, do not trust by default |

## Provider-specific references (not RFCs)

| Reference | Subject | Status |
|---|---|---|
| Gmail API v1 | message resource, labels, history, watch | unverified |
| Microsoft Graph v1.0 mail | folders, messages, delta tokens, change notifications, immutable IDs | unverified |

## Notes

- RFC 3501 vs 9051: 9051 obsoletes 3501. The IMAP adapter should negotiate
  IMAP4rev2 when available and fall back to rev1; §9.2 requires UID-based
  identity and CONDSTORE/QRESYNC as advanced sync — track which extension
  each test server supports.
- RFC 7628 points to the OAUTHBEARER/XOAUTH2 SASL mechanisms. Gmail and
  Graph both use XOAUTH2-style SASL for IMAP; RFC 7628 formalizes
  OAUTHBEARER and SCRAM-SHA-*-PLUS. Confirm which Gmail/Graph actually
  accept today when the IMAP adapter lands.
- RFC 6409 defines message submission on port 587; RFC 8314 mandates
  TLS. The SMTP submission adapter targets submission, never port 25.
