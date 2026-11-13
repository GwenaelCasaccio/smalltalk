"Valeur partagée entre processus, modifiée par des opérations atomiques (Object>>instVarAt:compareAndSwap:with: & co)"
Object subclass: AtomicValue [
  | value |
  AtomicValue class >> new [ ^self basicNew setValue: nil ]
  AtomicValue class >> value: v [ ^self basicNew setValue: v ]
  setValue: v [ value := v ]
  value [ ^value ]
  value: v [ value := v ]
  "remplace la valeur par new si elle est identique (==) à old ; vrai si c'est fait"
  compareAndSet: old to: new [ ^self instVarAt: 1 compareAndSwap: old with: new ]
  getAndSet: v [ ^self instVarAt: 1 swap: v ]
  "entiers (SmallIntegers ; débordement : erreur, valeur inchangée)"
  getAndAdd: delta [ ^self instVarAt: 1 fetchAdd: delta ]
  addAndGet: delta [ ^(self instVarAt: 1 fetchAdd: delta) + delta ]
  getAndIncrement [ ^self instVarAt: 1 fetchAdd: 1 ]
  incrementAndGet [ ^(self instVarAt: 1 fetchAdd: 1) + 1 ]
  decrementAndGet [ ^(self instVarAt: 1 fetchAdd: -1) - 1 ]
  "nouvelle valeur = aBlock value: ancienne, recommencé tant qu'un autre processus a changé la
   valeur entre-temps (le bloc peut donc être évalué plusieurs fois) ; rend la nouvelle valeur"
  update: aBlock [
    | old new |
    [old := value. new := aBlock value: old. self compareAndSet: old to: new] whileFalse.
    ^new
  ]
  "comme update:, rend l'ancienne valeur"
  getAndUpdate: aBlock [
    | old |
    [old := value. self compareAndSet: old to: (aBlock value: old)] whileFalse.
    ^old
  ]
  printOn: aStream [ aStream nextPutAll: 'an AtomicValue('; print: value; nextPut: $) ]
]
