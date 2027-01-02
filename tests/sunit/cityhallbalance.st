"City Hall (epic #734), step 16 (99-cityhallzbalance.st): the balance, on a sample of small towns and
 on made-up games for the bounds. bench/cityhall.sh plays the thousand games of the issue."

TestCase subclass: CityBalanceTest [
  "the games come back from the child VMs in the order of the seeds, the same as here"
  testGamesOnChildVms [
    <timeout: 900000>
    | b |
    b := CityBalance from: 1 to: 4 workers: 2 tier: #village.
    (self expect: (b games collect: [:g | g seed])) to equal: #(1 2 3 4).
    (self expect: (b games collect: [:g | g bot])) to equal: #(#spender #clientelist #idle #austere).
    (self expect: (b games at: 3) asArray) to equal: (CityGame play: 3 tier: #village) asArray.
    (self expect: (b games allSatisfy: [:g | (#(#completed #defeated #trusteeship #ineligible) includes: g outcome) and: [g weeks between: 1 and: 312]])) to beTrue
  ]
  "made-up games: n of each bot, p percent of them won (the idle bot: 5), the idle bot the least liked"
  games: n won: p change: aBlock [
    | out |
    out := OrderedCollection new.
    CityGame bots do: [:b | 1 to: n do: [:i | | a |
      a := {i. b. #village. (i * 100 // n <= (b == #idle ifTrue: [5] ifFalse: [p]) ifTrue: [#completed] ifFalse: [#defeated]). 312. 1000. 1000.
        (b == #austere ifTrue: [300] ifFalse: [600]). 50. (b == #spender ifTrue: [60] ifFalse: [40]). (b == #idle ifTrue: [-10] ifFalse: [0]).
        {(b == #austere ifTrue: [18] ifFalse: [10]). 8. 10. (b == #clientelist ifTrue: [9] ifFalse: [18]). (b == #idle ifTrue: [0] ifFalse: [12])}}.
      aBlock value: a.
      out add: (CityGame from: a)]].
    ^CityBalance of: out
  ]
  testBalancedGamesHaveNoProblem [
    (self expect: (self games: 20 won: 50 change: [:a | nil]) problems) to equal: #()
  ]
  testAWayOfPlayingThatAlwaysWinsIsSeen [
    | p |
    p := (self games: 20 won: 50 change: [:a | (a at: 2) == #spender ifTrue: [a at: 4 put: #completed]]) problems.
    (self expect: (p collect: [:x | x first])) to equal: #(#'won.spender')
  ]
  testAnIdleMayorWhoWinsIsSeen [
    | p |
    p := (self games: 20 won: 50 change: [:a | (a at: 2) == #idle ifTrue: [a at: 4 put: #completed]]) problems.
    (self expect: (p collect: [:x | x first])) to equal: #(#'won.idle')
  ]
  testAnOutcomeNobodyKnowsIsSeen [
    (self expect: ((self games: 20 won: 50 change: [:a | (a at: 1) = 3 ifTrue: [a at: 4 put: nil]]) problems anySatisfy: [:x | x first == #other])) to beTrue
  ]
  testARunawayPopulationIsSeen [
    (self expect: ((self games: 20 won: 50 change: [:a | (a at: 1) < 4 ifTrue: [a at: 7 put: 9000]]) problems anySatisfy: [:x | x first == #extremeGrowth])) to beTrue
  ]
  testBotsThatPlayAlikeAreSeen [
    | keys |
    keys := (self games: 20 won: 50 change: [:a | a at: 8 put: 500; at: 10 put: 50; at: 11 put: 0; at: 12 put: #(10 10 10 10 10)]) problems collect: [:x | x first].
    (self expect: keys) to equal: #(#austereFinance #austereDebt #spenderQuality #clientelistIntegrity #idleApproval #idleTotal)
  ]
  testTheReport [
    | t |
    t := (self games: 20 won: 50 change: [:a | nil]) report.
    (self expect: (t includesSubstring: 'clientelist')) to beTrue.
    (self expect: t splitLines size) to equal: 1 + 1 + 4 + 5 + 20.
    (self expect: (CityBalance of: #()) won) to equal: 0
  ]
  "the legacy review sets what the mayor leaves against what he received"
  testTheLegacyReviewComparesWithTheStart [
    <timeout: 300000>
    | sim t |
    sim := CitySim scenario: #sandbox seed: 7 options: (CityOptions default startTier: #village; terms: 1; yourself).
    (self expect: sim city origin inherited) to equal: (CityOrigin stateOf: sim city).
    (self expect: ((CityScreens text: #desk of: sim city) includesSubstring: 'Ce que vous avez reçu')) to beFalse.
    sim run: 312 with: (CityBot named: #idle).
    t := CityScreens text: #desk of: sim city.
    (self expect: (t includesSubstring: 'Ce que vous avez reçu')) to beTrue.
    (self expect: (t includesSubstring: sim city origin inherited first printString , ' → ' , sim city population printString)) to beTrue
  ]
]
