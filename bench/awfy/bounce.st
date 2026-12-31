"Are We Fast Yet benchmark, ported from its SOM version. MIT licence: see bench/awfy/LICENSE."

Object subclass: AwfyBall [
  | x y xVel yVel |
  AwfyBall class >> new: random [ ^self new initialize: random ]
  initialize: random [
    x := random next \\ 500.
    y := random next \\ 500.
    xVel := (random next \\ 300) - 150.
    yVel := (random next \\ 300) - 150 ]
  bounce [ | xLimit yLimit bounced |
    xLimit := yLimit := 500.
    bounced := false.
    x := x + xVel.
    y := y + yVel.
    x > xLimit ifTrue: [x := xLimit. xVel := 0 - xVel abs. bounced := true].
    x < 0 ifTrue: [x := 0. xVel := xVel abs. bounced := true].
    y > yLimit ifTrue: [y := yLimit. yVel := 0 - yVel abs. bounced := true].
    y < 0 ifTrue: [y := 0. yVel := yVel abs. bounced := true].
    ^bounced ]
]

AwfyBenchmark subclass: AwfyBounce [
  benchmark [ | ballCount balls bounces random |
    random := AwfyRandom new.
    ballCount := 100.
    bounces := 0.
    balls := Array new: ballCount.
    1 to: ballCount do: [:i | balls at: i put: (AwfyBall new: random)].
    1 to: 50 do: [:i | balls do: [:ball | ball bounce ifTrue: [bounces := bounces + 1]]].
    ^bounces ]
  verifyResult: result [ ^1331 = result ]
]
