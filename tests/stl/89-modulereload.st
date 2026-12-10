"Rechargement d'un module dans l'hôte : mêmes classes (exportées et privées), formes changées sur
 place et instances migrées, sélecteurs privés refaits, extensions remplacées, refus"
Eval [
  | try d a v1 v2 h p0 |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  d := Domain spawn: (DomainSpec module name: 'rl'; yourself).
  {d supports: #reload. Domain host supports: #reload} printNl.
  v1 := 'Object subclass: RlHelper [ | a | a [ ^a ] a: x [ a := x ] secret [ ^1 ] ]
Object subclass: RlPublic [ | h | init [ h := RlHelper new a: 5; yourself ] helper [ ^h ] answer [ ^h secret + h a ] ]
Integer extend [ rlTwice [ ^self * 2 ] ]
"requires: Integer Object"
"private: RlHelper secret"'.
  a := d link: (Unit named: 'rl' source: v1).
  p0 := RlPublic new init; yourself.
  h := a classNamed: #RlHelper.
  {p0 answer. 3 rlTwice. h new respondsTo: #secret} printNl.
  '--- nouvelle version' displayNl.
  v2 := 'Object subclass: RlHelper [ | a b | a [ ^a ] a: x [ a := x ] b [ ^b ] secret [ ^10 ] ]
Object subclass: RlPublic [ | h | init [ h := RlHelper new a: 5; yourself ] helper [ ^h ] answer [ ^h secret + h a + self extra ] extra [ ^100 ] ]
Object subclass: RlNew [ go [ ^RlHelper new secret ] ]
Integer extend [ rlTwice [ ^self * 3 ] ]
"requires: Integer Object"
"private: RlHelper secret"'.
  (d reload: (Unit named: 'rl' source: v2)) == a ifTrue: ['même instance' displayNl].
  {(a classNamed: #RlHelper) == h. Smalltalk at: #RlPublic. p0 answer. p0 helper b. 3 rlTwice} printNl.
  {RlNew new go. Smalltalk includesKey: #RlHelper. a classNames asArray} printNl.
  {(a symbolFor: 'secret') == #secret. h new respondsTo: #secret. (ClassRegistry moduleNamed: 'rl') == a} printNl.
  '--- par l''instance, retour à v1' displayNl.
  a reload: (Unit named: 'rl' source: v1).
  {p0 answer. 3 rlTwice. p0 respondsTo: #extra} printNl.
  '--- refus' displayNl.
  (try value: [d reload: (Unit named: 'autre' source: v1)]) displayNl.
  (try value: [d reload: (Unit named: 'rl' source: 'Object subclass: RlHelper [ ]
Object subclass: RlPublic [ ]
"requires: Object"')]) displayNl.
  (try value: [d reload: (Unit named: 'rl' source: 'Object subclass: RlHelper [ ]
Object subclass: RlPublic [ ]
Integer extend [ printString [ ^''x'' ] ]
"requires: Integer Object"
"private: RlHelper"')]) displayNl.
  {p0 answer. 3 rlTwice. 3 printString} printNl.
  (try value: [Domain host reload: (Unit named: 'rl' source: v1)]) displayNl.
  '--- arrêt' displayNl.
  d stop.
  {Smalltalk includesKey: #RlPublic. Smalltalk includesKey: #RlNew. 3 respondsTo: #rlTwice} printNl.
  (try value: [d reload: (Unit named: 'rl' source: v1)]) displayNl
]
