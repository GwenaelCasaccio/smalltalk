"unités: 200 — bureau 120x40 avec deux éditeurs et un Workspace ouverts (pas de navigateur : son ouverture trie toutes les classes et suivrait la taille du noyau) : 160 frappes dans l'éditeur (dessin de la fenêtre active à chaque touche), 20 changements de fenêtre et 20 redessins complets"
Eval [ | s d ed ws br |
  s := Screen width: 120 height: 40.
  d := Desktop on: s.
  br := TextEditor openIn: d.
  br view text: 'premier éditeur'.
  ws := Workspace openIn: d.
  ws editor text: '3 + 4. Transcript showCr: ''bonjour''. (1 to: 10) inject: 0 into: [:a :b | a + b]'.
  ed := TextEditor openIn: d.
  ed view text: 'Object subclass: Bench [
  value [ ^42 ]
]'.
  d draw.
  1 to: 160 do: [:i |
    d handleEvent: 97 + (i \\ 26).
    i \\ 40 = 0 ifTrue: [d handleEvent: Key enter].
    d drawDamaged].
  1 to: 20 do: [:i |
    d handleEvent: (Key function: 8).
    d drawDamaged.
    d invalidate.
    d drawDamaged].
  ed view text size < 100 ifTrue: [self error: 'frappe perdue'] ]
