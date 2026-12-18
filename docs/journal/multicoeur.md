# Multicœur (épique #224)

Tirer parti des machines multicœurs sans perdre le déterminisme : isolats (VM) bon marché, messages
sans copie, parallélisme en Smalltalk, parallélisme interne de la VM. Étapes #225 à #234.

## Étape 0 : mesures de référence (#225, 2026-12-17)
- **Bancs** : `./bench/multicore.sh [1 2 4 8 16]` (`bench/realtime/multicore.st`, temps réel, scénario
  par `$MC`) : coût d'une VM, Wire, GC, puis pour chaque taille du groupe de fils (`VM_POOL_THREADS`,
  une VM par fil) calcul parfaitement parallèle, pipeline, acteurs bavards, gros transfert. Compteurs
  du groupe de fils (`src/vm/pool.rs`, `pool::counters`) : prises du verrou de la file et temps passé à
  l'attendre, tranches, réveils ; écrits par `st` en sortant avec `VM_POOL_STATS=1`. Le job `bench` de
  la CI lance `multicore.sh 1 2 4` (réduit) sans seuil et met le rapport dans son résumé.
- **Mesures** (16 cœurs, tas de l'hôte 64 Mo, `--heap-max` 1 Go par défaut) :

  | Frein | Mesure |
  |---|---|
  | Création d'une VM depuis le modèle (`VmWorld fromTemplate`) | **0,6 / 1,9 / 12,7 s** avec `--heap-max` 256 Mo / 1 Go / 4 Go |
  | Copie de l'hôte (`VmWorld new`) | 97 / 260 / 1 980 ms (même dépendance) |
  | Mémoire résidente d'une VM | ≈ 55 Mo, 77 Mo après un peu de travail ; vivants du modèle 22 Mo (tas 64 Mo) |
  | Premier message à une VM neuve | 3 à 14 ms |
  | Aller-retour Wire (hôte ↔ enfant) | entier 1,5 ms ; chaîne 1 Mo 5 à 10 ms ; 10 000 entiers 125 à 220 ms (≈ 15 µs par élément) ; graphe de 10 000 objets 0,65 à 1,1 s |
  | Gros transfert (16 × 1 Mo vers une VM) | 115 à 190 Mo/s |
  | GC (allocation de 2 millions de petits objets, 0 à 10⁶ vivants) | 2 % du temps |

  Le coût de création ne dépend pas du tas utilisé mais du **tas réservé** : la copie d'un enfant
  (`VM_SPAWN from=`, `clone_vm` de `src/vm/children.rs`) lit toute la mémoire `[0, 8 sp)` (réservation
  du tas comprise, pages nulles lues une à une) ; la copie de l'hôte saute les zones libres que le
  Smalltalk lui donne, mais lit encore la réservation de l'ancien tas. Premier levier de l'étape 1
  (#226) : ne copier que ce qui est écrit, et partager le noyau.

  | Fils (une VM chacun) | 1 | 2 | 4 | 8 | 16 |
  |---|---|---|---|---|---|
  | Accélération du calcul parallèle | 1,05 | 1,60 | 2,78 | 4,13 | 4,43 |
  | Temps d'attente du verrou de la file | 2 ms | 6 ms | 18 ms | 92 ms | **2,8 s** |
  | Pipeline (µs par message et par VM traversée) | 2 020 | 2 040 | 3 630 | 3 780 | 4 490 |
  | Acteurs bavards (messages/s, tous) | 1 812 | 2 500 | 1 898 | 1 769 | 1 744 |

  À 16 fils, ≈ 545 000 prises du verrou pour 182 000 tranches (trois par tranche) et 2,8 s d'attente
  cumulée pour un calcul de 1,5 s : la file unique du groupe est le mur de l'ordonnanceur (étape 4,
  #229 : files par fil, vol de travail). Les acteurs bavards ne passent pas l'échelle parce que l'hôte
  envoie tous les messages (et les copie par Wire, étape 2, #227) ; le pipeline paie un réveil de fil
  par VM traversée.

## Étape 1 : noyau partagé entre VM (#226, 2026-12-17)
- **Mémoire en copie à l'écriture** (`Memory::cow_copy`, module `memory::cow`, Linux) : la copie
  d'un enfant qui attend (`VM_SPAWN from=`, `VmWorld fromTemplate`, `cloneOf:`) ne lit plus
  `[0, 8 sp)`. La mémoire écrite de la source est placée une fois dans un fichier en mémoire
  (`memfd`, pages nulles en trous). La source et ses copies le projettent `MAP_PRIVATE | MAP_FIXED`
  au début de leur mémoire, à la même adresse, donc sans toucher au code natif du JIT. Une copie ne
  reçoit en propre que les pages que la source a écrites depuis la base : `/proc/self/pagemap`
  distingue les pages anonymes (bit 61), sans privilège. Au-delà de 4 Mo écrits, la base est
  refaite : un fichier projeté n'est jamais réécrit. La liste des pages écrites resert tant que la
  source n'a exécuté aucune instruction (empreinte : instructions, `sp`, `ip`), sinon la lecture de
  `pagemap`, proportionnelle à la réservation, coûtait 60 ms avec 4 Go. Hors de Linux, la copie par
  zones reste.
- **Code partagé** (`codebuf::CodeBuf`) : le code de la VM (333 000 instructions, 7,8 Mo) vit dans
  une région réservée (16 M instructions) au lieu d'un `Vec`, et se partage de la même façon (`fork`).
  Un `CODE_PATCH` ou un ajout ne rend privées que ses pages. L'interpréteur lit toujours une tranche
  (`Deref`), le chemin chaud est inchangé.
- **Partagés jusqu'à la première écriture** : les infos de débogage (`Arc<Vec<u8>>`, remplacées
  d'un bloc) et l'état du service de compilation Lisp (`Arc<State>`, ≈ 3 Mo : `make_mut` à la
  première compilation de la VM).
- **Tables du JIT** (`entries`, `table`, `hot`, indexées par adresse d'instruction) dans des
  régions anonymes à zéro (`codebuf::ZeroVec`) : `Vec::resize` les écrivait en entier (13 Mo par VM à
  la première région compilée).
- **Segment commun du GC** (`st/15-gc.lisp`, option `shared` de `VM_SPAWN` passée par
  `makeTemplate`, `gc-share!`) : le modèle compacte son ancien tas, qui devient le segment
  `[sth-base, perm-hi)`. Le GC n'y écrit rien : ses objets sont vivants sans marque, jamais marqués
  ni balayés (`gc-mark-val`, `gc-shade!`, curseur du balayage à `perm-hi`, `gc-marked?` pour
  l'ensemble mémorisé, les contextes et les faibles). La barrière (`wb!`, `wb-at!` :
  `(if (< o perm-hi) (perm-note! o v))`) note la carte de 512 octets de l'en-tête d'un objet du
  segment qui reçoit un pointeur hors du segment. Les réécritures sans barrière de la collecte
  mineure (jeune promu, transféré suivi : `mn-scan!`, `mn-scan-cards!`) et les copies en bloc
  (`gc-regray!`) notent aussi. Le marquage parcourt les objets des cartes notées, par tranches
  (`gc-perm-step!`, table des premiers objets par carte), et la remarque finit le parcours. Les
  contextes du segment (piles des processus du modèle, que ses copies reprennent et écrivent sans
  barrière) ont leur carte notée dès `gc-share!`. Le compactage, qui déplace tout, défait le segment
  (`perm-off!`), comme `heap-setup!` (import d'une image). `heap-verify` et `ST_GC_VERIFY`
  vérifient qu'un objet du segment à carte non notée ne désigne que le segment.
- **Écart avec le ticket** : les pointeurs du segment vers le tas privé ne sont pas interdits mais
  notés. Une copie qui modifie une classe du noyau (méthode ajoutée, variable de classe) écrit dans
  sa page privée, et les autres VM ne voient rien. Le hachage d'identité est dans l'en-tête de
  l'objet. `become:` passe par la barrière (`mark-replaced!` → `wb!`). Le changement de forme est un
  `become:`, et la migration d'image passe par le compactage, qui défait le segment.
- **Coût de la barrière** (`bench/check.sh`) : au plus +1,1 % d'instructions (`deck`, `desktop`),
  sous le seuil de 3 %.
- **Mesures** (16 cœurs, tas de l'hôte 64 Mo, 8 VM depuis le modèle) :

  | | Étape 0 | Étape 1 |
  |---|---|---|
  | Création depuis le modèle, `--heap-max` 256 Mo / 1 Go / 4 Go | 0,6 / 1,9 / 12,7 s | **0,65 / 0,49 / 0,67 ms** |
  | Mémoire privée à la création | 12,4 Mo (dont code 7,8, service 3, débogage 1,3) | **1 à 2,7 Mo** |
  | Après le premier message | ≈ 28 Mo | 4 à 7 Mo |
  | Après un peu de travail | 42 Mo | 12 Mo |
  | Après un cycle complet du GC dans chaque VM | 66 Mo | **14 Mo** |
  | Premier message | 10 à 14 ms | 10 ms |

  La mémoire privée est mesurée par `Anonymous` de `/proc/self/smaps_rollup` : `RssAnon` de
  `/proc/self/status` est tenu par fil et en retard. La mémoire résidente compte chaque projection
  des pages communes. Le premier message (10 ms) est surtout la compilation à la demande du JIT
  natif pour la nouvelle VM, et le travail fait ensuite écrit dans le tas privé. L'accélération du
  calcul parallèle ne change pas (3,6 à 16 fils) : c'est l'ordonnanceur (étape 4, #229).
- **Tests** : `tests/stl/99-vmworld-shared.st`, sous les variantes GC, JIT et compilateur. Une
  méthode ajoutée à `Integer` et un global dans une copie n'existent ni dans une autre copie ni
  dans une copie suivante. Des objets privés désignés seulement depuis le segment survivent aux
  cycles complets et à un cycle par étapes. `become:` et `becomeForward:` d'objets du segment sont
  testés, avec le hachage d'identité stable. Le compactage défait le segment, et `heap-verify`
  rend 0 partout. Tests unitaires `memory::cow_copy_shares_and_isolates`,
  `codebuf::push_extend_patch_and_fork`, `zerovec_grows_keeps_and_clears`.

## Étape 2 : messages entre VM (#227, 2026-12-17)
- **Ce qui coûte** (mesuré d'abord) : copier 1 Mo coûte ≈ 0,1 ms (`memcpy`), allouer la chaîne
  ≈ 0,4 ms ; un message coûte 1 à 3 ms fixes, presque tout en Smalltalk dans CapTP
  (`89-vatlink.st`, ≈ 300 000 instructions de la VM par aller-retour côté hôte : `ensure:`,
  `on:do:`, `critical:`, `withoutInterrupts:` à 400 à 700 instructions chacun, tables des
  questions, pompe, gestionnaire du vecteur 19). Le gros coût de Wire n'était pas la copie mais
  les descripteurs : un tableau partait élément par élément (`{#a …}`, `encode:depth:` puis
  `decode:` en Smalltalk), ≈ 15 µs par élément.
- **Tableaux de valeurs en octets Wire** : un `Array` dont tout est valeur (nil, booléens, entiers,
  flottants, caractères, chaînes, octets, symboles globaux, tableaux de ces valeurs) part en
  `{#w octets}`, faits par la primitive `wireEncode` (`Wire class >> encodeValues:`, nil si la
  primitive échoue : objet, classe dérivée, fraction, symbole d'un vat → chemin `#a` comme avant).
  À l'arrivée, `Wire decode:` (borné : texte non fiable) et le résultat doit être un `Array`, sinon
  `VatError`.
- **Moins de copies par message** : les primitives Wire existantes prennent un caractère de tête
  et un décalage (`Wire class >> encode:tag:`, `decode:from:`) : le message `$V` du canal n'est plus
  concaténé à l'envoi ni recopié (`copyFrom: 2 to:`) à la réception (vats et nœuds). Aucune
  primitive nouvelle ; le cliquet `#primitiveMethods` passe de 316 à 319 (trois méthodes qui les
  appellent). `Job class >> handleEvents` ne refait plus ses tables quand elles sont vides.
- **Écart avec le ticket** : ni zone commune d'objets gelés passés par référence, ni transfert de
  propriété. Les tas des VM sont des mémoires séparées : passer un objet demande au moins une copie
  des octets, qui n'est pas le frein (0,1 ms par Mo contre 1 à 3 ms fixes par message). Seules les
  copies d'un même modèle partagent des adresses (segment commun de l'étape 1), et leurs messages
  passent presque tous par l'hôte. Le coût fixe de CapTP (exceptions, verrous, interruptions
  masquées) reste à alléger : c'est le travail de l'interpréteur (`ensure:` et `on:do:`), pas
  celui des messages.
- **Mesures** (`MC=wire`, `MC=transfer` de `bench/realtime/multicore.st`, 16 cœurs) :

  | Aller-retour hôte ↔ enfant | Étape 0 | Étape 2 |
  |---|---|---|
  | Tableau de 10 000 entiers | 125 à 220 ms | **8,7 à 9,5 ms** |
  | Graphe de 10 000 petits tableaux | 0,65 à 1,1 s | **46 à 48 ms** |
  | Chaîne de 1 Mo | 5 à 10 ms | 5,4 à 6,8 ms |
  | Entier | 1,5 ms | 2 à 3 ms (bruit : latence du réveil) |
  | Gros transfert (16 × 1 Mo) | 115 à 190 Mo/s | **555 Mo/s** |

- **Tests** : `tests/stl/88-vatvalues.st` (valeurs de chaque classe, copies, bornes, 20 000
  éléments, objet mêlé aux valeurs → `FarRef`, descripteurs `#w` forgés, chemin pris) ;
  `tests/stl/81-wire-prims.st` (caractère de tête et décalage : mêmes octets, mêmes valeurs ou
  erreurs que la primitive et le code Smalltalk, 2 000 textes forgés, `encodeValues:`).
- **Test de la page instable** (`wasm/session-smoke.mjs`, vu en échec sur la CI de l'étape 1) : le
  tas de 32 Mo de la page envoie un instantané de ≈ 10 Mo par morceaux de 200 Ko (trois chaînes par
  morceau, dans l'ancien tas) avec 70 % de vivants ; sous charge, l'emballement du GC se déclenche.
  Avant et après l'étape 1, en lancements alternés sur une machine au repos : même temps
  d'arrivée (6,5 à 8,1 s), 12 succès sur 12. Instabilité de charge, pas une régression.

### become: d'un objet du segment commun (correction, 2026-12-17)

La variante « compilateur Smalltalk » de la PR #296 dépassait 2 h : `99-vmworld-shared.st` ne
finissait pas (dans la file déterministe), la copie mourait sur « bad address » après
`p become: r` (p dans le segment, formes différentes) puis une collecte complète. Cause : le
remplacé p était encore désigné par un objet du segment à carte non notée (il ne désignait que le
segment), que le marquage ne parcourt pas, donc ne réécrit pas ; `fwd-live` revenait à 0 à la fin
du marquage et plus rien ne suivait le transfert. Le compilateur ne faisait que changer la
disposition du tas (le programme passait avec le compilateur Lisp et dans la CLI).
- `become-forward!` (`47-reflect.lisp`) : quand un remplacé est dans le segment, le segment est
  parcouru une fois (`perm-fix-replaced!`, `15-gc.lisp`) et ses références vers des remplacés
  réécrites par la barrière (carte notée, remplaçant jeune mémorisé). Coût : la taille du segment,
  seulement pour un become d'un de ses objets.
- `heap-verify` : quand `fwd-live` vaut 0, une référence vers un remplacé est une erreur (-8) ; il
  ne la voyait pas avant (le défaut ressortait plus tard en adresse invalide).
Vérifié : `99-vmworld-shared`, les programmes `become`, `15-gc`, `41-identity`, `81-weak`,
`66-db-lazy`, `99-world` sous les cinq variantes.

## Étape 3 : parallélisme de données (#228, 2026-12-18)

**Ce qui a été fait.** `st/kernel/88-vmworldparallel.st` ajoute :
- `Workers`, un groupe de VM créées depuis le modèle au premier usage ;
- `parallelCollect:`, `parallelDo:`, `parallelInject:into:` et `parallelMap:reduce:` sur les collections ordonnées.

La collection est coupée en morceaux contigus, au plus un par VM. Chaque morceau part par `root evaluate: '[:c | c collect: <bloc>]' with: morceau`, et les promesses sont attendues dans l'ordre. Le guide est `docs/parallelisme.md`.

**Envoyer un bloc.** Une autre VM n'a ni les objets ni le code de l'hôte, donc un bloc y est recompilé depuis son texte. Les blocs n'ont pas de source à eux.
- `BlockSource` recompile la méthode d'origine avec `StBlockLocator`, un `StCompiler` qui note de quel nœud de l'arbre vient chaque bloc. Le bloc est ensuite suivi par sa place parmi les littéraux : les deux compilateurs produisent les mêmes méthodes, et les nœuds gardent leurs positions dans le texte.
- Le même arbre donne les noms libres (`freeNames`). Un bloc qui dépend de son contexte est refusé avant l'envoi.
- Pour que les blocs d'un `Eval` aient un texte, les deux chargeurs gardent maintenant le texte d'un `Eval` (et d'une instruction isolée, pour le chargeur Smalltalk) en source de sa méthode `#doit`, comme `StCompiler class>>compileDoIt:in:` le faisait déjà pour le Workspace :
  - Smalltalk : `StLoader>>bodyTextOf:` ;
  - Lisp : `run-doit-source!`, et le parseur garde toujours le texte d'un `Eval`.
- Le cache des compilations (`StCache`) garde ce texte avec la méthode.

**Erreurs.** La première promesse rompue détruit les VM du groupe, ce qui abandonne les travaux en cours ; elles sont refaites au prochain usage.

**Mesures en temps réel.** Banc `MC=collect` (`bench/multicore.sh`, scénario ajouté), 3 millions de tours par élément, un élément par VM, `VM_POOL_THREADS` = nombre de VM :

| VM | `collect:` ici | `parallelCollect:` | accélération |
|---|---|---|---|
| 1 | 279 ms | 301 ms | 0,92 |
| 2 | 488 ms | 348 ms | 1,39 |
| 4 | 856 ms | 308 ms | 2,78 |
| 8 | 1 746 ms | 407 ms | 4,28 |

Une VM ouvrière fait son élément en environ 300 ms, et la boucle de l'hôte en environ 220 ms (JIT déjà chaud). Sur 4 VM, le travail prend donc le temps d'un seul élément. Les coûts fixes d'un appel (texte du bloc, morceaux, Wire) sont de 2 à 5 ms. Un premier passage à 4 VM avait donné 415 ms, refait deux fois à 308 et 316 ms : c'était du bruit de la machine.

**Tests.** `tests/stl/88-parallel.st` couvre :
- les morceaux ;
- le texte et la clôture des blocs (variable capturée, `self`, `^`, globale, bloc imbriqué) ;
- les mêmes résultats qu'en séquentiel ;
- les réductions, un bloc en texte, les collections vides ;
- les refus ;
- l'erreur qui rompt l'opération puis le groupe refait ;
- les messages des collections.

**Pas fait.**
- Les pipelines.
- L'analyse de flot de #217 pour la clôture : l'arbre suffit.
- Un `Workers` de la taille du nombre de cœurs : ce nombre n'est pas lisible depuis le Smalltalk, la taille par défaut est 4.

## Étape 4 : ordonnanceur du groupe de fils (#229, 2026-12-18)

**Ce qui a été fait** (`src/vm/pool.rs`).
- **Une prise du verrou par tranche.** Un fil en prenait trois par tranche : choisir la tâche, compter la tranche, remettre la tâche en file ou la garer. `run` fait maintenant hors du verrou tout ce qui peut s'y faire : tranche, VM rendue ou jetée, état publié, `parked` posé. Il rend un `Done`, et `worker` compte la tranche, remet la tâche en file ou la gare (`park_locked`), puis choisit la suivante sous la même prise.
- **Affinité.** La tâche remise en file par son propre fil (`put_in_queue`, sans réveil) est choisie la première si elle reste la plus en retard du partage pondéré. Elle repart alors sur le même fil (mêmes caches) sans réveiller personne. Si le fil en prend une autre, il réveille un autre fil pour elle.
- **Partage et mode déterministe inchangés.** Le choix reste celui de l'arbre des groupes ; la file déterministe n'a pas changé.

**Mesures** (16 fils logiques sur 8 cœurs, `VM_POOL_STATS=1`, calcul parfaitement parallèle `MC=parallel`, une VM par fil ; ancienne et nouvelle version lancées l'une après l'autre) :

| | prises du verrou | attente du verrou | réveils de fils |
|---|---|---|---|
| 8 fils, avant | 288 872 | 67 à 73 ms | 13 450 |
| 8 fils, après | 96 334 | 13 à 19 ms | 42 |
| 16 fils, avant | 545 716 | 0,5 à 0,98 s | 14 000 à 15 000 |
| 16 fils, après | 181 980 | 0,13 à 0,29 s | 87 |

Le temps total ne change pas au-delà du bruit :
- calcul parallèle à 16 fils : 1,20 à 1,23 s après, contre 0,71 à 1,29 s avant (les mesures sont bimodales pour les deux versions) ;
- acteurs bavards : 2 300 à 3 800 messages/s, avec ±30 % d'un lancement à l'autre quelle que soit la version ;
- pipeline : 21 ms par message, après comme avant.

À 16 fils, l'attente qui reste est d'environ 1 % du temps des fils. L'accélération plafonne parce que 16 fils logiques n'ont que 8 cœurs. Les acteurs bavards sont limités par l'hôte, qui envoie et copie tous les messages.

**Pas fait.** Des files par fil avec vol de travail : le verrou n'est plus le frein, et des files séparées ne garderaient pas le partage pondéré exact entre toutes les VM (temps virtuel par groupe, choisi sur tout l'arbre). À reprendre si une machine à beaucoup plus de cœurs montre de nouveau l'attente du verrou dans les compteurs.

**Tests.**
- `tests/vmpool.rs` (partage pondéré, relève, paniques) et `tests/vmchildren.rs`, chacun lancé trois fois ;
- tests unitaires du groupe ;
- programmes `99-vmworld*` et `88-parallel`, `tests/shell.rs`.

## Étape 5 : parallélisme interne de la VM (#230, 2026-12-18) — mesurée, non faite

Mesures avant de choisir (16 fils logiques, 8 cœurs ; `--st-profile`, chronomètre dans un `.st`, `bench/realtime/gcpauses.st`).

**Snapshot du système** (`st image snapshot`, ≈ 47 s, 5 245 pages, image de 21 Mo) :

| Phase | Temps |
|---|---|
| Écriture de l'image (`ImageWriter snapshotTo:`, parcours du tas vivant) | 26,8 s |
| Description des classes (`classesTextOf:`, empreinte de chaque classe lue à travers les miroirs de l'image) | 11,1 s |
| Index de l'image relue (`ImageHeap>>index`) | 4,3 s |
| Lecture du fichier | 15 ms |

- **L'écriture ne se partage pas** : elle parcourt le tas vivant de cette VM, que les autres VM ne voient pas.
- **La description se partagerait entre des VM `Workers`**, mais chacune devrait recevoir l'image (21 Mo par Wire) et refaire l'index (4,3 s) : environ 7 s à 8 VM au lieu de 11 s, avant même la création des VM. Le gain ne justifie pas la complexité.
- **Les autres postes sont petits.** Le hachage SHA-256 des pages (op `CRYPTO`, en Rust) pèse moins de 3 % de l'ajout. `ImageAddressTable>>slotOf:` paraissait coûteux dans le profil, mais il fait 1,27 sondage par appel en moyenne (3,5 millions d'appels comptés) : le profileur lui attribuait du coût d'à côté.

**GC** (`gcpauses.st`, pauses les plus longues en instructions) :

| Scénario | chemin lent | mineure | remarque | pas du marquage |
|---|---|---|---|---|
| small | 2,1 M | 2,1 M | 0 | 25 |
| old (40 Mo de vivants) | 395 M | 40 M | 21 M | 8,9 M |
| mutate | 83 M | 68 M | 0 | 10,7 M |
| deep | 21,7 M | 21,7 M | 0 | 25 |

- **Les grandes pauses ne viennent pas du marquage.** Ce sont les collectes mineures (copie des survivants jeunes) et le chemin lent de l'allocation, où le tas grandit. Le marquage de l'ancien tas est déjà incrémental, par pas bornés.
- **Un fil auxiliaire de marquage n'enlèverait donc pas ces pauses.** Il faudrait en plus un second interpréteur Lisp sur la même mémoire : le GC est écrit en Lisp et tourne dans la VM.
- **Coût total.** L'étape 0 mesurait le GC à 2 % du temps total.

**Vérification des types de tout le système.** Elle est déjà répartie dans des VM enfants (`st typecheck --jobs N`, 4 par défaut, depuis l'épique #214).

**Verdict.** Rien n'est changé à cette étape : aucune des pistes ne réduit ce que mesurent ses critères pour un coût raisonnable. Les leviers mesurés sont séquentiels :
- l'écriture de l'image en Smalltalk, environ 1,3 µs par octet écrit ;
- les collectes mineures.

Ils relèvent du plan mémoire et des images, pas du multicœur.

## Étape 6 : déterminisme et rejeu (#231, 2026-12-18)

**La règle est tenue.** Chaque fonction parallèle (`Workers`, `parallelCollect:`…) a un équivalent déterministe : la file `det`, prise par défaut sous l'horloge virtuelle. Les harnais n'en utilisent pas d'autre, et aucune suite ne dépend du nombre de cœurs.

**L'enregistrement.** Les VM des isolats ne partagent rien, donc il suffit de garder les entrées de chaque VM, pas l'ordre des tranches entre les fils. Encore faut-il qu'une VM ne dépende que de ses entrées. C'est le cas d'une **réplique** (mode réplique de la VM, plan Croquet) : pas d'heure ni d'aléa à elle, un message vu seulement quand rien d'autre ne tourne.

Mesuré sur une copie du modèle qui fait deux requêtes :

| Copie | Instructions à la fin de la 2e requête, 3 lancements |
|---|---|
| ordinaire (`pool`, `pool`, `det`) | 462 893 256, 462 837 681, 463 018 103 |
| réplique (`pool clock=0`, `det clock=0`, `pool clock=0`) | 463 018 640, trois fois |

**Ce qui a été fait.**
- `Workers replicated: n` crée des répliques sur le groupe de fils, avec un journal (`WorkersLog`).
- Chaque requête est notée avec sa réponse et les instructions de la VM à sa fin. Le compte est pris dans la VM (op `INSTR_COUNT`, temps virtuel), à la fin du bloc enveloppé (`WorkersLog class>>wrap:`).
- Les recréations après une erreur sont notées aussi.
- `replay` refait les requêtes de chaque VM, dans l'ordre, dans des répliques neuves de la file déterministe (`Workers replicatedDeterministic:`), et rend les différences.

**Test.** `tests/stl/88-parallel.st` :
- enregistrement sur de vrais fils (même dans le harnais : placement `pool` demandé), erreur et recréation comprises ;
- rejeu à l'identique ;
- un journal faussé donne deux différences (valeur et instructions) ;
- lancé trois fois de suite pour vérifier qu'il est stable.

**Pas fait.**
- Le rejeu d'un arbre de VM quelconque (les messages entre enfants, `VM_LINK`).
- Le lien avec le débogage omniscient (#97).
Ici, seul le parent envoie aux VM : leurs entrées sont ses requêtes.

## Étape 7 : tampons partagés (#232, 2026-12-18)

**Ce qui a été fait.**
- **`src/vm/shared.rs`, op `SHARED_BUFFER` (94), traitée par la VM.** Un tampon est un tableau de mots atomiques (`AtomicU64`) tenu hors des mémoires des VM.
- **Une table de tampons par VM** (`Vm::shared`, gardée aussi par `Child` pour `give`) : une VM ne se sert que des tampons qu'elle a créés ou reçus.
- **Les commandes** :
  - `new`, `size`, `drop`, `give` ;
  - `read` et `write` pour les octets (écriture partielle d'un mot par une boucle de `compare_exchange`, pour ne pas perdre les octets voisins) ;
  - `load`, `store`, `xchg`, `cas` et `add` pour les mots (`SeqCst` ; un dépassement de `add` est refusé, sans modulaire).
- **Bornes** : tampon d'au plus 1 Gio, lecture d'au plus 16 Mio d'un coup, octets lus et écrits facturés.
- **Smalltalk** : `SharedBuffer` et `SharedBufferError` dans `st/kernel/88-vmworldshared.st`, et `Workers>>share:`.

**Pourquoi un tampon de l'hôte plutôt que des pages partagées entre les mémoires des VM ?** Partager des pages aurait demandé :
- une projection commune, en natif seulement ;
- des atomiques réelles dans `Cas`/`FetchAdd`, jusque dans les deux JIT, pour une zone de la mémoire ;
- et ce sans pouvoir y empêcher un pointeur.

Ici, un pointeur ne peut pas y entrer, l'autorité se donne explicitement, et la page web garde la même sémantique.

**Distribution dynamique des morceaux** (`Workers>>run:on:`, faite à cette étape pour le banc). Le Mandelbrot coûte bien plus au milieu que sur les bords, et un morceau contigu par VM laissait la VM du milieu finir longtemps après les autres. Désormais :
- jusqu'à quatre morceaux par VM ;
- un processus par VM qui prend le morceau suivant dès qu'il a fini ;
- résultats toujours dans l'ordre ;
- la première erreur arrête la distribution et devient une `ParallelError`, comme pour un groupe répliqué.

À 8 VM : 5,06 s → 4,22 s. Avec 16 morceaux par VM : 4,6 s. Un cache des blocs compilés dans les VM ouvrières n'a rien gagné (4,1 s) et n'a pas été gardé.

**Mesures** (`MC=raster`, 400 × 400) :

| VM | ici | `parallelCollect:` | `SharedBuffer` | accélération |
|---|---|---|---|---|
| 1 | 11,4 s | 12,8 s | 13,1 s | 0,87 |
| 4 | 13,2 s | 5,46 s | 5,47 s | 2,40 |
| 8 | 12,6 s | 4,33 s | 4,22 s | 2,97 |

Une boucle entière pure monte à 5,7× sur 8 VM (`MC=parallel`). Le calcul flottant passe moins bien l'échelle, peut-être par l'allocation et le GC de chaque VM ; ce n'est pas mesuré à cette étape.

**Tests.**
- `src/vm/shared.rs` : octets, mots, atomiques, bornes refusées, tampon d'une autre table refusé ; fuzz des bornes (5 000 lectures et écritures au hasard comparées à un `Vec<u8>`) ; 8 fils qui ajoutent et écrivent chacun leur octet d'un même mot sans rien perdre.
- `tests/stl/88-sharedbuffer.st` : API, bornes, aucun objet rangé, numéro non donné refusé, plusieurs VM dans un même tampon, 800 additions atomiques, tampon libéré ici gardé ailleurs, réplique refusée.

## Étape 8 : étude, plusieurs fils dans un même tas (#233, 2026-12-18)

**Question.** Faut-il, en plus des isolats (étapes 1 à 3) et des tampons partagés (étape 7), laisser plusieurs fils système exécuter du Smalltalk dans un même tas, comme Java, RoarVM ou Smalltalk/MT ?

**Ce qu'il faudrait, relevé dans le code.**
- **Une VM par fil, pas une seule.** Le modèle de la VM est mono-fil par construction : une seule mémoire où la pile grandit depuis 0 (`sp`), un seul `ip`, un seul `sys_result`, des interruptions et des tranches comptées par VM. Plusieurs fils demanderaient plusieurs piles dans la même mémoire, et des `Load`/`Store` sur une mémoire que d'autres écrivent en même temps. Les deux JIT (Cranelift et WASM) traduisent des accès ordinaires, et les atomiques `Cas`/`FetchAdd` ne sont atomiques que parce qu'une instruction n'est jamais coupée.
- **L'état du runtime est global.** Le runtime Lisp a **757 globales** (pour 1 187 fonctions), dont l'état de l'interpréteur (`ip-ctx`, `ip-pc`, `ip-sp`, `ip-code`, `ip-lits`, lus dans 6 à 15 fichiers), l'allocation (`om-free`, eden et survivants), le cache de méthodes (`mc-probe`), `st-abort`, les tables de symboles et de classes. Le Lisp n'a qu'un type, le mot, et aucune variable propre à un fil : il faudrait mettre tout cet état dans une structure par fil et la passer partout, ou faire un Lisp à variables de fil.
- **Il faudrait aussi :**
  - des zones d'allocation par fil (TLAB) ;
  - des points sûrs où tous les fils s'arrêtent : `gc-check!` est aujourd'hui un simple test entre deux bytecodes ;
  - une collecte mineure et un marquage parallèles, une barrière d'écriture atomique (cartes, `perm-dirty!`, `gc-shade!`) ;
  - des caches en ligne et une traduction du JIT qui supportent d'être lus pendant qu'un autre fil les change (`CODE_PATCH` jette tout le code natif) ;
  - un `become:` paresseux (`fwd-live`), un changement de forme et une mise à jour du runtime à chaud (#117) qui arrêtent tous les fils ;
  - un modèle mémoire pour les courses du Smalltalk (`OrderedCollection` partagée sans verrou), que le langage n'a jamais eu.
- **Le déterminisme serait perdu, et c'est le plus grave.** Horloge virtuelle, harnais, rejeu (étape 6), répliques Croquet : tout repose sur une exécution mono-fil par VM. Plusieurs fils dans un tas rendraient l'ordre des écritures dépendant du matériel, sauf à tout sérialiser dans le mode déterministe, et donc à tester autre chose que ce qui tourne en vrai.

**État de l'art.**
- **RoarVM** (David Ungar et Sam Adams à IBM Research, Renaissance VM ; portage x86 et publication par Stefan Marr en 2010) fait tourner une image Squeak sur plusieurs cœurs, x86 et Tilera TILE64 à 64 cœurs. C'est une VM de recherche, volontairement non optimisée, qui demandait une image adaptée. Elle a servi aux expériences Sly sur le non-déterminisme assumé (« race and repair »).
- **Smalltalk/MT** (fils natifs dans une image, sous Windows) et **HPS** (VM de VisualWorks : un seul fil Smalltalk, appels C dans des fils à part) : de mémoire, pas vérifié ici.
- **GemStone** : plusieurs processus (gems) partagent un cache de pages d'objets et des transactions, pas un tas vivant. C'est le modèle de notre base objet serveur (épique #283), qui marche déjà.
- La tendance des langages qui ont commencé mono-fil va vers des isolats plus une mémoire partagée explicite : JavaScript (Workers, `SharedArrayBuffer`), Dart (isolats), Erlang. Python, avec le retrait du GIL, montre ce que coûte le chemin inverse sur un runtime existant : des années, et une baisse de vitesse sur un seul fil.

**Comparaison avec ce qui est fait.** Les étapes 1 à 7 donnent déjà :
- un noyau partagé en copie à l'écriture entre VM ;
- des messages, le parallélisme de données, le rejeu ;
- un tampon d'octets partagé avec des atomiques.

Mesures : 5,7× sur 8 cœurs pour du calcul entier, 3× pour un raster, des copies Wire de 115 à 190 Mo/s. Ce que plusieurs fils dans un tas apporteraient en plus, c'est l'accès sans copie à des graphes d'objets partagés et mutables. C'est précisément ce qui crée les courses et casse le déterminisme.

**Verdict : abandonner** pour le code général. Le coût serait une réécriture de la VM, des deux JIT, du runtime Lisp et du GC. Le prix serait le déterminisme, sur lequel reposent les tests, le rejeu et les répliques. Le gain ne viserait que des programmes qui partagent des graphes d'objets mutables. Pour du **code restreint** (numérique, pixels), le `SharedBuffer` et les isolats couvrent le besoin sans toucher au modèle.

Seule piste qui resterait ouverte : des objets **gelés** (immuables, `meta` bit 3 déjà vérifié par le runtime) partagés sans copie entre isolats, comme le segment commun du modèle (`perm-hi`) le fait déjà pour le noyau. Ce serait une extension des isolats, pas plusieurs fils dans un tas.

Sources :
- [RoarVM: The Manycore SqueakVM](https://stefan-marr.de/2010/11/roarvm-the-manycore-squeakvm/) ;
- [Ungar, Adams 2009, Hosting an Object Heap on Manycore Hardware](https://stefan-marr.de/renaissance/ungar-adams-2009-hosting-an-object-heap-on-manycore-hardware-an-exploration.pdf) ;
- [Sly and the RoarVM](https://stefan-marr.de/2012/11/sly-and-the-roarvm-exploring-the-manycore-future-of-programming-2/).

## Étape 9 : outils et guide (#234, 2026-12-18)

**Ce qui a été fait.**
- **Op `POOL_STATS` (95), traitée par la VM.** Elle rend le groupe de fils du processus (état et compteurs de `pool::counters`, sans créer le groupe s'il n'a pas servi), puis une ligne par VM enfant : placement, état, priorité, instructions, tranches. Ces deux derniers comptes sont nouveaux dans la boîte du lien et sont tenus par `consume` à chaque tranche, aussi bien dans le groupe de fils que dans la file déterministe.
- **`st/kernel/99-multicoretool.st`** :
  - `PoolMonitor sample` et `report`, et le relevé `PoolSample`, avec la différence depuis un relevé précédent ;
  - `Workers>>report` et `stats` (requêtes et ms d'attente par VM, relevées par `feed:`), avec les instructions de chaque VM ;
  - l'outil **« Multicœur »** du bureau (sans initiale propre : Q est « Quitter », K, Y et Z servent aux applications des tests du bureau réel ; « Mise au point Lisp », inscrite avant, garde le M) : relevé chaque seconde, `Workers default`, et un calcul parallèle de démonstration lancé par `d` dans un processus de calcul, dont on suit la charge puis le résultat.
- **Guide** : `docs/parallelisme.md` (ancien `docs/multicoeur.md`, complété : briques, outils), avec un lien depuis `docs/vats.md` et le README.

**Test.** `tests/stl/99-multicoretool.st` :
- relevé dans le harnais, VM enfants vues en `det` avec leurs instructions ;
- `Workers report` ;
- l'outil dans un bureau de test : démonstration lancée par `d` et suivie jusqu'à son résultat. Sa taille est réduite par `demoSize:`, car 32 × 200 000 tours prendraient 27 s virtuelles.

**Pas fait.**
- L'intégration dans l'observateur réseau de #141 (épique #149, pas commencée).
- Un profileur qui échantillonne dans chaque VM : `Workers report` donne la répartition par VM, et le profileur Smalltalk reste utilisable dans une VM par `evaluate:`.
- La réutilisation du groupe de fils pour l'OS x86 (#90).
