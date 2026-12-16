"Typage, épique #214, étape 6 : types aux frontières du système. Le typage est graduel et pas
 sûr : à une frontière (message reçu par un vat, par un bord, requête RPC, appel du FFI, objet
 écrit dans la base), une valeur est comparée au type déclaré, et une violation désigne qui l'a
 fournie (l'envoyeur pour un argument, le receveur pour un résultat). Coupé par défaut : rien n'est
 regardé tant qu'une frontière n'est pas activée (aVat checkTypes, anEdge checkTypes,
 aChannel signature:args:result:, aSession signature:args:result:, aDb checkTypes: true).

 Seules les signatures déclarées comptent (pragmas, déclarations à part), jamais les inférées : une
 signature inférée peut être plus étroite que ce que la méthode accepte. Les valeurs sont regardées
 sans leur envoyer de message (classe, contenu des collections suivies, au plus 200 éléments) ; un
 mandataire (DbStub, MembraneRef, FarRef, Promise, LightRef) est toujours accepté.

   (TypedBoundary named: 'essai') check: #deposit: arguments: {'dix'} receiver: anAccount
     → BoundaryTypeError : « essai : argument 1 de #deposit: : String au lieu de Integer
       (responsable : l'envoyeur) »"

"une valeur qui ne respecte pas le type déclaré, à une frontière"
Error subclass: BoundaryTypeError [
  | boundary selector what expected value responsible |
  BoundaryTypeError class >> boundary: b selector: s what: w expected: t value: v responsible: r [
    ^self new setBoundary: b selector: s what: w expected: t value: v responsible: r
  ]
  setBoundary: b selector: s what: w expected: t value: v responsible: r [
    boundary := b. selector := s. what := w. expected := t. value := v. responsible := r
  ]
  boundary [ ^boundary ]
  selector [ ^selector ]
  "'argument 2', 'résultat', 'variable d''instance x', 'nombre d''arguments'"
  what [ ^what ]
  "le type attendu (un entier pour un nombre d'arguments)"
  expected [ ^expected ]
  value [ ^value ]
  "#sender (l'envoyeur, l'appelant) ou #receiver (le receveur, l'autre bout pour un résultat)"
  responsible [ ^responsible ]
  messageText [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: boundary; nextPutAll: ' : '; nextPutAll: what.
    selector isNil ifFalse: [s nextPutAll: ' de '; nextPutAll: (selector isSymbol ifTrue: [selector printString] ifFalse: [selector])].
    expected isInteger
      ifTrue: [s nextPutAll: ' : '; print: value; nextPutAll: ' au lieu de '; print: expected]
      ifFalse: [s nextPutAll: ' : '; nextPutAll: (TypeConformance describeValue: value); nextPutAll: ' au lieu de '; print: expected].
    s nextPutAll: ' (responsable : '; nextPutAll: (responsible == #sender ifTrue: ['l''envoyeur'] ifFalse: ['le receveur']); nextPutAll: ')'.
    ^s contents
  ]
]

"une valeur vivante comparée à un type, sans lui envoyer de message (sauf dbIsStub) ; les noms
 de classes se résolvent par un bloc (environnement vivant par défaut)"
Object subclass: TypeConformance [
  | resolver memo limit |
  TypeConformance class >> new [ ^self resolver: [:n | TypeEnvironment standard liveClassNamed: n] ]
  TypeConformance class >> resolver: aBlock [ ^self basicNew setResolver: aBlock ]
  "la classe d'une valeur, sans message pour un mandataire"
  TypeConformance class >> describeValue: v [
    v dbIsStub ifTrue: [^'DbStub'].
    ^v class name asString
  ]
  setResolver: aBlock [ resolver := aBlock. memo := Dictionary new. limit := 200 ]
  "éléments regardés au plus dans une collection (200 par défaut)"
  limit: n [ limit := n ]
  classNamed: aString [
    ^memo at: aString ifAbsentPut: [| c | c := resolver value: aString. (c isKindOf: Behavior) ifTrue: [c] ifFalse: [nil]]
  ]
  isProxyClassName: aName [ ^#(#DbStub #MembraneRef #FarRef #Promise #LightRef #RemoteRef) includes: aName asSymbol ]
  classOfValue: v [ v dbIsStub ifTrue: [^nil]. ^v class ]
  value: v conforms: t [
    | c |
    (t isAny or: [t isUnknown or: [t isProtocol or: [t isSelfType]]]) ifTrue: [^true].
    t isUnion ifTrue: [^t members anySatisfy: [:m | self value: v conforms: m]].
    v dbIsStub ifTrue: [^true].
    c := v class.
    (self isProxyClassName: c name) ifTrue: [^true].
    t isNever ifTrue: [^false].
    t isNilType ifTrue: [^v isNil].
    (t isRef and: [t args notEmpty]) ifTrue: [
      (self class: c conforms: (TyRef name: t name args: #()) self: nil) ifFalse: [^false].
      ^self elementsOf: v conform: t].
    ^self class: c conforms: t self: nil
  ]
  "contenu (au plus limit éléments regardés) d'une collection suivie"
  elementsOf: v conform: t [
    | n |
    n := 0.
    t args size = 1 ifTrue: [
      (v isKindOf: Collection) ifFalse: [^true].
      v do: [:e | n := n + 1. n > limit ifTrue: [^true]. (self value: e conforms: t args first) ifFalse: [^false]].
      ^true].
    (t args size = 2 and: [v isKindOf: Dictionary]) ifTrue: [
      v keysAndValuesDo: [:k :e | n := n + 1. n > limit ifTrue: [^true].
        ((self value: k conforms: t args first) and: [self value: e conforms: t args last]) ifFalse: [^false]]].
    ^true
  ]
  "c (une classe) se range dans t ; k : la classe de self (nil : tout self convient)"
  class: c conforms: t self: k [
    | n d |
    (t isAny or: [t isUnknown or: [t isProtocol]]) ifTrue: [^true].
    t isUnion ifTrue: [^t members anySatisfy: [:m | self class: c conforms: m self: k]].
    (self isProxyClassName: c name) ifTrue: [^true].
    t isNever ifTrue: [^false].
    t isNilType ifTrue: [^c == UndefinedObject].
    t isSelfType ifTrue: [^k isNil or: [c == k or: [c inheritsFrom: k]]].
    t isBlockType ifTrue: [^c == BlockClosure or: [c inheritsFrom: BlockClosure]].
    t isMeta ifTrue: [
      c isMeta ifFalse: [^false].
      d := self classNamed: t instanceType name.
      ^d isNil or: [c instanceClass == d or: [c instanceClass inheritsFrom: d]]].
    t isRef ifFalse: [^true].
    n := t name.
    n = 'Boolean' ifTrue: [^c == True or: [c == False]].
    d := self classNamed: n.
    "nom inconnu (paramètre de type, classe d'un modèle) : pas de jugement"
    d isNil ifTrue: [^true].
    ^c == d or: [c inheritsFrom: d]
  ]
]

"une frontière nommée : arguments et résultats comparés aux signatures déclarées de la classe du
 receveur (en remontant), variables d'instance aux types déclarés, appels par nom (RPC, FFI) à
 des signatures données"
Object subclass: TypedBoundary [
  | name env conformance violations |
  TypedBoundary class >> named: aString [ ^self basicNew setName: aString ]
  "types des bibliothèques C (GObject Introspection) en types Smalltalk ; un nom inconnu reste tel quel"
  TypedBoundary class >> typeForC: aString [
    | t |
    t := #(#('gint' 'Integer') #('guint' 'Integer') #('gint8' 'Integer') #('guint8' 'Integer') #('gint16' 'Integer')
      #('guint16' 'Integer') #('gint32' 'Integer') #('guint32' 'Integer') #('gint64' 'Integer') #('guint64' 'Integer')
      #('glong' 'Integer') #('gulong' 'Integer') #('gsize' 'Integer') #('gssize' 'Integer') #('gunichar' 'Integer')
      #('gfloat' 'Float') #('gdouble' 'Float') #('gboolean' 'Boolean') #('utf8' 'String') #('filename' 'String')
      #('gchar*' 'String') #('none' 'nil') #('void' 'nil') #('GBytes' 'ByteArray') #('gpointer' 'any'))
      detect: [:p | (p at: 1) = aString] ifNone: [nil].
    ^t isNil ifTrue: [aString] ifFalse: [t at: 2]
  ]
  "un type donné en texte, en type C ou déjà lu"
  TypedBoundary class >> typeOf: x [
    (x isKindOf: TyType) ifTrue: [^x].
    ^TypeParser parse: (self typeForC: x asString)
  ]
  setName: aString [
    name := aString.
    env := TypeEnvironment standard.
    conformance := TypeConformance new.
    violations := 0
  ]
  name [ ^name ]
  "violations signalées par cette frontière"
  violations [ ^violations ]
  conformance [ ^conformance ]
  "signature déclarée de sel pour aClass (en remontant), nil sinon"
  declaredSigOf: sel for: aClass [
    | k |
    k := aClass.
    [k notNil] whileTrue: [| info s |
      env loadAnnotationsOf: k instanceClass.
      info := env classInfo: k instanceClass name asString.
      info isNil ifFalse: [
        s := info declaredSigFor: sel meta: k isMeta.
        s isNil ifFalse: [^s]].
      k := k superclass].
    ^nil
  ]
  "types déclarés des variables d'instance de aClass (en remontant) : nom -> type"
  declaredIvarsOf: aClass [
    | d k |
    d := Dictionary new.
    k := aClass.
    [k notNil] whileTrue: [| info |
      env loadAnnotationsOf: k instanceClass.
      info := env classInfo: k instanceClass name asString.
      (info notNil and: [k isMeta not]) ifTrue: [
        info ivars keysAndValuesDo: [:n :t | (d includesKey: n) ifFalse: [d at: n put: t]]].
      k := k superclass].
    ^d
  ]
  violation: sel what: w expected: t value: v responsible: r [
    violations := violations + 1.
    ^(BoundaryTypeError boundary: name selector: sel what: w expected: t value: v responsible: r) signal
  ]
  "--- messages : arguments à l'arrivée (responsable : l'envoyeur), résultat (le receveur)"
  check: sel arguments: args receiver: target [
    | c sig |
    c := conformance classOfValue: target.
    c isNil ifTrue: [^args].
    sig := self declaredSigOf: sel asSymbol for: c.
    sig isNil ifTrue: [^args].
    sig args doWithIndex: [:t :i |
      (i <= args size and: [(conformance value: (args at: i) conforms: t) not]) ifTrue: [
        self violation: sel asSymbol what: 'argument ' , i printString expected: t value: (args at: i) responsible: #sender]].
    ^args
  ]
  checkResult: v of: sel receiver: target [
    | c sig t |
    c := conformance classOfValue: target.
    c isNil ifTrue: [^v].
    sig := self declaredSigOf: sel asSymbol for: c.
    sig isNil ifTrue: [^v].
    t := sig result.
    t isSelfType ifTrue: [
      (conformance classOfValue: v) ifNotNil: [:k | (conformance class: k conforms: t self: c) ifFalse: [
        self violation: sel asSymbol what: 'résultat' expected: t value: v responsible: #receiver]].
      ^v].
    (conformance value: v conforms: t) ifFalse: [self violation: sel asSymbol what: 'résultat' expected: t value: v responsible: #receiver].
    ^v
  ]
  "--- objets (base objet) : chaque variable d'instance déclarée (responsable : celui qui écrit)"
  checkObject: anObject [
    | c decl names |
    c := conformance classOfValue: anObject.
    c isNil ifTrue: [^anObject].
    (conformance isProxyClassName: c name) ifTrue: [^anObject].
    decl := self declaredIvarsOf: c.
    decl isEmpty ifTrue: [^anObject].
    names := c allInstVarNames.
    names doWithIndex: [:n :i | | t v |
      t := decl at: n asString ifAbsent: [nil].
      t isNil ifFalse: [
        v := anObject instVarAt: i.
        "nil : pas encore écrite (les déclarations ne portent pas le nil initial)"
        (v isNil or: [conformance value: v conforms: t]) ifFalse: [
          self violation: nil what: 'variable d''instance ' , n , ' de ' , c name expected: t value: v responsible: #sender]]].
    ^anObject
  ]
  "--- appels par nom (RPC, FFI) : signature = {types des arguments. type du résultat}"
  checkCall: aName arguments: args signature: sig [
    | types |
    types := sig at: 1.
    args size = types size ifFalse: [
      ^self violation: aName what: 'nombre d''arguments' expected: types size value: args size responsible: #sender].
    types doWithIndex: [:t :i |
      (conformance value: (args at: i) conforms: t) ifFalse: [
        self violation: aName what: 'argument ' , i printString expected: t value: (args at: i) responsible: #sender]].
    ^args
  ]
  checkCall: aName result: v signature: sig [
    (conformance value: v conforms: (sig at: 2)) ifFalse: [
      self violation: aName what: 'résultat' expected: (sig at: 2) value: v responsible: #receiver].
    ^v
  ]
  printOn: aStream [ aStream nextPutAll: 'a TypedBoundary('; nextPutAll: name; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Behavior BlockClosure Collection Dictionary Error False Object String True TyRef TyType
  TypeEnvironment TypeParser UndefinedObject WriteStream"
