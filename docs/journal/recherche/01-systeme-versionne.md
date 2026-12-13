# Piste 1 : système vivant versionné (branches et fusion d'images en marche)

Issue #95. Question initiale : brancher une image en marche et fusionner deux états vivants divergents (fusion à trois voies de graphes d'objets avec identité, état des applications compris), avec des règles de fusion par classe à la manière des CRDT.

## Travaux liés
1. Kaki, Priya, Sivaramakrishnan, Jagannathan, « Mergeable Replicated Data Types », OOPSLA 2019 (PACMPL 3, art. 154). DOI 10.1145/3360580. Fusion à trois voies dérivée d'une spécification relationnelle, types composables : le modèle le plus proche de « règles de fusion par classe ».
2. Farinier, Gazagnaire, Madhavapeddy, « Mergeable persistent data structures », JFLA 2015 (venue non revérifiée). https://hal.archives-ouvertes.fr/hal-01099136v2. Irmin : magasin persistant à la Git, opérateurs de fusion à trois voies par type.
3. Burckhardt, Baldassin, Leijen, « Concurrent Programming with Revisions and Isolation Types », OOPSLA 2010. DOI 10.1145/1869459.1869515. Révisions sur copies privées en copie à l'écriture, fusion déterministe selon le type d'isolation.
4. Kleppmann, Beresford, « A Conflict-Free Replicated JSON Datatype », IEEE TPDS 28(10), 2017. DOI 10.1109/TPDS.2017.2697382. CRDT générique pour des arbres, sans identité partagée ni cycles.
5. Kleppmann, Wiggins, van Hardenberg, McGranaghan, « Local-First Software », Onward! 2019. DOI 10.1145/3359591.3359737. Prolongé par Patchwork d'Ink & Switch (2024, carnet de laboratoire, non évalué par des pairs).
6. Westfechtel, « A formal approach to three-way merging of EMF models », IWMCP 2010 ; version étendue SoSyM 2012, DOI 10.1007/s10270-012-0279-3. Fusion à trois voies de graphes d'objets typés en ingénierie des modèles.
7. Squot (Squeak Object Tracker) et rapport technique HPI n° 121. https://github.com/j4yk/Squot. Versionnement d'objets Squeak arbitraires sous Git, identité préservée.
8. Steinert, Thamsen, Felgentreff, Hirschfeld, « Object Versioning to Support Recovery Needs… in Lively », SIGPLAN Notices 50(2), 2014. DOI 10.1145/2661088.2661093 (venue DLS 2014 non confirmée). Versions d'objets par proxys ; surcoût pas encore praticable.
9. Steinert, Cassou, Hirschfeld, « CoExist », DLS 2012. DOI 10.1145/2384577.2384591. États de développement précédents, pour le code.
10. GemStone/S, classes « Rc » (RcCounter, RcQueue…). Résolution de conflits par classe au commit dans une base d'objets Smalltalk transactionnelle : ancêtre industriel des règles par classe.

## Ce qu'ils laissent de côté
Aucun ne fusionne deux images **en marche**, avec un graphe arbitraire, cyclique et à identité, processus, contextes, interface et classes modifiées compris. Les MRDT, Irmin et les CRDT traitent des types isolés ; EMF des modèles statiques ; Squot et Epicea du code ou des objets sérialisés ; GemStone des transactions courtes sans branches longues.

## Verdict
**Nouvelle sur le périmètre, à reformuler.** Chaque brique existe ; manque la fusion sémantique d'états vivants complets avec identité et changement de schéma.

## Question reformulée
Étant donné deux descendants d'un snapshot adressé par contenu (#80), peut-on définir et évaluer une fusion à trois voies d'états vivants, fondée sur l'identité stable des objets et une politique déclarée par classe (MRDT/CRDT, sinon conflit explicite), qui garantit des invariants mesurables (convergence, aucune référence pendante, cohérence classe/instances après migration) ? Quelle fraction d'une image réelle demande une politique manuelle ?

## Risques
- Explosion des conflits sur les objets système (caches, processus, tables de méthodes, interface).
- Identité des objets créés des deux côtés.
- Fusion de classes en cours de migration.
- Invariants entre objets qu'aucune règle locale ne garantit.
- Pas de corpus de « divergences réelles » pour évaluer.
