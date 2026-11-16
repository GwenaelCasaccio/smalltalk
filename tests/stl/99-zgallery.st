"Galerie des composants : application exemple (onglets, contrôles, données, dialogues)"
Eval [ | s d g line has |
  s := Screen width: 110 height: 34.
  d := Desktop on: s.
  has := [:t | d draw. s lines anySatisfy: [:l | (l indexOfSubstring: t) > 0]].
  "lancée depuis le menu principal (G), instance unique"
  ((Application descriptorNamed: 'Galerie des composants') notNil) printNl.
  d handleEvent: (Key function: 10). d handleEvent: $A value. d handleEvent: $G value.
  g := d activeApplication.
  g class printNl.
  (d launch: WidgetGallery) == g.
  (d applications select: [:a | a class == WidgetGallery]) size printNl.
  g window title printNl.
  (has value: 'Galerie des composants') printNl.
  (has value: 'Contrôles') printNl.
  (has value: 'Bouton') printNl.
  g page printNl.
  "Alt-2 : page des données (tableau paresseux et arbre des classes)"
  d handleEvent: (Key withAlt: $2 value).
  g page printNl.
  (has value: 'DataTable') printNl.
  (g table rowCount > 100) printNl.
  ((g tree rows collect: [:r | r first name]) includes: #Object) printNl.
  "menu Affichage : page cochée"
  ((g menuEntriesFor: 'Affichage') collect: [:e | e key]) printNl.
  "page des contrôles : le bouton Plus avance la barre et note l'événement"
  d handleEvent: (Key withAlt: $1 value).
  g progress value printNl.
  g window focusView: (g window focusableViews detect: [:v | (v isKindOf: Button) and: [v label = 'Plus']]).
  d handleEvent: Key enter. d handleEvent: Key enter.
  g progress value printNl.
  g log plainLines last printNl.
  "dialogue : Ctrl-X m (message dans la fenêtre), Entrée le ferme"
  d handleEvent: (Key withCtrl: $x value). d handleEvent: $m value.
  g window dialog class printNl.
  (has value: 'Un message dans la fenêtre') printNl.
  d handleEvent: Key enter.
  g window dialog printNl.
  g log plainLines last printNl.
  "question : le texte proposé est remplacé"
  g askName.
  'Bob' do: [:c | d handleEvent: c value].
  d handleEvent: Key enter.
  g log plainLines last printNl.
  "formulaire : champ obligatoire, OK refusé tant qu'il est vide"
  g showForm.
  d handleEvent: Key enter.
  (g window dialog notNil) printNl.
  'Zoe' do: [:c | d handleEvent: c value].
  d handleEvent: Key enter.
  g window dialog printNl.
  g log plainLines last printNl.
  "notification"
  g notify.
  (d toasts size) printNl.
  "quitter l'application"
  g quit.
  g isAppRunning printNl.
  (d applications anySatisfy: [:a | a class == WidgetGallery]) printNl ]
