"Snapshots du système entier (épique #70, étape 9 ; st/kernel/88-imagezsnapshot.st) : snapshot du
 système, petit changement, snapshot enfant écrit comme le parent (pages partagées : cliquet),
 différences, puis le premier snapshot ouvert (importé), changé et repris en snapshot : enfant du
 snapshot ouvert, et l'original rend toujours son image octet pour octet."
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
]
Eval [
  | st r a b shared |
  Smalltalk at: #SnapData put: (SnapApp new v: 1; yourself).
  st := ImageSnapshotStore on: '/store'.
  r := st snapshotSystemNamed: 'base' description: 'premier'.
  a := r at: 1.
  Transcript showCr: 'a: parent ' , a parent printString , ' new = total ' , ((r at: 3) * 100 // (r at: 2) >= 95) printString.
  SnapApp compile: 'double ^v * 2'.
  SnapData v: 21.
  r := st snapshotSystemNamed: nil description: 'second'.
  b := r at: 1.
  shared := (r at: 2) - (r at: 3) * 100 // (r at: 2).
  Transcript showCr: 'b: parent is a ' , (b parent = a id) printString , ', shared pages >= 85% ' , (shared >= 85) printString.
  Transcript showCr: 'diff: ' , ((st diff: a id with: b id) select: [:l | (l startsWith: 'meta') not]) asArray printString.
  Transcript showCr: 'tree: ' , (st treeLines collect: [:l | (l startsWith: ' ') ifTrue: ['  child'] ifFalse: ['root']]) asArray printString.
  Transcript showCr: 'current is b ' , ((ImageSnapshotStore current at: 2) = b id) printString.
  "le premier snapshot, importé : changé puis repris"
  st exportImage: a id to: '/open.stimage'.
  ImageLoader install: '/open.stimage' thenEvaluate: 'ImageSnapshotStore opened: ''' , a id , ''' in: ''/store'' file: ''/open.stimage'' then: ''| st r c |
    st := ImageSnapshotStore on: ''''/store''''.
    Transcript showCr: ''''opened: v '''' , SnapData v printString , '''' double understood '''' , (SnapData respondsTo: #double) printString.
    SnapData v: 99.
    r := st snapshotSystemNamed: ''''branche'''' description: ''''depuis base''''.
    c := r at: 1.
    Transcript showCr: ''''c: parent is a '''' , (c parent = ''''' , a id , ''''') printString.
    st exportImage: ''''' , a id , ''''' to: ''''/again.stimage''''.
    Transcript showCr: ''''a unchanged: '''' , (SnapApp exported: ''''/again.stimage'''' matches: (st snapshotAt: ''''' , a id , ''''') in: st) printString.
    Transcript showCr: ''''snapshots: '''' , st snapshots size printString , '''' work files: '''' , (Fs names: ''''/store/work'''') size printString.
    true'''
]
