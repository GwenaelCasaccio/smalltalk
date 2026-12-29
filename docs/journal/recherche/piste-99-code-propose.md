# Piste 5 : code proposé par le système, exécuté sous confinement (#99)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Réparation automatique : GenProg (TSE 2012), SemFix (ICSE 2013), Prophet (POPL 2016) | Générer puis valider par les tests ; synthèse par contraintes ; classement appris des correctifs. | Isolement du candidat pendant l'essai, types, revue avant adoption. |
| Réparation par modèles de langage (Xia, Wei, Zhang, ICSE 2023), SWE-bench (ICLR 2024), SWE-agent (NeurIPS 2024), CodeAct (ICML 2024) | Modèles qui réparent mieux que les techniques classiques ; validation par tests ; exécution dans des conteneurs Docker. | Confinement plus fin que le conteneur ; autorité du code non discutée. |
| CaMeL (Debenedetti et al., préprint 2025), **LACUNA (Zhao et al., préprint 2026)** | Capacités sur les flots de données d'un agent ; LACUNA : chaque action est un trou typé, vérifié avant exécution, une action refusée laisse l'environnement inchangé. **Le plus proche.** | Pas d'image vivante ; pas d'adoption durable du code ; pas de tests. |
| Capacités objets : E (Miller, thèse 2006), Joe-E (NDSS 2010), Caja (2008), SES/Compartments | Confinement par capacités, sans autorité ambiante. | Code synthétisé ; ressources (temps, mémoire). |
| Isolement par SFI ou Wasm : RLBox (USENIX Security 2020), vWasm/rWasm (USENIX Security 2022) | Isolement mémoire, données venant du bac à sable « teintées ». | La sûreté de la mémoire n'est pas le confinement de l'autorité ; le code reste non fiable. |
| Failure-oblivious computing (Rinard et al., OSDI 2004) | Continuer après une erreur en fabriquant des valeurs. | Anti-modèle : aucune validation. |
| Synthèse par les tests (Perelman et al., PLDI 2014), Babylonian Programming (2019), MethodFinder de Squeak | Synthèse sur un langage dédié ; exemples vivants ; retrouver une méthode existante d'après un exemple. | Pas de code nouveau dans un langage général (MethodFinder) ; pas de sûreté. |
| Valider du code d'IA par la programmation vivante (Ferdowsi et al., CHI 2024) | La programmation vivante corrige la confiance excessive ou insuffisante dans les suggestions (17 participants). | Sécurité de l'exécution. |
| Pharo : méthode créée depuis le débogueur sur `doesNotUnderstand:` (Grigera et al., préprint 2026) ; complétion par modèle (Kier et al., préprint 2026) | Pratique **humaine** ; complétion de code. | Proposition automatique ; confinement. |

## Ce qui est déjà couvert

- Générer puis valider par les tests ; exécuter le code d'un modèle dans un bac à sable ; confiner par capacités ; contrôler les flots d'un agent par capacités ; créer une méthode manquante depuis le débogueur, à la main.

## Ce qui reste nouveau

La piste est **gardée, reformulée sur ses garanties**. Aucun travail trouvé ne réunit, dans un système objet vivant :
- un déclencheur du langage (`doesNotUnderstand:`, test qui échoue) ;
- un candidat exécuté dans un vat sans autorité ambiante **et** dans une copie jetable du monde (piste 2) ;
- une double vérification, tests et typage graduel ;
- une différence, puis une adoption tracée et réversible (historique des classes).

La VM ne garantit pas la correction : les tests restent un oracle partiel. Elle peut garantir :
1. une autorité bornée pendant l'essai (capacités, domaines) ;
2. aucun effet sur l'hôte (essai sur une copie) ;
3. des ressources bornées (budgets des conteneurs), ce que les capacités seules ne donnent pas ;
4. la traçabilité et le retour arrière.

Le point ouvert, et le cœur de la recherche : **après adoption**, la méthode reçoit l'autorité de son appelant. Deux voies d'« adoption atténuée » : garder le code adopté dans un module ou un vat appelé par un bord ; ou ne l'accepter que si le typage montre qu'il n'atteint aucune primitive d'autorité.

## Question

Quelles garanties la VM peut-elle donner sur une méthode produite à la volée, pendant l'essai et après adoption, et lesquelles tiennent sans revue humaine ?

## Hypothèses

- **H1** : un vat léger sans capacités, dans un monde copié, ne laisse aucun effet observable hors de lui (tests de refus sur toutes les primitives d'autorité).
- **H2** : la recherche des primitives d'autorité atteignables d'une méthode (graphe d'appels typé, `TypeFacts`) suffit à décider une adoption sans autorité pour la majorité des méthodes proposées.
- **H3** : la part des propositions qui passent tests et types et sont jugées correctes est mesurable sur un corpus de `doesNotUnderstand:` et de tests rouges tirés de l'historique.

## Critères d'un premier prototype

- Vat léger sans capacités, monde copié, suite de tests de la classe, rapport de différence avant adoption.
- Aucun effet hors du vat tant que la méthode n'est pas adoptée (tests de refus).
- Sur un corpus de cas : part des propositions qui passent les tests, part jugée correcte à la relecture.
- Le générateur est remplaçable (synthèse énumérative, modèle de langage) : la piste mesure le confinement, pas la qualité d'un modèle.

## Risques

- Le résultat dépend du générateur ; l'apport de la VM doit se mesurer à générateur fixé.
- Surajustement aux tests (connu en réparation automatique).

## Briques du projet

- Vats légers, domaines, capacités, refus par genre (`vat-denied?`) : `docs/vats.md`, `docs/domaines.md`, `st/kernel/89-domain.st`, `88-vat.st`.
- Conteneurs scellés et budgets (`sealed:`, `evaluate:budget:`) : `99-world.st`, `88-vmworld.st`.
- Typage graduel, base de faits, contrats : `84-types*.st`, `94-typescontracts.st`, `docs/types.md`.
- Tests : `99-xunit*.st`, `docs/tests.md`.
- Historique des classes et retour à une version : `89-classhistory.st`, `docs/history.md`.

## Sources

Statut : **[lu]** page ouverte ; **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement).

- Le Goues, Nguyen, Forrest, Weimer, *GenProg: A Generic Method for Automatic Software Repair*, IEEE TSE 38(1), 2012, doi:10.1109/TSE.2011.104 [notice]
- Nguyen, Qi, Roychoudhury, Chandra, *SemFix: Program Repair via Semantic Analysis*, ICSE 2013. https://www.comp.nus.edu.sg/~abhik/pdf/ICSE13-SEMFIX.pdf [notice]
- Long, Rinard, *Automatic Patch Generation by Learning Correct Code*, POPL 2016. https://people.csail.mit.edu/rinard/paper/popl16.pdf [notice]
- Xia, Wei, Zhang, *Automated Program Repair in the Era of Large Pre-trained Language Models*, ICSE 2023, doi:10.1109/ICSE48619.2023.00129 [notice]
- Jimenez et al., *SWE-bench: Can Language Models Resolve Real-World GitHub Issues?*, ICLR 2024. https://arxiv.org/abs/2310.06770 [notice]
- Yang et al., *SWE-agent: Agent-Computer Interfaces Enable Automated Software Engineering*, NeurIPS 2024. https://arxiv.org/abs/2405.15793 [notice]
- Wang et al., *Executable Code Actions Elicit Better LLM Agents*, ICML 2024. https://arxiv.org/abs/2402.01030 [notice]
- Debenedetti et al., *Defeating Prompt Injections by Design*, préprint 2025. https://arxiv.org/abs/2503.18813 [notice]
- Zhao, Xu, Bračevac, Pham, Wu, Odersky, *LACUNA: Safe Agents as Recursive Program Holes*, préprint, mai 2026. https://arxiv.org/abs/2605.28617 [lu]
- Miller, *Robust Composition: Towards a Unified Approach to Access Control and Concurrency Control*, thèse, Johns Hopkins, 2006. https://researchr.org/publication/RobustComposition [notice]
- Mettler, Wagner, Close, *Joe-E: A Security-Oriented Subset of Java*, NDSS 2010. https://www.ndss-symposium.org/wp-content/uploads/2017/09/met.pdf [notice]
- Miller, Samuel, Laurie, Awad, Stay, *Safe active content in sanitized JavaScript*, rapport, 2008 [notice]
- TC39, *proposal-ses* / *proposal-compartments* ; Endo, Hardened JavaScript [notice ; propositions, pas des articles]
- Narayan et al., *Retrofitting Fine Grain Isolation in the Firefox Renderer*, USENIX Security 2020. https://arxiv.org/abs/2003.00572 [notice]
- Bosamiya, Lim, Parno, *Provably-Safe Multilingual Software Sandboxing using WebAssembly*, USENIX Security 2022 [notice]
- Rinard, Cadar, Dumitran, Roy, Leu, Beebee, *Enhancing Server Availability and Security Through Failure-Oblivious Computing*, OSDI 2004 [notice]
- Perelman, Gulwani, Grossman, Provost, *Test-Driven Synthesis*, PLDI 2014, doi:10.1145/2594291.2594297 [notice]
- Rauch, Rein, Ramson, Lincke, Hirschfeld, *Babylonian-style Programming*, *Programming* 3(3), 2019, doi:10.22152/programming-journal.org/2019/3/9 [notice]
- Ferdowsi, Huang, James, Polikarpova, Lerner, *Validating AI-Generated Code with Live Programming*, CHI 2024, doi:10.1145/3613904.3642495 [notice]
- Grigera, Costiou, Gardey, Ducasse, *It's Alive! What a Live Object Environment Changes in Software Engineering Practice*, préprint 2026. https://arxiv.org/abs/2603.02987 [notice]
- Kier et al., *Teaching LLMs a Low-Resource Language: Enhancing Code Completion in Pharo*, préprint 2026. https://arxiv.org/abs/2607.04939 [notice ; lieu non confirmé]
- MethodFinder de Squeak (Kaehler et al.) : sources secondaires seulement (Squeak by Example, squeak-dev) [non vérifié comme article]
- Non vérifiés : bacs à sable E2B ; une référence précise sur le surajustement aux tests.
