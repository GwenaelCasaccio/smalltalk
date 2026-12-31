"Are We Fast Yet benchmark, ported from its SOM version. MIT licence: see bench/awfy/LICENSE."

AwfyBenchmark subclass: AwfyQueens [
  | freeMaxs freeRows freeMins queenRows count checksum |
  benchmark [ | result |
    count := 0.
    checksum := 0.
    result := true.
    1 to: 10 do: [:i | result := result and: [self queens]].
    ^result ]
  verifyResult: result [ ^result and: [1130 = count and: [20884 = checksum]] ]
  queens [ | result |
    freeRows := Array new: 8 withAll: true.
    freeMaxs := Array new: 16 withAll: true.
    freeMins := Array new: 16 withAll: true.
    queenRows := Array new: 8 withAll: -1.
    result := self placeQueen: 1.
    checksum := ((((checksum * 31) + ((queenRows at: 1) - 1)) * 31) + ((queenRows at: 8) - 1)) bitAnd: 65535.
    ^result ]
  placeQueen: c [
    count := count + 1.
    1 to: 8 do: [:r |
      (self row: r column: c) ifTrue: [
        queenRows at: r put: c.
        self row: r column: c put: false.
        c = 8 ifTrue: [^true].
        (self placeQueen: c + 1) ifTrue: [^true].
        self row: r column: c put: true]].
    ^false ]
  row: r column: c [ ^(freeRows at: r) and: [(freeMaxs at: c + r) and: [freeMins at: c - r + 8]] ]
  row: r column: c put: v [
    freeRows at: r put: v.
    freeMaxs at: c + r put: v.
    freeMins at: c - r + 8 put: v ]
]
