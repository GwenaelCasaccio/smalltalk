# La VM dans le navigateur

Le Smalltalk entier (le bureau natif, et le REPL derrière lui) tourne dans une page web : la même VM, le même runtime, le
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

Le relais tient un journal sur sa sortie standard : chaque WebSocket a un numéro (`[ws 3]`), avec
son ouverture (origine, destination), sa connexion (durée, version TLS, empreinte du certificat),
ses refus (origine ou destination non permise, avec l'option qui la permettrait), ses erreurs et sa
fermeture (qui a fermé, octets dans chaque sens, durée) ; aussi les fichiers introuvables (404).
`--verbose` (ou `RELAY_DEBUG=1`) ajoute chaque fichier servi et chaque bloc d'octets transmis (avec
un aperçu) ; `--quiet` ne garde que la ligne de démarrage.

L'archive publiée `vm-vX-web.tar.gz` (aussi sous le nom stable `vm-web.tar.gz` :
`releases/latest/download/vm-web.tar.gz`) contient la page prête : `node relay.mjs` dans son
répertoire. Le workflow `pages.yml` la déploie sur GitHub Pages à chaque version (Pages à activer
d'abord : Settings → Pages → Source : GitHub Actions) ; sans relais, pas de réseau.

La page démarre dès son chargement sur le bureau natif, sans choix de mode (voir « Écran natif »
plus bas) ; `?relay=ws://…` dans l'URL pour un autre relais.

### Relais sur un autre domaine

Le relais de la page se choisit au build : `VM_RELAY_URL=wss://relais.example.org/relay
./wasm/build-web.sh` l'écrit dans `web/www/config.js` (`none` : pas de réseau ; vide : relais de la
même origine que la page, `wss://hôte/relay`). L'ordre : `?relay=` dans l'URL, puis le build, puis
la même origine. Le workflow Pages prend la **variable du dépôt** `VM_RELAY_URL` (Settings →
Secrets and variables → Actions → Variables).

Une page servie par un autre domaine que le relais (GitHub Pages, ou le domaine propre de la page)
doit être permise par le relais, qui refuse sinon la WebSocket (403) :

```sh
node relay.mjs --allow-origin https://compte.github.io,https://vm.example.org
RELAY_ALLOW_ORIGIN=https://vm.example.org node relay.mjs     # même chose par l'environnement
```

La même origine est toujours permise ; `*` les permet toutes (déconseillé : n'importe quel site
visité pourrait alors passer par le relais, vers les services locaux compris). Un client hors
navigateur (sans en-tête `Origin`) n'est pas concerné. Les fichiers servis par le relais portent les
en-têtes CORS (`Access-Control-Allow-Origin`) pour les mêmes origines. Derrière un mandataire TLS
(nginx, Caddy…), garder l'en-tête `Host` d'origine et faire passer `Upgrade`/`Connection`.

## Ce qui se passe

- **Worker de la page** (`worker.js`) : la VM y tourne par tranches de 2 millions d'instructions,
  sans jamais bloquer la page ; garée (elle attend une touche ou un délai), elle reprend à la
  touche suivante ou à l'échéance. Le terminal est xterm.js.
- **Démarrage** : sur l'image téléchargée (`st-64.img.gz` pour le tas de 64 Mo de la page,
  `st.img.gz` pour `?heap=32` : une image ne se reprend que dans un tas de la taille où elle a été
  écrite ; décompressée dans le Worker), en ≈ 0,6 s ;
  sans image, le noyau est chargé depuis ses sources (≈ 5 s avec le JIT).
- **Fichiers** : système de fichiers en mémoire (`MemFs`), gardé entre deux visites dans le
  stockage privé de l'origine (OPFS, `fs.bin`), enregistré toutes les 10 s s'il a changé et quand
  la page est cachée ou fermée.
- **JIT** : les régions chaudes des instructions de la VM deviennent de petits modules
  WebAssembly, instanciés sur la mémoire de la VM (≈ 4 à 5 fois plus rapide qu'interprété). Le JIT
  des méthodes Smalltalk est coupé (il ne paie pas sans l'étage natif). `VM_JIT=0` n'a pas de sens
  ici ; le JIT est actif.

## Assistant et langue

L'Assistant (**Maj-F1**, menu **≡ → Tutoriels**) et ses dix pages anglaises sont embarqués dans
les sources et l'image : aucune documentation distante n'est chargée. Les dix-sept exemples
utilisent les mêmes outils que sur la CLI. Le menu **Interface / langue** choisit anglais/français.
La page n'a pas besoin de `HOME` : langue, progression et données temporaires des tutoriels sont
sous `/.st/` ; langue et progression suivent la sauvegarde OPFS existante.

Voir [l'Assistant](assistant.md) et [la traduction de l'interface](i18n.md).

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
connexion TCP et transmet les octets dans les deux sens.

TLS runs in the page's VM (epic #587, `docs/tls.md`): `tlsTo:port:pin:` answers a `TlsStream` over
the relayed connection, so **the relay sees only ciphertext**; pins, anchors and known hosts work
as on a host (`certificate fingerprint mismatch` for a wrong pin). The relay never terminates TLS:
the former `relay-tls` socket option (`&tls=1`), where it saw the plaintext, is removed, and the
relay refuses a `tls=1` request. Run the relay
yourself anyway: it sees who talks to whom.
Par défaut il n'accepte que des destinations locales (`localhost`, `127.0.0.1`, `::1`) ;
`--allow hôte:port,autre-hôte` en ajoute, `--allow-any` les permet toutes. Les pages permises :
la même origine, et celles de `--allow-origin` (voir plus haut).

Pas de serveur dans une page (`ServerSocket listenOn:` échoue) : le serveur de discussion tourne
ailleurs (`st --chat-server`). L'aléa (sels, mots de passe) est celui du navigateur
(`crypto.getRandomValues`).

**Rendez-vous** : deux pages se rejoignent par une salle du relais (`to=rendezvous:SALLE` : la
première attend, la deuxième la rejoint, puis les octets de l'une vont à l'autre) ; c'est ainsi
qu'une page devient un nœud (`Node>>rendezvous:`, voir `docs/distribution.md`). Rien ne part vers
le réseau, mais le relais voit les octets et une salle se devine : poser un secret aux deux nœuds.

**Réflecteur** (VM répliquées, plan Croquet) : `to=reflector:` relie la page au réflecteur du relais
(`wasm/reflector.mjs`, même protocole que `Reflector` du noyau) : `ReflectorClient connect:
'reflector:' room: 'salle'`. Pour chaque salle, il numérote et date les entrées de ses participants
et les renvoie à tous dans le même ordre ; un top (`--tick-ms`, 50 par défaut) fait avancer l'heure
quand rien ne se passe. Le relais voit les entrées en clair. `ReplicatedSession join: 'salle' at:
'reflector:'` en fait une session répliquée : la première page crée la réplique, une page qui arrive
plus tard reçoit l'instantané de la réplique d'un présent (≈ 26 Mo, quelques secondes), puis toutes
appliquent le même flot (`submit:`, `load:`, `model:`, `eval:`, `outputs`).
Écran partagé : `SharedApplication join: 'salle' at: 'reflector:' app: #TextEditor in: Desktop
current` fait tourner l'application dans la réplique ; chaque page en voit la fenêtre, et ce qui y
est tapé arrive chez toutes.

## Écran natif (IHM native)

La page n'a qu'un mode : le bureau natif (thème Monolithe, `docs/bureau.md`), ouvert dès le
chargement. Elle démarre la VM en mode REPL et y tape `:gui native` (`worker.js`) ; le terminal reste
caché, le `<canvas>` est montré dès que la VM ouvre l'écran. Ctrl-Q referme le bureau : la page montre
alors le terminal (le REPL, toujours là) et un bouton « Rouvrir le bureau » (qui tape `:gui native`).
Le terminal est aussi montré si le démarrage échoue ou si la VM s'arrête, avec son message.

C'est le même protocole que l'assistant `ffi/st-display` du binaire `st`, sur un autre transport :
`Platform current displayTransport:` rend, dans une `WebPlatform`, une socket vers l'adresse
réservée `st-display:0`, que `web/www/net.js` ne fait pas passer par le relais : ses octets vont
à la page (`display.js`, par le Worker), qui garde l'image en B G R x, copie les rectangles de
dommages et les montre par `putImageData`, et renvoie touches, souris, molette, focus, taille et
collage (`{#paste. texte}`, que le bureau natif fait collage du terminal). Le rendu reste en
Smalltalk dans la VM WASM : mêmes pixels que la fenêtre native (empreintes égales).

Mesures et limites :

- **Tas** : l'image de l'écran est un objet du tas (1280 × 800 pixels : 4 Mo, 16 Mo à l'échelle 2), d'où un tas de 64 Mo par défaut, qui grandit à la demande jusqu'à 8 fois sa taille de départ, 512 Mo au plus : la réserve ne coûte que les pages écrites (mémoire de la VM prise par `memory.grow`) ; `?heap=N` choisit le tas de départ, 32 au moins (seuls 32 et 64 ont une image : une autre taille charge le noyau depuis ses sources, ≈ 20 s).
- **Pixels** : la page compte en pixels de l'écran (`devicePixelRatio` arrondi).
- **Première image** : l'image de la page emporte les caches du rendu natif (glyphes, icônes, décorations), remplis aux échelles 1 et 2 avant d'être écrite (`Platform>>warmUpImage`, `st/kernel/99-zzwarmup.st`). Sans eux, la première image du bureau prenait ≈ 10 s sous Node à 1280 × 800, faute de JIT des méthodes ; avec eux, ≈ 0,9 s, et ≈ 2 s dans Chromium entre le chargement de la page et le bureau peint (1,6 à 1,9 s, échelles 1 et 2). Avant `st-64.img`, le tas de 64 Mo ne reprenait pas l'image écrite à 32 Mo : ≈ 23 s. Les images suivantes ne repeignent que ce qui change.
- **Coût** : l'image passe de 5,6 à 6,4 Mo compressée, et le noyau vivant de ≈ 13 à ≈ 16 Mo. Il ne tient donc plus dans 16 Mo, d'où le tas de 32 Mo.

## Tests sous Node

| test | ce qu'il vérifie |
|---|---|
| `./wasm/test-st.sh 16` | la suite Smalltalk entière, wasm32-wasip1 sous Node (≈ 5 min en 16 parts) |
| `cargo test --target wasm32-wasip1 --no-default-features …` | bibliothèque, Lisp, oracle du JIT WASM (`tests/wasmjit.rs`) |
| `node wasm/web-smoke.mjs web/www/vm_web.wasm [web/www/st.img]` | démarrage, tous les exemples de tutoriels, fichiers, langue et progression gardés |
| `node wasm/worker-smoke.mjs web/www/vm_web.wasm web/www/st.img` | conteneurs dans des Workers (`worker_threads`) : mémoire à part, deux à la fois, budget, copie, bac à sable |
| `node wasm/net-smoke.mjs web/www/vm_web.wasm web/www/st.img target/release/st` | réseau par le relais vers un vrai `st --chat-server` en TLS épinglé ; message relu par un client natif |
| `node wasm/display-smoke.mjs web/www/vm_web.wasm web/www/st.img` | écran natif de la page sur un canvas simulé : taille, dommages et défilement (empreinte de la page = celle de la VM), touche, souris, molette, collage, fermeture, bureau natif entier (`DISPLAY_CAPTURE=f.ppm` : son image) |

Exécuteur des tests : `CARGO_TARGET_WASM32_WASIP1_RUNNER="node --no-warnings $PWD/wasm/wasi-run.mjs"`.

## Presse-papiers, souris et plateforme

- **Plateforme** : la page déclare `ST_PLATFORM=web` dans son système de fichiers ; côté Smalltalk,
  `Platform current` est alors une `WebPlatform` (sinon `NativePlatform`), où va le code propre à
  l'hôte (`88-platform.st` ; pour l'instant le moyen du presse-papiers).
- **Copier** (Ctrl-C, menus « Copier » du bureau) : la copie part par OSC 52 vers xterm.js, que la
  page range dans le presse-papiers du navigateur (`navigator.clipboard.writeText`).
- **Coller** (Ctrl-V, Cmd-V) : laissé au navigateur, dont l'événement `paste` donne le texte ; la
  page l'envoie comme un collage du terminal (`ESC [200~ … ESC [201~`), que le bureau colle d'un
  coup dans la vue qui a le focus (comme Ctrl-Maj-V d'un terminal en natif) ; presse-papiers vide ou
  refusé : la touche Ctrl-V elle-même (presse-papiers interne). Le menu « Coller » du bureau prend
  le presse-papiers interne (lire celui du navigateur demande une permission et n'est
  qu'asynchrone).
- **Clic droit** : le menu du navigateur est désactivé sur le terminal ; le clic arrive à la VM (menus
  du bureau).

## Limites

- Une primitive longue bloque son Worker (comme la CLI bloque sa VM).
- Pas de programmes (`run`, jobs) ni de vrai système de fichiers : ceux de `MemFs` (simulés).
- Le menu « Coller » du bureau ne lit pas le presse-papiers du navigateur (Ctrl-V, si).
- Mémoire : chaque conteneur réserve la mémoire de la VM copiée, avec le même tas que la page (il part d'un instantané de sa mémoire). La mémoire WASM réservée d'une VM est ≈ 2 fois son tas maximal plus ≈ 130 Mo, dont seules les pages écrites sont prises (32 Mo de mémoire Lisp en plus des deux blocs du tas, plus le pic du démarrage : compilation du programme, copie de l'image). Sous Node, un processus avec une VM occupe ≈ 360 Mo à 32 Mo de tas, et ≈ 430 Mo à 64.
