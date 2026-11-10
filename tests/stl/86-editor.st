"Éditeur de texte : ouvrir, modifier, enregistrer, enregistrer sous, confirmations"
Eval [
  | s d ed ed2 nl type key ctrl |
  nl := String with: (Character value: 10).
  s := Screen width: 60 height: 16.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ctrl := [:ch | d handleEvent: (Key withCtrl: ch value)].
  Fs mkdir: '/e'.
  Fs chdir: '/e'.
  Fs write: '/e/a.txt' with: 'un', nl, 'deux'.

  ed := TextEditor openIn: d file: 'a.txt'.
  ed path printNl.
  ed window title printNl.
  ed view lineCount printNl.
  ed isModified printNl.

  "frappe : modifié ; Ctrl-S enregistre"
  type value: 'X'.
  ed window title printNl.
  ctrl value: $s.
  ed window title printNl.
  (Fs read: '/e/a.txt') printNl.
  d message printNl.

  "annuler jusqu'au dernier enregistrement : de nouveau non modifié"
  type value: 'mot'.
  ed window title printNl.
  ctrl value: $z.
  ed window title printNl.
  ed isModified printNl.
  ctrl value: $y.
  ed window title printNl.
  ctrl value: $z.

  "ligne d'état"
  d draw.
  (s lines detect: [:l | l includesSubstring: 'ligne '] ifNone: [nil]) printNl.

  "Ctrl-A tout sélectionner, frappe : remplace"
  ctrl value: $a.
  type value: 'tout'.
  ed view text printNl.

  "F12 enregistrer sous"
  d handleEvent: (Key function: 12).
  type value: 'b.txt'.
  d handleEvent: Key enter.
  ed path printNl.
  (Fs read: '/e/b.txt') printNl.
  ed window title printNl.

  "fermeture d'une fenêtre modifiée : n = abandonner"
  type value: '!'.
  d close: ed window.
  (d windows includes: ed window) printNl.
  d handleEvent: $n value.
  (d windows includes: ed window) printNl.
  (Fs read: '/e/b.txt') printNl.

  "nouveau document sans nom : o = enregistrer, le nom est demandé, puis fermeture"
  ed2 := TextEditor openIn: d.
  ed2 window title printNl.
  type value: 'neuf'.
  d close: ed2 window.
  d handleEvent: $o value.
  type value: 'c.txt'.
  d handleEvent: Key enter.
  (Fs read: '/e/c.txt') printNl.
  (d windows includes: ed2 window) printNl.

  "Échap : la fenêtre reste ouverte"
  ed2 := TextEditor openIn: d.
  type value: 'x'.
  d close: ed2 window.
  d handleEvent: Key escape.
  (d windows includes: ed2 window) printNl.

  "quitter le bureau avec un éditeur modifié : confirmation"
  d quit.
  d isQuitting printNl.
  d handleEvent: $n value.
  d isQuitting printNl.
  d quit.
  d handleEvent: $o value.
  d isQuitting printNl.

  "fichier absent : document vide, créé à l'enregistrement ; répertoire : erreur"
  ed := TextEditor openIn: d file: 'nouveau.txt'.
  d message printNl.
  ed view text printNl.
  ed := TextEditor openIn: d file: '/e'.
  d message printNl.

  "Ctrl-O ouvre un fichier dans la fenêtre (document non modifié)"
  ctrl value: $o.
  type value: 'a.txt'.
  d handleEvent: Key enter.
  ed path printNl.
  ed view text printNl
]
