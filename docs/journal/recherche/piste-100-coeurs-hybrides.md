# Piste 6 : VM consciente des processeurs hybrides (#100)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Kumar et al. (MICRO 2003) | Article fondateur du multicœur hétérogène à jeu d'instructions unique. | Le logiciel au-dessus. |
| Becchi, Crowley (CF 2006) ; bias scheduling (Koufaty, Reddy, Hahn, EuroSys 2010) ; CAMP (Saez et al., EuroSys 2010) ; PIE (Van Craeynest et al., ISCA 2012) | Placement selon le comportement mesuré (compteurs, cycles d'attente, CPI, ILP/MLP) ; 20 à 40 % sur une affectation statique (simulation). | Le fil est une boîte noire ; le code n'est pas adapté au cœur ; PIE demande un support matériel. |
| Cao, Blackburn, Gao, McKinley (ISCA 2012) | Les services de la VM (JIT, GC) coûtent environ 40 % de l'énergie ; à mettre sur les petits cœurs. | Code de l'application non spécialisé. |
| WASH (Jibaja et al., CGO 2016) | Le runtime donne à l'ordonnanceur ce que l'OS ne voit pas (priorités, verrous, fils critiques) : +20 % de performance, au moins 9 % d'énergie, sur du vrai matériel. **Le plus proche.** | Fils de l'OS, pas fils légers du langage ; code non spécialisé. |
| GC sur cœurs hétérogènes (Akram et al., TACO 2016) ; Java multifil sur multicœur (Sartor, Eeckhout, OOPSLA 2012) | GC sur petits cœurs, accéléré quand il devient critique (+16 %) ; placement et épinglage des fils de la JVM. | Le JIT et l'application. |
| Thread Director sous Linux (Sáez, Prieto-Matías, APSys 2022) ; classes IPC (correctifs Intel 2022-2023) ; Energy Aware Scheduling (Linux) | Indications matérielles exploitées par l'OS ; modèle d'énergie par domaine. | Pas de coopération avec un runtime. |
| Venkat, Tullsen (ISCA 2014) | Un code par jeu d'instructions, migration entre eux. | Jeux d'instructions différents, pas des microarchitectures différentes du même jeu. |

## Ce qui est déjà couvert

- Placement selon le profil, y compris avec l'aide d'un runtime géré (WASH) et pour le GC.

## Ce qui reste nouveau

La piste est **reformulée** et mise au bas de l'ordre :
- Aucun article trouvé sur un JIT qui produit **des variantes par microarchitecture d'un même jeu d'instructions** (cœur P contre cœur E) et bascule selon le cœur courant (un brevet seulement). Mais les deux cœurs sont à exécution dans le désordre, du même jeu : le gain attendu est faible (alignement, déroulement, choix d'instructions face au décodage des cœurs E).
- Le placement d'unités légères (VM enfants, vats) avec un profil propre, sur un groupe de fils ancré par type de cœur, semble peu couvert ; c'est WASH au grain des isolats.

**Correction de la fiche initiale** : dans ce projet, les processus Smalltalk d'une même VM restent sur un seul fil (`docs/parallelisme.md`). L'unité de placement est la VM (conteneur, isolat de `Workers`), pas le processus.

## Question

Le runtime, en marquant ses VM (calcul, fond, services : JIT en arrière-plan, collecte) et en ancrant les fils du groupe par type de cœur, gagne-t-il en temps ou en énergie sur le placement de l'OS, sur une charge mixte ?

## Hypothèses

- **H1** : la compilation en arrière-plan (Cranelift) et les VM de fond tolèrent les cœurs E sans perte visible.
- **H2** : un indice donné par le runtime bat Thread Director seul quand la charge change vite (WASH).
- **H3** (secondaire) : des variantes de code par cœur ne valent la peine que si un modèle de la microarchitecture montre plus de 5 % d'écart sur les noyaux chauds de la VM.

## Critères d'un premier prototype

- Groupe de fils partagé en deux, ancrés sur cœurs P et E ; VM marquées par leur rôle.
- Temps et énergie (RAPL) mesurés contre le placement de l'OS, sur une charge mixte (bureau interactif + calcul de fond + compilation).
- Abandon si le gain reste sous 5 %.

## Risques

- Demande du matériel hybride et des mesures en temps réel, hors du comptage déterministe : bruit, répétabilité.
- Thread Director et l'OS évoluent vite ; le résultat peut vieillir.

## Briques du projet

- Groupe de fils, files par fil, vol de travail, affinité, compteurs `VM_POOL_STATS=1` : `src/vm/pool.rs`, `docs/parallelisme.md`, [multicœur](../multicoeur.md).
- Priorités des conteneurs pondérées : `docs/journal/conteneurs.md`.
- Compilation en arrière-plan par un groupe de fils partagé : `docs/jit.md`.
- `./bench/multicore.sh`, `./bench/cycles.sh` (cœurs fixés, `perf stat`).
- low-lang (simulation par cœur, `--uarch all`) est un projet à part, hors de ce dépôt : non vérifié ici.

## Sources

Statut : **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement) ; **[doc]** documentation ou correctifs.

- Kumar, Farkas, Jouppi, Ranganathan, Tullsen, *Single-ISA Heterogeneous Multi-Core Architectures: The Potential for Processor Power Reduction*, MICRO 2003 [notice]
- Becchi, Crowley, *Dynamic Thread Assignment on Heterogeneous Multiprocessor Architectures*, CF 2006, doi:10.1145/1128022.1128029 [notice ; lieu vu sur une fiche secondaire]
- Koufaty, Reddy, Hahn, *Bias Scheduling in Heterogeneous Multi-core Architectures*, EuroSys 2010 [notice ; dblp conf/eurosys/KoufatyRH10]
- Saez, Prieto, Fedorova, Blagodurov, *A Comprehensive Scheduler for Asymmetric Multicore Systems*, EuroSys 2010, doi:10.1145/1755913.1755929 [notice]
- Van Craeynest, Jaleel, Eeckhout, Narvaez, Emer, *Scheduling Heterogeneous Multi-Cores through Performance Impact Estimation (PIE)*, ISCA 2012, doi:10.1109/ISCA.2012.6237019 [notice]
- Cao, Blackburn, Gao, McKinley, *The Yin and Yang of Power and Performance for Asymmetric Hardware and Managed Software*, ISCA 2012, doi:10.1145/2366231.2337185 [notice]
- Jibaja, Cao, Blackburn, McKinley, *Portable Performance on Asymmetric Multicore Processors*, CGO 2016, doi:10.1145/2854038.2854047 [notice]
- Akram, Sartor, Van Craeynest, Heirman, Eeckhout, *Boosting the Priority of Garbage: Scheduling Collection on Heterogeneous Multicore Processors*, ACM TACO 13, 2016, doi:10.1145/2875424 [notice]
- Sartor, Eeckhout, *Exploring Multi-threaded Java Application Performance on Multicore Hardware*, OOPSLA 2012 [notice ; DOI variable selon les sources]
- Sáez, Prieto-Matías, *Evaluation of the Intel Thread Director Technology on an Alder Lake Processor*, APSys 2022, doi:10.1145/3546591.3547532 [notice]
- Neri, *sched: Introduce IPC classes for load balance*, série de correctifs, lore.kernel.org, 2022-2023 [doc ; intégration au noyau non confirmée]
- Documentation du noyau Linux, *Energy Aware Scheduling*. https://docs.kernel.org/scheduler/sched-energy.html [doc]
- Venkat, Tullsen, *Harnessing ISA Diversity: Design of a Heterogeneous-ISA Chip Multiprocessor*, ISCA 2014, doi:10.1109/ISCA.2014.6853218 [notice]
- Non vérifiés : « Crystal Gazer », documentation ITMT et Thread Director d'Intel.
