"Changelog et opérations structurelles sur une image préservée (épique #70, étape 4 ;
 st/kernel/88-imagezmigrate.st), sur des images construites pour l'occasion (ImageBuilder minimal plus
 deux classes, leurs méthodes et leurs instances) ; chaque image produite passe le vérificateur. Le
 système entier migré puis importé : tests/stl/88-imagemigrate.st."
Object subclass: ImgMigPerson [
  | name birth |
  ImgMigPerson class >> shapeMigrations [
    ^{ShapeMigration from: #('nom' 'age') to: #('name' 'age') do: [:old :new | new at: 'name' put: (old at: 'nom')].
      ShapeMigration from: #('name' 'age') to: #('name' 'birth') do: [:old :new | new at: 'birth' put: 2026 - (old at: 'age')]}
  ]
]
Object subclass: ImgMigBad [
  | name upper |
  ImgMigBad class >> shapeMigrations [
    ^{ShapeMigration from: #('name') to: #('name' 'upper') do: [:old :new | new at: 'upper' put: (old at: 'name') asUppercase]}
  ]
]

TestCase subclass: ImageMigrateTest [
  | b addr |
  ImageMigrateTest class >> defaultTimeoutMs [ ^60000 ]
  dir [ (Fs exists: '/imagemigrate') ifFalse: [Fs mkdir: '/imagemigrate']. ^'/imagemigrate/' ]
  "image minimale + Point (x y) et sa sous-classe Point3D (x y z), méthodes x y z answer, instances"
  setUp [
    | object point p3 |
    b := ImageBuilder minimal.
    addr := Dictionary new.
    object := b rootNamed: 'cls-object'.
    point := b defineClass: 'Point' superclass: object ivars: #('x' 'y').
    p3 := b defineClass: 'Point3D' superclass: point ivars: #('x' 'y' 'z').
    addr at: #Point put: point; at: #Point3D put: p3.
    b method: 'x' in: point code: #('PUSH_IVAR' 0 'RETURN_TOP') literals: #().
    b method: 'y' in: point code: #('PUSH_IVAR' 1 'RETURN_TOP') literals: #().
    b method: 'setY' in: point code: #('PUSH_NIL' 'STORE_IVAR' 1 'RETURN_SELF') literals: #().
    "méthode rapide (lecteur de la variable 2 : primitive -2 - 2, ligne quick du contrat)"
    addr at: #z put: (b method: 'z' in: p3 code: #('PUSH_IVAR' 2 'RETURN_TOP') literals: #()).
    b at: (addr at: #z) field: (b methodField: 'primitive') put: (b int: -4).
    b method: 'answer' in: point code: #('PUSH_LIT' 0 'RETURN_TOP') literals: {b int: 42}.
    b method: 'greeting' in: point code: #('PUSH_LIT' 0 'RETURN_TOP') literals: {b string: 'hello'}.
    addr at: #p1 put: (b object: point fields: {b int: 1. b int: 2}).
    addr at: #p2 put: (b object: p3 fields: {b int: 3. b int: 4. b int: 5}).
    addr at: #holder put: (b array: {addr at: #p1. addr at: #p2}).
    b root: 'low-space-sem' put: (addr at: #holder)
  ]
  editor [ ^ImageEditor on: (self heapOf: b contents) ]
  heapOf: bytes [ ^ImageHeap on: (ImageFile fromBytes: bytes) ]
  "image écrite par l'éditeur, relue et vérifiée"
  result: e [
    | h |
    h := self heapOf: e imageFile contents.
    (self expect: (ImageVerifier on: h) verify) to equal: OrderedCollection new.
    ^h
  ]
  holderIn: h [ ^h mirrorAt: (h rootNamed: 'low-space-sem') ]
  fieldsOf: m [ ^(1 to: m size) collect: [:i | m at: i] ]
  ivarOperandOf: h class: cName selector: sel [ ^(((h classNamed: cName) methodAt: sel) bytecodes at: 2) value ]

  testBuiltImageIsValid [
    | h |
    h := self heapOf: b contents.
    (self expect: (ImageVerifier on: h) verify) to equal: OrderedCollection new.
    (self expect: (h classNamed: 'Point3D') instVarNames asArray) to equal: #('x' 'y' 'z').
    (self expect: (h classNamed: 'Point3D') superclass name) to equal: 'Point'.
    (self expect: (h classNamed: 'Point') selectors) to equal: #('answer' 'greeting' 'setY' 'x' 'y').
    (self expect: (self editor ivarNamesOf: (addr at: #Point)) asArray) to equal: #('x' 'y')
  ]
  testRenameClass [
    | e h old new |
    e := self editor.
    old := e globalAssociationNamed: 'Point'.
    e renameClass: 'Point' to: 'Pt'.
    h := self result: e.
    (self expect: (h classNamed: 'Point')) to equal: nil.
    (self expect: (h classNamed: 'Pt') selectors size) to equal: 5.
    (self expect: (h classNamed: 'Point3D') superclass name) to equal: 'Pt'.
    new := ImageEditor on: h.
    "la même association, sa clé changée"
    (self expect: (new globalAssociationNamed: 'Pt')) to equal: old.
    (self expect: (new globalNamed: 'Point')) to equal: nil.
    (self expect: ((self holderIn: h) at: 1) className) to equal: 'Pt'.
    (self expect: (e journalFor: e heap image) entries last) to equal: 'objects ' , e objectCount printString , ' moved 0'.
    (self expect: [self editor renameClass: 'Point' to: 'Point3D']) to raise: ImageMigrationError.
    (self expect: [self editor renameClass: 'Nope' to: 'X']) to raise: ImageMigrationError
  ]
  testAddInstanceVariable [
    | e h p1 p2 |
    e := self editor.
    e addInstanceVariable: 'w' to: 'Point' at: nil.
    h := self result: e.
    (self expect: (h classNamed: 'Point') instVarNames asArray) to equal: #('x' 'y' 'w').
    (self expect: (h classNamed: 'Point3D') instVarNames asArray) to equal: #('x' 'y' 'w' 'z').
    p1 := (self holderIn: h) at: 1. p2 := (self holderIn: h) at: 2.
    (self expect: (self fieldsOf: p1)) to equal: #(1 2 nil).
    (self expect: (self fieldsOf: p2)) to equal: #(3 4 nil 5).
    "hash d'identité gardé ; la place d'avant : un ByteArray que plus rien ne désigne"
    (self expect: p1 oid) to equal: (b oidOf: (addr at: #p1)).
    (self expect: (h mirrorAt: (addr at: #p1)) className) to equal: 'ByteArray'.
    (self expect: (self ivarOperandOf: h class: 'Point3D' selector: 'z')) to equal: 3.
    (self expect: (((h classNamed: 'Point3D') methodAt: 'z') field: 'primitive')) to equal: -5.
    (self expect: (self ivarOperandOf: h class: 'Point' selector: 'y')) to equal: 1.
    (self expect: e movedCount) to equal: 2.
    (self expect: [self editor addInstanceVariable: 'z' to: 'Point' at: nil]) to raise: ImageMigrationError.
    (self expect: [self editor addInstanceVariable: 'x' to: 'Point' at: nil]) to raise: ImageMigrationError.
    (self expect: [self editor addInstanceVariable: 'q' to: 'Process' at: nil]) to raise: ImageMigrationError
  ]
  testAddInstanceVariableAtAPosition [
    | e h |
    e := self editor.
    e addInstanceVariable: 'w' to: 'Point' at: 1.
    h := self result: e.
    (self expect: (h classNamed: 'Point') instVarNames asArray) to equal: #('w' 'x' 'y').
    (self expect: (self fieldsOf: ((self holderIn: h) at: 2))) to equal: #(nil 3 4 5).
    (self expect: (self ivarOperandOf: h class: 'Point' selector: 'x')) to equal: 1.
    (self expect: (((h classNamed: 'Point') methodAt: 'setY') bytecodes at: 3) value) to equal: 2.
    (self expect: (self ivarOperandOf: h class: 'Point3D' selector: 'z')) to equal: 3.
    "une variable héritée ne bouge pas"
    (self expect: [self editor addInstanceVariable: 'w' to: 'Point3D' at: 1]) to raise: ImageMigrationError
  ]
  testRemoveInstanceVariable [
    | e h msg |
    msg := [self editor removeInstanceVariable: 'y' from: 'Point'] on: ImageMigrationError do: [:x | x return: x messageText].
    "y et setY s'en servent (la première trouvée dans la table)"
    (self expect: (#('image: the method Point>>y uses a removed instance variable' 'image: the method Point>>setY uses a removed instance variable') includes: msg)) to equal: true.
    e := self editor.
    e removeMethod: 'Point>>y'; removeMethod: 'Point>>setY'.
    e removeInstanceVariable: 'y' from: 'Point'.
    h := self result: e.
    (self expect: (h classNamed: 'Point') instVarNames asArray) to equal: #('x').
    (self expect: (h classNamed: 'Point3D') instVarNames asArray) to equal: #('x' 'z').
    (self expect: (self fieldsOf: ((self holderIn: h) at: 1))) to equal: #(1).
    (self expect: (self fieldsOf: ((self holderIn: h) at: 2))) to equal: #(3 5).
    (self expect: (self ivarOperandOf: h class: 'Point3D' selector: 'z')) to equal: 1.
    (self expect: (((h classNamed: 'Point3D') methodAt: 'z') field: 'primitive')) to equal: -3.
    (self expect: (h classNamed: 'Point') selectors) to equal: #('answer' 'greeting' 'x')
  ]
  testRenameInstanceVariable [
    | e h |
    e := self editor.
    e renameInstanceVariable: 'x' to: 'abscissa' in: 'Point'.
    h := self result: e.
    (self expect: (h classNamed: 'Point3D') instVarNames asArray) to equal: #('abscissa' 'y' 'z').
    (self expect: e movedCount) to equal: 0.
    (self expect: (self fieldsOf: ((self holderIn: h) at: 1))) to equal: #(1 2)
  ]
  testTwoReshapesInOneEdit [
    | e h |
    e := self editor.
    e addInstanceVariable: 'w' to: 'Point' at: nil.
    e addInstanceVariable: 'v' to: 'Point3D' at: nil.
    e removeMethod: 'Point>>x'.
    e removeInstanceVariable: 'x' from: 'Point'.
    h := self result: e.
    (self expect: (h classNamed: 'Point3D') instVarNames asArray) to equal: #('y' 'w' 'z' 'v').
    (self expect: (self fieldsOf: ((self holderIn: h) at: 2))) to equal: #(4 nil 5 nil).
    (self expect: (self ivarOperandOf: h class: 'Point3D' selector: 'z')) to equal: 2.
    (self expect: e movedCount) to equal: 2
  ]
  testReplaceLiteral [
    | e h |
    e := self editor.
    e replaceLiteral: (ImageLiteral from: 42) with: (ImageLiteral from: 43) in: 'Point>>answer'.
    e replaceLiteral: (ImageLiteral from: 'hello') with: (ImageLiteral from: #bonjour) in: 'Point>>greeting'.
    h := self result: e.
    (self expect: ((h classNamed: 'Point') methodAt: 'answer') literals) to equal: #(43).
    (self expect: (((h classNamed: 'Point') methodAt: 'greeting') literals first) asString) to equal: 'bonjour'.
    (self expect: (((h classNamed: 'Point') methodAt: 'greeting') literals first) className) to equal: 'Symbol'.
    (self expect: [self editor replaceLiteral: (ImageLiteral from: 7) with: (ImageLiteral from: 8) in: 'Point>>answer']) to raise: ImageMigrationError
  ]
  testMoveMethod [
    | e h m |
    e := self editor.
    e moveMethod: 'Point>>answer' to: 'Point3D'.
    h := self result: e.
    (self expect: ((h classNamed: 'Point') methodAt: 'answer')) to equal: nil.
    m := (h classNamed: 'Point3D') methodAt: 'answer'.
    (self expect: (m field: 'methodClass') name) to equal: 'Point3D'.
    (self expect: (h classNamed: 'Point3D') selectors) to equal: #('answer' 'z').
    "Object n'a pas la variable x"
    (self expect: [self editor moveMethod: 'Point>>x' to: 'Object']) to raise: ImageMigrationError.
    self editor moveMethod: 'Point>>x' to: 'Point3D'
  ]
  testSetRoot [
    | e h |
    e := self editor.
    e root: 'low-space-sem' put: ((ImageLiteral global: 'Point') valueWordIn: e).
    h := self result: e.
    (self expect: (h mirrorAt: (h rootNamed: 'low-space-sem')) name) to equal: 'Point'.
    (self expect: [self editor root: 'ip-ctx' put: 0]) to raise: ImageMigrationError
  ]
  testMigrationDeclaredByTheHostClass [
    | e h person p |
    person := b defineClass: 'ImgMigPerson' superclass: (b rootNamed: 'cls-object') ivars: #('nom' 'age').
    p := b object: person fields: {b string: 'Ada'. b int: 30}.
    b root: 'opt-sem' put: p.
    e := self editor.
    e migrateClass: 'ImgMigPerson' using: ImgMigPerson.
    h := self result: e.
    p := h mirrorAt: (h rootNamed: 'opt-sem').
    (self expect: p classMirror instVarNames asArray) to equal: #('name' 'birth').
    (self expect: (p at: 1) asString) to equal: 'Ada'.
    (self expect: (p at: 2)) to equal: 1996
  ]
  testMigrateStepUsesTheGivenHostClasses [
    | log e h |
    b root: 'opt-sem' put: (b object: (b defineClass: 'ImgMigPerson' superclass: (b rootNamed: 'cls-object') ivars: #('nom' 'age')) fields: {b string: 'Ada'. b int: 30}).
    log := ImageChangelog fromText: 'step 0 1
migrate class ImgMigPerson'.
    (self expect: [log steps first applyTo: self editor]) to raise: ImageMigrationError.
    e := self editor.
    log steps first applyTo: e hostClasses: (Dictionary new at: 'ImgMigPerson' put: ImgMigPerson; yourself).
    h := self result: e.
    (self expect: ((h mirrorAt: (h rootNamed: 'opt-sem')) at: 2)) to equal: 1996.
    (self expect: (h image header at: 'schema')) to equal: '1'
  ]
  testSemanticMigrationIsRefused [
    | bad |
    bad := b defineClass: 'ImgMigBad' superclass: (b rootNamed: 'cls-object') ivars: #('name').
    b root: 'opt-sem' put: (b object: bad fields: {b string: 'Ada'}).
    (self expect: [self editor migrateClass: 'ImgMigBad' using: ImgMigBad]) to raise: MigrationError
  ]
  testStepText [
    | log s t |
    t := 'step 0 1 points
require class Point ivars x y   -- forme d''avant
require absent class Pt
rename class Point Pt
replace literal Pt>>greeting ''it''''s'' #bonjour
set root low-space-sem @Pt
'.
    log := ImageChangelog fromText: t.
    s := log steps first.
    (self expect: s from) to equal: 0.
    (self expect: s requires size) to equal: 2.
    (self expect: s operations size) to equal: 3.
    (self expect: s text) to equal: 'step 0 1 points
require class Point ivars x y
require absent class Pt
rename class Point Pt
replace literal Pt>>greeting ''it''''s'' #bonjour
set root low-space-sem @Pt
'.
    "le texte canonique se relit en lui-même ; l'empreinte le désigne"
    (self expect: (ImageMigrationStep fromText: s text) text) to equal: s text.
    (self expect: s digest size) to equal: 64.
    (self expect: (ImageMigrationStep fromText: s text) digest) to equal: s digest.
    (self expect: [ImageChangelog fromText: 'step 0 1
frobnicate class X']) to raise: ImageMigrationError.
    (self expect: [ImageChangelog fromText: 'rename class A B']) to raise: ImageMigrationError.
    (self expect: [ImageChangelog fromText: 'step 1 0']) to raise: ImageMigrationError.
    (self expect: [ImageChangelog fromText: 'step 0 1
step 2 3']) to raise: ImageMigrationError
  ]
  testPreconditions [
    | s e msg |
    s := ImageMigrationStep fromText: 'step 0 1
require class Point ivars x z
require method Point>>nope
rename class Point Pt'.
    e := self editor.
    (self expect: (s failuresOn: e) asArray) to equal: #('Point has the instance variables (''x'' ''y'' )' 'image: no method Point>>nope').
    msg := [s applyTo: e] on: ImageMigrationError do: [:x | x return: x messageText].
    (self expect: msg) to equal: 'image: step 0 -> 1: Point has the instance variables (''x'' ''y'' )'.
    (self expect: (e globalNamed: 'Pt')) to equal: nil.
    (self expect: ((ImageMigrationStep fromText: 'step 3 4') failuresOn: self editor) first) to equal: 'the image is at version 0, the step starts at 3'
  ]
  testChangelogAppliesEachStepAndVerifies [
    | src dst log done h j e |
    src := self dir , 'src.stimage'. dst := self dir , 'dst.stimage'.
    (Fs exists: src) ifFalse: [b imageFile writeTo: src].
    #('dst.stimage' 'dst.stimage.journal') do: [:f | (Fs exists: self dir , f) ifTrue: [Fs unlink: self dir , f]].
    log := ImageChangelog fromText: 'step 0 1 rename
rename class Point Pt
step 1 2 shape
require class Pt ivars x y
add ivar Pt w
replace literal Pt>>answer 42 7
'.
    done := log migrate: src to: dst.
    (self expect: done size) to equal: 2.
    h := ImageHeap read: dst.
    (self expect: (ImageVerifier on: h) check) to equal: true.
    (self expect: (h image header at: 'schema')) to equal: '2'.
    (self expect: (h classNamed: 'Pt') instVarNames asArray) to equal: #('x' 'y' 'w').
    j := ImageJournal of: h image.
    (self expect: j migrationCount) to equal: 2.
    (self expect: ((j linesAt: 'step') select: [:l | l startsWith: 'changelog']) size) to equal: 2.
    (self expect: ((j linesAt: 'step') detect: [:l | l startsWith: 'changelog 1 2']) ) to equal: 'changelog 1 2 ' , log steps last digest , ' shape'.
    "étapes intermédiaires effacées, original intact"
    (self expect: (Fs exists: dst , '.part1')) to equal: false.
    (self expect: (Fs exists: dst , '.journal')) to equal: true.
    e := ImageEditor on: (ImageHeap read: src).
    (self expect: e schema) to equal: 0.
    (self expect: (e hasClassNamed: 'Point')) to equal: true.
    (self expect: [log migrate: dst to: self dir , 'x.stimage']) to raise: ImageMigrationError.
    (self expect: [log migrate: src to: dst]) to raise: ImageFormatError
  ]
]
