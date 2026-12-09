"Contextes anciens oubliés par la collecte mineure quand ils ne désignent plus de jeune (plan
 « mémoire », étape 8.3) : une pile profonde promue n'est plus reparcourue à chaque mineure ; un
 contexte ancien redevenu actif (retour), ou écrit par un bloc (variable englobante), est mémorisé
 de nouveau : les objets jeunes qu'il reçoit survivent"
Object subclass: OldCtx [
  OldCtx class >> down: n keep: aBlock [ | mine |
    "chaque niveau garde un objet neuf ; le fond alloue assez pour plusieurs collectes mineures"
    mine := Array with: n with: n printString.
    n = 0
      ifTrue: [1 to: 100000 do: [:i | Array new: 4]. aBlock value: n]
      ifFalse: [self down: n - 1 keep: aBlock].
    "retour dans un contexte ancien : objet neuf rangé dans une variable temporaire, puis contrôlé
     après d'autres collectes"
    mine := Array with: n with: n printString.
    1 to: 50 do: [:i | Array new: 4].
    ^((mine at: 1) = n and: [(mine at: 2) = n printString]) ifTrue: [1] ifFalse: [0] ]
  OldCtx class >> outer: n [ | box ok |
    "variable englobante écrite par un bloc appelé au fond d'une récursion, après des collectes"
    box := nil.
    ok := self down: n keep: [:k | box := Array with: 'neuf' copy with: k].
    1 to: 100000 do: [:i | Array new: 4].
    ^{ok. (box at: 1) = 'neuf'. box at: 2} ]
]
Eval [ | r |
  r := OldCtx outer: 3000.
  r printNl.
  ((Smalltalk gcStats at: #minorCollections) > 0) printNl
]
