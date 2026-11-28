#!/bin/sh
# Construit la page (plan WASM, étape 2) : la VM en wasm32-wasip1 (crate web/) copiée à côté de
# web/www/index.html. Puis servir le répertoire, par exemple :
#   ./wasm/build-web.sh && python3 -m http.server -d web/www 8000
cd "$(dirname "$0")/.." || exit 1
cargo build -p vm-web --release --target wasm32-wasip1 || exit 1
cp target/wasm32-wasip1/release/vm_web.wasm web/www/vm_web.wasm
echo "web/www/vm_web.wasm ($(wc -c < web/www/vm_web.wasm) octets)"
