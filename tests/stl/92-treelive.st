"Tree sur des données vivantes (#141) : nœuds recréés à chaque relecture, état suivi par clé
 (keyBlock:), roots:, attrBlock:, selectNode:, expandAll, expandToDepth:"
Object subclass: TlNode [
  | name kids alive |
  TlNode class >> name: s kids: k [ ^self new setName: s kids: k ]
  setName: s kids: k [ name := s. kids := k. alive := true ]
  name [ ^name ]
  kids [ ^kids ]
  alive [ ^alive ]
  dead [ alive := false ]
]
Eval [ | scr show build tree log calls |
  show := [:v :w :h | scr := Screen width: w height: h. v bounds: (Rect x: 0 y: 0 width: w height: h). v drawOnScreen: scr. scr lines].
  "chaque appel recrée tout l'arbre : objets neufs, mêmes noms"
  build := [:extra | {TlNode name: 'sup' kids: {TlNode name: 'a' kids: #(). TlNode name: 'b' kids: {TlNode name: 'b1' kids: #()}} , extra}].
  tree := Tree roots: (build value: #()) children: [:x | x kids].
  tree labelBlock: [:x | x name].
  tree keyBlock: [:x | x name].
  (show value: tree value: 12 value: 5) printNl.
  tree handleKey: Key right.
  tree handleKey: Key down. tree handleKey: Key down.
  tree handleKey: Key right.
  tree selectedNode name printNl.
  (show value: tree value: 12 value: 5) printNl.
  "relecture : nœuds neufs, un enfant de plus ; dépliage et nœud courant gardés"
  log := OrderedCollection new.
  tree on: #highlighted do: [:m | log add: m data name].
  tree roots: (build value: {TlNode name: 'c' kids: #()}).
  tree selectedNode name printNl.
  (show value: tree value: 12 value: 6) printNl.
  log printNl.
  tree expandedKeys asSortedCollection asArray printNl.
  "nœud courant disparu : le curseur reste dans les bornes"
  tree roots: {TlNode name: 'sup' kids: #()}.
  tree rows size printNl.
  tree selectedNode name printNl.
  "selectNode:, attributs, expandAll et expandToDepth:"
  tree roots: (build value: #()).
  tree keyBlock: [:x | x name].
  tree expandedKeys printNl.
  tree expandToDepth: 1.
  (tree rows collect: [:r | (r at: 1) name]) asArray printNl.
  tree expandAll.
  (tree rows collect: [:r | (r at: 1) name]) asArray printNl.
  (tree selectNode: (TlNode name: 'b1' kids: #())) printNl.
  tree selectedNode name printNl.
  (tree selectNode: (TlNode name: 'zz' kids: #())) printNl.
  tree attrBlock: [:x | x alive ifTrue: [nil] ifFalse: [Attr fg: 1]].
  ((tree roots first kids at: 1) dead; yourself) name printNl.
  show value: tree value: 12 value: 5.
  {(scr attrAtX: 2 y: 1) = (scr attrAtX: 2 y: 2). (scr attrAtX: 2 y: 1) = (Attr fg: 1)} printNl.
  "sans keyBlock : identité"
  calls := 0.
  tree := Tree roots: {#(1 2). #(3)} children: [:x | calls := calls + 1. x isArray ifTrue: [x] ifFalse: [#()]].
  tree leafBlock: [:x | x isArray not].
  tree handleKey: Key right.
  tree rows size printNl.
  tree roots: {#(1 2). #(3)}.
  tree rows size printNl.
  tree handleKey: Key right.
  tree roots: tree roots.
  tree rows size printNl
]
