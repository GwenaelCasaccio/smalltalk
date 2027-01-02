"City Hall (epic #734), step 2 (99-cityhallinfo.st): attention, sources with delay, range and bias,
 reports up the chain, rumours, audits, meetings, visits."

TestCase subclass: CityInfoTest [
  | sim city |
  setUp [ sim := CitySim scenario: #dyingVillage seed: 3. city := sim city ]
  indicators [ ^CityInfo indicators ]

  testAttentionIsLimitedEachWeek [
    (self expect: city attentionLeft) to equal: 6.
    #(#modestFamilies #executives #students) do: [:g | (self expect: (sim submit: #meet args: {g})) to equal: #ok].
    (self expect: city attentionLeft) to equal: 0.
    (self expect: (sim submit: #meet args: #(#precarious))) to equal: #noTime.
    "setting a rate is part of the budget work: it costs nothing"
    (self expect: (sim submit: #setRate args: #(#property 2300))) to equal: #ok.
    sim step.
    (self expect: city attentionLeft) to equal: 6
  ]
  testNothingIsKnownBeforeTheSourcesReport [
    self indicators do: [:i | (self expect: (city info latest: i)) to beNil]
  ]
  testReadingsArriveAfterTheirDelay [
    | r |
    sim run: 3.
    r := city info latest: #pupils.
    (self expect: r) not to beNil.
    (self expect: r received - r measured) to equal: 1.
    (self expect: r source) to equal: #teacher.
    (self expect: (city info pending anySatisfy: [:x | x received > city week])) to beTrue
  ]
  "every indicator comes with a source and a range around the value"
  testIndicatorsHaveASourceAndARange: anIndicator [
    <data: #indicators>
    | r |
    sim run: 20.
    r := city info latest: anIndicator.
    (self expect: r) not to beNil.
    (self expect: (r low <= r value and: [r value <= r high])) to beTrue.
    (self expect: (city info source: r source)) not to beNil
  ]
  testTheDeskShowsWhatTheMayorKnows [
    | r t |
    sim run: 2.
    (city info source: #cafe) bias: 9.
    sim run: 1.
    r := city info latest: #approval.
    (self expect: r error) to beAtLeast: 9 - 6.
    t := CityScreens text: #desk of: city.
    (self expect: ((t indexOfSubstring: (CityFormat signed: r value)) > 0)) to beTrue
  ]
  testAMeetingHearsOneGroup [
    | r |
    (self expect: (sim submit: #meet args: #(#modestRetirees))) to equal: #ok.
    sim step.
    r := (city info history: #approval) detect: [:x | x source == #meeting].
    (self expect: (r value - (city approvalOf: #modestRetirees)) abs) to beAtMost: 10.
    (self expect: (sim submit: #meet args: #(#aliens))) to equal: #refused
  ]
  testAnAuditTellsTheTruthAndChecksTheSources [
    <timeout: 300000>
    | cash teacher |
    sim run: 20.
    cash := city budget cash.
    (self expect: (sim submit: #audit args: #(#pupils))) to equal: #ok.
    (self expect: city budget cash) to equal: cash - City auditCost.
    sim run: 7.
    teacher := city info source: #teacher.
    (self expect: teacher checks) to beAtLeast: 1.
    "the teacher is a little optimistic"
    (self expect: teacher knownBias) to beAtLeast: 0.
    (self expect: ((city info history: #pupils) anySatisfy: [:x | x source == #audit and: [x value = x truth]])) to beTrue.
    (self expect: (sim submit: #audit args: #(#weather))) to equal: #refused
  ]
  testTheCafeSpreadsRumoursTrueAndFalse [
    <timeout: 600000>
    sim run: 156.
    (self expect: city info rumours size) to beAtLeast: 5.
    (self expect: (city info rumours anySatisfy: [:r | r isTrue])) to beTrue.
    (self expect: (city info rumours anySatisfy: [:r | r isTrue not])) to beTrue
  ]
  testNoReportWithoutTheReporter [
    <timeout: 300000>
    city vacate: #technician.
    sim run: 20.
    (self expect: ((city info history: #roads) anySatisfy: [:r | r source == #works])) to beFalse
  ]
]
