# Piste 7 : disposition des objets réorganisée selon l'usage (#101)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Placement par le GC (Chilimbi, Larus, ISMM 1998 ; Huang et al., OOPSLA 2004) | Le GC copiant regroupe les objets d'affinité temporelle, guidé par un profil en ligne ; coût d'au plus 1,9 %. | La disposition à l'intérieur des objets. |
| Découpe et ordre des champs (Chilimbi, Davidson, Larus, PLDI 1999 ; Kistler, Franz, TOPLAS 2000) | Champs chauds et froids séparés ; ordre des champs selon les accès conjoints. | Statique ou sans colonnes ; pas de retour arrière. |
| Fusion d'objets et de tableaux (Dolby, Chien, PLDI 2000 ; Wimmer, Mössenböck, VEE 2007, CGO 2008) | Fusion parent-enfant à l'exécution, compatible avec le chargement de classes ; +10 % sur SPECjvm98 pour les tableaux. | Pas de stockage en colonnes. |
| Maps de Self (OOPSLA 1989), Truffle OSM (PPPJ 2014), stratégies de stockage de PyPy (Bolz, Diekmann, Tratt, OOPSLA 2013) | Formes partagées ; emplacements spécialisés par type ; collections homogènes stockées sous forme spécialisée, repli **irréversible** vers la forme générique. | Pas de passage en colonnes d'objets composites. |
| Columnar Objects (Mattis et al., Onward! 2015) | Collections d'objets en colonnes, parcours traduits en opérations sur des tableaux (PyPy). | Ni automatique ni réversible d'après le résumé. |
| **Tableaux en colonnes à l'exécution** (Makor et al., MPLR 2022 ; *Programming* 7(3), 2023) | Détection et transformation automatique à l'exécution dans GraalVM JavaScript ; requêtes jusqu'à 10× plus rapides. **Le plus proche.** | Traitement de l'identité, de la réflexion et du retour arrière non vérifié (texte non lu). |
| Ikra (Springer, Masuhara, ARRAY 2016, 2018) | Objets en colonnes pour GPU. | Disposition choisie par le programmeur ou le DSL. Titres et DOI non vérifiés. |

## Ce qui est déjà couvert

- Réordonnancement des champs, découpe chaud/froid, placement par le GC, fusion d'objets et de tableaux, stratégies de stockage.
- **La transformation automatique en colonnes à l'exécution existe** (GraalVM JS, 2022-2023). La formule initiale de la piste n'est plus nouvelle.

## Ce qui reste nouveau

La piste est **reformulée** : une stratégie de stockage en colonnes pour collections homogènes, **réversible** et compatible avec la réflexion totale :
- retour de l'objet en forme de rangée (matérialisation, comme une désoptimisation) dès qu'un accès réflexif ou l'identité d'un élément le demande : `become:`, `instVarAt:`, `==` sur un élément gardé ailleurs, débogueur, inspecteur ;
- tenue sous le changement de forme d'une classe en marche, la base objet, la sérialisation (Wire, images) ;
- unification avec le mécanisme existant de migration de forme.

Avant tout prototype : lire Makor et al. (2022, 2023) en entier pour situer l'écart réel.

## Question

Une collection homogène d'objets peut-elle passer en colonnes de façon transparente et revenir en rangées à la demande, en gardant l'identité et la réflexion exactes, avec un gain mesurable sur les parcours ?

## Hypothèses

- **H1** : une collection en colonnes n'a pas d'élément-objet tant qu'aucun élément ne s'échappe (accès par la collection seulement) ; un élément qui s'échappe force la matérialisation de la collection, ou de lui seul avec un renvoi.
- **H2** : la matérialisation réutilise le transfert paresseux (`becomeForward:`) et le changement de forme sans collecte.
- **H3** : sur des parcours de champs (`inject:into:` sur un champ), le gain vient de la densité en cache et du code vectorisable de l'optimiseur.

## Critères d'un premier prototype

- Collection de points ou de particules : comportement identique pour le programme et les outils (inspecteur, débogueur, `instVarAt:`, base objet), vérifié par des tests.
- Gain mesuré en cycles réels (`./bench/cycles.sh`) sur des parcours ; aucune perte sur les autres bancs (instructions).
- Abandon si les éléments s'échappent dans la plupart des usages réels du noyau (mesure préalable par `--opstats` ou un profil).

## Risques

- Les objets Smalltalk s'échappent facilement (éléments rendus par `do:`) : la fenêtre utile peut être étroite.
- L'interpréteur et la barrière d'écriture doivent reconnaître la forme en colonnes : coût sur le chemin chaud à surveiller.

## Briques du projet

- `become:` dans les deux sens, transfert paresseux (`fwd-live`), changement de forme sans collecte : [gc](../gc.md).
- Objets temporaires remplacés par des cases et recréés à la désoptimisation : `85-optimizer.st`, `docs/jit.md`.
- Mesures : `./bench/cycles.sh`, `./bench/native.sh`, `st --opstats`.
- low-lang (simulateur de caches) est un projet à part, hors de ce dépôt : non vérifié ici.

## Sources

Statut : **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement).

- Chilimbi, Larus, *Using Generational Garbage Collection to Implement Cache-Conscious Data Placement*, ISMM 1998, doi:10.1145/286860.286865 [notice]
- Chilimbi, Davidson, Larus, *Cache-Conscious Structure Definition*, PLDI 1999, doi:10.1145/301618.301635 [notice]
- Kistler, Franz, *Automated Data-Member Layout of Heap Objects to Improve Memory-Hierarchy Performance*, ACM TOPLAS 22(3), 2000 [notice]
- Huang, Blackburn, McKinley, Moss, Wang, Cheng, *The Garbage Collection Advantage: Improving Program Locality*, OOPSLA 2004 [notice]
- Dolby, Chien, *An Automatic Object Inlining Optimization and its Evaluation*, PLDI 2000 [notice]
- Wimmer, Mössenböck, *Automatic Feedback-Directed Object Inlining in the Java HotSpot Virtual Machine*, VEE 2007, doi:10.1145/1254810.1254813 [notice]
- Wimmer, Mössenböck, *Automatic Array Inlining in Java Virtual Machines*, CGO 2008, doi:10.1145/1356058.1356061 [notice]
- Chambers, Ungar, Lee, *An Efficient Implementation of SELF, a Dynamically-Typed Object-Oriented Language Based on Prototypes*, OOPSLA 1989 [notice]
- Bolz, Diekmann, Tratt, *Storage Strategies for Collections in Dynamically Typed Languages*, OOPSLA 2013, doi:10.1145/2509136.2509531 [notice]
- Wöß, Wirth, Bonetta, Seaton, Humer, Mössenböck, *An Object Storage Model for the Truffle Language Implementation Framework*, PPPJ 2014, doi:10.1145/2647508.2647517 [notice]
- Mattis, Henning, Rein, Hirschfeld, Appeltauer, *Columnar Objects: Improving the Performance of Analytical Applications*, Onward! 2015, doi:10.1145/2814228.2814230 [notice]
- Makor, Kloibhofer, Leopoldseder, Bonetta, Stadler, Mössenböck, *Automatically Transforming Arrays to Columnar Storage at Run Time*, MPLR 2022, doi:10.1145/3546918.3560805 [notice]
- Makor et al., *Control Flow Duplication for Columnar Arrays in a Dynamic Compiler*, *Programming* 7(3), 2023. https://arxiv.org/abs/2302.10098 [notice]
- Springer, Masuhara, travaux sur Ikra (ARRAY 2016) ; Springer, Sun, Masuhara, *Inner Array Inlining* (ARRAY 2018) [non vérifiés : titres exacts et DOI]

## Measurement 1: are there homogeneous collections whose elements do not escape? (2026-12-30)

The criterion written in step 0 says to abandon "if the elements escape in most real uses of the
kernel (measured first)". This measurement comes before any prototype. Makor et al. were not read in
full (the step-0 prerequisite): the measurement does not depend on them.

### Protocol

`bench/realtime/soacensus.st` walks the whole heap (`HeapWalker`) after two full collections:
- a **candidate** is an Array (hash tables' arrays included, holes allowed) or the items of an
  OrderedCollection, with at least 8 elements, all instances of one class with named fields only (not
  numbers, characters, strings, classes);
- an element **escapes** when another object of the heap (any field, another collection, a context)
  refers to it, or it sits in two candidates: a column layout would have to materialize it.

Static escape only: an element handed to a block by `do:` is not counted, so this is a lower bound of
escape. Two heaps: the system after start-up, and the same with application data kept alive
(`bench/realtime/soaworkload.st`: a spreadsheet of 2 000 cells with 1 000 formulas, a calendar of 300
events and the 1 817 occurrences of a year).

### Measurements

| heap | objects | candidates | elements | escaped |
|---|---|---|---|---|
| after start-up | 315 427 | 19 | 1 812 (0.6 % of objects) | 1 333 (74 %) |
| with application data | 339 275 | 25 | 7 419 (2.2 %) | 3 133 (42 %) |

By class, with application data: `SheetCell` 2 000 (1 000 escape: the formula cells, referenced by
their dependents), `CalendarOccurrence` 1 817 (none: a query result held only by its list),
`Association` 1 416 (1 227: globals and class variables), `IdentitySet` 1 000 (none: one dependency
set per cell), `SheetCellEdit` 500 (all: undo history shared), `CalendarEvent` 300 (all: occurrences
refer to them), `Glyph` 237 (none), then small ones (class categories, application descriptors, forms,
icons). Each census takes 11–18 s of interpreted Smalltalk.

### Result

- The window the track needs is narrow. In the system's own heap, collections of same-class objects
  are 0.6 % of the objects and three quarters of their elements are referenced from elsewhere. With
  application data, eligible elements are 2 % of the objects and 42 % escape, before counting the
  elements `do:` hands out. The model objects of the applications (cells, events, edits) escape by
  design: they are linked to each other.
- The non-escaping cases are query results (occurrences), per-object sets and font glyph tables:
  short-lived or not traversed field by field in a hot loop, so H3's gain (cache density on field
  traversals) has no target in the kernel as it is.
- H1, H2, H3: not tested (no prototype).

### Decision: abandon

The criterion is met for the kernel and the applications measured: the eligible collections are rare
and most of their elements escape. The reversible column layout would only pay for programs built
around large arrays of plain records (simulations, particles), which the system does not have; a
program that does could revive the track with its own census. Caveats: synthetic workloads, no census
of a running desktop session, static escape only.
