# Piste 1 : mise à jour à chaud du runtime, validée par rejeu déterministe (#117)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Ginseng (PLDI 2006), Kitsune (OOPSLA 2012), Rubah (OOPSLA 2014), Jvolve (PLDI 2009), DCE VM (PPPJ 2010) | Mise à jour du code d'une **application** et transformation de son état. Jvolve se sert du GC et des points sûrs de la VM. | La VM elle-même (GC, contextes, ordonnanceur) reste figée ; rien n'est validé avant la bascule. |
| Erlang, chargement à chaud | Deux versions d'un module (`current`, `old`), purge de l'ancienne. | Seulement le code des modules : jamais BEAM ni son GC. |
| Ksplice (EuroSys 2009), livepatch Linux, Proteos (ASPLOS 2013) | Mise à jour du noyau ou de l'OS. Proteos ajoute la quiescence et le transfert d'état transactionnel. | Ksplice ne traite pas les changements de sens des structures persistantes. Pas de rejeu de validation. |
| Mx (ICSE 2013), Tachyon (USENIX Security 2012), Mvedsua (ASPLOS 2019) | Ancienne et nouvelle version exécutées ensemble ; sorties comparées ; retour en arrière à la divergence. **Le plus proche de la validation voulue.** | Visent des applications (Redis, vsftpd) et comparent les appels système. Les écarts admis se déclarent dans un DSL, faute de déterminisme. |
| Printezis (JVM'01), Soman, Krintz, Bacon (ISMM 2004) | Changement de collecteur pendant l'exécution. | Collecteurs fixés d'avance et compilés dans la VM : un choix, pas une mise à jour de code. Pas de validation. |
| Klein (Ungar, Spitz, Ausch, OOPSLA/Onward! 2005) | VM de Self en Self, métacirculaire, mise à jour incrémentale, débogage à distance. | Pas de GC auto-hébergé ; inachevé. |
| Squeak (OOPSLA 1997), Cog (VMIL 2011) | VM écrite en Smalltalk et simulée. | Traduite en C hors ligne : le simulateur sert à développer la VM, pas à mettre à jour une VM en service. |
| Pinocchio (OOPSLA 2010) | Interpréteurs de première classe, sous-classés. | Interpréteur d'arbre ; ni GC ni JIT. |
| Bee/LMR (Pimás, Marr, Garbervetsky, *Programming* 8(2), 2024) | Runtime Smalltalk métacirculaire et vivant : GC réglé, recompilations du JIT évitées, optimisations ajoutées pendant l'exécution. **Le plus proche du geste.** | D'après le résumé : pas de validation avant bascule, pas de transfert d'état versionné, pas de rejeu déterministe. |
| JMVX (OOPSLA 2024) | Exécution multi-versions et rejeu pour les langages à GC ; les collectes y font diverger des variantes à tort. | Non lu en entier. |

## Ce qui reste nouveau

Le runtime modifiable en marche existe (Klein, Bee/LMR). La contribution est la combinaison suivante :
- remplacer un service du runtime (GC, cache des méthodes, format des contextes, ordonnanceur) comme une unité Lisp ordinaire ;
- transférer son état interne ;
- **valider avant la bascule** par un rejeu exact dans une VM enfant : même flot d'entrées, mêmes sorties, mêmes comptes d'instructions là où ils ne doivent pas changer, invariants du tas.

Avec Mvedsua ou Mx, l'égalité est approchée et les écarts admis se déclarent dans un DSL. Ici le déterminisme (horloge virtuelle, instructions comptées) la rend stricte. Seules les grandeurs que le changement a le droit de modifier sont déclarées, par service (instructions du GC, `gc-moves`…).

## Question

Un changement d'un service du runtime, appliqué pendant l'exécution avec transfert de son état, peut-il être validé **avant la bascule** par un rejeu déterministe dans une VM enfant, avec un critère d'égalité strict et sans annoter les écarts ?

## Hypothèses

- **H1** : le rejeu détecte un changement défectueux du runtime (mutation volontaire : barrière omise, racine oubliée, mauvais transfert de cache) avant la bascule.
- **H2** : aucun faux positif sur les changements corrects, une fois déclarées par service les grandeurs qu'ils peuvent changer.
- **H3** : la pause de bascule dépend de la taille de l'état transféré, pas de celle du tas.

## Critères

- Bascule à chaud sans perte d'état sur au moins deux composants, dont un avec transfert d'état.
- Mutation volontaire détectée.
- Durée du rejeu et pause de bascule mesurées.
- L'ancienne version ne s'arrête jamais, refus compris (lien avec la [piste 4](piste-4-tour.md)).

## Sources

- Neamtiu, Hicks, Stoyle, Oriol, *Practical Dynamic Software Updating for C*, PLDI 2006. https://www.cs.umd.edu/~mwh/papers/neamtiu06dsu.html
- Hayden, Smith, Denchev, Hicks, Foster, *Kitsune*, OOPSLA 2012, doi:10.1145/2384616.2384635
- Pina, Veiga, Hicks, *Rubah*, OOPSLA 2014, doi:10.1145/2660193.2660220
- Subramanian, Hicks, McKinley, *Dynamic Software Updates: A VM-Centric Approach* (Jvolve), PLDI 2009. https://www.cs.umd.edu/~mwh/papers/jvolve.pdf
- Würthinger, Wimmer, Stadler, *Dynamic Code Evolution for Java*, PPPJ 2010, doi:10.1145/1852761.1852764
- Arnold, Kaashoek, *Ksplice*, EuroSys 2009. https://pdos.csail.mit.edu/papers/ksplice:eurosys.pdf
- Documentation du livepatch Linux. https://docs.kernel.org/next/livepatch/livepatch.html
- Giuffrida, Kuijsten, Tanenbaum, *Safe and Automatic Live Update for Operating Systems*, ASPLOS 2013. https://download.vusec.net/papers/asplos-2013.pdf
- Hosek, Cadar, *Safe Software Updates via Multi-version Execution*, ICSE 2013. https://srg.doc.ic.ac.uk/publications/13-mx-icse.html
- Maurer, Brumley, *Tachyon*, USENIX Security 2012. https://www.usenix.org/conference/usenixsecurity12/technical-sessions/presentation/maurer
- Pina, Andronidis, Hicks, Cadar, *Mvedsua*, ASPLOS 2019, doi:10.1145/3297858.3304063
- Erlang Reference Manual, *Compilation and Code Loading*. https://www.erlang.org/docs/23/reference_manual/code_loading.html
- Printezis, *Hot-Swapping between a Mark&Sweep and a Mark&Compact GC*, JVM'01. https://static.usenix.org/events/jvm01/full_papers/printezis/printezis.pdf
- Soman, Krintz, Bacon, *Dynamic Selection of Application-Specific Garbage Collectors*, ISMM 2004. https://sites.cs.ucsb.edu/~ckrintz/papers/p22-soman.pdf
- Ungar, Spitz, Ausch, *Constructing a Metacircular VM in an Exploratory Programming Environment* (Klein), OOPSLA/Onward! 2005, doi:10.1145/1094855.1094865
- Ingalls et al., *Back to the Future: The Story of Squeak*, OOPSLA 1997, doi:10.1145/263698.263754
- Miranda, *The Cog Smalltalk VM*, VMIL 2011. https://lab-design.github.io/vmil/2011/papers/p03-miranda.pdf
- Verwaest, Bruni, Gurtner, Lienhard, Nierstrasz, *Pinocchio*, OOPSLA 2010, doi:10.1145/1869459.1869522
- Pimás, Marr, Garbervetsky, *Live Objects All The Way Down*, *Programming* 8(2), 2024. https://arxiv.org/abs/2312.16973

## Réalisation (2026-12-15)

### Préalable : des unités compilées comme au démarrage

La piste 5 avait mesuré +3,2 % d'instructions après des sondes posées puis retirées. La cause : une unité compilée à chaud n'inlinait pas les fonctions déjà présentes et ne pliait pas les globales. Un runtime mis à jour à chaud devenait donc plus lent. Les deux compilateurs d'unités font maintenant comme celui du démarrage, octet pour octet : le service Rust (`src/lang/incremental.rs`, `analyze.rs`, `opt.rs`) et `lc` (`src/lang/lc/20-analyze.lisp`, `30-opt.lisp`, `50-unit.lisp`). Ils notent les dépendances pour qu'une redéfinition suivante recompile ce qu'il faut.

- **Inlining des fonctions présentes.** L'unité reçoit le corps des petites fonctions qu'elle appelle, sur six niveaux, sans chaîne littérale, relu dans leur source (`UnitEnv::bodies`, `lc-u-bodies`). Ces corps sont analysés comme fonctions `ext` avec corps, et inlinés comme au démarrage. Les métadonnées de la fonction (`inlined`) gardent le rang de la version actuelle.
- **Pliage des globales constantes.** Une globale pliée au démarrage et jamais écrite depuis, ni par l'unité, est pliée à sa valeur en mémoire (`CodeService::compile` reçoit un lecteur de la mémoire ; `lc` lit la cellule). La dépendance est notée dans `folded` : quand la globale est écrite, les fonctions qui l'ont pliée sont recompilées et la lisent.
- **Réinlining.** Une fonction dont **une version**, actuelle ou ancienne, a inliné une fonction redéfinie est recompilée. Cela couvre le point de sonde retiré, redevenu vide : la version de `mn-copy` faite pendant la pose l'appelait. Une première règle, « recompiler tous les appelants d'une fonction redevenue petite », recompilait aussi le test en cours, que le lanceur des tests Lisp relançait sans fin. Elle est abandonnée.
- **Unité sans métadonnées** (ligne 0 : méthodes Smalltalk traduites par le JIT) : rien n'y est noté, donc rien n'y est inliné ni plié.
- **Piège trouvé.** `dbg-never` (traces) servait à rendre une fonction non inlinable par `(if dbg-never (return 0))`. Pliée, la globale faisait disparaître ce `return`. Elle est maintenant écrite deux fois, pour n'être jamais pliée.

Mesuré sur la charge de la piste 5 :

| Mesure | Instructions |
|---|---|
| Deux mesures sans sonde | 251 295 427 et 251 363 076 (écart 0,03 %) |
| Après pose et retrait d'une sonde aux trois points | 251 419 241 (+0,05 % ; avant : +3,2 %) |

Le désassemblage de `mn-copy` après pose et retrait est celui du démarrage, aux adresses près.

Tests :
- `tests/lc.rs` : sept unités de plus (fonction présente inlinée, globale pliée puis écrite, fonction grossie puis redevenue petite, fonction jamais inlinée, corps avec chaîne). Les deux compilateurs y donnent le même code, les mêmes patchs et les mêmes métadonnées.
- Trois tests du service dans `src/lang/incremental.rs`.
- Suites `lisptest`, `lispdebug`, `lint`, golden Lisp, et les programmes `44-lisp-*`.

### Mise à jour validée avant la bascule (`st/kernel/99-runtimeupdate.st`)

`RuntimeUpdate` décrit un changement du runtime : du Lisp, avec des définitions puis, au niveau principal, le transfert de l'état du service. `validate` procède en trois temps :

1. Il fait une VM enfant copie de l'hôte (la référence), puis une copie de celle-ci (le candidat) : même instantané.
2. Il applique le changement dans le candidat.
3. Il rejoue dans les deux la même charge déterministe : dictionnaire, tri, 60 closures, retour non local, exceptions, `ensure:`, objets de quinze classes, une collecte complète.

Le critère est strict, sans écart annoté : mêmes résultats, et `heap-verify` à 0 dans le candidat après une collecte complète. `apply` refuse un changement non validé ou refusé. Sinon il l'applique chez l'hôte et mesure la pause.

L'hôte ne s'arrête jamais. La validation tourne sur l'ancien runtime ; un changement fatal ne tue que l'enfant (`WorldError`, raison rapportée).

**Ancien code encore actif.** Une activation déjà commencée garde son code : c'est la question de la quiescence de Ksplice ou de Kitsune. Ici, c'est la boucle `run-fast!` (qui ne revient pas) et un `run!` englobant. Le changement se termine par `(run-retune!)` : la boucle revient au prochain gestionnaire et repart sur son nouveau code. Un transfert d'état doit rester correct pour l'ancien code qui tourne encore. Un cache plus grand l'est : l'ancien masque n'atteint qu'une partie de la table, et chaque entrée vérifie sa clé.

Deux services, chacun avec transfert d'état :

| Changement | Transfert | Validation |
|---|---|---|
| Cache des méthodes 2048 → 4096 ou 8192 entrées | nouvelle table, entrées valides rangées de nouveau ; `mc-size` écrite, ses lecteurs pliés recompilés | acceptée, appliquée chez l'hôte |
| Listes libres des contextes 64 → 128 tailles | nouveau vecteur, listes recopiées ; `ctx-free-max` écrite | acceptée, appliquée chez l'hôte |
| Mutation : le transfert range dans chaque entrée la méthode de l'entrée suivante | | refusée : l'enfant meurt (message non compris, ou dépassement) |
| Mutation : le retour recycle aussi un contexte échappé (capturé par une closure) | | refusée : résultats différents (somme des closures 6595 au lieu de 4347) |
| Fatal (piste 4) : `(define (lookup c sel) 0)` | | refusée : l'enfant meurt, l'hôte continue |
| Lisp qui ne compile pas | | refusée |

**Pause de bascule** (`st`, temps réel ; instructions de la VM entre parenthèses) :

| Bascule | µs | Instructions |
|---|---|---|
| Cache → 4096 (premier changement : les lecteurs pliés de `mc-size` sont recompilés) | 15 400 à 18 400 | 203 000 |
| Cache 4096 → 8192 | 9 200 à 10 600 | 187 000 |
| Cache → 65 536 | 9 800 à 12 200 | 306 000 |
| Cache → 1 048 576 | 21 700 à 24 300 | 2 117 000 |
| Cache 1 048 576 → 2048 (transfert d'un million d'entrées) | 14 800 à 17 000 | 24 204 000 |
| Contextes → 128 (premier changement) | 15 000 à 15 500 | 163 000 |
| Contextes → 64 | 8 800 à 8 900 | 62 000 |
| Avec 150 000 tableaux de plus vivants (~27 Mo) : cache → 8192, cache → 2048, contextes → 128 | 8 600 à 9 100 | 130 000, 259 000, 62 000 |

**Validation** (`st`, tas de 64 Mo) : 1,1 à 1,55 s en tout. Copie de l'hôte : 0,16 s. Copie d'un enfant (`cloneOf:`) : 0,5 à 0,7 s. Rejeu : 0,25 à 0,4 s par VM. Bascule dans le candidat : 20 à 39 ms. La première version faisait trois copies (un instantané, puis deux copies) : 2,1 à 2,7 s. Rejouer les deux VM en même temps ne gagne rien ici, car les deux enfants partagent les mêmes fils.

### Bilan des hypothèses

- **H1, confirmée sur ce corpus.** Les deux mutations et le changement fatal sont détectés avant la bascule. La détection dépend de la charge : une mutation que la charge n'exerce pas passe. Une barrière d'écriture omise ne se voit que si une collecte suit l'écriture ; la charge en fait une complète, et le candidat repasse `heap-verify`.
- **H2, confirmée sur les deux changements**, sans écart annoté. Une grandeur doit pourtant être déclarée : un changement qui modifie l'ordre ou le nombre des allocations (recyclage des contextes) change les oid des objets suivants, donc `identityHash` et l'ordre des tables par identité. La charge par défaut n'en dépend pas. Une charge qui en dépend donnerait un faux positif sur un changement correct. Les instructions, les collectes et les oid sont des grandeurs qu'un changement du runtime a le droit de modifier.
- **H3, confirmée.** En instructions, la pause suit la taille de l'état transféré (24 millions pour un million d'entrées, sinon 60 000 à 300 000), pas celle du tas (mêmes chiffres avec 27 Mo vivants de plus). En temps réel, la compilation de l'unité domine (environ 9 ms). Le premier changement d'un service coûte plus cher (15 à 18 ms), car il recompile les fonctions qui avaient plié sa constante. Ensuite, elles lisent la globale.

### Limites

- **Coût caché après la bascule.** Le code natif du JIT est jeté à tout `CODE_PATCH` et se refait ensuite.
- **Mémoire Lisp.** Une unité consomme de la mémoire jamais rendue, tout comme l'ancienne table ou l'ancien vecteur après un transfert.
- **Activations englobantes.** Un `run!` englobant reprend sur son ancien code jusqu'à ce qu'il revienne ; un transfert doit le supporter.
- **Ce qui est vérifié.** La charge est un texte Smalltalk (`workload:`), et le rejeu ne vérifie que ce qu'elle exerce. Rejouer le flot réel d'une session (entrées enregistrées des répliques, `docs/croquet.md`) reste à faire.
- **Coût des copies.** Il domine la validation. Copier un enfant coûte trois à quatre fois plus que copier l'hôte (`clone_vm`) : piste d'amélioration.

Tests : `tests/sunit/runtimeupdate.st` (8 tests, aussi avec `STL_COMPILER=smalltalk`, `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` et les deux variantes du GC).

**Depuis l'épique #299 (étape 10g-3).** La forme Lisp (`named:lisp:`) n'existe plus. Un changement est une méthode d'un module (`module:method:`), un transfert écrit dans le dialecte et exécuté par `SysCompiler evaluate:` (`named:transfer:`, comme `methodCacheSize:`), ou des invariants rompus (`breaking:`). `contextFreeLists:` a été retiré : le nombre de listes est une constante du module `SysRtInterp` depuis l'étape 8h, et écrire la globale ne changeait plus le code qui sert le runtime. Voir `docs/journal/runtime-smalltalk.md`.
