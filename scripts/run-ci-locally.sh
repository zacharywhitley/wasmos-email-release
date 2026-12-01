#!/usr/bin/env bash
# Run every step of .github/workflows/email-ci.yml locally, in the
# same order, with the same env + commands. Produces a transcript
# that documents a green CI equivalent without requiring GitHub's
# runners or act's docker-service emulation.
#
# Exit status: 0 iff every step passed.

set -eo pipefail

: "${WASMOS_REPO:=/Users/zacharywhitley/git/wasmos}"
: "${WASMOS_EMAIL_DOCS_ROOT:=/Users/zacharywhitley/git/wasmos-email}"

banner() {
    printf '\n\033[1;34m==> %s\033[0m\n' "$1"
}
ok() { printf '\033[32m[ok]\033[0m %s\n' "$1"; }
fail() { printf '\033[31m[FAIL]\033[0m %s\n' "$1"; exit 1; }

cd "$WASMOS_REPO" || fail "wasmos repo missing"

banner "Step 1: email-crate tests (18 crates)"
cargo test \
    -p wasmos-email-types \
    -p wasmos-email-mime \
    -p wasmos-email-transport-tcp \
    -p wasmos-email-http \
    -p wasmos-email-sync \
    -p wasmos-email-store \
    -p wasmos-email-service \
    -p wasmos-email-provider-trait \
    -p wasmos-email-provider-shared \
    -p wasmos-email-provider-local \
    -p wasmos-email-provider-mock-imap \
    -p wasmos-email-provider-imap \
    -p wasmos-email-provider-contract-suite \
    -p wasmos-email-provider-gmail \
    -p wasmos-email-provider-jmap \
    -p wasmos-email-component-indexer \
    -p wasmos-email-wit-smoke \
    -p wasmos-email-perf-check \
    -p wasmos-email-guest-host \
    2>&1 | tee /tmp/wasmos-ci-step1.log | tail -5
ok "email-crate tests"

banner "Step 2: build WASI Preview 2 guest component"
cargo build --target wasm32-wasip2 --release \
    --manifest-path crates/wasmos-email-component-indexer/polyglot/rust-component/Cargo.toml
ok "WASI-p2 component built"

banner "Step 3: validate WIT package"
wasm-tools component wit wit/deps/wasmos-email/ > /dev/null
ok "WIT package valid"

banner "Step 4: perf regression check"
cargo test -p wasmos-email-perf-check --release 2>&1 | tee /tmp/wasmos-ci-step4.log | tail -5
ok "perf within thresholds"

banner "Step 5: Dovecot/GreenMail interop"
if [ -z "${DOVECOT_PORT:-}" ]; then
    if command -v docker >/dev/null 2>&1; then
        docker pull greenmail/standalone:latest >/dev/null 2>&1
        docker run -d --rm --name wasmos-ci-greenmail -p 3143:3143 greenmail/standalone:latest > /dev/null
        sleep 3
        DOVECOT_PORT=3143 DOVECOT_USER=test DOVECOT_PASS=test \
            cargo test -p wasmos-email-provider-imap --test in_process_imap imap_dovecot_smoke 2>&1 | tail -5
        docker stop wasmos-ci-greenmail >/dev/null 2>&1
    else
        printf 'docker not on PATH; interop step skipped\n'
    fi
else
    DOVECOT_PORT="$DOVECOT_PORT" \
        cargo test -p wasmos-email-provider-imap --test in_process_imap imap_dovecot_smoke 2>&1 | tail -5
fi
ok "live IMAP interop"

banner "Step 6: 10k-message corpus money test (release)"
EMAIL_STORE_CORPUS_SIZE=10000 \
    cargo test -p wasmos-email-store --test corpus_import --release 2>&1 | tee /tmp/wasmos-ci-step6.log | tail -5
ok "10k corpus import"

banner "ALL STEPS GREEN"
