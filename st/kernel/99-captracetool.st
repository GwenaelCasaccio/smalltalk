"Outils réseau 5 (épique #149, #143) : l'application « Traceur CapTP » : le diagramme de séquence
 des messages entre cette VM et ses pairs (89-captrace.st). La trace tourne tant que l'outil est
 ouvert et pas suspendu (s) ; elle est bornée (anneau de 512 entrées).
 Filtres : p pair, m message (sélecteur), q question, c chaîne de causalité (un message et ce
 qu'il a provoqué), t tout montrer. v valeurs des arguments (demande explicite : par défaut,
 seulement leur forme et leur taille), r repartir de zéro, e exporter le texte, l relire, ? aide."

Application subclass: CapTraceTool [
  | window text status tracer peer selector question chain timer |
  CapTraceTool class >> appName [ ^'Traceur CapTP' ]
  CapTraceTool class >> appDescription [ ^'diagramme de séquence des envois lointains, réponses et pertes de pair ; filtres, causalité' ]
  CapTraceTool class >> appCategory [ ^'Conteneurs' ]
  CapTraceTool class >> isSingleInstance [ ^true ]
  CapTraceTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :blk | (a name: n label: l do: blk) category: 'Trace'; yourself].
    act value: #suspendTrace value: 'Suspendre ou reprendre la trace' value: [:t | t toggle].
    act value: #exportTrace value: 'Exporter le texte' value: [:t | t export].
    act value: #filterPeer value: 'Pair…' value: [:t | t askPeer].
    act value: #filterSelector value: 'Message (sélecteur)…' value: [:t | t askSelector].
    act value: #filterQuestion value: 'Question…' value: [:t | t askQuestion].
    act value: #filterChain value: 'Causalité d''un message…' value: [:t | t askChain].
    act value: #showAll value: 'Tout montrer' value: [:t | t showAll].
    act value: #showValues value: 'Valeurs des arguments (ou formes)' value: [:t | t toggleValues].
    act value: #clearTrace value: 'Repartir de zéro' value: [:t | t clear].
    act value: #refresh value: 'Lire de nouveau' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  CapTraceTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('s' #suspendTrace) #('e' #exportTrace) #('p' #filterPeer) #('m' #filterSelector) #('q' #filterQuestion) #('c' #filterChain)
      #('t' #showAll) #('v' #showValues) #('r' #clearTrace) #('l' #refresh) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  CapTraceTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    tracer := CapTracer new.
    text := TextView new.
    text readOnly: true.
    status := NodeToolStatus new tool: self.
    window := self open: ((SplitView vertical: {text. status}) weights: #(1 -1); yourself) title: 'Traceur CapTP'.
    window menuBlock: [self contextMenuEntries].
    window onClose: [:w | tracer stop. timer isNil ifFalse: [timer cancel]].
    window focusView: text.
    tracer start.
    timer := desktop every: 1000 do: [self postQuiet: [self refreshIfChanged]].
    self refresh.
    ^self
  ]
  window [ ^window ]
  text [ ^text ]
  tracer [ ^tracer ]
  "les entrées retenues par les filtres"
  entries [ ^tracer select: tracer entries peer: peer selector: selector question: question chain: chain ]
  filterText [
    | w |
    w := WriteStream on: String new.
    peer isNil ifFalse: [w nextPutAll: ' pair '; nextPutAll: peer].
    selector isNil ifFalse: [w nextPutAll: ' message '; nextPutAll: selector].
    question isNil ifFalse: [w nextPutAll: ' question '; print: question].
    chain isNil ifFalse: [w nextPutAll: ' causalité de #'; print: chain].
    ^w contents
  ]
  refreshIfChanged [ (text propertyAt: #shownTotal) = tracer total ifFalse: [self refresh] ]
  refresh [
    | es |
    es := self entries.
    text text: (es isEmpty ifTrue: ['(aucun message' , (self filterText isEmpty ifTrue: [''] ifFalse: [' pour ce filtre']) , ')'] ifFalse: [tracer diagramOf: es]).
    text propertyAt: #shownTotal put: tracer total.
    text invalidate.
    desktop invalidate
  ]
  statusText [
    ^(tracer isRunning ifTrue: ['trace'] ifFalse: ['suspendue']) , ' · ' , tracer total printString , ' message(s)'
      , (self filterText isEmpty ifTrue: [''] ifFalse: [' · filtre :' , self filterText])
      , ' · s suspendre · p m q c filtres · t tout · v valeurs · e exporter · ? aide'
  ]
  toggle [
    tracer isRunning ifTrue: [tracer stop. desktop message: 'Trace suspendue'] ifFalse: [tracer start. desktop message: 'Trace reprise'].
    self refresh
  ]
  clear [ tracer clear. self refresh ]
  toggleValues [
    tracer showValues: tracer showValues not.
    desktop message: (tracer showValues ifTrue: ['Valeurs des arguments montrées (messages suivants)'] ifFalse: ['Formes des arguments seulement'])
  ]
  showAll [ peer := nil. selector := nil. question := nil. chain := nil. self refresh ]
  peer: aName [ peer := aName isEmpty ifTrue: [nil] ifFalse: [aName]. self refresh ]
  selector: aString [ selector := aString isEmpty ifTrue: [nil] ifFalse: [aString]. self refresh ]
  question: n [ question := n. self refresh ]
  chain: n [ chain := n. self refresh ]
  askPeer [ desktop prompt: 'Pair (nom du nœud) :' initial: (peer ifNil: ['']) then: [:s | self peer: s trimSeparators] ]
  askSelector [ desktop prompt: 'Sélecteur :' initial: (selector ifNil: ['']) then: [:s | self selector: s trimSeparators] ]
  askQuestion [ desktop prompt: 'Numéro de question :' initial: '' then: [:s | self question: s trimSeparators asInteger] ]
  askChain [ desktop prompt: 'Numéro du message (#…) :' initial: '' then: [:s | self chain: (self numberIn: s)] ]
  "le numéro d'un message tapé « 12 » ou « #12 »"
  numberIn: aString [
    | t |
    t := aString trimSeparators.
    (t notEmpty and: [t first = $#]) ifTrue: [t := t copyFrom: 2 to: t size].
    ^t asInteger
  ]
  "le texte affiché, dans une fenêtre à part (sélection, copie)"
  exportText [ ^'Traceur CapTP' , self filterText , String lf , (tracer diagramOf: self entries) ]
  export [ ResultViewer open: self exportText title: 'Trace CapTP' in: desktop ]
  help [
    ResultViewer open: 'Traceur CapTP : les messages entre cette VM et ses pairs, une colonne par participant (ici, puis les pairs), une ligne par message.
─▶ envoi lointain (q : numéro de la question) · ┄▶ envoi à une promesse avant sa résolution · ◀─ message reçu
réponse résolue / rompue · ● pair vu · ✕ pair perdu · ← #n : la cause (le message dont le traitement l''a fait)
s suspendre / reprendre · p pair · m message · q question · c causalité d''un message · t tout montrer
v valeurs des arguments (par défaut seulement leur forme et leur taille : ils peuvent porter des secrets)
r repartir de zéro · e exporter le texte · l relire
La trace est bornée (512 messages) et coupée à la fermeture (aucun coût sans elle). Guide : docs/distribution.md.' title: 'Aide : Traceur CapTP' in: desktop
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array CapTracer NodeToolStatus ResultViewer SplitView String TextView WriteStream"
