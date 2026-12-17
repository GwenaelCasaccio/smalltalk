"Typage, épique #279, étape 3 : usages. En mode proposition, une classe proposée qui ne comprend
 pas un message envoyé à l'argument ou à la variable est retirée (réduite) ; plus rien : abandon
 (any) ; plusieurs classes : leur superclasse commune si elle comprend tout (généralisée). Le mode
 normal ne change pas."
Object subclass: UsBase [ usBar [ ^1 ] ]
UsBase subclass: UsC [ ]
UsBase subclass: UsD [ ]
Object subclass: UsA [ usFoo [ ^2 ] ]
Object subclass: UsB [ ]
"classe abstraite : le sélecteur est dans chaque sous-classe"
Object subclass: UsAbs [ ]
UsAbs subclass: UsE [ usBaz [ ^1 ] ]
UsAbs subclass: UsF [ usBaz [ ^2 ] ]
Object subclass: UsUser [
  | owner other |
  usReduce: x [ ^x usFoo ]
  usDrop: x [ ^x usFoo ]
  usGeneral: x [ ^x usBar ]
  usUnused: x [ ^x ]
  usAbstract: x [ ^x usBaz ]
  "classe testée : aucun protocole requis"
  usTested: x [ x isString ifTrue: [^x size]. ^x usFoo ]
  usSetOwner: x [ owner := x ]
  usSetOther: x [ other := x ]
  usOwner [ ^owner usFoo ]
  run [
    self usReduce: UsA new; usReduce: UsB new.
    self usDrop: UsB new.
    self usGeneral: UsC new; usGeneral: UsD new.
    self usUnused: UsC new; usUnused: UsD new.
    self usAbstract: UsE new; usAbstract: UsF new.
    self usTested: 'a'; usTested: UsA new.
    self usSetOwner: UsA new; usSetOwner: UsB new.
    self usSetOther: UsC new; usSetOther: nil
  ]
]
Eval [
  | f all |
  all := {UsBase. UsC. UsD. UsA. UsB. UsAbs. UsE. UsF. UsUser}.
  f := TypeFacts on: all.
  f beOptimistic; run.
  #(#usReduce: #usDrop: #usGeneral: #usUnused: #usAbstract: #usTested: #usSetOwner:) do: [:s | Transcript showCr: s , ' ' , (f argTypesOf: UsUser >> s) printString].
  Transcript showCr: 'owner ' , (f ivarTypeNamed: 'owner' in: UsUser) printString.
  Transcript showCr: 'other ' , (f ivarTypeNamed: 'other' in: UsUser) printString.
  f anyOriginReport displayNl.
  "mode normal : rien de réduit"
  f := TypeFacts on: all.
  f run.
  Transcript showCr: 'normal ' , (f argTypesOf: UsUser >> #usReduce:) printString
]
