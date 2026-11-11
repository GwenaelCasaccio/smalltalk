"Déploiement à chaud depuis le bureau : ChangesTool « Appliquer au système vivant », Browser sur le
 système vivant (définitions de classes par le Deployer, suppression de classes)"
Object subclass: UiA [
  | a |
  a [ ^a ]
  a: v [ a := v ]
]
Eval [
  | d env cl tool br i r |
  d := Desktop on: (Screen width: 100 height: 30).
  "--- ChangesTool : appliquer (confirmation o)"
  env := ModelEnvironment named: 'ui'.
  env base: LiveEnvironment default.
  env load: 'UiA extend [ a [ ^a ifNil: [0] ] double [ ^self a * 2 ] ]' unit: 'u.st'.
  cl := ChangeList from: LiveEnvironment default to: env.
  tool := ChangesTool openIn: d changes: cl title: 'Différences'.
  ((tool window menuEntries collect: [:e | e key]) includes: 'Appliquer au système vivant…') printNl.
  tool confirmApply.
  d overlay label printNl.
  d handleEvent: $o value.
  d message printNl.
  tool text text displayNl.
  tool window title printNl.
  UiA new double printNl.
  "un changeset qui ne part pas du système vivant"
  tool := ChangesTool openIn: d changes: (ChangeList from: env to: env) title: 'x'.
  tool confirmApply.
  d message printNl.
  "refus affiché dans le panneau"
  env load: 'UiA extend [ casse [ ^inconnu ] ]' unit: 'v.st'.
  tool := ChangesTool openIn: d changes: (ChangeList from: LiveEnvironment default to: env) title: 'y'.
  tool applyToLive printNl.
  d message printNl.
  tool text text displayNl.
  (UiA includesSelector: #casse) printNl.

  "--- Browser sur le système vivant : nouvelle classe, changement de forme, refus"
  br := Browser openIn: d.
  ((br menuEntries collect: [:e | e key]) includes: 'Nouvelle classe') printNl.
  ((br menuEntries collect: [:e | e key]) includes: 'Supprimer la classe…') printNl.
  br selectClass: UiA.
  br newClass.
  br source text: 'UiA subclass: UiB [
  | b |
  Total := 7.
]'.
  br accept printNl.
  d message printNl.
  (Smalltalk at: #UiB) allInstVarNames printNl.
  (Smalltalk at: #UiB) compile: 'total [ ^Total ]'.
  (Smalltalk at: #UiB) new total printNl.
  br current printNl.
  "changement de forme avec des instances"
  i := (Smalltalk at: #UiB) new a: 5; yourself.
  br source text: 'UiA subclass: UiB [
  | c b |
  Total := nil.
]'.
  br accept.
  d message printNl.
  (Smalltalk at: #UiB) allInstVarNames printNl.
  i a printNl.
  (Smalltalk at: #UiB) new total printNl.
  "refus : variable retirée encore utilisée"
  br selectClass: UiA.
  br source text: 'Object subclass: UiA [
]'.
  br accept printNl.
  d message displayNl.
  UiA allInstVarNames printNl.

  "--- suppression de classes : refus (sous-classes), confirmation, modèle"
  br selectClass: UiA.
  br removeClassSelected.
  d overlay label printNl.
  d handleEvent: $o value.
  d message printNl.
  br selectClass: (Smalltalk at: #UiB).
  br removeClassSelected.
  d handleEvent: $o value.
  d message printNl.
  (Smalltalk includesKey: #UiB) printNl.
  i a printNl.
  br := Browser openIn: d on: env.
  br selectClass: (env classNamed: 'UiA').
  br removeClassNamed: 'UiA'.
  d message printNl.
  (env classNamed: 'UiA') printNl.
  (Smalltalk includesKey: #UiA) printNl
]
