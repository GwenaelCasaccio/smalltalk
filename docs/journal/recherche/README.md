# Pistes d'innovation : état de l'art et ordre de travail (épique #93, étape 0, #94)

Les dix pistes de l'épique #93 viennent d'une réflexion, pas d'une revue. Cette étape vérifie pour chacune ce qui est déjà fait, garde, reformule ou abandonne, et propose un ordre de travail.

Le dossier [runtime-vivant/](runtime-vivant/README.md) est l'étape 0 d'une autre épique (#115) ; il n'est pas repris ici.

## Méthode

- Recherche sur le web, piste par piste, à partir des points de départ de l'issue (Worlds, rr, back-in-time debugger, PCC, object spaces, Emerald, GemStone, Croquet, Truffle/Graal).
- Sources : PLDI, POPL, OOPSLA/Onward!, ECOOP, DLS, MPLR, VMIL, ICSE, SOSP, OSDI, EuroSys, USENIX ATC, ISCA, CGO, ISMM, *Programming*, et des préprints récents.
- Chaque référence porte son statut dans sa fiche : **[lu]** page ouverte, **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche, **[doc]** documentation d'un outil, **non vérifié** sinon.
- Les briques du projet citées ont été vérifiées dans le code et les guides.

Limites :
- Pour presque tous les travaux, seuls la notice et le résumé ont été lus. Ce qu'une fiche dit qu'un travail « laisse de côté » est une lecture du résumé.
- VMIL, MPLR, DLS et IWST n'ont pas été dépouillés numéro par numéro.
- Avant toute publication, relire en entier les travaux marqués « le plus proche » dans chaque fiche.

## Verdicts

| Piste | Ticket | Verdict | Point de nouveauté retenu | Plus proche | Coût | Risque |
|---|---|---|---|---|---|---|
| [1. Système vivant versionné](piste-95-systeme-versionne.md) | #95 | **Gardée, reformulée** | Fusion à trois voies d'un **tas vivant entier** : identités (objets créés des deux côtés), cycles, classes qui changent de forme, code et état ensemble ; théorie des conflits sur un graphe, conflits réifiés. « CRDT pour objets arbitraires » abandonné. | Worlds (pas de fusion de frères), MRDT, Irmin, versionnement de modèles | Élevé | Élevé |
| [2. Exécution spéculative](piste-96-execution-speculative.md) | #96 | **Reformulée, base des pistes 1 et 5** | Copie à l'écriture des pages **d'un tas ramassé** à coût constant, différence de pages → différence d'objets, effets externes par **capacités atténuées**. Le principe est connu ; la contribution est d'ingénierie. | Worlds, Speculator, TxOS | Moyen | Moyen |
| [3. Débogage omniscient](piste-97-debogage-omniscient.md) | #97 | **Reformulée** | Requêtes **objet** sur le rejeu du **système hôte entier** (bureau compris), observateur dans le même système sans perturber l'observé, points de reprise persistants adressés par contenu. Aucun mécanisme isolé n'est nouveau. | TTVM (système, sans objets), requêtes de Pharo (objets, sans système), TARDIS | Moyen | Moyen (non-déterminisme de l'hôte) |
| [4. Optimiseur avec certificat](piste-98-optimiseur-certifie.md) | #98 | **Gardée, recentrée** | Le juge `SsaVerifier` existe déjà pour la sûreté mémoire. Reste : un certificat d'intervalles attaché aux gardes, contrôlé en une passe, pour **retirer des contrôles** ; et des états de désoptimisation **justes**, validés en ligne. Aucun PCC trouvé pour un JIT spéculatif. | Besson-Jensen-Pichardie (PCC par interprétation abstraite), Béra et al. 2016 (validation hors ligne), CoreJIT | Moyen | Moyen |
| [5. Code proposé sous confinement](piste-99-code-propose.md) | #99 | **Gardée, reformulée sur les garanties** | Chaîne complète dans un système vivant (déclencheur DNU ou test, vat sans autorité dans un monde copié, tests et types, différence, adoption réversible) et surtout l'**adoption atténuée** : quelle autorité garde le code adopté. | LACUNA, CaMeL, réparation par LLM | Moyen | Moyen (dépend du générateur) |
| [6. Cœurs hybrides](piste-100-coeurs-hybrides.md) | #100 | **Reformulée, en dernier** | Indices du runtime au grain des VM (isolats, services), WASH au grain des isolats ; variantes de code par microarchitecture d'un même jeu seulement si un modèle montre > 5 %. Les processus Smalltalk d'une VM sont sur un seul fil : l'unité est la VM. | WASH, PIE, bias scheduling | Moyen | Élevé (gain incertain, matériel, bruit) |
| [7. Disposition des objets](piste-101-disposition-objets.md) | #101 | **Reformulée** | Le passage automatique en colonnes à l'exécution existe (GraalVM JS, MPLR 2022). Reste la **réversibilité sous réflexion totale** : matérialisation à la demande (`become:`, `instVarAt:`, débogueur, base objet), unifiée avec la migration de forme. | Makor et al. 2022-2023, stratégies de PyPy | Élevé | Élevé (éléments qui s'échappent) |
| [8. Image répartie](piste-102-image-repartie.md) | #102 | **Reformulée** | **Le vat comme unité de migration**, guidée par le graphe CapTP, en préservant les capacités, l'ordre E et les promesses ; choix migrer / répliquer / rester distant. « Une seule image logique » abandonnée. | ActOp, Emerald | Élevé | Élevé |
| [9. JIT collectif](piste-103-jit-collectif.md) | #103 | **Fusionnée dans la 4** | Code optimisé reçu d'un pair **non fiable**, accepté parce qu'il passe le juge et son certificat. Les profils seuls ne sont pas nouveaux (et sûrs par construction). | Jump-Start, JITServer, Bruening 2008 | Faible après la 4 | Faible |
| [10. Contrats de performance](piste-104-contrats-performance.md) | #104 | **Gardée** | Contrats de l'utilisateur vérifiés sur la **version optimisée**, sous ses gardes, revérifiés à chaque réoptimisation, et expliqués. Commencer par les propriétés structurelles (`#noAllocation`). | Truffle `CompilerAsserts`, Optimization Coaching, Swift `@_noAllocation`, AllocCheck.jl | Faible | Faible |

Chaque piste gardée ou reformulée a au moins un point de nouveauté justifié par sa revue. Aucune n'est abandonnée en entier ; trois formules le sont : « CRDT pour objets arbitraires » (1), « une seule image logique » (8), « AoS→SoA dynamique » comme nouveauté en soi (7).

## Ordre de travail

1. **Piste 2 (#96), monde jetable et différence d'objets.** Base des pistes 1 et 5. Les briques sont presque toutes là (copie à l'écriture, segment commun du GC, capacités atténuées et doubles). Risque moyen, résultat utilisable même si la recherche s'arrête là. Le premier critère tranche vite : coût de création constant quand la source est l'hôte.
2. **Piste 10 (#104), contrats de performance.** Peu coûteuse, nouveauté nette, briques prêtes (IR vérifiée, objets remplacés par des cases, événements et raisons de l'optimiseur, table des portées). Indépendante : peut avancer en même temps que la 2. Elle outille la 4 et la 7 (preuve qu'un contrôle a disparu, qu'une allocation n'existe plus).
3. **Piste 3 (#97), débogage omniscient.** Le rejeu d'une réplique, la dichotomie sur les empreintes et les snapshots existent. La première tâche est l'inventaire du non-déterminisme de l'hôte (groupe de fils, JIT en arrière-plan) : il décide de la suite. Elle partage avec la 2 la notion d'objet nommé d'un état à l'autre.
4. **Piste 1 (#95), fusion du système vivant.** Le cœur scientifique le plus fort et le plus risqué. Elle réutilise la différence d'objets de la 2 et l'identité stable de la 3. La placer après elles évite de construire deux fois l'infrastructure.
5. **Piste 4 avec la 9 (#98, #103), certificats.** Le juge existe ; le certificat d'intervalles est un travail borné. Mesure attendue : contrôles retirés sur les boucles d'octets (`bench/realtime/fallbacks.st`). La 9 suit en quelques étapes (IR d'un pair jugée comme celle de l'image).
6. **Piste 5 (#99), code proposé.** Elle a besoin du monde jetable (2), et gagne au juge (4) et aux types. Sa question propre, l'adoption atténuée, demande les deux.
7. **Piste 7 (#101), disposition.** Lire d'abord Makor et al. en entier ; mesurer si les éléments des collections du noyau s'échappent. Continuer seulement si la fenêtre utile existe.
8. **Piste 8 (#102), migration des vats.** Coût élevé, touche CapTP et la supervision ; valeur surtout pour la distribution, moins centrale pour l'épique.
9. **Piste 6 (#100), cœurs hybrides.** Gain incertain, matériel et mesures en temps réel, hors du comptage déterministe qui est l'outil de mesure de l'épique.

Cet ordre garde la priorité de l'épique (le temps comme dimension du système : 2, 3, 1), y glisse la 10 pour son rapport coût/nouveauté, et repousse les pistes dont la nouveauté s'est réduite ou dont la mesure sort du comptage déterministe.

## Results of the tracks

Each track's file holds its prototypes and measurements after its review.

| Track | Status | Result in one line |
|---|---|---|
| [#96](piste-96-execution-speculative.md) | prototype 1, continue | Throwaway copy of the running host in copy-on-write (in-place base refresh, written pages found by `PAGEMAP_SCAN`): 2–11 ms instead of 0.4–3 s, independent of the live heap and, within the noise, of the reservation (H1); a full GC in the copy writes the whole live heap (H2 false); H3, H4 and capabilities not started. |
| [#104](piste-104-contrats-performance.md) | prototype 1, continue | `<expect: #noAllocation>` / `#noSend` checked in one pass on the IR of the linked version, under its guards, re-checked when the version changes (`#suspended` after a deoptimization); witnesses with line, inlining chain and reason; mutations detected; on 29 kernel methods the main witness is SmallInteger arithmetic left as a send, and the profile records no class on special selectors' fast paths. |
| [#97](piste-97-debogage-omniscient.md) | step 2 (replay), continue | Step 1: a journal of the values entering the VM, with instruction counts (1.5 events per million instructions). Step 2: the VM fed its journal back (host ops given back, VM ops re-executed and checked, interrupts merged at the recorded count): a 900 M-instruction real-clock run replays to the same state digest, from the start or from a snapshot (0.3 s instead of 1.3 s to reach the end from 600 M), JIT on or off; a 25 s terminal desktop session replays with an identical journal and screen. Found and fixed: instructions counted twice after an image load, which made sliced and whole runs part. Queries (H3) and object naming (H4) not started. |
| [#95](piste-95-systeme-versionne.md) | prototype 1, continue | Three-way merge of two branches of a live graph inside one VM: changed objects from the object database's write barrier (watched bit, no hot-path cost), rules by kind (slots, entries, members, sequences, strings), objects created on both sides, reified conflicts including `#detached`, a declared shape migration; agrees with an exhaustive oracle on 18 scenarios and 40 random seeds; cost follows the changed objects (4.8–8.2 M instructions for 10 edits at 1 000 to 17 000 objects, against 0.5–6 G exhaustive). Branches in cloned worlds not done: the watched bit is in the header and would write every page of a fork. |
| [#98](piste-98-optimiseur-certifie.md) | experiment 1, **abandoned** (bounds by certificate) | Upper bound measured first (the abandonment criterion): removing all four checks of every optimized Array read, bounds included, gains at most 1.6 % of VM instructions on the benches (1.4 % in steady state), under the 3 % threshold; 20 % on a loop that only reads an Array. The pointer and format checks are already implied by the judge's class guard. Correct deoptimization states (the other novel point) not started. |
| [#103](piste-103-jit-collectif.md) | measurement 1, continue (after #69) | Upper bound before any exchange: linking a received, already lowered version costs 7.4 M instructions against 123 M to make it (H1). On the `points` loop an instance receiving the versions would do 400 rounds in about 285 M instructions against 441–453 M making them and 439 M without the optimizer (−35 %); on `parser` and `collections` the versions do not beat the method JIT, so there is nothing to share. `relinkRemembered:` matches methods by identity, so a peer's versions need class hashes first (H3 false as written). Two-node prototype not built. |
| [#99](piste-99-code-propose.md) | prototype 1, continue | A proposed method tried in a copy of the system, confined (system calls to a recording, refusing port), sealed and under a budget: 16 candidates, 11 hostile (files, environment, commands, sockets, globals, compilation, containers, port removal, CPU, memory), none reached the host; an overfit candidate passes the checks. Adoption under a refusing port keeps the adopted code without authority (forks included) for about 8 000 instructions per call. Without types, a closure by selector reaches 59 of 67 authority primitives from one multiplication (H2 false untyped). |
| [#101](piste-101-disposition-objets.md) | measurement 1, **abandoned** | Heap census before any prototype (the abandonment criterion): collections of same-class records are 0.6 % of the objects after start-up (74 % of their elements referenced from elsewhere) and 2.2 % with spreadsheet and calendar data (42 % escape, before counting what `do:` hands out); the application models link their objects by design. |
| #102 | not started | High cost (CapTP, supervision); left for a later round. |
| #100 | not started | Needs quiet real-time measurements on the P and E cores; the shared machine ran at a load average of about 20 on 16 threads on 2026-12-30. |

## Liens

- Épique #70 et snapshots #80 : base des pistes 1, 2 et 3.
- Épiques #60, #69 et IR SSA (#437, #467) : base des pistes 4, 9 et 10.
- Épique #224 (multicœur) : base des pistes 2 (copie à l'écriture) et 6.
- Recherche [runtime-vivant](runtime-vivant/README.md) : sondes (instrumentation du rejeu, piste 3), validation par rejeu dans des VM enfants.
