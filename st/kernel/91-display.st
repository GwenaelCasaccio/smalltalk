"IHM native (design/ihm-native/PLAN.md, étape 5) : l'écran natif. L'assistant ffi/st-display (un
 autre processus Unix : GTK 4) garde l'image de l'écran ; la VM lui envoie des rectangles de
 dommages (pixels B G R x des Form) et reçoit ses événements, en trames Wire sur ses tubes (Job).
 Pas de primitive nouvelle. Protocole : voir l'en-tête de ffi/st-display.c.

   s := DisplaySession open.                       l'assistant (ST_DISPLAY, sinon ffi/st-display)
   s openTitle: 'Monolithe' width: 800 height: 500.
   s show: aForm rects: aForm damage takeAll.      les rectangles touchés, découpés en bandes
   s present.  s sync.                             affiche ; sync attend que tout soit affiché
   s nextEvent                                     Key (entier, comme le terminal, souris en pixels)
                                                   ou {#size. l. h. échelle} {#focus. b} {#close}
                                                   {#paste. texte} (page web : collage du navigateur)…
 DisplaySimulator joue l'assistant en mémoire (harnais, déterministe) : DisplaySession simulated."

"L'assistant d'affichage manque, ou ne répond pas comme prévu"
Error subclass: DisplayError [ ]

Object subclass: DisplaySession [
  | transport events reader syncs syncCount sizeInfo clipboard checksums buttons version wheelRest lastNudge lastCursor lastCaret from target limits reducedMotion simulated |
  "octets de pixels par message de dommages (sous la limite d'une trame)"
  ChunkBytes := 196608.
  DisplaySession class >> on: aTransport [ ^self basicNew setTransport: aTransport ]
  "l'écran de la plateforme : l'assistant ffi/st-display (binaire st), le canvas de la page (web)"
  DisplaySession class >> open [ ^self open: #() ]
  DisplaySession class >> open: options [ ^self on: (Platform current displayTransport: options) ]
  "un assistant simulé en mémoire"
  DisplaySession class >> simulated [ ^self simulated: 10 ]
  "un assistant simulé qui se dit de cette version (1 : sans lift ni drop ; 2 : sans nudge ; 3 : sans
   cursor ; 4 : sans saisie composée ; 5 : sans fichiers déposés ; 6 : sans fenêtres du système ; 7 : sans accessibilité ;
   8 : sans réglage des animations ; 9 : sans zone transparente d'une fenêtre soulevée)"
  DisplaySession class >> simulated: version [
    | pair |
    pair := RpcMemoryTransport pair.
    DisplaySimulator serve: pair last version: version.
    ^(self on: pair first) beSimulated
  ]

  setTransport: t [
    transport := t. events := SharedQueue new. syncs := Dictionary new. syncCount := 0.
    checksums := SharedQueue new. clipboard := SharedQueue new. buttons := 0. wheelRest := #(0 0).
    reader := [self readLoop] fork.
    "3 : la VM cumule les parts de cran de la molette (l'assistant les envoie sans les arrondir) ;
     5 : elle sait la saisie composée (preedit, commit) ; 6 : les fichiers déposés (files, fileData) ;
     7 : les fenêtres du système (événements après from) ; 8 : l'arbre d'accessibilité ; 9 : le
     réglage « réduire les animations » (motion)"
    self send: #(#hello 10)
  ]
  send: anArray [ transport send: (Wire encode: anArray) ]
  "assistant simulé en mémoire (harnais) : pas d'animation (empreintes stables)"
  beSimulated [ simulated := true ]
  isSimulated [ ^simulated == true ]
  "réglage « réduire les animations » du système (version 9)"
  reducedMotion [ ^reducedMotion == true ]

  "--- fenêtre et image"
  openTitle: aString width: w height: h [ self send: {#open. aString. w. h} ]
  title: aString [ self send: {#title. aString} ]
  "rectangles de aForm (Rect) envoyés tels quels, en bandes de ChunkBytes octets au plus"
  show: aForm rects: aCollection [ aCollection do: [:r | self show: aForm rect: r] ]
  show: aForm rect: aRect [
    | r rows |
    r := aRect intersect: aForm bounds.
    r isEmpty ifTrue: [^self].
    rows := ChunkBytes // (r width * 4) max: 1.
    r top to: r bottom - 1 by: rows do: [:y | | band |
      band := Rect x: r left y: y width: r width height: (rows min: r bottom - y).
      self send: {#damage. band left. band top. band width. band height. (aForm copyRect: band) bits}]
  ]
  "toute l'image"
  showAll: aForm [ self show: aForm rect: aForm bounds ]
  "version de l'assistant (sa réponse à hello), 0 avant elle"
  version [ ^version ifNil: [0] ]
  "glissé au pixel près (version 2) : l'assistant garde les pixels de aRect et les dessine lui-même
   au-dessus de son image en suivant le pointeur, sans aller-retour avec la VM, jusqu'à drop"
  canLift [ ^self version >= 2 ]
  lift: aRect [ self send: {#lift. aRect left. aRect top. aRect width. aRect height} ]
  "zone transparente de la fenêtre soulevée (version 10) : aRect, en pixels de l'image à la place du
   lift, n'est pas dessiné avec elle ; on y voit l'image dessous, à la position courante (la rangée du
   titre hors de l'onglet montre ce qui est sous la fenêtre, pas ce qui était sous elle à l'appui)"
  canLiftHole [ ^self version >= 10 ]
  liftHole: aRect [ self send: {#liftHole. aRect left. aRect top. aRect width. aRect height} ]
  drop [ self send: #(#drop) ]
  "défilement au pixel près (version 3) : l'assistant montre le contenu de aRect (pixels) décalé de dy
   pixels, sans changer son image ; dy = 0 : fin"
  canNudge [ ^self version >= 3 ]
  nudge: aRect dy: dy [
    lastNudge := dy = 0 ifTrue: [nil] ifFalse: [{aRect. dy}].
    self send: {#nudge. aRect left. aRect top. aRect width. aRect height. dy}
  ]
  "dernier décalage envoyé {rectangle. dy}, nil sans décalage"
  lastNudge [ ^lastNudge ]
  "forme du pointeur (version 4) : #arrow #text #hand #resize #resizeH #resizeV #move #wait #forbidden,
   envoyée seulement quand elle change"
  canCursor [ ^self version >= 4 ]
  cursor: aSymbol [
    (self canCursor and: [aSymbol ~~ lastCursor]) ifFalse: [^self].
    (self class cursorNames includes: aSymbol) ifFalse: [^self].
    lastCursor := aSymbol.
    self send: {#cursor. aSymbol}
  ]
  lastCursor [ ^lastCursor ]
  "saisie composée (version 5) : place du curseur de texte (Rect en pixels), pour la fenêtre de
   l'IME ; envoyée quand elle change"
  canCompose [ ^self version >= 5 ]
  caret: aRect [
    | c |
    self canCompose ifFalse: [^self].
    c := {aRect left. aRect top. aRect width. aRect height}.
    c = lastCaret ifTrue: [^self].
    lastCaret := c.
    self send: {#caret} , c
  ]
  lastCaret [ ^lastCaret ]
  "fenêtres du système (version 7) : la fenêtre id (1 à 15) s'ouvre à côté de la principale ; les
   messages de dessin vont à la cible (target:, 0 : la principale), ses événements reviennent
   enveloppés (post:)"
  "arbre d'accessibilité (version 8) : nœuds {id. parent. rôle. nom. valeur. états. x. y. l. h}
   posés ou changés, ids retirés, id du focus"
  canAccessibility [ ^self version >= 8 ]
  accessibility: sets removed: ids focus: id [ self send: {#a11y. sets asArray. ids asArray. id} ]
  canOpenWindows [ ^self version >= 7 and: [((limits ifNil: [#()]) includes: #oneWindow) not] ]
  openWindow: id title: aString width: w height: h [ self send: {#openWindow. id. aString. w. h} ]
  closeWindow: id [
    self send: {#closeWindow. id}.
    target = id ifTrue: [target := 0]
  ]
  target: id [
    (target ifNil: [0]) = id ifTrue: [^self].
    target := id.
    self send: {#target. id}
  ]
  DisplaySession class >> cursorNames [ ^#(#arrow #text #hand #resize #resizeH #resizeV #move #wait #forbidden) ]
  "parts de cran de la molette pas encore rendues en crans {dx. dy} (crans × 100)"
  wheelRest [ ^wheelRest ]
  resetWheelRest [ wheelRest := #(0 0) ]
  "défilement fait par l'assistant dans son image (sans renvoyer les pixels)"
  scroll: aRect dx: dx dy: dy [ self send: {#scroll. aRect left. aRect top. aRect width. aRect height. dx. dy} ]
  present [ self send: #(#present) ]
  "attend que l'assistant ait affiché tout ce qui précède ; rend le temps de l'aller-retour (µs)"
  sync [
    | n sem t0 |
    syncCount := syncCount + 1. n := syncCount.
    sem := Semaphore new.
    syncs at: n put: sem.
    t0 := Delay clock.
    self send: {#sync. n}.
    sem wait.
    ^Delay clock - t0
  ]
  "empreinte (FNV-1a 32 bits) de l'image que garde l'assistant"
  remoteChecksum [ self send: #(#checksum). ^checksums next ]
  "empreinte de ce que l'assistant montre, calques compris (fenêtre soulevée, bande décalée)"
  shownChecksum [ self send: #(#shown). ^checksums next ]
  "l'arbre d'accessibilité gardé par l'assistant : {focus. nœuds} (tests)"
  remoteAccessibility [ self send: #(#a11yDump). ^checksums next ]
  clipboardText: aString [ self send: {#clipboardSet. aString} ]
  clipboardText [ self send: #(#clipboardGet). ^clipboard next ]
  "événement renvoyé tel quel par l'assistant (tests du chemin retour)"
  echo: anEvent [ self send: {#echo. anEvent} ]
  close [ [self send: #(#close)] on: Error do: [:e | nil]. transport close ]

  "--- événements"
  nextEvent [ ^events next ]
  pollEvent [ ^events isEmpty ifTrue: [nil] ifFalse: [events next] ]
  hasEvents [ ^events isEmpty not ]
  "dernière taille annoncée {largeur. hauteur. échelle}"
  screenSize [ ^sizeInfo ]
  readLoop [
    | m |
    [(m := transport receive) notNil] whileTrue: [
      [self dispatch: (Wire decode: m)] on: Error do: [:e | nil]].
    events nextPut: #(#close)
  ]
  dispatch: msg [
    | k |
    (msg isArray and: [msg notEmpty]) ifFalse: [^self].
    k := msg first.
    k == #synced ifTrue: [^(syncs removeKey: (msg at: 2) ifAbsent: [nil]) ifNotNil: [:s | s signal]].
    (k == #checksum or: [k == #shown]) ifTrue: [^checksums nextPut: (msg at: 2)].
    k == #a11yDump ifTrue: [^checksums nextPut: (msg copyFrom: 2 to: 3)].
    k == #clipboard ifTrue: [^clipboard nextPut: (msg at: 2)].
    k == #hello ifTrue: [
      version := msg at: 2.
      "limites de l'assistant : #oneWindow (la page) ; au plus 16 noms"
      limits := (msg size >= 4 and: [(msg at: 4) isArray]) ifTrue: [((msg at: 4) copyFrom: 1 to: ((msg at: 4) size min: 16)) select: [:x | x isSymbol]] ifFalse: [#()].
      ^self].
    k == #motion ifTrue: [reducedMotion := msg size = 2 and: [(msg at: 2) = 1]. ^self].
    k == #from ifTrue: [from := (msg size = 2 and: [(msg at: 2) isInteger and: [(msg at: 2) between: 1 and: 15]]) ifTrue: [msg at: 2] ifFalse: [nil]. ^self].
    k == #size ifTrue: [from isNil ifTrue: [sizeInfo := msg copyFrom: 2 to: 4]. ^self post: msg].
    k == #key ifTrue: [^(self keyEvent: msg) ifNotNil: [:ev | self post: ev]].
    k == #mouse ifTrue: [^self post: (self mouseEvent: msg)].
    k == #preedit ifTrue: [^(self preeditEvent: msg) ifNotNil: [:ev | self post: ev]].
    k == #commit ifTrue: [^(self commitKeys: msg) do: [:cp | self post: cp]].
    k == #wheel ifTrue: [^(self wheelEvents: msg) do: [:ev | self post: ev]].
    k == #files ifTrue: [^(self filesEvent: msg) ifNotNil: [:ev | self post: ev]].
    k == #fileData ifTrue: [^(self fileDataEvent: msg) ifNotNil: [:ev | self post: ev]].
    self post: msg
  ]
  "un événement d'une fenêtre du système autre que la principale (après {#from. id}, version 7)
   arrive enveloppé : {#inWindow. id. événement}"
  post: ev [
    from isNil ifTrue: [^events nextPut: ev].
    events nextPut: {#inWindow. from. ev}
  ]
  "{#key. nom. point de code. modificateurs. appuyée?} -> entier du terminal (Key), nil pour un
   relâchement ou une touche de modificateur seule"
  keyEvent: msg [
    | name cp mods code special |
    (msg at: 5) ifFalse: [^nil].
    name := msg at: 2. cp := msg at: 3. mods := msg at: 4.
    (#('Shift_L' 'Shift_R' 'Control_L' 'Control_R' 'Alt_L' 'Alt_R' 'Super_L' 'Super_R' 'Meta_L' 'Meta_R' 'ISO_Level3_Shift' 'Caps_Lock' 'Num_Lock') includes: name) ifTrue: [^nil].
    special := self class specialKeys at: name ifAbsent: [nil].
    code := special ifNil: [cp].
    code = 0 ifTrue: [^nil].
    "une touche imprimable porte déjà Maj dans son caractère"
    (special isNil and: [cp > 32]) ifTrue: [mods := mods bitAnd: 14].
    ^code + ((mods bitAnd: 1) * 16777216) + ((mods // 2 bitAnd: 1) * 67108864) + ((mods // 4 bitAnd: 1) * 33554432) + ((mods // 8 bitAnd: 1) * 134217728)
  ]
  "{#files. x. y. chemins} (version 6) : fichiers déposés depuis le système ; chemins absolus, sans
   octet nul, au plus 64 de moins de 4096 octets ; nil s'il est mal formé (les chemins restent non
   fiables : le bureau vérifie qu'ils existent et ne les donne qu'à l'application qui les prend)"
  filesEvent: msg [
    | ps |
    (msg size = 4 and: [(msg at: 2) isInteger and: [(msg at: 3) isInteger and: [(msg at: 4) isArray]]]) ifFalse: [^nil].
    ps := (((msg at: 4) copyFrom: 1 to: ((msg at: 4) size min: 64)) select: [:p | self class isDroppedPath: p]) asArray.
    ps isEmpty ifTrue: [^nil].
    ^{#files. msg at: 2. msg at: 3. ps}
  ]
  DisplaySession class >> isDroppedPath: p [
    ^p isString and: [p notEmpty and: [p size < 4096 and: [(p at: 1) = $/ and: [(p includes: (Character value: 0)) not]]]]
  ]
  "{#fileData. x. y. nom. début. octets. fini} (page web, version 6) : un morceau d'un fichier
   déposé, dont la page n'a pas le chemin ; morceaux de 256 Ko au plus, nom de 255 caractères au
   plus ; nil s'il est mal formé"
  fileDataEvent: msg [
    (msg size = 7 and: [(msg at: 2) isInteger and: [(msg at: 3) isInteger and: [(msg at: 4) isString and: [(msg at: 5) isInteger]]]]) ifFalse: [^nil].
    ((msg at: 4) isEmpty or: [(msg at: 4) size > 255 or: [(msg at: 5) < 0]]) ifTrue: [^nil].
    (((msg at: 6) isKindOf: ByteArray) and: [(msg at: 6) size <= 262144 and: [(msg at: 7) == true or: [(msg at: 7) == false]]]) ifFalse: [^nil].
    ^msg
  ]
  "{#preedit. texte. curseur} : le texte en composition (au plus 256 caractères), le curseur borné ;
   nil s'il est mal formé"
  preeditEvent: msg [
    | t |
    (msg size = 3 and: [(msg at: 2) isString and: [(msg at: 3) isInteger]]) ifFalse: [^nil].
    t := (msg at: 2) codePoints.
    t := t copyFrom: 1 to: (t size min: 256).
    ^{#preedit. String fromCodePoints: t. ((msg at: 3) max: 0) min: t size}
  ]
  "{#commit. texte} : le texte composé, tapé comme au clavier (au plus 4096 caractères ; les
   caractères de contrôle sont ignorés)"
  commitKeys: msg [
    | cps |
    (msg size = 2 and: [(msg at: 2) isString]) ifFalse: [^#()].
    cps := (msg at: 2) codePoints.
    ^(cps copyFrom: 1 to: (cps size min: 4096)) select: [:cp | cp >= 32 and: [cp ~= 127]]
  ]
  DisplaySession class >> specialKeys [
    | d |
    d := Dictionary new.
    d at: 'Return' put: 13; at: 'KP_Enter' put: 13; at: 'Tab' put: 9; at: 'ISO_Left_Tab' put: 9; at: 'Escape' put: 27; at: 'BackSpace' put: 127.
    d at: 'Up' put: Key up; at: 'Down' put: Key down; at: 'Right' put: Key right; at: 'Left' put: Key left.
    d at: 'Home' put: Key home; at: 'End' put: Key end; at: 'Page_Up' put: Key pageUp; at: 'Page_Down' put: Key pageDown.
    d at: 'Insert' put: Key insert; at: 'Delete' put: Key delete.
    1 to: 12 do: [:i | d at: 'F' , i printString put: (Key function: i)].
    ^d
  ]
  "modificateurs de l'assistant (1 Maj, 2 Ctrl, 4 Alt) -> ceux de MouseEvent (1 Maj, 2 Alt, 4 Ctrl)"
  mouseMods: m [ ^(m bitAnd: 1) + ((m // 4 bitAnd: 1) * 2) + ((m // 2 bitAnd: 1) * 4) ]
  "{#mouse. quoi. x. y. bouton. mods} -> entier du terminal (MouseEvent), en pixels"
  mouseEvent: msg [
    | what b x y |
    what := msg at: 2. x := (msg at: 3) max: 0. y := (msg at: 4) max: 0.
    b := #(0 1 2) at: (((msg at: 5) max: 1) min: 3).
    what == #down ifTrue: [buttons := b + 1. ^MouseEvent encode: b action: 0 x: x y: y mods: (self mouseMods: (msg at: 6))].
    what == #up ifTrue: [buttons := 0. ^MouseEvent encode: b action: 1 x: x y: y mods: (self mouseMods: (msg at: 6))].
    ^MouseEvent encode: (buttons = 0 ifTrue: [3] ifFalse: [buttons - 1]) action: 2 x: x y: y mods: (self mouseMods: (msg at: 6))
  ]
  "{#wheel. dx. dy. x. y. mods} (crans × 100) -> un événement par cran (boutons 4 à 7). Avec un
   assistant de version 3, les parts de cran se cumulent : un cran entier donne un événement, le reste
   est annoncé par {#wheelRest. dx. dy. x. y} quand il change (défilement au pixel près)"
  wheelEvents: msg [
    | r dx dy rx ry |
    r := OrderedCollection new. dx := msg at: 2. dy := msg at: 3.
    self version >= 3 ifTrue: [
      rx := wheelRest first + dx. ry := wheelRest last + dy.
      dx := (rx quo: 100) * 100. dy := (ry quo: 100) * 100.
      rx := rx - dx. ry := ry - dy.
      r addAll: (self wheelEventsDx: dx dy: dy msg: msg).
      {rx. ry} = wheelRest ifFalse: [
        wheelRest := {rx. ry}.
        r add: {#wheelRest. rx. ry. (msg at: 4) max: 0. (msg at: 5) max: 0}].
      ^r].
    ^self wheelEventsDx: dx dy: dy msg: msg
  ]
  wheelEventsDx: dx dy: dy msg: msg [
    | r |
    r := OrderedCollection new.
    (dy abs + 50 // 100 max: (dy = 0 ifTrue: [0] ifFalse: [1])) timesRepeat: [
      r add: (MouseEvent encode: (dy > 0 ifTrue: [5] ifFalse: [4]) action: 0 x: ((msg at: 4) max: 0) y: ((msg at: 5) max: 0) mods: (self mouseMods: (msg at: 6)))].
    (dx abs + 50 // 100 max: (dx = 0 ifTrue: [0] ifFalse: [1])) timesRepeat: [
      r add: (MouseEvent encode: (dx > 0 ifTrue: [7] ifFalse: [6]) action: 0 x: ((msg at: 4) max: 0) y: ((msg at: 5) max: 0) mods: (self mouseMods: (msg at: 6)))].
    ^r
  ]
]

"L'assistant en mémoire, pour le harnais : même protocole que ffi/st-display --headless (image
 gardée, empreinte FNV-1a, écho), sans fenêtre. Les événements se jouent par echo:."
Object subclass: DisplaySimulator [
  | transport image version forms current a11y a11yFocus |
  DisplaySimulator class >> serve: aTransport [ ^self serve: aTransport version: 10 ]
  DisplaySimulator class >> serve: aTransport version: v [ | s | s := self basicNew setTransport: aTransport version: v. [s loop] fork. ^s ]
  setTransport: t version: v [ transport := t. version := v ]
  image [ ^image ]
  "arbre d'accessibilité reçu : id -> nœud, et le focus"
  a11yNodes [ ^a11y ifNil: [Dictionary new] ]
  a11yFocus [ ^a11yFocus ]
  "image de la fenêtre du système id (0 : la principale), nil si elle n'est pas ouverte"
  imageOf: id [
    id = (current ifNil: [0]) ifTrue: [^image].
    ^forms isNil ifTrue: [nil] ifFalse: [forms at: id ifAbsent: [nil]]
  ]
  target: id [
    forms isNil ifTrue: [forms := Dictionary new].
    id = (current ifNil: [0]) ifTrue: [^self].
    (id = 0 or: [forms includesKey: id]) ifFalse: [^self].
    forms at: (current ifNil: [0]) put: image.
    current := id.
    image := forms at: id
  ]
  loop [
    | m |
    [(m := transport receive) notNil] whileTrue: [ | msg |
      msg := Wire decode: m.
      msg first == #close ifTrue: [^transport close].
      self serve: msg]
  ]
  reply: anArray [ transport send: (Wire encode: anArray) ]
  serve: msg [
    | k |
    k := msg first.
    k == #hello ifTrue: [
      self reply: {#hello. version. 'st-display (simulé)'}.
      ^version >= 9 ifTrue: [self reply: #(#motion 0)]].
    k == #shown ifTrue: [^self reply: {#shown. DisplaySimulator checksumOf: image}].
    k == #open ifTrue: [image := Form width: (msg at: 3) height: (msg at: 4). ^self reply: {#size. msg at: 3. msg at: 4. 1}].
    k == #openWindow ifTrue: [
      forms isNil ifTrue: [forms := Dictionary new].
      ((msg at: 2) between: 1 and: 15) ifFalse: [^self].
      forms at: (msg at: 2) put: (Form width: (msg at: 4) height: (msg at: 5)).
      self reply: {#from. msg at: 2}; reply: {#size. msg at: 4. msg at: 5. 1}.
      ^self reply: #(#from 0)].
    k == #target ifTrue: [^self target: (msg at: 2)].
    k == #a11y ifTrue: [
      a11y isNil ifTrue: [a11y := Dictionary new].
      (msg at: 3) do: [:id | a11y removeKey: id ifAbsent: [nil]].
      (msg at: 2) do: [:n | a11y at: n first put: n].
      ^a11yFocus := msg at: 4].
    k == #a11yDump ifTrue: [^self reply: {#a11yDump. a11yFocus ifNil: [0]. (self a11yNodes values asArray sort: [:a :b | a first <= b first]; yourself)}].
    k == #closeWindow ifTrue: [
      (msg at: 2) = current ifTrue: [self target: 0].
      ^forms isNil ifFalse: [forms removeKey: (msg at: 2) ifAbsent: [nil]]].
    k == #damage ifTrue: [ | f |
      f := Form width: (msg at: 4) height: (msg at: 5).
      f bits primReplaceFrom: 1 to: f bits size with: (msg at: 6) startingAt: 1.
      ^image draw: f atX: (msg at: 2) y: (msg at: 3)].
    k == #scroll ifTrue: [^image scroll: (Rect x: (msg at: 2) y: (msg at: 3) width: (msg at: 4) height: (msg at: 5)) dx: (msg at: 6) dy: (msg at: 7)].
    k == #sync ifTrue: [^self reply: {#synced. msg at: 2}].
    k == #checksum ifTrue: [^self reply: {#checksum. DisplaySimulator checksumOf: image}].
    k == #clipboardGet ifTrue: [^self reply: #(#clipboard nil)].
    k == #echo ifTrue: [^self reply: (msg at: 2)]
    "lift, liftHole, drop, pointer, nudge, cursor, caret : la fenêtre soulevée et la bande décalée ne sont pas dans l'image (ni
     dans l'empreinte ; le simulateur ne les montre pas)"
  ]
  "FNV-1a 32 bits des octets B G R de chaque pixel (comme l'assistant)"
  DisplaySimulator class >> checksumOf: aForm [
    | h bits |
    h := 2166136261.
    aForm isNil ifTrue: [^h].
    bits := aForm bits.
    1 to: bits size do: [:i | i \\ 4 = 0 ifFalse: [h := ((h bitXor: (bits at: i)) * 16777619) bitAnd: 4294967295]].
    ^h
  ]
]

"Démonstration de l'écran natif (st --gui=native, avant le bureau natif de l'étape 8) : une fenêtre
 aux couleurs du thème, du texte, les icônes ; la dernière touche et la souris s'affichent."
Object subclass: NativeScreenDemo [
  | session form font last |
  NativeScreenDemo class >> run [ ^self new runOn: DisplaySession open ]
  runOn: aSession [
    | ev |
    session := aSession.
    font := Fonts named: #sans size: 15.
    session openTitle: 'Monolithe' width: 720 height: 360.
    form := Form width: 720 height: 360 color: 16rE6E6E1.
    last := 'appuyer sur une touche'.
    [ev := session nextEvent.
     ev = #(#close) or: [ev isArray and: [ev first == #close]]] whileFalse: [self handle: ev].
    session close
  ]
  handle: ev [
    ev isArray ifTrue: [
      ev first == #size ifTrue: [form := Form width: (ev at: 2) height: (ev at: 3) color: 16rE6E6E1. self paint].
      ^self].
    (Key isMouse: ev)
      ifTrue: [last := (MouseEvent from: ev) describe]
      ifFalse: [last := 'touche ' , (Key describe: ev)].
    self paintStatus
  ]
  paint [
    | c x |
    c := PixelCanvas on: form.
    c fill: (Rect x: 0 y: 0 width: form width height: 28) color: 16rFFFFFF.
    c hline: 0 y: 28 width: form width color: 0.
    (Fonts named: #sansBold size: 15) draw: 'Monolithe — écran natif' on: c atX: 12 y: 5 ink: 0 paper: 16rFFFFFF.
    font draw: 'Polices vectorielles et icônes rendues en Smalltalk, affichées par st-display.' on: c atX: 12 y: 48 ink: 16r1A1A1A paper: 16rE6E6E1.
    x := 12.
    Icons names do: [:n | c draw: (Icons form: n size: 32 palette: IconPalette color background: 16rE6E6E1) atX: x y: 90. x := x + 42].
    session showAll: form.
    self paintStatus
  ]
  paintStatus [
    | c r |
    c := PixelCanvas on: form.
    r := Rect x: 0 y: form height - 30 width: form width height: 30.
    c fill: r color: 16rD0D0CA.
    (Fonts named: #system size: 13) draw: last on: c atX: 12 y: form height - 24 ink: 0 paper: 16rD0D0CA.
    session show: form rect: r; present
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character Delay Dictionary Error Fonts Form IconPalette Icons Key MouseEvent Object OrderedCollection PixelCanvas Platform Rect RpcMemoryTransport Semaphore SharedQueue String Wire"
