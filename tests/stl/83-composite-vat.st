"Classes par composition, étape 7 : vats légers — un composite de l'hôte s'emploie dans un vat ;
 monter, remonter, changer un composant (par classe ou par instance) y est refusé sans rien changer."
Component subclass: Plain [
  | text |
  text [ ^text ]
  text: s [ text := s ]
  render [ ^text ]
]
Component subclass: Loud [
  | text |
  text [ ^text ]
  text: s [ text := s ]
  render [ ^text asUppercase ]
]
Eval [
  | cls v done p r a |
  cls := Composite named: #Memo components: {#look -> Plain}.
  a := cls new text: 'host'; yourself.
  v := Vat light: 'notes'.
  done := Semaphore new.
  p := v newProcess: [| try n |
    try := [:blk | [blk value. 'accepted'] on: Error do: [:e | e class name]].
    n := cls new text: 'vat'; yourself.
    r := OrderedCollection new.
    r add: n render; add: (n class == cls); add: n basicClass name.
    r add: (try value: [Composite named: #Other components: {#look -> Plain}]).
    r add: (try value: [cls replace: #look with: Loud]).
    r add: (try value: [n replaceComponent: #look with: Loud]).
    r add: (try value: [Plain compile: 'shout [ ^text , ''!'' ]']).
    r add: n render.
    done signal].
  p resume. done wait.
  r asArray printNl.
  {Smalltalk includesKey: #Other. cls layout componentAt: #look. cls layout variants size. Plain includesSelector: #shout. a render} printNl
]
