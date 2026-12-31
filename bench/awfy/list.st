"Are We Fast Yet benchmark, ported from its SOM version. MIT licence: see bench/awfy/LICENSE."

Object subclass: AwfyListElement [
  | val next |
  AwfyListElement class >> new: n with: e [ ^self new initialize: n with: e ]
  initialize: n with: e [ val := n. next := e ]
  sum [ next ifNil: [^val] ifNotNil: [^val + next sum] ]
  length [ next ifNil: [^1] ifNotNil: [^1 + next length] ]
  next [ ^next ]
]

AwfyBenchmark subclass: AwfyList [
  | takCount |
  benchmark [ | result |
    takCount := 0.
    result := self takX: (self makeList: 15) y: (self makeList: 10) z: (self makeList: 6).
    ^result length + result sum ]
  verifyResult: result [ ^65 = result and: [takCount = 2809] ]
  makeList: length [
    length = 0 ifTrue: [^nil] ifFalse: [^AwfyListElement new: length with: (self makeList: length - 1)] ]
  isShorter: x than: y [ | xTail yTail |
    xTail := x. yTail := y.
    [yTail isNil] whileFalse: [
      xTail ifNil: [^true].
      xTail := xTail next.
      yTail := yTail next].
    ^false ]
  takX: x y: y z: z [
    takCount := takCount + 1.
    (self isShorter: y than: x)
      ifTrue: [^self takX: (self takX: x next y: y z: z) y: (self takX: y next y: z z: x) z: (self takX: z next y: x z: y)]
      ifFalse: [^z] ]
]
