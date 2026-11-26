"Plan des vats légers, étape 2 : miroirs de structure par capacité. Écrire la structure (classe,
 variables, méthode, forme, globale retirée, code chargé, cadre redémarré) exige un miroir passé à la
 primitive ; seul le runtime en crée ; atténuable à des classes, révocable."
Object subclass: SmA [ | a | a [ ^a ] ]
SmA subclass: SmB [ ]
Object subclass: SmC [ ]
Eval [
  | root sm sub r try m |
  try := [:blk | [blk value. #ok] on: Error do: [:e | e class name , ' : ' , e messageText]].
  root := StructureMirror system.
  '--- la racine' displayNl.
  {root isRoot. root printString. StructureMirror primSystem. root allows: SmA. root allows: nil} printNl.
  '--- infalsifiable' displayNl.
  (try value: [StructureMirror basicNew]) displayNl.
  (try value: [StructureMirror new]) displayNl.
  (root shallowCopy == root) printNl.
  (try value: [root instVarAt: 3 put: true]) displayNl.
  (try value: [StructureMirror subclass: #SmFake]) displayNl.
  (try value: [StructureMirror instanceVariableNames: 'parent classes revoked x']) displayNl.
  (try value: [root revoke]) displayNl.
  '--- primitives sans miroir valide' displayNl.
  m := (SmA compiledMethodAt: #a) shallowCopy.
  (try value: [SmA primInstall: m selector: #b mirror: 3]) displayNl.
  (try value: [SmA primInstall: m selector: #b mirror: nil]) displayNl.
  (try value: [SmA primSubclass: #SmD mirror: Object new]) displayNl.
  (try value: [SmA primAddInstVarNames: 'z' mirror: 'root']) displayNl.
  (try value: [SmA primRemoveSelector: #a mirror: 0]) displayNl.
  (try value: [SmA primCompile: 'b [ ^2 ]' mirror: nil]) displayNl.
  (try value: [Smalltalk primLoadSource: 'Object subclass: SmE [ ]' mirror: nil]) displayNl.
  (try value: [Smalltalk primRemoveKey: 'SmC' mirror: nil]) displayNl.
  (try value: [Behavior primReshape: {{SmC. #(). #(). nil}} mirror: nil]) displayNl.
  (Smalltalk includesKey: #SmC) printNl.
  '--- miroir atténué à SmA (et ses sous-classes)' displayNl.
  sm := root attenuateTo: {SmA}.
  {sm printString. sm isRoot. sm allows: SmA. sm allows: SmB. sm allows: SmB class. sm allows: SmC. sm allows: nil} printNl.
  (try value: [SmA primCompile: 'b [ ^2 ]' mirror: sm]) displayNl.
  SmA new b printNl.
  (try value: [SmB primCompile: 'c [ ^3 ]' mirror: sm]) displayNl.
  (try value: [SmC primCompile: 'c [ ^3 ]' mirror: sm]) displayNl.
  (SmC includesSelector: #c) printNl.
  (try value: [(SmA primSubclass: #SmD mirror: sm) name]) displayNl.
  (try value: [Smalltalk primLoadSource: 'Object subclass: SmE [ ]' mirror: sm]) displayNl.
  (try value: [Smalltalk primRemoveKey: 'SmC' mirror: sm]) displayNl.
  (try value: [SmA primRemoveSelector: #b mirror: sm]) displayNl.
  (SmA includesSelector: #b) printNl.
  "atténuer encore : les droits ne peuvent que se restreindre"
  sub := sm attenuateTo: {SmC}.
  {sub allows: SmC. sub allows: SmA} printNl.
  sub := sm attenuateTo: {SmB}.
  {sub allows: SmB. sub allows: SmA} printNl.
  '--- révocation' displayNl.
  sm revoke.
  {sm isRevoked. sm allows: SmA. sub allows: SmB} printNl.
  (try value: [SmA primCompile: 'b [ ^2 ]' mirror: sm]) displayNl.
  (try value: [sm attenuateTo: nil]) displayNl.
  '--- la racine marche toujours' displayNl.
  (try value: [SmA primCompile: 'b [ ^4 ]' mirror: root]) displayNl.
  SmA new b printNl.
  (SmA compile: 'b [ ^5 ]') notNil printNl.
  SmA new b printNl.
  '--- miroir brut : seulement dans un conteneur' displayNl.
  (try value: [root unsafeAt: 1 of: #size put: 122]) displayNl.
  (try value: [StructureMirror unsafeWriteCount]) displayNl.
  [ | w |
    w := VmWorld new.
    (w evaluate: '{StructureMirror system unsafeAt: 1 of: #size put: 122. #size. StructureMirror unsafeWriteCount}') printNl.
    ([w evaluate: '(StructureMirror system attenuateTo: nil) unsafeAt: 1 of: #size put: 122'] on: Error do: [:e | e messageText]) displayNl.
    w kill] value.
  #size printNl
]
