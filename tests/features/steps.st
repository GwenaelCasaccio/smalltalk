"Définitions d'étapes des scénarios de tests/features (lancés par tests/smalltalk.rs smalltalk_features)"
StepDefinitions subclass: DateSteps [
  | date |
  givenDate: s [ <given: 'the date {word}'> date := Date fromString: s. self assert: date notNil ]
  addDays: n [ <when: 'I add {int} day(s)'> date := date + n ]
  addMonths: n [ <when: 'I add {int} month(s)'> date := date addMonths: n ]
  checkDate: s [ <then: 'the date is {word}'> (self expect: date isoString) to equal: s ]
  checkDay: s [ <then: 'it is a {word}'> (self expect: date dayName) to equal: ((Dictionary new at: 'saturday' put: 'samedi'; yourself) at: s) ]
  readTable: table [
    <then: 'these texts are read as:'>
    table hashes do: [:row | | d |
      d := Date fromString: (row at: 'text').
      (self expect: (d isNil ifTrue: ['none'] ifFalse: [d isoString])) to equal: (row at: 'date')]
  ]
]

"City Hall (tests/features/cityhall.feature)"
StepDefinitions subclass: CityHallSteps [
  | sim result |
  village: seed [ <given: 'the village of Saint-Aubrac with seed {int}'> sim := CitySim scenario: #dyingVillage seed: seed ]
  noClerk [ <given: 'the post of town clerk is vacant'> sim city vacate: #clerk ]
  town: seed [ <given: 'the commuter town of Val-de-Serre with seed {int}'> sim := CitySim scenario: #commuterTown seed: seed ]
  arrive: n [ <given: '{int} young workers move in'> sim city migrate: #youngWorkers count: n ]
  tier: aName [ <then: 'the town is a {word}'> (self expect: sim city tier) to equal: aName asSymbol ]
  shortTown: seed [
    <given: 'the commuter town of Val-de-Serre with seed {int} and one-year terms'>
    sim := CitySim scenario: #commuterTown seed: seed.
    sim city country termYears: 1
  ]
  midTown: seed [ <given: 'the mid-size town of Sainte-Claire with seed {int}'> sim := CitySim scenario: #midTown seed: seed ]
  zoning: aName [ <given: 'the zoning plan is {word}'> sim city townPlan zoning: aName asSymbol ]
  economyMonths: n [ <when: 'the local economy runs for {int} months'> CityForecast advance: sim city months: n ]
  price: side index: n [
    <then: 'the housing price index is {word} {int}'>
    side = 'below' ifTrue: [(self expect: sim city economy priceIndex) to beLessThan: n] ifFalse: [(self expect: sim city economy priceIndex) to beGreaterThan: n]
  ]
  variable: amount [ <given: 'the town borrows {int} euros at a variable rate'> sim city takeLoan: amount years: 15 kind: #variable ]
  policyRate: bp [ <when: 'the central bank sets its rate at {int} basis points'> sim city raisePolicyRateTo: bp ]
  alert: aName [ <then: 'the finance alert is {word}'> (self expect: sim city financeAlert) to equal: aName asSymbol ]
  industrialCity: seed [ <given: 'the industrial city of Fonderange with seed {int}'> sim := CitySim scenario: #industrialCity seed: seed ]
  tramVoted [
    <given: 'the council votes the tram'>
    sim city councillors do: [:p | p isNil ifFalse: [p relation: 100]].
    (self expect: (sim submit: #tram args: #(#launch))) to equal: #ok
  ]
  councils: aWord [
    <given: 'the neighbourhood councils are {word}'>
    aWord = 'consulted' ifTrue: [sim city districts do: [:d | sim submit: #consult args: {d id}]]
  ]
  tramMonths: n [
    <when: 'the tram advances for {int} months'>
    n timesRepeat: [sim city bigProjectMonth: sim city economy tram random: (sim city random: #projects)]
  ]
  tramState: aName [ <then: 'the tram is {word}'> (self expect: sim city economy tram state) to equal: aName asSymbol ]
  mineTown: seed [ <given: 'the mine town of Cuivreville with seed {int}'> sim := CitySim scenario: #mineTown seed: seed ]
  copper: price months: n [
    <when: 'the copper price stays at {int} for {int} months'>
    n timesRepeat: [(sim city world commodity: #copper) price: price. sim city resourceMonth: (sim city world resource: #mine)]
  ]
  mineState: aName [ <then: 'the mine is {word}'> (self expect: (sim city world resource: #mine) state) to equal: aName asSymbol ]
  metropolis: seed [ <given: 'the barons'' metropolis with seed {int}'> sim := CitySim scenario: #baronsMetropolis seed: seed ]
  members: n [ <given: 'every member town''s relation is {int}'> sim city metro members do: [:m | m relation: n] ]
  quarters [ <when: 'two quarters pass'> sim city metroQuarter; metroQuarter ]
  metroState: aName [
    <then: 'the metropolitan council is {word}'>
    (self expect: sim city metro paralysed) to equal: aName = 'paralysed'
  ]
  homeFront: seed [
    <given: 'the home-front town with seed {int}'>
    sim := CitySim scenario: #homeFront seed: seed options: (CityOptions default darkTimes: true; yourself).
    result := sim city opinionOn: #integrity
  ]
  authoritarian [ <given: 'the regime turns authoritarian'> sim city regimeTo: #authoritarian ]
  stance: aWord months: n [
    <given: 'the mayor chooses to {word} for {int} months'>
    sim city regime stance: aWord asSymbol.
    n timesRepeat: [sim city regime record: (aWord = 'collaborate' ifTrue: [#collaboration] ifFalse: [#resistance]) week: sim city week witnesses: 2]
  ]
  transition [ <when: 'the democratic transition comes'> result := sim city opinionOn: #integrity. sim city regimeTo: #transition ]
  integrity: aWord [
    <then: 'the integrity opinion has {word}'>
    aWord = 'fallen'
      ifTrue: [(self expect: (sim city opinionOn: #integrity)) to beLessThan: result]
      ifFalse: [(self expect: (sim city opinionOn: #integrity)) to beGreaterThan: result]
  ]
  modEffect: aString [
    <given: 'a mod whose event has the effect {}'>
    result := [CityMod fromJson: '{"name":"m","events":[{"key":"e","topic":"school","title":{"fr":"a","en":"a"},"brief":{"fr":"a","en":"a"},"options":[{"key":"a","label":{"fr":"a","en":"a"},"fx":[' , aString , ']}]}]}'. #accepted]
      on: CityModError do: [:e | #refused]
  ]
  modState: aWord [ <then: 'the mod is {word}'> (self expect: result) to equal: aWord asSymbol ]
  firstRound [ <when: 'the first round is held'> [sim city campaign isNil or: [sim city campaign round = 0]] whileTrue: [sim step] ]
  merge [ <when: 'the mayor merges with the citizens'' list'> result := sim submit: #merge args: {(sim city campaign listKeyed: #citizens) id} ]
  noMerge [ <when: 'the mayor does not merge with the citizens'' list'> result := #none ]
  wins [ <then: 'the mayor''s list wins the election'> (self expect: sim city elections last mayorElected) to beTrue ]
  loses [ <then: 'the mayor''s list loses the election'> (self expect: sim city elections last mayorElected) to beFalse ]
  borrow: amount years: y [ <when: 'the mayor borrows {int} euros over {int} years'> result := sim submit: #borrow args: {amount. y} ]
  general: amount [
    <when: 'the general charges are set to {int} euros'>
    sim submit: #setSpending args: {#general. amount}.
    result := sim submit: #submitBudget args: #()
  ]
  pass: n [ <when: '{int} weeks pass'> sim run: n ]
  adopted [ <then: 'the council adopts it'> (self expect: result) to equal: #ok ]
  sentBack [ <then: 'the budget is sent back'> (self expect: result) to equal: #rejected. (self expect: sim city budget isVoted) to beFalse ]
  debt: n [ <then: 'the debt is {int} euros'> (self expect: sim city debt) to equal: n ]
  debtYears: n [
    <then: 'repaying the debt takes more than {int} years of gross savings'>
    (self expect: sim city debtYears) to beGreaterThan: n * 10
  ]
  stateBudgets: n [ <then: 'the State has settled {int} budget(s)'> (self expect: sim city budget stateBudgets) to equal: n ]
]
