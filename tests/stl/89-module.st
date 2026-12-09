"Modules (plan des domaines, étape 6) : préréglage module, une unité liée dans l'hôte avec sa table
 de symboles ; exports, classes et sélecteurs privés, extensions refusées sauf overrides:, retrait"
Eval [
  | try d e r a b |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  '--- un module, des privés' displayNl.
  d := Domain spawn: (DomainSpec module name: 'm1'; yourself).
  {d preset. d state. d supports: #symbols. d supports: #blocks. d supports: #evaluate} printNl.
  a := d link: (Unit named: 'ma' source: 'Object subclass: MaHelper [ secret [ ^41 ] ]
Object subclass: MaPublic [ answer [ ^MaHelper new secret + 1 ] ]
"requires: Object"
"private: MaHelper secret"').
  a classNames printNl.
  {Smalltalk includesKey: #MaPublic. Smalltalk includesKey: #MaHelper. MaPublic new answer} printNl.
  {(a classNamed: #MaHelper) new respondsTo: #secret. (a symbolFor: 'secret') == #secret. (a symbolFor: 'answer') == #answer} printNl.
  (try value: [(a classNamed: #MaHelper) new secret]) displayNl.
  '--- deux modules, mêmes noms privés' displayNl.
  e := Domain spawn: (DomainSpec module name: 'm2'; yourself).
  b := e link: (Unit named: 'mb' source: 'Object subclass: MaHelper [ secret [ ^99 ] ]
Object subclass: MbPublic [ answer [ ^MaHelper new secret ] ]
"requires: Object"
"private: MaHelper secret"').
  {MaPublic new answer. MbPublic new answer. (a classNamed: #MaHelper) == (b classNamed: #MaHelper)} printNl.
  '--- extensions' displayNl.
  d link: (Unit named: 'mc' source: 'Integer extend [ domTwice [ ^self * 2 ] ]
"requires: Integer"').
  (21 domTwice) printNl.
  (try value: [e link: (Unit named: 'md' source: 'Integer extend [ domTwice [ ^self * 3 ] ]
"requires: Integer"')]) displayNl.
  (21 domTwice) printNl.
  r := e link: (Unit named: 'me' source: 'Integer extend [ domTwice [ ^self * 3 ] ]
"requires: Integer"
"overrides: domTwice"').
  (21 domTwice) printNl.
  r unlink.
  (21 domTwice) printNl.
  e link: (Unit named: 'mf' source: 'String extend [ domShout [ ^self asUppercase ] ]
Object subclass: MfUser [ go [ ^''abc'' domShout ] ]
"requires: Object String"
"private: domShout"').
  {MfUser new go. 'abc' respondsTo: #domShout} printNl.
  '--- requis' displayNl.
  (try value: [d link: (Unit named: 'mg' source: 'Object subclass: MgX [ ]')]) displayNl.
  (try value: [d link: (Unit named: 'mh' source: 'Object subclass: MhX [ ]
"requires: Object PasLa"')]) displayNl.
  (try value: [d link: (Unit named: 'mi' source: 'Object subclass: MiX [ go [ ^Transcript ] ]
"requires: Object"')]) displayNl.
  (try value: [d link: (Unit named: 'mj' source: 'Object subclass: MaPublic [ ]
"requires: Object"')]) displayNl.
  '--- rapport et arrêt' displayNl.
  (d report at: #units) printNl.
  d stop.
  {d state. d stopReason. Smalltalk includesKey: #MaPublic. 21 respondsTo: #domTwice} printNl.
  (try value: [d evaluate: '1']) displayNl.
  e stop.
  {Smalltalk includesKey: #MbPublic. Smalltalk includesKey: #MfUser} printNl
]
