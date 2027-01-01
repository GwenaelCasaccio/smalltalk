"Plans : chargement dans un bac à sable (conteneur remis à zéro depuis le modèle propre, scellé,
 limité) ; un fichier hostile par attaque ; l'hôte reste intact"
Eval [
  | load good o deep src |
  Smalltalk at: #SessionSecret put: 'motdepasse'.
  TextView clipboard: 'presse-papiers secret'.
  OutlineSandbox totalMs: 1000.
  load := [:s | [Outline fromString: s. #charge] on: OutlineError do: [:e | e messageText]].
  "--- un plan ordinaire : aller-retour exact, code du fichier évalué (dans le conteneur)"
  good := (Outline title: 'Projet' do: [:n1 |
    n1 section: 'Plan' do: [:n2 |
      n2 task: 'a' do: [:n3 | n3 state: #done; priority: 1; due: (Date year: 2026 month: 11 day: 14); tags: #(#vm)].
      n2 note: 'texte'.
      n2 table: {{'x'. 1}. {nil. 'y'}} do: [:n3 | n3 title: 'T'].
      n2 code: '3+4' language: #smalltalk do: [:n3 | n3 result: '7'].
      n2 checklist: 'c' do: [:n3 | n3 item: 'i' checked: true].
      n2 link: 'l' to: 'f.txt']]) dslString.
  ((Outline fromString: good) dslString = good) printNl.
  ((Outline fromString: 'Outline title: ''x'' do: [:n | 1 to: 3 do: [:i | n task: i printString]]') tasks size) printNl.
  "--- temps : boucle infinie, calcul interminable"
  (load value: '[true] whileTrue. Outline title: ''x''') printNl.
  (load value: 'Outline title: ''x'' do: [:n | [true] whileTrue]') printNl.
  "--- mémoire : Lisp (symboles, compilations ; le quota est vérifié à la fin d'une demande : une
   demande sans fin est arrêtée par le temps), tas du conteneur"
  OutlineSandbox lispQuota: 20000; totalMs: 3000.
  (load value: '1 to: 1000000 do: [:i | (''s'' , i printString) asSymbol]. Outline title: ''x''') printNl.
  "tas du conteneur épuisé : le tableau qui ne tient plus est refusé (erreur ordinaire), après une
   collecte complète qui parcourt les tableaux déjà alloués (d'où le temps plus long), ou le
   conteneur meurt « tas plein » (selon l'objet qui ne tient plus : la taille du noyau en décide) ;
   l'hôte continue. The time limit leaves room for the slower path: when the last array still fits,
   the next exhaustion runs more full cycles and a compaction (#659: a 14 KB smaller kernel took it,
   about twice as long, more than 3 s)"
  OutlineSandbox lispQuota: 8388608; totalMs: 10000.
  ([:r | ((r includesSubstring: 'cannot instantiate with this size') or: [r includesSubstring: 'tas plein'])
      ifTrue: ['outline not loaded: memory exhausted'] ifFalse: [r]]
    value: (load value: '| a | a := OrderedCollection new. [true] whileTrue: [a add: (Array new: 10000)]')) printNl.
  OutlineSandbox totalMs: 1000.
  "--- classes, méthodes, globales : refusées (conteneur scellé)"
  (load value: 'Object subclass: #Evil. Outline title: ''x''') printNl.
  (load value: 'Outline compile: ''title [ ^''''pirate'''' ]''. Outline title: ''x''') printNl.
  (load value: 'Smalltalk at: #Evil put: 1. Outline title: ''x''') printNl.
  (load value: 'Compiler evaluate: ''1''. Outline title: ''x''') printNl.
  "--- entrées-sorties : refusées"
  (load value: 'Fs read: ''/etc/passwd''. Outline title: ''x''') printNl.
  (load value: '(sh run: ''echo pirate''). Outline title: ''x''') printNl.
  "--- données de la session : absentes du conteneur (modèle propre)"
  ((Outline fromString: 'Outline title: (Smalltalk at: #SessionSecret ifAbsent: [''absent''])') title) printNl.
  "le presse-papiers du bureau : la classe TextView n'existe même pas dans le noyau réduit"
  ((Outline fromString: 'Outline title: ((Smalltalk at: #TextView ifAbsent: [nil]) ifNil: [''absente''] ifNotNil: [:c | c clipboard ifNil: [''vide'']])') title) printNl.
  "--- sortie inondée : sans effet sur l'hôte (3 s : ce cas ne teste pas le temps, et les
   collectes de l'hôte comptent dans le temps virtuel du conteneur)"
  OutlineSandbox totalMs: 3000.
  OutlineSandbox outputLimit: 500.
  ((Outline fromString: '1 to: 20 do: [:i | Transcript show: (String new: 100 withAll: $a)]. Outline title: ''x''') title) printNl.
  OutlineSandbox world outputTruncated printNl.
  OutlineSandbox world output size printNl.
  OutlineSandbox outputLimit: 65536.
  OutlineSandbox totalMs: 1000.
  "--- données forgées : refusées par la reconstruction"
  (load value: 'Outline title: ''x'' do: [:n | (n task: ''t'') tags: #(1 2)]') printNl.
  (load value: 'Outline title: ''x'' do: [:n | (n task: ''t'') rawState: #pirate]') printNl.
  (load value: 'Outline title: ''x'' do: [:n | (n section: ''s'') title: 42]') printNl.
  (load value: 'Outline title: ''x'' do: [:n | (n task: ''a'') setId: 5. (n task: ''b'') setId: 5]') printNl.
  (load value: 'Outline title: ''x'' do: [:n | n task: ''a''. n children add: 3]') printNl.
  (load value: 'Outline title: ''x'' do: [:n | (n task: ''t'') due: Object new]') printNl.
  (load value: 'Outline title: ''x'' do: [:n | n link: ''l'' to: #symbole]') printNl.
  (load value: '#(1 2 3)') printNl.
  (load value: '3 +') printNl.
  "--- plafonds : profondeur, nombre de nœuds, taille du source"
  src := WriteStream on: String new.
  src nextPutAll: 'Outline title: ''x'' do: [:n | | p | p := n. 1 to: 40 do: [:i | p := p section: ''s'']]'.
  (load value: src contents) printNl.
  "la même vérification par l'hôte (données produites sans le raccourci du conteneur)"
  o := Outline title: 'x' do: [:n | deep := n. 1 to: 40 do: [:i | deep := deep section: 's']].
  ([OutlineSandbox build: (OutlineSandbox registry encode: o root: #outline). #charge] on: OutlineError do: [:e | e messageText]) printNl.
  o := Outline title: 'x' do: [:n | 1 to: 11 do: [:i | n task: 't']].
  OutlineSandbox maxNodes: 10.
  ([OutlineSandbox build: (OutlineSandbox registry encode: o root: #outline). #charge] on: OutlineError do: [:e | e messageText]) printNl.
  (load value: 'Outline title: ''x'' do: [:n | 1 to: 11 do: [:i | n task: ''t'']]') printNl.
  ((Outline fromString: 'Outline title: ''x'' do: [:n | 1 to: 10 do: [:i | n task: ''t'']]') tasks size) printNl.
  OutlineSandbox maxNodes: 50000.
  OutlineSandbox sourceLimit: 100.
  (load value: (String new: 200 withAll: $ ) , 'Outline title: ''x''') printNl.
  OutlineSandbox sourceLimit: 1048576.
  "--- après les attaques : le conteneur se remet à zéro, l'hôte est intact"
  ((Outline fromString: good) dslString = good) printNl.
  (Smalltalk includesKey: #Evil) printNl.
  (Smalltalk at: #SessionSecret) printNl.
  (Outline new title: 'hôte') title printNl.
  "chargement de confiance : évalué dans l'hôte (voit la session)"
  ((Outline fromTrustedString: 'Outline title: (Smalltalk at: #SessionSecret)') title) printNl
]
