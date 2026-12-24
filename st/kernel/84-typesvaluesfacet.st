"Les types comme valeurs, étape 3 (#240) : un protocole décrit exactement une autorité, les
 messages qu'on a le droit d'envoyer.

   lecture := compte restrictedTo: '{ balance -> Integer; owner -> String }'.
   lecture balance                      → l'entier, vérifié
   lecture deposit: 10                  → FacetViolation : #deposit: hors du protocole
   guichet := compte restrictedTo: '{ deposit: Integer -> nil; history -> { size -> Integer } }'.
   guichet deposit: 'dix'               → FacetViolation : argument 1 de #deposit: : String au lieu de Integer
   guichet history                      → une facette { size -> Integer } de l'historique (atténué)
   vat offer: compte as: '{ balance -> Integer }'          interface d'un vat (messages vérifiés à l'arrivée)
   vatLéger run: [facette]                                facette faite par l'hôte, servie par le vat
   (TypedFacet stubOn: uneFarRef type: '{ deposit: Integer -> any }')   souche : arguments vérifiés au départ
   Edge on: compte type: '{ balance -> Integer }'          membrane transitive par-dessus la facette

 Une facette est un mandataire (Proxy) dont le gestionnaire (TypedFacetHandler) ne transmet que les
 messages du protocole :
   - les arguments sont vérifiés (includes:) à l'entrée, le résultat à la sortie ;
   - un résultat dont le type est un protocole (anonyme ou nommé) sort lui-même en facette de ce
     protocole ; un résultat qui est la cible sort en la facette (la cible ne s'échappe jamais) ;
   - perform:, perform:with:… et perform:withArguments: sont le message qu'ils désignent : vérifié
     comme lui ;
   - la facette répond elle-même, sans rien demander à la cible, à respondsTo: (les sélecteurs du
     protocole seulement), class (TypedFacet), printString, printOn:, displayString (« a TypedFacet
     { … } »), isNil, notNil, facetType ; identityHash et ~~ regardent la facette ;
   - tout autre message, réflexion comprise (instVarAt:, instVarNamed:, basicAt:, class…, become…),
     est refusé par FacetViolation, qui nomme le sélecteur ; la cible ne reçoit rien ;
   - pas de déballage : une primitive ne reçoit jamais la cible ; Wire refuse de copier la facette.
 Un miroir (LiveObjectMirror) ne lit pas les champs d'un mandataire : la cible reste cachée."

"un message refusé par une facette : hors du protocole, argument ou résultat hors du type"
ProxyAccessDenied subclass: FacetViolation [
  | selector reason |
  FacetViolation class >> selector: aSymbol reason: aString [ ^self new setSelector: aSymbol reason: aString ]
  setSelector: aSymbol reason: aString [ selector := aSymbol. reason := aString. self messageText: aString ]
  selector [ ^selector ]
]

"la classe que rend une facette à class (jamais instanciée : les facettes sont des Proxy)"
Object subclass: TypedFacet [
  "facette de anObject restreinte au protocole aType (texte ou type)"
  TypedFacet class >> on: anObject type: aType [ ^Proxy target: anObject handler: (TypedFacetHandler type: aType) ]
  "souche d'une référence lointaine (FarRef, promesse) : les arguments sont vérifiés avant l'envoi,
   le résultat (une promesse) n'est pas regardé"
  TypedFacet class >> stubOn: aRef type: aType [ ^Proxy target: aRef handler: ((TypedFacetHandler type: aType) checkResults: false; yourself) ]
  TypedFacet class >> new [ ^self error: 'une facette se crée par restrictedTo:' ]
  TypedFacet class >> basicNew [ ^self error: 'une facette se crée par restrictedTo:' ]
]

ProxyPolicyHandler subclass: TypedFacetHandler [
  | type protocol resolved sigs checkResults checks |
  TypedFacetHandler class >> type: aType [ ^self new setType: (TyType coerce: aType) ]
  setType: aType [
    type := aType.
    resolved := aType resolved.
    protocol := aType isProtocol ifTrue: [aType] ifFalse: [
      (aType isRef and: [(resolved classOfRef: aType) isNil])
        ifTrue: [resolved protocolNamed: aType]
        ifFalse: [^FacetViolation new signal: 'une facette se décrit par un protocole, pas par ' , aType printString]].
    sigs := IdentityDictionary new.
    checks := IdentityDictionary new.
    protocol sigs do: [:s |
      sigs at: s selector put: s.
      checks at: s selector put: {(s args collect: [:a | self checkerFor: a]). self checkerFor: s result. self protocolOf: s result}].
    checkResults := true.
    resolved resolveAll
  ]
  "vérification précalculée d'un type : nil (any, unknown), une classe (nom simple : la classe de la
   valeur, lue sans message), sinon le type (chemin général de ResolvedType)"
  checkerFor: t [
    (t isAny or: [t isUnknown]) ifTrue: [^nil].
    (t isRef and: [t isTuple not and: [t typeArguments isEmpty]]) ifTrue: [(resolved classOfRef: t) ifNotNil: [:k | ^k]].
    ^t
  ]
  value: v passes: checker [
    | c |
    checker isNil ifTrue: [^true].
    (checker isKindOf: TyType) ifTrue: [^resolved value: v in: checker].
    c := resolved classOf: v.
    c == checker ifTrue: [^true].
    c == UndefinedObject ifTrue: [^false].
    c == Proxy ifTrue: [^true].
    ^c inheritsFrom: checker
  ]
  "le type de la facette, son protocole (signatures)"
  facetType [ ^type ]
  protocol [ ^protocol ]
  checkResults: aBoolean [ checkResults := aBoolean ]
  allowsUnwrapping [ ^false ]
  wireFormOf: p target: t [ ^WireError signal: 'wire: une facette ne se copie pas' ]
  allows: aSymbol [ ^sigs includesKey: aSymbol ]
  deny: aSymbol reason: aString [ ^(FacetViolation selector: aSymbol reason: aString) signal ]
  deliver: s arguments: args proxy: p target: t [
    | sig r ck |
    "les messages de la facette elle-même : rien n'est demandé à la cible"
    (sigs includesKey: s) ifFalse: [
      s == #respondsTo: ifTrue: [^self allows: args first].
      s == #class ifTrue: [^TypedFacet].
      (s == #printString or: [s == #displayString]) ifTrue: [^'a TypedFacet ' , type printString].
      s == #printOn: ifTrue: [args first nextPutAll: 'a TypedFacet ' , type printString. ^p].
      s == #isNil ifTrue: [^false].
      s == #notNil ifTrue: [^true].
      s == #facetType ifTrue: [^type].
      (#(#perform: #perform:with: #perform:with:with: #perform:with:with:with:) includes: s) ifTrue: [
        ^self deliver: args first asSymbol arguments: (args copyFrom: 2 to: args size) proxy: p target: t].
      s == #perform:withArguments: ifTrue: [^self deliver: args first asSymbol arguments: (args at: 2) asArray proxy: p target: t].
      ^self deny: s reason: s printString , ' hors du protocole ' , type printString].
    sig := sigs at: s.
    ck := checks at: s.
    (ck at: 1) doWithIndex: [:c :i | | at |
      (self value: (args at: i) passes: c) ifFalse: [
        at := sig args at: i.
        ^self deny: s reason: 'argument ' , i printString , ' de ' , s printString , ' : '
          , (TypeConformance describeValue: (args at: i)) , ' au lieu de ' , at printString]].
    r := t perform: s withArguments: args.
    checkResults ifFalse: [^r == t ifTrue: [p] ifFalse: [r]].
    "la cible rendue : la facette elle-même, ou une facette du protocole du résultat"
    r == t ifTrue: [^(ck at: 3) ifNil: [p] ifNotNil: [:proto | TypedFacet on: t type: proto]].
    (self value: r passes: (ck at: 2)) ifFalse: [
      ^self deny: s reason: 'résultat de ' , s printString , ' : ' , (TypeConformance describeValue: r) , ' au lieu de ' , sig result printString].
    ^self attenuate: r protocol: (ck at: 3)
  ]
  "un résultat dont le type est un protocole sort en facette de ce protocole"
  attenuate: r protocol: proto [
    proto isNil ifTrue: [^r].
    (r isNil or: [r isNumber or: [r isString or: [r isCharacter or: [r == true or: [r == false]]]]]) ifTrue: [^r].
    ^TypedFacet on: r type: proto
  ]
  "le protocole d'un type de résultat (anonyme ou nommé), nil pour un autre type"
  protocolOf: rt [
    rt isProtocol ifTrue: [^rt].
    (rt isRef and: [rt isTuple not and: [(resolved classOfRef: rt) isNil]]) ifTrue: [^resolved protocolNamed: rt].
    ^nil
  ]
]

Object extend [
  "facette du receveur restreinte au protocole aType (texte ou TyType) : seuls ses messages passent,
   arguments et résultats vérifiés"
  restrictedTo: aType [ ^TypedFacet on: self type: aType ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array IdentityDictionary Object Proxy UndefinedObject ProxyAccessDenied ProxyPolicyHandler TyType TypeConformance WireError"
