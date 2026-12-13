# Piste 6 : VM consciente des processeurs hybrides

Issue #100. Question initiale : sur les processeurs hybrides (P-cores et E-cores), produire des variantes de code JIT par type de cœur et placer les processus et les vats selon leur profil.

## Travaux liés
1. Cao, Blackburn, Gao, McKinley, « The Yin and Yang of Power and Performance for Asymmetric Hardware and Managed Software », ISCA 2012. DOI 10.1145/2366231.2337185. Les services de la VM (GC, JIT, profilage) conviennent aux petits cœurs.
2. Akram, Sartor, Van Craeynest, Heirman, Eeckhout, « Boosting the Priority of Garbage: Scheduling Collection on Heterogeneous Multicore Processors », ACM TACO 2016. DOI 10.1145/2875424. Signaux de criticité du GC vers l'ordonnanceur.
3. Shimchenko, Österlund, Wrigstad, « Scheduling Garbage Collection for Energy Efficiency on Asymmetric Multicore Processors », Programming 8, 2024. DOI 10.22152/programming-journal.org/2024/8/10. ZGC sur E-cores : environ 3 % d'énergie en moins sans perte de latence.
4. Van Craeynest, Jaleel, Eeckhout, Narvaez, Emer, « Scheduling Heterogeneous Multi-Cores through Performance Impact Estimation (PIE) », ISCA 2012. DOI 10.1109/ISCA.2012.6237019.
5. Saez, Prieto-Matias, « Evaluation of the Intel Thread Director Technology on an Alder Lake Processor », APSys 2022. DOI 10.1145/3546591.3547532.
6. Documentation du noyau Linux, « Energy Aware Scheduling ». https://docs.kernel.org/scheduler/sched-energy.html. Pas d'API applicative fine.
7. Park, Kwon, Park, Jeon, « Microarchitecture-Aware Code Generation for Deep Learning on Single-ISA Heterogeneous Multi-Core Mobile Processors », IEEE Access 7, 2019. DOI 10.1109/ACCESS.2019.2910559. Multiversion statique par type de cœur dans LLVM (+11 à +18 %).
8. Venkat, Tullsen, « Harnessing ISA Diversity », ISCA 2014. DOI 10.1109/ISCA.2014.6853218. Migration entre cœurs d'ISA différentes ; prolongements ASPLOS 2012 et HPCA 2019.

Non vérifiés (non cités) : la documentation du function multiversioning de GCC, Kumar et al. 2003.

## Ce qu'ils laissent de côté
- Aucun JIT de VM managée ne maintient en ligne des variantes de code par microarchitecture dans une même ISA.
- Les travaux sur les runtimes portent sur les services de la VM (GC, JIT), pas sur le placement des fils applicatifs selon le profil du JIT, ni sur des unités comme les vats.
- La cohérence entre variante de code et cœur courant, quand l'OS migre le fil, n'est pas traitée.

## Verdict
**À reformuler, gain incertain.** Le placement est bien couvert (matériel, OS, GC). Les variantes par cœur dans une même ISA promettent probablement peu (les cœurs partagent l'ISA ; seuls largeur, ports, latences et tampons diffèrent).

## Question reformulée
Un runtime managé peut-il exploiter la connaissance du JIT (profil des boucles, modèle de performance par cœur tiré du simulateur de low-lang) pour indiquer à l'OS, ou décider lui-même, le placement des vats plus finement que Thread Director ou EAS, et ne spécialiser le code par type de cœur que là où un modèle prédit un gain significatif ? Livrable central : des contrats de performance par type de cœur appliqués aux vats. **Proposé comme volet de la piste 10.**

## Risques
- Gain des variantes probablement marginal (moins de 5 %) face au coût de compilation et au cache de code.
- L'OS garde la main (pas d'épinglage sous macOS, seulement des classes de QoS).
- Migrations de l'OS qui invalident « variante = cœur courant ».
- Matériel très variable : validation sur matériel réel nécessaire.
