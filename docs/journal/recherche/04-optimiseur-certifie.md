# Piste 4 : optimiseur hors de la base de confiance (code optimisé avec certificat)

Issue #98. Question initiale : l'optimiseur spéculatif produit du code accompagné d'un certificat, vérifié par un petit vérificateur avant usage ; on peut alors accepter du code optimisé venant d'ailleurs.

## Travaux liés
1. Necula, « Proof-Carrying Code », POPL 1997. DOI 10.1145/263699.263712. Cadre fondateur.
2. Morrisett, Walker, Crary, Glew, « From System F to Typed Assembly Language », TOPLAS 21(3), 1999. Le certificat est un typage de l'assembleur.
3. Myreen, « Verified just-in-time compiler on x86 », POPL 2010. DOI 10.1145/1706299.1706313. Premier JIT prouvé (HOL4), sans spéculation.
4. Wang, Lazar, Zeldovich, Chlipala, Tatlock, « Jitk », OSDI 2014. JIT BPF prouvé en Coq sur CompCert.
5. Van Geffen, Nelson, Dillig, Wang, Torlak, « Synthesizing JIT Compilers for In-Kernel DSLs », CAV 2020. DOI 10.1007/978-3-030-53291-8_29.
6. Flückiger, Scherer, Yee, Goel, Ahmed, Vitek, « Correctness of Speculative Optimizations with Dynamic Deoptimization », POPL 2018. DOI 10.1145/3158137. IR sourir, hypothèses explicites (`assume`).
7. Barrière, Blazy, Flückiger, Pichardie, Vitek, « Formally Verified Speculation and Deoptimization in a JIT Compiler », POPL 2021. DOI 10.1145/3434327. CoreJIT en Coq ; génération native non prouvée.
8. Barrière, Blazy, Pichardie, « Formally Verified Native Code Generation in an Effectful JIT », POPL 2023. DOI 10.1145/3571202.
9. Smith, Sharma, Renner, Thien, Brown, Shacham, Jhala, Stefan, « Icarus: Trustworthy Just-In-Time Compilers with Symbolic Meta-Execution », SOSP 2024. Vérification SMT de tous les programmes qu'un JIT peut émettre (parties du JIT de Firefox).
10. Validation de traduction : TurboTV (Kwon et al., ICSE 2024, DOI 10.1145/3597503.3639189, V8) ; FaJITa (Brown, Shacham, Stefan, IonMonkey, venue non vérifiée) ; VeRA (Brown et al., PLDI 2020).
11. Béra, Miranda, Denker, Ducasse, « Practical validation of bytecode to bytecode JIT compiler dynamic deoptimization », JOT 15(2), 2016. DOI 10.5381/jot.2016.15.2.a1. Validation symbolique hors ligne du code optimisé de Sista, sans certificat.
12. Vérificateurs de code natif non fiable : VeriWasm (Johnson et al., NDSS 2021) ; PREVAIL (Gershuni et al., PLDI 2019, DOI 10.1145/3314221.3314590) ; Agni (Vishwanathan et al., CAV 2023, DOI 10.1007/978-3-031-37709-9_12) ; NaCl pour JIT (Ansel et al., PLDI 2011, DOI 10.1145/1993498.1993540).
13. Compilateurs Wasm vérifiés et Cranelift : vWasm/rWasm (Bosamiya, Lim, Parno, USENIX Security 2022) ; Crocus (VanHattum et al., ASPLOS 2024, DOI 10.1145/3617232.3624862), vérification SMT des règles ISLE de Cranelift.
14. Ebner (Microsoft Research), « SafeJIT: A Speculating JIT Engine Verified Down to the Machine Code », arXiv 2611.28436, décembre 2026. Preuve en Lean 4 / Iris que les exécutables (gardes, désoptimisation, OSR compris) ne plantent jamais. **Seul le résumé a été lu : à étudier en priorité.**

## Ce qu'ils laissent de côté
- Les preuves de compilateur entier (Myreen, Jitk, CoreJIT, SafeJIT) mettent l'optimiseur **prouvé** dans la base de confiance ; elles ne donnent pas de certificat par traduction, transportable, ni ne traitent du code importé.
- La validation de traduction sert hors ligne (tests, fuzz), pas de garde-fou au liage.
- Les vérificateurs de binaires ne vérifient qu'une isolation grossière : ils ne justifient pas un accès sans contrôle par une garde de classe dominante, ni la cohérence des métadonnées de désoptimisation.
- Aucun travail ne combine code spéculatif d'un langage OO dynamique, invalidation (redéfinition, `become:`), GC qui déplace les objets et vérification d'un certificat au chargement.

## Verdict
**À reformuler, prometteuse.** L'idée du certificat est ancienne ; la nouveauté est dans le **format de certificat pour code spéculatif** (gardes, dépendances d'invalidation, cartes de désoptimisation), un vérificateur assez petit et rapide pour le liage, et un optimiseur arbitraire (autre nœud, service, IA). Le vérificateur existant du projet (épique #69) est un avantage concret.

## Question reformulée
Peut-on définir pour du code Smalltalk optimisé spéculativement un certificat compact, couvrant la dominance des gardes sur les accès sans contrôle et la correction des métadonnées de désoptimisation et d'invalidation, vérifiable au liage par un vérificateur de quelques milliers de lignes, pour que n'importe quel optimiseur soit hors de la base de confiance pour la sûreté mémoire, avec un surcoût compatible avec la compilation dynamique ?

## Risques
- Propriété trop faible (la sûreté mémoire laisse passer des désoptimisations fausses) ou trop forte (revient à la validation de traduction complète).
- Base de confiance cachée : backend Cranelift, GC, barrières, modèle d'invalidation, sauf si le certificat porte sur le code machine.
- Taille des certificats et temps de vérification.
- Concurrence directe de SafeJIT et Icarus : justifier l'avantage des certificats (optimiseurs tiers, évolutivité).
