"Plans : DSL (constructeurs, écriture canonique, chargement par évaluation, aller-retour)"
OutlineNode subclass: Quote [
  | text author |
  Quote class >> text: t author: a [ ^self new setText: t author: a ]
  setText: t author: a [ text := t. author := a ]
  title [ ^text ]
  author [ ^author ]
  kind [ ^#quote ]
  dslCreation [ ^{'quote:'. text. 'by:'. author} ]
]
OutlineNode extend [
  quote: t by: a [ ^self quote: t by: a do: nil ]
  quote: t by: a do: aBlock [ ^self build: (Quote text: t author: a) do: aBlock ]
]
Eval [
  | o t text again big r src n |
  o := Outline title: 'Projet VM' do: [:n1 |
    n1 section: 'Plan' do: [:n2 |
      t := n2 task: 'Étape 1' do: [:n3 | n3 state: #done; priority: 2; tags: #(#vm #'à faire')].
      n2 task: 'Étape 2' do: [:n3 | n3 due: -3. n3 task: 'Sous-tâche'].
      n2 note: 'texte
avec l''apostrophe'.
      n2 checklist: 'Courses' do: [:n3 | n3 item: 'lait' checked: true. n3 item: 'pain' checked: false].
      n2 table: {{'banc'. 'avant'}. {'loop'. nil}} do: [:n3 | n3 title: 'Mesures'].
      n2 code: '3 + 4' language: #smalltalk do: [:n3 | n3 result: '7'].
      n2 link: 'voir étape 1' to: t id.
      n2 link: 'notes' to: 'notes.st'].
    n1 quote: 'Simple is beautiful' by: 'anonyme'].
  text := o dslString.
  text displayString displayNl.
  "--- aller-retour : relire puis réécrire donne le même texte"
  "le plan contient un genre défini par ce programme (Quote), absent du modèle des conteneurs :
   le bac à sable le refuse ; le chargement de confiance (évaluation dans l'hôte) le lit"
  ([Outline fromString: text] on: OutlineError do: [:e | e messageText]) printNl.
  again := Outline fromTrustedString: text.
  (again dslString = text) printNl.
  (again allNodes size = o allNodes size) printNl.
  ((again allNodes collect: [:x | x kind]) asArray = (o allNodes collect: [:x | x kind]) asArray) printNl.
  "le lien vise toujours le bon nœud ; seuls les nœuds visés gardent un id:"
  ((again allNodes detect: [:x | x isLink and: [x isInternal]]) resolve title) printNl.
  (text occurrencesOfString: ' id: ') printNl.
  "un nouveau nœud reçoit un identifiant neuf"
  ((again add: (Note text: 'x')) id > 1) printNl.
  (again tasks collect: [:x | x state]) asArray printNl.
  ((again allNodes detect: [:x | x kind == #quote]) author) printNl.
  "--- workflow propre au plan : écrit, relu"
  o workflow: (TaskWorkflow states: #(#idee #fait) done: #(#fait)).
  t state: #fait.
  again := Outline fromTrustedString: o dslString.
  again workflow states printNl.
  (again tasks first state) printNl.
  (o dslString splitLines detect: [:l | (l indexOfSubstring: 'workflow') > 0] ifNone: ['?']) displayNl.
  "--- le fichier peut contenir du code : évalué, puis réécrit en valeurs"
  again := Outline fromString: 'Outline title: ''calcul'' , ''é'' do: [:n1 |
    1 to: 3 do: [:i | n1 task: ''t'' , i printString do: [:n2 | n2 priority: i * 2]]]'.
  again dslString displayNl.
  "--- longues listes : découpées en blocs in: (limite de littéraux d'un bloc)"
  big := Outline title: 'gros'.
  1 to: 300 do: [:i | big task: 'tâche ' , i printString].
  again := Outline fromString: big dslString.
  again tasks size printNl.
  (again tasks last title) printNl.
  (again dslString = big dslString) printNl.
  OutlineWriter chunkSize: 2.
  n := Outline title: 'petit' do: [:n1 | n1 note: 'a'. n1 note: 'b'. n1 note: 'c'. n1 note: 'd'. n1 note: 'e'].
  n dslString displayNl.
  ((Outline fromString: n dslString) allNodes size) printNl.
  OutlineWriter chunkSize: 40.
  "--- fichiers (MemFs)"
  o saveTo: 'projet.st'.
  ((Outline loadTrusted: 'projet.st') dslString = o dslString) printNl.
  "--- erreurs"
  r := [Outline fromString: '3 + 4'] on: OutlineError do: [:e | e messageText].
  r printNl.
  r := [Outline fromString: 'Outline title: ''x'' do: [:n1 | n1 task: ]'] on: OutlineError do: [:e | e messageText].
  r printNl.
  r := [(Outline title: 'x' do: [:n1 | n1 task: 'a' do: [:n2 | n2 due: Object new]]) dslString]
    on: OutlineError do: [:e | e messageText].
  r printNl.
  r := [Outline load: 'absent.st'] on: FileError do: [:e | #absent].
  r printNl.
  "plan vide"
  (Outline title: 'vide') dslString displayNl.
  ((Outline fromString: (Outline title: 'vide') dslString) title) printNl
]
