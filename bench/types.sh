#!/bin/sh
# Mesures du typage sur tout le système (épique #214) : part de any par genre et par paquet,
# problèmes par genre, temps (analyse, vérification, inférence des résultats, annotations, index ;
# ceux des VM enfants additionnés, et le temps écoulé), classes et méthodes les plus lentes, puis
# comparaison des problèmes à la ligne de base tests/types/baseline.txt. Temps réels : à comparer
# sur une même machine. Vérification répartie dans TYPES_JOBS VM enfants (4 par défaut).
# ./bench/types.sh             le rapport, et la comparaison (code 1 si des problèmes nouveaux)
# ./bench/types.sh --update    le rapport, et la ligne de base réécrite
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin st || exit 1
exec ./target/release/st typecheck --all --stats --jobs "${TYPES_JOBS:-4}" --baseline tests/types/baseline.txt "$@"
