"unités: 100 — présentations : une unité = une diapositive d'une présentation de 20 (titre, liste révélée, texte Markdown, code) construite par le DSL, écrite puis relue par DeckReader (sans rien exécuter), et rendue à chaque étape en cellules (80 × 24, titres en demi-blocs déjà rastérisés) ; cinq fois"
Eval [
  | d e scr v n |
  d := Deck title: 'Banc' do: [:k |
    1 to: 20 do: [:i |
      k slide: 'Diapositive' do: [:s |
        s bullets: #('premier point' 'deuxième point' 'troisième point') reveal: true.
        s text: 'Un **texte** avec du `code` et une suite de mots assez longue pour être coupée en plusieurs lignes.'.
        s code: 'Sheet rows: #(#(1 2))']]].
  scr := Screen width: 80 height: 24.
  n := 0.
  5 timesRepeat: [
    e := Deck fromString: d dslString.
    v := SlideView new deck: e; yourself.
    v mode: #present.
    v bounds: scr bounds.
    1 to: e size do: [:i | 0 to: 3 do: [:k | v goTo: i step: k. v drawOn: (Canvas on: scr). n := n + 1]]].
  n = 400 ifFalse: [self error: 'banc des présentations faux']
]
