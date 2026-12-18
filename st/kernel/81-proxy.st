"Mandataires (épique #259, docs/journal/proxys.md). Un Proxy n'a ni superclasse ni méthode
 d'instance : tout message qu'il reçoit va à son gestionnaire (un ProxyHandler), que le runtime
 active directement (33-proxy.lisp) : proxy: p target: t send: sel [with: a [with: b [with: c]]],
 ou proxy: p target: t send: sel withArguments: args au-delà de trois arguments. Aucun nom n'est réservé au
 mandataire, et aucun Message n'est alloué. Le gestionnaire seul obtient la cible d'un de ses
 mandataires (targetOf:) : un autre code n'a que le mandataire. Un Proxy n'est fait que par
 Proxy target:handler: (basicNew est refusé : forme fixée par le runtime)."
Object subclass: ProxyHandler [
  "cible de aProxy si c'est un mandataire de ce gestionnaire ; nil sinon"
  targetOf: aProxy [ <primitive: #proxyTargetOf> ^nil ]
  "par défaut (docs/proxys.md) : le message transmis à la cible ; le mandataire reste un objet
   distinct (identityHash est le sien, ~~ le compare lui-même), et une réponse identique à la cible
   rend le mandataire (la cible ne s'échappe pas par un ^self)"
  proxy: aProxy target: t send: aSelector [
    aSelector == #identityHash ifTrue: [^self identityHashOf: aProxy].
    "saut en ligne : la valeur du saut (jamais le mandataire, qui le referait sans fin)"
    aSelector == #mustBeBoolean ifTrue: [^t mustBeBoolean].
    "Wire (88-wire.st) : la valeur qui passe la frontière à la place du mandataire"
    aSelector == #proxyWireForm ifTrue: [^self wireFormOf: aProxy target: t].
    ^self answer: (t perform: aSelector) of: t for: aProxy
  ]
  "ce que Wire copie à la place de aProxy : par défaut sa cible ; une erreur le refuse. Consulté
   quand le mandataire n'est pas déballé (une primitive d'encodage qui le reçoit en argument direct
   est refaite avec la cible si allowsUnwrapping)"
  wireFormOf: aProxy target: t [ ^t ]
  "remplace partout aProxy, un mandataire de ce gestionnaire, par sa cible (becomeForward:) : rend la
   cible, nil si aProxy n'est pas l'un des siens"
  replaceByTarget: aProxy [
    | t |
    t := self targetOf: aProxy.
    t isNil ifTrue: [^nil].
    (Array with: aProxy) becomeForward: (Array with: t).
    ^t
  ]
  proxy: aProxy target: t send: aSelector with: a [
    aSelector == #~~ ifTrue: [^(aProxy == a) not].
    ^self answer: (t perform: aSelector with: a) of: t for: aProxy
  ]
  proxy: aProxy target: t send: aSelector with: a with: b [
    ^self answer: (t perform: aSelector with: a with: b) of: t for: aProxy
  ]
  proxy: aProxy target: t send: aSelector with: a with: b with: c [
    ^self answer: (t perform: aSelector with: a with: b with: c) of: t for: aProxy
  ]
  proxy: aProxy target: t send: aSelector withArguments: args [
    ^self answer: (t perform: aSelector withArguments: args) of: t for: aProxy
  ]
  "une primitive qui échoue avec ce mandataire en argument peut-elle être refaite avec sa cible à sa
   place ? (lu à la création du mandataire) Oui par défaut : le mandataire est transparent pour
   les primitives. Une membrane ou une capacité répond non : la cible ne passe jamais par une
   primitive, le repli de la méthode travaille par des envois, donc par le gestionnaire"
  allowsUnwrapping [ ^true ]
  "réponse de la cible vue de l'appelant : la cible elle-même devient le mandataire"
  answer: anObject of: aTarget for: aProxy [ ^anObject == aTarget ifTrue: [aProxy] ifFalse: [anObject] ]
  "identityHash d'un objet, sans lui envoyer de message (celui d'un mandataire est le sien)"
  identityHashOf: anObject [ <primitive: #objectIdentityHash> ^0 ]
]

Object subclass: Proxy [
  | target handler unwrap |
  "mandataire de anObject dont les messages vont à aHandler (un ProxyHandler)"
  Proxy class >> target: anObject handler: aHandler [
    ^self primTarget: anObject handler: aHandler unwrap: (aHandler allowsUnwrapping == true)
  ]
  Proxy class >> primTarget: anObject handler: aHandler unwrap: aBoolean [
    <primitive: #proxyNew>
    ^Error new signal: 'a proxy handler must be a ProxyHandler'
  ]
  "mandataire qui transmet tout à anObject"
  Proxy class >> on: anObject [ ^self target: anObject handler: ProxyHandler new ]
  "gestionnaire d'un mandataire, nil pour un autre objet (outils, miroirs : autorité d'administration)"
  Proxy class >> handlerOf: anObject [ <primitive: #proxyHandlerOf> ^nil ]
  "champ i (1 cible, 2 gestionnaire, 3 déballage) d'un mandataire, lu tel quel : l'écrivain d'image
   (88-imageheap.st) ; même autorité que handlerOf:"
  Proxy class >> field: i of: aProxy [ <primitive: #proxyHandlerOf> ^self error: 'not a proxy field' ]
]
Eval [ Proxy instVarAt: 1 put: nil ]

"Mandataire à protocole propre (références des vats, promesses) : la cible est un cœur, instance
 d'une sous-classe de ProxyCore (classe racine, sans superclasse), qui porte les messages propres
 de la référence (ses méthodes) ; un message qu'il ne définit pas arrive à son doesNotUnderstand: et
 va à forward:arguments:. Le cœur garde son mandataire dans son premier champ (proxy) ; ses
 méthodes nomment proxy là où l'identité compte (argument, réponse). Un message propre exécute la
 méthode du cœur ; sa réponse self devient le mandataire. Le cœur ne sort jamais."
ProxyHandler subclass: CoreHandler [
  Default := CoreHandler new.
  CoreHandler class >> default [ ^Default ]
  "le cœur ne passe jamais par une primitive"
  allowsUnwrapping [ ^false ]
  "zéro, un, deux arguments : sans tableau (chemin des membranes et des références)"
  proxy: p target: t send: aSelector [
    | r |
    aSelector == #identityHash ifTrue: [^self identityHashOf: p].
    r := t perform: aSelector.
    ^r == t ifTrue: [p] ifFalse: [r]
  ]
  proxy: p target: t send: aSelector with: a [
    | r |
    (aSelector == #~~ or: [aSelector == #perform:]) ifTrue: [^t proxyReceive: aSelector arguments: {a}].
    r := t perform: aSelector with: a.
    ^r == t ifTrue: [p] ifFalse: [r]
  ]
  proxy: p target: t send: aSelector with: a with: b [
    | r |
    (aSelector == #perform:with: or: [aSelector == #perform:withArguments:]) ifTrue: [^t proxyReceive: aSelector arguments: {a. b}].
    r := t perform: aSelector with: a with: b.
    ^r == t ifTrue: [p] ifFalse: [r]
  ]
  proxy: p target: t send: aSelector with: a with: b with: c [ ^t proxyReceive: aSelector arguments: {a. b. c} ]
  proxy: p target: t send: aSelector withArguments: args [ ^t proxyReceive: aSelector arguments: args ]
]

Object subclass: ProxyCore [
  | proxy |
  "mandataire d'un cœur neuf (aCore : basicNew d'une sous-classe, champs posés ensuite)"
  ProxyCore class >> proxyFor: aCore [ ^aCore setProxy: (Proxy target: aCore handler: CoreHandler default) ]
  "posé une fois, à la création"
  setProxy: aProxy [ proxy isNil ifTrue: [proxy := aProxy]. ^proxy ]
  class [ <primitive: #objectClass> ]
  basicClass [ <primitive: #objectClass> ]
  perform: aSelector [ <primitive: #objectPerform> ^self forward: aSelector arguments: #() ]
  perform: aSelector with: a [ <primitive: #objectPerformWith> ^self forward: aSelector arguments: {a} ]
  perform: aSelector with: a with: b [ <primitive: #objectPerformWithWith> ^self forward: aSelector arguments: {a. b} ]
  perform: aSelector with: a with: b with: c [ <primitive: #objectPerformWithWith> ^self forward: aSelector arguments: {a. b. c} ]
  perform: aSelector withArguments: args [
    args size = 0 ifTrue: [^self perform: aSelector].
    args size = 1 ifTrue: [^self perform: aSelector with: (args at: 1)].
    args size = 2 ifTrue: [^self perform: aSelector with: (args at: 1) with: (args at: 2)].
    args size = 3 ifTrue: [^self perform: aSelector with: (args at: 1) with: (args at: 2) with: (args at: 3)].
    "au-delà : les cœurs n'ont pas de méthode propre de plus de trois arguments"
    ^self forward: aSelector arguments: args
  ]
  "le cœur n'a pas de superclasse : un message qu'il ne définit pas n'est pas de son protocole"
  doesNotUnderstand: aMessage [ ^self forward: aMessage selector arguments: aMessage arguments ]
  proxyReceive: aSelector arguments: args [
    | r |
    aSelector == #identityHash ifTrue: [^CoreHandler default identityHashOf: proxy].
    aSelector == #~~ ifTrue: [^(proxy == args first) not].
    "perform: au mandataire : le message lui-même"
    (aSelector == #perform: or: [aSelector == #perform:with: or: [aSelector == #perform:with:with:
      or: [aSelector == #perform:with:with:with:]]])
      ifTrue: [^self proxyReceive: args first arguments: (args copyFrom: 2 to: args size)].
    aSelector == #perform:withArguments: ifTrue: [^self proxyReceive: args first arguments: (args at: 2) asArray].
    r := self perform: aSelector withArguments: args.
    ^r == self ifTrue: [proxy] ifFalse: [r]
  ]
  "une référence (promesse, référence lointaine, bord) ne se copie pas"
  proxyWireForm [ ^WireError signal: 'wire: a reference does not copy' ]
  "un message qui n'est pas du protocole propre"
  forward: aSelector arguments: args [ ^Error new signal: 'a ProxyCore subclass defines forward:arguments:' ]
]
Eval [ ProxyCore instVarAt: 1 put: nil ]

"un miroir voit le mandataire lui-même (classe Proxy), sans rien lui envoyer"
LiveObjectMirror extend [
  isProxy [ ^(self primClassOf: reflectee) == Proxy ]
  "gestionnaire et cible du mandataire réfléchi (autorité d'administration) ; nil sans elle"
  proxyHandler [ ^self isProxy ifTrue: [self class handlerOfProxy: reflectee] ifFalse: [nil] ]
  proxyTarget [ ^self proxyHandler ifNotNil: [:h | h targetOf: reflectee] ]
  "gestionnaire d'un mandataire pour les outils (autorité d'administration) ; nil sans elle"
  LiveObjectMirror class >> handlerOfProxy: aProxy [ ^[Proxy handlerOf: aProxy] on: Error do: [:e | nil] ]
  "texte d'un mandataire dans les outils, sans rien lui envoyer"
  LiveObjectMirror class >> describeProxy: aProxy [
    ^(self handlerOfProxy: aProxy)
      ifNil: ['a Proxy']
      ifNotNil: [:h | 'a Proxy (' , h class name , ')']
  ]
]

"un saut en ligne (ifTrue:, and:, whileTrue:…) sur une valeur qui n'est pas un booléen envoie
 mustBeBoolean et se refait avec sa réponse (30-interp, must-be-boolean!) : un mandataire le reçoit
 comme tout message, son gestionnaire le transmet, et un booléen y répond par lui-même"
Boolean extend [
  mustBeBoolean [ ^self ]
]

"chargement paresseux (#265) : le mandataire tient la place d'un objet pas encore chargé (une
 classe le plus souvent) ; le premier message évalue le bloc de chargement, et tous vont ensuite à
 l'objet obtenu. Posé sous un nom (Proxy class>>lazyAt:in:loading:, dans Smalltalk ou un autre
 dictionnaire tenu par l'appelant), le nom est relié à l'objet chargé : le code qui le nomme ne passe
 plus par le mandataire. Pas de déballage : une primitive qui
 reçoit le mandataire échoue (sa cible n'est pas l'objet chargé)"
ProxyHandler subclass: LazyHandler [
  | loader loaded names key replaces |
  LazyHandler class >> loading: aBlock [ ^self new setLoader: aBlock at: nil in: nil ]
  LazyHandler class >> loading: aBlock at: aKey in: aDictionary [ ^self new setLoader: aBlock at: aKey in: aDictionary ]
  "le mandataire est remplacé partout par l'objet chargé (becomeForward:), comme un DbStub"
  LazyHandler class >> replacing: aBlock [ ^(self loading: aBlock) setReplaces ]
  setLoader: aBlock at: aKey in: aDictionary [ loader := aBlock. key := aKey. names := aDictionary ]
  setReplaces [ replaces := true ]
  isLoaded [ ^loader isNil ]
  loaded [
    | b |
    loader isNil ifTrue: [^loaded].
    b := loader.
    loaded := b value.
    loader := nil.
    names isNil ifFalse: [names at: key put: loaded].
    ^loaded
  ]
  "l'objet chargé, au premier appel remplaçant aProxy si le gestionnaire le demande"
  loadedFor: aProxy [
    | first |
    first := loader notNil.
    self loaded.
    (first and: [replaces == true]) ifTrue: [(Array with: aProxy) becomeForward: (Array with: loaded)].
    ^loaded
  ]
  allowsUnwrapping [ ^false ]
  proxy: aProxy target: t send: aSelector [
    aSelector == #identityHash ifTrue: [^self identityHashOf: aProxy].
    ^super proxy: aProxy target: (self loadedFor: aProxy) send: aSelector
  ]
  proxy: aProxy target: t send: aSelector with: a [
    aSelector == #~~ ifTrue: [^(aProxy == a) not].
    ^super proxy: aProxy target: (self loadedFor: aProxy) send: aSelector with: a
  ]
  proxy: aProxy target: t send: aSelector with: a with: b [
    ^super proxy: aProxy target: (self loadedFor: aProxy) send: aSelector with: a with: b
  ]
  proxy: aProxy target: t send: aSelector with: a with: b with: c [
    ^super proxy: aProxy target: (self loadedFor: aProxy) send: aSelector with: a with: b with: c
  ]
  proxy: aProxy target: t send: aSelector withArguments: args [
    ^super proxy: aProxy target: (self loadedFor: aProxy) send: aSelector withArguments: args
  ]
]

Proxy class extend [
  "mandataire qui charge son objet au premier message (LazyHandler)"
  lazy: aBlock [ ^self target: nil handler: (LazyHandler loading: aBlock) ]
  "idem, et remplacé partout par l'objet chargé au premier message"
  lazyReplacing: aBlock [ ^self target: nil handler: (LazyHandler replacing: aBlock) ]
  "idem, posé sous aKey dans aDictionary (Smalltalk pour une globale) et remplacé par l'objet chargé"
  lazyAt: aKey in: aDictionary loading: aBlock [
    | p |
    p := self target: nil handler: (LazyHandler loading: aBlock at: aKey in: aDictionary).
    aDictionary at: aKey put: p.
    ^p
  ]
]

"mandataire d'une méthode (#265) : il prend la place d'une méthode dans sa classe et reçoit chaque
 appel par run:with:in: (par défaut : la méthode d'origine, exécutée sans être cherchée) ; une
 sous-classe enveloppe l'appel (trace, mesure). La méthode d'origine n'est pas recompilée : un relais
 d'une ligne, qui désigne le mandataire par un littéral, est installé à sa place ; uninstall remet
 l'originale. Ni le relais ni le retour ne sont notés dans l'historique des classes."
Object subclass: MethodProxy [
  | method relay |
  MethodProxy class >> on: aMethod [ ^self new setMethod: aMethod ]
  MethodProxy class >> on: aClass selector: aSymbol [ ^self on: (aClass compiledMethodAt: aSymbol) ]
  setMethod: aMethod [ method := aMethod ]
  method [ ^method ]
  selector [ ^method selector ]
  methodClass [ ^method methodClass ]
  isInstalled [ ^relay notNil and: [(self methodClass compiledMethodAt: self selector ifAbsent: [nil]) == relay] ]
  "chaque appel de la méthode enveloppée : à redéfinir"
  run: aSelector with: anArray in: aReceiver [ ^method valueWithReceiver: aReceiver arguments: anArray ]
  install [
    | m |
    self isInstalled ifTrue: [^self].
    m := self methodClass primCompile: self relaySource.
    (m isKindOf: CompiledMethod) ifFalse: [^self error: 'cannot install a proxy of ' , method printString].
    m literals do: [:l | (l class == Array and: [l size = 1]) ifTrue: [l at: 1 put: self]].
    relay := m
  ]
  uninstall [
    self isInstalled ifFalse: [^self].
    self methodClass primInstall: method selector: self selector.
    relay := nil
  ]
  "pendant aBlock seulement"
  during: aBlock [ self install. ^aBlock ensure: [self uninstall] ]
  relaySource [
    | sel parts args ws |
    sel := self selector asString.
    ws := WriteStream on: String new.
    method numArgs = 0
      ifTrue: [ws nextPutAll: sel. args := '{}']
      ifFalse: [
        (sel includes: $:)
          ifTrue: [
            parts := 0.
            sel do: [:c |
              ws nextPut: c.
              c = $: ifTrue: [parts := parts + 1. ws nextPutAll: ' a'; print: parts; space]]]
          ifFalse: [ws nextPutAll: sel; nextPutAll: ' a1'].
        args := String new: 0.
        1 to: method numArgs do: [:i | args := args , (i = 1 ifTrue: ['{a'] ifFalse: ['. a']) , i printString].
        args := args , '}'].
    ws nextPutAll: ' [ ^#(nil) first run: '; print: self selector; nextPutAll: ' with: '; nextPutAll: args; nextPutAll: ' in: self ]'.
    ^ws contents
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Boolean CompiledMethod Error LiveObjectMirror Object String WireError WriteStream"
