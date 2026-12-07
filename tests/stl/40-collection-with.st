"with:/withAll: pour toutes les collections, Dictionary add:, Behavior >>"
Eval [
  {(Set with: 1 with: 2 with: 1) asSortedCollection asArray.
   (IdentitySet withAll: #(1 2 2)) size.
   OrderedCollection withAll: #(1 2).
   Array withAll: (OrderedCollection with: 3 with: 4).
   String withAll: 'ab'.
   Array withAll: #().
   (Set with: 1 with: 2 with: 3 with: 4) size.
   (Dictionary with: 1 -> 2 with: 3 -> 4) keys asSortedCollection asArray.
   (Dictionary new add: #a -> 1; yourself) at: #a} printNl.
  {(Object >> #printString) selector. (Object >> #printString) methodClass.
   [Object >> #zork] on: Error do: [:e | e messageText]} printNl
]
