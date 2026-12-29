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
