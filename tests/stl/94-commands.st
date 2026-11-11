"Changesets faits uniquement de commandes Changes : texte (littéraux), application au système vivant
 ou à un modèle, relecture sans exécution (ChangeList fromCommands:), refus, journal, ChangesTool"
Object subclass: CmdA [
  | v |
  v [ ^v ]
  gone [ ^1 ]
]
Eval [
  | nl src cmd cl env r d tool br text |
  nl := String with: (Character value: 10).
  "--- texte des commandes : apostrophes doublées, sources sur plusieurs lignes, symboles"
  (Changes literal: 'l''apostrophe') displayNl.
  src := 'quote [' , nl , '  ^''it''''s''' , nl , ']'.
  cmd := Changes compileCommand: src in: 'CmdA'.
  cmd displayNl.
  (Changes removeSelectorCommand: #at:put: from: 'CmdA class') displayNl.
  (Changes removeSelectorCommand: #+ from: 'CmdA') displayNl.
  (Changes removeSelectorCommand: 'drôle de nom' asSymbol from: 'CmdA') displayNl.
  (Changes defineCommand: 'CmdB' superclass: 'CmdA' instVarNames: #('w') classVars: {'N' -> '1 + 1'. 'M' -> nil}) displayNl.
  (Changes removeClassCommand: 'CmdB') displayNl.
  (Changes defineCommandFor: CmdA) displayNl.
  "chaque commande se relit"
  ((ChangeList fromCommands: cmd) changes first commandArray) printNl.
  ((ChangeList fromCommands: (Changes removeSelectorCommand: 'drôle de nom' asSymbol from: 'CmdA')) changes first selector) printNl.

  "--- application au système vivant"
  Changes compile: src in: 'CmdA'.
  CmdA new quote printNl.
  Changes compile: 'make [ ^self new ]' in: 'CmdA class'.
  CmdA make class printNl.
  Changes removeSelector: #gone from: 'CmdA'.
  (CmdA includesSelector: #gone) printNl.
  Changes defineClass: 'CmdB' superclass: 'CmdA' instVarNames: #('w') classVars: {'N' -> '1 + 1'. 'M' -> nil}.
  (Smalltalk at: #CmdB) allInstVarNames printNl.
  Changes compile: 'n [ ^N ]' in: 'CmdB'.
  (Smalltalk at: #CmdB) new n printNl.
  Changes removeClass: 'CmdB'.
  (Smalltalk includesKey: #CmdB) printNl.
  r := [Changes compile: 'x [ ]' in: 'Inconnue'] on: DeployError do: [:e | e messageText].
  r printNl.
  r := [Changes compile: 'x [ ^zzz ]' in: 'CmdA'] on: DeployError do: [:e | e messageText].
  r printNl.
  r := [Changes removeClass: 'Inconnue'] on: DeployError do: [:e | e messageText].
  r printNl.

  "--- la même chose sur un modèle : le système vivant ne change pas"
  env := ModelEnvironment fromLive.
  Changes on: env do: [
    Changes compile: 'onlyInModel [ ^#m ]' in: 'CmdA'.
    Changes defineClass: 'CmdM' superclass: 'Object' instVarNames: #() classVars: {}.
    Changes removeSelector: #v from: 'CmdA'].
  ((env classNamed: 'CmdA') includesSelector: #onlyInModel) printNl.
  ((env classNamed: 'CmdA') includesSelector: #v) printNl.
  (env classNamed: 'CmdM') notNil printNl.
  (CmdA includesSelector: #onlyInModel) printNl.
  (CmdA includesSelector: #v) printNl.
  (Smalltalk includesKey: #CmdM) printNl.
  Changes target printNl.

  "--- aller-retour : différences → commandes → relecture → application → plus de différence"
  cl := ChangeList from: LiveEnvironment default to: env.
  text := cl gnuText.
  ((text lines reject: [:l | l isEmpty]) allSatisfy: [:l | l startsWith: 'Eval [ Changes ']) printNl.
  cl := ChangeList fromCommands: text.
  cl isCommandList printNl.
  (cl changes collect: [:c | c label]) asArray printNl.
  (cl changes detect: [:c | c kind == #compile]) displayText printNl.
  cl applyCommands printNl.
  (ChangeList from: LiveEnvironment default to: env) isEmpty printNl.
  CmdA new onlyInModel printNl.

  "--- refus : ce qui n'est pas une commande à arguments littéraux ; arrêt à la première erreur"
  r := [ChangeList fromCommands: 'CmdA extend [ x [ ] ]'] on: DeployError do: [:e | e messageText].
  r printNl.
  r := [ChangeList fromCommands: 'Eval [ Transcript showCr: ''x'' ]'] on: DeployError do: [:e | e messageText].
  r printNl.
  r := [ChangeList fromCommands: 'Eval [ Changes compile: (Smalltalk at: #X) in: ''CmdA'' ]'] on: DeployError do: [:e | e messageText].
  r printNl.
  r := [ChangeList fromCommands: (Changes compileCommand: 'a [ ]' in: 'CmdA') , 'Eval [ Changes removeClass: ''A''. 3 ]'] on: DeployError do: [:e | e messageText].
  r printNl.
  r := [ChangeList fromCommands: 'Eval [ Changes oops: 1 ]'] on: DeployError do: [:e | e messageText].
  r printNl.
  cl := ChangeList fromCommands: (Changes compileCommand: 'p1 [ ^1 ]' in: 'CmdA') ,
    (Changes compileCommand: 'p2 [ ^2 ]' in: 'Inconnue') , (Changes compileCommand: 'p3 [ ^3 ]' in: 'CmdA').
  r := [cl applyCommands] on: DeployError do: [:e | e messageText].
  r printNl.
  (Array with: (CmdA includesSelector: #p1) with: (CmdA includesSelector: #p3)) printNl.

  "--- journal : uniquement des commandes, relisibles et rejouables"
  ChangeLog path: '/cl.st'; clear; enabled: true.
  CmdA compile: 'logged [ ^''l'' ]'.
  CmdA removeSelector: #logged.
  Object subclass: #CmdLog.
  (Smalltalk at: #CmdLog) instanceVariableNames: 'q'.
  ChangeLog enabled: false.
  ChangeLog contents displayNl.
  (ChangeList fromCommands: ChangeLog contents) size printNl.

  "--- ChangesTool : ouvrir un changeset enregistré, l'appliquer"
  d := Desktop on: (Screen width: 100 height: 30).
  Fs write: '/cs.st' with: (Changes compileCommand: 'fromFile [ ^#fichier ]' in: 'CmdA').
  tool := ChangesTool openIn: d file: '/cs.st'.
  tool window title printNl.
  tool list labels asArray printNl.
  tool text text printNl.
  tool confirmApply.
  d handleEvent: $o value.
  d message printNl.
  CmdA new fromFile printNl.
  Fs write: '/bad.st' with: 'CmdA extend [ x [ ] ]'.
  (ChangesTool openIn: d file: '/bad.st') printNl.
  d message printNl.
  "Browser : menu « Ouvrir un changeset… »"
  br := Browser openIn: d.
  ((br menuEntries collect: [:e | e key]) includes: 'Ouvrir un changeset…') printNl.
  br openChangeset.
  d overlay label printNl.
  '/cs.st' do: [:ch | d handleEvent: ch value].
  d handleEvent: Key enter.
  d active title printNl
]
