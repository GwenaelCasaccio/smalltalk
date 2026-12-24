"Bords (plan des domaines, étape 1 ; plan des bords et des vues) : un Edge enveloppe un objet dans
 un mandataire (MembraneRef). Un seul genre de bord, toujours transitif (une membrane) : tout ce qui
 le traverse (arguments, résultats, blocs, objets rendus) est enveloppé à son tour, dans les deux
 sens, et un mandataire qui revient de l'autre côté redevient l'objet.

   e := Edge on: obj view: #lecteur.                 vues déclarées (<view: #lecteur>, 89-views.st)
   e := Edge on: obj views: #(#lecteur #guichet).
   e := Edge on: obj allowing: #(#read: #names).     sélecteurs explicites pour la classe de obj
   e := Edge on: obj.                                tout permis
   e allowing: #(#size) for: OrderedCollection.      sélecteurs pour une classe sans pragma
   e otherwise: #refuse.                             objet sans vue : #opaque (défaut), #refuse, #all
   e check: [:sel :args | args].                     vérifie ou corrige les arguments (vers l'objet)
   e proxy.  e revoke.  e proxyCount.  Edge describe: p.  Edge kindOf: x

 Côté de celui qui tient le mandataire, chaque objet qui sort n'a que les sélecteurs que sa classe
 déclare parmi les vues du bord (plus les explicites) ; un objet sans vue est opaque (rendu,
 comparé, repassé de l'autre côté, aucun message) ; un bloc reste appelable (value…). Ce qui
 entre n'est pas restreint. Ce qu'une classe devient en traversant (Behavior>>edgeCrossing) :
 #value (nil, booléens, nombres, caractères, symboles), #copy (String, ByteArray, Array, Fraction :
 copie dont chaque champ traverse), #wrap (par défaut). Une erreur de l'autre côté ressort comme
 MembraneError (son texte seulement). revoke coupe tous les mandataires d'un coup
 (RevokedReference). Le mandataire ne rend ni son objet ni son bord ; le bord ne retient ni les
 objets ni les mandataires (EdgeTable). Kind : Edge kindOf: x → #direct, #wrapped ou #eventual
 (LightRef, FarRef, promesse, EventualRef), sans rien envoyer à x d'autre que class.

 Capacité d'exemple : DirectoryCapability on: répertoire (read: nom, names ; ni chemin ni ..)."

Error subclass: RevokedReference [ description [ ^'revoked reference' ] ]
Error subclass: NotAllowed [ ]
Error subclass: MembraneError [ ]

Object subclass: Edge [
  | root rootClass outward inward revoked check views otherwise explicit perClass typed |
  "tout permis"
  Edge class >> on: anObject [ ^self new setRoot: anObject views: #() explicit: nil otherwise: #all ]
  "bord par vues (plan des bords et des vues, étape 2) : chaque objet qui sort est enveloppé avec
   les sélecteurs des vues nommées que sa classe déclare (<view: #nom>, 89-views.st) ; l'objet de
   départ doit en avoir une (ViewError). Un objet sans vue : opaque (rendu, comparé, repassé de
   l'autre côté, mais aucun message), sauf otherwise: #refuse (il ne sort pas : NotAllowed) ou
   #all (tout permis). allowing: sélecteurs for: classe ajoute des sélecteurs pour une classe sans
   pragma (classes du noyau). Un bloc qui sort reste appelable (value…) tant que le bord vit."
  Edge class >> on: anObject view: aSymbol [ ^self on: anObject views: {aSymbol} ]
  "bord transitif par-dessus une facette typée (84-typesvaluesfacet.st) : seuls les messages du
   protocole atteignent anObject, arguments et résultats vérifiés ; ce qui sort est enveloppé"
  Edge class >> on: anObject type: aType [ ^self on: (anObject restrictedTo: aType) ]
  Edge class >> on: anObject views: names [ ^self new setRoot: anObject views: names explicit: nil otherwise: #opaque ]
  "ces sélecteurs pour la classe de anObject (ses instances qui sortent) ; nil : tout permis"
  Edge class >> on: anObject allowing: selectors [
    selectors isNil ifTrue: [^self on: anObject].
    ^self new setRoot: anObject views: #() explicit: selectors otherwise: #opaque
  ]
  "le bord d'une référence en clair (inspecteur) : genre, membrane ou facette, permis, révocation ;
   seuls class et les messages propres au mandataire lui sont envoyés"
  Edge class >> describe: x [
    | k |
    k := self kindOf: x.
    k == #eventual ifTrue: [^'eventual (' , x class name , ')'].
    k == #direct ifTrue: [^'direct'].
    ^x membraneDescription
  ]
  "genre de bord d'une référence (seul class lui est envoyé : un mandataire y répond lui-même)"
  Edge class >> kindOf: x [
    | c |
    c := x class.
    c == MembraneRef ifTrue: [^#wrapped].
    (c == LightRef or: [c == FarRef or: [c == Promise or: [c == EventualRef]]]) ifTrue: [^#eventual].
    ^#direct
  ]
  setRoot: anObject views: names explicit: selectors otherwise: aSymbol [
    outward := EdgeTable on: self. inward := EdgeTable on: self.
    revoked := false.
    views := names asArray. otherwise := aSymbol.
    explicit := IdentityDictionary new. perClass := IdentityDictionary new.
    rootClass := anObject class.
    selectors isNil ifFalse: [explicit at: rootClass put: selectors asSet].
    (self hasViewFor: rootClass) ifFalse: [
      ^ViewError new signal: 'no view ' , views printString , ' in ' , rootClass name].
    root := self wrap: anObject side: #out
  ]
  otherwise: aSymbol [
    (#(#opaque #refuse #all) includes: aSymbol) ifFalse: [^ViewError new signal: 'otherwise: #opaque, #refuse or #all'].
    otherwise := aSymbol.
    perClass := IdentityDictionary new
  ]
  "sélecteurs permis pour les instances d'une classe qui ne déclare pas de vue"
  allowing: selectors for: aClass [
    explicit at: aClass put: selectors asSet.
    perClass removeKey: aClass ifAbsent: [nil]
  ]
  views [ ^views ]
  otherwise [ ^otherwise ]
  "ce que le bord permet aux instances d'une classe, côté de celui qui tient le mandataire : un
   ensemble de sélecteurs, ou #all ; calculé à la première traversée (les vues d'une classe
   modifiée ensuite ne sont pas relues)"
  permittedFor: aClass [ ^perClass at: aClass ifAbsent: [perClass at: aClass put: (self computePermitted: aClass)] ]
  computePermitted: aClass [
    | r |
    "un bloc d'un bord qui permet tout : tout"
    (aClass == BlockClosure and: [otherwise == #all]) ifTrue: [^#all].
    "vues et explicites : en cache pour la classe (partagé : jamais modifié)"
    r := View permittedOf: aClass views: views extra: (explicit at: aClass ifAbsent: [nil]).
    (r isEmpty and: [otherwise == #all]) ifTrue: [^#all].
    ^r
  ]
  hasViewFor: aClass [ | p | p := self permittedFor: aClass. ^p == #all or: [p notEmpty] ]
  "le message peut-il aller vers target (côté #out) ?"
  permits: aSelector to: target [
    | p |
    p := self permittedFor: target class.
    ^p == #all or: [p includes: aSelector]
  ]
  "le mandataire de l'objet enveloppé"
  proxy [ ^root ]
  revoke [ revoked := true. outward releaseAll. inward releaseAll ]
  "mandataires vivants que le bord connaît (des deux côtés)"
  proxyCount [ ^outward size + inward size ]
  isRevoked [ ^revoked ]
  "ni révoqué ni vérification : un mandataire compilé transmet lui-même"
  isPlain [ ^revoked not and: [check isNil and: [typed isNil]] ]
  "types aux frontières (épique #214, étape 6) : les messages vers l'objet sont vérifiés d'après
   les signatures déclarées de sa classe (arguments : responsable celui qui tient le mandataire ;
   résultat : l'objet), BoundaryTypeError"
  checkTypes [ typed := TypedBoundary named: 'bord ' , rootClass name ]
  typedBoundary [ ^typed ]
  edgeKind [ ^#wrapped ]
  "texte de Edge describe: pour un de ses mandataires"
  describeProxy [
    | s ex |
    s := WriteStream on: String new.
    s nextPutAll: 'wrapped, membrane'.
    views isEmpty ifFalse: [
      s nextPutAll: ', vues :'.
      views do: [:v | s space; nextPutAll: v]].
    ex := explicit at: rootClass ifAbsent: [nil].
    ex isNil ifFalse: [
      s nextPutAll: ', permis :'.
      (ex asArray sort: [:a :b | a <= b]) do: [:sel | s space; nextPutAll: sel]].
    (otherwise == #opaque or: [otherwise == #all and: [views isEmpty and: [ex isNil]]])
      ifFalse: [s nextPutAll: ', sinon '; nextPutAll: otherwise].
    revoked ifTrue: [s nextPutAll: ', révoqué'].
    ^s contents
  ]
  "ce que le bord laisse passer, vu comme un protocole structurel (types) ; nil : tout"
  protocol [
    | p |
    p := self permittedFor: rootClass.
    p == #all ifTrue: [^nil].
    ^TyProtocol selectors: (p asArray sort: [:a :b | a <= b]) of: rootClass
  ]
  "bloc [:sélecteur :arguments | arguments] appelé avant chaque message vers l'objet (côté #out) :
   rend les arguments à passer, ou signale une erreur (qui ressort telle quelle)"
  check: aBlock [ check := aBlock ]
  "x traverse la membrane vers le côté side (#out : vers celui qui tient le mandataire de root,
   #in : vers l'objet enveloppé)"
  wrap: x side: side [ ^self wrap: x side: side depth: 0 ]
  wrap: x side: side depth: d [
    | cls table how |
    cls := x class.
    "ce que la classe déclare (89-views.st) : valeur, copie (champs qui traversent à leur tour ; au
     delà de 32 niveaux, enveloppée), sinon enveloppée"
    how := cls edgeCrossing.
    how == #value ifTrue: [^x].
    how == #copy ifTrue: [
      cls instanceFormat = 0 ifFalse: [^x shallowCopy].
      d < 32 ifTrue: [^self copy: x side: side depth: d]].
    cls == MembraneRef ifTrue: [
      "un de nos mandataires qui revient de l'autre côté : l'objet lui-même"
      ((x membraneIsOf: self) and: [(x membraneSideFor: self) ~~ side]) ifTrue: [^x membraneTargetFor: self]].
    table := side == #out ifTrue: [outward] ifFalse: [inward].
    ^table at: x ifAbsent: [
      "bord par vues, #refuse : un objet sans vue ne sort pas"
      (side == #out and: [otherwise == #refuse and: [(self hasViewFor: cls) not]])
        ifTrue: [^NotAllowed new messageText: 'no view for ' , cls name; signal].
      table at: x put: (self newProxy: x side: side)]
  ]
  "copie d'un objet à pointeurs dont la classe se déclare #copy : chaque champ traverse"
  copy: x side: side depth: d [
    | c |
    c := x shallowCopy.
    1 to: c instSize do: [:i | c instVarAt: i put: (self wrap: (c instVarAt: i) side: side depth: d + 1)].
    1 to: c basicSize do: [:i | c basicAt: i put: (self wrap: (c basicAt: i) side: side depth: d + 1)].
    ^c
  ]
  "erreur de l'objet pendant un message transmis : son texte seulement (MembraneError) ; une
   révocation ressort telle quelle"
  failed: e [
    (e isKindOf: RevokedReference) ifTrue: [^e pass].
    ^MembraneError new messageText: e messageText asString; signal
  ]
  "nouveau mandataire de x du côté side : compilé (côté #out) quand le bord permet un ensemble fini
   de sélecteurs pour la classe de x"
  newProxy: x side: side [
    | p c |
    side == #out ifTrue: [
      p := self permittedFor: x class.
      (p ~~ #all and: [p notEmpty]) ifTrue: [
        c := MembraneRef compiledFor: x class views: views extra: (explicit at: x class ifAbsent: [nil]) selectors: p.
        c isNil ifFalse: [^c membrane: self target: x side: side]]].
    ^MembraneRef membrane: self target: x side: side
  ]
  "message reçu par un mandataire du côté side : l'objet le reçoit, arguments enveloppés vers lui,
   résultat vers l'appelant"
  forward: selector arguments: args target: target side: side [
    | inner r a |
    revoked ifTrue: [^RevokedReference signal].
    (side == #out and: [(self permits: selector to: target) not]) ifTrue: [
      ^NotAllowed new messageText: 'not allowed: ' , selector printString; signal].
    a := (side == #out and: [check notNil]) ifTrue: [check value: selector value: args] ifFalse: [args].
    (side == #out and: [typed notNil]) ifTrue: [typed check: selector arguments: a receiver: target].
    inner := side == #out ifTrue: [#in] ifFalse: [#out].
    r := [target perform: selector withArguments: (a collect: [:x | self wrap: x side: inner]) asArray]
      on: Error do: [:e | ^self failed: e].
    (side == #out and: [typed notNil]) ifTrue: [typed checkResult: r of: selector receiver: target].
    ^self wrap: r side: side
  ]
]

"membrane : un bord (nom d'origine, gardé)"
Edge subclass: Membrane [ ]

"Table d'identité d'un bord (plan des bords et des vues, étape 4) : objet -> son mandataire d'un
 côté, pour qu'un même objet rendu deux fois donne le même mandataire. Ne retient ni l'objet ni le
 mandataire : clé = identityHash de l'objet (stable : oid), valeur = WeakRef du mandataire (ou un
 tableau de WeakRef quand deux objets ont la même clé) ; une entrée vaut tant que le mandataire vit
 (lui tient l'objet). Un mandataire que plus rien ne tient meurt à la collecte : l'objet en aura un
 neuf la fois suivante, ce que personne ne peut distinguer (plus personne ne tient l'ancien). Les
 WeakRef mortes sont rendues (release) par un balayage quand la table a doublé depuis le précédent."
Object subclass: EdgeTable [
  | edge buckets count limit cleared |
  EdgeTable class >> on: anEdge [ ^self basicNew setEdge: anEdge ]
  setEdge: anEdge [ edge := anEdge. self init ]
  init [ buckets := Dictionary new. count := 0. limit := 64. cleared := WeakRef clearedCount ]
  at: x ifAbsent: aBlock [
    | b p |
    b := buckets at: x identityHash ifAbsent: [^aBlock value].
    (b class == WeakRef)
      ifTrue: [p := b value. (p notNil and: [(p membraneTargetFor: edge) == x]) ifTrue: [^p]]
      ifFalse: [b do: [:w | p := w value. (p notNil and: [(p membraneTargetFor: edge) == x]) ifTrue: [^p]]].
    ^aBlock value
  ]
  at: x put: aProxy [
    | h b w |
    h := x identityHash.
    w := WeakRef on: aProxy.
    b := buckets at: h ifAbsent: [nil].
    b isNil
      ifTrue: [buckets at: h put: w]
      ifFalse: [
        "une entrée morte à cette clé est remplacée"
        (b class == WeakRef)
          ifTrue: [b value isNil
            ifTrue: [b release. buckets at: h put: w. count := count - 1]
            ifFalse: [buckets at: h put: (Array with: b with: w)]]
          ifFalse: [buckets at: h put: b , (Array with: w)]].
    count := count + 1.
    count > limit ifTrue: [
      "rien n'est mort depuis le dernier balayage (aucune cellule faible vidée, ici ou ailleurs) :
       la table grandit sans balayer"
      WeakRef clearedCount = cleared ifTrue: [limit := limit * 2] ifFalse: [self sweep]].
    ^aProxy
  ]
  "les entrées mortes rendues"
  sweep [
    | keep |
    cleared := WeakRef clearedCount.
    keep := Dictionary new.
    count := 0.
    buckets keysAndValuesDo: [:h :b |
      (b class == WeakRef)
        ifTrue: [b value isNil
          ifTrue: [b release]
          ifFalse: [keep at: h put: b. count := count + 1]]
        ifFalse: [| live |
          live := b select: [:w | w value notNil].
          b do: [:w | w value isNil ifTrue: [w release]].
          live isEmpty ifFalse: [
            keep at: h put: (live size = 1 ifTrue: [live first] ifFalse: [live]).
            count := count + live size]]].
    buckets := keep.
    limit := count * 2 max: 64
  ]
  "nombre de mandataires vivants (balaie)"
  size [ self sweep. ^count ]
  releaseAll [
    buckets do: [:b | ((b class == WeakRef) ifTrue: [Array with: b] ifFalse: [b]) do: [:w | w release]].
    self init
  ]
]

"mandataire d'un bord : un Proxy (81-proxy.st) dont le cœur est une instance de MembraneRef ou d'une
 de ses sous-classes compilées ; tout message hors de son protocole passe par le bord. Il ne rend ni son objet
 ni son bord à qui le tient (étape 5) : le bord lit l'objet par membraneTargetFor: lui-même
 (comparé par identité : seul celui qui tient le bord le peut) ; describe et le genre passent par
 des messages qui ne rendent que du texte ou un symbole."
ProxyCore subclass: MembraneRef [
  | membraneOf membraneTarget membraneSide |
  MembraneRef class >> membrane: m target: t side: s [ | core | core := self basicNew. core setMembrane: m target: t side: s. ^self proxyFor: core ]
  "mandataire compilé (plan des bords et des vues, étape 3) : sous-classe privée de MembraneRef
   dont chaque sélecteur permis est une vraie méthode qui transmet à l'objet (révocation vérifiée,
   arguments enveloppés vers l'objet, erreur traduite, résultat enveloppé vers le détenteur) ; un
   sélecteur non permis tombe dans doesNotUnderstand: (NotAllowed). Créée au premier besoin pour
   une classe et un ensemble de sélecteurs, gardée ; nil si elle ne peut pas l'être (pas de miroir
   de structure : processus d'un vat léger) : le mandataire générique sert alors. Gardée dans le
   cache des vues de la classe (View edgeEntryOf:views:)."
  MembraneRef class >> compiledFor: aClass views: viewNames extra: selectors selectors: aSet [
    | e c m |
    "un processus sans le droit de créer une sous-classe de MembraneRef (vat léger) : le générique,
     sans rien garder (un autre processus le pourra)"
    m := UnitLinker mirror.
    (m notNil and: [m allows: MembraneRef]) ifFalse: [^nil].
    e := View edgeEntryOf: aClass views: viewNames extra: selectors.
    c := e at: 2.
    c isNil ifFalse: [^c == #none ifTrue: [nil] ifFalse: [c]].
    c := [self compileFor: aClass selectors: aSet] on: Error do: [:x | nil].
    e at: 2 put: (c ifNil: [#none]).
    ^c
  ]
  MembraneRef class >> compileFor: aClass selectors: aSet [
    | c m |
    m := UnitLinker mirror.
    m isNil ifTrue: [^nil].
    c := self primPrivateSubclass: 'MembraneRef[' , aClass name , ']' mirror: m.
    (c primCompile: 'class [ ^MembraneRef ]' mirror: m) isArray ifTrue: [^nil].
    aSet do: [:sel |
      ((self includesSelector: sel) or: [(ProxyCore includesSelector: sel) or: [sel == #== or: [sel == #doesNotUnderstand:]]]) ifFalse: [
        (c primCompile: (self forwarderSource: sel) mirror: m) isArray ifTrue: [^nil]]].
    ^c
  ]
  "source d'une méthode qui transmet sel"
  MembraneRef class >> forwarderSource: sel [
    | w kws n call call2 |
    w := WriteStream on: String new.
    call := WriteStream on: String new.
    n := sel numArgs.
    n = 0 ifTrue: [w nextPutAll: sel. call nextPutAll: sel].
    (n = 1 and: [sel last ~= $:]) ifTrue: [
      w nextPutAll: sel; nextPutAll: ' a1'.
      call nextPutAll: sel; nextPutAll: ' (membraneOf wrap: a1 side: #in)'].
    (n >= 1 and: [sel last = $:]) ifTrue: [
      kws := OrderedCollection new.
      call2 := WriteStream on: String new.
      sel do: [:ch | call2 nextPut: ch. ch = $: ifTrue: [kws add: call2 contents. call2 := WriteStream on: String new]].
      kws doWithIndex: [:k :i |
        w nextPutAll: k; nextPutAll: ' a'; print: i; space.
        call nextPutAll: k; nextPutAll: ' (membraneOf wrap: a'; print: i; nextPutAll: ' side: #in) ']].
    "bord révoqué ou qui vérifie les arguments (check: posé après la création du mandataire) : le
     chemin générique"
    w nextPutAll: ' [
  | r |
  membraneOf isPlain ifFalse: [^membraneOf forward: '; print: sel asSymbol; nextPutAll: ' arguments: {'.
    1 to: n do: [:i | i > 1 ifTrue: [w nextPutAll: '. ']. w nextPut: $a; print: i].
    w nextPutAll: '} target: membraneTarget side: #out].
  r := [membraneTarget '; nextPutAll: call contents; nextPutAll: '] on: Error do: [:e | ^membraneOf failed: e].
  ^membraneOf wrap: r side: #out
]'.
    ^w contents
  ]
  MembraneRef class >> isMembraneRef: x [ ^x class == MembraneRef ]
  setMembrane: m target: t side: s [ membraneOf := m. membraneTarget := t. membraneSide := s. ^proxy ]
  "champs pour l'inspecteur (l'objet enveloppé n'est pas montré : il est de l'autre côté)"
  inspectorFields [
    ^{Association key: 'côté' value: membraneSide.
      Association key: 'révoquée' value: membraneOf isRevoked}
  ]
  "l'objet et le côté, pour le bord seulement (anEdge comparé par identité : rien à forger)"
  membraneTargetFor: anEdge [ anEdge == membraneOf ifFalse: [^self membraneRefused]. ^membraneTarget ]
  membraneSideFor: anEdge [ anEdge == membraneOf ifFalse: [^self membraneRefused]. ^membraneSide ]
  membraneIsOf: anEdge [ ^anEdge == membraneOf ]
  membraneRefused [ ^NotAllowed new messageText: 'not this edge'; signal ]
  "texte de Edge describe: (le bord ne sort pas)"
  membraneDescription [ ^membraneOf describeProxy ]
  edgeKind [ ^#wrapped ]
  "la base objet le demande à toute valeur (89-dbbase.st) : répondu ici, sans traverser"
  dbIsStub [ ^false ]
  mustBeBoolean [ ^NonBooleanReceiver signalOn: proxy named: 'a MembraneRef' ]
  = x [ ^proxy == x ]
  hash [ ^proxy identityHash ]
  isNil [ ^false ]
  notNil [ ^true ]
  yourself [ ^proxy ]
  printOn: aStream [ aStream nextPutAll: 'a MembraneRef'. membraneOf isRevoked ifTrue: [aStream nextPutAll: ' (revoked)']. ^proxy ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  displayString [ ^self printString ]
  "ne se copie pas : passe par référence (FarRef) ; Wire, 88-wire.st"
  proxyWireForm [ ^WireError signal: 'wire: a membrane reference does not copy' ]
  printNl [ Transcript showCr: self printString. ^proxy ]
  displayNl [ Transcript showCr: self printString. ^proxy ]
  eventual [ ^EventualRef on: proxy ]
  "prédicats de type : une promesse (une référence) n'est ni un nombre ni une chaîne (réponse
   locale : sinon le repli de 3 + p recevrait une promesse au lieu d'un booléen)"
  isNumber [ ^false ]
  isInteger [ ^false ]
  isString [ ^false ]
  isSymbol [ ^false ]
  isCharacter [ ^false ]
  isArray [ ^false ]
  isFloat [ ^false ]
  isClass [ ^false ]
  isBlock [ ^false ]
  isKindOf: aClass [ ^self class == aClass ]
  isMemberOf: aClass [ ^self class == aClass ]
  respondsTo: aSymbol [ ^self class canUnderstand: aSymbol ]
  "tout autre message (perform: compris : ProxyCore le déballe) passe par la membrane"
  forward: aSelector arguments: args [ ^membraneOf forward: aSelector arguments: args target: membraneTarget side: membraneSide ]
]

"capacité d'exemple : lire les fichiers d'un répertoire, et rien d'autre"
Object subclass: DirectoryCapability [
  | dir |
  DirectoryCapability class >> on: aPath [ ^self new setDir: (Fs absolute: aPath) ]
  setDir: p [ dir := p ]
  check: aName [
    (aName isString and: [aName notEmpty and: [(aName includes: $/) not and: [aName ~= '..' and: [aName ~= '.']]]])
      ifFalse: [^NotAllowed new messageText: 'bad file name: ' , aName printString; signal].
    ^dir , '/' , aName
  ]
  read: aName [ ^Fs read: (self check: aName) ]
  names [ ^(Fs names: dir) asArray ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association BlockClosure Dictionary Error EventualRef FarRef Fs IdentityDictionary
  LightRef NonBooleanReceiver Object OrderedCollection Promise ProxyCore String Transcript
  TyProtocol TypedBoundary UnitLinker View ViewError WeakRef WireError WriteStream"
