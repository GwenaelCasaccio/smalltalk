"Typage structurel graduel, étape 2 : le langage des types. Un type s'écrit dans une chaîne (pragmas
 <arg: #x type: '…'>, <returns: '…'>, déclarations) ; TypeParser le lit en un TyType :
   any unknown never nil self      types spéciaux (any : on ne vérifie pas ; unknown : le plus large,
   instance                        sûr ; never : ne rend pas la main ; nil : la seule valeur nil ;
                                   self : le receveur ; instance : une instance de la classe du
                                   receveur, pour les méthodes de classe : new -> instance)
   Integer   Array<T>   Dictionary<K, V>          classe ou protocole nommé, avec arguments
   T | nil   A | B | C                            union (aplatie, sans doublon, triée, nil à la fin)
   [:Integer :T | Boolean]   [String]             bloc : types des arguments, type du résultat
   { size -> Integer; at: Integer -> T }          protocole anonyme (signatures de messages)
   (T | nil)                                      parenthèses
   Integer class                                  côté classe (la classe elle-même)
 Signature d'un message (TySig, TypeParser parseSignature:) : `size -> Integer`,
 `+ Number -> Number`, `at: Integer put: T -> T` ; `-> R` omis : any.
 Un nom (TyRef) n'est pas résolu ici : classe, protocole ou paramètre de type selon la portée
 (étape 3). Égalité structurelle par l'écriture canonique (printString)."

Error subclass: TypeSyntaxError [
  | position |
  position [ ^position ]
  position: n [ position := n ]
]

Object subclass: TyType [
  | printed |
  "écriture gardée (un type ne change plus une fois construit) : =, hash et union: s'en servent"
  printString [ ^printed ifNil: [printed := super printString] ]
  isAny [ ^false ]
  isUnknown [ ^false ]
  isNever [ ^false ]
  isNilType [ ^false ]
  isSelfType [ ^false ]
  isInstanceType [ ^false ]
  isRef [ ^false ]
  isUnion [ ^false ]
  isBlockType [ ^false ]
  isProtocol [ ^false ]
  isMeta [ ^false ]
  "tableau de taille et de types d'éléments connus (étape 5 de #214)"
  isTuple [ ^false ]
  isType [ ^true ]
  "membres d'une union (soi-même pour un autre type)"
  members [ ^{self} ]
  "écriture canonique"
  printOn: aStream [ self printTypeOn: aStream ]
  printTypeOn: aStream [ ^self subclassResponsibility ]
  "écriture dans un argument de bloc ou de signature (union entre parenthèses)"
  printAtomOn: aStream [ self printTypeOn: aStream ]
  typeString [ ^self printString ]
  = other [ ^(other isKindOf: TyType) and: [self printString = other printString] ]
  hash [ ^self printString hash ]
  "union de deux types"
  | other [ ^TyType union: {self. other} ]
  "type sans nil (rétrécissement après isNil ifFalse:)"
  withoutNil [ ^self ]
  includesNil [ ^false ]

  TyType class >> any [ ^TyAny default ]
  TyType class >> unknown [ ^TyUnknown default ]
  TyType class >> never [ ^TyNever default ]
  TyType class >> nilType [ ^TyNil default ]
  TyType class >> selfType [ ^TySelf default ]
  TyType class >> instanceType [ ^TyInstance default ]
  TyType class >> named: aString [ ^TyRef name: aString args: #() ]
  TyType class >> named: aString args: types [ ^TyRef name: aString args: types ]
  TyType class >> block: argTypes result: aType [ ^TyBlock args: argTypes result: aType ]
  "union normalisée : aplatie, sans doublon ni never ; any ou unknown l'absorbent ; vide = never ;
   un seul membre = lui-même ; ordre : écriture canonique, nil à la fin"
  TyType class >> union: types [
    | flat seen hasAny hasUnknown hasNil sorted |
    "chemins rapides (les plus fréquents dans l'analyse de flot) : deux types dont un never, ou le
     même deux fois ; un type est toujours normalisé (une union n'est construite qu'ici) : il se
     rend tel quel"
    types size = 1 ifTrue: [^types first].
    types size = 2 ifTrue: [| a b |
      a := types first. b := types last.
      a isNever ifTrue: [^b].
      b isNever ifTrue: [^a].
      (a == b or: [a printString = b printString]) ifTrue: [^a]].
    flat := OrderedCollection new.
    seen := Set new.
    hasAny := false. hasUnknown := false. hasNil := false.
    types do: [:t | t members do: [:m |
      m isAny ifTrue: [hasAny := true].
      m isUnknown ifTrue: [hasUnknown := true].
      m isNilType ifTrue: [hasNil := true].
      (m isAny or: [m isUnknown or: [m isNilType or: [m isNever]]]) ifFalse: [
        (seen includes: m printString) ifFalse: [seen add: m printString. flat add: m]]]].
    hasAny ifTrue: [^self any].
    hasUnknown ifTrue: [^self unknown].
    sorted := (flat asArray sort: [:a :b | a printString <= b printString]; yourself) asOrderedCollection.
    hasNil ifTrue: [sorted add: self nilType].
    sorted isEmpty ifTrue: [^self never].
    sorted size = 1 ifTrue: [^sorted first].
    ^TyUnion new setMembers: sorted asArray
  ]
  "lit un type écrit (TypeSyntaxError si le texte est invalide)"
  TyType class >> fromString: aString [ ^TypeParser parse: aString ]
]

TyType subclass: TyAny [
  Default := nil.
  TyAny class >> default [ ^Default ifNil: [Default := self new] ]
  isAny [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'any' ]
]

TyType subclass: TyUnknown [
  Default := nil.
  TyUnknown class >> default [ ^Default ifNil: [Default := self new] ]
  isUnknown [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'unknown' ]
]

TyType subclass: TyNever [
  Default := nil.
  TyNever class >> default [ ^Default ifNil: [Default := self new] ]
  isNever [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'never' ]
]

TyType subclass: TyNil [
  Default := nil.
  TyNil class >> default [ ^Default ifNil: [Default := self new] ]
  isNilType [ ^true ]
  includesNil [ ^true ]
  withoutNil [ ^TyType never ]
  printTypeOn: aStream [ aStream nextPutAll: 'nil' ]
]

"le type du receveur (la classe où la méthode est définie, ou une sous-classe)"
TyType subclass: TySelf [
  Default := nil.
  TySelf class >> default [ ^Default ifNil: [Default := self new] ]
  isSelfType [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'self' ]
]

"une instance de la classe du receveur (côté classe : new -> instance)"
TyType subclass: TyInstance [
  Default := nil.
  TyInstance class >> default [ ^Default ifNil: [Default := self new] ]
  isInstanceType [ ^true ]
  printTypeOn: aStream [ aStream nextPutAll: 'instance' ]
]

"nom (classe, protocole ou paramètre de type) avec ses arguments"
TyType subclass: TyRef [
  | name args |
  TyRef class >> name: aString args: types [ ^self new setName: aString args: types ]
  setName: aString args: types [ name := aString asString. args := types asArray ]
  name [ ^name ]
  args [ ^args ]
  isRef [ ^true ]
  printTypeOn: aStream [
    aStream nextPutAll: name.
    args isEmpty ifFalse: [
      aStream nextPut: $<.
      args doWithIndex: [:t :i | i > 1 ifTrue: [aStream nextPutAll: ', ']. t printTypeOn: aStream].
      aStream nextPut: $>]
  ]
]

"tuple (épique #214, étape 5) : un tableau littéral aux éléments de types différents,
 #('Left' -1 0) : (String, Integer, Integer). Pour tout le reste, un Array de l'union de ses
 éléments ; at: d'un indice littéral (et first, last) rend le type de l'élément. Une variable qui
 le reçoit garde l'Array (une autre affectation pourrait changer la taille)"
TyRef subclass: TyTuple [
  | elements |
  TyTuple class >> elements: types [ ^self new setElements: types ]
  setElements: types [
    elements := types asArray.
    self setName: 'Array' args: {TyType union: elements}
  ]
  elements [ ^elements ]
  isTuple [ ^true ]
  "l'Array qu'il est aussi"
  asArrayType [ ^TyRef name: 'Array' args: args ]
  printTypeOn: aStream [
    aStream nextPut: $(.
    elements doWithIndex: [:t :i | i > 1 ifTrue: [aStream nextPutAll: ', ']. t printTypeOn: aStream].
    aStream nextPut: $)
  ]
]

"côté classe : Integer class (le type de la classe Integer elle-même)"
TyType subclass: TyMeta [
  | instanceType |
  TyMeta class >> of: aRef [ ^self new setInstanceType: aRef ]
  setInstanceType: aRef [ instanceType := aRef ]
  instanceType [ ^instanceType ]
  name [ ^instanceType name ]
  isMeta [ ^true ]
  printTypeOn: aStream [ instanceType printTypeOn: aStream. aStream nextPutAll: ' class' ]
]

TyType subclass: TyUnion [
  | members |
  setMembers: types [ members := types ]
  members [ ^members ]
  isUnion [ ^true ]
  includesNil [ ^members anySatisfy: [:m | m isNilType] ]
  withoutNil [ ^TyType union: (members reject: [:m | m isNilType]) ]
  printTypeOn: aStream [ members doWithIndex: [:t :i | i > 1 ifTrue: [aStream nextPutAll: ' | ']. t printTypeOn: aStream] ]
  printAtomOn: aStream [ aStream nextPut: $(. self printTypeOn: aStream. aStream nextPut: $) ]
]

"bloc : [:A :B | R] ; sans argument : [R]"
TyType subclass: TyBlock [
  | args result |
  TyBlock class >> args: types result: aType [ ^self new setArgs: types result: aType ]
  setArgs: types result: aType [ args := types asArray. result := aType ]
  args [ ^args ]
  result [ ^result ]
  numArgs [ ^args size ]
  isBlockType [ ^true ]
  printTypeOn: aStream [
    aStream nextPut: $[.
    args do: [:t | aStream nextPut: $:. t printAtomOn: aStream. aStream space].
    args isEmpty ifFalse: [aStream nextPutAll: '| '].
    result printTypeOn: aStream.
    aStream nextPut: $]
  ]
]

"paramètre de type : nom, borne (type, nil : aucune) ; écrit `T` ou `T: Magnitude`"
Object subclass: TyParam [
  | name bound |
  TyParam class >> name: aString bound: aType [ ^self new setName: aString bound: aType ]
  setName: aString bound: aType [ name := aString asString. bound := aType ]
  name [ ^name ]
  bound [ ^bound ]
  printOn: aStream [ aStream nextPutAll: name. bound isNil ifFalse: [aStream nextPutAll: ': '. bound printTypeOn: aStream] ]
]

"signature d'un message : paramètres de type (génériques de la méthode), sélecteur, types des
 arguments, type du résultat ; `<R> collect: [:T | R] -> Array<R>`"
Object subclass: TySig [
  | selector args result params |
  TySig class >> selector: aSymbol args: types result: aType [ ^self new setSelector: aSymbol args: types result: aType ]
  TySig class >> params: someParams selector: aSymbol args: types result: aType [ ^(self new setSelector: aSymbol args: types result: aType) params: someParams; yourself ]
  setSelector: aSymbol args: types result: aType [ selector := aSymbol asSymbol. args := types asArray. result := aType. params := #() ]
  selector [ ^selector ]
  args [ ^args ]
  result [ ^result ]
  "paramètres de type de la méthode (TyParam)"
  params [ ^params ]
  params: someParams [ params := someParams asArray ]
  paramNames [ ^params collect: [:p | p name] ]
  isGeneric [ ^params notEmpty ]
  numArgs [ ^args size ]
  keywords [
    | r s |
    r := OrderedCollection new.
    s := WriteStream on: String new.
    selector do: [:ch | s nextPut: ch. ch = $: ifTrue: [r add: s contents. s := WriteStream on: String new]].
    ^r asArray
  ]
  printOn: aStream [
    params isEmpty ifFalse: [
      aStream nextPut: $<.
      params doWithIndex: [:p :i | i > 1 ifTrue: [aStream nextPutAll: ', ']. aStream print: p].
      aStream nextPutAll: '> '].
    args isEmpty
      ifTrue: [aStream nextPutAll: selector]
      ifFalse: [
        (selector last = $:)
          ifTrue: [self keywords doWithIndex: [:k :i | i > 1 ifTrue: [aStream space]. aStream nextPutAll: k; space. (args at: i) printAtomOn: aStream]]
          ifFalse: [aStream nextPutAll: selector; space. args first printAtomOn: aStream]].
    aStream nextPutAll: ' -> '.
    result printTypeOn: aStream
  ]
  = other [ ^(other isKindOf: TySig) and: [self printString = other printString] ]
  hash [ ^self printString hash ]
]

"protocole anonyme : { size -> Integer; at: Integer -> T } (signatures triées par sélecteur)"
TyType subclass: TyProtocol [
  | sigs |
  TyProtocol class >> sigs: aCollection [ ^self new setSigs: aCollection ]
  "protocole de ces sélecteurs (facette, export d'un module) : signatures déclarées ou inférées de
   aClass dans le système vivant, sinon any. Une classe qui n'est pas la globale de son nom (privée
   d'un module) n'est pas cherchée par son nom : any"
  TyProtocol class >> selectors: aCollection of: aClassOrNil [
    | env ref |
    (aClassOrNil notNil and: [(aClassOrNil respondsTo: #persistentName) and: [aClassOrNil persistentName = aClassOrNil name asString]])
      ifTrue: [env := TypeEnvironment live. ref := TyRef name: aClassOrNil name asString args: #()].
    ^self sigs: (aCollection asArray collect: [:s | | sig |
      sig := env isNil ifTrue: [nil] ifFalse: [env sigFor: s asSymbol onClass: ref].
      sig ifNil: [TySig selector: s asSymbol args: ((1 to: s numArgs) collect: [:i | TyType any]) result: TyType any]])
  ]
  setSigs: aCollection [ sigs := (aCollection asArray copy sort: [:a :b | a selector <= b selector]; yourself) ]
  sigs [ ^sigs ]
  sigFor: aSymbol [ ^sigs detect: [:s | s selector == aSymbol] ifNone: [nil] ]
  isProtocol [ ^true ]
  printTypeOn: aStream [
    sigs isEmpty ifTrue: [^aStream nextPutAll: '{}'].
    aStream nextPutAll: '{ '.
    sigs doWithIndex: [:s :i | i > 1 ifTrue: [aStream nextPutAll: '; ']. aStream print: s].
    aStream nextPutAll: ' }'
  ]
]

"--- lecture des types écrits"
"lecture des types : TypeGrammar (grammaire PEG, 83-grammar.st). Grammaire totale : tout texte est lu,
 ou refusé par une TypeSyntaxError signalée par une action, à la position du jeton fautif (après les
 blancs), avec les messages du parseur écrit à la main qu'elle remplace. Jetons : identificateur
 (lettres, chiffres, _), mot-clé (identificateur collé à :), -> et caractères de ponctuation."
Grammar subclass: TypeGrammar [
  TypeGrammar class >> grammar [ ^'
whole       = type:t eot("end of type expected") -> [t]
wholeSig    = sig:s eot("end of signature expected") -> [s]
wholeParams = params(nil):ps eot("end of type parameters expected") -> [ps]
eot(m)      = spaces end | err(m)
err(m)      = spaces ![pos]:p ![self typeError: m at: p]
close(c)    = token(c) | spaces ![pos]:p ![self missing: c at: p]
ident       = <[a-zA-Z_] [a-zA-Z0-9_]*>:s ~":" -> [s]
-- union, éventuellement raffinée : T where [:x | prédicat] (types valeurs 6, 84-typesvaluesrefined.st)
type        = union:t ( spaces "where" ~[a-zA-Z0-9_:] ![self predicate]:p -> [self refined: t source: p]
                      | -> [t] )
union       = prim:t (token($|) prim)*:ts -> [self union: t rest: ts]
prim        = named
            | token($() type:t (token($,) type)*:ts close($)) -> [self tuple: t rest: ts]
            | token($[) block
            | token(${) protocol
            | err("type expected")
named       = spaces ![pos]:at ident:n
              ( ?[self isReserved: n] -> [self reserved: n]
              | ?[n first isUppercase or: [n first == $_]] targs:as meta(n, as)
              | ![self unknownName: n at: at] )
targs       = token($<) type:a (token($,) type)*:as close($>) -> [(OrderedCollection with: a) addAll: as; yourself]
            | -> [OrderedCollection new]
meta(n, as) = spaces "class" ~[a-zA-Z0-9_:] -> [TyMeta of: (TyRef name: n args: as)]
            | -> [TyRef name: n args: as]
-- [:A :B | R] ou [R]
block       = (token($:) prim)*:as (?[as isEmpty] | close($|)) type:r close($]) -> [TyBlock args: as result: r]
-- { sig ; sig } (une ; finale permise)
protocol    = (~token($}) psig)*:ss token($}) spaces ![pos]:p -> [self protocol: ss at: p]
psig        = spaces ![pos]:p end ![self missing: $} at: p]
            | sig:s token($;)? -> [s]
-- signature : <T> en tête (essayé, voir tryParams), sélecteur et arguments, -> résultat
sig         = ![self tryParams]:ps head:h (token("->") type | -> [TyType any]):r
              -> [TySig params: ps selector: (h at: 1) asSymbol args: (h at: 2) result: r]
tparams     = token($<) params($>):ps ?[ps notEmpty] token($>) -> [ps]
head        = spaces <[a-zA-Z_] [a-zA-Z0-9_]*>:w ( ":" type:a kwpart*:ks -> [self keyword: w arg: a rest: ks]
                                                | -> [{w. OrderedCollection new}] )
            | token("->") type:a -> [{''->''. OrderedCollection with: a}]
            | binsel:s type:a -> [{s. OrderedCollection with: a}]
kwpart      = spaces <[a-zA-Z_] [a-zA-Z0-9_]* ":">:k type:a -> [{k. a}]
binsel      = spaces <[+\-*/\\<>=~@%&?,|]+>:s -> [s]
            | err("selector expected")
-- paramètres de type : T, K, V, T: Magnitude (séparés par des virgules ou des blancs)
params(stop) = (~pstop(stop) param)*:ps -> [ps asArray]
pstop(stop) = spaces end | ?[stop notNil] token(stop)
param       = spaces ![pos]:p <[a-zA-Z_] [a-zA-Z0-9_]*>:n (":" -> [true] | -> [false]):kw
              ( ?[n first isUppercase] (?[kw] prim | ?[kw not] token($:) prim | -> [nil]):b token($,)? -> [TyParam name: n bound: b]
              | ![self typeError: ''type parameter expected'' at: p] )
            | err("type parameter expected")
' ]
  TypeGrammar class >> read: aString rule: aSymbol [
    | s |
    s := aString asString.
    ^[self parse: s rule: aSymbol] on: GrammarError do: [:e |
      "ne devrait pas arriver (grammaire totale)"
      e return: (self new setInput: s; typeError: 'syntax error' at: e position)]
  ]
  typeError: aString at: p [ ^(TypeSyntaxError new) position: p; signal: aString , ' (position ' , p printString , ' in ' , source printString , ')' ]
  missing: aCharacter at: p [ ^self typeError: '''' , (String with: aCharacter) , ''' expected' at: p ]
  unknownName: aString at: p [ ^self typeError: 'unknown type name ' , aString at: p ]
  "les noms réservés sont en minuscules, les noms de types commencent par une majuscule ou _"
  isReserved: aString [
    | c |
    c := aString at: 1.
    (c >= $a and: [c <= $z]) ifFalse: [^false].
    ^aString = 'any' or: [aString = 'nil' or: [aString = 'self' or: [aString = 'unknown' or: [aString = 'never' or: [aString = 'instance']]]]]
  ]
  reserved: aString [
    aString = 'any' ifTrue: [^TyType any].
    aString = 'unknown' ifTrue: [^TyType unknown].
    aString = 'never' ifTrue: [^TyType never].
    aString = 'nil' ifTrue: [^TyType nilType].
    aString = 'self' ifTrue: [^TyType selfType].
    ^TyType instanceType
  ]
  tuple: aType rest: types [ types isEmpty ifTrue: [^aType]. ^TyTuple elements: ((OrderedCollection with: aType) addAll: types; yourself) ]
  union: aType rest: types [ types isEmpty ifTrue: [^aType]. ^TyType union: ((OrderedCollection with: aType) addAll: types; yourself) ]
  keyword: aString arg: aType rest: parts [
    | sel args |
    sel := WriteStream on: (String new: 32).
    sel nextPutAll: aString; nextPut: $:.
    args := OrderedCollection with: aType.
    parts do: [:e | sel nextPutAll: (e at: 1). args add: (e at: 2)].
    ^{sel contents. args}
  ]
  protocol: sigs at: p [
    | dup |
    sigs doWithIndex: [:s :i | (i + 1 to: sigs size) do: [:j | (sigs at: j) selector == s selector ifTrue: [dup := s selector]]].
    dup isNil ifFalse: [^self typeError: 'selector declared twice: ' , dup at: p].
    ^TyProtocol sigs: sigs
  ]
  "le bloc d'un prédicat après where : texte équilibré de [ à ] (chaînes, commentaires et caractères
   sautés) ; la position avance jusqu'après lui"
  predicate [
    | s i n depth start c |
    s := input. n := s size. i := pos.
    [i <= n and: [(s at: i) isSeparator]] whileTrue: [i := i + 1].
    (i <= n and: [(s at: i) = $[]) ifFalse: [^self typeError: 'predicate block expected' at: i].
    start := i. depth := 0.
    [i <= n] whileTrue: [
      c := s at: i.
      c = $' ifTrue: [i := i + 1. [i <= n and: [(s at: i) ~= $' or: [i < n and: [(s at: i + 1) = $']]]] whileTrue: [
        i := i + ((s at: i) = $' ifTrue: [2] ifFalse: [1])]].
      c = $" ifTrue: [i := i + 1. [i <= n and: [(s at: i) ~= $"]] whileTrue: [i := i + 1]].
      c = $$ ifTrue: [i := i + 1].
      c = $[ ifTrue: [depth := depth + 1].
      c = $] ifTrue: [
        depth := depth - 1.
        depth = 0 ifTrue: [pos := i + 1. ^s copyFrom: start to: i]].
      i := i + 1].
    ^self typeError: 'unterminated predicate block' at: start
  ]
  refined: aType source: aString [
    ^[TyRefined base: aType source: aString] on: TypePredicateError do: [:e | self typeError: e messageText at: pos]
  ]
  "`<R, S>` en tête d'une signature, sinon (`< T -> Boolean` : sélecteur binaire) rien : la règle tparams
   est essayée, une erreur signalée dedans (borne invalide) vaut un échec ; la position n'avance qu'en
   cas de succès. Seule action qui touche à la position : la grammaire est totale, l'analyse n'est
   jamais rejouée pour le diagnostic."
  tryParams [
    | p r |
    p := pos.
    r := [self r_tparams] on: TypeSyntaxError do: [:e | e return: fail].
    r == fail ifTrue: [pos := p. ^#()].
    ^r
  ]
]

Eval [ TypeGrammar compileGrammar ]

"interface des outils des types (signatures, paramètres, types)"
Object subclass: TypeParser [
  TypeParser class >> parse: aString [ ^TypeGrammar read: aString rule: #whole ]
  TypeParser class >> parseSignature: aString [ ^TypeGrammar read: aString rule: #wholeSig ]
  "paramètres de type : `T`, `K, V`, `T: Magnitude`"
  TypeParser class >> parseParams: aString [ ^TypeGrammar read: aString rule: #wholeParams ]
  "nil si le texte est invalide"
  TypeParser class >> parseOrNil: aString [ ^[self parse: aString] on: TypeSyntaxError do: [:e | nil] ]
  TypeParser class >> reservedNames [ ^#('any' 'unknown' 'never' 'nil' 'self' 'instance') ]
]

String extend [
  "le type écrit dans la chaîne (TypeSyntaxError s'il est invalide)"
  asType [ ^TypeParser parse: self ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Error Grammar GrammarError Object OrderedCollection Set String TyRefined TypeEnvironment TypePredicateError WriteStream"
