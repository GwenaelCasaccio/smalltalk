# Piste 3 : débogage omniscient du système entier grâce au déterminisme

Issue #97. Question initiale : n'enregistrer que les entrées, rejouer n'importe quel instant, remonter le temps et interroger le passé, pour tout le système vivant, interface comprise.

## Travaux liés
1. O'Callahan et al., « Engineering Record and Replay for Deployability » (rr), USENIX ATC 2017. Enregistrement et rejeu en espace utilisateur, exécution inverse, un seul thread à la fois. Pernosco (produit) en tire une base de tous les états, interrogeable.
2. Bhansali et al., « Framework for Instruction-level Tracing and Analysis of Program Executions » (Nirvana/iDNA, ancêtre du TTD de Microsoft), VEE 2006. DOI 10.1145/1134760.1220164.
3. Dunlap et al., « ReVirt », OSDI 2002 ; King, Dunlap, Chen, « Debugging Operating Systems with Time-Traveling Virtual Machines », USENIX ATC 2005. Rejeu de machine entière, « dernière modification d'une variable ».
4. Lienhard, Gîrba, Nierstrasz, « Practical Object-Oriented Back-in-Time Debugging », ECOOP 2008. DOI 10.1007/978-3-540-70592-5_25. Historique dans la VM Smalltalk, ramasse-miettes de l'historique.
5. Pothier, Tanter, « Summarized Trace Indexing and Querying for Scalable Back-in-Time Debugging », ECOOP 2011. DOI 10.1007/978-3-642-22655-7_26. Index résumé par blocs puis rejeu déterministe partiel : très proche de « entrées seules + rejeu ».
6. Khoo, Foster, Hicks, « Expositor: Scriptable Time-Travel Debugging with First-Class Traces », ICSE 2013. Requêtes sur des traces de première classe (sur UndoDB).
7. Ko, Myers, « Debugging Reinvented » (Whyline), ICSE 2008. DOI 10.1145/1368088.1368130. Questions « pourquoi / pourquoi pas ».
8. Willembrinck, Costiou, Etien, Ducasse, « Time-Traveling Debugging Queries », QRS 2021 (https://hal.archives-ouvertes.fr/hal-03463047v1) ; thèse Willembrinck, Lille 2023 ; SeekerOC (CEUR-WS Vol-3325). **Seeker**, le débogueur à remontée du temps de Pharo.
9. Thiede, Taeumel, Hirschfeld, « Object-centric Time-Travel Debugging », ‹Programming› 2023 Companion, et « Time-Awareness in Object Exploration Tools », Onward! 2023. TraceDebugger pour Squeak.
10. Barr, Marron, Maurer, Moseley, Seth, « Time-Travel Debugging for JavaScript/Node.js » (Jardis), FSE 2016, DOI 10.1145/2950290.2983933 ; Vilk et al., « McFly: Time-Travel Debugging for the Web », arXiv 1810.11865 (seul Vilk confirmé comme auteur) : JS et état visuel synchronisés.
11. Döderlein, Khelladi, Acher, Combemale, « SpaceTime Programming », PLNL 2025 et arXiv 2603.18735 (2026). États et variantes de code, en Python.

Non vérifiés : le débogueur à remontée du temps d'Elm (2014), la documentation d'UndoDB.

## Ce qu'ils laissent de côté
rr, TTD et TTVM couvrent tout le système mais ne voient que des octets et des registres. Les débogueurs Smalltalk (Lienhard, Seeker, TraceDebugger) instrumentent un programme ou un test, pas l'image entière, et tracent au lieu de rejouer. McFly couvre l'interface d'une page web. Aucun ne propose des requêtes temporelles **au niveau objet** sur un système vivant complet en n'enregistrant que les entrées.

## Verdict
**À reformuler.** Le mécanisme (enregistrement et rejeu, index puis rejeu partiel) est couvert. La contribution défendable est la combinaison : déterminisme de la VM (sans instrumentation), sémantique objet, système entier interface comprise.

## Question reformulée
Avec une VM déterministe qui n'enregistre que les entrées externes, des points de reprise en snapshots adressés par contenu et un rejeu à la demande, peut-on répondre à des requêtes temporelles au niveau objet (« dernière écriture qui a rendu ce slot nil », avec sa provenance) sur l'image entière, pour un journal négligeable et une latence interactive ? Comparaison avec le traçage (Seeker, TraceDebugger) et avec rr/Pernosco.

## Risques
- Latence des requêtes « quand X ? » (rejeu ou index, dichotomie sur les snapshots).
- Rejeu exact malgré l'évolution du code de la VM et de l'image (version du rejeu).
- Entrées non déterministes cachées (FFI, horloge, fils natifs).
- Concurrence des équipes de Lille et du HPI, très actives.
