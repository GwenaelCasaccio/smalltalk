"Bac à sable des plans et extensions : un genre de nœud (Meeting) défini par une extension, chargé
 dans le modèle des conteneurs (noyau réduit ou clone) et dans l'hôte, reconstruit par sa classe"
Eval [
  | meeting plan o r spec |
  Fs mkdir: '/ext'. Fs chdir: '/ext'.
  Smalltalk at: #SessionSecret put: 'motdepasse'.
  meeting := 'OutlineNode subclass: Meeting [
  | title who |
  Meeting class >> title: t who: people [ ^self new setTitle: t who: people ]
  "reconstruction validée (données venues du conteneur)"
  Meeting class >> fromOutlineFields: f [
    | people |
    OutlineSandbox fields: f size: 2.
    people := OutlineSandbox array: (f at: 2).
    people do: [:p | (p isString and: [p isSymbol not]) ifFalse: [OutlineSandbox fail: ''bad attendee'']].
    ^self title: (OutlineSandbox string: f at: 1) who: people
  ]
  setTitle: t who: people [ title := t. who := people asArray ]
  title [ ^title ]
  who [ ^who ]
  kind [ ^#meeting ]
  outlineDataFields [ ^Array with: title with: who ]
  dslCreation [ ^{''meeting:''. title. ''who:''. who} ]
]
OutlineNode extend [ meeting: t who: people [ ^self build: (Meeting title: t who: people) do: nil ] ]
Eval [ OutlineSandbox registerKind: #meeting class: Meeting ]'.
  Fs write: '/ext/meeting.st' with: meeting.
  Fs write: '/ext/casse.st' with: 'Object subclass: Casse [ m [ ^ ] ]'.
  plan := 'Outline title: ''Semaine'' do: [:n1 |
  n1 meeting: ''Point projet'' who: {''Ana''. ''Bo''}.
  n1 task: ''Préparer'']'.
  OutlineSandbox totalMs: 2000.
  "--- sans l'extension : le genre est inconnu du conteneur"
  OutlineSandbox spec extensions size printNl.
  ([Outline fromString: plan] on: OutlineError do: [:e | e messageText]) printNl.
  "--- avec l'extension (recette par défaut : noyau réduit démarré depuis ses fichiers)"
  OutlineSandbox addExtension: 'meeting.st'.
  o := Outline fromString: plan.
  (o children first class == Meeting) printNl.
  o children first who printNl.
  (o dslString = (Outline fromTrustedString: plan) dslString) printNl.
  o isTrusted printNl.
  "le modèle ne voit pas la session ; il a l'extension"
  (OutlineSandbox template evaluate: 'Smalltalk includesKey: #SessionSecret') printNl.
  (OutlineSandbox template evaluate: '(Smalltalk at: #Meeting) name') printNl.
  "--- données forgées dans le conteneur : refusées par la validation de l'extension"
  r := [Outline fromString: 'Outline title: ''x'' do: [:n | n meeting: ''m'' who: {3}]'] on: OutlineError do: [:e | e messageText].
  r printNl.
  "--- une extension en échec : le chargement échoue, avec le fichier"
  OutlineSandbox addExtension: 'casse.st'.
  r := [Outline fromString: plan] on: OutlineError do: [:e | e messageText].
  r printNl.
  (Smalltalk includesKey: #Casse) printNl.
  OutlineSandbox spec removeExtension: 'casse.st'.
  ((Outline fromString: plan) children size) printNl.
  "--- recette clone + extension (déjà chargée dans l'hôte : seulement dans le modèle)"
  spec := WorldSpec clone.
  spec addLoadedExtension: 'meeting.st'.
  OutlineSandbox spec: spec.
  o := Outline fromString: plan.
  (o children first class == Meeting) printNl.
  (OutlineSandbox template evaluate: 'Smalltalk includesKey: #SessionSecret') printNl.
  (OutlineSandbox template evaluate: 'Smalltalk includesKey: #Desktop') printNl.
  "retour à la recette par défaut"
  OutlineSandbox spec: nil.
  OutlineSandbox spec base printNl
]
