# Piste 1 : système vivant versionné, branches et fusion d'images (#95)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Worlds (Warth, Ohshima, Kaehler, Kay, ECOOP 2011) | Mondes de première classe dans Squeak : `sprout` crée un enfant, `commit` remonte ses changements dans le parent. **Le plus proche.** | Un monde ne remonte que dans son parent : pas de fusion de deux frères divergents, pas de règles par classe, ni code ni classes versionnés. |
| Révisions et types d'isolation (Burckhardt, Baldassin, Leijen, OOPSLA 2010) ; Cloud Types (ECOOP 2012) | Fork/join de révisions ; la fusion est décidée par un type déclaré. C'est déjà une règle de fusion par type. | Seules les données de ces types ; pas un tas arbitraire avec identités et cycles ; pas de code vivant. |
| Irmin (JFLA 2015), ForkBase (PVLDB 2018), Decibel (PVLDB 2016) | Branches et fusion à trois voies sur un magasin adressé par contenu ; fonctions de fusion écrites par l'utilisateur (Irmin). | Valeurs immuables, tables ou clés ; pas d'identité mutable ni de graphe cyclique ; pas de code. |
| CRDT (Shapiro et al., SSS 2011), JSON CRDT (Kleppmann, Beresford, TPDS 2017), Peritext (CSCW 2022) | Convergence sans coordination par commutativité ou treillis ; arbres JSON ; conflits gardés en registres multi-valeurs. Peritext montre qu'une bonne fusion dépend du domaine. | Les types doivent être conçus pour. Un objet quelconque n'a ni commutativité ni treillis. Arbres, pas graphes. |
| MRDT (Kaki et al., OOPSLA 2019) | Fusion à trois voies d'un type dérivée d'une spécification relationnelle. Modèle le plus proche de règles par classe **dérivées**. | Types isolés, pas un graphe partagé. |
| TARDiS (SIGMOD 2016) | L'état bifurque à chaque conflit ; l'application fusionne plusieurs objets ensemble. | Magasin clé-valeur. |
| Versionnement de modèles (Brosch et al., SFM 2012), fusion vérifiée de programmes (Sousa, Dillig, Lahiri, OOPSLA 2018), fusion semi-structurée (Apel et al., FSE 2011) | Taxonomie des conflits sur un graphe à identifiants (suppression/mise à jour, contraintes violées) ; notion sémantique de fusion sans conflit. | Modèles statiques ou code ; pas un tas vivant avec processus. |
| ChangeBoxes (Denker et al., ICDL 2007), CoExist (DLS 2012), versions d'objets dans Lively (DLS 2014), Edit Transactions (*Programming* 2017) | Changements de code en entités de première classe, états intermédiaires gardés, historique linéaire des objets. | Pas de fusion d'état ; historique linéaire. |
| GemStone (SIGMOD 1984), persistance orthogonale (VLDB J. 1995) | Identité et transactions persistantes pour Smalltalk. | Transactions optimistes, sans branches ni fusion structurelle. |
| Bootstrap de Pharo (Polito et al., SCP 2014), Object Spaces (IWST 2009), Unison | Image en entité de première classe, manipulée par miroirs ; code adressé par contenu (Unison). | Ni versionnement ni fusion d'états. |

## Ce qui est déjà couvert

- Branches et fusion à trois voies sur un magasin adressé par contenu.
- Règles de fusion déclarées par type, et même dérivées (MRDT).
- Taxonomie des conflits sur un graphe à identifiants (modèles).
- Bifurquer un état vivant de langage (Worlds).

## Ce qui reste nouveau

Aucun travail trouvé ne fusionne à trois voies **un tas vivant entier**, avec à la fois :
- l'identité des objets, y compris les objets créés des deux côtés ;
- les cycles et le partage ;
- des classes qui ont changé de forme dans une branche (migration pendant la fusion) ;
- le code et l'état ensemble.

**Reformulation.** La formule « CRDT pour objets arbitraires » est abandonnée : la convergence sans coordination exige commutativité ou treillis. À la place : fusion à trois voies avec base commune, règles déclarées par classe (dérivées de la forme par défaut, comme MRDT les dérive d'une abstraction), et repli sur un **conflit réifié**, objet qu'on inspecte et qu'on résout. La contribution scientifique est la théorie des conflits sur un graphe : conflits de slot, d'arête, d'atteignabilité (supprimé d'un côté, référencé de l'autre), de forme, d'invariant de classe. Processus, contextes et ressources externes sont déclarés non fusionnables.

## Question

Peut-on fusionner à trois voies deux branches d'un même système vivant, état des objets et code compris, avec des règles par classe et des conflits réifiés, pour un coût proportionnel aux objets modifiés ?

## Hypothèses

- **H1** : l'identité d'un objet se suit d'une branche à l'autre par un identifiant stable (oid de l'image, ou identifiant posé à la création après la base), sans coût sur le chemin chaud.
- **H2** : une règle par défaut dérivée de la forme (slot à slot, avec dictionnaires et collections traités comme des ensembles d'entrées) fusionne sans conflit la plupart des scénarios ; les autres demandent une règle de classe courte.
- **H3** : les objets modifiés depuis la base s'obtiennent sans parcourir le tas (pages écrites de la copie à l'écriture, barrière d'écriture).
- **H4** : un changement de forme d'un côté se fusionne en appliquant d'abord la migration déclarée (`shapeMigrations`) à la base et à l'autre branche.

## Critères d'un premier prototype

- Deux branches d'un monde cloné, classes simples (points, dictionnaires, modèles d'applications) : fusion automatique correcte des cas sans conflit sur un corpus de scénarios écrits d'avance.
- Conflits détectés sans faux négatif sur le même corpus (oracle : comparaison des trois états complets).
- Coût mesuré en instructions de la VM, en fonction du nombre d'objets modifiés, à taille de tas variable.
- Abandon si H1 ou H3 exige une instrumentation du chemin chaud (coût > 3 % sur les bancs).

## Risques

- La théorie des conflits peut se révéler trop dépendante du domaine (Peritext) : les règles de classe deviendraient la majeure partie du travail.
- Les objets du runtime (méthodes, symboles, classes gelées) et les objets partagés avec d'autres VM.

## Briques du projet

- Snapshots adressés par contenu, arbre de filiation, système écrit comme son parent (`ImageWriter snapshotTo:like:`, `ImageLayout`) : `st/kernel/88-imagezsnapshot.st` (#80). `st image diff` ne compare aujourd'hui que les classes.
- Éditeur d'images hors ligne (`ImageEditor`) et vérificateur : `88-imagezmigrate.st`, `88-imageverify.st`.
- Clonage de mondes en copie à l'écriture (`Memory::cow_copy`, `VmWorld fromTemplate`, `cloneOf:`) : `src/memory.rs`, `st/kernel/88-vmworld.st` ([multicœur](../multicoeur.md)).
- Historique des classes, empreintes `shapeHash`/`classHash`, migrations entre formes : `89-classhistory.st`, `89-classmigrate.st`, `docs/history.md`.
- Différences de code entre environnements (`ChangeList`) : `93-modeldiff.st`.
- Base objet : oids, versions, conflits au commit, objets à conflits réduits rejoués (`DbCounter`, `DbDictionary`) : `89-dbbase.st`, `docs/odb-serveur.md`. C'est déjà une politique de fusion par classe, limitée aux conflits d'écriture.

## Sources

Statut : **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement).

- Warth, Ohshima, Kaehler, Kay, *Worlds: Controlling the Scope of Side Effects*, ECOOP 2011, doi:10.1007/978-3-642-22655-7_9 [notice]
- Burckhardt, Baldassin, Leijen, *Concurrent Programming with Revisions and Isolation Types*, OOPSLA 2010, doi:10.1145/1869459.1869515 [notice]
- Burckhardt, Fähndrich, Leijen, Wood, *Cloud Types for Eventual Consistency*, ECOOP 2012, doi:10.1007/978-3-642-31057-7_14 [notice]
- Farinier, Gazagnaire, Madhavapeddy, *Mergeable Persistent Data Structures*, JFLA 2015. https://hal.inria.fr/hal-01099136 [notice]
- Kaki, Priya, Sivaramakrishnan, Jagannathan, *Mergeable Replicated Data Types*, OOPSLA 2019, doi:10.1145/3360580 [notice]
- Shapiro, Preguiça, Baquero, Zawirski, *Conflict-free Replicated Data Types*, SSS 2011, doi:10.1007/978-3-642-24550-3_29 [notice]
- Kleppmann, Beresford, *A Conflict-Free Replicated JSON Datatype*, IEEE TPDS 28(10), 2017, doi:10.1109/TPDS.2017.2697382 [notice]
- Litt, Lim, Kleppmann, van Hardenberg, *Peritext: A CRDT for Collaborative Rich Text Editing*, CSCW 2022. https://dspace.mit.edu/handle/1721.1/147641 [notice]
- Crooks, Pu, Estrada, Gupta, Alvisi, Clement, *TARDiS: A Branch-and-Merge Approach To Weak Consistency*, SIGMOD 2016, doi:10.1145/2882903.2882951 [notice]
- Maddox et al., *Decibel: The Relational Dataset Branching System*, PVLDB 9(9), 2016, doi:10.14778/2947618.2947619 [notice]
- Wang et al., *ForkBase*, PVLDB 11(10), 2018, doi:10.14778/3231751.3231762 [notice]
- Apel, Liebig, Brandl, Lengauer, Kästner, *Semistructured Merge: Rethinking Merge in Revision Control Systems*, ESEC/FSE 2011 [notice ; DOI non relevé]
- Sousa, Dillig, Lahiri, *Verified Three-Way Program Merge*, OOPSLA 2018, doi:10.1145/3276535 [notice]
- Brosch, Kappel, Langer, Seidl, Wieland, Wimmer, *An Introduction to Model Versioning*, SFM 2012, doi:10.1007/978-3-642-30982-3_10 [notice]
- Denker, Gîrba, Lienhard, Nierstrasz, Renggli, Zumkehr, *Encapsulating and Exploiting Change with Changeboxes*, ICDL 2007, doi:10.1145/1352678.1352681 [notice]
- Steinert, Cassou, Hirschfeld, *CoExist: Overcoming Aversion to Change*, DLS 2012 [notice ; DOI non relevé]
- Steinert, Thamsen, Felgentreff, Hirschfeld, *Object Versioning to Support Recovery Needs*, DLS 2014, doi:10.1145/2661088.2661093 [notice]
- Mattis, Rein, Hirschfeld, *Edit Transactions*, *Programming* 1(2), 2017. https://programming-journal.org/2017/1/13/ [notice]
- Copeland, Maier, *Making Smalltalk a Database System*, SIGMOD 1984, doi:10.1145/602259.602300 [notice]
- Atkinson, Morrison, *Orthogonally Persistent Object Systems*, VLDB Journal 4(3), 1995, doi:10.1007/BF01231642 [notice]
- Polito, Ducasse, Fabresse, Bouraqadi, van Ryseghem, *Bootstrapping Reflective Systems: The Case of Pharo*, SCP 96, 2014, doi:10.1016/j.scico.2013.10.008 [notice]
- Casaccio, Pollet, Denker, Ducasse, *Object Spaces for Safe Image Surgery*, IWST 2009 [notice ; DOI non relevé]
- Unison, *The big idea*. https://www.unison-lang.org/docs/the-big-idea/ [notice ; documentation, pas un article]
- Non vérifiés : Monticello, Dolt, Noms, Datomic (outils sans article évalué trouvé).

## Prototype 1: three-way merge of two branches of a live graph (2026-12-30)

The question, hypotheses and criteria above were written in step 0, before this prototype. It
answers them inside one VM; branches in cloned worlds are the next step (see the decision).

### What was built

`tests/sunit/livemerge.st`, outside the kernel:
- `LmBase` numbers the versioned objects reachable from a root (the identity used from one branch to
  the other). Atoms are shared and not versioned: nil, booleans, numbers, symbols, characters, classes,
  methods, blocks.
- `LmBranch` is a copy of that graph, standing in for a cloned world; each copy keeps the number of
  its base object. Its objects (and the arrays inside its collections) are **watched with the object
  database's write barrier** (watched bit, prims `objectDbWatch` and `objectDBTakeDirty`): the first
  write into a watched object notes it in the barrier's log. The objects a branch modified come from
  that log, without walking the heap.
- `LiveMerge` merges theirs into ours, object by object, with a rule derived from the kind of object:
  - ordinary objects: slot by slot (named and indexed);
  - dictionaries: entry by entry, keys by value (as the dictionary compares them);
  - sets: membership (an addition is kept, a removal wins);
  - ordered collections: each side must be the base with elements removed (order kept) plus a tail of
    elements not in the base; then removals of both and both tails; anything else is a conflict;
  - strings: content as a whole.
- Objects created after the base: ours are kept; theirs are copied into ours with their references
  translated (cycles and references to base objects included). A new object on each side in the same
  slot is a slot conflict.
- **Conflicts are objects** (`LmConflict`: kind, object number, position, base, ours, theirs), printed
  as `#slot conflict on 1 of #2: base 1, ours 5, theirs 6`; ours keeps its value. Kinds: `#slot`,
  `#entry`, `#value`, `#sequence`, `#shape` (class or size changed without a declared migration),
  `#detached` (an object changed on a side and still reached there, that the merged graph no longer
  reaches; an object its own side both changed and dropped is garbage, not a conflict).
- Reachability is the only non-local question. It is asked only when the merged views drop a
  reference to a base object: otherwise every base object stays reached (untouched objects keep their
  references, and new references only add reachability). Then the two sides are walked before the
  writes and the merged graph after.
- **Shape migration**: `migrate: V1 to: V2 with: aBlock` is applied to the base view and to the side
  still in V1 before the slots are merged; the merged object takes V2 by `becomeForward:`.
- The `#exhaustive` mode compares every base object instead of those of the logs, and always walks: it
  is the oracle (the three states compared whole).

### Tests (`tests/sunit/livemerge.st`, 20)

Corpus written before the runs: disjoint slots, same value on both sides, same slot two values, new
objects on both sides (with a cycle and a reference to a base object), new objects in the same slot,
dictionary entries (with a grow), string keys, set members, sequence removals and tails, sequence
reordered on both sides, string content, indexed slots, modified and detached, detached by its own
side, moved (dropped here, reached from elsewhere), no dropped reference means no walk, shape
migration with and without a declared migration, and a `become:` that the barrier does not see.
Every scenario but the last is also merged in `#exhaustive` mode, and the conflicts and the canonical dump of the
merged graph must be equal.

A random corpus: 40 seeded graphs (12 nodes, 3 dictionaries, 2 sets, 2 ordered collections, 2
strings, an Array) with 1–6 random edits per side (a quarter of them new nodes). Incremental and
exhaustive agree on all 40. Mutation check: dropping every seventh object from the logs makes this
test fail. Over the 40 seeds: 21 merge without conflict; 22 conflicts, 9 `#slot` and 13 `#detached`
(random edits overwrite the few references that reach a node). Passes also under
`ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`.

### Measurements

`bench/realtime/livemerge.st` (CLI, `ST_BOOT_DIR=st/boot`): a chain of N nodes with one dictionary
every 16 nodes; K edits per side, each the `b` slot of a random node (a third of them a new node).
VM instructions of the merge alone:

| objects | edits per side | compared (incr.) | incremental | exhaustive | conflicts |
|---|---|---|---|---|---|
| 1 064 | 10 | 20 | 8.2 M | 510 M | 0 |
| 4 251 | 10 | 20 | 6.6 M | 1 924 M | 0 |
| 17 001 | 10 | 18 | 4.8 M | 6 126 M | 0 |
| 1 064 | 100 | 162 | 63 M | 509 M | 11 |
| 4 251 | 100 | 177 | 110 M | 2 115 M | 1 |
| 17 001 | 100 | 190 | 48 M | 6 053 M | 0 |
| 1 064 | 1000 | 823 | 321 M | 1 790 M | 380 |
| 17 001 | 1000 | 1 738 | 461 M | 7 754 M | 62 |

- The incremental merge follows the number of modified objects (about 250–600 k instructions per
  compared object, in interpreted Smalltalk that builds a view per object), and not the graph: at 10
  edits it costs the same at 1 000 and 17 000 objects, where the exhaustive merge grows 12 times.
  Same conflicts in both modes on every line.
- No walk happened in these runs: edits replace an integer or add a new node, never drop a base
  reference. When one is dropped, the three walks cost the size of the graph (3 202 objects walked
  for 1 064 in the exhaustive lines).
- Making the two branches costs O(N) here (copy and watch: 140 M at 1 000 objects, 1.6 G at 17 000).
  This stands in for the copy-on-write fork of track #96 (2–11 ms whatever the heap); it is not part
  of the merge.
- Hot path: no new instruction. The barrier already tests the watched bit on every store (it is how
  the object database finds its writes); a watched object takes the slow path once, at its first write.

### Results against the hypotheses

- **H1 (stable identity without hot-path cost)**: holds in the prototype, where the identity is the
  number given by the base walk and kept in the copy map. In a cloned world the natural identity is the
  address in the base (old objects do not move); young objects move, so a fork would first need a
  collection that leaves no young object, or a numbering. Not tested.
- **H2 (a default rule derived from the shape merges most cases)**: holds on the corpus. The rule must
  be by kind, not by raw slots: a dictionary's internal arrays (hash positions) would conflict on any
  two insertions; read as entries, they merge. Four kinds cover the kernel collections used here.
  Sequences are the weak spot: any insertion in the middle on both sides is a conflict.
- **H3 (changed objects without walking the heap)**: holds through an existing mechanism, the object
  database's watched bit, at no cost on the hot path; the oracle test shows the logs are complete for
  the writes of the corpus, and the mutation check shows the test would see a gap. Two limits:
  - `becomeForward:` (and a class reshape) do not go through the barrier: a branch that migrates an
    object must declare it (`touched:`). `testBecomeIsNotSeenByTheBarrier` shows the migration lost
    otherwise.
  - The watched bit lives in the object header. Setting it on every object of a copy-on-write fork
    writes every page of the heap, which cancels the fork's advantage (the same cause as H2 of track
    #96: the mark bit in the header). In a cloned world, H3 must come from the written pages (#96,
    step 3: page diff to object diff), or from a per-world epoch the barrier compares, which would be
    hot-path instrumentation.
- **H4 (shape change merged through the declared migration)**: holds when the migration is declared
  to the merge and the migrated object is noted. The class history's `shapeMigrations` are not wired
  in yet.
- **Abandonment criterion (H1 or H3 needs hot-path instrumentation, > 3 %)**: not met in one VM. It is
  open for cloned worlds, where it depends on track #96's page diff.

Criteria: automatic merge of the conflict-free cases of the corpus (yes, 11 scenarios and 21 random
seeds); conflicts detected without false negatives against the oracle of the three full states (yes,
on 18 scenarios and 40 random seeds, the oracle using the same rules on every object); cost
proportional to the modified objects (yes, flat in the graph size at fixed edits, except the
reachability walks when a reference is dropped).

Not covered: code (methods and classes are shared by both branches here; `ChangeList` diffs exist in
`93-modeldiff.st`), processes and external resources (to be declared non-mergeable), identity
dictionaries with object keys, a presentation of conflicts in the tools, and branches in separate
worlds.

### Decision: continue

The merge itself works and its cost follows the changes. The risk has moved to the cloned world:
1. Branches in two copy-on-write forks (#96): objects changed since the fork from the written pages
   (#96 step 3), identities as base addresses after a collection that empties the young generation,
   and the views of the changed objects sent to the merging side as Wire messages.
2. A barrier hook for `becomeForward:` and reshape (the log notes the object), so `touched:` goes away;
   then `shapeMigrations` from the class history as the merge's migrations.
3. Sequences: a real diff3 on sequences (longest common subsequence) instead of removals and tails.
4. Code with state: methods merged as `ChangeList` entries, conflicts of the same kind.
