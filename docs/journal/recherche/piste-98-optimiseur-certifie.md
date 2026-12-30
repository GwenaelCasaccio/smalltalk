# Piste 4 : optimiseur hors de la base de confiance, code optimisé avec certificat (#98)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Proof-carrying code (Necula, POPL 1997 ; Necula, Lee, OSDI 1996) | Politique publiée par le consommateur, preuve jointe par le producteur, contrôle rapide (1 à 3 ms pour des filtres de paquets). | Code statique, politique fixe ; ni spéculation ni désoptimisation. |
| Compilateur certifiant pour Java (Colby et al., PLDI 2000) | Preuve de sûreté des types et de la mémoire produite avec le code optimisé ; les preuves ont trouvé des bogues du compilateur. | Compilation statique. |
| PCC par interprétation abstraite (Besson, Jensen, Pichardie, TCS 2006) ; Abstraction-Carrying Code (Albert, Puebla, Hermenegildo, LPAR 2004) | Certificat = point fixe d'une analyse (intervalles), compressé, contrôlé en une passe ; cible : l'absence d'accès hors bornes. **Le plus proche du certificat voulu.** | Bytecode statique, sans gardes spéculatives. |
| TAL (Morrisett et al., POPL 1998), vérification légère du bytecode (Rose, 2003) | Types gardés jusqu'à l'assembleur ; stack maps comme certificat léger. | Statique ; sûreté des types seulement. |
| Validation de traduction (Pnueli et al., TACAS 1998 ; Necula, PLDI 2000 ; Alive2, PLDI 2021) | Valider chaque traduction plutôt que le compilateur ; Necula 2000 : l'optimiseur informe le validateur. | Pas de spéculation. |
| Validation de JIT : V8 (Kwon et al., ICSE 2024), FaJITa (PriSC 2023), **Sista (Béra et al., JOT 2016)** | Validation SMT de passes de TurboFan ; validation symbolique des versions de Sista aux points de désoptimisation, suppression des contrôles de bornes comprise. **Antécédent direct dans Smalltalk.** | Outils de test hors ligne, sans certificat ni contrôle avant usage. |
| JIT spéculatifs prouvés : sourir (Flückiger et al., POPL 2018), CoreJIT (Barrière et al., POPL 2021, 2023), SafeJIT (Ebner, préprint 2026), Icarus (SOSP 2024) | Hypothèses explicites (`assume`), correction de la spéculation et de la désoptimisation prouvée en Coq ou Lean ; Icarus vérifie les générateurs de code de Firefox. | Preuve **du compilateur** : il reste dans la base de confiance ; pas de code accepté d'ailleurs. |
| Contrôle du code natif : NaCl pour les JIT (Ansel et al., PLDI 2011), RockSalt (PLDI 2012), VeriWasm (NDSS 2021), vérificateur eBPF (Jitk, OSDI 2014 ; Jitterbug, OSDI 2020 ; Agni, CAV 2023) | Code d'un JIT non fiable re-contrôlé avant installation ; vérificateur au chargement puis JIT. Agni trouve des défauts dans l'analyse d'intervalles du vérificateur eBPF. | Isolation ou intervalles seulement ; aucune spéculation. Le vérificateur lui-même devient la cible. |

## Ce qui est déjà couvert, ailleurs et dans le projet

- Aucun travail trouvé n'applique le PCC à un JIT spéculatif de langage dynamique. Trois familles s'en approchent : compilateurs spéculatifs prouvés (l'optimiseur reste de confiance), validation de JIT (test hors ligne), contrôle du code natif (isolation seulement).
- **Le projet a déjà une partie du geste.** L'IR SSA d'une version optimisée est jugée par `SsaVerifier` avant tout usage. Le juge contrôle la SSA, les types des valeurs, que chaque lecture de champ est dominée par une garde de classe qui la couvre, chaque entier brut par une garde d'entier, et que chaque état de désoptimisation est complet et bien formé. Une IR venue d'une image, donc non fiable, repasse par lui (`docs/jit.md`, étape 5). Les bytecodes des versions optimisées ne lisent jamais la mémoire sans contrôle : une erreur de l'optimiseur donne un repli lent ou une erreur du runtime. Le juge fait environ 400 lignes ; l'optimiseur et ses passes, plusieurs milliers (`st/kernel/85-optimizer.st`, `85-optimizerssa.st`).

## Ce qui reste nouveau

La piste est **gardée et recentrée** sur ce que le juge ne sait pas faire :
1. **Retirer les contrôles qui restent, sur certificat.** Le journal du JIT le note : « le vérificateur ne peut pas prouver les intervalles d'un optimiseur, donc rien n'est retiré qui garde la mémoire ». Un certificat à la Besson-Jensen-Pichardie (faits d'intervalles et de types attachés aux gardes et aux en-têtes de boucles de l'IR) permettrait des accès sans contrôle de bornes et une arithmétique sans contrôle d'étiquette, contrôlés en une passe par le juge.
2. **Des états de désoptimisation justes, pas seulement bien formés.** Le juge vérifie que les cadres reconstruits sont complets. Il ne vérifie pas qu'ils valent ce que l'originale aurait eu. Béra et al. (2016) le valident hors ligne, par exécution symbolique ; le faire en ligne, sur certificat, est nouveau.
3. La combinaison : hypothèses explicites de sourir, certificat léger du PCC, pas de preuve du compilateur, code d'origine quelconque (pistes 5 et 9).

## Question

Un certificat léger produit par l'optimiseur, attaché aux gardes et aux tables de désoptimisation de l'IR SSA, permet-il au juge de prouver en une passe des accès sans contrôle de bornes, avec un juge qui reste petit, et un coût de contrôle petit devant celui de l'optimisation ?

## Hypothèses

- **H1** : les faits d'intervalles nécessaires aux boucles du noyau (indices de `do:`, `to:do:`, accès d'`Array`, de `ByteArray`, de `String`) tiennent dans un certificat linéaire en la taille de l'IR.
- **H2** : le contrôle en une passe (sans point fixe) suffit si l'optimiseur fournit les invariants de boucle.
- **H3** : le juge étendu reste nettement plus petit que l'optimiseur (objectif : moins d'un dixième des lignes).
- **H4** : le gain des contrôles retirés est mesurable sur les bancs de boucles d'octets (`fallbacks.st`), assez pour reconsidérer une primitive d'accélération.

## Critères d'un premier prototype

- Une classe d'optimisations : accès sans contrôle de bornes dans une boucle après garde.
- Le juge refuse tout certificat faux sur un corpus de mutations (cible de fuzz `ir` existante, étendue aux certificats).
- Taille des certificats et coût de contrôle mesurés (instructions de la VM), comparés au coût de l'optimisation (≈ 4 M d'instructions par méthode d'après le journal).
- Gain mesuré sur les bancs ; abandon si le gain reste sous le seuil des bancs (3 %).

## Risques

- La chaîne après le juge reste de confiance : abaissement de l'IR, vérification des bytecodes au liage, LIR, Cranelift. La piste réduit la base de confiance de l'optimiseur, pas du dorsal.
- Le juge devient la cible (défauts du vérificateur eBPF).

## Briques du projet

- `SsaMethod`, `SsaVerifier` (le juge), `SsaInterpreter` (oracle), `SsaOptimizer`, `DeoptMap`, `Deoptimizer` : `st/kernel/85-optimizerssa.st`, `85-optimizer.st` ([jit](../jit.md), `docs/jit.md`).
- Vérification des méthodes à l'installation (`method-verify!`), bytecodes réservés aux versions optimisées.
- Passe `indexArrays` (accès d'`Array` derrière `isclass`) et `promoteInts` : points de départ des faits d'intervalles.
- Fuzz de l'IR (`docs/fuzz.md`, cible `ir`).

## Sources

Statut : **[lu]** page ouverte ; **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement).

- Necula, *Proof-Carrying Code*, POPL 1997, doi:10.1145/263699.263712 [notice]
- Necula, Lee, *Safe Kernel Extensions Without Run-Time Checking*, OSDI 1996. https://www.usenix.org/conference/osdi-96/safe-kernel-extensions-without-run-time-checking [notice]
- Colby, Lee, Necula, Blau, Plesko, Cline, *A Certifying Compiler for Java*, PLDI 2000 [notice ; dblp conf/pldi/ColbyLNBPC00]
- Besson, Jensen, Pichardie, *Proof-Carrying Code from Certified Abstract Interpretation and Fixpoint Compression*, TCS 364(3), 2006. https://davidpichardie.github.io/papers/tcs06.pdf [notice]
- Albert, Puebla, Hermenegildo, *Abstraction-Carrying Code*, LPAR 2004, doi:10.1007/978-3-540-32275-7_25 [notice]
- Rose, *Lightweight Bytecode Verification*, J. Automated Reasoning 31(3-4), 2003 [non vérifié : vu seulement dans des citations]
- Morrisett, Walker, Crary, Glew, *From System F to Typed Assembly Language*, POPL 1998 [notice]
- Pnueli, Siegel, Singerman, *Translation Validation*, TACAS 1998, doi:10.1007/BFb0054170 [notice]
- Necula, *Translation Validation for an Optimizing Compiler*, PLDI 2000, doi:10.1145/349299.349314 [notice]
- Lopes, Lee, Hur, Liu, Regehr, *Alive2: Bounded Translation Validation for LLVM*, PLDI 2021, doi:10.1145/3453483.3454030 [notice]
- Kwon, Kwon, Kang, Lee, Heo, *Translation Validation for JIT Compiler in the V8 JavaScript Engine*, ICSE 2024, doi:10.1145/3597503.3639189 [notice]
- Thien, Smith, *FaJITa: Verifying Optimizations on Just-In-Time Programs*, PriSC 2023. https://par.nsf.gov/biblio/10442503 [notice]
- Béra, Miranda, Denker, Ducasse, *Practical Validation of Bytecode to Bytecode JIT Compiler Dynamic Deoptimization*, JOT 15(2), 2016, doi:10.5381/jot.2016.15.2.a1 [notice]
- Flückiger, Scherer, Yee, Goel, Ahmed, Vitek, *Correctness of Speculative Optimizations with Dynamic Deoptimization*, POPL 2018, doi:10.1145/3158137 [notice]
- Barrière, Blazy, Flückiger, Pichardie, Vitek, *Formally Verified Speculation and Deoptimization in a JIT Compiler*, POPL 2021, doi:10.1145/3434327 [notice]
- Barrière, Blazy, Pichardie, *Formally Verified Native Code Generation in an Effectful JIT*, POPL 2023, doi:10.1145/3571202 [notice]
- Ebner, *SafeJIT: A Speculating JIT Engine Verified Down to the Machine Code*, préprint, novembre 2026. https://arxiv.org/abs/2611.28436 [lu ; non relu par des pairs]
- Smith et al., *Icarus: Trustworthy Just-In-Time Compilers with Symbolic Meta-Execution*, SOSP 2024. https://www.cs.utexas.edu/~hovav/dist/icarus.pdf [notice]
- Myreen, *Verified Just-In-Time Compiler on x86*, POPL 2010, doi:10.1145/1706299.1706313 [notice]
- Wang, Lazar, Zeldovich, Chlipala, Tatlock, *Jitk*, OSDI 2014 [notice]
- Nelson, Van Geffen, Torlak, Wang, *Specification and Verification in the Field: Applying Formal Methods to BPF Just-in-Time Compilers in the Linux Kernel*, OSDI 2020 [notice]
- Vishwanathan, Shachnai, Narayana, Nagarakatte, *Verifying the Verifier: eBPF Range Analysis Verification*, CAV 2023, doi:10.1007/978-3-031-37709-9_12 [notice]
- Morrisett, Tan, Tassarotti, Tristan, Gan, *RockSalt: Better, Faster, Stronger SFI for the x86*, PLDI 2012, doi:10.1145/2254064.2254111 [notice]
- Ansel et al., *Language-Independent Sandboxing of Just-In-Time Compilation and Self-Modifying Code*, PLDI 2011, doi:10.1145/1993498.1993540 [notice]
- Johnson et al., *Доверяй, но проверяй: SFI safety for native-compiled Wasm* (VeriWasm), NDSS 2021 [notice]
- Hölzle, Chambers, Ungar, *Debugging Optimized Code with Dynamic Deoptimization*, PLDI 1992, doi:10.1145/143095.143114 [notice]
- Non vérifié : le livre ACM *Formal Verification of Just-in-Time Compilation* (doi:10.1145/3705593), page refusée (403).

## Experiment 1: what removing the checks of an indexed read would gain (2026-12-30)

The question, hypotheses and criteria above were written in step 0. The abandonment criterion is
H4: "gain measured on the benches; abandon if it stays under the benches' threshold (3 %)". It is the
cheapest to test, and it decides whether a certificate is worth building, so it was measured first,
with an upper bound: the checks removed without any certificate (unsafe, local experiment only,
never committed).

### Protocol

- The native lowering of `IAT` (indexed read of an Array, op 46, `SysRtJit`, `99-xsystemzruntime.st`)
  emits four exits before the load: receiver is a pointer, format is pointers, index ≥ 1, index ≤
  size. Two runtime variants were built (`st/boot/regen.sh`, then reverted):
  - **typeonly**: pointer and format exits removed (already implied by the dominating class guard the
    judge checks: no certificate needed for these);
  - **unchecked**: all four removed (what an interval certificate could add on top: the bounds).
- Microbenchmark `bench/realtime/arraychecks.st`: `sum:` (`a do: [:x | s := s + x]`, kernel `do:`
  inlined) and `sumIdx:` (`1 to: a size do:` with an inlined accessor), on a 1000-element Array,
  optimized with `Optimizer optimize:` after warm-up. The linked version's IR has one `IAT` in the
  loop. Measures: VM instructions of the timed part (deterministic), CPU instructions per iteration
  (`perf stat`, difference of runs with 4 and 14 repetitions, so start-up and optimization cancel).
- Benches: `--profile-evals` (what `bench/check.sh` counts) on 13 benches at default thresholds, and 8
  of them in steady state (`--st-jit 1 --st-opt 1000`), with each variant's binary.

### Measurements

Microbenchmark (per loop iteration):

| | VM instructions (`sumIdx:`) | CPU instructions `sumIdx:` | CPU instructions `sum:` |
|---|---|---|---|
| checked (today) | 82 | 319 | 526 |
| typeonly | 74 (−10 %) | 288 (−10 %) | 493 (−6 %) |
| unchecked | 66 (−20 %) | 249 (−22 %) | 449 (−15 %) |

Each exit costs about 4 VM instructions, and about 18 CPU instructions, far more than its compare and
branch: the method JIT emits VM instructions, which Cranelift then compiles. Wall time follows in
direction but was too noisy to quote (load 8–10 on a shared machine).

Benches, VM instructions counted by `bench/check.sh`, unchecked against checked (the bound for a
certificate that would remove every check of every `IAT`):

| bench | default thresholds | steady state |
|---|---|---|
| dictionary | −1.6 % | −1.3 % |
| identity | −1.2 % | −1.4 % |
| collection | −1.0 % | −1.3 % |
| ocollection | −0.7 % | −0.5 % |
| raster | −0.3 % | −0.4 % |
| strings | −0.2 % | −0.7 % |
| numbers | −0.4 % | −0.2 % |
| cells | −0.1 % | — |
| loop, pixels, sheet, accessors, blocks | 0.0 % (±0.03 %) | 0.0 % (loop) |

`typeonly` changed none of the default-threshold benches by more than 0.2 %.

### Results against the hypotheses

- **H4 (gain measurable on the benches)**: false. Removing all four checks of every indexed read,
  bounds included, gains at most 1.6 % of VM instructions on the benches (1.4 % in steady state), under
  the 3 % threshold, and the bounds are only part of it. On a loop that does nothing but read an Array
  the checks are 20 % of the instructions, but such loops are rare in the benches: most indexed reads
  stay sends or primitives (Strings, ByteArrays and OrderedCollections are not `IAT`), or run outside
  optimized versions.
- **H1, H2, H3** (certificate size, one-pass check, judge size): not tested. A certificate checker
  for the canonical loop shape (`1 to: a size`, induction variable ≥ 1 by facts on block parameters,
  `ILE i size` dominating the read through the true edge) was designed but not built, since the
  criterion that justifies it failed. The design is noted for a later use: facts on block parameters
  checked at each incoming jump are inductive invariants, so one pass suffices if the producer gives
  them; Array sizes are fixed except through `become:`, which a certificate would have to rule out.
- Side finding: the pointer and format exits of `IAT` are redundant with the class guard the judge
  already requires to dominate it. Dropping them needs no certificate, only the judge's existing
  fact; on the microbenchmark it is worth 10 %, on the benches nothing measurable.

### Decision: abandon (bounds-check removal by certificate)

The criterion written before the experiment is met: the gain stays under the benches' threshold, even
as an upper bound. What the step-0 review kept as the second novel point, **deoptimization states
proven correct (not only well-formed)**, is independent of this measurement and not started; it would
be a new track with its own criterion. Track #103 loses its dependency on the certificate: the code it
would receive is IR, already judged by `SsaVerifier` for memory safety (fuzz targets `ir`, `irlink`).
