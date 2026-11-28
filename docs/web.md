# La VM dans le navigateur

Le Smalltalk entier (REPL ou bureau) tourne dans une page web : la même VM, le même runtime, le
même noyau que la CLI `st`, compilés en WebAssembly. Un JIT produit du WebAssembly à partir des
instructions de la VM ; chaque conteneur (`VmWorld`) tourne dans son propre Web Worker ; le réseau
passe par un relais WebSocket.

## Lancer la page

```sh
rustup target add wasm32-wasip1
./wasm/build-web.sh                 # module, image du système (≈ 10 Mo compressée), page
node wasm/relay.mjs                 # page et relais réseau : http://localhost:8000/
```

`relay.mjs` (Node 22 ou plus, sans dépendance) sert les fichiers de `web/www/` et le relais. Sans
réseau, n'importe quel serveur de fichiers convient (`python3 -m http.server -d web/www 8000`) :
toute connexion échoue alors (« network relay unreachable »).

L'archive publiée `vm-vX-web.tar.gz` contient la page prête : `node relay.mjs` dans son
répertoire.

Dans la page : REPL ou bureau au choix avant le démarrage ; `?relay=ws://…` dans l'URL pour un
autre relais.

## Ce qui se passe

- **Worker de la page** (`worker.js`) : la VM y tourne par tranches de 2 millions d'instructions,
  sans jamais bloquer la page ; garée (elle attend une touche ou un délai), elle reprend à la
  touche suivante ou à l'échéance. Le terminal est xterm.js.
- **Démarrage** : sur l'image téléchargée (`st.img.gz`, décompressée dans le Worker), en ≈ 0,6 s ;
  sans image, le noyau est chargé depuis ses sources (≈ 5 s avec le JIT).
- **Fichiers** : système de fichiers en mémoire (`MemFs`), gardé entre deux visites dans le
  stockage privé de l'origine (OPFS, `fs.bin`), enregistré toutes les 10 s s'il a changé et quand
  la page est cachée ou fermée.
- **JIT** : les régions chaudes des instructions de la VM deviennent de petits modules
  WebAssembly, instanciés sur la mémoire de la VM (≈ 4 à 5 fois plus rapide qu'interprété). Le JIT
  des méthodes Smalltalk est coupé (il ne paie pas sans l'étage natif). `VM_JIT=0` n'a pas de sens
  ici ; le JIT est actif.

## Conteneurs

Un `VmWorld` (et donc les mondes, le bac à sable des plans, les vats lointains) est, dans la page,
**un autre module wasm dans son propre Web Worker** : la VM copiée y est reprise depuis un
instantané, avec sa propre mémoire (une instance wasm32 a 4 Go : chacun les siens) ; les
conteneurs calculent vraiment en parallèle. Messages, budget, pause, limite d'instructions, copie
(`cloneOf:`, `resetFrom:`), conteneurs imbriqués : comme dans la CLI. La page garde un Worker de
réserve, programme déjà compilé : une copie coûte ≈ 50 ms (instantané et reprise).

Différences avec la CLI :

- pas de lien direct entre deux conteneurs frères (`VM_LINK`, la remise en main propre des vats) :
  les messages entre frères passent par leur parent ;
- placement affiché `#pool` (le groupe de fils de la CLI est ici l'ensemble des Workers) ;
- priorités sans effet entre Workers (le navigateur les ordonnance).

## Réseau

Une page ne peut pas ouvrir de connexion TCP. Chaque socket de la VM (`Socket connectTo:port:`,
`tlsTo:port:pin:`, donc le client de discussion) est une WebSocket vers le relais, qui ouvre la
connexion TCP — ou TLS — et transmet les octets dans les deux sens. Pour TLS, le relais rend
l'empreinte SHA-256 du certificat du serveur ; la VM la compare à son épingle, comme le client
natif (`certificate fingerprint mismatch` sinon).

**Le relais voit les données en clair** (c'est lui qui fait TLS) : le faire tourner chez soi.
Par défaut il n'accepte que des destinations locales (`localhost`, `127.0.0.1`, `::1`) ;
`--allow hôte:port,autre-hôte` en ajoute, `--allow-any` les permet toutes.

Pas de serveur dans une page (`ServerSocket listenOn:` échoue) : le serveur de discussion tourne
ailleurs (`st --chat-server`). L'aléa (sels, mots de passe) est celui du navigateur
(`crypto.getRandomValues`).

## Tests sous Node

| test | ce qu'il vérifie |
|---|---|
| `./wasm/test-st.sh 16` | la suite Smalltalk entière, wasm32-wasip1 sous Node (≈ 5 min en 16 parts) |
| `cargo test --target wasm32-wasip1 --no-default-features …` | bibliothèque, Lisp, oracle du JIT WASM (`tests/wasmjit.rs`) |
| `node wasm/web-smoke.mjs web/www/vm_web.wasm [web/www/st.img]` | la VM de la page démarre, évalue une ligne, garde ses fichiers |
| `node wasm/worker-smoke.mjs web/www/vm_web.wasm web/www/st.img` | conteneurs dans des Workers (`worker_threads`) : mémoire à part, deux à la fois, budget, copie, bac à sable |
| `node wasm/net-smoke.mjs web/www/vm_web.wasm web/www/st.img target/release/st` | réseau par le relais vers un vrai `st --chat-server` en TLS épinglé ; message relu par un client natif |

Exécuteur des tests : `CARGO_TARGET_WASM32_WASIP1_RUNNER="node --no-warnings $PWD/wasm/wasi-run.mjs"`.

## Limites

- Une primitive longue bloque son Worker (comme la CLI bloque sa VM).
- Pas de programmes (`run`, jobs) ni de vrai système de fichiers : ceux de `MemFs` (simulés).
- Le presse-papiers du système n'est pas relié (presse-papiers interne du bureau).
- Mémoire : chaque conteneur réserve la mémoire de la VM copiée (≈ 150 Mo pour un tas de 16 Mo).
