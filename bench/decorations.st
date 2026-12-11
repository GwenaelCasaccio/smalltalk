"unités: 5 — IHM native : un tour = repeindre en pixels un bureau de 100 × 32 cellules et ses décorations (barre des menus, Dock, six icônes, cadre d'une fenêtre, six boutons, quatre cases, une barre de défilement), puis un bouton qui change d'état, puis un caractère hors des décorations"
Eval [
  | scr c p deco |
  scr := Screen width: 100 height: 32.
  scr collectDecorations.
  c := Canvas on: scr.
  deco := [:k :r :d | c decorate: k rect: r data: d].
  c fill: scr bounds attr: (Attr fg: 8 bg: 8).
  deco value: #menubar value: (Rect x: 0 y: 0 width: 100 height: 1)
    value: {{{0. 3. #main. ' ≡ '. false}. {3. 8. #appName. ' Shell '. false}. {11. 7. #menu. ' File '. false}. {18. 12. #window. ' 1:Shell '. true}}. 'flottant'}.
  deco value: #dock value: (Rect x: 0 y: 31 width: 100 height: 1) value: {{{0. 10. #logo. 'Lanceur'. false}. {10. 9. #shell. 'Shell'. true}}. ''}.
  1 to: 6 do: [:i | deco value: #deskicon value: (Rect x: 89 y: i * 4 - 2 width: 10 height: 3) value: {#(#shell #workspace #browser #objects #worlds #trash) at: i. 'Icône'. false}].
  c fill: (Rect x: 2 y: 2 width: 80 height: 26) attr: Attr plain.
  deco value: #wtitle value: (Rect x: 2 y: 2 width: 80 height: 1) value: #('Fenêtre' true true).
  deco value: #wframe value: (Rect x: 2 y: 3 width: 1 height: 24) value: #(#left true).
  deco value: #wframe value: (Rect x: 81 y: 3 width: 1 height: 24) value: #(#right true).
  deco value: #wframe value: (Rect x: 2 y: 27 width: 80 height: 1) value: #(#bottom true).
  4 to: 25 do: [:i | c text: 'aaaa bbbb aaaa bbbb ' , (i \\ 3) printString x: 20 y: i attr: Attr plain].
  1 to: 6 do: [:i | deco value: #button value: (Rect x: 4 y: 3 + i width: 10 height: 1) value: {'Bouton'. #normal. #button}].
  1 to: 4 do: [:i | deco value: #check value: (Rect x: 4 y: 11 + i width: 3 height: 1) value: {i odd. #normal}].
  deco value: #scroll value: (Rect x: 80 y: 3 width: 1 height: 24) value: #(4 6).
  p := CellPainter theme: MonolitheTheme default.
  1 to: 5 do: [:i |
    scr invalidate. p paint: scr.
    deco value: #button value: (Rect x: 4 y: 4 width: 10 height: 1) value: {'Bouton'. (i odd ifTrue: [#focus] ifFalse: [#normal]). #button}.
    p paint: scr.
    c text: 'ab' , i printString x: 40 y: 10 attr: Attr plain. p paint: scr]
]
