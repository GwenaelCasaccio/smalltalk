"Miroirs de processus et de cadres (plan des applications en vats légers, étape 8). Les outils
 (débogueur, outil des vats) voient un processus et sa pile par des miroirs :
 - ContextMirror : un cadre (libellé, source, ligne, variables, cadre appelant) ; redémarrer vérifie
   le droit avant de dérouler la pile (une primitive refusée après le déroulement laisserait le
   calcul sur des cadres abandonnés) ;
 - ProcessMirror : un processus (nom, état, priorité, vat, cadres) ; suspendre, reprendre,
   terminer, interrompre. Un miroir peut être borné à un vat (Vat>>processMirrors) : il ne
   s'applique qu'aux processus de ce vat, et sert ses opérations par une capacité #processes que
   l'hôte a donnée au vat (le code du vat ne les reçoit jamais lui-même : la capacité est servie
   par le miroir, code de l'hôte). Depuis un vat, Vat current processMirrors ne montre que ses
   propres processus."
Object subclass: ContextMirror [
  | context |
  ContextMirror class >> on: aContext [ ^self new setContext: aContext ]
  setContext: aContext [ context := aContext ]
  context [ ^context ]
  label [ ^context label ]
  sourceString [ ^context sourceString ]
  currentLine [ ^context currentLine ]
  receiver [ ^context receiver ]
  isBlockContext [ ^context isBlockContext ]
  "receveur, arguments et temporaires : Associations nom -> valeur"
  variables [ ^context variables ]
  sender [ ^context sender isNil ifTrue: [nil] ifFalse: [ContextMirror on: context sender] ]
  "les cadres à partir de celui-ci (au plus n)"
  framesUpTo: n [
    | r c |
    r := OrderedCollection new.
    c := context.
    [c notNil and: [r size < n]] whileTrue: [r add: (ContextMirror on: c). c := c sender].
    ^r asArray
  ]
  canRestart [ ^context canBeRestarted ]
  "redémarre le cadre depuis le cadre actif de l'appelant (aContext, en général thisContext) : les
   blocs ensure: au-dessus s'exécutent, puis le cadre reprend depuis le début ; vérifié avant"
  restartFrom: aContext [
    self canRestart ifFalse: [^VatError signal: 'cannot restart a frame in a vat'].
    aContext runUnwindBlocksTo: context.
    ^context primRestart
  ]
  = other [ ^(other isKindOf: ContextMirror) and: [context == other context] ]
  hash [ ^context identityHash ]
  printOn: aStream [ aStream nextPutAll: 'a ContextMirror('; nextPutAll: self label; nextPut: $) ]
]

Object subclass: ProcessMirror [
  | process owner capability |
  "miroir d'un processus pour l'hôte (sans borne)"
  ProcessMirror class >> on: aProcess [ ^self new setProcess: aProcess owner: nil capability: nil ]
  "borné aux processus du vat aVat, ses opérations servies par aCapabilityOrNil"
  ProcessMirror class >> on: aProcess vat: aVat capability: aCapabilityOrNil [
    aProcess vat == aVat ifFalse: [^MirrorError new signal: 'the process does not belong to this vat'].
    ^self new setProcess: aProcess owner: aVat capability: aCapabilityOrNil
  ]
  setProcess: aProcess owner: aVat capability: aCap [ process := aProcess. owner := aVat. capability := aCap ]
  process [ ^owner isNil ifTrue: [process] ifFalse: [nil] ]
  name [ ^process name ]
  status [ ^process status ]
  priority [ ^process priority ]
  vat [ ^process vat ]
  isTerminated [ ^process isTerminated ]
  isActive [ ^process == Processor activeProcess ]
  "cadres du processus suspendu (au plus n ; vide pour le processus actif ou terminé)"
  framesUpTo: n [
    | c |
    (self isActive or: [self isTerminated]) ifTrue: [^#()].
    c := process instVarAt: 1.
    ^c isNil ifTrue: [#()] ifFalse: [(ContextMirror on: c) framesUpTo: n]
  ]
  frames [ ^self framesUpTo: 100 ]
  checkOwner [
    (owner notNil and: [process vat ~~ owner]) ifTrue: [^MirrorError new signal: 'the process left this vat']
  ]
  run: aBlock [ self checkOwner. ^capability isNil ifTrue: [aBlock value] ifFalse: [capability grant: aBlock] ]
  suspend [ ^self run: [process suspend] ]
  resume [ ^self run: [process resume] ]
  terminate [ ^self run: [process terminate] ]
  "UserInterrupt levée dans le processus, comme Ctrl-C : un gestionnaire la rattrape ; sans
   gestionnaire, le repli (le bureau affiche un message et le processus continue) ; un wait en
   cours se termine sans signal"
  interrupt [ ^self run: [process signal: UserInterrupt new] ]
  printOn: aStream [ aStream nextPutAll: 'a ProcessMirror('; nextPutAll: (self name ifNil: ['?']); space; print: self status; nextPut: $) ]
]

Vat extend [
  "capacité #processes donnée au vat par l'hôte (à la première demande depuis l'hôte, ou à sa
   création) : servie seulement par les miroirs de ses processus"
  processCapability [
    | c |
    c := self propertyAt: #processCapability.
    (c isNil and: [Capability system notNil]) ifTrue: [
      c := Capability system attenuateTo: #processes.
      self propertyAt: #processCapability put: c].
    ^c
  ]
  "miroirs des processus du vat (créés par son code ; avec le processus des tours depuis l'hôte)"
  processMirrors [
    | cap ps |
    cap := self processCapability.
    ps := self ownProcesses asOrderedCollection.
    (Processor activeProcess vat isNil and: [process notNil and: [process isTerminated not]]) ifTrue: [ps addFirst: process].
    ^(ps collect: [:p | ProcessMirror on: p vat: self capability: cap]) asArray
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Capability MirrorError Object OrderedCollection Processor UserInterrupt Vat VatError"
