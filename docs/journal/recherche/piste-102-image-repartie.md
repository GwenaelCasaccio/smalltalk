# Piste 8 : image répartie sur plusieurs machines, migration par localité (#102)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Emerald (Jul, Levy, Hutchinson, Black, TOCS 1988 ; HOPL-III 2007) | Mobilité fine d'objets, même actifs, migration de processus comprise. | Mobilité dirigée par le programmeur (`move`, `fix`, `attach`) d'après nos souvenirs, non vérifié dans le texte ; pas de capacités au sens de E. |
| Smalltalk distribués (Decouchant, OOPSLA 1986 ; Bennett, OOPSLA 1987) | Mandataires et transparence de localisation entre images Smalltalk-80. | Pas de placement automatique ; mise en œuvre partielle. |
| GemStone (SIGMOD 1984), Thor (Liskov et al., SIGMOD 1996) | Objets persistants partagés ; cache client et préchargement adaptatif (Thor). | Pas de migration d'exécution. |
| Ivy (Li, Hudak, TOCS 1989), JavaParty (1997), COMET (OSDI 2012) | Mémoire partagée distribuée par pages ; objets distants transparents et migrables ; migration de fils par DSM dans Dalvik. | Granularité page ou fil ; pas de sécurité par capacités. |
| MAUI (MobiSys 2010), CloneCloud (EuroSys 2011) | Partitionnement par méthode ou par fil, optimisé pour l'énergie et le temps. | Pas de placement durable d'objets. |
| Orleans (SoCC 2011 ; MSR-TR-2014-41), **ActOp (Newell et al., EuroSys 2016)** | Acteurs virtuels placés par le runtime ; ActOp co-localise automatiquement les acteurs bavards par partitionnement du graphe d'interaction : jusqu'à −75 % de latence au 99e centile. **Le plus proche.** | Pas d'objets fins, pas d'état partagé, pas de capacités. |
| Croquet (Smith, Kay, Raab, Reed, C5 2003), E et CapTP (Miller, 2006) | Réplication déterministe au lieu de migration ; capacités, promesses, CapTP. | Pas de migration d'objets. |

## Ce qui est déjà couvert

- Mobilité fine (Emerald), Smalltalk distribués, objets distants transparents, DSM, placement automatique selon le graphe de communication (ActOp), délégation de calcul (MAUI, COMET). « Migrer les objets selon la localité » seul n'est pas nouveau.

## Ce qui reste nouveau

La piste est **reformulée** :
- **le vat comme unité de migration**, pas l'objet ni l'image : un vat a déjà ses tours, ses références lointaines et sa frontière ;
- une migration automatique guidée par le **graphe des appels lointains de CapTP**, qui préserve la sémantique des capacités : références redirigées, ordre E des messages, promesses en pipeline ;
- un choix par l'exécutif, pour un groupe d'objets, entre trois modes : migrer (Emerald, ActOp), répliquer (Croquet) ou rester distant.

« Une seule image logique » est abandonnée : elle demanderait un GC réparti et une identité globale, sans lien avec la question de localité.

## Question

Un vat peut-il migrer d'un nœud à l'autre, automatiquement selon le trafic CapTP mesuré, sans qu'aucun pair ne perde une référence, ne voie un message dans le désordre ou une promesse brisée, et avec une baisse mesurée du trafic et de la latence ?

## Hypothèses

- **H1** : l'état d'un vat se copie par Wire et ses références lointaines se redirigent (renvoi depuis l'ancien emplacement, puis mise à jour des pairs).
- **H2** : la politique d'ActOp, appliquée au graphe des vats, réduit le trafic sur des charges localisées.
- **H3** : sous le réseau simulé (`MemNet`) et l'horloge virtuelle, les tests de cohérence sont déterministes.

## Critères d'un premier prototype

- Mesure de la localité des appels entre deux nœuds sur une charge (outil de traçage des capacités).
- Migration d'un vat avec mise à jour des références ; tests : ordre des messages, promesses en vol, moniteurs et liens.
- Baisse du trafic et de la latence mesurée sur une charge localisée, sans perte de cohérence.

## Risques

- Les promesses en vol et le pipelining pendant la migration (fenêtre de redirection).
- Coût élevé : la piste touche CapTP, les moniteurs, les superviseurs et les noms.

## Briques du projet

- Nœuds, CapTP, `FarRef`, promesses, moniteurs, liens, superviseurs, VM lancées à distance (`spawnWith:`) : `st/kernel/89-vatnode.st`, `docs/distribution.md`.
- Réseau simulé `MemNet` : `src/net.rs`.
- Wire et registre de données : `88-wire.st`, `82-datareg.st`.
- Traçage des capacités (`89-captrace.st`, `99-captracetool.st`) : mesure du graphe des appels.
- VM répliquées : `89-replica*.st`, `docs/croquet.md`.

## Sources

Statut : **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement).

- Jul, Levy, Hutchinson, Black, *Fine-Grained Mobility in the Emerald System*, ACM TOCS 6(1), 1988 [notice]
- Black, Hutchinson, Jul, Levy, *The Development of the Emerald Programming Language*, HOPL-III 2007, doi:10.1145/1238844.1238855 [notice]
- Decouchant, *Design of a Distributed Object Manager for the Smalltalk-80 System*, OOPSLA 1986, doi:10.1145/960112.28743 [notice]
- Bennett, *The Design and Implementation of Distributed Smalltalk*, OOPSLA 1987 [notice ; DOI variable selon les sources]
- Copeland, Maier, *Making Smalltalk a Database System*, SIGMOD 1984, doi:10.1145/602259.602300 [notice]
- Liskov et al., *Safe and Efficient Sharing of Persistent Objects in Thor*, SIGMOD 1996, doi:10.1145/233269.233346 [notice]
- Li, Hudak, *Memory Coherence in Shared Virtual Memory Systems*, ACM TOCS 7(4), 1989 [notice]
- Philippsen, Zenger, *JavaParty — Transparent Remote Objects in Java*, Concurrency: Practice and Experience 9(11), 1997 [notice]
- Bykov, Geller, Kliot, Larus, Pandya, Thelin, *Orleans: Cloud Computing for Everyone*, SoCC 2011, doi:10.1145/2038916.2038932 [notice ; année à confirmer] ; Bernstein et al., *Orleans: Distributed Virtual Actors for Programmability and Scalability*, MSR-TR-2014-41 [notice]
- Newell, Kliot, Menache, Gopalan, Akiyama, Silberstein, *Optimizing Distributed Actor Systems for Dynamic Interactive Services*, EuroSys 2016, doi:10.1145/2901318.2901343 [notice]
- Gordon, Jamshidi, Mahlke, Mao, Chen, *COMET: Code Offload by Migrating Execution Transparently*, OSDI 2012 [notice]
- Cuervo et al., *MAUI: Making Smartphones Last Longer with Code Offload*, MobiSys 2010, doi:10.1145/1814433.1814441 [notice]
- Chun, Ihm, Maniatis, Naik, Patti, *CloneCloud: Elastic Execution between Mobile Device and Cloud*, EuroSys 2011, doi:10.1145/1966445.1966473 [notice]
- Smith, Kay, Raab, Reed, *Croquet - A Collaboration System Architecture*, C5 2003 [notice ; une seconde recherche, pour la piste 3, ne l'a pas retrouvé : à confirmer]
- Miller, *Robust Composition*, thèse, Johns Hopkins, 2006. https://researchr.org/publication/RobustComposition [notice]
- Non vérifiés : Hydra, Akka cluster sharding, références sur la distribution d'Erlang.
