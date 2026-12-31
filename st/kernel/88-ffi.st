"FFI distant (plan des primitives distantes, étape 6) : les objets d'une bibliothèque native (GTK 4
 par GObject Introspection) vivent dans un assistant, un autre processus Unix (ffi/, étape 7) ; la
 VM les manipule par des handles, sur un canal RPC (88-rpc.st). Une erreur, un plantage ou une fuite
 de l'assistant ne touche pas la VM : ses appels lèvent FfiError (ou RpcDied s'il est mort).

   ffi := FfiSession on: (RpcStreamTransport on: (JobByteStream on: (Job open: #('ffi/st-ffi')))).
   ffi require: 'Gtk' version: '4.0'.
   win := (ffi type: 'Gtk.Window') new.            ou ffi new: 'Gtk.Window' props: {'title' -> 'Bonjour'}
   win setTitle: 'Bonjour'.                         méthode set_title (premier mot-clé, en snake_case)
   win call: 'set_default_size' with: 400 with: 300.
   win get: 'title'.   win set: 'title' to: 'x'.
   win on: 'close-request' do: [:w | false].        le bloc reçoit l'émetteur puis les arguments
   button emit: 'clicked'.                          signal émis par l'assistant
   ffi release: win.                                ou rien : le handle est rendu quand le mandataire meurt

 Protocole (requêtes de la VM à l'assistant ; valeurs du Wire de base ; objet = {#obj. id. 'Type'}
 dans une réponse, {#obj. id} dans un argument ; type = son nom 'Espace.Type') :
   hello {version}                    → {version. nom de l'assistant}
   require {espace. version|nil}      → true
   new {type. #(nom valeur …)}        → objet (propriétés à la construction)
   call {cible. méthode. arguments}   → valeur ; cible : objet (méthode d'instance) ou type (fonction
                                        du type, constructeur)
   get {objet. propriété}             → valeur        set {objet. propriété. valeur} → nil
   connect {objet. signal}            → numéro de connexion   disconnect {objet. numéro} → nil
   emit {objet. signal. arguments}    → la valeur rendue par les gestionnaires (le signal émis par
                                        l'assistant : piloter une interface, tests)
   describe {type}                    → {parent|nil. méthodes. propriétés. signaux} (noms)
   typeOf {objet}                     → type
   release {id. n}                    notification : la VM a reçu n fois ce handle et n'en veut plus ;
                                        l'assistant le garde tant que ses envois n'ont pas tous été
                                        rendus (un handle renvoyé pendant que release voyage reste bon)
 de l'assistant à la VM :
   signal {connexion. émetteur. arguments} requête : la réponse du bloc est celle du signal
 Une erreur de l'assistant (type inconnu, méthode absente, mauvais argument) revient en RpcError,
 levée ici en FfiError."
Error subclass: FfiError [ ]

Object subclass: FfiSession [
  | channel proxies handlers lock types signatures typed closeActions |
  FfiSession class >> protocolVersion [ ^1 ]
  FfiSession class >> on: aTransport [ ^self basicNew setTransport: aTransport ]
  "nom de méthode d'un sélecteur : premier mot-clé, camelCase → snake_case (setTitle: → set_title)"
  FfiSession class >> methodNameFor: aSelector [
    | s out |
    s := aSelector asString.
    (s indexOf: $:) > 0 ifTrue: [s := s copyFrom: 1 to: (s indexOf: $:) - 1].
    out := WriteStream on: String new.
    s do: [:c | c isUppercase ifTrue: [out nextPut: $_; nextPut: c asLowercase] ifFalse: [out nextPut: c]].
    ^out contents
  ]
  setTransport: aTransport [
    proxies := Dictionary new.
    handlers := Dictionary new.
    types := Dictionary new.
    lock := Semaphore forMutualExclusion.
    channel := RpcChannel on: aTransport handler: self
  ]
  channel [ ^channel ]
  close [ channel close ]
  isClosed [ ^channel isClosed ]
  "aBlock runs once the channel closes (the helper died or close was sent), in the process that saw
   it; at once when it is already closed. An error of the block is dropped"
  whenClosed: aBlock [
    | now |
    now := lock critical: [
      channel isClosed
        ifTrue: [true]
        ifFalse: [closeActions := (closeActions ifNil: [#()]) , {aBlock}. false]].
    now ifTrue: [[aBlock value] on: Error do: [:e | nil]]
  ]
  rpcChannelClosed: aChannel [
    | actions |
    actions := lock critical: [| a | a := closeActions ifNil: [#()]. closeActions := #(). a].
    actions do: [:b | [b value] on: Error do: [:e | nil]]
  ]
  "--- appels"
  request: aMethod arguments: anArray [
    | r |
    r := [channel call: aMethod arguments: (self encode: anArray)]
      on: RpcError do: [:e | (e isKindOf: RpcDied) ifTrue: [e pass]. ^FfiError new signal: e messageText].
    ^self decode: r
  ]
  hello [ ^self request: 'hello' arguments: {FfiSession protocolVersion} ]
  require: aNamespace version: aVersion [ ^self request: 'require' arguments: {aNamespace. aVersion} ]
  require: aNamespace [ ^self require: aNamespace version: nil ]
  type: aName [ ^types at: aName ifAbsentPut: [FfiType session: self name: aName] ]
  new: aTypeName [ ^self new: aTypeName props: #() ]
  "props : associations nom -> valeur, ou #(nom valeur …)"
  new: aTypeName props: aCollection [
    | flat |
    flat := OrderedCollection new.
    aCollection do: [:p | (p isKindOf: Association) ifTrue: [flat add: p key; add: p value] ifFalse: [flat add: p]].
    ^self request: 'new' arguments: {aTypeName. flat asArray}
  ]
  call: aTarget method: aName arguments: anArray [
    | sig key |
    signatures isNil ifTrue: [^self request: 'call' arguments: {aTarget. aName asString. anArray asArray}].
    key := (aTarget class == FfiType ifTrue: [aTarget name] ifFalse: [aTarget ffiType]) , '.' , aName asString.
    sig := signatures at: key ifAbsent: [nil].
    sig isNil ifTrue: [^self request: 'call' arguments: {aTarget. aName asString. anArray asArray}].
    typed checkCall: key arguments: anArray signature: sig.
    ^typed checkCall: key result: (self request: 'call' arguments: {aTarget. aName asString. anArray asArray}) signature: sig
  ]
  "types aux frontières (épique #214, étape 6) : une fonction ou méthode de l'assistant
   ('Gtk.Window.set_title') typée par des types C (gint, utf8, gboolean… : TypedBoundary typeForC:)
   ou Smalltalk ; arguments vérifiés avant l'appel, résultat au retour"
  signature: aName args: types result: aType [
    signatures isNil ifTrue: [signatures := Dictionary new. typed := TypedBoundary named: 'ffi'].
    signatures at: aName asString put: {(types collect: [:t | TypedBoundary typeOf: t]) asArray. TypedBoundary typeOf: aType}
  ]
  typedBoundary [ ^typed ]
  get: anObject property: aName [ ^self request: 'get' arguments: {anObject. aName asString} ]
  set: anObject property: aName to: aValue [ ^self request: 'set' arguments: {anObject. aName asString. aValue} ]
  describe: aTypeName [ ^self request: 'describe' arguments: {aTypeName} ]
  typeOf: anObject [ ^self request: 'typeOf' arguments: {anObject} ]
  "aBlock reçoit l'émetteur puis les arguments du signal (autant qu'il en prend) ; sa réponse est
   celle du signal. Rend le numéro de connexion"
  connect: anObject signal: aName do: aBlock [
    | n |
    n := self request: 'connect' arguments: {anObject. aName asString}.
    lock critical: [handlers at: n put: aBlock].
    ^n
  ]
  emit: anObject signal: aName arguments: anArray [ ^self request: 'emit' arguments: {anObject. aName asString. anArray asArray} ]
  disconnect: anObject connection: n [
    lock critical: [handlers removeKey: n ifAbsent: [nil]].
    ^self request: 'disconnect' arguments: {anObject. n}
  ]
  "rendre un handle tout de suite (le mandataire ne doit plus servir)"
  release: anObject [ self releaseId: anObject ffiId ref: nil ]
  "rendu (ref : celle du mandataire mort ; un mandataire refait depuis pour le même handle le garde)"
  releaseId: id ref: aWeakRef [
    | n |
    n := lock critical: [
      | e |
      e := proxies at: id ifAbsent: [nil].
      (e isNil or: [aWeakRef notNil and: [(e at: 1) ~~ aWeakRef]])
        ifTrue: [0]
        ifFalse: [proxies removeKey: id. e at: 2]].
    (n > 0 and: [channel isClosed not]) ifTrue: [[channel notify: 'release' arguments: {id. n}] on: Error do: [:e | nil]]
  ]
  "handles tenus (mandataires vivants ou pas encore rendus)"
  liveHandles [ ^lock critical: [proxies size] ]
  "--- valeurs : mandataires ↔ {#obj. id}"
  encode: aValue [
    (aValue isKindOf: FfiObject) ifTrue: [^{#obj. aValue ffiId}].
    (aValue isKindOf: FfiType) ifTrue: [^aValue name].
    (aValue isKindOf: Array) ifTrue: [^aValue collect: [:v | self encode: v]].
    ^aValue
  ]
  decode: aValue [
    (aValue isKindOf: Array) ifFalse: [^aValue].
    (aValue size = 3 and: [aValue first == #obj and: [(aValue at: 2) isInteger]]) ifTrue: [^self proxyFor: (aValue at: 2) type: (aValue at: 3)].
    ^aValue collect: [:v | self decode: v]
  ]
  "un mandataire par handle (le même tant qu'il vit) ; chaque réception est comptée pour release"
  proxyFor: id type: aTypeName [
    ^lock critical: [
      | e p |
      e := proxies at: id ifAbsent: [nil].
      p := e isNil ifTrue: [nil] ifFalse: [(e at: 1) value].
      p isNil
        ifTrue: [
          p := FfiObject session: self id: id type: aTypeName.
          e isNil ifTrue: [e := {nil. 0}. proxies at: id put: e].
          e at: 1 put: (WeakRef on: p).
          self watch: p id: id ref: (e at: 1)]
        ifFalse: [nil].
      e at: 2 put: (e at: 2) + 1.
      p]
  ]
  watch: aProxy id: id ref: aWeakRef [ WeakRegistry default add: aProxy action: (self releaseAction: id ref: aWeakRef) ]
  "action de fin créée dans une méthode qui ne reçoit pas le mandataire : un bloc tient tout le
   contexte où il est créé, il le garderait vivant"
  releaseAction: id ref: aWeakRef [ ^[self releaseId: id ref: aWeakRef] ]
  "--- ce que l'assistant demande"
  rpcRequest: aMethod arguments: args [
    | b emitter rest |
    (aMethod = 'signal' and: [args size = 3]) ifFalse: [^self error: 'unknown request ' , aMethod printString].
    b := lock critical: [handlers at: (args at: 1) ifAbsent: [nil]].
    b isNil ifTrue: [^nil].
    emitter := self decode: (args at: 2).
    rest := self decode: (args at: 3).
    ^self encode: (b numArgs = 0
      ifTrue: [b value]
      ifFalse: [b valueWithArguments: (({emitter} , rest) copyFrom: 1 to: (b numArgs min: rest size + 1))])
  ]
  rpcNotification: aMethod arguments: args [ ]
  printOn: aStream [ aStream nextPutAll: 'a FfiSession'; nextPutAll: (self isClosed ifTrue: [' (closed)'] ifFalse: ['']) ]
]

"un type de l'assistant ('Gtk.Window') : constructeurs et fonctions du type"
Object subclass: FfiType [
  | session name |
  FfiType class >> session: aSession name: aName [ ^self basicNew setSession: aSession name: aName ]
  setSession: aSession name: aName [ session := aSession. name := aName ]
  name [ ^name ]
  new [ ^session new: name ]
  newWith: props [ ^session new: name props: props ]
  call: aName [ ^session call: name method: aName arguments: #() ]
  call: aName with: a [ ^session call: name method: aName arguments: {a} ]
  call: aName with: a with: b [ ^session call: name method: aName arguments: {a. b} ]
  call: aName withArguments: anArray [ ^session call: name method: aName arguments: anArray ]
  describe [ ^session describe: name ]
  doesNotUnderstand: aMessage [
    ^session call: name method: (FfiSession methodNameFor: aMessage selector) arguments: aMessage arguments
  ]
  printOn: aStream [ aStream nextPutAll: 'an FfiType('; nextPutAll: name; nextPut: $) ]
]

"mandataire d'un objet de l'assistant : un message inconnu devient l'appel de la méthode de même nom"
Object subclass: FfiObject [
  | session id type |
  FfiObject class >> session: aSession id: n type: aTypeName [ ^self basicNew setSession: aSession id: n type: aTypeName ]
  setSession: aSession id: n type: aTypeName [ session := aSession. id := n. type := aTypeName ]
  ffiId [ ^id ]
  ffiType [ ^type ]
  ffiSession [ ^session ]
  call: aName [ ^session call: self method: aName arguments: #() ]
  call: aName with: a [ ^session call: self method: aName arguments: {a} ]
  call: aName with: a with: b [ ^session call: self method: aName arguments: {a. b} ]
  call: aName with: a with: b with: c [ ^session call: self method: aName arguments: {a. b. c} ]
  call: aName withArguments: anArray [ ^session call: self method: aName arguments: anArray ]
  get: aProperty [ ^session get: self property: aProperty ]
  set: aProperty to: aValue [ ^session set: self property: aProperty to: aValue ]
  on: aSignal do: aBlock [ ^session connect: self signal: aSignal do: aBlock ]
  disconnect: aConnection [ ^session disconnect: self connection: aConnection ]
  emit: aSignal [ ^session emit: self signal: aSignal arguments: #() ]
  emit: aSignal with: a [ ^session emit: self signal: aSignal arguments: {a} ]
  emit: aSignal withArguments: anArray [ ^session emit: self signal: aSignal arguments: anArray ]
  doesNotUnderstand: aMessage [
    ^session call: self method: (FfiSession methodNameFor: aMessage selector) arguments: aMessage arguments
  ]
  printOn: aStream [ aStream nextPutAll: 'an FfiObject('; nextPutAll: type asString; nextPutAll: ' #'; print: id; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Dictionary Error Object OrderedCollection RpcChannel RpcDied RpcError Semaphore
  String TypedBoundary WeakRef WeakRegistry WriteStream"
