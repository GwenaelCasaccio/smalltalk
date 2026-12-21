"Snapshots du système entier (épique #70, étape 9 ; st/kernel/88-imagezsnapshot.st), suite de
 88-imagesnapshot.st : un snapshot du système, petit changement, puis le snapshot ouvert (importé),
 changé et repris en snapshot : enfant du snapshot ouvert, et l'original rend toujours son image
 octet pour octet."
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
  | st r a |
  Smalltalk at: #SnapData put: (SnapApp new v: 1; yourself).
  st := ImageSnapshotStore on: '/store'.
  r := st snapshotSystemNamed: 'base' description: 'premier'.
  a := r at: 1.
  SnapApp compile: 'double ^v * 2'.
  SnapData v: 21.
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
