"Les types comme valeurs, étape 6 (#243) : types raffinés, un type de base et un prédicat.

   Positif := 'Integer where [:n | n > 0]' asType.
   Positif includes: 3                       true
   Positif includes: -1                      false
   Positif decode: 0                         TypeDecodeError (prédicat)
   (Arbitrary for: Positif) sample: 10       des entiers > 0
   'Array<String where [:s | s notEmpty]>' asType

 Écriture canonique : « base where [bloc] » ; where s'applique à tout le type qui le précède (une
 union comprise) et se lit partout où un type se lit (arguments d'un générique, résultat d'une
 signature). Le prédicat est un bloc clos, sans effet visible, vérifié à la lecture (TypePredicateError) :
   - un argument exactement ;
   - ses noms libres sont des classes (ou nil, true, false) : ni self, super, thisContext, ni
     variable du dehors ;
   - pas de ^, pas d'affectation hors de ses propres variables ;
   - pas de message qui modifie ou qui écrit au-dehors (at:put:, add:, remove…, become…,
     instVarAt:put:, perform…, printNl, show:…).
 Une erreur dans le prédicat vaut faux. Pour le vérificateur, un type raffiné est son type de base
 (aucune preuve) : TyRefined répond pour lui aux questions de classification (isRef, members, name…)."

Error subclass: TypePredicateError [ ]

TyType subclass: TyRefined [
  | base source block |
  "sélecteurs refusés dans un prédicat : modification ou écriture au-dehors"
  TyRefined class >> forbidden [ ^#(#at:put: #add: #addAll: #addFirst: #addLast: #add:withOccurrences: #remove: #remove:ifAbsent:
    #removeKey: #removeKey:ifAbsent: #removeAll: #removeFirst #removeLast #removeAll #become: #becomeForward:
    #instVarAt:put: #instVarNamed:put: #basicAt:put: #at:ifAbsentPut: #perform: #perform:with: #perform:with:with:
    #perform:with:with:with: #perform:withArguments: #printNl #displayNl #show: #showCr: #nextPutAll: #nextPut:
    #print: #evaluate: #compile: #signal #signal: #error: #value: #valueWithArguments: #primitiveFailed #halt #inspect
    #replaceFrom:to:with: #replaceFrom:to:with:startingAt: #atAllPut: #sort #sort:) ]
  TyRefined class >> base: aType source: aString [ ^self new setBase: aType source: aString ]
  setBase: aType source: aString [ base := aType. source := aString. TyRefined checkPredicate: aString ]
  isRefined [ ^true ]
  base [ ^base ]
  source [ ^source ]
  printTypeOn: aStream [ base printTypeOn: aStream. aStream nextPutAll: ' where '; nextPutAll: source ]
  "le bloc du prédicat, compilé au premier usage"
  predicate [
    | b |
    block isNil ifFalse: [^block].
    "le compilateur du runtime (primitive, sans le verrou du chargeur StLoader, que tient le
     chargement en cours d'un fichier)"
    b := Compiler evaluate: source for: nil.
    (b isKindOf: BlockClosure) ifFalse: [^TypePredicateError new signal: 'prédicat non compilé : ' , source].
    ^block := b
  ]
  "v (déjà du type de base) satisfait-il le prédicat ? une erreur vaut faux"
  accepts: v [ ^[(self predicate value: v) == true] on: Error do: [:e | e return: false] ]
  components [ ^{base} ]
  "pour le vérificateur : le type de base"
  isAny [ ^base isAny ]
  isUnknown [ ^base isUnknown ]
  isNever [ ^base isNever ]
  isNilType [ ^base isNilType ]
  isSelfType [ ^base isSelfType ]
  isInstanceType [ ^base isInstanceType ]
  isRef [ ^base isRef ]
  isUnion [ ^base isUnion ]
  isBlockType [ ^base isBlockType ]
  isProtocol [ ^base isProtocol ]
  isMeta [ ^base isMeta ]
  isTuple [ ^base isTuple ]
  members [ ^base members ]
  withoutNil [ ^base withoutNil ]
  includesNil [ ^base includesNil ]
  typeArguments [ ^base typeArguments ]
  baseName [ ^base baseName ]
  elementTypes [ ^base elementTypes ]
  argumentTypes [ ^base argumentTypes ]
  resultType [ ^base resultType ]
  signatures [ ^base signatures ]
  "les autres messages d'un type (name, args, elements, sigs, numArgs, result…) : ceux de la base"
  doesNotUnderstand: aMessage [ ^base perform: aMessage selector withArguments: aMessage arguments ]

  "--- vérification du prédicat (à la lecture du type)"
  TyRefined class >> checkPredicate: aString [
    | tree stmts blk declared |
    tree := [StParser new parseDoIt: aString] on: Error do: [:e | ^self refuse: 'prédicat illisible : ' , e messageText].
    stmts := tree body statements.
    (stmts size = 1 and: [stmts first isBlock]) ifFalse: [^self refuse: 'le prédicat est un bloc'].
    blk := stmts first.
    blk numArgs = 1 ifFalse: [^self refuse: 'le prédicat prend un argument'].
    declared := Set new.
    blk allNodes do: [:n | n isBlock ifTrue: [
      declared addAll: (n argumentNames collect: [:x | x asString]).
      declared addAll: (n temporaries collect: [:x | (x respondsTo: #name) ifTrue: [x name asString] ifFalse: [x asString]])]].
    blk allNodes do: [:n |
      n isReturn ifTrue: [^self refuse: 'effet : ^ dans le prédicat'].
      (n isAssignment and: [(declared includes: n variable name asString) not]) ifTrue: [
        ^self refuse: 'effet : affectation à ' , n variable name asString].
      (n isMessage and: [self forbidden includes: n selector]) ifTrue: [^self refuse: 'effet : #' , n selector , ' dans le prédicat'].
      (n isVariable and: [(declared includes: n name asString) not]) ifTrue: [self checkFreeName: n name asString]].
    ^true
  ]
  TyRefined class >> checkFreeName: aString [
    (#('nil' 'true' 'false') includes: aString) ifTrue: [^self].
    (#('self' 'super' 'thisContext') includes: aString) ifTrue: [^self refuse: 'non clos : ' , aString].
    (TypeEnvironment live liveClassNamed: aString) isNil ifTrue: [^self refuse: 'non clos : ' , aString]
  ]
  TyRefined class >> refuse: aString [ ^TypePredicateError new signal: aString ]
]

TyType extend [
  isRefined [ ^false ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure Compiler Error Set StParser TyType TypeEnvironment"
