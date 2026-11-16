"Boîte de dialogue des fichiers : ouvrir, enregistrer sous, répertoire ; clavier et souris"
Eval [ | s d got type key dlg labels |
  Fs mkdir: '/fd'. Fs mkdir: '/fd/src'. Fs mkdir: '/fd/.cache'.
  Fs write: '/fd/a.st' with: 'a'. Fs write: '/fd/b.txt' with: 'bb'. Fs write: '/fd/src/c.st' with: 'c'.
  Fs write: '/fd/.secret' with: 's'.
  Fs chdir: '/fd'.
  s := Screen width: 80 height: 24.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  key := [:k | d handleEvent: k].
  "--- ouvrir : liste (.. puis répertoires puis fichiers), cachés masqués"
  d chooseFile: 'Ouvrir' in: nil filter: nil then: [:p | got := p].
  dlg := d overlay.
  dlg label printNl.
  dlg dir printNl.
  (dlg list labels collect: [:l | l trimSeparators]) printNl.
  "Ctrl-H : les cachés"
  key value: (Key withCtrl: $h value).
  ((dlg list labels collect: [:l | l trimSeparators]) anySatisfy: [:l | l startsWith: '.secret']) printNl.
  key value: (Key withCtrl: $h value).
  "↓ : la liste ; descendre sur src/, Entrée y entre"
  key value: Key down.
  dlg focusIsList printNl.
  key value: Key down.
  key value: Key enter.
  dlg dir printNl.
  "⌫ remonte, src/ reste choisi"
  key value: Key backspace.
  dlg dir printNl.
  dlg list selectedItem name printNl.
  "taper un nom absent : refusé, le dialogue reste ouvert"
  type value: 'zz.st'.
  dlg focusIsList printNl.
  key value: Key enter.
  dlg message printNl.
  (d overlay == dlg) printNl.
  "Tab complète ; Entrée ouvre"
  dlg nameField text: 'b'. dlg nameField moveToEnd.
  key value: Key tab.
  dlg nameField text printNl.
  key value: Key enter.
  got printNl.
  d overlay isNil printNl.
  "--- chemin relatif tapé dans un sous-dossier, motif = filtre"
  d chooseFile: 'Ouvrir' in: '/fd' filter: '*.st' then: [:p | got := p].
  dlg := d overlay.
  (dlg list labels collect: [:l | l trimSeparators]) printNl.
  type value: '*.txt'. key value: Key enter.
  dlg filter printNl.
  (dlg list labels collect: [:l | l trimSeparators]) last printNl.
  type value: 'src/c.st'. key value: Key enter.
  got printNl.
  "--- Échap : annulé, rien n'est rendu"
  got := nil.
  d chooseFile: 'Ouvrir' in: '/fd' filter: nil then: [:p | got := p].
  key value: Key escape.
  {got. d overlay} printNl.
  "--- enregistrer sous : nom proposé sélectionné (la frappe le remplace)"
  d chooseNewFile: 'Enregistrer sous' initial: '/fd/a.st' then: [:p | got := p].
  dlg := d overlay.
  dlg dir printNl.
  dlg nameField text printNl.
  type value: 'nouveau.st'. key value: Key enter.
  got printNl.
  "fichier existant : confirmation (n = non, o = oui)"
  d chooseNewFile: 'Enregistrer sous' initial: '/fd/a.st' then: [:p | got := p].
  dlg := d overlay.
  key value: Key enter.
  dlg message printNl.
  d handleEvent: $n value.
  dlg isConfirming printNl.
  key value: Key enter.
  d handleEvent: $o value.
  got printNl.
  "répertoire absent : refusé"
  d chooseNewFile: 'Enregistrer sous' initial: nil then: [:p | got := p].
  dlg := d overlay.
  type value: 'nulle/part.st'. key value: Key enter.
  dlg message printNl.
  key value: Key escape.
  "--- répertoire : seulement les dossiers ; Entrée sur un nom vide choisit le dossier courant"
  d chooseDirectory: 'Répertoire' initial: '/fd' then: [:p | got := p].
  dlg := d overlay.
  (dlg list labels collect: [:l | l trimSeparators]) printNl.
  type value: 'src'. key value: Key enter.
  got printNl.
  d chooseDirectory: 'Répertoire' initial: '/fd/src' then: [:p | got := p].
  key value: Key enter.
  got printNl.
  "--- souris : clic sur une ligne la choisit, second clic l'ouvre ; dessin"
  d chooseFile: 'Ouvrir' in: '/fd' filter: nil then: [:p | got := p].
  dlg := d overlay.
  d draw.
  labels := s lines.
  ((labels detect: [:l | (l indexOfSubstring: 'Dossier : /fd') > 0] ifNone: [nil]) notNil) printNl.
  ((labels detect: [:l | (l indexOfSubstring: ' Nom : ') > 0] ifNone: [nil]) notNil) printNl.
  "ligne de b.txt : ../ src/ a.st b.txt → 4e ligne de la liste"
  d handleEvent: (MouseEvent encode: 0 action: 0 x: dlg bounds x + 3 y: dlg bounds y + 3 + 3 mods: 0).
  dlg list selectedItem name printNl.
  dlg nameField text printNl.
  d handleEvent: (MouseEvent encode: 0 action: 0 x: dlg bounds x + 3 y: dlg bounds y + 3 + 3 mods: 0).
  got printNl ]
