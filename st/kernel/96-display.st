"Affichage des résultats dans le shell : shellString (texte coloré) et tableau de fichiers"

Object extend [
  isFileEntry [ ^false ]
  isShellBlock [ ^false ]
  shellString [ ^Highlighter highlight: self printString ]
]

FileEntry extend [
  isFileEntry [ ^true ]
]

String extend [
  "texte brut s'il est multiligne (sortie de commande), sinon littéral coloré"
  shellString [
    (self includes: (Character value: 10)) ifTrue: [^self].
    ^Highlighter highlight: self printString
  ]
]

Integer extend [
  "taille lisible : 1.5K, 3.0M..."
  humanSize [
    | t i units |
    units := #('B' 'K' 'M' 'G' 'T' 'P').
    t := self * 10. i := 1.
    [t >= 10240 and: [i < 6]] whileTrue: [t := t // 1024. i := i + 1].
    i = 1 ifTrue: [^self printString , 'B'].
    ^(t // 10) printString , '.' , (t \\ 10) printString , (units at: i)
  ]
  two [ ^self < 10 ifTrue: ['0' , self printString] ifFalse: [self printString] ]
  "secondes epoch -> 'AAAA-MM-JJ HH:MM' (UTC)"
  epochString [
    | days rem z era doe yoe y doy mp d m |
    days := self // 86400. rem := self \\ 86400.
    z := days + 719468.
    era := z // 146097.
    doe := z - (era * 146097).
    yoe := (doe - (doe // 1460) + (doe // 36524) - (doe // 146096)) // 365.
    y := yoe + (era * 400).
    doy := doe - ((365 * yoe) + (yoe // 4) - (yoe // 100)).
    mp := ((5 * doy) + 2) // 153.
    d := doy - (((mp * 153) + 2) // 5) + 1.
    m := mp < 10 ifTrue: [mp + 3] ifFalse: [mp - 9].
    m <= 2 ifTrue: [y := y + 1].
    ^y printString , '-' , m two , '-' , d two , ' ' , (rem // 3600) two , ':' , ((rem \\ 3600) // 60) two
  ]
]

FileEntry extend [
  "ligne du tableau : type, taille, date, nom (répertoires en bleu gras)"
  shellRow: sizeWidth [
    ^(link notNil ifTrue: ['l'] ifFalse: [isDir ifTrue: ['d'] ifFalse: ['-']]) , ' ' , (size printString padLeft: sizeWidth) , ' ' , modified epochString , ' ' ,
      (link notNil
        ifTrue: [(Ansi csi: '36m') , (self hyperlinked: label) , Ansi reset , ' -> ' , link]
        ifFalse: [isDir ifTrue: [(Ansi csi: '1;34m') , (self hyperlinked: label) , Ansi reset] ifFalse: [self hyperlinked: label]])
  ]
  "détails (commande stat)"
  shellString [
    | nl |
    nl := String new: 1 withAll: (Character value: 10).
    ^path , nl ,
      '  Type:     ' , (link notNil ifTrue: ['symlink -> ' , link] ifFalse: [isDir ifTrue: ['directory'] ifFalse: ['file']]) , nl ,
      '  Size:     ' , size printString , ' (' , size humanSize , ')' , nl ,
      '  Mode:     ' , self modeString , ' (' , (mode printString: 8) , ')' , nl ,
      '  Owner:    ' , self owner , ' ' , self group , nl ,
      '  Modified: ' , modified epochString
  ]
]

Collection extend [
  "tableau si ce sont des fichiers, sinon affichage habituel"
  shellString [
    | w out nl |
    (self notEmpty and: [self allSatisfy: [:e | e isGrepMatch]]) ifTrue: [
      out := ''. nl := String new: 1 withAll: (Character value: 10).
      self asArray doWithIndex: [:e :i | i > 1 ifTrue: [out := out , nl]. out := out , e shellRow].
      ^out].
    (self notEmpty and: [self allSatisfy: [:e | e isShellBlock]]) ifTrue: [
      out := ''. nl := String new: 1 withAll: (Character value: 10).
      self asArray doWithIndex: [:e :i | i > 1 ifTrue: [out := out , nl]. out := out , e shellRow].
      ^out].
    (self notEmpty and: [self allSatisfy: [:e | e isJob]]) ifTrue: [
      out := ''. nl := String new: 1 withAll: (Character value: 10).
      self asArray doWithIndex: [:e :i | i > 1 ifTrue: [out := out , nl]. out := out , e shellRow].
      ^out].
    (self notEmpty and: [self allSatisfy: [:e | e isFileEntry]]) ifFalse: [^Highlighter highlight: self printString].
    w := 1.
    self do: [:e | w := w max: e size printString size].
    out := ''. nl := String new: 1 withAll: (Character value: 10).
    self asArray doWithIndex: [:e :i | i > 1 ifTrue: [out := out , nl]. out := out , (e shellRow: w)].
    ^out
  ]
]
