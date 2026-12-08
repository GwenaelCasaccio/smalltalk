"Commandes de texte du shell : wc, head, tail, sort. Chacune prend un fichier (file:), plusieurs
 (matching: glob, files:), ou une valeur (of: — texte, FileText, collection) ; et chacune est aussi
 une étape de pipe (wc, head, head:, tail, tail:, sortLines, sortLines:) :
   wc file: 'notes.txt'
   head file: 'app.log' lines: 20
   tail file: 'app.log'                 (un gros fichier n'est pas lu en entier)
   sort file: 'noms.txt' options: #(#reverse #unique)
   cat file: 'app.log' ==> grep: 'error' ==> sortLines ==> tail: 5
 Comme les autres étapes : un texte est la liste de ses lignes et le résultat reste du texte ; une
 collection reste une collection."

"wc d'une valeur : lignes (sauts de ligne), mots (séparés par des blancs), caractères (points de
 code UTF-8), octets ; affiché comme wc : '     3     12     70 notes.txt'"
Object subclass: WcCount [
  | name lines words chars bytes |
  WcCount class >> of: anObject name: aName [ ^self new count: anObject name: aName ]
  WcCount class >> total: counts [
    | t |
    t := self new setName: 'total'.
    counts do: [:c | t add: c].
    ^t
  ]
  setName: aName [ name := aName. lines := 0. words := 0. chars := 0. bytes := 0 ]
  count: x name: aName [
    self setName: aName.
    (x isKindOf: FileText) ifTrue: [
      bytes := x size.
      x linesDo: [:l | lines := lines + 1. words := words + l substrings size. chars := chars + l utf8Size + 1].
      ^self].
    x isString ifTrue: [^self countText: x].
    (x isKindOf: Collection) ifTrue: [
      x do: [:e | | s | s := e displayString.
        lines := lines + 1. words := words + s substrings size. chars := chars + s utf8Size + 1. bytes := bytes + s size + 1].
      ^self].
    ^self countText: x displayString
  ]
  countText: s [
    bytes := s size.
    chars := s utf8Size.
    words := s substrings size.
    lines := s isEmpty ifTrue: [0] ifFalse: [s primCount: 10 from: 1 to: s size]
  ]
  add: aWcCount [
    lines := lines + aWcCount lines. words := words + aWcCount words.
    chars := chars + aWcCount chars. bytes := bytes + aWcCount bytes
  ]
  name [ ^name ]
  lines [ ^lines ]
  words [ ^words ]
  chars [ ^chars ]
  bytes [ ^bytes ]
  printOn: aStream [
    {lines. words. chars} do: [:n | aStream nextPutAll: (n printString: 10 paddedWith: $  to: 7)].
    name isNil ifFalse: [aStream space; nextPutAll: name]
  ]
  displayString [ ^self printString ]
  shellString [ ^self printString ]
]

"wc de plusieurs fichiers : une ligne par fichier, puis le total"
OrderedCollection subclass: WcTable [
  total [ ^WcCount total: self ]
  printOn: aStream [ self shellRowsOn: aStream ]
  shellRowsOn: aStream [
    self do: [:c | aStream nextPutAll: c printString; nl].
    aStream nextPutAll: self total printString
  ]
  displayString [ ^self printString ]
  shellString [ ^self printString ]
]

Command subclass: Wc [
  helpText [ ^'wc file: path          lines, words, characters (UTF-8) of a file
  wc matching: glob      one line per file, then the total (wc matching: ''*.st'')
  wc files: paths        same for a collection of paths
  wc of: value           of a text, a FileText or a collection (one line per element)
  wc lines: path         number of lines only (also words: chars: bytes:)
  value ==> wc           as a pipe step' ]
  value [ ^self helpText ]
  file: path [ ^WcCount of: (Cat new file: path) name: path ]
  files: paths [ | t | t := WcTable new. paths do: [:p | t add: (self file: p asString)]. ^t ]
  matching: glob [ ^self files: ((Ls new matching: glob) collect: [:e | e path]) ]
  of: aValue [ ^WcCount of: aValue name: nil ]
  lines: path [ ^(self file: path) lines ]
  words: path [ ^(self file: path) words ]
  chars: path [ ^(self file: path) chars ]
  bytes: path [ ^(self file: path) bytes ]
]

Command subclass: Head [
  helpText [ ^'head file: path          first 10 lines of a file
  head file: path lines: n  first n lines
  head of: value lines: n   of a text or a collection (head of: x : 10)
  value ==> head: n         as a pipe step (head = 10 lines)' ]
  value [ ^self helpText ]
  file: path [ ^self file: path lines: 10 ]
  file: path lines: n [ ^(Cat new file: path) head: n ]
  of: aValue [ ^aValue head: 10 ]
  of: aValue lines: n [ ^aValue head: n ]
]

Command subclass: Tail [
  helpText [ ^'tail file: path          last 10 lines of a file (a big file is not read whole)
  tail file: path lines: n  last n lines
  tail of: value lines: n   of a text or a collection (tail of: x : 10)
  value ==> tail: n         as a pipe step (tail = 10 lines)' ]
  value [ ^self helpText ]
  file: path [ ^self file: path lines: 10 ]
  file: path lines: n [ ^(Cat new file: path) tail: n ]
  of: aValue [ ^aValue tail: 10 ]
  of: aValue lines: n [ ^aValue tail: n ]
]

"tri de lignes (texte) ou d'éléments (collection, par leur texte affiché) ; options :
 #reverse, #numeric (selon le nombre en tête de la ligne, 0 sinon), #ignoreCase, #unique"
Command subclass: Sort [
  helpText [ ^'sort file: path                 lines of a file, sorted
  sort file: path options: opts   opts : #reverse #numeric #ignoreCase #unique
  sort of: value (options: opts)  of a text or a collection
  value ==> sortLines             as a pipe step (sortLines: opts)' ]
  value [ ^self helpText ]
  file: path [ ^self file: path options: #() ]
  file: path options: opts [ ^self of: (Cat new file: path) asPipeInput options: opts ]
  of: aValue [ ^self of: aValue options: #() ]
  of: aValue options: opts [
    | items keyOf r |
    (opts allSatisfy: [:o | #(#reverse #numeric #ignoreCase #unique) includes: o])
      ifFalse: [^RunError new signal: 'sort: unknown option (#reverse #numeric #ignoreCase #unique)'].
    items := aValue isString ifTrue: [aValue splitLines asArray] ifFalse: [aValue asArray].
    keyOf := [:e | | s |
      s := e isString ifTrue: [e] ifFalse: [e displayString].
      (opts includes: #numeric)
        ifTrue: [(e isKindOf: Number) ifTrue: [e] ifFalse: [Sort leadingNumberOf: s]]
        ifFalse: [(opts includes: #ignoreCase) ifTrue: [s asLowercase] ifFalse: [s]]].
    r := (items collect: [:e | {keyOf value: e. e isString ifTrue: [e] ifFalse: [e displayString]. e}]) asArray.
    "à nombre égal (#numeric), départagés par le texte, comme sort -n"
    r sort: [:a :b | (a at: 1) < (b at: 1) or: [(a at: 1) = (b at: 1) and: [(a at: 2) <= (b at: 2)]]].
    r := r collect: [:p | {p at: 1. p at: 3}].
    r := r collect: [:p | p at: 2].
    (opts includes: #reverse) ifTrue: [r := r reverse].
    (opts includes: #unique) ifTrue: [| seen u |
      seen := Set new. u := OrderedCollection new.
      r do: [:e | | k | k := keyOf value: e. (seen includes: k) ifFalse: [seen add: k. u add: e]].
      r := u asArray].
    ^aValue isString ifTrue: [String new joinLines: r] ifFalse: [r asOrderedCollection]
  ]
  "le nombre écrit en tête de la ligne (blancs sautés, signe compris), 0 s'il n'y en a pas"
  Sort class >> leadingNumberOf: aString [
    | s i j |
    s := aString trimSeparators.
    i := 1.
    (s notEmpty and: [s first = $-]) ifTrue: [i := 2].
    j := i.
    [j <= s size and: [(s at: j) isDigit]] whileTrue: [j := j + 1].
    j = i ifTrue: [^0].
    ^(s copyFrom: 1 to: j - 1) asNumber ifNil: [0]
  ]
]

"étapes de pipe : head: tail: (lignes d'un texte, éléments d'une collection), wc, sortLines"
Object extend [
  head [ ^self head: 10 ]
  head: n [ ^self | (Pipe first: n) ]
  tail [ ^self tail: 10 ]
  tail: n [ ^self | (Pipe last: n) ]
  wc [ ^Wc new of: self ]
  sortLines [ ^Sort new of: self asPipeInput ]
  sortLines: opts [ ^Sort new of: self asPipeInput options: opts ]
]

"un gros fichier : début et fin lus sans tout charger"
FileText extend [
  head: n [ ^self first: n ]
  tail: n [ ^self last: n ]
  wc [ ^WcCount of: self name: path ]
]

Eval [
  Smalltalk at: 'wc' put: Wc new.
  Smalltalk at: 'head' put: Head new.
  Smalltalk at: 'tail' put: Tail new.
  Smalltalk at: 'sort' put: Sort new
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Cat Collection Command FileText Ls Number Object OrderedCollection Pipe RunError Set
  Smalltalk String"
