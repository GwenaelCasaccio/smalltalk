"Noyau : le bureau dans une fenêtre native (IHM native, étape 6 : transition). Le bureau et ses
 applications gardent leurs vues en cellules ; NativeCellDevice tient l'assistant d'affichage
 (DisplaySession), peint l'écran de cellules aux couleurs du thème Monolithe (CellPainter) et
 traduit les événements en ceux du terminal : touches telles quelles, souris en cellules."
Object subclass: NativeCellDevice [
  | session settings theme painter columns rows queue pump lastCell prewarm pixelSize lastSubY pressAt releaseAt nudgeTarget nudgeStamp preedit incoming filesTarget systemWindows windowTarget a11yTarget a11yIds a11yNext a11yLast a11yFocus a11yStamp lastPixel motions motionForced framesShown |
  "fenêtre de 100 × 32 cellules aux réglages de ~/.st/ui-settings"
  NativeCellDevice class >> open [
    | d |
    d := self on: DisplaySession open settings: UiSettings load.
    d openTitle: 'Monolithe' columns: 100 rows: 32.
    ^d
  ]
  "caches du rendu (glyphes, icônes, décorations) remplis d'avance pour chaque échelle d'écran de
   scales : un bureau natif rendu une fois sur l'écran simulé, aux réglages par défaut (une petite
   grille : l'image de l'écran est dans le tas). Les décorations de taille fixe (icônes du bureau,
   cases, boutons du cadre) servent ensuite à toute taille de fenêtre. Les lignes de texte de ce
   bureau d'essai (sorte #lines) ne sont pas gardées : elles se refont vite depuis les glyphes en
   cache, et celles des deux échelles pèsent plus d'un mégaoctet dans le tas de 32 Mo de la page"
  NativeCellDevice class >> prewarmScales: scales [
    scales do: [:s | | dev d |
      dev := self on: DisplaySession simulated settings: UiSettings new.
      dev openTitle: 'Monolithe' columns: 1 rows: 1.
      dev resize: {#size. 1. 1. s}.
      dev resize: {#size. 40 * dev painter cellWidth. 22 * dev painter cellHeight. s}.
      [d := Desktop on: (Screen width: dev columns height: dev rows).
       d device: dev.
       d invalidate.
       d refresh.
       dev prewarmGlyphs]
        ensure: [dev close]].
    Color caches flush: #lines
  ]
  NativeCellDevice class >> on: aSession settings: aUiSettings [ ^self basicNew setSession: aSession settings: aUiSettings ]
  setSession: s settings: u [
    session := s. settings := u.
    queue := SharedQueue new.
    self useTheme: (MonolitheTheme settings: u).
    columns := 1. rows := 1
  ]
  useTheme: aTheme [ theme := aTheme. painter := CellPainter theme: aTheme ]
  "échelle venue de l'assistant (non fiable) : un entier de 1 à 8"
  NativeCellDevice class >> isScale: s [ ^s isInteger and: [s between: 1 and: 8] ]
  settings [ ^settings ]
  "nouveaux réglages (Préférences) : thème et peintre refaits, grille recalculée pour la taille de
   la fenêtre (l'échelle et la taille du code changent celle des cellules) ; le bureau suit par le
   signal de taille"
  useSettings: aUiSettings [
    settings := aUiSettings.
    self useTheme: (MonolitheTheme settings: aUiSettings deviceScale: theme deviceScale).
    pixelSize isNil ifFalse: [
      columns := painter columnsFor: pixelSize first.
      rows := painter rowsFor: pixelSize last].
    queue nextPut: Key signal
  ]
  session [ ^session ]
  theme [ ^theme ]
  painter [ ^painter ]
  "décalage vertical du dernier pointeur dans sa cellule (pixels) : les menus de NeXT, dont les
   rangées ne suivent pas la grille, s'en servent pour trouver l'entrée sous le pointeur"
  lastSubY [ ^lastSubY ifNil: [painter isNil ifTrue: [0] ifFalse: [painter cellHeight // 2]] ]
  "ouvre la fenêtre, attend sa taille réelle, puis lit les événements (processus au-dessus du
   compositeur : la saisie n'attend pas une application occupée)"
  openTitle: aString columns: c rows: r [
    | ev |
    session openTitle: aString width: c * painter cellWidth height: r * painter cellHeight.
    [ev := session nextEvent. ev isArray and: [ev first == #size]] whileFalse.
    self resize: ev.
    pump := [self pumpLoop] forkAt: Desktop compositorPriority + 1.
    pump name: 'écran natif'.
    "glyphes du code rastérisés d'avance, sous les calculs : la première image va plus vite"
    prewarm := [self prewarmGlyphs] forkAt: 3
  ]
  prewarmGlyphs [
    #(#code #codeBold) do: [:role | | f |
      f := theme font: role.
      32 to: 126 do: [:cp | f glyphFor: cp]]
  ]
  pumpLoop [ [self handle: session nextEvent] whileTrue. pump := nil ]
  "dernier point du pointeur en pixels (texte proportionnel, ProseView : le glyphe sous la souris)"
  lastPointerPixels [ ^lastPixel ]
  "un événement de l'assistant -> la file du bureau (codage du terminal) ; faux à la fermeture"
  handle: ev [
    | m cx cy |
    ev isInteger ifTrue: [
      (Key isMouse: ev) ifFalse: [queue nextPut: ev. ^true].
      m := MouseEvent from: ev.
      "appui et relâchement en pixels : le glissé au pixel près pose la fenêtre où l'assistant l'a montrée"
      m action = 0 ifTrue: [pressAt := {m x. m y}].
      m action = 1 ifTrue: [releaseAt := {m x. m y}].
      cx := m x // painter cellWidth min: columns - 1. cy := m y // painter cellHeight min: rows - 1.
      lastSubY := m y \\ painter cellHeight.
      lastPixel := {m x. m y}.
      "un mouvement qui reste dans la même cellule ne dit rien de plus au bureau"
      (m action = 2 and: [lastCell = {cx. cy. m button}]) ifTrue: [^true].
      lastCell := {cx. cy. m button}.
      queue nextPut: (MouseEvent encode: m button action: m action x: cx y: cy mods: m mods).
      ^true].
    ev isArray ifFalse: [^true].
    ev first == #size ifTrue: [self resize: ev. queue nextPut: Key signal].
    ev first == #close ifTrue: [queue nextPut: -1. ^false].
    ev first == #preedit ifTrue: [preedit := (ev at: 2) isEmpty ifTrue: [nil] ifFalse: [ev at: 2]. queue nextPut: Key signal].
    ev first == #inWindow ifTrue: [self windowEvent: (ev at: 3) from: (ev at: 2)].
    ev first == #files ifTrue: [self dropFiles: (ev at: 4) atPixelX: (ev at: 2) y: (ev at: 3)].
    ev first == #fileData ifTrue: [self fileData: ev].
    ev first == #wheelRest ifTrue: [self wheelRest: (ev at: 3) atX: (ev at: 4) y: (ev at: 5)].
    "page web : le texte collé, comme un collage du terminal (au plus 1 Mo)"
    (ev first == #paste and: [(ev at: 2) isString]) ifTrue: [
      queue nextPut: Key pasteStart.
      ((ev at: 2) copyFrom: 1 to: ((ev at: 2) size min: 1048576)) codePoints do: [:cp | queue nextPut: cp].
      queue nextPut: Key pasteEnd].
    ^true
  ]
  "{#size. largeur. hauteur. échelle} : nouvelle grille ; le thème suit l'échelle de l'écran"
  "l'échelle du moniteur (HiDPI) arrive avec la taille ; un changement de moniteur la change à chaud
   (épique #522, étape 12) : thème et peintre refaits, caches vidés, tout repeint"
  resize: ev [
    (self class isScale: (ev at: 4)) ifFalse: [^self].
    (ev at: 4) = theme deviceScale ifFalse: [
      Color caches flush.
      self useTheme: (theme withDeviceScale: (ev at: 4))].
    pixelSize := {ev at: 2. ev at: 3}.
    columns := painter columnsFor: (ev at: 2).
    rows := painter rowsFor: (ev at: 3)
  ]

  "--- protocole du bureau (comme TerminalDevice)"
  columns [ ^columns ]
  rows [ ^rows ]
  inputReady [ ^queue isEmpty not ]
  readEvent [ ^queue next ]
  readEventOrSignal [ ^queue next ]
  wakeUp [ queue nextPut: Key signal ]
  isNative [ ^true ]
  "glissé au pixel près : l'assistant montre les cellules aRect soulevées et les déplace avec le
   pointeur ; drop les repose. liftDelta : le déplacement du dernier appui au dernier relâchement, en
   cellules arrondies (là où l'assistant montrait la fenêtre, à moins d'une demi-cellule près)"
  canLift [ ^session canLift ]
  lift: aRect [ session lift: (painter pixelsOf: aRect) ]
  "lift: avec les pixels de aRect gardés par le peintre, pour les reposer au lâcher (placeLifted:) ;
   hole (cellules, ou nil) : la partie transparente de la fenêtre (rangée du titre hors de l'onglet),
   que l'assistant ne dessine pas avec elle (version 10) et que le peintre ne repose pas : repeinte
   depuis l'écran à la nouvelle place"
  lift: aRect on: aScreen hole: hole [
    painter keepLifted: aRect on: aScreen hole: hole.
    self lift: aRect.
    (hole notNil and: [session canLiftHole]) ifTrue: [session liftHole: (painter pixelsOf: hole)]
  ]
  drop [ session drop ]
  "la fenêtre soulevée est posée à from décalé de dx dy (cellules) ; dx = nil : elle ne l'est pas"
  placeLiftedBy: dx dy: dy on: aScreen [
    dx isNil ifTrue: [^painter forgetLifted].
    painter placeLiftedBy: dx dy: dy on: aScreen
  ]
  liftDelta [
    (pressAt isNil or: [releaseAt isNil]) ifTrue: [^#(0 0)].
    ^{((releaseAt first - pressAt first) / painter cellWidth) rounded. ((releaseAt last - pressAt last) / painter cellHeight) rounded}
  ]
  "forme du pointeur (assistant de version 4 ; sinon rien)"
  cursor: aSymbol [ session cursor: aSymbol ]
  "défilement au pixel près (assistant de version 3) : les parts de cran de la molette décalent dans
   l'assistant la vue qui défile sous le pointeur (trois rangées par cran, comme les vues) ; un cran
   entier fait défiler la vue d'autant, et le reste repart de là. Sans molette pendant NudgeDelay ms,
   la vue revient à la grille. nudgeTarget : bloc du bureau, cellule -> rectangle (cellules) de la vue
   qui défile, ou nil"
  nudgeTarget: aBlock [ nudgeTarget := aBlock ]
  "à qui vont les fichiers déposés : bloc [:chemins :cx :cy | …] posé par le bureau"
  filesTarget: aBlock [ filesTarget := aBlock ]
  "à qui vont les événements des fenêtres du système : bloc [:fenêtre :événement | …] posé par le
   bureau"
  windowTarget: aBlock [ windowTarget := aBlock ]
  "d'où vient l'arbre d'accessibilité : bloc [ {nœuds. vue du focus} ] posé par le bureau"
  a11yTarget: aBlock [ a11yTarget := aBlock ]
  NativeCellDevice class >> nudgeDelayMs [ ^150 ]
  wheelRest: ry atX: px y: py [
    | rect dy stamp |
    nudgeStamp := (nudgeStamp ifNil: [0]) + 1.
    (ry = 0 or: [nudgeTarget isNil or: [session canNudge not]]) ifTrue: [^self endNudge].
    rect := nudgeTarget value: (px // painter cellWidth min: columns - 1) value: (py // painter cellHeight min: rows - 1).
    rect isNil ifTrue: [^self endNudge].
    dy := (0 - ry) * 3 * painter cellHeight quo: 100.
    session nudge: (painter pixelsOf: rect) dy: dy.
    stamp := nudgeStamp.
    [(Delay forMilliseconds: self class nudgeDelayMs) wait.
     stamp = nudgeStamp ifTrue: [self endNudge]] forkAt: Desktop compositorPriority + 1
  ]
  "la vue revient à la grille : fin du décalage, parts de cran oubliées"
  endNudge [
    session resetWheelRest.
    session lastNudge isNil ifFalse: [session nudge: session lastNudge first dy: 0]
  ]
  enter [ ]
  "décale les cellules aRect de aScreen de dx dy dans l'image déjà peinte, puis dans celle de
   l'assistant (#scroll : sans renvoyer les pixels) ; le rendu suivant ne repeint que ce qui diffère"
  scroll: aRect dx: dx dy: dy on: aScreen [
    | px |
    px := painter scroll: aRect dx: dx dy: dy on: aScreen.
    px isNil ifTrue: [^self].
    session scroll: px dx: dx * painter cellWidth dy: dy * painter cellHeight
  ]
  "sans place pour l'image d'une grille plus grande (plein écran, tas plein et morcelé), le bureau
   revient à la grille d'avant au lieu de s'arrêter : le reste de la fenêtre reste vide jusqu'au
   prochain changement de taille"
  present: aScreen [
    | rects saved ms areas befores |
    "animations notées depuis l'image précédente : la zone d'avant gardée"
    ms := motions. motions := nil.
    (ms notNil and: [painter form notNil]) ifTrue: [
      areas := ms collect: [:m | self motionArea: m].
      befores := areas collect: [:r | painter form copyRect: r]].
    saved := self showPreeditOn: aScreen.
    rects := painter paint: aScreen.
    saved isNil ifFalse: [saved do: [:p | aScreen cells at: p first put: p last]].
    self noteCaretOf: aScreen.
    a11yTarget isNil ifFalse: [self noteAccessibility].
    rects isNil ifTrue: [
      columns := painter columns max: 1. rows := painter rows max: 1.
      queue nextPut: Key signal.
      ^self].
    rects isEmpty ifTrue: [^self].
    befores isNil ifFalse: [rects := rects , (self play: ms areas: areas before: befores)].
    session show: painter form rects: rects.
    session present
  ]
  "--- animations courtes (épique #522, étape 11) : quelques images intermédiaires composées entre
   les pixels d'avant et ceux d'après d'une zone (fond connu, sans transparence), montrées en
   ~100 ms ; coupées par la préférence (UiSettings motion), par le réglage du système (version 9)
   et avec un assistant simulé (harnais : empreintes stables), sauf forceMotion: (tests).
   {#reveal. cellules} : dévoilée de haut en bas (menu) ; {#wipe. cellules. #right|#left} :
   balayée (interrupteur) ; {#slide. cellules} : glisse depuis la droite (notification) ;
   {#zoom. de. vers} : cadres de la fenêtre vers sa tuile (réduction dans le Dock)"
  motionFrames [ ^6 ]
  animates [
    session isNil ifTrue: [^false].
    (session respondsTo: #reducedMotion) ifFalse: [^false].
    session reducedMotion ifTrue: [^false].
    (settings notNil and: [settings motion == #off]) ifTrue: [^false].
    ^session isSimulated not or: [motionForced == true]
  ]
  forceMotion: aBoolean [ motionForced := aBoolean ]
  "images intermédiaires montrées (tests)"
  framesShown [ ^framesShown ifNil: [0] ]
  noteMotion: anArray [
    self animates ifFalse: [^self].
    motions isNil ifTrue: [motions := OrderedCollection new].
    motions size < 4 ifTrue: [motions add: anArray]
  ]
  motionArea: m [
    | r |
    r := painter pixelsOf: (m at: 2).
    m first == #zoom ifTrue: [r := r merge: (painter pixelsOf: (m at: 3))].
    ^r intersect: painter form bounds
  ]
  play: ms areas: areas before: befores [
    | afters n |
    afters := areas collect: [:r | painter form copyRect: r].
    n := self motionFrames.
    1 to: n - 1 do: [:k |
      ms doWithIndex: [:m :i | | b a |
        b := befores at: i. a := afters at: i.
        (b width = a width and: [b height = a height and: [a width > 0 and: [a height > 0]]]) ifTrue: [ | f |
          f := self motion: m frame: k of: n before: b after: a area: (areas at: i).
          painter form copy: f rect: f bounds toX: (areas at: i) x y: (areas at: i) y]].
      session show: painter form rects: areas.
      session present.
      framesShown := self framesShown + 1.
      (Delay forMilliseconds: 16) wait].
    areas doWithIndex: [:r :i | | a | a := afters at: i. painter form copy: a rect: a bounds toX: r x y: r y].
    ^areas
  ]
  motion: m frame: k of: n before: b after: a area: r [
    | f w h kind |
    w := b width. h := b height. kind := m first.
    kind == #zoom ifTrue: [ | from to lerp z |
      f := a copyRect: a bounds.
      from := painter pixelsOf: (m at: 2). to := painter pixelsOf: (m at: 3).
      lerp := [:p :q | p + ((q - p) * k quo: n)].
      z := Rect x: (lerp value: from x value: to x) - r x y: (lerp value: from y value: to y) - r y
        width: ((lerp value: from width value: to width) max: 2) height: ((lerp value: from height value: to height) max: 2).
      (PixelCanvas on: f) frame: z color: ((theme respondsTo: #color:) ifTrue: [theme color: #ink] ifFalse: [0]) width: 2.
      ^f].
    f := b copyRect: b bounds.
    kind == #reveal ifTrue: [f copy: a rect: (Rect x: 0 y: 0 width: w height: ((h * k quo: n) max: 1)) toX: 0 y: 0].
    kind == #wipe ifTrue: [ | cw |
      cw := (w * k quo: n) max: 1.
      (m size >= 3 and: [(m at: 3) == #left])
        ifTrue: [f copy: a rect: (Rect x: w - cw y: 0 width: cw height: h) toX: w - cw y: 0]
        ifFalse: [f copy: a rect: (Rect x: 0 y: 0 width: cw height: h) toX: 0 y: 0]].
    kind == #slide ifTrue: [ | off |
      off := w * (n - k) quo: n.
      f copy: a rect: (Rect x: 0 y: 0 width: w - off height: h) toX: off y: 0].
    ^f
  ]
  "--- arbre d'accessibilité (version 8) : tiré des vues du bureau au plus tous les 250 ms (pendant
   la frappe, l'arbre ne coûte qu'une lecture d'horloge par image), envoyé par différences"
  noteAccessibility [
    | now |
    session canAccessibility ifFalse: [^self].
    now := Delay millisecondClock.
    (a11yStamp notNil and: [now - a11yStamp < 250]) ifTrue: [^self].
    a11yStamp := now.
    self updateAccessibility
  ]
  updateAccessibility [
    | r ids next sets removes fid |
    r := a11yTarget value.
    ids := IdentityDictionary new.
    (r at: 1) do: [:n |
      ids at: n first put: ((a11yIds ifNil: [IdentityDictionary new]) at: n first ifAbsent: [a11yNext := (a11yNext ifNil: [0]) + 1])].
    next := Dictionary new.
    (r at: 1) do: [:n | | px |
      px := painter pixelsOf: (n at: 7).
      next at: (ids at: n first) put: {ids at: n first. (n at: 2) isNil ifTrue: [0] ifFalse: [ids at: (n at: 2) ifAbsent: [0]]. n at: 3.
        self class a11yText: (n at: 4). self class a11yText: (n at: 5). n at: 6. px left. px top. px width. px height}].
    sets := next values reject: [:p | ((a11yLast ifNil: [Dictionary new]) at: p first ifAbsent: [nil]) = p].
    removes := (a11yLast ifNil: [Dictionary new]) keys reject: [:id | next includesKey: id].
    fid := (r at: 2) isNil ifTrue: [0] ifFalse: [ids at: (r at: 2) ifAbsent: [0]].
    a11yIds := ids. a11yLast := next.
    (sets isEmpty and: [removes isEmpty and: [fid = a11yFocus]]) ifTrue: [^self].
    a11yFocus := fid.
    session accessibility: (sets asArray sort: [:a :b | a first <= b first]; yourself) removed: removes asArray focus: fid
  ]
  NativeCellDevice class >> a11yText: x [
    | s |
    x isNil ifTrue: [^nil].
    s := x isString ifTrue: [x] ifFalse: [x displayString].
    ^s size > 256 ifTrue: [s copyFrom: 1 to: 256] ifFalse: [s]
  ]
  "--- fenêtres du système (version 7 ; la page, qui garde une seule fenêtre, se dit de version 6) :
   une fenêtre du bureau détachée (Desktop>>detach:) est montrée dans une fenêtre à elle, peinte
   depuis son tampon par un peintre à elle"
  canOpenWindows [ ^session canOpenWindows ]
  "le peintre de la fenêtre détachée w (nil si elle n'est pas montrée)"
  painterOfWindow: w [ ^systemWindows isNil ifTrue: [nil] ifFalse: [(systemWindows at: w ifAbsent: [^nil]) at: 2] ]
  systemWindowIds [ ^systemWindows isNil ifTrue: [#()] ifFalse: [(systemWindows values collect: [:e | e first]) asArray] ]
  "les fenêtres détachées montrées ; celles qui ne le sont plus refermées"
  presentWindows: ws [
    systemWindows isNil ifTrue: [ws isEmpty ifTrue: [^self]. systemWindows := IdentityDictionary new].
    (systemWindows keys reject: [:w | ws includes: w]) do: [:w |
      session closeWindow: (systemWindows at: w) first.
      systemWindows removeKey: w].
    ws do: [:w | self presentWindow: w].
    session target: 0.
    systemWindows isEmpty ifTrue: [systemWindows := nil]
  ]
  presentWindow: w [
    | b e rects |
    b := w buffer.
    b isNil ifTrue: [^self].
    e := systemWindows at: w ifAbsent: [nil].
    e isNil ifTrue: [
      e := {self freeWindowId. CellPainter theme: theme. w title}.
      e first isNil ifTrue: [^self].
      systemWindows at: w put: e.
      session openWindow: e first title: w title width: b width * painter cellWidth height: b height * painter cellHeight].
    session target: e first.
    w title = (e at: 3) ifFalse: [e at: 3 put: w title. session title: w title].
    rects := (e at: 2) paint: b.
    (rects isNil or: [rects isEmpty]) ifTrue: [^self].
    session show: (e at: 2) form rects: rects.
    session present
  ]
  freeWindowId [
    | used |
    used := self systemWindowIds.
    1 to: 15 do: [:i | (used includes: i) ifFalse: [^i]].
    ^nil
  ]
  "un événement de la fenêtre du système id : souris en cellules de la fenêtre, touches telles
   quelles, fermeture, focus, taille en cellules ; au bureau, dans le compositeur"
  windowEvent: ev from: id [
    | w p m |
    (systemWindows isNil or: [windowTarget isNil]) ifTrue: [^self].
    w := systemWindows keys detect: [:x | (systemWindows at: x) first = id] ifNone: [^self].
    p := (systemWindows at: w) at: 2.
    ev isInteger ifTrue: [
      (Key isMouse: ev) ifFalse: [windowTarget value: w value: ev. ^queue nextPut: Key signal].
      m := MouseEvent from: ev.
      windowTarget value: w value: (MouseEvent encode: m button action: m action x: (m x quo: p cellWidth) y: (m y quo: p cellHeight) mods: m mods).
      ^queue nextPut: Key signal].
    ev isArray ifFalse: [^self].
    ev first == #close ifTrue: [windowTarget value: w value: #close].
    (ev first == #focus and: [(ev at: 2) == true]) ifTrue: [windowTarget value: w value: #focus].
    (ev first == #size and: [(ev at: 2) isInteger and: [(ev at: 3) isInteger]]) ifTrue: [
      "une fenêtre sur un moniteur d'une autre échelle a son propre peintre (étape 12)"
      (ev size >= 4 and: [(self class isScale: (ev at: 4)) and: [(ev at: 4) ~= p theme deviceScale]]) ifTrue: [
        Color caches flush.
        p := CellPainter theme: (theme withDeviceScale: (ev at: 4)).
        (systemWindows at: w) at: 2 put: p].
      windowTarget value: w value: {#size. (ev at: 2) quo: p cellWidth. (ev at: 3) quo: p cellHeight}].
    queue nextPut: Key signal
  ]
  "--- fichiers déposés depuis le système (version 6) : au bureau, sous la cellule du point de dépôt
   (traité par le compositeur)"
  dropFiles: paths atPixelX: x y: y [
    filesTarget isNil ifTrue: [^self].
    filesTarget value: paths value: (((x max: 0) quo: painter cellWidth) min: columns - 1) value: (((y max: 0) quo: painter cellHeight) min: rows - 1).
    queue nextPut: Key signal
  ]
  "page web : le contenu d'un fichier déposé arrive par morceaux ; écrit au fil de l'eau dans
   ~/Dépôts (nom rendu sûr et unique), puis déposé comme un fichier du système ; un morceau qui ne
   suit pas le précédent ou un fichier de plus de 32 Mo abandonne l'arrivée"
  fileData: ev [
    | off bytes p |
    off := ev at: 5. bytes := ev at: 6.
    off = 0 ifTrue: [incoming := {self class depositPathFor: (ev at: 4). 0}. self class fs write: incoming first with: ''].
    (incoming isNil or: [(incoming at: 2) ~= off or: [off + bytes size > 33554432]]) ifTrue: [^incoming := nil].
    self class fs append: incoming first with: bytes.
    incoming at: 2 put: off + bytes size.
    (ev at: 7) ifFalse: [^self].
    p := incoming first.
    incoming := nil.
    self dropFiles: {p} atPixelX: (ev at: 2) y: (ev at: 3)
  ]
  "chemin libre dans ~/Dépôts pour un fichier de ce nom (sans répertoire, sans . en tête)"
  "le seul nom du service des fichiers du périphérique"
  NativeCellDevice class >> fs [ ^Fs ]
  NativeCellDevice class >> depositPathFor: aName [
    | fs dir n p i |
    fs := self fs.
    dir := fs absolute: '~/Dépôts'.
    (fs isDirectory: dir) ifFalse: [Mkdir new parents: dir].
    n := aName collect: [:c | (c = $/ or: [c value < 32]) ifTrue: [$_] ifFalse: [c]].
    [n notEmpty and: [n first = $.]] whileTrue: [n := n copyFrom: 2 to: n size].
    n isEmpty ifTrue: [n := 'fichier'].
    p := fs join: dir with: n.
    i := 1.
    [fs exists: p] whileTrue: [i := i + 1. p := fs join: dir with: n , ' (' , i printString , ')'].
    ^p
  ]
  "saisie composée : le texte en composition (touche morte, IME), montré souligné au curseur de
   texte le temps d'une peinture, dans les cellules de l'écran (les cellules d'avant sont rendues :
   le rendu suivant les repeint) ; nil sans composition"
  preedit [ ^preedit ]
  showPreeditOn: aScreen [
    | x y w saved cells base |
    (preedit isNil or: [aScreen isCursorShown not]) ifTrue: [^nil].
    x := aScreen cursorX. y := aScreen cursorY. w := aScreen width.
    (y between: 0 and: aScreen height - 1) ifFalse: [^nil].
    cells := aScreen cells. base := y * w.
    saved := OrderedCollection new.
    preedit codePoints do: [:cp | | cw a |
      cw := (String fromCodePoints: {cp}) displayWidth max: 1.
      x + cw <= w ifTrue: [
        a := ((cells at: base + x + 1) bitShift: -24) bitOr: Attr underline.
        saved add: {base + x + 1. cells at: base + x + 1}.
        cells at: base + x + 1 put: (a bitShift: 24) + cp.
        cw = 2 ifTrue: [saved add: {base + x + 2. cells at: base + x + 2}. cells at: base + x + 2 put: (a bitShift: 24)].
        x := x + cw]].
    ^saved
  ]
  "la place du curseur de texte, pour la fenêtre de l'IME (assistant de version 5)"
  noteCaretOf: aScreen [
    aScreen isCursorShown ifFalse: [^self].
    session caret: (painter pixelsOf: (Rect x: aScreen cursorX y: aScreen cursorY width: 1 height: 1))
  ]
  leave [ ]
  close [
    pump isNil ifFalse: [pump terminate. pump := nil].
    prewarm isNil ifFalse: [prewarm terminate. prewarm := nil].
    session close
  ]
]

"Forme du pointeur sur l'écran natif (Desktop>>updateCursorFor:) : la vue sous le pointeur la donne,
 en coordonnées locales ; une flèche par défaut"
View extend [
  "--- accessibilité (écran natif, version 8) : rôle (Desktop>>accessibilityNodes ; #group sans nom
   n'est pas un nœud), nom, valeur, états (1 focus, 2 désactivé, 4 coché, 8 choisi, 16 déplié)"
  a11yRole [ ^#group ]
  a11yName [ ^nil ]
  a11yValue [ ^nil ]
  a11yFlags [ ^self hasFocus == true ifTrue: [1] ifFalse: [0] ]
  cursorAtX: x y: y [ ^#arrow ]
]
TextView extend [
  cursorAtX: x y: y [ ^#text ]
]
Widget extend [
  "un composant désactivé refuse le clic"
  cursorAtX: x y: y [ ^self disabled ifTrue: [#forbidden] ifFalse: [self cursorWhenEnabled] ]
  cursorWhenEnabled [ ^#arrow ]
]
Button extend [ cursorWhenEnabled [ ^#hand ] a11yRole [ ^#button ] a11yName [ ^self label ] ]
Checkbox extend [
  cursorWhenEnabled [ ^#hand ]
  a11yRole [ ^#checkbox ]
  a11yName [ ^self label ]
  a11yFlags [ ^super a11yFlags + (self value ifTrue: [4] ifFalse: [0]) ]
]
RadioSet extend [ cursorWhenEnabled [ ^#hand ] a11yRole [ ^#radio ] a11yValue [ ^self selectedOption ] ]
Select extend [ cursorWhenEnabled [ ^#hand ] a11yRole [ ^#combo ] a11yValue [ ^self value ] ]
Label extend [ a11yRole [ ^#label ] a11yName [ ^self text ] ]
TextView extend [ a11yRole [ ^#text ] a11yValue [ ^self currentLine ] ]
ListView extend [ a11yRole [ ^#list ] a11yValue [ ^self selectedItem ] ]
ProgressBar extend [ a11yRole [ ^#progress ] a11yValue [ ^self value ] ]
Window extend [ a11yRole [ ^#window ] a11yName [ ^self title ] ]
Tabs extend [ cursorWhenEnabled [ ^#hand ] ]
Collapsible extend [ cursorWhenEnabled [ ^#hand ] ]

"Fichiers déposés depuis le système (écran natif, version 6) sur la cellule (x, y) : chemins non
 fiables, gardés s'ils existent ; donnés (accordés à son accès) à l'application de la fenêtre
 dessous si elle les prend (acceptsDroppedFiles), sinon ouverts chacun dans l'éditeur (8 au plus) ;
 an application that shows a folder (dropDirectory) gets a copy job into it instead"
Desktop extend [
  dropFiles: paths atX: x y: y [
    | ok w app files |
    ok := paths select: [:p | (DisplaySession isDroppedPath: p) and: [Fs exists: p]].
    ok isEmpty ifTrue: [^self].
    w := self windowAtX: x y: y.
    app := w isNil ifTrue: [nil] ifFalse: [w application].
    "an application that shows a folder (a file manager): a copy job into it, by its process"
    (app notNil and: [(app respondsTo: #dropDirectory) and: [app dropDirectory notNil]]) ifTrue: [
      Capability system isNil ifFalse: [ok do: [:p | app grantPath: p by: Capability system]].
      self activate: w.
      app isAsync ifTrue: [app post: [app copyDroppedFiles: ok]] ifFalse: [app copyDroppedFiles: ok].
      ^self].
    (app notNil and: [app appClass acceptsDroppedFiles]) ifTrue: [
      Capability system isNil ifFalse: [ok do: [:p | app grantPath: p by: Capability system]].
      self activate: w.
      app isAsync ifTrue: [app post: [app acceptFiles: ok]] ifFalse: [app acceptFiles: ok].
      ^self].
    files := ok reject: [:p | Fs isDirectory: p].
    (files copyFrom: 1 to: (files size min: 8)) do: [:p | TextEditor openIn: self file: p]
  ]
]
Desktop extend [
  "--- fenêtres du système (écran natif, version 7) : une fenêtre détachée reste une fenêtre du
   bureau (active, au premier plan, dans son application) mais n'est ni composée sur l'écran ni
   touchée à sa place : le périphérique la montre dans une fenêtre à elle (presentWindows:) ;
   ses événements reviennent ici (detachedEvent:for:). La refermer la rattache au bureau"
  detachedWindows [ ^(self propertyAt: #detached) ifNil: [#()] ]
  isDetached: w [
    | d |
    d := self propertyAt: #detached.
    ^d notNil and: [d includes: w]
  ]
  canDetach: w [
    ^w notNil and: [fullWindow isNil and: [(self isDetached: w) not and: [device notNil and: [device isNative and: [(device respondsTo: #canOpenWindows) and: [device canOpenWindows]]]]]]
  ]
  detach: w [
    (self canDetach: w) ifFalse: [^self].
    zoomed := false.
    self propertyAt: #detached put: (self detachedWindows asOrderedCollection add: w; yourself).
    self tileRemove: w.
    damage := #all.
    self relayout
  ]
  attach: w [
    | d |
    (self isDetached: w) ifFalse: [^self].
    d := self detachedWindows asOrderedCollection.
    d remove: w.
    self propertyAt: #detached put: d.
    self tileInsert: w after: self active.
    self activate: w
  ]
  "les fenêtres détachées encore ouvertes, rendues (les autres le sont par leur application), puis
   montrées ; plus aucune : les fenêtres du système refermées"
  presentDetached [
    | d |
    d := self detachedWindows select: [:w | windows includes: w].
    d do: [:w | w isAsync ifFalse: [w renderDirty]].
    device presentWindows: d.
    self propertyAt: #detached put: (d isEmpty ifTrue: [nil] ifFalse: [d])
  ]
  detachedEvent: ev for: w [
    (windows includes: w) ifFalse: [^self].
    ev == #close ifTrue: [^self attach: w].
    ev == #focus ifTrue: [w == self active ifFalse: [self activate: w]. ^self].
    ev isArray ifTrue: [
      ev first == #size ifTrue: [
        w bounds: (Rect x: w bounds x y: w bounds y width: ((ev at: 2) max: 12) height: ((ev at: 3) max: 3)).
        damage := #all].
      ^self].
    (Key isMouse: ev) ifTrue: [^self detachedMouse: (MouseEvent from: ev) window: w].
    w == self active ifFalse: [self activate: w].
    self handleKey: ev
  ]
  "souris d'une fenêtre détachée (cellules de la fenêtre) : comme sur le bureau, à la place de la
   fenêtre ; la rangée du titre ne fait rien (la fenêtre du système a le sien)"
  detachedMouse: m window: w [
    (m isMove and: [drag isNil]) ifTrue: [^true].
    (m isPress and: [m y = 0]) ifTrue: [^true].
    self propertyAt: #mouseWindow put: w.
    ^[self handleMouse: (m translatedX: w bounds x y: w bounds y)] ensure: [self propertyAt: #mouseWindow put: nil]
  ]
]
Desktop extend [
  "nœuds d'accessibilité des fenêtres montrées : {vue. vue parente (nil). rôle. nom. valeur. états.
   Rect en cellules}, 2048 au plus ; une vue #group sans nom n'en est pas un (ses enfants vont à
   son parent)"
  accessibilityNodes [
    | out |
    out := OrderedCollection new.
    windows do: [:w | (w isMinimized or: [self isDetached: w]) ifFalse: [self a11yNodesOf: w parent: nil into: out]].
    ^out
  ]
  a11yNodesOf: v parent: p into: out [
    | role name q |
    out size >= 2048 ifTrue: [^self].
    role := v a11yRole. name := v a11yName.
    q := p.
    (role == #group and: [name isNil]) ifFalse: [
      out add: {v. p. role. name. v a11yValue. v a11yFlags. Rect x: v absoluteX y: v absoluteY width: v width height: v height}.
      q := v].
    v children do: [:c | self a11yNodesOf: c parent: q into: out]
  ]
  "la vue qui a le focus au clavier (sinon la fenêtre active)"
  a11yFocus [ ^self active isNil ifTrue: [nil] ifFalse: [self active focusView ifNil: [self active]] ]
]
Application class extend [
  "l'application prend les fichiers déposés sur ses fenêtres (acceptFiles:)"
  acceptsDroppedFiles [ ^false ]
]
Application extend [
  "fichiers déposés sur une de ses fenêtres (chemins absolus qui existent, accordés à son accès)"
  acceptFiles: paths [ ^nil ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"animations courtes (épique #522, étape 11) : notées au périphérique natif, qui les joue à l'image
 suivante ; rien au terminal"
Desktop extend [
  motion: anArray [ (device notNil and: [device respondsTo: #noteMotion:]) ifTrue: [device noteMotion: anArray] ]
  "tuile du Dock d'une fenêtre réduite (bas de l'écran, à droite, sans Dock)"
  dockTileOf: w [
    | t |
    t := (self respondsTo: #dockTiles) ifTrue: [self dockTiles detect: [:e | (e at: 6) == w] ifNone: [nil]] ifFalse: [nil].
    t isNil ifTrue: [^Rect x: (screen width - 4 max: 0) y: (screen height - 2 max: 0) width: 4 height: 2].
    ^Rect x: screen width - self dockColumns y: t first width: self dockColumns height: self dockTileRows
  ]
]

"requires: Application Array Attr Button Capability CellPainter Checkbox Collapsible Color Delay Desktop Dictionary DisplaySession Fs IdentityDictionary Key Label ListView Mkdir MonolitheTheme MouseEvent Object OrderedCollection PixelCanvas ProgressBar RadioSet Rect Screen Select SharedQueue String Tabs TextEditor TextView UiSettings View Widget Window"
