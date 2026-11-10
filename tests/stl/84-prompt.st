"Invite du bureau : saisie (Entrée / Échap) et question oui/non"
Eval [
  | s d r type |
  s := Screen width: 40 height: 8.
  d := Desktop on: s.
  type := [:str | str do: [:ch | d handleEvent: ch value]].

  d prompt: 'Fichier :' initial: 'note' then: [:t | r := t].
  d overlay class printNl.
  type value: 's.txt'.
  d draw.
  (s lines at: 8) printNl.
  d handleEvent: Key enter.
  r printNl.
  d overlay printNl.

  "Échap : annulée, le bloc n'est pas appelé"
  r := #rien.
  d prompt: 'Ligne :' initial: '' then: [:t | r := t].
  type value: '12'.
  d handleEvent: Key escape.
  r printNl.
  d overlay printNl.

  "question oui/non"
  d confirm: 'Enregistrer ?' then: [:ok | r := ok].
  d draw.
  (s lines at: 8) printNl.
  d handleEvent: $x value.
  d overlay isNil printNl.
  d handleEvent: $o value.
  r printNl.
  d confirm: 'Enregistrer ?' then: [:ok | r := ok].
  d handleEvent: $n value.
  r printNl.
  r := #rien.
  d confirm: 'Enregistrer ?' then: [:ok | r := ok].
  d handleEvent: Key escape.
  r printNl
]
