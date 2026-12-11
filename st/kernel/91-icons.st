"IHM native (design/ihm-native/PLAN.md, étape 4) : icônes vectorielles.
 Une icône = des couches peintes dans l'ordre, chacune un contour sur une grille de 16 unités et un
 rôle de couleur (#ink #paper #face #shade #light #mid #hi #yellow #red) : les couleurs viennent de
 la palette de la variante (IconPalette), la variante 1 bit rend l'icône en noir et blanc sans gris.
 Les couches se composent une fois sur le fond connu ; la Form obtenue est gardée dans Color caches
 par (icône, taille, palette, fond). Contours : DSL Smalltalk (rect:, circle:, line:…) ou sous-ensemble
 du d de SVG (M L H V Q C Z, absolus et relatifs) pour reprendre des dessins existants."

"Contour SVG illisible"
Error subclass: IconError [
  messageText [ ^super messageText ifNil: ['icône illisible'] ]
]

"Couleurs des rôles d'une variante (jetons --icon-* de design/ihm-native/theme.css)"
Object subclass: IconPalette [
  | name colors mono |
  IconPalette class >> name: aSymbol colors: aDictionary mono: aBoolean [ ^self basicNew setName: aSymbol colors: aDictionary mono: aBoolean ]
  setName: n colors: c mono: m [ name := n. colors := c. mono := m ]
  "Platine, Nuit : couleurs ; GEM 1 bit : noir et blanc"
  IconPalette class >> color [
    ^self name: #color colors: (self roles: #(16r000000 16rFFFFFF 16rBDBDBD 16r555555 16rD9D9D9 16r8C8C8C 16rFFFFFF 16rFFCB00 16rC8102E)) mono: false
  ]
  IconPalette class >> mono [
    ^self name: #mono colors: (self roles: #(16r000000 16rFFFFFF 16rFFFFFF 16r000000 16rFFFFFF 16r000000 16rFFFFFF 16rFFFFFF 16r000000)) mono: true
  ]
  IconPalette class >> roleNames [ ^#(#ink #paper #face #shade #light #mid #hi #yellow #red) ]
  IconPalette class >> roles: colors [ | d | d := Dictionary new. self roleNames with: colors do: [:r :c | d at: r put: c]. ^d ]
  name [ ^name ]
  isMono [ ^mono ]
  colorOf: role [ ^colors at: role ifAbsent: [^IconError signal: 'icône : rôle inconnu ' , role printString] ]
  "palette inversée (icône sélectionnée sur le bureau)"
  inverted [ | d | d := Dictionary new. colors keysAndValuesDo: [:k :v | d at: k put: 16rFFFFFF - v]. ^IconPalette name: (name , 'Inverted') asSymbol colors: d mono: mono ]
  printOn: aStream [ aStream nextPutAll: 'IconPalette('; print: name; nextPut: $) ]
]

"Une icône : nom et couches {rôle. Path (grille de 16). net?}. Une couche nette a ses points
 arrondis au pixel après mise à l'échelle (rectangles et droites francs à toute taille)."
Object subclass: Icon [
  | name layers |
  Grid := 16.
  Icon class >> named: aSymbol [ ^self basicNew setName: aSymbol ]
  setName: n [ name := n. layers := OrderedCollection new ]
  name [ ^name ]
  layers [ ^layers ]
  add: aPath role: role crisp: aBoolean [ layers add: {role. aPath. aBoolean} ]

  "--- DSL : chaque méthode ajoute une couche"
  fill: role svg: aString [ self add: (IconPath parse: aString) role: role crisp: true ]
  fill: role smoothSvg: aString [ self add: (IconPath parse: aString) role: role crisp: false ]
  rect: role x: x y: y width: w height: h [ self add: (Path rectX: x y: y width: w height: h) role: role crisp: true ]
  "cadre : contour d'épaisseur t (un rectangle percé)"
  frame: role x: x y: y width: w height: h thickness: t [
    | p |
    p := Path new rectX: x y: y width: w height: h; rectX: x + t y: y + t width: w - (2 * t) height: h - (2 * t) reverse: true; yourself.
    self add: p role: role crisp: true
  ]
  circle: role x: cx y: cy radius: r [ self add: (Path ellipseX: cx - r y: cy - r width: 2 * r height: 2 * r) role: role crisp: false ]
  ring: role x: cx y: cy radius: r thickness: t [
    | p |
    p := Path new ellipseX: cx - r y: cy - r width: 2 * r height: 2 * r; ellipseX: cx - r + t y: cy - r + t width: 2 * (r - t) height: 2 * (r - t) reverse: true; yourself.
    self add: p role: role crisp: false
  ]
  line: role fromX: x0 y: y0 toX: x1 y: y1 width: w [ self add: (Path new lineFromX: x0 y: y0 toX: x1 y: y1 width: w; yourself) role: role crisp: false ]
  polygon: role points: anArray [
    | p |
    p := Path new moveTo: (anArray at: 1) y: (anArray at: 2); yourself.
    3 to: anArray size by: 2 do: [:i | p lineTo: (anArray at: i) y: (anArray at: i + 1)].
    p close.
    self add: p role: role crisp: true
  ]

  "Form de l'icône à px pixels de côté, couleurs de la palette, sur le fond bg (en cache)"
  formSize: px palette: aPalette background: bg [
    ^Color caches at: {name. px. aPalette name. bg} in: #icons ifAbsentPut: [self renderSize: px palette: aPalette background: bg]
  ]
  renderSize: px palette: aPalette background: bg [
    | f s |
    (px between: 1 and: 1024) ifFalse: [^IconError signal: 'icône : taille ' , px printString].
    f := Form width: px height: px color: bg.
    s := px / Grid.
    layers do: [:l | | p c |
      p := (l at: 2) scaleX: s y: s translateX: 0 y: 0.
      (l at: 3) ifTrue: [p := p snapped].
      c := Rasterizer coverageOf: p width: px height: px.
      aPalette isMono ifTrue: [c := c thresholded].
      c blendOn: f atX: 0 y: 0 color: (aPalette colorOf: l first)].
    ^f
  ]
  printOn: aStream [ aStream nextPutAll: 'Icon('; print: name; nextPutAll: ', '; print: layers size; nextPutAll: ' couches)' ]
]

"Sous-ensemble du d de SVG : M L H V Q C Z (majuscules absolues, minuscules relatives), nombres
 décimaux signés, séparés par espaces ou virgules. Texte borné (4096 caractères)."
Object subclass: IconPath [
  | text pos path x y sx sy |
  IconPath class >> parse: aString [
    aString size > 4096 ifTrue: [^IconError signal: 'icône : contour trop long'].
    ^self basicNew setText: aString; run
  ]
  setText: s [ text := s. pos := 1. path := Path new. x := 0. y := 0. sx := 0. sy := 0 ]
  run [
    | cmd |
    cmd := nil.
    [self skip. pos <= text size] whileTrue: [ | c |
      c := text at: pos.
      c isLetter
        ifTrue: [cmd := c. pos := pos + 1. (cmd = $Z or: [cmd = $z]) ifTrue: [path close. x := sx. y := sy. cmd := nil]]
        ifFalse: [cmd isNil ifTrue: [^IconError signal: 'icône : nombre sans commande à ' , pos printString]].
      cmd isNil ifFalse: [self command: cmd. "après M, les couples suivants sont des L" cmd = $M ifTrue: [cmd := $L]. cmd = $m ifTrue: [cmd := $l]]].
    path close.
    ^path
  ]
  skip [ [pos <= text size and: [(text at: pos) isSeparator or: [(text at: pos) = $,]]] whileTrue: [pos := pos + 1] ]
  "nombre décimal signé (12, -3.5, .25) : au plus 12 chiffres"
  number [
    | start sign v scale digits |
    self skip.
    start := pos. sign := 1. v := 0. scale := nil. digits := 0.
    (pos <= text size and: [(text at: pos) = $- or: [(text at: pos) = $+]]) ifTrue: [
      (text at: pos) = $- ifTrue: [sign := -1]. pos := pos + 1].
    [pos <= text size and: [(text at: pos) isDigit or: [(text at: pos) = $. and: [scale isNil]]]] whileTrue: [ | c |
      c := text at: pos.
      c = $.
        ifTrue: [scale := 1]
        ifFalse: [
          digits := digits + 1.
          digits > 12 ifTrue: [^IconError signal: 'icône : nombre trop long à ' , start printString].
          v := v * 10 + c digitValue.
          scale isNil ifFalse: [scale := scale * 10]].
      pos := pos + 1].
    digits = 0 ifTrue: [^IconError signal: 'icône : nombre attendu à ' , start printString].
    ^sign * v asFloat / (scale ifNil: [1])
  ]
  "un nombre : la commande se répète tant que des nombres suivent"
  hasNumber [ self skip. ^pos <= text size and: [| c | c := text at: pos. c isDigit or: [c = $- or: [c = $+ or: [c = $.]]]] ]
  command: c [
    | rel up |
    rel := c isLowercase. up := c asUppercase.
    (#($M $L $H $V $Q $C) includes: up) ifFalse: [^IconError signal: 'icône : commande ' , (String with: c)].
    [up = $M ifTrue: [ | nx ny |
       nx := self number. ny := self number.
       rel ifTrue: [nx := nx + x. ny := ny + y].
       path moveTo: nx y: ny. x := sx := nx. y := sy := ny.
       ^self].
     up = $L ifTrue: [ | nx ny | nx := self number. ny := self number. rel ifTrue: [nx := nx + x. ny := ny + y]. path lineTo: nx y: ny. x := nx. y := ny].
     up = $H ifTrue: [ | nx | nx := self number. rel ifTrue: [nx := nx + x]. path lineTo: nx y: y. x := nx].
     up = $V ifTrue: [ | ny | ny := self number. rel ifTrue: [ny := ny + y]. path lineTo: x y: ny. y := ny].
     up = $Q ifTrue: [ | cx cy nx ny |
       cx := self number. cy := self number. nx := self number. ny := self number.
       rel ifTrue: [cx := cx + x. cy := cy + y. nx := nx + x. ny := ny + y].
       path quadTo: cx y: cy x: nx y: ny. x := nx. y := ny].
     up = $C ifTrue: [ | ax ay bx by nx ny |
       ax := self number. ay := self number. bx := self number. by := self number. nx := self number. ny := self number.
       rel ifTrue: [ax := ax + x. ay := ay + y. bx := bx + x. by := by + y. nx := nx + x. ny := ny + y].
       path curveTo: ax y: ay c2x: bx y: by x: nx y: ny. x := nx. y := ny].
     self hasNumber] whileTrue
  ]
]

"Le jeu d'icônes du thème (repris des maquettes), par nom : Icons named: #folder ; Icons form: #folder
 size: 32 palette: IconPalette color background: 16rE6E6E1"
Object subclass: Icons [
  Icons class >> names [ ^#(#logo #application #workspace #browser #transcript #shell #inspector #debugger #objects #worlds #disk #folder #trash #warn #ask #stop) ]
  Icons class >> named: aSymbol [
    (self names includes: aSymbol) ifFalse: [^IconError signal: 'icône inconnue : ' , aSymbol printString].
    ^Color caches at: aSymbol in: #iconDefs ifAbsentPut: [ | i |
      i := Icon named: aSymbol.
      self perform: (aSymbol , ':') asSymbol with: i.
      i]
  ]
  Icons class >> form: aSymbol size: px palette: aPalette background: bg [ ^(self named: aSymbol) formSize: px palette: aPalette background: bg ]

  "la dalle noire, sa tranche, deux bandes claires"
  Icons class >> logo: i [
    i fill: #ink svg: 'M6 1 H15 V14 H4 V3 Z'.
    i rect: #shade x: 13 y: 3 width: 1 height: 10.
    i rect: #hi x: 6 y: 2 width: 7 height: 1.
    i rect: #hi x: 5 y: 6 width: 7 height: 1
  ]
  "fenêtre générique : barre de titre jaune, contenu clair"
  Icons class >> application: i [
    i rect: #ink x: 1 y: 2 width: 14 height: 12.
    i rect: #yellow x: 2 y: 3 width: 12 height: 2.
    i rect: #paper x: 2 y: 6 width: 12 height: 7.
    i rect: #face x: 3 y: 7 width: 4 height: 5
  ]
  "page au coin replié, lignes de texte, crayon jaune"
  Icons class >> workspace: i [
    i fill: #ink svg: 'M1 1 H11 L14 4 V15 H1 Z'.
    i fill: #paper svg: 'M2 2 H10 V5 H13 V14 H2 Z'.
    i fill: #ink svg: 'M3 3 h5 v1 h-5 Z M3 5 h7 v1 h-7 Z M3 7 h5 v1 h-5 Z M3 9 h6 v1 h-6 Z M3 11 h4 v1 h-4 Z'.
    i line: #ink fromX: 13.5 y: 8.5 toX: 8.5 y: 13.5 width: 2.6.
    i line: #yellow fromX: 13 y: 9 toX: 9 y: 13 width: 1.2
  ]
  "navigateur en colonnes : titre jaune, trois volets, un volet de texte"
  Icons class >> browser: i [
    i rect: #ink x: 0 y: 1 width: 16 height: 14.
    i rect: #yellow x: 1 y: 2 width: 14 height: 1.
    i fill: #paper svg: 'M1 4 H5 V9 H1 Z M6 4 H10 V9 H6 Z M11 4 H15 V9 H11 Z M1 10 H15 V14 H1 Z'.
    i fill: #ink svg: 'M2 5 h2 v1 h-2 Z M7 5 h3 v1 h-3 Z M12 5 h2 v1 h-2 Z M2 11 h5 v1 h-5 Z M5 12 h6 v1 h-6 Z'
  ]
  "rouleau : deux rouleaux clairs, une feuille de lignes"
  Icons class >> transcript: i [
    i rect: #ink x: 2 y: 3 width: 11 height: 10.
    i rect: #paper x: 3 y: 4 width: 9 height: 8.
    i fill: #ink svg: 'M4 5 h5 v1 h-5 Z M4 7 h7 v1 h-7 Z M4 9 h4 v1 h-4 Z M4 10.5 h6 v1 h-6 Z'.
    i rect: #ink x: 1 y: 1 width: 13 height: 3.
    i rect: #light x: 2 y: 2 width: 11 height: 1.
    i rect: #ink x: 1 y: 12 width: 13 height: 3.
    i rect: #light x: 2 y: 13 width: 11 height: 1
  ]
  "terminal : barre grise, invite > et curseur"
  Icons class >> shell: i [
    i rect: #ink x: 0 y: 1 width: 16 height: 13.
    i rect: #face x: 1 y: 2 width: 10 height: 1.
    i rect: #red x: 12 y: 2 width: 1 height: 1.
    i rect: #red x: 14 y: 2 width: 1 height: 1.
    i polygon: #paper points: #(2 5 5 7.5 2 10 2 9 3.8 7.5 2 6).
    i rect: #paper x: 6 y: 9 width: 4 height: 1
  ]
  "loupe : verre clair, monture noire, manche"
  Icons class >> inspector: i [
    i line: #ink fromX: 9.5 y: 9.5 toX: 14.5 y: 14.5 width: 2.6.
    i circle: #ink x: 6.5 y: 6.5 radius: 5.6.
    i circle: #paper x: 6.5 y: 6.5 radius: 4.4.
    i line: #mid fromX: 4.2 y: 6.2 toX: 6.2 y: 4.2 width: 1
  ]
  "insecte jaune : corps, tête, pattes"
  Icons class >> debugger: i [
    #(#(1 3 5 6) #(1 8 5 8) #(1 12 5 10) #(15 3 11 6) #(15 8 11 8) #(15 12 11 10) #(6 1 7 3) #(10 1 9 3)) do: [:l |
      i line: #ink fromX: (l at: 1) y: (l at: 2) toX: (l at: 3) y: (l at: 4) width: 1].
    i fill: #ink smoothSvg: 'M8 3 C11.5 3 12.2 6 12.2 8.5 C12.2 11.5 10.5 13.5 8 13.5 C5.5 13.5 3.8 11.5 3.8 8.5 C3.8 6 4.5 3 8 3 Z'.
    i fill: #yellow smoothSvg: 'M8 4.2 C10.6 4.2 11 6.5 11 8.5 C11 10.8 9.8 12.3 8 12.3 C6.2 12.3 5 10.8 5 8.5 C5 6.5 5.4 4.2 8 4.2 Z'.
    i rect: #ink x: 5 y: 7 width: 6 height: 1.
    i rect: #ink x: 7.5 y: 7 width: 1 height: 5.5
  ]
  "base objet : cylindre à trois étages"
  Icons class >> objects: i [
    i fill: #ink smoothSvg: 'M1 4 C1 0.5 15 0.5 15 4 V12 C15 15.5 1 15.5 1 12 Z'.
    i fill: #face smoothSvg: 'M2 5 C4 7 12 7 14 5 V12 C14 14.3 2 14.3 2 12 Z'.
    i fill: #paper smoothSvg: 'M2 4 C2 1.7 14 1.7 14 4 C14 6.3 2 6.3 2 4 Z'.
    i fill: #ink smoothSvg: 'M2 8 C4 10 12 10 14 8 V9 C12 11 4 11 2 9 Z'.
    i fill: #shade smoothSvg: 'M2 11 C4 13 12 13 14 11 V12 C14 14.3 2 14.3 2 12 Z'
  ]
  "conteneurs : deux boîtes emboîtées"
  Icons class >> worlds: i [
    i rect: #ink x: 6 y: 1 width: 8 height: 8.
    i rect: #paper x: 7 y: 2 width: 6 height: 6.
    i rect: #ink x: 1 y: 6 width: 9 height: 9.
    i rect: #yellow x: 2 y: 7 width: 7 height: 7.
    i frame: #ink x: 4 y: 9 width: 3 height: 3 thickness: 1
  ]
  "disquette : volet métallique, étiquette"
  Icons class >> disk: i [
    i fill: #ink svg: 'M1 1 H14 L15 2 V15 H1 Z'.
    i rect: #paper x: 2 y: 2 width: 12 height: 12.
    i rect: #ink x: 4 y: 2 width: 6 height: 4.
    i rect: #face x: 5 y: 3 width: 1 height: 2.
    i rect: #face x: 7 y: 3 width: 1 height: 2.
    i frame: #ink x: 3 y: 7 width: 10 height: 7 thickness: 1.
    i fill: #ink svg: 'M5 9 h6 v1 h-6 Z M5 11 h4 v1 h-4 Z'
  ]
  "dossier jaune à onglet"
  Icons class >> folder: i [
    i fill: #ink svg: 'M0 3 H6 L7 4 H15 V13 H0 Z'.
    i fill: #yellow svg: 'M1 4 H5.6 L6.6 5 H14 V12 H1 Z'.
    i rect: #ink x: 1 y: 7 width: 14 height: 1.
    i rect: #shade x: 15 y: 7 width: 1 height: 6
  ]
  "corbeille à rainures"
  Icons class >> trash: i [
    i rect: #ink x: 6 y: 1 width: 4 height: 2.
    i rect: #ink x: 1 y: 2 width: 14 height: 3.
    i rect: #paper x: 2 y: 3 width: 12 height: 1.
    i fill: #ink svg: 'M2 5 H14 L13 14 H3 Z'.
    i fill: #paper svg: 'M4 5 h1 v8 h-1 Z M6 5 h1 v8 h-1 Z M8 5 h1 v8 h-1 Z M10 5 h1 v8 h-1 Z'
  ]
  "attention : triangle jaune, point d'exclamation"
  Icons class >> warn: i [
    i fill: #ink smoothSvg: 'M8 0.6 L15.6 14.8 H0.4 Z'.
    i fill: #yellow smoothSvg: 'M8 3.1 L13.9 13.8 H2.1 Z'.
    i rect: #ink x: 7 y: 5.5 width: 2 height: 4.5.
    i rect: #ink x: 7 y: 11 width: 2 height: 2
  ]
  "question : point d'interrogation dans une bulle"
  Icons class >> ask: i [
    i circle: #ink x: 8 y: 8 radius: 7.6.
    i circle: #paper x: 8 y: 8 radius: 6.4.
    i fill: #ink smoothSvg: 'M5 6.2 C5 3.3 11 3.3 11 6.2 C11 8 9 8.3 9 10 H7 C7 7.7 9 7.5 9 6.2 C9 5 7 5 7 6.2 Z'.
    i rect: #ink x: 7 y: 11 width: 2 height: 2
  ]
  "arrêt : octogone rouge, barre blanche"
  Icons class >> stop: i [
    i fill: #ink svg: 'M5 0.5 H11 L15.5 5 V11 L11 15.5 H5 L0.5 11 V5 Z'.
    i fill: #red svg: 'M5.5 1.7 H10.5 L14.3 5.5 V10.5 L10.5 14.3 H5.5 L1.7 10.5 V5.5 Z'.
    i rect: #paper x: 3 y: 7 width: 10 height: 2
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Color Dictionary Error Form Object OrderedCollection Path Rasterizer String"
