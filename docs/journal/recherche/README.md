# Recherche : revue de l'état de l'art (épique #93, étape #94)

Revue des dix pistes d'innovation de l'épique #93, faite en décembre 2026. Une fiche par piste : travaux liés, ce qu'ils laissent de côté, verdict, question reformulée, risques.

## Méthode et limites
- Recherche web par thème. Chaque référence citée a été vérifiée (titre, auteurs, venue, année, DOI ou URL), sauf mention contraire dans la fiche.
- arxiv.org, dl.acm.org, ieeexplore, HAL et quelques autres hôtes n'étaient pas accessibles depuis la session. Plusieurs articles ont donc été jugés sur leur résumé ou leur notice. Les preprints arXiv de 2026 ne sont vérifiés que par leur titre et leur numéro.
- Quelques références classiques sont citées de mémoire sans revérification en ligne ; chaque fiche le signale.
- À refaire avant toute publication : lire le texte intégral des travaux les plus proches de chaque piste retenue.

## Verdicts

| Piste | Fiche | Verdict | Ce qui reste nouveau |
|---|---|---|---|
| 1. Système vivant versionné | [01](01-systeme-versionne.md) | nouvelle sur le périmètre, à reformuler | fusion à trois voies d'**états vivants complets** (identité, cycles, processus, classes en migration) |
| 2. Exécution spéculative | [02](02-execution-speculative.md) | à reformuler | mondes spéculatifs **au niveau de la VM** pour tout le système, diff objet calculé depuis les pages modifiées |
| 3. Débogage omniscient | [03](03-debogage-omniscient.md) | à reformuler | requêtes temporelles **au niveau objet** sur le système entier, interface comprise, en n'enregistrant que les entrées |
| 4. Optimiseur hors de la base de confiance | [04](04-optimiseur-certifie.md) | à reformuler, prometteuse | **certificat par traduction** pour du code spéculatif d'un langage OO dynamique, vérifié au liage |
| 5. Code généré sous confinement | [05](05-code-genere-confine.md) | à reformuler | garanties de confinement par capacités **face à la réflexion** pour du code installé à chaud |
| 6. Processeurs hybrides | [06](06-processeurs-hybrides.md) | à reformuler, gain incertain | contrats de performance **par type de cœur** pour décider du placement des vats (avec low-lang) |
| 7. Disposition des objets | [07](07-disposition-objets.md) | à reformuler, partiellement couverte | transformations de disposition **transparentes sous réflexion complète** (`become:`, `instVarAt:`, migration de classe, débogueur) |
| 8. Image répartie | [08](08-image-repartie.md) | à reformuler | choix automatique du **régime par objet** (répliquer, migrer, distant) et migration **qui préserve les capacités** |
| 9. JIT collectif | [09](09-jit-collectif.md) | déjà couverte seule | seulement le partage **entre instances non fiables**, donc comme application de la piste 4 |
| 10. Contrats de performance | [10](10-contrats-performance.md) | nouvelle, avec reformulation | contrat sur **code spéculatif**, revérifié à chaque réoptimisation, prédiction en cycles, explication rattachée à une décision de l'optimiseur |

## Constats transversaux
- **Aucune piste n'est vierge.** Toutes ont des précédents, parfois anciens (Emerald 1988, Distributed Smalltalk 1987-1988, proof-carrying code 1997, Chilimbi 1999). La nouveauté tient chaque fois à une **combinaison** ou à un **périmètre** que la littérature n'a pas traité.
- **Ce qui rend le projet singulier** revient dans presque toutes les fiches : VM déterministe, identité d'objets et réflexion complète (`become:`, changement de forme), capacités et vats, snapshots adressés par contenu, vérificateur au liage, et low-lang.
- **Les équipes actives à suivre** : Lille / RMoD (Seeker, Sista, object spaces), HPI Potsdam (Squeak, Babylonian, TraceDebugger, Columnar Objects), JKU Linz et Oracle Labs (Truffle, colonnes à l'exécution), Rennes / Vitek (CoreJIT, sourir), UCSD (Icarus, Crocus, VeriWasm), Microsoft Research (SafeJIT, Orleans/ActOp).
- **Concurrence récente forte** sur les pistes 4 (SafeJIT, Icarus) et 5 (agents de code) : il faut s'y positionner explicitement.

## Fusions recommandées
- **Pistes 1, 2 et 3** : une seule question, « unification au niveau de la VM des branches, de la spéculation et de la remontée du temps », sur une base commune (déterminisme, copie à l'écriture des pages, identité des objets, snapshots).
- **Pistes 4 et 9** : une seule question, « JIT spéculatif avec un optimiseur non fiable », le partage collectif servant de cas d'évaluation.
- **Piste 6** : volet secondaire de la piste 10 (contrats de performance par type de cœur), plutôt qu'une piste à part.

## Ordre de travail proposé

| Rang | Sujet | Pourquoi |
|---|---|---|
| 1 | **Contrats de performance sur code spéculatif** (10, avec 6 en volet) | vide net dans la littérature, s'appuie sur l'optimiseur existant et sur low-lang, résultats mesurables, coût modéré |
| 2 | **JIT à optimiseur non fiable** (4 + 9) | créneau identifiable face à SafeJIT et Icarus, le vérificateur existant est un avantage concret |
| 3 | **VM versionnée** (1 + 2 + 3) | le sujet le plus fort et le plus fidèle à l'esprit de l'image, mais le plus long ; commencer par 2 ou 3, la fusion (1) étant la plus risquée |
| 4 | **Disposition sous réflexion complète** (7) | contribution claire, mais gains limités au code analytique et risque technique élevé |
| 5 | **Garanties de confinement face à la réflexion** (5) | question défendable indépendamment de l'IA ; à mener avec les domaines et capacités du projet |
| 6 | **Image répartie** (8) | défendable une fois recentrée, mais coûteuse : objectif à moyen terme |
