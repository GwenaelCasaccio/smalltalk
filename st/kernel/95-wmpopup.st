"Popups of the window manager (epic #560, step 5; docs/wm.md): the window switcher of Alt-Tab and the
 window menu of a right click on a title. Both are override-redirect windows painted by the desktop's
 own PixelLook #menu decoration into a Form, sent with PutImage, and held with a keyboard grab (and a
 pointer grab for the menu) that is always given back: on a choice, Escape, a click elsewhere, when the
 client goes, on any error.

 Switcher: Alt-Tab grabs the keyboard and shows the shown windows by most recent focus; each Tab moves
 the choice (Shift-Tab back), letting go of Alt raises and focuses it, Escape keeps the focus where it
 was. Without the keyboard grab (another client holds it) Alt-Tab switches at once.
 Window menu: entries chosen by the first letter of their label (labels never share an initial),
 Up/Down and Return, or the pointer."

"One popup: its kind, its rows and what each row stands for, its window and Form"
Object subclass: WmPopup [
  | kind client labels targets selected window form x y width height |
  WmPopup class >> switcher: clients labels: aList selected: i [ ^self basicNew setKind: #switcher client: nil labels: aList targets: clients selected: i ]
  WmPopup class >> menuFor: c labels: aList actions: selectors [ ^self basicNew setKind: #menu client: c labels: aList targets: selectors selected: 0 ]
  setKind: k client: c labels: aList targets: t selected: i [ kind := k. client := c. labels := aList asArray. targets := t asArray. selected := i ]
  kind [ ^kind ]
  isSwitcher [ ^kind == #switcher ]
  isMenu [ ^kind == #menu ]
  "the client of a window menu (nil for the switcher)"
  client [ ^client ]
  labels [ ^labels ]
  "the clients of the switcher, the action selectors of the menu"
  targets [ ^targets ]
  "the chosen row (0: none)"
  selected [ ^selected ]
  selected: i [ selected := i ]
  "the target of the chosen row (nil: none)"
  choice [ ^(selected between: 1 and: targets size) ifTrue: [targets at: selected] ifFalse: [nil] ]
  "a step through the rows, wrapping"
  advance: step [ targets isEmpty ifFalse: [selected := selected - 1 + step \\ targets size + 1] ]
  "does it show this client (the switcher lists clients, a menu acts on one)"
  refersTo: c [ ^client == c or: [kind == #switcher and: [targets includes: c]] ]
  window [ ^window ]
  window: anId [ window := anId ]
  form [ ^form ]
  x [ ^x ]
  y [ ^y ]
  width [ ^width ]
  height [ ^height ]
  x: ax y: ay width: w height: h [ x := ax. y := ay. width := w. height := h ]
  "the row at a point of the popup (0: none)"
  rowAtY: py pitch: ch [
    | i |
    (py < 0 or: [ch < 1]) ifTrue: [^0].
    i := py // ch + 1.
    ^(i between: 1 and: labels size) ifTrue: [i] ifFalse: [0]
  ]
  containsX: px y: py [ ^px >= 0 and: [py >= 0 and: [px < width and: [py < height]]] ]
  "the label without its check mark: its first letter chooses the row"
  WmPopup class >> plainLabel: aLabel [
    ((aLabel startsWith: '✓ ') or: [aLabel startsWith: '  ']) ifTrue: [^(aLabel copyFrom: 3 to: aLabel size) trimSeparators].
    ^aLabel trimSeparators
  ]
  rowOfLetter: aCharacter [
    labels doWithIndex: [:l :i | | p | p := WmPopup plainLabel: l.
      (p notEmpty and: [p first asLowercase = aCharacter asLowercase]) ifTrue: [^i]].
    ^0
  ]
  "paint every row with PixelLook #menu (the GEM drop-down of the desktop)"
  paintWith: aStyle [
    | rows |
    rows := ((1 to: labels size) collect: [:i | {labels at: i. #item. i = selected}]) asArray.
    form := aStyle look imageOf: #menu width: width height: height data: {rows. false. false. #bar. nil} paper: aStyle desk.
    ^form bounds
  ]
  printOn: aStream [ aStream nextPutAll: 'WmPopup('; print: kind; space; print: selected; nextPut: $) ]
]

WindowManager extend [
  "the popup shown (switcher or window menu; nil: none)"
  popup [ ^popup ]
  "the entries of the window menu of c: {label. action}; the action is sent with the client"
  menuEntriesFor: c [
    ^{{'Move (Alt-F7)'. #keyboardMove:}.
      {'Resize (Alt-F8)'. #keyboardResize:}.
      {'Hide (Alt-F9)'. #iconify:}.
      {'Zoom (Alt-F10)'. #zoom:}.
      {(c layer == #above ifTrue: ['✓ '] ifFalse: ['  ']) , 'Always on top'. #toggleAbove:}.
      {(c layer == #below ifTrue: ['✓ '] ifFalse: ['  ']) , 'Below others'. #toggleBelow:}.
      {'Close (Alt-F4)'. #close:}}
  ]
  toggleAbove: c [ self setLayer: (c layer == #above ifTrue: [#normal] ifFalse: [#above]) of: c ]
  toggleBelow: c [ self setLayer: (c layer == #below ifTrue: [#normal] ifFalse: [#below]) of: c ]
  "row height and width of a popup with these labels"
  popupPitch [ ^style titleHeight ]
  popupWidthFor: labels [
    | f w |
    f := style theme font: #system.
    w := labels inject: 0 into: [:m :l | m max: (f widthOf: (style cutTitle: l))].
    ^(w + 100 max: 160) min: (screen width - 16 max: 40)
  ]
  popupHeightFor: labels [ ^labels size * self popupPitch + 4 ]
  "--- the window menu"
  "on a right click on the title, or Alt-Space: under the pointer, kept on the screen"
  openMenuFor: c event: ev [ ^self openMenuFor: c atX: (ev at: #rootX) + 1 y: (ev at: #rootY) + 1 ]
  openMenuFor: c atX: px y: py [
    | entries p status |
    self closePopup.
    entries := self menuEntriesFor: c.
    p := WmPopup menuFor: c labels: (entries collect: [:e | e first]) actions: (entries collect: [:e | e at: 2]).
    (self createPopup: p atX: px y: py) ifFalse: [^nil].
    status := (conn grabPointerAsync: p window ownerEvents: false
      mask: (X11Values eventMask: #(#buttonPress #buttonRelease #pointerMotion)) cursor: (self cursor: #arrow) time: 0) value.
    status = 0 ifFalse: [self closePopup. ^nil].
    ^p
  ]
  menuFocused [ focused isNil ifFalse: [self openMenuFor: focused atX: focused x + 4 y: focused y + style titleHeight] ]
  "--- the switcher"
  "the windows Alt-Tab goes through: by most recent focus, then the others from the top of the stack"
  switchList [
    | shown list |
    shown := self focusableClients.
    list := OrderedCollection new.
    focusOrder do: [:c | (shown includes: c) ifTrue: [list add: c]].
    shown reverseDo: [:c | (list includes: c) ifFalse: [list add: c]].
    ^list asArray
  ]
  cycle: step [
    | list p i |
    (popup notNil and: [popup isSwitcher]) ifTrue: [popup advance: step. ^self repaintPopup].
    popup notNil ifTrue: [^self].
    list := self switchList.
    list size < 2 ifTrue: [^self].
    i := step > 0 ifTrue: [2] ifFalse: [list size].
    p := WmPopup switcher: list labels: (list collect: [:c | c title isEmpty ifTrue: ['(untitled)'] ifFalse: [c title]]) selected: i.
    "no keyboard grab (another client holds the keyboard): switch at once"
    (self createPopup: p atX: nil y: nil) ifFalse: [^self switchTo: (list at: i)]
  ]
  switchTo: c [
    (clients includesKey: c window) ifFalse: [^self].
    c isIconic ifTrue: [^self deiconify: c].
    self raise: c.
    self focus: c
  ]
  "--- showing and closing"
  "the popup's window at (px, py), or centred when px is nil; false when it cannot be shown"
  createPopup: p atX: px y: py [
    | w h ax ay |
    w := self popupWidthFor: p labels. h := self popupHeightFor: p labels.
    ax := px isNil ifTrue: [screen width - w // 2] ifFalse: [(px min: screen width - w) max: 0].
    ay := py isNil ifTrue: [screen height - h // 2] ifFalse: [(py min: screen height - h) max: 0].
    p x: ax y: ay width: w height: h.
    "the switcher needs the keyboard (to see Alt let go); the menu takes it when it can"
    ((conn grabKeyboardAsync: root ownerEvents: false time: 0) value = 0 or: [p isMenu]) ifFalse: [^false].
    p window: (conn createWindowIn: root x: ax y: ay width: w height: h border: 0
      attributes: {#backgroundPixel -> style desk. #overrideRedirect -> 1. #eventMask -> (X11Values eventMask: #(#exposure))}).
    popup := p.
    p paintWith: style.
    conn mapWindow: p window.
    conn raise: p window.
    self showPopup: p.
    ^true
  ]
  showPopup: p [ conn putForm: p form rect: p form bounds gc: gc on: p window x: 0 y: 0 ]
  repaintPopup [ popup isNil ifFalse: [popup paintWith: style. self showPopup: popup] ]
  "the popup goes, with its grabs"
  closePopup [
    | p |
    popup isNil ifTrue: [^self].
    p := popup. popup := nil.
    [p isMenu ifTrue: [conn ungrabPointer: 0].
     conn ungrabKeyboard: 0.
     p window isNil ifFalse: [conn destroyWindow: p window. conn freeId: p window]] on: X11Error do: [:e | e return: nil]
  ]
  "--- popup events"
  popupKey: ks state: mods [
    ks = 16rFF1B ifTrue: [^self closePopup].
    popup isSwitcher ifTrue: [
      (ks = 16rFF09 or: [ks = 16rFE20]) ifTrue: [popup advance: (((mods bitAnd: 1) ~= 0 or: [ks = 16rFE20]) ifTrue: [-1] ifFalse: [1]). ^self repaintPopup].
      ^self].
    (ks = 16rFF52 or: [ks = 16rFF54]) ifTrue: [
      popup selected = 0 ifTrue: [popup selected: (ks = 16rFF52 ifTrue: [0] ifFalse: [popup labels size])].
      popup advance: (ks = 16rFF52 ifTrue: [-1] ifFalse: [1]). ^self repaintPopup].
    ks = 16rFF0D ifTrue: [^self choosePopupRow: popup selected].
    (ks between: 32 and: 126) ifTrue: [^self choosePopupRow: (popup rowOfLetter: (Character value: ks))]
  ]
  "letting go of Alt ends the switcher on its choice"
  keyRelease: ev [
    | ks |
    (popup notNil and: [popup isSwitcher]) ifFalse: [^self].
    ks := conn keysymOf: (ev at: #detail).
    (ks = 16rFFE9 or: [ks = 16rFFEA]) ifFalse: [^self].
    self choosePopupRow: popup selected
  ]
  choosePopupRow: i [
    | p c target |
    (i between: 1 and: popup targets size) ifFalse: [^self].
    p := popup.
    p selected: i.
    target := p choice.
    self closePopup.
    p isSwitcher ifTrue: [^self switchTo: target].
    c := p client.
    (clients includesKey: c window) ifFalse: [^self].
    self perform: target with: c
  ]
  "pointer in the menu: the row under it is chosen; a press elsewhere closes the menu"
  popupMotion: ev [
    | i |
    (popup isMenu and: [(ev at: #event) = popup window]) ifFalse: [^self].
    i := (popup containsX: (ev at: #eventX) y: (ev at: #eventY))
      ifTrue: [popup rowAtY: (ev at: #eventY) pitch: self popupPitch] ifFalse: [0].
    i = popup selected ifFalse: [popup selected: i. self repaintPopup]
  ]
  popupPress: ev [
    (popup isMenu and: [(ev at: #event) = popup window and: [popup containsX: (ev at: #eventX) y: (ev at: #eventY)]])
      ifFalse: [^self closePopup]
  ]
  popupRelease: ev [
    | i |
    (popup isMenu and: [(ev at: #event) = popup window and: [popup containsX: (ev at: #eventX) y: (ev at: #eventY)]]) ifFalse: [^self].
    i := popup rowAtY: (ev at: #eventY) pitch: self popupPitch.
    i > 0 ifTrue: [self choosePopupRow: i]
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Character Object OrderedCollection WindowManager X11Error X11Values"
