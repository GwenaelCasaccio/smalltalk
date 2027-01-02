"City Hall (epic #734), step 3: the org chart.
 Posts are held by characters (competence, loyalty, ambition, integrity); the mayor governs
 through them: delegations with an instruction (adopted after some weeks: inertia), reports
 filtered by every level up the chain (99-cityhallinfo.st), hiring rules by status (titular after
 a competition and hard to dismiss, contract at once and dearer, cabinet freely and capped by
 law), the choice between a loyal friend and a professional, and the staff's union. Hidden facts
 (CityFact) are what someone hides from the mayor; a drift hidden by a disloyal reporter breaks out
 after 26 weeks, or sooner when the mayor goes and looks."

"something true that the mayor does not know: a drift hidden by a post, revealed one day"
CityObject subclass: CityFact [
  | id kind role indicator since revealed how |
  CityFact class >> id: n kind: k role: r indicator: i since: w [ ^self new setId: n kind: k role: r indicator: i since: w ]
  setId: n kind: k role: r indicator: i since: w [ id := n. kind := k. role := r. indicator := i. since := w ]
  id [ ^id ]
  kind [ ^kind ]
  role [ ^role ]
  indicator [ ^indicator ]
  since [ ^since ]
  revealed [ ^revealed ]
  how [ ^how ]
  isHidden [ ^revealed isNil ]
  reveal: w how: aSymbol [ revealed := w. how := aSymbol ]
]

"the staff's union section: mood (0-100), the yearly demand (basis points), a strike"
CityObject subclass: CityUnion [
  | mood demand agreed strike |
  setUp [ mood := 60. agreed := 0. strike := 0 ]
  mood [ ^mood ]
  mood: n [ mood := (n max: 0) min: 100 ]
  demand [ ^demand ]
  demand: n [ demand := n ]
  agreed [ ^agreed ]
  agreed: aYear [ agreed := aYear ]
  strike [ ^strike ]
  strike: n [ strike := n ]
  isOnStrike [ ^strike > 0 ]
]

City extend [
  City class >> instructions [ ^#(#cost #calm #election) ]
  City class >> profiles [ ^#(#professional #loyal) ]
  City class >> statuses [ ^#(#titular #contract #cabinet) ]
  union [ ^union ]
  cabinetPosts [ ^posts select: [:p | p isCabinet] ]
  cabinetBonus [
    ^self cabinetPosts inject: 0 into: [:n :p | | who |
      who := p isVacant ifTrue: [nil] ifFalse: [self person: p holder].
      n + (who isNil ifTrue: [0] ifFalse: [who competence >= 50 ifTrue: [2] ifFalse: [1]])]
  ]
  "posts reporting to aRole (#mayor: the top of the chart)"
  postsUnder: aRole [ ^posts select: [:p | p reportsTo == aRole] ]
  "how busy the holder of a post is, in percent of what he can do"
  loadOf: aPost [
    | base |
    base := #(#(#clerk 80) #(#technician 70) #(#cabinet 60)) inject: 60 into: [:n :x | x first == aPost role ifTrue: [x at: 2] ifFalse: [n]].
    ^base + (15 * (self openDossiers select: [:d | d delegate == aPost role]) size)
      + (20 * ((self postsUnder: aPost role) select: [:p | p isVacant]) size)
  ]
  "--- decisions of steps 2 and 3 (nil: not one of them)"
  applyMore: aDecision sim: aSim [
    | k |
    k := aDecision kind.
    k == #meet ifTrue: [^self meet: (aDecision arg: 1)].
    k == #visit ifTrue: [^self visit: (aDecision arg: 1)].
    k == #audit ifTrue: [^self audit: (aDecision arg: 1)].
    k == #recruit ifTrue: [^self recruit: (aDecision arg: 1) status: (aDecision arg: 2) profile: (aDecision arg: 3)].
    k == #delegate ifTrue: [^self delegate: (aDecision arg: 1) to: (aDecision arg: 2) instruction: (aDecision arg: 3)].
    k == #revoke ifTrue: [^self revoke: (aDecision arg: 1)].
    k == #dismiss ifTrue: [^self dismiss: (aDecision arg: 1)].
    k == #negotiate ifTrue: [^self negotiate: (aDecision arg: 1)].
    k == #zoning ifTrue: [^self zoning: (aDecision arg: 1)].
    k == #socialHousing ifTrue: [^self socialHousing: (aDecision arg: 1)].
    k == #promise ifTrue: [^self promise: (aDecision arg: 1)].
    k == #merge ifTrue: [^self merge: (aDecision arg: 1)].
    k == #bargain ifTrue: [^self bargain: (aDecision arg: 1)].
    k == #respond ifTrue: [^self respond: (aDecision arg: 1) with: (aDecision arg: 2)].
    k == #protect ifTrue: [^self protect: (aDecision arg: 1)].
    k == #pressConference ifTrue: [^self pressConference: (aDecision arg: 1)].
    k == #staffing ifTrue: [^self setStaffing: (aDecision arg: 1)].
    k == #survey ifTrue: [^self survey].
    k == #lobby ifTrue: [^self lobby: (aDecision arg: 1)].
    k == #association ifTrue: [^self association: (aDecision arg: 1)].
    k == #mergerPartner ifTrue: [^self mergerPartner: (aDecision arg: 1)].
    k == #mergerSeats ifTrue: [^self mergerSeats: (aDecision arg: 1)].
    k == #mergerCompetence ifTrue: [^self mergerCompetence: (aDecision arg: 1)].
    k == #mergerTax ifTrue: [^self mergerTax: (aDecision arg: 1)].
    k == #mergerSign ifTrue: [^self mergerSign].
    k == #consult ifTrue: [^self consult: (aDecision arg: 1)].
    k == #director ifTrue: [^self appointDirector: (aDecision arg: 1) as: (aDecision arg: 2)].
    k == #tram ifTrue: [^self tram: (aDecision arg: 1)].
    k == #reconvert ifTrue: [^self reconvert: (aDecision arg: 1)].
    k == #directive ifTrue: [^self setDirective: (aDecision arg: 1) to: (aDecision arg: 2)].
    k == #centreShare ifTrue: [^self setCentreShare: (aDecision arg: 1)].
    k == #rentControl ifTrue: [^self rentControl: (aDecision arg: 1)].
    k == #metroStrategy ifTrue: [^self metroStrategy: (aDecision arg: 1)].
    k == #baronDeal ifTrue: [^self baronDeal: (aDecision arg: 1)].
    k == #crisisCell ifTrue: [^self crisisCell].
    k == #stance ifTrue: [^self setStance: (aDecision arg: 1)].
    k == #refugees ifTrue: [^self acceptRefugees: (aDecision arg: 1)].
    k == #shelters ifTrue: [^self shelters].
    k == #rebuild ifTrue: [^self rebuildAs: (aDecision arg: 1)].
    k == #justice ifTrue: [^self transitionJustice: (aDecision arg: 1)].
    k == #oldDebts ifTrue: [^self oldDebts: (aDecision arg: 1)].
    ^nil
  ]
  "--- hiring: a titular after a competition (always a professional), a contract agent at once and
   15 % dearer, a cabinet collaborator freely, within the legal number, until the end of the term"
  recruit: aRole status: aStatus profile: aProfile [
    | p |
    ((City statuses includes: aStatus) and: [City profiles includes: aProfile]) ifFalse: [^#refused].
    (aStatus == #titular and: [aProfile == #loyal]) ifTrue: [^#refused].
    (aRole == #cabinet) ~= (aStatus == #cabinet) ifTrue: [^#refused].
    aStatus == #cabinet ifTrue: [
      (self cabinetPosts select: [:x | x isVacant not]) size >= (country cabinetFor: self population) ifTrue: [^#refused].
      p := self cabinetPosts detect: [:x | x isVacant] ifNone: [nil].
      p isNil ifTrue: [
        p := CityPost id: self newId role: #cabinet holder: nil salary: 30000.
        p status: #cabinet.
        posts add: p].
      self fill: p status: #cabinet profile: aProfile.
      p until: self term * country termWeeks - 1.
      ^#ok].
    p := self post: aRole.
    (p notNil and: [p isVacant]) ifFalse: [^#refused].
    (scheduled anySatisfy: [:s | (s at: 2) == #hire and: [(s at: 3) == aRole]]) ifTrue: [^#refused].
    aStatus == #contract ifTrue: [self fill: p status: #contract profile: aProfile. ^#ok].
    scheduled add: {week + (options delay: 12). #hire. aRole}.
    self note: #'city.note.competition' args: {#role. CityText at: ('city.role.' , aRole) asSymbol}.
    ^#ok
  ]
  "a professional is competent and neutral; a friend is loyal, less competent, and people talk"
  fill: aPost status: aStatus profile: aProfile [
    | r person |
    r := self random: #characters.
    person := CityNames newPerson: self role: aPost role faction: #staff.
    aProfile == #loyal
      ifTrue: [
        person competence: (r between: 30 and: 60); loyalty: (r between: 50 and: 90); integrity: (r between: 30 and: 80).
        self scandalRisk: self scandalRisk + 40]
      ifFalse: [
        person competence: (aStatus == #contract ifTrue: [r between: 40 and: 70] ifFalse: [r between: 50 and: 85]);
          loyalty: (r between: -30 and: 30); integrity: (r between: 50 and: 95)].
    people add: person.
    aPost holder: person id; status: aStatus; impression: person competence + (r between: -15 and: 15).
    aPost clearTopics.
    aStatus == #contract ifTrue: [aPost salary: aPost salary * 115 // 100].
    self note: (aProfile == #loyal ifTrue: [#'city.note.crony'] ifFalse: [#'city.note.hired'])
      args: {#name. person name. #role. CityText at: ('city.role.' , aPost role) asSymbol}
  ]
  "a contract agent or a collaborator goes at once (the contract costs three months); a titular
   only for a fault the mayor knows of, after a procedure"
  dismiss: aRole [
    | p |
    p := self post: aRole.
    (p isNil or: [p isVacant]) ifTrue: [^#refused].
    p status == #titular ifTrue: [
      (facts anySatisfy: [:f | f role == aRole and: [f isHidden not]]) ifFalse: [
        self note: #'city.note.tenured' args: {#role. CityText at: ('city.role.' , aRole) asSymbol}.
        ^#refused].
      (scheduled anySatisfy: [:s | (s at: 2) == #dismissal and: [(s at: 3) == aRole]]) ifTrue: [^#refused].
      scheduled add: {week + (options delay: 26). #dismissal. aRole}.
      self note: #'city.note.procedure' args: {#role. CityText at: ('city.role.' , aRole) asSymbol}.
      ^#ok].
    p status == #contract ifTrue: [
      budget addCash: (p salary // 4) negated.
      budget addYtd: #expenses amount: p salary // 4].
    self vacate: aRole.
    union mood: union mood - 15.
    ^#ok
  ]
  endDismissal: aRole [ self vacate: aRole. union mood: union mood - 15 ]
  "--- delegation: dossiers of a topic (or #all) handled by a post, with an instruction; it is
   adopted after a few weeks"
  delegate: aTopic to: aRole instruction: anInstruction [
    | p |
    p := self post: aRole.
    ((City topics includes: aTopic) or: [aTopic == #all]) ifFalse: [^#refused].
    ((City instructions includes: anInstruction) and: [p notNil and: [p isVacant not]]) ifFalse: [^#refused].
    scheduled add: {week + (options delay: (union mood < 30 ifTrue: [8] ifFalse: [4])). #delegate. aTopic. aRole. anInstruction}.
    self note: #'city.note.delegation' args: {#role. CityText at: ('city.role.' , aRole) asSymbol.
      #topic. self topicLabel: aTopic. #instruction. CityText at: ('city.instruction.' , anInstruction) asSymbol}.
    ^#ok
  ]
  topicLabel: aTopic [ ^CityText at: ('city.topic.' , aTopic) asSymbol ]
  startDelegation: aTopic to: aRole instruction: anInstruction [
    | p |
    p := self post: aRole.
    (p isNil or: [p isVacant]) ifTrue: [^self].
    p topics at: aTopic put: anInstruction
  ]
  revoke: aRole [
    | p |
    p := self post: aRole.
    p isNil ifTrue: [^#refused].
    p clearTopics.
    scheduled := scheduled reject: [:s | (s at: 2) == #delegate and: [(s at: 4) == aRole]].
    self openDossiers do: [:d | d delegate == aRole ifTrue: [d delegate: nil at: nil]].
    ^#ok
  ]
  delegateIfAsked: aDossier topic: aTopic [
    | p |
    p := posts detect: [:x | x isVacant not and: [(x instructionFor: aTopic) notNil]] ifNone: [nil].
    p isNil ifTrue: [^self].
    aDossier delegate: p role at: week + 1 + ((self loadOf: p) // 50)
  ]
  "a delegate decides by its instruction; an incompetent one may pick anything, a disloyal one
   buries the dossier and lets it expire"
  handleDelegated: aSim [
    | r |
    r := self random: #organization.
    self openDossiers do: [:d |
      (d delegate notNil and: [d handleAt <= week]) ifTrue: [| p who def opt |
        p := self post: d delegate.
        who := (p isNil or: [p isVacant]) ifTrue: [nil] ifFalse: [self person: p holder].
        d delegate: nil at: nil.
        (who notNil and: [who isDisloyal not]) ifTrue: [
          def := aSim catalog at: d event.
          opt := (r chance: (100 - who competence) * 3)
            ifTrue: [r pick: d options]
            ifFalse: [self choose: def for: (p instructionFor: def topic)].
          (self decide: d id option: opt sim: aSim) == #ok ifTrue: [
            self note: #'city.note.delegated' args: {#name. who name. #title. d title. #choice. d labelOf: opt}]]]]
  ]
  choose: aDef for: anInstruction [
    | calm score |
    calm := anInstruction == #calm or: [anInstruction == #election and: [self termYear >= 5]].
    score := [:o | calm ifTrue: [(CityEffects opinionOf: (o at: 2)) * 1000 - (CityEffects costOf: (o at: 2))]
      ifFalse: [(CityEffects costOf: (o at: 2)) negated * 10 + (CityEffects opinionOf: (o at: 2))]].
    ^(aDef options inject: nil into: [:best :o | (best isNil or: [(score value: o) > (score value: best)]) ifTrue: [o] ifFalse: [best]]) first
  ]
  "--- hidden facts"
  hide: anIndicator by: aRole [
    (facts anySatisfy: [:f | f isHidden and: [f indicator == anIndicator and: [f role == aRole]]]) ifTrue: [^self].
    facts add: (CityFact id: self newId kind: #hiddenDrift role: aRole indicator: anIndicator since: week)
  ]
  "what was hidden about an indicator comes out (a visit, an audit, or the drift itself)"
  reveal: anIndicator how: aSymbol [
    facts do: [:f | (f isHidden and: [f indicator == anIndicator]) ifTrue: [self breakOut: f how: aSymbol]]
  ]
  breakOut: aFact how: aSymbol [
    | who topic |
    aFact reveal: week how: aSymbol.
    who := self holderOf: aFact role.
    who isNil ifFalse: [who expose].
    topic := #(#(#roads #transport) #(#pupils #school) #(#cash #taxes) #(#population #living) #(#approval #integrity))
      inject: #living into: [:t :x | x first == aFact indicator ifTrue: [x at: 2] ifFalse: [t]].
    self opinion: topic by: (aSymbol == #breakout ifTrue: [-12] ifFalse: [-4]) for: #all.
    self note: (aSymbol == #breakout ifTrue: [#'city.note.driftOut'] ifFalse: [#'city.note.driftFound'])
      args: {#indicator. CityText at: ('city.indicatorOf.' , aFact indicator) asSymbol. #role. CityText at: ('city.role.' , aFact role) asSymbol.
        #weeks. week - aFact since}.
    "the truth reaches the mayor at once"
    aSymbol == #breakout ifTrue: [
      info expect: (CityReading indicator: aFact indicator source: #press measured: week received: week
        value: (self truthOf: aFact indicator) width: 0 truth: (self truthOf: aFact indicator)).
      info deliverAt: week]
  ]
  "--- the week of the staff"
  staffWeek: aSim [
    | r |
    r := self random: #organization.
    self handleDelegated: aSim.
    facts do: [:f | (f isHidden and: [week - f since >= 26]) ifTrue: [self breakOut: f how: #breakout]].
    posts copy do: [:p |
      (p until notNil and: [p until <= week and: [p isVacant not]]) ifTrue: [self vacate: p role].
      (p status == #contract and: [p isVacant not and: [self isMonthStart and: [r chance: 10]]]) ifTrue: [
        self note: #'city.note.left' args: {#name. (self person: p holder) name}.
        self vacate: p role]].
    self unionWeek: r
  ]
  "the yearly negotiation: a demand in week 40, an answer by week 44, or a strike"
  unionWeek: r [
    | staff |
    union isOnStrike ifTrue: [
      union strike: union strike - 1.
      self opinion: #school by: -3 for: #(#modestFamilies #wealthyFamilies).
      self service: #cleanliness put: (self service: #cleanliness) - 2.
      union isOnStrike ifFalse: [union mood: union mood + 15. self note: #'city.note.strikeOver']].
    self isMonthStart ifTrue: [
      staff := posts reject: [:p | p isVacant or: [p isCabinet]].
      (staff anySatisfy: [:p | (self loadOf: p) > 100])
        ifTrue: [union mood: union mood - 3]
        ifFalse: [union mood < 60 ifTrue: [union mood: union mood + 1]]].
    self weekOfYear = 40 ifTrue: [
      union demand: 100 + (r between: 0 and: 100) + (union mood < 40 ifTrue: [100] ifFalse: [0]).
      self note: #'city.note.unionDemand' args: {#percent. CityFormat percent: union demand}].
    (self weekOfYear = 44 and: [union demand notNil and: [union agreed ~= self year]]) ifTrue: [
      union mood: union mood - 20.
      union demand: nil.
      union mood < 35
        ifTrue: [union strike: 2. self note: #'city.note.strike']
        ifFalse: [self note: #'city.note.unionAngry']]
  ]
  negotiate: bp [
    | d |
    d := union demand.
    (d isNil or: [(bp between: 0 and: 600) not]) ifTrue: [^#refused].
    bp < (d // 2) ifTrue: [union mood: union mood - 5. ^#rejected].
    union mood: union mood + (bp >= d ifTrue: [20] ifFalse: [5]).
    union agreed: self year.
    union demand: nil.
    posts do: [:p | p salary: p salary * (10000 + bp) // 10000].
    self note: #'city.note.agreement' args: {#percent. CityFormat percent: bp}.
    ^#ok
  ]
]

"requires: Array City CityEffects CityFormat CityNames CityObject CityPost CityReading CityText"
