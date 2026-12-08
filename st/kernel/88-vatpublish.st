"Publication des changements d'un vat dans le système (plan des vats légers, étape 7).

 Ce qu'un vat écrit reste à lui (modules instanciés, extensions sous sélecteurs privés) ; le rendre
 au système = le publier. La capacité SystemChanges (un miroir de structure et une politique, dans
 l'hôte) vérifie un texte de définitions et d'extensions de classes (syntaxe GNU, comme un module),
 puis le fait appliquer par le Deployer (commandes Changes : vérification des méthodes, changement
 de forme, journal) ; tout cela dans un tour de l'hôte, entre deux tours de chaque vat :

   cap := SystemChanges mirror: (StructureMirror system attenuateTo: {Object}).
   view := VatView standard. view allow: #publish:; allow: #preview:.
   view far: (cap publisherFor: view) as: #Publisher.
   vat := Vat light: 'dev' view: view.
   vat evaluate: 'Publisher publish: ''Object subclass: Foo [ bar [ ^1 ] ]'''.

 Le vat ne tient qu'une facette (ChangePublisher : publish: et preview:), en référence légère.
 Politique (réglée par l'hôte ; une capacité atténuée ne peut que restreindre) :
 - classes : celles que le miroir permet (une nouvelle classe : sa superclasse) ;
 - redéfinitions (méthode d'une classe déjà là, qui la comprend déjà, sauf classes créées par une
   publication de cette capacité) : refusées sauf allowRedefinitions: true ;
 - changement de la définition d'une classe existante : refusé sauf allowShapeChanges: true ;
 - publié depuis un vat : le code n'en peut pas plus que le vat (noms partagés par sa vue, classes
   de la publication ou publiées avant, sélecteurs qu'il importe ou que la publication définit —
   symboles littéraux compris —, ni <primitive:>, ni thisContext, ni affectation d'une globale ;
   valeurs initiales des variables de classe comprises) ;
 - reviewer: [:labels | vrai pour accepter] : relecture par l'hôte (une invite du bureau…) ;
 - revoke : la capacité et ses atténuations ne valent plus rien.
 Rendu : #(#published libellés…) ou #(#refused raisons…) ; journal : log (ChangePublication).
 Abandonner (discard) = ne pas publier : ce qui est privé disparaît avec le vat."
Object subclass: SystemChanges [
  | mirror parent revoked redefinitions shapes reviewer log owned |
  SystemChanges class >> mirror: aStructureMirror [ ^self new setMirror: aStructureMirror parent: nil ]
  setMirror: aMirror parent: aChanges [
    mirror := aMirror. parent := aChanges. revoked := false.
    redefinitions := aChanges notNil and: [aChanges allowsRedefinitions].
    shapes := aChanges notNil and: [aChanges allowsShapeChanges].
    aChanges isNil ifTrue: [log := OrderedCollection new. owned := Set new]
  ]
  root [ ^parent isNil ifTrue: [self] ifFalse: [parent root] ]
  "--- politique"
  allowRedefinitions: aBoolean [ redefinitions := aBoolean ]
  allowShapeChanges: aBoolean [ shapes := aBoolean ]
  allowsRedefinitions [ ^redefinitions and: [parent isNil or: [parent allowsRedefinitions]] ]
  allowsShapeChanges [ ^shapes and: [parent isNil or: [parent allowsShapeChanges]] ]
  reviewer: aBlock [ reviewer := aBlock ]
  reviewers [ ^parent isNil ifTrue: [{reviewer}] ifFalse: [parent reviewers copyWith: reviewer] ]
  "une capacité restreinte à des classes (et à leurs sous-classes), révoquée avec celle-ci"
  attenuateTo: classes [ ^SystemChanges new setMirror: (mirror attenuateTo: classes) parent: self ]
  revoke [ revoked := true ]
  isRevoked [ ^revoked or: [parent notNil and: [parent isRevoked]] ]
  "facette à donner à un vat (ou à sa vue, avant le link) : publish: et preview: seulement, bornés
   par ce vat"
  publisherFor: aVat [ ^ChangePublisher changes: self vat: aVat ]
  log [ ^self root rootLog ]
  rootLog [ ^log ]
  owned [ ^self root rootOwned ]
  rootOwned [ ^owned ]

  "--- publier"
  preview: aString [ ^self preview: aString for: nil ]
  preview: aString for: aVat [ ^(self examine: aString for: aVat) report ]
  publish: aString [ ^self publish: aString for: nil ]
  publish: aString for: aVat [
    | e |
    e := self examine: aString for: aVat.
    e isAccepted ifTrue: [
      (self reviewers allSatisfy: [:b | b isNil or: [(b value: e labels asArray) == true]])
        ifFalse: [e problem: 'refused by the reviewer']].
    e isAccepted ifTrue: [
      [e applied: (ChangeList fromCommands: e commands) applyCommands.
       self owned addAll: e newClasses]
        on: Error do: [:x | e failed: x messageText]].
    self log add: e.
    ^e report
  ]
  "vérifie sans rien changer ; rend la ChangePublication (libellés, problèmes, commandes)"
  examine: aString for: aVat [
    | e items defined sels allowed syms |
    e := ChangePublication publisher: (aVat isNil ifTrue: ['host'] ifFalse: [aVat name]) source: aString.
    self isRevoked ifTrue: [^e problem: 'revoked capability'].
    items := [(VatModule named: 'publication' source: aString) items] on: LinkError do: [:x | ^e problem: x messageText].
    syms := aVat isNil ifTrue: [nil] ifFalse: [aVat symbols].
    "classes de la publication : nom -> #(superclasse noms-des-variables variables-de-classe)"
    defined := Dictionary new.
    sels := IdentitySet new.
    items do: [:it | (it at: 7) do: [:md | sels add: (Symbol globalNamed: (md at: 2))]].
    self owned do: [:n | (Smalltalk at: (Symbol globalNamed: n) ifAbsent: [nil]) ifNotNil: [:c |
      (c isKindOf: Behavior) ifTrue: [sels addAll: c selectors; addAll: c class selectors]]].
    allowed := Set new.
    aVat isNil ifFalse: [
      aVat view names do: [:n | (aVat view modeOf: n) == #share ifTrue: [allowed add: n asString]]].
    allowed addAll: self owned.
    items do: [:it | (it at: 2) = 0 ifTrue: [allowed add: (it at: 4)]].
    items do: [:it | (it at: 2) = 0 ifTrue: [self examineDefinition: it into: e defined: defined allowed: allowed syms: syms sels: sels]].
    items do: [:it | self examineMethodsOf: it into: e defined: defined allowed: allowed syms: syms sels: sels].
    ^e
  ]
  classNamed: aName defined: defined [
    (defined includesKey: aName) ifTrue: [^#new].
    ^Smalltalk at: (Symbol globalNamed: aName) ifAbsent: [nil]
  ]
  examineDefinition: it into: e defined: defined allowed: allowed syms: syms sels: sels [
    | n supName sup old own cvars supIvars supCvars |
    n := it at: 4.
    supName := it at: 3.
    own := ((it at: 5) collect: [:v | v asString]) asArray.
    cvars := (it at: 6) collect: [:p | p at: 1].
    (supName isNil or: [syms notNil and: [(allowed includes: supName) not]]) ifTrue: [
      ^e problem: n , ': superclass ' , supName printString , ' is outside the publisher''s view'].
    sup := self classNamed: supName defined: defined.
    sup == #new
      ifTrue: [supIvars := (defined at: supName) at: 2. supCvars := (defined at: supName) at: 3]
      ifFalse: [
        (sup isKindOf: Behavior) ifFalse: [^e problem: n , ': superclass ' , supName , ' is not a class'].
        supIvars := (sup allInstVarNames collect: [:v | v asString]) asArray.
        supCvars := self visibleClassVarsOf: sup].
    defined at: n put: {supName. supIvars , own. supCvars , cvars}.
    old := Smalltalk at: (Symbol globalNamed: n) ifAbsent: [nil].
    old isNil
      ifTrue: [
        (sup == #new or: [StructureMirror mirror: mirror allows: sup])
          ifFalse: [^e problem: n , ': no authority over ' , supName].
        e newClass: n]
      ifFalse: [
        (old isKindOf: Behavior) ifFalse: [^e problem: n , ' is a global that is not a class'].
        (StructureMirror mirror: mirror allows: old) ifFalse: [^e problem: n , ': no authority over this class'].
        ((old superclass isNil ifTrue: [nil] ifFalse: [old superclass name asString]) = supName
            and: [((old instVarNames collect: [:v | v asString]) asArray) = own
            and: [old classVarNames asSet = (cvars collect: [:v | v asString]) asSet]])
          ifTrue: [^self]
          ifFalse: [
            (self allowsShapeChanges or: [self owned includes: n]) ifFalse: [
              ^e problem: n , ': changing the definition of an existing class needs allowShapeChanges:']]].
    syms isNil ifFalse: [
      (it at: 6) do: [:p | (p at: 2) isNil ifFalse: [
        self check: 'publishedInitialValue [ ^' , (p at: 2) , ' ]' ivars: #() cvars: supCvars , cvars
          label: n , ' ' , (p at: 1) into: e allowed: allowed syms: syms sels: sels]]].
    e define: n command: (Changes defineCommand: n superclass: supName instVarNames: own
      classVars: ((it at: 6) collect: [:p | (p at: 1) -> (p at: 2)]))
      label: (old isNil ifTrue: ['+ class '] ifFalse: ['~ class ']) , n
  ]
  visibleClassVarsOf: aClass [
    | r c |
    r := OrderedCollection new.
    c := aClass.
    [c notNil] whileTrue: [r addAll: c classVarNames. c := c superclass].
    ^r asArray
  ]
  examineMethodsOf: it into: e defined: defined allowed: allowed syms: syms sels: sels [
    | n target ivars cvars isNew |
    n := it at: 4.
    target := Smalltalk at: (Symbol globalNamed: n) ifAbsent: [nil].
    isNew := e newClasses includes: n.
    ((it at: 2) = 0 and: [(defined includesKey: n) not]) ifTrue: [^self].
    (defined includesKey: n)
      ifTrue: [ivars := (defined at: n) at: 2. cvars := (defined at: n) at: 3]
      ifFalse: [
        (target isKindOf: Behavior) ifFalse: [^e problem: n , ' (extend) is not a class'].
        (syms notNil and: [(allowed includes: n) not]) ifTrue: [^e problem: n , ' is outside the publisher''s view'].
        (StructureMirror mirror: mirror allows: target) ifFalse: [^e problem: n , ': no authority over this class'].
        ivars := (target allInstVarNames collect: [:v | v asString]) asArray.
        cvars := self visibleClassVarsOf: target].
    (isNew not and: [(target isKindOf: Behavior) not]) ifTrue: [^self].
    (it at: 7) do: [:md | | side sel label b |
      side := (md at: 1) or: [(it at: 2) = 2].
      sel := Symbol globalNamed: (md at: 2).
      label := n , (side ifTrue: [' class>>'] ifFalse: ['>>']) , (md at: 2).
      b := isNew ifTrue: [nil] ifFalse: [side ifTrue: [target class] ifFalse: [target]].
      (b notNil and: [(b canUnderstand: sel) and: [(self owned includes: n) not]]) ifTrue: [
        self allowsRedefinitions ifFalse: [e problem: label , ': redefines a method of the system (needs allowRedefinitions:)']].
      (b notNil and: [(b ownMethodAt: sel) notNil]) ifFalse: [b := nil].
      syms isNil ifFalse: [
        self check: (md at: 3) ivars: (side ifTrue: [#()] ifFalse: [ivars]) cvars: cvars
          label: label into: e allowed: allowed syms: syms sels: sels].
      e compile: (Changes compileCommand: (md at: 3) in: (side ifTrue: [n , ' class'] ifFalse: [n]))
        label: (b isNil ifTrue: ['+ '] ifFalse: ['~ ']) , label]
  ]
  "le code publié par un vat n'en peut pas plus que lui"
  check: aSource ivars: ivars cvars: cvars label: aLabel into: e allowed: allowed syms: syms sels: sels [
    | r tree |
    r := ModelClassMirror primCheck: aSource ivars: ivars classVars: cvars globals: allowed asArray.
    (r at: 1) == #error ifTrue: [^e problem: aLabel , ': ' , (r at: 3)].
    (r at: 4) do: [:w | e problem: aLabel , ': ' , w asString , ' is outside the publisher''s view'].
    tree := [StParser parseMethod: aSource] on: Error do: [:x | ^e problem: aLabel , ': ' , x messageText].
    (tree primitive isInteger and: [tree primitive ~= 0]) ifTrue: [e problem: aLabel , ': primitive pragma'].
    tree allNodes do: [:node |
      (node isVariable and: [node name asString = 'thisContext']) ifTrue: [e problem: aLabel , ': thisContext'].
      (node isAssignment and: [(allowed includes: node variable name asString)
          and: [(cvars includes: node variable name asString) not]])
        ifTrue: [e problem: aLabel , ': assigns the global ' , node variable name asString].
      node isMessage ifTrue: [self checkSymbol: node selector label: aLabel into: e syms: syms sels: sels].
      node class == StLiteralValueNode ifTrue: [self checkLiteral: node value label: aLabel into: e syms: syms sels: sels].
      node class == StLiteralArrayNode ifTrue: [self checkLiteral: node literalArrayValue label: aLabel into: e syms: syms sels: sels]]
  ]
  checkLiteral: v label: aLabel into: e syms: syms sels: sels [
    v isSymbol ifTrue: [^self checkSymbol: v label: aLabel into: e syms: syms sels: sels].
    v isArray ifTrue: [v do: [:x | self checkLiteral: x label: aLabel into: e syms: syms sels: sels]]
  ]
  checkSymbol: aSymbol label: aLabel into: e syms: syms sels: sels [
    | s |
    s := Symbol globalNamed: aSymbol.
    ((sels includes: s) or: [syms isImported: s]) ifFalse: [
      e problem: aLabel , ': ' , s printString , ' is not imported by the publisher']
  ]
]

"une publication : ce qu'elle change, ses problèmes, son issue"
Object subclass: ChangePublication [
  | publisher source labels problems commands newClasses outcome applied |
  ChangePublication class >> publisher: aString source: aSource [ ^self new setPublisher: aString source: aSource ]
  setPublisher: aString source: aSource [
    publisher := aString. source := aSource.
    labels := OrderedCollection new. problems := OrderedCollection new.
    commands := WriteStream on: (String new: 256). newClasses := OrderedCollection new
  ]
  publisher [ ^publisher ]
  source [ ^source ]
  labels [ ^labels ]
  problems [ ^problems ]
  commands [ ^commands contents ]
  newClasses [ ^newClasses ]
  outcome [ ^outcome ifNil: [problems isEmpty ifTrue: [#examined] ifFalse: [#refused]] ]
  isAccepted [ ^problems isEmpty and: [outcome isNil] ]
  problem: aString [ (problems includes: aString) ifFalse: [problems add: aString] ]
  newClass: aName [ newClasses add: aName ]
  define: aName command: aCommand label: aLabel [ commands nextPutAll: aCommand. labels add: aLabel ]
  compile: aCommand label: aLabel [ commands nextPutAll: aCommand. labels add: aLabel ]
  applied: aLog [ applied := aLog. outcome := #published ]
  failed: aString [ problems add: aString. outcome := #failed ]
  "rendu au vat : données simples"
  report [
    ^problems isEmpty
      ifTrue: [({outcome isNil ifTrue: [#preview] ifFalse: [outcome]} , labels asArray)]
      ifFalse: [({outcome == #failed ifTrue: [#failed] ifFalse: [#refused]} , problems asArray)]
  ]
  printOn: aStream [
    aStream nextPutAll: 'a ChangePublication ('; nextPutAll: publisher; nextPutAll: ', '; print: self outcome; nextPut: $)
  ]
]

"la facette donnée à un vat"
Object subclass: ChangePublisher [
  | changes vat |
  ChangePublisher class >> changes: aChanges vat: aVat [ ^self new setChanges: aChanges vat: aVat ]
  setChanges: aChanges vat: aVat [ changes := aChanges. vat := aVat ]
  "le vat qui publie (donné par sa vue : la facette se pose dans la vue avant le link)"
  publisherVat [
    | v |
    v := (vat isKindOf: VatView) ifTrue: [vat vat] ifFalse: [vat].
    v isNil ifTrue: [^VatError signal: 'the view is not linked'].
    ^v
  ]
  publish: aString [ ^changes publish: aString asString for: self publisherVat ]
  preview: aString [ ^changes preview: aString asString for: self publisherVat ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior ChangeList Changes Dictionary Error IdentitySet LinkError ModelClassMirror Object
  OrderedCollection Set Smalltalk StLiteralArrayNode StLiteralValueNode StParser String StructureMirror Symbol
  VatError VatModule VatView WriteStream"
