"Épique #504 (widgets et mises en page) : barre d'outils (étape 7), fil d'Ariane, pagination,
 accordéon, assistant (étape 11), pastille et lien (étape 12) ; st/kernel/92-wynav.st,
 93-dialogswizard.st"
TestCase subclass: WidgetNavTest [
  line: aView width: w [ | s | s := Screen width: w height: 1. aView bounds: (Rect x: 0 y: 0 width: w height: 1). aView drawOnScreen: s. ^s lines first ]
  click: aView x: x [
    aView handleMouse: (MouseEvent button: 0 action: 0 x: x y: 0).
    aView handleMouse: (MouseEvent button: 0 action: 1 x: x y: 0)
  ]

  "--- Toolbar"
  toolbar: log [
    | tb |
    tb := Toolbar new.
    tb add: 'Ouvrir' icon: #folder do: [log add: #ouvrir].
    tb add: 'Enregistrer' do: [log add: #enregistrer].
    tb addSeparator.
    (tb addToggle: 'Gras' do: [:on | log add: on]) tooltip: 'Texte en gras'.
    tb add: 'Imprimer' do: [log add: #imprimer].
    ^tb
  ]
  testToolbarDrawing [
    | tb |
    tb := self toolbar: OrderedCollection new.
    (self expect: (self line: tb width: 50)) to equal: ' Ouvrir   Enregistrer  │  Gras   Imprimer'
  ]
  "← → passent les séparateurs ; Entrée presse ; une bascule reçoit son état"
  testToolbarKeyboard [
    | log tb |
    log := OrderedCollection new.
    tb := self toolbar: log.
    tb bounds: (Rect x: 0 y: 0 width: 50 height: 1).
    tb focused: true.
    tb handleKey: Key right; handleKey: Key right; handleKey: Key enter; handleKey: Key enter.
    tb handleKey: Key right; handleKey: Key enter.
    tb handleKey: Key right; handleKey: Key enter.
    (self expect: log asArray) to equal: #(true false #imprimer #ouvrir)
  ]
  testToolbarMouseAndPressedMessage [
    | log tb msgs |
    log := OrderedCollection new.
    msgs := OrderedCollection new.
    tb := self toolbar: log.
    tb on: #pressed do: [:m | msgs add: m data label].
    tb bounds: (Rect x: 0 y: 0 width: 50 height: 1).
    self click: tb x: 12.
    (self expect: log asArray) to equal: #(#enregistrer).
    (self expect: msgs asArray) to equal: #('Enregistrer')
  ]
  "ce qui ne tient pas passe dans le menu »"
  testToolbarOverflow [
    | tb |
    tb := self toolbar: OrderedCollection new.
    (self expect: (self line: tb width: 25)) to equal: ' Ouvrir   Enregistrer  »'.
    (self expect: (tb overflowItems collect: [:i | i label]) asArray) to equal: #('Gras' 'Imprimer')
  ]
  testToolbarTooltipOfTheHoveredItem [
    | tb |
    tb := self toolbar: OrderedCollection new.
    tb bounds: (Rect x: 0 y: 0 width: 50 height: 1).
    tb hoverX: 28 y: 0.
    (self expect: tb tip) to equal: 'Texte en gras'.
    tb hoverX: 2 y: 0.
    (self expect: tb tip) to equal: 'Ouvrir'
  ]
  "une Action d'application : libellé, actif, coché"
  testToolbarAction [
    | tb a on item |
    on := false.
    a := Action name: #gras label: 'Gras' do: [on := on not].
    a checked: [:t | on].
    a enabled: [:t | true].
    tb := Toolbar new.
    item := tb addAction: a target: nil.
    tb bounds: (Rect x: 0 y: 0 width: 20 height: 1).
    (self expect: item isToggle) to beTrue.
    self click: tb x: 1.
    (self expect: on) to beTrue.
    (self expect: item isOn) to beTrue.
    a enabled: [:t | false].
    self click: tb x: 1.
    (self expect: on) to beTrue
  ]
  "décoration native : libellé, icône, état, enfoncé ; données vérifiées"
  testToolbarDecoration [
    | tb scr |
    tb := self toolbar: OrderedCollection new.
    tb bounds: (Rect x: 0 y: 0 width: 50 height: 1).
    scr := Screen width: 50 height: 1. scr collectDecorations.
    tb drawOn: ((Canvas on: scr) sub: tb bounds).
    (self expect: (scr decorations first at: 4)) to equal: #('Ouvrir' #folder #normal false).
    (self expect: (PixelLook isValid: #toolbutton data: #('Ouvrir' #folder #normal false))) to beTrue.
    (self expect: (PixelLook isValid: #toolbutton data: #('Ouvrir' #inconnue #normal false))) to beFalse
  ]

  "--- Breadcrumb"
  testBreadcrumb [
    | b log |
    b := Breadcrumb path: #('Smalltalk' 'Collections' 'Array').
    (self expect: (self line: b width: 40)) to equal: 'Smalltalk › Collections › Array'.
    (self expect: (self line: b width: 20)) to equal: '… › Array'.
    log := OrderedCollection new.
    b onSelect: [:i :seg | log add: seg].
    b handleKey: Key left; handleKey: Key enter.
    (self expect: log asArray) to equal: #('Collections').
    b bounds: (Rect x: 0 y: 0 width: 40 height: 1).
    self click: b x: 2.
    (self expect: log last) to equal: 'Smalltalk'
  ]

  "--- Pagination"
  testPagination [
    | p log |
    p := Pagination total: 200 pageSize: 10.
    log := OrderedCollection new.
    p on: #changed do: [:m | log add: m data].
    p page: 5.
    (self expect: (self line: p width: 30)) to equal: '‹ 1 … 4 [5] 6 … 20 ›'.
    (self expect: (p rangeFor: 10 total: 200) asArray) to equal: (41 to: 50) asArray.
    p handleKey: Key end; handleKey: Key right; handleKey: Key home; handleKey: Key left.
    (self expect: log asArray) to equal: #(5 20 1).
    self click: p x: 0.
    (self expect: p page) to equal: 1.
    (self expect: (Pagination total: 0 pageSize: 10) pages) to equal: 1
  ]
  testPaginationClickOnANumber [
    | p |
    p := Pagination pages: 3.
    p bounds: (Rect x: 0 y: 0 width: 20 height: 1).
    self click: p x: 6.
    (self expect: p page) to equal: 2.
    self click: p x: 8.
    (self expect: p page) to equal: 3
  ]

  "--- Accordion"
  testAccordionOpensOneAtATime [
    | a |
    a := Accordion new.
    a add: 'Un' child: (Label text: 'a'); add: 'Deux' child: (Label text: 'b'); add: 'Trois' child: (Label text: 'c').
    a bounds: (Rect x: 0 y: 0 width: 20 height: 10).
    (self expect: (a sections collect: [:s | s isCollapsed]) asArray) to equal: #(false true true).
    (self expect: a sections first bounds height) to equal: 8.
    (a sections at: 2) toggle.
    (self expect: (a sections collect: [:s | s isCollapsed]) asArray) to equal: #(true false true).
    (self expect: (a sections at: 2) bounds) to equal: (Rect x: 0 y: 1 width: 20 height: 8)
  ]
  testAccordionMultiple [
    | a |
    a := Accordion new.
    a multiple: true.
    a add: 'Un' child: (Label text: 'a'); add: 'Deux' child: (Label text: 'b').
    a bounds: (Rect x: 0 y: 0 width: 20 height: 10).
    a sections last toggle.
    (self expect: (a sections collect: [:s | s isCollapsed]) asArray) to equal: #(false false)
  ]

  "--- BadgeView, Link"
  testBadges [
    | b t |
    (self expect: (self line: (BadgeView text: 12) width: 6)) to equal: ' 12'.
    b := Button label: 'Messages'.
    b badge: 3.
    (self expect: (self line: b width: 16)) to equal: '   Messages 3'.
    (self expect: b preferredWidth) to equal: 14.
    t := Tabs titles: #('Un' 'Deux').
    t badge: 5 at: 2.
    (self expect: (self line: t width: 20)) to equal: ' Un   Deux 5'.
    t badge: nil at: 2.
    (self expect: (self line: t width: 20)) to equal: ' Un   Deux'
  ]
  testLinkWidget [
    | l log |
    log := OrderedCollection new.
    l := LinkButton label: 'Ouvrir la doc' do: [log add: #doc].
    (self expect: l preferredWidth) to equal: 13.
    (self expect: (self line: l width: 13)) to equal: 'Ouvrir la doc'.
    l handleKey: Key enter.
    self click: l x: 2.
    (self expect: log size) to equal: 2
  ]
  "liens du texte riche : clic, ou Tab puis Entrée ; soulignés"
  testRichLabelLinks [
    | rl log s |
    log := OrderedCollection new.
    rl := RichLabel markup: 'voir [link:doc]la doc[/link] ou [link:aide]l''aide[/link]'.
    (self expect: rl canFocus) to beFalse.
    rl onLink: [:n | log add: n].
    (self expect: rl canFocus) to beTrue.
    rl bounds: (Rect x: 0 y: 0 width: 30 height: 1).
    (self expect: (rl links collect: [:l | l first]) asArray) to equal: #('doc' 'aide').
    rl handleMouse: (MouseEvent button: 0 action: 1 x: 6 y: 0).
    rl handleKey: Key tab; handleKey: Key tab; handleKey: Key enter.
    "après le dernier lien, Tab sort (change de focus)"
    (self expect: (rl handleKey: Key tab)) to beFalse.
    (self expect: log asArray) to equal: #('doc' 'aide').
    s := Screen width: 30 height: 1.
    rl drawOnScreen: s.
    (self expect: ((s attrAtX: 5 y: 0) bitAnd: Attr underline) ~= 0) to beTrue
  ]

  "--- Wizard"
  wizard: log [
    | wz |
    wz := Wizard title: 'Projet'.
    wz addPage: (Label text: 'page 1') title: 'Nom' validate: [:pg | log isEmpty ifTrue: ['un nom'] ifFalse: [nil]].
    wz addPage: (Label text: 'page 2') title: 'Options'.
    wz finish: [#fini].
    ^wz
  ]
  testWizardValidatesAndFinishes [
    | log wz w |
    log := OrderedCollection new.
    wz := self wizard: log.
    w := (Desktop on: (Screen width: 80 height: 24)) open: (Label text: 'x') title: 'W'.
    w openDialog: wz then: [:r | log add: r].
    (self expect: wz title) to equal: 'Projet — 1/2 : Nom'.
    wz forward.
    (self expect: wz errorText) to equal: 'un nom'.
    (self expect: wz index) to equal: 1.
    log add: #ok.
    wz forward.
    (self expect: wz title) to equal: 'Projet — 2/2 : Options'.
    (self expect: (wz buttons collect: [:b | b label]) asArray) to equal: #('Précédent' 'Terminer' 'Annuler').
    wz back.
    (self expect: wz index) to equal: 1.
    (self expect: wz buttons first disabled) to beTrue.
    wz forward; forward.
    (self expect: log asArray) to equal: #(#ok #fini).
    (self expect: wz isDone) to beTrue
  ]
  "Entrée presse Suivant ; Échap annule (résultat nil, bloc non appelé)"
  testWizardKeys [
    | log wz w |
    log := OrderedCollection new.
    wz := self wizard: log.
    log add: #ok.
    w := (Desktop on: (Screen width: 80 height: 24)) open: (Label text: 'x') title: 'W'.
    w openDialog: wz then: [:r | log add: r].
    wz handleKey: Key enter.
    (self expect: wz index) to equal: 2.
    wz handleKey: Key escape.
    (self expect: wz isDone) to beTrue.
    (self expect: wz answer) to beNil.
    (self expect: log asArray) to equal: #(#ok)
  ]
]
