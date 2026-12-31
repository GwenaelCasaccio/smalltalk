"Are We Fast Yet benchmark CD (collision detection, after the CDx benchmark of Kalibera et al.),
 ported from its SOM version. MIT licence, and the CDx BSD licence (Purdue University, Apple): see bench/awfy/LICENSE.

 The inner-iteration count is the number of aircraft; AWFY's expected collision counts are
 used. Floats throughout, a red-black tree for the maps."

Object subclass: AwfyVector2D [
  | x y |
  AwfyVector2D class >> x: x y: y [ ^self new x: x y: y ]
  x: anX y: aY [ x := anX. y := aY ]
  x [ ^x ]
  y [ ^y ]
  plus: other [ ^AwfyVector2D x: x + other x y: y + other y ]
  minus: other [ ^AwfyVector2D x: x - other x y: y - other y ]
  compareTo: other [ | result |
    result := self compare: x and: other x.
    result ~= 0 ifTrue: [^result].
    ^self compare: y and: other y ]
  compare: a and: b [
    a = b ifTrue: [^0].
    a < b ifTrue: [^-1].
    a > b ifTrue: [^1].
    "We say that NaN is smaller than non-NaN."
    a = a ifTrue: [^1].
    ^-1 ]
]

Object subclass: AwfyVector3D [
  | x y z |
  AwfyVector3D class >> x: x y: y z: z [ ^self new x: x y: y z: z ]
  x: anX y: aY z: aZ [ x := anX. y := aY. z := aZ ]
  x [ ^x ]
  y [ ^y ]
  z [ ^z ]
  plus: other [ ^AwfyVector3D x: x + other x y: y + other y z: z + other z ]
  minus: other [ ^AwfyVector3D x: x - other x y: y - other y z: z - other z ]
  dot: other [ ^(x * other x) + (y * other y) + (z * other z) ]
  squaredMagnitude [ ^self dot: self ]
  magnitude [ ^self squaredMagnitude sqrt ]
  times: amount [ ^AwfyVector3D x: x * amount y: y * amount z: z * amount ]
]

Object subclass: AwfyCallSign [
  | value |
  AwfyCallSign class >> new: value [ ^self new init: value ]
  init: aValue [ value := aValue ]
  value [ ^value ]
  compareTo: other [ value = other value ifTrue: [^0]. value < other value ifTrue: [^-1]. ^1 ]
]

Object subclass: AwfyAircraft [
  | callsign position |
  AwfyAircraft class >> new: callsign position: position [ ^self new init: callsign position: position ]
  init: aCallsign position: aPosition [ callsign := aCallsign. position := aPosition ]
  callsign [ ^callsign ]
  position [ ^position ]
]

Object subclass: AwfyCollision [
  | aircraftA aircraftB position |
  AwfyCollision class >> a: a b: b position: p [ ^self new init: a b: b position: p ]
  init: a b: b position: p [ aircraftA := a. aircraftB := b. position := p ]
]

Object subclass: AwfyMotion [
  | callsign posOne posTwo |
  AwfyMotion class >> new: callsign old: posOne new: posTwo [ ^self new init: callsign old: posOne new: posTwo ]
  init: aCallsign old: aPosOne new: aPosTwo [ callsign := aCallsign. posOne := aPosOne. posTwo := aPosTwo ]
  callsign [ ^callsign ]
  posOne [ ^posOne ]
  posTwo [ ^posTwo ]
  delta [ ^posTwo minus: posOne ]
  findIntersection: other [ | init1 init2 vec1 vec2 radius a dist |
    init1 := posOne.
    init2 := other posOne.
    vec1 := self delta.
    vec2 := other delta.
    radius := 1.0.
    a := (vec2 minus: vec1) squaredMagnitude.
    a ~= 0.0 ifTrue: [ | b c discr v1 v2 |
      b := 2.0 * ((init1 minus: init2) dot: (vec1 minus: vec2)).
      c := (0.0 - radius * radius) + (init2 minus: init1) squaredMagnitude.
      discr := (b * b) - (4.0 * a * c).
      discr < 0.0 ifTrue: [^nil].
      v1 := ((0.0 - b) - discr sqrt) / (2.0 * a).
      v2 := ((0.0 - b) + discr sqrt) / (2.0 * a).
      (v1 <= v2 and: [((v1 <= 1.0 and: [1.0 <= v2]) or: [(v1 <= 0.0 and: [0.0 <= v2]) or: [0.0 <= v1 and: [v2 <= 1.0]]])])
        ifTrue: [ | v result1 result2 result |
          v := v1 <= 0.0 ifTrue: [0.0] ifFalse: [v1].
          result1 := init1 plus: (vec1 times: v).
          result2 := init2 plus: (vec2 times: v).
          result := (result1 plus: result2) times: 0.5.
          (result x >= 0.0 and: [result x <= 1000.0 and: [result y >= 0.0 and: [result y <= 1000.0
            and: [result z >= 0.0 and: [result z <= 10.0]]]]]) ifTrue: [^result]].
      ^nil].
    dist := (init2 minus: init1) magnitude.
    dist <= radius ifTrue: [^(init1 plus: init2) times: 0.5].
    ^nil ]
]

Object subclass: AwfyRbtNode [
  | key value left right parent color |
  AwfyRbtNode class >> key: key value: value [ ^self new init: key value: value ]
  init: aKey value: aValue [ key := aKey. value := aValue. color := #red ]
  key [ ^key ]
  value [ ^value ]
  value: v [ value := v ]
  left [ ^left ]
  left: n [ left := n ]
  right [ ^right ]
  right: n [ right := n ]
  parent [ ^parent ]
  parent: n [ parent := n ]
  color [ ^color ]
  color: c [ color := c ]
  successor [ | x y |
    x := self.
    x right notNil ifTrue: [^AwfyRedBlackTree treeMinimum: x right].
    y := x parent.
    [y notNil and: [x == y right]] whileTrue: [x := y. y := y parent].
    ^y ]
]

Object subclass: AwfyRedBlackTree [
  | root |
  AwfyRedBlackTree class >> treeMinimum: x [ | current |
    current := x.
    [current left notNil] whileTrue: [current := current left].
    ^current ]
  at: key put: value [ | insertion x |
    "Answers the old value, or nil for a new entry; insertion is the new node, or nil."
    insertion := self treeInsert: key value: value.
    insertion class == AwfyRbtNode ifFalse: [^insertion value].
    x := insertion.
    [x ~~ root and: [x parent color == #red]] whileTrue: [
      x parent == x parent parent left
        ifTrue: [ | y |
          y := x parent parent right.
          (y notNil and: [y color == #red])
            ifTrue: [
              x parent color: #black.
              y color: #black.
              x parent parent color: #red.
              x := x parent parent]
            ifFalse: [
              x == x parent right ifTrue: [x := x parent. self leftRotate: x].
              x parent color: #black.
              x parent parent color: #red.
              self rightRotate: x parent parent]]
        ifFalse: [ | y |
          y := x parent parent left.
          (y notNil and: [y color == #red])
            ifTrue: [
              x parent color: #black.
              y color: #black.
              x parent parent color: #red.
              x := x parent parent]
            ifFalse: [
              x == x parent left ifTrue: [x := x parent. self rightRotate: x].
              x parent color: #black.
              x parent parent color: #red.
              self leftRotate: x parent parent]]].
    root color: #black.
    ^nil ]
  removeKey: key [ | z y x xParent |
    z := self findNode: key.
    z isNil ifTrue: [^nil].
    (z left isNil or: [z right isNil]) ifTrue: [y := z] ifFalse: [y := z successor].
    y left notNil ifTrue: [x := y left] ifFalse: [x := y right].
    x notNil ifTrue: [x parent: y parent. xParent := x parent] ifFalse: [xParent := y parent].
    y parent isNil
      ifTrue: [root := x]
      ifFalse: [y == y parent left ifTrue: [y parent left: x] ifFalse: [y parent right: x]].
    y ~~ z
      ifTrue: [
        y color == #black ifTrue: [self removeFixup: x parent: xParent].
        y parent: z parent.
        y color: z color.
        y left: z left.
        y right: z right.
        z left notNil ifTrue: [z left parent: y].
        z right notNil ifTrue: [z right parent: y].
        z parent notNil
          ifTrue: [z parent left == z ifTrue: [z parent left: y] ifFalse: [z parent right: y]]
          ifFalse: [root := y]]
      ifFalse: [y color == #black ifTrue: [self removeFixup: x parent: xParent]].
    ^z value ]
  at: key [ | node |
    node := self findNode: key.
    node isNil ifTrue: [^nil].
    ^node value ]
  forEach: aBlock [ | current |
    "The block gets the key and the value (SOM passes an entry)."
    root isNil ifTrue: [^self].
    current := AwfyRedBlackTree treeMinimum: root.
    [current notNil] whileTrue: [
      aBlock value: current key value: current value.
      current := current successor] ]
  findNode: key [ | current |
    current := root.
    [current notNil] whileTrue: [ | comparisonResult |
      comparisonResult := key compareTo: current key.
      comparisonResult = 0 ifTrue: [^current].
      comparisonResult < 0 ifTrue: [current := current left] ifFalse: [current := current right]].
    ^nil ]
  treeInsert: key value: value [ | y x z |
    "Answers the new node, or an association whose value is the old value."
    y := nil.
    x := root.
    [x notNil] whileTrue: [ | comparisonResult |
      y := x.
      comparisonResult := key compareTo: x key.
      comparisonResult < 0
        ifTrue: [x := x left]
        ifFalse: [
          comparisonResult > 0
            ifTrue: [x := x right]
            ifFalse: [ | oldValue |
              oldValue := x value.
              x value: value.
              ^Association key: false value: oldValue]]].
    z := AwfyRbtNode key: key value: value.
    z parent: y.
    y isNil
      ifTrue: [root := z]
      ifFalse: [(key compareTo: y key) < 0 ifTrue: [y left: z] ifFalse: [y right: z]].
    ^z ]
  leftRotate: x [ | y |
    y := x right.
    x right: y left.
    y left notNil ifTrue: [y left parent: x].
    y parent: x parent.
    x parent isNil
      ifTrue: [root := y]
      ifFalse: [x == x parent left ifTrue: [x parent left: y] ifFalse: [x parent right: y]].
    y left: x.
    x parent: y.
    ^y ]
  rightRotate: y [ | x |
    x := y left.
    y left: x right.
    x right notNil ifTrue: [x right parent: y].
    x parent: y parent.
    y parent isNil
      ifTrue: [root := x]
      ifFalse: [y == y parent left ifTrue: [y parent left: x] ifFalse: [y parent right: x]].
    x right: y.
    y parent: x.
    ^x ]
  removeFixup: anX parent: anXParent [ | x xParent |
    x := anX.
    xParent := anXParent.
    [x ~~ root and: [x isNil or: [x color == #black]]] whileTrue: [
      x == xParent left
        ifTrue: [ | w |
          w := xParent right.
          w color == #red ifTrue: [
            w color: #black.
            xParent color: #red.
            self leftRotate: xParent.
            w := xParent right].
          ((w left isNil or: [w left color == #black]) and: [w right isNil or: [w right color == #black]])
            ifTrue: [w color: #red. x := xParent. xParent := x parent]
            ifFalse: [
              (w right isNil or: [w right color == #black]) ifTrue: [
                w left color: #black.
                w color: #red.
                self rightRotate: w.
                w := xParent right].
              w color: xParent color.
              xParent color: #black.
              w right notNil ifTrue: [w right color: #black].
              self leftRotate: xParent.
              x := root.
              xParent := x parent]]
        ifFalse: [ | w |
          w := xParent left.
          w color == #red ifTrue: [
            w color: #black.
            xParent color: #red.
            self rightRotate: xParent.
            w := xParent left].
          ((w right isNil or: [w right color == #black]) and: [w left isNil or: [w left color == #black]])
            ifTrue: [w color: #red. x := xParent. xParent := x parent]
            ifFalse: [
              (w left isNil or: [w left color == #black]) ifTrue: [
                w right color: #black.
                w color: #red.
                self leftRotate: w.
                w := xParent left].
              w color: xParent color.
              xParent color: #black.
              w left notNil ifTrue: [w left color: #black].
              self rightRotate: xParent.
              x := root.
              xParent := x parent]]].
    x notNil ifTrue: [x color: #black] ]
]

Object subclass: AwfyCollisionDetector [
  | state horizontal vertical |
  AwfyCollisionDetector class >> new [ ^super new init ]
  init [
    state := AwfyRedBlackTree new.
    horizontal := AwfyVector2D x: 2.0 y: 0.0.
    vertical := AwfyVector2D x: 0.0 y: 2.0 ]
  handleNewFrame: frame [ | motions seen toRemove allReduced collisions |
    motions := AwfyVector new.
    seen := AwfyRedBlackTree new.
    frame forEach: [:aircraft | | oldPosition newPosition |
      oldPosition := state at: aircraft callsign put: aircraft position.
      newPosition := aircraft position.
      seen at: aircraft callsign put: true.
      oldPosition isNil ifTrue: [oldPosition := newPosition].
      motions append: (AwfyMotion new: aircraft callsign old: oldPosition new: newPosition)].
    toRemove := AwfyVector new.
    state forEach: [:key :value | (seen at: key) isNil ifTrue: [toRemove append: key]].
    toRemove forEach: [:e | state removeKey: e].
    allReduced := self reduceCollisionSet: motions.
    collisions := AwfyVector new.
    allReduced forEach: [:reduced |
      1 to: reduced size do: [:i | | motion1 |
        motion1 := reduced at: i.
        i + 1 to: reduced size do: [:j | | motion2 collision |
          motion2 := reduced at: j.
          collision := motion1 findIntersection: motion2.
          collision notNil ifTrue: [collisions append: (AwfyCollision a: motion1 callsign b: motion2 callsign position: collision)]]]].
    ^collisions ]
  isInVoxel: voxel motion: motion [ | init fin vS r vX x0 xv vY y0 yv lowX highX lowY highY |
    (voxel x > 1000.0 or: [voxel x < 0.0 or: [voxel y > 1000.0 or: [voxel y < 0.0]]]) ifTrue: [^false].
    init := motion posOne.
    fin := motion posTwo.
    vS := 2.0.
    r := 1.0 / 2.0.
    vX := voxel x.
    x0 := init x.
    xv := fin x - init x.
    vY := voxel y.
    y0 := init y.
    yv := fin y - init y.
    lowX := (vX - r - x0) / xv.
    highX := (vX + vS + r - x0) / xv.
    xv < 0.0 ifTrue: [ | tmp | tmp := lowX. lowX := highX. highX := tmp].
    lowY := (vY - r - y0) / yv.
    highY := (vY + vS + r - y0) / yv.
    yv < 0.0 ifTrue: [ | tmp | tmp := lowY. lowY := highY. highY := tmp].
    ^(((xv = 0.0 and: [vX <= (x0 + r) and: [(x0 - r) <= (vX + vS)]])
        or: [(lowX <= 1.0 and: [1.0 <= highX]) or: [(lowX <= 0.0 and: [0.0 <= highX]) or: [0.0 <= lowX and: [highX <= 1.0]]]])
      and: [((yv = 0.0 and: [vY <= (y0 + r) and: [(y0 - r) <= (vY + vS)]])
        or: [(lowY <= 1.0 and: [1.0 <= highY]) or: [(lowY <= 0.0 and: [0.0 <= highY]) or: [0.0 <= lowY and: [highY <= 1.0]]]])
      and: [xv = 0.0 or: [yv = 0.0
        or: [(lowY <= highX and: [highX <= highY]) or: [(lowY <= lowX and: [lowX <= highY]) or: [lowX <= lowY and: [highY <= highX]]]]]]]) ]
  putIntoMap: voxelMap voxel: voxel motion: motion [ | array |
    array := voxelMap at: voxel.
    array isNil ifTrue: [array := AwfyVector new. voxelMap at: voxel put: array].
    array append: motion ]
  recurse: voxelMap seen: seen voxel: nextVoxel motion: motion [
    (self isInVoxel: nextVoxel motion: motion) ifFalse: [^self].
    (seen at: nextVoxel put: true) notNil ifTrue: [^self].
    self putIntoMap: voxelMap voxel: nextVoxel motion: motion.
    self recurse: voxelMap seen: seen voxel: (nextVoxel minus: horizontal) motion: motion.
    self recurse: voxelMap seen: seen voxel: (nextVoxel plus: horizontal) motion: motion.
    self recurse: voxelMap seen: seen voxel: (nextVoxel minus: vertical) motion: motion.
    self recurse: voxelMap seen: seen voxel: (nextVoxel plus: vertical) motion: motion.
    self recurse: voxelMap seen: seen voxel: ((nextVoxel minus: horizontal) minus: vertical) motion: motion.
    self recurse: voxelMap seen: seen voxel: ((nextVoxel minus: horizontal) plus: vertical) motion: motion.
    self recurse: voxelMap seen: seen voxel: ((nextVoxel plus: horizontal) minus: vertical) motion: motion.
    self recurse: voxelMap seen: seen voxel: ((nextVoxel plus: horizontal) plus: vertical) motion: motion ]
  reduceCollisionSet: motions [ | voxelMap result |
    voxelMap := AwfyRedBlackTree new.
    motions forEach: [:motion | self drawMotionOnVoxelMap: voxelMap motion: motion].
    result := AwfyVector new.
    voxelMap forEach: [:key :value | value size > 1 ifTrue: [result append: value]].
    ^result ]
  voxelHash: position [ | xDiv yDiv x y |
    xDiv := (position x / 2.0) truncated.
    yDiv := (position y / 2.0) truncated.
    x := 2.0 * xDiv.
    y := 2.0 * yDiv.
    position x < 0 ifTrue: [x := x - 2.0].
    position y < 0 ifTrue: [y := y - 2.0].
    ^AwfyVector2D x: x y: y ]
  drawMotionOnVoxelMap: voxelMap motion: motion [ | seen |
    seen := AwfyRedBlackTree new.
    self recurse: voxelMap seen: seen voxel: (self voxelHash: motion posOne) motion: motion ]
]

Object subclass: AwfySimulator [
  | aircraft |
  AwfySimulator class >> new: numAircraft [ ^self new init: numAircraft ]
  init: numAircraft [
    aircraft := AwfyVector new.
    0 to: numAircraft - 1 do: [:i | aircraft append: (AwfyCallSign new: i)] ]
  simulate: time [ | frame |
    frame := AwfyVector new.
    0 to: aircraft size - 1 by: 2 do: [:i |
      frame append: (AwfyAircraft new: (aircraft at: i + 1)
        position: (AwfyVector3D x: time y: (time cos * 2) + (i * 3) z: 10.0)).
      frame append: (AwfyAircraft new: (aircraft at: i + 2)
        position: (AwfyVector3D x: time y: (time sin * 2) + (i * 3) z: 10.0))].
    ^frame ]
]

AwfyBenchmark subclass: AwfyCD [
  benchmark: numAircrafts [ | numFrames simulator detector actualCollisions |
    numFrames := 200.
    simulator := AwfySimulator new: numAircrafts.
    detector := AwfyCollisionDetector new.
    actualCollisions := 0.
    0 to: numFrames - 1 do: [:i | | time collisions |
      time := i / 10.0.
      collisions := detector handleNewFrame: (simulator simulate: time).
      actualCollisions := actualCollisions + collisions size].
    ^actualCollisions ]
  innerBenchmarkLoop: innerIterations [ ^self verify: (self benchmark: innerIterations) for: innerIterations ]
  verify: actualCollisions for: numAircrafts [ | expected |
    expected := #(1000 14484 500 14484 250 10830 200 8655 100 4305 10 390 2 42).
    1 to: expected size by: 2 do: [:i | (expected at: i) = numAircrafts ifTrue: [^actualCollisions = (expected at: i + 1)]].
    Transcript showCr: 'no verification result for ', numAircrafts printString, ', result is ', actualCollisions printString.
    ^false ]
]
