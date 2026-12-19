"Plans : confiance. Un plan lu par le bac à sable n'est pas fiable : son code Smalltalk s'évalue dans
 le conteneur (ni la session ni le plan), un bloc sh demande confirmation, « tout évaluer » saute ces
 blocs ; faire confiance au plan (session) rend l'exécution dans l'hôte"
Eval [
  | o src u t s d tool ctrl code sh |
  Smalltalk at: #SessionSecret put: 'motdepasse'.
  "60 s : le conteneur compile lui-même les plans (épique #299, étape 7c), bien plus lentement sous
   les variantes du GC ; 3 s seulement pour la boucle sans fin plus bas"
  OutlineSandbox totalMs: 60000.
  "--- confiance par défaut"
  o := Outline title: 'à moi' do: [:n1 |
    n1 code: 'Smalltalk at: #SessionSecret ifAbsent: [#absent]' language: #smalltalk.
    n1 code: 'Transcript showCr: ''sortie''. 6 * 7' language: #smalltalk.
    n1 code: 'echo depuis sh' language: #sh].
  o isTrusted printNl.
  src := o dslString.
  u := Outline fromString: src.
  u isTrusted printNl.
  t := Outline fromTrustedString: src.
  t isTrusted printNl.
  "--- évaluation selon la confiance"
  code := o allSelect: [:n | n isCode].
  (code first evaluateHere) printNl.
  code := u allSelect: [:n | n isCode].
  (code first evaluateHere) printNl.
  ((code at: 2) evaluateHere) printNl.
  (code first needsConfirmation) printNl.
  ((code at: 3) needsConfirmation) printNl.
  ((code at: 3) evaluateHere) printNl.
  ((code at: 3) evaluate) printNl.
  "le code isolé ne peut rien modifier dans la session"
  (OutlineSandbox evaluateCode: 'Smalltalk at: #Pirate put: 1') printNl.
  (OutlineSandbox evaluateCode: 'Object subclass: #Pirate') printNl.
  OutlineSandbox totalMs: 3000.
  (OutlineSandbox evaluateCode: '[true] whileTrue') printNl.
  OutlineSandbox totalMs: 60000.
  (Smalltalk includesKey: #Pirate) printNl.
  "--- outil"
  Fs mkdir: '/t'. Fs chdir: '/t'.
  o saveTo: '/t/plan.st'.
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  tool := OutlineTool openIn: d file: 'plan.st'.
  tool window title printNl.
  tool outline isTrusted printNl.
  "Ctrl-D sur du Smalltalk : dans le conteneur"
  tool tree selectNode: tool outline children first.
  ctrl value: $d.
  tool outline children first result printNl.
  "Ctrl-D sur du sh : confirmation (n = rien)"
  sh := tool outline children last.
  tool tree selectNode: sh.
  ctrl value: $d.
  d message printNl.
  d handleEvent: $n value.
  sh result printNl.
  ctrl value: $d.
  d handleEvent: $o value.
  sh result printNl.
  "tout évaluer : sh sauté"
  sh result: nil.
  "le calcul fini dans le délai de grâce (sinon il continue en arrière-plan) : lent sous les variantes du GC"
  ToolJob grace: 600000.
  tool evaluateAll.
  ToolJob grace: 1000.
  d message printNl.
  sh result printNl.
  ((tool outline allSelect: [:n | n isCode]) collect: [:n | n result]) asArray printNl.
  "faire confiance au plan (menu) : le code s'exécute dans la session"
  ((tool menuEntries detect: [:e | e key = 'Plan']) value collect: [:e | e key]) last printNl.
  tool trustOutline.
  d handleEvent: $o value.
  tool outline isTrusted printNl.
  tool window title printNl.
  tool tree selectNode: tool outline children first.
  ctrl value: $d.
  tool outline children first result printNl.
  ((tool menuEntries detect: [:e | e key = 'Plan']) value collect: [:e | e key]) last printNl.
  "rouvrir le fichier : de nouveau non fiable"
  (OutlineTool openIn: d file: 'plan.st') outline isTrusted printNl
]
