"grep : `grep grep: 'motif' in: 'fichier'` cherche une Regex dans les lignes de fichiers et renvoie des GrepMatch"
Object extend [
  isGrepMatch [ ^false ]
]

"une ligne trouvée (ou une ligne de contexte) : fichier, numéro, texte, colonnes (début fin) de l'occurrence"
Object subclass: GrepMatch [
  | file line text from to context |
  GrepMatch class >> file: f line: n text: t from: a to: b context: c [ ^self basicNew setFile: f line: n text: t from: a to: b context: c ]
  setFile: f line: n text: t from: a to: b context: c [ file := f. line := n. text := t. from := a. to := b. context := c ]
  file [ ^file ]
  line [ ^line ]
  text [ ^text ]
  from [ ^from ]
  to [ ^to ]
  isContext [ ^context ]
  isGrepMatch [ ^true ]
  separator [ ^context ifTrue: ['-'] ifFalse: [':'] ]
  prefix [ ^(file isNil ifTrue: [''] ifFalse: [file , self separator]) , line printString , self separator , ' ' ]
  plainString [ ^self prefix , text ]
  displayString [ ^self plainString ]
  printOn: aStream [ aStream nextPutAll: 'GrepMatch('; nextPutAll: self plainString; nextPut: $) ]
  shellRow [
    | head |
    head := (file isNil ifTrue: [''] ifFalse: [(Ansi wrap: (FileEntry hyperlink: (Fs absolute: file) text: file) with: '35') , (Ansi wrap: self separator with: '36')]) ,
      (Ansi wrap: line printString with: '32') , (Ansi wrap: self separator with: '36') , ' '.
    (context or: [from isNil]) ifTrue: [^head , text].
    ^head , (text copyFrom: 1 to: from - 1) , (Ansi wrap: (text copyFrom: from to: to - 1) with: '1;31') , (text copyFrom: to to: text size)
  ]
  shellString [ ^self shellRow ]
]

Command subclass: Grep [
  helpText [ ^'grep grep: re in: file                 lines of a file (or a list of files, FileEntries, a glob) matching the regex re
  grep grep: re inAll: dir                recursive (hidden files included, binary files and links skipped)
  grep grep: re inAll: dir matching: ''*.st''   only files whose name matches the glob
  grep grep: re in: file context: n       also n lines around each match
  ... options: #(#ignoreCase #invert #fixed #count #files)   (works with every form above)
  Regex: . * + ? [abc] [^a-z] ^ $ | \d \w \s \D \W \S ; #fixed searches the text as is
  Result: GrepMatch objects (file line text from to), or a number with #count, or file names with #files' ]
  value [ ^self helpText ]
  grep: p in: where [ ^self grep: p in: where options: #() ]
  grep: p in: where options: o [ ^self run: p in: where recursive: false matching: nil context: 0 options: o ]
  grep: p in: where context: n [ ^self run: p in: where recursive: false matching: nil context: n options: #() ]
  grep: p inAll: where [ ^self grep: p inAll: where options: #() ]
  grep: p inAll: where options: o [ ^self run: p in: where recursive: true matching: nil context: 0 options: o ]
  grep: p inAll: where matching: glob [ ^self grep: p inAll: where matching: glob options: #() ]
  grep: p inAll: where matching: glob options: o [ ^self run: p in: where recursive: true matching: glob context: 0 options: o ]

  run: pattern in: where recursive: rec matching: glob context: ctx options: opts [
    | rx files out hits names |
    rx := Regex on: ((opts includes: #fixed) ifTrue: [self escape: pattern] ifFalse: [pattern]) ignoreCase: (opts includes: #ignoreCase).
    files := OrderedCollection new.
    self addFiles: where recursive: rec matching: glob top: true into: files.
    out := OrderedCollection new.
    files do: [:f | self scan: f with: rx context: ctx invert: (opts includes: #invert) strict: rec not into: out].
    hits := out reject: [:m | m isContext].
    (opts includes: #count) ifTrue: [^hits size].
    (opts includes: #files) ifTrue: [
      names := OrderedCollection new.
      hits do: [:m | (names includes: m file) ifFalse: [names add: m file]].
      ^names].
    ^out
  ]
  "protège les caractères spéciaux pour une recherche de texte"
  escape: s [
    | out c |
    out := ''.
    1 to: s size do: [:i |
      c := s at: i.
      ('.*+?[]^$|\' includes: c) ifTrue: [out := out , '\'].
      out := out , (s copyFrom: i to: i)].
    ^out
  ]
  "liste des fichiers : chemin, glob, FileEntry ou collection de ces éléments"
  addFiles: where recursive: rec matching: glob top: top into: r [
    where isString ifFalse: [
      where isFileEntry
        ifTrue: [^self addPath: where path recursive: rec matching: glob explicit: true into: r]
        ifFalse: [^where do: [:w | self addFiles: w recursive: rec matching: glob top: top into: r]]].
    ((where indexOf: $*) > 0 or: [(where indexOf: $?) > 0 or: [(where indexOf: $[) > 0]]) ifTrue: [
      ^(Glob expand: where) do: [:p | self addPath: p recursive: rec matching: glob explicit: true into: r]].
    self addPath: where recursive: rec matching: glob explicit: true into: r
  ]
  "un chemin : les répertoires sont parcourus (si rec), les liens cités explicitement sont suivis, les autres ignorés"
  addPath: path recursive: rec matching: glob explicit: explicit into: r [
    | k |
    k := Fs lkind: path.
    k = 1 ifTrue: [
      rec ifFalse: [^RunError signal: path , ': is a directory (use inAll:)'].
      ^(Fs names: path) do: [:n | self addPath: (Fs join: path with: n) recursive: rec matching: glob explicit: false into: r]].
    k = 2 ifTrue: [^explicit ifTrue: [r add: path] ifFalse: [nil]].
    (glob isNil or: [explicit or: [Glob match: glob name: (Fs basename: path)]]) ifTrue: [r add: path]
  ]
  "ajoute à out les lignes de f qui correspondent (et leur contexte)"
  scan: f with: rx context: ctx invert: inv strict: strict into: out [
    | text lines hit ranges n m near lo hi |
    text := strict ifTrue: [Fs read: f] ifFalse: [[Fs read: f] on: FileError do: [:e | nil]].
    text isNil ifTrue: [^self].
    (text indexOf: (Character value: 0)) > 0 ifTrue: [^self].
    lines := text splitLines. n := lines size.
    hit := OrderedCollection new. ranges := OrderedCollection new.
    1 to: n do: [:i |
      m := rx search: (lines at: i).
      ranges add: m.
      hit add: (inv ifTrue: [m isNil] ifFalse: [m notNil])].
    1 to: n do: [:i |
      (hit at: i)
        ifTrue: [
          m := ranges at: i.
          out add: (GrepMatch file: f line: i text: (lines at: i) from: (inv ifTrue: [nil] ifFalse: [m at: 1]) to: (inv ifTrue: [nil] ifFalse: [m at: 2]) context: false)]
        ifFalse: [
          ctx > 0 ifTrue: [
            near := false. lo := (i - ctx) max: 1. hi := (i + ctx) min: n.
            lo to: hi do: [:j | (hit at: j) ifTrue: [near := true]].
            near ifTrue: [out add: (GrepMatch file: f line: i text: (lines at: i) from: nil to: nil context: true)]]]]
  ]
]

Collection extend [
  isGrepResult [ ^self notEmpty and: [self allSatisfy: [:e | e isGrepMatch]] ]
]

Eval [ Smalltalk at: 'grep' put: Grep new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Ansi Character Collection Command FileEntry FileError Fs Glob Object OrderedCollection Regex
  RunError Smalltalk"
