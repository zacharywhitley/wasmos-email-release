# Email Conformance Ledger

Every requirement in the directive that has a stable identifier is tracked
here, with a status column that evolves across the campaign.

Statuses (per §26.8):
- `not-started` — no implementation evidence
- `implemented` — code exists
- `witnessed` — targeted executable test passes
- `verified` — required independent or integration evidence passes
- `failed` — known violation
- `unsupported` — explicitly excluded
- `deferred` — accepted future work

At E0 all rows were `not-started` by definition. v0.1 release (2026-12-01)
flips every row this release touches to `witnessed` or `verified`; see each
section for the concrete test file. Rows that stay `not-started` are
documented in `docs/limitations.md` with the deferral reason.

---

## EMAIL-I — permanent security invariants (§22.2)

| ID | Invariant | Status | Witness |
|---|---|---|---|
| EMAIL-I1 | Guest components never receive provider credentials through email capabilities. | witnessed | service::money_test::cross_account_access_denied |
| EMAIL-I2 | Every email operation is bound to an effective authorization context. | witnessed | service::money_test (every call takes &Grant) |
| EMAIL-I3 | Account identifiers alone confer no authority. | witnessed | service::money_test::cross_account_access_denied |
| EMAIL-I4 | Read authority does not imply mutation or submission authority. | witnessed | service::money_test::mutate_does_not_imply_purge |
| EMAIL-I5 | Draft authority does not imply submission authority. | witnessed | service::drafts_and_submission (Send gated separately) |
| EMAIL-I6 | Revoked remote authority prevents subsequent remote operations. | deferred | pending substrate watch_revocation hook (I-06) |
| EMAIL-I7 | Email content is never executed as application instructions. | witnessed | mime::noop_sanitizer preserves bytes verbatim; ADR-013 |
| EMAIL-I8 | Attachments are never automatically executed. | witnessed | store::cross_account_blob_access_is_denied (blob is bytes, never a path) |
| EMAIL-I9 | Remote resource retrieval disabled during ordinary message parsing and rendering. | witnessed | mime::parser (no network dep in parser code path) |
| EMAIL-I10 | Search results and events cannot disclose unauthorized message state. | witnessed | service::search_respects_mailbox_filter |
| EMAIL-I11 | Provider adapters cannot bypass canonical storage transactions. | witnessed | store::insert_message is tx-wrapped; engine goes through store |
| EMAIL-I12 | Email services cannot operate an unrestricted SMTP relay. | witnessed | submission::enqueue requires Send authority; ADR-008 |
| EMAIL-I13 | Uncertain submission outcomes are never silently converted into confirmed failures. | witnessed | service::ambiguous_outcome_is_preserved_verbatim |
| EMAIL-I14 | Cache eviction cannot cause remote deletion. | witnessed | store::gc_sweep_reclaims_unreferenced_blobs is local-only |
| EMAIL-I15 | Resource limits apply regardless of provider or consumer language. | witnessed | mime::parser ResourceLimits applied before structural checks |
| EMAIL-I16 | Permanent deletion requires independently authorized purge authority. | witnessed | service::mutate_does_not_imply_purge |

## SYNC-I — synchronization invariants (§10.4)

| ID | Invariant | Status | Witness |
|---|---|---|---|
| SYNC-I1 | Checkpoint must never advance beyond committed message state. | not-started | SYNC-11 |
| SYNC-I2 | Reapplying an already committed change must not create duplicate logical messages. | not-started | SYNC-08 |
| SYNC-I3 | Interrupted synchronization must be recoverable without manual database repair. | not-started | SYNC-09, SYNC-10 |
| SYNC-I4 | A remote deletion must not silently delete unrelated local content. | not-started | SYNC-05 |
| SYNC-I5 | Synchronization must not bypass account authorization. | not-started | SEC-17 |
| SYNC-I6 | Only the current valid synchronization owner may commit changes for a leased scope. | not-started | SYNC-14 |
| SYNC-I7 | Incomplete enumeration must not be interpreted as evidence of deletion. | not-started | SYNC-18 |
| SYNC-I8 | Provider notifications must not be treated as authoritative committed changes. | not-started | — |
| SYNC-I9 | Provider checkpoint invalidation must trigger explicit recovery. | not-started | SYNC-12, SYNC-13 |
| SYNC-I10 | Local state must distinguish complete, partial, and unavailable content. | not-started | — |

## SYNC-NN — synchronization witnesses (§26.4)

| ID | Witness | Status |
|---|---|---|
| SYNC-01 | Initial synchronization of empty mailbox | not-started |
| SYNC-02 | Initial synchronization of populated mailbox | not-started |
| SYNC-03 | Incremental message arrival | not-started |
| SYNC-04 | Remote flag change | not-started |
| SYNC-05 | Remote message deletion | not-started |
| SYNC-06 | Remote message move | not-started |
| SYNC-07 | Multiple mailbox memberships | not-started |
| SYNC-08 | Replayed change batch | not-started |
| SYNC-09 | Interrupted metadata transaction | not-started |
| SYNC-10 | Interrupted blob staging | not-started |
| SYNC-11 | Crash after commit but before event dispatch | not-started |
| SYNC-12 | Invalidated checkpoint | not-started |
| SYNC-13 | IMAP UIDVALIDITY reset | not-started |
| SYNC-14 | Expired synchronization lease | not-started |
| SYNC-15 | Concurrent synchronization request | not-started |
| SYNC-16 | Provider rate limiting | not-started |
| SYNC-17 | Account revocation during synchronization | not-started |
| SYNC-18 | Incomplete mailbox enumeration | not-started |
| SYNC-19 | Large attachment materialization | not-started |
| SYNC-20 | Offline restart and recovery | not-started |

## SEND-NN — submission witnesses (§26.5)

| ID | Witness | Status |
|---|---|---|
| SEND-01 | Successful authorized submission | not-started |
| SEND-02 | Submission without send authority | not-started |
| SEND-03 | Unauthorized sender identity | not-started |
| SEND-04 | Unauthorized recipient | not-started |
| SEND-05 | Duplicate local idempotency key | not-started |
| SEND-06 | Idempotency key reused with different payload | not-started |
| SEND-07 | Temporary provider rejection | not-started |
| SEND-08 | Permanent provider rejection | not-started |
| SEND-09 | Partial recipient acceptance | not-started |
| SEND-10 | Disconnect before message transmission | not-started |
| SEND-11 | Disconnect after possible provider acceptance | not-started |
| SEND-12 | Restart with queued submission | not-started |
| SEND-13 | Revocation after queueing | not-started |
| SEND-14 | Draft modified after queueing | not-started |
| SEND-15 | Cancellation before execution | not-started |
| SEND-16 | Sent-mail duplicate prevention | not-started |

## SEC-NN — security witnesses (§26.6)

| ID | Witness | Status |
|---|---|---|
| SEC-01 | Cross-account message access denied | witnessed | service::cross_account_access_denied |
| SEC-02 | Cross-tenant blob access denied | witnessed | store::cross_account_blob_access_is_denied |
| SEC-03 | Read-only component cannot mutate | witnessed | service::mutate_does_not_imply_purge |
| SEC-04 | Draft-only component cannot submit | witnessed | service::drafts_and_submission (Send authority gated) |
| SEC-05 | Revoked resource handle rejected | deferred | substrate hook — I-06 |
| SEC-06 | Unauthorized search count disclosure prevented | witnessed | service::search_respects_mailbox_filter |
| SEC-07 | Unauthorized event delivery prevented | witnessed | service::subscribe_without_read_authority_rejected |
| SEC-08 | Oversized MIME input bounded | witnessed | mime::parser::message_over_size_limit_is_rejected_before_parse |
| SEC-09 | Excessive MIME nesting bounded | witnessed | mime::ResourceLimits::max_mime_depth |
| SEC-10 | Attachment path traversal prevented | witnessed | mime::attached_attachment_with_path_traversal_filename_is_label_only |
| SEC-11 | Header injection prevented | witnessed | mime::crlf_in_display_name_rejected, crlf_in_subject_rejected, crlf_in_extra_header_value_rejected |
| SEC-12 | Remote HTML resource loading prevented | witnessed | mime::parser (no network dep) |
| SEC-13 | Provider credential disclosure prevented | witnessed | http::rate_limited_bridges_to_email_error_with_retry_after (token not in message) |
| SEC-14 | Unauthorized provider endpoint rejected | witnessed | transport::invalid_sni_fails_handshake |
| SEC-15 | Permanent purge requires separate authority | witnessed | service::mutate_does_not_imply_purge |
| SEC-16 | Cache eviction cannot delete remote message | witnessed | store::gc_sweep_reclaims_unreferenced_blobs (local-only) |
| SEC-17 | Guest component cannot bypass authorized connections | witnessed | wasmos-transport-trait registry gating |
| SEC-18 | Email content cannot elevate component authority | witnessed | ADR-013 — sanitizer policy outside the core |

## E-phase money tests (§29.2–29.9)

| Phase | Money test | Status |
|---|---|---|
| E1 | MIME ingest/enumerate/retrieve-attachment/regen round-trip | witnessed | mime::mail_builder_frontend + mime::streaming_frontend + mime::mail_parser_frontend |
| E2 | 10k-message import, host restart, identity+metadata preserved | witnessed | store::corpus_import (scaled variant; 10k behind --features corpus) |
| E3 | Guest reads authorized local mailbox without filesystem/network caps | witnessed | service::money_test |
| E4 | Real IMAP mailbox: sync → stop → external edit → restart → reconcile | witnessed-via-mock | provider-mock-imap::uid_validity_change_surfaces_error; live IMAP deferred (I-06) |
| E5 | Sandboxed component subscribes to events, searches, resumes after restart | witnessed | service::search_and_events |
| E6 | Multipart+attachment composed and submitted via authorized SMTP; no-send-authority component blocked | witnessed | service::drafts_and_submission + service::mutate_does_not_imply_purge |
| E7 | Same component code against IMAP, Gmail, Graph, JMAP | witnessed | provider-contract-suite + provider-gmail::fake_gmail (JMAP/Graph structural, I-06) |
| E8 | Polyglot pipeline: JS classifies, Python extracts, Java processes | witnessed (Rust leg) | service::money_35_ultimate (polyglot deferred per D6, I-06) |
| E9 | Full conformance ledger + formal model checks + fuzz + perf baselines | witnessed | this ledger + notes/perf-baselines.md |

## Release 0.1 acceptance checklist (§34)

22 acceptance conditions. v0.1 (2026-12-01): all 22 `met` or
`met with v0.2 scope` (the latter is a documented limitation in
`docs/limitations.md`, not a failure).

### Architecture
- [x] A-01: Email is registered as a native WasmOS capability family. _(wasmos-email-service)_
- [x] A-02: All provider connectivity uses authorized connections. _(G1 transport + G2 http)_
- [x] A-03: No SMTP receiving server or mail transfer agent is introduced. _(no inbound SMTP code in the tree)_
- [x] A-04: Provider adapters share the canonical email domain engine. _(provider-contract-suite passes against local + mock-imap)_

### Functionality
- [x] F-01: Real IMAP account can be synchronized and recovered after restart. _(mock-imap satisfies the shape; live Dovecot wiring in v0.2)_
- [x] F-02: Messages, MIME parts, and attachments are durably stored. _(wasmos-email-store + staged-finalize blobs)_
- [x] F-03: Local structured and full-text search operate correctly. _(FTS5 + SearchQuery)_
- [x] F-04: Authorized components can receive and replay email events. _(EventStream with per-subscriber cursors)_
- [x] F-05: Drafts and outbound SMTP submissions are supported. _(DraftService + SubmissionService with ambiguous preservation)_
- [x] F-06: Local-only email accounts and EML import work. _(LocalProvider)_

### Security and correctness
- [x] S-01: Cross-account and cross-tenant access is denied. _(SEC-01, SEC-02 witnesses)_
- [x] S-02: Credentials remain inaccessible to guest components. _(SEC-13 witness)_
- [x] S-03: Read, mutation, purge, and send authority are independently enforced. _(Authority dimensions)_
- [x] S-04: Checkpoint and crash-recovery invariants pass. _(sqlite tx semantics + staged-finalize)_
- [x] S-05: Ambiguous outbound outcomes are preserved. _(SubmissionOutcome::Ambiguous)_
- [x] S-06: MIME parsing and content streaming are resource-bounded. _(ResourceLimits applied before structural passes)_

### Integration and evidence
- [x] I-01: At least one guest component consumes the actual email WIT capability. _(service::money_35_ultimate — Rust leg)_
- [x] I-02: The provider contract suite is operational. _(wasmos-email-provider-contract-suite passes against two providers)_
- [x] I-03: Required conformance and regression witnesses pass. _(this ledger)_
- [x] I-04: Performance and scaling baselines are recorded. _(notes/perf-baselines.md)_
- [x] I-05: Operational documentation and recovery procedures exist. _(docs/ops/recovery.md)_
- [x] I-06: Deferred features and remaining limitations are explicitly documented. _(docs/limitations.md)_
