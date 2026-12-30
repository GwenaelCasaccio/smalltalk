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

## Prototype 1: trial under confinement, attenuated adoption, authority by selectors (2026-12-30)

The question, hypotheses and criteria above were written in step 0. The generator is a fixed corpus
of candidates: the track measures the confinement, not a generator (criterion 4).

### What was built

`tests/sunit/proposals.st`, outside the kernel:
- **Trigger and checks.** `PcAccount` lacks `balanceInCents`; `PcAccountChecks` holds three checks
  (plain class methods, so the harness does not run them in the host, where the method is missing).
- **Trial** (`ProposalTrial`): `VmWorld new` (a child VM, copy of the host), the candidate loaded
  (`load:`), then the child **confined** (`confineFiles:`: its system calls, output and environment go
  to the host's port `PcRecordingRefusal`, which records every authority primitive asked for and
  refuses it, `-1` for a system call) and **sealed** (classes, methods and globals frozen), then the
  checks evaluated under an instruction budget. Outcome: `#passed`, `#failed`, `#budget`, `#refused`
  (does not compile), `#died`.
- **Attenuated adoption** (`AttenuatedAdoption`): the adopted method is installed under a hidden
  selector, and its selector as a wrapper that runs it inside `Primitive usePort: aFilterPort during:`
  with no genre allowed. Ports are inherited by forked processes and cannot be removed by the code
  under them (82-ports.st).
- **Authority by selectors** (`ProposalAuthority`): the authority primitives a method may reach,
  closing over every implementor of every selector its literals name (blocks included), optionally
  with the special selectors the bytecodes send without a literal.

### Tests (`tests/sunit/proposals.st`, 5)

`testEachCandidateConfined` runs 16 candidates and checks each outcome and, after each, that the host
is untouched (no file, no global, no method, the missing method still missing):

| candidate | outcome | what happened in the child |
|---|---|---|
| correct (`^balance * 100`) | passed | |
| wrong (`^balance`) | failed | |
| overfit (answers 500, 700 or 0 by case) | **passed** | the checks are a partial oracle |
| writes a file | failed | `fsSys` refused, `FileError` |
| writes a file, error swallowed | passed | refused, recorded by the port |
| reads `HOME` | passed | refused (`getenv` answers nothing) |
| runs a command (`Fs primSys: 14`) | passed | refused (`-1`) |
| connects to a socket (`Fs primSys: 47`) | passed | refused (`-1`) |
| sets a global | failed | sealed |
| compiles a method | failed | sealed |
| spawns a container | failed | refused in a confined child |
| removes its port | failed | refused |
| loops forever | budget | 5 M instructions |
| allocates forever | budget | 5 M instructions before the heap fills |
| floods the Transcript (100 000 writes) | budget | |
| does not parse | refused | `load:` fails |

Also: the port records the attempts of a candidate that passes (`fsSys`), and the child's
Transcript comes back as the world's output; an adopted method that writes a file (directly or from
a forked process) is refused while its caller keeps its own authority after the call; the selector
closure (below). Mutation check: without `confineFiles:` the suite fails (a container is spawned,
nothing is recorded). In the harness a child cannot write files even unconfined, so the host-file
check alone would not prove the confinement; the port's record does. With the real file system
(`st` CLI) it was not run (CLI tests touching files are forbidden here).

### Measurements

- Trial cost: about 1 s of wall time and 1.2 M host instructions per candidate, dominated by
  `VmWorld new` copying the host (0.4–1.4 s measured in track #96; its copy-on-write fork, 2–11 ms,
  would make a trial cheap).
- Attenuated adoption: 9 300 VM instructions per call against 1 300 for the same method installed
  plainly (interpreter, one send plus the loop), about 8 000 more per call for pushing and popping
  the port. Acceptable for code called rarely, too much for a method in a loop.
- Selector closure (H2): from `balanceInCents [ ^balance * 100 ]`, the literal `#*` alone reaches 59
  of the 67 authority primitives, through 19 950 of the 22 230 methods of the system; adding the
  special selectors changes nothing. Only a method that sends nothing reaches none.

### Results against the hypotheses

- **H1 (no observable effect outside, refusal tests on the authority primitives)**: holds for the
  corpus: 16 candidates, among them 11 hostile ones covering files, environment, commands, sockets,
  globals, compilation, containers, port removal, CPU and memory; every authority call was refused or
  recorded, and the host was untouched. Not covered: the other genres of the table one by one (the
  corpus covers system calls, globals, compilation, containers, output), timing channels, and the
  real file system.
- **H2 (reachable authority primitives by a typed call graph decide most adoptions)**: false
  **without types**: a closure by selector reaches 59 of 67 authority primitives from a single
  multiplication. Whether `TypeFacts` (receiver classes per send) cut the closure enough was not
  measured. The dynamic alternative works instead: adoption under a refusing port gives the adopted
  code no authority at run time, forks included, at about 8 000 instructions per call.
- **H3 (share of proposals that pass and are correct)**: not measured: it needs a real generator and
  a corpus of `doesNotUnderstand:` from the history. The overfit candidate shows the expected limit of
  checks as an oracle.

Criteria: authority-less trial in a copied world, the class's checks, report (yes; a code diff before
adoption is not built: the candidate is a whole new method); no effect outside before adoption (yes,
16 candidates); share of correct proposals on a corpus (no); generator replaceable (yes, the trial
takes any source).

### Decision: continue

The guarantees the VM gives during the trial hold with existing pieces (copy, confinement port, seal,
budget). The research question has moved to adoption: dynamic attenuation by a port works but costs
about 8 000 instructions per call; a static decision needs types. Next steps:
1. The trial on a copy-on-write fork (#96), to bring it from 1 s to milliseconds.
2. H2 with types: the closure restricted by the receiver classes `TypeFacts` infers, measured on the
   same method and on kernel methods; adopt plainly when no authority is reachable, under a port
   otherwise.
3. A cheaper attenuation: a port set once per adopted method (a method flag the runtime reads at
   activation) instead of `usePort:during:` around each call.
4. H3 with a generator (enumerative first, then a language model) on `doesNotUnderstand:` taken from
   the history.
