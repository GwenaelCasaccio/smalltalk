"Outil « Discussion » du bureau (façon Slack) sur ChatClient : à gauche les canaux et messages
 directs (non-lus, mentions @, présence ●/○), à droite le sujet, les messages (jour, heure locale,
 auteur, texte replié à la largeur, réponses ↳, réactions, mentions en évidence ; Page↑ en haut :
 messages plus anciens) et la saisie (Entrée envoie, Maj-Entrée, Alt-Entrée ou Ctrl-Entrée (Ctrl-J) nouvelle ligne, Échap annule une
 réponse). Clic sur un message : répondre (fil), réagir, voir le fil, copier, message direct.
 Commandes : /join #canal, /leave, /topic texte, /msg pseudo texte, /list, /password ancien
 nouveau, /help. Une mention hors de la fenêtre active s'affiche dans la barre d'état. #canal et
 @pseudo d'un message sont soulignés : Ctrl+clic (ou menu du message) pour y aller ; une mention
 dans un canal dont on n'est pas membre arrive en notification ; Tab complète un @ ou un #
 commencé. Les événements du client (processus lecteur) passent par la file du bureau."

"saisie : Entrée envoie (onSend:), Maj-Entrée / Alt-Entrée / Ctrl-Entrée / Ctrl-J nouvelle ligne, Échap → onCancel:, ↑ dans une saisie
 vide → onEditLast: (modifier son dernier message)"
TextView subclass: ChatInput [
  | onSend onCancel onEditLast onComplete |
  onSend: aBlock [ onSend := aBlock ]
  onCancel: aBlock [ onCancel := aBlock ]
  onEditLast: aBlock [ onEditLast := aBlock ]
  "complétion d'un @pseudo ou d'un #canal : aBlock reçoit le mot commencé (avec @ ou #) et rend les
   candidats (avec @ ou #) ; Tab ne sert à la complétion que derrière un tel mot (sinon : focus)"
  onComplete: aBlock [ onComplete := aBlock ]
  wantsTab [ ^self wordBeforeCursor notNil ]
  "mot commencé par @ ou # juste avant le curseur (nil sinon)"
  wordBeforeCursor [
    | line i |
    onComplete isNil ifTrue: [^nil].
    line := self currentLine.
    i := col.
    [i > 0 and: [ChatProtocol isNameChar: (line at: i)]] whileTrue: [i := i - 1].
    (i > 0 and: [((line at: i) = $@ or: [(line at: i) = $#]) and: [i = 1 or: [ChatProtocol isNameStop: (line at: i - 1)]]])
      ifFalse: [^nil].
    ^line copyFrom: i to: col
  ]
  "Tab : un seul candidat = le mot complété (et un blanc) ; plusieurs = leur début commun ; rend
   les candidats"
  complete [
    | w cands common |
    w := self wordBeforeCursor.
    w isNil ifTrue: [^#()].
    cands := (onComplete value: w) select: [:x | x startsWith: w].
    cands isEmpty ifTrue: [^cands].
    common := cands first.
    cands do: [:x | | k |
      k := 0.
      [k < common size and: [k < x size and: [(common at: k + 1) = (x at: k + 1)]]] whileTrue: [k := k + 1].
      common := common copyFrom: 1 to: k].
    cands size = 1 ifTrue: [common := common , ' '].
    common size > w size ifTrue: [self insert: (common copyFrom: w size + 1 to: common size)].
    ^cands
  ]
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
    (c = Key tab and: [(Key isPlain: ev) and: [self wordBeforeCursor notNil]]) ifTrue: [
      self emit: #completed with: self complete. ^true].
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
  | tool conv threadRoot top follow rows thread rowsKey msgRows |
  "le fil (ChatThread) que montre la vue, nil pour la conversation de la fenêtre principale"
  thread [ ^thread ]
  thread: aChatThread [ thread := aChatThread ]
  tool: aChatTool [ tool := aChatTool. top := 0. follow := true. rows := #() ]
  conversation: aConversation [ conv == aConversation ifFalse: [top := 0. follow := true. rowsKey := nil]. conv := aConversation ]
  conversation [ ^conv ]
  threadRoot: aMessage [ threadRoot == aMessage ifFalse: [rowsKey := nil]. threadRoot := aMessage ]
  canFocus [ ^false ]
  rows [ ^rows ]
  "première rangée montrée (à partir de 0)"
  topRow [ ^top ]
  "messages montrés : fil principal, ou le message et ses réponses"
  shown [
    conv isNil ifTrue: [^#()].
    threadRoot isNil ifTrue: [^conv roots].
    ^(OrderedCollection with: ((conv messageId: threadRoot id) ifNil: [threadRoot])) addAll: (conv threadOf: threadRoot id); yourself
  ]
  "rangées : #(genre texte message) ; genres #more #day #head #text #meta"
  buildRows: width [
    | r lastDay old |
    r := OrderedCollection new.
    conv isNil ifTrue: [^r].
    (threadRoot isNil and: [conv more]) ifTrue: [r add: {#more. '… messages plus anciens (Page↑)'. nil}].
    lastDay := nil.
    old := msgRows ifNil: [IdentityDictionary new].
    msgRows := IdentityDictionary new.
    self shown do: [:m | | day n key e |
      day := tool dayOf: m time.
      day = lastDay ifFalse: [r add: {#day. '── ' , (tool dayLabel: day) , ' ──'. nil}. lastDay := day].
      n := threadRoot isNil ifTrue: [conv threadCount: m id] ifFalse: [0].
      "rangées du message gardées tant que lui ne change pas (texte, réactions, modifié, supprimé :
       remplacés par le client, comparés par identité), ni son nombre de réponses ou la largeur :
       un nouveau message ne refait que les siennes"
      key := {m text. m reactions. m edited. m deleted. n. width}.
      e := old at: m ifAbsent: [nil].
      (e isNil or: [(self sameKey: (e at: 1) as: key) not])
        ifTrue: [e := {key. self rowsOf: m replies: n width: width}].
      msgRows at: m put: e.
      r addAll: (e at: 2)].
    ^r asArray
  ]
  "textes et réactions par identité (le client les remplace), le reste par égalité"
  sameKey: a as: b [
    1 to: a size do: [:i | | x y |
      x := a at: i. y := b at: i.
      (x == y or: [(x isString or: [x isKindOf: Array]) not and: [x = y]]) ifFalse: [^false]].
    ^true
  ]
  rowsOf: m replies: n width: width [
    | r |
    r := OrderedCollection new.
    r add: {#head. (tool clock: m time) , '  ' , m author , (m edited ifTrue: ['  (modifié)'] ifFalse: ['']). m}.
    m deleted
      ifTrue: [r add: {#gone. '  (message supprimé)'. m}]
      ifFalse: [(tool wrap: m text width: (width - 2 max: 10)) do: [:l | | t |
        t := '  ' , l.
        r add: {#text. t. m. ChatProtocol referencesIn: t}]].
    n > 0 ifTrue: [r add: {#replies. '  ↳ ' , n printString , (n = 1 ifTrue: [' réponse'] ifFalse: [' réponses']) , ' (ouvrir le fil)'. m}].
    m reactions isEmpty ifFalse: [r add: {#meta. '  ' , (tool reactionsText: m reactions). m}].
    ^r
  ]
  "rangées refaites seulement si la conversation (sa version), le fil ou la largeur ont changé
   (avant : à chaque dessin, donc à chaque cran de molette, avec le compte des réponses de chaque
   message : un parcours de toute la conversation par message) ; la rangée du haut reste la même
   quand des messages plus anciens arrivent au-dessus"
  ensureRows: width [
    | key anchor delta i |
    key := {conv. conv isNil ifTrue: [0] ifFalse: [conv version]. threadRoot. width}.
    (rowsKey notNil and: [rowsKey = key]) ifTrue: [^rows].
    anchor := nil.
    follow ifFalse: [
      i := top + 1.
      [i <= rows size and: [((rows at: i) at: 3) isNil]] whileTrue: [i := i + 1].
      i <= rows size ifTrue: [
        anchor := (rows at: i) at: 3.
        "décalage du haut de la vue dans les rangées du message"
        [i > 1 and: [((rows at: i - 1) at: 3) == anchor]] whileTrue: [i := i - 1].
        delta := top - (i - 1)]].
    rows := self buildRows: width.
    rowsKey := key.
    anchor isNil ifFalse: [
      i := rows findFirstIndex: [:r | (r at: 3) == anchor].
      i > 0 ifTrue: [top := i - 1 + delta max: 0]].
    ^rows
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
    self ensureRows: c width.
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
      k == #replies ifTrue: [a := (Attr fg: 6) + Attr underline].
      k == #head ifTrue: [a := (((r at: 3) author = tool nick) ifTrue: [Attr fg: 4] ifFalse: [Attr fg: 3]) + Attr bold].
      (k == #text and: [tool mentionsMe: (r at: 3)]) ifTrue: [a := (Attr fg: 11) + Attr bold].
      k == #replies
        ifTrue: [ | txt |
          "seul le texte est souligné (pas l'indentation ni le reste de la ligne)"
          txt := (r at: 2) trimSeparators.
          c text: txt x: 2 y: y width: ((Utf8 columnsOf: txt) min: (c width - 2 max: 0)) attr: a]
        ifFalse: [c text: (r at: 2) x: 0 y: y width: c width attr: a].
      (k == #text and: [r size >= 4]) ifTrue: [self drawReferences: r on: c y: y]]
  ]
  "#canal et @pseudo d'une rangée de texte, soulignés en couleur (soi-même : en jaune)"
  drawReferences: r on: c y: y [
    | txt |
    txt := r at: 2.
    (r at: 4) do: [:ref | | x a tok |
      x := Utf8 columnsOf: (txt copyFrom: 1 to: (ref at: 3) - 1).
      x < c width ifTrue: [
        tok := txt copyFrom: (ref at: 3) to: (ref at: 4).
        a := (ref at: 1) == #channel
          ifTrue: [(Attr fg: 6) + Attr underline]
          ifFalse: [((ref at: 2) = tool nick ifTrue: [(Attr fg: 11) + Attr bold] ifFalse: [Attr fg: 5]) + Attr underline].
        c text: tok x: x y: y width: ((Utf8 columnsOf: tok) min: c width - x) attr: a]]
  ]
  "référence (#(genre nom début fin)) affichée en colonne x de la rangée r, nil sinon"
  referenceIn: r atX: x [
    | txt |
    ((r at: 1) == #text and: [r size >= 4]) ifFalse: [^nil].
    txt := r at: 2.
    ^(r at: 4) detect: [:ref | | x0 |
      x0 := Utf8 columnsOf: (txt copyFrom: 1 to: (ref at: 3) - 1).
      x between: x0 and: x0 + (Utf8 columnsOf: (txt copyFrom: (ref at: 3) to: (ref at: 4))) - 1] ifNone: [nil]
  ]
  handleMouse: m [
    | r |
    m isWheelUp ifTrue: [self scrollBy: -3. ^true].
    m isWheelDown ifTrue: [self scrollBy: 3. ^true].
    (m isLeft and: [m isRelease]) ifTrue: [
      r := self rowAt: m y.
      r isNil ifFalse: [
        (r at: 1) == #more ifTrue: [tool loadOlder].
        ((r at: 1) == #replies and: [conv notNil]) ifTrue: [^tool openThread: (r at: 3) in: conv target; yourself].
        "Ctrl+clic sur #canal ou @pseudo : y aller"
        (m ctrl and: [(self referenceIn: r atX: m x) notNil]) ifTrue: [^tool followReference: (self referenceIn: r atX: m x); yourself].
        (r at: 3) isNil ifFalse: [tool messageClicked: (r at: 3) in: self atX: self absoluteX + m x y: self absoluteY + m y]]].
    ^true
  ]
]

"un fil : le message racine et ses réponses, avec un fil d'Ariane (conversation › auteur, heure,
 début du message, nombre de réponses, ✕ pour fermer) et sa propre saisie (Entrée répond au message
 racine, ↑ dans une saisie vide modifie sa dernière réponse, Échap ferme le fil) ; montré dans le
 volet à droite de la fenêtre principale ou dans une fenêtre à part (window). Le fil garde sa
 conversation (target) : ses actions la visent, quelle que soit celle de la fenêtre principale."
Object subclass: ChatThread [
  | tool target rootId root crumb messages input view window |
  ChatThread class >> tool: aChatTool target: aTarget root: aMessage [ ^self new setTool: aChatTool target: aTarget root: aMessage ]
  setTool: aChatTool target: aTarget root: aMessage [
    tool := aChatTool. target := aTarget. root := aMessage. rootId := aMessage id.
    crumb := ChatCrumb new thread: self.
    messages := ChatMessagesView new tool: aChatTool.
    messages thread: self.
    input := ChatInput new.
    input onSend: [:t | tool send: t inThread: self]; onCancel: [tool closeThread: self]; onEditLast: [tool editLastIn: self].
    tool completeIn: input.
    view := SplitView vertical: {crumb. messages. input}.
    view weights: #(-1 1 -3).
    self refresh
  ]
  tool [ ^tool ]
  target [ ^target ]
  rootId [ ^rootId ]
  crumb [ ^crumb ]
  messages [ ^messages ]
  input [ ^input ]
  view [ ^view ]
  window [ ^window ]
  window: aWindow [ window := aWindow ]
  isWindow [ ^window notNil ]
  conversation [ ^tool client conversation: target ]
  "le message racine (sa dernière version connue)"
  rootMessage [ ^(self conversation messageId: rootId) ifNil: [root] ]
  replies [ ^self conversation threadOf: rootId ]
  matches: aTarget id: n [ ^target = aTarget and: [rootId = n] ]
  refresh [ messages conversation: self conversation; threadRoot: self rootMessage ]
  "texte du fil d'Ariane"
  crumbText [
    | m n txt |
    m := self rootMessage.
    n := self replies size.
    txt := m deleted ifTrue: ['(message supprimé)'] ifFalse: [m text splitLines isEmpty ifTrue: [''] ifFalse: [m text splitLines first]].
    (Utf8 columnsOf: txt) > 40 ifTrue: [txt := (txt copyFrom: 1 to: (Utf8 byteIndexOf: txt column: 39)) , '…'].
    ^target , ' › ' , m author , ' ' , (tool clock: m time) , ' « ' , txt , ' » · ' , n printString , (n = 1 ifTrue: [' réponse'] ifFalse: [' réponses'])
  ]
  title [ ^'Fil — ' , target , ' — ' , self rootMessage author ]
  printOn: aStream [ aStream nextPutAll: 'ChatThread('; nextPutAll: target; space; print: rootId; nextPut: $) ]
]

"fil d'Ariane d'un fil : clic sur le texte = aller à la conversation dans la fenêtre principale,
 clic sur ✕ = fermer le fil"
View subclass: ChatCrumb [
  | thread |
  thread: aChatThread [ thread := aChatThread ]
  canFocus [ ^false ]
  drawOn: c [
    c fill: c bounds attr: (Attr fg: 6) + Attr bold.
    c text: thread crumbText x: 0 y: 0 width: (c width - 3 max: 0) attr: (Attr fg: 6) + Attr bold.
    c width >= 3 ifTrue: [c text: ' ✕' x: c width - 2 y: 0 width: 2 attr: Attr bold]
  ]
  handleMouse: m [
    (m isLeft and: [m isRelease]) ifFalse: [^true].
    m x >= (bounds width - 3) ifTrue: [thread tool closeThread: thread] ifFalse: [thread tool goToSourceOf: thread].
    ^true
  ]
]

Application subclass: ChatTool [
  | window client sidebar messages input topicLabel status current offset openFlag frame right pane threads knownChannels lastOutsideMention |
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
    act value: #threadLast value: 'Fil du dernier message' value: 'Fil' value: [:t | t openLastThread].
    (act value: #closeThread value: 'Fermer le fil' value: 'Fil' value: [:t | t closeThread: t pane])
      enabled: [:t | t pane notNil]; shortcutText: 'Échap'.
    (act value: #threadInWindow value: 'Fil dans une fenêtre' value: 'Fil' value: [:t | t paneToWindow])
      enabled: [:t | t pane notNil].
    act value: #pageUp value: 'Messages plus anciens' value: 'Affichage' value: [:t | t scrollPage: -1].
    act value: #pageDown value: 'Messages plus récents' value: 'Affichage' value: [:t | t scrollPage: 1].
    act value: #reconnect value: 'Se reconnecter' value: 'Connexion' value: [:t | t reconnect].
    act value: #disconnect value: 'Se déconnecter' value: 'Connexion' value: [:t | t disconnect].
    (act value: #help value: 'Aide' value: 'Aide' value: [:t | t showHelp]) shortcutText: '/help'
  ]
  ChatTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-T' #threadLast) #('Ctrl-Up' #previousConversation) #('Ctrl-Down' #nextConversation) #('PageUp' #pageUp) #('PageDown' #pageDown))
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
  ChatTool class >> openIn: aDesktop client: aChatClient [
    ^self runNew: [:app | app openIn: aDesktop client: aChatClient] in: aDesktop
      granting: [:app :cap | app grantNetwork: aChatClient address by: cap]
  ]
  "dans un vat léger par défaut : le serveur choisi au lancement (réseau), ses réglages et les
   empreintes des serveurs connus (~/.st/chat)"
  ChatTool class >> defaultPlacement [ ^#vat ]
  ChatTool class >> vatFiles [ ^{Fs dirname: self settingsPath} ]
  openIn: aDesktop client: aChatClient [
    | root |
    self attachTo: aDesktop.
    client := aChatClient.
    offset := [Fs wallClock at: 3] on: Error do: [:e | 0].
    sidebar := NavList new.
    sidebar displayBlock: [:e | self sidebarLabel: e]; onOpen: [:e | self sidebarOpen: e].
    messages := ChatMessagesView new tool: self.
    topicLabel := Label new.
    topicLabel attr: Attr bold.
    input := ChatInput new.
    input onSend: [:t | self send: t]; onCancel: [pane isNil ifFalse: [self closeThread: pane]]; onEditLast: [self editLast].
    self completeIn: input.
    status := StatusBar new.
    right := SplitView vertical: {topicLabel. messages. input}.
    right weights: #(-1 1 -3).
    threads := OrderedCollection new.
    frame := BarFrame new.
    self layoutPane.
    root := SplitView vertical: {frame. status}.
    root weights: #(1 -1).
    window := self open: root title: 'Discussion'.
    window menuBlock: [self menuEntries].
    window onClose: [:w |
      client disconnect.
      self class tools remove: self ifAbsent: [nil].
      threads copy do: [:t | desktop forceClose: t window]].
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
  "fil du volet de droite (nil : volet fermé) ; fils ouverts dans leur fenêtre"
  pane [ ^pane ]
  threads [ ^threads ]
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
    status left: self stateText.
    pane isNil ifFalse: [pane refresh].
    threads do: [:t | t refresh].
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
    e == #mention ifTrue: [
      (d isKindOf: SMention)
        ifTrue: [self notifyOutsideMention: d]
        ifFalse: [desktop active == window ifFalse: [desktop message: 'Mention de ' , d author , ' dans ' , d target , ' : ' , d text]]].
    e == #error ifTrue: [desktop message: 'Discussion : ' , d printString].
    e == #ok ifTrue: [desktop message: 'Discussion : ' , d].
    e == #left ifTrue: [
      d = current ifTrue: [current := nil].
      (pane notNil and: [pane target = d]) ifTrue: [self closeThread: pane]].
    e == #channels ifTrue: [^self showChannels: d].
    self refresh
  ]
  showChannels: list [
    | entries |
    knownChannels := list collect: [:c | c at: 1].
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
    [client post: (ChatEmoji replaceIn: text) to: current replyTo: nil]
      on: Error do: [:e | desktop message: 'Non envoyé : ' , e messageText].
    self refresh
  ]
  "saisie d'un fil : réponse au message racine (les commandes / restent celles de la discussion)"
  send: text inThread: aThread [
    | t |
    t := text trimSeparators.
    t isEmpty ifTrue: [^self].
    (t at: 1) = $/ ifTrue: [^self command: t].
    [client post: (ChatEmoji replaceIn: text) to: aThread target replyTo: aThread rootId]
      on: Error do: [:e | desktop message: 'Non envoyé : ' , e messageText].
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

Entrée : envoyer · Alt-Entrée, Ctrl-Entrée ou Maj-Entrée : nouvelle ligne
:) ;-) :D <3 :+1:… deviennent des emoji
↑ dans une saisie vide : modifier son dernier message
Page↑ / Page↓ : faire défiler (en haut : messages plus anciens)
Ctrl-↑ / Ctrl-↓ : conversation précédente / suivante
Ctrl-T : fil du dernier message (volet de droite)
Clic sur un message : répondre (dans le fil), réagir, ouvrir le fil (volet à droite ou
  fenêtre), copier, message direct ; les siens : modifier, supprimer
Clic sur « ↳ n réponses » : ouvrir le fil dans le volet de droite
#canal et @pseudo dans un message : soulignés ; Ctrl+clic (ou le menu du message) : aller au
  canal (le rejoindre s''il le faut) ou à la conversation directe ; @pseudo notifie la personne,
  même si elle n''est pas dans le canal (pas dans un message direct)
Tab après @ ou # commencé : compléter le pseudo ou le canal
Fil : sa saisie répond au message ; Échap le ferme ; fil d''Ariane : clic = aller à la
  conversation, ✕ = fermer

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
  messageClicked: m atX: x y: y [ ^self messageClicked: m in: messages atX: x y: y ]
  messageClicked: m in: aView atX: x y: y [ desktop openMenu: (self messageActions: m in: aView) atX: x - 1 y: y - 1 ]
  messageActions: m [ ^self messageActions: m in: messages ]
  "actions sur m montré par aView (fenêtre principale, ou un fil : aView thread) ; elles visent la
   conversation de la vue"
  messageActions: m in: aView [
    | th tg r |
    th := aView thread.
    tg := th isNil ifTrue: [current] ifFalse: [th target].
    r := OrderedCollection new.
    r add: 'Répondre' -> [th isNil ifTrue: [self openThread: m in: tg] ifFalse: [self focusThread: th]].
    m deleted ifFalse: [
      r add: 'Réagir ▸' -> (#(':+1:' ':tada:' ':heart:' ':eyes:' ':joy:' ':thinking:') collect: [:e | ((ChatEmoji forWord: e) , '  ' , e) -> [self react: e to: m in: tg]]) asArray].
    th isNil ifTrue: [r add: 'Ouvrir le fil' -> [self openThread: m in: tg]].
    (th isNil or: [th == pane]) ifTrue: [r add: 'Fil dans une fenêtre' -> [self openThreadWindow: (th isNil ifTrue: [m] ifFalse: [th rootMessage]) in: tg]].
    m deleted ifFalse: [
      r add: 'Copier le texte' -> [TextView clipboard: m text. desktop message: 'Copié'].
      m author = client nick ifFalse: [
        r add: ('Message direct à ' , m author) -> [self select: (client direct: m author). window isNil ifFalse: [desktop activate: window]]].
      m author = client nick ifTrue: [
        r add: 'Modifier…' -> [self editMessage: m in: tg].
        r add: 'Supprimer…' -> [self deleteMessage: m in: tg]].
      "les #canaux et @pseudos du message (aussi : Ctrl+clic dessus)"
      (self referenceEntriesOf: m) do: [:a | r add: a]].
    ^r asArray
  ]
  referenceEntriesOf: m [
    | seen r |
    seen := Set new.
    r := OrderedCollection new.
    (ChatProtocol referencesIn: m text) do: [:ref | | key |
      key := ((ref at: 1) == #channel ifTrue: ['#'] ifFalse: ['@']) , (ref at: 2).
      ((seen includes: key) or: [(ref at: 1) == #user and: [(ref at: 2) = client nick or: [(ref at: 2) = m author]]]) ifFalse: [
        seen add: key.
        r add: ((ref at: 1) == #channel ifTrue: ['Aller à ' , key] ifFalse: ['Message direct à ' , key]) -> [self followReference: ref]]].
    ^r
  ]
  "--- #canal et @pseudo"
  "suivre une référence (#(genre nom …)) : un canal rejoint est affiché, sinon on propose de le
   rejoindre (le rejoindre le crée s'il n'existe pas) ; un pseudo : sa conversation directe"
  followReference: ref [
    | name |
    name := ref at: 2.
    (ref at: 1) == #user ifTrue: [
      name = client nick ifTrue: [^desktop message: 'C''est vous'].
      self select: (client direct: name).
      ^window isNil ifFalse: [desktop activate: window]].
    (client channels includes: '#' , name) ifTrue: [
      self select: '#' , name.
      ^window isNil ifFalse: [desktop activate: window]].
    desktop confirm: 'Rejoindre #' , name , ' ?' then: [:ok | ok ifTrue: [self join: '#' , name]]
  ]
  "complétion dans une saisie : @pseudo (connectés, membres du canal affiché, conversations
   directes) et #canal (rejoints, et ceux de la dernière liste) ; plusieurs : la liste dans la barre
   d'état"
  completeIn: aChatInput [
    aChatInput onComplete: [:w | self completionsFor: w].
    aChatInput on: #completed do: [:msg | | c |
      c := msg data.
      c isEmpty ifTrue: [desktop message: 'Aucun nom ne commence par ce début'].
      c size > 1 ifTrue: [desktop message: ((c copyFrom: 1 to: (c size min: 12)) inject: '' into: [:a :x | a isEmpty ifTrue: [x] ifFalse: [a , '  ' , x]]) ,
        (c size > 12 ifTrue: ['  …'] ifFalse: [''])]]
  ]
  completionsFor: aWord [
    | r c |
    r := Set new.
    (aWord at: 1) = $# ifTrue: [
      client channels do: [:x | r add: x].
      (knownChannels ifNil: [#()]) do: [:x | r add: x].
      ^r asArray sort].
    client online do: [:n | r add: n].
    c := current isNil ifTrue: [nil] ifFalse: [client conversation: current].
    c isNil ifFalse: [c members do: [:n | r add: n]].
    client conversations do: [:x | (x target at: 1) = $@ ifTrue: [r add: (x target copyFrom: 2 to: x target size)]].
    r remove: client nick ifAbsent: [nil].
    ^(r asArray sort) collect: [:n | '@' , n]
  ]
  "mentionné dans un canal dont on n'est pas membre"
  notifyOutsideMention: m [
    | t |
    t := 'Mention de ' , m author , ' dans ' , m target , ' : ' , m text.
    desktop message: t , ' (Ctrl+clic ou menu pour y aller)'.
    desktop notify: t severity: #info ms: 6000.
    lastOutsideMention := m
  ]
  lastOutsideMention [ ^lastOutsideMention ]
  "modifier : invite avec le texte actuel"
  editMessage: m [ ^self editMessage: m in: current ]
  editMessage: m in: target [
    desktop prompt: 'Modifier :' initial: m text then: [:t |
      (t trimSeparators isEmpty or: [t = m text]) ifFalse: [
        [client edit: m id in: target text: (ChatEmoji replaceIn: t)] on: Error do: [:e | desktop message: e messageText]]]
  ]
  deleteMessage: m [ ^self deleteMessage: m in: current ]
  deleteMessage: m in: target [
    desktop confirm: 'Supprimer ce message ?' then: [:ok |
      ok ifTrue: [[client delete: m id in: target] on: Error do: [:e | desktop message: e messageText]]]
  ]
  "↑ dans une saisie vide : modifier son dernier message"
  editLast [
    | m |
    current isNil ifTrue: [^self].
    m := client lastOwnIn: current.
    m isNil ifTrue: [^desktop message: 'Aucun message à modifier'].
    self editMessage: m
  ]
  "↑ dans la saisie vide d'un fil : sa dernière réponse dans ce fil"
  editLastIn: aThread [
    | m |
    m := aThread replies reverse detect: [:x | x author = client nick and: [x deleted not]] ifNone: [nil].
    m isNil ifTrue: [^desktop message: 'Aucune réponse à modifier dans ce fil'].
    self editMessage: m in: aThread target
  ]
  react: emoji to: m [ ^self react: emoji to: m in: current ]
  react: emoji to: m in: target [ [client react: emoji to: m id in: target] on: Error do: [:e | desktop message: e messageText] ]
  "--- fils (plats : le fil d'une réponse est celui de son message racine)"
  threadRootOf: m in: target [
    | c x n |
    c := client conversation: target.
    x := m.
    n := 0.
    [x replyTo notNil and: [n < 1000]] whileTrue: [
      x := (c messageId: x replyTo) ifNil: [^x].
      n := n + 1].
    ^x
  ]
  "volet de droite de la fenêtre principale : le fil, ou rien"
  layoutPane [
    | body |
    body := pane isNil
      ifTrue: [(SplitView horizontal: {sidebar. right}) weights: #(-22 1); yourself]
      ifFalse: [(SplitView horizontal: {sidebar. right. pane view}) weights: #(-22 3 2); yourself].
    frame body: body.
    desktop isNil ifFalse: [desktop invalidate]
  ]
  "ouvre le fil de m dans le volet de droite (ou y revient) ; la saisie du fil a le focus"
  openThread: m in: target [
    | r |
    target isNil ifTrue: [^self].
    r := self threadRootOf: m in: target.
    (pane notNil and: [pane matches: target id: r id]) ifFalse: [
      pane := ChatThread tool: self target: target root: r.
      self layoutPane].
    window isNil ifFalse: [desktop activate: window. window focusView: pane input].
    self refresh.
    ^pane
  ]
  "le fil de m dans une fenêtre à part (une seule par fil : ramenée si elle existe)"
  openThreadWindow: m in: target [
    | r t w |
    target isNil ifTrue: [^nil].
    r := self threadRootOf: m in: target.
    t := threads detect: [:x | x matches: target id: r id] ifNone: [nil].
    t isNil ifFalse: [desktop activate: t window. ^t].
    t := ChatThread tool: self target: target root: r.
    w := self open: t view title: t title.
    t window: w.
    threads add: t.
    w menuBlock: [self menuEntries].
    w onClose: [:x | threads remove: t ifAbsent: [nil]].
    w focusView: t input.
    self refresh.
    ^t
  ]
  showThread: m [ ^self openThreadWindow: m in: current ]
  "Ctrl-T : le fil du dernier message de la conversation affichée (dans le volet)"
  openLastThread [
    | rs |
    current isNil ifTrue: [^self].
    rs := (client conversation: current) roots.
    rs isEmpty ifTrue: [^desktop message: 'Aucun message'].
    ^self openThread: rs last in: current
  ]
  "le fil du volet passe dans une fenêtre"
  paneToWindow [
    | t |
    pane isNil ifTrue: [^self].
    t := pane.
    self closeThread: t.
    ^self openThreadWindow: t rootMessage in: t target
  ]
  focusThread: aThread [
    aThread isWindow
      ifTrue: [desktop activate: aThread window. aThread window focusView: aThread input]
      ifFalse: [window focusView: aThread input]
  ]
  closeThread: aThread [
    aThread isNil ifTrue: [^self].
    aThread == pane ifTrue: [
      pane := nil.
      self layoutPane.
      window focusView: input.
      ^self refresh].
    aThread isWindow ifTrue: [desktop close: aThread window]
  ]
  "fil d'Ariane : la conversation du fil dans la fenêtre principale"
  goToSourceOf: aThread [
    current = aThread target ifFalse: [self select: aThread target].
    desktop activate: window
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

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Attr BarFrame Character ChatClient ChatProtocol Command Date Desktop Dictionary
  Error Fs IdentityDictionary Key Label Mkdir NavList Object OrderedCollection RunError SMention Semaphore
  SequenceableCollection Set ShellSilent Smalltalk SplitView StatusBar String TextView Utf8 View Wire
  WriteStream"
