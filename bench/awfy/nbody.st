"Are We Fast Yet benchmark, ported from its SOM version. MIT licence, and the Computer Language
 Benchmarks Game revised BSD licence: see bench/awfy/LICENSE.

 The inner-iteration count is the number of steps (verified counts: those of SOM, plus 2000,
 5000 and 10000 computed with the same operations in IEEE doubles by CPython, which also
 reproduces SOM's values)."

Object subclass: AwfyBody [
  | x y z vx vy vz mass |
  AwfyBody class >> solarMass [ ^4.0 * self pi * self pi ]
  AwfyBody class >> pi [ ^3.141592653589793 ]
  AwfyBody class >> daysPerYear [ ^365.24 ]
  AwfyBody class >> x: x y: y z: z vx: vx vy: vy vz: vz mass: mass [
    ^self new x: x y: y z: z vx: vx vy: vy vz: vz mass: mass ]
  x: anX y: aY z: aZ vx: aVX vy: aVY vz: aVZ mass: aMass [ | dpy |
    dpy := AwfyBody daysPerYear.
    x := anX. y := aY. z := aZ.
    vx := aVX * dpy. vy := aVY * dpy. vz := aVZ * dpy.
    mass := aMass * AwfyBody solarMass ]
  x [ ^x ] y [ ^y ] z [ ^z ]
  vx [ ^vx ] vy [ ^vy ] vz [ ^vz ]
  mass [ ^mass ]
  x: v [ x := v ] y: v [ y := v ] z: v [ z := v ]
  vx: v [ vx := v ] vy: v [ vy := v ] vz: v [ vz := v ]
  offsetMomentumX: px y: py z: pz [ | sm |
    sm := AwfyBody solarMass.
    vx := 0.0 - (px / sm).
    vy := 0.0 - (py / sm).
    vz := 0.0 - (pz / sm) ]
  AwfyBody class >> jupiter [
    ^self x: 4.84143144246472090e0 y: -1.16032004402742839e0 z: -1.03622044471123109e-1
      vx: 1.66007664274403694e-3 vy: 7.69901118419740425e-3 vz: -6.90460016972063023e-5
      mass: 9.54791938424326609e-4 ]
  AwfyBody class >> saturn [
    ^self x: 8.34336671824457987e0 y: 4.12479856412430479e0 z: -4.03523417114321381e-1
      vx: -2.76742510726862411e-3 vy: 4.99852801234917238e-3 vz: 2.30417297573763929e-5
      mass: 2.85885980666130812e-4 ]
  AwfyBody class >> uranus [
    ^self x: 1.28943695621391310e1 y: -1.51111514016986312e1 z: -2.23307578892655734e-1
      vx: 2.96460137564761618e-3 vy: 2.37847173959480950e-3 vz: -2.96589568540237556e-5
      mass: 4.36624404335156298e-5 ]
  AwfyBody class >> neptune [
    ^self x: 1.53796971148509165e1 y: -2.59193146099879641e1 z: 1.79258772950371181e-1
      vx: 2.68067772490389322e-3 vy: 1.62824170038242295e-3 vz: -9.51592254519715870e-5
      mass: 5.15138902046611451e-5 ]
  AwfyBody class >> sun [ ^self x: 0.0 y: 0.0 z: 0.0 vx: 0.0 vy: 0.0 vz: 0.0 mass: 1.0 ]
]

Object subclass: AwfyNBodySystem [
  | bodies |
  AwfyNBodySystem class >> new [ ^super new init ]
  init [ bodies := self createBodies ]
  createBodies [ | px py pz bs |
    px := py := pz := 0.0.
    bs := Array new: 5.
    bs at: 1 put: AwfyBody sun; at: 2 put: AwfyBody jupiter; at: 3 put: AwfyBody saturn;
      at: 4 put: AwfyBody uranus; at: 5 put: AwfyBody neptune.
    bs do: [:b |
      px := px + (b vx * b mass).
      py := py + (b vy * b mass).
      pz := pz + (b vz * b mass)].
    (bs at: 1) offsetMomentumX: px y: py z: pz.
    ^bs ]
  advance: dt [
    1 to: bodies size do: [:i | | iBody |
      iBody := bodies at: i.
      i + 1 to: bodies size do: [:j | | jBody dx dy dz dSquared distance mag |
        jBody := bodies at: j.
        dx := iBody x - jBody x.
        dy := iBody y - jBody y.
        dz := iBody z - jBody z.
        dSquared := (dx * dx) + (dy * dy) + (dz * dz).
        distance := dSquared sqrt.
        mag := dt / (dSquared * distance).
        iBody vx: iBody vx - (dx * jBody mass * mag).
        iBody vy: iBody vy - (dy * jBody mass * mag).
        iBody vz: iBody vz - (dz * jBody mass * mag).
        jBody vx: jBody vx + (dx * iBody mass * mag).
        jBody vy: jBody vy + (dy * iBody mass * mag).
        jBody vz: jBody vz + (dz * iBody mass * mag)]].
    bodies do: [:body |
      body x: body x + (dt * body vx).
      body y: body y + (dt * body vy).
      body z: body z + (dt * body vz)] ]
  energy [ | e |
    e := 0.0.
    1 to: bodies size do: [:i | | iBody |
      iBody := bodies at: i.
      e := e + (0.5 * iBody mass * ((iBody vx * iBody vx) + (iBody vy * iBody vy) + (iBody vz * iBody vz))).
      i + 1 to: bodies size do: [:j | | jBody dx dy dz distance |
        jBody := bodies at: j.
        dx := iBody x - jBody x.
        dy := iBody y - jBody y.
        dz := iBody z - jBody z.
        distance := ((dx * dx) + (dy * dy) + (dz * dz)) sqrt.
        e := e - ((iBody mass * jBody mass) / distance)]].
    ^e ]
]

AwfyBenchmark subclass: AwfyNBody [
  innerBenchmarkLoop: innerIterations [ | system |
    system := AwfyNBodySystem new.
    1 to: innerIterations do: [:i | system advance: 0.01].
    ^self verify: system energy for: innerIterations ]
  verify: result for: innerIterations [ | expected |
    expected := #(1 -0.16907495402506745 1000 -0.169087605234606 2000 -0.16907160686959144
      2500 -0.16904494640912998 5000 -0.16902000037197631 6000 -0.16906451438666262
      10000 -0.16901644126443094 15000 -0.169057006678299 40000 -0.16905240492390325
      100000 -0.16907985939165887 250000 -0.1690859889909308 600000 -0.16909732952327347
      1500000 -0.1690571525383204 4000000 -0.1690492626284344 10000000 -0.1690778416543499
      16000000 -0.1690175726653723).
    1 to: expected size by: 2 do: [:i | (expected at: i) = innerIterations ifTrue: [^result = (expected at: i + 1)]].
    Transcript showCr: 'no verification result for ', innerIterations printString, ', result is ', result printString.
    ^false ]
]
