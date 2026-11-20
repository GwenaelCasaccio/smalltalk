#!/usr/bin/env bash
# Banc de charge du serveur de discussion (temps réel, pas dans bench/check.sh).
#   bench/realtime/chat.sh                 toute l'échelle
#   bench/realtime/chat.sh fanout N=500 S=4 M=50 [TLS=1] [DB=1] [ITER=100000] [RATE=30]
# Chaque mesure : un serveur neuf (st examples/chat-server.st, répertoire temporaire, sans TLS
# sauf TLS=1, sans limite de débit sauf RATE=, PBKDF2 à ITER=1000 sauf ITER=), puis le générateur
# (bench/realtime/chat-load.st, autre processus st). Mémoire (VmHWM) et CPU du serveur lus dans
# /proc. Scénario « startup » : remplissage de M messages puis redémarrage chronométré.
set -euo pipefail
cd "$(dirname "$0")/../.."
ST=${ST:-target/release/st}
[ -x "$ST" ] || cargo build --release --bin st >/dev/null
TMP=$(mktemp -d /tmp/st-chat-bench.XXXXXX)
trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$TMP"' EXIT

start_server() { # dir
  local dir=$1
  rm -f "$dir/ready"
  ST_CHAT_DIR=$dir ST_CHAT_HOST=127.0.0.1 ST_CHAT_PORT=0 ST_CHAT_OPEN=1 \
    ST_CHAT_PLAIN=$([ "${TLS:-0}" = 1 ] && echo 0 || echo 1) ST_CHAT_DB=${DB:-0} \
    ST_CHAT_RATE=${RATE:-0} ST_CHAT_ITER=${ITER:-1000} ST_CHAT_KEEP=${KEEP:-1000} \
    "$ST" --no-extensions examples/chat-server.st >"$dir/server.log" 2>&1 &
  SERVER=$!
  local t0=$(date +%s%N)
  while [ ! -s "$dir/ready" ]; do
    kill -0 $SERVER 2>/dev/null || { echo "serveur mort :"; cat "$dir/server.log"; exit 1; }
    sleep 0.02
  done
  STARTUP_MS=$(( ($(date +%s%N) - t0) / 1000000 ))
  read -r PORT FP <"$dir/ready"
  sleep 0.3
  RSS0=$(awk '/VmRSS/ {print $2}' /proc/$SERVER/status)
  CPU0=$(awk '{print $14 + $15}' /proc/$SERVER/stat)
  SYS0=$(awk '{print $15}' /proc/$SERVER/stat)
  PIN=$([ "${TLS:-0}" = 1 ] && echo "$FP" || echo "")
}
server_stats() {
  local hwm cpu
  hwm=$(awk '/VmHWM/ {print $2}' /proc/$SERVER/status)
  cpu=$(awk '{print $14 + $15}' /proc/$SERVER/stat)
  sys=$(awk '{print $15}' /proc/$SERVER/stat)
  echo "server_rss_idle_mb $((RSS0 / 1024))  server_rss_max_mb $((hwm / 1024))"
  echo "server_cpu_ms $(((cpu - CPU0) * 1000 / $(getconf CLK_TCK)))  dont système $(((sys - SYS0) * 1000 / $(getconf CLK_TCK)))  (hors démarrage)"
}
stop_server() { kill $SERVER 2>/dev/null || true; wait $SERVER 2>/dev/null || true; }

load() { # scénario, puis variables BENCH_*
  local sc=$1; shift
  env BENCH_PORT=$PORT BENCH_PIN=$PIN BENCH_SCENARIO=$sc "$@" \
    "$ST" --no-extensions bench/realtime/chat-load.st
}

run() { # scénario clé=valeur…
  local sc=$1; shift
  local vars=() k
  for kv in "$@"; do
    k=${kv%%=*}
    case $k in TLS|DB|ITER|RATE|KEEP) export "$kv" ;; *) vars+=("BENCH_$kv") ;; esac
  done
  local dir="$TMP/srv-$RANDOM"
  mkdir -p "$dir"
  echo "== $sc $* $([ "${TLS:-0}" = 1 ] && echo tls) $([ "${DB:-0}" = 1 ] && echo db)"
  start_server "$dir"
  if [ "$sc" = startup ]; then
    load fill "${vars[@]}" | sed 's/^/  /'
    stop_server
    start_server "$dir"
    echo "  restart_ms $STARTUP_MS"
    server_stats | sed 's/^/  /'
  else
    load "$sc" "${vars[@]}" | sed 's/^/  /'
    server_stats | sed 's/^/  /'
  fi
  stop_server
  unset TLS DB ITER RATE KEEP
}

if [ $# -gt 0 ]; then run "$@"; exit; fi

# échelle courte (quelques minutes) : la connexion est quadratique (présence diffusée à tous,
# encodée pour chacun) ; 500 utilisateurs = 6 min de montée
for n in 10 50 100 200; do run connect N=$n; done
run connect N=10 ITER=100000
for n in 10 50 100; do run fanout N=$n S=1 M=200; done
run fanout N=50 S=10 M=20
run fanout N=50 S=1 M=200 TLS=1
run channels N=100 C=10 M=20
run channels N=100 C=50 M=4
run dms N=50 D=10
for r in 100 1000; do run threads R=$r; done
run startup M=10000
run startup M=10000 DB=1
