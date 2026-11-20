"Outil « Discussion » du bureau (façon Slack) sur ChatClient : à gauche les canaux et messages
 directs (non-lus, mentions @, présence ●/○), à droite le sujet, les messages (jour, heure locale,
 auteur, texte replié à la largeur, réponses ↳, réactions, mentions en évidence ; Page↑ en haut :
 messages plus anciens) et la saisie (Entrée envoie, Maj-Entrée, Alt-Entrée ou Ctrl-Entrée (Ctrl-J) nouvelle ligne, Échap annule une
 réponse). Clic sur un message : répondre (fil), réagir, voir le fil, copier, message direct.
 Commandes : /join #canal, /leave, /topic texte, /msg pseudo texte, /list, /password ancien
 nouveau, /help. Une mention hors de la fenêtre active s'affiche dans la barre d'état. Les
 événements du client (processus lecteur) passent par la file du bureau."

"saisie : Entrée envoie (onSend:), Maj-Entrée / Alt-Entrée / Ctrl-Entrée / Ctrl-J nouvelle ligne, Échap → onCancel:, ↑ dans une saisie
 vide → onEditLast: (modifier son dernier message)"
TextView subclass: ChatInput [
  | onSend onCancel onEditLast |
  onSend: aBlock [ onSend := aBlock ]
  onCancel: aBlock [ onCancel := aBlock ]
  onEditLast: aBlock [ onEditLast := aBlock ]
  wantsTab [ ^false ]
  "saut de ligne : Maj-Entrée, Alt-Entrée, Ctrl-Entrée (distinguée d'Entrée avec le protocole
   kitty), Ctrl-J (ce que beaucoup de terminaux envoient pour Ctrl-Entrée) ; Entrée envoie"
  handleKey: ev [
    | c |
    c := Key code: ev.
    ((c = Key enter and: [(Key shift: ev) or: [(Key alt: ev) or: [Key ctrl: ev]]]) or: [c = 106 and: [Key ctrl: ev]])
      ifTrue: [self newline. ^true].
    c = Key enter ifTrue: [ | t |
      t := self text.
      self text: ''.
      onSend isNil ifFalse: [onSend value: t].
      ^true].
    (c = Key escape and: [onCancel notNil]) ifTrue: [onCancel value. ^true].
    (c = Key up and: [onEditLast notNil and: [self text isEmpty and: [(Key ctrl: ev) not]]]) ifTrue: [onEditLast value. ^true].
    ^super handleKey: ev
  ]
]

"émoticônes : :) ;-) :D <3 :+1:… remplacés par leur emoji (UTF-8) à l'envoi et à la modification
 d'un message ; seulement un mot entier (entouré de blancs) : une adresse ou du code comme f(x:)
 n'est pas touché ; entre accents graves (`…`), rien n'est remplacé. ChatEmoji enabled: false coupe ;
 ChatEmoji at: ':-]' put: '…' ajoute."
Object subclass: ChatEmoji [
  Table := nil.
  Enabled := true.
  ChatEmoji class >> table [
    Table isNil ifTrue: [Table := self defaultTable].
    ^Table
  ]
  ChatEmoji class >> reset [ Table := nil ]
  ChatEmoji class >> at: aString put: anEmoji [ self table at: aString put: anEmoji ]
  ChatEmoji class >> enabled [ ^Enabled ~~ false ]
  ChatEmoji class >> enabled: aBoolean [ Enabled := aBoolean ]
  ChatEmoji class >> e: codePoint [ ^String fromCodePoints: {codePoint} ]
  ChatEmoji class >> defaultTable [
    | d smile wink grin tongue sad cry wow neutral confused kiss heart broken cool devil angel laugh |
    d := Dictionary new.
    smile := self e: 16r1F642. wink := self e: 16r1F609. grin := self e: 16r1F600.
    tongue := self e: 16r1F61B. sad := self e: 16r1F641. cry := self e: 16r1F622.
    wow := self e: 16r1F62E. neutral := self e: 16r1F610. confused := self e: 16r1F615.
    kiss := self e: 16r1F618. heart := self e: 16r2764. broken := self e: 16r1F494.
    cool := self e: 16r1F60E. devil := self e: 16r1F608. angel := self e: 16r1F607.
    laugh := self e: 16r1F606.
    #(':)' ':-)' '(:' '=)' ':]') do: [:k | d at: k put: smile].
    #(';)' ';-)') do: [:k | d at: k put: wink].
    #(':D' ':-D' '=D') do: [:k | d at: k put: grin].
    #('xD' 'XD') do: [:k | d at: k put: laugh].
    #(':P' ':-P' ':p' ':-p') do: [:k | d at: k put: tongue].
    #(':(' ':-(') do: [:k | d at: k put: sad].
    #(':''(' ':''-(') do: [:k | d at: k put: cry].
    #(':O' ':-O' ':o' ':-o') do: [:k | d at: k put: wow].
    #(':|' ':-|') do: [:k | d at: k put: neutral].
    #(':/' ':-/') do: [:k | d at: k put: confused].
    #(':*' ':-*') do: [:k | d at: k put: kiss].
    #('B)' 'B-)' '8)' '8-)') do: [:k | d at: k put: cool].
    #('>:)' '>:-)') do: [:k | d at: k put: devil].
    #('O:)' 'O:-)' '0:)') do: [:k | d at: k put: angel].
    d at: '<3' put: heart.
    d at: '</3' put: broken.
    "codes à la Slack (aussi ceux des réactions)"
    d at: ':+1:' put: (self e: 16r1F44D).
    d at: ':-1:' put: (self e: 16r1F44E).
    d at: ':tada:' put: (self e: 16r1F389).
    d at: ':heart:' put: heart.
    d at: ':eyes:' put: (self e: 16r1F440).
    d at: ':joy:' put: (self e: 16r1F602).
    d at: ':thinking:' put: (self e: 16r1F914).
    d at: ':smile:' put: (self e: 16r1F604).
    d at: ':wink:' put: wink.
    d at: ':cry:' put: cry.
    d at: ':fire:' put: (self e: 16r1F525).
    d at: ':rocket:' put: (self e: 16r1F680).
    d at: ':ok:' put: (self e: 16r1F44C).
    d at: ':pray:' put: (self e: 16r1F64F).
    ^d
  ]
  "un mot seul (sans blanc) : son emoji, ou le mot"
  ChatEmoji class >> forWord: aString [ ^self table at: aString ifAbsent: [aString] ]
  "le texte, chaque mot entier qui est une émoticône remplacé ; rien entre accents graves"
  ChatEmoji class >> replaceIn: aString [
    | out word code flush |
    self enabled ifFalse: [^aString].
    (aString includes: $:) | (aString includes: $;) | (aString includes: $<) | (aString includes: $)) | (aString includes: $()
      ifFalse: [^aString].
    out := WriteStream on: (String new: aString size).
    word := WriteStream on: (String new: 16).
    code := false.
    flush := [ | w |
      w := word contents.
      out nextPutAll: (code ifTrue: [w] ifFalse: [self forWord: w]).
      word := WriteStream on: (String new: 16)].
    aString do: [:c |
      c = $` ifTrue: [flush value. out nextPut: c. code := code not] ifFalse: [
        (c = Character space or: [c = Character tab or: [c = Character nl or: [c = Character cr]]])
          ifTrue: [flush value. out nextPut: c]
          ifFalse: [word nextPut: c]]].
    flush value.
    ^out contents
  ]
]

"messages d'une conversation (ou d'un fil : threadRoot)"
View subclass: ChatMessagesView [
  | tool conv threadRoot top follow rows |
  tool: aChatTool [ tool := aChatTool. top := 0. follow := true. rows := #() ]
  conversation: aConversation [ conv == aConversation ifFalse: [top := 0. follow := true]. conv := aConversation ]
  conversation [ ^conv ]
  threadRoot: aMessage [ threadRoot := aMessage ]
  canFocus [ ^false ]
  rows [ ^rows ]
  "messages montrés : fil principal, ou le message et ses réponses"
  shown [
    conv isNil ifTrue: [^#()].
    threadRoot isNil ifTrue: [^conv roots].
    ^(OrderedCollection with: ((conv messageId: threadRoot id) ifNil: [threadRoot])) addAll: (conv repliesTo: threadRoot id); yourself
  ]
  "rangées : #(genre texte message) ; genres #more #day #head #text #meta"
  buildRows: width [
    | r lastDay |
    r := OrderedCollection new.
    conv isNil ifTrue: [^r].
    (threadRoot isNil and: [conv more]) ifTrue: [r add: {#more. '… messages plus anciens (Page↑)'. nil}].
    lastDay := nil.
    self shown do: [:m | | day n |
      day := tool dayOf: m time.
      day = lastDay ifFalse: [r add: {#day. '── ' , (tool dayLabel: day) , ' ──'. nil}. lastDay := day].
      r add: {#head. (tool clock: m time) , '  ' , m author , (m edited ifTrue: ['  (modifié)'] ifFalse: ['']). m}.
      m deleted
        ifTrue: [r add: {#gone. '  (message supprimé)'. m}]
        ifFalse: [(tool wrap: m text width: (width - 2 max: 10)) do: [:l | r add: {#text. '  ' , l. m}]].
      n := conv replyCount: m id.
      (threadRoot isNil and: [n > 0]) ifTrue: [r add: {#meta. '  ↳ ' , n printString , (n = 1 ifTrue: [' réponse'] ifFalse: [' réponses']). m}].
      m reactions isEmpty ifFalse: [r add: {#meta. '  ' , (tool reactionsText: m reactions). m}]].
    ^r asArray
  ]
  maxTop [ ^rows size - bounds height max: 0 ]
  scrollBy: n [
    top := ((top + n) max: 0) min: self maxTop.
    follow := top >= self maxTop.
    (n < 0 and: [top = 0 and: [threadRoot isNil and: [conv notNil and: [conv more]]]]) ifTrue: [tool loadOlder]
  ]
  rowAt: y [ ^(top + y + 1 between: 1 and: rows size) ifTrue: [rows at: top + y + 1] ifFalse: [nil] ]
  drawOn: c [
    | t |
    t := self theme.
    rows := self buildRows: c width.
    (follow or: [top > self maxTop]) ifTrue: [top := self maxTop].
    c fill: c bounds attr: t normal.
    conv isNil ifTrue: [^c text: 'Choisir un canal à gauche.' x: 1 y: 0 width: c width - 1 attr: (Attr fg: 8)].
    0 to: (c height min: rows size - top) - 1 do: [:y | | r k a |
      r := rows at: top + y + 1.
      k := r at: 1.
      a := t normal.
      k == #day ifTrue: [a := Attr fg: 8].
      k == #gone ifTrue: [a := (Attr fg: 8) + Attr italic].
      k == #more ifTrue: [a := (Attr fg: 8) + Attr italic].
      k == #meta ifTrue: [a := Attr fg: 6].
      k == #head ifTrue: [a := (((r at: 3) author = tool nick) ifTrue: [Attr fg: 4] ifFalse: [Attr fg: 3]) + Attr bold].
      (k == #text and: [tool mentionsMe: (r at: 3)]) ifTrue: [a := (Attr fg: 11) + Attr bold].
      c text: (r at: 2) x: 0 y: y width: c width attr: a]
  ]
  handleMouse: m [
    | r |
    m isWheelUp ifTrue: [self scrollBy: -3. ^true].
    m isWheelDown ifTrue: [self scrollBy: 3. ^true].
    (m isLeft and: [m isRelease]) ifTrue: [
      r := self rowAt: m y.
      r isNil ifFalse: [
        (r at: 1) == #more ifTrue: [tool loadOlder].
        (r at: 3) isNil ifFalse: [tool messageClicked: (r at: 3) atX: self absoluteX + m x y: self absoluteY + m y]]].
    ^true
  ]
]

Application subclass: ChatTool [
  | window client sidebar messages input topicLabel status current replyTo offset openFlag |
  Tools := nil.
  ChatTool class >> appName [ ^'Discussion' ]
  ChatTool class >> appDescription [ ^'discussion façon Slack : canaux, messages directs, fils (TLS)' ]
  ChatTool class >> appCategory [ ^'Réseau' ]
  ChatTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :cat :blk | (a name: n label: l do: blk) category: cat; yourself].
    act value: #join value: 'Rejoindre un canal…' value: 'Canaux' value: [:t | t promptJoin].
    act value: #direct value: 'Message direct…' value: 'Canaux' value: [:t | t promptDirect].
    act value: #listChannels value: 'Liste des canaux' value: 'Canaux' value: [:t | t listChannels].
    act value: #leave value: 'Quitter le canal' value: 'Canaux' value: [:t | t leaveCurrent].
    act value: #topic value: 'Sujet du canal…' value: 'Canaux' value: [:t | t promptTopic].
    act value: #previousConversation value: 'Conversation précédente' value: 'Canaux' value: [:t | t cycleConversation: -1].
    act value: #nextConversation value: 'Conversation suivante' value: 'Canaux' value: [:t | t cycleConversation: 1].
    act value: #pageUp value: 'Messages plus anciens' value: 'Affichage' value: [:t | t scrollPage: -1].
    act value: #pageDown value: 'Messages plus récents' value: 'Affichage' value: [:t | t scrollPage: 1].
    act value: #reconnect value: 'Se reconnecter' value: 'Connexion' value: [:t | t reconnect].
    act value: #disconnect value: 'Se déconnecter' value: 'Connexion' value: [:t | t disconnect].
    (act value: #help value: 'Aide' value: 'Aide' value: [:t | t showHelp]) shortcutText: '/help'
  ]
  ChatTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-Up' #previousConversation) #('Ctrl-Down' #nextConversation) #('PageUp' #pageUp) #('PageDown' #pageDown))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "lancement (menu, lanceur) : serveur, port, pseudo et mot de passe demandés d'abord"
  ChatTool class >> launchIn: aDesktop [ ^self openIn: aDesktop ]
  ChatTool class >> tools [ ^Tools ifNil: [Tools := OrderedCollection new] ]
  "dernier serveur et pseudo (fichier ~/.st/chat/client : trame Wire #(hôte port pseudo))"
  ChatTool class >> settingsPath [ ^Fs expand: '~/.st/chat/client' ]
  ChatTool class >> lastSettings [
    ^[(Fs exists: self settingsPath) ifTrue: [Wire decode: (Fs read: self settingsPath)] ifFalse: [nil]]
      on: Error do: [:e | nil]
  ]
  ChatTool class >> saveSettings: anArray [
    [| dir | dir := Fs dirname: (Fs absolute: self settingsPath).
     (Fs exists: dir) ifFalse: [Mkdir new parents: dir].
     Fs write: self settingsPath with: (Wire encode: anArray)] on: Error do: [:e | nil]
  ]
  "demande serveur, port, pseudo, mot de passe, puis ouvre (les invites s'enchaînent tout de
   suite : la saisie d'avance est gardée ; l'application n'existe qu'une fois tout saisi)"
  ChatTool class >> openIn: aDesktop [
    | last |
    last := self lastSettings ifNil: [#('localhost' 7443 '')].
    aDesktop prompt: 'Serveur :' initial: (last at: 1) then: [:h |
      aDesktop prompt: 'Port :' initial: (last at: 2) printString then: [:p |
        aDesktop prompt: 'Pseudo :' initial: (last at: 3) then: [:n |
          self saveSettings: {h. p asInteger ifNil: [7443]. n}.
          self openIn: aDesktop host: h port: (p asInteger ifNil: [7443]) nick: n]]]
  ]
  "seulement le mot de passe (commande chat host:port:nick:)"
  ChatTool class >> openIn: aDesktop host: h port: p nick: n [
    aDesktop promptSecret: 'Mot de passe :' then: [:pw |
      self openIn: aDesktop client: (ChatClient host: h port: p nick: n password: pw)]
  ]
  ChatTool class >> openIn: aDesktop client: aChatClient [ ^self runNew: [:app | app openIn: aDesktop client: aChatClient] in: aDesktop ]
  openIn: aDesktop client: aChatClient [
    | right main root |
    self attachTo: aDesktop.
    client := aChatClient.
    offset := [Fs wallClock at: 3] on: Error do: [:e | 0].
    sidebar := NavList new.
    sidebar displayBlock: [:e | self sidebarLabel: e]; onOpen: [:e | self sidebarOpen: e].
    messages := ChatMessagesView new tool: self.
    topicLabel := Label new.
    topicLabel attr: Attr bold.
    input := ChatInput new.
    input onSend: [:t | self send: t]; onCancel: [self cancelReply]; onEditLast: [self editLast].
    status := StatusBar new.
    right := SplitView vertical: {topicLabel. messages. input}.
    right weights: #(-1 1 -3).
    main := SplitView horizontal: {sidebar. right}.
    main weights: #(-22 1).
    root := SplitView vertical: {main. status}.
    root weights: #(1 -1).
    window := self open: root title: 'Discussion'.
    window menuBlock: [self menuEntries].
    window onClose: [:w | client disconnect. self class tools remove: self ifAbsent: [nil]].
    window focusView: input.
    self class tools add: self.
    client onEvent: [:e :d | self post: [self event: e data: d]].
    client trust: [:fp | self askTrust: fp].
    self refresh.
    client connect.
    ^self
  ]
  window [ ^window ]
  client [ ^client ]
  input [ ^input ]
  messages [ ^messages ]
  sidebar [ ^sidebar ]
  current [ ^current ]
  replyTo [ ^replyTo ]
  nick [ ^client nick ]
  mentionsMe: aMessage [ ^aMessage author ~= client nick and: [client mentionsMe: aMessage text] ]
  "--- temps (heure locale) et texte"
  dayOf: seconds [ ^(seconds + offset) // 86400 ]
  dayLabel: day [ ^(Date fromDays: day) longString ]
  clock: seconds [
    | m two |
    two := [:n | n < 10 ifTrue: ['0' , n printString] ifFalse: [n printString]].
    m := (seconds + offset) \\ 86400 // 60.
    ^(two value: m // 60) , ':' , (two value: m \\ 60)
  ]
  "lignes de largeur w au plus (coupe aux espaces, mots trop longs coupés)"
  wrap: text width: w [
    | out |
    out := OrderedCollection new.
    text splitLines isEmpty ifTrue: [^#('')].
    (text linesWithFinal) do: [:para | | line |
      line := ''.
      para substrings do: [:word | | wd |
        wd := word.
        [(Utf8 columnsOf: wd) > w] whileTrue: [
          line isEmpty ifFalse: [out add: line. line := ''].
          out add: (wd copyFrom: 1 to: (Utf8 byteIndexOf: wd column: w)).
          wd := wd copyFrom: (Utf8 byteIndexOf: wd column: w) + 1 to: wd size].
        ((Utf8 columnsOf: line) + (Utf8 columnsOf: wd) + (line isEmpty ifTrue: [0] ifFalse: [1])) > w
          ifTrue: [out add: line. line := wd]
          ifFalse: [line := line isEmpty ifTrue: [wd] ifFalse: [line , ' ' , wd]]].
      out add: line].
    ^out
  ]
  reactionsText: reactions [
    | s |
    s := WriteStream on: String new.
    reactions do: [:r | s nextPutAll: (ChatEmoji forWord: (r at: 1)); space; print: r size - 1; nextPutAll: '  '].
    ^s contents trimSeparators
  ]
  "--- barre latérale : #(genre cible)"
  sidebarItems [
    | r |
    r := OrderedCollection new.
    r add: #(#header 'CANAUX').
    client channels do: [:t | r add: {#conv. t}].
    r add: #(#join nil).
    r add: #(#header 'MESSAGES DIRECTS').
    client directs do: [:t | r add: {#conv. t}].
    r add: #(#direct nil).
    r add: #(#header 'EN LIGNE').
    client online do: [:n | n = client nick ifFalse: [r add: {#user. n}]].
    ^r asArray
  ]
  sidebarLabel: e [
    | k c u |
    k := e at: 1.
    k == #header ifTrue: [^e at: 2].
    k == #join ifTrue: [^'  + rejoindre un canal'].
    k == #direct ifTrue: [^'  + message direct'].
    k == #user ifTrue: [^'  ● ' , (e at: 2)].
    c := client conversation: (e at: 2).
    u := c unread > 0 ifTrue: [' (' , c unread printString , (c mentions > 0 ifTrue: [' @'] ifFalse: ['']) , ')'] ifFalse: [''].
    ^((e at: 2) = current ifTrue: ['▸ '] ifFalse: ['  ']) ,
      (c isChannel ifTrue: [e at: 2] ifFalse: [((client isOnline: ((e at: 2) copyFrom: 2 to: (e at: 2) size)) ifTrue: ['● '] ifFalse: ['○ ']) , ((e at: 2) copyFrom: 2 to: (e at: 2) size)]) , u
  ]
  sidebarOpen: e [
    | k |
    k := e at: 1.
    k == #conv ifTrue: [^self select: (e at: 2)].
    k == #join ifTrue: [^self promptJoin].
    k == #direct ifTrue: [^self promptDirect].
    k == #user ifTrue: [^self select: (client direct: (e at: 2))]
  ]
  promptJoin [ desktop prompt: 'Rejoindre le canal :' initial: '#' then: [:t | t size > 1 ifTrue: [self join: t]] ]
  promptDirect [ desktop prompt: 'Message direct à :' initial: '' then: [:n | n isEmpty ifFalse: [self select: (client direct: n trimSeparators)]] ]
  join: t [ | n | n := (t at: 1) = $# ifTrue: [t] ifFalse: ['#' , t]. client join: n. current := n. client active: n. self refresh ]
  "--- conversation affichée"
  select: target [
    current := target.
    client active: target.
    replyTo := nil.
    (client conversation: target) loaded ifFalse: [[client history: target] on: Error do: [:e | nil]].
    window focusView: input.
    self refresh
  ]
  refresh [
    | c total |
    sidebar items: self sidebarItems.
    c := current isNil ifTrue: [nil] ifFalse: [client conversation: current].
    messages conversation: c.
    topicLabel text: (c isNil
      ifTrue: ['']
      ifFalse: [current , (c topic isEmpty ifTrue: [''] ifFalse: [' — ' , c topic]) ,
        (c isChannel ifTrue: ['  (' , c members size printString , (c members size = 1 ifTrue: [' membre)'] ifFalse: [' membres)'])] ifFalse: [''])]).
    status left: (replyTo notNil
      ifTrue: ['↳ réponse à ' , replyTo author , ' : ' , (replyTo text copyFrom: 1 to: (replyTo text size min: 40)) , '  (Échap : annuler)']
      ifFalse: [self stateText]).
    status right: client nick , '@' , client address.
    total := client conversations inject: 0 into: [:a :x | a + x unread].
    window title: (total > 0 ifTrue: ['Discussion (' , total printString , ')'] ifFalse: ['Discussion']).
    desktop invalidate
  ]
  stateText [
    | s |
    s := client state.
    s == #connected ifTrue: [^'connecté' , (client serverName ifNil: [''] ifNotNil: [:n | ' à ' , n])].
    s == #connecting ifTrue: [^'connexion…'].
    s == #waiting ifTrue: [^'reconnexion bientôt' , (client lastError ifNil: [''] ifNotNil: [:e | ' (' , e , ')'])].
    s == #refused ifTrue: [^'refusé : ' , (client lastError ifNil: ['?'])].
    ^'déconnecté' , (client lastError ifNil: [''] ifNotNil: [:e | ' (' , e , ')'])
  ]
  "--- événements du client (dans l'interface)"
  event: e data: d [
    e == #state ifTrue: [(d == #connected and: [current isNil and: [client channels notEmpty]]) ifTrue: [^self select: client channels first]].
    e == #mention ifTrue: [desktop active == window ifFalse: [desktop message: 'Mention de ' , d author , ' dans ' , d target , ' : ' , d text]].
    e == #error ifTrue: [desktop message: 'Discussion : ' , d printString].
    e == #ok ifTrue: [desktop message: 'Discussion : ' , d].
    e == #left ifTrue: [d = current ifTrue: [current := nil]].
    e == #channels ifTrue: [^self showChannels: d].
    self refresh
  ]
  showChannels: list [
    | entries |
    entries := list collect: [:c | ((c at: 1) , '  ' , (c at: 3) printString , ((c at: 3) = 1 ifTrue: [' membre'] ifFalse: [' membres']) , ((c at: 2) isEmpty ifTrue: [''] ifFalse: ['  — ' , (c at: 2)])) -> [self join: (c at: 1)]].
    entries isEmpty ifTrue: [^desktop message: 'Aucun canal'].
    desktop openMenu: entries atX: window bounds x + 2 y: window bounds y + 2
  ]
  "--- envoi et commandes"
  send: text [
    | t |
    t := text trimSeparators.
    t isEmpty ifTrue: [^self].
    (t at: 1) = $/ ifTrue: [^self command: t].
    current isNil ifTrue: [^desktop message: 'Choisir un canal'].
    [client post: (ChatEmoji replaceIn: text) to: current replyTo: (replyTo isNil ifTrue: [nil] ifFalse: [replyTo id])]
      on: Error do: [:e | desktop message: 'Non envoyé : ' , e messageText].
    replyTo := nil.
    self refresh
  ]
  command: line [ [self runCommand: line] on: Error do: [:e | desktop message: 'Discussion : ' , e messageText] ]
  "texte de la ligne après les k premiers mots"
  rest: line after: k [
    | w |
    w := line substrings.
    w size <= k ifTrue: [^''].
    ^(w copyFrom: k + 1 to: w size) inject: '' into: [:a :x | a isEmpty ifTrue: [x] ifFalse: [a , ' ' , x]]
  ]
  runCommand: line [
    | w c t |
    w := line substrings.
    c := w at: 1.
    c = '/join' ifTrue: [^w size > 1 ifTrue: [self join: (w at: 2)] ifFalse: [self promptJoin]].
    c = '/leave' ifTrue: [^client leave: (w size > 1 ifTrue: [w at: 2] ifFalse: [current])].
    c = '/topic' ifTrue: [^client topic: (self rest: line after: 1) in: current].
    c = '/msg' ifTrue: [
      w size < 2 ifTrue: [^self promptDirect].
      t := client direct: (w at: 2).
      self select: t.
      (self rest: line after: 2) isEmpty ifFalse: [client post: (self rest: line after: 2) to: t].
      ^self].
    c = '/list' ifTrue: [^client listChannels].
    c = '/password' ifTrue: [^w size = 3 ifTrue: [client changePassword: (w at: 2) to: (w at: 3)] ifFalse: [desktop message: '/password ancien nouveau']].
    c = '/help' ifTrue: [^self showHelp].
    desktop message: 'Commande inconnue : ' , c , ' (/help)'
  ]
  helpText [ ^'Discussion

Entrée : envoyer · Alt-Entrée, Ctrl-Entrée ou Maj-Entrée : nouvelle ligne · Échap : annuler la réponse
↑ dans une saisie vide : modifier son dernier message
Page↑ / Page↓ : faire défiler (en haut : messages plus anciens)
Ctrl-↑ / Ctrl-↓ : conversation précédente / suivante
Clic sur un message : répondre, réagir, voir le fil, copier, message direct ;
  les siens : modifier, supprimer

/join #canal          rejoindre (ou créer) un canal
/leave [#canal]       quitter le canal
/topic texte          sujet du canal
/msg pseudo [texte]   message direct
/list                 liste des canaux (choisir pour rejoindre)
/password anc. nouv.  changer son mot de passe
/help                 cette aide' ]
  showHelp [
    | t |
    t := TextView new.
    t text: self helpText.
    t readOnly: true.
    desktop open: t title: 'Aide de la discussion'
  ]
  "--- messages"
  loadOlder [ current isNil ifFalse: [[client olderIn: current] on: Error do: [:e | nil]] ]
  messageClicked: m atX: x y: y [ desktop openMenu: (self messageActions: m) atX: x - 1 y: y - 1 ]
  messageActions: m [
    | r |
    m deleted ifTrue: [^{'Répondre' -> [self replyTo: m]. 'Voir le fil' -> [self showThread: m]}].
    r := self commonActions: m.
    m author = client nick ifTrue: [
      r := r , {'Modifier…' -> [self editMessage: m]. 'Supprimer…' -> [self deleteMessage: m]}].
    ^r
  ]
  "modifier : invite avec le texte actuel"
  editMessage: m [
    desktop prompt: 'Modifier :' initial: m text then: [:t |
      (t trimSeparators isEmpty or: [t = m text]) ifFalse: [
        [client edit: m id in: current text: (ChatEmoji replaceIn: t)] on: Error do: [:e | desktop message: e messageText]]]
  ]
  deleteMessage: m [
    desktop confirm: 'Supprimer ce message ?' then: [:ok |
      ok ifTrue: [[client delete: m id in: current] on: Error do: [:e | desktop message: e messageText]]]
  ]
  "↑ dans une saisie vide : modifier son dernier message"
  editLast [
    | m |
    current isNil ifTrue: [^self].
    m := client lastOwnIn: current.
    m isNil ifTrue: [^desktop message: 'Aucun message à modifier'].
    self editMessage: m
  ]
  commonActions: m [
    ^{'Répondre' -> [self replyTo: m].
      'Réagir ▸' -> (#(':+1:' ':tada:' ':heart:' ':eyes:' ':joy:' ':thinking:') collect: [:e | ((ChatEmoji forWord: e) , '  ' , e) -> [self react: e to: m]]) asArray.
      'Voir le fil' -> [self showThread: m].
      'Copier le texte' -> [TextView clipboard: m text. desktop message: 'Copié'].
      ('Message direct à ' , m author) -> [self select: (client direct: m author)]}
  ]
  replyTo: m [ replyTo := m. window focusView: input. self refresh ]
  cancelReply [ replyTo := nil. self refresh ]
  react: emoji to: m [ [client react: emoji to: m id in: current] on: Error do: [:e | desktop message: e messageText] ]
  showThread: m [
    | v root |
    v := ChatMessagesView new tool: self.
    v conversation: (client conversation: current).
    v threadRoot: (m replyTo isNil ifTrue: [m] ifFalse: [((client conversation: current) messageId: m replyTo) ifNil: [m]]).
    ^desktop open: v title: 'Fil : ' , m author , ' — ' , (m text copyFrom: 1 to: (m text size min: 30))
  ]
  "--- confiance dans un serveur inconnu (appelé par le processus du client) : question à l'interface"
  askTrust: fingerprint [
    | sem answer |
    sem := Semaphore new.
    answer := false.
    self post: [desktop confirm: 'Serveur ' , client address , ' inconnu, empreinte ' , (fingerprint copyFrom: 1 to: 16) , '… accepter ?'
      then: [:ok | answer := ok. sem signal]].
    sem waitTimeoutMs: 300000.
    ^answer
  ]
  "--- clavier et menu"
  scrollPage: dir [ messages scrollBy: (messages height - 1) * dir ]
  "Ctrl-↑ / Ctrl-↓ : conversation précédente / suivante de la barre latérale"
  cycleConversation: dir [
    | items i |
    items := self sidebarItems select: [:e | (e at: 1) == #conv].
    items isEmpty ifTrue: [^self].
    i := items findFirstIndex: [:e | (e at: 2) = current].
    i := i = 0 ifTrue: [1] ifFalse: [((i - 1 + dir) \\ items size) + 1].
    self select: ((items at: i) at: 2)
  ]
  listChannels [ [client listChannels] on: Error do: [:e | desktop message: e messageText] ]
  leaveCurrent [ current notNil ifTrue: [[client leave: current] on: Error do: [:e | nil]] ]
  promptTopic [ desktop prompt: 'Sujet :' initial: '' then: [:t | client topic: t in: current] ]
  reconnect [ client disconnect. client connect ]
  disconnect [ client disconnect. self refresh ]
  menuEntries [ ^self contextMenuEntries ]
]

SequenceableCollection extend [
  "indice du premier élément qui vérifie aBlock, 0 sinon"
  findFirstIndex: aBlock [
    1 to: self size do: [:i | (aBlock value: (self at: i)) ifTrue: [^i]].
    ^0
  ]
]

"commande des shells : chat (demande serveur, pseudo, mot de passe) ou chat host: port: nick:"
Command subclass: Chat [
  helpText [ ^'chat                          open the chat tool (asks server, port, nick, password) (desktop)
  chat host: h port: p nick: n  same, asks only the password' ]
  desktop [ ^Desktop forCommands ifNil: [RunError signal: 'chat: no desktop (st -i --gui)'] ]
  value [ ChatTool openIn: self desktop. ^ShellSilent new ]
  host: h port: p nick: n [
    | d |
    d := self desktop.
    ChatTool openIn: d host: h port: p nick: n.
    ^ShellSilent new
  ]
  printOn: aStream [ aStream nextPutAll: 'chat' ]
]

Eval [
  Smalltalk at: 'chat' put: Chat new.
  Application register: ChatTool
]
