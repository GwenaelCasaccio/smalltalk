"Bootstrap : écriture d'un modèle (unités non modifiées recopiées, unités modifiées régénérées,
 zz-model.st pour le reste), Bootstrap (ligne de commande du nouveau système ; echo remplace st)"
Eval [
  | nl a b env files r boot d br |
  nl := String with: (Character value: 10).
  Fs mkdir: '/k'. Fs mkdir: '/k/src'.
  a := '"Unité A : un commentaire hors des méthodes"
Object subclass: BootA [
  | x |
  Count := 0.
  "commentaire"
  x [ ^x ]
  BootA class >> make [ ^self new ]
]
Eval [ Smalltalk at: #BootReady put: true ]
'.
  b := 'BootA extend [
  BootA class >> other [ ^2 ]
  y [ ^#y ]
]
BootA subclass: BootB [ ]
Object extend [ bootHello [ ^#hello ] ]
Smalltalk at: #BootDoit put: 1.
'.
  Fs write: '/k/src/10-a.st' with: a.
  Fs write: '/k/src/20-b.st' with: b.
  Fs write: '/k/src/notes.txt' with: 'pas un fichier du noyau'.
  env := ModelEnvironment fromDirectory: '/k/src'.
  env printNl.
  (env units collect: [:u | u key]) asArray printNl.
  (env isUnitDirty: '10-a.st') printNl.

  "--- modèle non modifié : recopie exacte"
  files := env writeTo: '/k/out1'.
  files printNl.
  ((Fs read: '/k/out1/10-a.st') = a) printNl.
  ((Fs read: '/k/out1/20-b.st') = b) printNl.
  (Fs exists: '/k/out1/zz-model.st') printNl.

  "--- modifications : unité A régénérée (méthode modifiée), B intacte ; nouvelle classe et méthode d'une classe importée → zz-model.st"
  (env classNamed: 'BootA') compile: 'x [ ^x ifNil: [0] ]' ifFail: [nil].
  env defineClass: 'BootNew' superclass: 'BootB' instVarNames: #('n') classVarNames: #() unit: 'BootNew.st'.
  (env classNamed: 'BootNew') compile: 'n [ ^n ]' ifFail: [nil].
  (env classNamed: 'Object') compile: 'bootBye [ ^#bye ]' ifFail: [nil].
  (env isUnitDirty: '10-a.st') printNl.
  (env isUnitDirty: '20-b.st') printNl.
  files := env writeTo: '/k/out2'.
  (files collect: [:p | p copyFrom: 9 to: p size]) printNl.
  (Fs read: '/k/out2/10-a.st') displayNl.
  ((Fs read: '/k/out2/20-b.st') = b) printNl.
  (Fs read: '/k/out2/zz-model.st') displayNl.
  "le texte écrit se relit et redonne le même modèle"
  r := ModelEnvironment fromDirectory: '/k/out2'.
  ((r classNamed: 'BootA') sourceAt: #x) printNl.
  ((r classNamed: 'BootA') classSide selectors) printNl.
  (r classNamed: 'BootNew') superclass printNl.
  ((r classNamed: 'Object') methodAt: #bootBye) unit printNl.
  (ChangeList from: env to: r) isEmpty printNl.

  "--- retrait de classe : son unité est réécrite sans elle"
  env removeClassNamed: 'BootB'.
  (env isUnitDirty: '20-b.st') printNl.
  env writeTo: '/k/out3'.
  (Fs read: '/k/out3/20-b.st') displayNl.

  "--- Bootstrap : echo remplace st (MemFs), la ligne de commande est la sortie"
  r := [(Bootstrap on: env) directory: '/k/boot'; run] on: ModelError do: [:e | e messageText].
  r printNl.
  Smalltalk at: #StExecutable put: 'echo'.
  boot := (Bootstrap on: env) directory: '/k/boot'; tests: #('/k/t1.st'); yourself.
  boot run printNl.
  boot output printNl.
  boot succeeded printNl.
  boot status printNl.
  (Fs read: '/k/boot/tests/bootstrap-smoke.st') printNl.
  (Fs names: '/k/boot') asArray sort printNl.
  boot report displayNl.
  "un programme qui échoue"
  Smalltalk at: #StExecutable put: 'false'.
  boot run.
  boot succeeded printNl.
  (boot report copyFrom: 1 to: 36) printNl.

  "--- Browser : menu et compte rendu"
  Smalltalk at: #StExecutable put: 'echo'.
  ToolJob grace: 600000.
  d := Desktop on: (Screen width: 100 height: 30).
  br := Browser openIn: d on: env.
  ((br menuEntries collect: [:e | e key]) includes: 'Bootstrap (écrire et essayer)…') printNl.
  br bootstrapIn: '/k/boot2'.
  d message printNl.
  d active title printNl.
  br lastBootstrap succeeded printNl.
  (Fs exists: '/k/boot2/10-a.st') printNl.
  (Browser openIn: d) bootstrap.
  d message printNl.
  ToolJob grace: 1000
]
