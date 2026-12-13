# Piste 10 : contrats de performance dans un langage dynamique

Issue #104. Question initiale : écrire en Smalltalk des contrats (« pas d'allocation », « tient en registres », « moins de 3 cycles par élément »), vérifiés sur le code optimisé et revérifiés à chaque réoptimisation, avec une explication des violations.

## Travaux liés
1. Swift, « performance annotations » `@_noAllocation` / `@_noLocks` (expérimentales, 2021-2022). https://forums.swift.org/t/performance-annotations/54441. Vérification sur SIL optimisé, récursive, avec diagnostic expliqué : le précédent le plus proche, mais pour une compilation statique.
2. Clang, *Function Effect Analysis*, `[[clang::nonblocking]]` / `[[clang::nonallocating]]` (LLVM 20), avec RealtimeSanitizer. https://clang.llvm.org/docs/FunctionEffectAnalysis.html.
3. AllocCheck.jl (JuliaLang, 2023). https://github.com/JuliaLang/AllocCheck.jl. `@check_allocs` analyse l'IR **après** compilation JIT pour une signature ; résultat non stable d'une version de Julia à l'autre.
4. Pelenitsyn, Belyakova, Chung, Tate, Vitek, « Type Stability in Julia: Avoiding Performance Pathologies in JIT Compilation », OOPSLA 2021.
5. GraalVM Truffle `CompilerAsserts` (`partialEvaluationConstant`, `neverPartOfCompilation`) : assertions sur le code produit, pour l'implémenteur du langage.
6. PyPy, tests `test_pypy_c` : vérification du contenu des traces JIT optimisées (aucune allocation, gardes attendues), interne et fragile.
7. Bulej, Bureš, Keznikl, Koubková, Podzimek, Tůma, « Capturing Performance Assumptions using Stochastic Performance Logic », ICPE 2012, DOI 10.1145/2188286.2188345 ; suite dans *Automated Software Engineering* 24(1), 2017.
8. Hoffmann, Das, Weng, « Towards Automatic Resource Bound Analysis for OCaml » (RAML), POPL 2017. DOI 10.1145/3009837.3009842.
9. Abel, Reineke, « uiCA: Accurate Throughput Prediction of Basic Blocks on Recent Intel Microarchitectures », ICS 2022. DOI 10.1145/3524059.3532396.
10. Barrière, Flückiger, Pichardie, Vitek et al., « Formally Verified Speculation and Deoptimization in a JIT Compiler », POPL 2021. DOI 10.1145/3434327 (correction, pas performance).

## Ce qu'ils laissent de côté
- Swift et Clang vérifient un code compilé une fois, sans spéculation.
- AllocCheck vérifie un instantané du JIT, sans revérification à chaque réoptimisation ni prise en compte de la désoptimisation.
- Truffle et PyPy réservent ces assertions aux implémenteurs.
- SPL mesure, RAML borne asymptotiquement, uiCA prédit des blocs de base. Personne n'associe un contrat au niveau source dans un langage dynamique, une vérification sur code spéculatif avec prédiction en cycles, une revérification à chaque recompilation et une explication remontée au source.
- La sémantique d'un contrat conditionnel aux hypothèses spéculatives (« vrai tant que le profil tient ») n'est pas traitée.

## Verdict
**Nouvelle, avec reformulation.** « Pas d'allocation » seul est couvert (Swift, Clang, AllocCheck). La combinaison complète ne figure dans aucun travail trouvé. low-lang (`cycles_per_iter`, `in_register`, contrats par cœur) est un atout direct.

## Question reformulée
Quelle sémantique donner à un contrat de performance dans un langage à JIT spéculatif ? Proposition : un contrat garanti modulo un ensemble explicite d'hypothèses de spéculation, invalidé et revérifié à chaque désoptimisation ou recompilation. Comment rendre une violation actionnable, en la rattachant à une décision de l'optimiseur (inlining, élimination d'allocation, allocation de registres) ? Évaluation : précision de la prédiction contre la mesure, coût de la revérification, utilité des explications.

## Volet : contrats par type de cœur (piste 6)
Les contrats peuvent viser un type de cœur, comme dans low-lang. Le runtime s'en sert pour décider du placement des vats.

## Risques
- Instabilité des heuristiques du JIT : un contrat bascule pour des raisons non locales (constaté par AllocCheck).
- Contrats impossibles à tenir sur du code polymorphe.
- Fidélité du simulateur (AMD et ARM moins bien modélisés ; effets mémoire hors des blocs de base).
- Coût de la revérification sur le chemin de compilation.
- Que faire d'une violation à l'exécution : refuser l'optimisation, alerter, désoptimiser ?
