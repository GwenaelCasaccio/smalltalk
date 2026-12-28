"Outils réseau 2 (épique #149, #145) : l'application « Moniteur de session », l'état d'une session
 répliquée (89-replicasession.st) et surtout ses divergences. À gauche les sessions de la VM
 (d'après le tas), à droite pour la session choisie : salle, participants, heure du réflecteur,
 débit, chiffrement, âge de la réplique, période des empreintes, divergences et reprises, puis les
 empreintes des répliques côte à côte (la nôtre et celles des autres, par numéro du flot ; ≠ :
 différente de la nôtre).
 Actions : c comparer maintenant (une entrée du flot : toutes les répliques prennent leur empreinte
 au même point), p prendre un instantané (gardé par l'outil : taille, heure), q quitter la session,
 l relire, ? aide. Relu à chaque seconde et à chaque divergence (NetWatch).
 Les empreintes des autres viennent du flot, déjà lues par un format vérifié (Wire) ; l'outil ne
 montre jamais le contenu des entrées."

Application subclass: SessionMonitor [
  | window list info status lastCounts snapshots timer |
  SessionMonitor class >> appName [ ^'Moniteur de session' ]
  SessionMonitor class >> appDescription [ ^'sessions répliquées : participants, débit, empreintes côte à côte, divergences' ]
  SessionMonitor class >> appCategory [ ^'Conteneurs' ]
  SessionMonitor class >> isSingleInstance [ ^true ]
  SessionMonitor class >> defineActions: a [
    | act onList |
    super defineActions: a.
    onList := [:t | t window focusView == t list].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Session'; yourself) enabled: onList; yourself].
    act value: #checkDigests value: 'Comparer les empreintes maintenant' value: [:t | t checkNow].
    act value: #takeSnapshot value: 'Prendre un instantané' value: [:t | t takeSnapshot].
    act value: #leaveSession value: 'Quitter la session…' value: [:t | t leave].
    act value: #recordFlow value: 'Enregistrer le flot (ou arrêter)' value: [:t | t toggleRecording].
    act value: #timeTravel value: 'Voyage dans le temps' value: [:t | t timeTravel].
    act value: #refresh value: 'Lire de nouveau' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  SessionMonitor class >> defineKeys: k [
    super defineKeys: k.
    #(#('c' #checkDigests) #('p' #takeSnapshot) #('q' #leaveSession) #('e' #recordFlow) #('v' #timeTravel) #('l' #refresh) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  SessionMonitor class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  "ouvert sur une session (menu d'une application partagée)"
  SessionMonitor class >> openOn: aSession in: aDesktop [
    | m |
    m := self openIn: aDesktop.
    m sync: [m select: aSession].
    ^m
  ]
  "une empreinte en court (8 caractères)"
  SessionMonitor class >> short: aDigest [
    | s |
    aDigest isNil ifTrue: [^'—'].
    s := aDigest isString ifTrue: [aDigest] ifFalse: [aDigest printString].
    ^s size > 8 ifTrue: [s copyFrom: 1 to: 8] ifFalse: [s]
  ]
  "description de la session (texte du volet de droite) ; rate : événements par seconde ou nil ;
   snap : {heure. taille} du dernier instantané pris par l'outil, ou nil"
  SessionMonitor class >> reportOf: s rate: rate snapshot: snap [
    | w ps ks age |
    w := WriteStream on: String new.
    w nextPutAll: 'Salle : '; nextPutAll: (s room ifNil: ['?']); nextPutAll: (s isEncrypted ifTrue: [' (chiffrée)'] ifFalse: [' (en clair)']); nl.
    w nextPutAll: 'État : '; nextPutAll: (self stateName: s state); nextPutAll: ' · participant n° '; print: s client id; nl.
    ps := s participants.
    w nextPutAll: 'Participants ('; print: ps size; nextPutAll: ') : '.
    ps do: [:p | w print: p] separatedBy: [w nextPutAll: ', '].
    w nl.
    w nextPutAll: 'Heure du réflecteur : '; print: (s reflectorTime quo: 1000); nextPutAll: ' ms · flot n° '; print: s lastSeq; nl.
    w nextPutAll: 'Débit : '; nextPutAll: (rate isNil ifTrue: ['—'] ifFalse: [rate printString , ' événement(s)/s']).
    w nextPutAll: ' · '; print: s eventCount; nextPutAll: ' reçu(s)'; nl.
    age := s replicaAgeMs.
    w nextPutAll: 'Réplique : '; nextPutAll: (age isNil ifTrue: ['aucune'] ifFalse: ['depuis ' , (SupervisorItem ago: age)]).
    w nextPutAll: ' · empreintes tous les '; print: s digestEvery; nextPutAll: ' événements'; nl.
    w nextPutAll: 'Divergences : '; print: s divergences; nextPutAll: ' · reprises : '; print: s resyncs.
    s lastError isNil ifFalse: [w nextPutAll: ' · '; nextPutAll: s lastError].
    w nl.
    s recording isNil ifFalse: [
      w nextPutAll: 'Enregistrement : '; print: s recording size; nextPutAll: ' événement(s) depuis le n° '; print: s recording startSeq.
      w nextPutAll: (s isRecording ifTrue: [' (en cours)'] ifFalse: [' (' , s recording stopReason , ')']); nl].
    snap isNil ifFalse: [
      w nextPutAll: 'Instantané pris il y a '; nextPutAll: (SupervisorItem ago: Delay millisecondClock - (snap at: 1)).
      w nextPutAll: ' ('; print: (snap at: 2); nextPutAll: ' octets)'; nl].
    w nl; nextPutAll: 'Empreintes'; nl.
    ks := self digestKeysOf: s.
    ks isEmpty ifTrue: [^w nextPutAll: '  (aucune encore)'; nl; contents].
    w nextPutAll: (self pad: 'n°' to: 8); nextPutAll: (self pad: 'ici' to: 10).
    (self peersOf: s) do: [:p | w nextPutAll: (self pad: 'n° ' , p printString to: 12)].
    w nl.
    ks do: [:k | | mine |
      mine := s digests at: k ifAbsent: [nil].
      w nextPutAll: (self pad: k printString to: 8); nextPutAll: (self pad: (self short: mine) to: 10).
      (self peersOf: s) do: [:p | | d |
        d := (s peerDigests at: p ifAbsent: [Dictionary new]) at: k ifAbsent: [nil].
        w nextPutAll: (self pad: ((d notNil and: [mine notNil and: [d ~= mine]]) ifTrue: ['≠ '] ifFalse: ['']) , (self short: d) to: 12)].
      w nl].
    ^w contents
  ]
  SessionMonitor class >> peersOf: s [ ^s peerDigests keys asSortedCollection asArray ]
  "numéros du flot qui ont une empreinte (la nôtre ou d'un autre), du plus récent au plus ancien"
  SessionMonitor class >> digestKeysOf: s [
    | ks |
    ks := Set withAll: s digests keys.
    s peerDigests do: [:t | ks addAll: t keys].
    ^(ks asSortedCollection: [:a :b | a >= b]) asArray
  ]
  SessionMonitor class >> pad: aString to: n [
    | c |
    c := Utf8 columnsOf: aString.
    ^c >= n ifTrue: [aString , ' '] ifFalse: [aString , (String new: n - c withAll: $ )]
  ]
  SessionMonitor class >> stateName: aSymbol [
    aSymbol = #ready ifTrue: [^'prête'].
    aSymbol = #joining ifTrue: [^'en attente de l''instantané'].
    ^'fermée'
  ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    lastCounts := IdentityDictionary new.
    snapshots := IdentityDictionary new.
    list := ListView new.
    list displayBlock: [:s | (s room ifNil: ['session']) , '  ' , (SessionMonitor stateName: s state) , (s divergences > 0 ifTrue: ['  ≠ ' , s divergences printString] ifFalse: [''])].
    list onSelect: [:s | self showSession].
    info := TextView new.
    info readOnly: true.
    status := NodeToolStatus new tool: self.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {list. info}) weights: #(1 3); yourself. status}) weights: #(1 -1); yourself)
      title: 'Moniteur de session'.
    window menuBlock: [self contextMenuEntries].
    window onClose: [:w | NetWatch unsubscribe: self. timer isNil ifFalse: [timer cancel]].
    window focusView: list.
    NetWatch subscribe: self.
    timer := desktop every: 1000 do: [self post: [self refresh]].
    self refresh.
    ^self
  ]
  window [ ^window ]
  list [ ^list ]
  info [ ^info ]
  session [ ^list selectedItem ]
  select: aSession [ self refresh. list selectItem: aSession. self showSession ]
  activated [ super activated. list isNil ifFalse: [self refresh] ]
  netEvent: e [ e kind == #divergence ifTrue: [self post: [self refresh]] ]
  refresh [
    | s |
    s := self session.
    list items: (NetWatch sessions reject: [:x | x state = #closed]).
    (s notNil and: [list items includes: s])
      ifTrue: [list selectItem: s]
      ifFalse: [list items isEmpty ifFalse: [list selection: 1]].
    self showSession
  ]
  "événements par seconde depuis la relecture précédente de cette session"
  rateOf: s [
    | now prev r |
    now := {Delay millisecondClock. s eventCount}.
    prev := lastCounts at: s ifAbsent: [nil].
    lastCounts at: s put: now.
    prev isNil ifTrue: [^nil].
    (now at: 1) - (prev at: 1) < 200 ifTrue: [^nil].
    r := ((now at: 2) - (prev at: 2)) * 1000 quo: ((now at: 1) - (prev at: 1)).
    ^r
  ]
  showSession [
    | s |
    list computeLabels.
    s := self session.
    info text: (s isNil
      ifTrue: ['Aucune session répliquée ouverte dans cette VM (ReplicatedSession join: … at: …, ou une application partagée)']
      ifFalse: [SessionMonitor reportOf: s rate: (self rateOf: s) snapshot: (snapshots at: s ifAbsent: [nil])]).
    desktop invalidate
  ]
  statusText [
    ^list items size printString , ' session(s) · c comparer · p instantané · e enregistrer · v voyager · q quitter · l relire · ? aide'
  ]
  needSession [
    self session isNil ifTrue: [desktop message: 'Choisir une session'. ^false].
    ^true
  ]
  checkNow [
    self needSession ifFalse: [^nil].
    self session isReady ifFalse: [^desktop message: 'La session attend son instantané'].
    self session checkNow.
    desktop message: 'Comparaison demandée au numéro suivant du flot'
  ]
  "instantané de la réplique (savedData : compressé, scellé si la salle est chiffrée), gardé par
   l'outil ; le prendre arrête la réplique le temps de la copie : dans un calcul"
  takeSnapshot [
    | s |
    self needSession ifFalse: [^nil].
    s := self session.
    s isReady ifFalse: [^desktop message: 'La session attend son instantané'].
    ToolJob run: [[s savedData] on: Error do: [:e | e]] in: desktop then: [:r |
      (r isKindOf: Exception)
        ifTrue: [desktop message: 'Erreur : ' , r messageText]
        ifFalse: [
          snapshots at: s put: {Delay millisecondClock. r size. r}.
          desktop message: 'Instantané pris : ' , r size printString , ' octets'].
      self showSession]
  ]
  "enregistrement du flot (voyage dans le temps, 89-replicarecord.st) : commencé (au plus
   MaxEvents événements) ou arrêté"
  toggleRecording [
    | s |
    self needSession ifFalse: [^nil].
    s := self session.
    s isRecording ifTrue: [s stopRecording. self showSession. ^desktop message: 'Enregistrement arrêté : ' , s recording size printString , ' événement(s)'].
    s isReady ifFalse: [^desktop message: 'La session attend son instantané'].
    ToolJob run: [[s startRecording: SessionMonitor maxEvents] on: Error do: [:e | e]] in: desktop then: [:r |
      (r isKindOf: Exception)
        ifTrue: [desktop message: 'Erreur : ' , r messageText]
        ifFalse: [desktop message: 'Enregistrement commencé au numéro ' , r startSeq printString].
      self showSession]
  ]
  SessionMonitor class >> maxEvents [ ^100000 ]
  timeTravel [
    self needSession ifFalse: [^nil].
    self session recording isNil ifTrue: [^desktop message: 'Rien d''enregistré : e pour enregistrer le flot'].
    ^TimeTravelTool openOn: self session recording in: desktop
  ]
  "le dernier instantané pris de aSession (savedData, pour ReplicatedSession resume:at:data:), ou nil"
  snapshotOf: aSession [ ^(snapshots at: aSession ifAbsent: [^nil]) at: 3 ]
  leave [
    | s |
    self needSession ifFalse: [^nil].
    s := self session.
    desktop confirm: 'Quitter la session ' , (s room ifNil: ['?']) , ' ?' then: [:ok |
      ok ifTrue: [s close. self refresh. desktop message: 'Session quittée']]
  ]
  help [
    ResultViewer open: 'Moniteur de session : les sessions répliquées de cette VM. Pour la session choisie, sa salle, ses participants, l''heure du réflecteur, le débit, le chiffrement, l''âge de la réplique et les empreintes côte à côte : la nôtre et celles des autres participants, par numéro du flot (≠ : différente de la nôtre). Une divergence avec le plus ancien présent fait reprendre la réplique de son instantané (reprises).
c : comparer les empreintes maintenant (toutes les répliques au même point du flot)
p : prendre un instantané de la réplique · q : quitter la session · l : relire
e : enregistrer le flot (ou arrêter) · v : voyage dans le temps sur l''enregistrement
Guide : docs/croquet.md.' title: 'Aide : Moniteur de session' in: desktop
  ]
]

Application extend [
  "moniteur de session sur la session répliquée de l'application (action #sessionMonitor des
   applications qui répondent à sharedSession)"
  "(seulement pour les applications qui répondent à sharedSession : Application class>>defineActions:)"
  openSessionMonitor [
    | s |
    s := self perform: #sharedSession.
    s isNil ifTrue: [^desktop message: 'Pas encore dans la session'].
    ^SessionMonitor openOn: s in: desktop
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Delay Dictionary Error Exception IdentityDictionary ListView NetWatch NodeToolStatus
  ResultViewer Set SplitView String SupervisorItem TextView TimeTravelTool ToolJob Utf8 WriteStream"
