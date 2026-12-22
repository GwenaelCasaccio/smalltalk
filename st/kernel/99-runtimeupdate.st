"Mise à jour à chaud du runtime, validée avant la bascule (runtime vivant : piste 1, #117 ; tour
 sûre, piste 4, #120 ; docs/journal/recherche/runtime-vivant/).

 Un changement du runtime est du Lisp : des définitions (fonctions du runtime remplacées, compilées
 en unité avec la qualité du code du démarrage), puis au niveau principal le transfert de l'état du
 service (nouvelle table, listes recopiées). Il est d'abord appliqué dans une VM enfant ; une autre
 copie, intacte, sert de référence ; les deux partent du même instantané de l'hôte et rejouent la
 même charge déterministe. Critère strict, sans annoter d'écart : mêmes résultats, et tas cohérent
 dans le candidat après une collecte complète (heap-verify). Seulement alors le changement est
 appliqué chez l'hôte, et la pause mesurée.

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
  | name lisp patch workload timeoutMs report pauseMicros |

  RuntimeUpdate class >> named: aString lisp: lispSource [ ^self new setName: aString lisp: lispSource ]
  "une méthode d'un module du runtime en Smalltalk système remplacée (SysRuntimePatch, étape 9 de
   l'épique #299) : vérifiée par les types, compilée par SysCompiler"
  RuntimeUpdate class >> module: aSymbol method: aString [
    ^(self named: aSymbol , ' ' , (SysRuntimePatch headerOf: aString) lisp: '') setPatch: (SysRuntimePatch module: aSymbol method: aString)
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

  "--- changements préparés (piste 1) : deux services, chacun avec transfert de son état"

  "cache global des méthodes de n entrées (puissance de 2) : nouvelle table, entrées valides
   rangées de nouveau (transfert) ; mc-size écrite : ses lecteurs pliés sont recompilés"
  RuntimeUpdate class >> methodCacheSize: n [
    ^self named: 'cache des méthodes ' , n printString lisp: (self methodCacheLisp: n mutated: false)
  ]
  "mutation volontaire : le transfert range dans chaque entrée la méthode de l'entrée suivante"
  RuntimeUpdate class >> mutatedMethodCacheSize: n [
    ^self named: 'cache des méthodes ' , n printString , ' (transfert faux)' lisp: (self methodCacheLisp: n mutated: true)
  ]
  RuntimeUpdate class >> methodCacheLisp: n mutated: aBoolean [
    | src |
    (n isInteger and: [n >= 64 and: [(n bitAnd: n - 1) = 0]]) ifFalse: [^self error: 'taille du cache : une puissance de 2, au moins 64'].
    src := '(define (runtime-update-transfer!)
  (let ((old mc-data) (old-size mc-size) (new (xmalloc (* N 32))) (i 0) (e 0) (base 0) (moved 0))
    (fill-words! new (+ new (* N 32)) 0)
    (while (< i old-size)
      (set! e (+ old (* i 32)))
      (if (= (load (+ e 24)) mc-epoch)
          (begin
            (set! base (+ new (<< (& (>> (^ (load e) (load (+ e 8))) 4) (- N 1)) 5)))
            (store base (load e))
            (store (+ base 8) (load (+ e 8)))
            (store (+ base 16) METHOD)
            (store (+ base 24) mc-epoch)
            (set! moved (+ moved 1))))
      (set! i (+ i 1)))
    (set! mc-data new)
    (set! mc-size N)
    moved))
(runtime-update-transfer!)'.
    src := self text: src replacing: 'N' with: n printString.
    ^self text: src replacing: 'METHOD' with: (aBoolean
      ifTrue: ['(load (+ old (+ (* (& (+ i 1) (- old-size 1)) 32) 16)))']
      ifFalse: ['(load (+ e 16))'])
  ]

  "listes libres des contextes recyclés pour les tailles < n (au lieu de 64) : nouveau vecteur, listes
   recopiées (transfert) ; ctx-free-max écrite : l'allocation et le retour, qui l'avaient pliée,
   sont recompilés"
  RuntimeUpdate class >> contextFreeLists: n [
    | src |
    (n isInteger and: [n >= 16]) ifFalse: [^self error: 'au moins 16 listes'].
    src := '(define (runtime-update-transfer!)
  (let ((new (xmalloc (* 8 N))) (i 0) (k (min ctx-free-max N)))
    (mem-fill! new N 0)
    (while (< i k) (aset! new i (aref ctx-free i)) (set! i (+ i 1)))
    (set! ctx-free new)
    (set! ctx-free-max N)
    k))
(runtime-update-transfer!)'.
    ^self named: 'listes des contextes ' , n printString lisp: (self text: src replacing: 'N' with: n printString)
  ]
  "mutation volontaire : le retour recycle aussi un contexte échappé (capturé par une closure)"
  RuntimeUpdate class >> mutatedContextRecycling [
    | f src |
    "le Lisp d'origine : do-return! est servie par le module SysRtInterp de l'objet de l'amorçage"
    f := (LispEnvironment runtime functionNamed: '(lisp) do-return!') ifNil: [LispEnvironment runtime functionNamed: 'do-return!'].
    src := self text: f source replacing: '(= (& meta meta-escaped) 0)' with: '1'.
    src = f source ifTrue: [^self error: 'do-return! : test de l''échappement introuvable'].
    ^self named: 'retour des contextes (échappés recyclés)' lisp: src
  ]
  "mutation fatale (piste 4) : la recherche des méthodes ne trouve plus rien ; le message suivant
   ne peut plus être envoyé"
  RuntimeUpdate class >> fatalLookup [
    ^self named: 'recherche des méthodes vide' lisp: '(define (lookup c sel) 0)'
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

  setName: aString lisp: lispSource [
    name := aString.
    lisp := lispSource.
    workload := self class defaultWorkload.
    "délai de chaque rejeu : un correctif de module recompile en analysant tout le programme du
     runtime (85 s virtuelles déjà, bien plus sous les variantes du GC à petits pas)"
    timeoutMs := 600000
  ]
  setPatch: aPatch [ patch := aPatch ]
  name [ ^name ]
  lisp [ ^lisp ]
  patch [ ^patch ]
  workload [ ^workload ]
  "texte Smalltalk (corps d'un bloc : temporaires, instructions) qui rend une valeur copiable"
  workload: aString [ workload := aString ]
  timeoutMs: ms [ timeoutMs := ms ]
  report [ ^report ]
  pauseMicros [ ^pauseMicros ]
  printOn: aStream [ aStream nextPutAll: 'RuntimeUpdate '; print: name ]

  "--- application"

  "Lisp appliqué : le changement, puis la boucle de l'interpréteur relancée (run-fast! reprend sur
   son nouveau code au prochain gestionnaire)"
  unitSource [ ^lisp , (String with: Character lf) , '(run-retune!)' ]

  "applique le changement dans la VM où tourne ce code ; LispError s'il ne compile pas"
  install [
    | r |
    patch notNil ifTrue: [
      patch install.
      LispEnvironment runtime evaluate: '(run-retune!)'.
      ^patch function].
    r := LispEnvironment primCompile: self unitSource name: 'runtime-update ' , name line: 1.
    LispEnvironment runtime reset.
    (r at: 1) ifFalse: [^LispError new signal: (r at: 2)].
    ^r at: 2
  ]

  "expression évaluée dans un enfant : {µs de la bascule. résultat de la charge. µs de la charge.
   heap-verify après une collecte complète}"
  replayExpression: installing [
    ^'| t0 t1 w h | t0 := Delay clock. ' ,
      (installing ifTrue: [self creationExpression , ' install. '] ifFalse: ['']) ,
      't1 := Delay clock. w := [' , workload , '] value. Smalltalk gcAtOnce. h := LispEnvironment runtime evaluate: ''(heap-verify)''. {t1 - t0. w. Delay clock - t1. h}'
  ]

  "expression qui refait ce changement (dans une VM enfant)"
  creationExpression [
    patch notNil ifTrue: [^'(RuntimeUpdate module: ' , (Changes literal: patch moduleName) , ' method: ' , (Changes literal: patch methodSource) , ')'].
    ^'(RuntimeUpdate named: ' , (Changes literal: name) , ' lisp: ' , (Changes literal: lisp) , ')'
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
"requires: Changes Character Delay LispEnvironment LispError Object String SysRuntimePatch VmWorld WorldError
  WriteStream"
