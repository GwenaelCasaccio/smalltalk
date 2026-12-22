# Piste 5 : sondes dans le runtime, écrites depuis l'image (#121)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| DTrace (Cantrill, Shapiro, Leventhal, USENIX ATC 2004) | Instrumentation seulement dynamique, « zero probe effect » quand elle est coupée, des dizaines de milliers de points. | — |
| Pin (PLDI 2005), DynamoRIO (thèse MIT 2004) | Instrumentation binaire par un cache de code (0 à 30 % de surcoût). | — |
| eBPF, kprobes | Coûts mesurés : kprobe vide ≈ 137 ns, tracepoint ≈ 15 ns (banc de Cloudflare). | Pas de source académique primaire trouvée. |
| Reflectivity et MetaLinks (*Programming* 2020) | Sondes à l'intérieur des méthodes, posées par recompilation. | Dans le code de base, pas dans la VM. |
| TruffleMATE (DLS 2016) | Profilage adapté par le protocole de métaobjets de la VM. | — |
| SystemTap, JVM TI | — | Non vérifiés. |

## Ce qui reste nouveau

Peu de choses. Une sonde posée par recompilation et sans coût une fois retirée est connue (DTrace, MetaLinks).

Il reste une sonde dont l'effet est **exactement mesurable** dans une exécution déterministe. Retirée, elle laisse le même code et les mêmes comptes d'instructions. Posée, ses instructions sont comptées, donc visibles, et pourraient être cachées de l'horloge virtuelle par l'op `CLOCK_HIDE` pour ne pas changer le rythme. C'est de l'ingénierie utile, pas une question de recherche forte.

## Verdict : outil, pas recherche

À faire en premier, comme outil de mesure et de débogage des pistes 1 et 2 : observer le GC ou la recherche des méthodes pendant un rejeu, compter ce qu'un invariant suppose. Critères du ticket :
- coût nul sans sonde, vérifié par des comptes d'instructions identiques ;
- sondes dans le GC sans corruption du tas (`heap-verify`) ;
- suites vertes.

## Sources

- Cantrill, Shapiro, Leventhal, *Dynamic Instrumentation of Production Systems* (DTrace), USENIX ATC 2004. https://www.usenix.org/legacy/event/usenix04/tech/general/full_papers/cantrill/cantrill_html/
- Luk et al., *Pin: Building Customized Program Analysis Tools with Dynamic Instrumentation*, PLDI 2005, doi:10.1145/1065010.1065034
- Bruening, *Efficient, Transparent, and Comprehensive Runtime Code Manipulation* (DynamoRIO), thèse MIT 2004. https://dspace.mit.edu/handle/1721.1/30160
- Banc des coûts des sondes eBPF (Cloudflare). https://github.com/cloudflare/ebpf_exporter/blob/v2.4.1/benchmark
- Reflectivity et TruffleMATE : voir les pistes [3](piste-3-politiques.md) et [2](piste-2-specialisation.md).
- Non vérifiés : SystemTap, Kprobes (documentation du noyau non consultée), JVM TI.

## Réalisation (2026-12-15)

**Runtime** (`st/16-probes.lisp`).
- Trois points de sonde : `probe-gc-move!` (copie d'un objet par la collecte mineure, dans `mn-copy`), `probe-lookup-miss!` (recherche d'une méthode absente du cache global, dans `lookup`) et `probe-context-refused!` (contexte qui n'est pas recyclé au retour, dans `do-return!`).
- Chaque point est une fonction vide. Inlinée, elle ne laisse aucune instruction : le code et les comptes d'instructions du runtime sont ceux d'avant.
- Le code d'une sonde écrit des événements de cinq mots `[sonde][a][b][c][d]` dans un tampon circulaire du Lisp (`probe-buf`, 4096 événements, `probe-count`). Il n'alloue rien, n'envoie aucun message et ne garde aucun objet : seulement des oid (stables, `identityHash`), des tailles et des codes.

**Image** (`st/kernel/99-lispprobes.st`).
- `RuntimeProbe on: #gcMove|#lookupMiss|#contextRefused` crée une sonde. Ses filtres : `where: champ is: valeur`, où un objet se compare par son oid et une raison par son code, et `where: champ atLeast: n`.
- `do:` donne le bloc Smalltalk appelé à la lecture. `install` et `remove` posent et retirent la sonde. `during: aBlock` rend les événements vus pendant le bloc.
- `RuntimeProbe drain` lit le tampon par `Lisp read:` (aucune primitive nouvelle) et rend chaque événement à sa sonde. Les mots sont d'abord tous copiés : la lecture alloue, et des sondes posées sur la collecte écrivent pendant ce temps. Un événement écrasé avant d'être copié est compté dans `RuntimeProbe lost`.
- `RuntimeProbeEvent>>objectAt:` retrouve une classe, un sélecteur ou une méthode par son oid.
- Poser une sonde recompile le point avec le code de toutes les sondes de ce point (`LispEnvironment primCompile:name:line:`, même fichier et même ligne, sans passer par le journal des modifications). Le service des unités recompile ses dépendants. Retirer la dernière sonde d'un point remet sa source d'origine.
- Depuis l'épique #299 (étape 10g-2), le code des sondes est écrit dans le dialecte du runtime et compilé par `SysCompiler` (un module par point, `SysProbeGcMove`…) ; l'entrée du point devient un saut vers sa fonction, et le retrait remet l'instruction d'origine. Voir `docs/journal/runtime-smalltalk.md`.

**Tests** : `tests/sunit/lispprobes.st` (8 tests, aussi avec `STL_COMPILER=smalltalk`) :
- points et champs, erreurs ;
- aucun appel aux points dans le code qui les inline ;
- échec du cache filtré par sélecteur : un seul événement, puisque l'appel suivant trouve le cache ; classe et sélecteur retrouvés ;
- deux sondes sur le même point, source d'origine rendue après le retrait ;
- copies des instances d'une classe par la collecte, puis `heap-verify` à 0 ;
- événements perdus quand le tampon déborde entre deux lectures ;
- contextes refusés parce qu'échappés ;
- code Lisp produit.

**Mesure : coût nul sans sonde.** Instructions des bancs (`st --compiler lisp --profile`), même branche avec et sans les trois appels aux points :

| Banc | Sans les points | Avec les points (vides) |
|---|---|---|
| pixels | 131 927 406 | 131 927 406 |
| identity | 45 493 901 | 45 493 901 |
| gc | 619 329 918 | 619 329 918 |
| fib | 9 092 310 | 9 092 310 |
| dictionary | 40 843 679 | 40 843 679 |
| blocks | 11 823 584 | 11 823 584 |

Les comptes sont identiques à l'instruction près. Par rapport à `master`, ils diffèrent de −0,13 % à +0,01 % (pixels 132 046 803 → 131 878 763, gc 619 266 481 → 619 325 497). Cet écart vient du fichier et des classes ajoutés au noyau, qui déplacent les adresses et donc les collisions du cache de méthodes, pas des points de sonde. `./bench/check.sh` : aucun banc au-dessus de sa référence.

**Mesure : le coût après retrait n'est pas nul.** La charge de travail alloue 20 000 tableaux, fait 300 fois `(1 to: 50) asArray reverse`, puis une collecte complète. Instructions de la VM (op `INSTR_COUNT`) :

| Mesure | Instructions |
|---|---|
| Deux mesures de suite, sans sonde | 251 524 831 et 251 396 402 (écart 0,05 %) |
| Après avoir posé puis retiré une sonde à chacun des trois points | 259 817 457 (**+3,2 %**) |

La cause est le compilateur des unités. Une unité **n'inline pas les fonctions déjà présentes et ne plie pas les globales** (`src/lang/incremental.rs` ; `lc/50-unit.lisp` fait de même) : c'est ce qui rend connues toutes les dépendances d'une redéfinition suivante. Les dépendants d'un point (`mn-copy`, `send!`, `do-return!`…), recompilés depuis leur source, perdent donc ce que le compilateur du démarrage leur avait donné. Par exemple, dans `mn-copy`, `(& meta meta-mark)` devient une lecture de la globale au lieu de `push 16`, et `data-words` devient un appel.

C'est vrai de toute redéfinition d'une fonction du runtime (traces `dbg-trace!` comprises), pas seulement des sondes. C'est un préalable de la [piste 1](piste-1-mise-a-jour.md) : un runtime mis à jour à chaud ne doit pas devenir plus lent. Le compilateur des unités y apprend à inliner et à plier comme au démarrage, en notant ces dépendances (#117).

**Corrigé avec la piste 1 (#117).** Les deux compilateurs d'unités inlinent et plient maintenant comme au démarrage. Après pose et retrait, l'écart tombe à +0,05 %, dans le bruit de la mesure, et `mn-copy` est identique à celle du démarrage ([détails](piste-1-mise-a-jour.md#réalisation-2026-12-15)).
