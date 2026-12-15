# Piste 2 : spécialisation du runtime selon les invariants de l'image (#118)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Self : maps (OOPSLA 1989), désoptimisation dynamique (PLDI 1992) | Spéculation puis retour en arrière. | Sur le code de l'utilisateur. |
| HotSpot server compiler (JVM'01) | Inlining sur l'analyse de la hiérarchie des classes, désoptimisation. | Les dépendances sont à vérifier dans le texte (seul le résumé a été lu). |
| Truffle/Graal (Onward! 2013, PLDI 2017), `Assumption` | Hypothèse valide jusqu'à son invalidation, qui désoptimise le code compilé. | Hypothèses éparpillées dans les nœuds, sans registre global à interroger ; pour le langage invité, pas pour le GC ni la barrière de l'hôte. |
| PyPy (ICOOOLPS 2011), champs quasi immuables | Retour de l'exécution dans le JIT à traces. | Mêmes limites. |
| Sista (ManLang 2017) | Optimiseur en Smalltalk, code optimisé dans l'image. | Spécialise les méthodes, pas les services de la VM. |
| Druid (*Programming* 2025) | Frontal d'un JIT de base produit depuis l'interpréteur. | En amont, sans spéculation. |
| Vechev, Bacon (ISMM 2004) ; Yang, Blackburn, Frampton, Hosking (ISMM 2012) | Suppression **statique** des barrières redondantes. La barrière d'écriture coûte 0,9 % en moyenne. | Pas de suppression spéculative sur un fait global ; et le gain à attendre est faible. |
| TruffleMATE (DLS 2016, TSE 2018), *Zero-overhead metaprogramming* (PLDI 2015) | VM entièrement réflexive : les opérations de la VM se redéfinissent par un protocole de métaobjets, à coût presque nul quand on ne s'en sert pas, par spécialisation et invalidation. **Le plus proche.** | Pas de registre des invariants du runtime ; le GC de la JVM hôte reste hors de portée. |
| Journal de spéculation de Graal, dépendances de champs de V8 | — | Non vérifiées. |

## Ce qui reste nouveau

Spéculer et désoptimiser du code de runtime est connu (TruffleMATE, Truffle). Il reste :
- **un registre unique et interrogeable** des invariants du runtime, chacun avec le code qui en dépend (« pourquoi cette fonction a-t-elle été recompilée ? »). Exemples d'invariants : aucun objet transféré vivant, aucune redéfinition de `doesNotUnderstand:`, aucun vat léger, pas de marquage en cours ;
- son application à des services déjà bon marché : barrière d'écriture, allocation, recyclage des contextes, recherche des méthodes ;
- la désoptimisation par recompilation de fonctions Lisp du runtime, avec le même service des unités que le reste.

## Question reformulée

Un registre unique d'invariants du runtime, chacun avec le code qui en dépend et recompilé quand il tombe, rend-il la spécialisation du runtime **sûre et mesurable** ? Combien gagne-t-on sur des services déjà bon marché ? ISMM 2012 prédit peu pour la barrière : c'est la première mesure.

## Hypothèses

- **H1** : la plupart des branches lentes de ces services dépendent d'un petit nombre de faits globaux, souvent vrais.
- **H2** : leur suppression spéculative fait gagner au moins 5 % d'instructions sur les bancs concernés. Elle peut être réfutée : c'est un résultat.
- **H3** : deux politiques de vats en conflit apparaissent comme deux exigences contradictoires dans le registre ([piste 3](piste-3-politiques.md)).

## Critères

- Instructions par unité avant et après (`bench/check.sh`, `bench/interp.sh`).
- Nombre d'invalidations et coût de chacune.
- Aucune « barrière manquante » sous `ST_GC_VERIFY=1` ni sous les variantes du GC et du JIT.
- Tests qui cassent chaque invariant en cours d'exécution.

## Sources

- Chambers, Ungar, Lee, *An Efficient Implementation of SELF*, OOPSLA 1989. https://courses.cs.washington.edu/courses/cse501/15sp/papers/chambers.pdf
- Hölzle, Chambers, Ungar, *Debugging Optimized Code with Dynamic Deoptimization*, PLDI 1992. https://bibliography.selflanguage.org/dynamic-deoptimization.html
- Paleczny, Vick, Click, *The Java HotSpot Server Compiler*, JVM'01. https://usenix.org/event/jvm01/full_papers/paleczny/paleczny.pdf
- Würthinger et al., *One VM to Rule Them All*, Onward! 2013. https://lafo.ssw.uni-linz.ac.at/pub/papers/2013_Onward_OneVMToRuleThemAll.pdf
- Würthinger et al., *Practical Partial Evaluation for High-Performance Dynamic Language Runtimes*, PLDI 2017, doi:10.1145/3062341.3062381
- Javadoc Truffle, `Assumption`. https://javadoc.io/static/org.graalvm.truffle/truffle-api/21.2.0/com/oracle/truffle/api/Assumption.html
- Bolz et al., *Runtime Feedback in a Meta-Tracing JIT*, ICOOOLPS 2011 ; champs quasi immuables (commit PyPy). https://mail.python.org/pipermail/pypy-commit/2011-April/049010.html
- Béra, Miranda, Felgentreff, Denker, Ducasse, *Sista*, ManLang 2017. https://hal-imt.archives-ouvertes.fr/PHARO/hal-01596321v1
- Palumbo, Polito, Ducasse, Tesone, *Meta-compilation of Baseline JIT Compilers with Druid*, *Programming* 2025. https://programming-journal.org/2025/10/9/
- Vechev, Bacon, *Write Barrier Elision for Concurrent GC*, ISMM 2004. https://eth-sri.github.io/publications/vechev2004write
- Yang, Blackburn, Frampton, Hosking, *Barriers Reconsidered, Friendlier Still!*, ISMM 2012, doi:10.1145/2258996.2259004
- Chari, Garbervetsky, Marr, *Building Efficient and Highly Run-Time Adaptable VMs*, DLS 2016, doi:10.1145/2989225.2989234
- Chari, Garbervetsky, Marr, Ducasse, *Fully Reflective Execution Environments*, TSE 2018, doi:10.1109/TSE.2018.2812715
- Marr, Seaton, Ducasse, *Zero-Overhead Metaprogramming*, PLDI 2015, doi:10.1145/2737924.2737963
- Non vérifiées : journal de spéculation de Graal, dépendances de représentation des champs de V8.
