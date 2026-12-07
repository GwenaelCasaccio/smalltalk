"Workspace en bac à sable (plan des applications en vats légers, étape 6) : évaluation dans un vat
 léger (vue standard), valeur affichée dans le vat, refus (globales, fichiers, compilation de
 classes), erreurs, interruption ; Workspace placé dans un vat : bac à sable par défaut, droits de
 l'hôte rendus par l'utilisateur"
Eval [
  | v r d ws ctrl typeIn run n |
  v := SandboxEval newVat.
  run := [:src | | x | x := SandboxEval evaluate: src in: v. {x first. (x at: 2) printString}].
  '--- SandboxEval' displayNl.
  (run value: '3 + 4') printNl.
  (run value: '(1 to: 5) inject: 0 into: [:a :b | a + b]') printNl.
  (run value: 'Smalltalk at: #SandboxX put: 1') printNl.
  (Smalltalk includesKey: #SandboxX) printNl.
  (run value: 'Fs read: ''/etc/passwd''') printNl.
  (run value: 'Object subclass: #Evasion') printNl.
  (run value: '1/0') printNl.
  (run value: '3 +') printNl.
  (run value: 'NomInconnu foo') printNl.
  "les classes de l'hôte hors de la vue n'y sont pas ; la valeur est affichée dans le vat"
  (run value: 'Workspace new') printNl.
  (run value: '#(1 $a ''x'' #sym) , (Array with: 3/4)') printNl.
  "Transcript : la sortie est refusée dans le vat"
  (run value: 'Transcript show: ''x''. 5') first printNl.
  "interrompre l'appelant arrête le vat"
  r := nil.
  "(pas un seul Processor yield : l'évaluation doit avoir commencé, et l'arrêt du vat a lieu ensuite)"
  [:p | (Delay forMilliseconds: 50) wait. p terminate] value: [r := SandboxEval evaluate: '[true] whileTrue: []' in: v] fork.
  n := 0.
  [v isDead or: [n > 100]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1].
  v isDead printNl.
  v := SandboxEval newVat.
  (run value: '6 * 7') printNl.
  v stop.
  '--- compiler du code de l''hôte dans un vat : seulement sous un grant: qui permet #compile' displayNl.
  [:hv | | done r2 eval cc co |
    cc := Capability system attenuateTo: #compile. co := Capability system attenuateTo: #output.
    done := Semaphore new.
    eval := [:blk | r2 := nil. (hv newProcess: [r2 := [blk value] on: Error do: [:e | e messageText]. done signal]) resume. done wait. r2].
    (eval value: [Compiler evaluate: '3 + 4']) printNl.
    (eval value: [cc grant: [Compiler evaluate: '3 + 4']]) printNl.
    (eval value: [co grant: [Compiler evaluate: '3 + 4']]) printNl.
    hv stop] value: (Vat forHostCode: 'hôte').
  '--- Workspace' displayNl.
  ctrl := [:c | Key withCtrl: c value].
  typeIn := [:view :str | (Utf8 decode: str) do: [:c | view handleKey: c]].
  d := Desktop on: (Screen width: 100 height: 30).
  ws := Workspace sandboxIn: d.
  {ws isSandboxed. ws window title} printNl.
  typeIn value: ws editor value: '3 + 4'.
  d handleEvent: (ctrl value: $p).
  ws editor text printNl.
  ws editor text: 'Smalltalk at: #SandboxY put: 2'.
  d handleEvent: (ctrl value: $p).
  (ws output text includesSubstring: 'Erreur') printNl.
  (Smalltalk includesKey: #SandboxY) printNl.
  ws inspectIt.
  ws toggleSandbox.
  {ws isSandboxed. ws window title} printNl.
  ws editor text: '3 + 4'.
  d handleEvent: (ctrl value: $p).
  ws editor text printNl.
  d windows copy do: [:w | d forceClose: w].
  '--- placé dans un vat' displayNl.
  Workspace placement: #vat.
  ws := Workspace openIn: d.
  {ws isSandboxed. ws canAskHostEvaluation} printNl.
  "(sans confirmation, Bac à sable demande les droits de l'hôte au lieu de sortir)"
  ws toggleSandbox.
  ws isSandboxed printNl.
  d windows copy do: [:w | d forceClose: w].
  Workspace placement: nil.
  (Workspace openIn: d) isSandboxed printNl.
  d windows copy do: [:w | d forceClose: w]
]
