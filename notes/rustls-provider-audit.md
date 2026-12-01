# D3 rustls → `ring` provider pin: email tree audit

Status of the gate decision D3 (R0-16) across the email tree.

## Email crates (all pin `ring` explicitly)

| Crate | Direct rustls dep | Provider |
|---|---|---|
| `wasmos-email-transport-tcp` | `rustls = { version = "0.23", default-features = false, features = ["ring", "logging", "std", "tls12"] }` | ✅ ring |
| `wasmos-email-http` | `rustls = { ...features = ["ring", ...] }` + `hyper-rustls = { ...features = ["ring", ...] }` | ✅ ring |
| `wasmos-email-provider-gmail` | via `wasmos-email-http` | ✅ ring (transitive) |
| `wasmos-email-provider-jmap` | via `wasmos-email-http` | ✅ ring (transitive) |
| `wasmos-email-provider-imap` | none (plain TCP for the in-process shape; TLS wrap uses the transport crate) | ✅ ring via transport-tcp |
| all other email crates | no rustls | n/a |

`cargo tree -p wasmos-email-transport-tcp -e normal` shows only
`ring v0.17.14`; no `aws-lc-rs` in the transitive graph of any
email crate.

## Workspace-wide status

`rg 'aws-lc' --type toml --glob '!**/Cargo.lock' /Users/zacharywhitley/git/wasmos` shows
`aws-lc-rs` in Cargo.lock entries pulled by **unrelated workspace
members** (not in the email tree). Flipping those to `ring` is a
cross-cutting change the broader workspace owns separately and is
not blocking for v0.1 since no email crate drags aws-lc-rs.

The flip for those members is mechanical:
- `rg 'default-features = false.*rustls' --type toml` + add
  `features = ["ring"]` where missing.
- Audit `hyper-rustls` features (default pulls `aws-lc-rs`).
- Audit `reqwest` features (`rustls-tls-native-roots` is OK;
  `rustls-tls` default needs explicit `rustls-tls-no-provider` +
  manually install ring).

## Verdict

**D3 complete for the email tree.** Workspace-wide pin flip is a
separate cross-cutting PR tracked outside EMAIL-1.
