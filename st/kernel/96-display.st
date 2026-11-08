"Affichage des résultats dans le shell : shellString (texte coloré) et tableau de fichiers"

Object extend [
  isFileEntry [ ^false ]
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
    ^(isDir ifTrue: ['d'] ifFalse: ['-']) , ' ' , (size printString padLeft: sizeWidth) , ' ' , modified epochString , ' ' ,
      (isDir ifTrue: [(Ansi csi: '1;34m') , label , Ansi reset] ifFalse: [label])
  ]
]

Collection extend [
  "tableau si ce sont des fichiers, sinon affichage habituel"
  shellString [
    | w out nl |
    (self notEmpty and: [self allSatisfy: [:e | e isFileEntry]]) ifFalse: [^Highlighter highlight: self printString].
    w := 1.
    self do: [:e | w := w max: e size printString size].
    out := ''. nl := String new: 1 withAll: (Character value: 10).
    self doWithIndex: [:e :i | i > 1 ifTrue: [out := out , nl]. out := out , (e shellRow: w)].
    ^out
  ]
]
