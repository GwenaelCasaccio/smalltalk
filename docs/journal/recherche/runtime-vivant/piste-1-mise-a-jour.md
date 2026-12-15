# Piste 1 : mise à jour à chaud du runtime, validée par rejeu déterministe (#117)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Ginseng (PLDI 2006), Kitsune (OOPSLA 2012), Rubah (OOPSLA 2014), Jvolve (PLDI 2009), DCE VM (PPPJ 2010) | Mise à jour du code d'une **application** et transformation de son état. Jvolve se sert du GC et des points sûrs de la VM. | La VM elle-même (GC, contextes, ordonnanceur) reste figée ; rien n'est validé avant la bascule. |
| Erlang, chargement à chaud | Deux versions d'un module (`current`, `old`), purge de l'ancienne. | Seulement le code des modules : jamais BEAM ni son GC. |
| Ksplice (EuroSys 2009), livepatch Linux, Proteos (ASPLOS 2013) | Mise à jour du noyau ou de l'OS. Proteos ajoute la quiescence et le transfert d'état transactionnel. | Ksplice ne traite pas les changements de sens des structures persistantes. Pas de rejeu de validation. |
| Mx (ICSE 2013), Tachyon (USENIX Security 2012), Mvedsua (ASPLOS 2019) | Ancienne et nouvelle version exécutées ensemble ; sorties comparées ; retour en arrière à la divergence. **Le plus proche de la validation voulue.** | Visent des applications (Redis, vsftpd) et comparent les appels système. Les écarts admis se déclarent dans un DSL, faute de déterminisme. |
| Printezis (JVM'01), Soman, Krintz, Bacon (ISMM 2004) | Changement de collecteur pendant l'exécution. | Collecteurs fixés d'avance et compilés dans la VM : un choix, pas une mise à jour de code. Pas de validation. |
| Klein (Ungar, Spitz, Ausch, OOPSLA/Onward! 2005) | VM de Self en Self, métacirculaire, mise à jour incrémentale, débogage à distance. | Pas de GC auto-hébergé ; inachevé. |
| Squeak (OOPSLA 1997), Cog (VMIL 2011) | VM écrite en Smalltalk et simulée. | Traduite en C hors ligne : le simulateur sert à développer la VM, pas à mettre à jour une VM en service. |
| Pinocchio (OOPSLA 2010) | Interpréteurs de première classe, sous-classés. | Interpréteur d'arbre ; ni GC ni JIT. |
| Bee/LMR (Pimás, Marr, Garbervetsky, *Programming* 8(2), 2024) | Runtime Smalltalk métacirculaire et vivant : GC réglé, recompilations du JIT évitées, optimisations ajoutées pendant l'exécution. **Le plus proche du geste.** | D'après le résumé : pas de validation avant bascule, pas de transfert d'état versionné, pas de rejeu déterministe. |
| JMVX (OOPSLA 2024) | Exécution multi-versions et rejeu pour les langages à GC ; les collectes y font diverger des variantes à tort. | Non lu en entier. |

## Ce qui reste nouveau

Le runtime modifiable en marche existe (Klein, Bee/LMR). La contribution est la combinaison suivante :
- remplacer un service du runtime (GC, cache des méthodes, format des contextes, ordonnanceur) comme une unité Lisp ordinaire ;
- transférer son état interne ;
- **valider avant la bascule** par un rejeu exact dans une VM enfant : même flot d'entrées, mêmes sorties, mêmes comptes d'instructions là où ils ne doivent pas changer, invariants du tas.

Avec Mvedsua ou Mx, l'égalité est approchée et les écarts admis se déclarent dans un DSL. Ici le déterminisme (horloge virtuelle, instructions comptées) la rend stricte. Seules les grandeurs que le changement a le droit de modifier sont déclarées, par service (instructions du GC, `gc-moves`…).

## Question

Un changement d'un service du runtime, appliqué pendant l'exécution avec transfert de son état, peut-il être validé **avant la bascule** par un rejeu déterministe dans une VM enfant, avec un critère d'égalité strict et sans annoter les écarts ?

## Hypothèses

- **H1** : le rejeu détecte un changement défectueux du runtime (mutation volontaire : barrière omise, racine oubliée, mauvais transfert de cache) avant la bascule.
- **H2** : aucun faux positif sur les changements corrects, une fois déclarées par service les grandeurs qu'ils peuvent changer.
- **H3** : la pause de bascule dépend de la taille de l'état transféré, pas de celle du tas.

## Critères

- Bascule à chaud sans perte d'état sur au moins deux composants, dont un avec transfert d'état.
- Mutation volontaire détectée.
- Durée du rejeu et pause de bascule mesurées.
- L'ancienne version ne s'arrête jamais, refus compris (lien avec la [piste 4](piste-4-tour.md)).

## Sources

- Neamtiu, Hicks, Stoyle, Oriol, *Practical Dynamic Software Updating for C*, PLDI 2006. https://www.cs.umd.edu/~mwh/papers/neamtiu06dsu.html
- Hayden, Smith, Denchev, Hicks, Foster, *Kitsune*, OOPSLA 2012, doi:10.1145/2384616.2384635
- Pina, Veiga, Hicks, *Rubah*, OOPSLA 2014, doi:10.1145/2660193.2660220
- Subramanian, Hicks, McKinley, *Dynamic Software Updates: A VM-Centric Approach* (Jvolve), PLDI 2009. https://www.cs.umd.edu/~mwh/papers/jvolve.pdf
- Würthinger, Wimmer, Stadler, *Dynamic Code Evolution for Java*, PPPJ 2010, doi:10.1145/1852761.1852764
- Arnold, Kaashoek, *Ksplice*, EuroSys 2009. https://pdos.csail.mit.edu/papers/ksplice:eurosys.pdf
- Documentation du livepatch Linux. https://docs.kernel.org/next/livepatch/livepatch.html
- Giuffrida, Kuijsten, Tanenbaum, *Safe and Automatic Live Update for Operating Systems*, ASPLOS 2013. https://download.vusec.net/papers/asplos-2013.pdf
- Hosek, Cadar, *Safe Software Updates via Multi-version Execution*, ICSE 2013. https://srg.doc.ic.ac.uk/publications/13-mx-icse.html
- Maurer, Brumley, *Tachyon*, USENIX Security 2012. https://www.usenix.org/conference/usenixsecurity12/technical-sessions/presentation/maurer
- Pina, Andronidis, Hicks, Cadar, *Mvedsua*, ASPLOS 2019, doi:10.1145/3297858.3304063
- Erlang Reference Manual, *Compilation and Code Loading*. https://www.erlang.org/docs/23/reference_manual/code_loading.html
- Printezis, *Hot-Swapping between a Mark&Sweep and a Mark&Compact GC*, JVM'01. https://static.usenix.org/events/jvm01/full_papers/printezis/printezis.pdf
- Soman, Krintz, Bacon, *Dynamic Selection of Application-Specific Garbage Collectors*, ISMM 2004. https://sites.cs.ucsb.edu/~ckrintz/papers/p22-soman.pdf
- Ungar, Spitz, Ausch, *Constructing a Metacircular VM in an Exploratory Programming Environment* (Klein), OOPSLA/Onward! 2005, doi:10.1145/1094855.1094865
- Ingalls et al., *Back to the Future: The Story of Squeak*, OOPSLA 1997, doi:10.1145/263698.263754
- Miranda, *The Cog Smalltalk VM*, VMIL 2011. https://lab-design.github.io/vmil/2011/papers/p03-miranda.pdf
- Verwaest, Bruni, Gurtner, Lienhard, Nierstrasz, *Pinocchio*, OOPSLA 2010, doi:10.1145/1869459.1869522
- Pimás, Marr, Garbervetsky, *Live Objects All The Way Down*, *Programming* 8(2), 2024. https://arxiv.org/abs/2312.16973
