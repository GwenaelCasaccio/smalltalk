"Outils réseau 7 (épique #149, #146) : l'application « Réflecteur », tableau de bord des
 réflecteurs de cette VM (89-reflector.st) : un arbre réflecteur → salles → participants. Pour une
 salle : participants, entrées et octets (total, et débit par seconde entre deux lectures), envois
 directs (les instantanés passent par eux : le réflecteur n'en garde aucun), numéro et heure du
 flot. Pour un participant : arrivée, entrées soumises et octets. Jamais le contenu d'un message
 (chiffré de bout en bout quand la salle a un secret). La persistance d'une session est chez ses
 participants (ReplicatedSession savedData), pas dans le réflecteur.
 f fermer la salle (tous ses participants déconnectés), d déconnecter le participant, l relire,
 ? aide ; relu chaque seconde."

Object subclass: ReflectorItem [
  | reflector room member |
  ReflectorItem class >> reflector: r [ ^self new setReflector: r room: nil member: nil ]
  ReflectorItem class >> reflector: r room: aRoom [ ^self new setReflector: r room: aRoom member: nil ]
  ReflectorItem class >> reflector: r room: aRoom member: m [ ^self new setReflector: r room: aRoom member: m ]
  setReflector: r room: aRoom member: m [ reflector := r. room := aRoom. member := m ]
  reflector [ ^reflector ]
  room [ ^room ]
  member [ ^member ]
  isReflector [ ^room isNil ]
  isRoom [ ^room notNil and: [member isNil] ]
  isMember [ ^member notNil ]
  key [ ^member notNil ifTrue: [member] ifFalse: [room notNil ifTrue: [room] ifFalse: [reflector]] ]
  children [
    self isReflector ifTrue: [^(reflector rooms asSortedCollection: [:a :b | a name <= b name]) asArray collect: [:r | ReflectorItem reflector: reflector room: r]].
    self isRoom ifTrue: [^room members collect: [:m | ReflectorItem reflector: reflector room: room member: m]].
    ^#()
  ]
  "libellé ; rates : débits par salle (messages/s, octets/s), d'après la lecture précédente"
  labelWith: rates [
    | w r |
    w := WriteStream on: String new.
    self isReflector ifTrue: [
      w nextPutAll: 'réflecteur '; print: reflector rooms size; nextPutAll: ' salle(s)'.
      reflector isListening ifFalse: [w nextPutAll: ' (en mémoire)'].
      ^w contents].
    self isRoom ifTrue: [
      r := rates at: room ifAbsent: [{0. 0}].
      w nextPutAll: room name; nextPutAll: '  '; print: room members size; nextPutAll: ' client(s)  '
        ; print: (r at: 1); nextPutAll: ' msg/s  '; nextPutAll: (ReflectorItem bytes: (r at: 2)); nextPutAll: '/s'.
      ^w contents].
    w nextPutAll: 'client '; print: member id; nextPutAll: '  '; print: member messageCount; nextPutAll: ' msg  '; nextPutAll: (ReflectorItem bytes: member byteCount).
    ^w contents
  ]
  ReflectorItem class >> bytes: n [
    n < 10000 ifTrue: [^n printString , ' o'].
    n < 10000000 ifTrue: [^(n quo: 1024) printString , ' Ko'].
    ^(n quo: 1048576) printString , ' Mo'
  ]
  ReflectorItem class >> ago: us now: now [
    | s |
    s := (now - us) quo: 1000000.
    s < 120 ifTrue: [^'il y a ' , s printString , ' s'].
    ^'il y a ' , (s quo: 60) printString , ' min'
  ]
  reportWith: rates [
    | w now r |
    w := WriteStream on: String new.
    now := reflector now.
    self isReflector ifTrue: [
      w nextPutAll: 'Réflecteur'; nl;
        nextPutAll: 'Écoute : '; nextPutAll: (reflector isListening ifTrue: ['oui'] ifFalse: ['non (transports en mémoire)']); nl;
        nextPutAll: 'Salles : '; print: reflector rooms size; nextPutAll: ' / '; print: reflector maxRooms; nl;
        nextPutAll: 'Participants par salle : '; print: reflector maxMembers; nextPutAll: ' au plus'; nl;
        nextPutAll: 'Tops : toutes les '; print: reflector tickMs; nextPutAll: ' ms'; nl;
        nextPutAll: 'Connexions refusées : '; print: reflector refusedCount; nl.
      ^w contents].
    self isRoom ifTrue: [
      r := rates at: room ifAbsent: [{0. 0}].
      w nextPutAll: 'Salle '; nextPutAll: room name; nl;
        nextPutAll: 'Créée '; nextPutAll: (ReflectorItem ago: room createdAt now: now); nl;
        nextPutAll: 'Participants : '; print: room members size; nextPutAll: ' ('; nextPutAll: ((room members collect: [:m | m id printString]) inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , ' ' , b]]); nextPutAll: ')'; nl;
        nextPutAll: 'Entrées : '; print: room messageCount; nextPutAll: ' ('; nextPutAll: (ReflectorItem bytes: room byteCount); nextPutAll: ')'; nl;
        nextPutAll: 'Débit : '; print: (r at: 1); nextPutAll: ' msg/s, '; nextPutAll: (ReflectorItem bytes: (r at: 2)); nextPutAll: '/s'; nl;
        nextPutAll: 'Envois directs (instantanés pour les arrivants) : '; print: room directCount; nl;
        nextPutAll: 'Flot : numéro '; print: room seq; nextPutAll: ', heure '; print: (room lastTime quo: 1000); nextPutAll: ' ms'; nl;
        nextPutAll: 'Instantanés gardés : aucun (le réflecteur ne garde pas l''état)'; nl;
        nextPutAll: 'Persistance : chez les participants (session sauvée)'; nl;
        nextPutAll: 'Contenu des messages : jamais montré (chiffré de bout en bout quand la salle a un secret)'; nl.
      ^w contents].
    w nextPutAll: 'Participant '; print: member id; nextPutAll: ' de la salle '; nextPutAll: room name; nl;
      nextPutAll: 'Arrivé '; nextPutAll: (ReflectorItem ago: member joinedAt now: now); nl;
      nextPutAll: 'Entrées soumises : '; print: member messageCount; nextPutAll: ' ('; nextPutAll: (ReflectorItem bytes: member byteCount); nextPutAll: ')'; nl.
    ^w contents
  ]
]

Application subclass: ReflectorTool [
  | window tree info status rates last timer |
  ReflectorTool class >> appName [ ^'Réflecteur' ]
  ReflectorTool class >> appDescription [ ^'tableau de bord des réflecteurs : salles, clients, débits ; fermer une salle, déconnecter un client' ]
  ReflectorTool class >> appCategory [ ^'Conteneurs' ]
  ReflectorTool class >> isSingleInstance [ ^true ]
  ReflectorTool class >> defineActions: a [
    | act onTree |
    super defineActions: a.
    onTree := [:t | t window focusView == t tree].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Réflecteur'; yourself) enabled: onTree; yourself].
    act value: #closeRoom value: 'Fermer la salle…' value: [:t | t closeRoom].
    act value: #disconnectMember value: 'Déconnecter le client…' value: [:t | t disconnectMember].
    act value: #refresh value: 'Lire de nouveau' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  ReflectorTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('f' #closeRoom) #('d' #disconnectMember) #('l' #refresh) #('?' #help)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  ReflectorTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    rates := IdentityDictionary new.
    last := IdentityDictionary new.
    tree := Tree roots: #() children: [:x | x children].
    tree labelBlock: [:x | x labelWith: rates].
    tree keyBlock: [:x | x key].
    tree on: #highlighted do: [:m | self showItem].
    info := TextView new.
    info readOnly: true.
    status := NodeToolStatus new tool: self.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {tree. info}) weights: #(1 1); yourself. status}) weights: #(1 -1); yourself)
      title: 'Réflecteur'.
    window menuBlock: [self contextMenuEntries].
    window onClose: [:w | timer isNil ifFalse: [timer cancel]].
    window focusView: tree.
    self refresh.
    tree expandToDepth: 2.
    self showItem.
    timer := desktop every: 1000 do: [self postQuiet: [self tick]].
    ^self
  ]
  window [ ^window ]
  tree [ ^tree ]
  info [ ^info ]
  item [ ^tree selectedNode ]
  rates [ ^rates ]
  "débits : différence des compteurs depuis la lecture précédente (horloge du réflecteur)"
  sample [
    | now |
    NetWatch reflectors do: [:r |
      now := r now.
      r rooms do: [:room | | prev dt |
        prev := last at: room ifAbsent: [nil].
        prev isNil ifFalse: [
          dt := now - (prev at: 1).
          dt > 0 ifTrue: [rates at: room put: {(room messageCount - (prev at: 2)) * 1000000 quo: dt. (room byteCount - (prev at: 3)) * 1000000 quo: dt}]].
        last at: room put: {now. room messageCount. room byteCount}]].
    "les salles disparues sont oubliées"
    (last keys reject: [:room | NetWatch reflectors anySatisfy: [:r | r rooms includes: room]]) do: [:room |
      last removeKey: room. rates removeKey: room ifAbsent: [nil]]
  ]
  tick [ self sample. self refresh ]
  refresh [
    tree roots: (NetWatch reflectors collect: [:r | ReflectorItem reflector: r]) asArray.
    self showItem
  ]
  showItem [
    | x |
    x := self item.
    info text: (x isNil
      ifTrue: ['Aucun réflecteur dans cette VM : en créer un (Reflector new listenOn: port) dans un Workspace']
      ifFalse: [x reportWith: rates]).
    tree invalidate.
    desktop invalidate
  ]
  statusText [
    ^(NetWatch reflectors inject: 0 into: [:a :r | a + r rooms size]) printString , ' salle(s) · f fermer la salle · d déconnecter le client · l relire · ? aide'
  ]
  closeRoom [
    | x |
    x := self item.
    (x notNil and: [x isReflector not]) ifFalse: [^desktop message: 'Choisir une salle'].
    desktop confirm: 'Fermer la salle ' , x room name , ' (' , x room members size printString , ' client(s) déconnecté(s)) ?' then: [:ok |
      ok ifTrue: [x room closeAll. desktop message: 'Salle fermée : ' , x room name. self refresh]]
  ]
  disconnectMember [
    | x |
    x := self item.
    (x notNil and: [x isMember]) ifFalse: [^desktop message: 'Choisir un client'].
    desktop confirm: 'Déconnecter le client ' , x member id printString , ' de la salle ' , x room name , ' ?' then: [:ok |
      ok ifTrue: [x member disconnect. desktop message: 'Client déconnecté : ' , x member id printString. self refresh]]
  ]
  help [
    ResultViewer open: 'Réflecteur : les réflecteurs de cette VM, leurs salles et leurs clients.
Salle : clients, entrées et octets (total et débit par seconde), envois directs (instantanés pour les arrivants), numéro et heure du flot.
Le réflecteur ne garde ni instantané ni état : la persistance d''une session est chez ses participants. Le contenu des messages n''est jamais montré.
f fermer la salle (tous ses clients déconnectés) · d déconnecter un client · l relire (et chaque seconde)
Le réflecteur du relais de la page (node wasm/relay.mjs) a son journal (--verbose). Guide : docs/croquet.md.' title: 'Aide : Réflecteur' in: desktop
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array IdentityDictionary NetWatch NodeToolStatus Object ResultViewer SplitView String TextView Tree
  WriteStream"
