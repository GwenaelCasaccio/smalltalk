"Noyau : thème Monolithe de l'IHM native (maquettes design/ihm-native/, jetons de theme.css) et
 peintre des cellules. Les vues gardent leur protocole de cellules (Canvas, Screen) : en terminal,
 l'écran de cellules part en ANSI ; en natif, CellPainter peint les cellules changées en pixels
 aux couleurs du thème (polices vectorielles, filets dessinés). Réglages de l'interface :
 UiSettings, gardés dans ~/.st/ui-settings (texte « clé valeur », jamais évalué)."

Error subclass: UiSettingsError [
  messageText [ ^super messageText ifNil: ['réglage invalide'] ]
]

"Réglages de l'interface native : variante du thème, fond du bureau, côté des barres de défilement,
 mode des menus, échelle, taille du code. Lus d'un texte non fiable : une ligne inconnue ou une
 valeur invalide est ignorée (la valeur par défaut reste)."
Object subclass: UiSettings [
  | variant desk scrollSide menus scale codeSize icons motion |
  UiSettings class >> new [ ^self basicNew setDefaults ]
  UiSettings class >> fromString: aString [ ^self new readFrom: aString ]
  "réglages du fichier de préférences (défauts s'il n'existe pas)"
  UiSettings class >> load [ ^self fromString: ((Platform current readPreference: 'ui-settings') ifNil: ['']) ]
  UiSettings class >> variants [ ^#(#platine #nuit #gem) ]
  UiSettings class >> desks [ ^#(#gris #vert #ardoise) ]
  UiSettings class >> scrollSides [ ^#(#right #left) ]
  UiSettings class >> menuModes [ ^#(#both #bar #vertical) ]
  UiSettings class >> iconModes [ ^#(#grid #free) ]
  "animations courtes de l'écran natif (épique #522, étape 11) : #on, ou #off (aucune)"
  UiSettings class >> motionModes [ ^#(#on #off) ]
  "thèmes nommés : préréglages de la variante, des menus et du fond (maquettes design/ihm-native/
   cibles) ; chaque réglage reste modifiable ensuite"
  UiSettings class >> themes [ ^#(#platine #nuit) ]
  UiSettings class >> themePresets [
    ^#(#(#platine #platine #both #gris) #(#nuit #nuit #vertical #gris))
  ]
  UiSettings class >> theme: aSymbol [ ^self new theme: aSymbol; yourself ]
  "échelles proposées : {texte. valeur}"
  UiSettings class >> scales [ ^{{'1'. 1}. {'1.25'. 5 / 4}. {'1.5'. 3 / 2}. {'1.75'. 7 / 4}. {'2'. 2}. {'2.5'. 5 / 2}. {'3'. 3}. {'4'. 4}} ]
  UiSettings class >> keys [ ^#('variant' 'desk' 'scrollSide' 'menus' 'icons' 'scale' 'codeSize' 'motion') ]
  setDefaults [ variant := #platine. desk := #gris. scrollSide := #right. menus := #both. icons := #grid. scale := 1. codeSize := 12. motion := #on ]
  variant [ ^variant ]
  desk [ ^desk ]
  scrollSide [ ^scrollSide ]
  menus [ ^menus ]
  "icônes du bureau : sur une grille ou posées librement"
  icons [ ^icons ]
  icons: aSymbol [ icons := self pick: aSymbol in: self class iconModes ]
  scale [ ^scale ]
  codeSize [ ^codeSize ]
  motion [ ^motion ifNil: [#on] ]
  motion: aSymbol [ motion := self pick: aSymbol in: self class motionModes ]
  variant: aSymbol [ variant := self pick: aSymbol in: self class variants ]
  "applique le préréglage du thème nommé (variante, menus, fond)"
  theme: aSymbol [
    | e |
    e := self class themePresets detect: [:p | p first = aSymbol or: [p first asString = aSymbol]] ifNone: [^UiSettingsError signal: 'thème : ' , aSymbol printString].
    variant := e at: 2. menus := e at: 3. desk := e at: 4
  ]
  "le thème dont le préréglage correspond aux réglages, nil s'ils ont été changés à la main"
  theme [
    ^(self class themePresets detect: [:p | (p at: 2) == variant and: [(p at: 3) == menus and: [(p at: 4) == desk]]] ifNone: [^nil]) first
  ]
  desk: aSymbol [ desk := self pick: aSymbol in: self class desks ]
  scrollSide: aSymbol [ scrollSide := self pick: aSymbol in: self class scrollSides ]
  menus: aSymbol [ menus := self pick: aSymbol in: self class menuModes ]
  scale: aNumber [
    (self class scales anySatisfy: [:e | e last = aNumber]) ifFalse: [^UiSettingsError signal: 'échelle : ' , aNumber printString].
    scale := aNumber
  ]
  codeSize: n [
    (n isInteger and: [n >= 8 and: [n <= 48]]) ifFalse: [^UiSettingsError signal: 'taille du code : ' , n printString].
    codeSize := n
  ]
  pick: aValue in: choices [
    ^choices detect: [:c | c = aValue or: [c asString = aValue]] ifNone: [UiSettingsError signal: 'valeur : ' , aValue printString]
  ]
  "un réglage par son nom et sa valeur écrite (fichier)"
  set: key to: text [
    key = 'variant' ifTrue: [^self variant: text].
    key = 'desk' ifTrue: [^self desk: text].
    key = 'scrollSide' ifTrue: [^self scrollSide: text].
    key = 'menus' ifTrue: [^self menus: text].
    key = 'icons' ifTrue: [^self icons: text].
    key = 'motion' ifTrue: [^self motion: text].
    key = 'scale' ifTrue: [^self scale: ((self class scales detect: [:e | e first = text] ifNone: [{nil. nil}]) last)].
    key = 'codeSize' ifTrue: [^self codeSize: ((text size between: 1 and: 2) & (text allSatisfy: [:c | c isDigit]) ifTrue: [text asInteger] ifFalse: [nil])].
    ^UiSettingsError signal: 'réglage inconnu : ' , key
  ]
  "lit « clé valeur » par ligne ; # commence un commentaire ; au plus 64 Ko et 256 lignes lus"
  readFrom: aString [
    | lines |
    lines := (aString copyFrom: 1 to: (aString size min: 65536)) splitLines.
    (lines copyFrom: 1 to: (lines size min: 256)) do: [:line | | w |
      w := line substrings.
      (w size = 2 and: [(w first startsWith: '#') not]) ifTrue: [
        [self set: w first to: w last] on: UiSettingsError do: [:e | e return: nil]]].
    ^self
  ]
  asText [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'variant '; nextPutAll: variant; nl.
    s nextPutAll: 'desk '; nextPutAll: desk; nl.
    s nextPutAll: 'scrollSide '; nextPutAll: scrollSide; nl.
    s nextPutAll: 'menus '; nextPutAll: menus; nl.
    s nextPutAll: 'icons '; nextPutAll: icons; nl.
    s nextPutAll: 'scale '; nextPutAll: (self class scales detect: [:e | e last = scale]) first; nl.
    s nextPutAll: 'codeSize '; print: codeSize; nl.
    s nextPutAll: 'motion '; nextPutAll: self motion; nl.
    ^s contents
  ]
  "écrit le fichier de préférences ; faux sans répertoire de préférences"
  save [ ^Platform current writePreference: 'ui-settings' with: self asText ]
  copy [ ^self class fromString: self asText ]
  = other [ ^(other isKindOf: UiSettings) and: [self asText = other asText] ]
  hash [ ^self asText hash ]
  printOn: aStream [ aStream nextPutAll: 'UiSettings('; print: variant; space; print: desk; nextPutAll: ' ×'; print: scale; nextPut: $) ]
]

"Le thème Monolithe pour des réglages et une échelle d'écran : jetons de couleur des trois variantes
 (Platine, Nuit, GEM 1 bit), métrique et tailles de police en pixels CSS mises à l'échelle, polices
 par rôle, et couleurs des attributs de cellule (Attr) pour le peintre des cellules."
Object subclass: MonolitheTheme [
  | settings deviceScale tokens ansiFg ansiBg cellCache |
  MonolitheTheme class >> settings: aUiSettings [ ^self settings: aUiSettings deviceScale: 1 ]
  MonolitheTheme class >> settings: aUiSettings deviceScale: k [ ^self basicNew setSettings: aUiSettings deviceScale: k ]
  MonolitheTheme class >> default [ ^self settings: UiSettings new ]
  "jetons de la variante Platine (theme.css :root), en RRGGBB"
  MonolitheTheme class >> platine [
    ^#(#ink 0 #shade 16r555555 #mid 16r8C8C8C #face 16rBDBDBD #light 16rD9D9D9 #hi 16rFFFFFF
      #paper 16rFFFFFF #text 0 #textDim 16r555555 #textOff 16r8C8C8C
      #focus 16rFFCB00 #focusHi 16rFFE680 #focusLo 16rA88000 #focusText 0 #tabOff 16rCFCFCF #tabOffText 16r555555 #stripe 0
      #deskA 16r7D8085 #deskB 16r74777C #deskLabel 16rFFFFFF #deskLabelText 0
      #menu 16rFFFFFF #menuText 0 #menuSel 0 #menuSelText 16rFFFFFF
      #sel 0 #selText 16rFFFFFF #selOff 16rAAAAAA #selOffText 0 #textSel 16rFFE680
      #infoBg 16rE9E9E9 #tip 16rFFFFE1 #danger 16rC8102E #ok 16r1D7A3A #link 16r1F3FA8 #trackA 16rA6A6A6 #trackB 16rC4C4C4
      #synString 16r0B6B2A #synComment 16r707070 #synSymbol 16r7A2AA0 #synNumber 16r9A4600 #synKeyword 16r1F3FA8
      #synPseudo 16rA8005A #synClass 0 #synSpecial 16rC00000
      #iconInk 0 #iconPaper 16rFFFFFF #iconFace 16rBDBDBD #iconShade 16r555555 #iconLight 16rD9D9D9 #iconMid 16r8C8C8C
      #iconHi 16rFFFFFF #iconYellow 16rFFCB00 #iconRed 16rC8102E)
  ]
  MonolitheTheme class >> nuit [
    ^#(#ink 0 #shade 16r161616 #mid 16r5C5C5C #face 16r3C3C3C #light 16r4A4A4A #hi 16r6E6E6E
      #paper 16r1C1C1C #text 16rECECEC #textDim 16rA8A8A8 #textOff 16r6A6A6A #tabOff 16r4A4A4A #tabOffText 16rB0B0B0
      #deskA 16r34363A #deskB 16r2F3135 #menu 16r262626 #menuText 16rECECEC #menuSel 16rECECEC #menuSelText 0
      #sel 16rECECEC #selText 0 #selOff 16r555555 #selOffText 16rECECEC #textSel 16r6B5800
      #infoBg 16r2C2C2C #tip 16r2A2A1C #danger 16rFF5A5A #ok 16r5CCF7A #link 16r8FB0FF #trackA 16r2A2A2A #trackB 16r333333
      #synString 16r8FD18F #synComment 16r8A8A8A #synSymbol 16rD39CF0 #synNumber 16rF0B070 #synKeyword 16r8FB0FF
      #synPseudo 16rFF8AC0 #synClass 16rFFFFFF #synSpecial 16rFF6A6A)
  ]
  MonolitheTheme class >> gem [
    ^#(#ink 0 #shade 0 #mid 0 #face 16rFFFFFF #light 16rFFFFFF #hi 16rFFFFFF #paper 16rFFFFFF #text 0 #textDim 0 #textOff 0
      #focus 16rFFFFFF #focusHi 16rFFFFFF #focusLo 0 #focusText 0 #tabOff 16rFFFFFF #tabOffText 0 #deskA 16rFFFFFF #deskB 0
      #menuSel 0 #menuSelText 16rFFFFFF #selOff 16rFFFFFF #selOffText 0 #textSel 0 #infoBg 16rFFFFFF #tip 16rFFFFFF
      #danger 0 #ok 0 #link 0 #trackA 0 #trackB 16rFFFFFF #synString 0 #synComment 0 #synSymbol 0 #synNumber 0
      #synKeyword 0 #synPseudo 0 #synClass 0 #synSpecial 0
      #iconFace 16rFFFFFF #iconShade 0 #iconLight 16rFFFFFF #iconMid 0 #iconYellow 16rFFFFFF #iconRed 0)
  ]
  "fonds du bureau au choix (sauf en 1 bit)"
  MonolitheTheme class >> deskVert [ ^#(#deskA 16r3B8A58 #deskB 16r2E7048) ]
  MonolitheTheme class >> deskArdoise [ ^#(#deskA 16r545476 #deskB 16r4A4A6A) ]
  "métrique en pixels CSS (échelle 1)"
  MonolitheTheme class >> metrics [
    ^#(#u 4 #menubarH 20 #tabH 22 #infoH 16 #resizeH 9 #scrollW 16 #btnH 24 #fieldH 22 #rowH 17 #tile 64 #drop 3)
  ]
  "couleurs ANSI 0-15 en encre, lisibles sur le papier de la variante (Platine, puis Nuit)"
  MonolitheTheme class >> ansiLight [
    ^#(0 16rC8102E 16r1D7A3A 16r9A4600 16r1F3FA8 16rA8005A 16r0E6E7E 16rBDBDBD
       16r8C8C8C 16rE0283C 16r2A9A4A 16rA88000 16r3F5FD0 16rC02080 0 16rFFFFFF)
  ]
  MonolitheTheme class >> ansiDark [
    ^#(0 16rFF5A5A 16r5CCF7A 16rF0B070 16r8FB0FF 16rFF8AC0 16r6ACFDF 16rBDBDBD
       16r6A6A6A 16rFF7A7A 16r8FE0A0 16rFFCB00 16rAFC8FF 16rFFA8D8 16rECECEC 16rFFFFFF)
  ]
  setSettings: s deviceScale: k [
    | v |
    settings := s. deviceScale := k.
    tokens := IdentityDictionary new.
    self put: self class platine.
    v := s variant.
    v == #nuit ifTrue: [self put: self class nuit].
    v == #gem ifTrue: [self put: self class gem].
    v == #gem ifFalse: [
      s desk == #vert ifTrue: [self put: self class deskVert].
      s desk == #ardoise ifTrue: [self put: self class deskArdoise]].
    ansiFg := (v == #nuit ifTrue: [self class ansiDark] ifFalse: [self class ansiLight]) copy.
    ansiBg := ansiFg copy.
    "fonds des barres et des sélections : les gris de NeXT, l'inversion du GEM"
    ansiBg at: 1 put: (self color: #ink); at: 5 put: (self color: #sel); at: 8 put: (self color: #light).
    ansiBg at: 16 put: (self color: #hi).
    "fond 8 : le bureau (Desktop deskAttr à l'écran natif)"
    ansiBg at: 9 put: (self color: #deskA).
    cellCache := Dictionary new
  ]
  put: pairs [ 1 to: pairs size by: 2 do: [:i | tokens at: (pairs at: i) put: (pairs at: i + 1)] ]
  settings [ ^settings ]
  variant [ ^settings variant ]
  isMono [ ^settings variant == #gem ]
  deviceScale [ ^deviceScale ]
  "le même thème pour une autre échelle d'écran"
  withDeviceScale: k [ ^k = deviceScale ifTrue: [self] ifFalse: [self class settings: settings deviceScale: k] ]
  tokenNames [ ^tokens keys asSortedCollection asArray ]
  color: aToken [ ^tokens at: aToken ifAbsent: [UiSettingsError signal: 'jeton inconnu : ' , aToken printString] ]
  "pixels CSS -> pixels de l'écran (échelle des réglages × échelle de l'écran)"
  px: n [ ^(n * settings scale * deviceScale) rounded max: 1 ]
  metric: aToken [ ^self px: (self class metrics at: (self class metrics indexOf: aToken) + 1) ]
  "taille en pixels CSS d'un rôle de police (jetons --fs-*)"
  fontSizeOf: role [
    (role == #code or: [role == #codeBold]) ifTrue: [^settings codeSize].
    role == #small ifTrue: [^11].
    ^12
  ]
  font: role [ ^Fonts named: (role == #small ifTrue: [#sans] ifFalse: [role]) size: (self px: (self fontSizeOf: role)) ]

  "--- couleurs des cellules : un attribut (Attr) -> {encre. papier. gras?. souligné?}"
  cellColors: attr [ ^cellCache at: attr ifAbsent: [cellCache size > 4096 ifTrue: [cellCache := Dictionary new]. cellCache at: attr put: (self computeCellColors: attr)] ]
  computeCellColors: attr [
    | fg bg st ink paper t |
    fg := Attr fgOf: attr. bg := Attr bgOf: attr. st := Attr styleOf: attr.
    ink := fg < 0 ifTrue: [self color: #text] ifFalse: [self ansi: fg in: ansiFg].
    paper := bg < 0 ifTrue: [self color: #paper] ifFalse: [self ansi: bg in: ansiBg].
    (st bitAnd: 128) ~= 0
      ifTrue: [ink := self color: #text. paper := self color: #textSel]
      ifFalse: [(st bitAnd: 8) ~= 0 ifTrue: [
      (fg < 0 and: [bg < 0])
        ifTrue: [ink := self color: #selOffText. paper := self color: #selOff]
        ifFalse: [t := ink. ink := paper. paper := t]]].
    ink := self legible: ink on: paper.
    (st bitAnd: 2) ~= 0 ifTrue: [ink := Color mix: ink with: paper alpha: 110].
    self isMono ifTrue: [
      paper := (Color luminance: paper) >= 128 ifTrue: [16rFFFFFF] ifFalse: [0].
      ink := paper = 0 ifTrue: [16rFFFFFF] ifFalse: [0]].
    ^{ink. paper. (st bitAnd: 1) ~= 0. (st bitAnd: 4) ~= 0}
  ]
  "couleur d'indice 0-255 : 16 de la palette, cube 6 × 6 × 6, gris"
  ansi: i in: palette [
    | k levels |
    i < 16 ifTrue: [^palette at: i + 1].
    i >= 232 ifTrue: [k := (i - 232) * 10 + 8. ^Color r: k g: k b: k].
    levels := #(0 95 135 175 215 255).
    k := i - 16.
    ^Color r: (levels at: k // 36 + 1) g: (levels at: k // 6 \\ 6 + 1) b: (levels at: k \\ 6 + 1)
  ]
  "une encre trop proche du papier (couleurs pensées pour un terminal sombre) devient lisible"
  legible: ink on: paper [
    ((Color luminance: ink) - (Color luminance: paper)) abs >= 56 ifTrue: [^ink].
    ^(Color luminance: paper) >= 128 ifTrue: [0] ifFalse: [16rFFFFFF]
  ]
  printOn: aStream [ aStream nextPutAll: 'MonolitheTheme('; print: settings variant; nextPutAll: ' ×'; print: deviceScale; nextPut: $) ]
]

"Filets et pavés (U+2500-U+259F) dessinés dans la cellule : ils se raccordent d'une cellule à
 l'autre quelle que soit la police. Un filet : {gauche. droite. haut. bas}, 0 rien, 1 fin, 2 gras,
 3 double ; un pavé : {#block. x0. y0. x1. y1} en huitièmes, ou {#shade. alpha}."
Object subclass: BoxGlyphs [
  "bras des filets U+2500-U+257F (indice cp - 16r2500 + 1) : {gauche. droite. haut. bas}, 0 sans filet connu"
  BoxGlyphs class >> arms [
    ^#(
      #(1 1 0 0) #(2 2 0 0) #(0 0 1 1) #(0 0 2 2) #(1 1 0 0) #(2 2 0 0) #(0 0 1 1) #(0 0 2 2)
      #(1 1 0 0) #(2 2 0 0) #(0 0 1 1) #(0 0 2 2) #(0 1 0 1) #(0 2 0 1) #(0 1 0 2) #(0 2 0 2)
      #(1 0 0 1) #(2 0 0 1) #(1 0 0 2) #(2 0 0 2) #(0 1 1 0) #(0 2 1 0) #(0 1 2 0) #(0 2 2 0)
      #(1 0 1 0) #(2 0 1 0) #(1 0 2 0) #(2 0 2 0) #(0 1 1 1) 0 0 0
      0 0 0 #(0 2 2 2) #(1 0 1 1) 0 0 0
      0 0 0 #(2 0 2 2) #(1 1 0 1) 0 0 0
      0 0 0 #(2 2 0 2) #(1 1 1 0) 0 0 0
      0 0 0 #(2 2 2 0) #(1 1 1 1) 0 0 0
      0 0 0 0 0 0 0 0
      0 0 0 #(2 2 2 2) #(1 1 0 0) #(2 2 0 0) #(0 0 1 1) #(0 0 2 2)
      #(3 3 0 0) #(0 0 3 3) 0 0 #(0 3 0 3) 0 0 #(3 0 0 3)
      0 0 #(0 3 3 0) 0 0 #(3 0 3 0) 0 0
      #(0 3 3 3) 0 0 #(3 0 3 3) 0 0 #(3 3 0 3) 0
      0 #(3 3 3 0) 0 0 #(3 3 3 3) #(0 1 0 1) #(1 0 0 1) #(1 0 1 0)
      #(0 1 1 0) 0 0 0 #(1 0 0 0) #(0 0 1 0) #(0 1 0 0) #(0 0 0 1)
      #(2 0 0 0) #(0 0 2 0) #(0 2 0 0) #(0 0 0 2) 0 0 0 0)
  ]
  "pavé U+2580-U+2595 : {x0. y0. x1. y1} en huitièmes de la cellule, ou {alpha} pour une trame ; nil sinon"
  BoxGlyphs class >> blockOf: cp [
    cp = 16r2580 ifTrue: [^#(0 0 8 4)].
    (cp between: 16r2581 and: 16r2588) ifTrue: [^{0. 16r2588 - cp. 8. 8}].
    (cp between: 16r2589 and: 16r258F) ifTrue: [^{0. 0. 16r2590 - cp. 8}].
    cp = 16r2590 ifTrue: [^#(4 0 8 8)].
    cp = 16r2591 ifTrue: [^#(64)].
    cp = 16r2592 ifTrue: [^#(128)].
    cp = 16r2593 ifTrue: [^#(192)].
    cp = 16r2594 ifTrue: [^#(0 0 8 1)].
    cp = 16r2595 ifTrue: [^#(7 0 8 8)].
    ^nil
  ]
  BoxGlyphs class >> includes: cp [
    (cp between: 16r2500 and: 16r257F) ifTrue: [^(self arms at: cp - 16r24FF) ~= 0].
    ^(cp between: 16r2580 and: 16r2595)
  ]
  "dessine le caractère cp dans la cellule (canevas réduit à la cellule, w × h, déjà au papier)"
  BoxGlyphs class >> draw: cp on: c width: w height: h ink: ink paper: paper [
    | e t cx cy |
    cp >= 16r2580 ifTrue: [
      e := (self blockOf: cp) ifNil: [^self].
      e size = 1 ifTrue: [^c fill: c bounds color: (Color mix: paper with: ink alpha: e first)].
      ^c fill: (Rect left: (e at: 1) * w // 8 top: (e at: 2) * h // 8 right: (e at: 3) * w // 8 bottom: (e at: 4) * h // 8) color: ink].
    e := self arms at: cp - 16r24FF.
    t := h // 18 max: 1.
    cx := w - t // 2. cy := h - t // 2.
    self arm: (e at: 1) on: c from: 0 to: cx + t horizontal: true at: cy t: t ink: ink.
    self arm: (e at: 2) on: c from: cx to: w horizontal: true at: cy t: t ink: ink.
    self arm: (e at: 3) on: c from: 0 to: cy + t horizontal: false at: cx t: t ink: ink.
    self arm: (e at: 4) on: c from: cy to: h horizontal: false at: cx t: t ink: ink
  ]
  "un bras du centre au bord : fin (t), gras (2 t), double (deux traits t de part et d'autre)"
  BoxGlyphs class >> arm: kind on: c from: a to: b horizontal: isH at: p t: t ink: ink [
    | strokes |
    kind = 0 ifTrue: [^self].
    strokes := kind = 1
      ifTrue: [{{p. t}}]
      ifFalse: [kind = 2 ifTrue: [{{p - (t + 1 // 2). 2 * t}}] ifFalse: [{{p - (2 * t). t}. {p + t. t}}]].
    strokes do: [:st |
      c fill: (isH
        ifTrue: [Rect x: a y: st first width: b - a height: st last]
        ifFalse: [Rect x: st first y: a width: st last height: b - a]) color: ink]
  ]
]

"Peint un écran de cellules (Screen) dans une Form aux couleurs d'un MonolitheTheme. Les cellules
 changées viennent du rendu de l'écran (Screen>>render : la différence avec l'image précédente est
 faite par la primitive ; ses déplacements donnent les plages à repeindre). Une plage déjà vue est
 reposée de son cache (une copie par rangée de pixels) ; sinon elle se découpe en suites de même
 attribut : fond, puis texte par les glyphes de la police, ou cellule par cellule (filets,
 caractères larges ou hors du latin). Rend les rectangles changés, en pixels."
Object subclass: CellPainter [
  | theme font boldFont cellW cellH form columns rows cursor rowCache rowBytes look lastDecorations movedOverlays decoSource decoSize lifted pasted |
  "écart (cellules) en dessous duquel deux plages d'une rangée se repeignent en une seule"
  SpanGap := 4.
  CellPainter class >> theme: aTheme [ ^self basicNew setTheme: aTheme ]
  setTheme: t [
    theme := t.
    font := t font: #code. boldFont := t font: #codeBold.
    cellW := font cellWidth. cellH := font height.
    columns := 0. rows := 0. cursor := nil.
    rowCache := Dictionary new. rowBytes := 0.
    look := PixelLook theme: t cellWidth: cellW height: cellH.
    lastDecorations := #()
  ]
  theme [ ^theme ]
  form [ ^form ]
  cellWidth [ ^cellW ]
  cellHeight [ ^cellH ]
  "grille de l'image peinte (0 avant la première)"
  columns [ ^columns ]
  rows [ ^rows ]
  columnsFor: pixels [ ^pixels // cellW max: 1 ]
  rowsFor: pixels [ ^pixels // cellH max: 1 ]
  "l'image de c × r cellules, d'un seul tenant (≈ 8 Mo pour un écran de 1920 × 1080) : l'ancienne est
   lâchée d'abord ; sans place (ancien tas à son maximum, morcelé : les collectes du repli de
   l'allocation ne rendent pas de bloc assez grand), un compactage puis un second essai ; faux si
   cela ne suffit pas (grille et image d'avant gardées, l'image refaite au prochain rendu)"
  formColumns: c rows: r [
    | f |
    form := nil. look form: nil.
    f := self newFormWidth: c * cellW height: r * cellH.
    f isNil ifTrue: [Smalltalk compact. f := self newFormWidth: c * cellW height: r * cellH].
    f isNil ifTrue: [^false].
    columns := c. rows := r. form := f. look form: f.
    ^true
  ]
  newFormWidth: w height: h [ ^[Form width: w height: h color: (theme color: #paper)] on: Error do: [:e | e return: nil] ]
  "rectangle en pixels des cellules (x, y) sur n colonnes"
  "les décorations de aList qui ne sont (égales à aucune) dans others, dans un IdentitySet : others
   rangées par rectangle, au lieu d'une recherche linéaire par décoration"
  decorations: aList notIn: others [
    | index out k n |
    "le plus souvent, les mêmes dans le même ordre (le bureau redessine tout dans le même ordre) :
     comparées place par place jusqu'au premier écart, l'index seulement pour la suite"
    n := aList size min: others size. k := 0.
    [k < n and: [(aList at: k + 1) = (others at: k + 1)]] whileTrue: [k := k + 1].
    out := IdentitySet new.
    k = aList size ifTrue: [^out].
    index := Dictionary new.
    others do: [:d | (index at: (d at: 3) ifAbsent: [index at: (d at: 3) put: OrderedCollection new]) add: d].
    k + 1 to: aList size do: [:i | | d same |
      d := aList at: i.
      same := index at: (d at: 3) ifAbsent: [nil].
      (same notNil and: [same includes: d]) ifFalse: [out add: d]].
    ^out
  ]
  "calques décalés avec l'image (scroll:dx:dy:on:) dont le fond a changé : composés sur le fond de
   leur première cellule (paperOf:on:), leurs pixels déplacés sont ceux de l'ancien fond (une ombre
   qui passe du bureau sur une autre fenêtre). Ajoutés à fresh : redessinés en entier, et leurs
   cellules repeintes"
  repapered: decos fresh: fresh on: aScreen [
    | out |
    out := OrderedCollection new.
    movedOverlays do: [:e | | kc d |
      kc := e first at: 3.
      ((e at: 2) = (self paperOf: kc on: aScreen)) ifFalse: [
        "la décoration de l'écran à la même place (même genre) : les autres champs, s'ils
         différaient, l'auraient déjà mise dans fresh"
        d := decos detect: [:x | (x at: 1) == (e first at: 1) and: [(x at: 3) = kc]] ifNone: [nil].
        (d notNil and: [(fresh includes: d) not]) ifTrue: [fresh add: d. out add: d]]].
    ^out
  ]
  "fond d'une décoration : celui de sa première cellule"
  paperOf: kc on: aScreen [ ^(theme cellColors: (aScreen attrAtX: kc left y: kc top)) at: 2 ]
  "rectangles, en pixels, de ce que les rangées repeintes (spans, comme dans paint:) couvrent des
   cellules kc (rangées voisines de mêmes colonnes réunies) : une recherche par rangée de kc au
   lieu d'une intersection par rangée repeinte et par décoration. Pas d'englobant : il couvrirait
   les cellules entre deux plages d'une rangée, non repeintes, où la décoration redessinée
   recouvrirait un calque (ombre) qui, lui, n'y est pas redessiné"
  repaintedIn: kc spans: spans [
    | top bottom out open next |
    top := kc top < 0 ifTrue: [0] ifFalse: [kc top].
    bottom := kc bottom > rows ifTrue: [rows] ifFalse: [kc bottom].
    out := OrderedCollection new.
    open := #().
    top to: bottom - 1 do: [:y |
      next := OrderedCollection new.
      (spans at: y ifAbsent: [#()]) do: [:span | | a b prev |
        a := span first. kc left > a ifTrue: [a := kc left].
        b := span last. columns < b ifTrue: [b := columns]. kc right < b ifTrue: [b := kc right].
        a < b ifTrue: [
          prev := open detect: [:o | (o at: 1) = a and: [(o at: 2) = b]] ifNone: [nil].
          prev isNil
            ifTrue: [next add: (Array with: a with: b with: y with: y)]
            ifFalse: [prev at: 4 put: y. next add: prev]]].
      open do: [:o | (next includes: o) ifFalse: [out add: o]].
      open := next].
    out addAll: open.
    ^out collect: [:o | Rect x: (o at: 1) * cellW y: (o at: 3) * cellH width: (o at: 2) - (o at: 1) * cellW height: (o at: 4) - (o at: 3) + 1 * cellH]
  ]
  rectX: x y: y columns: n [ ^Rect x: x * cellW y: y * cellH width: n * cellW height: cellH ]
  pixelsOf: r [ ^Rect x: r x * cellW y: r y * cellH width: r width * cellW height: r height * cellH ]
  "les cellules aRect décalées de dx dy dans l'image déjà peinte (Form>>scroll:dx:dy: : sans sortir
   de aRect), avec le rendu précédent de aScreen, pour que la comparaison suivante ne repeigne que ce
   qui diffère. Une décoration entièrement dans la partie déplacée l'est avec elle ; une décoration
   qui la coupe (pixels en partie déplacés) fait repeindre ses cellules, aux deux places. Rend le
   rectangle décalé en pixels, ou nil si rien n'a été fait (rien de peint, autre taille)"
  scroll: aRect dx: dx dy: dy on: aScreen [
    | r src kept |
    (form isNil or: [aScreen width ~= columns or: [aScreen height ~= rows]]) ifTrue: [^nil].
    r := aRect intersect: aScreen bounds.
    src := (r translateX: 0 - dx y: 0 - dy) intersect: r.
    src isEmpty ifTrue: [^nil].
    form scroll: (self pixelsOf: r) dx: dx * cellW dy: dy * cellH.
    aScreen scrollRendered: r dx: dx dy: dy.
    self invalidate: r outside: (src translateX: dx y: dy) on: aScreen.
    self invalidateEdgesOf: (src translateX: dx y: dy) on: aScreen.
    kept := lastDecorations collect: [:d | | k |
      k := d at: 3.
      (k isEmpty not and: [(k intersect: src) = k])
        ifTrue: [ | moved |
          moved := {d at: 1. (d at: 2) translateX: dx y: dy. k translateX: dx y: dy. d at: 4}.
          (Screen isOverlay: d first) ifTrue: [
            movedOverlays isNil ifTrue: [movedOverlays := OrderedCollection new].
            movedOverlays add: {moved. self paperOf: k on: aScreen}].
          moved]
        ifFalse: [
          (k intersects: r) ifTrue: [
            aScreen invalidateRect: (k intersect: r).
            aScreen invalidateRect: ((k translateX: dx y: dy) intersect: r)].
          d]].
    lastDecorations := kept asArray.
    "le curseur dessiné dans la partie déplacée : effacé au prochain rendu"
    (cursor notNil and: [src containsX: cursor first y: cursor last]) ifTrue: [
      aScreen invalidateX: cursor first + dx y: cursor last + dy].
    ^self pixelsOf: r
  ]
  "glissé au pixel près : les pixels des cellules r (la fenêtre soulevée), avec leur rendu et les
   décorations qui y sont entières, gardés à l'appui ; au lâcher (placeLiftedBy:dy:on:), reposés à la
   nouvelle place au lieu d'être repeints. Ce qui diffère ensuite (cellules, décorations coupées,
   curseur, bords d'un texte proportionnel voisin) est repeint par la comparaison suivante"
  keepLifted: r on: aScreen [ ^self keepLifted: r on: aScreen hole: nil ]
  "hole (cellules, ou nil) : partie transparente de la fenêtre (on y voit ce qui est dessous) ; ses
   pixels et les décorations qui la touchent ne sont pas à la fenêtre : au lâcher, ses cellules sont
   repeintes depuis l'écran (ce qui est dessous à la nouvelle place), jamais reposées"
  keepLifted: r on: aScreen hole: hole [
    | k px h |
    lifted := nil.
    (form isNil or: [aScreen width ~= columns or: [aScreen height ~= rows]]) ifTrue: [^self].
    k := r intersect: aScreen bounds.
    k isEmpty ifTrue: [^self].
    px := Form width: k width * cellW height: k height * cellH.
    px copy: form rect: (self pixelsOf: k) toX: 0 y: 0.
    h := hole isNil ifTrue: [nil] ifFalse: [hole intersect: k].
    (h notNil and: [h isEmpty]) ifTrue: [h := nil].
    lifted := {k. px. aScreen renderedRowsIn: k.
      lastDecorations select: [:d | (d at: 3) isEmpty not and: [((d at: 3) intersect: k) = (d at: 3) and: [h isNil or: [((d at: 3) intersects: h) not]]]].
      lastDecorations select: [:d | ((d at: 3) intersects: k) and: [((d at: 3) intersect: k) ~= (d at: 3)]].
      (cursor notNil and: [k containsX: cursor first y: cursor last]) ifTrue: [cursor] ifFalse: [nil].
      h}
  ]
  forgetLifted [ lifted := nil ]
  placeLiftedBy: dx dy: dy on: aScreen [
    | k dest src decos |
    lifted isNil ifTrue: [^self].
    k := lifted at: 1.
    (form isNil or: [aScreen width ~= columns or: [aScreen height ~= rows]]) ifTrue: [^lifted := nil].
    dest := (k translateX: dx y: dy) intersect: aScreen bounds.
    dest isEmpty ifTrue: [^lifted := nil].
    src := dest translateX: 0 - dx y: 0 - dy.
    form copy: (lifted at: 2) rect: (self pixelsOf: (src translateX: 0 - k left y: 0 - k top)) toX: dest left * cellW y: dest top * cellH.
    aScreen putRendered: (lifted at: 3) of: k from: src at: dest.
    "les décorations d'avant entièrement sous dest sont recouvertes ; celles qui en sortent restent
     entières : coupées à l'écran, elles seront vues changées et leurs morceaux repeints (le fond
     d'un morceau est celui de sa première cellule, pas celui de la décoration entière). Celles de
     la fenêtre, entières dans dest, sont déplacées avec ses pixels"
    decos := OrderedCollection new.
    lastDecorations do: [:d | ((d at: 3) intersect: dest) = (d at: 3) ifFalse: [decos add: d]].
    (lifted at: 4) do: [:d | | m |
      m := (d at: 3) translateX: dx y: dy.
      (m intersect: dest) = m
        ifTrue: [decos add: {d at: 1. (d at: 2) translateX: dx y: dy. m. d at: 4}]
        ifFalse: [aScreen invalidateRect: (m intersect: dest)]].
    (lifted at: 5) do: [:d | aScreen invalidateRect: (((d at: 3) translateX: dx y: dy) intersect: dest)].
    lastDecorations := decos asArray.
    (lifted at: 6) isNil ifFalse: [aScreen invalidateX: (lifted at: 6) first + dx y: (lifted at: 6) last + dy].
    "la partie transparente montre ce qui est dessous à la nouvelle place : repeinte, pas reposée"
    (lifted at: 7) isNil ifFalse: [aScreen invalidateRect: (((lifted at: 7) translateX: dx y: dy) intersect: dest)].
    self invalidateEdgesOf: dest on: aScreen.
    pasted := pasted isNil ifTrue: [self pixelsOf: dest] ifFalse: [pasted merge: (self pixelsOf: dest)].
    lifted := nil
  ]
  "les colonnes contre les bords gauche et droit de la partie déplacée seront rendues : un texte en
   police proportionnelle d'à côté (fenêtre voisine) a pu y changer de bornes sans qu'aucune de ses
   cellules ne change, et son rendu en dépend (CellPainter>>proportionalSpans:of: l'étend en entier) ;
   seulement là où la cellule de bord est déjà d'un tel texte (les cellules hors de la partie
   déplacée restent en général les mêmes)"
  invalidateEdgesOf: dest on: aScreen [
    | cells w |
    cells := aScreen cells. w := aScreen width.
    {dest left - 1. dest right} do: [:x |
      (x between: 0 and: w - 1) ifTrue: [
        (dest top max: 0) to: (dest bottom min: aScreen height) - 1 do: [:y |
          (self isProportional: ((cells at: y * w + x + 1) bitShift: -24)) ifTrue: [aScreen invalidateX: x y: y]]]]
  ]
  "la partie de r hors de dest (bande découverte par un décalage) sera repeinte : ses pixels sont
   restés ceux d'avant, et ses cellules peuvent ne pas différer pour le rendu (un blanc de même fond
   sous l'ancien cadre, qui est une décoration : il restait un filet de l'ancien bord)"
  invalidate: r outside: dest on: aScreen [
    dest top > r top ifTrue: [aScreen invalidateRect: (Rect x: r left y: r top width: r width height: dest top - r top)].
    dest bottom < r bottom ifTrue: [aScreen invalidateRect: (Rect x: r left y: dest bottom width: r width height: r bottom - dest bottom)].
    dest left > r left ifTrue: [aScreen invalidateRect: (Rect x: r left y: dest top width: dest left - r left height: dest height)].
    dest right < r right ifTrue: [aScreen invalidateRect: (Rect x: dest right y: dest top width: r right - dest right height: dest height)]
  ]
  look [ ^look ]

  "peint ce qui a changé dans aScreen depuis le rendu précédent (tout, la première fois ou après un
   changement de taille) ; rend les rectangles changés (pixels), nil quand l'image de la nouvelle
   taille n'a pas de place (rien n'est peint : l'appareil revient à columns × rows)"
  paint: aScreen [
    | out spans damage decos fresh changed extra reach cut |
    (form isNil or: [aScreen width ~= columns or: [aScreen height ~= rows]]) ifTrue: [
      (self formColumns: aScreen width rows: aScreen height) ifFalse: [^nil].
      cursor := nil. lastDecorations := #(). movedOverlays := nil.
      aScreen invalidate].
    out := aScreen render.
    spans := self spansIn: out.
    "rien de neuf (survol, réveil, fenêtre d'une application qui n'a pas changé) : ni cellule, ni
     décoration, ni calque déplacé, curseur au même endroit ; sans ce raccourci, chaque mouvement du
     pointeur comparait toutes les décorations de l'écran (des millions d'instructions avec quelques
     fenêtres ouvertes)"
    (spans isEmpty and: [movedOverlays isNil and: [pasted isNil and: [self sameDecorationsAs: aScreen]]]) ifTrue: [
      (aScreen isCursorShown ifTrue: [{aScreen cursorX. aScreen cursorY}] ifFalse: [nil]) = cursor ifTrue: [^#()]].
    cursor isNil ifFalse: [self addSpan: {cursor first. cursor last. cursor first + 1} to: spans].
    "décorations apparues, changées ou disparues : leurs cellules sont repeintes"
    "les calques (filets, ombres) après les décorations ordinaires"
    decos := aScreen isDecorating
      ifTrue: [(aScreen decorations reject: [:d | Screen isOverlay: d first]) asArray , (aScreen decorations select: [:d | Screen isOverlay: d first]) asArray]
      ifFalse: [#()].
    "le plus souvent, les mêmes décorations dans le même ordre : comparées une fois"
    decos = lastDecorations
      ifTrue: [fresh := IdentitySet new. changed := #()]
      ifFalse: [
        fresh := self decorations: decos notIn: lastDecorations.
        changed := fresh asArray , (self decorations: lastDecorations notIn: decos) asArray].
    movedOverlays isNil ifFalse: [
      changed := changed , (self repapered: decos fresh: fresh on: aScreen) asArray.
      movedOverlays := nil].
    changed do: [:d | | k |
      k := d at: 3.
      k top to: k bottom - 1 do: [:y | self addSpan: {k left. y. k right} to: spans]].
    spans := self proportionalSpans: spans of: aScreen.
    "les cellules cachées par un menu dessiné en entier ici ne se peignent pas : le texte sous un
     menu qui s'ouvre se rastérisait pour rien. Seulement les menus : couper les rangées sous toute
     décoration fraîche faisait manquer le cache des rangées entières (banc decorations, +8 %)"
    fresh isEmpty ifFalse: [ | covers |
      covers := (fresh select: [:d | d first == #menu]) collect: [:d | d at: 3].
      covers isEmpty ifFalse: [
        cut := IdentitySet new.
        spans := self spans: spans without: covers asArray on: aScreen cut: cut]].
    damage := OrderedCollection new.
    "englobant des plages (cellules) : une décoration qui ne le touche pas n'a rien de repeint"
    reach := nil.
    spans keysAndValuesDo: [:y :list |
      list do: [:span | | x0 x1 |
        x0 := span first. x1 := span last min: columns.
        x0 < x1 ifTrue: [ | r |
          self paintRow: y from: x0 to: x1 of: aScreen cache: (cut isNil or: [(cut includes: span) not]).
          damage add: (self rectX: x0 y: y columns: x1 - x0).
          r := Rect x: x0 y: y width: x1 - x0 height: 1.
          reach := reach isNil ifTrue: [r] ifFalse: [reach merge: r]]]].
    "le curseur, puis les décorations : un menu ouvert par-dessus une saisie cache son curseur"
    cursor := nil.
    aScreen isCursorShown ifTrue: [
      (aScreen cursorX between: 0 and: columns - 1) & (aScreen cursorY between: 0 and: rows - 1) ifTrue: [
        cursor := {aScreen cursorX. aScreen cursorY}.
        self drawCursorOn: aScreen.
        damage add: (self rectX: cursor first y: cursor last columns: 1)]].
    "puis les décorations sur ce qui a été repeint"
    "(une décoration inchangée, seulement là où les cellules l'ont été : le fond du bureau ne se
     repeint pas en entier pour un caractère)"
    extra := OrderedCollection new.
    cursor isNil ifFalse: [extra add: damage last].
    decos do: [:d | | kc k |
      kc := d at: 3.
      k := self pixelsOf: kc.
      (fresh includes: d)
        ifTrue: [look draw: d clip: k paper: (self paperOf: kc on: aScreen). damage add: k. extra add: k]
        ifFalse: [ | boxes |
          "sur les parties repeintes seulement (dessin opaque : peindre un peu plus de son
           rectangle redonne les mêmes pixels)"
          boxes := (reach notNil and: [reach intersects: kc])
            ifTrue: [self repaintedIn: kc spans: spans]
            ifFalse: [OrderedCollection new].
          extra do: [:r | (r intersects: k) ifTrue: [boxes add: (r intersect: k)]].
          boxes isEmpty ifFalse: [ | paper |
            paper := self paperOf: kc on: aScreen.
            boxes do: [:box | look draw: d clip: box paper: paper]]]].
    lastDecorations := decos.
    pasted isNil ifFalse: [damage add: pasted. pasted := nil].
    decoSource := aScreen decorations.
    decoSize := decoSource isNil ifTrue: [0] ifFalse: [decoSource size].
    ^self merge: damage
  ]
  "les décorations de l'écran sont celles de la dernière image : la même collection, de la même taille
   (Screen>>decorate:rect:clip:data: ajoute, un effacement en fait une nouvelle)"
  sameDecorationsAs: aScreen [
    aScreen isDecorating ifFalse: [^decoSource isNil].
    ^aScreen decorations == decoSource and: [decoSource size = decoSize]
  ]
  "plages changées d'après la sortie du rendu : y -> plages {x0. x1} (x1 exclu) disjointes, dans
   l'ordre (addSpan:to:). La position suit les déplacements ESC[y;xH ; un texte avance de sa largeur
   d'affichage (displayWidth : deux colonnes pour un caractère large). Compter un octet par cellule
   débordait : une rangée de filets (═, trois octets) allait jusqu'au bord de l'écran et se repeignait
   en entier (banc windowmove). Les autres séquences (SGR, curseur) ne déplacent rien."
  spansIn: out [
    | spans i n esc x y |
    spans := Dictionary new.
    esc := String with: (Character value: 27).
    n := out size. i := 1. x := nil. y := nil.
    [i <= n] whileTrue: [ | j |
      j := out indexOfSubstring: esc startingAt: i.
      j = 0 ifTrue: [j := n + 1].
      (j > i and: [x notNil]) ifTrue: [ | w |
        w := (out copyFrom: i to: j - 1) displayWidth.
        self addSpan: {x. y. x + w} to: spans. x := x + w].
      i := j + 1.
      (i <= n and: [(out at: i) = $[]) ifTrue: [ | k params |
        k := i + 1.
        [k <= n and: [((out at: k) value between: 64 and: 126) not]] whileTrue: [k := k + 1].
        params := out copyFrom: i + 1 to: k - 1.
        (k <= n and: [(out at: k) = $H]) ifTrue: [ | sep |
          sep := params indexOf: $;.
          y := (params copyFrom: 1 to: sep - 1) asInteger - 1.
          x := (params copyFrom: sep + 1 to: params size) asInteger - 1].
        i := k + 1]].
    ^spans
  ]
  "ajoute à la rangée la plage x0 à x1 (exclu). Deux plages ne se fondent que si elles se touchent
   ou sont à moins de SpanGap cellules : une seule plage par rangée, de la première à la dernière
   colonne touchée, repeignait toute une fenêtre déplacée pour sa bande découverte d'un côté et son
   ombre de l'autre (banc windowmove)"
  addSpan: xyEnd to: spans [
    | y a b list out |
    y := xyEnd at: 2.
    (y between: 0 and: rows - 1) ifFalse: [^self].
    a := xyEnd first max: 0. b := xyEnd last.
    list := spans at: y ifAbsent: [nil].
    list isNil ifTrue: [^spans at: y put: (Array with: (Array with: a with: b))].
    "cas courant (sortie du rendu de gauche à droite) : après la première plage, rien que la
     dernière n'est touché"
    a >= list last first ifTrue: [ | last |
      last := list last.
      a > (last last + SpanGap) ifTrue: [^spans at: y put: (list , (Array with: (Array with: a with: b)))].
      b > last last ifTrue: [last at: 2 put: b].
      ^self].
    out := OrderedCollection new.
    list do: [:span |
      (span last + SpanGap < a or: [b + SpanGap < span first])
        ifTrue: [out add: span]
        ifFalse: [a := a min: span first. b := b max: span last]].
    out add: {a. b}.
    spans at: y put: (out asArray sort: [:p :q | p first <= q first])
  ]
  "rangée y, colonnes x0 à x1 (exclu). La plage se reconnaît à ses cellules (copie d'un bloc du
   tableau) : déjà peinte, elle est reposée d'une copie par rangée de pixels (écran redessiné,
   défilement, fenêtres qui reviennent) ; sinon elle est faite suite par suite"
  paintRow: y from: x0 to: x1 of: aScreen [ ^self paintRow: y from: x0 to: x1 of: aScreen cache: true ]
  "cache false: a piece of a row cut beside an opening menu (spans:without:on:cut:) is painted but not
   kept: such pieces are seldom seen again, and caching them filled the row cache faster, each reset
   leaving four screens of old pixels to the collector (heap full under ST_GC_STEP=200)"
  paintRow: y from: x0 to: x1 of: aScreen cache: aBoolean [
    | cells w base x e slice f |
    cells := aScreen cells. w := aScreen width. base := y * w.
    x := x0. e := x1.
    "un caractère large se repeint avec sa seconde moitié"
    [x > 0 and: [((cells at: base + x + 1) bitAnd: 16777215) = 0]] whileTrue: [x := x - 1].
    [e < w and: [((cells at: base + e + 1) bitAnd: 16777215) = 0]] whileTrue: [e := e + 1].
    slice := cells copyFrom: base + x + 1 to: base + e.
    f := self cachedRow: slice.
    (f isNil and: [aBoolean not]) ifTrue: [f := self rowForm: slice].
    f isNil ifTrue: [
      f := self rowForm: slice.
      rowBytes := rowBytes + f bits size.
      rowBytes > self rowBudget ifTrue: [rowCache := Dictionary new. rowBytes := f bits size].
      self cacheRow: slice form: f].
    form copy: f rect: f bounds toX: x * cellW y: y * cellH
  ]
  "un texte en police proportionnelle (styles ui, system) se place d'après toute sa suite de même
   attribut (mots calés sur leur colonne, coupés avant le suivant ou la fin de la suite) : une plage
   qui commence ou finit contre une telle suite, ou dedans, la prend en entier (elle a pu changer
   de bornes), sinon ses glyphes ne tomberaient pas où un repeint complet les met (plages élargies avant d'être peintes : les décorations sont
   redessinées sur tout ce qui l'a été)"
  proportionalSpans: spans of: aScreen [
    | cells w out |
    cells := aScreen cells. w := aScreen width.
    out := nil.
    spans keysAndValuesDo: [:y :list | | base |
      base := y * w.
      list do: [:span | | x e |
        x := span first. e := span last min: w.
        (x > 0 and: [self isProportional: ((cells at: base + x) bitShift: -24)]) ifTrue: [ | a |
          a := (cells at: base + x) bitShift: -24.
          [x > 0 and: [((cells at: base + x) bitShift: -24) = a]] whileTrue: [x := x - 1]].
        (e < w and: [self isProportional: ((cells at: base + e + 1) bitShift: -24)]) ifTrue: [ | a |
          a := (cells at: base + e + 1) bitShift: -24.
          [e < w and: [((cells at: base + e + 1) bitShift: -24) = a]] whileTrue: [e := e + 1]].
        (x ~= span first or: [e ~= (span last min: w)]) ifTrue: [
          out isNil ifTrue: [out := OrderedCollection new].
          out add: {x. y. e}]]].
    out isNil ifTrue: [^spans].
    out do: [:xyEnd | self addSpan: xyEnd to: spans].
    ^spans
  ]
  "plages sans les cellules que couvre une décoration ordinaire (pas un calque) dessinée en entier
   dans cette image : son image est opaque sur tout son rectangle (PixelLook>>imageOf:..., fond
   compris), les cellules dessous ne se voient pas. Un menu qui s'ouvre ne fait plus peindre les
   cellules qu'il cache (près de la moitié du coût de son ouverture)"
  spans: spans without: covers on: aScreen cut: cut [
    | cells w out |
    cells := aScreen cells. w := aScreen width.
    out := Dictionary new.
    spans keysAndValuesDo: [:y :list | | pieces |
      pieces := OrderedCollection new.
      list do: [:span | pieces addAll: (self piecesOf: {span first. span last min: w} row: y covers: covers cells: cells width: w cut: cut)].
      pieces isEmpty ifFalse: [out at: y put: pieces asArray]].
    ^out
  ]
  "une plage {x0. x1} de la rangée y sans les cellules des rectangles covers (les morceaux coupés
   sont notés dans cut : peints sans entrer dans le cache des rangées). Elle n'est coupée
   qu'au bord d'une suite (voir proportionalSpans:of:) : sinon elle reste entière, les glyphes de
   la partie visible ne tomberaient pas où un repeint complet les met"
  piecesOf: span row: y covers: covers cells: cells width: w cut: cut [
    | todo |
    todo := OrderedCollection with: span.
    covers do: [:k |
      (y >= k top and: [y < k bottom]) ifTrue: [ | next |
        next := OrderedCollection new.
        todo do: [:p | | a b l r |
          a := p first. b := p last. l := k left max: a. r := k right min: b.
          l >= r
            ifTrue: [next add: p]
            ifFalse: [
              ((l = a or: [self isRunEdge: l row: y cells: cells width: w]) and: [r = b or: [self isRunEdge: r row: y cells: cells width: w]])
                ifTrue: [
                  a < l ifTrue: [next add: (cut add: {a. l})].
                  r < b ifTrue: [next add: (cut add: {r. b})]]
                ifFalse: [next add: p]]].
        todo := next]].
    ^todo
  ]
  "entre les colonnes x - 1 et x de la rangée y, une suite de texte proportionnel ne continue pas"
  isRunEdge: x row: y cells: cells width: w [
    | base a |
    (x <= 0 or: [x >= w]) ifTrue: [^true].
    base := y * w.
    a := (cells at: base + x) bitShift: -24.
    ^(self isProportional: a) not or: [((cells at: base + x + 1) bitShift: -24) ~= a]
  ]
  "attribut d'un texte en police d'interface (proportionnelle : voir paintRun:attr:on:)"
  isProportional: a [ ^((Attr styleOf: a) bitAnd: 96) ~= 0 ]
  "plages gardées par empreinte de toutes leurs cellules (celle des tableaux n'en lit que seize :
   les versions successives d'une ligne qu'on tape tomberaient toutes dans la même case), chaque
   case une liste de {cellules. Form}"
  rowHash: slice [
    | h |
    h := slice size.
    1 to: slice size do: [:i | h := (h * 31 + (slice at: i)) bitAnd: 1073741823].
    ^h
  ]
  cachedRow: slice [
    | bucket |
    bucket := rowCache at: (self rowHash: slice) ifAbsent: [^nil].
    bucket do: [:e | e first = slice ifTrue: [^e last]].
    ^nil
  ]
  cacheRow: slice form: f [
    | h |
    h := self rowHash: slice.
    rowCache at: h put: {{slice. f}} , (rowCache at: h ifAbsent: [#()])
  ]
  "les plages gardées pèsent au plus quatre images de l'écran (2 Mo au moins), puis repartent de rien"
  rowBudget [ ^form bits size * 4 max: 2097152 ]
  rowCacheBytes [ ^rowBytes ]
  "la Form d'une plage de cellules : une suite par attribut"
  rowForm: slice [
    | r c i n |
    r := Form width: slice size * cellW height: cellH.
    c := PixelCanvas on: r.
    n := slice size. i := 1.
    [i <= n] whileTrue: [ | a j |
      a := (slice at: i) bitShift: -24.
      j := i + 1.
      [j <= n and: [((slice at: j) bitShift: -24) = a]] whileTrue: [j := j + 1].
      self paintRun: (slice copyFrom: i to: j - 1) attr: a on: (c sub: (Rect x: (i - 1) * cellW y: 0 width: (j - i) * cellW height: cellH)).
      i := j].
    ^r
  ]
  "une suite de cellules de même attribut : fond, texte sans ses blancs de fin (chemin des glyphes
   de la police, ou cellule par cellule : filets, caractères larges, hors du latin), soulignement"
  paintRun: run attr: a on: c [
    | colors ink paper f codes n st |
    colors := theme cellColors: a.
    ink := colors first. paper := colors at: 2.
    f := (colors at: 3) ifTrue: [boldFont] ifFalse: [font].
    c fill: c bounds color: paper.
    codes := run collect: [:v | v bitAnd: 16777215].
    n := codes size.
    [n > 0 and: [(codes at: n) = 32]] whileTrue: [n := n - 1].
    codes := codes copyFrom: 1 to: n.
    st := Attr styleOf: a.
    (st bitAnd: 96) ~= 0 ifTrue: [
      f := (st bitAnd: 32) ~= 0
        ifTrue: [theme font: ((colors at: 3) ifTrue: [#sansBold] ifFalse: [#sans])]
        ifFalse: [theme font: #system].
      self paintWords: codes on: c font: f ink: ink paper: paper.
      (colors at: 4) ifTrue: [c fill: (Rect x: 0 y: (cellH + f ascent // 2 + 1 min: cellH - 1) width: c width height: 1) color: ink].
      ^self].
    (codes allSatisfy: [:cp | (cp between: 32 and: 126) or: [cp between: 160 and: 767]])
      ifTrue: [n > 0 ifTrue: [f drawGlyphs: (String fromCodePoints: codes) on: c atX: 0 y: 0 ink: ink paper: paper]]
      ifFalse: [codes doWithIndex: [:cp :k | self paintCell: cp at: k - 1 on: c font: f ink: ink paper: paper]].
    (colors at: 4) ifTrue: [c fill: (Rect x: 0 y: (f ascent + 1 min: cellH - 1) width: c width height: 1) color: ink]
  ]
  "texte dans une police d'interface (styles ui, system) : les mots séparés par au moins deux blancs
   gardent leur colonne (repères ▸ et raccourcis alignés comme au terminal), chacun coupé avant le
   suivant ; ▸ seul est un triangle dessiné (absent de la police) ; centré dans la hauteur"
  paintWords: codes on: c font: f ink: ink paper: paper [
    | i n words y |
    words := OrderedCollection new.
    n := codes size. i := 1.
    [i <= n] whileTrue: [ | j |
      [i <= n and: [(codes at: i) = 32]] whileTrue: [i := i + 1].
      i <= n ifTrue: [
        j := i.
        [j < n and: [(codes at: j + 1) ~= 32 or: [j + 2 <= n and: [(codes at: j + 2) ~= 32]]]] whileTrue: [j := j + 1].
        words add: {i. j}.
        i := j + 1]].
    y := cellH - f height // 2.
    words doWithIndex: [:w :k | | x limit cps |
      x := (w first - 1) * cellW.
      limit := k < words size ifTrue: [((words at: k + 1) first - 1) * cellW - 4] ifFalse: [c width].
      cps := codes copyFrom: w first to: w last.
      (cps size = 1 and: [cps first = 16r25B8])
        ifTrue: [self triangleOn: c x: x + (cellW // 2) - 2 height: cellH ink: ink]
        ifFalse: [ | t |
          t := f fit: (String fromCodePoints: cps) width: limit - x.
          f draw: t on: c atX: x y: y ink: ink paper: paper]]
  ]
  "▸ : petit triangle plein pointé à droite, au milieu de la cellule"
  triangleOn: c x: x height: h ink: ink [
    | s y |
    s := h // 5 max: 2.
    y := h // 2.
    0 to: s do: [:i | c fill: (Rect x: x + i y: y - s + i width: 1 height: (s - i) * 2 + 1) color: ink]
  ]
  "une cellule hors du chemin des lignes : filet, caractère large (deux cellules), glyphe seul"
  paintCell: cp at: i on: c font: f ink: ink paper: paper [
    | cell wide |
    (cp = 0 or: [cp < 32]) ifTrue: [^self].
    (BoxGlyphs includes: cp) ifTrue: [
      cell := c sub: (Rect x: i * cellW y: 0 width: cellW height: cellH).
      ^BoxGlyphs draw: cp on: cell width: cellW height: cellH ink: ink paper: paper].
    wide := cp >= 4352 and: [(Utf8 columnsOf: (String fromCodePoints: {cp})) = 2].
    cell := c sub: (Rect x: i * cellW y: 0 width: (wide ifTrue: [2] ifFalse: [1]) * cellW height: cellH).
    f drawGlyphs: (String fromCodePoints: {cp}) on: cell atX: 0 y: 0 ink: ink paper: paper
  ]
  "curseur : barre de deux pixels (à l'échelle) à gauche de la cellule, à l'encre de la cellule"
  drawCursorOn: aScreen [
    | a colors |
    a := (aScreen attrAtX: cursor first y: cursor last).
    colors := theme cellColors: a.
    form fill: ((self rectX: cursor first y: cursor last columns: 1) withWidth: (theme px: 2)) color: colors first
  ]
  "rectangles de même largeur l'un sous l'autre réunis, un rectangle contenu dans le précédent omis.
   Triés par colonne, largeur puis rangée : les piles d'une même colonne se suivent même quand une
   rangée a plusieurs plages (une fenêtre déplacée : bande découverte d'un côté, ombre de l'autre ;
   triés par rangée, elles alternaient et rien ne se réunissait : 56 rectangles au lieu de 5)"
  merge: rects [
    | out |
    out := OrderedCollection new.
    (rects asArray sort: [:p :q | p left < q left or: [p left = q left and: [p width < q width or: [p width = q width and: [p top <= q top]]]]]) do: [:r |
      out isEmpty
        ifTrue: [out add: r]
        ifFalse: [
          ((out last intersect: r) = r) ifFalse: [
            (out last left = r left and: [out last width = r width and: [out last bottom = r top]])
              ifTrue: [out at: out size put: (out last merge: r)]
              ifFalse: [out add: r]]]].
    ^out
  ]
  printOn: aStream [ aStream nextPutAll: 'CellPainter('; print: columns; nextPut: $×; print: rows; space; print: cellW; nextPut: $×; print: cellH; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Attr Character Color Dictionary Error Fonts Form IdentityDictionary IdentitySet Object
  OrderedCollection PixelCanvas PixelLook Platform Rect Screen Smalltalk String Utf8 WriteStream"
