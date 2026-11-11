"Déploiement à chaud : becomeForward:, Deployer (création de classes, variables de classe,
 changement de forme avec migration des instances, refus), suppression de classes, ChangeList applyToLive"
Object subclass: DP [
  | x y |
  x [ ^x ]
  y [ ^y ]
  x: a y: b [ x := a. y := b ]
  sum [ ^x + y ]
  selfRef [ ^y ]
  reshapeWhileActive [ ^[Deployer new defineClass: 'DP' superclass: 'Object' instVarNames: #('x' 'y' 'z') classVars: #()]
    on: DeployError do: [:e | e messageText] ]
]
DP subclass: DQ [
  | z |
  z [ ^z ]
  z: v [ z := v ]
  all [ ^x + y + z ]
]
Object subclass: DBox [
  | v |
  v [ ^v ]
  v: a [ v := a ]
]
Eval [
  | a b arr d set p q r dep cl env h |
  "--- becomeForward:"
  a := DBox new v: 1. b := DBox new v: 2.
  arr := Array with: a with: a.
  d := Dictionary new. d at: #k put: a.
  a v: a.
  a becomeForward: b.
  (arr first == b and: [arr last == b]) printNl.
  ((d at: #k) == b) printNl.
  (a == b) printNl.
  a v printNl.
  r := [nil becomeForward: b] on: Error do: [:e | 'refusé'].
  r printNl.
  r := [(Array with: 3) becomeForward: (Array with: 4)] on: Error do: [:e | 'refusé'].
  r printNl.
  r := [DBox becomeForward: DP] on: Error do: [:e | 'refusé'].
  r printNl.

  "--- création d'une classe (variables de classe avec valeur initiale)"
  dep := Deployer new.
  dep defineClass: 'DNew' superclass: 'DBox' instVarNames: #('w') classVars: {'Count' -> '40 + 2'. 'Other' -> nil}.
  (Smalltalk at: #DNew) printNl.
  (Smalltalk at: #DNew) allInstVarNames printNl.
  (Smalltalk at: #DNew) classVarNames printNl.
  ((Smalltalk at: #DNew) compile: 'count [ ^Count ]') printNl.
  (Smalltalk at: #DNew) new count printNl.
  dep log printNl.
  r := [dep defineClass: 'DNew2' superclass: 'Absente' instVarNames: #() classVars: #()] on: DeployError do: [:e | e messageText].
  r printNl.

  "--- variables de classe : ajout (valeur initiale, les existantes gardent la leur), retrait refusé si utilisée"
  (Smalltalk at: #DNew) compile: 'bump [ Count := Count + 1. ^Count ]'.
  (Smalltalk at: #DNew) new bump printNl.
  Deployer new defineClass: 'DNew' superclass: 'DBox' instVarNames: #('w') classVars: {'Count' -> '0'. 'Extra' -> '#e'}.
  (Smalltalk at: #DNew) classVarNames printNl.
  (Smalltalk at: #DNew) new count printNl.
  (Smalltalk at: #DNew) compile: 'extra [ ^Extra ]'.
  (Smalltalk at: #DNew) new extra printNl.
  r := [Deployer new defineClass: 'DNew' superclass: 'DBox' instVarNames: #('w') classVars: {'Count' -> nil}] on: DeployError do: [:e | e messageText].
  r displayNl.
  Deployer new defineClass: 'DNew' superclass: 'DBox' instVarNames: #('w') classVars: {'Count' -> nil. 'Extra' -> nil. 'Other' -> nil}.
  (Smalltalk at: #DNew) classVarNames printNl.

  "--- changement de forme : instances migrées (valeurs gardées par nom), sous-classes, accesseurs recompilés"
  p := DP new x: 1 y: 2.
  q := DQ new x: 10 y: 20. q z: 30.
  arr := Array with: p with: q.
  set := Set new. set add: p; add: q.
  h := p identityHash.
  r := Deployer new defineClass: 'DP' superclass: 'Object' instVarNames: #('w' 'x' 'y') classVars: #().
  DP allInstVarNames printNl.
  DQ allInstVarNames printNl.
  (p class == DP) printNl.
  (Array with: p x with: p y with: p sum) printNl.
  (Array with: q x with: q y with: q z with: q all) printNl.
  (arr first == p) printNl.
  ((set includes: p) and: [set includes: q]) printNl.
  (p identityHash = h) printNl.
  (p instVarAt: 1) printNl.
  DP new x printNl.
  "retrait d'une variable utilisée : refusé, rien ne change"
  r := [Deployer new defineClass: 'DP' superclass: 'Object' instVarNames: #('w' 'x') classVars: #()] on: DeployError do: [:e | e messageText].
  r displayNl.
  DP allInstVarNames printNl.
  p sum printNl.
  "retrait d'une variable inutilisée"
  Deployer new defineClass: 'DP' superclass: 'Object' instVarNames: #('x' 'y') classVars: #().
  DP allInstVarNames printNl.
  DQ allInstVarNames printNl.
  (Array with: q x with: q y with: q z with: q all) printNl.
  "changement de superclasse"
  Deployer new defineClass: 'DQ' superclass: 'DBox' instVarNames: #('x' 'y' 'z') classVars: #().
  DQ superclass printNl.
  DQ class superclass printNl.
  DQ allInstVarNames printNl.
  (Array with: q v with: q z) printNl.
  (q respondsTo: #sum) printNl.
  Deployer new defineClass: 'DQ' superclass: 'DP' instVarNames: #('z') classVars: #().
  (Array with: q x with: q y with: q z with: q all) printNl.
  "refus : classe du runtime, boucle, méthode active, format"
  r := [Deployer new defineClass: 'Association' superclass: 'Object' instVarNames: #('key' 'value' 'extra') classVars: #()] on: DeployError do: [:e | e messageText].
  r displayNl.
  r := [Deployer new defineClass: 'DP' superclass: 'DQ' instVarNames: #('x' 'y') classVars: #()] on: DeployError do: [:e | e messageText].
  r displayNl.
  (DP new x: 1 y: 1) reshapeWhileActive displayNl.
  r := [Deployer new defineClass: 'DBytes' superclass: 'String' instVarNames: #('a') classVars: #()] on: DeployError do: [:e | e messageText].
  r displayNl.

  "--- suppression de classes"
  r := [Deployer new removeClass: DP] on: DeployError do: [:e | e messageText].
  r displayNl.
  r := [Deployer new removeClass: Association] on: DeployError do: [:e | e messageText].
  r displayNl.
  d := (Smalltalk at: #DNew) new.
  Smalltalk removeClassNamed: 'DNew'.
  (Smalltalk includesKey: #DNew) printNl.
  ((Smalltalk allClasses collect: [:c | c name asString]) includes: 'DNew') printNl.
  d count printNl.
  (Smalltalk includesKey: #DBox) printNl.

  "--- changeset appliqué au système vivant : classe nouvelle, définition, méthodes ; puis plus aucune différence"
  env := ModelEnvironment named: 'déploiement'.
  env base: LiveEnvironment default.
  env load: 'DBox subclass: DBox2 [
  | u |
  Seen := 3.
  u [ ^u ifNil: [Seen] ]
]
DBox extend [ v [ ^v ifNil: [#vide] ] twice [ ^self v -> self v ] ]
DP class extend [ origin [ ^self new x: 0 y: 0 ] ]' unit: 'd.st'.
  env defineClass: 'DBox' superclass: 'Object' instVarNames: #('v' 'tag') classVarNames: #() unit: 'd.st'.
  b := DBox new v: 5.
  cl := ChangeList from: LiveEnvironment default to: env.
  (cl changes collect: [:c | c label]) asArray printNl.
  cl applyToLive printNl.
  DBox allInstVarNames printNl.
  b v printNl.
  DBox new v printNl.
  b twice printNl.
  (Smalltalk at: #DBox2) new u printNl.
  DP origin sum printNl.
  (ChangeList from: LiveEnvironment default to: env) isEmpty printNl.
  "changeset refusé avant toute application (méthode incorrecte dans le modèle)"
  (env classNamed: 'DBox') compile: 'v [ ^v ]' ifFail: [nil].
  (env modelClassNamed: 'DBox') methodsFor: false.
  ((env modelClassNamed: 'DBox') methodsFor: false) at: #broken put: (ModelMethod selector: #broken source: 'broken [ ^inconnu ]' classSide: false unit: 'd.st').
  cl := ChangeList from: LiveEnvironment default to: env.
  r := [cl applyToLive] on: DeployError do: [:e | e messageText].
  r displayNl.
  b v printNl.
  (DBox includesSelector: #broken) printNl.

  "--- ChangeLog : chaque opération est notée sous une forme que le chargeur relit au démarrage"
  ChangeLog path: '/changes.st'; clear; enabled: true.
  Deployer new defineClass: 'DLog' superclass: 'Object' instVarNames: #('a') classVars: {'N' -> '1'}.
  Deployer new defineClass: 'DLog' superclass: 'Object' instVarNames: #('a' 'b') classVars: {'N' -> nil. 'M' -> '''m'''}.
  Smalltalk removeClassNamed: 'DLog'.
  ChangeLog enabled: false.
  ChangeLog contents displayNl.
  ((ModelEnvironment primParse: ChangeLog contents) collect: [:it | it at: 1]) printNl.
  "le texte rejoué redonne la même classe"
  Compiler evaluate: 'Deployer new defineClass: ''DLog'' superclass: ''Object'' instVarNames: #(''a'' ''b'' ) classVars: {''N'' -> nil. ''M'' -> ''''''m''''''. } '.
  (Smalltalk at: #DLog) allInstVarNames printNl.
  (Smalltalk at: #DLog) classVarNames printNl
]
