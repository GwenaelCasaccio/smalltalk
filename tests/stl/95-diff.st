"Différences entre un modèle et le système vivant : LineDiff, ChangeList (modèle partiel : ajouts
 et modifications seulement ; copie complète : retraits aussi), changeset GNU, ChangesTool, Browser"
Object subclass: DLive [
  | a |
  a [ ^a ]
  keep [ ^1 ]
  old [ ^#ancien ]
  DLive class >> make [ ^self new ]
]
DLive subclass: DLiveSub [
  sub [ ^2 ]
]
Eval [
  | nl env c lv d tool br items |
  nl := String with: (Character value: 10).
  "--- différence ligne à ligne"
  (LineDiff old: 'a', nl, 'b', nl, 'c' new: 'a', nl, 'x', nl, 'c', nl, 'd') displayNl.
  (LineDiff old: nil new: 'n') displayNl.
  (LineDiff old: 'o' new: nil) displayNl.
  (LineDiff old: 'same' new: 'same') displayNl.

  "--- modèle partiel (fichier) : une classe nouvelle, une méthode ajoutée et une modifiée dans une classe vivante"
  env := ModelEnvironment named: 'fichier'.
  env base: LiveEnvironment default.
  env load: 'DLive extend [ old [ ^#nouveau ] added [ ^3 ] ]
Object subclass: DNew [
  | x |
  Count := 0.
  x [ ^x ]
]
DLive class extend [ make [ ^self new ] ]' unit: 'f.st'.
  env isComplete printNl.
  c := ChangeList from: LiveEnvironment default to: env.
  c printNl.
  (c changes collect: [:x | x label]) asArray printNl.
  "pas de retrait (keep, sub, DLiveSub ne sont pas dans le fichier), définition importée de DLive ignorée"
  ((c changes collect: [:x | x kind]) includes: #removeMethod) printNl.
  (c changes detect: [:x | x kind == #changeMethod]) displayText displayNl.
  c gnuText displayNl.
  "le changeset se relit (syntaxe GNU)"
  items := ModelEnvironment primParse: c gnuText.
  (items collect: [:it | it at: 1]) printNl.

  "--- copie complète : rien de changé, puis tous les genres de changements"
  lv := ModelEnvironment fromLive.
  lv isComplete printNl.
  (ChangeList from: LiveEnvironment default to: lv) isEmpty printNl.
  (lv classNamed: 'DLive') compile: 'old [ ^#modifie ]' ifFail: [nil].
  (lv classNamed: 'DLive') compile: 'neuf [ ^0 ]' ifFail: [nil].
  (lv classNamed: 'DLive') removeSelector: #keep.
  (lv classNamed: 'DLive') classSide removeSelector: #make.
  lv defineClass: 'DLive' superclass: 'Object' instVarNames: #('a' 'b') classVarNames: #('Total') unit: 'DLive.st'.
  lv defineClass: 'DAdded' superclass: 'DLive' instVarNames: #() classVarNames: #() unit: 'DAdded.st'.
  (lv classNamed: 'DAdded') compile: 'hello [ ^#hi ]' ifFail: [nil].
  lv removeClassNamed: 'DLiveSub'.
  c := ChangeList from: LiveEnvironment default to: lv.
  (c changes collect: [:x | x label]) asArray printNl.
  (c changes first displayText) displayNl.
  (c changes detect: [:x | x kind == #removeMethod]) gnuText displayNl.
  (c changes detect: [:x | x kind == #addClass]) gnuText displayNl.
  (c changes last) gnuText displayNl.
  "le système vivant n'a pas changé"
  (DLive includesSelector: #keep) printNl.
  DLive new old printNl.
  (Smalltalk includesKey: #DAdded) printNl.

  "--- ChangesTool"
  d := Desktop on: (Screen width: 100 height: 30).
  tool := ChangesTool openIn: d changes: c title: 'Différences'.
  tool window title printNl.
  tool list labels size = c size.
  (tool list labels copyFrom: 1 to: 3) printNl.
  tool list selection: 2.
  tool text text printNl.
  tool showAll.
  (tool text text = c gnuText) printNl.
  Fs mkdir: '/cs'. Fs chdir: '/cs'.
  tool saveTo: 'out.st'.
  d message printNl.
  ((Fs read: '/cs/out.st') = c gnuText) printNl.

  "--- Browser (calcul par ToolJob : délai de grâce allongé, le résultat arrive pendant l'appel)"
  ToolJob grace: 600000.
  br := Browser openIn: d on: lv.
  ((br menuEntries collect: [:e | e key]) includes: 'Différences avec le système vivant') printNl.
  br showDifferences.
  d message printNl.
  br changesTool window title printNl.
  "un modèle partiel identique au système vivant"
  env := ModelEnvironment named: 'pareil'.
  env base: LiveEnvironment default.
  env load: 'DLive extend [ keep [ ^1 ] ]' unit: 'p.st'.
  br := Browser openIn: d on: env.
  br showDifferences.
  d message printNl.
  (Browser openIn: d) showDifferences.
  d message printNl.
  ToolJob grace: 1000
]
