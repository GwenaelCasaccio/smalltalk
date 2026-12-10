"Classes de module et journaux : une méthode compilée plus tard dans une classe d'un module se
 compile dans sa vue ; le journal des changements la note sous le nom persistant (unité::Classe) et
 note les liens, rechargements et arrêts des modules, rejoués dans l'ordre ; empreintes des classes
 privées distinctes de leurs homonymes"
Eval [
  | try d a box text v1 v2 shared |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  Fs mkdir: '/t'.
  ChangeLog path: '/t/changes.st'.
  ChangeLog clear.
  ChangeLog enabled: true.
  v1 := 'Object subclass: McBox [ | v | v: x [ v := x ] secret [ ^v ] ]
Object subclass: McPub [ make [ ^McBox new v: 4; yourself ] ]
"requires: Object"
"private: McBox secret"'.
  v2 := 'Object subclass: McBox [ | v | v: x [ v := x ] secret [ ^v + 1 ] ]
Object subclass: McPub [ make [ ^McBox new v: 4; yourself ] ]
"requires: Object"
"private: McBox secret"'.
  d := Domain spawn: (DomainSpec module name: 'journal'; yourself).
  a := d link: (Unit named: 'mc' source: v1).
  d reload: (Unit named: 'mc' source: v2).
  box := a classNamed: #McBox.
  '--- compilation dans une classe du module' displayNl.
  box compile: 'twice [ ^self secret * 2 ]'.
  McPub compile: 'go [ ^self make twice ]'.
  {McPub new go. box new respondsTo: #twice. box linkedModule == a. McPub linkedModule == a. Object linkedModule} printNl.
  (try value: [box compile: 'bad [ ^PasLa ]']) displayNl.
  {box changeLogName. box class changeLogName. McPub changeLogName} printNl.
  box removeSelector: (a symbolFor: 'twice').
  box compile: 'twice [ ^self secret * 3 ]'.
  '--- empreintes' displayNl.
  ChangeLog enabled: false.
  shared := Object subclass: #McBox.
  shared instanceVariableNames: 'v'.
  ChangeLog enabled: true.
  {(ClassShape digestOf: box) = (ClassShape digestOf: shared). (ClassShape of: box) name. (ClassCode digestOf: box) = (ClassCode digestOf: shared)} printNl.
  {(ClassShape of: Object) name. ClassShape hashNameOf: box class} printNl.
  Smalltalk primRemoveKey: 'McBox' mirror: StructureMirror system.
  '--- journal' displayNl.
  text := ChangeLog contents.
  ((text splitLines select: [:l | l startsWith: 'Eval']) collect: [:l | l copyFrom: 1 to: (l size min: 42)]) do: [:l | l displayNl].
  (text endsWith: 'McBox extend [
twice [ ^self secret * 3 ]
]
'' named: ''mc'' domain: ''journal'' ]
') printNl.
  d stop.
  ChangeLog enabled: false.
  (ChangeLog contents endsWith: 'Changes unlinkModules: #(''mc'' ) ]
') printNl.
  {Smalltalk includesKey: #McPub. ClassRegistry moduleNamed: 'mc'} printNl.
  '--- rejeu' displayNl.
  Smalltalk loadSource: text.
  a := ClassRegistry moduleNamed: 'mc'.
  {a domain name. a domain preset. McPub new go. (a classNamed: #McBox) new respondsTo: #twice} printNl.
  Smalltalk loadSource: 'Eval [ Changes unlinkModules: #(''mc'') ]'.
  {Smalltalk includesKey: #McPub. ClassRegistry moduleNamed: 'mc'} printNl.
  '--- changeset relu' displayNl.
  ((ChangeList fromCommands: text , 'Eval [ Changes unlinkModules: #(''mc'') ]') changes collect: [:c | c label]) asArray printNl.
  (ChangeList fromCommands: text) applyCommands size printNl.
  {McPub new go. (ClassRegistry moduleNamed: 'mc') domain name} printNl.
  (ClassRegistry moduleNamed: 'mc') domain stop.
  (try value: [Changes liveBehavior: 'mc::McBox']) displayNl.
  ChangeLog clear
]
