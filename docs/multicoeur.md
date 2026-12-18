# Multicœur

Tirer parti de plusieurs cœurs sans perdre le déterminisme : des **isolats** (une VM par travail), qui partagent le noyau en lecture seule et s'échangent des valeurs par Wire. Les processus Smalltalk d'une même VM restent sur un seul fil. Journal : [journal/multicoeur.md](journal/multicoeur.md).

## Parallélisme de données

Les morceaux d'une collection sont traités en parallèle, chacun dans une VM préchauffée depuis le modèle des conteneurs. Les résultats reviennent toujours dans l'ordre de la collection.

```smalltalk
(1 to: 1000) parallelCollect: [:x | x * x].
(1 to: 1000) parallelInject: 0 into: [:a :b | a + b].
#('a' 'b' 'c') parallelMap: [:s | s size] reduce: [:a :b | a + b].
(1 to: 8) parallelDo: [:i | ...].
```

**Les VM.** Ces messages passent par `Workers default`, un groupe de 4 VM partagé (`Workers defaultSize: n` en change la taille, `Workers reset` le détruit). Un groupe à soi se crée par `Workers new: n` :
- il offre `collect:over:`, `do:over:`, `inject:into:over:` et `map:reduce:over:` ;
- `kill` le détruit ;
- une VM est créée au premier usage, et le modèle aussi s'il n'existe pas encore.

**Les blocs doivent être clos.** Un bloc passé à une autre VM y est recompilé depuis son texte, retrouvé dans la source de sa méthode, d'un `Eval` ou d'un do-it. Il ne doit donc dépendre que de ses arguments et des globales du noyau. Sont refusés avant tout envoi (`ParallelError`) :
- `self`, `super`, `thisContext` ;
- une variable de la méthode ou d'un bloc englobant ;
- une variable d'instance ;
- `^`.

`aBlock isClosed` et `aBlock sourceText` montrent ce qui sera envoyé. Un bloc sans source se passe en texte : `parallelCollect: '[:x | x + 1]'`.

**Les valeurs.** Les éléments et les résultats passent par Wire : `nil`, booléens, nombres, caractères, chaînes, symboles et tableaux de ces valeurs. Les classes de l'utilisateur n'existent pas dans les VM du modèle.

**Les réductions.** `parallelInject:into:` et `parallelMap:reduce:` demandent un bloc associatif :
- chaque morceau est réduit dans sa VM ;
- puis les réductions des morceaux sont combinées ici, dans l'ordre, à partir de la valeur initiale.

**Les erreurs.** La première erreur rompt l'opération. Les VM du groupe sont détruites, ce qui abandonne les travaux en cours ; elles sont refaites au prochain usage. L'erreur est signalée à l'appelant (`BrokenPromise`, avec le message de l'erreur distante).

**Le déterminisme.** Dans les harnais, sans fil, les mêmes VM sont servies dans la file déterministe : mêmes résultats, même ordre (`tests/stl/88-parallel.st`).

**L'accélération.** Le banc `MC=collect` de `bench/multicore.sh` donne, pour 3 millions de tours par élément et un élément par VM :
- 4 VM font le travail en 308 ms, autant qu'une seule ;
- sur 8 VM, `parallelCollect:` va 4,3 fois plus vite que `collect:`.
