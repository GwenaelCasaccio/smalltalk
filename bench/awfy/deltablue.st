"Are We Fast Yet benchmark, ported from its SOM version. MIT licence, and Mario Wolczko's
 notice for the original Smalltalk DeltaBlue (Bjorn Freeman-Benson and John Maloney): see
 bench/awfy/LICENSE.

 The inner-iteration count is the size of the chain and of the projection; the tests verify
 their own results (a failure answers false). Directions are #forward, #backward and nil."

Object subclass: AwfyStrength [
  | arithmeticValue symbolicValue |
  StrengthTable := nil.
  StrengthConstant := nil.
  AwfyStrength class >> sharedVariables [ ^#(#StrengthTable #StrengthConstant) ]
  AwfyStrength class >> table [
    StrengthTable isNil ifTrue: [ | constants |
      StrengthTable := AwfyIdentityDictionary new.
      StrengthTable at: #absoluteStrongest put: -10000.
      StrengthTable at: #required put: -800.
      StrengthTable at: #strongPreferred put: -600.
      StrengthTable at: #preferred put: -400.
      StrengthTable at: #strongDefault put: -200.
      StrengthTable at: #default put: 0.
      StrengthTable at: #weakDefault put: 500.
      StrengthTable at: #absoluteWeakest put: 10000.
      constants := AwfyIdentityDictionary new.
      StrengthTable keys forEach: [:key | constants at: key put: (self basicNew init: key)].
      StrengthConstant := constants].
    ^StrengthTable ]
  AwfyStrength class >> of: aSymbol [ self table. ^StrengthConstant at: aSymbol ]
  AwfyStrength class >> absoluteWeakest [ ^self of: #absoluteWeakest ]
  AwfyStrength class >> required [ ^self of: #required ]
  init: aSymbol [ symbolicValue := aSymbol. arithmeticValue := AwfyStrength table at: aSymbol ]
  arithmeticValue [ ^arithmeticValue ]
  sameAs: aStrength [ ^arithmeticValue = aStrength arithmeticValue ]
  stronger: aStrength [ ^arithmeticValue < aStrength arithmeticValue ]
  weaker: aStrength [ ^arithmeticValue > aStrength arithmeticValue ]
  strongest: aStrength [ (aStrength stronger: self) ifTrue: [^aStrength] ifFalse: [^self] ]
  weakest: aStrength [ (aStrength weaker: self) ifTrue: [^aStrength] ifFalse: [^self] ]
]

Object subclass: AwfyAbstractConstraint [
  | strength |
  initialize: aSymbol [ strength := AwfyStrength of: aSymbol ]
  strength [ ^strength ]
  isInput [ ^false ]
  addConstraint: planner [ self addToGraph. planner incrementalAdd: self ]
  destroyConstraint: planner [
    self isSatisfied ifTrue: [planner incrementalRemove: self].
    self removeFromGraph ]
  inputsKnown: mark [
    ^(self inputsHasOne: [:v | (v mark = mark or: [v stay or: [v determinedBy isNil]]) not]) not ]
  satisfy: mark propagate: planner [ | overridden |
    self chooseMethod: mark.
    self isSatisfied
      ifTrue: [ | out |
        self inputsDo: [:in | in mark: mark].
        out := self output.
        overridden := out determinedBy.
        overridden notNil ifTrue: [overridden markUnsatisfied].
        out determinedBy: self.
        (planner addPropagate: self mark: mark) ifFalse: [self error: 'Cycle encountered'].
        out mark: mark]
      ifFalse: [
        overridden := nil.
        (strength sameAs: AwfyStrength required) ifTrue: [self error: 'Could not satisfy a required constraint']].
    ^overridden ]
]

AwfyAbstractConstraint subclass: AwfyUnaryConstraint [
  | output satisfied |
  initializeVar: aVariable strength: strengthSymbol addTo: planner [
    self initialize: strengthSymbol.
    output := aVariable.
    satisfied := false.
    self addConstraint: planner ]
  isSatisfied [ ^satisfied ]
  addToGraph [ output addConstraint: self. satisfied := false ]
  chooseMethod: mark [ satisfied := output mark ~= mark and: [strength stronger: output walkStrength] ]
  execute [ ]
  inputsDo: aBlock [ ]
  inputsHasOne: aBlock [ ^false ]
  markUnsatisfied [ satisfied := false ]
  output [ ^output ]
  recalculate [
    output walkStrength: strength.
    output stay: self isInput not.
    output stay ifTrue: [self execute] ]
  removeFromGraph [ output notNil ifTrue: [output removeConstraint: self]. satisfied := false ]
]

AwfyUnaryConstraint subclass: AwfyEditConstraint [
  AwfyEditConstraint class >> var: aVariable strength: strengthSymbol addTo: planner [
    ^self new initializeVar: aVariable strength: strengthSymbol addTo: planner ]
  isInput [ ^true ]
]

AwfyUnaryConstraint subclass: AwfyStayConstraint [
  AwfyStayConstraint class >> var: aVariable strength: strengthSymbol addTo: planner [
    ^self new initializeVar: aVariable strength: strengthSymbol addTo: planner ]
]

AwfyAbstractConstraint subclass: AwfyBinaryConstraint [
  | v1 v2 direction |
  initializeVar: variable1 var: variable2 strength: strengthSymbol addTo: planner [
    self initialize: strengthSymbol.
    v1 := variable1.
    v2 := variable2.
    direction := nil ]
  isSatisfied [ ^direction notNil ]
  addToGraph [ v1 addConstraint: self. v2 addConstraint: self. direction := nil ]
  chooseMethod: mark [
    v1 mark = mark ifTrue: [
      (v2 mark ~= mark and: [strength stronger: v2 walkStrength])
        ifTrue: [^direction := #forward]
        ifFalse: [^direction := nil]].
    v2 mark = mark ifTrue: [
      (v1 mark ~= mark and: [strength stronger: v1 walkStrength])
        ifTrue: [^direction := #backward]
        ifFalse: [^direction := nil]].
    (v1 walkStrength weaker: v2 walkStrength)
      ifTrue: [(strength stronger: v1 walkStrength) ifTrue: [^direction := #backward] ifFalse: [^direction := nil]]
      ifFalse: [(strength stronger: v2 walkStrength) ifTrue: [^direction := #forward] ifFalse: [^direction := #backward]] ]
  inputsDo: aBlock [ direction == #forward ifTrue: [aBlock value: v1] ifFalse: [aBlock value: v2] ]
  inputsHasOne: aBlock [ direction == #forward ifTrue: [^aBlock value: v1] ifFalse: [^aBlock value: v2] ]
  markUnsatisfied [ direction := nil ]
  output [ direction == #forward ifTrue: [^v2] ifFalse: [^v1] ]
  recalculate [ | in out |
    direction == #forward ifTrue: [in := v1. out := v2] ifFalse: [out := v1. in := v2].
    out walkStrength: (strength weakest: in walkStrength).
    out stay: in stay.
    out stay ifTrue: [self execute] ]
  removeFromGraph [
    v1 notNil ifTrue: [v1 removeConstraint: self].
    v2 notNil ifTrue: [v2 removeConstraint: self].
    direction := nil ]
]

AwfyBinaryConstraint subclass: AwfyEqualityConstraint [
  AwfyEqualityConstraint class >> var: variable1 var: variable2 strength: strengthSymbol addTo: planner [
    ^self new initializeVar: variable1 var: variable2 strength: strengthSymbol addTo: planner ]
  initializeVar: variable1 var: variable2 strength: strengthSymbol addTo: planner [
    super initializeVar: variable1 var: variable2 strength: strengthSymbol addTo: planner.
    self addConstraint: planner ]
  execute [ direction == #forward ifTrue: [v2 value: v1 value] ifFalse: [v1 value: v2 value] ]
]

AwfyBinaryConstraint subclass: AwfyScaleConstraint [
  | scale offset |
  AwfyScaleConstraint class >> var: src var: scale var: offset var: dest strength: strengthSymbol addTo: planner [
    ^self new initializeSrc: src scale: scale offset: offset dest: dest strength: strengthSymbol addTo: planner ]
  initializeSrc: srcVar scale: scaleVar offset: offsetVar dest: dstVar strength: strengthSymbol addTo: planner [
    self initializeVar: srcVar var: dstVar strength: strengthSymbol addTo: planner.
    scale := scaleVar.
    offset := offsetVar.
    self addConstraint: planner ]
  addToGraph [
    v1 addConstraint: self.
    v2 addConstraint: self.
    scale addConstraint: self.
    offset addConstraint: self.
    direction := nil ]
  removeFromGraph [
    v1 notNil ifTrue: [v1 removeConstraint: self].
    v2 notNil ifTrue: [v2 removeConstraint: self].
    scale notNil ifTrue: [scale removeConstraint: self].
    offset notNil ifTrue: [offset removeConstraint: self].
    direction := nil ]
  execute [
    direction == #forward
      ifTrue: [v2 value: (v1 value * scale value) + offset value]
      ifFalse: [v1 value: (v2 value - offset value) // scale value] ]
  inputsDo: aBlock [
    direction == #forward
      ifTrue: [aBlock value: v1. aBlock value: scale. aBlock value: offset]
      ifFalse: [aBlock value: v2. aBlock value: scale. aBlock value: offset] ]
  inputsHasOne: aBlock [
    direction == #forward
      ifTrue: [^(aBlock value: v1) or: [(aBlock value: scale) or: [aBlock value: offset]]]
      ifFalse: [^(aBlock value: v2) or: [(aBlock value: scale) or: [aBlock value: offset]]] ]
  recalculate [ | in out |
    direction == #forward ifTrue: [in := v1. out := v2] ifFalse: [out := v1. in := v2].
    out walkStrength: (strength weakest: in walkStrength).
    out stay: (in stay and: [scale stay and: [offset stay]]).
    out stay ifTrue: [self execute] ]
]

Object subclass: AwfyVariable [
  | value constraints determinedBy walkStrength stay mark |
  AwfyVariable class >> new [ ^super new init ]
  AwfyVariable class >> value: aValue [ ^self new value: aValue; yourself ]
  init [
    value := 0.
    constraints := AwfyVector new: 2.
    determinedBy := nil.
    walkStrength := AwfyStrength absoluteWeakest.
    stay := true.
    mark := 0 ]
  addConstraint: aConstraint [ constraints append: aConstraint ]
  constraints [ ^constraints ]
  determinedBy [ ^determinedBy ]
  determinedBy: aConstraint [ determinedBy := aConstraint ]
  mark [ ^mark ]
  mark: markValue [ mark := markValue ]
  removeConstraint: c [ constraints remove: c. determinedBy == c ifTrue: [determinedBy := nil] ]
  stay [ ^stay ]
  stay: aBoolean [ stay := aBoolean ]
  value [ ^value ]
  value: anObject [ value := anObject ]
  walkStrength [ ^walkStrength ]
  walkStrength: aStrength [ walkStrength := aStrength ]
]

AwfyVector subclass: AwfyPlan [
  AwfyPlan class >> new [ ^self new: 15 ]
  execute [ self forEach: [:c | c execute] ]
]

Object subclass: AwfyPlanner [
  | currentMark |
  AwfyPlanner class >> new [ ^super new init ]
  init [ currentMark := 1 ]
  incrementalAdd: c [ | mark overridden |
    mark := self newMark.
    overridden := c satisfy: mark propagate: self.
    [overridden notNil] whileTrue: [overridden := overridden satisfy: mark propagate: self] ]
  incrementalRemove: c [ | out unsatisfied |
    out := c output.
    c markUnsatisfied.
    c removeFromGraph.
    unsatisfied := self removePropagateFrom: out.
    unsatisfied forEach: [:u | self incrementalAdd: u] ]
  extractPlanFromConstraints: constraints [ | sources |
    sources := AwfyVector new.
    constraints forEach: [:c | (c isInput and: [c isSatisfied]) ifTrue: [sources append: c]].
    ^self makePlan: sources ]
  makePlan: sources [ | mark plan todo |
    mark := self newMark.
    plan := AwfyPlan new.
    todo := sources.
    [todo isEmpty] whileFalse: [ | c |
      c := todo removeFirst.
      (c output mark ~= mark and: [c inputsKnown: mark]) ifTrue: [
        plan append: c.
        c output mark: mark.
        self addConstraintsConsumingTo: c output coll: todo]].
    ^plan ]
  addPropagate: c mark: mark [ | todo |
    todo := AwfyVector with: c.
    [todo isEmpty] whileFalse: [ | d |
      d := todo removeFirst.
      d output mark = mark ifTrue: [self incrementalRemove: c. ^false].
      d recalculate.
      self addConstraintsConsumingTo: d output coll: todo].
    ^true ]
  addConstraintsConsumingTo: v coll: coll [ | determiningC |
    determiningC := v determinedBy.
    v constraints forEach: [:c | (c == determiningC or: [c isSatisfied not]) ifFalse: [coll append: c]] ]
  change: var newValue: newValue [ | editC editV plan |
    editC := AwfyEditConstraint var: var strength: #preferred addTo: self.
    editV := AwfyVector with: editC.
    plan := self extractPlanFromConstraints: editV.
    1 to: 10 do: [:i | var value: newValue. plan execute].
    editC destroyConstraint: self ]
  constraintsConsuming: v do: aBlock [ | determiningC |
    determiningC := v determinedBy.
    v constraints forEach: [:c | (c == determiningC or: [c isSatisfied not]) ifFalse: [aBlock value: c]] ]
  newMark [ ^currentMark := currentMark + 1 ]
  removePropagateFrom: out [ | unsatisfied todo |
    unsatisfied := AwfyVector new.
    out determinedBy: nil.
    out walkStrength: AwfyStrength absoluteWeakest.
    out stay: true.
    todo := AwfyVector with: out.
    [todo isEmpty] whileFalse: [ | v |
      v := todo removeFirst.
      v constraints forEach: [:c | c isSatisfied ifFalse: [unsatisfied append: c]].
      self constraintsConsuming: v do: [:c | c recalculate. todo append: c output]].
    unsatisfied sort: [:c1 :c2 | c1 strength stronger: c2 strength].
    ^unsatisfied ]
  AwfyPlanner class >> chainTest: n [ | planner vars editC editV plan |
    "The first variable is the source, the last the sink of a chain of n equality constraints."
    planner := AwfyPlanner new.
    vars := Array new: n + 1.
    1 to: n + 1 do: [:i | vars at: i put: AwfyVariable new].
    1 to: n do: [:i | AwfyEqualityConstraint var: (vars at: i) var: (vars at: i + 1) strength: #required addTo: planner].
    AwfyStayConstraint var: (vars at: n + 1) strength: #strongDefault addTo: planner.
    editC := AwfyEditConstraint var: (vars at: 1) strength: #preferred addTo: planner.
    editV := AwfyVector with: editC.
    plan := planner extractPlanFromConstraints: editV.
    1 to: 100 do: [:v |
      (vars at: 1) value: v.
      plan execute.
      (vars at: n + 1) value = v ifFalse: [^false]].
    editC destroyConstraint: planner.
    ^true ]
  AwfyPlanner class >> projectionTest: n [ | planner dests scale offset src dst |
    planner := AwfyPlanner new.
    dests := AwfyVector new.
    scale := AwfyVariable value: 10.
    offset := AwfyVariable value: 1000.
    1 to: n do: [:i |
      src := AwfyVariable value: i.
      dst := AwfyVariable value: i.
      dests append: dst.
      AwfyStayConstraint var: src strength: #default addTo: planner.
      AwfyScaleConstraint var: src var: scale var: offset var: dst strength: #required addTo: planner].
    planner change: src newValue: 17.
    dst value = 1170 ifFalse: [^false].
    planner change: dst newValue: 1050.
    src value = 5 ifFalse: [^false].
    planner change: scale newValue: 5.
    1 to: n - 1 do: [:i | (dests at: i) value = ((i * 5) + 1000) ifFalse: [^false]].
    planner change: offset newValue: 2000.
    1 to: n - 1 do: [:i | (dests at: i) value = ((i * 5) + 2000) ifFalse: [^false]].
    ^true ]
]

AwfyBenchmark subclass: AwfyDeltaBlue [
  innerBenchmarkLoop: innerIterations [
    (AwfyPlanner chainTest: innerIterations) ifFalse: [^false].
    ^AwfyPlanner projectionTest: innerIterations ]
]
