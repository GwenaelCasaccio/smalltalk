"Presse-papiers dans le bureau : menu Édition de chaque application (Couper, Copier, Coller, Tout
 sélectionner, après Annuler / Rétablir), menu du clic droit (vue cliquée), Ctrl-C dans une liste ;
 le texte va au presse-papiers du système (Wayland simulé par MemFs)"
Application subclass: ClipApp [
  | text list |
  ClipApp class >> appName [ ^'Presse' ]
  text [ ^text ]
  list [ ^list ]
  start [
    super start.
    text := TextView new. text text: 'alpha beta'.
    list := ListView new. list items: #('un' 'deux' 'trois').
    self open: (SplitView vertical: {text. list}) title: 'Presse'
  ]
]
Eval [ | s d app w keys entries menu ext |
  Fs mkdir: '/bin'.
  #('wl-copy' 'wl-paste') do: [:p | Fs write: '/bin/' , p with: ''].
  env at: 'PATH' put: '/bin'.
  env at: 'WAYLAND_DISPLAY' put: 'wayland-0'.
  SystemClipboard redetect.
  Application register: ClipApp.
  s := Screen width: 80 height: 24.
  d := Desktop on: s.
  app := d launch: 'Presse'.
  w := app mainWindow.
  d draw.
  keys := [:m | (app menuEntriesFor: m) collect: [:e | e key]].
  "menu Édition : rien de choisi, tout sauf Coller et Tout sélectionner inactif"
  (keys value: 'Édition') printNl.
  ((app menuEntriesFor: 'Édition') collect: [:e | e value == #disabled]) printNl.
  "sélection dans le texte, Copier du menu : au système"
  w focusView: app text.
  app text selectFrom: 0 col: 0 to: 0 col: 5.
  ((app menuEntriesFor: 'Édition') collect: [:e | e value == #disabled]) printNl.
  ((app menuEntriesFor: 'Édition') at: 2) value value.
  SystemClipboard paste printNl.
  "copié par une autre application : Coller du menu"
  ext := Job launch: #('wl-copy') options: 'merge'.
  ext write: 'ailleurs '. ext closeInput. ext wait.
  app text row: 0 col: 0.
  ((app menuEntriesFor: 'Édition') at: 3) value value.
  app text text printNl.
  "Tout sélectionner puis Couper"
  ((app menuEntriesFor: 'Édition') at: 4) value value.
  ((app menuEntriesFor: 'Édition') at: 1) value value.
  app text text printNl.
  SystemClipboard paste printNl.
  "clic droit sur la liste : elle prend le focus, le menu commence par Copier"
  app list selection: 2.
  d handleEvent: (MouseEvent encode: 2 action: 0 x: w bounds x + 3 y: app list absoluteY + 1 mods: 0).
  (w focusView == app list) printNl.
  entries := d overlay entries.
  ((entries first: 2) collect: [:e | e key]) printNl.
  ((entries collect: [:e | e key]) includes: 'Couper (Ctrl-X)') printNl.
  entries first value value.
  SystemClipboard paste printNl.
  d handleEvent: Key escape.
  "clic droit dans le texte : Couper, Copier, Coller, Tout sélectionner, sans doublon"
  app text text: 'gamma'.
  d handleEvent: (MouseEvent encode: 2 action: 0 x: w bounds x + 3 y: app text absoluteY mods: 0).
  menu := d overlay entries collect: [:e | e key].
  (menu first: 4) printNl.
  (menu select: [:k | k startsWith: 'Copier']) size printNl.
  d handleEvent: Key escape.
  "Ctrl-C dans la liste : l'élément choisi"
  w focusView: app list.
  app list selection: 3.
  w handleKey: (Key withCtrl: $c value).
  SystemClipboard paste printNl.
  "saisie masquée : rien à copier"
  ((LineInput new masked: true; text: 'secret'; selectAll; yourself) clipboardText) printNl.
  "tableau : la rangée, cases séparées par des tabulations"
  ((DataTable columns: #('a' 'b')) rows: #(#(1 2)); clipboardText) printNl
]
