"City Hall (epic #734), step 11 (99-cityhallmod.st, 99-cityhalladviser.st): events as data and mods,
 the closed fx vocabulary, perceived conditions only, bounded drawings, fuzzing, and the adviser's
 dialogue (scripted by default, a language model only when enabled)."

TestCase subclass: CityModsTest [
  | sim city |
  setUp [ sim := CitySim scenario: #midTown seed: 3. city := sim city ]
  goodMod [
    ^'{"name":"fete","events":[{"key":"bal","weight":1000,"cooldown":52,"deadline":4,"topic":"living",
      "title":{"fr":"Le bal du 14 juillet","en":"The Bastille Day ball"},"brief":{"fr":"Le comité des fêtes demande 5 000 euros.","en":"The festival committee asks for 5,000 euros."},
      "when":[["after",1]],
      "options":[{"key":"pay","label":{"fr":"Payer","en":"Pay"},"fx":[["cash",-5000],["opinion","living",5],["flag","ball"],["chain","bill",4]]},
                 {"key":"refuse","label":{"fr":"Refuser","en":"Refuse"},"fx":[["opinion","living",-3]]}]},
     {"key":"bill","weight":0,"topic":"living","title":{"fr":"La facture","en":"The bill"},"brief":{"fr":"Le traiteur réclame 2 000 euros de plus.","en":"The caterer wants 2,000 euros more."},
      "when":[["flag","ball"]],
      "options":[{"key":"pay","label":{"fr":"Payer","en":"Pay"},"fx":[["cash",-2000]]}]}],
     "advisers":[{"topic":"living","when":[["flag","ball"]],"line":{"fr":"Le bal a plu.","en":"People liked the ball."}}],
     "drawings":[{"width":100,"height":60,"shapes":[["rect",10,10,80,40,0,16777215],["group",[["circle",50,30,10,0,16711680],["text",20,55,"Bal",8]]]]}]}'
  ]
  modSim [
    | o |
    o := CityOptions default.
    o addMod: self goodMod.
    ^CitySim scenario: #midTown seed: 3 options: o
  ]

  testAModIsRead [
    | m |
    m := CityMod fromJson: self goodMod.
    (self expect: m name) to equal: 'fete'.
    (self expect: (m events collect: [:e | e key]) asArray) to equal: #(#'mod_fete_bal' #'mod_fete_bill').
    (self expect: m advisers size) to equal: 1.
    (self expect: m drawings size) to equal: 1
  ]
  "done when: an event written by a third party runs without reading the truth or writing outside fx"
  testAModEventRunsThroughTheGame [
    <timeout: 120000>
    | s c d cash |
    s := self modSim. c := s city.
    [c dossiers anySatisfy: [:x | x event == #'mod_fete_bal']] whileFalse: [s step].
    d := c dossiers detect: [:x | x event == #'mod_fete_bal'].
    (self expect: d title) to equal: 'Le bal du 14 juillet'.
    cash := c budget cash.
    (self expect: (s submit: #decide args: {d id. #pay})) to equal: #ok.
    (self expect: c budget cash) to beLessThan: cash.
    (self expect: (c hasFlag: #'mod_fete_ball')) to beTrue.
    (self expect: (c scheduled anySatisfy: [:x | (x at: 3) == #'mod_fete_bill'])) to beTrue
  ]
  testAModCannotReachTheGamesFlagsOrEvents [
    | m |
    m := CityMod fromJson: '{"name":"x","events":[{"key":"curfew","topic":"safety","title":{"fr":"a","en":"a"},"brief":{"fr":"b","en":"b"},
      "when":[["flag","curfew"]],"options":[{"key":"a","label":{"fr":"a","en":"a"},"fx":[["flag","curfew"]]}]}]}'.
    (self expect: m events first key) to equal: #'mod_x_curfew'.
    (self expect: m events first conditions first) to equal: #(#flag #'mod_x_curfew').
    (self expect: ((m events first option: #a) at: 2) first) to equal: #(#flag #'mod_x_curfew')
  ]
  "conditions read the latest reading, never the truth"
  testConditionsReadWhatTheMayorPerceives [
    | c |
    c := #(#seenBelow #approval 0).
    (self expect: (CityMod holds: c in: city)) to beFalse.
    city info receive: (CityReading indicator: #approval source: #poll measured: 0 received: 0 value: -5 width: 2 truth: 40).
    (self expect: (CityMod holds: c in: city)) to beTrue
  ]
  badMods [
    ^{
      'not JSON' -> '{"name":'.
      'not an object' -> '[1,2]'.
      'bad name' -> '{"name":"a b"}'.
      'long name' -> '{"name":"aaaaaaaaaaaaaaaaaaaaaaaaa"}'.
      'unknown fx' -> '{"name":"m","events":[{"key":"e","topic":"school","title":{"fr":"a","en":"a"},"brief":{"fr":"a","en":"a"},"options":[{"key":"a","label":{"fr":"a","en":"a"},"fx":[["affair","bribe",9,"mayor"]]}]}]}'.
      'cash too large' -> '{"name":"m","events":[{"key":"e","topic":"school","title":{"fr":"a","en":"a"},"brief":{"fr":"a","en":"a"},"options":[{"key":"a","label":{"fr":"a","en":"a"},"fx":[["cash",-99999999]]}]}]}'.
      'truth condition' -> '{"name":"m","events":[{"key":"e","topic":"school","title":{"fr":"a","en":"a"},"brief":{"fr":"a","en":"a"},"when":[["popAbove",10]],"options":[{"key":"a","label":{"fr":"a","en":"a"},"fx":[]}]}]}'.
      'chain outside' -> '{"name":"m","events":[{"key":"e","topic":"school","title":{"fr":"a","en":"a"},"brief":{"fr":"a","en":"a"},"options":[{"key":"a","label":{"fr":"a","en":"a"},"fx":[["chain","schoolThreat",2]]}]}]}'.
      'no options' -> '{"name":"m","events":[{"key":"e","topic":"school","title":{"fr":"a","en":"a"},"brief":{"fr":"a","en":"a"},"options":[]}]}'.
      'deep groups' -> '{"name":"m","drawings":[{"width":10,"height":10,"shapes":[["group",[["group",[["group",[["group",[]]]]]]]]]}]}'.
      'too many points' -> ('{"name":"m","drawings":[{"width":10,"height":10,"shapes":[["polyline",[' , ((1 to: 1002) inject: '1' into: [:s :i | s , ',1']) , '],0,null]]}]}').
      'huge drawing' -> '{"name":"m","drawings":[{"width":100000,"height":10,"shapes":[]}]}'.
      'too long' -> (String new: 70000 withAll: $ )}
  ]
  testABadModIsRefused: anAssociation [
    <data: #badMods>
    (self expect: [CityMod fromJson: anAssociation value]) to raise: CityModError
  ]
  "fuzzing: any mutation of a good mod loads or raises CityModError, nothing else"
  testMutatedModsRaiseOnlyTheFormatError [
    <timeout: 300000>
    | r base others |
    r := CityRandom seed: 11.
    base := self goodMod.
    others := 0.
    1 to: 150 do: [:i | | t |
      t := base copy.
      (r between: 1 and: 4) timesRepeat: [| k | k := r between: 1 and: t size. t at: k put: ('"{}[],:0123456789-a ' at: (r between: 1 and: 20))].
      [[CityMod fromJson: t] on: CityModError do: [:e | nil]] on: Error do: [:e | others := others + 1]].
    (self expect: others) to equal: 0
  ]
  testTheModDrawing [
    | s |
    s := CityDrawing sceneOf: (CityMod fromJson: self goodMod) drawings first.
    (self expect: s flat size) to equal: 3.
    (self expect: (s svg includesSubstring: 'Bal')) to beTrue
  ]
  testModsAreSavedWithTheGame [
    <timeout: 120000>
    | s copy |
    s := self modSim.
    s run: 8 with: (CityBot named: #austere).
    copy := CitySim replay: s city.
    (self expect: copy city fingerprint) to equal: s city fingerprint.
    (self expect: copy city options mods size) to equal: 1
  ]
  "the adviser: scripted by default, whatever the client"
  testTheAdviserIsScriptedByDefault [
    | d a |
    d := CityAdviserDialogue on: city mods: #() settings: CityHallSettings new.
    d client: (LlmClient command: (LlmReplay answers: #('from the model'))).
    a := d ask: 'Que faire ?'.
    (self expect: (a at: 2)) to equal: #scripted.
    (self expect: a first = 'from the model') to beFalse
  ]
  testTheModelAnswersWhenEnabledWithThePerceivedFactsOnly [
    | d a replay |
    city info receive: (CityReading indicator: #approval source: #poll measured: 0 received: 0 value: -5 width: 2 truth: 40).
    replay := LlmReplay answers: #('Rencontrez les habitants.').
    d := CityAdviserDialogue on: city mods: #() settings: (CityHallSettings new llm: true; yourself).
    d client: (LlmClient command: replay).
    a := d ask: 'Que faire ?'.
    (self expect: a) to equal: {'Rencontrez les habitants.'. #model}.
    (self expect: (replay requests first prompt includesSubstring: 'approval: -5')) to beTrue.
    (self expect: (replay requests first prompt includesSubstring: '40')) to beFalse
  ]
  "the answer is in the journal: a replay reads it there, without any command"
  testAModelAnswerIsJournaledAndReplayed [
    | s copy text |
    s := CitySim scenario: #dyingVillage seed: 7.
    s step.
    text := 'Oui' , (String with: (Character value: 27)) , '[2J ' , (String new: 3000 withAll: $a).
    (self expect: (CityAdviserDialogue record: text to: 'Que faire ?' in: s)) to equal: #ok.
    (self expect: s city journal last kind) to equal: #advice.
    (self expect: (s city journal last arg: 2) size) to equal: 1000.
    (self expect: ((s city journal last arg: 2) includes: (Character value: 27))) to beFalse.
    (self expect: (s city chronicle last text includesSubstring: 'Que faire ?')) to beTrue.
    s step.
    copy := CitySim replay: s city.
    (self expect: copy city fingerprint) to equal: s city fingerprint
  ]
  testTheModelCommandIsASetting [
    | s |
    s := CityHallSettings new readFrom: 'llm=on' , String lf , 'command=echo bonjour'.
    (self expect: s command) to equal: 'echo bonjour'.
    (self expect: (CityHallSettings new readFrom: s printString) command) to equal: 'echo bonjour'.
    (self expect: s llm) to beTrue
  ]
  testAFailingModelFallsBackToTheScript [
    | d a |
    d := CityAdviserDialogue on: city mods: #() settings: (CityHallSettings new llm: true; yourself).
    d client: (LlmClient command: (LlmCommand argv: #('no-such-model-command') format: #text)).
    a := d ask: 'Que faire ?'.
    (self expect: (a at: 2)) to equal: #scripted
  ]
  testModAdviserLines [
    | m |
    m := CityMod fromJson: self goodMod.
    m registerTexts.
    (self expect: (CityAdviser linesFor: city mods: {m}) isEmpty) to beTrue.
    city flag: #'mod_fete_ball'.
    (self expect: ((CityAdviser linesFor: city mods: {m}) includes: 'Le bal a plu.')) to beTrue
  ]
  testTheSettingsRoundTrip [
    (self expect: (CityHallSettings new readFrom: 'llm=on') llm) to beTrue.
    (self expect: (CityHallSettings new readFrom: '') llm) to beFalse.
    (self expect: (CityHallSettings new llm: true; yourself) printString) to equal: 'llm=on'
  ]
]
