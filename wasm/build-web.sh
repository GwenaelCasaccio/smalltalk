#!/bin/sh
# Construit la page (plan WASM, étape 2) : la VM en wasm32-wasip1 (crate web/) copiée à côté de
# web/www/index.html, et l'image du système (st.img, faite sous Node). Puis servir le répertoire, par exemple :
#   ./wasm/build-web.sh && python3 -m http.server -d web/www 8000
cd "$(dirname "$0")/.." || exit 1
cargo build -p vm-web --release --target wasm32-wasip1 || exit 1
cp target/wasm32-wasip1/release/vm_web.wasm web/www/vm_web.wasm
echo "web/www/vm_web.wasm ($(wc -c < web/www/vm_web.wasm) octets)"
# image du système (noyau chargé une fois, sous Node) : la page démarre dessus
node --no-warnings wasm/web-image.mjs web/www/vm_web.wasm web/www/st.img || exit 1
gzip -9 -c web/www/st.img > web/www/st.img.gz
echo "web/www/st.img.gz ($(wc -c < web/www/st.img.gz) octets)"
