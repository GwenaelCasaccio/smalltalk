# Piste 2 : exécution spéculative, chaque action dans un monde jetable (#96)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Worlds (ECOOP 2011) | Spéculation au niveau du langage, dans Smalltalk : un monde enfant, `commit` ou abandon. **Le plus proche.** | Seuls les effets passés par les mondes ; primitives, interface et entrées-sorties non couvertes. |
| Speculator (Nightingale, Chen, Flinn, SOSP 2005), xsyncfs (OSDI 2006) | Point de reprise du processus, exécution sur un résultat prédit ; toute sortie externe retenue jusqu'à confirmation. Définit quand un effet devient externe. | Grain du processus ; pas de différence d'objets ; pas de décision humaine. |
| TxOS (Porter et al., SOSP 2009) | Transactions sur les appels système (copies privées des objets du noyau) ; installation transactionnelle d'OpenSSH. | Rien sur le tas d'un langage ; une partie du réseau exclue. |
| STM de Haskell (Harris et al., PPoPP 2005) ; STM pour Smalltalk (Renggli, Nierstrasz, ICDL 2007) | E/S refusées par les types ; STM par réflexion. | Mémoire seulement ; concurrence, pas exploration ; pas de différence présentée. |
| Edit Transactions (*Programming* 2017) | Changements de code testés à part avant application (Squeak). | Surtout le code ; l'état n'est pas copié en entier. |
| Flashback (USENIX ATC 2004), SnowFlock (EuroSys 2009) | Processus fantômes pour revenir en arrière ; « VM fork » en copie à l'écriture en moins d'une seconde. | Débogage ou parallélisme ; ni différence ni validation. |
| Undo for Operators (Brown, Patterson, USENIX ATC 2003), Time Warp OS (SOSP 1987) | Rembobiner, réparer, rejouer ; un effet externe vu ne se reprend pas, il se compense (anti-messages). | Un service ou la simulation. |
| A fork() in the road (HotOS 2019) | Critique de `fork` et de la copie à l'écriture comme abstraction du système. | Argument pour copier au niveau de la VM. |
| Babylonian Programming (*Programming* 2019), Variolite (CHI 2017) | Exploration et variantes du code. | N'isolent pas l'état du système. |

## Ce qui est déjà couvert

- Spéculer dans un monde isolé puis valider ou jeter : Worlds, Speculator, TxOS, Flashback, Edit Transactions.
- Le traitement des effets externes est cartographié : tamponner (Speculator, xsyncfs), refuser (STM de Haskell), compenser (Time Warp, Undo for Operators).
- La copie d'une machine en copie à l'écriture (SnowFlock).

## Ce qui reste nouveau

La piste est **reformulée** : le principe est connu, la contribution est d'ingénierie, et elle sert de base aux pistes 1 et 5.
1. **Copie à l'écriture des pages d'un tas ramassé.** Un GC copiant ou une marque posée dans les en-têtes touche toutes les pages et annule le partage. Il faut un GC compatible avec la copie : le projet a déjà un ancien tas non mobile et un segment commun jamais marqué.
2. **Remonter d'une différence de pages à une différence d'objets** présentée à l'utilisateur (objets créés, slots changés, objets devenus inatteignables).
3. **Effets externes par capacités atténuées** données au monde spéculatif : une capacité qui tamponne, refuse ou simule, au lieu des types (Haskell) ou du noyau (TxOS).

Valider dans un parent qui a changé pendant la spéculation ramène à la fusion de la [piste 1](piste-95-systeme-versionne.md). Sans elle, la piste est Worlds implémenté par pages.

## Question

Peut-on exécuter un do-it, une migration ou une installation dans une copie du système dont le coût de création ne dépend pas de la taille du tas, présenter l'effet comme une différence d'objets exacte, et reproduire exactement cet effet dans l'hôte à la validation ?

## Hypothèses

- **H1** : la copie à l'écriture existante (`Memory::cow_copy`) reste en coût constant quand la source est l'hôte en marche, pas seulement un enfant garé.
- **H2** : le GC de la copie n'écrit que dans les pages qu'il doit écrire (eden, survivants, objets marqués) ; la marque de l'ancien tas peut se tenir hors des en-têtes ou rester rare.
- **H3** : la différence d'objets se calcule sur les pages écrites, sans parcourir tout le tas.
- **H4** : la validation par rejeu déterministe de l'action dans l'hôte (même entrée, même compte d'instructions) donne le même état que la copie, si l'hôte n'a pas bougé ; sinon on retombe sur la fusion.

## Critères d'un premier prototype

- Coût de création d'un monde spéculatif mesuré pour des tas de 16 Mo à 1 Go : constant à 10 % près.
- Différence d'objets exacte sur un corpus d'actions (oracle : parcours complet des deux tas).
- Validation qui reproduit l'effet observé (empreintes égales).
- Un effet externe (écriture de fichier, envoi réseau) pendant la spéculation est tamponné, refusé ou simulé selon la capacité donnée, sans fuite (tests de refus).

## Risques

- La copie à l'écriture n'existe que sous Linux natif ; la page web et WASI copient par zones.
- Les VM enfants et les vats en cours pendant la spéculation (copier un sous-arbre de VM).

## Briques du projet

- `Memory::cow_copy` (base `memfd`, pages écrites relevées par `/proc/self/pagemap`), `CodeBuf::fork` : `src/memory.rs`, `src/vm/children.rs` ([multicœur, étape 1](../multicoeur.md)).
- Segment commun du GC jamais marqué, ancien tas non mobile ([gc](../gc.md), `docs/memoire.md`).
- Mondes et conteneurs : `VmWorld`, `World cloneOf:size:`, budgets, `sealed:` : `st/kernel/88-vmworld.st`, `99-world.st`.
- Capacités atténuées et doubles : `Fs useCapability: (Capability system attenuateTo: #output) during: […]`, `Fs useCapability: monDouble during: […]` (`docs/explicite.md`) ; ports par processus (`82-ports.st`).
- Différences de code (`93-modeldiff.st`) ; rien encore pour les différences d'objets.

## Sources

Statut : **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement).

- Warth, Ohshima, Kaehler, Kay, *Worlds: Controlling the Scope of Side Effects*, ECOOP 2011, doi:10.1007/978-3-642-22655-7_9 [notice]
- Nightingale, Chen, Flinn, *Speculative Execution in a Distributed File System*, SOSP 2005 (version TOCS 24(4)) [notice]
- Nightingale, Veeraraghavan, Chen, Flinn, *Rethink the Sync*, OSDI 2006. https://www.usenix.org/legacy/events/osdi06/tech/nightingale.html [notice]
- Porter, Hofmann, Rossbach, Benn, Witchel, *Operating System Transactions*, SOSP 2009. https://www.cs.utexas.edu/users/witchel/pubs/porter09sosp-txos.pdf [notice]
- Harris, Marlow, Peyton Jones, Herlihy, *Composable Memory Transactions*, PPoPP 2005 [notice ; traitement des E/S vu par des notes de cours]
- Renggli, Nierstrasz, *Transactional Memory for Smalltalk*, ICDL 2007, doi:10.1145/1352678.1352692 [notice]
- Mattis, Rein, Hirschfeld, *Edit Transactions: Dynamically Scoped Change Sets for Controlled Updates in Live Programming*, *Programming* 1(2), 2017. https://programming-journal.org/2017/1/13/ [notice]
- Srinivasan, Kandula, Andrews, Zhou, *Flashback: A Lightweight Extension for Rollback and Deterministic Replay*, USENIX ATC 2004 [notice]
- Lagar-Cavilla et al., *SnowFlock: Rapid Virtual Machine Cloning for Cloud Computing*, EuroSys 2009. https://www.cs.toronto.edu/~brudno/snowflock_eurosys.pdf [notice]
- Brown, Patterson, *Undo for Operators: Building an Undoable E-mail Store*, USENIX ATC 2003 [notice]
- Jefferson et al., *Distributed Simulation and the Time Warp Operating System*, SOSP 1987, doi:10.1145/37499.37508 [notice]
- Baumann, Appavoo, Krieger, Roscoe, *A fork() in the road*, HotOS 2019 [notice]
- Rauch, Rein, Ramson, Lincke, Hirschfeld, *Babylonian-style Programming*, *Programming* 3(3), 2019, doi:10.22152/programming-journal.org/2019/3/9 [notice]
- Kery, Horvath, Myers, *Variolite*, CHI 2017, doi:10.1145/3025453.3025626 [notice]
- Non vérifiés : Kanon ; SimulationStudio (Squeak, liste de diffusion, pas d'article).
