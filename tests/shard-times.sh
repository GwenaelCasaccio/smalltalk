#!/usr/bin/env bash
# Remakes tests/shard-times.txt from the unit times of GC-verified runs of variantes.yml
# (artifacts shard-times-k, written by ST_SHARD_TIMES).
#
#   tests/shard-times.sh RUN_ID...      e.g. the last successful runs of `gh run list --workflow variantes.yml`
#
# Each unit gets the median of its times over the given runs. A suite cut in parts keeps its cut
# (the `sunit/f.st#k/m` keys of the current table): when the runs measured it whole, each part gets
# the whole time divided by m. Units whose file is gone are dropped; a unit without a measure keeps
# its current line. Needs `gh` (authenticated).
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 1 ] || { echo "usage: $0 RUN_ID..." >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for run in "$@"; do
  gh run download "$run" --pattern 'shard-times-*' -D "$tmp/$run"
done
find "$tmp" -name shard-times.txt -exec cat {} + > "$tmp/all.txt"
{
  for f in tests/stl/*.st; do echo "stl/${f##*/}"; done
  for f in tests/sunit/*.st; do echo "sunit/${f##*/}"; done
  for f in tests/features/*.feature; do echo "features/${f##*/}"; done
} > "$tmp/units.txt"
cp tests/shard-times.txt "$tmp/current.txt"
LC_ALL=C awk -v units="$tmp/units.txt" -v current="$tmp/current.txt" '
  BEGIN {
    while ((getline u < units) > 0) exists[u] = 1
    while ((getline l < current) > 0) {
      split(l, f, " "); old[f[2]] = f[1]
      if (match(f[2], /#[0-9]+\/[0-9]+$/)) {
        base = substr(f[2], 1, RSTART - 1); m = substr(f[2], index(f[2], "/") + 1) + 0
        if (m > cut[base]) cut[base] = m
      }
    }
  }
  { n[$2]++; t[$2, n[$2]] = $1 + 0 }
  function median(k,    i, j, c, v, tmpv) {
    c = n[k]
    for (i = 1; i <= c; i++) v[i] = t[k, i]
    for (i = 2; i <= c; i++) for (j = i; j > 1 && v[j - 1] > v[j]; j--) { tmpv = v[j]; v[j] = v[j - 1]; v[j - 1] = tmpv }
    return (c % 2) ? v[(c + 1) / 2] : (v[c / 2] + v[c / 2 + 1]) / 2
  }
  function base_of(k) { return match(k, /#[0-9]+\/[0-9]+$/) ? substr(k, 1, RSTART - 1) : k }
  END {
    # whole measures first, so that measures of the parts themselves replace them
    for (k in n) {
      if (!(k in exists)) continue
      if (k in cut) for (i = 0; i < cut[k]; i++) out[k "#" i "/" cut[k]] = median(k) / cut[k]
      else out[k] = median(k)
    }
    for (k in n) {
      b = base_of(k)
      if (k != b && (b in cut) && k ~ ("#[0-9]+/" cut[b] "$")) out[k] = median(k)
    }
    for (k in old) if (!(k in out) && (base_of(k) in exists)) out[k] = old[k]
    for (k in out) printf "%.1f %s\n", out[k], k
  }' "$tmp/all.txt" | LC_ALL=C sort -k1,1rn -k2,2 > tests/shard-times.txt
echo "tests/shard-times.txt: $(wc -l < tests/shard-times.txt) units"
