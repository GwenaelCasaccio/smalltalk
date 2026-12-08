"Valeur partagée entre processus, modifiée par des opérations atomiques (Object>>instVarAt:compareAndSwap:with: & co)"
Object subclass: AtomicValue [
  | value |
  "AtomicValue<T> (vérificateur de types) : la valeur, T ou nil"
  AtomicValue class >> classTypes [ <typeParams: 'T'> <ivar: #value type: 'T | nil'> ]
  AtomicValue class >> new [ <returns: 'instance'> ^self basicNew setValue: nil ]
  AtomicValue class >> value: v [ <args: #('any') returns: 'instance'> ^self basicNew setValue: v ]
  setValue: v [ <args: #('T | nil') returns: 'self'> value := v ]
  value [ <returns: 'T | nil'> ^value ]
  value: v [ <args: #('T | nil') returns: 'self'> value := v ]
  "remplace la valeur par new si elle est identique (==) à old ; vrai si c'est fait"
  compareAndSet: old to: new [ <args: #('T | nil' 'T | nil') returns: 'Boolean'> ^self instVarAt: 1 compareAndSwap: old with: new ]
  getAndSet: v [ <args: #('T | nil') returns: 'T | nil'> ^self instVarAt: 1 swap: v ]
  "entiers (SmallIntegers ; débordement : erreur, valeur inchangée)"
  getAndAdd: delta [ <args: #('Integer') returns: 'Integer'> ^self instVarAt: 1 fetchAdd: delta ]
  addAndGet: delta [ <args: #('Integer') returns: 'Integer'> ^(self instVarAt: 1 fetchAdd: delta) + delta ]
  getAndIncrement [ <returns: 'Integer'> ^self instVarAt: 1 fetchAdd: 1 ]
  incrementAndGet [ <returns: 'Integer'> ^(self instVarAt: 1 fetchAdd: 1) + 1 ]
  decrementAndGet [ <returns: 'Integer'> ^(self instVarAt: 1 fetchAdd: -1) - 1 ]
  "nouvelle valeur = aBlock value: ancienne, recommencé tant qu'un autre processus a changé la
   valeur entre-temps (le bloc peut donc être évalué plusieurs fois) ; rend la nouvelle valeur"
  update: aBlock [ <args: #('[:(T | nil) | T | nil]') returns: 'T | nil'>
    | old new |
    [old := value. new := aBlock value: old. self compareAndSet: old to: new] whileFalse.
    ^new
  ]
  "comme update:, rend l'ancienne valeur"
  getAndUpdate: aBlock [ <args: #('[:(T | nil) | T | nil]') returns: 'T | nil'>
    | old |
    [old := value. self compareAndSet: old to: (aBlock value: old)] whileFalse.
    ^old
  ]
  printOn: aStream [ <args: #('Stream')> aStream nextPutAll: 'an AtomicValue('; print: value; nextPut: $) ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Object"
