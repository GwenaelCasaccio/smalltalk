# Piste 2 : spécialisation du runtime selon les invariants de l'image (#118)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Self : maps (OOPSLA 1989), désoptimisation dynamique (PLDI 1992) | Spéculation puis retour en arrière. | Sur le code de l'utilisateur. |
| HotSpot server compiler (JVM'01) | Inlining sur l'analyse de la hiérarchie des classes, désoptimisation. | Les dépendances sont à vérifier dans le texte (seul le résumé a été lu). |
| Truffle/Graal (Onward! 2013, PLDI 2017), `Assumption` | Hypothèse valide jusqu'à son invalidation, qui désoptimise le code compilé. | Hypothèses éparpillées dans les nœuds, sans registre global à interroger ; pour le langage invité, pas pour le GC ni la barrière de l'hôte. |
| PyPy (ICOOOLPS 2011), champs quasi immuables | Retour de l'exécution dans le JIT à traces. | Mêmes limites. |
| Sista (ManLang 2017) | Optimiseur en Smalltalk, code optimisé dans l'image. | Spécialise les méthodes, pas les services de la VM. |
| Druid (*Programming* 2025) | Frontal d'un JIT de base produit depuis l'interpréteur. | En amont, sans spéculation. |
| Vechev, Bacon (ISMM 2004) ; Yang, Blackburn, Frampton, Hosking (ISMM 2012) | Suppression **statique** des barrières redondantes. La barrière d'écriture coûte 0,9 % en moyenne. | Pas de suppression spéculative sur un fait global ; et le gain à attendre est faible. |
| TruffleMATE (DLS 2016, TSE 2018), *Zero-overhead metaprogramming* (PLDI 2015) | VM entièrement réflexive : les opérations de la VM se redéfinissent par un protocole de métaobjets, à coût presque nul quand on ne s'en sert pas, par spécialisation et invalidation. **Le plus proche.** | Pas de registre des invariants du runtime ; le GC de la JVM hôte reste hors de portée. |
| Journal de spéculation de Graal, dépendances de champs de V8 | — | Non vérifiées. |

## Ce qui reste nouveau

Spéculer et désoptimiser du code de runtime est connu (TruffleMATE, Truffle). Il reste :
- **un registre unique et interrogeable** des invariants du runtime, chacun avec le code qui en dépend (« pourquoi cette fonction a-t-elle été recompilée ? »). Exemples d'invariants : aucun objet transféré vivant, aucune redéfinition de `doesNotUnderstand:`, aucun vat léger, pas de marquage en cours ;
- son application à des services déjà bon marché : barrière d'écriture, allocation, recyclage des contextes, recherche des méthodes ;
- la désoptimisation par recompilation de fonctions Lisp du runtime, avec le même service des unités que le reste.

## Question reformulée

Un registre unique d'invariants du runtime, chacun avec le code qui en dépend et recompilé quand il tombe, rend-il la spécialisation du runtime **sûre et mesurable** ? Combien gagne-t-on sur des services déjà bon marché ? ISMM 2012 prédit peu pour la barrière : c'est la première mesure.

## Hypothèses

- **H1** : la plupart des branches lentes de ces services dépendent d'un petit nombre de faits globaux, souvent vrais.
- **H2** : leur suppression spéculative fait gagner au moins 5 % d'instructions sur les bancs concernés. Elle peut être réfutée : c'est un résultat.
- **H3** : deux politiques de vats en conflit apparaissent comme deux exigences contradictoires dans le registre ([piste 3](piste-3-politiques.md)).

## Critères

- Instructions par unité avant et après (`bench/check.sh`, `bench/interp.sh`).
- Nombre d'invalidations et coût de chacune.
- Aucune « barrière manquante » sous `ST_GC_VERIFY=1` ni sous les variantes du GC et du JIT.
- Tests qui cassent chaque invariant en cours d'exécution.

## Sources

- Chambers, Ungar, Lee, *An Efficient Implementation of SELF*, OOPSLA 1989. https://courses.cs.washington.edu/courses/cse501/15sp/papers/chambers.pdf
- Hölzle, Chambers, Ungar, *Debugging Optimized Code with Dynamic Deoptimization*, PLDI 1992. https://bibliography.selflanguage.org/dynamic-deoptimization.html
- Paleczny, Vick, Click, *The Java HotSpot Server Compiler*, JVM'01. https://usenix.org/event/jvm01/full_papers/paleczny/paleczny.pdf
- Würthinger et al., *One VM to Rule Them All*, Onward! 2013. https://lafo.ssw.uni-linz.ac.at/pub/papers/2013_Onward_OneVMToRuleThemAll.pdf
- Würthinger et al., *Practical Partial Evaluation for High-Performance Dynamic Language Runtimes*, PLDI 2017, doi:10.1145/3062341.3062381
- Javadoc Truffle, `Assumption`. https://javadoc.io/static/org.graalvm.truffle/truffle-api/21.2.0/com/oracle/truffle/api/Assumption.html
- Bolz et al., *Runtime Feedback in a Meta-Tracing JIT*, ICOOOLPS 2011 ; champs quasi immuables (commit PyPy). https://mail.python.org/pipermail/pypy-commit/2011-April/049010.html
- Béra, Miranda, Felgentreff, Denker, Ducasse, *Sista*, ManLang 2017. https://hal-imt.archives-ouvertes.fr/PHARO/hal-01596321v1
- Palumbo, Polito, Ducasse, Tesone, *Meta-compilation of Baseline JIT Compilers with Druid*, *Programming* 2025. https://programming-journal.org/2025/10/9/
- Vechev, Bacon, *Write Barrier Elision for Concurrent GC*, ISMM 2004. https://eth-sri.github.io/publications/vechev2004write
- Yang, Blackburn, Frampton, Hosking, *Barriers Reconsidered, Friendlier Still!*, ISMM 2012, doi:10.1145/2258996.2259004
- Chari, Garbervetsky, Marr, *Building Efficient and Highly Run-Time Adaptable VMs*, DLS 2016, doi:10.1145/2989225.2989234
- Chari, Garbervetsky, Marr, Ducasse, *Fully Reflective Execution Environments*, TSE 2018, doi:10.1109/TSE.2018.2812715
- Marr, Seaton, Ducasse, *Zero-Overhead Metaprogramming*, PLDI 2015, doi:10.1145/2737924.2737963
- Non vérifiées : journal de spéculation de Graal, dépendances de représentation des champs de V8.

## Réalisation (2026-12-15)

### Registre des invariants

- **Runtime** (`st/17-invariants.lisp`). Un invariant est une globale Lisp à 1, définie une fois et jamais écrite par le runtime, donc pliée en constante au démarrage. Les chemins chauds lisent le fait par un prédicat qui vaut 0 tant que l'invariant tient (`(prof-counting?)` = `(if inv-no-profiler 0 prof-counting)`, `(stepping?)`). La branche disparaît donc du code.
- **Les deux invariants** :
  - `#noProfiler` : pas de comptes exacts du profileur, dans `activate!`, `send!`, les primitives rapides et le JIT des méthodes (8 fonctions) ;
  - `#noStepping` : pas de pas à pas, dans le chargement des contextes, le retour qui recycle, et les chemins rapides des envois (7 fonctions).
- **Registre** (`st/kernel/99-runtimeinvariants.st`). `RuntimeInvariant` est un objet du système qu'on interroge :
  - `holds` : l'invariant tient-il ;
  - `dependents` : les fonctions actuelles qui ont plié sa globale ;
  - `breaks` : chaque rupture avec sa raison, son coût et les fonctions recompilées ;
  - `RuntimeInvariant whyDeoptimized: 'activate!'` : pourquoi ce code a-t-il été désoptimisé.
- **Rupture.** `break:` écrit la globale à 0 par une unité. La piste 1 a appris aux unités à noter les globales pliées : les fonctions qui l'avaient pliée sont recompilées et lisent de nouveau le drapeau. La boucle de l'interpréteur est relancée (`run-retune!`).
- **Écrivains.** Ce sont les primitives `profilerStartCounts` et les deux primitives du pas à pas. Elles échouent tant que l'invariant tient. Leur repli en Smalltalk le rompt, puis les rappelle : l'outil qui a besoin du fait le rompt lui-même, et aucun écrivain ne peut l'oublier.
- **Pas de rétablissement.** Une globale écrite n'est plus pliée. Rétablir la spécialisation demanderait au service de replier une globale à sa nouvelle valeur. C'est faisable : la dépendance est déjà notée.

### Mesures

- **Code.** Il rétrécit : `send!` 525 → 481 mots, `stjit-send!` 886 → 842, `activate!` 1066 → 1043, `do-return!` 624 → 606, `special-fast!` 185 → 168.
- **Instructions par banc.** Comparées à la piste 1, sans le fichier ajouté au noyau :

  | Banc | Écart |
  |---|---|
  | fib | −1,6 % |
  | blocks | −0,7 % |
  | accessors | −0,8 % |
  | strings | −0,9 % |
  | collection | −0,8 % |
  | numbers | +0,2 % |

  Avec le fichier du registre dans le noyau, les mêmes bancs vont de −0,9 % à +1,8 %. Ajouter un fichier déplace les adresses des objets et donc les collisions du cache des méthodes (2048 entrées, adresse ^ sélecteur), et ce bruit de disposition dépasse le gain. Les bancs restent sous leur référence (`bench/check.sh`).
- **Coût d'une rupture.** 9 à 20 ms en temps réel (piste 1 : une unité, ses dépendants recompilés).

### Bilan des hypothèses

- **H1, confirmée pour ces services.** Les branches lentes de l'activation, de l'envoi et du retour testent quelques drapeaux globaux, presque toujours à 0 : comptes du profileur, pas à pas, transfert paresseux (`fwd-live`, non retenu : il change à chaque `become:`).
- **H2, réfutée.** On gagne au plus 1,6 %, pas 5 %. C'est ce que prédisait l'article d'ISMM 2012 pour des tests déjà bon marché : un chargement et un saut sur 60 à 100 instructions par envoi. Une observation en sort : la disposition du tas, par les collisions du cache des méthodes, pèse plus (±2 %). La piste 1 l'a aussi vu : avec 8192 entrées, le rejeu de la charge est 20 % plus rapide. Agrandir le cache par défaut est une piste de performance à part.
- **H3** : voir la [piste 3](piste-3-politiques.md#réalisation-2026-12-15).

### Désoptimisation correcte

Elle est prouvée de deux façons :
- des tests qui rompent chaque invariant en cours d'exécution, dans une VM enfant : le profileur compte ensuite exactement, le pas à pas marche, le code désoptimisé lit le drapeau ;
- le différentiel de la piste 1 : `RuntimeUpdate` qui rompt les deux invariants est accepté, avec les mêmes résultats que le runtime spécialisé.

Tests : `tests/sunit/runtimeinvariants.st` (9 tests, aussi avec `STL_COMPILER=smalltalk`, `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` et `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`). Les programmes du débogueur et du profileur passent par la rupture. Le lint du runtime est sans avertissement.

### Limites

- Un `run!` englobant reprend sur son ancien code spécialisé jusqu'à ce qu'il revienne.
- Les traductions du JIT des méthodes (unités de ligne 0) lisent toujours les drapeaux : elles ne notent pas leurs dépendances.
- La barrière d'écriture (« pas d'objets anciens ») n'a pas été spécialisée : le fait n'est presque jamais vrai dans une image réelle.
