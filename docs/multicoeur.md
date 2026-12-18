# Multicœur

Tirer parti de plusieurs cœurs sans perdre le déterminisme : des **isolats** (une VM par travail), qui partagent le noyau en lecture seule et s'échangent des valeurs par Wire. Les processus Smalltalk d'une même VM restent sur un seul fil. Journal : [journal/multicoeur.md](journal/multicoeur.md).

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
