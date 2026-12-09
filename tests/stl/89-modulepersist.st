"Modules et persistance (plan des domaines, étape 7) : une classe privée d'un module lié s'écrit
 'unité::Classe' dans la base objet et se relit tant que le module est lié ; un sélecteur privé est
 refusé ; deux modules aux mêmes noms privés restent distincts"
Eval [
  | try d e a b db p q pt |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  d := Domain spawn: (DomainSpec module name: 'p1'; yourself).
  a := d link: (Unit named: 'pm' source: 'Object subclass: PmPoint [ | x | x [ ^x ] x: v [ x := v ] pmTag [ ^#pmTag ] ]
Object subclass: PmBox [ PmBox class >> point: v [ ^PmPoint new x: v; yourself ] PmBox class >> tag [ ^#pmTag ] ]
"requires: Object"
"private: PmPoint pmTag"').
  e := Domain spawn: (DomainSpec module name: 'p2'; yourself).
  b := e link: (Unit named: 'pn' source: 'Object subclass: PmPoint [ | x | x [ ^x ] x: v [ x := v ] ]
Object subclass: PnBox [ PnBox class >> point: v [ ^PmPoint new x: v; yourself ] ]
"requires: Object"
"private: PmPoint"').
  '--- noms' displayNl.
  p := a classNamed: #PmPoint.
  q := b classNamed: #PmPoint.
  {ClassRegistry persistentNameOf: p. ClassRegistry persistentNameOf: q. ClassRegistry persistentNameOf: PmBox.
    ClassRegistry persistentNameOf: OrderedCollection} printNl.
  {(ClassRegistry classNamed: 'pm::PmPoint') == p. (ClassRegistry classNamed: 'pn::PmPoint') == q.
    ClassRegistry classNamed: 'PmPoint'. ClassRegistry classNamed: 'zz::PmPoint'} printNl.
  (try value: [(Domain spawn: DomainSpec module) link: (Unit named: 'pm' source: '"requires: Object"')]) displayNl.
  '--- base objet' displayNl.
  db := ObjectDB open: '/mods'.
  db transaction: [
    db at: #a put: (PmBox point: 3).
    db at: #b put: (PnBox point: 4).
    db at: #sym put: #pmTag].
  (try value: [db transaction: [db at: #bad put: {PmBox tag}]]) displayNl.
  db close.
  db := ObjectDB open: '/mods'.
  pt := db at: #a.
  {pt class == p. pt x. (db at: #b) class == q. (db at: #b) x. db at: #sym} printNl.
  (db includesKey: #bad) printNl.
  db close.
  db := ObjectDB open: '/modclasses'.
  db transaction: [db at: #classes put: {p. q class. PmBox}].
  db close.
  db := ObjectDB open: '/modclasses'.
  ((db at: #classes) collect: [:c | c == p or: [c == q class or: [c == PmBox]]]) printNl.
  db close.
  '--- module retiré' displayNl.
  d stop.
  {ClassRegistry classNamed: 'pm::PmPoint'. ClassRegistry moduleNamed: 'pm'. (ClassRegistry classNamed: 'pn::PmPoint') == q} printNl.
  db := ObjectDB open: '/mods'.
  (try value: [(db at: #a) class name]) displayNl.
  (try value: [(db at: #b) x]) displayNl.
  db close.
  db := ObjectDB open: '/modclasses'.
  (try value: [db at: #classes]) displayNl.
  db close.
  e stop.
  ClassRegistry modules size printNl
]
