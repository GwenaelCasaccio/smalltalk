"Apprendre (epic #753), step 8 (99-learnphysics.st): units, simulations, measures, circuits and
 questions whose answers are quantities. Done when: a free-fall simulation is used as a question and
 its result is checked with units."

TestCase subclass: UnitsTest [
  numbers [ ^{{'9,81'. 981/100. 3}. {'2020'. 2020. 4}. {'0,0050'. 1/200. 2}. {'3e-3'. 3/1000. 1}. {'1,5 × 10^3'. 1500. 2}. {'-2,5'. -5/2. 2}. {'12.50'. 25/2. 4}} ]
  testNumbersAreReadExactly: d [
    <data: #numbers>
    | n |
    n := Units parseNumber: d first.
    (self expect: n first) to equal: (d at: 2).
    (self expect: (n at: 2)) to equal: (d at: 3)
  ]
  units [ ^{{'km/h'. 5/18. #(1 0 -1 0 0 0)}. {'m/s^2'. 1. #(1 0 -2 0 0 0)}. {'m·s⁻²'. 1. #(1 0 -2 0 0 0)}. {'kΩ'. 1000. #(2 1 -3 -2 0 0)}.
    {'µF'. 1/1000000. #(-2 -1 4 2 0 0)}. {'N.m'. 1. #(2 1 -2 0 0 0)}. {'kg'. 1. #(0 1 0 0 0 0)}. {'mm'. 1/1000. #(1 0 0 0 0 0)}. {'min'. 60. #(0 0 1 0 0 0)}.
    {'mL'. 1/1000000. #(3 0 0 0 0 0)}. {'°'. 1. #(0 0 0 0 0 0)}} ]
  testUnits: d [
    <data: #units>
    | u |
    u := Units parseUnit: d first.
    (self expect: u first) to equal: (d at: 2).
    (self expect: u last) to equal: (d at: 3)
  ]
  testNotUnits [
    #('xyz' 'mmin' 'm/' '/s' 'm^9' 'kdeg' 'm^x') do: [:s | (self expect: (Units parseUnit: s)) to beNil]
  ]
  testFormatWithSignificantFigures [
    (self expect: (Units format: 2.0193 sig: 3)) to equal: '2,02'.
    (self expect: (Units format: 0.0012345 sig: 2)) to equal: '0,0012'.
    (self expect: (Units format: 1234.5 sig: 3)) to equal: '1,23 × 10^3'.
    (self expect: (Units parseNumber: '1,23 × 10^3') first) to equal: 1230.
    (self expect: (Units format: 9.996 sig: 3)) to equal: '10,0'.
    (self expect: (Units format: -0.5 sig: 2)) to equal: '-0,50'.
    (self expect: (Units exact: 3/40)) to equal: '0,075'.
    (self expect: (Units exactRound: 2.0193 sig: 3)) to equal: 101/50
  ]
  testQuantities [
    | q |
    q := Quantity parse: '72 km/h'.
    (self expect: q value) to equal: 20.
    (self expect: q unit) to equal: 'km/h'.
    q := Quantity parse: '4,7 kΩ'.
    (self expect: q value) to equal: 4700.
    (self expect: q sigFigs) to equal: 2.
    (self expect: (Quantity parse: '0,5') hasUnit) to beFalse.
    #('' 'abc' 'm' '3 furlongs') do: [:s | (self expect: [Quantity parse: s]) to raise: LearnError].
    (self expect: [Quantity parse: (String new: 200 withAll: $1)]) to raise: LearnError
  ]
]

TestCase subclass: SimulationTest [
  heights [ ^#(5 20 45 80) ]
  "the simulation agrees with the formula"
  testFreeFallAgreesWithTheFormula: h [
    <data: #heights>
    | sim t |
    sim := FreeFallSim height: h speed: 0 g: 981/100.
    t := sim timeToGround.
    (self expect: (t - (2 * h / 9.81) sqrt) abs < 0.0001) to beTrue.
    (self expect: (sim speed - (2 * 9.81 * h) sqrt) abs < 0.01) to beTrue
  ]
  testDragSlowsTheFall [
    (self expect: (FreeFallSim height: 45 speed: 0 g: 9.81 drag: 0.05 mass: 1) timeToGround)
      to beGreaterThan: (FreeFallSim height: 45 speed: 0 g: 9.81) timeToGround
  ]
  testTheSameRunGivesTheSameSamples [
    | a b |
    a := FreeFallSim height: 20 speed: 0 g: 9.81. a timeToGround.
    b := FreeFallSim height: 20 speed: 0 g: 9.81. b timeToGround.
    (self expect: a samples = b samples) to beTrue.
    (self expect: a samples size) to beGreaterThan: 100
  ]
  testInclinedPlane [
    | t |
    t := (InclinedPlaneSim angle: 30 mu: 0 g: 9.81) timeToTravel: 2.
    (self expect: (t - (2 * 2 / (9.81 * 0.5)) sqrt) abs < 0.0001) to beTrue.
    "static friction: tan 10° < 0.5, the ball stays"
    (self expect: ((InclinedPlaneSim angle: 10 mu: 0.5 g: 9.81) timeToTravel: 2)) to beNil
  ]
  testPendulum [
    | small large |
    small := (PendulumSim length: 1 angle: 5 g: 9.81) period.
    (self expect: (small / (2 * Units pi * (1 / 9.81) sqrt) - 1) abs < 0.002) to beTrue.
    large := (PendulumSim length: 1 angle: 60 g: 9.81) period.
    "the period grows with the amplitude: about 7 % at 60°"
    (self expect: (large / small - 1.07) abs < 0.01) to beTrue
  ]
  testCapacitor [
    | sim |
    sim := RCCircuitSim r: 1000 c: 1/10000 e: 12.
    (self expect: ((sim timeToReach: 1 - -1 exp) / sim tau - 1) abs < 0.001) to beTrue
  ]
  testRefraction [
    (self expect: ((Refraction n1: 1 n2: 3/2 incidence: 30) refractedAngle - 19.4712) abs < 0.001) to beTrue.
    (self expect: (Refraction n1: 3/2 n2: 1 incidence: 60) refractedAngle) to beNil.
    (self expect: ((Refraction n1: 3/2 n2: 1 incidence: 0) criticalAngle - 41.81) abs < 0.01) to beTrue.
    (self expect: (Refraction n1: 1 n2: 3/2 incidence: 0) criticalAngle) to beNil
  ]
  testBadParameters [
    (self expect: [FreeFallSim height: 0 speed: 0 g: 9.81]) to raise: LearnError.
    (self expect: [InclinedPlaneSim angle: 90 mu: 0 g: 9.81]) to raise: LearnError.
    (self expect: [PendulumSim length: -1 angle: 5 g: 9.81]) to raise: LearnError.
    (self expect: [RCCircuitSim r: 0 c: 1 e: 1]) to raise: LearnError.
    (self expect: [Refraction n1: 1 n2: 0.5 incidence: 10]) to raise: LearnError
  ]
  "the table of a run for the console, and the plot of it: checksums"
  testTableAndPlotChecksums [
    | sim |
    sim := FreeFallSim height: 20 speed: 0 g: 9.81.
    sim recordEvery: 20.
    sim timeToGround.
    (self expect: (sim lines: #('y' 'v') units: #('m' 'm/s') every: 1) first) to equal: 't = 0 s   y = 20,0 m   v = 0 m/s'.
    (self expect: (((sim lines: #('y' 'v') units: #('m' 'm/s') every: 1) inject: '' into: [:a :l | a , l]) size)) to beGreaterThan: 100.
    (self expect: ((PhysicsFigures plot: sim samples x: 1 y: 2 xLabel: 't (s)' yLabel: 'y (m)') fingerprint copyFrom: 1 to: 8)) to equal: self class plotChecksum
  ]
  SimulationTest class >> plotChecksum [ ^'3f193ab9' ]
]

TestCase subclass: MeasurementTest [
  testMeanDeviationUncertainty [
    | m |
    m := Measurement values: #(10 12 11 13 9) unit: 's'.
    (self expect: m mean) to equal: 11.
    (self expect: (m stdDev - 2.5 sqrt) abs < 0.000001) to beTrue.
    (self expect: (m uncertainty - (2.5 sqrt / 5 sqrt)) abs < 0.000001) to beTrue.
    (self expect: m text) to equal: '(11,00 ± 0,71) s'
  ]
  testSimulatedSeries [
    | a b |
    a := Measurement of: 2 spread: 1/20 count: 8 seed: 3 unit: 's'.
    b := Measurement of: 2 spread: 1/20 count: 8 seed: 3 unit: 's'.
    (self expect: a values) to equal: b values.
    (self expect: (a values allSatisfy: [:v | v between: 1.95 and: 2.05])) to beTrue.
    (self expect: [Measurement values: #(1) unit: 's']) to raise: LearnError
  ]
]

TestCase subclass: CircuitDiagramTest [
  testSeriesCircuit [
    | c |
    c := CircuitDiagram series: #(#battery #switch #resistor #lamp #ammeter).
    (self expect: (c scene fingerprint copyFrom: 1 to: 8)) to equal: self class checksum.
    (self expect: [CircuitDiagram series: #(#lamp)]) to raise: LearnError.
    (self expect: [CircuitDiagram series: #(#battery #flux)]) to raise: LearnError.
    (self expect: [CircuitDiagram series: #()]) to raise: LearnError
  ]
  CircuitDiagramTest class >> checksum [ ^'9503a8b1' ]
]

TestCase subclass: PhysicsGraphTest [
  testPhysicsNotions [
    <timeout: 60000>
    | g |
    g := KnowledgeGraph physics.
    (self expect: g size) to equal: 10.
    (self expect: g subject) to equal: #physics.
    (self expect: (g notionOfMisconception: #'unit-prefix') id) to equal: #units.
    "every kind of question names a notion of the graph, and its distractors misconceptions of the graph"
    PhysicsGenerator all do: [:gen | | it |
      (self expect: (g includes: gen notion)) to beTrue.
      it := gen itemFor: 1.
      it distractors do: [:d | (self expect: (g notionOfMisconception: d first) notNil) to beTrue]]
  ]
]

TestCase subclass: PhysicsItemTest [
  "done when (#747): the free-fall simulation is the question, and its result is checked with units"
  testAFreeFallSimulationIsAQuestionCheckedWithUnits [
    | it h t |
    it := (PhysicsGenerator forKind: #'free-fall-time') itemFor: 7.
    h := (it statement copyFrom: (it statement indexOfSubstring: 'hauteur de ') + 11 to: (it statement indexOfSubstring: ' m (')) trimSeparators asNumber.
    t := (2 * h / 9.81) sqrt.
    "the expected value comes from the simulation and agrees with the formula"
    (self expect: (it expected - t) abs < 0.0001) to beTrue.
    (self expect: (it answer endsWith: ' s')) to beTrue.
    (self expect: (it correct: it answer) verdict) to equal: #correct.
    (self expect: (it correct: (Units format: t * 1000 sig: 3) , ' ms') verdict) to equal: #correct.
    (self expect: (it correct: (Units format: t sig: 3)) detail) to equal: #'learn.form.unit'.
    (self expect: (it correct: (Units format: t sig: 3) , ' m') misconception) to equal: #'unit-dimension'.
    (self expect: (it correct: (Units format: t sig: 3) , ' min') misconception) to equal: #'unit-prefix'.
    (self expect: (it correct: (Units format: 2 * h / 9.81 sig: 3) , ' s') misconception) to equal: #'fall-no-sqrt'.
    (self expect: (it correct: (Units format: t sig: 1) , ' s') detail) to equal: #'learn.form.sigfigs'.
    (self expect: (it correct: (Units format: t sig: 4) , ' s') verdict) to equal: #correct.
    (self expect: (it correct: 'vite') verdict) to equal: #unreadable.
    "the figure does not give the time away"
    (self expect: (it figure svg includesSubstring: (Units format: t sig: 3))) to beFalse
  ]
  kinds [ ^PhysicsGenerator all collect: [:g | g kind] ]
  testEveryKindAcceptsItsAnswerAndReplays: aKind [
    <data: #kinds>
    <timeout: 60000>
    | gen |
    gen := PhysicsGenerator forKind: aKind.
    1 to: 4 do: [:seed | | it |
      it := gen itemFor: seed.
      (self expect: (it correct: it answer) verdict) to equal: #correct.
      (self expect: (gen itemFor: seed) statement) to equal: it statement.
      (self expect: it replay answer) to equal: it answer.
      it distractors do: [:d | (self expect: (it correct: (Units format: d last / (Units parseUnit: it unit) first sig: 3) , ' ' , it unit) isCorrect) to beFalse]]
  ]
  testConversionsMustBeInTheUnitAsked [
    | it q |
    it := (PhysicsGenerator forKind: #'unit-conversion') itemFor: 1.
    q := it statement copyFrom: (it statement indexOf: $ ) + 1 to: (it statement indexOfSubstring: ' en ') - 1.
    (self expect: (it correct: q) detail) to equal: #'learn.form.inUnit'.
    (self expect: (it correct: it answer) verdict) to equal: #correct
  ]
  testASettingIsCheckedBySimulation [
    <timeout: 30000>
    | it a |
    it := (PhysicsGenerator forKind: #'incline-setting') itemFor: 2.
    a := it expected.
    (self expect: (it correct: (Units format: a sig: 3) , '°') verdict) to equal: #correct.
    (self expect: (it correct: (Units format: a * 1.1 sig: 3) , '°') isCorrect) to beFalse.
    (self expect: (it correct: (Units format: a sig: 3)) detail) to equal: #'learn.form.unit'
  ]
  testForgottenConversionsAreNamed [
    | it |
    it := (PhysicsGenerator forKind: #'ohm-law') itemFor: 3.
    (self expect: (it correct: (Units exact: it expected * 1000) , ' V') misconception) to equal: #'unit-prefix'
  ]
]
