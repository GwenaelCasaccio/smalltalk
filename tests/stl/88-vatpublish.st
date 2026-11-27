"Vats légers, étape 7 : publication — un vat rend au système un texte de classes par la facette
 d'une capacité SystemChanges de l'hôte (vérifié, puis appliqué par le Deployer dans un tour de
 l'hôte) ; politique : classes du miroir, redéfinitions, définitions, code borné par le vat,
 relecture, révocation, atténuation."
Eval [
  | r cap view vat pub small sv seen try |
  r := [:pr | [pr wait] on: Error do: [:e | e class name , ' : ' , e messageText]].
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  cap := SystemChanges mirror: StructureMirror system.
  view := VatView standard.
  view allow: #publish:; allow: #preview:.
  view far: (cap publisherFor: view) as: #Publisher.
  vat := Vat light: 'dev' view: view.
  pub := [:src | (r value: (vat evaluate: 'Publisher publish: ' , src quotedLiteral)) printNl].
  '--- aperçu puis publication' displayNl.
  (r value: (vat evaluate: 'Publisher preview: ''Object subclass: VpCounter [ | n | VpCounter class >> new [ ^super new reset ] reset [ n := 0 ] next [ n := n + 1. ^n ] ]''')) printNl.
  (Smalltalk includesKey: #VpCounter) printNl.
  pub value: 'Object subclass: VpCounter [ | n | VpCounter class >> new [ ^super new reset ] reset [ n := 0 ] next [ n := n + 1. ^n ] ]'.
  {(Smalltalk at: #VpCounter) new next. (Smalltalk at: #VpCounter) isPrivateToVat} printNl.
  "une classe publiée par cette capacité se modifie librement ensuite"
  pub value: 'Object subclass: VpCounter [ | n step | VpCounter class >> new [ ^super new reset ] reset [ n := 0. step := 2 ] next [ n := n + step. ^n ] ]'.
  (Smalltalk at: #VpCounter) new next printNl.
  '--- extensions : ajout permis, redéfinition refusée' displayNl.
  pub value: 'Integer extend [ vpHalf [ ^self // 2 ] ]'.
  10 vpHalf printNl.
  pub value: 'Integer extend [ printString [ ^''nope'' ] ]'.
  pub value: 'Object subclass: Array [ ]'.
  3 printString printNl.
  '--- le code publié n''en peut pas plus que le vat' displayNl.
  pub value: 'Object subclass: VpEvil [ a [ ^Smalltalk ] ]'.
  pub value: 'Object subclass: VpEvil [ a [ ^3 instVarAt: 1 ] ]'.
  pub value: 'Object subclass: VpEvil [ a [ ^3 perform: #instVarAt: with: 1 ] ]'.
  pub value: 'Object subclass: VpEvil [ a [ ^#(1 #subclass:) ] ]'.
  pub value: 'Object subclass: VpEvil [ a [ <primitive: 60> ^0 ] ]'.
  pub value: 'Object subclass: VpEvil [ a [ ^thisContext ] ]'.
  pub value: 'Object subclass: VpEvil [ a [ Object := nil ] ]'.
  pub value: 'Object subclass: VpEvil [ K := Smalltalk. ]'.
  pub value: 'Logger subclass: VpEvil [ ]'.
  pub value: 'Object subclass: VpEvil [ a [ ^( ] ]'.
  (Smalltalk includesKey: #VpEvil) printNl.
  "ce que la publication définit, elle peut l'envoyer"
  pub value: 'Object subclass: VpOk [ VpOk class >> make [ ^self new tag ] tag [ ^#tag ] ]'.
  (Smalltalk at: #VpOk) make printNl.
  '--- relecture par l''hôte' displayNl.
  seen := OrderedCollection new.
  cap reviewer: [:labels | seen addAll: labels. false].
  pub value: 'Object subclass: VpLater [ ]'.
  seen asArray printNl.
  cap reviewer: nil.
  '--- publication depuis l''hôte : sans borne' displayNl.
  (cap publish: 'Object subclass: VpHost [ VpHost class >> sys [ ^Smalltalk ] ]') printNl.
  ((Smalltalk at: #VpHost) sys == Smalltalk) printNl.
  cap allowRedefinitions: true.
  (cap publish: 'VpHost class extend [ printOn: s [ s nextPutAll: ''VpHost!'' ] ]') printNl.
  '--- atténuation et révocation' displayNl.
  small := cap attenuateTo: {Exception}.
  (small preview: 'Error subclass: VpErr [ ]') printNl.
  (small preview: 'Object subclass: VpObj [ ]') printNl.
  (small preview: 'Integer extend [ vpTwice [ ^self * 2 ] ]') printNl.
  small allowsRedefinitions printNl.
  cap revoke.
  pub value: 'Object subclass: VpLate [ ]'.
  (small publish: 'Error subclass: VpErr [ ]') printNl.
  (Smalltalk includesKey: #VpErr) printNl.
  '--- journal' displayNl.
  (cap log collect: [:p | p publisher , ' ' , p outcome]) asArray printNl.
  (try value: [(cap log detect: [:p | p outcome == #published]) commands splitLines first]) displayNl.
  vat stop
]
