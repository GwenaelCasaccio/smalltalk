"Grammaires : méta-outil PEG à la OMeta (langages par problème). Une grammaire est une sous-classe de
 Grammar dont la méthode de classe grammar rend le texte ; chaque règle devient une méthode générée
 r_nom (r_nom:with:… pour une règle à paramètres), compilée au premier usage (ensureCompiled) ou
 par compileGrammar. Notation (guide : docs/grammars.md) :
   nom = choix          règle ; nom(a, b) = … : paramètres ; la première règle est celle par défaut
   a b                  séquence (valeur : celle du dernier élément)   a | b   choix ordonné
   e*  e+  e?           répétition (OrderedCollection), optionnel (nil)
   ~e  &e               prédicats négatif et positif (ne consomment rien)
   e:x  :x              liaison (x devient une variable des actions) ; :x seul = un élément quelconque
   «abc»  $a  [a-z_]  [^0-9]  .   littéral exact (entre guillemets doubles), caractère, classe,
                        élément quelconque
   #sym  #«a b»  42     élément égal (entrées structurées)
   { e }                l'élément courant est une collection dont tout le contenu doit vérifier e
   < e >                rend le texte (ou la sous-collection) consommé par e
   nom  nom(arg, …)  ^nom   appel de règle (arguments : littéraux, variables, [code]) ; ^ : super
   -> [code]  ?[code]  ![code]   action en fin de séquence, prédicat sémantique, valeur calculée
   -- commentaire       jusqu'à la fin de la ligne
 Règles prédéfinies (méthodes de Grammar, redéfinissables) : end anything space spaces letter digit
 alnum upper lower token(s) seq(s) exactly(x). La récursion gauche directe (expr = expr «+» term | term)
 est traitée par croissance de la graine (Warth) ; la récursion gauche indirecte est refusée.
 Le texte de la grammaire est lu par MetaGrammar (83-grammarmeta.st, écrite dans sa propre notation) ;
 GrammarBootParser, écrit à la main, sert d'amorce (et d'oracle : même arbre, voir le test grammar)."

"--- erreurs"
"l'entrée ne vérifie pas la grammaire : position la plus lointaine atteinte et ce qui y était attendu"
Error subclass: GrammarError [
  | position line column expected found |
  description [ ^'Grammar error' ]
  position [ ^position ]
  line [ ^line ]
  column [ ^column ]
  expected [ ^expected ]
  found [ ^found ]
  setPosition: p line: l column: c expected: e found: f [ position := p. line := l. column := c. expected := e. found := f ]
]

"le texte d'une grammaire est invalide (syntaxe, règle inconnue, récursion gauche indirecte…)"
Error subclass: GrammarDefinitionError [
  | position |
  description [ ^'Grammar definition error' ]
  position [ ^position ]
  position: p [ position := p ]
]

"--- arbre d'une grammaire ; printOn: réécrit la notation (forme canonique, comparée par les tests)"
Object subclass: GrammarNode [
  isSequence [ ^false ]
  "règles appelées en tête (sans rien consommer avant), pour la récursion gauche"
  leftCallsInto: aSet nullable: aDict [ ]
  isNullable: aDict [ ^false ]
  "noms liés (variables des actions)"
  bindingsInto: aSet [ ]
  printString [ | s | s := WriteStream on: (String new: 32). self printOn: s. ^s contents ]
  "écriture d'un sous-élément : parenthèses si sa priorité est plus faible"
  print: aNode on: aStream [
    aNode isComposite ifTrue: [aStream nextPut: $(. aNode printOn: aStream. aStream nextPut: $)] ifFalse: [aNode printOn: aStream]
  ]
  isComposite [ ^false ]
  "le code généré sans valeur diffère-t-il (répétition sans collection, capture omise, variante v_ d'une
   règle appelée) ? g : le compilateur"
  differsDiscarding: g [ ^false ]
]

GrammarNode subclass: GrammarDef [
  | rules |
  GrammarDef class >> rules: aCollection [ ^self new setRules: aCollection asArray ]
  setRules: a [ rules := a ]
  rules [ ^rules ]
  printOn: aStream [ rules do: [:r | r printOn: aStream] separatedBy: [aStream nextPut: (Character value: 10)] ]
]

GrammarNode subclass: GrammarRule [
  | name params body |
  GrammarRule class >> name: n params: p body: b [ ^self new setName: n params: p asArray body: b ]
  setName: n params: p body: b [ name := n. params := p. body := b ]
  name [ ^name ]
  params [ ^params ]
  body [ ^body ]
  printOn: aStream [
    aStream nextPutAll: name.
    params isEmpty ifFalse: [aStream nextPut: $(. params do: [:p | aStream nextPutAll: p] separatedBy: [aStream nextPutAll: ', ']. aStream nextPut: $)].
    aStream nextPutAll: ' = '.
    body printOn: aStream
  ]
]

GrammarNode subclass: GrammarChoice [
  | alternatives |
  GrammarChoice class >> alternatives: a [ ^self new setAlternatives: a asArray ]
  setAlternatives: a [ alternatives := a ]
  alternatives [ ^alternatives ]
  isComposite [ ^true ]
  isNullable: d [ ^alternatives anySatisfy: [:a | a isNullable: d] ]
  leftCallsInto: aSet nullable: d [ alternatives do: [:a | a leftCallsInto: aSet nullable: d] ]
  bindingsInto: aSet [ alternatives do: [:a | a bindingsInto: aSet] ]
  differsDiscarding: g [ ^alternatives anySatisfy: [:a | a differsDiscarding: g] ]
  printOn: aStream [ alternatives do: [:a | a printOn: aStream] separatedBy: [aStream nextPutAll: ' | '] ]
  gen: g [
    | p |
    p := g pushPos.
    g emit: p , ' := pos. '.
    alternatives first gen: g.
    2 to: alternatives size do: [:i |
      g emit: ' pegR == fail ifTrue: [pos := ' , p , '. '.
      (alternatives at: i) gen: g].
    alternatives size - 1 timesRepeat: [g emit: ']'].
    g emit: '.'.
    g popPos
  ]
]

GrammarNode subclass: GrammarSeq [
  | items action |
  GrammarSeq class >> items: a action: c [ ^self new setItems: a asArray action: c ]
  setItems: a action: c [ items := a. action := c ]
  items [ ^items ]
  action [ ^action ]
  isSequence [ ^true ]
  isComposite [ ^items size ~= 1 or: [action notNil] ]
  isSingle [ ^items size = 1 and: [action isNil] ]
  isPrefixed [ ^self isSingle and: [items first isPrefixed] ]
  isSuffixed [ ^self isSingle and: [items first isSuffixed] ]
  isBinding [ ^self isSingle and: [items first isBinding] ]
  isNullable: d [ ^items allSatisfy: [:i | i isNullable: d] ]
  leftCallsInto: aSet nullable: d [
    items do: [:i | i leftCallsInto: aSet nullable: d. (i isNullable: d) ifFalse: [^self]]
  ]
  bindingsInto: aSet [ items do: [:i | i bindingsInto: aSet] ]
  differsDiscarding: g [ ^action isNil and: [items notEmpty and: [items last differsDiscarding: g]] ]
  printOn: aStream [
    items do: [:i | self print: i on: aStream] separatedBy: [aStream space].
    action isNil ifFalse: [items isEmpty ifFalse: [aStream space]. aStream nextPutAll: '-> ['; nextPutAll: action; nextPut: $]]
  ]
  print: aNode on: aStream [
    "une séquence ou un choix imbriqué : parenthèses ; une liaison ou un préfixe : tels quels"
    (aNode isComposite and: [aNode isSequence or: [aNode class == GrammarChoice]])
      ifTrue: [aStream nextPut: $(. aNode printOn: aStream. aStream nextPut: $)] ifFalse: [aNode printOn: aStream]
  ]
  gen: g [
    | d |
    items isEmpty ifTrue: [
      action isNil ifTrue: [^g emit: 'pegR := nil.'].
      g emitCode: action before: 'pegR := ' after: ''.
      ^g emit: '.'].
    "la valeur d'un élément qui n'est ni lié ni la valeur de la séquence ne sert pas"
    d := g discard.
    items doWithIndex: [:i :k |
      k > 1 ifTrue: [g emit: ' pegR == fail ifFalse: ['].
      g discarding: (d or: [action notNil or: [k < items size]]) do: [i gen: g]].
    action isNil ifFalse: [g emit: ' pegR == fail ifFalse: ['. g emitCode: action before: 'pegR := ' after: ''. g emit: ']'].
    items size - 1 timesRepeat: [g emit: ']'].
    (items size > 1 or: [action notNil]) ifTrue: [g emit: '.']
  ]
]

"e* (min 0) et e+ (min 1)"
GrammarNode subclass: GrammarRepeat [
  | expr min |
  GrammarRepeat class >> on: e min: n [ ^self new setExpr: e min: n ]
  setExpr: e min: n [ expr := e. min := n ]
  expr [ ^expr ]
  min [ ^min ]
  isNullable: d [ ^min = 0 or: [expr isNullable: d] ]
  isSuffixed [ ^true ]
  leftCallsInto: aSet nullable: d [ expr leftCallsInto: aSet nullable: d ]
  bindingsInto: aSet [ expr bindingsInto: aSet ]
  differsDiscarding: g [ ^true ]
  printOn: aStream [ self print: expr on: aStream. aStream nextPut: (min = 0 ifTrue: [$*] ifFalse: [$+]) ]
  print: aNode on: aStream [
    (aNode isComposite or: [aNode isPrefixed or: [aNode isBinding or: [aNode isSuffixed]]]) ifTrue: [aStream nextPut: $(. aNode printOn: aStream. aStream nextPut: $)] ifFalse: [aNode printOn: aStream]
  ]
  gen: g [
    | p l |
    g discard ifTrue: [^self genDiscarding: g].
    p := g pushPos. l := g pushList.
    min = 0
      ifTrue: [g emit: l , ' := OrderedCollection new. ']
      ifFalse: [expr gen: g. g emit: ' pegR == fail ifFalse: [' , l , ' := OrderedCollection with: pegR. '].
    g emit: '[' , p , ' := pos. '.
    expr gen: g.
    g emit: ' pegR == fail ifTrue: [false] ifFalse: [pos > ' , p , ']] whileTrue: [' , l , ' add: pegR]. pos := ' , p , '. pegR := ' , l , '.'.
    min = 0 ifFalse: [g emit: '].'].
    g popList. g popPos
  ]
  "valeur inutile : pas de collection"
  genDiscarding: g [
    | p |
    p := g pushPos.
    min = 0 ifFalse: [expr gen: g. g emit: ' pegR == fail ifFalse: ['].
    g emit: '[' , p , ' := pos. '.
    expr gen: g.
    g emit: ' pegR == fail ifTrue: [false] ifFalse: [pos > ' , p , ']] whileTrue. pos := ' , p , '. pegR := nil.'.
    min = 0 ifFalse: [g emit: '].'].
    g popPos
  ]
]

"un nœud à un seul sous-élément"
GrammarNode subclass: GrammarUnary [
  | expr |
  GrammarUnary class >> on: e [ ^self new setExpr: e ]
  setExpr: e [ expr := e ]
  expr [ ^expr ]
  bindingsInto: aSet [ expr bindingsInto: aSet ]
  differsDiscarding: g [ ^expr differsDiscarding: g ]
  print: aNode on: aStream [
    aNode isComposite ifTrue: [aStream nextPut: $(. aNode printOn: aStream. aStream nextPut: $)] ifFalse: [aNode printOn: aStream]
  ]
]
GrammarNode extend [ isPrefixed [ ^false ] isBinding [ ^false ] isSuffixed [ ^false ] ]

GrammarUnary subclass: GrammarOptional [
  isNullable: d [ ^true ]
  isSuffixed [ ^true ]
  print: aNode on: aStream [
    (aNode isComposite or: [aNode isPrefixed or: [aNode isBinding or: [aNode isSuffixed]]]) ifTrue: [aStream nextPut: $(. aNode printOn: aStream. aStream nextPut: $)] ifFalse: [aNode printOn: aStream]
  ]
  leftCallsInto: aSet nullable: d [ expr leftCallsInto: aSet nullable: d ]
  printOn: aStream [ self print: expr on: aStream. aStream nextPut: $? ]
  gen: g [
    | p |
    p := g pushPos.
    g emit: p , ' := pos. '.
    expr gen: g.
    g emit: ' pegR == fail ifTrue: [pos := ' , p , '. pegR := nil].'.
    g popPos
  ]
]

GrammarUnary subclass: GrammarNot [
  isPrefixed [ ^true ]
  isNullable: d [ ^true ]
  leftCallsInto: aSet nullable: d [ expr leftCallsInto: aSet nullable: d ]
  differsDiscarding: g [ ^false ]
  printOn: aStream [ aStream nextPut: $~. self print: expr on: aStream ]
  gen: g [
    | p f |
    p := g pushPos.
    "les échecs de e ne sont pas des attentes : position la plus lointaine hors d'atteinte pendant e"
    f := g pushPos.
    g emit: p , ' := pos. ' , f , ' := farthest. farthest := SmallInteger maxVal. '.
    g discarding: true do: [expr gen: g].
    g emit: ' farthest := ' , f , '. pos := ' , p , '. pegR := pegR == fail ifTrue: [nil] ifFalse: [fail].'.
    g popPos.
    g popPos
  ]
]

GrammarUnary subclass: GrammarAnd [
  isPrefixed [ ^true ]
  isNullable: d [ ^true ]
  leftCallsInto: aSet nullable: d [ expr leftCallsInto: aSet nullable: d ]
  printOn: aStream [ aStream nextPut: $&. self print: expr on: aStream ]
  gen: g [
    | p |
    p := g pushPos.
    g emit: p , ' := pos. '.
    expr gen: g.
    g emit: ' pos := ' , p , '.'.
    g popPos
  ]
]

"{ e } : l'élément courant est une collection dont tout le contenu vérifie e"
GrammarUnary subclass: GrammarList [
  printOn: aStream [ aStream nextPutAll: '{'. expr printOn: aStream. aStream nextPutAll: '}' ]
  gen: g [
    g emit: 'self enterList ifTrue: ['.
    expr gen: g.
    g emit: ' (pegR == fail or: [pos > limit]) ifFalse: [' , (g failCode: 'end of list') , ']. self leaveList: pegR ~~ fail] ifFalse: [' , (g failCode: 'a list') , '].'
  ]
]

"< e > : le texte (ou la sous-collection) consommé"
GrammarUnary subclass: GrammarCapture [
  isNullable: d [ ^expr isNullable: d ]
  leftCallsInto: aSet nullable: d [ expr leftCallsInto: aSet nullable: d ]
  differsDiscarding: g [ ^true ]
  printOn: aStream [ aStream nextPutAll: '<'. expr printOn: aStream. aStream nextPutAll: '>' ]
  gen: g [
    | p |
    p := g pushPos.
    g emit: p , ' := pos. '.
    g discarding: true do: [expr gen: g].
    g discard ifTrue: [^g popPos].
    g emit: ' pegR == fail ifFalse: [pegR := self textFrom: ' , p , ' to: pos - 1].'.
    g popPos
  ]
]

GrammarNode subclass: GrammarBind [
  | expr name |
  GrammarBind class >> on: e name: n [ ^self new setExpr: e name: n ]
  setExpr: e name: n [ expr := e. name := n ]
  expr [ ^expr ]
  name [ ^name ]
  isNullable: d [ ^expr isNullable: d ]
  leftCallsInto: aSet nullable: d [ expr leftCallsInto: aSet nullable: d ]
  bindingsInto: aSet [ aSet add: name. expr bindingsInto: aSet ]
  isBinding [ ^true ]
  printOn: aStream [
    (expr class == GrammarAny) ifTrue: [^aStream nextPut: $:; nextPutAll: name].
    (expr isComposite or: [expr isPrefixed or: [expr isBinding]]) ifTrue: [aStream nextPut: $(. expr printOn: aStream. aStream nextPut: $)] ifFalse: [expr printOn: aStream].
    aStream nextPut: $:; nextPutAll: name
  ]
  gen: g [
    g discarding: false do: [expr gen: g].
    g emit: ' pegR == fail ifFalse: [' , name , ' := pegR].'
  ]
]

"appel d'une règle (args : Array de GrammarArg) ; isSuper : ^nom"
GrammarNode subclass: GrammarCall [
  | name args isSuper |
  GrammarCall class >> name: n args: a super: b [ ^self new setName: n args: a asArray super: b ]
  setName: n args: a super: b [ name := n. args := a. isSuper := b ]
  name [ ^name ]
  args [ ^args ]
  isSuper [ ^isSuper ]
  isNullable: d [ ^isSuper not and: [args isEmpty and: [(d at: name ifAbsent: [false]) == true]] ]
  leftCallsInto: aSet nullable: d [ isSuper ifFalse: [aSet add: name] ]
  differsDiscarding: g [ ^g hasVoidVariant: self ]
  printOn: aStream [
    isSuper ifTrue: [aStream nextPut: $^].
    aStream nextPutAll: name.
    args isEmpty ifFalse: [aStream nextPut: $(. args do: [:a | a printOn: aStream] separatedBy: [aStream nextPutAll: ', ']. aStream nextPut: $)]
  ]
  gen: g [
    | prefix |
    g checkCall: self.
    prefix := g prefixForCall: self.
    g emit: 'pegR := ' , (isSuper ifTrue: ['super '] ifFalse: ['self ']).
    args isEmpty ifTrue: [^g emit: prefix , name , '.'].
    g emit: prefix , name , ': '.
    args do: [:a | a gen: g] separatedBy: [g emit: ' with: '].
    g emit: '.'
  ]
]

"argument d'un appel : kind #string #char #number #symbol #name #code ; value"
GrammarNode subclass: GrammarArg [
  | kind value |
  GrammarArg class >> kind: k value: v [ ^self new setKind: k value: v ]
  setKind: k value: v [ kind := k. value := v ]
  kind [ ^kind ]
  value [ ^value ]
  printOn: aStream [
    kind == #string ifTrue: [^GrammarLiteral printString: value on: aStream].
    kind == #char ifTrue: [^aStream nextPut: $$; nextPutAll: value asUtf8String].
    kind == #number ifTrue: [^aStream print: value].
    kind == #symbol ifTrue: [^GrammarEqual printSymbol: value on: aStream].
    kind == #name ifTrue: [^aStream nextPutAll: value].
    aStream nextPut: $[; nextPutAll: value; nextPut: $]
  ]
  gen: g [
    kind == #string ifTrue: [^g emit: value quotedLiteral].
    kind == #char ifTrue: [^g emit: (GrammarCompiler characterLiteral: value)].
    kind == #number ifTrue: [^g emit: value printString].
    kind == #symbol ifTrue: [^g emit: value symbolLiteral].
    kind == #name ifTrue: [g checkVariable: value. ^g emit: value].
    g emitCode: value
  ]
]

"littéral exact : une suite d'éléments égaux aux caractères de la chaîne"
GrammarNode subclass: GrammarLiteral [
  | string isChar |
  GrammarLiteral class >> on: s [ ^self new setString: s ]
  "$c : rend le caractère (un littéral entre guillemets rend la chaîne)"
  GrammarLiteral class >> char: c [ ^self new setString: c asUtf8String; beChar ]
  setString: s [ string := s. isChar := false ]
  beChar [ isChar := true ]
  isChar [ ^isChar ]
  string [ ^string ]
  isNullable: d [ ^string isEmpty ]
  GrammarLiteral class >> printString: s on: aStream [
    aStream nextPut: $".
    s charactersDo: [:c |
      c value = 34 ifTrue: [aStream nextPutAll: '\"'] ifFalse: [
      c value = 92 ifTrue: [aStream nextPutAll: '\\'] ifFalse: [
      c value = 10 ifTrue: [aStream nextPutAll: '\n'] ifFalse: [
      c value = 9 ifTrue: [aStream nextPutAll: '\t'] ifFalse: [
      c value = 13 ifTrue: [aStream nextPutAll: '\r'] ifFalse: [aStream nextPutAll: c asUtf8String]]]]]].
    aStream nextPut: $"
  ]
  printOn: aStream [ isChar ifTrue: [aStream nextPut: $$; nextPutAll: string] ifFalse: [GrammarLiteral printString: string on: aStream] ]
  gen: g [
    | cs n |
    cs := string characters. n := cs size.
    (n = 0 or: [n > 6 or: [cs anySatisfy: [:c | c value > 126]]]) ifTrue: [
      ^g emit: 'pegR := self ' , (string size = n ifTrue: ['matchAscii: '] ifFalse: ['matchString: ']) , string quotedLiteral , ' expected: ' , self printString quotedLiteral , '.'].
    "court et ASCII : comparaisons en ligne (caractères uniques : == ; un caractère de contrôle, qui n'a
     pas de littéral, par son code)"
    g emit: '(' , (n = 1 ifTrue: ['pos <= limit'] ifFalse: ['pos + ' , (n - 1) printString , ' <= limit']).
    cs doWithIndex: [:c :i | | at |
      at := '(input at: ' , (i = 1 ifTrue: ['pos'] ifFalse: ['pos + ' , (i - 1) printString]) , ')'.
      g emit: ' and: ['.
      c value >= 32
        ifTrue: [g emit: at , ' == ' , (GrammarCompiler characterLiteral: c)]
        ifFalse: [g emit: '((pegC := ' , at , ') isCharacter and: [pegC value == ' , c value printString , '])']].
    n timesRepeat: [g emit: ']'].
    g emit: ') ifTrue: [pegR := ' , (isChar ifTrue: ['input at: pos'] ifFalse: [string quotedLiteral]) , '. pos := pos + ' , n printString , '] ifFalse: [' , (g failCode: self printString) , '].'
  ]
]

"classe de caractères : ranges = Array de bornes (lo hi lo hi…, points de code)"
GrammarNode subclass: GrammarClass [
  | ranges negated |
  GrammarClass class >> ranges: r negated: b [ ^self new setRanges: r asArray negated: b ]
  setRanges: r negated: b [ ranges := r. negated := b ]
  ranges [ ^ranges ]
  negated [ ^negated ]
  printChar: v on: aStream [
    (#(92 93 45 94) includes: v) ifTrue: [aStream nextPut: $\. ^aStream nextPut: (Character value: v)].
    v = 10 ifTrue: [^aStream nextPutAll: '\n']. v = 9 ifTrue: [^aStream nextPutAll: '\t']. v = 13 ifTrue: [^aStream nextPutAll: '\r'].
    aStream nextPutAll: (Character value: v) asUtf8String
  ]
  printOn: aStream [
    aStream nextPut: $[.
    negated ifTrue: [aStream nextPut: $^].
    1 to: ranges size by: 2 do: [:i |
      self printChar: (ranges at: i) on: aStream.
      (ranges at: i) = (ranges at: i + 1) ifFalse: [aStream nextPut: $-. self printChar: (ranges at: i + 1) on: aStream]].
    aStream nextPut: $]
  ]
  "seulement des caractères imprimables isolés (uniques : comparés par ==, sans leur code)"
  isSmallSet [
    1 to: ranges size by: 2 do: [:i | ((ranges at: i) = (ranges at: i + 1) and: [(ranges at: i) between: 32 and: 126]) ifFalse: [^false]].
    ^ranges size <= 8
  ]
  condition [
    | s small |
    s := WriteStream on: (String new: 64).
    small := self isSmallSet.
    ranges isEmpty ifTrue: [s nextPutAll: 'false'].
    1 to: ranges size by: 2 do: [:i | | lo hi |
      lo := ranges at: i. hi := ranges at: i + 1.
      i > 1 ifTrue: [s nextPutAll: ' or: ['].
      small
        ifTrue: [s nextPutAll: 'pegC == '; nextPutAll: (GrammarCompiler characterLiteral: (Character value: lo))]
        ifFalse: [lo = hi ifTrue: [s nextPutAll: 'pegV == '; print: lo] ifFalse: [s nextPutAll: '(pegV >= '; print: lo; nextPutAll: ' and: [pegV <= '; print: hi; nextPutAll: '])']]].
    (ranges size // 2 - 1) timesRepeat: [s nextPut: $]].
    ^s contents
  ]
  gen: g [
    | cond |
    cond := self condition.
    negated ifTrue: [cond := '(' , cond , ') not'].
    "texte : tous les éléments sont des caractères"
    g emit: '(pos <= limit and: [pegC := input at: pos. (text or: [pegC isCharacter]) and: [' , (self isSmallSet ifTrue: [''] ifFalse: ['pegV := pegC value. ']) , cond , ']]) ifTrue: [pos := pos + 1. pegR := pegC] ifFalse: [' , (g failCode: self printString) , '].'
  ]
]

GrammarNode subclass: GrammarAny [
  printOn: aStream [ aStream nextPut: $. ]
  gen: g [ g emit: 'pos <= limit ifTrue: [pegR := input at: pos. pos := pos + 1] ifFalse: [' , (g failCode: 'anything') , '].' ]
]

"élément égal à une valeur (symbole, entier)"
GrammarNode subclass: GrammarEqual [
  | value |
  GrammarEqual class >> on: v [ ^self new setValue: v ]
  setValue: v [ value := v ]
  value [ ^value ]
  GrammarEqual class >> printSymbol: s on: aStream [
    (s notEmpty and: [(s at: 1) isLetter and: [s allSatisfy: [:c | c isLetter or: [c isDigit or: [c = $_]]]]])
      ifTrue: [aStream nextPut: $#; nextPutAll: s] ifFalse: [aStream nextPut: $#. GrammarLiteral printString: s on: aStream]
  ]
  printOn: aStream [ value isSymbol ifTrue: [GrammarEqual printSymbol: value on: aStream] ifFalse: [aStream print: value] ]
  gen: g [
    | lit |
    lit := value isSymbol ifTrue: [value symbolLiteral] ifFalse: [value printString].
    g emit: '(pos <= limit and: [(input at: pos) = ' , lit , ']) ifTrue: [pegR := input at: pos. pos := pos + 1] ifFalse: [' , (g failCode: self printString) , '].'
  ]
]

"?[code] : prédicat sémantique (vrai : réussit, rend true)"
GrammarNode subclass: GrammarPredicate [
  | code |
  GrammarPredicate class >> code: c [ ^self new setCode: c ]
  setCode: c [ code := c ]
  code [ ^code ]
  isNullable: d [ ^true ]
  printOn: aStream [ aStream nextPutAll: '?['; nextPutAll: code; nextPut: $] ]
  gen: g [ g emitCode: code before: 'pegR := ' after: ' ifTrue: [true] ifFalse: [fail]'. g emit: '.' ]
]

"![code] : rend la valeur du code, sans rien consommer"
GrammarNode subclass: GrammarAction [
  | code |
  GrammarAction class >> code: c [ ^self new setCode: c ]
  setCode: c [ code := c ]
  code [ ^code ]
  isNullable: d [ ^true ]
  printOn: aStream [ aStream nextPutAll: '!['; nextPutAll: code; nextPut: $] ]
  gen: g [ g emitCode: code before: 'pegR := ' after: ''. g emit: '.' ]
]

"--- code Smalltalk dans [ ] : fin du bloc (crochets équilibrés, chaînes, caractères, commentaires)"
Object subclass: GrammarCode [
  "indice du ] qui ferme le [ en i dans cs (Array de points de code), 0 s'il manque"
  GrammarCode class >> closingOf: cs at: i [
    | k depth c |
    k := i + 1. depth := 0.
    [k <= cs size] whileTrue: [
      c := cs at: k.
      c = 39 ifTrue: [k := self skipQuoted: cs at: k char: 39]
        ifFalse: [c = 34 ifTrue: [k := self skipQuoted: cs at: k char: 34]
        ifFalse: [c = 36 ifTrue: [k := k + 1]
        ifFalse: [c = 91 ifTrue: [depth := depth + 1]
        ifFalse: [c = 93 ifTrue: [depth = 0 ifTrue: [^k]. depth := depth - 1]]]]].
      k := k + 1].
    ^0
  ]
  "fin d'une chaîne ou d'un commentaire commencé en i (''…'' : guillemet doublé), la fin si non fermé"
  GrammarCode class >> skipQuoted: cs at: i char: q [
    | k |
    k := i + 1.
    [k <= cs size] whileTrue: [
      (cs at: k) = q ifTrue: [(q = 39 and: [k < cs size and: [(cs at: k + 1) = 39]]) ifTrue: [k := k + 1] ifFalse: [^k]].
      k := k + 1].
    ^cs size
  ]
  "instructions du code (séparées par un point hors des blocs, chaînes, commentaires ; pas le point
   d'un nombre décimal), nil s'il déclare des temporaires ou s'il est vide"
  GrammarCode class >> statementsOf: aString [
    | cs k depth c r start |
    cs := aString codePoints. k := 1. depth := 0. r := OrderedCollection new. start := 1.
    [k <= cs size and: [(cs at: k) <= 32]] whileTrue: [k := k + 1].
    (k > cs size or: [(cs at: k) = 124]) ifTrue: [^nil].
    [k <= cs size] whileTrue: [
      c := cs at: k.
      (c = 39 or: [c = 34]) ifTrue: [k := self skipQuoted: cs at: k char: c]
        ifFalse: [c = 36 ifTrue: [k := k + 1]
        ifFalse: [(c = 91 or: [c = 40 or: [c = 123]]) ifTrue: [depth := depth + 1]
        ifFalse: [(c = 93 or: [c = 41 or: [c = 125]]) ifTrue: [depth := depth - 1]
        ifFalse: [(c = 46 and: [depth = 0 and: [(self isDecimalPointIn: cs at: k) not]]) ifTrue: [
          r add: (cs copyFrom: start to: k - 1). start := k + 1]]]]].
      k := k + 1].
    r add: (cs copyFrom: start to: cs size).
    r := (r collect: [:piece | String fromCodePoints: piece asArray]) select: [:x | x anySatisfy: [:ch | ch value > 32]].
    ^r isEmpty ifTrue: [nil] ifFalse: [r asArray]
  ]
  GrammarCode class >> isDecimalPointIn: cs at: k [
    ^k > 1 and: [k < cs size and: [((cs at: k - 1) between: 48 and: 57) and: [(cs at: k + 1) between: 48 and: 57]]]
  ]
  "le code contient-il plusieurs instructions (un point hors des blocs, chaînes, commentaires) ?"
  GrammarCode class >> isStatements: aString [
    | cs k depth c |
    cs := aString codePoints. k := 1. depth := 0.
    [k <= cs size] whileTrue: [
      c := cs at: k.
      (c = 39 or: [c = 34]) ifTrue: [k := self skipQuoted: cs at: k char: c]
        ifFalse: [c = 36 ifTrue: [k := k + 1]
        ifFalse: [(c = 91 or: [c = 40 or: [c = 123]]) ifTrue: [depth := depth + 1]
        ifFalse: [(c = 93 or: [c = 41 or: [c = 125]]) ifTrue: [depth := depth - 1]
        ifFalse: [(c = 46 and: [depth = 0 and: [(cs copyFrom: k + 1 to: cs size) anySatisfy: [:x | x > 32]]]) ifTrue: [^true]]]]].
      k := k + 1].
    ^false
  ]
]

"--- générateur : un arbre de grammaire -> méthodes de la classe. Chaque règle laisse sa valeur, ou
 l'objet fail, dans pegR ; un échec laisse pos quelconque : celui qui s'en relève le remet (choix,
 répétition, optionnel, prédicats, listes). Temporaires : pegR, pegC/pegV (classes), pegP<n>/pegL<n>
 par profondeur d'imbrication (les constructions sœurs les partagent)."
Object subclass: GrammarCompiler [
  | target def out ruleNames rule bindings posDepth listDepth maxPos maxList nullable leftRecursive generated discard voidRules |
  GrammarCompiler class >> compile: aGrammarDef into: aClass [ ^self new setTarget: aClass def: aGrammarDef; compile ]
  setTarget: aClass def: aDef [ target := aClass. def := aDef ]
  generated [ ^generated ]
  fail: aString [ ^GrammarDefinitionError new signal: target name , ': ' , aString ]

  "--- vérifications"
  check [
    | reserved ivars |
    ruleNames := Dictionary new.
    def rules do: [:r |
      (ruleNames includesKey: r name) ifTrue: [self fail: 'rule ' , r name , ' defined twice'].
      ruleNames at: r name put: r].
    reserved := #('self' 'super' 'nil' 'true' 'false' 'thisContext' 'fail').
    ivars := target allInstVarNames collect: [:n | n asString].
    def rules do: [:r | | names |
      names := Set new.
      r body bindingsInto: names.
      (r params , names asArray) do: [:n |
        ((reserved includes: n) or: [(ivars includes: n) or: [n startsWith: 'peg']])
          ifTrue: [self fail: 'rule ' , r name , ': ' , n , ' cannot be a variable name']].
      names do: [:n | (r params includes: n) ifTrue: [self fail: 'rule ' , r name , ': parameter ' , n , ' cannot be bound']]].
    self computeNullable.
    self computeLeftRecursion
  ]
  computeNullable [
    | changed |
    nullable := Dictionary new.
    nullable at: 'spaces' put: true; at: 'end' put: true.
    changed := true.
    [changed] whileTrue: [
      changed := false.
      def rules do: [:r |
        ((nullable at: r name ifAbsent: [false]) == true or: [(r body isNullable: nullable) not])
          ifFalse: [nullable at: r name put: true. changed := true]]]
  ]
  leftCallsOf: aRule [ | s | s := Set new. aRule body leftCallsInto: s nullable: nullable. ^s ]
  "récursion gauche directe : croissance de la graine ; indirecte (un cycle par d'autres règles) : refusée"
  computeLeftRecursion [
    | edges |
    leftRecursive := Set new.
    edges := Dictionary new.
    def rules do: [:r | edges at: r name put: ((self leftCallsOf: r) select: [:n | ruleNames includesKey: n])].
    def rules do: [:r |
      ((edges at: r name) includes: r name) ifTrue: [
        r params isEmpty ifFalse: [self fail: 'rule ' , r name , ': a left-recursive rule cannot have parameters'].
        leftRecursive add: r name].
      (self path: edges from: r name to: r name seen: Set new) ifNotNil: [:p |
        self fail: 'indirect left recursion: ' , (p inject: r name into: [:acc :n | acc , ' -> ' , n])]]
  ]
  "chemin de longueur >= 2 (sans arc d'une règle vers elle-même) de a à b, nil s'il n'y en a pas"
  path: edges from: a to: b seen: seen [
    (edges at: a) do: [:n |
      n = a ifFalse: [
        n = b ifTrue: [^OrderedCollection with: n].
        (seen includes: n) ifFalse: [
          seen add: n.
          (self path: edges from: n to: b seen: seen) ifNotNil: [:p | ^p addFirst: n; yourself]]]].
    ^nil
  ]
  inheritsRules [
    | c |
    c := target superclass.
    [c notNil and: [c ~~ Grammar]] whileTrue: [c definesGrammar ifTrue: [^true]. c := c superclass].
    ^false
  ]
  checkCall: aCall [
    | sel n |
    n := aCall args size.
    sel := self selectorFor: aCall name args: n.
    aCall isSuper ifTrue: [
      (target superclass canUnderstand: sel) ifFalse: [self fail: 'rule ' , rule name , ': no inherited rule ' , aCall name]. ^self].
    (ruleNames at: aCall name ifAbsent: [nil]) ifNotNil: [:r |
      r params size = n ifFalse: [self fail: 'rule ' , rule name , ': ' , aCall name , ' takes ' , r params size printString , ' arguments']. ^self].
    (target canUnderstand: sel) ifFalse: [self fail: 'rule ' , rule name , ': unknown rule ' , aCall name]
  ]
  "un nom en argument : paramètre, liaison, true false nil self, ou variable globale (une classe :
   foreign(Calc, #expr))"
  checkVariable: aName [
    ((rule params includes: aName) or: [bindings includes: aName]) ifTrue: [^self].
    (#('true' 'false' 'nil' 'self') includes: aName) ifTrue: [^self].
    (aName first isUppercase and: [Smalltalk includesKey: aName asSymbol]) ifTrue: [^self].
    self fail: 'rule ' , rule name , ': unknown variable ' , aName
  ]
  selectorFor: aName args: n [ ^self selectorFor: aName args: n prefix: 'r_' ]
  selectorFor: aName args: n prefix: p [
    | s |
    n = 0 ifTrue: [^(p , aName) asSymbol].
    s := p , aName , ':'.
    n - 1 timesRepeat: [s := s , 'with:'].
    ^s asSymbol
  ]
  "--- valeurs inutiles : une règle a une variante v_nom (même analyse, sans construire sa valeur)
   quand son corps diffère sans valeur ; un appel dont la valeur ne sert pas l'appelle"
  discard [ ^discard ]
  discarding: aBoolean do: aBlock [ | old | old := discard. discard := aBoolean. aBlock value. discard := old ]
  hasVoidVariant: aCall [
    | sel |
    aCall isSuper ifTrue: [^target superclass canUnderstand: (self selectorFor: aCall name args: aCall args size prefix: 'v_')].
    (ruleNames includesKey: aCall name) ifTrue: [^voidRules includes: aCall name].
    ^target canUnderstand: (self selectorFor: aCall name args: aCall args size prefix: 'v_')
  ]
  prefixForCall: aCall [ ^(discard and: [self hasVoidVariant: aCall]) ifTrue: ['v_'] ifFalse: ['r_'] ]
  "échec d'un élément (aString : ce qui était attendu) : en ligne, sauf au passage de diagnostic (voir
   Grammar>>expected:)"
  failCode: aString [ ^'pegR := pos < farthest ifTrue: [fail] ifFalse: [farthest := pos. pos == diagnose ifTrue: [self expected: ' , aString quotedLiteral , '] ifFalse: [fail]]' ]
  bodyOf: aRule discarding: aBoolean [
    rule := aRule.
    bindings := Set new. aRule body bindingsInto: bindings.
    posDepth := 0. listDepth := 0. maxPos := 0. maxList := 0.
    out := WriteStream on: (String new: 256).
    self discarding: aBoolean do: [aRule body gen: self].
    ^out contents
  ]
  "--- grandes règles : aucune méthode générée ne dépasse 1 500 octets de bytecode (le JIT des
   méthodes en traduit jusqu'à 1 500 octets si elles bouclent, 400 sinon : le code natif d'une
   grande méthode sans boucle prend plus de place dans les caches d'instructions qu'il ne fait gagner) ; les alternatives d'un grand choix sont regroupées dans des règles
   auxiliaires (nom_Classe_k : propres à la classe, une sous-grammaire ne les remplace pas), pas
   celles d'une règle récursive à gauche (l'appel en tête deviendrait une récursion indirecte)"
  GrammarCompiler class >> maxBodySize [ ^2500 ]
  splitLargeRules [
    | rules helpers |
    rules := OrderedCollection new. helpers := OrderedCollection new.
    def rules do: [:r |
      ((leftRecursive includes: r name) not and: [r body class == GrammarChoice
          and: [(self bodyOf: r discarding: false) size > self class maxBodySize]])
        ifTrue: [rules add: (self split: r into: helpers)]
        ifFalse: [rules add: r]].
    helpers isEmpty ifTrue: [^false].
    def := GrammarDef rules: rules , helpers.
    ^true
  ]
  split: aRule into: helpers [
    | groups cur size calls |
    groups := OrderedCollection new. cur := OrderedCollection new. size := 0.
    aRule body alternatives do: [:alt | | n |
      n := (self bodyOf: (GrammarRule name: aRule name params: aRule params body: alt) discarding: false) size.
      (cur notEmpty and: [size + n > self class maxBodySize]) ifTrue: [groups add: cur. cur := OrderedCollection new. size := 0].
      cur add: alt. size := size + n].
    groups add: cur.
    calls := groups collect: [:g | | name |
      name := aRule name , '_' , target name , '_' , (helpers size + 1) printString.
      [ruleNames includesKey: name] whileTrue: [name := name , '_'].
      helpers add: (GrammarRule name: name params: aRule params
        body: (g size = 1 ifTrue: [g first] ifFalse: [GrammarChoice alternatives: g])).
      GrammarSeq items: {GrammarCall name: name args: (aRule params collect: [:p | GrammarArg kind: #name value: p]) super: false} action: nil].
    ^GrammarRule name: aRule name params: aRule params body: (GrammarChoice alternatives: calls)
  ]
  "règles qui ont une variante sans valeur (point fixe : la variante d'une règle appelée peut en créer
   une chez l'appelante) ; une règle qui en redéfinit une qui en a une en a une aussi (les règles
   héritées l'appellent)"
  computeVoidRules [
    | changed |
    voidRules := Set new.
    changed := true.
    [changed] whileTrue: [
      changed := false.
      def rules do: [:r |
        ((voidRules includes: r name) or: [leftRecursive includes: r name]) ifFalse: [
          ((target superclass canUnderstand: (self selectorFor: r name args: r params size prefix: 'v_'))
            or: [r body differsDiscarding: self])
              ifTrue: [voidRules add: r name. changed := true]]]]
  ]

  "--- émission"
  emit: aString [ out nextPutAll: aString ]
  emitCode: aString [
    (GrammarCode isStatements: aString)
      ifTrue: [out nextPutAll: '['; nextPutAll: aString; nextPutAll: '] value']
      ifFalse: [out nextPut: $(; nextPutAll: aString; nextPut: $)]
  ]
  "code en position d'instruction : ses instructions en ligne, la dernière entre before et after (un
   bloc évalué seulement s'il déclare des temporaires)"
  emitCode: aString before: before after: after [
    | stmts |
    stmts := GrammarCode statementsOf: aString.
    stmts isNil ifTrue: [out nextPutAll: before. self emitCode: aString. ^out nextPutAll: after].
    1 to: stmts size - 1 do: [:i | out nextPutAll: (stmts at: i); nextPutAll: '. '].
    out nextPutAll: before; nextPut: $(; nextPutAll: stmts last; nextPut: $); nextPutAll: after
  ]
  pushPos [ posDepth := posDepth + 1. maxPos := maxPos max: posDepth. ^'pegP' , posDepth printString ]
  popPos [ posDepth := posDepth - 1 ]
  pushList [ listDepth := listDepth + 1. maxList := maxList max: listDepth. ^'pegL' , listDepth printString ]
  popList [ listDepth := listDepth - 1 ]

  "source de la méthode de la règle (corps seul dans out, puis en-tête et temporaires)"
  sourceOf: aRule selector: aSymbol [ ^self sourceOf: aRule selector: aSymbol discarding: false ]
  sourceOf: aRule selector: aSymbol discarding: aBoolean [
    | body head temps |
    body := self bodyOf: aRule discarding: aBoolean.
    head := WriteStream on: (String new: 64).
    aRule params isEmpty
      ifTrue: [head nextPutAll: aSymbol]
      ifFalse: [
        head nextPutAll: (aSymbol copyFrom: 1 to: (aSymbol indexOf: $:)) , ' ' , aRule params first.
        2 to: aRule params size do: [:i | head nextPutAll: ' with: ' , (aRule params at: i)]].
    temps := WriteStream on: (String new: 64).
    temps nextPutAll: '| pegR pegC pegV'.
    1 to: maxPos do: [:i | temps nextPutAll: ' pegP' , i printString].
    1 to: maxList do: [:i | temps nextPutAll: ' pegL' , i printString].
    (bindings asArray asSortedCollection: [:a :b | a <= b]) do: [:n | temps space; nextPutAll: n].
    temps nextPutAll: ' |'.
    ^head contents , ' [' , (String with: (Character value: 10)) , '  "règle de grammaire générée (' , target name , ' class>>grammar) : ' , (self commentSafe: aRule printString) , '"' , (String with: (Character value: 10)) , '  ' , temps contents , (String with: (Character value: 10)) , '  ' , body , (String with: (Character value: 10)) , '  ^pegR' , (String with: (Character value: 10)) , ']'
  ]
  "littéral d'un caractère dans le code généré"
  GrammarCompiler class >> characterLiteral: aCharacter [
    | v |
    v := aCharacter value.
    (v between: 32 and: 126) ifTrue: [^'$' , aCharacter asUtf8String].
    ^'(Character value: ' , v printString , ')'
  ]
  "un guillemet double fermerait le commentaire"
  commentSafe: aString [ ^aString collect: [:c | c = $" ifTrue: [$'] ifFalse: [c]] ]

  "sources générées : Array de {côté (#instance #class). source. sélecteur}"
  sources [
    | r first slot |
    self check.
    "cases du mémo des règles récursives à gauche, après celles des superclasses"
    slot := target superclass lrSlotCount.
    discard := false.
    self computeVoidRules.
    self splitLargeRules ifTrue: [self check. self computeVoidRules].
    r := OrderedCollection new.
    def rules do: [:aRule | | sel |
      (leftRecursive includes: aRule name)
        ifTrue: [
          sel := ('lr_' , aRule name) asSymbol.
          r add: {#instance. self sourceOf: aRule selector: sel. sel}.
          slot := slot + 1.
          r add: {#instance. 'r_' , aRule name , ' [ ^self growLeft: #lr_' , aRule name , ' slot: ' , slot printString , ' ]'. ('r_' , aRule name) asSymbol}]
        ifFalse: [
          sel := self selectorFor: aRule name args: aRule params size.
          r add: {#instance. self sourceOf: aRule selector: sel. sel}.
          (voidRules includes: aRule name) ifTrue: [
            sel := self selectorFor: aRule name args: aRule params size prefix: 'v_'.
            r add: {#instance. self sourceOf: aRule selector: sel discarding: true. sel}]]].
    first := def rules isEmpty ifTrue: [nil] ifFalse: [def rules first name].
    "règle par défaut : la première de la grammaire la plus haute (une sous-grammaire garde celle héritée)"
    (first notNil and: [self inheritsRules not]) ifTrue: [
      r add: {#class. 'defaultRule [ ^' , first asSymbol symbolLiteral , ' ]'. #defaultRule}.
      r add: {#class. 'defaultRuleSelector [ ^' , (self selectorFor: first args: 0) symbolLiteral , ' ]'. #defaultRuleSelector}].
    slot > target superclass lrSlotCount ifTrue: [r add: {#class. 'lrSlotCount [ ^' , slot printString , ' ]'. #lrSlotCount}].
    ^r asArray
  ]
  "installe les méthodes générées (sans journal : elles dérivent du texte), retire celles de la
   compilation précédente qui n'existent plus ; rend les sélecteurs générés. Une méthode déjà en place
   de même source n'est pas recompilée : celles que l'objet du noyau donne au démarrage (KernelObject,
   #406), ou celles d'une règle inchangée"
  compile [
    | old srcs |
    srcs := self sources.
    generated := OrderedCollection new.
    srcs do: [:pair | | cls m |
      cls := (pair at: 1) == #class ifTrue: [target class] ifFalse: [target].
      m := cls compiledMethodAt: (pair at: 3) ifAbsent: [nil].
      (m notNil and: [m source = (pair at: 2)]) ifFalse: [
        m := cls primCompile: (pair at: 2).
        (m isKindOf: CompiledMethod) ifFalse: [
          self fail: 'generated method does not compile (' , (m at: 2) printString , '): ' , (pair at: 2)]].
      generated add: {pair at: 1. m selector}].
    old := target generatedRuleSelectors.
    old do: [:pair |
      (generated anySatisfy: [:p | (p at: 1) == (pair at: 1) and: [(p at: 2) == (pair at: 2)]]) ifFalse: [ | cls |
        cls := (pair at: 1) == #class ifTrue: [target class] ifFalse: [target].
        (cls includesSelector: (pair at: 2)) ifTrue: [cls primRemoveSelector: (pair at: 2)]]].
    ^generated asArray
  ]
]

"--- moteur"
Object subclass: Grammar [
  | input pos limit source offsets text fail farthest expected nExpected diagnose lists memo |
  "classe -> {texte compilé. sélecteurs générés}"
  Compiled := nil.
  Fail := nil.
  Selectors := nil.
  "dernière grammaire vérifiée par ensureCompiled : {classe. texte de chaque classe de la chaîne…}
   (un seul tableau, affecté d'un coup : deux processus peuvent s'y succéder)"
  Last := nil.
  PegTab := Character value: 9.
  PegLf := Character value: 10.
  PegCr := Character value: 13.

  Grammar class >> new [ ^self basicNew init ]
  "texte de la grammaire (une sous-classe le redéfinit)"
  Grammar class >> grammar [ ^'' ]
  "le texte est-il propre à cette classe (sinon : rien à compiler, les règles sont héritées) ?"
  Grammar class >> definesGrammar [ ^self ~~ Grammar and: [self class includesSelector: #grammar] ]
  Grammar class >> compiledState [ Compiled isNil ifTrue: [^nil]. ^Compiled at: self ifAbsent: [nil] ]
  Grammar class >> generatedRuleSelectors [ | s | s := self compiledState. ^s isNil ifTrue: [#()] ifFalse: [s at: 2] ]
  "compile le texte s'il a changé depuis la dernière fois (le littéral d'une méthode recompilée est
   un autre objet : comparaison par identité), après celui des superclasses"
  Grammar class >> ensureCompiled [
    | last |
    last := Last.
    (last notNil and: [(last at: 1) == self and: [self chainTextsMatch: last]]) ifTrue: [^self].
    self ensureCompiledChain.
    Last := self chainTexts
  ]
  "{self. grammar de self. grammar de la superclasse…} jusqu'à Grammar"
  Grammar class >> chainTexts [
    | r c |
    r := OrderedCollection with: self.
    c := self.
    [c ~~ Grammar] whileTrue: [r add: c grammar. c := c superclass].
    ^r asArray
  ]
  Grammar class >> chainTextsMatch: anArray [
    | c i |
    c := self. i := 2.
    [c ~~ Grammar] whileTrue: [
      i > anArray size ifTrue: [^false].
      (anArray at: i) == c grammar ifFalse: [^false].
      c := c superclass. i := i + 1].
    ^i > anArray size
  ]
  Grammar class >> ensureCompiledChain [
    | s |
    self == Grammar ifTrue: [^self].
    self superclass ensureCompiledChain.
    s := self compiledState.
    (s notNil and: [(s at: 1) == self grammar]) ifTrue: [^self].
    self definesGrammar ifFalse: [^self].
    self compileGrammar
  ]
  "arbre du texte d'une grammaire, lu par MetaGrammar (l'amorce pour MetaGrammar elle-même) ; erreur de
   syntaxe : GrammarDefinitionError"
  Grammar class >> parseGrammarText: aString [
    ^[MetaGrammar parse: aString] on: GrammarError do: [:e |
      e return: (GrammarDefinitionError new position: e position; signal: 'grammar syntax error: ' , e messageText)]
  ]
  Grammar class >> grammarTree [ ^self parseGrammarText: self grammar ]
  Grammar class >> compileGrammar [
    | g gen |
    g := self grammar.
    gen := GrammarCompiler compile: self grammarTree into: self.
    Compiled isNil ifTrue: [Compiled := IdentityDictionary new].
    Compiled at: self put: {g. gen}.
    Last := nil.
    "les sous-grammaires dépendent des règles héritées (et de leurs variantes) : recompilées au prochain usage"
    self allSubclasses do: [:c | (Compiled at: c ifAbsent: [nil]) ifNotNil: [:st | Compiled at: c put: {nil. st at: 2}]].
    ^self
  ]
  "sources des méthodes générées, sans les installer (outils, tests)"
  Grammar class >> generatedSources [ ^(GrammarCompiler new setTarget: self def: self grammarTree; sources) collect: [:p | p at: 2] ]
  Grammar class >> defaultRule [ ^self error: self name , ' has no rule' ]
  Grammar class >> defaultRuleSelector [ ^self ruleSelector: self defaultRule ]
  "nombre de règles récursives à gauche (cases du mémo), superclasses comprises"
  Grammar class >> lrSlotCount [ ^0 ]
  "méthode d'une règle (r_nom ; en cache : une analyse courte ne doit pas payer la concaténation) ;
   symbole global, celui des méthodes générées : asSymbol rendrait, dans un vat qui a sa table de
   symboles, un symbole du vat, gardé ensuite dans le cache partagé"
  Grammar class >> ruleSelector: aSymbol [
    | s |
    Selectors isNil ifTrue: [Selectors := IdentityDictionary new].
    s := Selectors at: aSymbol ifAbsent: [nil].
    s isNil ifTrue: [s := Selectors at: aSymbol put: (Symbol globalNamed: 'r_' , aSymbol)].
    ^s
  ]

  "--- analyse : l'entrée est une String (lue par caractères) ou une collection (entrée structurée)"
  "aSymbol nil : la règle par défaut (la première)"
  Grammar class >> parse: aCollection [ ^self parse: aCollection rule: nil ]
  Grammar class >> parse: aCollection rule: aSymbol [
    self ensureCompiled.
    ^self new parse: aCollection selector: (aSymbol isNil ifTrue: [self defaultRuleSelector] ifFalse: [self ruleSelector: aSymbol])
  ]
  Grammar class >> parse: aCollection ifFail: aBlock [ ^self parse: aCollection rule: nil ifFail: aBlock ]
  Grammar class >> parse: aCollection rule: aSymbol ifFail: aBlock [
    ^[self parse: aCollection rule: aSymbol] on: GrammarError do: [:e | e return: (aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: e])]
  ]
  "l'entrée vérifie-t-elle la grammaire ?"
  Grammar class >> matches: aCollection [ ^self matches: aCollection rule: nil ]
  Grammar class >> matches: aCollection rule: aSymbol [ self parse: aCollection rule: aSymbol ifFail: [^false]. ^true ]

  init [ Fail isNil ifTrue: [Fail := Object new]. fail := Fail ]
  setInput: aCollection [
    aCollection isString
      ifTrue: [source := aCollection. input := aCollection isAscii ifTrue: [aCollection] ifFalse: [aCollection characters]. text := true]
      ifFalse: [source := nil. input := aCollection isArray ifTrue: [aCollection] ifFalse: [aCollection asArray]. text := false].
    pos := 1. limit := input size. farthest := 0. expected := nil. nExpected := 0. lists := nil. memo := nil. offsets := nil
  ]
  "analyse ; en cas d'échec, l'analyse est rejouée pour noter ce qui était attendu à la position la plus
   lointaine (le premier passage ne note que cette position : les actions doivent être sans effet de bord)"
  parse: aCollection rule: aSymbol [ ^self parse: aCollection selector: (self class ruleSelector: aSymbol) ]
  parse: aCollection selector: aSelector [
    | r |
    r := self run: aCollection selector: aSelector.
    r == fail ifFalse: [^r].
    diagnose := farthest.
    self run: aCollection selector: aSelector.
    ^self signalFailure
  ]
  run: aCollection selector: aSelector [
    | r |
    self setInput: aCollection.
    r := self perform: aSelector.
    r == fail ifFalse: [pos > limit ifTrue: [^r]. self expected: 'end of input'].
    ^fail
  ]
  position [ ^pos ]
  input [ ^input ]

  "--- échecs : position la plus lointaine et ce qui y était attendu (hors des listes imbriquées)"
  "échec en pos ; aString : ce qui était attendu (un littéral du code généré : comparé par identité),
   noté seulement au passage de diagnostic, à la position la plus lointaine du premier passage"
  expected: aString [
    pos < farthest ifTrue: [^fail].
    farthest := pos.
    pos == diagnose ifFalse: [^fail].
    expected isNil ifTrue: [expected := Array new: 8].
    1 to: nExpected do: [:k | (expected at: k) == aString ifTrue: [^fail]].
    nExpected = expected size ifTrue: [expected := expected , (Array new: nExpected)].
    nExpected := nExpected + 1.
    expected at: nExpected put: aString.
    ^fail
  ]
  failure [ ^fail ]
  lineColumnAt: p [
    | line col |
    line := 1. col := 1.
    1 to: (p - 1 min: input size) do: [:i |
      (input at: i) = (Character value: 10) ifTrue: [line := line + 1. col := 1] ifFalse: [col := col + 1]].
    ^Array with: line with: col
  ]
  describe: anElement [
    anElement isNil ifTrue: [^'end of input'].
    anElement isCharacter ifTrue: [^GrammarLiteral new setString: anElement asUtf8String; printString].
    ^anElement printString
  ]
  signalFailure [
    | p lc found msg exp |
    p := farthest max: 1.
    exp := OrderedCollection new.
    1 to: nExpected do: [:k | (exp includes: (expected at: k)) ifFalse: [exp add: (expected at: k)]].
    exp := exp asArray.
    found := p <= limit ifTrue: [input at: p] ifFalse: [nil].
    msg := WriteStream on: (String new: 64).
    text ifTrue: [lc := self lineColumnAt: p. msg nextPutAll: 'line '; print: (lc at: 1); nextPutAll: ', column '; print: (lc at: 2)]
      ifFalse: [msg nextPutAll: 'element '; print: p].
    msg nextPutAll: ': expected '.
    exp isEmpty ifTrue: [msg nextPutAll: 'something else'].
    exp do: [:e | msg nextPutAll: e] separatedBy: [msg nextPutAll: ' or '].
    msg nextPutAll: ', found '; nextPutAll: (self describe: found).
    ^GrammarError new
      setPosition: p line: (lc isNil ifTrue: [nil] ifFalse: [lc at: 1]) column: (lc isNil ifTrue: [nil] ifFalse: [lc at: 2]) expected: exp found: found;
      signal: msg contents
  ]

  "--- éléments"
  "littéral de plusieurs caractères ASCII ; d : sa description (littéral du code généré)"
  matchAscii: aString expected: d [
    | n |
    n := aString size.
    pos + n - 1 <= limit ifFalse: [^self expected: d].
    1 to: n do: [:i | (input at: pos + i - 1) == (aString at: i) ifFalse: [^self expected: d]].
    pos := pos + n.
    ^aString
  ]
  matchString: aString expected: d [
    | cs n |
    cs := aString characters. n := cs size.
    pos + n - 1 <= limit ifFalse: [^d isNil ifTrue: [self expectedLiteral: aString] ifFalse: [self expected: d]].
    1 to: n do: [:i | (input at: pos + i - 1) = (cs at: i) ifFalse: [^d isNil ifTrue: [self expectedLiteral: aString] ifFalse: [self expected: d]]].
    pos := pos + n.
    ^aString
  ]
  "seq(s) : la description de l'attente n'est calculée qu'au passage de diagnostic, à la position la plus
   lointaine (un token(…) qui échoue est fréquent) ; entrée ASCII : comparaison directe des caractères"
  matchString: aString [
    | n |
    n := aString size.
    input == source ifFalse: [
      ^self matchString: aString expected: nil].
    pos + n - 1 <= limit ifFalse: [^self expectedLiteral: aString].
    1 to: n do: [:i | (input at: pos + i - 1) = (aString at: i) ifFalse: [^self expectedLiteral: aString]].
    pos := pos + n.
    ^aString
  ]
  "échec en pos ; ce qui était attendu : anObject (élément ou chaîne), décrit seulement s'il doit être noté"
  expectedLiteral: anObject [
    pos < farthest ifTrue: [^fail].
    pos == diagnose ifFalse: [farthest := pos. ^fail].
    ^self expected: (anObject isString
      ifTrue: [GrammarLiteral new setString: anObject; printString]
      ifFalse: [self describe: anObject])
  ]
  "texte (ou sous-collection) des éléments de i à j"
  textFrom: i to: j [
    (source notNil and: [lists isNil or: [(lists at: 1) = 1]]) ifTrue: [
      source size = limit ifTrue: [^source copyFrom: i to: j].
      offsets isNil ifTrue: [self computeOffsets].
      ^source copyFrom: (offsets at: i) to: (offsets at: j + 1) - 1].
    input isString ifTrue: [^input copyFrom: i to: j].
    text ifTrue: [^String fromCharacters: (input copyFrom: i to: j)].
    ^input copyFrom: i to: j
  ]
  "texte non ASCII : indice dans source du premier octet de chaque caractère (et de la fin)"
  "un octet invalide est décodé en lui-même (point de code 128..255, un seul octet) : la longueur d'un
   caractère non ASCII est celle de son encodage seulement si les octets du texte sont cet encodage
   (défaut trouvé par la cible de fuzz grammar : les noms capturés perdaient leur première lettre)"
  computeOffsets [
    | b c enc n |
    offsets := Array new: limit + 1.
    b := 1.
    1 to: limit do: [:k |
      offsets at: k put: b.
      c := (input at: k) value.
      c < 128 ifTrue: [b := b + 1] ifFalse: [
        enc := String fromCodePoints: (Array with: c).
        n := enc size.
        ((b + n - 1 <= source size) and: [(1 to: n) allSatisfy: [:i | (source basicAt: b + i - 1) = (enc basicAt: i)]])
          ifTrue: [b := b + n] ifFalse: [b := b + 1]]].
    offsets at: limit + 1 put: b
  ]
  "{ e } : entre dans l'élément courant s'il est une collection (une chaîne : ses caractères ; pas un symbole)"
  enterList [
    | e d |
    pos > limit ifTrue: [^false].
    e := input at: pos.
    (e isArray or: [e isSymbol not and: [e isString or: [e isKindOf: SequenceableCollection]]]) ifFalse: [^false].
    "pile des listes : un Array dont la case 1 donne le sommet (partagé avec une grammaire étrangère)"
    lists isNil ifTrue: [lists := Array new: 61. lists at: 1 put: 1].
    d := lists at: 1.
    d + 6 > lists size ifTrue: [| a | a := Array new: lists size * 2. 1 to: lists size do: [:k | a at: k put: (lists at: k)]. lists := a].
    lists at: d + 1 put: input; at: d + 2 put: limit; at: d + 3 put: pos; at: d + 4 put: text; at: d + 5 put: memo; at: d + 6 put: farthest.
    lists at: 1 put: d + 6.
    "dans une liste, les échecs ne sont pas notés (position la plus lointaine hors d'atteinte)"
    farthest := SmallInteger maxVal.
    e isString ifTrue: [input := e isAscii ifTrue: [e] ifFalse: [e characters]. text := true] ifFalse: [input := e isArray ifTrue: [e] ifFalse: [e asArray]. text := false].
    pos := 1. limit := input size. memo := nil.
    ^true
  ]
  leaveList: ok [
    | d |
    d := lists at: 1.
    farthest := lists at: d. memo := lists at: d - 1. text := lists at: d - 2. pos := lists at: d - 3. limit := lists at: d - 4. input := lists at: d - 5.
    lists at: 1 put: d - 6.
    ok ifTrue: [pos := pos + 1]
  ]
  "règle récursive à gauche : croissance de la graine (Warth et al.), mémoïsée par position. Mémo : une
   table par règle récursive à gauche (slot : sa case, numérotée à la compilation, lrSlotCount) ;
   table : résultat et position de fin de chaque position de départ (Array de 2 (limit + 1) cases ;
   Dictionary position -> {résultat. fin} pour une grande entrée)"
  growLeft: bodySelector slot: slot [
    | start r table k end |
    start := pos.
    memo isNil ifTrue: [memo := Array new: self class lrSlotCount].
    table := memo at: slot.
    table isNil ifTrue: [
      table := limit <= 2048 ifTrue: [Array new: limit + 1 * 2] ifFalse: [Dictionary new].
      memo at: slot put: table].
    table isArray ifFalse: [^self growLeft: bodySelector in: table].
    k := start * 2.
    end := table at: k.
    end isNil ifFalse: [pos := end. ^table at: k - 1].
    table at: k - 1 put: fail; at: k put: start.
    end := start.
    [pos := start.
     r := self perform: bodySelector.
     r == fail ifTrue: [false] ifFalse: [pos > end]] whileTrue: [
      end := pos.
      table at: k - 1 put: r; at: k put: end].
    pos := end.
    ^table at: k - 1
  ]
  growLeft: bodySelector in: table [
    | start m r |
    start := pos.
    m := table at: start ifAbsent: [nil].
    m isNil ifFalse: [pos := m at: 2. ^m at: 1].
    m := Array with: fail with: start.
    table at: start put: m.
    [pos := start.
     r := self perform: bodySelector.
     r == fail ifTrue: [false] ifFalse: [pos > (m at: 2)]] whileTrue: [
      m := Array with: r with: pos.
      table at: start put: m].
    pos := m at: 2.
    ^m at: 1
  ]

  "--- règles prédéfinies"
  r_end [ ^pos > limit ifTrue: [nil] ifFalse: [self expected: 'end of input'] ]
  r_anything [ pos <= limit ifFalse: [^self expected: 'anything']. pos := pos + 1. ^input at: pos - 1 ]
  charSatisfying: aBlock named: aString [
    | c |
    (pos <= limit and: [(c := input at: pos) isCharacter and: [aBlock value: c]]) ifFalse: [^self expected: aString].
    pos := pos + 1.
    ^c
  ]
  r_space [ ^self charSatisfying: [:c | c isSeparator] named: 'space' ]
  "blancs (Character>>isSeparator : espace, \n, \t, \r), sans envoi par caractère"
  r_spaces [
    | c |
    [pos <= limit and: [c := input at: pos. c == $  or: [c == PegLf or: [c == PegTab or: [c == PegCr]]]]] whileTrue: [pos := pos + 1].
    ^nil
  ]
  r_letter [ ^self charSatisfying: [:c | c isLetter] named: 'letter' ]
  r_digit [ ^self charSatisfying: [:c | c isDigit] named: 'digit' ]
  r_alnum [ ^self charSatisfying: [:c | c isLetter or: [c isDigit]] named: 'letter or digit' ]
  r_upper [ ^self charSatisfying: [:c | c isUppercase] named: 'uppercase letter' ]
  r_lower [ ^self charSatisfying: [:c | c isLowercase] named: 'lowercase letter' ]
  "seq(x) : la chaîne x (ou le caractère x)"
  r_seq: x [ x isCharacter ifTrue: [^self r_exactly: x]. ^self matchString: x ]
  r_token: x [ self r_spaces. ^self r_seq: x ]
  "foreign(G, #r) : la règle r d'une autre grammaire G, à la position courante (même entrée, même
   suivi des échecs ; son mémo lui est propre)"
  r_foreign: aGrammarClass with: aSymbol [
    | g r |
    (aGrammarClass isKindOf: Class) ifFalse: [^self error: 'foreign: not a grammar class'].
    (aGrammarClass inheritsFrom: Grammar) ifFalse: [^self error: 'foreign: not a grammar class'].
    aGrammarClass ensureCompiled.
    g := aGrammarClass new.
    g setForeignState: {input. pos. limit. source. offsets. text. farthest. expected. nExpected. diagnose. lists}.
    r := g perform: (aGrammarClass ruleSelector: aSymbol).
    pos := g position.
    farthest := g farthest. expected := g expectedBuffer. nExpected := g expectedCount. offsets := g offsets.
    ^r
  ]
  setForeignState: a [
    input := a at: 1. pos := a at: 2. limit := a at: 3. source := a at: 4. offsets := a at: 5. text := a at: 6.
    farthest := a at: 7. expected := a at: 8. nExpected := a at: 9. diagnose := a at: 10. lists := a at: 11. memo := nil
  ]
  farthest [ ^farthest ]
  expectedBuffer [ ^expected ]
  expectedCount [ ^nExpected ]
  offsets [ ^offsets ]
  r_exactly: anObject [
    (pos <= limit and: [(input at: pos) = anObject]) ifFalse: [^self expectedLiteral: anObject].
    pos := pos + 1.
    ^anObject
  ]
]

"--- amorce : lit la notation à la main (même arbre que MetaGrammar, qui la remplace ensuite)"
Object subclass: GrammarBootParser [
  | cs i |
  GrammarBootParser class >> parse: aString [ ^self new setSource: aString; parseGrammar ]
  setSource: aString [ cs := aString codePoints. i := 1 ]
  fail: aString [ ^GrammarDefinitionError new position: i; signal: 'grammar syntax error at ' , i printString , ': ' , aString ]
  peek [ ^i <= cs size ifTrue: [cs at: i] ifFalse: [0] ]
  peekAt: k [ ^i + k <= cs size ifTrue: [cs at: i + k] ifFalse: [0] ]
  isSpace: c [ ^c = 32 or: [c = 9 or: [c = 10 or: [c = 13]]] ]
  isNameStart: c [ ^(c between: 97 and: 122) or: [c between: 65 and: 90] ]
  isNameChar: c [ ^(self isNameStart: c) or: [(c between: 48 and: 57) or: [c = 95]] ]
  skip [
    [(self isSpace: self peek) or: [self peek = 45 and: [(self peekAt: 1) = 45]]] whileTrue: [
      (self isSpace: self peek)
        ifTrue: [i := i + 1]
        ifFalse: [[i <= cs size and: [self peek ~= 10]] whileTrue: [i := i + 1]]]
  ]
  expect: c [ self skip. self peek = c ifFalse: [self fail: 'expected ' , (String with: (Character value: c))]. i := i + 1 ]
  name [
    | start |
    (self isNameStart: self peek) ifFalse: [self fail: 'expected a name'].
    start := i.
    [self isNameChar: self peek] whileTrue: [i := i + 1].
    ^String fromCodePoints: (cs copyFrom: start to: i - 1)
  ]
  "en-tête de règle à la position courante (après les blancs) : nom(params)? ="
  atRuleHead [
    | save ok |
    save := i.
    ok := [self skip. self name. self peek = 40 ifTrue: [self params]. self skip. self peek = 61] on: GrammarDefinitionError do: [:e | e return: false].
    i := save.
    ^ok
  ]
  parseGrammar [
    | rules |
    rules := OrderedCollection new.
    self skip.
    [i <= cs size] whileTrue: [rules add: self rule. self skip].
    ^GrammarDef rules: rules
  ]
  rule [
    | n ps |
    self skip.
    n := self name.
    ps := self peek = 40 ifTrue: [self params] ifFalse: [#()].
    self expect: 61.
    ^GrammarRule name: n params: ps body: self choice
  ]
  params [
    | ps |
    i := i + 1.
    ps := OrderedCollection new.
    self skip. ps add: self name.
    [self skip. self peek = 44] whileTrue: [i := i + 1. self skip. ps add: self name].
    self expect: 41.
    ^ps asArray
  ]
  choice [
    | alts |
    alts := OrderedCollection with: self sequence.
    [self skip. self peek = 124] whileTrue: [i := i + 1. alts add: self sequence].
    ^alts size = 1 ifTrue: [alts first] ifFalse: [GrammarChoice alternatives: alts]
  ]
  sequence [
    | items action e |
    items := OrderedCollection new.
    [(e := self item) notNil] whileTrue: [items add: e].
    self skip.
    (self peek = 45 and: [(self peekAt: 1) = 62]) ifTrue: [i := i + 2. self skip. action := self code].
    ^GrammarSeq items: items action: action
  ]
  "un élément, ou nil (fin de la séquence)"
  item [
    | c e |
    self skip.
    c := self peek.
    i > cs size ifTrue: [^nil].
    c = 126 ifTrue: [i := i + 1. ^GrammarNot on: (self item ifNil: [self fail: 'expected an item after ~'])].
    c = 38 ifTrue: [i := i + 1. ^GrammarAnd on: (self item ifNil: [self fail: 'expected an item after &'])].
    (c = 58 and: [self isNameStart: (self peekAt: 1)]) ifTrue: [i := i + 1. ^GrammarBind on: GrammarAny new name: self name].
    ((self isNameStart: c) and: [self atRuleHead]) ifTrue: [^nil].
    e := self suffixed.
    e isNil ifTrue: [^nil].
    (self peek = 58 and: [self isNameStart: (self peekAt: 1)]) ifTrue: [i := i + 1. ^GrammarBind on: e name: self name].
    ^e
  ]
  suffixed [
    | p c |
    p := self primary.
    p isNil ifTrue: [^nil].
    c := self peek.
    c = 42 ifTrue: [i := i + 1. ^GrammarRepeat on: p min: 0].
    c = 43 ifTrue: [i := i + 1. ^GrammarRepeat on: p min: 1].
    (c = 63 and: [(self peekAt: 1) ~= 91]) ifTrue: [i := i + 1. ^GrammarOptional on: p].
    ^p
  ]
  primary [
    | c e n |
    c := self peek.
    c = 40 ifTrue: [i := i + 1. e := self choice. self expect: 41. ^e].
    c = 123 ifTrue: [i := i + 1. e := self choice. self expect: 125. ^GrammarList on: e].
    c = 60 ifTrue: [i := i + 1. e := self choice. self expect: 62. ^GrammarCapture on: e].
    (c = 63 and: [(self peekAt: 1) = 91]) ifTrue: [i := i + 1. ^GrammarPredicate code: self code].
    (c = 33 and: [(self peekAt: 1) = 91]) ifTrue: [i := i + 1. ^GrammarAction code: self code].
    c = 34 ifTrue: [^GrammarLiteral on: self string].
    c = 91 ifTrue: [^self charClass].
    c = 36 ifTrue: [i + 1 <= cs size ifFalse: [self fail: 'expected a character after $']. i := i + 2. ^GrammarLiteral char: (Character value: (cs at: i - 1))].
    c = 46 ifTrue: [i := i + 1. ^GrammarAny new].
    c = 35 ifTrue: [
      i := i + 1.
      self peek = 34 ifTrue: [^GrammarEqual on: self string asSymbol].
      ^GrammarEqual on: self name asSymbol].
    ((c between: 48 and: 57) or: [c = 45 and: [(self peekAt: 1) between: 48 and: 57]]) ifTrue: [^GrammarEqual on: self number].
    c = 94 ifTrue: [i := i + 1. ^GrammarCall name: self name args: #() super: true].
    (self isNameStart: c) ifTrue: [
      n := self name.
      ^GrammarCall name: n args: (self peek = 40 ifTrue: [self args] ifFalse: [#()]) super: false].
    ^nil
  ]
  number [
    | neg v |
    neg := self peek = 45.
    neg ifTrue: [i := i + 1].
    v := 0.
    [self peek between: 48 and: 57] whileTrue: [v := v * 10 + (self peek - 48). i := i + 1].
    ^neg ifTrue: [v negated] ifFalse: [v]
  ]
  "caractère d'une chaîne ou d'une classe après \ (n t r, sinon le caractère lui-même)"
  escaped [
    | c |
    i > cs size ifTrue: [self fail: 'unterminated escape'].
    c := cs at: i. i := i + 1.
    c = 110 ifTrue: [^10]. c = 116 ifTrue: [^9]. c = 114 ifTrue: [^13].
    ^c
  ]
  string [
    | r c |
    i := i + 1.
    r := OrderedCollection new.
    [c := self peek. i <= cs size and: [c ~= 34]] whileTrue: [
      i := i + 1.
      c = 92 ifTrue: [r add: self escaped] ifFalse: [r add: c]].
    i > cs size ifTrue: [self fail: 'unterminated string'].
    i := i + 1.
    ^String fromCodePoints: r asArray
  ]
  classChar [
    | c |
    c := cs at: i. i := i + 1.
    c = 92 ifTrue: [^self escaped].
    ^c
  ]
  charClass [
    | neg ranges lo hi |
    i := i + 1.
    neg := self peek = 94.
    neg ifTrue: [i := i + 1].
    ranges := OrderedCollection new.
    [i <= cs size and: [self peek ~= 93]] whileTrue: [
      lo := self classChar.
      hi := lo.
      (self peek = 45 and: [i + 1 <= cs size and: [(self peekAt: 1) ~= 93]]) ifTrue: [i := i + 1. hi := self classChar].
      ranges add: lo; add: hi].
    i > cs size ifTrue: [self fail: 'unterminated character class'].
    i := i + 1.
    ^GrammarClass ranges: ranges negated: neg
  ]
  "[code] : texte entre les crochets"
  code [
    | e s |
    self peek = 91 ifFalse: [self fail: 'expected ['].
    e := GrammarCode closingOf: cs at: i.
    e = 0 ifTrue: [self fail: 'unterminated code'].
    s := String fromCodePoints: (cs copyFrom: i + 1 to: e - 1).
    i := e + 1.
    ^s
  ]
  args [
    | as |
    i := i + 1.
    as := OrderedCollection new.
    self skip. as add: self arg.
    [self skip. self peek = 44] whileTrue: [i := i + 1. self skip. as add: self arg].
    self expect: 41.
    ^as asArray
  ]
  arg [
    | c |
    c := self peek.
    c = 34 ifTrue: [^GrammarArg kind: #string value: self string].
    c = 36 ifTrue: [i + 1 <= cs size ifFalse: [self fail: 'expected a character after $']. i := i + 2. ^GrammarArg kind: #char value: (Character value: (cs at: i - 1))].
    ((c between: 48 and: 57) or: [c = 45 and: [(self peekAt: 1) between: 48 and: 57]]) ifTrue: [^GrammarArg kind: #number value: self number].
    c = 35 ifTrue: [i := i + 1. ^GrammarArg kind: #symbol value: (self peek = 34 ifTrue: [self string asSymbol] ifFalse: [self name asSymbol])].
    c = 91 ifTrue: [^GrammarArg kind: #code value: self code].
    ^GrammarArg kind: #name value: self name
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Class CompiledMethod Dictionary Error IdentityDictionary MetaGrammar Object
  OrderedCollection SequenceableCollection Set SmallInteger Smalltalk String Symbol WriteStream"
