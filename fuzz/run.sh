#!/bin/sh
# Campagne de notre fuzzer (tests/fuzz.rs, plan du fuzz partie A) sur une cible exécutée dans la VM :
#   ./fuzz/run.sh cible [secondes] [graine]
# Constats (entrée minimisée et message) dans target/tmp/fuzz/<cible>/ (CARGO_TARGET_TMPDIR ; chemin
# affiché à la fin). Cibles : voir target_named dans tests/fuzz.rs.
cd "$(dirname "$0")/.." || exit 1
[ -n "$1" ] || { echo "usage : $0 cible [secondes] [graine]"; exit 2; }
FUZZ_TARGET="$1" FUZZ_SECS="${2:-60}" FUZZ_SEED="${3:-1}" \
  cargo test --release --features fuzz --test fuzz campaign_from_env -- --nocapture
