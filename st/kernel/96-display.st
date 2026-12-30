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

"dernière minute formatée par Integer>>epochString (une variable de classe, pas une globale de
 Smalltalk : une application dans un vat n'écrit pas les globales du système)"
Object subclass: EpochStringCache [
  Last := nil.
  EpochStringCache class >> last [ ^Last ]
  EpochStringCache class >> last: anArray [ Last := anArray ]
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
  "secondes epoch -> 'AAAA-MM-JJ HH:MM' (UTC) ; la dernière minute formatée est gardée (les entrées
   d'un même répertoire en partagent souvent une : tableaux de ls / find)"
  epochString [
    | minute r c |
    minute := self // 60.
    c := EpochStringCache last.
    (c notNil and: [(c at: 1) = minute]) ifTrue: [^c at: 2].
    r := self epochStringUncached.
    EpochStringCache last: {minute. r}.
    ^r
  ]
  epochStringUncached [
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
    | s |
    s := WriteStream on: (String new: 96).
    s nextPutAll: (link notNil ifTrue: ['l '] ifFalse: [isDir ifTrue: ['d '] ifFalse: ['- ']]);
      nextPutAll: (size printString padLeft: sizeWidth); nextPut: $ ;
      nextPutAll: modified epochString; nextPut: $ .
    link notNil
      ifTrue: [s nextPutAll: (Ansi csi: '36m'); nextPutAll: (self hyperlinked: label); nextPutAll: Ansi reset; nextPutAll: ' -> '; nextPutAll: link]
      ifFalse: [
        isDir
          ifTrue: [s nextPutAll: (Ansi csi: '1;34m'); nextPutAll: (self hyperlinked: label); nextPutAll: Ansi reset]
          ifFalse: [s nextPutAll: (self hyperlinked: label)]].
    ^s contents
  ]
  "détails (commande stat)"
  shellString [
    | nl |
    nl := String new: 1 withAll: (Character value: 10).
    ^self path , nl ,
      '  Type:     ' , (link notNil ifTrue: ['symlink -> ' , link] ifFalse: [isDir ifTrue: ['directory'] ifFalse: ['file']]) , nl ,
      '  Size:     ' , size printString , ' (' , size humanSize , ')' , nl ,
      '  Mode:     ' , self modeString , ' (' , (mode printString: 8) , ')' , nl ,
      '  Owner:    ' , self owner , ' ' , self group , nl ,
      '  Modified: ' , modified epochString
  ]
]

Object extend [
  "affiché une ligne par élément (shellString de Collection) ?"
  isShellRows [ ^false ]
]

Collection extend [
  isShellRows [
    | e |
    self isEmpty ifTrue: [^false].
    e := self anyOne.
    (e isFileEntry or: [e isGrepMatch or: [e isShellBlock or: [e isJob]]]) ifFalse: [^false].
    ^(self allSatisfy: [:x | x isFileEntry]) or: [(self allSatisfy: [:x | x isGrepMatch]) or: [
      (self allSatisfy: [:x | x isShellBlock]) or: [self allSatisfy: [:x | x isJob]]]]
  ]
  "tableau si ce sont des fichiers, sinon affichage habituel"
  shellString [
    | w |
    (self notEmpty and: [self allSatisfy: [:e | e isGrepMatch]]) ifTrue: [^self shellRows: [:e | e shellRow]].
    (self notEmpty and: [self allSatisfy: [:e | e isShellBlock]]) ifTrue: [^self shellRows: [:e | e shellRow]].
    (self notEmpty and: [self allSatisfy: [:e | e isJob]]) ifTrue: [^self shellRows: [:e | e shellRow]].
    (self notEmpty and: [self allSatisfy: [:e | e isFileEntry]]) ifFalse: [^Highlighter highlight: self printString].
    w := 1.
    self do: [:e | w := w max: e size printString size].
    ^self shellRows: [:e | e shellRow: w]
  ]
  "une ligne par élément (aBlock), séparées par des sauts de ligne ; par un flux (des
   concaténations successives recopiaient tout le texte à chaque ligne : temps quadratique)"
  shellRows: aBlock [
    | s first |
    s := WriteStream on: (String new: self size * 64).
    first := true.
    self do: [:e |
      first ifFalse: [s nextPut: (Character value: 10)].
      first := false.
      s nextPutAll: (aBlock value: e)].
    ^s contents
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Ansi Array Character Collection FileEntry Highlighter Integer Object String WriteStream"
