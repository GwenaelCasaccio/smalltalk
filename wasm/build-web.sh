#!/bin/sh
# Construit la page (plan WASM, étape 2) : la VM en wasm32-wasip1 (crate web/) copiée à côté de
# web/www/index.html, et l'image du système (st.img, faite sous Node). Puis servir le répertoire, par exemple :
#   ./wasm/build-web.sh && python3 -m http.server -d web/www 8000
# VM_RELAY_URL : relais réseau de la page (wasm/relay.mjs), écrit dans web/www/config.js :
#   wss://relais.example.org/relay   relais d'un autre domaine (il doit permettre l'origine de la
#                                    page : relay.mjs --allow-origin https://page.example.org)
#   none                             pas de relais (aucune connexion réseau)
#   vide ou absent                   relais de la même origine que la page (wss://hôte/relay)
# ?relay=ws://… dans l'URL de la page l'emporte toujours.
cd "$(dirname "$0")/.." || exit 1
case "${VM_RELAY_URL:-}" in
  ""|none) ;;
  ws://*|wss://*)
    case "$VM_RELAY_URL" in
      *[[:space:]\"\'\`\\\<\>]*) echo "VM_RELAY_URL invalide : $VM_RELAY_URL" >&2; exit 1 ;;
    esac ;;
  *) echo "VM_RELAY_URL doit commencer par ws:// ou wss:// (ou valoir none) : $VM_RELAY_URL" >&2; exit 1 ;;
esac
{
  echo "// écrit par wasm/build-web.sh (VM_RELAY_URL) : relais réseau de la page ; undefined = même"
  echo "// origine que la page, null = aucun relais"
  case "${VM_RELAY_URL:-}" in
    "") echo "export const relay = undefined;" ;;
    none) echo "export const relay = null;" ;;
    *) echo "export const relay = \"$VM_RELAY_URL\";" ;;
  esac
} > web/www/config.js
echo "web/www/config.js : relais ${VM_RELAY_URL:-de la même origine}"
cargo build -p vm-web --release --target wasm32-wasip1 || exit 1
cp target/wasm32-wasip1/release/vm_web.wasm web/www/vm_web.wasm
echo "web/www/vm_web.wasm ($(wc -c < web/www/vm_web.wasm) octets)"
# image du système (noyau chargé une fois, sous Node) : la page démarre dessus
# deux images, une par tas (une image ne se reprend que dans le tas où elle a été écrite) : st-64.img
# pour la page (bureau natif, tas de 64 Mo), st.img pour ?heap=32 et les tests sous Node (32 Mo)
node --no-warnings wasm/web-image.mjs web/www/vm_web.wasm web/www/st.img 32 || exit 1
node --no-warnings wasm/web-image.mjs web/www/vm_web.wasm web/www/st-64.img 64 || exit 1
for i in st st-64; do
  gzip -9 -c web/www/$i.img > web/www/$i.img.gz
  echo "web/www/$i.img.gz ($(wc -c < web/www/$i.img.gz) octets)"
done
