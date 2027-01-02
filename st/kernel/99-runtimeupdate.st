"Mise à jour à chaud du runtime, validée avant la bascule (runtime vivant : piste 1, #117 ; tour
 sûre, piste 4, #120 ; docs/journal/recherche/runtime-vivant/).

 Un changement du runtime est l'une de ces formes, sans compiler de Lisp (épique #299, étape 10g-3) :
 - une méthode d'un module du runtime remplacée (module:method:, SysRuntimePatch : vérifiée par les
   types, compilée par SysCompiler, l'entrée de son nom Lisp change en saut vers elle) ;
 - un transfert de l'état d'un service (named:transfer: : corps d'une méthode du dialecte, exécuté
   une fois par SysCompiler evaluate:, nouvelle table, listes recopiées) ;
 - des invariants du runtime rompus (breaking: , RuntimeInvariant break:).
 Il est d'abord appliqué dans une VM enfant ; une autre copie, intacte, sert de référence ; les deux
 partent du même instantané de l'hôte et rejouent la même charge déterministe. Critère strict, sans
 annoter d'écart : mêmes résultats, et tas cohérent dans le candidat après une collecte complète
 (heap-verify). Seulement alors le changement est appliqué chez l'hôte, et la pause mesurée.

 L'hôte ne s'arrête jamais : la validation tourne sur l'ancien runtime (le niveau méta), le
 changement seulement dans l'enfant ; un changement fatal (recherche des méthodes cassée, boucle)
 ne tue que l'enfant, le refus est rapporté.

 Ancien code encore actif : une activation déjà commencée (la boucle run-fast! de l'interpréteur,
 un run! englobant) garde son code. La bascule relance la boucle (run-retune!) ; un transfert d'état
 doit rester correct pour l'ancien code qui tourne encore (un cache plus grand l'est : l'ancien
 masque n'atteint qu'une partie de la table, chaque entrée vérifie sa clé).

 u := RuntimeUpdate methodCacheSize: 8192.
 u validate.          rapport : accepté ou non, raison, durées
 u apply.             chez l'hôte, seulement après une validation acceptée ; pause en µs"
Object subclass: RuntimeUpdate [
  | name transfer patch breaking workload timeoutMs report pauseMicros |

  "transfert de l'état d'un service : le corps d'une méthode du dialecte (temporaires, instructions,
   ^valeur), exécuté une fois par SysCompiler evaluate:"
  RuntimeUpdate class >> named: aString transfer: aBody [ ^self new setName: aString transfer: aBody ]
  "une méthode d'un module du runtime en Smalltalk système remplacée (SysRuntimePatch, étape 9 de
   l'épique #299) : vérifiée par les types, compilée par SysCompiler"
  RuntimeUpdate class >> module: aSymbol method: aString [
    ^(self named: aSymbol , ' ' , (SysRuntimePatch headerOf: aString) transfer: nil) setPatch: (SysRuntimePatch module: aSymbol method: aString)
  ]
  "invariants du runtime rompus (RuntimeInvariant break:) : leurs dépendants désoptimisés"
  RuntimeUpdate class >> breaking: anArray [
    ^(self named: 'invariants rompus ' , anArray printString transfer: nil) setBreaking: anArray
  ]

  "aString où chaque occurrence de old est remplacée par new"
  RuntimeUpdate class >> text: aString replacing: old with: new [
    | out i j |
    out := WriteStream on: String new.
    i := 1.
    [(j := aString indexOfSubstring: old startingAt: i) > 0] whileTrue: [
      out nextPutAll: (aString copyFrom: i to: j - 1); nextPutAll: new.
      i := j + old size].
    out nextPutAll: (aString copyFrom: i to: aString size).
    ^out contents
  ]

  "--- changements préparés (piste 1)"

  "cache global des méthodes de n entrées (puissance de 2) : nouvelle table, entrées valides
   rangées de nouveau (transfert) ; mc-size n'est pliée par aucun code (le dialecte la relit)"
  RuntimeUpdate class >> methodCacheSize: n [
    ^self named: 'cache des méthodes ' , n printString transfer: (self methodCacheTransfer: n mutated: false)
  ]
  "mutation volontaire : le transfert range dans chaque entrée la méthode de l'entrée suivante"
  RuntimeUpdate class >> mutatedMethodCacheSize: n [
    ^self named: 'cache des méthodes ' , n printString , ' (transfert faux)' transfer: (self methodCacheTransfer: n mutated: true)
  ]
  RuntimeUpdate class >> methodCacheTransfer: n mutated: aBoolean [
    | src |
    (n isInteger and: [n >= 64 and: [(n bitAnd: n - 1) = 0]]) ifFalse: [^self error: 'taille du cache : une puissance de 2, au moins 64'].
    src := '| old oldSize new i e base moved |
old := Lisp at: ''mc-data''.
oldSize := Lisp at: ''mc-size''.
new := Lisp call: ''xmalloc'' with: N * 32.
Memory fill: new words: N * 4 with: 0.
i := 0.
moved := 0.
[i < oldSize] whileTrue: [
  e := old + (i * 32).
  (Memory at: e + 24) = (Lisp at: ''mc-epoch'') ifTrue: [
    base := new + (((((Memory at: e) bitXor: (Memory at: e + 8)) >> 4) bitAnd: N - 1) << 5).
    Memory at: base put: (Memory at: e).
    Memory at: base + 8 put: (Memory at: e + 8).
    Memory at: base + 16 put: METHOD.
    Memory at: base + 24 put: (Lisp at: ''mc-epoch'').
    moved := moved + 1].
  i := i + 1].
Lisp at: ''mc-data'' put: new.
Lisp at: ''mc-size'' put: N.
^moved'.
    src := self text: src replacing: 'N' with: n printString.
    ^self text: src replacing: 'METHOD' with: (aBoolean
      ifTrue: ['(Memory at: old + ((((i + 1) bitAnd: oldSize - 1) * 32) + 16))']
      ifFalse: ['(Memory at: e + 16)'])
  ]
  "mutation volontaire : le retour recycle aussi un contexte échappé (capturé par une closure)"
  RuntimeUpdate class >> mutatedContextRecycling [
    | src new |
    "(#678, #704) the test of the header, escaped bit 128 included, is (meta bitAnd: 255) = 0, in
     ctx-recyclable?, inlined by do-return! and run-fast!: the patch recompiles both"
    src := (RuntimeFunctionMirror named: 'ctx-recyclable?') source.
    new := self text: src replacing: '(meta bitAnd: 255) = 0' with: '(meta bitAnd: 127) = 0'.
    new = src ifTrue: [^self error: 'ctx-recyclable? : test de l''échappement introuvable'].
    ^self module: #SysRtInterp method: new
  ]
  "mutation fatale (piste 4) : la recherche des méthodes ne trouve plus rien ; le message suivant
   ne peut plus être envoyé"
  RuntimeUpdate class >> fatalLookup [
    ^self module: #SysRtObject method: 'lookup: c sel: sel [
    <lisp: ''lookup''>
    <returns: ''Oop''>
    <arg: #sel type: ''Oop''>
    ^(0) as: ''Oop''
  ]'
  ]

  "charge rejouée par défaut : déterministe, sans heure, sans identityHash (un changement du
   runtime peut changer l'ordre des allocations, donc les oid : grandeur qu'il a le droit de
   changer) ; envois sur beaucoup de classes et de sélecteurs (cache des méthodes), closures
   (contextes échappés), retours non locaux, exceptions, ensure:, collectes"
  RuntimeUpdate class >> defaultWorkload [
    ^'| d s sorted adders sum objs texts found err ens big |
d := Dictionary new.
1 to: 400 do: [:i | d at: i printString put: i * i].
s := 0.
d keysAndValuesDo: [:k :v | s := s + v + k size].
sorted := ((1 to: 300) collect: [:i | (i * 7919) \\ 1009]) asSortedCollection asArray.
adders := (1 to: 60) collect: [:i | [:x | x + i]].
sum := adders inject: 0 into: [:acc :b | acc + (b value: acc \\ 97)].
objs := {3. 4.5. 2/3. ''texte''. #symbole. $c. nil. true. 1 -> 2. #(1 $a ''b''). 1000000000000000000000. OrderedCollection new. Set new. 1.0e10}.
texts := objs collect: [:o | o printString , o class name , o hash class name].
found := (1 to: 1000) detect: [:i | i * i > 5000] ifNone: [0].
err := [1 / 0] on: ZeroDivide do: [:e | e return: -1].
ens := 0.
[[ens := ens + 1. Error signal: ''x''] ensure: [ens := ens + 10]] on: Error do: [:e | ens := ens + 100].
big := (1 to: 2000) collect: [:i | Array new: i \\ 7 + 1].
Smalltalk gcAtOnce.
{s. sorted hash. sum. (texts inject: '''' into: [:a :t | a , t]) size.
  found. err. ens. big inject: 0 into: [:a :x | a + x size]} printString'
  ]

  setName: aString transfer: aBody [
    name := aString.
    transfer := aBody.
    workload := self class defaultWorkload.
    "délai de chaque rejeu : un correctif de module recompile en analysant tout le programme du
     runtime (85 s virtuelles déjà, bien plus sous les variantes du GC à petits pas)"
    timeoutMs := 600000
  ]
  setPatch: aPatch [ patch := aPatch ]
  setBreaking: anArray [ breaking := anArray ]
  name [ ^name ]
  transfer [ ^transfer ]
  patch [ ^patch ]
  breaking [ ^breaking ]
  workload [ ^workload ]
  "texte Smalltalk (corps d'un bloc : temporaires, instructions) qui rend une valeur copiable"
  workload: aString [ workload := aString ]
  timeoutMs: ms [ timeoutMs := ms ]
  report [ ^report ]
  pauseMicros [ ^pauseMicros ]
  printOn: aStream [ aStream nextPutAll: 'RuntimeUpdate '; print: name ]

  "--- application"

  "applique le changement dans la VM où tourne ce code, puis relance la boucle de l'interpréteur
   (run-fast! reprend sur son nouveau code au prochain gestionnaire) ; SysCompileError s'il ne
   compile pas"
  install [
    | r |
    patch notNil ifTrue: [r := patch install].
    breaking notNil ifTrue: [breaking do: [:n | (RuntimeInvariant named: n) break: 'mise à jour ' , name]].
    transfer notNil ifTrue: [r := SysCompiler evaluate: transfer].
    LispEnvironment runtime call: 'run-retune!'.
    ^r
  ]

  "expression évaluée dans un enfant : {µs de la bascule. résultat de la charge. µs de la charge.
   heap-verify après une collecte complète}"
  replayExpression: installing [
    ^'| t0 t1 w h | t0 := Delay clock. ' ,
      (installing ifTrue: [self creationExpression , ' install. '] ifFalse: ['']) ,
      't1 := Delay clock. w := [' , workload , '] value. Smalltalk gcAtOnce. h := LispEnvironment runtime call: ''heap-verify''. {t1 - t0. w. Delay clock - t1. h}'
  ]

  "expression qui refait ce changement (dans une VM enfant)"
  creationExpression [
    patch notNil ifTrue: [^'(RuntimeUpdate module: ' , (Changes literal: patch moduleName) , ' method: ' , (Changes literal: patch methodSource) , ')'].
    breaking notNil ifTrue: [^'(RuntimeUpdate breaking: #(' , (breaking inject: '' into: [:a :n | a isEmpty ifTrue: [n printString] ifFalse: [a , ' ' , n printString]]) , '))'].
    ^'(RuntimeUpdate named: ' , (Changes literal: name) , ' transfer: ' , (Changes literal: transfer) , ')'
  ]
  "rejoue dans w : la réponse, ou le texte de l'échec (enfant mort, erreur) ; w est détruit ensuite"
  replayIn: w installing: aBoolean [
    ^[[w evaluate: (self replayExpression: aBoolean) timeoutMs: timeoutMs]
        on: WorldError do: [:e | e messageText]]
      ensure: [w kill]
  ]

  "valide le changement dans des VM enfants (l'hôte n'est pas touché) ; rend le rapport. La
   référence est une copie de l'hôte ; le candidat, une copie de la référence faite avant tout
   rejeu : même instantané"
  validate [
    | t0 ref cand refResult candResult |
    t0 := Delay clock.
    report := RuntimeUpdateReport new update: self.
    ref := VmWorld new.
    [ref evaluate: 'nil'.
     ref pause.
     cand := VmWorld cloneOf: ref]
      ifCurtailed: [ref kill].
    candResult := self replayIn: cand installing: true.
    refResult := self replayIn: ref installing: false.
    report reference: refResult candidate: candResult micros: Delay clock - t0.
    ^report
  ]

  "applique chez l'hôte un changement validé et accepté ; rend la pause (µs)"
  apply [
    | t0 |
    (report notNil and: [report accepted]) ifFalse: [^self error: 'changement non validé, ou refusé : ' , (report ifNil: ['pas de validation'] ifNotNil: [:r | r reason])].
    t0 := Delay clock.
    self install.
    pauseMicros := Delay clock - t0.
    report pauseMicros: pauseMicros.
    ^pauseMicros
  ]

  "valide puis, si c'est accepté, applique ; rend le rapport"
  validateAndApply [
    self validate accepted ifTrue: [self apply].
    ^report
  ]
]

"Résultat d'une validation : accepté ou non (raison), réponses de la référence et du candidat,
 durées (µs : horloge virtuelle dans les harnais, réelle sinon)"
Object subclass: RuntimeUpdateReport [
  | update accepted reason reference candidate validationMicros pauseMicros |
  update: anUpdate [ update := anUpdate. accepted := false. reason := 'pas encore validé' ]
  update [ ^update ]
  accepted [ ^accepted ]
  reason [ ^reason ]
  reference [ ^reference ]
  candidate [ ^candidate ]
  "résultats de la charge (nil : rejeu en échec)"
  referenceResult [ ^reference isArray ifTrue: [reference at: 2] ifFalse: [nil] ]
  candidateResult [ ^candidate isArray ifTrue: [candidate at: 2] ifFalse: [nil] ]
  "µs de toute la validation (instantané, deux copies, deux rejeux)"
  validationMicros [ ^validationMicros ]
  "µs de la bascule dans le candidat, puis du rejeu de la charge chez la référence et le candidat"
  installMicros [ ^candidate isArray ifTrue: [candidate first] ifFalse: [nil] ]
  referenceReplayMicros [ ^reference isArray ifTrue: [reference at: 3] ifFalse: [nil] ]
  candidateReplayMicros [ ^candidate isArray ifTrue: [candidate at: 3] ifFalse: [nil] ]
  "µs de la bascule chez l'hôte (après apply)"
  pauseMicros [ ^pauseMicros ]
  pauseMicros: n [ pauseMicros := n ]
  reference: r candidate: c micros: n [
    reference := r.
    candidate := c.
    validationMicros := n.
    accepted := false.
    reference isArray ifFalse: [^reason := 'référence en échec (charge à revoir) : ' , reference printString].
    (reference at: 4) = 0 ifFalse: [^reason := 'tas incohérent avant le changement : ' , (reference at: 4) printString].
    candidate isArray ifFalse: [^reason := 'candidat en échec : ' , candidate printString].
    (candidate at: 2) = (reference at: 2) ifFalse: [^reason := 'résultats différents : ' , (candidate at: 2) printString , ' au lieu de ' , (reference at: 2) printString].
    (candidate at: 4) = 0 ifFalse: [^reason := 'tas incohérent après le rejeu : ' , (candidate at: 4) printString].
    accepted := true.
    reason := 'mêmes résultats, tas cohérent'
  ]
  printOn: aStream [
    aStream nextPutAll: (accepted ifTrue: ['accepté : '] ifFalse: ['refusé : ']); nextPutAll: reason
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Changes Delay LispEnvironment Object RuntimeFunctionMirror RuntimeInvariant String SysCompiler SysRuntimePatch
  VmWorld WorldError WriteStream"
