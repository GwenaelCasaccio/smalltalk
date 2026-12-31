"Are We Fast Yet benchmark, ported from its SOM version. MIT licence: see bench/awfy/LICENSE."

Object subclass: AwfyTowersDisk [
  | size next |
  AwfyTowersDisk class >> new: anInteger [ ^self new initialize: anInteger ]
  initialize: anInteger [ size := anInteger ]
  size [ ^size ]
  next [ ^next ]
  next: value [ next := value ]
  pileSize [ next ifNil: [^1] ifNotNil: [^1 + next pileSize] ]
]

AwfyBenchmark subclass: AwfyTowers [
  | piles movesDone |
  pushDisk: disk onPile: pile [ | top |
    top := piles at: pile.
    (top notNil and: [disk size >= top size]) ifTrue: [self error: 'Cannot put a big disk on a smaller one'].
    disk next: top.
    piles at: pile put: disk ]
  popDiskFrom: pile [ | top |
    top := piles at: pile.
    top ifNil: [self error: 'Attempting to remove a disk from an empty pile'].
    piles at: pile put: top next.
    top next: nil.
    ^top ]
  moveTopDiskFrom: fromPile to: toPile [
    self pushDisk: (self popDiskFrom: fromPile) onPile: toPile.
    movesDone := movesDone + 1 ]
  buildTowerAt: pile disks: disks [
    disks to: 1 by: -1 do: [:i | self pushDisk: (AwfyTowersDisk new: i) onPile: pile] ]
  move: disks disksFrom: fromPile to: toPile [
    disks = 1
      ifTrue: [self moveTopDiskFrom: fromPile to: toPile]
      ifFalse: [ | otherPile |
        otherPile := 6 - fromPile - toPile.
        self move: disks - 1 disksFrom: fromPile to: otherPile.
        self moveTopDiskFrom: fromPile to: toPile.
        self move: disks - 1 disksFrom: otherPile to: toPile] ]
  benchmark [
    piles := Array new: 3.
    self buildTowerAt: 1 disks: 13.
    movesDone := 0.
    self move: 13 disksFrom: 1 to: 2.
    ^movesDone ]
  verifyResult: result [
    ^8191 = result and: [(piles at: 1) isNil and: [(piles at: 2) notNil
      and: [13 = (piles at: 2) pileSize and: [(piles at: 3) isNil]]]] ]
]
