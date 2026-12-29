# Piste 10 : contrats de performance dans un langage dynamique (#104)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| PSpec (Perl, Weihl, SOSP 1993), assertions de Vetter et Worley (SC 2002), Stochastic Performance Logic (ICPE 2012, ASE 2017) | Assertions de performance vérifiées sur des mesures ; assertions relatives testées statistiquement. | Pas de lien avec le code compilé ; ni allocation ni registres. |
| Optimization Coaching (St-Amour, Tobin-Hochstadt, Felleisen, OOPSLA 2012), Feature-Specific Profiling (CC 2015) | Explication des optimisations manquées et des remèdes ; coûts attribués aux constructions. **Précédent de l'explication.** | Pas de contrats déclarés ; Racket compilé en avance, pas de spéculation. |
| sourir (Flückiger et al., POPL 2018) | Hypothèses explicites (`assume`) dans l'IR ; correction sous ces hypothèses. | Aucune propriété de coût. |
| Truffle `CompilerAsserts` | Assertions vérifiées par le JIT, avec position dans le source. **Le plus proche.** | Pour l'implémenteur du langage, pas pour son utilisateur ; ni cycles ni registres. |
| PyPy `test_pypy_c`, V8 `%GetOptimizationStatus` | Tests qui comparent la trace optimisée à un motif (pas d'allocation, gardes) ; tests d'optimisation et de désoptimisation. | Tests internes du JIT, pas des annotations du programme ; sans explication. |
| Swift `@_noAllocation`, `@_noLocks` ; Julia AllocCheck.jl, JET.jl ; Rust `assert_no_alloc` | Absence d'allocation ou de verrou vérifiée sur l'IR (SIL, LLVM) ; contrôle à l'exécution pour Rust. AllocCheck prévient que le résultat change d'une version de Julia à l'autre. | Langages compilés en avance ; pas de spéculation. |
| uiCA (Abel, Reineke, ICS 2022), WCET (Wilhelm et al., TECS 2008), RAML (Hoffmann et al.) | Débit d'un bloc prédit à environ 1 % sur Intel ; bornes sûres du pire cas ; bornes de ressources par les types. | Caches et branches (uiCA) ; code statique. |

## Ce qui est déjà couvert

- Assertions sur des mesures, annotations statiques des langages compilés en avance, assertions vérifiées par un JIT pour l'implémenteur, tests internes des traces, explication des optimisations, hypothèses formalisées, prédiction de cycles.
- Aucun article intitulé « contrats de performance pour langages dynamiques » n'a été trouvé.

## Ce qui reste nouveau

La piste est **gardée**. Rien de trouvé ne réunit ces quatre points :
1. contrats écrits **par l'utilisateur** dans le source d'un langage dynamique ;
2. vérifiés sur la **version optimisée** elle-même (IR SSA, puis code de la VM) ;
3. attachés aux **gardes** sous lesquelles ils valent (le `assume` de sourir porté par le contrat), et **revérifiés à chaque réoptimisation** (AllocCheck montre que le besoin est réel) ;
4. **expliqués** quand ils échouent, à la manière d'Optimization Coach : site d'envoi non inliné, objet qui s'échappe, garde qui désoptimise.

Reformulations :
- « < N cycles par élément » n'est qu'une prédiction d'un modèle de débit (hors caches et branches), à énoncer comme telle, jamais comme une borne à la WCET. Le compte d'instructions de la VM, exact et déterministe, est une première mesure qui ne demande aucun modèle.
- Après une désoptimisation, le contrat est **suspendu**. Il faut une politique : avertir, refuser la version, compter.
- Les propriétés structurelles (`#noAllocation`, `#noSend`, « tient en registres ») sont décidables sur l'IR. On commence par elles.

## Question

Un contrat déclaré par pragma (`<expect: #noAllocation>`) peut-il être vérifié sur chaque version optimisée d'une méthode, sous ses gardes, revérifié à chaque réoptimisation, et expliqué de façon utile quand il échoue ?

## Hypothèses

- **H1** : l'IR SSA vérifiée permet de décider `#noAllocation` et `#noSend` en une passe (les objets remplacés par des cases n'allouent pas ; tout `new` ou envoi restant est un témoin).
- **H2** : le témoin (instruction de l'IR) se ramène à une ligne du source par la table des portées déjà tenue pour le profileur et le débogueur.
- **H3** : un contrat qui tient sous les gardes et échoue après désoptimisation se signale par l'événement de désoptimisation, sans coût sur le chemin chaud.

## Critères d'un premier prototype

- `<expect: #noAllocation>` vérifié par l'optimiseur sur une dizaine de méthodes du noyau, en CI.
- Rapport qui nomme l'allocation fautive (ligne, sélecteur, raison : site non inliné, objet échappé).
- Mutations volontaires (un `new` ajouté, un envoi qui empêche l'inlining) détectées.
- Explications jugées utiles sur un petit corpus (relecture).

## Risques

- L'optimiseur est coupé par défaut ; un contrat ne vaut que là où il tourne.
- Le contrat peut dépendre d'un profil (méthode froide jamais optimisée) : préciser « vérifié sur la version liée », et forcer l'optimisation en CI (`Optimizer optimize:`).

## Briques du projet

- Pragmas et déclarations de types : `docs/types.md`, `84-types.st`.
- Optimiseur, objets temporaires remplacés par des cases, gardes, désoptimisation, événements et raisons (`Optimizer events`, `OptimizerEvent`) : `st/kernel/85-optimizer.st`, `85-optimizerssa.st`, `docs/jit.md`.
- Outil « Optimiseur » (gardes, arbre des portées, refus avec raison) : `99-optimizertool.st`.
- Table des portées (pc optimisé → portée et pc d'origine) tenue pour le profileur.
- Comptes d'instructions déterministes (`bench/check.sh`, `./bench/interp.sh`) ; `./bench/native.sh` et `./bench/cycles.sh` pour les cycles réels.
- low-lang (contrats `@expect`, `in_register`) est un projet à part, hors de ce dépôt : non vérifié ici.

## Sources

Statut : **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement) ; **[doc]** documentation ou code d'un outil.

- Perl, Weihl, *Performance Assertion Checking*, SOSP 1993, doi:10.1145/168619.168630 [notice]
- Vetter, Worley, *Asserting Performance Expectations*, SC 2002. https://impact.ornl.gov/en/publications/asserting-performance-expectations/ [notice]
- Bulej, Bureš, Keznikl, Koubková, Podzimek, Tůma, *Capturing Performance Assumptions using Stochastic Performance Logic*, ICPE 2012, doi:10.1145/2188286.2188345 [notice] ; Bulej et al., *Unit testing performance with Stochastic Performance Logic*, ASE 24(1), 2017 [notice]
- St-Amour, Tobin-Hochstadt, Felleisen, *Optimization Coaching: Optimizers Learn to Communicate with Programmers*, OOPSLA 2012, doi:10.1145/2384616.2384629 [notice]
- St-Amour, Andersen, Felleisen, *Feature-Specific Profiling*, CC 2015, doi:10.1007/978-3-662-46663-6_3 [notice]
- Flückiger, Scherer, Yee, Goel, Ahmed, Vitek, *Correctness of Speculative Optimizations with Dynamic Deoptimization*, POPL 2018, doi:10.1145/3158137 [notice]
- GraalVM, `CompilerAsserts`. https://www.graalvm.org/truffle/javadoc/com/oracle/truffle/api/CompilerAsserts.html [doc]
- PyPy, `test_pypy_c` (`test_00_model.py`, `OpMatcher`) [doc ; vu dans les sources]
- V8, `test/mjsunit/assert-opt-and-deopt.js` [doc]
- Swift, fil « Performance annotations ». https://forums.swift.org/t/54441 [doc ; drapeau expérimental, aucune proposition acceptée trouvée]
- AllocCheck.jl. https://julialang.github.io/AllocCheck.jl/ [doc]
- JET.jl, analyse d'optimisation. https://aviatesk.github.io/JET.jl/dev/optanalysis/ [doc]
- `assert_no_alloc`. https://docs.rs/assert_no_alloc [doc]
- Abel, Reineke, *uiCA: Accurate Throughput Prediction of Basic Blocks on Recent Intel Microarchitectures*, ICS 2022. https://arxiv.org/abs/2107.14210 [notice]
- Wilhelm et al., *The Worst-Case Execution-Time Problem*, ACM TECS 7(3), 2008, doi:10.1145/1347375.1347389 [notice]
- Hoffmann, Aehlig, Hofmann, *Multivariate Amortized Resource Analysis*, TOPLAS. https://www.cs.yale.edu/homes/hoffmann/papers/HAH12Toplas.pdf [notice ; DOI final non confirmé]
- Non vérifiés : Julia `@inferred`/`@allocated` (documentation non ouverte), « Performance-Aware Programming », Tjang et al.
