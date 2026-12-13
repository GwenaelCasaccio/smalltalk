# Piste 7 : disposition des objets réorganisée selon l'usage

Issue #101. Question initiale : réorganiser dynamiquement et de façon transparente la disposition des objets (champs chauds et froids, passage d'un tableau d'objets à des tableaux par champ), compatible avec la réflexion.

## Travaux liés
1. Chilimbi, Davidson, Larus, « Cache-Conscious Structure Definition », PLDI 1999. DOI 10.1145/301618.301635. Séparation chaud/froid et réordonnancement des champs guidés par le profil, hors ligne.
2. Kistler, Franz, « Automated Data-Member Layout of Heap Objects to Improve Memory-Hierarchy Performance », TOPLAS 22(3), 2000. DOI 10.1145/353926.353937. Le rapport de 1999 décrit une variante dynamique qui convertit les objets vivants (Oberon) : le précédent le plus proche.
3. Huang, Blackburn, McKinley et al., « The Garbage Collection Advantage: Improving Program Locality », OOPSLA 2004. Le GC copieur regroupe les objets selon les champs chauds (entre objets, pas les champs eux-mêmes).
4. Wimmer, Mössenböck, « Automatic Feedback-Directed Object Inlining in the Java HotSpot VM », VEE 2007, et « Automatic Array Inlining in Java Virtual Machines », CGO 2008. Fusion d'objets guidée par le profil, réversible.
5. Bolz, Diekmann, Tratt, « Storage Strategies for Collections in Dynamically Typed Languages », OOPSLA 2013, DOI 10.1145/2509136.2509531 ; Pape, Felgentreff, Hirschfeld, Gulenko, Bolz, « Language-independent Storage Strategies for Tracing-JIT-based Virtual Machines », DLS 2015 (appliqué à RSqueak).
6. Wöß, Wirth, Bonetta, Seaton, Humer, Mössenböck, « An Object Storage Model for the Truffle Language Implementation Framework », PPPJ 2014. DOI 10.1145/2647508.2647517.
7. Mattis, Henning, Rein, Hirschfeld, Appeltauer, « Columnar Objects: Improving the Performance of Analytical Applications », Onward! 2015. DOI 10.1145/2814228.2814230. Collections stockées en colonnes dans un runtime dynamique.
8. Kloibhofer, Makor, Leopoldseder, Bonetta, Stadler, Mössenböck, « Automatically Transforming Arrays to Columnar Storage at Run Time », MPLR 2022, DOI 10.1145/3546918.3560805 ; « Control Flow Duplication for Columnar Arrays in a Dynamic Compiler », Programming 7(3), 2023. Transformation automatique en colonnes dans GraalJS (jusqu'à 10x sur TPC-H).
9. De Wael, Marr, De Koster, Sartor, De Meuter, « Just-in-Time Data Structures », Onward! 2015. DOI 10.1145/2814228.2814231. Changement de représentation guidé par des règles d'expert.
10. Industriel : V8 « slack tracking » ; brevet IBM US10747515 « Fields hotness based object splitting » (J9, non évalué par des pairs).

## Ce qu'ils laissent de côté
- La **compatibilité réflexive complète** n'est traitée nulle part : `become:`, `instVarAt:`, changement de forme avec migration des instances, débogueur qui montre la vue logique.
- L'identité d'un élément devenu colonne, extrait puis aliasé, n'est pas résolue de façon générale.
- Rien ne combine chaud/froid, colonnes et changement de forme à chaud, ni ne relie ces transformations à un modèle de cache par microarchitecture.

## Verdict
**À reformuler, partiellement couverte.** Le mécanisme est connu (1999, 2015, 2022). Reste la **transparence sous réflexion forte** ; Smalltalk sait déjà migrer les instances, ce qui en fait à la fois un atout et le terrain le plus exigeant.

## Question reformulée
Comment rendre des représentations physiques multiples (chaud/froid, colonnes) sémantiquement invisibles dans un langage à réflexion totale (identité, `become:`, `instVarAt:`, migration de classe, débogage), et quel est leur coût net (barrières, désoptimisations, matérialisations), prédit par un modèle de cache (low-lang) et mesuré ?

## Risques
- Matérialisation à chaque accès réflexif ou fuite d'identité, qui peut annuler les gains.
- Oscillation des transformations selon les phases : il faut de l'hystérésis.
- Coût des barrières de profilage en régime permanent.
- Gains limités aux charges analytiques ; le code objet typique en profite peu.
- Complexité dans un GC et un JIT déjà spéculatifs.
