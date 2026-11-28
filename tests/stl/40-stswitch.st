"Compilateur en Smalltalk, étape 6 : branchement (Compiler useSmalltalk:). Les primitives de
 compilation du runtime échouent et leur repli appelle le compilateur Smalltalk : compile:,
 Compiler evaluate:, chargement (Smalltalk loadSource:), modèles (primParse:, primParseMethod:,
 primCheck:), changesets (primParseCommands:) ; mêmes résultats qu'avec le runtime. Un monde
 compile avec le runtime ; s'il choisit le compilateur Smalltalk, sa limite des sources tient,
 et un monde scellé ne peut pas changer de compilateur."
Object subclass: SwCell [ | a | a [ ^a ] ]

Eval [
  | both src w r |
  "chaque appel avec les deux compilateurs : mêmes résultats"
  both := [:block | | l s |
    Compiler useSmalltalk: false. l := block value.
    Compiler useSmalltalk: true. s := block value.
    Compiler useSmalltalk: false.
    l = s ifFalse: [Transcript showCr: 'DIFFÉRENCE ' , l printString , ' / ' , s printString].
    s].
  Compiler useSmalltalk: false.
  {Compiler usesSmalltalk. Compiler useSmalltalk: true. Compiler usesSmalltalk. Compiler useSmalltalk: false} printNl.
  "méthodes"
  (both value: [(SwCell compile: 'twice [ ^a isNil ifTrue: [0] ifFalse: [a * 2] ]') printString]) printNl.
  (both value: [[SwCell compile: 'bad [ ^zork ]'] on: CompileError do: [:e | {e line. e messageText}]]) printNl.
  (both value: [[SwCell compile: 'bad2 [ ^(1 ]'] on: CompileError do: [:e | {e line. e messageText}]]) printNl.
  (both value: [SwCell new twice]) printNl.
  "do-its"
  (both value: [Compiler evaluate: '| t | t := 6. t * 7']) printNl.
  (both value: [Compiler evaluate: 'a := 5. a + 1' for: SwCell new]) printNl.
  (both value: [[Compiler evaluate: '1 +'] on: CompileError do: [:e | e messageText]]) printNl.
  "chargement d'un texte (classes GNU, Eval, erreurs capturées)"
  src := 'Object subclass: SwLoaded [ | x | K := 3 * 4. x [ ^x ] x: v [ x := v ] SwLoaded class >> k [ ^K ] ]
SwLoaded extend [ double [ ^x * 2 ] ]
Eval [ Smalltalk at: #SwResult put: (SwLoaded new x: SwLoaded k; double) ]'.
  (both value: [Smalltalk loadSource: src]) printNl.
  (Smalltalk at: #SwResult) printNl.
  (both value: [Smalltalk loadSource: 'Zork extend [ m [ ] ]. Object subclass: SwBad [ m [ ^q ] ]. Eval [ 1 + ]']) printNl.
  "modèles et changesets"
  (both value: [ModelEnvironment primParse: 'Object subclass: Q [ | a | V := 1. foo [ ^a ] Q class >> bar [ ] ] Q extend [ baz: x [ ^x ] ] Eval [ 1 ] 3 + 4']) printNl.
  (both value: [ModelEnvironment primParse: 'Object subclass: [ ]']) printNl.
  (both value: [ModelEnvironment primParseMethod: 'foo: a ^a + 1']) printNl.
  (both value: [ModelClassMirror primCheck: 'foo [ ^a + Zork + q ]' ivars: #('a') classVars: #() globals: #()]) printNl.
  (both value: [ModelClassMirror primCheck: 'foo [ ^a + Zork ]' ivars: #('a') classVars: #() globals: #()]) printNl.
  (both value: [Changes primParseCommands: 'Eval [ Changes defineClass: ''Foo'' superclass: ''Object'' instVarNames: #(''a'') classVars: {''N'' -> ''0''} ] Eval [ Changes removeClass: ''Foo'' ]']) printNl.
  (both value: [Changes primParseCommands: 'Eval [ Changes removeClass: Foo ]']) printNl.
  "--- conteneurs : un monde est une copie de l'hôte (VM à part) : il garde son choix de compilateur"
  Compiler useSmalltalk: true.
  w := World new: 16777216.
  (w evaluate: 'Compiler usesSmalltalk') printNl.
  (w evaluate: 'Compiler useSmalltalk: true. Compiler usesSmalltalk') printNl.
  (w evaluate: 'Compiler evaluate: ''3 + 4''') printNl.
  "la limite des sources porte sur les demandes, pas sur les compilations faites dans le monde"
  w sourceLimit: 200.
  r := [w evaluate: '(Compiler evaluate: (String new: 3000 withAll: $1)) printString size'] on: WorldError do: [:e | e messageText].
  r printNl.
  w sourceLimit: 0.
  "monde scellé : pas de changement de compilateur, pas de compilation"
  w resetFrom: nil.
  w sealed: true.
  (w evaluate: 'Compiler useSmalltalk: true. Compiler usesSmalltalk') printNl.
  ([w evaluate: 'Object compile: ''evil [ ^1 ]'''] on: WorldError do: [:e | #refuse]) printNl.
  Compiler useSmalltalk: false.
  'fin' printNl
]
