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

## Prototype 1: `<expect: #noAllocation>` and `<expect: #noSend>` on the IR of the version (2026-12-30)

The question, hypotheses and criteria above were written in step 0, before this prototype.

### What was built

`tests/sunit/perfcontracts.st`, outside the kernel (`PerfContract`, `PerfReport`, `PerfWitness`):
- A method declares `<expect: #noAllocation>`, `<expect: #noSend>` or `<expect: #(#noAllocation #noSend)>`;
  the pragma is read from the source (`PerfContract propertiesOf:`), like `TestCase` reads `<timeout:>`.
  The kernel is unchanged: its methods get contracts declared beside them
  (`PerfContract check: aMethod properties: #(#noAllocation)`).
- The contract is checked on the IR SSA of the version the optimizer linked, after the passes
  (`DeoptMap>>ssaMethod`). A version linked without its IR (refused at lowering) is checked on its
  translation; a method with no version on its own IR after the passes. A primitive method is
  `#unverified` (only its fallback would be seen).
- One pass over the IR. Witnesses: `NEW` (an allocation the passes inlined but could not replace by
  slots: the object escapes), `MAKEBLOCK` (a closure), `SEND`/`SUPERSEND` (a call that stays). `noSend`
  is stricter than `noAllocation`.
- Each witness carries its innermost deoptimization frame: method, pc, source line (`lineAt:`), and the
  method it was inlined from. Its explanation comes from the site's send profile (monomorphic callee
  not inlined, polymorphic with the classes, megamorphic, no class recorded) or from the operation
  (arithmetic not turned into an integer operation; an object that escapes).
- **Under the guards.** Guards (`GUARDCLASS`, `GUARDINT`) are listed: a failing guard leaves the version
  and the contract says nothing about the original code. A class test (`ISCLASS` then `BRANCH`) is not a
  guard: its failing side is code of the version. The dominators of the IR tell, for each witness, which
  class tests failed on the way to it. A contract whose witnesses all lie on such sides is
  `#holdsOnProfiledPath` (it breaks only for classes the profile never saw); otherwise `#broken`.
- **Re-checking** (`PerfContract watch:`, `recheck`): a contract is checked on one version. `recheck`
  compares the version linked now with that one: unlinked (deoptimization, change) is `#suspended`; a
  new version is checked again. Nothing runs on the hot path: the version is compared when asked.

### Tests (`tests/sunit/perfcontracts.st`, 11)

- Declared properties, unknown property, primitive method.
- `pts:` (a constructor whose object is replaced by slots, arithmetic promoted) holds `noAllocation` and
  `noSend` on its linked version.
- Mutations detected, each with the expected witness, method, line and reason:
  - the object kept in an instance variable: `allocation #basicNew in PcPoint class>>x:y:`, "a PcPoint
    that escapes";
  - `Array new: 2`: `send #basicNew:`, "inlined from Class>>new:";
  - a callee that uses `thisContext`: `send #probe in PcBench>>probed: line 5`, "monomorphic site
    (PcBench), callee not inlined".
- Re-check: holds, then `#suspended` once the version is unlinked, then `#broken` after
  re-optimization with six receiver classes, the witness naming the polymorphic or megamorphic site.
- 12 kernel methods checked (`first`, `last`, `isEmpty`, `OrderedCollection>>first`, `notEmpty`,
  `indexOf:`, `between:and:`, `gcd:`, `factorial`, `Dictionary>>at:`, `OrderedCollection>>do:`, `reverse`),
  with the expected status asserted when the test made the profile itself. Under
  `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` the kernel methods are translated before profiling is on, or
  already optimized: they are checked as they are, and only the validity of the report is asserted.
  Passes in both modes.

### Measurements: a corpus of 29 kernel methods

CLI, each method warmed up to its profile, then `optimizeAndCheck:`; 90 witnesses in all:

| explanation | witnesses | on the profiled path |
|---|---|---|
| arithmetic not turned into an integer operation (an operand not known to be a SmallInteger) | 33 | 33 |
| no class recorded at the site | 23 | 12 |
| inlined callee (its own profile not reachable from the frame) | 14 | 8 |
| monomorphic site, callee not inlined | 12 | 6 |
| polymorphic or megamorphic site | 6 | 3 |
| closure created | 2 | 0 |

Statuses: 2 `holds` (`SequenceableCollection>>first`, `isEmpty`), 5 `holdsOnProfiledPath` (`last`,
`OrderedCollection>>first`, `Collection>>isEmpty`, `notEmpty`, `Number>>abs`), 20 `broken`, 2
`unverified` (primitives `String>>hash`, `String>>=`). Most methods have no linked version: the
optimizer refuses a method with nothing to inline, and the contract is then checked on the method's
own IR.

Cost (real time, CLI): the check of a linked version is one pass over its IR, about 38 ms in
interpreted Smalltalk for `inject:into:`, against 640 ms to optimize it. Checking a method with no
version makes its IR (translation and passes), about 440 ms.

### Findings

1. **The dominant witness is SmallInteger arithmetic left as a send** (33 of 90). `promoteInts`
   converts `+` or `<=` only when an operand is already known to be an integer. Loop counters reached
   from `size`, values read from instance variables (`OrderedCollection>>size` is `lastIndex - firstIndex
   + 1`), and elements read with `at:` are not. At run time such a send takes the inline fast path, but
   it is a real allocation point (overflow to a LargeInteger) and a real send for any other class. The
   contract makes this visible per line.
2. **The profile has a blind spot.** At a special selector's site, the inline fast path records no
   class (23 witnesses: "no class recorded"). The passes then have nothing to promote with. This
   explains part of finding 1, and is a lead for the optimizer itself (record SmallInteger when the
   fast path is taken, or promote loop counters by range).
3. **Contracts depend on the profile, as AllocCheck warned.** `Collection>>notEmpty` is `#broken`
   when warmed with OrderedCollections (their `size` is inlined with its arithmetic) and holds on the
   profiled path with Arrays; under the JIT variant the same kernel methods give other statuses. A
   contract is a statement about one version: re-checking at each re-optimization is required, not
   optional.
4. **Explanations.** Line, method and inlining chain are always right in the tests. Two explanations are
   weak: "inlined callee" frames (the profile of the inlined callee lives with the version, not with
   the frame's method) and "no class recorded" (it does not say whether the site ran). Both need data
   the optimizer has at build time (the scopes and the profiles it used): the next prototype should
   take them from the optimizer's own records.

### Results against the hypotheses

- **H1 (decidable in one pass on the verified IR)**: confirmed for `#noAllocation` and `#noSend`. The
  only subtlety is the guard/class-test distinction, settled by dominators.
- **H2 (witness → source line)**: confirmed through the deoptimization states (innermost frame, pc,
  `lineAt:`), not through the profiler's scope table. `MAKEBLOCK` has no state: its witness names the
  method only.
- **H3 (contract suspended after deoptimization, no hot-path cost)**: confirmed by comparing the linked
  version at re-check time (`#suspended`, then re-checked on the next version).

Criteria: contracts on 12 kernel methods in a CI suite (yes, declared beside them, not by pragma in the
kernel); report naming the faulty allocation with line, selector and reason (yes); mutations detected
(three kinds, yes); explanations reviewed on a corpus (29 methods, 90 witnesses; two weak kinds noted).

### Decision: continue

Next steps:
1. Check the contract where the optimizer links a version (an `OptimizerEvent` with the report),
   instead of on request, and read `<expect:>` from kernel sources.
2. Take the explanations from the optimizer's records (profiles of inlined callees, refusal reasons per
   site) rather than re-deriving them.
3. Treat the arithmetic case: a range fact (`narrowRanges`) that proves no overflow removes the
   allocation witness; an empty class list at a special selector's site is the profile's blind spot
   (finding 2), to raise with epic #69.
4. A property about the shape of the code (`#noLoopSend`: no send inside a loop) and a measured
   property (instructions per iteration from the deterministic count, stated as a measurement).
