"Les types comme valeurs, étape 8 (#245) : fournisseurs de types et synthèse guidée par les types.

 Fournisseurs (l'idée de F#) : un exemple de données donne un type, déclaré en protocole nommé dans
 l'environnement standard (celui du Workspace et des décodeurs), donc utilisable tout de suite :

   TypeProvider declare: 'Ville' csv: 'nom,habitants,cotiere
Brest,139000,true
Lyon,522000,false'.                                   → { nom -> String; habitants -> Integer; cotiere -> Boolean }
   villes := 'Ville' asType fromCsv: texte.          le vérificateur connaît le type : villes first nom
   TypeProvider declare: 'Commande' json: unExempleJson.   un objet, ou un tableau d'objets
   TypeProvider declare: 'Client' sql: 'CREATE TABLE client (id INTEGER PRIMARY KEY, nom TEXT NOT NULL, note REAL)'.

 Sans declare: (typeOfCsv:, typeOfJson:, typeOfSql:), le type rendu n'est pas nommé. Inférence :
 une colonne ou une valeur dont toutes les cases sont des entiers est Integer, des nombres
 Float | Integer, true/false Boolean, sinon String ; une case vide (ou null, ou une clé absente d'un
 des objets d'un tableau) ajoute | nil. Un nom de colonne qui n'est pas un identificateur devient
 un (lettres et chiffres, le reste en _) : csvRows:as: relit le CSV avec ces noms. Les textes
 viennent d'ailleurs : bornés (100 000 cases, profondeur 32), rien n'est évalué.

 Synthèse : le type sert de spécification. TypeSynthesis cherche les compositions de méthodes
 unaires existantes dont les signatures déclarées mènent du type de départ au type d'arrivée
 (une ou deux méthodes), vérifie chaque candidat par le vérificateur (méthode écrite avec ses
 <arg:> et <returns:>) puis le teste par les générateurs (étape 2) sur des valeurs du type de départ,
 et par les exemples donnés :

   (TypeSynthesis from: 'String' to: 'Integer') examples: {'abc' -> 3}; candidates
     → candidats vérifiés et testés, du plus court au plus long : #(#size) …

 Les sélecteurs qui écrivent, affichent, arrêtent ou évaluent (TypeSynthesis forbiddenWords) ne sont
 jamais essayés : seuls des calculs tournent sur les valeurs générées."

Object subclass: TypeProvider [
  TypeProvider class >> maxCells [ ^100000 ]
  "--- déclaration d'un protocole nommé dans l'environnement standard ; rend son type"
  TypeProvider class >> declare: aName type: aProtocolText [
    TypeEnvironment standard declareProtocol: aName params: #() type: aProtocolText.
    ^aName asType
  ]
  TypeProvider class >> declare: aName csv: aString [ ^self declare: aName type: (self protocolTextOfCsv: aString) ]
  TypeProvider class >> declare: aName sql: aString [ ^self declare: aName type: (self protocolTextOfSql: aString) ]
  "exemple JSON : un objet, ou un tableau d'objets (le nom désigne alors l'élément)"
  TypeProvider class >> declare: aName json: aString [
    | d rec |
    d := self describeJson: (Json parse: aString) depth: 0.
    ((self recordOf: d) isNil and: [d includesKey: #array]) ifTrue: [d := d at: #array].
    rec := self recordOf: d.
    (rec isNil or: [(rec keys allSatisfy: [:k | (self fieldNameOf: k) = k]) not])
      ifTrue: [^TypeSyntaxError new signal: 'json : un objet (ou un tableau d''objets) aux clés identificateurs attendu'].
    ^self declare: aName type: (self protocolText: ((rec keys asSortedCollection: [:x :y | x <= y]) collect: [:k | k -> (self textOf: (rec at: k))]))
  ]
  TypeProvider class >> typeOfCsv: aString [ ^(self protocolTextOfCsv: aString) asType ]
  TypeProvider class >> typeOfSql: aString [ ^(self protocolTextOfSql: aString) asType ]
  TypeProvider class >> typeOfJson: aString [ ^(self textOf: (self describeJson: (Json parse: aString) depth: 0)) asType ]
  "--- CSV"
  "nom de champ tiré d'un en-tête : un identificateur (première lettre en minuscule)"
  TypeProvider class >> fieldNameOf: aString [
    | w s |
    w := WriteStream on: (String new: aString size).
    aString trimSeparators do: [:c | w nextPut: ((c isLetter or: [c isDigit]) ifTrue: [c] ifFalse: [$_])].
    s := w contents.
    (s isEmpty or: [s first isLetter not]) ifTrue: [s := 'f' , s].
    ^(String with: s first asLowercase) , (s copyFrom: 2 to: s size)
  ]
  TypeProvider class >> protocolTextOfCsv: aString [
    | rows header names kinds |
    rows := Csv parse: aString.
    rows isEmpty ifTrue: [^CsvError signal: 'csv : en-tête attendu'].
    header := rows first.
    names := header collect: [:h | self fieldNameOf: h].
    names asSet size = names size ifFalse: [^CsvError signal: 'csv : deux colonnes du même nom'].
    kinds := names collect: [:n | Set new].
    (rows copyFrom: 2 to: rows size) do: [:r |
      r size = header size ifFalse: [^CsvError signal: 'csv : ligne de ' , r size printString , ' cases au lieu de ' , header size printString].
      r doWithIndex: [:cell :j | (kinds at: j) add: (self kindOfText: cell)]].
    ^self protocolText: ((1 to: names size) collect: [:j | (names at: j) -> (self atomsText: (kinds at: j))])
  ]
  "les lignes d'un CSV, décodées par aType, en-tête réécrit par fieldNameOf:"
  TypeProvider class >> csvRows: aString as: aType [
    | rows w |
    rows := Csv parse: aString.
    rows isEmpty ifTrue: [^#()].
    w := WriteStream on: (String new: aString size).
    rows first doWithIndex: [:h :j | j > 1 ifTrue: [w nextPut: $,]. w nextPutAll: (self fieldNameOf: h)].
    w nextPut: Character lf.
    (rows copyFrom: 2 to: rows size) do: [:r |
      r doWithIndex: [:cell :j | j > 1 ifTrue: [w nextPut: $,]. w nextPutAll: (self csvCell: cell)].
      w nextPut: Character lf].
    ^(TyType coerce: aType) fromCsv: w contents
  ]
  TypeProvider class >> csvCell: s [
    | w |
    ((s includes: $,) or: [(s includes: $") or: [(s includes: Character lf) or: [s includes: Character cr]]]) ifFalse: [^s].
    w := WriteStream on: (String new: s size + 2).
    w nextPut: $".
    s do: [:c | c = $" ifTrue: [w nextPut: $"]. w nextPut: c].
    w nextPut: $".
    ^w contents
  ]
  "genre d'une case : #nil #Integer #Float #Boolean #String"
  TypeProvider class >> kindOfText: aString [
    | s |
    s := aString trimSeparators.
    s isEmpty ifTrue: [^#nil].
    (s = 'true' or: [s = 'false']) ifTrue: [^#Boolean].
    ^(TypeConversion numberIn: s)
      ifNil: [#String]
      ifNotNil: [:n | n isInteger ifTrue: [#Integer] ifFalse: [#Float]]
  ]
  "texte d'un ensemble de genres : Integer, Float | Integer, Boolean | nil, String…"
  TypeProvider class >> atomsText: kinds [
    | k t |
    k := kinds reject: [:x | x == #nil].
    t := k isEmpty
      ifTrue: ['String']
      ifFalse: [
        (k allSatisfy: [:x | x == #Integer]) ifTrue: ['Integer'] ifFalse: [
          (k allSatisfy: [:x | x == #Float]) ifTrue: ['Float'] ifFalse: [
          (k allSatisfy: [:x | x == #Integer or: [x == #Float]]) ifTrue: ['Float | Integer'] ifFalse: [
            (k allSatisfy: [:x | x == #Boolean]) ifTrue: ['Boolean'] ifFalse: ['String']]]]].
    ^(kinds includes: #nil) ifTrue: [t , ' | nil'] ifFalse: [t]
  ]
  TypeProvider class >> protocolText: fieldAssocs [
    ^'{ ' , (fieldAssocs inject: '' into: [:a :f | (a isEmpty ifTrue: [''] ifFalse: [a , '; ']) , f key , ' -> ' , f value]) , ' }'
  ]
  "--- SQL : la première instruction CREATE TABLE ; une colonne NOT NULL ou PRIMARY KEY n'admet pas nil"
  TypeProvider class >> protocolTextOfSql: aString [
    | s open close defs fields |
    aString isString ifFalse: [^TypeSyntaxError new signal: 'sql : texte attendu'].
    aString size > 1000000 ifTrue: [^TypeSyntaxError new signal: 'sql : texte trop grand'].
    s := aString.
    open := s indexOf: $(.
    close := self closingOf: s from: open.
    (open = 0 or: [close isNil or: [((s copyFrom: 1 to: open - 1) asUppercase includesSubstring: 'CREATE TABLE') not]])
      ifTrue: [^TypeSyntaxError new signal: 'sql : CREATE TABLE nom ( … ) attendu'].
    defs := self splitTopLevel: (s copyFrom: open + 1 to: close - 1).
    fields := OrderedCollection new.
    defs do: [:d | | words name type upper |
      words := d substrings.
      words isEmpty ifFalse: [
        upper := words first asUppercase.
        (#('PRIMARY' 'FOREIGN' 'UNIQUE' 'CONSTRAINT' 'CHECK' 'KEY' 'INDEX') includes: upper) ifFalse: [
          name := self fieldNameOf: (self unquoted: words first).
          type := words size > 1 ifTrue: [self sqlType: (words at: 2)] ifFalse: ['String'].
          ((d asUppercase includesSubstring: 'NOT NULL') or: [d asUppercase includesSubstring: 'PRIMARY KEY']) ifFalse: [type := type , ' | nil'].
          fields add: name -> type]]].
    fields isEmpty ifTrue: [^TypeSyntaxError new signal: 'sql : aucune colonne'].
    ^self protocolText: fields
  ]
  TypeProvider class >> unquoted: aWord [
    | w |
    w := WriteStream on: (String new: aWord size).
    aWord do: [:c | ((c = $") or: [c = $` or: [c = $[ or: [c = $]]]]) ifFalse: [w nextPut: c]].
    ^w contents
  ]
  TypeProvider class >> sqlType: aWord [
    | w |
    w := ((aWord indexOf: $() = 0 ifTrue: [aWord] ifFalse: [aWord copyFrom: 1 to: (aWord indexOf: $() - 1]) asUppercase.
    ((w includesSubstring: 'INT') or: [w = 'SERIAL' or: [w = 'BIGSERIAL']]) ifTrue: [^'Integer'].
    (#('REAL' 'FLOAT' 'DOUBLE' 'NUMERIC' 'DECIMAL') anySatisfy: [:k | w startsWith: k]) ifTrue: [^'Float | Integer'].
    (w startsWith: 'BOOL') ifTrue: [^'Boolean'].
    ^'String'
  ]
  "parenthèse fermante qui correspond à celle de rang i (nil : aucune)"
  TypeProvider class >> closingOf: s from: i [
    | depth q |
    i = 0 ifTrue: [^nil].
    depth := 0. q := nil.
    i to: s size do: [:k | | c |
      c := s at: k.
      q isNil
        ifTrue: [
          (c = $' or: [c = $"]) ifTrue: [q := c] ifFalse: [
            c = $( ifTrue: [depth := depth + 1].
            c = $) ifTrue: [depth := depth - 1. depth = 0 ifTrue: [^k]]]]
        ifFalse: [c = q ifTrue: [q := nil]]].
    ^nil
  ]
  TypeProvider class >> splitTopLevel: s [
    | r start depth |
    r := OrderedCollection new. start := 1. depth := 0.
    1 to: s size do: [:k | | c |
      c := s at: k.
      c = $( ifTrue: [depth := depth + 1].
      c = $) ifTrue: [depth := depth - 1].
      (c = $, and: [depth = 0]) ifTrue: [r add: (s copyFrom: start to: k - 1). start := k + 1]].
    r add: (s copyFrom: start to: s size).
    ^r
  ]
  "--- JSON : description d'une valeur (genres, objet, tableau), fusionnée entre les éléments"
  "une description : Dictionary #atoms -> Set (#Integer #Float #Boolean #String #nil #any),
   #record -> Dictionary (clé -> description), #array -> description"
  TypeProvider class >> describeJson: v depth: d [
    | r |
    d > 32 ifTrue: [^TypeSyntaxError new signal: 'json : trop profond'].
    r := Dictionary new.
    r at: #atoms put: Set new.
    v isNil ifTrue: [(r at: #atoms) add: #nil. ^r].
    (v == true or: [v == false]) ifTrue: [(r at: #atoms) add: #Boolean. ^r].
    v isString ifTrue: [(r at: #atoms) add: #String. ^r].
    v isInteger ifTrue: [(r at: #atoms) add: #Integer. ^r].
    v isNumber ifTrue: [(r at: #atoms) add: #Float. ^r].
    (v isKindOf: Dictionary) ifTrue: [| rec |
      rec := Dictionary new.
      v keysAndValuesDo: [:k :x | rec at: k asString put: (self describeJson: x depth: d + 1)].
      r at: #record put: rec.
      ^r].
    (v isKindOf: SequenceableCollection) ifTrue: [| e |
      e := nil.
      v do: [:x | | dx | dx := self describeJson: x depth: d + 1. e := e isNil ifTrue: [dx] ifFalse: [self merge: e with: dx]].
      "un tableau vide n'apprend rien de ses éléments : une description vide (any si rien d'autre)"
      r at: #array put: (e ifNil: [| none | none := Dictionary new. none at: #atoms put: Set new. none]).
      ^r].
    (r at: #atoms) add: #any.
    ^r
  ]
  TypeProvider class >> merge: a with: b [
    | r |
    r := Dictionary new.
    r at: #atoms put: ((a at: #atoms) copy addAll: (b at: #atoms); yourself).
    ((a includesKey: #record) or: [b includesKey: #record]) ifTrue: [| ra rb rec |
      ra := a at: #record ifAbsent: [nil]. rb := b at: #record ifAbsent: [nil].
      (ra isNil or: [rb isNil])
        ifTrue: [rec := (ra ifNil: [rb]) copy. (r at: #atoms) add: #nil]
        ifFalse: [
          rec := Dictionary new.
          (ra keys asSet addAll: rb keys; yourself) do: [:k | | x y |
            x := ra at: k ifAbsent: [nil]. y := rb at: k ifAbsent: [nil].
            rec at: k put: ((x notNil and: [y notNil])
              ifTrue: [self merge: x with: y]
              ifFalse: [self withNil: (x ifNil: [y])])]].
      r at: #record put: rec].
    ((a includesKey: #array) or: [b includesKey: #array]) ifTrue: [| xa xb |
      xa := a at: #array ifAbsent: [nil]. xb := b at: #array ifAbsent: [nil].
      r at: #array put: ((xa notNil and: [xb notNil]) ifTrue: [self merge: xa with: xb] ifFalse: [xa ifNil: [xb]])].
    ^r
  ]
  TypeProvider class >> withNil: d [ | r | r := d copy. r at: #atoms put: ((d at: #atoms) copy add: #nil; yourself). ^r ]
  TypeProvider class >> recordOf: d [ ^(d isKindOf: Dictionary) ifTrue: [d at: #record ifAbsent: [nil]] ifFalse: [nil] ]
  "texte du type d'une description"
  TypeProvider class >> textOf: d [
    | parts atoms rec ok |
    parts := OrderedCollection new.
    atoms := (d at: #atoms) copy.
    (atoms includes: #any) ifTrue: [^'any'].
    rec := d at: #record ifAbsent: [nil].
    rec isNil ifFalse: [
      ok := rec keys allSatisfy: [:k | (self fieldNameOf: k) = k].
      parts add: (ok
        ifTrue: [self protocolText: ((rec keys asSortedCollection: [:x :y | x <= y]) collect: [:k | k -> (self textOf: (rec at: k))])]
        ifFalse: ['Dictionary<String, any>'])].
    (d includesKey: #array) ifTrue: [parts add: 'Array<' , (self textOf: (d at: #array)) , '>'].
    (atoms reject: [:x | x == #nil]) isEmpty ifFalse: [parts add: (self atomsText: (atoms reject: [:x | x == #nil]))].
    parts isEmpty ifTrue: [^(atoms includes: #nil) ifTrue: ['nil'] ifFalse: ['any']].
    ^(parts inject: '' into: [:a :p | a isEmpty ifTrue: [p] ifFalse: [a , ' | ' , p]]) , ((atoms includes: #nil) ifTrue: [' | nil'] ifFalse: [''])
  ]
]

"un candidat de la synthèse : la suite de sélecteurs, son texte et sa vérification"
Object subclass: TypeSynthesisCandidate [
  | selectors |
  TypeSynthesisCandidate class >> selectors: anArray [ ^self new setSelectors: anArray ]
  setSelectors: anArray [ selectors := anArray ]
  selectors [ ^selectors ]
  size [ ^selectors size ]
  "l'expression, pour un argument nommé x"
  expressionFor: x [ ^selectors inject: x into: [:a :s | a , ' ' , s] ]
  valueFor: v [ ^selectors inject: v into: [:a :s | a perform: s] ]
  printOn: aStream [ aStream nextPutAll: (self expressionFor: 'x') ]
]

Object subclass: TypeSynthesis [
  | from to examples maxDepth trials env |
  TypeSynthesis class >> from: aSource to: aTarget [ ^self new setFrom: (TyType coerce: aSource) to: (TyType coerce: aTarget) ]
  TypeSynthesis class >> forbiddenWords [
    ^#('remove' 'delete' 'write' 'print' 'display' 'show' 'halt' 'inspect' 'open' 'run' 'exec' 'signal' 'error'
       'become' 'perform' 'terminate' 'resume' 'wait' 'save' 'install' 'compile' 'evaluate' 'file' 'socket' 'spawn'
       'fork' 'kill' 'quit' 'exit' 'reset' 'clear' 'flush' 'close' 'start' 'stop' 'release' 'free' 'yield' 'debug'
       'browse' 'edit' 'notify' 'changed' 'update' 'register' 'next' 'value' 'abort' 'commit' 'freeze' 'shuffle'
       'random' 'atRandom' 'add' 'put' 'set' 'grow' 'sort' 'reverseInPlace' 'initialize' 'post' 'deploy' 'load')
  ]
  setFrom: s to: t [ from := s. to := t. examples := #(). maxDepth := 1. trials := 30. env := TypeEnvironment standard ]
  examples: someAssociations [ examples := someAssociations asArray ]
  maxDepth: n [ maxDepth := n min: 2 ]
  trials: n [ trials := n ]
  "classe vivante d'un type (nil : pas une classe)"
  classOf: t [ ^(t isRef and: [t isRefined not]) ifTrue: [TypeEnvironment live liveClassNamed: t name] ifFalse: [nil] ]
  isAllowed: sel [
    | s |
    s := sel asString.
    sel numArgs = 0 ifFalse: [^false].
    ^(TypeSynthesis forbiddenWords anySatisfy: [:w | s includesSubstring: w]) not
  ]
  "les sélecteurs unaires permis d'une classe et de ses superclasses"
  unarySelectorsOf: aClass [
    | r c |
    r := Set new. c := aClass.
    [c isNil] whileFalse: [c selectors do: [:s | (self isAllowed: s) ifTrue: [r add: s]]. c := c superclass].
    ^(r asSortedCollection: [:a :b | a <= b]) asArray
  ]
  "#(sélecteur type du résultat) des méthodes unaires déclarées de t dont le résultat est connu"
  stepsFrom: t [
    | c ref |
    c := self classOf: t.
    c isNil ifTrue: [^#()].
    ref := TyRef name: c name asString args: t typeArguments.
    ^((self unarySelectorsOf: c) collect: [:s | | sig |
      sig := [env sigFor: s onClass: ref] on: Error do: [:e | e return: nil].
      (sig isNil or: [sig result isAny or: [sig result isUnknown]]) ifTrue: [nil] ifFalse: [{s. sig result}]])
        reject: [:x | x isNil]
  ]
  "les compositions dont les types mènent de from à to"
  typedCompositions [
    | r first |
    r := OrderedCollection new.
    first := self stepsFrom: from.
    first do: [:st | (env isAssignable: (st at: 2) to: to) ifTrue: [r add: {st at: 1}]].
    maxDepth >= 2 ifTrue: [| byType |
      byType := Dictionary new.
      first do: [:st | | k | k := (st at: 2) printString. (byType at: k ifAbsentPut: [{st at: 2. OrderedCollection new}]) last add: (st at: 1)].
      byType do: [:entry |
        (self stepsFrom: entry first) do: [:st2 |
          (env isAssignable: (st2 at: 2) to: to) ifTrue: [entry last do: [:s1 | r add: {s1. st2 at: 1}]]]]].
    ^r
  ]
  "le vérificateur accepte-t-il la composition écrite en méthode typée ?"
  checks: aCandidate [
    | src |
    src := 'synthesized: x <arg: #x type: ' , from printString quotedLiteral , '> <returns: ' , to printString quotedLiteral , '> ^' , (aCandidate expressionFor: 'x').
    ^([TypeChecker checkMethod: src in: Object] on: Error do: [:e | e return: #(#erreur)]) isEmpty
  ]
  "les valeurs générées du type de départ et les exemples donnent-ils des résultats du type d'arrivée ?"
  passes: aCandidate [
    examples do: [:ex | | v |
      v := [aCandidate valueFor: ex key] on: Error do: [:e | e return: e].
      v = ex value ifFalse: [^false]].
    ^[((Arbitrary for: from) sample: trials) allSatisfy: [:x | to includes: (aCandidate valueFor: x)]]
      on: Error do: [:e | e return: false]
  ]
  "les candidats vérifiés et testés, les plus courts d'abord"
  candidates [
    | r |
    r := (self typedCompositions collect: [:sels | TypeSynthesisCandidate selectors: sels])
      select: [:c | (self checks: c) and: [self passes: c]].
    ^(r asSortedCollection: [:a :b | a size < b size or: [a size = b size and: [a printString <= b printString]]]) asArray
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Arbitrary Array Character Csv CsvError Dictionary Error Json Object OrderedCollection SequenceableCollection Set
  String TyRef TyType TypeChecker TypeConversion TypeEnvironment TypeSyntaxError WriteStream"
