"Dialogues modaux à la fenêtre : MessageBox, ConfirmDialog, InputDialog, FormDialog, ProgressDialog,
 FileDialog dans une fenêtre ; la fenêtre et son application sont bloquées, pas le bureau"
Application subclass: DlgApp [
  | hits |
  DlgApp class >> defineKeys: k [ super defineKeys: k. k bind: 'Ctrl-K' to: #hit ]
  DlgApp class >> defineActions: a [ super defineActions: a. a name: #hit label: 'Coup' do: [:app | app hit] ]
  start [ super start. hits := 0. self open: (Label text: 'contenu') title: 'App' ]
  hit [ hits := hits + 1 ]
  hits [ ^hits ]
]
Eval [ | s d app w other got dlg form p done |
  s := Screen width: 70 height: 22.
  d := Desktop on: s.
  app := d launch: DlgApp.
  w := app mainWindow.
  other := d open: (Label text: 'autre') title: 'Autre'.
  d activate: w.
  "message : dessiné au-dessus de la fenêtre, OK (Entrée) ferme"
  w alert: 'Fichier [b]enregistré[/b].' title: 'Info' severity: #success then: [:r | got := r].
  w dialog class printNl.
  d draw.
  ((s lines anySatisfy: [:l | (l indexOfSubstring: 'Fichier enregistré.') > 0])) printNl.
  ((s lines anySatisfy: [:l | (l indexOfSubstring: ' OK ') > 0])) printNl.
  "pendant le dialogue : les raccourcis de l'application sont bloqués, ceux du bureau marchent"
  d handleEvent: (Key withCtrl: $k value).
  app hits printNl.
  d handleEvent: (Key function: 8).
  d active title printNl.
  d activate: w.
  d handleEvent: Key enter.
  {got. w dialog} printNl.
  d handleEvent: (Key withCtrl: $k value).
  app hits printNl.
  "question : Tab passe au bouton suivant, Entrée le presse ; Échap annule (rien)"
  got := #rien.
  w confirm: 'Remplacer ?' then: [:r | got := r].
  d handleEvent: Key tab. d handleEvent: Key enter.
  got printNl.
  got := #rien.
  w confirm: 'Remplacer ?' then: [:r | got := r].
  d handleEvent: Key escape.
  {got. w dialog} printNl.
  "souris : clic sur un bouton ; hors du dialogue, ignoré"
  dlg := ConfirmDialog yesNo: 'Choisir' title: 'Q'.
  w openDialog: dlg then: [:r | got := r].
  d draw.
  p := dlg buttons at: 2.
  d handleEvent: (MouseEvent encode: 0 action: 0 x: w bounds x + 1 y: w bounds y + 1 mods: 0).
  dlg isDone printNl.
  d handleEvent: (MouseEvent encode: 0 action: 0 x: p absoluteX + 1 y: p absoluteY mods: 0).
  d handleEvent: (MouseEvent encode: 0 action: 1 x: p absoluteX + 1 y: p absoluteY mods: 0).
  got printNl.
  "saisie : texte proposé sélectionné, la frappe le remplace ; validation"
  dlg := w ask: 'Nom :' initial: 'ancien' then: [:r | got := r].
  dlg validator: [:t | t size < 3 ifTrue: ['trop court'] ifFalse: [nil]].
  'ab' do: [:c | d handleEvent: c value].
  d handleEvent: Key enter.
  dlg isDone printNl.
  'cd' do: [:c | d handleEvent: c value].
  d handleEvent: Key enter.
  got printNl.
  "formulaire"
  form := FormDialog title: 'Réglages'.
  form add: #name label: 'Nom' field: (Input new text: 'x'; yourself).
  form add: #on label: 'Actif' field: (Checkbox label: '').
  form add: #size label: 'Taille' field: ((Select options: #('S' 'M' 'L')) select: 2; yourself).
  w openDialog: form then: [:r | got := r].
  d handleEvent: Key tab. d handleEvent: 32.
  d handleEvent: Key tab. d handleEvent: Key down.
  (form field: #on) value printNl.
  form buttons first press.
  {got at: #name. got at: #on. got at: #size} printNl.
  "progression : le bloc tourne à part, met à jour la barre ; Annuler"
  done := Semaphore new.
  w progress: 'Calcul' do: [:pd | pd total: 10. 1 to: 10 do: [:i | pd value: i]. 42] then: [:r | got := r. done signal].
  done wait.
  {got. w dialog} printNl.
  "fichiers : boîte de dialogue modale à la fenêtre"
  Fs mkdir: '/dlg'. Fs write: '/dlg/a.txt' with: 'a'.
  w chooseFile: 'Ouvrir' in: '/dlg' filter: nil then: [:r | got := r].
  (w dialog isKindOf: FileDialog) printNl.
  d handleEvent: (Key function: 8).
  d active title printNl.
  d activate: w.
  'a.txt' do: [:c | d handleEvent: c value].
  d handleEvent: Key enter.
  {got. w dialog} printNl.
  "depuis un processus de calcul : wait rend la réponse"
  dlg := ConfirmDialog yesNo: 'Continuer ?' title: 'Q'.
  [w openDialog: dlg then: nil] value.
  [got := dlg wait. done signal] fork.
  Processor yield.
  dlg buttons first press.
  done wait.
  got printNl ]
