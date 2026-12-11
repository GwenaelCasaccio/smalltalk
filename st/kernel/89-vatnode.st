"Distribution (plan des nœuds, docs/distribution.md) : les vats d'une VM parlent à ceux d'une autre
 VM par le réseau, comme les nœuds d'Erlang, avec la même connexion CapTP (VatConnection,
 89-vatlink.st) que sur le lien d'un conteneur.

 Étape 1 : canal des vats sur un transport de messages entiers (88-rpc.st : send:, receive qui ne
 bloque que le lecteur et rend nil à la fin, close) — une socket (RpcStreamTransport on: aSocket,
 trames de Framing), ou RpcMemoryTransport pair (tests).

   ch := VatTransportChannel on: aTransport.
   ch offer: anObject.                     l'objet que l'autre bout obtient par son remoteRoot
   r := ch remoteRoot.                     FarRef vers l'objet offert par l'autre bout
   (r foo: 3) then: [:v | …]               envoi lointain : une Promise
   ch close.                               promesses en attente et références rompues (VatGone)

 Messages : premier octet $V puis Wire (ceux de VatConnection) ; les autres premiers octets sont
 réservés au canal lui-même (nœuds). Un message illisible est ignoré (VatConnection>>lastError) ;
 une trame invalide, trop grande ou la fin du transport ferment le canal."

Object subclass: VatTransportChannel [
  | id transport connection reader closed lock controlHandler |
  VatTransportChannel class >> on: aTransport [ ^self basicNew setTransport: aTransport ]
  "une socket connectée : trames de Framing"
  VatTransportChannel class >> onSocket: aSocket [ ^self on: (RpcStreamTransport on: aSocket) ]
  setTransport: aTransport [
    transport := aTransport.
    closed := false.
    lock := Semaphore forMutualExclusion.
    "négatif : ni le parent (0), ni un enfant de cette VM (VatConnection>>isChildLink)"
    id := 0 - self identityHash - 1
  ]
  id [ ^id ]
  transport [ ^transport ]
  isGone [ ^closed ]
  "la connexion CapTP de ce canal (créée au premier besoin, avec le processus qui lit le transport)"
  vatConnection [
    | c new |
    new := false.
    c := lock critical: [
      connection isNil ifTrue: [connection := VatConnection on: self. new := true].
      connection].
    new ifTrue: [self startReader].
    ^c
  ]
  connectionOrNil [ ^connection ]
  "l'objet que l'autre bout obtient (son remoteRoot) ; rien par défaut : aucune autorité donnée"
  offer: anObject [ self vatConnection bootstrap: anObject ]
  remoteRoot [ ^self vatConnection importAt: 0 ]
  "messages du canal lui-même (premier octet autre que $V) : aBlock value: message"
  controlHandler: aBlock [ controlHandler := aBlock ]
  "--- envoi (VatConnection>>send: : WorldError = lien mort)"
  send: aString [
    closed ifTrue: [^WorldError signal: 'transport fermé'].
    aString size > (Framing limit - 4) ifTrue: [^VatError signal: 'message trop grand pour le transport'].
    [lock critical: [transport send: aString]] on: Error do: [:e |
      self closeQuietly.
      ^WorldError signal: 'transport fermé'].
    ^aString
  ]
  "la pompe de VatConnection n'est pas lancée : le lecteur remet les messages dans l'ordre"
  drain [ ]
  "--- lecture : un seul processus lit le transport et remet chaque message dans l'ordre d'arrivée"
  startReader [
    reader := [self readLoop] newProcess.
    reader name: 'vat transport ' , id printString.
    reader priority: Processor userSchedulingPriority.
    reader resume
  ]
  readLoop [
    | m |
    [[closed not and: [(m := [transport receive] on: Error do: [:e | nil]) notNil]] whileTrue: [
      (m notEmpty and: [(m at: 1) == $V])
        ifTrue: [connection handleRaw: m]
        ifFalse: [self handleControl: m]]]
      ensure: [self ended]
  ]
  handleControl: aString [
    controlHandler isNil ifTrue: [^self].
    [controlHandler value: aString] on: Error do: [:e | nil]
  ]
  "fin du transport (l'autre bout fermé, trame invalide, close) : références rompues"
  ended [
    closed := true.
    connection isNil ifFalse: [connection breakAll]
  ]
  closeQuietly [
    closed ifTrue: [^self].
    closed := true.
    [transport close] on: Error do: [:e | nil]
  ]
  close [
    self closeQuietly.
    self ended
  ]
  printOn: aStream [
    aStream nextPutAll: 'a VatTransportChannel'.
    closed ifTrue: [aStream nextPutAll: ' (fermé)']
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Error Framing Object Processor RpcStreamTransport Semaphore VatConnection VatError WorldError"
