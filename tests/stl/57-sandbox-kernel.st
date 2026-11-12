"Noyau réduit du bac à sable (OutlineSandbox kernelFiles) : se charge seul dans un monde démarré à
 vide ; plans, DSL et conversion en données y fonctionnent ; les classes système en sont absentes"
Eval [
  | w src data |
  OutlineSandbox kernelFiles size printNl.
  w := World bootFrom: OutlineSandbox kernelFiles size: 2097152.
  "absents (un nom cité par le code y est au plus une globale nil) : fichiers, terminal, shell,
   jobs, bureau, conteneurs, compilateur"
  (#(#Fs #Terminal #Job #Desktop #World #Compiler #Changes #OutlineTool)
    collect: [:n | w evaluate: '(Smalltalk at: #' , n , ' ifAbsent: [nil]) isNil']) printNl.
  (w evaluate: 'Smalltalk isInContainer') printNl.
  "plans : DSL et conversion en données, comme dans le conteneur cloné"
  src := (Outline title: 'Projet' do: [:n1 |
    n1 section: 'Plan' do: [:n2 |
      n2 task: 'a' do: [:n3 | n3 state: #done; priority: 1; due: (Date year: 2026 month: 11 day: 14); tags: #(#vm)].
      n2 note: 'texte'.
      n2 table: {{'x'. 1}. {nil. 'y'}}.
      n2 code: '3+4' language: #smalltalk.
      n2 link: 'l' to: 'f.txt']]) dslString.
  data := w evaluate: 'OutlineSandbox encodeOutline: ([' , src , '] value)'.
  ((OutlineSandbox build: data) dslString = src) printNl.
  "dates sans l'heure murale : Date today échoue proprement"
  (w evaluate: '(Date fromString: ''2024-02-29'') printString') printNl.
  ([w evaluate: 'Date today'] on: WorldError do: [:e | #refuse]) printNl.
  "les littéraux viennent du noyau de base (plus de Changes)"
  (w evaluate: '#(''l''''apostrophe'' #at:put: #''a b'') collect: [:x | x outlineLiteral]') printNl.
  (Changes literal: 'l''a') printNl.
  (Changes symbolLiteral: #'a b') printNl
]
