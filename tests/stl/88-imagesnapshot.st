"Snapshots du système entier (épique #70, étape 9 ; st/kernel/88-imagezsnapshot.st) : snapshot du
 système, petit changement, snapshot enfant écrit comme le parent (pages partagées : cliquet),
 différences. Seul test de l'écrivain sur le système vivant ; le snapshot ouvert (parent du suivant,
 placement relu depuis le magasin) et chaque format d'objet sont vérifiés sur une image synthétique
 dans tests/sunit/imagesnapshot.st."
Object subclass: SnapApp [
  | v |
  v [ ^v ]
  v: x [ v := x ]
  "l'image rendue par le snapshot : somme recalculée sur tout le fichier, égale à celle de l'original"
  SnapApp class >> exported: aPath matches: aSnapshot in: st [
    | src d |
    src := ImageFileSource on: aPath.
    d := src bytesAt: src size - 32 size: 32.
    ^(ImageFile digestOf: src size: src size - 32) = d and: [(st hex: d) = aSnapshot digest]
  ]
  "empreintes des classes calculées sur le système vivant (ImageLiveClasses) et placement donné par
   l'écrivain (ImageWriter>>writtenLayout) : pour un échantillon de classes, l'adresse donnée désigne
   dans l'image rangée un objet de même oid, dont les miroirs donnent la même ligne ; même nombre
   d'objets et même fin que l'image"
  SnapApp class >> liveClassesAgree: aSnapshot in: st [
    | f heap layout lines sample obj |
    f := ImageFile fromSource: (st sourceOf: aSnapshot) checked: false.
    heap := ImageHeap on: f contract: (f header contract ifNil: [ImageContract current]).
    layout := st systemLayoutOf: aSnapshot id.
    obj := (f sections detect: [:a | a key = 'objects']) value.
    (layout size = (f header integerAt: 'objects') and: [layout end = (ImageWriter base + (obj at: 2))]) ifFalse: [^false].
    lines := (st pageAt: aSnapshot classes) splitLines asSet.
    sample := (Object allSubclasses asArray copyFrom: 1 to: 40) ,
      {Object. SnapApp. Metaclass. Class. ImageWriter. String. Symbol. CompiledMethod. SmallInteger. Process. ImageLiveClasses}.
    ^sample allSatisfy: [:c | | a |
      a := layout addressAt: (layout rankOfOid: c identityHash).
      (heap oidAt: a) = c identityHash and: [lines includes: (st classLineOf: (ImageClassMirror heap: heap address: a))]]
  ]
]
Eval [
  | st r a b shared |
  Smalltalk at: #SnapData put: (SnapApp new v: 1; yourself).
  st := ImageSnapshotStore on: '/store'.
  r := st snapshotSystemNamed: 'base' description: 'premier'.
  a := r at: 1.
  Transcript showCr: 'a: parent ' , a parent printString , ' new = total ' , ((r at: 3) * 100 // (r at: 2) >= 95) printString.
  Transcript showCr: 'live classes agree: ' , (SnapApp liveClassesAgree: a in: st) printString.
  SnapApp compile: 'double ^v * 2'.
  SnapData v: 21.
  r := st snapshotSystemNamed: nil description: 'second'.
  b := r at: 1.
  shared := (r at: 2) - (r at: 3) * 100 // (r at: 2).
  Transcript showCr: 'b: parent is a ' , (b parent = a id) printString , ', shared pages >= 85% ' , (shared >= 85) printString.
  Transcript showCr: 'diff: ' , ((st diff: a id with: b id) select: [:l | (l startsWith: 'meta') not]) asArray printString.
  Transcript showCr: 'tree: ' , (st treeLines collect: [:l | (l startsWith: ' ') ifTrue: ['  child'] ifFalse: ['root']]) asArray printString.
  Transcript showCr: 'current is b ' , ((ImageSnapshotStore current at: 2) = b id) printString.
]
