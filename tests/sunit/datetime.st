"Heures et instants (agenda, étape 1) : Duration, Time, DateTime (86-datetime.st) ; heure murale
 de MemFs : 2026-11-11 08:00 UTC, décalage 1 h"
TestCase subclass: DurationTest [
  testUnits [
    (self expect: 90 minutes asSeconds) to equal: 5400.
    (self expect: 2 hours) to equal: 120 minutes.
    (self expect: 1 day) to equal: 24 hours.
    (self expect: 1 week asDays) to equal: 7.
    (self expect: 0 seconds isZero) to beTrue
  ]
  testArithmetic [
    (self expect: 1 hour + 30 minutes) to equal: 90 minutes.
    (self expect: 1 hour - 2 hours) to equal: -1 hour.
    (self expect: 15 minutes * 4) to equal: 1 hour.
    (self expect: 1 day // 1 hour) to equal: 24.
    (self expect: 1 hour // 4) to equal: 15 minutes.
    (self expect: 30 minutes < 1 hour) to beTrue.
    (self expect: (1 hour max: 50 minutes)) to equal: 1 hour.
    (self expect: -2 hours abs) to equal: 2 hours
  ]
  testDslString [
    (self expect: 90 minutes dslString) to equal: '90 minutes'.
    (self expect: 1 hour dslString) to equal: '1 hour'.
    (self expect: 2 days dslString) to equal: '2 days'.
    (self expect: 14 days dslString) to equal: '2 weeks'.
    (self expect: -1 hour dslString) to equal: '-1 hour'.
    (self expect: 45 seconds dslString) to equal: '45 seconds'.
    (self expect: 0 minutes dslString) to equal: '0 minutes'.
    (self expect: 90 minutes printString) to equal: '90 minutes'
  ]
  testDisplayString [
    (self expect: 90 minutes displayString) to equal: '1 h 30'.
    (self expect: 45 minutes displayString) to equal: '45 min'.
    (self expect: 2 hours displayString) to equal: '2 h'.
    (self expect: (1 day + 2 hours) displayString) to equal: '1 j 2 h'.
    (self expect: 30 seconds displayString) to equal: '30 s'.
    (self expect: -1 hour displayString) to equal: '-1 h'
  ]
  testFromString [
    (self expect: (Duration fromString: '90')) to equal: 90 minutes.
    (self expect: (Duration fromString: '1h30')) to equal: 90 minutes.
    (self expect: (Duration fromString: '1 h 30')) to equal: 90 minutes.
    (self expect: (Duration fromString: '2h')) to equal: 2 hours.
    (self expect: (Duration fromString: '45 min')) to equal: 45 minutes.
    (self expect: (Duration fromString: '2 j')) to equal: 2 days.
    (self expect: (Duration fromString: '90 minutes')) to equal: 90 minutes.
    (self expect: (Duration fromString: '1 week')) to equal: 7 days.
    #('' 'h' 'abc' '1 parsec' '1 2 3' '-5' '1h3x' '9999999999') do: [:t | (self expect: (Duration fromString: t)) to beNil]
  ]
  testOnlyIntegers [ (self expect: [Duration seconds: 1/2]) to raise: Error ]
]

TestCase subclass: TimeTest [
  testFields [
    | t |
    t := Time hour: 10 minute: 30 second: 15.
    (self expect: {t hour. t minute. t second}) to equal: #(10 30 15).
    (self expect: t asSeconds) to equal: 37815.
    (self expect: t minutesOfDay) to equal: 630
  ]
  testNow [ (self expect: Time now) to equal: (Time hour: 9 minute: 0) ]
  testParse [
    (self expect: (Time fromString: '10:30')) to equal: (Time hour: 10 minute: 30).
    (self expect: (Time fromString: '9:05')) to equal: (Time hour: 9 minute: 5).
    (self expect: (Time fromString: ' 23:59:59 ')) to equal: (Time hour: 23 minute: 59 second: 59).
    (self expect: (Time fromString: '24:00')) to beNil.
    (self expect: (Time fromString: '10:60')) to beNil.
    (self expect: (Time fromString: '10:5')) to beNil.
    (self expect: (Time fromString: '10')) to beNil.
    (self expect: (Time fromString: 'a:bc')) to beNil.
    (self expect: (Time fromString: '')) to beNil
  ]
  testBadTime [ (self expect: [Time hour: 24 minute: 0]) to raise: Error ]
  testArithmetic [
    (self expect: (Time hour: 23 minute: 30) + 1 hour) to equal: (Time hour: 0 minute: 30).
    (self expect: (Time hour: 0 minute: 15) - 30 minutes) to equal: (Time hour: 23 minute: 45).
    (self expect: (Time hour: 12 minute: 0) - (Time hour: 10 minute: 30)) to equal: 90 minutes.
    (self expect: Time midnight < Time noon) to beTrue
  ]
  testPrint [
    (self expect: (Time hour: 9 minute: 5) printString) to equal: '09:05'.
    (self expect: (Time hour: 9 minute: 5 second: 7) printString) to equal: '09:05:07'
  ]
]

TestCase subclass: DateTimeTest [
  at: aString [ ^DateTime fromString: aString ]
  testNow [
    | n |
    n := DateTime now.
    (self expect: n displayString) to equal: '2026-11-11 09:00'.
    (self expect: n offset) to equal: 3600.
    (self expect: n asUnixSeconds) to equal: 1794384000.
    (self expect: n date) to equal: Date today
  ]
  testParse [
    | t |
    t := self at: '2026-12-17 10:30'.
    (self expect: {t year. t month. t day. t hour. t minute}) to equal: #(2026 12 17 10 30).
    (self expect: t offset) to equal: 3600.
    (self expect: (self at: '2026-12-17T10:30')) to equal: t.
    (self expect: (self at: '2026-12-17T09:30Z')) to equal: t.
    (self expect: (self at: '2026-12-17T11:30:00+02:00')) to equal: t.
    (self expect: (self at: '2026-12-17T04:30-05:00')) to equal: t.
    (self expect: (self at: '2026-12-17')) to equal: (self at: '2026-12-17 00:00')
  ]
  testBadParse [
    #('' '2026-13-01 10:00' '2026-12-17 25:00' '2026-12-17 10:00+25:00' '2026-12-17 10:00+1' 'x 10:00' '2026-12-17 T') do: [:s |
      (self expect: (self at: s)) to beNil]
  ]
  testArithmetic [
    | t |
    t := self at: '2026-12-31 23:00'.
    (self expect: (t + 2 hours) displayString) to equal: '2027-01-01 01:00'.
    (self expect: (t - 1 day) displayString) to equal: '2026-12-30 23:00'.
    (self expect: (self at: '2027-01-01 01:00') - t) to equal: 2 hours.
    (self expect: t < (t + 1 second)) to beTrue.
    (self expect: (t atTime: (Time hour: 8 minute: 0))) to equal: (self at: '2026-12-31 08:00')
  ]
  testOffsets [
    | t u |
    t := self at: '2026-12-17 10:00'.
    u := t asUTC.
    (self expect: u displayString) to equal: '2026-12-17 09:00'.
    (self expect: u) to equal: t.
    (self expect: u hash) to equal: t hash.
    (self expect: t isoString) to equal: '2026-12-17T10:00:00+01:00'.
    (self expect: u isoString) to equal: '2026-12-17T09:00:00+00:00'.
    (self expect: (t offset: -16200) isoString) to equal: '2026-12-17T04:30:00-04:30'.
    (self expect: u asLocal displayString) to equal: '2026-12-17 10:00'
  ]
  testFromDate [
    | d |
    d := Date year: 2026 month: 12 day: 17.
    (self expect: (d atTime: (Time hour: 14 minute: 0)) displayString) to equal: '2026-12-17 14:00'.
    (self expect: d asDateTime time) to equal: Time midnight.
    (self expect: (DateTime year: 2026 month: 12 day: 17 hour: 14 minute: 0)) to equal: (d atTime: (Time hour: 14 minute: 0))
  ]
  testBeforeEpoch [
    | t |
    t := self at: '1969-12-31 23:30'.
    (self expect: t date) to equal: (Date year: 1969 month: 12 day: 31).
    (self expect: t time) to equal: (Time hour: 23 minute: 30).
    (self expect: t displayString) to equal: '1969-12-31 23:30'
  ]
]
