"Plans : exports texte, Markdown, HTML, Org ; registre de formats ; outil et commande"
OutlineNode subclass: Quote [
  | text |
  Quote class >> text: t [ ^self new setText: t ]
  setText: t [ text := t ]
  title [ ^text ]
  kind [ ^#quote ]
  outlineLabel [ ^'« ' , text , ' »' ]
  dslCreation [ ^{'quote:'. text} ]
]
OutlineNode extend [ quote: t [ ^self build: (Quote text: t) do: nil ] ]
OutlineExporter subclass: TitlesExporter [
  TitlesExporter class >> extension [ ^'titres' ]
  TitlesExporter class >> label [ ^'titres' ]
  visitNode: n [ (n isOutline or: [n title isEmpty]) ifFalse: [out nextPutAll: n title. self nl]. self childrenOf: n ]
]
Eval [
  | o t d s tool fmt |
  o := Outline title: 'Projet <VM> & co' do: [:n1 |
    n1 section: 'Plan' do: [:n2 |
      t := n2 task: 'Étape 1' do: [:n3 | n3 state: #done; priority: 1; tags: #(#vm)].
      n2 task: 'Étape 2' do: [:n3 |
        n3 state: #doing; due: (Date year: 2026 month: 11 day: 14).
        n3 task: 'Sous-tâche'.
        n3 note: 'détail
sur deux lignes'].
      n2 checklist: 'Courses' do: [:n3 | n3 item: 'lait' checked: true. n3 item: 'pain | beurre' checked: false]].
    n1 note: 'Une note avec <balise> & "guillemets".'.
    n1 table: {{'banc'. 'avant'}. {'loop'. 1280}. {'fib'. nil}} do: [:n2 | n2 title: 'Mesures'].
    n1 code: '3 + 4' language: #smalltalk do: [:n2 | n2 result: '7'].
    n1 link: 'voir étape 1' to: t id.
    n1 link: 'notes' to: 'notes.txt'.
    n1 add: (Quote text: 'Simple')].
  OutlineExporter formatNames printNl.
  #(#text #markdown #html #org) do: [:f |
    ('===== ' , f) displayNl.
    (o exportAs: f) displayString displayNl].
  "--- registre : un format ajouté"
  OutlineExporter register: #titres class: TitlesExporter.
  (o exportAs: #titres) displayNl.
  fmt := [o exportAs: #pdf] on: OutlineError do: [:e | e messageText].
  fmt printNl.
  "--- fichiers (MemFs), commande des shells"
  Fs mkdir: '/x'. Fs chdir: '/x'.
  "le fichier est relu par le bac à sable : sans le genre Quote (défini par ce programme)"
  o children last remove.
  o saveTo: '/x/projet.st'.
  (o exportAs: #markdown to: '/x/projet.md') printNl.
  ((Fs read: '/x/projet.md') = (o exportAs: #markdown)) printNl.
  ((outline export: 'projet.st' as: #org) = (o exportAs: #org)) printNl.
  (outline export: 'projet.st' as: #html to: 'projet.html') printNl.
  ((Fs read: '/x/projet.html') indexOfSubstring: '<h1>Projet &lt;VM&gt; &amp; co</h1>') > 0 ifTrue: ['html ok' displayNl].
  "--- outil : Plan ▸ Exporter ▸"
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  tool := OutlineTool openIn: d file: 'projet.st'.
  ((tool menuEntries detect: [:e | e key = 'Plan']) value detect: [:e | e key = 'Exporter']) value
    do: [:e | e key displayNl].
  tool exportAs: #org.
  d handleEvent: Key enter.
  d message printNl.
  ((Fs read: '/x/projet.org') = (tool outline exportAs: #org)) printNl.
  "plan vide"
  (Outline title: 'vide') exportAs: #markdown.
  ((Outline title: 'vide') exportAs: #markdown) printNl.
  ((Outline title: 'vide') exportAs: #text) printNl
]
