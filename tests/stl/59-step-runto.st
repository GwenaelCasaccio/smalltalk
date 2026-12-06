"primRunTo: armé depuis le cadre plancher (comme Debugger class>>debug:) : un changement de
 processus entre l'armement et l'appel du bloc ramène dans le plancher (ctx-cache! pose le piège) ;
 le suivi ne doit pas être coupé avant d'être entré dans le bloc (avant : l'arrêt était perdu,
 selon le rythme des tranches)"
Object subclass: StepProbe [
  StepProbe class >> debug: aBlock [
    | home r |
    [nil] fork.
    home := (aBlock instVarAt: 1) homeContext method.
    DebugSession primRunTo: (aBlock method lineAt: 0) method: home floor: self primContext.
    Processor yield.
    r := aBlock value.
    DebugSession primStepOff.
    ^r
  ]
]
Eval [
  | old r |
  Smalltalk at: #StepHits put: 0.
  old := DebugSession primStopBlock: [Smalltalk at: #StepHits put: (Smalltalk at: #StepHits) + 1].
  r := StepProbe debug: [3 + 4].
  DebugSession primStopBlock: old.
  {r. Smalltalk at: #StepHits} printNl
]
