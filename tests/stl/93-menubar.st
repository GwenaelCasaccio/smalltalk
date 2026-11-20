"Barre du haut : application active et ses menus (depuis ses actions), F9, ← / → ; ≡ allégé
 (lanceur, applications en sous-menu, fenêtres) ; lanceur ; palette de commandes (Alt-X) ; aide et
 pied de page générés"
Application subclass: NoteApp [
  | text saved |
  NoteApp class >> appName [ ^'Notes' ]
  NoteApp class >> appDescription [ ^'prise de notes' ]
  NoteApp class >> defineActions: a [
    super defineActions: a.
    (a name: #save label: 'Enregistrer' do: [:app | app save]) category: 'Fichier'.
    ((a name: #wrap label: 'Retour à la ligne' do: [:app | app toggleWrap]) category: 'Affichage'; yourself)
      checked: [:app | app wraps].
    ((a name: #clear label: 'Effacer' do: [:app | app clear]) category: 'Édition'; yourself)
      enabled: [:app | app text notEmpty]
  ]
  NoteApp class >> defineKeys: k [ super defineKeys: k. k bind: 'Ctrl-S' to: #save ]
  start [ super start. text := ''. saved := 0. self open: (Label text: 'notes') title: 'Notes' ]
  text [ ^text ]
  saved [ ^saved ]
  wraps [ ^saved > 0 ]
  save [ saved := saved + 1 ]
  toggleWrap [ ]
  clear [ text := '' ]
]
Eval [ | s d app line key menu names pal launcher |
  Application register: NoteApp.
  s := Screen width: 100 height: 24.
  d := Desktop on: s.
  line := [d draw. s lines first].
  line value printNl.
  app := d launch: 'Notes'.
  line value printNl.
  NoteApp menuBar printNl.
  "menus : libellé + raccourci, inactive (#disabled), cochée"
  ((app menuEntriesFor: 'Fichier') collect: [:e | e key]) printNl.
  ((app menuEntriesFor: 'Édition') collect: [:e | e value]) printNl.
  ((app menuEntriesFor: 'Affichage') collect: [:e | e key]) printNl.
  "F9 : premier menu ; → : menu suivant ; Entrée sur une entrée : son action"
  d handleEvent: (Key function: 9).
  (d overlay entries collect: [:e | e key]) printNl.
  d handleEvent: Key right.
  (d overlay entries collect: [:e | e key]) printNl.
  d handleEvent: Key left.
  d handleEvent: Key left.
  (d overlay entries collect: [:e | e key]) printNl.
  d handleEvent: Key escape.
  d handleEvent: (Key function: 9).
  d handleEvent: Key enter.
  app saved printNl.
  "entrée inactive : sans effet, le menu reste"
  d handleEvent: (Key function: 9). d handleEvent: Key right.
  d handleEvent: Key enter.
  d overlay isNil printNl.
  d handleEvent: Key escape.
  "clic sur le nom d'un menu dans la barre"
  names := d topBarSegments select: [:x | (x at: 3) == #menu].
  d handleEvent: (MouseEvent encode: 0 action: 0 x: ((names at: 2) at: 1) + 1 y: 0 mods: 0).
  (d overlay entries collect: [:e | e key]) printNl.
  d handleEvent: Key escape.
  "pied de page : raccourcis de l'application"
  (d footerText startsWith: ' Ctrl-S Enregistrer') printNl.
  "≡ allégé : applications en sous-menu (une initiale choisit : N = Navigateur, avant Notes), fenêtres"
  menu := d mainMenuEntries collect: [:e | e key].
  menu printNl.
  d handleEvent: (Key function: 10).
  d handleEvent: $A value.
  ((d overlay entries collect: [:e | e key]) includes: 'Notes') printNl.
  d handleEvent: $N value.
  d applications size printNl.
  d active title printNl.
  "lanceur : filtre, Entrée lance ou ramène"
  launcher := d openLauncher.
  d active title printNl.
  (launcher list items collect: [:x | x name]) printNl.
  'prise' do: [:c | d handleEvent: c value].
  (launcher list items collect: [:x | x name]) printNl.
  launcher list labels first printNl.
  launcher info text printNl.
  d handleEvent: Key enter.
  "l'application lancée : le lanceur se ferme"
  d applications size printNl.
  (d applications includes: launcher) printNl.
  d active title printNl.
  launcher := d openLauncher.
  (d openLauncher == launcher) printNl.
  "Échap ferme le lanceur"
  d handleEvent: Key escape.
  (d applications includes: launcher) printNl.
  launcher := d openLauncher.
  'prise' do: [:c | d handleEvent: c value].
  "Ctrl-Suppr : quitter l'application choisie (les deux instances : la première trouvée)"
  d handleEvent: (Key withCtrl: Key delete).
  d applications size printNl.
  d close: launcher mainWindow.
  "palette : actions de l'application et du bureau, filtre, Entrée"
  d activate: (d windows detect: [:w | w application notNil and: [w application class == NoteApp]]).
  d handleEvent: (Key withAlt: $x value).
  pal := d overlay.
  (pal list items size > 10) printNl.
  'enreg' do: [:c | d handleEvent: c value].
  (pal list labels) printNl.
  d handleEvent: Key enter.
  d overlay isNil printNl.
  d activeApplication saved printNl.
  "aide générée"
  ((d helpText indexOfSubstring: 'Ctrl-S            Enregistrer') > 0) printNl.
  ((d helpText indexOfSubstring: 'Alt-L             Lanceur') > 0) printNl.
  Application unregister: 'Notes' ]

"barre du haut trop étroite : derniers menus remplacés par « … », les fenêtres restent"
Eval [ | d b segs |
  d := Desktop on: (Screen width: 60 height: 20).
  b := Browser openIn: d.
  segs := d topBarSegments.
  ((segs select: [:x | (x at: 3) == #menu]) collect: [:x | x at: 5]) asArray printNl.
  ((segs detect: [:x | (x at: 3) == #window]) at: 5) printNl.
  ((segs inject: 0 into: [:n :x | n + (x at: 2)]) <= 50) printNl.
  d handleEvent: (MouseEvent encode: 0 action: 0 x: ((segs detect: [:x | (x at: 5) = ' … ']) at: 1) y: 0 mods: 0).
  ((d overlay entries collect: [:e | e key]) first: 2) printNl ]
