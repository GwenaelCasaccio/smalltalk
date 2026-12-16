#!/bin/sh
# Mesures du typage sur tout le système (épique #214, étape 0) : part de any par genre et par
# paquet, problèmes par genre, temps (analyse, vérification, inférence des résultats, annotations,
# index), classes et méthodes les plus lentes. Temps réels : à comparer sur une même machine.
# Une passe vérifie tout le système (≈ 11 min).
# ./bench/types.sh             le rapport, puis la ligne de base comparée à tests/types/baseline.txt
# ./bench/types.sh --update    le rapport, et la ligne de base réécrite
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin st || exit 1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/types.st" <<'EOF'
Eval [ | s | s := TypeStats system.
  Transcript showCr: s report; showCr: '@@ligne de base'; show: s baseline ]
EOF
./target/release/st "$tmp/types.st" > "$tmp/out.txt" || { cat "$tmp/out.txt"; exit 1; }
sed '/^@@ligne de base$/,$d' "$tmp/out.txt"
sed '1,/^@@ligne de base$/d' "$tmp/out.txt" > "$tmp/baseline.txt"
if [ "$1" = "--update" ]; then
  cp "$tmp/baseline.txt" tests/types/baseline.txt
  echo "ligne de base : $(wc -l < tests/types/baseline.txt) problèmes"
elif diff tests/types/baseline.txt "$tmp/baseline.txt"; then
  echo "ligne de base inchangée"
else
  exit 1
fi
