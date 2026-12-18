"Motifs de mandataires prêts à l'emploi (épique #259, étape 10 #270 ; docs/proxys.md) : contrôle
 d'accès, trace et mesure, lecture seule, versions (copie à l'écriture). Les autres motifs sont
 ailleurs dans le noyau : chargement paresseux (LazyHandler, 81-proxy.st), référence lointaine
 (FarRef), bord (MembraneRef), mock (Mock), méthode enveloppée (MethodProxy)."

Error subclass: ProxyAccessDenied [ ]

"gestionnaire à une seule méthode à redéfinir (deliver:arguments:proxy:target:) : les cinq formes
 d'interception y arrivent ; identité, saut en ligne et forme Wire traités ici"
ProxyHandler subclass: ProxyPolicyHandler [
  proxy: p target: t send: s [ ^self proxy: p target: t message: s arguments: #() ]
  proxy: p target: t send: s with: a [ ^self proxy: p target: t message: s arguments: {a} ]
  proxy: p target: t send: s with: a with: b [ ^self proxy: p target: t message: s arguments: {a. b} ]
  proxy: p target: t send: s with: a with: b with: c [ ^self proxy: p target: t message: s arguments: {a. b. c} ]
  proxy: p target: t send: s withArguments: args [ ^self proxy: p target: t message: s arguments: args asArray ]
  proxy: p target: t message: s arguments: args [
    s == #identityHash ifTrue: [^self identityHashOf: p].
    s == #~~ ifTrue: [^(p == args first) not].
    s == #mustBeBoolean ifTrue: [^t mustBeBoolean].
    s == #proxyWireForm ifTrue: [^self wireFormOf: p target: t].
    ^self answer: (self deliver: s arguments: args proxy: p target: t) of: t for: p
  ]
  "le message s (arguments args) reçu par le mandataire p de cible t : à redéfinir"
  deliver: s arguments: args proxy: p target: t [ ^t perform: s withArguments: args ]
]

"contrôle d'accès : seuls les sélecteurs permis passent, les autres lèvent ProxyAccessDenied ; pas
 de déballage (une primitive ne reçoit jamais la cible) ; Wire refuse sauf #proxyWireForm permis"
ProxyPolicyHandler subclass: AccessHandler [
  | allowed |
  AccessHandler class >> allowing: aCollection [ ^self new setAllowed: aCollection ]
  setAllowed: aCollection [ allowed := Set withAll: aCollection ]
  allows: aSelector [ ^allowed includes: aSelector ]
  allowsUnwrapping [ ^false ]
  deliver: s arguments: args proxy: p target: t [
    (self allows: s) ifFalse: [^ProxyAccessDenied new signal: 'access denied: ' , s].
    ^t perform: s withArguments: args
  ]
  wireFormOf: p target: t [
    (self allows: #proxyWireForm) ifFalse: [^WireError signal: 'wire: access denied'].
    ^t
  ]
]

"trace et mesure : chaque message est noté (sélecteur, arguments) et compté avec sa durée (Delay
 clock) ; le journal garde les Limit derniers"
ProxyPolicyHandler subclass: TraceHandler [
  | log counts times |
  Limit := 1000.
  log [ ^log ifNil: [log := OrderedCollection new] ]
  counts [ ^counts ifNil: [counts := Dictionary new] ]
  times [ ^times ifNil: [times := Dictionary new] ]
  countOf: aSelector [ ^self counts at: aSelector ifAbsent: [0] ]
  timeOf: aSelector [ ^self times at: aSelector ifAbsent: [0] ]
  deliver: s arguments: args proxy: p target: t [
    | t0 r |
    self log add: s -> args.
    self log size > Limit ifTrue: [self log removeFirst].
    self counts at: s put: (self countOf: s) + 1.
    t0 := Delay clock.
    r := t perform: s withArguments: args.
    self times at: s put: (self timeOf: s) + (Delay clock - t0).
    ^r
  ]
]

"copie bornée d'un graphe d'objets et comparaison de deux graphes, pour la lecture seule et les
 versions : les valeurs partagées (nil, booléens, nombres, caractères, symboles, classes, objets
 gelés, mandataires, blocs, méthodes, contextes, processus) ne sont pas copiées"
Object subclass: ProxyGraph [
  | map back count |
  MaxObjects := 10000.
  MaxDepth := 64.
  ProxyGraph class >> new [ ^self basicNew setUp ]
  setUp [ map := IdentityDictionary new. back := IdentityDictionary new. count := 0 ]
  isShared: x [
    (LiveObjectMirror isProxy: x) ifTrue: [^true].
    (x isNil or: [x == true or: [x == false]]) ifTrue: [^true].
    (x isNumber or: [x isCharacter or: [x isSymbol or: [x isClass]]]) ifTrue: [^true].
    x isReadOnlyObject ifTrue: [^true].
    ^{BlockClosure. CompiledMethod. Context. Process. Metaclass} includes: x class
  ]
  copy: x [ ^self copy: x depth: 0 ]
  copy: x depth: d [
    | c |
    (self isShared: x) ifTrue: [^x].
    (map at: x ifAbsent: [nil]) ifNotNil: [:k | ^k].
    d > MaxDepth ifTrue: [^self error: 'ProxyGraph: too deep'].
    count := count + 1.
    count > MaxObjects ifTrue: [^self error: 'ProxyGraph: too many objects'].
    c := x shallowCopy.
    map at: x put: c.
    back at: c put: x.
    1 to: x instSize do: [:i | c instVarAt: i put: (self copy: (x instVarAt: i) depth: d + 1)].
    x class instanceFormat = 0 ifTrue: [
      1 to: x basicSize do: [:i | c basicAt: i put: (self copy: (x basicAt: i) depth: d + 1)]].
    ^c
  ]
  "l'objet du graphe d'origine dont x est la copie, sinon x"
  originalOf: x [ ^(self isShared: x) ifTrue: [x] ifFalse: [back at: x ifAbsent: [x]] ]
  "a et b ont-ils la même structure (mêmes classes, mêmes champs, valeurs partagées égales) ?"
  same: a as: b [ ^self compare: a with: b seen: IdentityDictionary new depth: 0 ]
  compare: a with: b seen: seen depth: d [
    a == b ifTrue: [^true].
    ((self isShared: a) or: [self isShared: b]) ifTrue: [^(a isNumber and: [b isNumber]) and: [a = b]].
    a class == b class ifFalse: [^false].
    (seen at: a ifAbsent: [nil]) ifNotNil: [:k | ^k == b].
    d > MaxDepth ifTrue: [^false].
    seen at: a put: b.
    a basicSize = b basicSize ifFalse: [^false].
    1 to: a instSize do: [:i |
      (self compare: (a instVarAt: i) with: (b instVarAt: i) seen: seen depth: d + 1) ifFalse: [^false]].
    a class instanceFormat = 0
      ifTrue: [1 to: a basicSize do: [:i | (self compare: (a basicAt: i) with: (b basicAt: i) seen: seen depth: d + 1) ifFalse: [^false]]]
      ifFalse: [1 to: a basicSize do: [:i | (a basicAt: i) = (b basicAt: i) ifFalse: [^false]]].
    ^true
  ]
]

"lecture seule : chaque message s'exécute sur une copie du graphe de la cible ; s'il l'a changée,
 ModificationForbidden et la cible reste intacte, sinon la réponse (ramenée au graphe d'origine).
 Pour de petits objets : la copie coûte à chaque message"
ProxyPolicyHandler subclass: ReadOnlyHandler [
  allowsUnwrapping [ ^false ]
  deliver: s arguments: args proxy: p target: t [
    | g work r |
    g := ProxyGraph new.
    work := g copy: t.
    r := work perform: s withArguments: args.
    (g same: work as: t) ifFalse: [^ModificationForbidden new signal: 'read-only: ' , s].
    ^g originalOf: r
  ]
]

"versions (copie à l'écriture) : la cible n'est jamais modifiée ; un message qui change l'objet
 courant en fait une nouvelle version, les précédentes restent (versions, revertTo:) ; un
 gestionnaire par mandataire"
ProxyPolicyHandler subclass: VersionHandler [
  | current versions |
  allowsUnwrapping [ ^false ]
  versions [ ^versions ifNil: [versions := OrderedCollection new] ]
  "l'objet courant (la cible tant que rien n'a changé)"
  currentFor: t [ ^current ifNil: [t] ]
  "revient à la version i (1 : la cible d'origine)"
  revertTo: i [ current := self versions at: i. versions := self versions copyFrom: 1 to: i - 1 ]
  deliver: s arguments: args proxy: p target: t [
    | g cur work r |
    cur := self currentFor: t.
    g := ProxyGraph new.
    work := g copy: cur.
    r := work perform: s withArguments: args.
    (g same: work as: cur) ifTrue: [^g originalOf: r].
    self versions add: cur.
    current := work.
    ^r
  ]
  answer: anObject of: aTarget for: aProxy [
    ^(anObject == aTarget or: [anObject == current]) ifTrue: [aProxy] ifFalse: [anObject]
  ]
]

Proxy class extend [
  "motifs (docs/proxys.md)"
  on: anObject allowing: selectors [ ^self target: anObject handler: (AccessHandler allowing: selectors) ]
  readOnly: anObject [ ^self target: anObject handler: ReadOnlyHandler new ]
  versioned: anObject [ ^self target: anObject handler: VersionHandler new ]
  tracing: anObject [ ^self target: anObject handler: TraceHandler new ]
  "mandataires vivants, par classe de gestionnaire : {nom de la classe. nombre} (parcours du tas
   sans message aux mandataires ; autorité de handlerOf:)"
  liveReport [
    | counts |
    counts := Dictionary new.
    Proxy allInstances do: [:p | | n |
      n := (Proxy handlerOf: p) class name.
      counts at: n put: (counts at: n ifAbsent: [0]) + 1].
    ^(counts keys asSortedCollection: [:a :b | a <= b]) asArray collect: [:k | {k. counts at: k}]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure CompiledMethod Context Delay Dictionary Error IdentityDictionary
  LiveObjectMirror Metaclass ModificationForbidden Object OrderedCollection Process Proxy ProxyHandler
  Set WireError"
