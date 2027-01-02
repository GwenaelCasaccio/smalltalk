"Apprendre (epic #753), step 8: physics.
 - Units: the units of the SI and a few usual ones, with prefixes, as exact factors and dimension
   vectors (m kg s A K mol); it reads what learners type (9,81 m/s², 2020 ms, 4,7 kΩ, 72 km/h,
   3,0e-3 A, 48,8°) and counts significant figures. Numbers are read exactly (fractions).
 - Quantity: a value in SI units, its dimension, and how it was written (significant figures, unit).
 - Simulation: deterministic fixed-step simulations (fourth-order Runge-Kutta on Floats, same steps
   every time): free fall, inclined plane, simple pendulum, charge of a capacitor. Events (the ground
   reached, a zero crossing, a threshold) are located inside the step by linear interpolation.
   Refraction is the Snell-Descartes law.
 - Measurement: a series of measures, its mean, standard deviation and type A standard uncertainty,
   written with the uncertainty on two significant figures.
 - CircuitDiagram: a series circuit drawn with the usual symbols.
 - PhysicsFigures: the figures of the questions, which never show the answer.
 - PhysicsCatalog and KnowledgeGraph physics: the notions, prerequisites and misconceptions.
 - PhysicsItem: a question whose answer is a quantity. An answer is read with its unit: a missing
   unit or the wrong number of significant figures (more than one away) is the wrong form, another
   dimension is a misconception, a value off by a unit factor (1000, 3.6, 60) is a forgotten
   conversion, and the distractors name the other misconceptions. SettingItem checks a setting by
   running the simulation with it.
 - PhysicsGenerator: one subclass per kind of question; the expected values come from the
   simulations, not from the formulas (the tests compare both)."

Object subclass: Units [
  "symbol -> {factor. dimensions (m kg s A K mol)}"
  Units class >> table [
    ^{'m' -> {1. #(1 0 0 0 0 0)}. 'g' -> {1/1000. #(0 1 0 0 0 0)}. 's' -> {1. #(0 0 1 0 0 0)}.
      'A' -> {1. #(0 0 0 1 0 0)}. 'K' -> {1. #(0 0 0 0 1 0)}. 'mol' -> {1. #(0 0 0 0 0 1)}.
      'min' -> {60. #(0 0 1 0 0 0)}. 'h' -> {3600. #(0 0 1 0 0 0)}. 'L' -> {1/1000. #(3 0 0 0 0 0)}.
      'N' -> {1. #(1 1 -2 0 0 0)}. 'J' -> {1. #(2 1 -2 0 0 0)}. 'W' -> {1. #(2 1 -3 0 0 0)}.
      'Pa' -> {1. #(-1 1 -2 0 0 0)}. 'Hz' -> {1. #(0 0 -1 0 0 0)}. 'C' -> {1. #(0 0 1 1 0 0)}.
      'V' -> {1. #(2 1 -3 -1 0 0)}. 'ohm' -> {1. #(2 1 -3 -2 0 0)}. 'F' -> {1. #(-2 -1 4 2 0 0)}.
      'deg' -> {1. #(0 0 0 0 0 0)}}
  ]
  Units class >> unprefixed [ ^#('min' 'h' 'deg' 'mol' 'Pa' 'Hz') ]
  Units class >> prefixes [ ^{$G -> 1000000000. $M -> 1000000. $k -> 1000. $c -> (1/100). $m -> (1/1000). $u -> (1/1000000). $n -> (1/1000000000). $p -> (1/1000000000000)} ]
  Units class >> noDimension [ ^#(0 0 0 0 0 0) ]
  Units class >> maxInput [ ^80 ]
  Units class >> pi [ ^3.141592653589793 ]
  Units class >> radians: deg [ ^deg asFloat * self pi / 180 ]
  Units class >> degrees: rad [ ^rad * 180 / self pi ]
  Units class >> replace: a with: b in: s [
    | out i j |
    out := WriteStream on: String new. i := 1.
    [j := s indexOfSubstring: a startingAt: i. j > 0] whileTrue: [
      out nextPutAll: (s copyFrom: i to: j - 1); nextPutAll: b. i := j + a size].
    out nextPutAll: (s copyFrom: i to: s size).
    ^out contents
  ]
  "the ASCII spelling of a unit: 'µF' -> 'uF', 'm·s⁻²' -> 'm.s^-2', 'kΩ' -> 'kohm', '°' -> 'deg'"
  Units class >> normalize: aString [
    | s |
    s := aString.
    #(#('·' '.') #('⋅' '.') #('⁻¹' '^-1') #('⁻²' '^-2') #('²' '^2') #('³' '^3') #('Ω' 'ohm') #('µ' 'u') #('μ' 'u') #('°' 'deg') #(' ' ''))
      do: [:p | s := self replace: p first with: p last in: s].
    ^s
  ]
  "{factor. dimensions} of a unit written by a learner, or nil when it is not a unit; '' is no unit"
  Units class >> parseUnit: aString [
    | s parts factor dims |
    s := self normalize: aString.
    s isEmpty ifTrue: [^{1. self noDimension}].
    s size > self maxInput ifTrue: [^nil].
    parts := self split: s on: $/.
    (parts isEmpty or: [parts size > 3]) ifTrue: [^nil].
    factor := 1. dims := self noDimension copy.
    parts doWithIndex: [:part :k | | sign fs |
      sign := k = 1 ifTrue: [1] ifFalse: [-1].
      fs := self split: part on: $..
      fs isEmpty ifTrue: [^nil].
      fs do: [:f | | u |
        u := self factor: f.
        u isNil ifTrue: [^nil].
        factor := factor * ((u at: 1) raisedTo: sign * (u at: 3)).
        1 to: 6 do: [:i | dims at: i put: (dims at: i) + (sign * (u at: 3) * ((u at: 2) at: i))]]].
    ^{factor. dims}
  ]
  "the pieces of s between the characters; empty when a piece is empty"
  Units class >> split: s on: aCharacter [
    | out cur |
    out := OrderedCollection new. cur := WriteStream on: String new.
    s do: [:c | c = aCharacter ifTrue: [out add: cur contents. cur := WriteStream on: String new] ifFalse: [cur nextPut: c]].
    out add: cur contents.
    (out anySatisfy: [:p | p isEmpty]) ifTrue: [^#()].
    ^out asArray
  ]
  "{factor. dimensions. exponent} of 'km^2', or nil"
  Units class >> factor: aString [
    | name exp i u |
    i := aString indexOf: $^.
    i = 0
      ifTrue: [name := aString. exp := 1]
      ifFalse: [
        name := aString copyFrom: 1 to: i - 1.
        exp := self integer: (aString copyFrom: i + 1 to: aString size).
        (exp isNil or: [exp = 0 or: [exp abs > 4]]) ifTrue: [^nil]].
    u := self unit: name.
    u isNil ifTrue: [^nil].
    ^{u first. u last. exp}
  ]
  Units class >> integer: s [
    | t |
    t := (s notEmpty and: [s first = $-]) ifTrue: [s copyFrom: 2 to: s size] ifFalse: [s].
    (t notEmpty and: [t size <= 3 and: [t allSatisfy: [:c | c isDigit]]]) ifFalse: [^nil].
    ^(t asNumber ifNil: [^nil]) * ((s first = $-) ifTrue: [-1] ifFalse: [1])
  ]
  "{factor. dimensions} of a unit name, with a prefix when the unit takes one"
  Units class >> unit: name [
    | t p rest |
    t := self table.
    t do: [:a | a key = name ifTrue: [^a value]].
    name size < 2 ifTrue: [^nil].
    p := self prefixes detect: [:a | a key = name first] ifNone: [^nil].
    rest := name copyFrom: 2 to: name size.
    (self unprefixed includes: rest) ifTrue: [^nil].
    t do: [:a | a key = rest ifTrue: [^{p value * a value first. a value last}]].
    ^nil
  ]
  "a number written by a learner: {exact value. significant figures. the rest of the text}, or nil.
   Decimal comma or point, exponent e-3 or ×10^-3."
  Units class >> parseNumber: aString [
    | s i sign int frac exp v digits sig |
    s := self replace: '−' with: '-' in: (self replace: '×' with: 'x' in: aString).
    i := 1.
    [i <= s size and: [(s at: i) = $ ]] whileTrue: [i := i + 1].
    sign := 1.
    (i <= s size and: [(s at: i) = $- or: [(s at: i) = $+]]) ifTrue: [(s at: i) = $- ifTrue: [sign := -1]. i := i + 1].
    int := WriteStream on: String new. frac := WriteStream on: String new.
    [i <= s size and: [(s at: i) isDigit]] whileTrue: [int nextPut: (s at: i). i := i + 1].
    (i < s size and: [((s at: i) = $, or: [(s at: i) = $.]) and: [(s at: i + 1) isDigit]]) ifTrue: [
      i := i + 1.
      [i <= s size and: [(s at: i) isDigit]] whileTrue: [frac nextPut: (s at: i). i := i + 1]].
    (int contents isEmpty and: [frac contents isEmpty]) ifTrue: [^nil].
    (int contents size + frac contents size) > 30 ifTrue: [^nil].
    exp := 0.
    (i < s size and: [((s at: i) = $e or: [(s at: i) = $E]) and: [(s at: i + 1) isDigit or: [(s at: i + 1) = $-]]]) ifTrue: [| e |
      e := self leadingInteger: s from: i + 1.
      e isNil ifFalse: [exp := e first. i := e last]].
    (self exponentAfter: s at: i) ifNotNil: [:e | exp := e first. i := e last].
    exp abs > 30 ifTrue: [^nil].
    v := (int contents , frac contents) asNumber / (10 raisedTo: frac contents size).
    v := exp >= 0 ifTrue: [v * (10 raisedTo: exp)] ifFalse: [v / (10 raisedTo: exp negated)].
    digits := int contents , frac contents.
    [digits size > 1 and: [digits first = $0]] whileTrue: [digits := digits copyFrom: 2 to: digits size].
    sig := (digits allSatisfy: [:c | c = $0]) ifTrue: [1] ifFalse: [digits size].
    ^{sign * v. sig. (s copyFrom: i to: s size) trimSeparators}
  ]
  "{integer. index after it} of an optionally negative integer at index i, or nil"
  Units class >> leadingInteger: s from: i [
    | j neg n |
    j := i. neg := false.
    (j <= s size and: [(s at: j) = $-]) ifTrue: [neg := true. j := j + 1].
    n := 0.
    (j <= s size and: [(s at: j) isDigit]) ifFalse: [^nil].
    [j <= s size and: [(s at: j) isDigit]] whileTrue: [n := n * 10 + (s at: j) digitValue. j := j + 1. n > 1000 ifTrue: [^nil]].
    ^{neg ifTrue: [n negated] ifFalse: [n]. j}
  ]
  "' x 10^-3' or '*10^3' at index i: {exponent. index after}, or nil"
  Units class >> exponentAfter: s at: i [
    | j |
    j := i.
    [j <= s size and: [(s at: j) = $ ]] whileTrue: [j := j + 1].
    (j <= s size and: [(s at: j) = $x or: [(s at: j) = $*]]) ifFalse: [^nil].
    j := j + 1.
    [j <= s size and: [(s at: j) = $ ]] whileTrue: [j := j + 1].
    (j + 2 <= s size and: [(s copyFrom: j to: j + 2) = '10^']) ifFalse: [^nil].
    ^self leadingInteger: s from: j + 3
  ]
  "x divided by 10^e, exactly"
  Units class >> scale: x by: e [ ^e >= 0 ifTrue: [x / (10 raisedTo: e)] ifFalse: [x * (10 raisedTo: e negated)] ]
  "{mantissa. exponent}: x rounded to n significant figures is mantissa × 10^exponent"
  Units class >> round: x sig: n [
    | k e m |
    x = 0 ifTrue: [^{0. 0}].
    k := (x asFloat abs log: 10) floor.
    e := k - n + 1.
    m := (self scale: x by: e) asFloat rounded.
    m abs >= (10 raisedTo: n) ifTrue: [e := e + 1. m := (self scale: x by: e) asFloat rounded].
    (m ~= 0 and: [m abs < (10 raisedTo: n - 1)]) ifTrue: [e := e - 1. m := (self scale: x by: e) asFloat rounded].
    ^{m. e}
  ]
  "x rounded to n significant figures, as an exact number"
  Units class >> exactRound: x sig: n [ | r | r := self round: x sig: n. ^self scale: r first by: r last negated ]
  "the French decimal writing of x with n significant figures: 2,02"
  Units class >> format: x sig: n [
    | r |
    r := self round: x sig: n.
    r last > 0 ifTrue: [^(self decimal: r first exponent: 1 - n) , ' × 10^' , (r last + n - 1) printString].
    ^self decimal: r first exponent: r last
  ]
  Units class >> decimal: m exponent: e [
    | s k |
    s := m abs printString.
    e >= 0
      ifTrue: [s := s , (String new: e withAll: $0)]
      ifFalse: [
        k := e negated.
        s size <= k ifTrue: [s := (String new: k - s size + 1 withAll: $0) , s].
        s := (s copyFrom: 1 to: s size - k) , ',' , (s copyFrom: s size - k + 1 to: s size)].
    ^m < 0 ifTrue: ['-' , s] ifFalse: [s]
  ]
  "an exact decimal number (integer or fraction with a terminating expansion) in French"
  Units class >> exact: x [
    | e v |
    e := 0. v := x.
    [v isInteger or: [e >= 12]] whileFalse: [v := v * 10. e := e + 1].
    v isInteger ifFalse: [^self format: x sig: 6].
    ^self decimal: v exponent: e negated
  ]
]

Object subclass: Quantity [
  | value dims sigFigs unit factor |
  "a quantity written by a learner; LearnError when it cannot be read"
  Quantity class >> parse: aString [
    | n u |
    (aString isString and: [aString size between: 1 and: Units maxInput]) ifFalse: [^LearnError signal: 'learn: bad quantity'].
    n := Units parseNumber: aString.
    n isNil ifTrue: [^LearnError signal: 'learn: no number'].
    u := Units parseUnit: (n at: 3).
    u isNil ifTrue: [^LearnError signal: 'learn: unknown unit ' , (n at: 3)].
    ^(self new setValue: n first * u first dims: u last sigFigs: (n at: 2) unit: (Units normalize: (n at: 3))) setFactor: u first
  ]
  Quantity class >> value: v dims: d [ ^self new setValue: v dims: d sigFigs: nil unit: '' ]
  setValue: v dims: d sigFigs: n unit: u [ value := v. dims := d. sigFigs := n. unit := u. factor := 1 ]
  setFactor: f [ factor := f ]
  "SI value of one unit as written (1000 for km)"
  factor [ ^factor ]
  "the number as written"
  number [ ^value / factor ]
  "in SI units, exact when it was read"
  value [ ^value ]
  dims [ ^dims ]
  sigFigs [ ^sigFigs ]
  "the unit as written, in its ASCII spelling ('' when none)"
  unit [ ^unit ]
  hasUnit [ ^unit notEmpty ]
  isDimensionless [ ^dims = Units noDimension ]
  printOn: aStream [ aStream nextPutAll: 'Quantity('; print: value; space; print: dims; nextPut: $) ]
]

"state: an Array of Floats; time in s"
Object subclass: Simulation [
  | t dt state samples every count |
  Simulation class >> maxSteps [ ^200000 ]
  Simulation class >> maxSamples [ ^2000 ]
  init: anArray dt: step [
    (step > 0 and: [step <= 1]) ifFalse: [^LearnError signal: 'learn: bad time step'].
    t := 0.0. dt := step asFloat. state := anArray collect: [:x | x asFloat].
    samples := OrderedCollection new. every := 1. count := 0.
    self record
  ]
  "recorded every n steps (for the figures and the tables)"
  recordEvery: n [ every := n max: 1 ]
  time [ ^t ]
  dt [ ^dt ]
  state [ ^state ]
  "{time. state…}"
  samples [ ^samples asArray ]
  derivative: s at: time [ ^self subclassResponsibility ]
  record [ samples size < Simulation maxSamples ifTrue: [samples add: (Array with: t) , state] ]
  plus: a times: k plus: b [ ^(1 to: a size) collect: [:i | (b at: i) + (k * (a at: i))] ]
  "one step of fourth-order Runge-Kutta"
  step [
    | k1 k2 k3 k4 h |
    h := dt.
    k1 := self derivative: state at: t.
    k2 := self derivative: (self plus: k1 times: h / 2 plus: state) at: t + (h / 2).
    k3 := self derivative: (self plus: k2 times: h / 2 plus: state) at: t + (h / 2).
    k4 := self derivative: (self plus: k3 times: h plus: state) at: t + h.
    state := (1 to: state size) collect: [:i |
      (state at: i) + (h / 6 * ((k1 at: i) + (2 * (k2 at: i)) + (2 * (k3 at: i)) + (k4 at: i)))].
    t := t + h.
    count := count + 1.
    count \\ every = 0 ifTrue: [self record]
  ]
  "steps until f(state) goes from positive to zero or below: the time of the crossing, interpolated
   inside the last step"
  timeWhen: aBlock [
    | before after t0 n s0 f |
    before := aBlock value: state. n := 0.
    before <= 0 ifTrue: [^t].
    [t0 := t. s0 := state. self step. after := aBlock value: state. after <= 0] whileFalse: [
      before := after. n := n + 1.
      n > Simulation maxSteps ifTrue: [^LearnError signal: 'learn: the simulation does not end']].
    "the simulation stops at the event: time and state interpolated inside the step"
    f := before / (before - after).
    state := (1 to: state size) collect: [:i | (s0 at: i) + (f * ((state at: i) - (s0 at: i)))].
    t := t0 + (dt * f).
    ^t
  ]
  runFor: seconds [ [t < (seconds - (dt / 2))] whileTrue: [self step] ]
  "a table of the samples for the console, every k samples"
  lines: names units: unitNames every: k [
    | out |
    out := OrderedCollection new.
    1 to: samples size by: k do: [:i | | s line |
      s := samples at: i.
      line := 't = ' , (Units format: (s at: 1) sig: 3) , ' s'.
      names doWithIndex: [:nm :j | line := line , '   ' , nm , ' = ' , (Units format: (s at: j + 1) sig: 3) , ' ' , (unitNames at: j)].
      out add: line].
    ^out asArray
  ]
]

"vertical fall: state {y. v} (height and speed, upwards); optional drag force k v |v| on a mass m"
Simulation subclass: FreeFallSim [
  | g drag mass |
  FreeFallSim class >> height: h speed: v g: g [ ^self new setHeight: h speed: v g: g drag: 0 mass: 1 ]
  FreeFallSim class >> height: h speed: v g: g drag: k mass: m [ ^self new setHeight: h speed: v g: g drag: k mass: m ]
  setHeight: h speed: v g: anAcceleration drag: k mass: m [
    (h > 0 and: [h <= 10000 and: [anAcceleration > 0 and: [m > 0 and: [k >= 0]]]]) ifFalse: [^LearnError signal: 'learn: bad free fall'].
    g := anAcceleration asFloat. drag := k asFloat. mass := m asFloat.
    self init: {h. v} dt: 0.01
  ]
  derivative: s at: time [ ^{s at: 2. g negated - (drag * (s at: 2) * (s at: 2) abs / mass)} ]
  "duration of the fall until the ground"
  timeToGround [ ^self timeWhen: [:s | s first] ]
  "speed at the ground (m/s, positive), after timeToGround"
  speed [ ^(state at: 2) abs ]
]

"a ball sliding down a plane of angle alpha (degrees) with friction coefficient mu: state {x. v}"
Simulation subclass: InclinedPlaneSim [
  | acc |
  InclinedPlaneSim class >> angle: alpha mu: mu g: g [ ^self new setAngle: alpha mu: mu g: g ]
  setAngle: alpha mu: mu g: g [
    | a |
    (alpha > 0 and: [alpha < 90 and: [mu >= 0]]) ifFalse: [^LearnError signal: 'learn: bad inclined plane'].
    a := Units radians: alpha.
    acc := (g asFloat * (a sin - (mu asFloat * a cos))) max: 0.0.
    "a constant acceleration: the steps are exact, only the event is interpolated"
    self init: #(0 0) dt: 0.05
  ]
  acceleration [ ^acc ]
  derivative: s at: time [ ^{s at: 2. acc} ]
  "time to slide a distance L; nil when the ball does not move"
  timeToTravel: length [
    acc = 0 ifTrue: [^nil].
    ^self timeWhen: [:s | length - s first]
  ]
]

"simple pendulum of length L released at theta0 degrees: state {theta. omega}"
Simulation subclass: PendulumSim [
  | k |
  PendulumSim class >> length: l angle: theta0 g: g [ ^self new setLength: l angle: theta0 g: g ]
  setLength: l angle: theta0 g: g [
    (l > 0 and: [theta0 > 0 and: [theta0 < 90]]) ifFalse: [^LearnError signal: 'learn: bad pendulum'].
    k := g asFloat / l asFloat.
    self init: {Units radians: theta0. 0} dt: 0.01
  ]
  derivative: s at: time [ ^{s at: 2. k negated * s first sin} ]
  "the period: twice the time between the first two crossings of the vertical"
  period [
    | t1 t2 |
    t1 := self timeWhen: [:s | s first].
    self step.
    t2 := self timeWhen: [:s | s first negated].
    ^2 * (t2 - t1)
  ]
]

"charge of a capacitor C through R under E: state {u}"
Simulation subclass: RCCircuitSim [
  | e tau |
  RCCircuitSim class >> r: r c: c e: anE [ ^self new setR: r c: c e: anE ]
  setR: r c: c e: anE [
    (r > 0 and: [c > 0 and: [anE > 0]]) ifFalse: [^LearnError signal: 'learn: bad RC circuit'].
    e := anE asFloat. tau := (r * c) asFloat.
    self init: #(0) dt: tau / 200
  ]
  tau [ ^tau ]
  derivative: s at: time [ ^{e - s first / tau} ]
  "time for the voltage to reach the fraction f of E"
  timeToReach: f [ ^self timeWhen: [:s | (f * e) - s first] ]
]

"Snell-Descartes: n1 sin i = n2 sin r (angles in degrees)"
Object subclass: Refraction [
  | n1 n2 incidence |
  Refraction class >> n1: a n2: b incidence: i [ ^self new setN1: a n2: b incidence: i ]
  setN1: a n2: b incidence: i [
    (a >= 1 and: [b >= 1 and: [i >= 0 and: [i < 90]]]) ifFalse: [^LearnError signal: 'learn: bad refraction'].
    n1 := a. n2 := b. incidence := i
  ]
  "the refraction angle in degrees, or nil for a total reflection"
  refractedAngle [
    | s |
    s := n1 asFloat * (Units radians: incidence) sin / n2 asFloat.
    s > 1 ifTrue: [^nil].
    ^Units degrees: s arcSin
  ]
  "the limit angle of incidence (from the denser medium), or nil"
  criticalAngle [ n1 > n2 ifFalse: [^nil]. ^Units degrees: (n2 asFloat / n1 asFloat) arcSin ]
]

Object subclass: Measurement [
  | values unit |
  Measurement class >> values: anArray unit: aString [ ^self new setValues: anArray unit: aString ]
  "n measures of a true value, each off by a deterministic error in [-spread, spread], written with
   three significant figures"
  Measurement class >> of: trueValue spread: spread count: n seed: seed unit: aString [
    | r |
    r := LearnRandom seed: seed stream: 'measure'.
    ^self values: ((1 to: n) collect: [:i | Units exactRound: trueValue + (spread * ((r between: -1000 and: 1000) / 1000)) sig: 3]) unit: aString
  ]
  setValues: anArray unit: aString [
    (anArray size between: 2 and: 1000) ifFalse: [^LearnError signal: 'learn: 2 to 1000 measures'].
    values := anArray asArray. unit := aString
  ]
  values [ ^values ]
  unit [ ^unit ]
  mean [ ^(values inject: 0 into: [:a :v | a + v]) / values size ]
  "sample standard deviation (n - 1)"
  stdDev [ | m | m := self mean. ^((values inject: 0 into: [:a :v | a + ((v - m) * (v - m))]) / (values size - 1)) asFloat sqrt ]
  "type A standard uncertainty of the mean: s / sqrt(n)"
  uncertainty [ ^self stdDev / values size asFloat sqrt ]
  "'(2,013 ± 0,012) s': the uncertainty on two significant figures, the mean to the same decimal"
  text [
    | u m |
    u := Units round: self uncertainty sig: 2.
    m := (Units scale: self mean by: u last) asFloat rounded.
    ^'(' , (Units decimal: m exponent: u last) , ' ± ' , (Units decimal: u first exponent: u last) , ') ' , unit
  ]
]

"a series loop of components"
Object subclass: CircuitDiagram [
  | components |
  CircuitDiagram class >> kinds [ ^#(#battery #switch #resistor #lamp #capacitor #ammeter #motor) ]
  CircuitDiagram class >> series: anArray [ ^self new setComponents: anArray ]
  setComponents: anArray [
    (anArray isArray and: [anArray size between: 1 and: 8]) ifFalse: [^LearnError signal: 'learn: 1 to 8 components'].
    (anArray allSatisfy: [:k | CircuitDiagram kinds includes: k]) ifFalse: [^LearnError signal: 'learn: unknown component'].
    (anArray includes: #battery) ifFalse: [^LearnError signal: 'learn: a circuit needs a battery'].
    components := anArray
  ]
  components [ ^components ]
  "the loop is a rectangle; the components are spaced along it, clockwise from the top left"
  scene [
    | s w h per |
    w := 140. h := 80.
    s := VecScene width: w + 20 height: h + 20.
    s add: (VecPolyline points: {10. 10. w + 10. 10. w + 10. h + 10. 10. h + 10} closed: true) style: (VecStyle stroke: PhysicsFigures ink width: 1).
    per := 2 * (w + h) / components size.
    components doWithIndex: [:k :i | | xy |
      xy := self pointAt: (i - (1/2)) * per w: w h: h.
      self draw: k on: s x: xy first y: (xy at: 2) vertical: xy last].
    ^s
  ]
  pointAt: d w: w h: h [
    d < w ifTrue: [^{10 + d. 10. false}].
    d < (w + h) ifTrue: [^{w + 10. 10 + d - w. true}].
    d < (w + w + h) ifTrue: [^{w + 10 - (d - w - h). h + 10. false}].
    ^{10. h + 10 - (d - w - w - h). true}
  ]
  draw: k on: s x: x y: y vertical: v [
    | ink paper style |
    ink := PhysicsFigures ink. paper := 16rFFFFFF.
    style := VecStyle stroke: ink width: 1.2 fill: paper.
    "a gap in the wire, then the symbol"
    s add: (v ifTrue: [VecRect x: x - 4 y: y - 9 width: 8 height: 18] ifFalse: [VecRect x: x - 9 y: y - 4 width: 18 height: 8]) style: (VecStyle fill: paper).
    k == #battery ifTrue: [
      v ifTrue: [
        s add: (VecLine x1: x - 8 y1: y - 2 x2: x + 8 y2: y - 2) style: style.
        s add: (VecLine x1: x - 4 y1: y + 2 x2: x + 4 y2: y + 2) style: (VecStyle stroke: ink width: 2.5)]
      ifFalse: [
        s add: (VecLine x1: x - 2 y1: y - 8 x2: x - 2 y2: y + 8) style: style.
        s add: (VecLine x1: x + 2 y1: y - 4 x2: x + 2 y2: y + 4) style: (VecStyle stroke: ink width: 2.5)]].
    k == #resistor ifTrue: [s add: (v ifTrue: [VecRect x: x - 3 y: y - 8 width: 6 height: 16] ifFalse: [VecRect x: x - 8 y: y - 3 width: 16 height: 6]) style: style].
    k == #capacitor ifTrue: [
      v ifTrue: [
        s add: (VecLine x1: x - 7 y1: y - 2 x2: x + 7 y2: y - 2) style: style.
        s add: (VecLine x1: x - 7 y1: y + 2 x2: x + 7 y2: y + 2) style: style]
      ifFalse: [
        s add: (VecLine x1: x - 2 y1: y - 7 x2: x - 2 y2: y + 7) style: style.
        s add: (VecLine x1: x + 2 y1: y - 7 x2: x + 2 y2: y + 7) style: style]].
    k == #lamp ifTrue: [
      s add: (VecCircle cx: x cy: y r: 6) style: style.
      s add: (VecLine x1: x - 4 y1: y - 4 x2: x + 4 y2: y + 4) style: style.
      s add: (VecLine x1: x - 4 y1: y + 4 x2: x + 4 y2: y - 4) style: style].
    (k == #ammeter or: [k == #motor]) ifTrue: [
      s add: (VecCircle cx: x cy: y r: 6) style: style.
      s add: (VecText x: x - 3 y: y + 3 text: (k == #ammeter ifTrue: ['A'] ifFalse: ['M']) size: 7) style: PhysicsFigures textStyle].
    k == #switch ifTrue: [
      s add: (VecCircle cx: x - 6 cy: y r: 1.2) style: (VecStyle fill: ink).
      s add: (VecCircle cx: x + 6 cy: y r: 1.2) style: (VecStyle fill: ink).
      s add: (VecLine x1: x - 6 y1: y x2: x + 5 y2: y - 6) style: style]
  ]
]

Object subclass: PhysicsFigures [
  PhysicsFigures class >> ink [ ^16r202020 ]
  PhysicsFigures class >> accent [ ^16r1F5FBF ]
  PhysicsFigures class >> light [ ^16rE8EEF8 ]
  PhysicsFigures class >> textStyle [ ^VecStyle stroke: self ink width: 0 ]
  "the ball at height h above the ground, the height marked; not the time"
  PhysicsFigures class >> freeFall: h [
    | s |
    s := VecScene width: 100 height: 120.
    s add: (VecLine x1: 5 y1: 110 x2: 95 y2: 110) style: (VecStyle stroke: self ink width: 2).
    s add: (VecCircle cx: 50 cy: 14 r: 5) style: (VecStyle stroke: self ink width: 1 fill: self accent).
    s add: (VecLine x1: 75 y1: 14 x2: 75 y2: 110) style: (VecStyle stroke: self ink width: 0.8).
    s add: (VecLine x1: 71 y1: 14 x2: 79 y2: 14) style: (VecStyle stroke: self ink width: 0.8).
    s add: (VecText x: 78 y: 64 text: 'h = ' , h printString , ' m' size: 7) style: self textStyle.
    s add: (VecText x: 8 y: 64 text: 't = ?' size: 7) style: (VecStyle stroke: self accent width: 0).
    ^s
  ]
  "a plane of length L; the angle asked"
  PhysicsFigures class >> incline: length [
    | s |
    s := VecScene width: 140 height: 90.
    s add: (VecPolyline points: #(10 80 130 80 130 20) closed: true) style: (VecStyle stroke: self ink width: 1.2 fill: self light).
    s add: (VecCircle cx: 122 cy: 20 r: 4) style: (VecStyle stroke: self ink width: 1 fill: self accent).
    s add: (VecText x: 40 y: 76 text: 'α = ?' size: 7) style: (VecStyle stroke: self accent width: 0).
    s add: (VecText x: 50 y: 44 text: 'L = ' , length printString , ' m' size: 7) style: self textStyle.
    ^s
  ]
  PhysicsFigures class >> pendulum: lengthText angle: theta0 [
    | s a x y |
    s := VecScene width: 100 height: 110.
    s add: (VecLine x1: 20 y1: 8 x2: 80 y2: 8) style: (VecStyle stroke: self ink width: 2).
    a := Units radians: theta0 * 4.
    x := 50 + (80 * a sin). y := 8 + (80 * a cos).
    s add: (VecLine x1: 50 y1: 8 x2: 50 y2: 95) style: (VecStyle stroke: self ink width: 0.5).
    s add: (VecLine x1: 50 y1: 8 x2: x y2: y) style: (VecStyle stroke: self ink width: 1).
    s add: (VecCircle cx: x cy: y r: 5) style: (VecStyle stroke: self ink width: 1 fill: self accent).
    s add: (VecText x: 54 y: 50 text: 'L = ' , lengthText size: 7) style: self textStyle.
    ^s
  ]
  "the interface, the normal and the incident ray; the refracted ray is asked"
  PhysicsFigures class >> refractionN1: n1 n2: n2 incidence: i [
    | s a |
    s := VecScene width: 120 height: 120.
    s add: (VecRect x: 0 y: 60 width: 120 height: 60) style: (VecStyle fill: self light).
    s add: (VecLine x1: 0 y1: 60 x2: 120 y2: 60) style: (VecStyle stroke: self ink width: 1).
    s add: (VecLine x1: 60 y1: 5 x2: 60 y2: 115) style: (VecStyle stroke: self ink width: 0.5).
    a := Units radians: i.
    s add: (VecLine x1: 60 - (55 * a sin) y1: 60 - (55 * a cos) x2: 60 y2: 60) style: (VecStyle stroke: self accent width: 1.5).
    s add: (VecText x: 4 y: 12 text: 'n1 = ' , n1 size: 7) style: self textStyle.
    s add: (VecText x: 4 y: 112 text: 'n2 = ' , n2 size: 7) style: self textStyle.
    s add: (VecText x: 64 y: 30 text: 'i = ' , i printString , '°' size: 7) style: self textStyle.
    s add: (VecText x: 64 y: 95 text: 'r = ?' size: 7) style: (VecStyle stroke: self accent width: 0).
    ^s
  ]
  "a curve of samples: column j against column i, with axes and their labels (with units)"
  PhysicsFigures class >> plot: samples x: i y: j xLabel: xl yLabel: yl [
    | s xs ys x0 x1 y0 y1 pts w h |
    (samples size between: 2 and: Simulation maxSamples) ifFalse: [^LearnError signal: 'learn: nothing to plot'].
    w := 120. h := 80.
    xs := samples collect: [:r | r at: i]. ys := samples collect: [:r | r at: j].
    x0 := xs inject: xs first into: [:a :b | a min: b]. x1 := xs inject: xs first into: [:a :b | a max: b].
    y0 := (ys inject: ys first into: [:a :b | a min: b]) min: 0. y1 := (ys inject: ys first into: [:a :b | a max: b]) max: 0.
    x1 = x0 ifTrue: [x1 := x0 + 1]. y1 = y0 ifTrue: [y1 := y0 + 1].
    s := VecScene width: w + 30 height: h + 24.
    s add: (VecLine x1: 20 y1: h + 6 x2: w + 24 y2: h + 6) style: (VecStyle stroke: self ink width: 1).
    s add: (VecLine x1: 20 y1: h + 6 x2: 20 y2: 2) style: (VecStyle stroke: self ink width: 1).
    s add: (VecText x: w - 10 y: h + 18 text: xl size: 7) style: self textStyle.
    s add: (VecText x: 2 y: 8 text: yl size: 7) style: self textStyle.
    pts := OrderedCollection new.
    1 to: samples size do: [:k |
      pts add: 20 + ((xs at: k) - x0 / (x1 - x0) * w); add: h + 6 - ((ys at: k) - y0 / (y1 - y0) * h)].
    s add: (VecPolyline points: pts asArray closed: false) style: (VecStyle stroke: self accent width: 1.2).
    ^s
  ]
]

"the notions of physics (same format as MathsCatalog)"
Object subclass: PhysicsCatalog [
  PhysicsCatalog class >> notions [
    ^#(
  #(#units 'Unités et conversions' #'4e' #measures #()
    #('Écrire un résultat avec son unité' 'Convertir avec les préfixes (m, k, µ) et les unités usuelles (km/h, min, g)')
    #(#(#'unit-prefix' 'Oublier de convertir une unité (préfixe, km/h, minutes, grammes)')
      #(#'unit-dimension' 'Donner un résultat dans l''unité d''une autre grandeur'))
    #(#numeric #symbolic #verbal)
    'Analyse dimensionnelle : une égalité physique est homogène ; le système international et ses sept unités de base.')
  #(#'ohm-law' 'Loi d''Ohm' #'4e' #electricity #(#units)
    #('Relier tension, intensité et résistance : U = R × I' 'Convertir les mA et les kΩ')
    #(#(#'ohm-inverse' 'Écrire U = R / I'))
    #(#symbolic #numeric #graphic)
    'Un dipôle ohmique a une caractéristique linéaire ; la loi locale j = σE.')
  #(#'free-fall' 'Chute libre' #'3e' #mechanics #(#units)
    #('Calculer la durée d''une chute libre' 'Calculer la vitesse à l''arrivée au sol')
    #(#(#'fall-no-sqrt' 'Oublier la racine carrée (t = 2h/g, v = 2gh)')
      #(#'fall-mass' 'Croire qu''un objet plus lourd tombe plus vite'))
    #(#symbolic #numeric #graphic)
    'Mouvement uniformément accéléré : intégration de la deuxième loi de Newton, a = g.')
  #(#'kinetic-energy' 'Énergie cinétique' #'3e' #energy #(#units)
    #('Calculer Ec = ½ m v²' 'Convertir la vitesse en m/s avant le calcul')
    #(#(#'ec-no-square' 'Oublier le carré de la vitesse')
      #(#'ec-no-half' 'Oublier le facteur ½'))
    #(#symbolic #numeric)
    'Le théorème de l''énergie cinétique : le travail des forces est la variation de ½ m v².')
  #(#'significant-figures' 'Chiffres significatifs' #'2nde' #measures #(#units)
    #('Écrire un résultat avec un nombre de chiffres significatifs adapté')
    #(#(#'too-many-digits' 'Recopier tous les chiffres de la calculatrice'))
    #(#numeric #verbal)
    'La précision d''un résultat est limitée par celle des données.')
  #(#'measurement-uncertainty' 'Mesure et incertitude' #'2nde' #measures #(#'significant-figures')
    #('Calculer une moyenne et un écart-type' 'Calculer une incertitude-type de type A' 'Écrire un résultat avec son incertitude')
    #(#(#'uncertainty-no-sqrt' 'Prendre l''écart-type pour l''incertitude-type (oublier de diviser par √n)'))
    #(#numeric #table #graphic)
    'Estimateurs de l''espérance et de l''écart-type ; loi des grands nombres et théorème central limite.')
  #(#'inclined-plane' 'Plan incliné' #'2nde' #mechanics #(#'free-fall')
    #('Relier l''angle du plan et l''accélération : a = g sin α sans frottement')
    #(#(#'incline-full-g' 'Prendre l''accélération g au lieu de g sin α'))
    #(#symbolic #geometric #graphic)
    'Projection de la deuxième loi de Newton sur la ligne de plus grande pente.')
  #(#pendulum 'Pendule simple' #'2nde' #mechanics #(#'free-fall')
    #('Mesurer la période d''un pendule' 'Savoir que la période ne dépend ni de la masse ni de l''amplitude (petites oscillations)')
    #(#(#'pendulum-mass' 'Croire que la période dépend de la masse')
      #(#'pendulum-no-g' 'Oublier g dans la période'))
    #(#numeric #graphic #table)
    'Oscillateur non linéaire : T = 2π√(L/g) aux petits angles, intégrale elliptique en général.')
  #(#refraction 'Réfraction de la lumière' #'2nde' #waves #(#units)
    #('Appliquer la loi de Snell-Descartes n1 sin i = n2 sin r' 'Reconnaître une réflexion totale')
    #(#(#'refraction-no-sin' 'Appliquer la loi aux angles au lieu de leurs sinus'))
    #(#geometric #symbolic #numeric)
    'Principe de Fermat : le chemin suivi par la lumière rend stationnaire la durée du trajet.')
  #(#'rc-circuit' 'Charge d''un condensateur' #terminale #electricity #(#'ohm-law')
    #('Relier la constante de temps à R et C : τ = RC' 'Lire τ sur la courbe de charge (63 %)')
    #(#(#'rc-tau-full' 'Croire que le condensateur est chargé au bout de τ'))
    #(#graphic #symbolic #numeric)
    'Équation différentielle linéaire du premier ordre : u(t) = E(1 − e^(−t/τ)).'))
  ]
]

KnowledgeGraph class extend [
  "the notions of physics (99-learnphysics.st)"
  physics [ ^self fromData: PhysicsCatalog notions subject: #physics ]
]

"a question whose answer is a quantity"
Object subclass: PhysicsItem [
  | notion kind seed statement expected dims unit sigFigs requiredUnit distractors figure |
  PhysicsItem class >> notion: n kind: k seed: s statement: text expected: v unit: u sigFigs: sf distractors: d [
    ^self new setNotion: n kind: k seed: s statement: text expected: v unit: u sigFigs: sf distractors: d
  ]
  setNotion: n kind: k seed: s statement: text expected: v unit: u sigFigs: sf distractors: d [
    | pu |
    pu := Units parseUnit: u.
    pu isNil ifTrue: [^LearnError signal: 'learn: unknown unit ' , u].
    notion := n. kind := k. seed := s. statement := text. expected := v. unit := u. sigFigs := sf.
    dims := pu last. distractors := d. requiredUnit := nil
  ]
  notion [ ^notion ]
  kind [ ^kind ]
  seed [ ^seed ]
  statement [ ^statement ]
  task [ ^statement ]
  "the expected value in SI units"
  expected [ ^expected ]
  dims [ ^dims ]
  "the unit of the expected answer as shown"
  unit [ ^unit ]
  "significant figures expected, or nil for an exact answer"
  sigFigs [ ^sigFigs ]
  "#(#(misconception value in SI)…)"
  distractors [ ^distractors ]
  figure [ ^figure ]
  figure: aScene [ figure := aScene ]
  "the answer must be written in this unit (a conversion, an angle in degrees), or nil"
  requiredUnit [ ^requiredUnit ]
  requiredUnit: aString [ requiredUnit := aString ]
  form [ ^#quantity ]
  generator [ ^PhysicsGenerator anyKind: kind ]
  replay [ ^self generator itemFor: seed ]
  "the expected answer as written: '2,02 s'"
  answer [
    | v |
    v := expected / ((Units parseUnit: unit) ifNil: [^LearnError signal: 'learn: bad unit ' , unit]) first.
    ^(sigFigs isNil ifTrue: [Units exact: v] ifFalse: [Units format: v sig: sigFigs]) , (unit isEmpty ifTrue: [''] ifFalse: [' ' , unit])
  ]
  "relative tolerance: half a unit of the last significant figure, or a millionth for an exact value"
  tolerance [ ^sigFigs isNil ifTrue: [1/1000000] ifFalse: [5 / (10 raisedTo: sigFigs)] ]
  close: v to: e [ e = 0 ifTrue: [^v abs < (1/1000000)]. ^(v asFloat - e asFloat) abs <= (e asFloat abs * self tolerance) ]
  valueMatches: v [ ^self close: v to: expected ]
  correct: aString [
    | q |
    q := [Quantity parse: aString] on: LearnError do: [:e | ^Verdict verdict: #unreadable misconception: nil detail: e messageText].
    (unit notEmpty and: [q hasUnit not]) ifTrue: [^Verdict verdict: #wrongForm misconception: nil detail: #'learn.form.unit'].
    q dims = dims ifFalse: [^Verdict verdict: #wrong misconception: #'unit-dimension' detail: nil].
    (self valueMatches: q value) ifFalse: [
      {1000. 18/5. 60} do: [:f |
        ((self close: q value to: expected * f) or: [self close: q value to: expected / f])
          ifTrue: [^Verdict verdict: #wrong misconception: #'unit-prefix' detail: nil]].
      distractors do: [:d | (self close: q value to: d last) ifTrue: [^Verdict verdict: #wrong misconception: d first detail: nil]].
      "less precise, but right at its own precision"
      (sigFigs notNil and: [q sigFigs < sigFigs and: [(Units exactRound: expected / q factor sig: q sigFigs) = q number]])
        ifTrue: [^Verdict verdict: #wrongForm misconception: nil detail: #'learn.form.sigfigs'].
      ^Verdict verdict: #wrong misconception: nil detail: nil].
    (requiredUnit notNil and: [q unit ~= (Units normalize: requiredUnit)]) ifTrue: [^Verdict verdict: #wrongForm misconception: nil detail: #'learn.form.inUnit'].
    (sigFigs notNil and: [(q sigFigs - sigFigs) abs > 1]) ifTrue: [^Verdict verdict: #wrongForm misconception: nil detail: #'learn.form.sigfigs'].
    ^Verdict verdict: #correct misconception: nil detail: nil
  ]
  printOn: aStream [ aStream nextPutAll: 'PhysicsItem('; nextPutAll: kind; space; print: seed; nextPut: $) ]
]

"a setting checked by running the simulation with it"
PhysicsItem subclass: SettingItem [
  | check |
  "aBlock: the setting in SI -> true when the simulation reaches the goal"
  check: aBlock [ check := aBlock ]
  valueMatches: v [ ^[check value: v] on: LearnError do: [:e | false] ]
]

Object subclass: PhysicsGenerator [
  PhysicsGenerator class >> all [
    ^((self allSubclasses reject: [:c | c kind isNil]) asArray sort: [:p :q | p kind <= q kind]) collect: [:c | c new]
  ]
  "the generator of a kind, in physics or in chemistry (ChemGenerator, 99-learnchemistry.st)"
  PhysicsGenerator class >> anyKind: aSymbol [
    (PhysicsGenerator allSubclasses , ChemGenerator allSubclasses) do: [:c | c kind == aSymbol ifTrue: [^c new]].
    ^LearnError signal: 'learn: no question ' , aSymbol printString
  ]
  PhysicsGenerator class >> kind [ ^nil ]
  PhysicsGenerator class >> forKind: aSymbol [ ^self all detect: [:g | g kind == aSymbol] ifNone: [LearnError signal: 'learn: no physics question ' , aSymbol printString] ]
  PhysicsGenerator class >> forNotion: anId [ ^self all select: [:g | g notion == anId] ]
  PhysicsGenerator class >> g [ ^981/100 ]
  kind [ ^self class kind ]
  notion [ ^self subclassResponsibility ]
  itemFor: aSeed [ ^self make: (LearnRandom seed: aSeed stream: self kind) seed: aSeed ]
  make: r seed: seed [ ^self subclassResponsibility ]
  item: seed statement: text expected: v unit: u sigFigs: sf distractors: d [
    ^PhysicsItem notion: self notion kind: self kind seed: seed statement: text expected: v unit: u sigFigs: sf distractors: d
  ]
  n: x [ ^Units exact: x ]
]

"done when (#747): a free-fall simulation is the question; its result is checked with units"
PhysicsGenerator subclass: FreeFallTime [
  FreeFallTime class >> kind [ ^#'free-fall-time' ]
  notion [ ^#'free-fall' ]
  make: r seed: seed [
    | h t it |
    h := r between: 5 and: 80.
    t := (FreeFallSim height: h speed: 0 g: PhysicsGenerator g) timeToGround.
    it := self item: seed
      statement: 'Une bille est lâchée sans vitesse initiale d''une hauteur de ' , h printString , ' m (g = 9,81 m/s², frottements négligés). Lance la simulation et donne la durée de la chute, avec 3 chiffres significatifs.'
      expected: t unit: 's' sigFigs: 3
      distractors: {{#'fall-no-sqrt'. 2 * h / PhysicsGenerator g}}.
    it figure: (PhysicsFigures freeFall: h).
    ^it
  ]
]

PhysicsGenerator subclass: FreeFallSpeed [
  FreeFallSpeed class >> kind [ ^#'free-fall-speed' ]
  notion [ ^#'free-fall' ]
  make: r seed: seed [
    | h sim it |
    h := r between: 5 and: 45.
    sim := FreeFallSim height: h speed: 0 g: PhysicsGenerator g.
    sim timeToGround.
    it := self item: seed
      statement: 'Une pierre tombe sans vitesse initiale d''une hauteur de ' , h printString , ' m (g = 9,81 m/s², frottements négligés). Quelle est sa vitesse en arrivant au sol ? Donne-la avec 3 chiffres significatifs.'
      expected: sim speed unit: 'm/s' sigFigs: 3
      distractors: {{#'fall-no-sqrt'. 2 * PhysicsGenerator g * h}}.
    it figure: (PhysicsFigures freeFall: h).
    ^it
  ]
]

PhysicsGenerator subclass: UnitConversion [
  UnitConversion class >> kind [ ^#'unit-conversion' ]
  notion [ ^#units ]
  make: r seed: seed [
    | c v it |
    c := r pick: #(#('km/h' 'm/s' 18) #('mA' 'A' 1) #('g' 'kg' 5) #('min' 's' 1) #('kΩ' 'Ω' 1) #('cm' 'm' 1)).
    v := (r between: 1 and: 40) * (c at: 3).
    it := self item: seed
      statement: 'Convertis ' , v printString , ' ' , (c at: 1) , ' en ' , (c at: 2) , '.'
      expected: ((Units parseUnit: (c at: 1)) ifNil: [^LearnError signal: 'learn: bad unit']) first * v unit: (c at: 2) sigFigs: nil distractors: #().
    it requiredUnit: (c at: 2).
    ^it
  ]
]

PhysicsGenerator subclass: OhmLaw [
  OhmLaw class >> kind [ ^#'ohm-law' ]
  notion [ ^#'ohm-law' ]
  make: r seed: seed [
    | rr rText i |
    rr := r pick: #(100 220 330 470 680 1000 2200 4700).
    rText := rr >= 1000 ifTrue: [(self n: rr / 1000) , ' kΩ'] ifFalse: [rr printString , ' Ω'].
    i := r between: 2 and: 30.
    ^self item: seed
      statement: 'Un conducteur ohmique de résistance R = ' , rText , ' est traversé par un courant d''intensité I = ' , i printString , ' mA. Quelle est la tension U à ses bornes ?'
      expected: rr * i / 1000 unit: 'V' sigFigs: nil distractors: {{#'ohm-inverse'. rr * 1000 / i}}
  ]
]

PhysicsGenerator subclass: KineticEnergy [
  KineticEnergy class >> kind [ ^#'kinetic-energy' ]
  notion [ ^#'kinetic-energy' ]
  make: r seed: seed [
    | m kmh v |
    m := (r between: 8 and: 15) * 100.
    kmh := (r between: 1 and: 7) * 18.
    v := kmh * 5 / 18.
    ^self item: seed
      statement: 'Une voiture de masse ' , m printString , ' kg roule à ' , kmh printString , ' km/h. Calcule son énergie cinétique, avec 3 chiffres significatifs.'
      expected: m * v * v / 2 unit: 'J' sigFigs: 3
      distractors: {{#'ec-no-square'. m * v / 2}. {#'ec-no-half'. m * v * v}. {#'unit-prefix'. m * kmh * kmh / 2}}
  ]
]

PhysicsGenerator subclass: RefractionAngle [
  RefractionAngle class >> kind [ ^#'refraction-angle' ]
  notion [ ^#refraction ]
  make: r seed: seed [
    | n2 i it |
    n2 := r pick: {{'1,33'. 133/100}. {'1,50'. 3/2}}.
    i := (r between: 4 and: 14) * 5.
    it := self item: seed
      statement: 'Un rayon lumineux passe de l''air (n1 = 1,00) dans un milieu d''indice n2 = ' , n2 first , ' sous un angle d''incidence de ' , i printString , '°. Quel est l''angle de réfraction ? Donne-le en degrés avec 3 chiffres significatifs.'
      expected: (Refraction n1: 1 n2: n2 last incidence: i) refractedAngle unit: '°' sigFigs: 3
      distractors: {{#'refraction-no-sin'. i / n2 last}}.
    it requiredUnit: '°'.
    it figure: (PhysicsFigures refractionN1: '1,00' n2: n2 first incidence: i).
    ^it
  ]
]

PhysicsGenerator subclass: PendulumPeriod [
  PendulumPeriod class >> kind [ ^#'pendulum-period' ]
  notion [ ^#pendulum ]
  make: r seed: seed [
    | cm it |
    cm := (r between: 2 and: 20) * 10.
    it := self item: seed
      statement: 'Un pendule simple de longueur ' , cm printString , ' cm est lâché sous un angle de 5° (g = 9,81 m/s²). Lance la simulation et mesure sa période, avec 3 chiffres significatifs.'
      expected: (PendulumSim length: cm / 100 angle: 5 g: PhysicsGenerator g) period unit: 's' sigFigs: 3
      distractors: {{#'pendulum-no-g'. 2 * Units pi * (cm / 100) asFloat sqrt}}.
    it figure: (PhysicsFigures pendulum: cm printString , ' cm' angle: 5).
    ^it
  ]
]

PhysicsGenerator subclass: RcCharge [
  RcCharge class >> kind [ ^#'rc-time-constant' ]
  notion [ ^#'rc-circuit' ]
  make: r seed: seed [
    | kohm uf sim |
    kohm := r pick: #(1 2 5 10).
    uf := r pick: #(10 47 100 220).
    sim := RCCircuitSim r: kohm * 1000 c: uf / 1000000 e: 12.
    ^self item: seed
      statement: 'Un condensateur de ' , uf printString , ' µF se charge à travers une résistance de ' , kohm printString , ' kΩ sous une tension E = 12 V. Lance la simulation : au bout de combien de temps la tension atteint-elle 63,2 % de E ? Donne le résultat avec 3 chiffres significatifs.'
      expected: (sim timeToReach: 1 - -1 exp) unit: 'ms' sigFigs: 3
      distractors: {{#'rc-tau-full'. 5 * sim tau}}
  ]
]

PhysicsGenerator subclass: Uncertainty [
  Uncertainty class >> kind [ ^#uncertainty ]
  notion [ ^#'measurement-uncertainty' ]
  make: r seed: seed [
    | m n |
    n := r between: 6 and: 10.
    m := Measurement of: 2 spread: 1/20 count: n seed: seed unit: 's'.
    ^self item: seed
      statement: 'Voici ' , n printString , ' mesures de la période d''un pendule, en secondes : '
        , (m values inject: '' into: [:a :v | a , (a isEmpty ifTrue: [''] ifFalse: ['  ']) , (Units exact: v)]) , '. Calcule l''incertitude-type u(T) sur la moyenne, avec 2 chiffres significatifs.'
      expected: m uncertainty unit: 's' sigFigs: 2
      distractors: {{#'uncertainty-no-sqrt'. m stdDev}}
  ]
]

"a setting is the answer, checked by running the simulation with it"
PhysicsGenerator subclass: InclineSetting [
  InclineSetting class >> kind [ ^#'incline-setting' ]
  notion [ ^#'inclined-plane' ]
  timeFor: angle length: l [ ^(InclinedPlaneSim angle: angle mu: 0 g: PhysicsGenerator g) timeToTravel: l ]
  make: r seed: seed [
    | l target lo hi mid it |
    l := r between: 1 and: 5.
    target := (r between: 10 and: 30) / 10.
    "sin a = 2L / (g T²) at most 0.8"
    [2 * l / (PhysicsGenerator g * target * target) > (4/5)] whileTrue: [target := target + (1/10)].
    lo := 0.5. hi := 89.5.
    18 timesRepeat: [mid := lo + hi / 2. (self timeFor: mid length: l) > target ifTrue: [lo := mid] ifFalse: [hi := mid]].
    it := SettingItem notion: self notion kind: self kind seed: seed
      statement: 'Règle l''angle α d''un plan incliné sans frottement de longueur ' , l printString , ' m pour que la bille, lâchée en haut, arrive en bas en ' , (self n: target) , ' s. Donne l''angle en degrés, avec 3 chiffres significatifs.'
      expected: lo + hi / 2 unit: '°' sigFigs: 3
      distractors: #().
    it requiredUnit: '°'.
    it check: [:a | (a > 0 and: [a < 90]) and: [((self timeFor: a length: l) - target) abs <= (target * (1/100))]].
    it figure: (PhysicsFigures incline: l).
    ^it
  ]
]

"learner-facing words of physics"
LearnTexts class extend [
  physicsEntries [
    ^#(#(#'learn.form.unit' 'with its unit' 'avec son unité')
       #(#'learn.form.inUnit' 'in the unit asked' 'dans l''unité demandée')
       #(#'learn.form.sigfigs' 'with the number of significant figures asked' 'avec le nombre de chiffres significatifs demandé')
       #(#'learn.form.quantity' 'a value with its unit' 'une valeur avec son unité'))
  ]
  installPhysics [ self physicsEntries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)] ]
]

Eval [ LearnTexts installPhysics ]

"requires: Array ChemGenerator I18n KnowledgeGraph LearnError LearnRandom LearnTexts Object OrderedCollection String VecCircle VecLine
  VecPolyline VecRect VecScene VecStyle VecText Verdict WriteStream"
