"Are We Fast Yet benchmark, ported from its SOM version. MIT licence: see bench/awfy/LICENSE."

AwfyBenchmark subclass: AwfyStorage [
  | count leafSum |
  benchmark [ | random |
    random := AwfyRandom new.
    count := 0.
    leafSum := 0.
    self buildTreeDepth: 7 with: random.
    ^leafSum ]
  verifyResult: result [ ^22420 = result and: [5461 = count] ]
  buildTreeDepth: depth with: random [ | node |
    count := count + 1.
    depth = 1 ifTrue: [ | leaf |
      leaf := Array new: random next \\ 10 + 1.
      leafSum := leafSum + leaf size.
      ^leaf].
    node := Array new: 4.
    1 to: 4 do: [:i | node at: i put: (self buildTreeDepth: depth - 1 with: random)].
    ^node ]
]
