"Outils réseau 3 (épique #149, #147) : l'application « Voyage dans le temps », sur un
 enregistrement du flot d'une session (89-replicarecord.st), ouverte depuis le moniteur de session
 (e enregistrer, v voyager). À gauche les événements enregistrés (départ = l'instantané ; une
 entrée n'est montrée que par sa taille), à droite la réplique rejouée à la position choisie.
 Entrée : rejouer jusqu'à l'événement choisi et montrer le modèle ; d empreinte ; h aller à une
 heure ; c comparer à l'enregistrement d'un autre participant (dichotomie sur les empreintes :
 premier événement fautif, et les deux modèles avant et après) ; i inspecter le rejeu ; l relire ;
 ? aide. Le rejeu se fait dans un calcul (le bureau ne bloque pas) ; la réplique rejouée est
 scellée et ne parle qu'à l'outil."

Application subclass: TimeTravelTool [
  | window list info status recording replay busy |
  TimeTravelTool class >> appName [ ^'Voyage dans le temps' ]
  TimeTravelTool class >> appDescription [ ^'rejouer une réplique enregistrée, événement par événement ; trouver le premier événement fautif' ]
  TimeTravelTool class >> appCategory [ ^'Conteneurs' ]
  TimeTravelTool class >> defineActions: a [
    | act onList |
    super defineActions: a.
    onList := [:t | t window focusView == t list].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Rejeu'; yourself) enabled: onList; yourself].
    act value: #digestReplay value: 'Empreinte de la réplique rejouée' value: [:t | t showDigest].
    act value: #gotoTime value: 'Heure…' value: [:t | t gotoTime].
    act value: #compareRecording value: 'Comparer à un autre participant…' value: [:t | t compare].
    act value: #inspectReplay value: 'Inspecter le rejeu' value: [:t | t inspectReplay].
    act value: #refresh value: 'Lire de nouveau' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  TimeTravelTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('d' #digestReplay) #('h' #gotoTime) #('c' #compareRecording) #('i' #inspectReplay) #('l' #refresh) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  TimeTravelTool class >> openOn: aRecording in: aDesktop [
    ^self runNew: [:app | app attachTo: aDesktop; openOn: aRecording] in: aDesktop
  ]
  "libellé de l'événement i (0 : l'instantané de départ) : numéro, heure, taille de l'entrée"
  TimeTravelTool class >> labelOf: i in: rec [
    | e |
    i = 0 ifTrue: [^'départ  n° ' , rec startSeq printString , '  (instantané, ' , rec snapshot size printString , ' octets)'].
    e := rec at: i.
    ^i printString , '  n° ' , (e at: 1) printString , '  ' , ((e at: 2) quo: 1000) printString , ' ms  '
      , ((e at: 3) isNil ifTrue: ['top'] ifFalse: ['entrée (' , (e at: 3) size printString , ' octets)'])
  ]
  openOn: aRecording [
    recording := aRecording.
    replay := SessionReplay on: aRecording.
    busy := false.
    list := ListView new.
    list displayBlock: [:i | TimeTravelTool labelOf: i in: recording].
    list onOpen: [:i | self replayTo: i].
    info := TextView new.
    info readOnly: true.
    status := NodeToolStatus new tool: self.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {list. info}) weights: #(2 3); yourself. status}) weights: #(1 -1); yourself)
      title: 'Voyage dans le temps'.
    window menuBlock: [self contextMenuEntries].
    window onClose: [:w | replay close].
    window focusView: list.
    self refresh.
    info text: self header , 'Entrée : rejouer jusqu''à l''événement choisi.'.
    ^self
  ]
  window [ ^window ]
  list [ ^list ]
  info [ ^info ]
  replay [ ^replay ]
  recording [ ^recording ]
  isBusy [ ^busy ]
  "les événements (l'enregistrement grandit tant qu'il est en cours)"
  refresh [
    | i |
    i := list selection max: 1.
    list items: (0 to: recording size) asArray.
    list selectSilently: (i min: list items size).
    desktop invalidate
  ]
  header [
    | w |
    w := WriteStream on: String new.
    w print: recording; nl.
    recording room isNil ifFalse: [w nextPutAll: 'Salle '; nextPutAll: recording room; nextPutAll: ' · participant n° '; print: recording participant; nl].
    w nextPutAll: 'Position : '; nextPutAll: (replay position isNil ifTrue: ['aucune réplique rejouée'] ifFalse: [TimeTravelTool labelOf: replay position in: recording]); nl; nl.
    ^w contents
  ]
  statusText [
    ^(busy == true ifTrue: ['rejeu… · '] ifFalse: ['']) , recording size printString , ' événement(s) · Entrée rejouer · d empreinte · h heure · c comparer · i inspecter · l relire · ? aide'
  ]
  "un calcul (rejeu, dichotomie) : rien d'autre en même temps"
  job: aBlock then: doneBlock [
    busy == true ifTrue: [^desktop message: 'Un rejeu est en cours'].
    busy := true.
    desktop invalidate.
    ToolJob run: [[aBlock value] on: Error do: [:e | e]] in: desktop then: [:r |
      busy := false.
      (r isKindOf: Exception)
        ifTrue: [info text: self header , 'Erreur : ' , r messageText]
        ifFalse: [doneBlock value: r].
      desktop invalidate]
  ]
  replayTo: i [
    self job: [replay stepTo: i. replay modelText] then: [:m |
      info text: self header , 'Modèle : ' , m displayString]
  ]
  showDigest [
    replay position isNil ifTrue: [^desktop message: 'Rejouer d''abord jusqu''à un événement'].
    self job: [replay digest] then: [:d | info text: self header , 'Empreinte : ' , d displayString]
  ]
  gotoTime [
    desktop prompt: 'Heure (ms du réflecteur) :' initial: ((recording timeAt: recording size) quo: 1000) printString then: [:s |
      (s trimSeparators asInteger) ifNil: [desktop message: 'Heure invalide'] ifNotNil: [:ms | self gotoTime: ms * 1000]]
  ]
  gotoTime: us [
    | i |
    i := recording indexAtTime: us.
    list selectSilently: i + 1.
    self replayTo: i
  ]
  "les enregistrements des autres participants qui commencent au même numéro"
  candidates [
    ^(NetWatch sessions collect: [:s | s recording])
      select: [:r | r notNil and: [r ~~ recording and: [r startSeq = recording startSeq]]]
  ]
  compare [
    | cs |
    cs := self candidates.
    cs isEmpty ifTrue: [^desktop message: 'Aucun autre enregistrement commencé au même numéro du flot'].
    cs size = 1 ifTrue: [^self compareWith: cs first].
    desktop prompt: 'Participant n° (' , ((cs collect: [:r | r participant printString]) inject: '' into: [:a :b | a , ' ' , b]) , ') :' initial: '' then: [:s | | r |
      r := cs detect: [:x | x participant printString = s trimSeparators] ifNone: [nil].
      r isNil ifTrue: [desktop message: 'Pas d''enregistrement de ce participant'] ifFalse: [self compareWith: r]]
  ]
  "dichotomie, puis les deux modèles avant et après le premier événement fautif"
  compareWith: other [
    self job: [| k a b |
      k := SessionReplay firstDivergenceOf: recording and: other.
      k isNil
        ifTrue: [nil]
        ifFalse: [
          a := SessionReplay on: recording. b := SessionReplay on: other.
          [{k.
            k = 0 ifTrue: ['—'] ifFalse: [(a stepTo: k - 1; modelText)]. k = 0 ifTrue: ['—'] ifFalse: [(b stepTo: k - 1; modelText)].
            a stepTo: k; modelText. b stepTo: k; modelText}] ensure: [a close. b close]]]
      then: [:r | | w |
        w := WriteStream on: String new.
        w nextPutAll: self header.
        r isNil
          ifTrue: [w nextPutAll: 'Aucune divergence avec le participant n° '; print: other participant; nextPutAll: ' sur les événements communs.']
          ifFalse: [
            w nextPutAll: 'Premier événement fautif : '; nextPutAll: (TimeTravelTool labelOf: (r at: 1) in: recording); nl.
            w nextPutAll: '(participant n° '; print: other participant; nextPutAll: ')'; nl; nl.
            w nextPutAll: 'Avant  ici : '; nextPutAll: (r at: 2) displayString; nl.
            w nextPutAll: 'Avant  lui : '; nextPutAll: (r at: 3) displayString; nl.
            w nextPutAll: 'Après  ici : '; nextPutAll: (r at: 4) displayString; nl.
            w nextPutAll: 'Après  lui : '; nextPutAll: (r at: 5) displayString; nl.
            list selectSilently: (r at: 1) + 1].
        info text: w contents]
  ]
  inspectReplay [ Inspector inspect: replay in: desktop ]
  help [
    ResultViewer open: 'Voyage dans le temps : la réplique d''une session rejouée à part depuis un enregistrement de son flot (instantané de départ et événements). Elle est scellée comme toute réplique et ne parle qu''à cet outil.
Entrée : rejouer jusqu''à l''événement choisi (en arrière : repris de l''instantané) et montrer le modèle
d : empreinte de la réplique rejouée · h : aller à une heure du réflecteur
c : comparer à l''enregistrement d''un autre participant commencé au même numéro : premier événement après lequel les répliques diffèrent (dichotomie sur les empreintes) et les deux modèles avant et après
i : inspecter le rejeu · l : relire (l''enregistrement grandit tant qu''il est en cours)
Enregistrer : touche e du moniteur de session. Guide : docs/croquet.md.' title: 'Aide : Voyage dans le temps' in: desktop
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Error Exception Inspector ListView NetWatch NodeToolStatus ResultViewer SessionReplay
  SplitView String TextView ToolJob WriteStream"
