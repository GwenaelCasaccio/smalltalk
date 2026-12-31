"The Smalltalk desktop as the panel of the X session (epic #560, step 7; docs/wm.md). The desktop
 runs as an X client (X11Display, 95-wmdisplay.st) in a desktop window that covers the screen; its
 menu bar and Dock are reserved by a strut, so the window manager keeps frames off them. X11Panel
 is an EWMH pager on its own connection: it follows _NET_CLIENT_LIST and _NET_ACTIVE_WINDOW on the
 root and the name and state of each listed window, and gives the desktop its Dock tiles (running,
 active, minimized, attention badge) and the entries of its Window menu. It acts only by the
 messages any pager sends (_NET_ACTIVE_WINDOW from a pager, WM_CHANGE_STATE, _NET_CLOSE_WINDOW), so
 it works with any EWMH window manager, ours or another.

   st --gui=x11                    Desktop openX11: the desktop on $DISPLAY, as the panel
   Desktop openX11: ':1' panel: false    in an ordinary window"

"A window listed by the panel"
Object subclass: X11PanelEntry [
  | window title hidden urgent skip desk |
  X11PanelEntry class >> window: w [ ^self basicNew setWindow: w ]
  setWindow: w [ window := w. title := ''. hidden := false. urgent := false. skip := false ]
  window [ ^window ]
  title [ ^title ]
  title: t [ title := t ]
  isHidden [ ^hidden ]
  hidden: b [ hidden := b ]
  isUrgent [ ^urgent ]
  urgent: b [ urgent := b ]
  "_NET_WM_STATE_SKIP_TASKBAR: not in the Dock nor the menu"
  isSkipped [ ^skip ]
  skip: b [ skip := b ]
  "its workspace (_NET_WM_DESKTOP; nil: unknown, 16rFFFFFFFF: all)"
  desk [ ^desk ]
  desk: n [ desk := n ]
  printOn: aStream [ aStream nextPutAll: 'X11PanelEntry('; print: window; space; print: title; nextPut: $) ]
]

Object subclass: X11Panel [
  | conn root own desktop entries active atoms closed desks current |
  "at most this many windows listed (a longer _NET_CLIENT_LIST is cut)"
  X11Panel class >> maxWindows [ ^256 ]
  X11Panel class >> maxTitleBytes [ ^400 ]
  "a panel on its own connection for aDesktop (nil in tests), ignoring the desktop's own window"
  X11Panel class >> on: aConnection desktop: aDesktop own: aWindow [ ^self basicNew setConnection: aConnection desktop: aDesktop own: aWindow ]
  setConnection: c desktop: d own: w [
    conn := c. root := c root. desktop := d. own := w. entries := #(). active := 0. closed := false. desks := 1. current := 0.
    atoms := Dictionary new
  ]
  connection [ ^conn ]
  entries [ ^entries ]
  active [ ^active ]
  atom: aName [ ^atoms at: aName ifAbsentPut: [conn internAtom: aName] ]
  "follow the root, read the list once, then the events in a process of its own"
  start [ self attach. [self loop] fork ]
  attach [
    conn changeWindow: root attributes: {#eventMask -> (X11Values eventMask: #(#propertyChange))}.
    self refresh
  ]
  "the events already received (tests: no process of its own)"
  processEvents [
    | ev |
    [(ev := conn pollEvent) notNil] whileTrue: [[self event: ev] on: X11Error do: [:e | e return: nil]]
  ]
  stop [ closed := true. conn close ]
  loop [
    | ev |
    [closed not and: [conn isClosed not]] whileTrue: [
      ev := [conn nextEventTimeoutMs: 1000] on: X11Error do: [:e | e return: nil].
      ev isNil ifFalse: [[self event: ev] on: X11Error do: [:e | e return: nil]]]
  ]
  event: ev [
    | a |
    ev type == #PropertyNotify ifFalse: [^self].
    a := ev atom.
    ev window = root ifTrue: [
      (#('_NET_CLIENT_LIST' '_NET_ACTIVE_WINDOW' '_NET_CURRENT_DESKTOP' '_NET_NUMBER_OF_DESKTOPS') anySatisfy: [:n | a = (self atom: n)]) ifTrue: [self refresh].
      ^self].
    (a = 39 or: [a = 35 or: [#('_NET_WM_NAME' '_NET_WM_VISIBLE_NAME' '_NET_WM_STATE' '_NET_WM_DESKTOP') anySatisfy: [:n | a = (self atom: n)]]]) ifFalse: [^self].
    (entries detect: [:e | e window = ev window] ifNone: [nil]) ifNotNil: [:e | self read: e. self changed]
  ]
  "the list from _NET_CLIENT_LIST (bounded), entries kept for the windows still there"
  refresh [
    | ws act old new |
    ws := (conn getProperty: root atom: (self atom: '_NET_CLIENT_LIST') type: 33 maxBytes: self class maxWindows * 4) cardinals.
    act := (conn getProperty: root atom: (self atom: '_NET_ACTIVE_WINDOW') type: 33 maxBytes: 4) cardinals.
    active := act isEmpty ifTrue: [0] ifFalse: [act first].
    act := (conn getProperty: root atom: (self atom: '_NET_NUMBER_OF_DESKTOPS') type: 6 maxBytes: 4) cardinals.
    desks := act isEmpty ifTrue: [1] ifFalse: [(act first max: 1) min: 16].
    act := (conn getProperty: root atom: (self atom: '_NET_CURRENT_DESKTOP') type: 6 maxBytes: 4) cardinals.
    current := act isEmpty ifTrue: [0] ifFalse: [act first].
    old := entries.
    new := OrderedCollection new.
    ws do: [:w | (w ~= own and: [(new anySatisfy: [:e | e window = w]) not]) ifTrue: [
      new add: ((old detect: [:e | e window = w] ifNone: [nil]) ifNil: [ | e |
        e := X11PanelEntry window: w.
        [conn changeWindow: w attributes: {#eventMask -> (X11Values eventMask: #(#propertyChange))}.
         self read: e] on: X11Error do: [:x | x return: nil].
        e])]].
    entries := new asArray.
    self changed
  ]
  "name (the visible name first) and states of a window; a window gone keeps what was read"
  read: e [
    | vis net name st hints ty dk t states types d |
    vis := conn getPropertyAsync: e window atom: (self atom: '_NET_WM_VISIBLE_NAME') type: (self atom: 'UTF8_STRING') maxBytes: self class maxTitleBytes.
    net := conn getPropertyAsync: e window atom: (self atom: '_NET_WM_NAME') type: (self atom: 'UTF8_STRING') maxBytes: self class maxTitleBytes.
    name := conn getPropertyAsync: e window atom: 39 type: 0 maxBytes: self class maxTitleBytes.
    st := conn getPropertyAsync: e window atom: (self atom: '_NET_WM_STATE') type: 4 maxBytes: 128.
    hints := conn getPropertyAsync: e window atom: 35 type: 35 maxBytes: 36.
    ty := conn getPropertyAsync: e window atom: (self atom: '_NET_WM_WINDOW_TYPE') type: 4 maxBytes: 64.
    dk := conn getPropertyAsync: e window atom: (self atom: '_NET_WM_DESKTOP') type: 6 maxBytes: 4.
    t := [vis value strings] on: X11Error do: [:x | x return: #()].
    t := t isEmpty ifTrue: [''] ifFalse: [t first].
    t isEmpty ifTrue: [t := [ | v | v := net value strings. v isEmpty ifTrue: [''] ifFalse: [v first]] on: X11Error do: [:x | x return: '']].
    t isEmpty ifTrue: [t := [ | v | v := name value. v isNone ifTrue: [''] ifFalse: [v textWithUtf8: (self atom: 'UTF8_STRING')]] on: X11Error do: [:x | x return: '']].
    e title: (t copyFrom: 1 to: (t size min: self class maxTitleBytes)).
    states := [st value cardinals] on: X11Error do: [:x | x return: #()].
    e hidden: (states includes: (self atom: '_NET_WM_STATE_HIDDEN')).
    types := [ty value cardinals] on: X11Error do: [:x | x return: #()].
    d := [dk value cardinals] on: X11Error do: [:x | x return: #()].
    e desk: (d isEmpty ifTrue: [nil] ifFalse: [d first]).
    "docks and desktop windows (the desktop itself) are not listed"
    e skip: ((states includes: (self atom: '_NET_WM_STATE_SKIP_TASKBAR'))
      or: [#('_NET_WM_WINDOW_TYPE_DOCK' '_NET_WM_WINDOW_TYPE_DESKTOP') anySatisfy: [:n | types includes: (self atom: n)]]).
    e urgent: ((states includes: (self atom: '_NET_WM_STATE_DEMANDS_ATTENTION'))
      or: [[ | h | h := hints value cardinals. h notEmpty and: [(h first bitAnd: 256) ~= 0]] on: X11Error do: [:x | x return: false]])
  ]
  "the desktop repaints its Dock and menu bar"
  changed [ desktop isNil ifFalse: [desktop panelChanged] ]
  "the windows of the workspace shown (and those on all)"
  shown [ ^entries reject: [:e | e isSkipped or: [e desk notNil and: [e desk ~= current and: [e desk ~= 16rFFFFFFFF]]]] ]
  desks [ ^desks ]
  current [ ^current ]

  "--- what the desktop shows"
  "Dock tiles {icon. state. title. badge. entry} (as Desktop>>dockTiles adds them)"
  dockTiles [
    ^self shown collect: [:e |
      {#application.
       e isHidden ifTrue: [#mini] ifFalse: [e window = active ifTrue: [#front] ifFalse: [#run]].
       e title.
       e isUrgent ifTrue: ['!'] ifFalse: [nil].
       e}]
  ]
  handles: anObject [ ^anObject class == X11PanelEntry ]
  "a click on a tile: left activates (restores a minimized window), right offers minimize and close"
  tile: e clicked: m on: aDesktop [
    m isRight ifTrue: [
      ^aDesktop openMenu: {(I18n ui: 'Réduire en tuile') -> [self minimize: e]. (I18n ui: 'Fermer') -> [self close: e]}
        atX: aDesktop screen width - aDesktop dockColumns - 22 y: m y].
    self activate: e.
    ^true
  ]
  "one entry a workspace (the shown one marked), when there are several"
  workspaceMenuEntries [
    desks < 2 ifTrue: [^#()].
    ^((0 to: desks - 1) collect: [:i | ((i + 1) printString , (i = current ifTrue: [' ✓'] ifFalse: [''])) -> [self switchTo: i]]) asArray
  ]
  windowMenuEntries [ ^(self shown collect: [:e | (e title isEmpty ifTrue: ['?'] ifFalse: [e title]) -> [self activate: e]]) asArray ]

  "--- what a pager asks the window manager"
  activate: e [ self send: '_NET_ACTIVE_WINDOW' to: e data: {2. 0. 0. 0. 0} ]
  switchTo: n [ self send: '_NET_CURRENT_DESKTOP' window: root data: {n. 0. 0. 0. 0} ]
  minimize: e [ self send: 'WM_CHANGE_STATE' to: e data: {3. 0. 0. 0. 0} ]
  close: e [ self send: '_NET_CLOSE_WINDOW' to: e data: {0. 2. 0. 0. 0} ]
  send: aName to: e data: values [ self send: aName window: e window data: values ]
  send: aName window: w data: values [
    [conn sendEvent: (X11Event type: #ClientMessage fields: {#format -> 32. #window -> w. #messageType -> (self atom: aName).
        #data -> (self class bytesOf: values)})
      to: root mask: (X11Values eventMask: #(#substructureRedirect #substructureNotify)) propagate: false]
      on: X11Error do: [:x | x return: nil]
  ]
  "{left. right. top. bottom}: the menu bar row and the Dock column of the desktop, in pixels"
  X11Panel class >> strutFor: aDesktop device: aDevice [
    ^{0. aDesktop dockColumns * aDevice painter cellWidth. aDevice painter cellHeight. 0}
  ]
  X11Panel class >> bytesOf: values [ | w | w := X11Writer new. values do: [:v | w u32: v]. ^w contents ]
]

"st wm [--replace] [--display D] [--desktop]: the window manager on the display ($DISPLAY by
 default), for ~/.xinitrc; --desktop also runs the Smalltalk desktop as the session's panel. The
 manager's log is printed as it grows."
WindowManager class extend [
  cliRun: args [
    | replace display desktop wm i shown |
    replace := false. desktop := false. display := Platform current x11DisplayName.
    i := 1.
    [i <= args size] whileTrue: [ | a |
      a := args at: i.
      a = '--replace' ifTrue: [replace := true] ifFalse: [
      a = '--desktop' ifTrue: [desktop := true] ifFalse: [
      (a = '--display' and: [i < args size]) ifTrue: [i := i + 1. display := args at: i] ifFalse: [
        ^Transcript showCr: 'usage: st wm [--replace] [--display DISPLAY] [--desktop]']]].
      i := i + 1].
    display isNil ifTrue: [^Transcript showCr: 'st wm: no display (DISPLAY is not set)'].
    wm := [WindowManager on: (X11Connection openDisplay: display)] on: X11Error do: [:e | ^Transcript showCr: 'st wm: ' , e messageText].
    [replace ifTrue: [wm startReplacing] ifFalse: [wm start]] on: X11Error do: [:e | ^Transcript showCr: 'st wm: ' , e messageText].
    Transcript showCr: 'st wm: managing ' , display.
    desktop ifTrue: [[Desktop openX11: display panel: true] fork].
    shown := #().
    [wm isRunning] whileTrue: [
      (Delay forSeconds: 1) wait.
      wm log do: [:l | (shown identityIncludes: l) ifFalse: [Transcript showCr: 'st wm: ' , l]].
      shown := wm log asArray].
    Transcript showCr: (wm wasReplaced ifTrue: ['st wm: replaced'] ifFalse: ['st wm: connection closed'])
  ]
]

Desktop extend [
  "the X panel changed: the Dock and the menu bar are painted again"
  panelChanged [ self deferUI: [damage := #all] ]
]

Desktop class extend [
  "the desktop on the X display of $DISPLAY as the session's panel (st --gui=x11)"
  openX11 [ ^self openX11: Platform current x11DisplayName panel: true ]
  openX11: aDisplayName panel: aBool [
    | disp dev panel |
    disp := X11Display connection: (X11Connection openDisplay: aDisplayName) desktop: aBool.
    dev := NativeCellDevice on: (DisplaySession on: disp sessionTransport) settings: UiSettings load.
    dev openTitle: 'Monolithe' columns: 100 rows: 32.
    ^[self openOn: dev prepare: [:d |
        aBool ifTrue: [
          panel := X11Panel on: (X11Connection openDisplay: aDisplayName) desktop: d own: disp window.
          d propertyAt: #panel put: panel.
          disp strut: (X11Panel strutFor: d device: dev).
          panel start]]]
      ensure: [panel isNil ifFalse: [panel stop]. dev close]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Delay Desktop Dictionary DisplaySession I18n NativeCellDevice Object OrderedCollection Platform Transcript UiSettings WindowManager X11Connection X11Display X11Error X11Event X11Values X11Writer"
