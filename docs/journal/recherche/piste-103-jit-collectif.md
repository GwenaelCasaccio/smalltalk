# Piste 9 : JIT collectif, profils et code optimisé partagés entre instances (#103)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| Dépôt de profils entre exécutions (Arnold, Welc, Rajan, OOPSLA 2005) | Profils réutilisés d'une exécution à l'autre dans J9 ; gain de 8,8 à 16,6 %. | Une machine, de confiance ; aucune vérification. |
| Collective Optimization (Fursin, Temam, TACO 2010) | Base centrale nourrie par de nombreux utilisateurs, qui propose des optimisations (GCC). | Compilation statique ; confiance faite aux contributeurs non traitée. |
| HHVM Jump-Start (Ottoni, Liu, CGO 2021) | Profils de serveurs semences diffusés à la flotte : −54,9 % de perte au démarrage, +5,4 % en régime établi. | Producteurs de confiance ; contrôles de cohérence seulement. |
| JITServer (Khrabrov et al., USENIX ATC 2022), OpenJ9 (code AOT du cache partagé) | Compilation déportée, code natif mis en cache et réutilisé entre machines ; au chargement, les hypothèses sont revalidées (chaînes de classes). | Serveur de confiance ; validation des hypothèses, pas de la sûreté. Des défauts de validation ont produit du code invalide (APAR IJ27400, IJ32096). |
| Leyden (JEP 515), Android Baseline et Cloud Profiles, Azul Optimizer Hub, V8 code caching, CRaC | Profils et code d'entraînement gardés ou partagés par une flotte. V8 refuse un cache dont la version, la source ou une somme de contrôle diffère. | Cache local ou producteur de confiance ; la somme de contrôle n'est pas une garantie contre la falsification. |
| Caches de code partagés et persistants (Bruening, Kiriansky, VEE 2008) | Caches partagés entre processus et conservés ; la sécurité entre processus est un thème explicite. **Le plus proche des traductions adressées par contenu.** | Protection par droits des fichiers, pas par vérification. |
| Sista, code optimisé dans les snapshots (Béra et al., 2017) | Code optimisé gardé dans l'image, indépendant de la plateforme. | Image de confiance. |
| Graal Native Image (Wimmer et al., OOPSLA 2019) | Image du tas et AOT à la construction. | Pas de partage entre instances. |

## Ce qui est déjà couvert

- Partager profils et code entre exécutions et entre machines est une pratique industrielle mûre.
- Au mieux, ces systèmes vérifient la validité des **hypothèses** (OpenJ9, V8), jamais la **sûreté** du code reçu d'un producteur non fiable. Aucune étude d'empoisonnement de profils partagés n'a été trouvée.
- Dans le projet : les traductions natives sont partagées entre VM d'un processus par un cache par contenu, et gardées d'un lancement à l'autre (`<empreinte>.native`) ; une IR optimisée gardée dans l'image est rejugée par `SsaVerifier` avant d'être liée (`docs/jit.md`, étape 5). Recevoir une IR d'un pair est donc déjà presque le cas de l'image.

## Ce qui reste nouveau

La piste est **fusionnée dans la [piste 4](piste-98-optimiseur-certifie.md)**, comme son application :
- Les **profils** sont sûrs par construction quand l'optimiseur les traite comme des indices (gardes et désoptimisation) : un profil empoisonné coûte en performance, pas en sûreté. Rien de nouveau sur le fond (Arnold 2005, Fursin 2010, Jump-Start).
- Le **code optimisé reçu** d'un pair non fiable, accepté parce qu'il passe le juge et son certificat (piste 4), est nouveau. Bruening 2008 partage par contenu, mais avec la confiance dans le producteur à la place de la vérification.
- Une mesure propre à cette piste : la part du temps de chauffe gagnée quand une instance reçoit les versions des autres (IR + certificat, pas le code natif).

## Question

Une instance qui démarre et reçoit d'un pair non fiable des versions optimisées avec leur certificat réduit-elle sa chauffe, sans accepter aucune version que le juge n'a pas contrôlée ?

## Hypothèses

- **H1** : le partage de l'IR (et non du code natif) suffit : l'abaissement et le JIT local coûtent peu devant l'optimisation (mesuré pour l'image : 125 contre 329 millions d'instructions pour trois versions).
- **H2** : une IR forgée ou un certificat faux est toujours refusé (même garantie que pour l'image).
- **H3** : le contrat de l'image et les empreintes des méthodes inlinées suffisent à décider qu'une version reçue s'applique.

## Critères d'un premier prototype

- Deux nœuds : le second reçoit les versions du premier par CapTP et les lie après jugement.
- Temps de chauffe de la seconde instance mesuré, avec et sans partage.
- Tests de refus : IR forgée, certificat faux, version d'un autre contrat.

## Measurement 1: what receiving versions would save (2026-12-30)

Before building the two-node exchange, the upper bound: with #98's certificate abandoned, a received
version rests on the judge alone (`SsaVerifier`, as for the image). The question here is only whether
an instance that links versions it did not make reaches its steady state sooner and cheaper than one
that makes them, and than one without the optimizer.

### Protocol

`bench/realtime/sharedversions.st` (the four loops of `bench/realtime/optimizer.st`), `st --st-jit 1`,
default optimizer sampling (1 activation in 10 000). In one VM, per workload: VM instructions of each of
400 rounds (cold: method JIT, profiles, optimizer); then `Optimizer rememberForImage`, every version
unlinked, and `reoptimizeRemembered`, the path of a version received in an image (judge, then link; a
version not lowered by the IR yet is optimized again from its profiles); 400 more rounds; then the same
remember, unlink, relink a second time, when every version is lowered, and one round. Same script with
`--st-opt 0`. The "receiving" instance is simulated in the same VM: its method-JIT translations and
send profiles are already warm (the JIT's own warm-up is small here: with the optimizer off, the first
400 rounds of `points` cost 438.8 M instructions against 438.5 M for 400 steady rounds).

### Measurements

Instructions per round at steady state (last 50 of 400), and cost of linking received versions; two
runs with the optimizer, one without (the optimizer pauses on the real clock, so its runs vary by up to
3 %):

| workload | optimizer off | optimizer, cold (rounds 351-400) | after versions linked again | versions | judge + link, lowered versions | making them from profiles |
|---|---|---|---|---|---|---|
| collections | 5.72 M | 5.93 M | 5.93 M | none made | — | — |
| points | 1.096 M | 1.01–1.02 M | **0.676 M** | 2 | 14.75 M (2 of 2) | 246.7–247.0 M |
| parser | 1.187 M | 1.25–1.26 M | 1.25 M | 2 | 14.6–14.7 M (2 of 2) | — |
| strings | 1.290 M | 1.80 M | 1.07 M | 4 | 2 of 4 linked; the 2 others optimized again (527–720 M in all) | — |

For `points`, an instance that receives the two lowered versions pays about 15 M instructions and then
0.68 M per round: about 285 M for 400 rounds, against 441–453 M for the instance that makes them (which
has not reached the lowered state after 400 rounds: the IR lowering waits for 8 more sampled
activations, #440) and 439 M without the optimizer, so **−35 %**. Linking a received version costs about
7.4 M instructions, making it about 123 M: **17 times less** (H1).

### Results

- **Criterion** (warm-up of a new instance reduced, measured): met on 1 workload of 4 (`points`, −35 %
  over 400 rounds), mixed on 1 (`strings`: the versions that link pay, −17 % per round against the
  optimizer off, but half of them are not lowered and cost an optimization again), not met on 2
  (`collections`: no version; `parser`: its versions are 5 % slower than the method JIT alone, so
  sharing them would spread a loss). The gain of sharing is bounded by the optimizer's own
  profitability (epic #69, #493 still open).
- **H1** (share the IR, not native code: lowering and local JIT cheap next to optimizing): supported,
  7.4 M against 123 M per version.
- **H2** (forged IR always refused): not re-tested here; the image path that a peer would use is covered
  by `testForgedImageIrIsRefusedAndReoptimized` (`tests/sunit/optimizerssa.st`) and the `irlink` fuzz
  target.
- **H3** (the image contract and the fingerprints of inlined methods suffice to apply a received
  version): **not true as written**. `relinkRemembered:` checks that the version's `SsaMethod` and its
  inlined methods are the installed `CompiledMethod`s by identity (`==`, `isCurrent:`); a version from
  another instance names that instance's methods. Matching needs the class hashes (`behaviorHash`, `st/kernel/82-classhash.st`)
  of the method and of every inlined one, and the received IR rebuilt against local methods before the
  judge sees it.

### Decision: continue, after the optimizer pays more often

The criterion holds where the optimizer pays, and the main gain is skipping the producer's slow road
to lowered versions, not only the optimization. Next, when it is worth it: match versions by class
hashes (H3), then the two-node exchange over CapTP with refusal tests (forged IR, other contract,
stale hash). Not built now: on 3 of the 4 loops the versions to share do not beat the method JIT.

## Briques du projet

- Versions liées gardées avec leurs profils (`Optimizer rememberForImage`, `reoptimizeRemembered`, `relinkRemembered:`) : `st/kernel/85-optimizer.st`, `docs/jit.md`.
- Juge `SsaVerifier` : `85-optimizerssa.st`.
- Cache des traductions par contenu et `<empreinte>.native` ([jit](../jit.md)).
- Nœuds et CapTP : `st/kernel/89-vatnode.st`, `docs/distribution.md`.

## Sources

Statut : **[notice]** titre, auteurs, lieu et lien vus dans un résultat de recherche (résumé seulement) ; **[doc]** documentation d'un produit.

- Arnold, Welc, Rajan, *Improving Virtual Machine Performance Using a Cross-Run Profile Repository*, OOPSLA 2005, doi:10.1145/1094811.1094835 [notice]
- Fursin, Temam, *Collective Optimization: A Practical Collaborative Approach*, ACM TACO 7(4), 2010 [notice]
- Ottoni, Liu, *HHVM Jump-Start: Boosting Both Warmup and Steady-State Performance at Scale*, CGO 2021 [notice ; IEEE Xplore 9370314]
- Khrabrov, Pirvu, Sundaresan, de Lara, *JITServer: Disaggregated Caching JIT Compiler for the JVM in the Cloud*, USENIX ATC 2022 [notice]
- OpenJ9, conception du code AOT (SymbolValidationManager, ClassChains) ; APAR IBM IJ27400 et IJ32096 [doc]
- JEP 515, *Ahead-of-Time Method Profiling*. https://openjdk.org/jeps/515 [doc]
- Azul, *Optimizer Hub*. https://docs.azul.com/optimizer-hub [doc]
- Bruening, Kiriansky, *Process-Shared and Persistent Code Caches*, VEE 2008, doi:10.1145/1346256.1346265 [notice]
- Béra, Miranda, Felgentreff, Denker, Ducasse, *Sista: Saving Optimized Code in Snapshots for Fast Start-Up*, 2017 [notice ; lieu de publication non vérifié]
- Wimmer et al., *Initialize Once, Start Fast: Application Initialization at Build Time*, OOPSLA 2019, doi:10.1145/3360610 [notice]
- V8, *Code caching for JavaScript developers*. https://v8.dev/blog/code-caching-for-devs [doc]
- Android, *Baseline Profiles*. https://developer.android.com/baseline-profiles [doc ; fonctionnement des Cloud Profiles non trouvé]
- OpenJDK, *Project CRaC*. https://openjdk.org/projects/crac [doc]
- Non trouvés : ReadyToRun et PGO de .NET, PyPy, une étude d'empoisonnement de profils JIT partagés.
