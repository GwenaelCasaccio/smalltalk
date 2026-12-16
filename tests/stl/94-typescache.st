"Typage, épique #214, étape 1 : cache des vérifications (dépendances : méthodes dont un résultat
 inféré a servi, sélecteurs et noms touchés par un changement de structure ou d'annotations),
 vérification répartie dans des VM enfants (TypeCheckRun) et commande st typecheck (TypecheckCommand
 run:on:, ligne de base) ; mêmes problèmes avec et sans cache, avec et sans répartition"
Object subclass: TcCallee [
  val [ ^3 ]
  name [ ^'callee' ]
]
Object subclass: TcCaller [
  use [ ^TcCallee new val , 'x' ]
  other [ ^TcCallee new name size ]
  plain [ ^1 + 2 ]
]
Object subclass: TcThird [
  ask: x [ ^x zork ]
]
Eval [
  | env lines plain cached r out code w |
  env := TypeEnvironment standard.
  lines := [:c | ((TypeChecker checkClass: c) collect: [:p | p method , ' : ' , p message]) asArray].
  "première vérification : le problème vient du résultat inféré de TcCallee>>val"
  (lines value: TcCaller) printNl.
  "gardée : même résultat, sans revérifier"
  r := env cachedProblemsOf: #use in: TcCaller method: (TcCaller compiledMethodAt: #use).
  r notNil printNl.
  (lines value: TcCaller) printNl.
  "la méthode appelée change (remplacement : pas de changement de structure) : revérifiée"
  TcCallee compile: 'val [ ^''trois'' ]'.
  (env cachedProblemsOf: #use in: TcCaller method: (TcCaller compiledMethodAt: #use)) printNl.
  (lines value: TcCaller) printNl.
  "une méthode sans rapport reste gardée"
  (env cachedProblemsOf: #plain in: TcCaller method: (TcCaller compiledMethodAt: #plain)) notNil printNl.
  "structure : un sélecteur envoyé par TcThird>>ask: apparaît (zork) ; ask: est revérifiée, plain non"
  (lines value: TcThird) printNl.
  TcCallee compile: 'zork [ ^0 ]'.
  (env cachedProblemsOf: #ask: in: TcThird method: (TcThird compiledMethodAt: #ask:)) printNl.
  (env cachedProblemsOf: #plain in: TcCaller method: (TcCaller compiledMethodAt: #plain)) notNil printNl.
  (lines value: TcThird) printNl.
  "annotations oubliées (le Browser après une compilation) : ce qui envoie un de ses sélecteurs"
  (lines value: TcCaller) size printNl.
  env forgetAnnotationsOf: TcCallee.
  (env cachedProblemsOf: #other in: TcCaller method: (TcCaller compiledMethodAt: #other)) printNl.
  (env cachedProblemsOf: #plain in: TcCaller method: (TcCaller compiledMethodAt: #plain)) notNil printNl.
  "méthode elle-même remplacée : l'entrée ne vaut plus"
  (lines value: TcCaller) size printNl.
  TcCaller compile: 'use [ ^TcCallee new val size ]'.
  (lines value: TcCaller) printNl.
  "mêmes problèmes sans cache"
  plain := OrderedCollection new.
  cached := OrderedCollection new.
  {TcCallee. TcCaller. TcThird. Date. Interval} do: [:c | cached addAll: (lines value: c)].
  env cacheEnabled: false.
  {TcCallee. TcCaller. TcThird. Date. Interval} do: [:c | plain addAll: (lines value: c)].
  env cacheEnabled: true.
  (plain asArray = cached asArray) printNl.
  "répartition : mêmes lignes dans une, deux ou trois VM enfants"
  TcCaller compile: 'use [ ^TcCallee new val , 3 ]'.
  r := TypeCheckRun lines: {TcCallee. TcCaller. TcThird. Date} jobs: 1.
  r printNl.
  ((TypeCheckRun lines: {TcCallee. TcCaller. TcThird. Date} jobs: 2) = r) printNl.
  ((TypeCheckRun lines: {TcCallee. TcCaller. TcThird. Date} jobs: 3) = r) printNl.
  "parts de travail voisin, aucune vide"
  (TypeCheckRun names: {TcCallee. TcCaller. TcThird} parts: 5) printNl.
  "mesures réparties : mêmes comptes et mêmes problèmes"
  TcCaller category: 'Essais-Cache'. TcCallee category: 'Essais-Cache'. TcThird category: 'Essais-Cache'.
  w := TypeStats classes: {TcCallee. TcCaller. TcThird} jobs: 2.
  r := TypeStats classes: {TcCallee. TcCaller. TcThird}.
  (w baseline = r baseline) printNl.
  ((TypeStats kinds collect: [:k | w total: k in: nil]) = (TypeStats kinds collect: [:k | r total: k in: nil])) printNl.
  {w classCount. w methodCount} printNl.
  "commande : problèmes, ligne de base écrite puis comparée"
  out := WriteStream on: String new.
  code := TypecheckCommand run: #('--package' 'Essais-Cache' '--jobs' '1') on: out.
  code printNl. Transcript show: out contents.
  out := WriteStream on: String new.
  code := TypecheckCommand run: #('--package' 'Essais-Cache' '--jobs' '2' '--baseline' '/tc-base.txt' '--update') on: out.
  code printNl. Transcript show: out contents.
  out := WriteStream on: String new.
  code := TypecheckCommand run: #('--class' 'TcCaller' '--class' 'TcCallee' '--class' 'TcThird' '--baseline' '/tc-base.txt') on: out.
  code printNl. Transcript show: out contents.
  "un problème nouveau fait échouer, un problème corrigé est signalé"
  TcThird compile: 'ask: x [ ^x zork , 1 ]'.
  TcCaller compile: 'use [ ^TcCallee new val , ''3'' ]'.
  out := WriteStream on: String new.
  code := TypecheckCommand run: #('--package' 'Essais-Cache' '--baseline' '/tc-base.txt' '--jobs' '1') on: out.
  code printNl. Transcript show: out contents.
  "une seule classe comparée à la ligne de base du paquet : seulement ses lignes (étape 4)"
  out := WriteStream on: String new.
  code := TypecheckCommand run: #('--class' 'TcThird' '--baseline' '/tc-base.txt' '--jobs' '1') on: out.
  code printNl. Transcript show: out contents.
  (TypecheckCommand classNameOfLine: 'Foo class>>bar	result	x') printNl.
  "erreurs de la commande"
  ([TypecheckCommand run: #('--jobs' '0' '--all') on: (WriteStream on: String new)] on: Error do: [:e | e messageText]) printNl.
  ([TypecheckCommand run: #('--bogus') on: (WriteStream on: String new)] on: Error do: [:e | e messageText]) printNl.
  ([TypecheckCommand run: #() on: (WriteStream on: String new)] on: Error do: [:e | e messageText]) printNl.
  (TypecheckCommand linesOf: #('a' 'a' 'b') notIn: #('a' 'c')) printNl ]
