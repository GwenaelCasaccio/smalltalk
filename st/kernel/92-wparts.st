"Composants de base (plan des applications, étape 6), à la Textual / ratatui. Un composant
 (Widget) a un style par genre et par état (#normal #focus #hover #disabled, 92-wlayout.st), peut
 être désactivé, se marque à redessiner quand il change (invalidate) et émet des messages
 (92-wmsg.st) : Button #pressed, Checkbox / Switch / RadioSet / Select #changed, Input #changed et
 #submitted, Collapsible #toggled."

View subclass: Widget [
  | disabled hover |
  disabled [ ^disabled == true ]
  disabled: aBoolean [ disabled := aBoolean. self invalidate ]
  isEnabled [ ^self disabled not ]
  canFocus [ ^self isEnabled ]
  styleState [
    self disabled ifTrue: [^#disabled].
    focused == true ifTrue: [^#focus].
    hover == true ifTrue: [^#hover].
    ^#normal
  ]
  focused: aBoolean [ super focused: aBoolean. self invalidate ]
  "survol : état #hover (et la bulle d'aide si tooltip: est posé)"
  wantsHover [ ^true ]
  hoverX: x y: y [ hover := true. ^true ]
  hideTip [ | was | was := hover == true. hover := false. ^was ]
  tip [ ^hover == true ifTrue: [self tooltip] ifFalse: [nil] ]
  tooltip [ ^self propertyAt: #tooltip ]
  tooltip: aString [ self propertyAt: #tooltip put: aString ]
  "clic gauche complet (appui puis relâchement sur le composant)"
  isClick: m [ ^m isRelease and: [(m x between: 0 and: bounds width - 1) and: [m y between: 0 and: bounds height - 1]] ]
  preferredHeight [ ^1 ]
]

"bouton : Entrée, Espace ou clic → onPress: et #pressed"
Widget subclass: Button [
  | label action variant |
  Button class >> label: aString [ ^self new label: aString; yourself ]
  Button class >> label: aString do: aBlock [ ^(self label: aString) onPress: aBlock; yourself ]
  label [ ^label ifNil: [''] ]
  label: aString [ label := aString. self invalidate ]
  onPress: aBlock [ action := aBlock ]
  "#default #primary #error… : genre de style (#button par défaut)"
  variant: aSymbol [ variant := aSymbol ]
  styleKind [ ^variant ifNil: [#button] ]
  preferredWidth [ ^(Utf8 columnsOf: self shownLabel) + 4 ]
  "libellé et pastille (badge:, 92-wynav.st)"
  shownLabel [ | b | b := self propertyAt: #badge. ^b isNil ifTrue: [self label] ifFalse: [self label , ' ' , b] ]
  press [
    self disabled ifTrue: [^false].
    action isNil ifFalse: [action numArgs = 0 ifTrue: [action value] ifFalse: [action value: self]].
    self emit: #pressed.
    ^true
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    (c = Key enter or: [c = 32]) ifTrue: [^self press].
    ^false
  ]
  handleMouse: m [ (self isClick: m) ifTrue: [self press]. ^true ]
  drawOn: c [
    | a t x bg tw |
    a := self style attr.
    c fill: c bounds attr: a.
    t := ' ' , self label , ' '.
    bg := self propertyAt: #badge.
    tw := (Utf8 columnsOf: t) + (bg isNil ifTrue: [0] ifFalse: [(Utf8 columnsOf: bg) + 1]).
    x := (c width - tw) // 2 max: 0.
    c text: t x: x y: c height // 2 width: c width - x attr: a.
    self mnemonicSpot ifNotNil: [:p | c text: (self label copyFrom: p last to: p last) x: x + 1 + p first y: c height // 2 attr: a + Attr underline].
    bg isNil ifFalse: [c text: bg x: x + (Utf8 columnsOf: t) y: c height // 2 attr: (BadgeView attrFor: #accent)].
    c isDecorating ifTrue: [c decorate: #button rect: c bounds data: {self shownLabel. self styleState. self styleKind}]
  ]
]

"case à cocher : Espace, Entrée ou clic basculent ; #changed avec la valeur"
Widget subclass: Checkbox [
  | label value |
  Checkbox class >> label: aString [ ^self new label: aString; yourself ]
  Checkbox class >> label: aString value: aBoolean [ ^(self label: aString) value: aBoolean; yourself ]
  label [ ^label ifNil: [''] ]
  label: aString [ label := aString ]
  value [ ^value == true ]
  value: aBoolean [ value := aBoolean. self invalidate ]
  toggle [
    self disabled ifTrue: [^false].
    self value: self value not.
    self emit: #changed with: self value.
    ^true
  ]
  mark [ ^self value ifTrue: ['[x] '] ifFalse: ['[ ] '] ]
  preferredWidth [ ^(Utf8 columnsOf: self mark , self label) ]
  handleKey: ev [ | c | c := Key code: ev. (c = 32 or: [c = Key enter]) ifTrue: [^self toggle]. ^false ]
  handleMouse: m [ (self isClick: m) ifTrue: [self toggle]. ^true ]
  drawOn: c [
    | a |
    a := self style attr.
    c fill: c bounds attr: a.
    c text: self mark , self label x: 0 y: 0 width: c width attr: a.
    c isDecorating ifTrue: [c decorate: #check rect: (Rect x: 0 y: 0 width: 3 height: 1) data: {self value. self styleState}]
  ]
]

"interrupteur : comme une case à cocher, dessiné ━━● / ●━━"
Checkbox subclass: Switch [
  styleKind [ ^#switch ]
  mark [ ^self value ifTrue: ['━━● '] ifFalse: ['●━━ '] ]
  "écran natif : la bascule balaie l'interrupteur dans le sens du bouton (épique #522, étape 11)"
  toggle [
    | d |
    super toggle ifFalse: [^false].
    d := Desktop current.
    d isNil ifFalse: [d motion: {#wipe. Rect x: self absoluteX y: self absoluteY width: 3 height: 1. self value ifTrue: [#right] ifFalse: [#left]}].
    ^true
  ]
  drawOn: c [
    | a on |
    a := self style attr.
    c fill: c bounds attr: a.
    on := (self value and: [self disabled not]) ifTrue: [(Theme current styleFor: #success state: #normal) attr] ifFalse: [a].
    c text: self mark x: 0 y: 0 attr: on.
    c text: self label x: 4 y: 0 width: c width - 4 attr: a.
    c isDecorating ifTrue: [c decorate: #switch rect: (Rect x: 0 y: 0 width: 3 height: 1) data: {self value. self styleState}]
  ]
]

"choix unique parmi des options (une par rangée) : ↑ ↓ déplacent, Espace / Entrée / clic choisissent"
Widget subclass: RadioSet [
  | options selected cursor |
  RadioSet class >> options: anArray [ ^self new options: anArray; yourself ]
  options [ ^options ifNil: [#()] ]
  options: anArray [ options := anArray asArray. cursor := 1 ]
  selected [ ^selected ]
  selectedOption [ ^selected isNil ifTrue: [nil] ifFalse: [self options at: selected] ]
  select: i [
    (i between: 1 and: self options size) ifFalse: [^false].
    selected := i. cursor := i.
    self invalidate.
    self emit: #changed with: (self options at: i).
    ^true
  ]
  cursor [ ^cursor ifNil: [1] ]
  preferredHeight [ ^self options size max: 1 ]
  preferredWidth [ ^(self options inject: 0 into: [:a :o | a max: (Utf8 columnsOf: o displayString)]) + 4 ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    self disabled ifTrue: [^false].
    c = Key up ifTrue: [cursor := (self cursor - 1) max: 1. self invalidate. ^true].
    c = Key down ifTrue: [cursor := (self cursor + 1) min: self options size. self invalidate. ^true].
    (c = 32 or: [c = Key enter]) ifTrue: [^self select: self cursor].
    ^false
  ]
  handleMouse: m [ (self isClick: m) ifTrue: [self select: m y + 1]. ^true ]
  drawOn: c [
    | n |
    c fill: c bounds attr: (Theme current styleFor: #view state: #normal) attr.
    self options doWithIndex: [:o :i | | a |
      a := (i = self cursor and: [focused == true])
        ifTrue: [(Theme current styleFor: #selected state: #focus) attr]
        ifFalse: [self style attr].
      c text: ((i = selected) ifTrue: ['(•) '] ifFalse: ['( ) ']) , o displayString x: 0 y: i - 1 width: c width attr: a.
      c isDecorating ifTrue: [c decorate: #radio rect: (Rect x: 0 y: i - 1 width: 3 height: 1) data: {i = selected. self disabled ifTrue: [#disabled] ifFalse: [#normal]}]]
  ]
]

"liste déroulante : fermée, la valeur choisie et ▼ ; Entrée / Espace / clic ouvrent la liste (menu du
 bureau), ↑ ↓ changent la valeur sans l'ouvrir"
Widget subclass: Select [
  | options selected prompt |
  Select class >> options: anArray [ ^self new options: anArray; yourself ]
  options [ ^options ifNil: [#()] ]
  options: anArray [ options := anArray asArray ]
  prompt: aString [ prompt := aString ]
  selected [ ^selected ]
  value [ ^selected isNil ifTrue: [nil] ifFalse: [self options at: selected] ]
  select: i [
    (i between: 1 and: self options size) ifFalse: [^false].
    selected := i.
    self invalidate.
    self emit: #changed with: self value.
    ^true
  ]
  styleKind [ ^#input ]
  preferredWidth [ ^(self options inject: (Utf8 columnsOf: (prompt ifNil: [''])) into: [:a :o | a max: (Utf8 columnsOf: o displayString)]) + 4 ]
  "ouvre la liste sous le composant (menu du bureau : nécessite une fenêtre sur un bureau)"
  open [
    | w entries |
    w := self enclosingWindow.
    (w isNil or: [w desktop isNil]) ifTrue: [^false].
    entries := (1 to: self options size) collect: [:i | (self options at: i) displayString -> [self select: i]].
    w desktop openMenu: entries asArray atX: self absoluteX y: self absoluteY + 1.
    selected isNil ifFalse: [w desktop overlay select: selected].
    ^true
  ]
  handleKey: ev [
    | c |
    c := Key code: ev.
    self disabled ifTrue: [^false].
    (c = Key enter or: [c = 32]) ifTrue: [^self open].
    c = Key up ifTrue: [^self select: ((selected ifNil: [2]) - 1 max: 1)].
    c = Key down ifTrue: [^self select: ((selected ifNil: [0]) + 1 min: self options size)].
    ^false
  ]
  handleMouse: m [ (self isClick: m) ifTrue: [self open]. ^true ]
  drawOn: c [
    | a t |
    a := self style attr.
    c fill: c bounds attr: a.
    t := self value isNil ifTrue: [prompt ifNil: ['(choisir)']] ifFalse: [self value displayString].
    c text: ' ' , t x: 0 y: 0 width: (c width - 2 max: 0) attr: a.
    c text: '▼' x: c width - 2 y: 0 attr: a
  ]
]

"champ d'une ligne : texte d'aide grisé quand il est vide, validation (bloc -> nil si bon, sinon le
 message ; état invalide en rouge), caractères acceptés (bloc), longueur maximale ; #changed à
 chaque modification, #submitted (Entrée, si valide)"
LineInput subclass: Input [
  | placeholder validator filter maxLength lastText |
  placeholder: aString [ placeholder := aString ]
  validator: aBlock [ validator := aBlock ]
  "aBlock reçoit chaque caractère tapé (Character) : vrai = accepté"
  filter: aBlock [ filter := aBlock ]
  maxLength: n [ maxLength := n ]
  styleKind [ ^#input ]
  preferredHeight [ ^1 ]
  "message de la validation (nil : valide)"
  error [ ^validator isNil ifTrue: [nil] ifFalse: [validator value: self text] ]
  isValid [ ^self error isNil ]
  styleState [ ^focused == true ifTrue: [#focus] ifFalse: [#normal] ]
  handleKey: ev [
    | c r |
    c := Key code: ev.
    c = Key enter ifTrue: [self isValid ifTrue: [self emit: #submitted with: self text. self accept]. ^true].
    ((Key isPlain: ev) and: [(Key isPrintable: c) and: [c >= 32]]) ifTrue: [
      (filter notNil and: [(filter value: (Character value: c)) not]) ifTrue: [^true].
      (maxLength notNil and: [self text utf8Size >= maxLength]) ifTrue: [^true]].
    r := super handleKey: ev.
    self text = lastText ifFalse: [lastText := self text. self invalidate. self emit: #changed with: lastText].
    ^r
  ]
  "Entrée : #submitted, puis onAccept: s'il y en a un (sans vider le champ, contrairement à LineInput)"
  accept [ onAccept isNil ifFalse: [onAccept value: self text] ]
  drawOn: c [
    | a |
    a := self isValid ifTrue: [self style attr] ifFalse: [(Theme current styleFor: #error state: #normal) attr].
    (self text isEmpty and: [placeholder notNil])
      ifTrue: [
        c fill: c bounds attr: a.
        c text: placeholder x: 0 y: 0 width: c width attr: (Attr fg: 8).
        focused == true ifTrue: [c cursorX: 0 y: 0]]
      ifFalse: [super drawOn: c]
  ]
]

"texte multi-ligne éditable avec un texte d'aide"
TextView subclass: TextArea [
  | placeholder |
  placeholder: aString [ placeholder := aString ]
  drawOn: c [
    (self text isEmpty and: [placeholder notNil]) ifFalse: [^super drawOn: c].
    c fill: c bounds attr: self theme normal.
    c text: placeholder x: 0 y: 0 width: c width attr: (Attr fg: 8).
    focused == true ifTrue: [c cursorX: 0 y: 0]
  ]
]

"texte riche : segments stylés ; RichText parse: 'du [b]gras[/b] et une [error]erreur[/error]'
 (balise = genre de style du thème, b i u = gras, italique, souligné)"
Object subclass: RichText [
  | segments |
  RichText class >> parse: aString [ ^self new setSegments: (self segmentsOf: aString) ]
  RichText class >> segmentsOf: s [
    | r i stack buf flush |
    r := OrderedCollection new. stack := OrderedCollection new. buf := WriteStream on: String new.
    flush := [buf contents isEmpty ifFalse: [r add: (Array with: buf contents with: stack asArray copy)]. buf := WriteStream on: String new].
    i := 1.
    [i <= s size] whileTrue: [| c close |
      c := s at: i.
      (c = $[ and: [i < s size and: [(s at: i + 1) = $[]])
        ifTrue: [buf nextPut: $[. i := i + 2]
        ifFalse: [
      close := 0.
      c = $[ ifTrue: [| j | j := i + 1. [j <= s size and: [(s at: j) ~= $]]] whileTrue: [j := j + 1]. j <= s size ifTrue: [close := j]].
      (close > 0 and: [close - i between: 2 and: 20])
        ifTrue: [| tag |
          tag := s copyFrom: i + 1 to: close - 1.
          flush value.
          (tag first = $/) ifTrue: [stack isEmpty ifFalse: [stack removeLast]] ifFalse: [stack add: tag asSymbol].
          i := close + 1]
        ifFalse: [buf nextPut: c. i := i + 1]]].
    flush value.
    ^r
  ]
  "balise d'un lien : link:nom (RichLabel onLink:, 92-wynav.st)"
  RichText class >> isLinkTag: t [ ^t size > 5 and: [t asString startsWith: 'link:'] ]
  setSegments: s [ segments := s ]
  segments [ ^segments ]
  plainText [ ^segments inject: '' into: [:a :s | a , (s at: 1)] ]
  attrOf: tags [
    | st a |
    a := Attr plain.
    tags do: [:t |
      t == #b ifTrue: [a := a + Attr bold] ifFalse: [
      t == #i ifTrue: [a := a + Attr italic] ifFalse: [
      t == #u ifTrue: [a := a + Attr underline] ifFalse: [
      (t == #lk or: [RichText isLinkTag: t])
        ifTrue: [(RichText isLinkTag: t) ifTrue: [a := a + (Theme current styleFor: #accent state: #normal) attr + Attr underline]]
        ifFalse: [
          st := Theme current styleFor: t state: #normal.
          a := a + st attr]]]]].
    "lk : marque d'un lien (MarkdownViewer), sans style propre"
    ^a
  ]
  drawOn: c x: x0 y: y [
    | x |
    x := x0.
    segments do: [:s | x := c text: (s at: 1) x: x y: y attr: (self attrOf: (s at: 2))].
    ^x
  ]
]

"étiquette en texte riche (une ligne par ligne du texte)"
View subclass: RichLabel [
  | lines |
  RichLabel class >> markup: aString [ ^self new markup: aString; yourself ]
  markup: aString [ | ls | ls := aString splitLines. ls isEmpty ifTrue: [ls := #('')]. lines := ls collect: [:l | RichText parse: l] ]
  preferredHeight [ ^lines isNil ifTrue: [1] ifFalse: [lines size max: 1] ]
  plainText [ ^(lines collect: [:l | l plainText]) inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , (String with: Character nl) , b]] ]
  drawOn: c [
    c fill: c bounds attr: self theme normal.
    lines isNil ifFalse: [lines doWithIndex: [:l :i | l drawOn: c x: 0 y: i - 1]]
  ]
]

"trait horizontal (ou vertical : vertical: true)"
View subclass: Rule [
  | vertical |
  vertical: aBoolean [ vertical := aBoolean ]
  preferredHeight [ ^vertical == true ifTrue: [nil] ifFalse: [1] ]
  preferredWidth [ ^vertical == true ifTrue: [1] ifFalse: [nil] ]
  drawOn: c [
    vertical == true
      ifTrue: [0 to: c height - 1 do: [:i | c text: '│' x: 0 y: i attr: (Attr fg: 8)]]
      ifFalse: [c fill: (Rect x: 0 y: 0 width: c width height: 1) code: 9472 attr: (Attr fg: 8)]
  ]
]

"barre de progression : value / total (pourcentage affiché), ou indéterminée (total nil : un bloc
 qui se déplace à chaque step)"
Widget subclass: ProgressBar [
  | value total phase |
  total: n [ total := n. self invalidate ]
  total [ ^total ]
  value [ ^value ifNil: [0] ]
  value: n [ value := n. self invalidate ]
  advance: n [ self value: self value + n ]
  isIndeterminate [ ^total isNil ]
  fraction [ ^(total isNil or: [total = 0]) ifTrue: [0] ifFalse: [(self value * 1000 // total min: 1000) max: 0] ]
  percentText [ ^(self fraction // 10) printString , ' %' ]
  step [ phase := (phase ifNil: [0]) + 1. self invalidate ]
  canFocus [ ^false ]
  drawOn: c [
    | w n s |
    w := c width - 6 max: 1.
    c fill: c bounds attr: self theme normal.
    s := WriteStream on: String new.
    self isIndeterminate
      ifTrue: [| p | p := (phase ifNil: [0]) \\ w. 0 to: w - 1 do: [:i | s nextPutAll: ((i between: p and: p + 2) ifTrue: ['█'] ifFalse: ['░'])]]
      ifFalse: [n := w * self fraction // 1000. n timesRepeat: [s nextPutAll: '█']. (w - n) timesRepeat: [s nextPutAll: '░']].
    c text: s contents x: 0 y: 0 attr: (Theme current styleFor: #accent state: #normal) attr.
    self isIndeterminate ifFalse: [c text: self percentText x: w + 1 y: 0 attr: self theme normal].
    c isDecorating ifTrue: [c decorate: #progress rect: (Rect x: 0 y: 0 width: w height: 1) data: {self isIndeterminate ifTrue: [nil] ifFalse: [self fraction]. phase ifNil: [0]}]
  ]
]

"indicateur d'attente : un caractère qui tourne (step ; start: un bureau l'anime toutes les 100 ms)"
Widget subclass: Spinner [
  | frame label timer |
  Frames := nil.
  Spinner class >> frames [ ^Frames ifNil: [Frames := #('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')] ]
  label: aString [ label := aString ]
  canFocus [ ^false ]
  frame [ ^frame ifNil: [1] ]
  step [ frame := self frame \\ self class frames size + 1. self invalidate ]
  isSpinning [ ^timer notNil and: [timer isActive] ]
  start [
    | w |
    w := self enclosingWindow.
    (w isNil or: [w desktop isNil]) ifTrue: [^nil].
    timer := (w desktop every: 100 do: [self step]) quiet; owner: w; yourself.
    ^timer
  ]
  stop [ timer isNil ifFalse: [timer cancel. timer := nil] ]
  drawOn: c [
    c fill: c bounds attr: self theme normal.
    c text: (self class frames at: self frame) , ' ' , (label ifNil: ['']) x: 0 y: 0 width: c width attr: (Theme current styleFor: #accent state: #normal) attr
  ]
]

"section repliable : titre (▸ / ▾) et contenu ; Entrée, Espace ou clic sur le titre basculent"
Widget subclass: Collapsible [
  | title child collapsed |
  Collapsible class >> title: aString child: aView [ ^self new setTitle: aString child: aView ]
  setTitle: aString child: aView [ title := aString. child := aView. aView parent: self. collapsed := false ]
  child [ ^child ]
  isCollapsed [ ^collapsed ]
  collapsed: aBoolean [ collapsed := aBoolean. self layout. self invalidate ]
  toggle [ self collapsed: collapsed not. self emit: #toggled with: collapsed. self parent isNil ifFalse: [self parent layout]. ^true ]
  children [ ^collapsed ifTrue: [#()] ifFalse: [Array with: child] ]
  preferredHeight [ | p | collapsed ifTrue: [^1]. p := child preferredHeight. ^p isNil ifTrue: [nil] ifFalse: [p + 1] ]
  layout [ child bounds: (Rect x: 2 y: 1 width: (bounds width - 2 max: 0) height: (bounds height - 1 max: 0)) ]
  handleKey: ev [ | c | c := Key code: ev. (c = Key enter or: [c = 32]) ifTrue: [^self toggle]. ^false ]
  handleMouse: m [ (m isRelease and: [m y = 0]) ifTrue: [self toggle]. ^true ]
  drawOn: c [
    c fill: c bounds attr: self theme normal.
    c text: (collapsed ifTrue: ['▸ '] ifFalse: ['▾ ']) , title x: 0 y: 0 width: c width attr: self style attr + Attr bold.
    collapsed ifFalse: [child drawOn: (c sub: child bounds)]
  ]
]

"en-tête d'une application : titre centré, sous-titre à droite"
View subclass: Header [
  | title subtitle |
  title: aString [ title := aString ]
  subtitle: aString [ subtitle := aString ]
  preferredHeight [ ^1 ]
  drawOn: c [
    | a t x sx |
    a := self theme status.
    c fill: c bounds attr: a.
    t := title ifNil: [''].
    "sous-titre à droite ; titre centré, ou à gauche (tronqué) s'il le chevaucherait"
    sx := subtitle isNil ifTrue: [c width] ifFalse: [c width - (Utf8 columnsOf: subtitle) - 1 max: 0].
    x := (c width - (Utf8 columnsOf: t)) // 2 max: 0.
    x + (Utf8 columnsOf: t) >= sx ifTrue: [x := 1].
    c text: t x: x y: 0 width: (sx - x - 1 max: 0) attr: a + Attr bold.
    subtitle isNil ifFalse: [c text: subtitle x: sx y: 0 attr: a]
  ]
]

"pied de page : raccourcis de la fenêtre (keymap de la fenêtre, puis de son application) avec leurs
 libellés (à la Textual)"
View subclass: Footer [
  | max |
  max: n [ max := n ]
  preferredHeight [ ^1 ]
  entries [
    | w r add |
    r := OrderedCollection new.
    w := self enclosingWindow.
    w isNil ifTrue: [^r].
    add := [:km :owner | km isNil ifFalse: [
      km bindingsDo: [:seq :v | | a |
        a := (v isKindOf: Action) ifTrue: [v] ifFalse: [owner actionNamed: v].
        (a notNil and: [a hidden not]) ifTrue: [r add: seq printString -> a label]]]].
    w hasKeymap ifTrue: [add value: w keymap value: w].
    w application isNil ifFalse: [add value: w application keymap value: w application].
    ^r copyFrom: 1 to: (r size min: (max ifNil: [8]))
  ]
  drawOn: c [
    | a x |
    a := self theme status.
    c fill: c bounds attr: a.
    x := 1.
    self entries do: [:e |
      x := c text: e key x: x y: 0 attr: a + Attr bold.
      x := c text: ' ' , e value , '  ' x: x y: 0 attr: a]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Action Array Attr BadgeView Character Desktop Key LineInput Object OrderedCollection Rect String TextView Theme
  Utf8 View WriteStream"
