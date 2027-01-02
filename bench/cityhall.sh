#!/bin/sh
# City Hall: the balance of the game over many generated terms (epic #734, step 16). Each seed gives a
# town (size, past, country) and one of the four bots; the terms are played in child VMs on the
# multicore pool, then CityBalance checks the bounds. Exit code 1 when a bound is broken.
#   ./bench/cityhall.sh [GAMES]          1000 by default
#   CITY_FROM=1001 ./bench/cityhall.sh 2000   seeds 1001 to 2000
#   CITY_VMS=8 CITY_TIER=village CITY_GAMES=1 (a line per game)
set -eu
cd "$(dirname "$0")/.."
out=$(CITY_TO="${1:-1000}" ./target/release/st bench/realtime/cityhall.st)
printf '%s\n' "$out"
case $out in *' 0 bounds broken'*) ;; *) exit 1 ;; esac
