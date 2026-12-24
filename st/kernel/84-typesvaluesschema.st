"Les types comme valeurs, étape 4 (#241) : schémas, migrations et compatibilité tirés des types.

   ancien := TypeShape className: 'Person' fields: {'nom' -> 'String'. 'age' -> 'Integer'}.
   nouveau := TypeShape ofClass: Person.               champs et types déclarés (<ivar:type:>)
   d := ancien diff: nouveau renames: {'nom' -> 'name'}.
   d changes                    renommer, ajouter, retirer, élargir, convertir (TypeShapeChange)
   d changelogStepFrom: 3 to: 4  étape du changelog des images (88-imagezmigrate.st)
   d shapeMigration             ShapeMigration (89-classmigrate.st) : renommages et conversions
   TypeCompatibility sig: nouvelle replaces: ancienne            problèmes (Array de textes)
   TypeCompatibility protocol: '{ …v2 }' replaces: '{ …v1 }'     interface d'un vat d'une autre version
   TypeCompatibility checkSource: src in: aClass                 nil, ou le refus avec les appelants
   TypeShape ofDbInfo: info      forme enregistrée dans une base objet, typée par la classe vivante
   (TypeShape ofClass: C) problemsOf: unObjet                    champs hors de leur type

 Un changement de type d'un champ est un élargissement (l'ancien type est assignable au nouveau :
 rien à faire) ou une conversion (TypeConversion : chaîne, symbole, nombre ; sinon MigrationError).
 Le changelog d'une image n'a que des opérations structurelles (renommer, retirer, ajouter à sa place) ;
 une conversion ou un nouvel ordre des champs demande « migrate class C » et la ShapeMigration de la
 différence, déclarée par la classe de l'hôte (shapeMigrations)."

"forme typée d'une classe : noms de tous ses champs, hérités compris, dans l'ordre, et leurs types"
Object subclass: TypeShape [
  | className names types |
  TypeShape class >> className: aString fields: assocs [
    ^self new setClassName: aString asString
      names: (assocs collect: [:a | a key asString]) asArray
      types: (assocs collect: [:a | TyType coerce: a value]) asArray
  ]
  "champs de aClass, typés par ses déclarations (<ivar:type:>, déclarations à part), any sinon"
  TypeShape class >> ofClass: aClass [
    | declared names |
    declared := (TypedBoundary named: 'schéma') declaredIvarsOf: aClass.
    names := aClass allInstVarNames asArray collect: [:n | n asString].
    ^self new setClassName: aClass name asString names: names
      types: (names collect: [:n | declared at: n ifAbsent: [TyType coerce: 'any']])
  ]
  "forme notée par une base objet (DbClassInfo) : ses noms, typés par la classe vivante de même nom
   quand elle déclare le champ"
  TypeShape class >> ofDbInfo: anInfo [
    | live |
    live := anInfo liveClassOrNil.
    live isNil ifFalse: [live := self ofClass: live].
    ^self new setClassName: anInfo className asString names: (anInfo fieldNames collect: [:n | n asString]) asArray
      types: (anInfo fieldNames collect: [:n | live isNil ifTrue: [TyType coerce: 'any'] ifFalse: [live typeOf: n asString]]) asArray
  ]
  setClassName: aString names: n types: t [ className := aString. names := n. types := t ]
  className [ ^className ]
  fieldNames [ ^names ]
  types [ ^types ]
  includes: aName [ ^names includes: aName asString ]
  typeOf: aName [ | i | i := names indexOf: aName asString. ^i = 0 ifTrue: [TyType coerce: 'any'] ifFalse: [types at: i] ]
  = other [ ^(other isKindOf: TypeShape) and: [className = other className and: [names = other fieldNames and: [self printString = other printString]]] ]
  hash [ ^className hash bitXor: names hash ]
  printOn: aStream [
    aStream nextPutAll: className; nextPutAll: ' {'.
    names doWithIndex: [:n :i | i > 1 ifTrue: [aStream nextPut: $;]. aStream space; nextPutAll: n; nextPutAll: ': '; print: (types at: i)].
    aStream nextPutAll: ' }'
  ]
  "différence vers aShape (même classe, ou classe renommée) ; renames : Associations ancien -> nouveau"
  diff: aShape [ ^self diff: aShape renames: #() ]
  diff: aShape renames: assocs [ ^TypeShapeDiff from: self to: aShape renames: assocs ]
  "champs de anObject hors de leur type : textes « champ : valeur au lieu de type »"
  problemsOf: anObject [
    | r all |
    r := OrderedCollection new.
    all := anObject class allInstVarNames asArray collect: [:n | n asString].
    names doWithIndex: [:n :i | | j v t |
      j := all indexOf: n.
      t := types at: i.
      j = 0
        ifTrue: [r add: n , ' : champ absent de ' , anObject class name]
        ifFalse: [
          v := anObject instVarAt: j.
          (t includes: v) ifFalse: [r add: n , ' : ' , (TypeConformance describeValue: v) , ' au lieu de ' , t printString]]].
    ^r asArray
  ]
]

"une opération de la différence de deux formes"
Object subclass: TypeShapeChange [
  | kind field newName oldType newType position |
  TypeShapeChange class >> kind: k field: f newName: n oldType: o newType: t position: p [
    ^self new setKind: k field: f newName: n oldType: o newType: t position: p
  ]
  setKind: k field: f newName: n oldType: o newType: t position: p [
    kind := k. field := f. newName := n. oldType := o. newType := t. position := p
  ]
  "#rename, #add, #remove, #widen (rien à faire), #convert"
  kind [ ^kind ]
  field [ ^field ]
  newName [ ^newName ]
  oldType [ ^oldType ]
  newType [ ^newType ]
  "place du champ ajouté parmi tous les champs de la nouvelle forme"
  position [ ^position ]
  printOn: aStream [
    kind == #rename ifTrue: [^aStream nextPutAll: 'renommer '; nextPutAll: field; nextPutAll: ' en '; nextPutAll: newName].
    kind == #add ifTrue: [^aStream nextPutAll: 'ajouter '; nextPutAll: field; nextPutAll: ' : '; print: newType; nextPutAll: ' en '; print: position].
    kind == #remove ifTrue: [^aStream nextPutAll: 'retirer '; nextPutAll: field].
    aStream nextPutAll: (kind == #widen ifTrue: ['élargir '] ifFalse: ['convertir ']); nextPutAll: field;
      nextPutAll: ' de '; print: oldType; nextPutAll: ' à '; print: newType
  ]
]

Object subclass: TypeShapeDiff [
  | from to renames changes |
  TypeShapeDiff class >> from: a to: b renames: assocs [ ^self new setFrom: a to: b renames: assocs ]
  setFrom: a to: b renames: assocs [
    from := a. to := b.
    renames := Dictionary new.
    assocs do: [:x |
      ((a includes: x key) and: [b includes: x value]) ifFalse: [
        ^MigrationError signal: 'renommage ' , x key asString , ' -> ' , x value asString , ' : champ inconnu'].
      renames at: x key asString put: x value asString].
    self guessRename.
    self compute
  ]
  "un seul champ retiré et un seul ajouté, de même type déclaré (pas any) : un renommage"
  guessRename [
    | removed added |
    removed := from fieldNames reject: [:n | (to includes: n) or: [renames includesKey: n]].
    added := to fieldNames reject: [:n | (from includes: n) or: [renames values includes: n]].
    (removed size = 1 and: [added size = 1]) ifFalse: [^self].
    ((from typeOf: removed first) isAny or: [(from typeOf: removed first) printString ~= (to typeOf: added first) printString]) ifTrue: [^self].
    renames at: removed first put: added first
  ]
  newNameOf: n [ ^renames at: n ifAbsent: [(to includes: n) ifTrue: [n] ifFalse: [nil]] ]
  compute [
    | kept |
    changes := OrderedCollection new.
    kept := Set new.
    from fieldNames do: [:n | | m ot nt |
      m := self newNameOf: n.
      m isNil
        ifTrue: [changes add: (TypeShapeChange kind: #remove field: n newName: nil oldType: (from typeOf: n) newType: nil position: nil)]
        ifFalse: [
          kept add: m.
          m = n ifFalse: [changes add: (TypeShapeChange kind: #rename field: n newName: m oldType: nil newType: nil position: nil)].
          ot := from typeOf: n. nt := to typeOf: m.
          ot printString = nt printString ifFalse: [
            changes add: (TypeShapeChange kind: ((TypeCompatibility is: ot assignableTo: nt) ifTrue: [#widen] ifFalse: [#convert])
              field: m newName: nil oldType: ot newType: nt position: nil)]]].
    to fieldNames doWithIndex: [:n :i |
      (kept includes: n) ifFalse: [
        changes add: (TypeShapeChange kind: #add field: n newName: nil oldType: nil newType: (to typeOf: n) position: i)]]
  ]
  from [ ^from ]
  to [ ^to ]
  changes [ ^changes asArray ]
  isEmpty [ ^changes isEmpty ]
  renames [ ^renames ]
  conversions [ ^(changes select: [:c | c kind == #convert]) asArray ]
  "les champs gardés changent-ils d'ordre ?"
  isReordered [
    | keptOld keptNew |
    keptOld := (from fieldNames collect: [:n | self newNameOf: n]) reject: [:n | n isNil].
    keptNew := to fieldNames select: [:n | keptOld includes: n].
    ^keptOld asArray ~= keptNew asArray
  ]
  "les opérations structurelles d'un changelog ne suffisent pas : conversion ou nouvel ordre"
  needsMigration [ ^self conversions notEmpty or: [self isReordered] ]
  "étape du changelog des images (texte) : préconditions, puis opérations structurelles ; sinon
   « migrate class », qui applique la ShapeMigration déclarée par la classe de l'hôte"
  changelogStepFrom: n to: m [
    | s c |
    s := WriteStream on: (String new: 128).
    c := to className.
    s nextPutAll: 'step '; print: n; space; print: m; nextPutAll: ' types-'; nextPutAll: c; nl.
    s nextPutAll: 'require class '; nextPutAll: from className; nextPutAll: ' ivars'.
    from fieldNames do: [:f | s space; nextPutAll: f].
    s nl.
    from className = c ifFalse: [s nextPutAll: 'rename class '; nextPutAll: from className; space; nextPutAll: c; nl].
    self needsMigration ifTrue: [s nextPutAll: 'migrate class '; nextPutAll: c; nl. ^s contents].
    changes do: [:x | x kind == #rename ifTrue: [s nextPutAll: 'rename ivar '; nextPutAll: c; space; nextPutAll: x field; space; nextPutAll: x newName; nl]].
    changes do: [:x | x kind == #remove ifTrue: [s nextPutAll: 'remove ivar '; nextPutAll: c; space; nextPutAll: x field; nl]].
    changes do: [:x | x kind == #add ifTrue: [s nextPutAll: 'add ivar '; nextPutAll: c; space; nextPutAll: x field; nextPutAll: ' at '; print: x position; nl]].
    ^s contents
  ]
  "migration entre formes (base objet, registre, migrate class) : renommages recopiés, conversions"
  shapeMigration [ ^ShapeMigration from: from fieldNames to: to fieldNames do: self migrationBlock ]
  migrationBlock [
    ^[:old :new |
      renames keysAndValuesDo: [:a :b | new at: b put: (old at: a)].
      self conversions do: [:c | new at: c field put: (TypeConversion convert: (new at: c field) from: c oldType to: c newType)]]
  ]
  printOn: aStream [
    aStream nextPutAll: 'TypeShapeDiff('.
    changes do: [:c | aStream print: c] separatedBy: [aStream nextPutAll: ', '].
    aStream nextPut: $)
  ]
]

"conversion d'une valeur vers un nouveau type de champ"
Object subclass: TypeConversion [
  TypeConversion class >> convert: v from: oldType to: newType [
    | t r |
    t := TyType coerce: newType.
    (t includes: v) ifTrue: [^v].
    r := self candidatesFor: v to: t.
    r do: [:x | (t includes: x) ifTrue: [^x]].
    ^MigrationError signal: 'conversion impossible de ' , v printString , ' (' , (TyType coerce: oldType) printString , ') en ' , t printString
  ]
  "valeurs proposées pour v, dans l'ordre ; la première du type est gardée"
  TypeConversion class >> candidatesFor: v to: t [
    | r |
    r := OrderedCollection new.
    v isNil ifTrue: [^r].
    v isSymbol ifTrue: [r add: v asString].
    (v isString and: [v isSymbol not]) ifTrue: [
      r add: v asSymbol.
      (self numberIn: v) ifNotNil: [:n | r add: n. n isInteger ifTrue: [r add: n asFloat]]].
    v isNumber ifTrue: [
      v isInteger ifTrue: [r add: v asFloat] ifFalse: [(v isKindOf: Float) ifTrue: [r add: v rounded]].
      r add: v printString].
    v isCharacter ifTrue: [r add: (String with: v)].
    (v == true or: [v == false]) ifTrue: [r add: v printString].
    ^r
  ]
  "nombre écrit dans s (entier ou décimal, signe), nil sinon"
  TypeConversion class >> numberIn: s [
    | t |
    t := s trimSeparators.
    (t notEmpty and: [(t allSatisfy: [:c | c isDigit or: [c = $- or: [c = $.]]]) and: [t anySatisfy: [:c | c isDigit]]]) ifFalse: [^nil].
    (t includes: $.) ifTrue: [^Float readFrom: t].
    ^Integer readFrom: t radix: 10
  ]
]

"compatibilité de signatures et de protocoles : une nouvelle version doit pouvoir remplacer l'ancienne
 (arguments contravariants : l'ancien type de chaque argument assignable au nouveau ; résultat
 covariant : le nouveau assignable à l'ancien)"
Object subclass: TypeCompatibility [
  TypeCompatibility class >> is: a assignableTo: b [
    | ta tb |
    ta := TyType coerce: a. tb := TyType coerce: b.
    (tb isAny or: [tb isUnknown or: [ta isUnknown]]) ifTrue: [^true].
    ta isAny ifTrue: [^false].
    ^TypeEnvironment standard isAssignable: ta to: tb
  ]
  "problèmes de newSig à la place de oldSig (TySig ou texte « sel: T -> R »), #() si compatible"
  TypeCompatibility class >> sig: newSig replaces: oldSig [
    | n o r |
    n := self sigFrom: newSig. o := self sigFrom: oldSig.
    r := OrderedCollection new.
    n selector = o selector ifFalse: [^{'sélecteur ' , n selector , ' au lieu de ' , o selector}].
    o args doWithIndex: [:ot :i | | nt |
      nt := n args at: i.
      (self is: ot assignableTo: nt) ifFalse: [
        r add: o selector , ' : argument ' , i printString , ' ' , nt printString , ' n''accepte plus ' , ot printString]].
    (self is: n result assignableTo: o result) ifFalse: [
      r add: o selector , ' : résultat ' , n result printString , ' au lieu de ' , o result printString].
    ^r asArray
  ]
  TypeCompatibility class >> sigFrom: x [
    (x isKindOf: TySig) ifTrue: [^x].
    ^(TyType coerce: '{ ' , x , ' }') sigs first
  ]
  "un protocole (interface d'un vat, facette) qui remplace l'ancien : chaque message de l'ancien est
   encore compris, avec une signature compatible"
  TypeCompatibility class >> protocol: newProtocol replaces: oldProtocol [
    | n o r |
    n := TyType coerce: newProtocol. o := TyType coerce: oldProtocol.
    r := OrderedCollection new.
    o sigs do: [:os | | ns |
      ns := n sigs detect: [:s | s selector = os selector] ifNone: [nil].
      ns isNil
        ifTrue: [r add: os selector , ' : retiré']
        ifFalse: [r addAll: (self sig: ns replaces: os)]].
    ^r asArray
  ]
  "nouveau source d'une méthode de aClass : nil si sa signature déclarée remplace l'ancienne ou si
   aucun appelant n'en dépend ; sinon le refus, avec les problèmes et les appelants (sites où le
   receveur est de cette classe ou peut l'être : TypeRefactoring>>usesOf:for:)"
  TypeCompatibility class >> checkSource: aString in: aClass [
    | node newSig oldSig problems uses callers |
    node := [StParser new parseMethod: aString] on: Error do: [:e | nil].
    node isNil ifTrue: [^nil].
    (aClass includesSelector: node selector) ifFalse: [^nil].
    newSig := TypeChecker sigOf: node.
    oldSig := [TypeChecker sigOf: (StParser new parseMethod: (aClass sourceCodeAt: node selector))] on: Error do: [:e | nil].
    (newSig isNil or: [oldSig isNil]) ifTrue: [^nil].
    problems := self sig: newSig replaces: oldSig.
    problems isEmpty ifTrue: [^nil].
    uses := TypeRefactoring new usesOf: node selector for: aClass.
    callers := ((uses at: #yes) , (uses at: #maybe)) collect: [:u | (u at: 1) printString].
    callers := (callers reject: [:c | c = (aClass name , '>>' , node selector)]) asSet asSortedCollection asArray.
    callers isEmpty ifTrue: [^nil].
    ^'signature incompatible de ' , aClass name , '>>' , node selector , ' : ' , (problems inject: '' into: [:a :p | a isEmpty ifTrue: [p] ifFalse: [a , ' ; ' , p]])
      , ' ; appelants : ' , (callers inject: '' into: [:a :p | a isEmpty ifTrue: [p] ifFalse: [a , ', ' , p]])
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Dictionary Error Float Integer MigrationError Object OrderedCollection Set ShapeMigration StParser String TySig TyType
  TypeChecker TypeConformance TypeEnvironment TypeRefactoring TypedBoundary WriteStream"
