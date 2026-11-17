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
