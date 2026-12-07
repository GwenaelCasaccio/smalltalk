"Capacités qui gardent les primitives refusées dans un vat léger (plan des applications en vats
 légers, étape 1) : racine donnée une fois, infalsifiable, grant: par genre, atténuation, révocation,
 code d'un vat jamais servi par un grant: de l'hôte (rappel), les deux compilateurs marquent le code
 d'un vat."
Object subclass: CapProbe [
  "lit un fichier sous les droits d'une capacité (code de l'hôte)"
  read: aCap [ ^aCap grant: [Fs read: '/cap.txt'] ]
]
Eval [
  | try root v done r inVat out sys view vat mod cls probe m blk |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  Fs write: '/cap.txt' with: 'secret'.
  root := Capability system.
  '--- racine' displayNl.
  {root isRoot. root printString. Capability primSystem. root kinds size} printNl.
  '--- infalsifiable' displayNl.
  (try value: [Capability basicNew]) displayNl.
  (try value: [root shallowCopy == root]) displayNl.
  (try value: [root instVarAt: 3 put: true]) displayNl.
  (try value: [Capability subclass: #FakeCap]) displayNl.
  (try value: [root revoke]) displayNl.
  (try value: [root attenuateTo: #fly]) displayNl.
  "un processus du vat ; issue du bloc (ou l'erreur)"
  v := Vat light: 'cap'.
  done := Semaphore new.
  inVat := [:aBlock | | p |
    r := nil.
    p := v newProcess: [r := try value: aBlock. done signal].
    p resume. done wait. r].
  '--- dans un vat : refusé, sauf sous un grant: qui permet le genre' displayNl.
  (inVat value: [Fs read: '/cap.txt']) displayNl.
  (inVat value: [root grant: [Fs read: '/cap.txt']]) displayNl.
  (inVat value: [CapProbe new read: root]) displayNl.
  (inVat value: [Capability system]) printNl.
  sys := root attenuateTo: #system.
  out := root attenuateTo: #(#output #globals).
  {sys kinds. out kinds. (sys attenuateTo: #(#system #output)) kinds. sys printString} printNl.
  (inVat value: [sys grant: [Fs read: '/cap.txt']]) displayNl.
  (inVat value: [out grant: [Fs read: '/cap.txt']]) displayNl.
  (inVat value: [out grant: [(Smalltalk at: #Transcript) == Transcript]]) displayNl.
  "un grant: emboîté : le plus proche qui permet le genre suffit"
  (inVat value: [sys grant: [out grant: [Fs read: '/cap.txt']]]) displayNl.
  "un processus créé pendant le grant: n'en hérite pas (son cadre n'est pas sur sa pile)"
  (inVat value: [| s x | s := Semaphore new. sys grant: [[x := try value: [Fs read: '/cap.txt']. s signal] fork]. s wait. x]) displayNl.
  '--- révocation (et ce qui en vient)' displayNl.
  m := sys attenuateTo: #system.
  sys revoke.
  {sys isRevoked. m isRevoked. m kinds. sys printString} printNl.
  (inVat value: [m grant: [Fs read: '/cap.txt']]) displayNl.
  (try value: [sys attenuateTo: #system]) displayNl.
  "l'hôte n'en a pas besoin"
  (root grant: [Fs read: '/cap.txt']) displayNl.
  '--- globale d''un do-it créée par le compilateur Smalltalk (237) : sous un grant: de #compile' displayNl.
  (inVat value: [StCompiler primGlobalAt: #CapNewGlobal create: true]) displayNl.
  (inVat value: [(root attenuateTo: #output) grant: [StCompiler primGlobalAt: #CapNewGlobal create: true]]) displayNl.
  (inVat value: [(StCompiler primGlobalAt: #CapNewGlobal create: false) printString]) displayNl.
  (inVat value: [(root attenuateTo: #compile) grant: [(StCompiler primGlobalAt: #CapNewGlobal create: true) key]]) printNl.
  (inVat value: [(StCompiler primGlobalAt: #CapNewGlobal create: false) key]) printNl.
  '--- le code d''un vat n''est jamais servi par un grant:' displayNl.
  view := VatView standard.
  view allow: #show:.
  vat := Vat light: 'mod' view: view.
  mod := VatModule named: 'Rappel' source: 'Object subclass: Echo [
  value: x [ ^x show: ''a'' ]
  value: x value: y [ ^y value ]
]'.
  vat instantiate: mod.
  cls := (vat evaluate: 'Echo') wait.
  probe := cls new.
  ((cls compiledMethodAt: #value:) isVatCode) printNl.
  ((CapProbe compiledMethodAt: #read:) isVatCode) printNl.
  "du code de l'hôte appelé par le code du vat pendant un grant: : refusé (le vat est entre les deux)"
  (inVat value: [root grant: [probe value: nil value: [Fs read: '/cap.txt']]]) displayNl.
  "(la sortie de Transcript show: appelé par le vat est refusée : prim 52 notée)"
  (Vat denialsDuring: [inVat value: [root grant: [probe value: Transcript. #fait]]]) keys asArray printNl.
  (Vat denialsDuring: [inVat value: [root grant: [Transcript show: ''. #fait]]]) keys asArray printNl.
  '--- les deux compilateurs marquent le code d''un vat (méthodes, blocs, do-its)' displayNl.
  m := Compiler primCompile: '[:x | x] value: 3' for: nil view: view bindings symbols: vat symbols.
  {m isVatCode. (m literals detect: [:l | l isKindOf: CompiledMethod]) isVatCode} printNl.
  m := StCompiler compileDoIt: '[:x | x] value: 3' in: UndefinedObject view: view bindings symbols: vat symbols.
  {m isVatCode. (m literals detect: [:l | l isKindOf: CompiledMethod]) isVatCode} printNl.
  m := StCompiler compileDoIt: '[:x | x] value: 3' in: UndefinedObject view: view bindings.
  {m isVatCode. (m literals detect: [:l | l isKindOf: CompiledMethod]) isVatCode} printNl.
  (Compiler evaluate: '3 + 4') printNl.
  v stop. vat stop
]
