"Pipes. Forme recommandée : `valeur ==> message ==> message` (opérateur du parser, priorité la plus
 faible : chaque message est envoyé à la valeur de tout ce qui précède) avec les étapes en messages
 ordinaires, comprises par toute valeur : grep: grep:ignoringCase: grepFixed: where: each: sortBy:
 first: last: count text exec: writeTo: appendTo: (mêmes règles que les étapes de Pipe ci-dessous) :
   cat file: 'app.log' ==> grep: 'error' ==> count
   ls ==> where: [:f | f size > 1000] ==> sortBy: #size ==> last: 5
   run stream: 'tail -f x.log' ==> exec: 'grep foo' ==> first: 10
 Forme d'origine, toujours valable : `valeur | étape | étape`. Chaque étape reçoit la valeur précédente en entier :
 - un symbole : message unaire envoyé à la valeur (ls | #size) ;
 - un bloc à un argument (ls | [:l | l first: 2]) ;
 - un Pipe prêt à l'emploi (ls | (Pipe grep: 'txt') | Pipe count).
 Pour les étapes de Pipe, un String est vu comme la liste de ses lignes et les listes sont reconverties
 en texte (une ligne par élément) lorsque l'entrée était un String."

String extend [
  "par la recherche du noyau (primitive) ; une chaîne vide est dans toute chaîne"
  includesSubstring: s [
    s isEmpty ifTrue: [^true].
    ^(self indexOfSubstring: s) > 0
  ]
  joinLines: aCollection [
    | s |
    s := WriteStream on: (String new: aCollection size * 32).
    aCollection do: [:e | s nextPutAll: e displayString; nextPut: (Character value: 10)].
    ^s contents
  ]
]

Object extend [
  | stage [ ^stage applyTo: self ]
  applyTo: x [ ^self value: x ]
]
Boolean extend [
  "disjonction si l'argument est un booléen, sinon étape de pipe"
  | other [ ^other isBoolean ifTrue: [self or: [other]] ifFalse: [other applyTo: self] ]
]
Symbol extend [ applyTo: x [ ^x perform: self ] ]

"étapes de pipe en messages ordinaires (x ==> grep: 'a') : délèguent aux étapes de Pipe"
Object extend [
  grep: pattern [ ^self | (Pipe grep: pattern) ]
  grep: pattern ignoringCase: aBoolean [ ^self | (Pipe grep: pattern ignoringCase: aBoolean) ]
  grepFixed: aString [ ^self | (Pipe grepFixed: aString) ]
  where: aBlock [ ^self | (Pipe where: aBlock) ]
  each: aBlock [ ^self | (Pipe each: aBlock) ]
  sortBy: aBlock [ ^self | (Pipe sortBy: aBlock) ]
  first: n [ ^self | (Pipe first: n) ]
  last: n [ ^self | (Pipe last: n) ]
  count [ ^self | Pipe count ]
  text [ ^self | Pipe text ]
  exec: commandLine [ ^self | (Pipe exec: commandLine) ]
  writeTo: aPath [ ^self | (Pipe writeTo: aPath) ]
  appendTo: aPath [ ^self | (Pipe appendTo: aPath) ]
]
BlockClosure extend [ applyTo: x [ ^self value: x ] ]

Object subclass: Pipe [
  | block |
  Pipe class >> block: aBlock [ ^self basicNew setBlock: aBlock ]
  setBlock: aBlock [ block := aBlock ]
  applyTo: x [ ^block value: x asPipeInput ]

  "applique f à la liste d'éléments de x ; si x est du texte, rend du texte"
  Pipe class >> over: aBlock [
    ^self block: [:x |
      x isString
        ifTrue: [(String new: 0) joinLines: (aBlock value: x splitLines)]
        ifFalse: [aBlock value: x]]
  ]
  Pipe class >> where: aBlock [ ^self over: [:c | c select: aBlock] ]
  Pipe class >> each: aBlock [ ^self over: [:c | c collect: aBlock] ]
  Pipe class >> grep: pattern [ ^self grep: pattern ignoringCase: false ]
  Pipe class >> grep: pattern ignoringCase: ic [
    | rx |
    rx := Regex on: pattern ignoreCase: ic.
    ^self over: [:c | c select: [:e | rx matches: e displayString]]
  ]
  Pipe class >> grepFixed: pattern [ ^self over: [:c | c select: [:e | e displayString includesSubstring: pattern]] ]
  Pipe class >> sortBy: aBlock [ ^self over: [:c | c asArray sort: [:a :b | (aBlock value: a) <= (aBlock value: b)]; yourself] ]
  Pipe class >> first: n [ ^self over: [:c | self take: n from: c] ]
  Pipe class >> last: n [
    ^self over: [:c | | all r |
      all := c asOrderedCollection. r := OrderedCollection new.
      (all size - n + 1 max: 1) to: all size do: [:i | r add: (all at: i)].
      r]
  ]
  Pipe class >> take: n from: c [
    | r |
    r := OrderedCollection new.
    c do: [:e | r size < n ifTrue: [r add: e]].
    ^r
  ]
  "nombre d'éléments (ou de lignes)"
  Pipe class >> count [ ^self block: [:x | x isString ifTrue: [x splitLines size] ifFalse: [x size]] ]
  Pipe class >> lines [ ^self block: [:x | x splitLines] ]
  "lance un programme (mots séparés par des blancs) avec l'entrée sur stdin ; rend un ProcessResult.
   Si l'entrée est une source en cours (run stream:, autre Pipe exec:, job), elle est transmise au
   fil de l'eau et l'étape rend aussitôt un PipeStage"
  Pipe class >> exec: line [ ^ExecPipe new setLine: line ]
  "redirections : écrit (ou ajoute) l'entrée dans un fichier, un élément par ligne si ce n'est pas du texte ; rend l'entrée du fichier"
  Pipe class >> writeTo: path [ ^self block: [:x | Fs write: path with: (self textOf: x). FileEntry path: path] ]
  Pipe class >> appendTo: path [ ^self block: [:x | Fs append: path with: (self textOf: x). FileEntry path: path] ]
  Pipe class >> textOf: x [ ^x isString ifTrue: [x] ifFalse: [(String new: 0) joinLines: x] ]
  "texte : un élément par ligne"
  Pipe class >> text [ ^self block: [:x | (String new: 0) joinLines: x] ]
]

"étape Pipe exec: : programme alimenté par l'étape précédente"
Pipe subclass: ExecPipe [
  | line |
  setLine: aString [ line := aString ]
  applyTo: x [
    | words v |
    words := Run new split: line.
    words isEmpty ifTrue: [^RunError signal: 'empty command'].
    x isStreamSource ifTrue: [^self stream: x into: words].
    v := x asPipeInput.
    ^Fs exec: words stdin: (v isString ifTrue: [v] ifFalse: [(String new: 0) joinLines: v])
  ]
  "une pompe (processus) transmet chaque morceau de la source au programme ; si le programme se
   termine avant la fin de la source (écriture impossible), l'amont est arrêté"
  stream: src into: words [
    | j stage p |
    j := Job launch: words options: 'merge'.
    stage := PipeStage on: j.
    p := [| c |
      [[(c := src nextChunk) notNil] whileTrue: [j write: c].
       j closeInput]
        on: Error do: [:e | stage abortUpstream].
      stage pumpDone] newProcess.
    stage upstream: src pump: p.
    p resume.
    ^stage
  ]
]

Object extend [
  isStreamSource [ ^false ]
  "arrêt en cascade d'un pipe : rien pour une source qui n'appartient pas au pipe (Job, valeur)"
  abortPipe [ ]
]

Command extend [
  | stage [ ^self value | stage ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: BlockClosure Boolean Character Command Error FileEntry Fs Job Object OrderedCollection PipeStage
  Regex Run RunError String Symbol WriteStream"
