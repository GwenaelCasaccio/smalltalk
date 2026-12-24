"Les types comme valeurs, étape 11 (#281) : constructeurs et copies modifiées tirés des types des
 variables d'instance.

   Object subclass: Person [
     | name email age |
     Person class >> classTypes [
       <ivar: #name type: 'String'>
       <ivar: #email type: 'String | nil'>
       <ivar: #age type: 'Integer'>
       <ivar: #age default: 0>
     ]
     validate [ ^age >= 0 or: ['age : négatif'] ]
   ]
   p := Person build: [:b | b name: 'Alice'; age: 30].
   p2 := p with: [:b | b age: 31].                    p reste inchangé

 Le constructeur accepte nom: pour chaque variable d'instance déclarée (<ivar: #x type: 'T'> dans
 classTypes de la classe ou d'une superclasse : une sous-classe ajoute ses champs) et refuse tout
 autre message. build est le seul point de validation :
   - un champ dont le type exclut nil (String) et sans valeur par défaut est obligatoire ;
   - chaque valeur est dans son type (TyType>>includes:self:, self désignant la classe construite) ;
   - valeur par défaut d'un champ : <ivar: #x default: littéral> (un littéral de pragma : true et
     false ne s'y écrivent pas, le parseur ne les garde pas), ou <ivar: #x type: 'T' default: l> ;
   - crochet facultatif validate des instances, appelé une fois l'objet rempli : true (ou nil) si
     l'objet est valide, false ou un texte qui nomme le champ sinon.
 L'objet est rempli par un miroir (LiveObjectMirror), sans setter dans la classe ; un champ non
 déclaré reste nil (with: le recopie). Toute erreur est une BuildError qui nomme la classe et le
 champ. Une classe qui ne veut être créée que par build: écrit `C class >> new [ ^self buildOnly ]`.
 Un nom de champ que tout objet comprend déjà (un sélecteur d'Object, comme value: ou name:) se donne
 par b set: #champ to: valeur.

 Non fait (noté dans le journal) : le gel des instances (<frozen>) demanderait une primitive de gel
 des objets ; la vérification statique des messages du constructeur."

"un objet que build: ou with: refuse : classe, champ (nil pour un invariant sans champ nommé)"
Error subclass: BuildError [
  | buildClass field problem |
  buildClass [ ^buildClass ]
  field [ ^field ]
  "la faute sans la classe ni le champ (« champ obligatoire manquant », « String attendu, reçu 3 »)"
  problem [ ^problem ]
  BuildError class >> class: aClass field: aName text: aString [ ^self class: aClass field: aName text: aString problem: aString ]
  BuildError class >> class: aClass field: aName text: aString problem: aShort [
    ^self new setClass: aClass field: aName problem: aShort; messageText: aClass name asString , ' : ' , aString; yourself
  ]
  setClass: aClass field: aName problem: aShort [ buildClass := aClass. field := aName. problem := aShort ]
]

"les champs d'une classe construite : nom, type, obligatoire, valeur par défaut (lus des pragmas de
 classTypes, superclasses d'abord)"
Object subclass: BuildShape [
  | buildClass fields types defaults stamp resolved |
  "formes déjà lues, par domaine : classe -> forme (table remplacée entière à chaque ajout, jamais
   modifiée en place : un processus qui la lit en même temps voit l'ancienne ou la nouvelle)"
  Shapes := DomainLocal new.
  "forme de aClass, relue si une méthode classTypes de la chaîne ou ses variables d'instance ont changé"
  BuildShape class >> of: aClass [
    | cache shape d |
    cache := Shapes value ifNil: [IdentityDictionary new].
    shape := cache at: aClass ifAbsent: [nil].
    (shape notNil and: [shape stamp = (self stampOf: aClass)]) ifTrue: [^shape].
    shape := self new setClass: aClass.
    d := IdentityDictionary new.
    cache keysAndValuesDo: [:k :v | d at: k put: v].
    d at: aClass put: shape.
    Shapes value: d.
    ^shape
  ]
  "ce dont la forme dépend : les méthodes classTypes de la chaîne (une méthode recompilée est un
   autre objet) et les noms des variables d'instance"
  BuildShape class >> stampOf: aClass [
    | r k |
    r := OrderedCollection new.
    k := aClass.
    [k notNil] whileTrue: [r add: (k class compiledMethodAt: #classTypes ifAbsent: [nil]). k := k superclass].
    r add: aClass allInstVarNames asArray.
    ^r asArray
  ]
  stamp [ ^stamp ]
  setClass: aClass [
    | chain k |
    buildClass := aClass.
    stamp := BuildShape stampOf: aClass.
    types := Dictionary new.
    resolved := Dictionary new.
    defaults := Dictionary new.
    chain := OrderedCollection new.
    k := aClass.
    [k notNil] whileTrue: [chain addFirst: k. k := k superclass].
    chain do: [:c | self readPragmasOf: c].
    fields := (aClass allInstVarNames collect: [:n | n asString]) select: [:n | types includesKey: n].
    fields := fields asArray
  ]
  readPragmasOf: aClass [
    | src |
    (aClass class includesSelector: #classTypes) ifFalse: [^self].
    src := aClass class sourceCodeAt: #classTypes.
    src isNil ifTrue: [^self].
    (StParser new parseMethod: src) pragmas do: [:p | | d n |
      d := TypeChecker partsOf: p.
      n := d at: 'ivar:' ifAbsent: [nil].
      n isNil ifFalse: [
        n := n asString.
        (d includesKey: 'type:') ifTrue: [| t |
          t := TypeParser parse: (d at: 'type:').
          types at: n put: t.
          resolved at: n put: (t resolved selfClass: buildClass)].
        (d includesKey: 'default:') ifTrue: [defaults at: n put: (d at: 'default:')]]]
  ]
  buildClass [ ^buildClass ]
  "noms des champs déclarés, dans l'ordre des variables d'instance"
  fields [ ^fields ]
  includesField: aName [ ^types includesKey: aName asString ]
  typeOf: aName [ ^types at: aName asString ]
  hasDefault: aName [ ^defaults includesKey: aName asString ]
  defaultOf: aName [ ^defaults at: aName asString ]
  "obligatoire : son type exclut nil et il n'a pas de valeur par défaut"
  isRequired: aName [ ^(self hasDefault: aName) not and: [((resolved at: aName asString) includes: nil) not] ]

  "--- construction"
  error: aName text: aString [ ^(BuildError class: buildClass field: aName text: aString) signal ]
  error: aName text: aString problem: aShort [ ^(BuildError class: buildClass field: aName text: aString problem: aShort) signal ]
  "un objet neuf rempli de ces valeurs (nom -> valeur ; les autres champs : valeur par défaut ou nil)"
  instanceWith: values [ ^self fill: buildClass basicNew from: values ]
  fill: anObject from: values [
    | m r |
    values keysDo: [:n | (self includesField: n) ifFalse: [self error: n text: 'champ inconnu : ' , n problem: 'champ inconnu']].
    m := LiveObjectMirror on: anObject.
    fields do: [:n | | v t |
      v := values at: n ifAbsent: [(self hasDefault: n) ifTrue: [self defaultOf: n] ifFalse: [
        (self isRequired: n) ifTrue: [self error: n text: 'champ obligatoire manquant : ' , n problem: 'champ obligatoire manquant'].
        nil]].
      t := self typeOf: n.
      ((resolved at: n) includes: v) ifFalse: [
        self error: n text: 'champ ' , n , ' : ' , (TypeConformance describeValue: v) , ' au lieu de ' , t printString
          problem: (TypeConformance describeValue: v) , ' au lieu de ' , t printString].
      m fieldNamed: n put: v].
    (anObject respondsTo: #validate) ifTrue: [
      r := anObject validate.
      r == false ifTrue: [self error: nil text: 'invariant violé'].
      r isString ifTrue: [self error: nil text: 'invariant violé : ' , r problem: r]].
    ^anObject
  ]
  "valeurs des champs déclarés d'un objet (nom -> valeur), et des autres variables (pour les recopier)"
  valuesOf: anObject [
    | m d |
    m := LiveObjectMirror on: anObject.
    d := Dictionary new.
    fields do: [:n | d at: n put: (m fieldNamed: n)].
    ^d
  ]
]

"reçoit les champs d'un objet à construire : nom: valeur (ou set: #nom to: valeur) ; tout autre
 message est refusé"
Object subclass: ObjectBuilder [
  | shape values |
  ObjectBuilder class >> shape: aShape values: aDictionary [ ^self new setShape: aShape values: aDictionary ]
  setShape: aShape values: aDictionary [ shape := aShape. values := aDictionary ]
  shape [ ^shape ]
  "valeurs données jusqu'ici (nom -> valeur)"
  values [ ^values ]
  set: aName to: aValue [
    (shape includesField: aName) ifFalse: [^shape error: aName asString text: 'champ inconnu : ' , aName asString].
    values at: aName asString put: aValue.
    ^aValue
  ]
  doesNotUnderstand: aMessage [
    | sel |
    sel := aMessage selector.
    (sel numArgs = 1 and: [sel last = $: and: [(sel indexOf: $:) = sel size]])
      ifTrue: [^self set: (sel copyFrom: 1 to: sel size - 1) to: aMessage arguments first].
    ^shape error: sel asString text: 'champ inconnu : ' , sel asString
  ]
  build [ ^shape instanceWith: values ]
]

Object extend [
  "un objet de cette classe construit par aBlock (qui reçoit un ObjectBuilder), validé (types des
   variables d'instance, champs obligatoires, crochet validate)"
  Object class >> build: aBlock [
    | b |
    b := ObjectBuilder shape: (BuildShape of: self) values: Dictionary new.
    aBlock value: b.
    ^b build
  ]
  "à mettre dans new d'une classe qui ne se crée que par build:"
  Object class >> buildOnly [ ^(BuildError class: self field: nil text: 'se construit par build:') signal ]
  "copie modifiée : un constructeur initialisé avec les champs déclarés du receveur, aBlock, puis
   une nouvelle instance validée ; le receveur n'est jamais modifié. Les variables d'instance non
   déclarées sont recopiées telles quelles"
  with: aBlock [
    | shape b r m src |
    shape := BuildShape of: self class.
    b := ObjectBuilder shape: shape values: (shape valuesOf: self).
    aBlock value: b.
    r := self class basicNew.
    m := LiveObjectMirror on: r.
    src := LiveObjectMirror on: self.
    self class allInstVarNames do: [:n | (shape includesField: n) ifFalse: [m fieldNamed: n put: (src fieldNamed: n)]].
    ^shape fill: r from: b values
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Dictionary DomainLocal Error IdentityDictionary LiveObjectMirror Object OrderedCollection StParser TypeChecker TypeConformance TypeParser"
