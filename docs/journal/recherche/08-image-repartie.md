# Piste 8 : image répartie sur plusieurs machines

Issue #102. Question initiale : une seule image logique dont les objets vivent sur plusieurs nœuds et migrent selon la localité mesurée, avec des références-capacités et la réplication à la Croquet pour les objets partagés en lecture.

## Travaux liés
1. Jul, Levy, Hutchinson, Black, « Fine-Grained Mobility in the Emerald System », ACM TOCS 6(1), 1988. Mobilité fine dans un espace de noms global ; placement écrit par le programmeur.
2. Bennett, « The Design and Implementation of Distributed Smalltalk », OOPSLA 1987. DOI 10.1145/38807.38836. Images coopérantes par mandataires distants.
3. Schelvis, Bledoeg, « The Implementation of a Distributed Smalltalk », ECOOP 1988, LNCS 322. DOI 10.1007/3-540-45910-3_13. Transparence de distribution au niveau de l'image : le précédent le plus direct.
4. Hunt, Scott, « The Coign Automatic Distributed Partitioning System », OSDI 1999. Placement par profil des communications (coupe minimale), statique.
5. Newell, Kliot, Menache, Gopalan, Akiyama, Silberstein, « Optimizing Distributed Actor Systems for Dynamic Interactive Services » (ActOp), EuroSys 2016. DOI 10.1145/2901318.2901343. Migration automatique à l'exécution des acteurs qui communiquent beaucoup (Orleans) : le cœur de la piste est publié.
6. Bernstein, Bykov, Geller, Kliot, Thelin, « Orleans: Distributed Virtual Actors for Programmability and Scalability », MSR-TR-2014-41. « Activation Repartitioning » livré dans Orleans 8.2+ (vérifié par extraits seulement).
7. Sang, Roman, Eugster, Lu, Ravi, Petri, « PLASMA: Programmable Elasticity for Stateful Cloud Computing Applications », EuroSys 2020. DOI 10.1145/3342195.3387553.
8. Smith, Kay, Raab, Reed, « Croquet – A Collaboration System Architecture », C5 2003. Calcul répliqué déterministe ; successeur Croquet OS / Multisynq. Tout est répliqué, rien n'est partitionné.
9. Miller, *Robust Composition*, thèse, Johns Hopkins, 2006. E, vats, CapTP.
10. Lemmer-Webber, Farmer, « The Heart of Spritely: Distributed Objects and Capability Security » (livre blanc, Spritely Institute). Goblins, OCapN/CapTP ; les objets ne migrent pas.
11. Van Cutsem et al., « AmbientTalk », SCCC 2007. DOI 10.1109/SCCC.2007.4.
12. Li, Hudak, « Memory Coherence in Shared Virtual Memory Systems » (Ivy), TOCS 1989 ; Van Steen, Homburg, Tanenbaum, « Globe », IEEE Concurrency 1999, DOI 10.1109/4434.749137.
13. Butterworth, Otis, Stein, « The GemStone Object Database Management System », CACM 34(10), 1991. DOI 10.1145/125223.125254.
14. Contexte récent : Ray (Moritz et al., OSDI 2018) ; Hydro (Cheung, Crooks, Hellerstein, Milano, CIDR 2021).

Non vérifiés (non cités) : Amber, Orca, HP Distributed Smalltalk, TreadMarks, Voyager, Aglets, Akka Cluster Sharding, Lasp, Unison, Newspeak.

## Ce qu'ils laissent de côté
- La migration par profil (Coign, ActOp, Orleans, PLASMA) travaille sur des acteurs à gros grain dans un cluster de confiance, sans graphe d'objets fin, identité, `become:` ni réflexion.
- La lignée object-capability (E, Goblins, AmbientTalk) a des références sûres mais un placement fixe : un objet qui change de machine change de domaine de confiance, ce que CapTP ne modélise pas.
- Emerald et les Distributed Smalltalk : mobilité sans profil ni sécurité. Croquet : tout répliqué.
- Aucun système ne choisit automatiquement, par objet, entre répliquer, migrer et rester distant.

## Verdict
**À reformuler.** Chaque brique est publiée, parfois depuis plus de 35 ans. Serait nouveau : (1) le choix automatique du régime par objet ou grappe d'objets selon le profil lecture/écriture ; (2) une migration qui ne fait jamais sortir d'autorité de son domaine de confiance ; (3) le tout dans une VM réflexive où identité, `become:` et références faibles survivent.

## Question reformulée
Comment une VM à objets peut-elle placer automatiquement chaque objet, d'après le profil mesuré, dans l'un des trois régimes (réplique déterministe, propriétaire migrant, référence distante), en garantissant que le placement ne transfère jamais d'autorité hors des domaines autorisés ? Quel coût, en latence et en sûreté, face au placement fixe par vats (E, Goblins) et à la migration non sécurisée (ActOp, Orleans) ? Évaluation sur le réseau simulé du projet, avec des traces reproductibles.

## Risques
- Ampleur : pannes partielles et GC distribué ont fait buter les systèmes des années 1980-1990 ; la transparence contredit l'approche à la Erlang (pannes explicites).
- Granularité : il faudra des grappes d'objets, et l'apport risque de se réduire à ActOp.
- Frontière stricte entre objets répliqués et objets migrants mutables.
- Oscillation du placement.
- Pas de charge de référence pour des images distribuées.

**Objectif à moyen terme**, pas un premier jalon.
