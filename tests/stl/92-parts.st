"Composants de base : Button, Checkbox, Switch, RadioSet, Select, Input, TextArea, RichLabel, Rule,
 ProgressBar, Spinner, Collapsible, Header, Footer ; bulles d'aide, notifications"
Eval [ | log scr draw b cb sw rs sel inp ta rl pb sp col d w v hd ft line |
  log := OrderedCollection new.
  scr := Screen width: 30 height: 3.
  draw := [:view :wd :ht | scr := Screen width: wd height: ht. view bounds: (Rect x: 0 y: 0 width: wd height: ht). view drawOnScreen: scr. scr lines first].
  "Button : Entrée, Espace, clic ; désactivé"
  b := Button label: 'OK' do: [log add: #ok].
  b on: #pressed do: [log add: #pressedMsg].
  b handleKey: Key enter. b handleKey: 32.
  b handleMouse: (MouseEvent button: 0 action: 0 x: 1 y: 0). b handleMouse: (MouseEvent button: 0 action: 1 x: 1 y: 0).
  log printNl.
  b disabled: true. log := OrderedCollection new. b handleKey: Key enter. log printNl.
  b canFocus printNl. b styleState printNl.
  (draw value: b value: 10 value: 1) printNl.
  b preferredWidth printNl.
  "Checkbox, Switch"
  cb := Checkbox label: 'Actif'.
  cb on: #changed do: [:m | log add: m data].
  cb handleKey: 32. cb handleKey: 32. cb handleKey: Key enter.
  log printNl.
  (draw value: cb value: 12 value: 1) printNl.
  sw := Switch label: 'Wi-Fi' value: true.
  (draw value: sw value: 12 value: 1) printNl.
  sw toggle. (draw value: sw value: 12 value: 1) printNl.
  "RadioSet"
  rs := RadioSet options: #('rouge' 'vert' 'bleu').
  log := OrderedCollection new.
  rs on: #changed do: [:m | log add: m data].
  rs bounds: (Rect x: 0 y: 0 width: 12 height: 3).
  rs handleKey: Key down. rs handleKey: Key down. rs handleKey: 32.
  rs selectedOption printNl.
  rs handleMouse: (MouseEvent button: 0 action: 1 x: 2 y: 0).
  log printNl.
  rs preferredHeight printNl.
  rs bounds: (Rect x: 0 y: 0 width: 12 height: 3). scr := Screen width: 12 height: 3. rs drawOnScreen: scr.
  scr lines printNl.
  "Select : ↑ ↓ sans ouvrir ; ouvert dans le bureau (menu), choix par Entrée"
  sel := Select options: #('petit' 'moyen' 'grand').
  sel prompt: 'taille'.
  (draw value: sel value: 12 value: 1) printNl.
  sel handleKey: Key down. sel value printNl.
  sel handleKey: Key down. sel value printNl.
  d := Desktop on: (Screen width: 40 height: 12).
  v := Vertical new.
  v add: sel. v add: (inp := Input new).
  w := d open: v title: 'Formulaire'.
  w focusView: sel.
  d handleEvent: Key enter.
  (d overlay entries collect: [:e | e key]) printNl.
  d overlay selection printNl.
  d handleEvent: Key down. d handleEvent: Key enter.
  sel value printNl.
  "Input : texte d'aide, filtre, longueur, validation, #changed / #submitted"
  inp placeholder: 'âge'.
  inp filter: [:c | c isDigit].
  inp maxLength: 3.
  inp validator: [:t | (t isEmpty or: [t asNumber < 150]) ifTrue: [nil] ifFalse: ['trop grand']].
  log := OrderedCollection new.
  inp on: #changed do: [:m | log add: m data].
  inp on: #submitted do: [:m | log add: #submitted -> m data].
  inp bounds: (Rect x: 0 y: 0 width: 10 height: 1).
  scr := Screen width: 10 height: 1. inp drawOnScreen: scr. scr lines first printNl.
  '1a23' do: [:c | inp handleKey: c value].
  inp handleKey: $4 value.
  inp text printNl.
  inp handleKey: Key enter.
  log printNl.
  inp text: '999'. inp isValid printNl. inp error printNl.
  log := OrderedCollection new. inp handleKey: Key enter. log printNl.
  "TextArea, RichLabel, Rule"
  ta := TextArea new. ta placeholder: 'notes…'.
  (draw value: ta value: 10 value: 1) printNl.
  rl := RichLabel markup: 'du [b]gras[/b] et [error]rouge[/error]'.
  rl plainText printNl.
  (draw value: rl value: 22 value: 1) printNl.
  ((scr attrAtX: 3 y: 0) = Attr bold) printNl.
  ((RichText parse: 'a [x]b[/x] [c') segments collect: [:s | s first]) printNl.
  (draw value: Rule new value: 5 value: 1) printNl.
  "ProgressBar, Spinner"
  pb := ProgressBar new. pb total: 200. pb value: 50.
  pb percentText printNl.
  (draw value: pb value: 16 value: 1) printNl.
  pb advance: 300. pb percentText printNl.
  pb := ProgressBar new. pb step; step.
  (draw value: pb value: 12 value: 1) printNl.
  sp := Spinner new. sp label: 'calcul'.
  (draw value: sp value: 12 value: 1) printNl.
  sp step. (draw value: sp value: 12 value: 1) printNl.
  sp start printNl.
  "Collapsible"
  col := Collapsible title: 'Détails' child: (Label text: 'caché').
  log := OrderedCollection new.
  col on: #toggled do: [:m | log add: m data].
  col preferredHeight printNl.
  col handleKey: Key enter.
  col preferredHeight printNl. col children size printNl. log printNl.
  "Header, Footer (raccourcis de la fenêtre)"
  hd := Header new. hd title: 'Mon appli'. hd subtitle: '12:00'.
  (draw value: hd value: 24 value: 1) printNl.
  ft := Footer new.
  v add: ft.
  w bind: 'Ctrl-S' name: #save label: 'Enregistrer' do: [:x | ].
  w bind: 'F5' name: #run label: 'Lancer' do: [:x | ].
  (ft entries collect: [:e | e key , ' ' , e value]) printNl.
  "bulle d'aide d'un composant survolé"
  b := Button label: 'Aide'. b tooltip: 'ouvre l''aide'.
  b hoverX: 0 y: 0.
  b tip printNl.
  b hideTip printNl. b tip printNl.
  "notifications"
  d notify: 'Enregistré' severity: #success ms: 0.
  d notify: 'Attention' severity: #warning ms: 0.
  d draw.
  ((d screen lines select: [:l | (l indexOfSubstring: 'Enregistré') > 0]) size) printNl.
  d toasts size printNl.
  d dismissToasts. d toasts size printNl.
  d notify: 'Bref' severity: #info ms: 20.
  (Delay forMilliseconds: 80) wait.
  d toasts size printNl ]
