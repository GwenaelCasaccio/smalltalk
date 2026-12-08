"Noyau : motifs (Glob), droits, liens, tailles (stat, chmod, ln, du, df) et variantes `matching:` des commandes"

"Motifs de noms : * ? [abc] [a-z] [!abc]. Seul le dernier élément d'un chemin peut contenir un motif ;
 un nom commençant par un point n'est trouvé que si le motif commence aussi par un point."
Object subclass: Glob [
  Glob class >> match: pat name: n [ ^self match: pat at: 1 with: n at: 1 ]
  Glob class >> match: pat at: pi with: s at: si [
    | c close negate ok lo hi ch k |
    pi > pat size ifTrue: [^si > s size].
    c := (pat at: pi) value.
    c = 42 ifTrue: [
      k := si.
      [k <= (s size + 1)] whileTrue: [
        (self match: pat at: pi + 1 with: s at: k) ifTrue: [^true].
        k := k + 1].
      ^false].
    si > s size ifTrue: [^false].
    ch := (s at: si) value.
    c = 63 ifTrue: [^self match: pat at: pi + 1 with: s at: si + 1].
    c = 91 ifTrue: [
      close := pi + 2.
      [close <= pat size and: [(pat at: close) value ~= 93]] whileTrue: [close := close + 1].
      close <= pat size ifTrue: [
        k := pi + 1. negate := false.
        ((pat at: k) value = 33 or: [(pat at: k) value = 94]) ifTrue: [negate := true. k := k + 1].
        ok := false.
        [k < close] whileTrue: [
          lo := (pat at: k) value. hi := lo.
          (k + 2 < close and: [(pat at: k + 1) value = 45]) ifTrue: [hi := (pat at: k + 2) value. k := k + 2].
          (ch >= lo and: [ch <= hi]) ifTrue: [ok := true].
          k := k + 1].
        ok = negate ifTrue: [^false].
        ^self match: pat at: close + 1 with: s at: si + 1]].
    ^c = ch and: [self match: pat at: pi + 1 with: s at: si + 1]
  ]
  "chemins (triés) qui correspondent au motif"
  Glob class >> expand: pattern [
    | dir pat names r slash |
    slash := pattern size.
    [slash > 0 and: [(pattern at: slash) value ~= 47]] whileTrue: [slash := slash - 1].
    dir := slash = 0 ifTrue: ['.'] ifFalse: [slash = 1 ifTrue: ['/'] ifFalse: [pattern copyFrom: 1 to: slash - 1]].
    pat := pattern copyFrom: slash + 1 to: pattern size.
    r := OrderedCollection new.
    (Fs names: dir) do: [:n |
      ((n at: 1) ~= $. or: [(pat size > 0) and: [(pat at: 1) = $.]]) ifTrue: [
        (self match: pat name: n) ifTrue: [r add: (slash = 0 ifTrue: [n] ifFalse: [Fs join: dir with: n])]]].
    ^r
  ]
]

Ls extend [
  matching: glob [
    | r |
    r := FileList new.
    (Glob expand: glob) do: [:p | r add: (FileEntry path: p label: (Fs basename: p))].
    ^r
  ]
]

Rm extend [
  matching: glob [
    | r |
    r := OrderedCollection new.
    (Glob expand: glob) do: [:p | self path: p. r add: p].
    ^r
  ]
]

Cp extend [
  matching: glob to: dir [
    | r |
    r := OrderedCollection new.
    (Fs isDirectory: dir) ifFalse: [^FileError code: 20 path: dir].
    (Glob expand: glob) do: [:p | r add: (self from: p to: dir)].
    ^r
  ]
]

Mv extend [
  matching: glob to: dir [
    | r |
    r := OrderedCollection new.
    (Fs isDirectory: dir) ifFalse: [^FileError code: 20 path: dir].
    (Glob expand: glob) do: [:p | r add: (self from: p to: dir)].
    ^r
  ]
]

Command subclass: Stat [
  helpText [ ^'stat file: path       details of a file (type, size, mode, owner, date); returns a FileEntry' ]
  value [ ^self helpText ]
  file: path [ ^FileEntry path: path ]
]

Command subclass: Chmod [
  helpText [ ^'chmod path: p to: 493       set the mode (a number)
  chmod path: p to: ''755''       octal string
  chmod path: p to: ''u+x,go-w''  symbolic (ugoa, + - =, rwx)
  returns the file entry' ]
  value [ ^self helpText ]
  path: p to: spec [
    Fs chmod: p to: (self newMode: (Fs mode: p) from: spec).
    ^FileEntry path: p
  ]
  newMode: current from: spec [
    | clauses |
    spec isString ifFalse: [^spec].
    (spec notEmpty and: [self isOctal: spec]) ifTrue: [^self octal: spec].
    clauses := OrderedCollection new.
    self splitCommas: spec into: clauses.
    ^clauses inject: current into: [:m :c | self apply: c to: m]
  ]
  isOctal: s [
    1 to: s size do: [:i | | b | b := (s at: i) value. (b >= 48 and: [b <= 55]) ifFalse: [^false]].
    ^true
  ]
  octal: s [
    | n |
    n := 0.
    1 to: s size do: [:i | n := n * 8 + ((s at: i) value - 48)].
    ^n
  ]
  splitCommas: s into: r [
    | start |
    start := 1.
    1 to: s size do: [:i | (s at: i) = $, ifTrue: [r add: (s copyFrom: start to: i - 1). start := i + 1]].
    r add: (s copyFrom: start to: s size)
  ]
  "une clause : [ugoa]* ([+-=] [rwx]*)"
  apply: clause to: m [
    | i who op perm c shift mask bits r |
    i := 1. who := 0.
    [i <= clause size and: [c := (clause at: i) value. c = 117 or: [c = 103 or: [c = 111 or: [c = 97]]]]] whileTrue: [
      c = 117 ifTrue: [who := who bitOr: 1].
      c = 103 ifTrue: [who := who bitOr: 2].
      c = 111 ifTrue: [who := who bitOr: 4].
      c = 97 ifTrue: [who := 7].
      i := i + 1].
    who = 0 ifTrue: [who := 7].
    i > clause size ifTrue: [^self error: 'chmod: invalid mode ' , clause].
    op := (clause at: i) value.
    (op = 43 or: [op = 45 or: [op = 61]]) ifFalse: [^self error: 'chmod: invalid mode ' , clause].
    perm := 0.
    i + 1 to: clause size do: [:k |
      c := (clause at: k) value.
      c = 114 ifTrue: [perm := perm bitOr: 4] ifFalse: [
      c = 119 ifTrue: [perm := perm bitOr: 2] ifFalse: [
      c = 120 ifTrue: [perm := perm bitOr: 1] ifFalse: [^self error: 'chmod: invalid mode ' , clause]]]].
    mask := 0. bits := 0.
    (who bitAnd: 1) ~= 0 ifTrue: [mask := mask + 448. bits := bits + (perm * 64)].
    (who bitAnd: 2) ~= 0 ifTrue: [mask := mask + 56. bits := bits + (perm * 8)].
    (who bitAnd: 4) ~= 0 ifTrue: [mask := mask + 7. bits := bits + perm].
    r := m.
    op = 43 ifTrue: [r := m bitOr: bits].
    op = 45 ifTrue: [r := (m bitOr: bits) - bits].
    op = 61 ifTrue: [r := ((m bitOr: mask) - mask) bitOr: bits].
    ^r
  ]
]

Command subclass: Ln [
  helpText [ ^'ln target: t link: l    create a symbolic link l that points to t
  ln read: l            target of a symbolic link' ]
  value [ ^self helpText ]
  target: t link: l [ Fs symlink: t at: l. ^FileEntry path: l ]
  read: l [ ^Fs readlink: l ]
]

Command subclass: Du [
  helpText [ ^'du of: path           total size in bytes of a file or directory (links are not followed)
  du human: path        same, as text (1.5K, 3.0M)' ]
  value [ ^self of: '.' ]
  of: path [
    | total |
    total := Fs sys: 4 a: path b: nil.
    total < 0 ifTrue: [total := 0].
    (Fs lkind: path) = 1 ifTrue: [(Fs names: path) do: [:n | total := total + (self of: (Fs join: path with: n))]].
    ^total
  ]
  human: path [ ^(self of: path) humanSize ]
]

Command subclass: Df [
  helpText [ ^'df                   total, used and free space of the current volume
  df of: path           same for the volume that contains path' ]
  value [ ^self of: '.' ]
  of: path [
    | d nl |
    d := Fs disk: path.
    nl := String new: 1 withAll: (Character value: 10).
    ^'total ' , d key humanSize , nl , 'used  ' , (d key - d value) humanSize , nl , 'free  ' , d value humanSize
  ]
]

Eval [
  Smalltalk at: 'stat' put: Stat new.
  Smalltalk at: 'chmod' put: Chmod new.
  Smalltalk at: 'ln' put: Ln new.
  Smalltalk at: 'du' put: Du new.
  Smalltalk at: 'df' put: Df new
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Character Command Cp FileEntry FileError FileList Fs Ls Mv Object OrderedCollection Rm Smalltalk
  String"
