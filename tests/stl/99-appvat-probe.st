"Inventaire (plan des applications en vats légers, étape 0) : chaque application inscrite est lancée
 et dessinée par un processus d'un vat léger (vue standard ; un processus du vat, pas un tour : il
 peut attendre, comme la boucle de blocs d'une application), avec l'accès et les genres que sa
 classe déclare (vatFiles…, vatKinds), journal des refus ouvert ; puis
 quelques usages typiques (évaluer, ouvrir un fichier, une commande du shell). Pour chacun : issue
 (erreur éventuelle) et primitives refusées (numéro, nombre, une méthode qui la porte). Ce fichier
 suit les étapes suivantes : une application migrée ne doit plus rien demander qu'on ne lui ait
 donné."
Object subclass: ProbeCalc [
  | n |
  loop [ n := (n ifNil: [0]) + 1. n < 3 ifTrue: [^self error: 'encore']. ^n ]
]
Eval [
  | names inVat inVatFor report ctrl typeIn scenarios both |
  names := Dictionary new.
  "refus des primitives et refus de l'accès aux fichiers pendant aBlock"
  both := [:aBlock | | fs pr | pr := Vat denialsDuring: [fs := FileAccess refusalsDuring: aBlock]. {pr. fs}].
  ctrl := [:c | Key withCtrl: c value].
  typeIn := [:view :str | (Utf8 decode: str) do: [:c | view handleKey: c]].
  "aBlock exécuté par un processus neuf du vat v ; son issue ('ok' ou l'erreur)"
  inVat := [:v :aBlock | inVatFor value: v value: nil value: aBlock].
  "comme une application placée dans un vat : son accès (FileAccess) et ses genres (vatKinds)"
  inVatFor := [:v :appClass :aBlock | | done issue p cap |
    done := Semaphore new.
    issue := 'ok'.
    cap := (appClass isNil or: [appClass vatKinds isEmpty]) ifTrue: [nil] ifFalse: [Capability system attenuateTo: appClass vatKinds].
    p := v newProcess: [
      [cap isNil ifTrue: [aBlock value] ifFalse: [cap grant: aBlock]]
        on: Error do: [:e | issue := e class name , ' : ' , (e messageText ifNil: [''])].
      done signal].
    appClass isNil ifFalse: [p environment at: #fileAccess put: appClass basicNew newAppAccess].
    p resume.
    done wait.
    issue].
  report := [:title :issue :both | | denials fs |
    denials := both first. fs := both last.
    Transcript showCr: title , ' — ' , issue.
    "appels système refusés par l'accès (opération, chemin) : les primitives système elles-mêmes sont
     d'abord refusées puis rejouées si l'accès les couvre, donc pas comptées"
    (fs collect: [:x | x printString]) asSet asArray sort do: [:x | Transcript showCr: '    fs ' , x].
    ((denials keys reject: [:n | #(134 169 177) includes: n]) asArray sort: [:a :b | a <= b]) do: [:n | | ms |
      ms := names at: n ifAbsentPut: [Vat methodsWithPrimitive: n].
      Transcript showCr: '    prim ' , n printString , ' ×' , (denials at: n) printString , '  '
        , (ms isEmpty ifTrue: ['?'] ifFalse: [ms detect: [:x | (x includesSubstring: 'granted') not] ifNone: [ms first]])]].

  "--- lancement et dessin de chaque application inscrite"
  (Application registry asArray sort: [:a :b | a name <= b name]) do: [:desc | | d v app issue denials |
    d := Desktop on: (Screen width: 100 height: 30).
    v := Vat forHostCode: 'probe'.
    denials := both value: [issue := inVatFor value: v value: desc appClass value: [app := desc launchIn: d. d draw]].
    [app isNil ifFalse: [app quit]] on: Error do: [:e | nil].
    [d windows copy do: [:w | d forceClose: w]] on: Error do: [:e | nil].
    v stop.
    report value: desc name value: issue value: denials].

  "--- usages typiques"
  Fs write: '/probe.txt' with: 'bonjour'.
  scenarios := {
    'Workspace : print it' -> [:d | | ws |
      ws := Workspace openIn: d.
      typeIn value: ws editor value: '3 + 4'.
      d handleEvent: (ctrl value: $p).
      ws editor text = '3 + 4 7' ifFalse: [self error: 'print it : ' , ws editor text printString]].
    'Editeur : ouvrir un fichier' -> [:d | | ed |
      ed := TextEditor openIn: d file: '/probe.txt'.
      d draw].
    'Shell : ls' -> [:d | | sh |
      sh := ShellTool openIn: d.
      typeIn value: sh input value: 'ls'.
      sh input handleKey: Key enter.
      sh waitIdle].
    'Navigateur : choisir une classe' -> [:d | | br |
      br := Browser openIn: d.
      br selectClass: OrderedCollection.
      d draw].
    'Inspecteur : un tableau' -> [:d |
      Inspector inspect: (Array with: 3 with: 'x') in: d.
      d draw].
    'Débogueur (modèle) : cadres et redémarrage' -> [:d | | frames c |
      [#(1) collect: [:x | x foo]] on: Error do: [:ex | frames := ex debugFrames].
      frames first variables size.
      c := ProbeCalc new.
      ([c loop] on: Error do: [:ex | ex restartFrom: (ex debugFrames detect: [:f | f method selector == #loop])]) = 3
        ifFalse: [self error: 'restart']]}.
  scenarios do: [:sc | | d v issue denials |
    d := Desktop on: (Screen width: 100 height: 30).
    v := Vat forHostCode: 'probe'.
    denials := both value: [issue := inVat value: v value: [sc value value: d]].
    [d windows copy do: [:w | d forceClose: w]] on: Error do: [:e | nil].
    v stop.
    report value: sc key value: issue value: denials]
]
