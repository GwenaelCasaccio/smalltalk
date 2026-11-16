"Raccourcis objets : accords, séquences, keymaps en couches, actions, dispatcher ; bureau"
Object subclass: ProfileDummyOwner [ | actions | actions: a [ actions := a ] actionNamed: n [ ^actions at: n ] ]
Eval [ | k a c d s disp layer ran owner log w |
  "--- accords : lecture et écriture canonique"
  #('Ctrl-S' 'ctrl-s' 'Alt-Shift-F' 'Ctrl-Alt-Left' 'F8' 'Shift-F8' 'Enter' 'Super-K' 'Cmd-k' 'Meta-x' 'Ctrl--' 'PageDown' 'é' 'Ctrl-M')
    do: [:t | Transcript showCr: t , ' → ' , (KeyChord parse: t) printString].
  (KeyChord parse: 'Ctrl-Bogus-x') printNl.
  ((KeyChord parse: 'Ctrl-S') = (KeyChord parse: 'Control-s')) printNl.
  "depuis un événement : Ctrl-s, Alt-Shift-F (ESC F), Shift-F8"
  (KeyChord fromEvent: (Key withCtrl: $s value)) printNl.
  (KeyChord fromEvent: (Key withAlt: $F value)) printNl.
  (KeyChord fromEvent: (Key withShift: (Key function: 8))) printNl.
  ((KeyChord parse: 'Ctrl-M') needsKitty) printNl.
  ((KeyChord parse: 'Ctrl-S') needsKitty) printNl.
  ((KeyChord parse: 'Ctrl-S') asEvent = (Key withCtrl: $s value)) printNl.
  "--- séquences"
  s := KeySequence parse: 'Ctrl-X  Ctrl-S'.
  s printNl.
  s size printNl.
  (KeySequence parse: 'Ctrl-X Ctrl-Bogus-s') printNl.
  "--- keymap : actions par nom, préfixes, retrait"
  log := OrderedCollection new.
  a := ActionSet new.
  a name: #save label: 'Enregistrer' do: [:t | log add: #save -> t].
  a name: #saveAll label: 'Tout enregistrer' do: [:t | log add: #saveAll -> t].
  (a name: #never label: 'Jamais' do: [:t | log add: #never]) enabled: [:t | false].
  (a name: #toggle label: 'Bascule' do: [:t | log add: #toggle]) checked: [:t | true].
  k := Keymap named: #test.
  k bind: 'Ctrl-S' to: #save.
  k bind: 'Ctrl-X Ctrl-S' to: #saveAll.
  k bind: 'Ctrl-X k' to: #never.
  ((k lookup: (KeyChord parse: 'Ctrl-X')) isKindOf: Keymap) printNl.
  (k sequencesFor: #saveAll) printNl.
  c := OrderedCollection new. k bindingsDo: [:seq :v | c add: seq printString , ' ' , v printString]. c printNl.
  ((a at: #toggle) isCheckedFor: nil) printNl.
  "--- dispatcher : couches, préfixe, Échap, touche non liée, action inactive, couche suivante"
  owner := Object new.
  layer := KeyLayer keymap: k owner: (ProfileDummyOwner new actions: a).
  disp := KeyDispatcher new.
  (disp handle: (Key withCtrl: $s value) layers: {layer}) printNl.
  log last key printNl.
  (disp handle: (Key withCtrl: $x value) layers: {layer}) printNl.
  disp pendingText printNl.
  (disp handle: (Key withCtrl: $s value) layers: {layer}) printNl.
  log last key printNl.
  disp isPending printNl.
  (disp handle: (Key withCtrl: $x value) layers: {layer}) printNl.
  (disp handle: $z value layers: {layer}) printNl.
  disp lastMessage printNl.
  (disp handle: (Key withCtrl: $x value) layers: {layer}) printNl.
  (disp handle: Key escape layers: {layer}) printNl.
  (disp handle: (Key withCtrl: $x value) layers: {layer}) printNl.
  (disp handle: $k value layers: {layer}) printNl.
  disp lastMessage printNl.
  (disp handle: $q value layers: {layer}) printNl.
  "--- bureau : les raccourcis globaux sont une keymap partagée (#desktop) d'actions"
  d := Desktop on: (Screen width: 80 height: 24).
  ((Desktop keymap sequencesFor: #nextWindow) collect: [:x | x printString]) printNl.
  ((Desktop actions at: #closeWindow) isEnabledFor: d) printNl.
  w := d open: (TextView new) title: 'A'.
  d open: (TextView new) title: 'B'.
  d active title printNl.
  d handleEvent: (Key function: 8).
  d active title printNl.
  "une fenêtre lie ses propres raccourcis (couche avant le bureau) ; séquences"
  w := d active.
  w bind: 'Ctrl-X o' name: #other label: 'Autre' do: [:win | log add: #other -> win title].
  w bind: 'F8' name: #mine label: 'À moi' do: [:win | log add: #mine].
  d handleEvent: (Key withCtrl: $x value).
  d message printNl.
  d handleEvent: $o value.
  log last printNl.
  d handleEvent: (Key function: 8).
  log last printNl.
  d active title printNl.
  "surcharge de l'utilisateur dans ~/.st/keys.st"
  Fs mkdir: '/hk'. Fs mkdir: '/hk/.st'.
  Fs write: '/hk/.st/keys.st' with: '(Keymap shared: #desktop) bind: ''Alt-N'' to: #nextWindow'.
  (Keymap loadBindingsFrom: '/hk/.st/keys.st') printNl.
  ((Desktop keymap sequencesFor: #nextWindow) collect: [:x | x printString]) printNl.
  Fs write: '/hk/.st/bad.st' with: '(Keymap shared: #desktop) bind: ''Ctrl-Bogus-x'' to: #quit'.
  (((Keymap loadBindingsFrom: '/hk/.st/bad.st') indexOfSubstring: 'raccourci illisible') > 0) printNl.
  Desktop keymap unbind: 'Alt-N' ]
