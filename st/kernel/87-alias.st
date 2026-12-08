"Alias : `alias name: 'll' is: [ls all]` crée la globale ll qui évalue le bloc ; avec arguments : `greet value: 'x'`"
Command subclass: Alias [
  | block |
  Names := OrderedCollection new.
  helpText [ ^'alias name: ''ll'' is: [ls all]   define a global command (use it as ll, or ll value: x for blocks with arguments)
  alias remove: ''ll''                  forget an alias
  alias                                 list the aliases' ]
  setBlock: aBlock [ block := aBlock ]
  value [ ^block isNil ifTrue: [Names asArray] ifFalse: [block value] ]
  value: a [ ^block value: a ]
  value: a value: b [ ^block value: a value: b ]
  name: aString is: aBlock [
    (Names includes: aString) ifFalse: [Names add: aString].
    Smalltalk at: aString put: (Alias new setBlock: aBlock).
    ^aString
  ]
  remove: aString [
    Smalltalk at: aString put: nil.
    Names := Names reject: [:n | n = aString].
    ^aString
  ]
]

Eval [ Smalltalk at: 'alias' put: Alias new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Command OrderedCollection Smalltalk"
