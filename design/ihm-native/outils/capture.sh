#!/bin/sh
# Étape 0 de PLAN-theming.md : écart entre le bureau natif et les maquettes (bureau.html).
# Rend la référence par Chromium sans tête et la scène (scene.st) sur l'écran simulé, pour les deux
# thèmes (Platine et barre du GEM, Nuit et menus de NeXT), puis compare (compare.py).
# Sorties dans target/ihm-ref/ : <thème>-ref.png, <thème>.png, <thème>-cote.png.
# usage : design/ihm-native/outils/capture.sh [platine|nuit…]   (CHROMIUM=…, ST=…)
set -e
root=$(cd "$(dirname "$0")/../../.." && pwd)
out="$root/target/ihm-ref"
mkdir -p "$out"
chromium=${CHROMIUM:-$(command -v chromium || command -v chromium-browser || command -v google-chrome)}
st=${ST:-$root/target/release/st}
[ -x "$st" ] || (cd "$root" && cargo build --release --bin st)
themes=${*:-platine nuit}
for t in $themes; do
  case $t in
    platine) html=bar; native=bar ;;
    nuit) html=next; native=vertical ;;
    *) echo "thème inconnu : $t" >&2; exit 2 ;;
  esac
  "$chromium" --headless --disable-gpu --hide-scrollbars --window-size=1280,800 \
    --screenshot="$out/$t-ref.png" "file://$root/design/ihm-native/bureau.html?theme=$t&menus=$html&capture=1" >/dev/null 2>&1
  log=$(SCENE_THEME=$t SCENE_MENUS=$native SCENE_OUT="$out/$t.bgra" "$st" "$root/design/ihm-native/outils/scene.st" 2>&1)
  w=$(printf '%s\n' "$log" | sed -n 's/^scène \([0-9]*\) × .*/\1/p')
  [ -n "$w" ] || { printf '%s\n' "$log" >&2; exit 1; }
  python3 -I "$root/design/ihm-native/outils/compare.py" "$out/$t-ref.png" "$out/$t.bgra" "$w" "$out/$t"
done
