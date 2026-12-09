"Liaisons (plan des domaines, étape 2b) : table de liaisons hors vat (modes, genres, services,
 lien dans l'hôte, figée après le lien), liaison #wrapped (bord) dans la vue d'un vat léger :
 sélecteur permis, refusé, révocation"
Object subclass: BtDocs [
  read: aName [ ^'contenu de ' , aName ]
  names [ ^#('a' 'b') ]
  secret [ ^'secret' ]
]
Eval [
  | try t e v d r |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  '--- table' displayNl.
  d := BtDocs new.
  t := BindingTable new.
  t share: #OrderedCollection; share: #Transcript; define: #Compteur; at: #Limite put: 10; at: #Liste put: OrderedCollection new.
  e := t wrap: d as: #Docs allowing: #(#read: #names).
  t names printNl.
  (t names collect: [:n | t modeOf: n]) printNl.
  (t names collect: [:n | t kindOf: n]) printNl.
  {t modeOf: #Absent. t kindOf: #Absent} printNl.
  t services printNl.
  (try value: [t define: 'texte']) displayNl.
  '--- lien dans l hôte' displayNl.
  t link.
  t isLinked printNl.
  (t bindings collect: [:a | a key]) printNl.
  ((t bindings at: 1) == (StCompiler primGlobalAt: #OrderedCollection create: false)) printNl.
  {(t bindings at: 3) value. (t bindings at: 4) value} printNl.
  ((t bindings at: 6) value read: 'x') printNl.
  (try value: [(t bindings at: 6) value secret]) displayNl.
  (try value: [t define: #Autre]) displayNl.
  (try value: [(BindingTable new share: #PasUneGlobaleBt; yourself) link]) displayNl.
  '--- liaison #wrapped dans la vue d un vat' displayNl.
  v := VatView standard.
  v allowAll: #(#read: #names #secret).
  e := v wrap: d as: #Docs allowing: #(#read: #names) transitive: false.
  {v modeOf: #Docs. v kindOf: #Docs. v modeOf: #OrderedCollection. v kindOf: #OrderedCollection} printNl.
  (v services includes: #Docs) printNl.
  r := Vat light: 'liaisons' view: v.
  ((r evaluate: 'Docs read: ''a.txt''') wait) printNl.
  ((r evaluate: '(Docs secret) catch: [:x | x messageText]') wait) printNl.
  (try value: [(r evaluate: 'Docs secret') wait]) displayNl.
  v revokeEdges.
  (try value: [(r evaluate: 'Docs names') wait]) displayNl.
  r stop
]
