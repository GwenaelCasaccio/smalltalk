# Piste 3 : politiques de VM par monde ou par vat, et leur composition (#119)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| *The Art of the Metaobject Protocol* (1991), Reflectivity et MetaLinks (*Programming* 2020) | Réflexion du comportement au niveau du langage. | Pas les politiques de la VM (GC, ordonnancement). |
| ContextL (DLS 2005), programmation orientée contexte (JOT 2008) | Couches activées dynamiquement, composées. | Comportement du programme, pas GC ni ordonnancement. |
| MMTk (ICSE 2004) | Collecteurs composables. | Choisis à la construction de la VM. |
| Soman, Krintz, Bacon (ISMM 2004) | Collecteur choisi par application pendant l'exécution. | Un seul à la fois, pour toute la VM. |
| Tas par processus d'Erlang (ISMM 2002), Pony MAC et ORCA (OOPSLA 2013, 2017), MVM (OOPSLA 2001) | Isolation par tâche ou par acteur. | La politique est la même partout. |
| Régions (Tofte, Talpin, 1997) | Durées de vie par région. | Statiques, pas une politique choisie à l'exécution. |
| Object spaces (Casaccio, Pollet, Denker, Ducasse, IWST 2009), amorçage de Pharo (SCP 2014), TruffleMATE | Espaces d'objets séparés ; adaptation de la VM par objet ou par contexte d'exécution (TruffleMATE). | Pas de composition de politiques. |
| Interactions d'aspects (AOSD 2004), traits (ECOOP 2003) | Détection des conflits de composition. | Sur le code d'application. |
| Isolats (JSR 121), mémoire à portée de RTSJ, GC des serveurs à requêtes | — | Non vérifiés. |

## Ce qui reste nouveau

Une politique par VM enfant est banale : mémoire à part, donc politique à part (MVM, Erlang). Dans ce projet, un conteneur est déjà une VM à part. Le seul point ouvert est la **composition dans un tas partagé** : des vats légers d'une même VM avec des barrières, un recyclage ou un ordonnancement différents. La difficulté est de détecter leurs interactions, comme des pointeurs entre domaines ou des invariants contradictoires.

## Verdict : fusionnée dans la piste 2

Une politique est un ensemble d'invariants du runtime, que le code spécialisé suppose. Composer deux politiques revient à réunir leurs ensembles ; un conflit est une contradiction entre ces ensembles. La question reformulée est l'hypothèse H3 de la [piste 2](piste-2-specialisation.md) : **deux politiques en conflit apparaissent-elles comme deux exigences contradictoires dans le registre des invariants ?**

Le ticket #119 est mené avec la piste 2. Son travail est le suivant :
- une politique par vat léger, dite en invariants (un vat qui interdit `become:`, par exemple) ;
- la détection d'une composition contradictoire ;
- la vérification que le coût est nul hors du vat.

## Sources

- Kiczales, des Rivières, Bobrow, *The Art of the Metaobject Protocol*, MIT Press 1991.
- Costanza, Hirschfeld, *Language Constructs for Context-oriented Programming* (ContextL), DLS 2005, doi:10.1145/1146841.1146842
- Hirschfeld, Costanza, Nierstrasz, *Context-oriented Programming*, JOT 2008. https://scg.unibe.ch/archive/papers/Hirs08aCOP-JOT.pdf
- Costiou, Aranega, Denker, *Sub-method, partial behavioral reflection with Reflectivity*, *Programming* 4(3), 2020. https://programming-journal.org/2020/4/5/
- Blackburn, Cheng, McKinley, *Oil and Water? High Performance Garbage Collection in Java with MMTk*, ICSE 2004, doi:10.1109/ICSE.2004.1317436
- Soman, Krintz, Bacon, *Dynamic Selection of Application-Specific Garbage Collectors*, ISMM 2004. https://sites.cs.ucsb.edu/~ckrintz/papers/p22-soman.pdf
- Johansson, Sagonas, Wilhelmsson, *Heap Architectures for Concurrent Languages using Message Passing*, ISMM 2002.
- Clebsch, Drossopoulou, *Fully Concurrent Garbage Collection of Actors on Many-Core Machines*, OOPSLA 2013. https://www.ponylang.io/media/papers/opsla237-clebsch.pdf
- Czajkowski, Daynès, *Multitasking without Compromise: a Virtual Machine Evolution* (MVM), OOPSLA 2001, doi:10.1145/504311.504292
- Tofte, Talpin, *Region-Based Memory Management*, Information and Computation 132(2), 1997.
- Casaccio, Pollet, Denker, Ducasse, *Object Spaces for Safe Image Surgery*, IWST 2009.
- Polito et al., *Bootstrapping Reflective Systems: The Case of Pharo*, SCP 2014. https://hal.archives-ouvertes.fr/hal-00903724
- Douence, Fradet, Südholt, *Composition, Reuse and Interaction Analysis of Stateful Aspects*, AOSD 2004. https://hal.archives-ouvertes.fr/inria-00000946
- Schärli, Ducasse, Nierstrasz, Black, *Traits: Composable Units of Behaviour*, ECOOP 2003, doi:10.1007/978-3-540-45070-2_12
- TruffleMATE : voir la [piste 2](piste-2-specialisation.md).
- Non vérifiées : isolats (JSR 121), mémoire à portée de RTSJ, GC des serveurs à requêtes.

## Réalisation (2026-12-15, avec la piste 2)

`RuntimePolicy` (`st/kernel/99-runtimeinvariants.st`) est une politique de VM dite en invariants. Chaque invariant y est soit exigé (`require:` : il doit tenir), soit laissé libre de tomber (`allow:` : un vat de mise au point peut le rompre). Elle se pose sur un vat (`RuntimePolicy for: aVat put:`, propriété du vat) ; `RuntimePolicy current` est celle du vat du processus actif.

- **Composition.** C'est l'union des exigences. `conflictsWith:` donne les invariants sur lesquels deux politiques se contredisent (exigé d'un côté, libre de l'autre), et `compose:` lève `RuntimePolicyConflict`. `unsatisfiable` donne les invariants exigés mais déjà rompus.
- **H3 de la piste 2, confirmée par construction.** Deux politiques en conflit sont deux exigences contradictoires sur le même invariant du registre, et c'est ainsi qu'elles sont détectées.
- **Isolation.** Un processus d'un vat dont la politique exige un invariant ne peut pas le rompre : `break:`, et donc l'écrivain (le profileur avec comptes), lève `RuntimePolicyViolation`, et le code reste spécialisé. Un invariant laissé libre se rompt.
- **Coût nul ailleurs.** La politique n'est lue qu'à la rupture, jamais sur un chemin chaud. Le code d'`activate!` est le même, octet pour octet, avec ou sans politique posée (test).

Le registre ne connaît pour l'instant que deux invariants, globaux au runtime. Une politique peut donc exiger ou refuser, mais pas donner à un vat **son propre** code spécialisé. Il faudrait pour cela des copies du code par vat ; c'est le cas d'une politique de GC par vat, comme l'arène libérée en bloc du prototype 3. Le cloisonnement qu'on a est celui des droits : qui peut faire tomber quoi.

Tests : `testPoliciesComposeOrConflict`, `testAPolicyRefusesABreakInItsVat`, `testAPolicyCostsNothingOnHotPaths` (`tests/sunit/runtimeinvariants.st`).
