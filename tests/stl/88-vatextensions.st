"Extensions dans un vat léger et facette du bureau (plan des applications en vats légers, étape 9) :
 module chargé dans le vat des extensions, démarré (startExtension), facette Bureau (texte copié,
 vérifié, révocable), ce que l'extension ne voit pas ; outil Isolation des applications"
Eval [
  | try f inst d g rows waitFor |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  "at most 3 virtual seconds until blk holds (a turn of the vat, then one of the host)"
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]].
  '--- facette' displayNl.
  f := DesktopFacet label: 'essai'.
  f message: 'bonjour'.
  f show: 'texte' title: 'titre'.
  f recent printNl.
  (try value: [f message: 42]) displayNl.
  f revoke.
  (try value: [f message: 'après']) displayNl.
  '--- extension dans un vat' displayNl.
  inst := VatExtensions load: 'Object subclass: Salut [
  Salut class >> startExtension [ Bureau message: ''salut depuis un vat'' ]
  Salut class >> double: n [ ^n * 2 ]
]' named: 'salut'.
  inst classNames printNl.
  VatExtensions loaded printNl.
  "le démarrage est un tour du vat ; le message de la facette, un tour de l'hôte"
  waitFor value: [VatExtensions facet recent notEmpty].
  VatExtensions facet recent printNl.
  (try value: [(VatExtensions vat evaluate: 'Bureau message: 3 printString. #ok') wait]) printNl.
  waitFor value: [VatExtensions facet recent last = '3'].
  VatExtensions facet recent last printNl.
  (try value: [(VatExtensions vat evaluate: 'Bureau message: 42') wait]) displayNl.
  (try value: [(VatExtensions vat evaluate: 'Bureau desktop') wait]) displayNl.
  "un module qui nomme ce que la vue ne donne pas : refusé au chargement"
  (try value: [VatExtensions load: 'Object subclass: Dehors [ Dehors class >> x [ ^Fs read: ''/x'' ] ]' named: 'dehors']) displayNl.
  (try value: [VatExtensions load: 'Object subclass: Evasion [ Evasion class >> x [ ^Smalltalk at: #E put: 1 ] ]' named: 'evasion']) displayNl.
  (try value: [VatExtensions load: 'Eval [ 3 ]' named: 'eval']) displayNl.
  (try value: [(VatExtensions vat evaluate: 'Salut double: 21') wait]) printNl.
  (Smalltalk includesKey: #Salut) printNl.
  VatExtensions reset.
  VatExtensions loaded printNl.
  '--- outil Isolation des applications' displayNl.
  d := Desktop on: (Screen width: 100 height: 30).
  TextEditor rememberPath: '/notes/a.txt'.
  g := GrantsTool launchIn: d.
  rows := g rows.
  (rows select: [:r | (r at: 3) == TextEditor]) printNl.
  g list selection: (rows indexOf: (rows detect: [:r | (r at: 2) == #placement and: [(r at: 3) == TextEditor]])).
  g toggleSelected.
  TextEditor placement printNl.
  g toggleSelected.
  TextEditor placement printNl.
  TextEditor placement: nil.
  rows := g rows. g list selection: (rows indexOf: (rows detect: [:r | (r at: 2) == #path])).
  g revokeSelected.
  TextEditor grantedPaths printNl.
  d windows copy do: [:w | d forceClose: w]
]
