"unités: 2000 — éditeur (TextView) sur un texte de 2000 lignes : ouverture, dessin en défilant, frappe au milieu, recherche, texte complet"
Eval [ | ws text v scr |
  ws := WriteStream on: (String new: 131072).
  1 to: 2000 do: [:i | ws nextPutAll: '  ligne '; print: i; nextPutAll: ' : le vif renard brun saute par-dessus le chien paresseux é ü'; nl].
  text := ws contents.
  scr := Screen width: 100 height: 40.
  v := TextView new.
  v bounds: (Rect x: 0 y: 0 width: 100 height: 40).
  v highlight: true.
  v text: text.
  1 to: 20 do: [:i | v handleKey: Key pageDown. v drawOnScreen: scr].
  v row: 1000 col: 10.
  1 to: 200 do: [:i | v handleKey: 97 + (i \\ 26). i \\ 40 = 0 ifTrue: [v handleKey: Key enter]].
  v drawOnScreen: scr.
  (v find: 'ligne 1999 ' fromRow: 0 col: 0 wrap: false) isNil ifTrue: [self error: 'introuvable'].
  v text size < text size ifTrue: [self error: 'texte perdu'] ]
