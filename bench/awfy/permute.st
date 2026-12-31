"Are We Fast Yet benchmark, ported from its SOM version. MIT licence: see bench/awfy/LICENSE."

AwfyBenchmark subclass: AwfyPermute [
  | count checksum v |
  benchmark [
    count := 0.
    checksum := 0.
    v := #(0 1 2 3 4 5 6) copy.
    self permute: 7.
    ^checksum ]
  verifyResult: result [ ^720 = result and: [8660 = count] ]
  permute: n [
    count := count + 1.
    n ~= 1
      ifTrue: [
        self permute: n - 1.
        n - 1 to: 1 by: -1 do: [:i |
          self swap: n with: i.
          self permute: n - 1.
          self swap: n with: i]]
      ifFalse: [checksum := ((checksum * 31) + (v at: 1)) bitAnd: 65535] ]
  swap: i with: j [ | tmp |
    tmp := v at: i.
    v at: i put: (v at: j).
    v at: j put: tmp ]
]
