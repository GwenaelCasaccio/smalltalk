"Bords (plan des domaines, étape 1) : un Edge enveloppe un objet dans un mandataire (MembraneRef) ;
 réglages : sélecteurs permis (atténuation), transitivité, vérification des arguments, révocation.

   e := Edge on: obj allowing: #(#a #b:) transitive: true.     bord transitif = membrane
   e := Edge facet: obj allowing: #(#a #b:).                   bord non transitif = facette
   e check: [:sel :args | args].                               vérifie ou corrige les arguments
   e proxy.  e revoke.  e isTransitive.  e edgeKind (#wrapped)
   Edge kindOf: x        #direct, #wrapped (mandataire d'un bord) ou #eventual (LightRef, FarRef,
                         promesse, EventualRef), sans rien envoyer à x d'autre que class

 Une facette ne laisse passer que les sélecteurs permis vers l'objet ; arguments et résultats
 passent tels quels (sauf l'objet lui-même rendu : le mandataire), une erreur de l'objet ressort en
 texte seulement (MembraneError). La facette du bureau (DesktopFacet, 93-desktopvat.st) en est une.

 Membranes (plan des vats, étape 7) : une membrane enveloppe un objet dans un mandataire ; tout ce
 qui la traverse (arguments, résultats, blocs, objets rendus) est enveloppé à son tour, dans les
 deux sens, et un mandataire qui revient de l'autre côté redevient l'objet. revoke coupe d'un coup
 tous les mandataires de la membrane : plus aucun message ne passe (RevokedReference).

   m := Membrane on: obj.             (ou on: obj allowing: #(#read: #names) : atténuation)
   p := m proxy.                      à donner (localement, ou à un conteneur : w offer: p)
   m revoke.

 Atténuation : seuls les sélecteurs permis passent vers l'objet enveloppé et ce qu'il rend (pas
 les rappels vers l'extérieur) ; les autres → NotAllowed. Valeurs qui passent sans enveloppe :
 nil, booléens, SmallInteger, Character, Symbol, flottants, grands entiers ; String, ByteArray et Fraction : une copie ; Array : une
 copie, élément par élément. Une erreur de
 l'autre côté ressort comme MembraneError (son texte seulement : l'exception, ses contextes et ce
 qu'elle porte ne traversent pas). Limites : identité (un mandataire n'est pas == à l'objet), les
 mandataires sont gardés par la membrane tant qu'elle vit, ce qui perce sans miroirs (instVarAt:
 d'un objet sans enveloppe de l'intérieur, primitives sur les arguments) n'est pas couvert.

 Capacité d'exemple : DirectoryCapability on: répertoire (read: nom, names ; ni chemin ni ..)."

Error subclass: RevokedReference [ description [ ^'revoked reference' ] ]
Error subclass: NotAllowed [ ]
Error subclass: MembraneError [ ]

Object subclass: Edge [
  | root outward inward revoked allowed transitive check |
  "bord transitif (membrane), tout permis"
  Edge class >> on: anObject [ ^self on: anObject allowing: nil transitive: true ]
  Edge class >> on: anObject allowing: selectors [ ^self on: anObject allowing: selectors transitive: true ]
  Edge class >> on: anObject allowing: selectors transitive: aBoolean [
    ^self new setRoot: anObject allowed: (selectors isNil ifTrue: [nil] ifFalse: [selectors asSet]) transitive: aBoolean
  ]
  "bord non transitif : seuls ces sélecteurs, vers cet objet seulement"
  Edge class >> facet: anObject allowing: selectors [ ^self on: anObject allowing: selectors transitive: false ]
  "le bord d'une référence en clair (inspecteur) : genre, membrane ou facette, permis, révocation ;
   seuls class et les messages propres au mandataire lui sont envoyés"
  Edge class >> describe: x [
    | k m s |
    k := self kindOf: x.
    k == #eventual ifTrue: [^'eventual (' , x class name , ')'].
    k == #direct ifTrue: [^'direct'].
    m := x membraneOf.
    s := WriteStream on: String new.
    s nextPutAll: 'wrapped, '; nextPutAll: (m isTransitive ifTrue: ['membrane'] ifFalse: ['facette']).
    m allowed isNil ifFalse: [
      s nextPutAll: ', permis :'.
      (m allowed asArray sort: [:a :b | a <= b]) do: [:sel | s space; nextPutAll: sel]].
    m isRevoked ifTrue: [s nextPutAll: ', révoqué'].
    ^s contents
  ]
  "genre de bord d'une référence (seul class lui est envoyé : un mandataire y répond lui-même)"
  Edge class >> kindOf: x [
    | c |
    c := x class.
    c == MembraneRef ifTrue: [^#wrapped].
    (c == LightRef or: [c == FarRef or: [c == Promise or: [c == EventualRef]]]) ifTrue: [^#eventual].
    ^#direct
  ]
  setRoot: anObject allowed: aSet transitive: aBoolean [
    outward := IdentityDictionary new. inward := IdentityDictionary new.
    revoked := false. allowed := aSet. transitive := aBoolean.
    root := transitive
      ifTrue: [self wrap: anObject side: #out]
      ifFalse: [MembraneRef membrane: self target: anObject side: #out]
  ]
  "le mandataire de l'objet enveloppé"
  proxy [ ^root ]
  revoke [ revoked := true. outward := IdentityDictionary new. inward := IdentityDictionary new ]
  isRevoked [ ^revoked ]
  isTransitive [ ^transitive ]
  allowed [ ^allowed ]
  edgeKind [ ^#wrapped ]
  "ce que le bord laisse passer, vu comme un protocole structurel (types) ; nil : tout"
  protocol [
    allowed isNil ifTrue: [^nil].
    ^TyProtocol selectors: (allowed asArray sort: [:a :b | a <= b]) of: root membraneTarget class
  ]
  "bloc [:sélecteur :arguments | arguments] appelé avant chaque message vers l'objet (côté #out) :
   rend les arguments à passer, ou signale une erreur (qui ressort telle quelle)"
  check: aBlock [ check := aBlock ]
  "x traverse la membrane vers le côté side (#out : vers celui qui tient le mandataire de root,
   #in : vers l'objet enveloppé)"
  wrap: x side: side [ ^self wrap: x side: side depth: 0 ]
  wrap: x side: side depth: d [
    | cls table |
    cls := x class.
    "un tableau : copié, élément par élément (au-delà de 32 niveaux, enveloppé)"
    (cls == Array and: [d < 32]) ifTrue: [^x collect: [:e | self wrap: e side: side depth: d + 1]].
    (cls == UndefinedObject or: [cls == True or: [cls == False or: [cls == SmallInteger or: [cls == Character or: [cls == Symbol]]]]])
      ifTrue: [^x].
    (cls == String or: [cls == ByteArray]) ifTrue: [^x copy].
    "nombres : flottants et grands entiers gelés passent tels quels, une fraction est recopiée"
    (cls == SmallFloat64 or: [cls == BoxedFloat64 or: [cls == LargePositiveInteger or: [cls == LargeNegativeInteger]]])
      ifTrue: [^x].
    cls == Fraction ifTrue: [^Fraction numerator: x numerator denominator: x denominator].
    cls == MembraneRef ifTrue: [
      "un de nos mandataires qui revient de l'autre côté : l'objet lui-même"
      (x membraneOf == self and: [x membraneSide ~~ side]) ifTrue: [^x membraneTarget]].
    table := side == #out ifTrue: [outward] ifFalse: [inward].
    ^table at: x ifAbsent: [table at: x put: (MembraneRef membrane: self target: x side: side)]
  ]
  "message reçu par un mandataire du côté side : l'objet le reçoit, arguments enveloppés vers lui,
   résultat vers l'appelant"
  forward: selector arguments: args target: target side: side [
    | inner r a |
    revoked ifTrue: [^RevokedReference signal].
    (side == #out and: [allowed notNil and: [(allowed includes: selector) not]]) ifTrue: [
      ^NotAllowed new messageText: 'not allowed: ' , selector printString; signal].
    a := (side == #out and: [check notNil]) ifTrue: [check value: selector value: args] ifFalse: [args].
    transitive ifFalse: [
      r := [target perform: selector withArguments: a asArray]
        on: Error do: [:e |
          (e isKindOf: RevokedReference) ifTrue: [e pass].
          ^MembraneError new messageText: e messageText asString; signal].
      ^r == target ifTrue: [root] ifFalse: [r]].
    inner := side == #out ifTrue: [#in] ifFalse: [#out].
    r := [target perform: selector withArguments: (a collect: [:x | self wrap: x side: inner]) asArray]
      on: Error do: [:e |
        (e isKindOf: RevokedReference) ifTrue: [e pass].
        ^MembraneError new messageText: e messageText asString; signal].
    ^self wrap: r side: side
  ]
]

"membrane : bord transitif (nom d'origine, gardé)"
Edge subclass: Membrane [ ]

"mandataire d'un bord (sans superclasse : tout message passe par le bord)"
Object subclass: MembraneRef [
  | membraneOf membraneTarget membraneSide |
  MembraneRef class >> membrane: m target: t side: s [ ^self basicNew setMembrane: m target: t side: s ]
  MembraneRef class >> isMembraneRef: x [ ^x class == MembraneRef ]
  setMembrane: m target: t side: s [ membraneOf := m. membraneTarget := t. membraneSide := s ]
  "champs pour l'inspecteur (l'objet enveloppé n'est pas montré : il est de l'autre côté)"
  inspectorFields [
    ^{Association key: 'côté' value: membraneSide.
      Association key: 'révoquée' value: membraneOf isRevoked}
  ]
  membraneOf [ ^membraneOf ]
  membraneTarget [ ^membraneTarget ]
  membraneSide [ ^membraneSide ]
  edgeKind [ ^#wrapped ]
  class [ <primitive: #objectClass> ]
  "vraie classe (miroirs, sérialiseurs : Object>>basicClass), sans transmission"
  basicClass [ <primitive: #objectClass> ]
  identityHash [ <primitive: #objectIdentityHash> ]
  mustBeBoolean [ ^NonBooleanReceiver signalOn: self named: 'a MembraneRef' ]
  ~~ x [ ^(self == x) == false ]
  = x [ ^self == x ]
  hash [ ^self identityHash ]
  isNil [ ^false ]
  notNil [ ^true ]
  yourself [ ^self ]
  printOn: aStream [ aStream nextPutAll: 'a MembraneRef'. membraneOf isRevoked ifTrue: [aStream nextPutAll: ' (revoked)'] ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  displayString [ ^self printString ]
  printNl [ Transcript showCr: self printString ]
  displayNl [ Transcript showCr: self printString ]
  eventual [ ^EventualRef on: self ]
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
  "perform: (envoi différé, vats) : le vrai sélecteur passe par la membrane"
  perform: sel [ ^membraneOf forward: sel arguments: #() target: membraneTarget side: membraneSide ]
  perform: sel with: a [ ^membraneOf forward: sel arguments: {a} target: membraneTarget side: membraneSide ]
  perform: sel withArguments: args [ ^membraneOf forward: sel arguments: args target: membraneTarget side: membraneSide ]
  doesNotUnderstand: aMessage [
    ^membraneOf forward: aMessage selector arguments: aMessage arguments target: membraneTarget side: membraneSide
  ]
]
Eval [ MembraneRef instVarAt: 1 put: nil ]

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
"requires: Array Association BoxedFloat64 ByteArray Character Error EventualRef False FarRef Fraction Fs
  IdentityDictionary LargeNegativeInteger LargePositiveInteger LightRef NonBooleanReceiver Object Promise
  SmallFloat64 SmallInteger String Symbol Transcript True TyProtocol UndefinedObject WriteStream"
