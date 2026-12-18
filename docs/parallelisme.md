# Parallélisme et multicœur

Tirer parti de plusieurs cœurs sans perdre le déterminisme : des **isolats** (une VM par travail), qui partagent le noyau en lecture seule et s'échangent des valeurs par Wire. Les processus Smalltalk d'une même VM restent sur un seul fil. Journal : [journal/multicoeur.md](journal/multicoeur.md).

## Les briques

| Brique | Ce qu'elle donne | Où |
|---|---|---|
| **Isolats** | une VM par travail, copiée du modèle des conteneurs en copie à l'écriture (le noyau est partagé, pas copié), sur le groupe de fils (`pool`) ou dans la file déterministe (`det`) | `VmWorld fromTemplate`, `VmWorld pooled` ; guide des conteneurs dans le README |
| **Messages** | valeurs copiées par Wire entre VM ; objets qui se parlent par promesses | `w root evaluate: '…' with: x` ; [`docs/vats.md`](vats.md) |
| **Transfert** | gros messages sans concaténation ni copie superflue (tableaux de valeurs en octets Wire) | journal, étape 2 |
| **Parallélisme de données** | `parallelCollect:` et compagnie, `Workers` | ci-dessous |
| **Tampons partagés** | octets et mots atomiques partagés sans copie | ci-dessous |
| **Déterminisme et rejeu** | répliques, journal, `replay` | ci-dessous |
| **Outils** | charge du groupe de fils et des VM, où passe le temps d'un calcul réparti, outil « Multicœur » du bureau | ci-dessous |

## Parallélisme de données

Les morceaux d'une collection sont traités en parallèle, chacun dans une VM préchauffée depuis le modèle des conteneurs. Les résultats reviennent toujours dans l'ordre de la collection.

```smalltalk
(1 to: 1000) parallelCollect: [:x | x * x].
(1 to: 1000) parallelInject: 0 into: [:a :b | a + b].
#('a' 'b' 'c') parallelMap: [:s | s size] reduce: [:a :b | a + b].
(1 to: 8) parallelDo: [:i | ...].
```

**Les VM.** Ces messages passent par `Workers default`, un groupe de 4 VM partagé (`Workers defaultSize: n` en change la taille, `Workers reset` le détruit). Un groupe à soi se crée par `Workers new: n` :
- il offre `collect:over:`, `do:over:`, `inject:into:over:` et `map:reduce:over:` ;
- `kill` le détruit ;
- une VM est créée au premier usage, et le modèle aussi s'il n'existe pas encore.

**Les blocs doivent être clos.** Un bloc passé à une autre VM y est recompilé depuis son texte, retrouvé dans la source de sa méthode, d'un `Eval` ou d'un do-it. Il ne doit donc dépendre que de ses arguments et des globales du noyau. Sont refusés avant tout envoi (`ParallelError`) :
- `self`, `super`, `thisContext` ;
- une variable de la méthode ou d'un bloc englobant ;
- une variable d'instance ;
- `^`.

`aBlock isClosed` et `aBlock sourceText` montrent ce qui sera envoyé. Un bloc sans source se passe en texte : `parallelCollect: '[:x | x + 1]'`.

**Les valeurs.** Les éléments et les résultats passent par Wire : `nil`, booléens, nombres, caractères, chaînes, symboles et tableaux de ces valeurs. Les classes de l'utilisateur n'existent pas dans les VM du modèle.

**Les réductions.** `parallelInject:into:` et `parallelMap:reduce:` demandent un bloc associatif :
- chaque morceau est réduit dans sa VM ;
- puis les réductions des morceaux sont combinées ici, dans l'ordre, à partir de la valeur initiale.

**Les erreurs.** La première erreur rompt l'opération. Les VM du groupe sont détruites, ce qui abandonne les travaux en cours ; elles sont refaites au prochain usage. L'erreur est signalée à l'appelant (`BrokenPromise`, avec le message de l'erreur distante).

**Le déterminisme.** Dans les harnais, sans fil, les mêmes VM sont servies dans la file déterministe : mêmes résultats, même ordre (`tests/stl/88-parallel.st`).

**L'accélération.** Le banc `MC=collect` de `bench/multicore.sh` donne, pour 3 millions de tours par élément et un élément par VM :
- 4 VM font le travail en 308 ms, autant qu'une seule ;
- sur 8 VM, `parallelCollect:` va 4,3 fois plus vite que `collect:`.

## Déterminisme et rejeu

Les messages parallèles ont un équivalent déterministe : sous l'horloge virtuelle (harnais, rejeu), les VM des `Workers` sont servies dans la file déterministe de l'arbre. Aucun test ne dépend du nombre de cœurs.

**Rendre une exécution sur plusieurs cœurs rejouable.**

```smalltalk
w := Workers replicated: 4.
w collect: [:x | ...] over: data.
log := w log.
w kill.
log replay.       "#() : à l'identique"
```

`Workers replicated: n` crée des VM **répliques** (copies du modèle avec `clock=0`, comme celles des sessions répliquées : voir `docs/croquet.md`) :
- elles n'ont ni heure ni aléa à elles ;
- un message n'y est vu que quand rien d'autre n'y tourne ;
- chacune ne dépend donc que de la suite de ce qu'on lui envoie, que ses tranches tournent sur des fils ou dans la file déterministe.

**Le journal** (`w log`, un `WorkersLog`) garde pour chaque VM, dans l'ordre :
- ses requêtes (texte du bloc, argument) ;
- ses réponses (valeur, ou erreur) ;
- les instructions de la VM à la fin de chaque requête ;
- ses recréations après une erreur.

**Le rejeu.** `replay` refait tout dans des répliques neuves de la file déterministe. Il rend les différences de résultat ou d'instructions, vide si tout est identique. Une copie ordinaire du modèle, elle, ne se rejoue pas : son compte d'instructions dépend du rythme réel (minuteurs, moment d'arrivée des messages).

**Limites.**
- Le rejeu repart du modèle des conteneurs de la session : il se fait dans la même session.
- Le journal garde tout ce qui a été envoyé et reçu : il est fait pour une exécution à étudier, pas pour un groupe qui sert longtemps.

## Tampons partagés

Un `SharedBuffer` est un tableau d'octets que plusieurs VM lisent et écrivent **sans le copier**, à la manière du `SharedArrayBuffer` de JavaScript. Il ne contient que des octets et des entiers de 64 bits : aucun objet ne peut y être rangé.

```smalltalk
b := SharedBuffer new: 400 * 400.
w := Workers new: 8.
id := w share: b.               "donné à chaque VM du groupe"
w do: [:a | | sb | sb := SharedBuffer handle: a first.
        sb bytesAt: a last put: (...)] over: {{id. 1}. {id. 401}. ...}.
b bytesAt: 1 size: 400.
```

**Octets.** Indices à partir de 1, comme les collections :
- `bytesAt: i size: n` rend une `String` ;
- `bytesAt: i put:` écrit une `String` ou un `ByteArray` ;
- `byteAt:` et `byteAt:put:` lisent et écrivent un seul octet.

**Mots de 64 bits.** Le mot k couvre les octets 8k − 7 à 8k. Ces opérations sont atomiques et séquentiellement cohérentes ; toutes, sauf `wordAt:put:`, rendent l'ancienne valeur :
- `wordAt:` lit le mot et `wordAt:put:` l'écrit ;
- `compareAt:expect:put:` ne pose la valeur que si le mot valait celle attendue ;
- `addAt:delta:` ajoute ; un dépassement des 64 bits est une erreur et laisse le mot inchangé ;
- `swapAt:with:` remplace.

**Ordre entre VM.** Les lectures et écritures d'octets n'ont aucune garantie d'ordre entre VM. Un mot écrit en partie ne perd pas pour autant les octets voisins qu'une autre VM y a écrits. Pour se synchroniser, passer par les mots atomiques.

**Capacité.**
- Une VM ne se sert que des tampons qu'elle a créés ou qu'on lui a donnés : `giveTo: aVmWorld` pour un enfant, `Workers>>share:` pour tout un groupe.
- Le numéro d'un tampon (`id`) se passe dans les messages, mais il ne donne rien seul.
- `release` retire le tampon à cette VM ; les autres le gardent tant qu'elles l'ont.
- Une copie d'une VM n'emporte aucun tampon. Une réplique n'en a pas : elle reste déterministe.
- Toute erreur est un `SharedBufferError` : borne, non-entier, objet, tampon inconnu.

**Déterminisme.** Dans la file déterministe, les VM ne tournent qu'une à la fois, donc leurs accès sont ordonnés par la file.

**Mesures.** Banc `MC=raster` de `bench/multicore.sh` : un Mandelbrot de 400 × 400 pixels, une ligne par élément, en 12,6 s sur une seule VM. Il va 2,4× plus vite sur 4 VM et 3,0× sur 8, aussi bien par `parallelCollect:` que par un `SharedBuffer`. Ici les lignes sont petites, donc leur copie par Wire ne coûte rien : le tampon partagé sert surtout quand le résultat est gros ou quand les VM doivent travailler sur les mêmes octets.

## Outils

**`PoolMonitor sample`** fait un relevé (`PoolSample`) de deux choses :
- le groupe de fils du processus : fils, VM en file et en tranche, fils relevés, tranches, réveils, prises du verrou et attente ;
- chaque VM enfant de cette VM : placement, état, priorité, instructions faites, tranches.

`PoolMonitor report` en donne le texte, et `reportSince: unRelevéPrécédent` ajoute ce qui a changé depuis. Les mêmes compteurs s'écrivent en sortant de `st` avec `VM_POOL_STATS=1`.

**`aWorkers report`** dit où passe le temps d'un calcul réparti. Pour chaque VM du groupe : requêtes faites, ms passées à les attendre, instructions faites. Ces nombres sont aussi dans `aWorkers stats`.

**L'outil « Multicœur »** du bureau (catégorie Conteneurs ; sans initiale propre, les lettres libres servant aux applications des tests du bureau) montre ce relevé chaque seconde, avec le groupe `Workers default`. `d` y lance un calcul parallèle de démonstration, que l'on regarde de bout en bout ; `g` relit.

**Bancs** : `./bench/multicore.sh [fils…]` (scénarios `parallel`, `collect`, `raster`, `pipeline`, `chatty`, `transfer`).

## Pour aller plus loin

Journal : [`docs/journal/multicoeur.md`](journal/multicoeur.md). Il contient les mesures de chaque étape et deux études :
- le parallélisme interne de la VM, mesuré et non fait ;
- plusieurs fils dans un même tas, abandonné. Le multicœur passe par les isolats et les tampons partagés.
