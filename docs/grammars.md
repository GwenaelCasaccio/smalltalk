# Grammaires : petits langages en PEG à la OMeta

Une grammaire est une sous-classe de `Grammar` dont la méthode de classe `grammar` rend le texte. Chaque règle devient une méthode Smalltalk générée : le JIT, le débogueur et le profileur la traitent comme n'importe quelle méthode. Une sous-classe hérite des règles et peut en redéfinir.

```smalltalk
Grammar subclass: Calc [
  Calc class >> grammar [ ^'
expr   = expr:a sp "+" term:b -> [a + b]
       | expr:a sp "-" term:b -> [a - b]
       | term
term   = term:a sp "*" fact:b -> [a * b]
       | fact
fact   = sp <[0-9]+>:s -> [s asNumber]
       | sp "(" expr:e sp ")" -> [e]
sp     = [ \t\n]*
' ]
]

Calc parse: '(1 + 2) * 3'.          "9"
Calc matches: '1 +'.                 "false"
Calc parse: '1 +' ifFail: [:e | e messageText].
"'line 1, column 4: expected [ \t\n] or [0-9] or ""("", found end of input'"
```

La grammaire est compilée au premier usage, puis recompilée quand son texte change (`ensureCompiled`) ; `compileGrammar` force la compilation. Comme le texte est une chaîne Smalltalk, une apostrophe s'y écrit doublée.

## Notation

| Écriture | Sens | Valeur |
|---|---|---|
| `nom = choix` | règle (la première est la règle par défaut) | |
| `nom(a, b) = …` | règle à paramètres | |
| `a b c` | séquence | celle du dernier élément |
| `a \| b` | choix ordonné (le premier qui réussit) | |
| `e*`, `e+` | répétition (zéro ou plus, un ou plus) | `OrderedCollection` |
| `e?` | optionnel | la valeur, ou `nil` |
| `~e`, `&e` | prédicats négatif et positif (ne consomment rien ; les échecs dans `~e` ne sont pas des attentes) | `nil` / celle de `e` |
| `e:x` | liaison : `x` est une variable des actions | |
| `:x` | un élément quelconque, lié à `x` | |
| `"abc"` | littéral exact (`\n \t \r \" \\`) | la chaîne |
| `$a` | un caractère | le `Character` |
| `[a-z_]`, `[^0-9]` | classe de caractères (`\] \- \^ \\`) | le `Character` |
| `.` | un élément quelconque | l'élément |
| `<e>` | texte consommé par `e` | `String` (ou sous-collection) |
| `#sym`, `#"a b"`, `42` | élément égal (entrées structurées) | l'élément |
| `{ e }` | l'élément courant est une collection dont tout le contenu vérifie `e` | celle de `e` |
| `nom`, `nom(arg, …)` | appel de règle ; arguments : littéraux, variables, `true false nil self`, une classe, `[code]` | celle de la règle |
| `^nom` | règle de la superclasse | |
| `-> [code]` | action en fin de séquence | celle du code |
| `?[code]` | prédicat sémantique (doit rendre un booléen) | `true` |
| `![code]` | valeur calculée, sans rien consommer | celle du code |
| `-- …` | commentaire jusqu'à la fin de la ligne | |

Les espaces ne comptent pas, sauf autour de ce qui doit être collé : `e*`, `e:x`, `nom(…)`. Le code entre crochets est du Smalltalk : il voit les liaisons, les paramètres et `self` (la grammaire, donc ses méthodes). S'il contient plusieurs instructions, il devient un bloc évalué (`[| t | t := … . t * 2]`).

## Règles prédéfinies

Ce sont des méthodes de `Grammar` (`r_nom`), redéfinissables par une règle du même nom : `end`, `anything`, `space`, `spaces`, `letter`, `digit`, `alnum`, `upper`, `lower`, `seq(s)` (la chaîne ou le caractère `s`), `token(s)` (des blancs puis `s`), `exactly(x)` (un élément égal à `x`), `foreign(G, #r)` (la règle `r` d'une autre grammaire `G`, à la position courante : même entrée, mêmes erreurs ; son mémo lui est propre).

```smalltalk
calcs = foreign(Calc, #expr):a spaces "," foreign(Calc, #expr):b -> [{a. b}]
```

## Récursion gauche

Une règle directement récursive à gauche (`expr = expr "+" term | term`) est traitée par croissance de la graine (Warth et al.) : associativité à gauche, comme on l'attend. Une récursion gauche indirecte (`a = b … ; b = a …`) est refusée à la compilation, comme une règle récursive à gauche à paramètres.

## Entrées structurées

Une grammaire lit aussi une collection (`Array`, `OrderedCollection`) : chaque élément est un objet. `{ … }` descend dans un élément qui est lui-même une collection (une chaîne : ses caractères ; pas un symbole). C'est ce qui permet d'écrire avec le même outil l'analyse d'un texte et la transformation d'un arbre :

```smalltalk
tree = {#plus tree:a tree:b} -> [a + b]
     | {#times tree:a tree:b} -> [a * b]
     | :n ?[n isInteger] -> [n]

Arith parse: #((#plus (#times 2 3) 4)).    "10 (Arith : une grammaire dont tree est la première règle)"
```

## Petits langages et transformations d'arbres

`tests/sunit/grammarlangs.st` en donne des exemples complets, chacun en moins de 25 lignes de grammaire : JSON (`GlJson` : objets en `Dictionary`, tableaux en `Array`, échappements `\uXXXX` et paires de substitution), CSV (`GlCsv`, RFC 4180), et une calculatrice (`GlCalc`) dont l'arbre est repris par trois grammaires d'arbres :

```smalltalk
"évaluation : l'environnement passe d'une instruction à la suivante par un paramètre (pas d'état modifié)"
program    = stmts([Dictionary new])
stmts(env) = {#set :v value(env):x} ( end -> [x] | stmts([self bind: v to: x in: env]) )
           | value(env):x ( end -> [x] | stmts(env) )
value(env) = {#add value(env):a value(env):b} -> [a + b]
           | {#var :v} -> [env at: v ifAbsent: [self error: ''unbound: '' , v]]
           | :n ?[n isNumber] -> [n]
           …

GlCalcEval parse: (GlCalc parse: 'x := 4; y := x * x; y - x / 2').    "14"
GlCalcFold parse: (GlCalc parse: 'x := (2 + 3) * y * 1').             "#(#(#set 'x' #(#mul 5 #(#var 'y'))))"
GlCalcPrint parse: (GlCalc parse: '(1 - 2) - (3 - 4)').               "'1 - 2 - (3 - 4)'"
```

- Un arbre se représente par des tableaux étiquetés (`{#add. a. b}`) : `{#add …}` le reconnaît, `:x` en lie un élément.
- Ce qui dépend de ce qui précède passe par les paramètres d'une règle récursive (un élément, puis la suite avec la valeur mise à jour) : les actions restent sans effet de bord.
- Une grammaire par passe : lecture du texte, évaluation, simplification (arbre vers arbre), réécriture en texte. Elles partagent la forme de l'arbre, pas le code ; `GlCalcPrint` relu par `GlCalc` redonne le même arbre (test).

Une grammaire peut aussi lire les jetons d'un lexeur écrit à la main : `tests/sunit/stgrammar.st` (`StGrammar`) lit le tableau des jetons de `StScanner` et construit exactement l'arbre de `StParser` (lignes, positions, sources, erreurs), vérifié sur tout le noyau. Elle coûte environ deux fois `StParser` et ne le remplace pas.

## Erreurs

- `GrammarError` : l'entrée ne vérifie pas la grammaire. `position`, `line`, `column` (texte seulement), `expected` (descriptions de ce qui était attendu à la position la plus lointaine atteinte), `found`. Pour le diagnostic, l'analyse est rejouée une seconde fois après un échec : **les actions doivent être sans effet de bord**.
- `GrammarDefinitionError` : le texte de la grammaire est invalide (syntaxe, règle inconnue ou définie deux fois, variable invalide ou inconnue, récursion gauche indirecte, action qui ne compile pas).

Les noms réservés ne peuvent pas être liés : `self super nil true false thisContext fail`, les variables d'instance de la grammaire (`input`, `pos`, `limit`…) et ce qui commence par `peg` (temporaires du code généré).

## Code généré et vitesse

- Une règle dont la valeur ne sert pas à l'appelant (élément ni lié ni dernier d'une séquence, contenu d'une capture `<…>` ou d'un `~e`) est appelée dans sa variante `v_nom`, générée quand elle diffère : une répétition n'y construit pas de collection, une capture n'y copie pas le texte. Appelée directement (`parse:rule:`), une règle rend toujours sa valeur. Une sous-grammaire qui redéfinit une règle qui a une variante en génère une aussi (les règles héritées l'appellent) ; recompiler une grammaire fait recompiler ses sous-grammaires au prochain usage.
- Les éléments (littéraux courts, classes, `.`) sont testés en ligne, et un échec ne fait un envoi qu'au passage de diagnostic ; un `token(…)` ou `seq(…)` qui échoue ne décrit son attente qu'au passage de diagnostic. `spaces` compare chaque caractère aux quatre blancs, sans envoi. Une action sans temporaires est mise en ligne ; une action qui déclare des temporaires (`-> [| t | …]`) devient un bloc évalué, plus coûteux.
- Ordre des alternatives : le choix est essayé dans l'ordre, mettre le cas le plus fréquent en premier. Le coût principal d'une grammaire sans lexeur est la règle des blancs appelée à chaque élément et à chaque alternative.
- Mesures (instructions de la VM, `bench/grammar.st`) : `MetaGrammar` lit son texte en ≈ 2,2 fois le temps de l'amorce écrite à la main ; sur une entrée courte (un type, un motif), une grammaire coûte autant ou deux fois plus qu'un parseur écrit à la main.

## Outils

- `Calc generatedSources` : sources des méthodes générées (une par règle ; `lr_nom` pour le corps d'une règle récursive à gauche), sans les installer.
- `Calc grammarTree` : arbre de la grammaire (`GrammarDef`, `GrammarRule`, `GrammarSeq`…) ; son `printString` réécrit la notation.
- `MetaGrammar` lit la notation ; elle est écrite dans sa propre notation (`st/kernel/83-grammarmeta.st`) et compilée au chargement par l'amorce `GrammarBootParser`.
- Une grammaire du noyau se compile au chargement (`Eval [ Foo compileGrammar ]` après la classe) : ses méthodes sont dans l'image, rien n'est compilé à l'usage (un vat léger ne pourrait pas les installer).

## Grammaires du noyau

- `MetaGrammar` : la notation elle-même.
- `RegexGrammar` (`84-regex.st`) : les motifs de `Regex`. Grammaire totale : tout motif est lu, ou refusé par une `RegexError` signalée par une action, là où aucune autre alternative ne peut réussir.
- `TagExpressionGrammar` (`99-xunitsteps.st`) : les expressions de tags des fonctionnalités Gherkin (`@a and not (@b or @c)`), lues en un arbre que `TagExpression` évalue.
- `TypeGrammar` (`84-types.st`) : les types écrits (`Array<Integer> | nil`, `[:T | Boolean]`, `{ size -> Integer }`) et les signatures (`<R> collect: [:T | R] -> Array<R>`), par `TypeParser`. Totale, messages à la position du jeton fautif. Les paramètres en tête d'une signature sont essayés par une action (`tryParams`) qui rattrape une erreur signalée dans la règle `tparams`.
- `GherkinGrammar` (`99-xunitgherkin.st`) : les fichiers `.feature`, lus comme un **tableau de lignes** (entrée structurée : un élément = une ligne, la position = le numéro de ligne). Ce qui dépend de ce qui précède (un seul Background, avant les scénarios) passe par les paramètres d'une règle récursive (`items(r, bg, n)`), sans état modifié par les actions.

Une grammaire totale (tout texte est lu ou refusé par une erreur du domaine signalée par une action) n'est jamais rejouée pour le diagnostic : c'est ce qui permet à une action de signaler, ou exceptionnellement d'essayer une règle et de rétablir la position.
