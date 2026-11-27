"Vats légers, étape 4c : primitives d'autorité refusées dans un processus d'un vat léger, même pour
 du code de l'hôte qu'il exécute (vat run: [...]) et pour les processus qu'il crée ; ni <primitive:>
 ni thisContext dans le code d'un vat."
Eval [
  | vat res other |
  vat := Vat light: 'd'.
  other := Vat light: 'o' view: (VatView standard allow: #subclass:; yourself).
  res := [:blk | [(vat run: blk) wait printString] on: BrokenPromise do: [:e |
    'refusé (' , (e reason isString ifTrue: [e reason] ifFalse: [e reason class name]) , ')']].
  '--- refusé dans le vat' displayNl.
  {'Smalltalk at:' -> [Smalltalk at: #Object].
   'Smalltalk at:put:' -> [Smalltalk at: #VdEvil put: 3].
   'allInstances' -> [Object allInstances size].
   'allProcesses' -> [Process allProcesses size].
   'allClasses' -> [Smalltalk primAllClasses size].
   'Compiler evaluate:' -> [Compiler evaluate: '1 + 1'].
   'becomeForward:' -> [(Array with: 'a' copy) primBecomeForward: (Array with: 'b' copy)].
   'VmWorld new' -> [VmWorld new].
   'fichiers' -> [Fs cwd].
   'timeSlice:' -> [Processor timeSlice: 0].
   'Lisp' -> [Lisp functionCount].
   'StructureMirror' -> [StructureMirror primSystem].
   'VatSymbols imports: (non importé)' -> [VatSymbols imports: {Symbol globalNamed: 'subclass:'}].
   'VatSymbols imports: (importé)' -> [(VatSymbols imports: #(#size)) imports].
   'compile (sans vue)' -> [Compiler primCompile: '1' for: nil].
   'compile (vue, autre table)' -> [Compiler primCompile: '1' for: nil view: #() symbols: other symbols].
   'processus du vat' -> [| p r s | r := #rien. s := Semaphore new. p := [r := {p vat == Vat current. [Smalltalk at: #Object. #permis] on: Error do: [:e | #refuse]}. s signal] newProcess. p resume. s wait. r]}
  do: [:a | (a key , ' : ' , (res value: a value)) displayNl].
  '--- Transcript : rien n''est écrit' displayNl.
  (res value: [Transcript showCr: 'NE DOIT PAS PARAITRE'. #fait]) displayNl.
  '--- permis dans le vat' displayNl.
  (res value: [(OrderedCollection new addAll: (1 to: 100); yourself) size]) displayNl.
  (res value: [[1 / 0] on: ZeroDivide do: [:e | e return: 7]]) displayNl.
  (res value: [| x | x := 0. [x := 1] ensure: [x := x + 10]. x]) displayNl.
  (res value: [(Delay forMilliseconds: 1) wait. #attendu]) displayNl.
  (res value: [('abc' , 'def') reverse]) displayNl.
  (res value: [(Compiler compile: '3 * 4' for: nil view: #() symbols: Vat current symbols) valueWithReceiver: nil]) displayNl.
  ((vat evaluate: '#(1 2 3) collect: [:e | e * e]') wait) printNl.
  '--- le code du vat' displayNl.
  ([vat evaluate: 'thisContext'] on: LinkError do: [:e | e messageText]) displayNl.
  ([vat evaluate: '<primitive: 81> 3'] on: CompileError do: [:e | e messageText]) displayNl.
  '--- l''hôte n''est pas touché' displayNl.
  ((Smalltalk at: #Object) == Object) printNl.
  (Smalltalk includesKey: #VdEvil) printNl.
  ((Compiler evaluate: '1 + 1') = 2) printNl.
  vat stop. other stop
]
