# Piste 9 : JIT collectif (profils et code optimisé partagés entre instances)

Issue #103. Question initiale : partager profils et code optimisé entre toutes les instances d'un programme, de façon sûre, pour supprimer la chauffe.

## Travaux liés
1. Arnold, Welc, Rajan, « Improving Virtual Machine Performance Using a Cross-Run Profile Repository », OOPSLA 2005. DOI 10.1145/1094811.1094835.
2. Ottoni, Liu, « HHVM Jump-Start: Boosting Both Warmup and Steady-State Performance at Scale », CGO 2021. Profils partagés sur toute la flotte de Facebook : capacité perdue pendant la chauffe réduite de 54,9 %.
3. Android ART Cloud Profiles et Baseline Profiles (billets de blog Android, 2019 et 2022) : profils agrégés par Google Play et distribués.
4. Khrabrov, Pirvu, Sundaresan, de Lara, « JITServer: Disaggregated Caching JIT Compiler for the JVM in the Cloud », USENIX ATC 2022. Cache de code natif partagé (OpenJ9), jusqu'à 87 % de chauffe en moins.
5. Xu, Cooper, Brock, Zhang, Ye, « ShareJIT: JIT Code Cache Sharing across Processes and Its Practical Implementation », OOPSLA 2018. DOI 10.1145/3276494. Spéculation restreinte pour rendre le code partageable.
6. Béra, Miranda, Felgentreff (avec Denker et Ducasse), « Sista: Saving Optimized Code in Snapshots for Fast Start-Up », ManLang 2017. DOI 10.1145/3132190.3132201. **Code optimisé spéculativement conservé dans l'image Smalltalk** : déjà publié pour Smalltalk.
7. OpenJDK Project Leyden : JEP 515 « Ahead-of-Time Method Profiling » (JDK 25) ; code AOT annoncé pour une version suivante (non confirmé).
8. Azul ReadyNow / Optimizer Hub (produit commercial).
9. GraalVM : Wimmer et al., « Initialize Once, Start Fast », OOPSLA 2019, DOI 10.1145/3360610 ; Truffle Auxiliary Engine Caching (même image native requise).

Non vérifiés (non cités) : V8 code cache, .NET ReadyToRun / tiered PGO, Java CRaC.

## Ce qu'ils laissent de côté
- Tous supposent un fournisseur **de confiance**, de la même organisation. Aucun ne vérifie le code reçu d'un pair, ni n'étudie l'empoisonnement de profils (désoptimisations en rafale, code lent).
- Pas de modèle pair à pair ou hétérogène (flotte et pages web ensemble), ni d'adressage par contenu entre organisations.
- La compatibilité des hypothèses spéculatives entre instances légèrement différentes est traitée au cas par cas.

## Verdict
**Déjà couverte seule** (recherche de 2005 à 2022, production, et Sista pour Smalltalk). La seule part originale est le partage **entre instances non fiables**, avec vérification : elle dépend de la piste 4. **Fusion recommandée avec la piste 4.**

## Question reformulée
Comment partager entre instances mutuellement non fiables (nœuds, navigateurs) des traductions spéculatives adressées par contenu, de sorte que la sûreté soit garantie par vérification locale (piste 4) et que la performance résiste à des profils malveillants ou non représentatifs (bornes sur le coût des désoptimisations, agrégation robuste) ?

## Risques
- Apport incrémental face à Jump-Start, JITServer et Leyden si la partie confiance est faible.
- La vérification ne garantit pas la performance.
- Évaluation à l'échelle d'une flotte difficile en recherche.
- Une page web ne peut pas exécuter du code natif importé : il faudrait partager des modules wasm, ce qui change la nature du certificat.
