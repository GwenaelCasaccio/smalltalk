"Épique #504 (widgets et mises en page) : curseur à glisser (étape 3), liste déroulante modifiable et
 suggestions (étape 4), champ numérique (étape 5), sélecteurs de date et de couleur (étape 6) ;
 surimpression des fenêtres (Window>>openPopup:for:) ; st/kernel/92-wyinputs.st"
TestCase subclass: WidgetInputsTest [
  press: x [ ^MouseEvent button: 0 action: 0 x: x y: 0 ]
  drag: x [ ^MouseEvent button: 0 action: 2 x: x y: 0 ]
  line: aView width: w [ | s | s := Screen width: w height: 1. aView bounds: (Rect x: 0 y: 0 width: w height: 1). aView drawOnScreen: s. ^s lines first ]

  "--- Slider"
  slider [ | s | s := Slider min: 0 max: 50. s step: 5. s bounds: (Rect x: 0 y: 0 width: 11 height: 1). ^s ]
  testSliderKeysStepAndBound [
    | s log |
    s := self slider.
    log := OrderedCollection new.
    s on: #changed do: [:m | log add: m data].
    s handleKey: Key right; handleKey: Key right; handleKey: Key end; handleKey: Key right; handleKey: Key pageDown; handleKey: Key home; handleKey: Key left.
    (self expect: log asArray) to equal: #(5 10 50 45 0)
  ]
  "la valeur est ramenée au pas le plus proche, et bornée"
  testSliderRoundsToTheStep [
    | s |
    s := self slider.
    s value: 23. (self expect: s value) to equal: 25.
    s value: 22. (self expect: s value) to equal: 20.
    s value: 99. (self expect: s value) to equal: 50.
    s value: -3. (self expect: s value) to equal: 0
  ]
  testSliderFollowsThePointer [
    | s |
    s := self slider.
    s handleMouse: (self press: 10). (self expect: s value) to equal: 50.
    s handleMouse: (self drag: 2). (self expect: s value) to equal: 10.
    "glissé hors du composant (pointeur capturé par la fenêtre) : borné"
    s handleMouse: (self drag: -4). (self expect: s value) to equal: 0
  ]
  testSliderDrawing [
    | s |
    s := self slider.
    s value: 10.
    (self expect: (self line: s width: 11)) to equal: '━━●────────'
  ]
  "vertical : le haut est le maximum"
  testVerticalSlider [
    | s |
    s := Slider min: 0 max: 4.
    s vertical: true.
    s bounds: (Rect x: 0 y: 0 width: 1 height: 5).
    s handleMouse: (MouseEvent button: 0 action: 0 x: 0 y: 0).
    (self expect: s value) to equal: 4.
    s handleMouse: (MouseEvent button: 0 action: 0 x: 0 y: 3).
    (self expect: s value) to equal: 1.
    (self expect: s preferredWidth) to equal: 1
  ]
  testDisabledSliderDoesNotMove [
    | s |
    s := self slider.
    s disabled: true.
    s handleKey: Key right.
    s handleMouse: (self press: 10).
    (self expect: s value) to equal: 0
  ]
  "décoration de l'écran natif : position, état, orientation ; données d'une VM enfant vérifiées"
  testSliderDecoration [
    | scr s |
    scr := Screen width: 11 height: 1. scr collectDecorations.
    s := self slider.
    s value: 25.
    s drawOn: ((Canvas on: scr) sub: s bounds).
    (self expect: (scr decorations first at: 4)) to equal: #(500 #normal #horizontal).
    (self expect: (PixelLook isValid: #slider data: #(500 #normal #horizontal))) to beTrue.
    (self expect: (PixelLook isValid: #slider data: #(1001 #normal #horizontal))) to beFalse.
    (self expect: (PixelLook isValid: #slider data: #(5 #normal #diagonal))) to beFalse
  ]
  testSliderPaintsAndStatesDiffer [
    | paint |
    paint := [:d | | scr p |
      scr := Screen width: 16 height: 2. scr collectDecorations.
      (Canvas on: scr) fill: scr bounds attr: Attr plain.
      (Canvas on: scr) decorate: #slider rect: (Rect x: 1 y: 0 width: 10 height: 1) data: d.
      p := CellPainter theme: (MonolitheTheme settings: (UiSettings new variant: #platine; yourself)).
      p paint: scr.
      (p form copyRect: (p pixelsOf: (Rect x: 1 y: 0 width: 10 height: 1))) bits].
    (self expect: (paint value: #(0 #normal #horizontal)) = (paint value: #(1000 #normal #horizontal))) to beFalse.
    (self expect: (paint value: #(500 #normal #horizontal)) = (paint value: #(500 #focus #horizontal))) to beFalse
  ]

  "--- NumberInput"
  testNumberStepsFromTheMinimum [
    | n |
    n := NumberInput new.
    n min: -5 max: 10.
    n bounds: (Rect x: 0 y: 0 width: 10 height: 1).
    n handleKey: Key up; handleKey: Key up.
    (self expect: n value) to equal: -3.
    n handleKey: Key pageUp.
    (self expect: n value) to equal: 7.
    n handleKey: Key pageUp.
    (self expect: n value) to equal: 10
  ]
  testNumberValidation [
    | n |
    n := NumberInput new.
    n min: 0 max: 10.
    n text: '42'. (self expect: n error) to equal: 'au plus 10'.
    n text: '3x'. (self expect: n error) to equal: 'nombre attendu'.
    n text: ''. (self expect: n error) to beNil.
    n text: '7'. (self expect: n isValid) to beTrue
  ]
  "seuls les chiffres, le signe (et le point s'il y a des décimales) passent"
  testNumberFilter [
    | n |
    n := NumberInput new.
    n bounds: (Rect x: 0 y: 0 width: 10 height: 1).
    n handleKey: $1 value; handleKey: $a value; handleKey: $. value; handleKey: $2 value.
    (self expect: n text) to equal: '12'
  ]
  testNumberDecimals [
    | n |
    n := NumberInput new.
    n decimals: 2.
    (self expect: (n parse: '-3.25')) to equal: -13 / 4.
    (self expect: (n parse: '1.234')) to beNil.
    (self expect: (n format: 13 / 4)) to equal: '3.25'.
    (self expect: (n format: 3)) to equal: '3.00'.
    n step: 1 / 4.
    n value: 1.
    n handleKey: Key up.
    (self expect: n text) to equal: '1.25'
  ]
  testNumberButtons [
    | n |
    n := NumberInput new.
    n bounds: (Rect x: 0 y: 0 width: 10 height: 1).
    n value: 7.
    (self expect: (self line: n width: 10)) to equal: '7       −+'.
    n handleMouse: (self press: 9).
    (self expect: n value) to equal: 8.
    n handleMouse: (self press: 8).
    n handleMouse: (self press: 8).
    (self expect: n value) to equal: 6
  ]

  "--- ComboBox"
  combo [ | c | c := ComboBox options: #('Paris' 'Lyon' 'Marseille' 'Lille' 'Nantes'). c bounds: (Rect x: 0 y: 0 width: 15 height: 1). ^c ]
  "les options qui commencent par le texte, puis celles qui le contiennent, sans la casse"
  testComboFiltersWhileTyping [
    | c |
    c := self combo.
    c handleKey: $L value.
    (self expect: c isOpen) to beTrue.
    (self expect: c list items) to equal: #('Lyon' 'Lille' 'Marseille').
    c handleKey: $i value.
    (self expect: c list items) to equal: #('Lille').
    c handleKey: $x value.
    (self expect: c isOpen) to beFalse
  ]
  testComboPicksWithTheKeyboard [
    | c log |
    c := self combo.
    log := OrderedCollection new.
    c on: #selected do: [:m | log add: m data].
    c handleKey: $a value.
    (self expect: c list items) to equal: #('Paris' 'Marseille' 'Nantes').
    c handleKey: Key down; handleKey: Key down; handleKey: Key enter.
    (self expect: c text) to equal: 'Marseille'.
    (self expect: c isOpen) to beFalse.
    (self expect: log asArray) to equal: #('Marseille')
  ]
  "↓ ouvre toute la liste ; Échap la ferme sans rien changer"
  testComboDownOpensEscapeCloses [
    | c |
    c := self combo.
    c handleKey: Key down.
    (self expect: c list items size) to equal: 5.
    c handleKey: Key escape.
    (self expect: c isOpen) to beFalse.
    (self expect: c text) to equal: ''
  ]
  testComboRestricted [
    | c |
    c := self combo.
    c restricted: true.
    c text: 'Rome'. (self expect: c error) to equal: 'choix hors de la liste'.
    c text: 'Lyon'. (self expect: c error) to beNil
  ]
  "champ à suggestions : les propositions viennent d'un bloc, pas de ▾"
  testSuggestions [
    | c |
    c := Input suggestions: [:t | (1 to: 3) collect: [:i | t , i printString]].
    c bounds: (Rect x: 0 y: 0 width: 12 height: 1).
    c handleKey: $a value.
    (self expect: c list items) to equal: #('a1' 'a2' 'a3').
    (self expect: ((self line: c width: 12) includesSubstring: '▾')) to beFalse
  ]
  "un bloc de propositions qui échoue ne casse pas la frappe"
  testFailingSourceGivesNothing [
    | c |
    c := ComboBox new source: [:t | 1 / 0]; yourself.
    c bounds: (Rect x: 0 y: 0 width: 12 height: 1).
    c handleKey: $a value.
    (self expect: c isOpen) to beFalse.
    (self expect: c text) to equal: 'a'
  ]

  "--- surimpression dans une fenêtre"
  window [
    | d v |
    d := Desktop on: (Screen width: 50 height: 20).
    v := Vertical new.
    v add: (ComboBox options: #('Paris' 'Lyon' 'Lille')); add: (DatePicker date: (Date year: 2026 month: 12 day: 29)); add: (ColorPicker value: 196); add: (Button label: 'OK').
    ^d open: v title: 'Saisie'
  ]
  testPopupOpensBelowAndPicks [
    | w c |
    w := self window.
    c := w content children first.
    w focusView: c.
    w desktop handleEvent: Key down.
    (self expect: w popup) to beIdenticalTo: c list.
    (self expect: w popup bounds y) to equal: c bounds bottom.
    (self expect: w popup bounds width >= c bounds width) to beTrue.
    w desktop handleEvent: Key down; handleEvent: Key enter.
    (self expect: c text) to equal: 'Paris'.
    (self expect: w popup) to beNil
  ]
  "la surimpression est dessinée au-dessus du contenu"
  testPopupIsDrawnOverTheContent [
    | w c scr |
    w := self window.
    c := w content children first.
    w focusView: c.
    w desktop handleEvent: Key down.
    scr := Screen width: w bounds width height: w bounds height.
    w drawOn: ((Canvas on: scr) sub: (Rect x: 0 y: 0 width: w bounds width height: w bounds height)).
    (self expect: ((scr lines at: w popup bounds y + 2) includesSubstring: 'Paris')) to beTrue
  ]
  "un clic dans la liste choisit ; un appui ailleurs ferme"
  testPopupMouse [
    | w c p |
    w := self window.
    c := w content children first.
    w focusView: c.
    w desktop handleEvent: Key down.
    p := w popup.
    w handleMouse: (MouseEvent button: 0 action: 0 x: p bounds x + 2 y: p bounds y + 2).
    w handleMouse: (MouseEvent button: 0 action: 1 x: p bounds x + 2 y: p bounds y + 2).
    (self expect: c text) to equal: 'Lyon'.
    w desktop handleEvent: Key down.
    (self expect: w popup) to beIdenticalTo: c list.
    w handleMouse: (MouseEvent button: 0 action: 0 x: 3 y: w bounds height - 2).
    (self expect: w popup) to beNil.
    (self expect: c isOpen) to beFalse
  ]
  "le focus qui part ferme la surimpression"
  testFocusLeavingClosesThePopup [
    | w c |
    w := self window.
    c := w content children first.
    w focusView: c.
    w desktop handleEvent: Key down.
    w desktop handleEvent: Key tab.
    (self expect: w popup) to beNil.
    (self expect: c isOpen) to beFalse
  ]

  "--- DatePicker"
  testDateParseAndFormat [
    | d |
    d := DatePicker new.
    (self expect: (d parse: '2026-02-28')) to equal: (Date year: 2026 month: 2 day: 28).
    (self expect: (d parse: '2026-02-30')) to beNil.
    (self expect: (d parse: '2026-13-01')) to beNil.
    (self expect: (d parse: '26-1-1')) to beNil.
    d date: (Date year: 2026 month: 3 day: 4).
    (self expect: d text) to equal: '2026-03-04'.
    d text: '2026-3-4'.
    (self expect: d error) to equal: 'date attendue (AAAA-MM-JJ)'
  ]
  testDateCalendarPicks [
    | w d log |
    w := self window.
    d := w content children at: 2.
    log := OrderedCollection new.
    d on: #selected do: [:m | log add: m data].
    w focusView: d.
    w desktop handleEvent: Key down.
    (self expect: w popup class) to beIdenticalTo: PopupCalendar.
    w desktop handleEvent: Key right; handleEvent: Key down; handleEvent: Key enter.
    (self expect: d date) to equal: (Date year: 2027 month: 1 day: 6).
    (self expect: log asArray) to equal: {Date year: 2027 month: 1 day: 6}.
    (self expect: w popup) to beNil
  ]

  "--- ColorPicker"
  testColorHex [
    (self expect: (ColorPicker hexOf: 196)) to equal: '#ff0000'.
    (self expect: (ColorPicker hexOf: 244)) to equal: '#808080'.
    (self expect: (ColorPicker parseHex: '#3366cc')) to equal: 16r3366CC.
    (self expect: (ColorPicker parseHex: '#33z6cc')) to beNil.
    (self expect: (ColorPicker nearestIndexOf: 16r3366CC)) to equal: 62
  ]
  testColorPaletteKeys [
    | w p |
    w := self window.
    p := w content children at: 3.
    w focusView: p.
    w desktop handleEvent: Key enter.
    (self expect: w popup class) to beIdenticalTo: ColorPalette.
    w desktop handleEvent: Key right; handleEvent: Key down; handleEvent: Key enter.
    (self expect: p value) to equal: 213.
    (self expect: w popup) to beNil
  ]
  "# puis six chiffres hexadécimaux : la couleur la plus proche"
  testColorTypedHex [
    | w p |
    w := self window.
    p := w content children at: 3.
    w focusView: p.
    w desktop handleEvent: Key enter.
    '#3366cc' do: [:ch | w desktop handleEvent: ch value].
    w desktop handleEvent: Key enter.
    (self expect: p value) to equal: 62.
    (self expect: p hex) to equal: '#5f5fd7'
  ]
]
