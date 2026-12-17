"Typage, épique #258, étape 6 : envois lointains vérifiés. Un mandataire typé par ce qu'il désigne
 (EventualRef<T> rendu par eventual, FarRef<T>, LightRef<T>, Promise<T>) : un envoi hors de son
 protocole est vérifié contre T (sélecteur inconnu, argument contraire) et rend Promise<R> ;
 les messages du mandataire gardent les leurs ; un mandataire sans type désigné n'est pas vérifié"
Object subclass: FarAcct [
  balance [ <returns: 'Integer'> ^0 ]
  deposit: n [ <arg: #n type: 'Integer'> <returns: 'Integer'> ^n ]
]
Object subclass: FarUse [
  ok: a [ <arg: #a type: 'FarAcct'> ^a eventual deposit: 3 ]
  bad: a [ <arg: #a type: 'FarAcct'> ^a eventual depositt: 3 ]
  badArg: a [ <arg: #a type: 'FarAcct'> ^a eventual deposit: 'x' ]
  far: r [ <arg: #r type: 'FarRef<FarAcct>'> ^(r balance) wait + 1 ]
  farBad: r [ <arg: #r type: 'FarRef<FarAcct>'> ^r nope ]
  light: r [ <arg: #r type: 'LightRef<FarAcct>'> ^r deposit: nil ]
  pipe: r [ <arg: #r type: 'Promise<FarAcct>'> ^r balance ]
  waited: r [ <arg: #r type: 'Promise<FarAcct>'> ^r wait balance + 1 ]
  loose: r [ <arg: #r type: 'FarRef'> ^r anything ]
  proto: r [ <arg: #r type: 'Promise<FarAcct>'> ^r printString ]
]
Eval [
  | env show |
  env := TypeEnvironment standard.
  (TypeChecker checkClass: FarUse) do: [:p | p printNl].
  "types des valeurs : promesse du résultat, chaînage, valeur attendue"
  show := [:src | | best |
    best := nil.
    (TypeChecker typeMapOf: src in: FarUse) spans do: [:sp |
      (sp kind == #send and: [best isNil or: [sp stop - sp start > (best stop - best start)]]) ifTrue: [best := sp]].
    best isNil ifTrue: ['-'] ifFalse: [best type printString]].
  (show value: 'm: a [ <arg: #a type: ''FarAcct''> ^(a eventual deposit: 3) ]') displayNl.
  (show value: 'm: r [ <arg: #r type: ''Promise<FarAcct>''> ^(r balance) ]') displayNl.
  (show value: 'm: r [ <arg: #r type: ''Promise<FarAcct>''> ^(r wait) ]') displayNl.
  (show value: 'm: r [ <arg: #r type: ''FarRef<FarAcct>''> ^(r deposit: 1) ]') displayNl.
]
