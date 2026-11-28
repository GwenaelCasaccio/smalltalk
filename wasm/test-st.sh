#!/bin/sh
# Suite Smalltalk (`tests/stl`) sous Node (wasm32-wasip1, sans la feature native) : sans fils sous
# WASI, le harnais est séquentiel ; on lance donc N processus Node (par défaut un par cœur), chacun
# avec sa part des programmes (STL_SHARD=k/N). Échecs et durées dans target/wasm-st/.
#   ./wasm/test-st.sh [N]
cd "$(dirname "$0")/.." || exit 1
n=${1:-$(nproc 2>/dev/null || echo 4)}
export CARGO_TARGET_WASM32_WASIP1_RUNNER="node --no-warnings $PWD/wasm/wasi-run.mjs"
cargo test --release --target wasm32-wasip1 --no-default-features --test smalltalk --no-run || exit 1
out=target/wasm-st
rm -rf "$out" && mkdir -p "$out"
k=0
while [ "$k" -lt "$n" ]; do
  STL_SHARD="$k/$n" STL_TIMES=1 cargo test --release --target wasm32-wasip1 --no-default-features \
    --test smalltalk smalltalk_programs -- --nocapture > "$out/part-$k.txt" 2>&1 &
  k=$((k + 1))
done
wait
fail=0
for f in "$out"/part-*.txt; do
  if ! grep -q "test result: ok" "$f"; then
    fail=1
    echo "== $(basename "$f")"
    grep -E "^ÉCHEC|panicked|RuntimeError" "$f" | head -20
  fi
done
total=$(grep -h " s  " "$out"/part-*.txt | wc -l)
echo "programmes exécutés : $total"
[ "$fail" = 0 ] && echo "tout passe" || exit 1
