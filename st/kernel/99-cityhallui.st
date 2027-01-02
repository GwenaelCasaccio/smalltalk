"City Hall (epic #734), step 1: console screens and the desktop application.
 - CityScreens: the mayor's desk, the signature book, the budget and the council, rendered as
   lines of text (CityLine: text and an optional action), the same at the terminal and in the
   native GUI; a screen's checksum is the SHA-256 of its text.
 - CityHallTool: an Application, the list of screens on the left and the lines of the chosen
   screen on the right. Enter on a line acts: a dossier (choose an option by its letter), a tax
   rate or a spending line (new value). Ctrl-N plays a week, Ctrl-M four weeks.
 - Player-facing texts: keys of the I18n catalog registered here (French first, English)."

"a line of a screen: text, and what Enter does on it ({#dossier id}, {#rate tax}, {#spending line})"
Object subclass: CityLine [
  | text action |
  CityLine class >> text: aString [ ^self new setText: aString action: nil ]
  CityLine class >> text: aString action: anArray [ ^self new setText: aString action: anArray ]
  setText: aString action: anArray [ text := aString. action := anArray ]
  text [ ^text ]
  action [ ^action ]
  displayString [ ^text ]
  printOn: aStream [ aStream nextPutAll: text ]
]

"formats of numbers for the screens"
Object subclass: CityFormat [
  "123 456 € (a space every three digits)"
  CityFormat class >> money: n [ ^(self grouped: n) , ' €' ]
  CityFormat class >> grouped: n [
    | s r k |
    s := n abs printString.
    r := WriteStream on: String new.
    n < 0 ifTrue: [r nextPut: $-].
    k := s size.
    s doWithIndex: [:ch :i | r nextPut: ch. ((k - i) \\ 3 = 0 and: [i < k]) ifTrue: [r space]].
    ^r contents
  ]
  "22,00 % from 2200 basis points"
  CityFormat class >> percent: bp [ ^(bp // 100) printString , ',' , (bp \\ 100 printPaddedWith: $0 to: 2) , ' %' ]
  "basis points of '22', '22,5' or '22.25' (nil when it is not a percentage)"
  "a rate typed by the player, in basis points: '22', '22,5', '22.25 %'; nil when it is not one"
  CityFormat class >> parsePercent: aString [
    | s whole frac digits seenSep |
    s := aString trimSeparators.
    (s notEmpty and: [s last = $%]) ifTrue: [s := (s copyFrom: 1 to: s size - 1) trimSeparators].
    whole := 0. frac := 0. digits := 0. seenSep := false.
    s do: [:ch |
      (ch = $. or: [ch = $,])
        ifTrue: [(seenSep or: [digits = 0]) ifTrue: [^nil]. seenSep := true. digits := 0]
        ifFalse: [
          ch isDigit ifFalse: [^nil].
          digits := digits + 1.
          seenSep
            ifTrue: [digits > 2 ifTrue: [^nil]. frac := frac + (ch digitValue * (digits = 1 ifTrue: [10] ifFalse: [1]))]
            ifFalse: [digits > 6 ifTrue: [^nil]. whole := whole * 10 + ch digitValue]]].
    digits = 0 ifTrue: [^nil].
    ^whole * 100 + frac
  ]
  CityFormat class >> signed: n [ ^n > 0 ifTrue: ['+' , n printString] ifFalse: [n printString] ]
  CityFormat class >> pad: aString to: n [ | w | w := Utf8 columnsOf: aString. ^w >= n ifTrue: [aString] ifFalse: [aString , (String new: n - w withAll: $ )] ]
  CityFormat class >> padLeft: aString to: n [ | w | w := Utf8 columnsOf: aString. ^w >= n ifTrue: [aString] ifFalse: [(String new: n - w withAll: $ ) , aString] ]
]

Object subclass: CityScreens [
  | city lines layer |
  CityScreens class >> names [ ^#(#desk #book #budget #council #dashboard #org #town #view #map #economy #nation #politics #replay) ]
  CityScreens class >> of: aCity [ ^self new setCity: aCity ]
  CityScreens class >> lines: aScreen of: aCity [ ^(self of: aCity) render: aScreen ]
  "SHA-256 of the text of a screen"
  CityScreens class >> checksum: aScreen of: aCity [ ^Sha256 hexDigestOf: (self text: aScreen of: aCity) ]
  CityScreens class >> text: aScreen of: aCity [
    | s |
    s := WriteStream on: String new.
    (self lines: aScreen of: aCity) do: [:l | s nextPutAll: l text; nl].
    ^s contents
  ]
  setCity: aCity [ city := aCity ]
  "the map's layer (step 8)"
  layer [ ^layer ifNil: [#approval] ]
  layer: aSymbol [ layer := aSymbol ]
  t: aKey [ ^CityText at: aKey ]
  t: aKey with: assocs [ ^CityText at: aKey with: assocs ]
  add: aString [ lines add: (CityLine text: aString) ]
  add: aString action: anArray [ lines add: (CityLine text: aString action: anArray) ]
  render: aScreen [
    lines := OrderedCollection new.
    (CityScreens names includes: aScreen) ifFalse: [^CityError signal: 'city: no screen ' , aScreen printString].
    self perform: (aScreen , 'Screen') asSymbol.
    ^lines asArray
  ]
  monthName [ ^self t: ('city.month.' , city month printString) asSymbol ]
  header [
    self add: (self t: #'city.ui.header' with: {#city -> city name. #month -> self monthName. #year -> city year.
      #week -> city weekOfYear. #term -> city term. #termYear -> city termYear}).
    self add: ''
  ]
  "--- the mayor's desk"
  deskScreen [
    | open next h b |
    self header.
    self add: (self t: #'city.ui.attention' with: {#left -> city attentionLeft. #capacity -> city info capacity}).
    #(#population #pupils #cash #approval) do: [:i | self add: (self perceivedLine: i)].
    "a small town: the manager's last note stands on the desk"
    (city tierObject infoStyle == #notes and: [city info notes notEmpty]) ifTrue: [self add: ''. self noteLines: city info notes last. self add: ''].
    open := city openDossiers.
    next := open inject: nil into: [:m :d | (m isNil or: [d deadline < m]) ifTrue: [d deadline] ifFalse: [m]].
    self add: (open isEmpty
      ifTrue: [self t: #'city.ui.bookEmpty']
      ifFalse: [self t: #'city.ui.book' with: {#count -> open size. #week -> (next \\ 52 + 1)}]).
    b := city budget.
    self add: (b isVoted
      ifTrue: [self t: #'city.ui.budgetVoted' with: {#year -> city year}]
      ifFalse: [self t: #'city.ui.budgetDue' with: {#year -> city year. #week -> city country budgetDeadlineWeek}]).
    self add: (self t: #'city.ui.councilForecast' with: {#yes -> (city forecast: #taxes stake: 0). #seats -> city council members size}).
    city isOver ifTrue: [self outcomeLines].
    h := city currentHint.
    (h notNil and: [city isOver not]) ifTrue: [self add: ''. self add: (self t: #'city.ui.hint' with: {#text -> h text})].
    self add: ''.
    self add: (self t: (city tier == #village ifTrue: [#'city.ui.news'] ifFalse: [#'city.ui.newsTown'])).
    (city chronicle size > 8 ifTrue: [city chronicle copyFrom: city chronicle size - 7 to: city chronicle size] ifFalse: [city chronicle]) reverse do: [:n |
      self add: '  ' , (CityFormat pad: (self t: #'city.ui.weekShort' with: {#week -> (n week \\ 52 + 1)}) to: 9) , n text]
  ]
  "an indicator as the mayor knows it: value, range, source and dates"
  perceivedLine: anIndicator [
    | r |
    r := city info latest: anIndicator.
    r isNil ifTrue: [^(self t: ('city.indicator.' , anIndicator) asSymbol) , ' : ' , (self t: #'city.ui.unknown')].
    ^self t: #'city.ui.perceived' with: {#indicator -> (self t: ('city.indicator.' , anIndicator) asSymbol).
      #value -> (self format: r value of: anIndicator). #range -> (self rangeOf: r).
      #source -> (self t: ('city.source.' , r source) asSymbol). #measured -> (r measured \\ 52 + 1). #received -> (r received \\ 52 + 1)}
  ]
  format: n of: anIndicator [
    anIndicator == #cash ifTrue: [^CityFormat money: n].
    anIndicator == #approval ifTrue: [^CityFormat signed: n].
    ^n printString
  ]
  rangeOf: aReading [
    aReading low = aReading high ifTrue: [^self t: #'city.ui.exact'].
    ^self t: #'city.ui.range' with: {#low -> (self format: aReading low of: aReading indicator). #high -> (self format: aReading high of: aReading indicator)}
  ]
  outcomeLines [
    | e l |
    self add: ''.
    self add: (self t: ('city.ui.outcome.' , city outcome) asSymbol).
    e := city elections isEmpty ifTrue: [nil] ifFalse: [city elections last].
    e isNil ifTrue: [^self].
    self add: (self t: #'city.ui.electionResult' with: {#share -> e share. #seats -> e seats. #opposition -> e opposition. #turnout -> e turnout}).
    l := e legacy.
    self add: (self t: #'city.ui.legacy' with: {#finance -> l finance. #quality -> l quality. #cohesion -> l cohesion.
      #integrity -> l integrity. #equipment -> l equipment}).
    l verdicts do: [:v | self add: '  ' , (self t: ('city.ui.observer.' , v first) asSymbol) , ' : ' , (v at: 2) printString , '/20'].
    self inheritanceLines
  ]
  "what the mayor received and what he leaves: the term is over, the true figures come out as in the
   replay"
  inheritanceLines [
    | a b |
    (city origin isNil or: [city origin inherited isEmpty]) ifTrue: [^self].
    a := city origin inherited. b := CityOrigin stateOf: city.
    self add: (self t: #'city.ui.inherited').
    #(#population #debt #savings #quality) doWithIndex: [:k :i |
      self add: '  ' , (CityFormat pad: (self t: ('city.inherited.' , k) asSymbol) to: 30) , (a at: i) printString , ' → ' , (b at: i) printString]
  ]
  "--- the signature book"
  bookScreen [
    | open |
    self header.
    open := city openDossiers.
    open isEmpty ifTrue: [^self add: (self t: #'city.ui.bookEmpty')].
    open do: [:d | | letters |
      self add: '■ ' , d title action: {#dossier. d id}.
      self add: '  ' , d brief action: {#dossier. d id}.
      letters := 'abcdef'.
      d options doWithIndex: [:o :i |
        self add: '    ' , (String with: (letters at: i)) , ') ' , (d labelOf: o) action: {#dossier. d id}].
      self add: '  ' , (self t: #'city.ui.deadline' with: {#week -> (d deadline \\ 52 + 1). #default -> (d labelOf: d default)}) action: {#dossier. d id}.
      self add: '']
  ]
  "--- the budget"
  budgetScreen [
    | b ys |
    b := city budget.
    self header.
    self add: (self t: #'city.ui.operating').
    city revenueLines do: [:l | self moneyLine: ('city.line.' , l first) amount: (l at: 2)].
    self moneyLine: 'city.line.totalRevenue' amount: city operatingRevenue.
    city expenseLines do: [:l |
      (#(#maintenance #general #subsidies) includes: l first)
        ifTrue: [self moneyLine: ('city.line.' , l first) amount: (l at: 2) action: {#spending. l first}]
        ifFalse: [self moneyLine: ('city.line.' , l first) amount: (l at: 2)]].
    self moneyLine: 'city.line.totalExpenses' amount: city operatingExpenses.
    self moneyLine: 'city.line.gross' amount: city grossSavings.
    self moneyLine: 'city.line.capital' amount: city capitalDue.
    self moneyLine: 'city.line.net' amount: city netSavings.
    self add: (self t: (city keepsGoldenRule ifTrue: [#'city.ui.goldenOk'] ifFalse: [#'city.ui.goldenBroken'])).
    self add: ''.
    self add: (self t: #'city.ui.investment').
    self moneyLine: 'city.line.debt' amount: city debt.
    ys := city debtYears.
    self add: '  ' , (CityFormat pad: (self t: #'city.line.debtYears') to: 38)
      , (ys isNil ifTrue: ['—'] ifFalse: [(ys // 10) printString , ',' , (ys \\ 10) printString]).
    self moneyLine: 'city.line.cash' amount: b cash.
    city projects do: [:p | p isRunning ifTrue: [
      self add: '  ' , (self t: #'city.ui.project' with: {#project -> (self t: ('city.project.' , p key) asSymbol). #left -> p left})]].
    self add: ''.
    self add: (self t: #'city.ui.rates').
    City taxes do: [:tx |
      self add: '  ' , (CityFormat pad: (self t: ('city.line.' , tx) asSymbol) to: 38) , (CityFormat percent: (b rateOf: tx)) action: {#rate. tx}].
    b accounts isEmpty ifFalse: [
      self add: ''.
      self add: (self t: #'city.ui.accounts').
      b accounts do: [:a |
        self add: '  ' , a year printString , '  ' , (self t: #'city.ui.account' with: {#gross -> (CityFormat money: a gross).
          #capital -> (CityFormat money: a capital). #investment -> (CityFormat money: a investment)})]]
  ]
  moneyLine: aKey amount: n [ self moneyLine: aKey amount: n action: nil ]
  moneyLine: aKey amount: n action: anAction [
    self add: '  ' , (CityFormat pad: (self t: aKey asSymbol) to: 38) , (CityFormat padLeft: (CityFormat money: n) to: 14) action: anAction
  ]
  "--- the council"
  councilScreen [
    | yes |
    self header.
    self add: (self t: #'city.ui.councilTitle' with: {#seats -> city council members size}).
    city councillors do: [:p |
      p isNil ifFalse: [
        self add: '  ' , (CityFormat pad: p name to: 22) , (CityFormat pad: (self t: ('city.role.' , p role) asSymbol) to: 14)
          , (CityFormat pad: (self t: (p isMajority ifTrue: [#'city.ui.majority'] ifFalse: [#'city.ui.opposition'])) to: 12)
          , (CityFormat pad: ((city districts detect: [:d | d id = p district] ifNone: [nil]) ifNil: ['?'] ifNotNil: [:d | d name]) to: 12)
          , (CityFormat padLeft: (CityFormat signed: p relation) to: 5) , '  ' , (self t: ('city.topic.' , p topic) asSymbol)]].
    self add: ''.
    yes := city forecast: #taxes stake: city approval // 3.
    self add: (self t: #'city.ui.budgetForecast' with: {#yes -> yes. #no -> (city council members size - yes)}).
    self add: (self t: #'city.ui.sessions')
  ]
  "--- indicators and sources"
  dashboardScreen [
    self header.
    self add: (self t: #'city.ui.indicators').
    CityInfo indicators do: [:i | self add: '  ' , (self perceivedLine: i) action: {#audit. i}].
    self add: ''.
    self add: (self t: #'city.ui.sources').
    city info sources do: [:src | src isExact ifFalse: [| b |
      b := src knownBias.
      self add: '  ' , (CityFormat pad: (self t: ('city.source.' , src key) asSymbol) to: 30)
        , (b isNil
          ifTrue: [self t: #'city.ui.unchecked']
          ifFalse: [b = 0 ifTrue: [self t: #'city.ui.reliable'] ifFalse: [self t: (b > 0 ifTrue: [#'city.ui.optimistic'] ifFalse: [#'city.ui.pessimistic'])
            with: {#gap -> (self format: b abs of: src indicator)}]])]].
    self add: ''.
    city tierObject infoStyle == #notes ifTrue: [^self managerNotes].
    self add: (self t: #'city.ui.hearsay').
    (city info rumours size > 5 ifTrue: [city info rumours copyFrom: city info rumours size - 4 to: city info rumours size] ifFalse: [city info rumours]) reverse do: [:r |
      self add: '  ' , (CityFormat pad: (self t: #'city.ui.weekShort' with: {#week -> (r week \\ 52 + 1)}) to: 9)
        , (self t: #'city.note.hearsay' with: {#topic -> (self t: ('city.topic.' , r topic) asSymbol)})]
  ]
  "--- the manager's notes (small town)"
  managerNotes [
    self add: (self t: #'city.ui.notes').
    city info notes isEmpty ifTrue: [^self add: '  ' , (self t: #'city.ui.noNotes')].
    (city info notes size > 3 ifTrue: [city info notes copyFrom: city info notes size - 2 to: city info notes size] ifFalse: [city info notes]) reverse
      do: [:n | self noteLines: n]
  ]
  "a note: {week. lines}, each line {key. raw arguments}"
  noteLines: aNote [
    (aNote at: 2) do: [:l | | args |
      args := OrderedCollection new.
      1 to: (l at: 2) size by: 2 do: [:i | | k v |
        k := (l at: 2) at: i. v := (l at: 2) at: i + 1.
        k == #month ifTrue: [v := self t: ('city.month.' , v printString) asSymbol].
        k == #indicator ifTrue: [args add: #value -> (self format: (self valueIn: l) of: v). v := self t: ('city.indicator.' , v) asSymbol].
        (k == #value and: [(l at: 1) == #'city.mnote.indicator']) ifFalse: [args add: k -> v]].
      self add: '  ' , (self t: (l at: 1) with: args asArray)]
  ]
  valueIn: aLine [ | a | a := aLine at: 2. ^a at: (a indexOf: #value) + 1 ]
  "--- the town: tier, zoning, social housing, media"
  townScreen [
    | plan |
    self header.
    plan := city townPlan.
    self add: (self t: #'city.ui.tier' with: {#tier -> (self t: ('city.tier.' , city tier) asSymbol). #population -> city population}).
    city tierObject upAt ifNotNil: [:n | self add: '  ' , (self t: #'city.ui.nextTier' with: {#count -> n})].
    self add: ''.
    self add: (self t: #'city.ui.zoning' with: {#state -> (self t: ('city.zoning.' , plan zoning) asSymbol)}) action: #(#zoning).
    self add: (self t: #'city.ui.social' with: {#units -> plan socialUnits. #households -> city households}) action: #(#socialHousing).
    city population >= city country socialHousingFrom
      ifTrue: [self add: '  ' , (self t: #'city.ui.socialMissing' with: {#missing -> city socialMissing.
        #amount -> (CityFormat money: city socialMissing * city country socialPenalty)})]
      ifFalse: [self add: '  ' , (self t: #'city.ui.socialLater' with: {#count -> city country socialHousingFrom})].
    self add: ''.
    city media isEmpty ifTrue: [^self add: (self t: #'city.ui.noMedia')].
    city media do: [:m |
      self add: (self t: #'city.ui.medium' with: {#name -> (self t: ('city.medium.' , m key) asSymbol). #line -> (CityFormat signed: m line)}).
      (m headlines size > 4 ifTrue: [m headlines copyFrom: m headlines size - 3 to: m headlines size] ifFalse: [m headlines]) reverse do: [:h |
        self add: '  ' , (CityFormat pad: (self t: #'city.ui.weekShort' with: {#week -> ((h at: 1) \\ 52 + 1)}) to: 9)
          , (self t: ((h at: 3) == #good ifTrue: [#'city.ui.headlineGood'] ifFalse: [#'city.ui.headlineBad'])
            with: {#topic -> (self t: ('city.topic.' , (h at: 2)) asSymbol)})]]
  ]
  "--- drawings (step 8): the map by layer, the council chamber, the approval readings; in Braille
   cells here, in pixels in the drawing window; after the game, the map and the chart show the truth"
  mapScreen [
    | truth |
    self header.
    truth := city isOver.
    self add: (self t: (truth ifTrue: [#'city.ui.mapTruth'] ifFalse: [#'city.ui.map']) with: {#layer -> (self t: ('city.layer.' , self layer) asSymbol)})
      action: #(#layer).
    ((CityDrawing map: city layer: self layer truth: truth) brailleColumns: 48 rows: 12) do: [:l | self add: l action: #(#drawing)].
    city districts do: [:d | | v |
      v := CityDrawing value: self layer district: d city: city truth: truth.
      self add: '  ' , (self t: #'city.ui.district' with: {#name -> d name. #kind -> (self t: ('city.districtKind.' , d kind) asSymbol).
        #value -> (v first printString , ((v at: 2) ifTrue: [' ?'] ifFalse: ['']))})
        action: {#district. d id}].
    self add: ''.
    self add: (self t: #'city.ui.chamber').
    ((CityDrawing chamber: city) brailleColumns: 32 rows: 5) do: [:l | self add: l].
    self add: ''.
    self add: (self t: #'city.ui.chart').
    ((CityDrawing chart: city indicator: #approval truth: truth) brailleColumns: 48 rows: 5) do: [:l | self add: l].
    "the drawings of the game's mods"
    (city options mods collect: [:t | CityMod fromJson: t]) do: [:m |
      self add: ''.
      self add: (self t: #'city.ui.mods' with: {#names -> m name}).
      m drawings do: [:d | ((CityDrawing sceneOf: d) brailleColumns: 32 rows: 6) do: [:l | self add: l]]]
  ]
  "--- politics: council and prices, campaign, promises, groups, affairs, the climate, opinions"
  "--- the local economy of a mid-size town: rating, jobs, housing, staff, services"
  economyScreen [
    | eco ys |
    self header.
    eco := city economy.
    eco isNil ifTrue: [^self add: (self t: #'city.ui.noEconomy')].
    ys := city debtYears.
    self add: (self t: #'city.ui.rating' with: {#rating -> eco rating. #margin -> (City marginOf: eco rating).
      #years -> (ys isNil ifTrue: ['-'] ifFalse: [(ys // 10) printString , ',' , (ys \\ 10) printString]).
      #alert -> (self t: ('city.alert.' , city financeAlert) asSymbol)}).
    self add: (self t: #'city.ui.jobs' with: {#jobs -> (eco jobs + city resourceJobs). #unemployment -> city unemployment}).
    self add: ''.
    eco sectors do: [:s |
      self add: '  ' , (CityFormat pad: (self t: ('city.sector.' , s key) asSymbol) to: 26)
        , (self t: #'city.ui.sector' with: {#health -> s health. #jobs -> s jobs})].
    self add: ''.
    self add: (self t: #'city.ui.housing' with: {#index -> eco priceIndex. #homes -> eco homes}).
    eco housing do: [:h |
      self add: '  ' , (CityFormat pad: ((city districts detect: [:d | d id = h district] ifNone: [nil]) ifNil: ['?'] ifNotNil: [:d | d name]) to: 18)
        , (self t: #'city.ui.housingLine' with: {#homes -> h stock. #price -> h price. #vacancy -> (h vacancy // 10)})].
    self add: ''.
    self add: (self t: #'city.ui.staff' with: {#agents -> eco agents. #staffing -> eco staffing. #absence -> (eco absenteeism // 10)})
      action: #(#staffing).
    eco utilities do: [:u |
      self add: '  ' , (self t: #'city.ui.utility' with: {#name -> (self t: ('city.utility.' , u key) asSymbol).
        #mode -> (self t: ('city.mode.' , u mode) asSymbol). #quality -> u perceived})].
    self add: (self t: #'city.ui.nextAudit' with: {#year -> (city startYear + (eco auditNext // 52))}).
    self largeSection.
    city hasMetro ifTrue: [self metroSection]
  ]
  "the metropolis: the council of the member towns, policy, directives, agencies, the crisis"
  metroSection [
    | m yn big |
    m := city metro.
    yn := [:b | self t: (b ifTrue: [#'city.ui.yes'] ifFalse: [#'city.ui.no'])].
    self add: ''.
    self add: (self t: #'city.ui.metro' with: {#support -> m supportPct. #seats -> m seats.
      #paralysed -> (m paralysed ifTrue: [self t: #'city.ui.paralysed'] ifFalse: [''])}).
    self add: (self t: #'city.ui.metroPolicy' with: {#share -> m centreShare. #rent -> (yn value: m rentControl).
      #strategy -> (self t: ('city.metroStrategy.' , m strategy) asSymbol)}) action: #(#centreShare).
    self add: (self t: #'city.ui.members' with: {#count -> m members size}).
    big := (m members asSortedCollection: [:a :b | a population > b population or: [a population = b population and: [a id < b id]]]) asArray.
    (big copyFrom: 1 to: (8 min: big size)) do: [:x |
      self add: '  ' , (self t: #'city.ui.member' with: {#name -> x name. #population -> x population. #seats -> x seats.
        #relation -> x relation. #baron -> (x isBaron ifTrue: [self t: #'city.ui.baron'] ifFalse: [''])}) action: {#baronDeal. x id}].
    self add: (self t: #'city.ui.directives' with: {#auto -> m filesAuto. #seen -> m filesSeen}).
    m directives do: [:d |
      self add: '  ' , (self t: #'city.ui.directive' with: {#topic -> (self t: ('city.topic.' , d first) asSymbol).
        #instruction -> (self t: ('city.directiveOf.' , (d at: 2)) asSymbol)}) action: {#directive. d first}].
    self add: (self t: #'city.ui.agencies' with: {#list -> (m agencies inject: '' into: [:s :a |
      (s isEmpty ifTrue: [''] ifFalse: [s , ', ']) , (self t: ('city.agency.' , a first) asSymbol) , ' ' , (a at: 2) printString])}).
    m crisis isNil ifFalse: [
      self add: (self t: #'city.ui.crisis' with: {#crisis -> (self t: ('city.crisis.' , m crisis) asSymbol). #severity -> m crisisSeverity.
        #cell -> (yn value: m cell)}) action: #(#crisisCell)]
  ]
  "the large city: satellites, neighbourhood councils, the tram"
  largeSection [
    | eco t yn |
    eco := city economy.
    yn := [:b | self t: (b ifTrue: [#'city.ui.yes'] ifFalse: [#'city.ui.no'])].
    eco satellites isEmpty ifFalse: [
      self add: ''.
      self add: (self t: #'city.ui.satellites' with: {#debt -> (CityFormat money: city consolidatedDebt)}).
      eco satellites do: [:s |
        self add: '  ' , (self t: #'city.ui.satellite' with: {#name -> (self t: ('city.sat.' , s key) asSymbol).
          #director -> (self t: ('city.director.' , s director) asSymbol). #reported -> s reported.
          #subsidy -> (CityFormat money: s subsidy). #debt -> (CityFormat money: s debt)}) action: {#director. s key}]].
    eco councils isEmpty ifFalse: [
      self add: (self t: #'city.ui.councils' with: {#mood -> city councilMood}).
      city districts doWithIndex: [:d :i |
        self add: '  ' , (self t: #'city.ui.councilLine' with: {#name -> d name. #mood -> (eco councils at: i)}) action: {#consult. d id}]].
    t := eco tram.
    t isNil ifTrue: [^self].
    self add: (self t: #'city.ui.tram' with: {#phase -> (self t: ('city.phaseOf.' , t phase) asSymbol). #state -> (self t: ('city.tramState.' , t state) asSymbol).
      #spent -> (CityFormat money: t spent). #budget -> (CityFormat money: t budget). #delay -> t delay.
      #consulted -> (yn value: t consulted). #contingency -> (yn value: t contingency)}) action: #(#tram)
  ]
  "dark times (option darkTimes): the regime, your stance, the war"
  darkSection [
    | g c yn |
    g := city regime.
    c := city conflict.
    yn := [:b | self t: (b ifTrue: [#'city.ui.yes'] ifFalse: [#'city.ui.no'])].
    self add: ''.
    self add: (self t: #'city.ui.regime' with: {#state -> (self t: ('city.regime.' , g state) asSymbol).
      #stance -> (self t: ('city.stance.' , g stance) asSymbol). #postponed -> (g postponed ifTrue: [self t: #'city.ui.postponed'] ifFalse: [''])})
      action: #(#stance).
    self add: (self t: #'city.ui.conflict' with: {#phase -> (self t: ('city.warPhase.' , c phase) asSymbol). #mobilised -> c mobilised.
      #refugees -> c refugees. #shelters -> (yn value: c shelters)})
  ]
  "the world: prices, climate, the town's resources, reconversion"
  worldSection [
    | w |
    w := city world.
    self add: ''.
    self add: (self t: #'city.ui.world' with: {#climate -> w climate. #sanctions -> (self t: (city week < w sanctionsUntil ifTrue: [#'city.ui.yes'] ifFalse: [#'city.ui.no']))}).
    self add: (self t: #'city.ui.prices' with: {#list -> (w commodities inject: '' into: [:s :c |
      (s isEmpty ifTrue: [''] ifFalse: [s , ', ']) , (self t: ('city.commodity.' , c key) asSymbol) , ' ' , c price printString])}).
    w resources do: [:r | | e |
      self add: '  ' , (self t: #'city.ui.resource' with: {#name -> (self t: ('city.resource.' , r key) asSymbol).
        #state -> (self t: ('city.resourceState.' , r state) asSymbol). #jobs -> r jobs. #price -> (w price: r commodity)}).
      e := city depletionEstimate: r.
      (e notNil and: [r isActive]) ifTrue: [self add: '  ' , (self t: #'city.ui.reserve' with: {#low -> e first. #high -> (e at: 2)})]].
    w resources isEmpty ifTrue: [^self].
    w reconversion isNil
      ifTrue: [self add: (self t: #'city.ui.noReconversion') action: #(#reconvert)]
      ifFalse: [self add: (self t: #'city.ui.reconversion' with: {#strategy -> (self t: ('city.strategy.' , w reconversion) asSymbol)})]
  ]
  "--- the country and the world: government, cycle, rates, laws, the forced grouping"
  nationScreen [
    | n m pct |
    self header.
    n := city nation.
    n isNil ifTrue: [^self].
    pct := [:bp | CityFormat percent: bp].
    self add: (self t: #'city.ui.government' with: {#party -> (self t: ('city.party.' , n government) asSymbol).
      #aligned -> (self t: (n isAligned ifTrue: [#'city.ui.aligned'] ifFalse: [#'city.ui.notAligned'])). #opinion -> (CityFormat signed: n opinion)}).
    self add: (self t: #'city.ui.nationalElection' with: {#year -> (city startYear + (n election // 52))}).
    n minister ifTrue: [self add: (self t: #'city.ui.minister')].
    self add: ''.
    self add: (self t: #'city.ui.cycle' with: {#phase -> (self t: ('city.phase.' , n phase) asSymbol). #growth -> (pct value: n growth * 10).
      #inflation -> (pct value: n inflation). #unemployment -> n unemployment}).
    self add: (self t: #'city.ui.nationRates' with: {#policy -> (pct value: n policyRate). #loans -> (pct value: city country loanRateBp). #energy -> n energy}).
    self add: (self t: #'city.ui.countryVersion' with: {#version -> city country version}).
    self add: (self t: #'city.ui.association' with: {#state -> (self t: (n association ifTrue: [#'city.ui.member'] ifFalse: [#'city.ui.notMember']))})
      action: #(#association).
    self add: ''.
    self add: (self t: #'city.ui.laws').
    n laws isEmpty ifTrue: [self add: '  ' , (self t: #'city.ui.noLaw')].
    n laws do: [:l |
      self add: '  ' , (self t: #'city.ui.law' with: {#law -> (self t: ('city.law.' , l key) asSymbol). #stage -> (self t: ('city.lawStage.' , l stage) asSymbol).
        #lobbying -> l lobbying}) action: (l canBeLobbied ifTrue: [{#lobby. l key}] ifFalse: [nil])].
    city world isNil ifFalse: [self worldSection].
    (n regime notNil and: [city darkTimes]) ifTrue: [self darkSection].
    m := n merger.
    m isNil ifTrue: [^self].
    self add: ''.
    self add: (self t: #'city.ui.merger' with: {#state -> (self t: ('city.mergerState.' , m state) asSymbol). #minimum -> m minimum.
      #deadline -> (m deadline \\ 52 + 1). #year -> (city startYear + (m deadline // 52))}).
    self add: '  ' , (self t: #'city.ui.mergerDeal' with: {#population -> (m populationWith: city population). #seats -> (m seatsPm // 10).
      #tax -> (pct value: m taxBp)}) action: #(#mergerSeats).
    self add: '  ' , (self t: #'city.ui.mergerCompetences' with: {#list -> (m competences inject: '' into: [:s :c |
      s isEmpty ifTrue: [self t: ('city.competence.' , c) asSymbol] ifFalse: [s , ', ' , (self t: ('city.competence.' , c) asSymbol)]])}) action: #(#mergerCompetence).
    m neighbours do: [:x |
      self add: '    ' , (self t: ((m partners includes: x id) ifTrue: [#'city.ui.partnerIn'] ifFalse: [#'city.ui.partnerOut'])
        with: {#name -> x name. #population -> x population. #acceptance -> (CityFormat signed: (m acceptanceOf: x city: city population))})
        action: {#mergerPartner. x id}]
  ]
  politicsScreen [
    | camp |
    self header.
    self add: (self t: #'city.ui.councilForecast' with: {#yes -> (city forecast: #taxes stake: 0). #seats -> city council members size}).
    city councillors do: [:p | (p notNil and: [p role ~~ #mayor]) ifTrue: [
      self add: '  ' , (self t: #'city.ui.priceLine' with: {#name -> p name.
        #side -> (self t: (p isMajority ifTrue: [#'city.ui.majority'] ifFalse: [#'city.ui.opposition'])).
        #relation -> (CityFormat signed: p relation).
        #price -> (self t: ((city bargained includes: p id) ifTrue: [#'city.price.paid'] ifFalse: [('city.price.' , (city priceOf: p)) asSymbol]))})
        action: {#bargain. p id}]].
    city coalition ifNotNil: [:c | self add: '  ' , (self t: #'city.ui.coalition' with: {#topic -> (self t: ('city.topic.' , (c at: 1)) asSymbol)})].
    self add: ''.
    camp := city campaign.
    camp isNil
      ifTrue: [self add: (self t: (city usesListVote ifTrue: [#'city.ui.noCampaign'] ifFalse: [#'city.ui.panachage']))]
      ifFalse: [
        self add: (self t: #'city.ui.campaign' with: {#week -> (camp opened \\ 52 + 1)}) action: #(#promise).
        camp lists do: [:l |
          self add: '  ' , (self t: #'city.ui.list' with: {#list -> (self t: ('city.list.' , l key) asSymbol).
            #leader -> ((city person: l leader) ifNil: ['?'] ifNotNil: [:p | p name]). #topic -> (self t: ('city.topic.' , l topic) asSymbol).
            #share -> (camp round = 0 ifTrue: ['—'] ifFalse: [(camp share1Of: l) printString , ' %']).
            #merged -> (l isMerged ifTrue: [self t: #'city.ui.mergedMark'] ifFalse: [''])}) action: {#merge. l id}]].
    city promises isEmpty ifFalse: [
      self add: (self t: #'city.ui.promises').
      city promises do: [:pr | self add: '  ' , (self t: #'city.ui.promise' with: {#topic -> (self t: ('city.topic.' , pr topic) asSymbol).
        #state -> (self t: ('city.promiseState.' , pr state) asSymbol). #year -> (city startYear + (pr deadline // 52))})]].
    self add: ''.
    self add: (self t: #'city.ui.groups').
    city groups do: [:g | self add: '  ' , (CityFormat pad: (self t: ('city.role.' , g key) asSymbol) to: 34)
      , (self t: #'city.ui.groupLine' with: {#relation -> (CityFormat signed: g relation). #power -> (g powerIn: city). #memory -> g memory})].
    self add: ''.
    self add: (self t: #'city.ui.climate' with: {#climate -> (self t: ('city.climate.' , city climate) asSymbol)}).
    (city affairs anySatisfy: [:a | a isKnown]) ifTrue: [self add: (self t: #'city.ui.affairs')].
    (city affairs select: [:a | a isKnown]) do: [:a |
      self add: '  ' , (self t: #'city.ui.affair' with: {#kind -> (self t: ('city.affair.' , a kind) asSymbol). #who -> (city targetName: a).
        #stage -> (self t: (a isOpen ifTrue: [('city.stage.' , a stage) asSymbol] ifFalse: [('city.verdict.' , a outcome) asSymbol]))})
        action: {#respond. a id}].
    self add: ''.
    self add: (self t: #'city.ui.matrix').
    self add: '  ' , (CityFormat pad: '' to: 22) , (City topics inject: '' into: [:acc :t | acc , (CityFormat pad: (self t: ('city.topicShort.' , t) asSymbol) to: 6)]).
    City segments do: [:g |
      self add: '  ' , (CityFormat pad: (self t: ('city.segment.' , g) asSymbol) to: 22)
        , (City topics inject: '' into: [:acc :t | acc , (CityFormat pad: (CityFormat signed: (city opinionOf: g on: t)) to: 6)])]
  ]
  "--- the org chart"
  orgScreen [
    self header.
    self add: (self t: #'city.ui.mayorLine' with: {#name -> (city mayor ifNil: ['?'] ifNotNil: [:p | p name])}).
    self postsUnder: #mayor indent: 1.
    self add: ''.
    self add: (self t: #'city.ui.union' with: {#count -> (city posts reject: [:p | p isVacant or: [p isCabinet]]) size.
      #mood -> (self t: (city union mood >= 60 ifTrue: [#'city.ui.moodCalm'] ifFalse: [city union mood >= 35 ifTrue: [#'city.ui.moodTense'] ifFalse: [#'city.ui.moodAngry']]))}).
    city union demand isNil ifFalse: [self add: '  ' , (self t: #'city.ui.demand' with: {#percent -> (CityFormat percent: city union demand)}) action: #(#negotiate)].
    city union isOnStrike ifTrue: [self add: '  ' , (self t: #'city.ui.onStrike')].
    self add: ''.
    self add: (self t: #'city.ui.cabinetRule' with: {#count -> (city country cabinetFor: city population)}) action: #(#cabinet)
  ]
  postsUnder: aRole indent: n [
    (city postsUnder: aRole) do: [:p | | who line |
      who := p isVacant ifTrue: [nil] ifFalse: [city person: p holder].
      line := (String new: n * 2 withAll: $ ) , (self t: ('city.role.' , p role) asSymbol) , ' : '.
      who isNil
        ifTrue: [line := line , (self t: #'city.ui.vacant')]
        ifFalse: [
          line := line , who name , ' — ' , (self t: ('city.status.' , p status) asSymbol)
            , ' — ' , (self t: #'city.ui.load' with: {#load -> (city loadOf: p)})
            , ' — ' , (self t: #'city.ui.competence' with: {#word -> (self t: (p impression >= 70 ifTrue: [#'city.ui.strong'] ifFalse: [p impression >= 45 ifTrue: [#'city.ui.average'] ifFalse: [#'city.ui.weak']]))}).
          who isExposed ifTrue: [line := line , ' — ' , (self t: #'city.ui.exposed')].
          p topics isEmpty ifFalse: [
            line := line , ' — ' , (self t: #'city.ui.delegates' with: {#list -> ((p topics keys asSortedCollection: [:a :b | a <= b]) asArray
              inject: '' into: [:acc :k | (acc isEmpty ifTrue: [''] ifFalse: [acc , ', ']) , (city topicLabel: k) , ' (' , (self t: ('city.instruction.' , (p topics at: k)) asSymbol) , ')'])})]].
      self add: line action: {#post. p role}.
      self postsUnder: p role indent: n + 1]
  ]
  "--- after the game: what was seen and what was true"
  replayScreen [
    | gaps |
    self header.
    city isOver ifFalse: [^self add: (self t: #'city.ui.replayLater')].
    self add: (self t: #'city.ui.replayTitle').
    (CityReplay of: city) summary do: [:x |
      self add: '  ' , (self t: #'city.ui.replaySummary' with: {#indicator -> (self t: ('city.indicator.' , x first) asSymbol).
        #count -> (x at: 2). #gaps -> (x at: 3)})].
    self add: ''.
    gaps := (CityReplay of: city) gaps.
    (gaps size > 30 ifTrue: [gaps copyFrom: gaps size - 29 to: gaps size] ifFalse: [gaps]) do: [:r |
      self add: '  ' , (self t: #'city.ui.gap' with: {#year -> (city startYear + (r measured // 52)). #week -> (r measured \\ 52 + 1).
        #indicator -> (self t: ('city.indicator.' , r indicator) asSymbol). #value -> (self format: r value of: r indicator).
        #source -> (self t: ('city.source.' , r source) asSymbol). #truth -> (self format: r truth of: r indicator)})].
    (CityReplay of: city) falseRumours do: [:r |
      self add: '  ' , (self t: #'city.ui.falseRumour' with: {#year -> (city startYear + (r week // 52)). #week -> (r week \\ 52 + 1).
        #topic -> (self t: ('city.topic.' , r topic) asSymbol)})].
    (city affairs select: [:a | a isHidden]) do: [:a |
      self add: '  ' , (self t: #'city.ui.hiddenAffair' with: {#kind -> (self t: ('city.affair.' , a kind) asSymbol). #since -> (a since \\ 52 + 1).
        #who -> (city targetName: a)})].
    city facts do: [:f |
      self add: '  ' , (self t: #'city.ui.fact' with: {#role -> (self t: ('city.role.' , f role) asSymbol).
        #indicator -> (self t: ('city.indicatorOf.' , f indicator) asSymbol). #since -> (f since \\ 52 + 1).
        #how -> (self t: (f isHidden ifTrue: [#'city.ui.neverKnown'] ifFalse: [('city.how.' , f how) asSymbol]))})]
  ]
]

Application subclass: CityHallTool [
  | sim screens view status screen layer |
  CityHallTool class >> appName [ ^'Hôtel de Ville' ]
  CityHallTool class >> appInitial [ ^$H ]
  CityHallTool class >> appDescription [ ^'gestion politique d''une commune : budget, conseil, dossiers, élections' ]
  CityHallTool class >> appCategory [ ^'Jeux' ]
  CityHallTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:name :label :cat :blk | (a name: name label: label do: blk) category: cat; yourself].
    act value: #nextWeek value: 'Semaine suivante' value: 'Partie' value: [:t | t play: 1].
    act value: #nextMonth value: 'Quatre semaines' value: 'Partie' value: [:t | t play: 4].
    act value: #newGame value: 'Nouvelle partie' value: 'Partie' value: [:t | t newGame: t class defaultSeed].
    act value: #saveGame value: 'Enregistrer…' value: 'Partie' value: [:t | t askSave].
    act value: #loadGame value: 'Ouvrir…' value: 'Partie' value: [:t | t askLoad].
    act value: #newTown value: 'Bourg : nouvelle partie' value: 'Partie' value: [:t | t newGame: t class defaultSeed scenario: #commuterTown].
    act value: #submitBudget value: 'Voter le budget' value: 'Mairie' value: [:t | t submit: #submitBudget args: #()].
    act value: #borrow value: 'Emprunter…' value: 'Mairie' value: [:t | t askBorrow].
    act value: #hire value: 'Recruter…' value: 'Mairie' value: [:t | t askHire].
    act value: #delegate value: 'Déléguer…' value: 'Mairie' value: [:t | t askDelegate].
    act value: #dismiss value: 'Licencier…' value: 'Mairie' value: [:t | t askDismiss].
    act value: #negotiate value: 'Négocier avec le syndicat…' value: 'Mairie' value: [:t | t askNegotiate].
    act value: #zoning value: 'Plan d''urbanisme…' value: 'Mairie' value: [:t | t askZoning].
    act value: #socialHousing value: 'Commander des logements sociaux…' value: 'Mairie' value: [:t | t askSocialHousing].
    act value: #staffing value: 'Fixer les effectifs…' value: 'Mairie' value: [:t | t askStaffing].
    act value: #newMid value: 'Ville moyenne : nouvelle partie' value: 'Partie' value: [:t | t newGame: t class defaultSeed scenario: #midTown].
    act value: #survey value: 'Sondage (15 k€)' value: 'Terrain' value: [:t | t submit: #survey args: #()].
    act value: #newLarge value: 'Grande ville : nouvelle partie' value: 'Partie' value: [:t | t newGame: t class defaultSeed scenario: #industrialCity].
    act value: #newMine value: 'Mine : nouvelle partie' value: 'Partie' value: [:t | t newGame: t class defaultSeed scenario: #mineTown].
    act value: #tram value: 'Tramway…' value: 'Mairie' value: [:t | t askTram].
    act value: #consult value: 'Quartiers : consulter un conseil…' value: 'Mairie' value: [:t | t askConsult].
    act value: #director value: 'Satellites : nommer un directeur…' value: 'Mairie' value: [:t | t askDirector].
    act value: #reconvert value: 'Reconversion…' value: 'Pays' value: [:t | t askReconvert].
    act value: #newMetro value: 'Présidence de métropole : nouvelle partie' value: 'Partie' value: [:t | t newGame: t class defaultSeed scenario: #baronsMetropolis].
    act value: #directive value: 'Métropole : directives…' value: 'Mairie' value: [:t | t askDirective].
    act value: #centreShare value: 'Investissements : part de la ville-centre…' value: 'Mairie' value: [:t | t askCentreShare].
    act value: #rentControl value: 'Urbanisme : encadrer les loyers (ou non)' value: 'Mairie' value: [:t | t submit: #rentControl args: {(t city metro notNil and: [t city metro rentControl]) ifTrue: [#off] ifFalse: [#on]}].
    act value: #metroStrategy value: 'Attractivité ou quartiers…' value: 'Mairie' value: [:t | t askMetroStrategy].
    act value: #baronDeal value: 'Barons : accord avec un maire…' value: 'Mairie' value: [:t | t askBaron].
    act value: #crisisCell value: 'Gérer la crise (cellule de crise)' value: 'Mairie' value: [:t | t submit: #crisisCell args: #()].
    act value: #openMap value: 'Plan de la ville (dessin)' value: 'Outils' value: [:t | t openMap].
    self definePictures: act.
    act value: #exportBudget value: 'Budget dans le tableur' value: 'Outils' value: [:t | t exportBudget].
    act value: #exportProgramme value: 'Cahier du programme (plan)' value: 'Outils' value: [:t | t exportProgramme].
    act value: #exportAgenda value: 'Agenda (iCalendar)…' value: 'Outils' value: [:t | t askAgenda].
    act value: #exportSvg value: 'Exporter le plan en SVG…' value: 'Outils' value: [:t | t askSvg].
    act value: #askAdviser value: 'Demander au directeur de cabinet…' value: 'Outils' value: [:t | t askAdviser].
    act value: #toggleLlm value: 'Modèle de langue des conseillers (activer ou non)' value: 'Outils' value: [:t | t toggleLlm].
    act value: #installMod value: 'Installer une extension (nouvelle partie)…' value: 'Outils' value: [:t | t askMod].
    act value: #newHomeFront value: 'Arrière : nouvelle partie (guerre, option explicite)…' value: 'Partie' value: [:t | t askHomeFront].
    act value: #stance value: 'Opposition, exil ou collaboration : votre position…' value: 'Pays' value: [:t | t askStance].
    act value: #refugees value: 'Guerre : accueillir des réfugiés…' value: 'Pays' value: [:t | t askRefugees].
    act value: #shelters value: 'Entretenir les abris (300 k€ par an)' value: 'Pays' value: [:t | t submit: #shelters args: #()].
    act value: #justice value: 'Justice transitionnelle : épuration ou amnistie…' value: 'Pays' value: [:t | t askJustice].
    act value: #oldDebts value: 'Dettes de l''ancien régime…' value: 'Pays' value: [:t | t askDebts].
    act value: #rebuild value: 'Manière de reconstruire…' value: 'Pays' value: [:t | t askRebuild].
    act value: #lobby value: 'Faire pression sur une loi…' value: 'Pays' value: [:t | t askLobby].
    act value: #association value: 'Association des maires' value: 'Pays' value: [:t | t act: (CityLine text: '' action: #(#association))].
    act value: #mergerPartner value: 'Intercommunalité : partenaires…' value: 'Pays' value: [:t | t askPartner].
    act value: #mergerSeats value: 'Sièges proposés…' value: 'Pays' value: [:t | t askMergerSeats].
    act value: #mergerCompetence value: 'Compétences transférées…' value: 'Pays' value: [:t | t askMergerCompetence].
    act value: #mergerTax value: 'Taux harmonisé…' value: 'Pays' value: [:t | t askMergerTax].
    act value: #mergerSign value: 'Proposer l''accord' value: 'Pays' value: [:t | t submit: #mergerSign args: #()].
    act value: #promise value: 'Promettre…' value: 'Politique' value: [:t | t askPromise].
    act value: #merge value: 'Fusionner avec une liste…' value: 'Politique' value: [:t | t askMerge].
    act value: #bargain value: 'Négocier avec un élu…' value: 'Politique' value: [:t | t askBargain].
    act value: #respond value: 'Répondre à une affaire…' value: 'Politique' value: [:t | t askRespond].
    act value: #pressConference value: 'Conférence de presse…' value: 'Politique' value: [:t | t askPress].
    act value: #protect value: 'Mettre sous protection…' value: 'Politique' value: [:t | t askProtect].
    act value: #meet value: 'Rencontrer un groupe…' value: 'Terrain' value: [:t | t askMeet].
    act value: #visit value: 'Visiter un hameau…' value: 'Terrain' value: [:t | t askVisit].
    act value: #audit value: 'Commander un audit…' value: 'Terrain' value: [:t | t askAudit]
  ]
  "the generated pictures and towns (step 15); apart: a method has a bounded number of literals"
  CityHallTool class >> definePictures: act [
    act value: #openIso value: 'Vue du ciel (dessin)' value: 'Outils' value: [:t | t openPicture: #iso].
    act value: #openSkyline value: 'Silhouette de la ville (dessin)' value: 'Outils' value: [:t | t openPicture: #skyline].
    act value: #openArms value: 'Héraldique : le blason (dessin)' value: 'Outils' value: [:t | t openPicture: #arms].
    act value: #openFrontPage value: 'Une du journal (dessin)' value: 'Outils' value: [:t | t openPicture: #frontPage].
    act value: #openPoster value: 'Grande affiche de campagne (dessin)' value: 'Outils' value: [:t | t openPicture: #poster].
    act value: #openLeaflet value: 'Tract de campagne (dessin)' value: 'Outils' value: [:t | t openPicture: #leaflet].
    act value: #newSandbox value: 'Créer une ville (bac à sable)…' value: 'Partie' value: [:t | t askSandbox].
    act value: #newAfterScandal value: 'Lendemain du scandale : nouvelle partie' value: 'Partie' value: [:t | t newGame: t class defaultSeed scenario: #afterScandal]
  ]
  CityHallTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-N' to: #nextWeek.
    k bind: 'Ctrl-M' to: #nextMonth.
    k bind: 'Ctrl-S' to: #saveGame
  ]
  CityHallTool class >> defaultSeed [ ^Delay millisecondClock \\ 1000000 + 1 ]
  start [ self openOn: (CitySim scenario: #dyingVillage seed: self class defaultSeed) ]
  openOn: aSim [
    | h v |
    screens := ListView new.
    screens displayBlock: [:s | CityText at: ('city.screen.' , s) asSymbol].
    screens items: CityScreens names.
    screens onSelect: [:s | self show: s].
    view := ListView new.
    view onOpen: [:line | self act: line].
    status := StatusBar new.
    h := Horizontal new.
    h add: screens size: (Constraint fixed: 18).
    h add: view size: (Constraint fr: 1).
    v := Vertical new.
    v add: h size: (Constraint fr: 1).
    v add: status size: (Constraint fixed: 1).
    self open: v title: (I18n ui: self class appName).
    self setSim: aSim.
    ^self
  ]
  sim [ ^sim ]
  city [ ^sim city ]
  view [ ^view ]
  screen [ ^screen ]
  setSim: aSim [
    sim := aSim.
    screens selectSilently: 1.
    self show: #desk
  ]
  show: aScreen [
    screen := aScreen.
    view items: ((CityScreens of: self city) layer: self layer; render: aScreen).
    view selection = 0 ifTrue: [view selectSilently: 1].
    status left: (CityText at: #'city.ui.status' with: {#city -> self city name. #week -> self city weekOfYear. #year -> self city year})
  ]
  refresh [ self show: screen ]
  "--- drawings and exports (step 8)"
  layer [ ^layer ifNil: [#approval] ]
  nextLayer [
    | ls |
    ls := CityDrawing layersOf: self city.
    layer := ls at: (ls indexOf: self layer) \\ ls size + 1.
    self refresh
  ]
  mapScene [ ^CityDrawing map: self city layer: self layer truth: self city isOver ]
  "the drawing in pixels (native), in Braille at the terminal"
  openMap [ self open: (VecView on: self mapScene) title: self city name ]
  showDistrict: anId [
    | d h |
    d := self city districts detect: [:x | x id = anId] ifNone: [^self].
    h := self city economy isNil ifTrue: [nil] ifFalse: [self city economy housing detect: [:x | x district = anId] ifNone: [nil]].
    status left: d name , (h isNil ifTrue: [''] ifFalse: [' — ' , (CityText at: #'city.ui.districtHousing' with: {#homes -> h stock. #price -> h price. #vacancy -> h vacancy})])
  ]
  "--- the adviser (step 11): scripted lines; the language model only when enabled"
  settings [ ^CityHallSettings load ]
  toggleLlm [
    | s |
    s := self settings.
    s llm: s llm not.
    s save.
    status left: (CityText at: (s llm ifTrue: [#'city.ui.llmOn'] ifFalse: [#'city.ui.llmOff']))
  ]
  askAdviser [
    desktop prompt: (CityText at: #'city.ui.askAdviser') initial: '' then: [:q | | d a asked |
      d := CityAdviserDialogue on: self city mods: sim mods settings: self settings.
      d usesModel
        ifTrue: [
          "the command may take long: the tool stays usable meanwhile"
          status left: (CityText at: #'city.ui.adviserAsked').
          asked := sim.
          [a := d ask: q. self post: [self adviserSaid: a to: q in: asked]] fork]
        ifFalse: [self adviserSaid: (d ask: q) to: q in: sim]]
  ]
  "a model's answer goes into the journal of the game it was asked in, a scripted line does not"
  adviserSaid: answer to: aQuestion in: aSim [
    aSim == sim ifFalse: [^self].
    (answer at: 2) == #model ifTrue: [CityAdviserDialogue record: answer first to: aQuestion in: sim. self refresh].
    status left: (CityText at: ((answer at: 2) == #model ifTrue: [#'city.ui.adviserModel'] ifFalse: [#'city.ui.adviserScripted']) with: {#text -> answer first})
  ]
  "a mod changes the game from its start: it is installed in a new game of the same scenario and seed"
  askMod [
    desktop prompt: (CityText at: #'city.ui.askMod') initial: '/tmp/mod.json' then: [:p |
      [| o |
        o := CityOptions fromData: self city options asData.
        o addMod: (self fs read: p).
        self setSim: (CitySim scenario: self city scenario seed: self city seed options: o)]
        on: Error do: [:e | status left: e messageText]]
  ]
  "the files the tool writes and reads (exports, mods), named in one place"
  fs [ ^Fs ]
  exportBudget [ SheetTool openIn: desktop on: (CityExport budget: self city) ]
  exportProgramme [ OutlineTool openIn: desktop outline: (CityExport programme: self city) ]
  askAgenda [
    desktop prompt: (CityText at: #'city.ui.askAgenda') initial: '/tmp/cityhall.ics' then: [:p |
      [self fs write: p with: (CityExport agenda: self city) asICalendar. status left: (CityText at: #'city.ui.saved' with: {#path -> p})]
        on: Error do: [:e | status left: e messageText]]
  ]
  askSvg [
    desktop prompt: (CityText at: #'city.ui.askSvg') initial: '/tmp/cityhall.svg' then: [:p |
      [self fs write: p with: self mapScene svg. status left: (CityText at: #'city.ui.saved' with: {#path -> p})]
        on: Error do: [:e | status left: e messageText]]
  ]
  showScreen: aScreen [ screens selectSilently: (CityScreens names indexOf: aScreen). self show: aScreen ]
  "--- playing"
  play: n [
    n timesRepeat: [sim step].
    self refresh
  ]
  submit: aKind args: anArray [
    | r |
    r := [sim submit: (Decision kind: aKind args: anArray)] on: CityError do: [:e | status left: e messageText. ^nil].
    self refresh.
    status left: (CityText at: ('city.result.' , r) asSymbol).
    ^r
  ]
  newGame: aSeed [ self newGame: aSeed scenario: #dyingVillage ]
  newGame: aSeed scenario: aKey [ self setSim: (CitySim scenario: aKey seed: aSeed) ]
  "Enter on a line of the screen"
  act: aLine [
    | a |
    a := aLine action.
    a isNil ifTrue: [^self].
    a first == #layer ifTrue: [^self nextLayer].
    a first == #drawing ifTrue: [^self openMap].
    a first == #picture ifTrue: [^(a at: 2) == #face ifTrue: [self openFace: (a at: 3)] ifFalse: [self openPicture: (a at: 2)]].
    a first == #district ifTrue: [^self showDistrict: (a at: 2)].
    a first == #dossier ifTrue: [^self askOption: (a at: 2)].
    a first == #rate ifTrue: [^self askRate: (a at: 2)].
    a first == #spending ifTrue: [^self askSpending: (a at: 2)].
    a first == #audit ifTrue: [^self submit: #audit args: {a at: 2}].
    a first == #negotiate ifTrue: [^self askNegotiate].
    a first == #zoning ifTrue: [^self askZoning].
    a first == #promise ifTrue: [^self askPromise].
    a first == #merge ifTrue: [^self submit: #merge args: {a at: 2}].
    a first == #bargain ifTrue: [^self submit: #bargain args: {a at: 2}].
    a first == #respond ifTrue: [^self askRespondTo: (a at: 2)].
    a first == #socialHousing ifTrue: [^self askSocialHousing].
    a first == #staffing ifTrue: [^self askStaffing].
    a first == #lobby ifTrue: [^self submit: #lobby args: {a at: 2}].
    a first == #association ifTrue: [^self submit: #association args: {(self city nation notNil and: [self city nation association]) ifTrue: [#leave] ifFalse: [#join]}].
    a first == #mergerPartner ifTrue: [^self submit: #mergerPartner args: {a at: 2}].
    a first == #mergerSeats ifTrue: [^self askMergerSeats].
    a first == #director ifTrue: [^self askDirectorFor: (a at: 2)].
    a first == #consult ifTrue: [^self submit: #consult args: {a at: 2}].
    a first == #tram ifTrue: [^self askTram].
    a first == #reconvert ifTrue: [^self askReconvert].
    a first == #centreShare ifTrue: [^self askCentreShare].
    a first == #baronDeal ifTrue: [^self submit: #baronDeal args: {a at: 2}].
    a first == #directive ifTrue: [^self askDirectiveFor: (a at: 2)].
    a first == #crisisCell ifTrue: [^self submit: #crisisCell args: #()].
    a first == #stance ifTrue: [^self askStance].
    a first == #mergerCompetence ifTrue: [^self askMergerCompetence].
    a first == #cabinet ifTrue: [^self askRecruit: #cabinet].
    a first == #post ifTrue: [^((self city post: (a at: 2)) ifNil: [true] ifNotNil: [:p | p isVacant])
      ifTrue: [self askRecruit: (a at: 2)] ifFalse: [self askDelegateTo: (a at: 2)]]
  ]
  "letters of a list of choices: a, b, c…"
  letters: n [ ^'abcdefghijklmnop' copyFrom: 1 to: n ]
  choose: aTitle among: items label: aBlock then: doBlock [
    | keys |
    keys := self letters: items size.
    desktop choose: aTitle , ' ' , ((1 to: items size) inject: '' into: [:acc :i |
        acc , '(' , (String with: (keys at: i)) , ') ' , (aBlock value: (items at: i)) , ' '])
      keys: keys then: [:ch | (keys includes: ch) ifTrue: [doBlock value: (items at: (keys indexOf: ch))]]
  ]
  askRecruit: aRole [
    | statuses |
    statuses := aRole == #cabinet ifTrue: [#(#cabinet)] ifFalse: [#(#titular #contract)].
    self choose: (CityText at: #'city.ui.askStatus') among: statuses label: [:s | CityText at: ('city.status.' , s) asSymbol] then: [:st |
      self choose: (CityText at: #'city.ui.askProfile') among: City profiles label: [:p | CityText at: ('city.profile.' , p) asSymbol]
        then: [:pr | self submit: #recruit args: {aRole. st. pr}]]
  ]
  askDelegate [
    | held |
    held := self city posts reject: [:p | p isVacant].
    held isEmpty ifTrue: [^self].
    self choose: (CityText at: #'city.ui.askPost') among: (held collect: [:p | p role]) label: [:r | CityText at: ('city.role.' , r) asSymbol]
      then: [:r | self askDelegateTo: r]
  ]
  askDelegateTo: aRole [
    self choose: (CityText at: #'city.ui.askTopic') among: (#(#all) , City topics) label: [:t | CityText at: ('city.topic.' , t) asSymbol] then: [:t |
      self choose: (CityText at: #'city.ui.askInstruction') among: City instructions label: [:i | CityText at: ('city.instruction.' , i) asSymbol]
        then: [:i | self submit: #delegate args: {t. aRole. i}]]
  ]
  askDismiss [
    | held |
    held := self city posts reject: [:p | p isVacant].
    held isEmpty ifTrue: [^self].
    self choose: (CityText at: #'city.ui.askPost') among: (held collect: [:p | p role]) label: [:r | CityText at: ('city.role.' , r) asSymbol]
      then: [:r | self submit: #dismiss args: {r}]
  ]
  askNegotiate [
    desktop prompt: (CityText at: #'city.ui.askRaise') initial: (CityFormat percent: (self city union demand ifNil: [0])) then: [:s | | bp |
      bp := CityFormat parsePercent: s.
      bp isNil ifTrue: [status left: (CityText at: #'city.result.refused')] ifFalse: [self submit: #negotiate args: {bp}]]
  ]
  askZoning [
    self choose: (CityText at: #'city.ui.askZoning') among: #(#densify #protect) label: [:z | CityText at: ('city.zoning.' , z) asSymbol]
      then: [:z | self submit: #zoning args: {z}]
  ]
  askSocialHousing [
    desktop prompt: (CityText at: #'city.ui.askUnits') initial: '40' then: [:s | | n |
      n := (s notEmpty and: [s allSatisfy: [:c | c isDigit]]) ifTrue: [s asNumber] ifFalse: [nil].
      n isNil ifTrue: [status left: (CityText at: #'city.result.refused')] ifFalse: [self submit: #socialHousing args: {n}]]
  ]
  askLobby [
    | laws |
    laws := self city nation isNil ifTrue: [#()] ifFalse: [(self city nation laws select: [:l | l canBeLobbied]) collect: [:l | l key]].
    self choose: (CityText at: #'city.ui.askLaw') among: laws asArray label: [:k | CityText at: ('city.law.' , k) asSymbol]
      then: [:k | self submit: #lobby args: {k}]
  ]
  askPartner [
    | m |
    m := self city nation ifNotNil: [:n | n merger].
    self choose: (CityText at: #'city.ui.askPartner') among: (m isNil ifTrue: [#()] ifFalse: [(m neighbours collect: [:x | x id]) asArray])
      label: [:i | (m neighbour: i) name] then: [:i | self submit: #mergerPartner args: {i}]
  ]
  askMergerSeats [ self askNumber: #'city.ui.askSeats' initial: '600' then: [:n | self submit: #mergerSeats args: {n}] ]
  askMergerTax [ self askNumber: #'city.ui.askMergerTax' initial: '2000' then: [:n | self submit: #mergerTax args: {n}] ]
  askMergerCompetence [
    self choose: (CityText at: #'city.ui.askCompetence') among: CityMerger competenceKeys label: [:c | CityText at: ('city.competence.' , c) asSymbol]
      then: [:c | self submit: #mergerCompetence args: {c}]
  ]
  askNumber: aKey initial: aString then: aBlock [
    desktop prompt: (CityText at: aKey) initial: aString then: [:s | | n |
      n := (s notEmpty and: [s size <= 6 and: [s allSatisfy: [:c | c isDigit]]]) ifTrue: [s asNumber] ifFalse: [nil].
      n isNil ifTrue: [status left: (CityText at: #'city.result.refused')] ifFalse: [aBlock value: n]]
  ]
  askTram [
    self choose: (CityText at: #'city.ui.askTram') among: #(#launch #contingency #abandon) label: [:c | CityText at: ('city.tramChoice.' , c) asSymbol]
      then: [:c | self submit: #tram args: {c}]
  ]
  askConsult [
    self choose: (CityText at: #'city.ui.askDistrict') among: (self city districts collect: [:d | d id]) asArray
      label: [:i | (self city districts detect: [:d | d id = i]) name] then: [:i | self submit: #consult args: {i}]
  ]
  askDirector [
    self choose: (CityText at: #'city.ui.askSatellite') among: (self city satellites collect: [:s | s key]) asArray
      label: [:k | CityText at: ('city.sat.' , k) asSymbol] then: [:k | self askDirectorFor: k]
  ]
  askDirectorFor: aKey [
    self choose: (CityText at: #'city.ui.askProfile') among: #(#professional #loyal) label: [:p | CityText at: ('city.director.' , p) asSymbol]
      then: [:p | self submit: #director args: {aKey. p}]
  ]
  askReconvert [
    self choose: (CityText at: #'city.ui.askStrategy') among: CityWorld strategies label: [:s | CityText at: ('city.strategy.' , s) asSymbol]
      then: [:s | self submit: #reconvert args: {s}]
  ]
  askCentreShare [ self askNumber: #'city.ui.askShare' initial: '50' then: [:n | self submit: #centreShare args: {n}] ]
  askDirective [
    self choose: (CityText at: #'city.ui.askTopic') among: CityMetro topics label: [:t | CityText at: ('city.topic.' , t) asSymbol]
      then: [:t | self askDirectiveFor: t]
  ]
  askDirectiveFor: aTopic [
    self choose: (CityText at: #'city.ui.askInstruction2') among: CityMetro instructions label: [:i | CityText at: ('city.directiveOf.' , i) asSymbol]
      then: [:i | self submit: #directive args: {aTopic. i}]
  ]
  askMetroStrategy [
    self choose: (CityText at: #'city.ui.askStrategy2') among: #(#balanced #international #neighbourhoods)
      label: [:s | CityText at: ('city.metroStrategy.' , s) asSymbol] then: [:s | self submit: #metroStrategy args: {s}]
  ]
  askBaron [
    | ms |
    ms := self city metro isNil ifTrue: [#()] ifFalse: [((self city metro members select: [:m | m isBaron]) collect: [:m | m id]) asArray].
    self choose: (CityText at: #'city.ui.askMember') among: ms label: [:i | (self city metro member: i) name] then: [:i | self submit: #baronDeal args: {i}]
  ]
  askStance [
    self choose: (CityText at: #'city.ui.askStance') among: #(#collaborate #resistInside #opposition #exile #resign #none)
      label: [:s | CityText at: ('city.stance.' , s) asSymbol] then: [:s | self submit: #stance args: {s}]
  ]
  askRefugees [ self askNumber: #'city.ui.askRefugees' initial: '200' then: [:n | self submit: #refugees args: {n}] ]
  askRebuild [
    self choose: (CityText at: #'city.ui.askRebuild') among: #(#identical #otherwise) label: [:s | CityText at: ('city.rebuild.' , s) asSymbol]
      then: [:s | self submit: #rebuild args: {s}]
  ]
  askJustice [
    self choose: (CityText at: #'city.ui.askJustice') among: #(#purge #amnesty) label: [:s | CityText at: ('city.justice.' , s) asSymbol]
      then: [:s | self submit: #justice args: {s}]
  ]
  askDebts [
    self choose: (CityText at: #'city.ui.askDebts') among: #(#honour #repudiate) label: [:s | CityText at: ('city.debts.' , s) asSymbol]
      then: [:s | self submit: #oldDebts args: {s}]
  ]
  "the home-front scenario plays war and regime in full: the option is asked explicitly"
  askHomeFront [
    desktop prompt: (CityText at: #'city.ui.darkConfirm') initial: '' then: [:s |
      (s = 'oui' or: [s = 'yes'])
        ifTrue: [self setSim: (CitySim scenario: #homeFront seed: self class defaultSeed options: (CityOptions default darkTimes: true; yourself))]
        ifFalse: [status left: (CityText at: #'city.result.refused')]]
  ]
  askStaffing [
    desktop prompt: (CityText at: #'city.ui.askStaffing') initial: '100' then: [:s | | n |
      n := (s notEmpty and: [s size <= 3 and: [s allSatisfy: [:c | c isDigit]]]) ifTrue: [s asNumber] ifFalse: [nil].
      n isNil ifTrue: [status left: (CityText at: #'city.result.refused')] ifFalse: [self submit: #staffing args: {n}]]
  ]
  askPromise [
    self choose: (CityText at: #'city.ui.askTopic') among: City topics label: [:t | CityText at: ('city.topic.' , t) asSymbol]
      then: [:t | self submit: #promise args: {t}]
  ]
  askMerge [
    | camp lists |
    camp := self city campaign.
    camp isNil ifTrue: [^status left: (CityText at: #'city.result.refused')].
    lists := camp lists reject: [:l | l key == #mayor].
    self choose: (CityText at: #'city.ui.askList') among: lists asArray label: [:l | CityText at: ('city.list.' , l key) asSymbol]
      then: [:l | self submit: #merge args: {l id}]
  ]
  askBargain [
    | who |
    who := self city councillors select: [:p | p notNil and: [p role ~~ #mayor and: [(self city bargained includes: p id) not]]].
    who isEmpty ifTrue: [^self].
    self choose: (CityText at: #'city.ui.askCouncillor') among: (who asArray copyFrom: 1 to: (who size min: 16)) label: [:p | p name]
      then: [:p | self submit: #bargain args: {p id}]
  ]
  askRespond [
    | open |
    open := self city affairs select: [:a | a stage == #article and: [a response isNil]].
    open isEmpty ifTrue: [^status left: (CityText at: #'city.result.refused')].
    self askRespondTo: open first id
  ]
  askRespondTo: anId [
    self choose: (CityText at: #'city.ui.askResponse') among: City responses label: [:r | CityText at: ('city.response.' , r) asSymbol]
      then: [:r | self submit: #respond args: {anId. r}]
  ]
  askPress [
    self choose: (CityText at: #'city.ui.askTopic') among: City topics label: [:t | CityText at: ('city.topic.' , t) asSymbol]
      then: [:t | self submit: #pressConference args: {t}]
  ]
  askProtect [
    | who |
    who := (self city affairs select: [:a | a isJudicial]) inject: OrderedCollection new into: [:acc :a | acc addAll: a witnesses; yourself].
    who isEmpty ifTrue: [^status left: (CityText at: #'city.result.refused')].
    self choose: (CityText at: #'city.ui.askPerson') among: (who asArray copyFrom: 1 to: (who size min: 16))
      label: [:id | (self city person: id) ifNil: ['?'] ifNotNil: [:p | p name]]
      then: [:id | self submit: #protect args: {id}]
  ]
  askMeet [
    self choose: (CityText at: #'city.ui.askGroup') among: City segments label: [:g | CityText at: ('city.segment.' , g) asSymbol]
      then: [:g | self submit: #meet args: {g}]
  ]
  askVisit [
    self choose: (CityText at: #'city.ui.askDistrict') among: self city districts asArray label: [:d | d name]
      then: [:d | self submit: #visit args: {d id}]
  ]
  askAudit [
    self choose: (CityText at: #'city.ui.askIndicator') among: CityInfo indicators label: [:i | CityText at: ('city.indicator.' , i) asSymbol]
      then: [:i | self submit: #audit args: {i}]
  ]
  askOption: anId [
    | d letters |
    d := self city dossier: anId.
    (d isNil or: [d isOpen not]) ifTrue: [^self].
    letters := 'abcdef' copyFrom: 1 to: d options size.
    desktop choose: d title keys: letters then: [:ch |
      (letters includes: ch) ifTrue: [self submit: #decide args: {anId. d options at: (letters indexOf: ch)}]]
  ]
  askRate: aTax [
    desktop prompt: (CityText at: #'city.ui.askRate' with: {#tax -> (CityText at: ('city.line.' , aTax) asSymbol)})
      initial: (CityFormat percent: (self city budget rateOf: aTax)) then: [:s | | bp |
        bp := CityFormat parsePercent: s.
        bp isNil ifTrue: [status left: (CityText at: #'city.result.refused')] ifFalse: [self submit: #setRate args: {aTax. bp}]]
  ]
  askSpending: aLine [
    desktop prompt: (CityText at: #'city.ui.askAmount' with: {#line -> (CityText at: ('city.line.' , aLine) asSymbol)})
      initial: (self city budget spendingOf: aLine) printString then: [:s | | n |
        n := (s notEmpty and: [s allSatisfy: [:ch | ch isDigit]]) ifTrue: [s asNumber] ifFalse: [nil].
        n isNil ifTrue: [status left: (CityText at: #'city.result.refused')] ifFalse: [self submit: #setSpending args: {aLine. n}]]
  ]
  askBorrow [
    desktop prompt: (CityText at: #'city.ui.askBorrow') initial: '100000 20' then: [:s | | parts |
      parts := s substrings.
      (parts size = 2 and: [parts allSatisfy: [:p | p notEmpty and: [p size <= 9 and: [p allSatisfy: [:ch | ch isDigit]]]]])
        ifTrue: [self submit: #borrow args: {parts first asNumber. (parts at: 2) asNumber}]
        ifFalse: [status left: (CityText at: #'city.result.refused')]]
  ]
  askHire [
    | vacant |
    vacant := self city posts select: [:p | p isVacant].
    vacant isEmpty ifTrue: [^status left: (CityText at: #'city.ui.noVacancy')].
    desktop choose: (CityText at: #'city.ui.askHire' with: {#role -> (CityText at: ('city.role.' , vacant first role) asSymbol)}) keys: 'ct' then: [:ch |
      self submit: #hire args: {vacant first role. ch = $c ifTrue: [#contract] ifFalse: [#titular]}]
  ]
  askSave [
    desktop prompt: (CityText at: #'city.ui.askSave') initial: '/tmp/cityhall' then: [:p |
      [CitySave write: self city to: p. status left: (CityText at: #'city.ui.saved' with: {#path -> p})]
        on: Error do: [:e | status left: e messageText]]
  ]
  askLoad [
    desktop prompt: (CityText at: #'city.ui.askLoad') initial: '/tmp/cityhall' then: [:p |
      [self setSim: (CitySim on: (CitySave read: p))] on: Error do: [:e | status left: e messageText]]
  ]
]

Command subclass: CityHallCommand [
  helpText [ ^'cityhall             play City Hall, a political city-management game (desktop)' ]
  desktop [ ^Desktop forCommands ifNil: [RunError signal: 'cityhall: no desktop (st -i --gui)'] ]
  value [ ^self desktop launch: CityHallTool ]
  printOn: aStream [ aStream nextPutAll: 'cityhall' ]
]

"--- texts: {key. English. French}"
Object subclass: CityTexts [
  CityTexts class >> entries [
    ^#(
      #(#'city.screen.desk' 'Mayor''s desk' 'Bureau du maire')
      #(#'city.screen.book' 'Signature book' 'Parapheur')
      #(#'city.screen.budget' 'Budget' 'Budget')
      #(#'city.screen.council' 'Council' 'Conseil')
      #(#'city.screen.map' 'Map' 'Plan')
      #(#'city.screen.dashboard' 'Indicators' 'Indicateurs')
      #(#'city.screen.org' 'Org chart' 'Organigramme')
      #(#'city.screen.replay' 'Replay' 'Rejeu')
      #(#'city.screen.town' 'Town' 'Commune')
      #(#'city.screen.politics' 'Politics' 'Politique')
      #(#'city.ui.outcome.ineligible' 'The game is over: the court declared you ineligible.' 'La partie est finie : le tribunal vous a déclaré inéligible.')
      #(#'city.note.end.ineligible' 'The court declares the mayor ineligible: the term stops here.' 'Le tribunal déclare le maire inéligible : le mandat s''arrête là.')
      #(#'city.note.campaign' 'The campaign opens. A citizens'' list forms around {topic}.' 'La campagne s''ouvre. Une liste citoyenne se forme autour de {topic}.')
      #(#'city.note.promise' 'You promise to act on {topic}.' 'Vous promettez d''agir sur {topic}.')
      #(#'city.note.firstRound' 'First round: your list {mine} %, the opposition {theirs} %, the citizens'' list {citizens} %.' 'Premier tour : votre liste {mine} %, l''opposition {theirs} %, la liste citoyenne {citizens} %.')
      #(#'city.note.merged' 'Your list merges with the list campaigning on {topic}.' 'Votre liste fusionne avec la liste qui fait campagne sur {topic}.')
      #(#'city.note.listElection' 'Municipal election: your list {share} %, {seats} seats against {opposition}.' 'Élection municipale : votre liste {share} %, {seats} sièges contre {opposition}.')
      #(#'city.note.coalitionWarns' 'Your coalition partners warn you: {topic} is going badly.' 'Vos partenaires de coalition vous mettent en garde : {topic} va mal.')
      #(#'city.note.coalitionLeaves' 'Your coalition partners leave the majority.' 'Vos partenaires de coalition quittent la majorité.')
      #(#'city.note.promiseKept' 'Promise kept: {topic}.' 'Promesse tenue : {topic}.')
      #(#'city.note.promiseBroken' 'Promise broken: {topic}.' 'Promesse non tenue : {topic}.')
      #(#'city.note.rallied' '{name} joins the majority.' '{name} rejoint la majorité.')
      #(#'city.note.bargain' 'You pay {name}''s price: {price}.' 'Vous payez le prix de {name} : {price}.')
      #(#'city.note.pressConference' 'Press conference on {topic}.' 'Conférence de presse sur {topic}.')
      #(#'city.note.affairOut' 'The paper reveals an affair: {kind} ({who}).' 'Le journal révèle une affaire : {kind} ({who}).')
      #(#'city.note.response' 'Your answer to the affair: {response}.' 'Votre réponse à l''affaire : {response}.')
      #(#'city.note.affairDropped' 'The prosecutor drops the case: {kind}.' 'Le parquet classe l''affaire : {kind}.')
      #(#'city.note.indicted' 'Indictment: {who}. Some call for resignation.' 'Mise en examen : {who}. On réclame la démission.')
      #(#'city.note.trial' 'The trial opens: {who}.' 'Le procès s''ouvre : {who}.')
      #(#'city.note.acquitted' 'Acquitted: {who}.' 'Relaxe : {who}.')
      #(#'city.note.convicted' 'Convicted: {who}.' 'Condamnation : {who}.')
      #(#'city.note.protected' '{name} is placed under protection.' '{name} est placé sous protection.')
      #(#'city.ui.priceLine' '{name} — {side} — relation {relation} — price: {price}' '{name} — {side} — relation {relation} — prix : {price}')
      #(#'city.ui.majority' 'majority' 'majorité')
      #(#'city.ui.opposition' 'opposition' 'opposition')
      #(#'city.ui.coalition' 'Coalition: your partners watch {topic}' 'Coalition : vos partenaires surveillent {topic}')
      #(#'city.ui.noCampaign' 'No campaign yet: it opens six months before the election.' 'Pas encore de campagne : elle s''ouvre six mois avant l''élection.')
      #(#'city.ui.panachage' 'Under 1 000 inhabitants: a vote for candidates, no lists.' 'Sous 1 000 habitants : un vote pour des candidats, sans listes.')
      #(#'city.ui.campaign' 'Campaign opened in week {week} (Enter: promise)' 'Campagne ouverte semaine {week} (Entrée : promettre)')
      #(#'city.ui.list' '{list} led by {leader}, on {topic}: {share}{merged}' '{list} menée par {leader}, sur {topic} : {share}{merged}')
      #(#'city.ui.mergedMark' ' (merged)' ' (fusionnée)')
      #(#'city.ui.promises' 'Promises' 'Promesses')
      #(#'city.ui.promise' '{topic}: {state} (by {year})' '{topic} : {state} (avant {year})')
      #(#'city.ui.groups' 'Interest groups' 'Groupes d''intérêt')
      #(#'city.ui.groupLine' 'relation {relation}, power {power}, broken promises {memory}' 'relation {relation}, poids {power}, promesses non tenues {memory}')
      #(#'city.ui.climate' 'Climate in town: {climate}' 'Climat dans la commune : {climate}')
      #(#'city.ui.affair' '{kind} ({who}): {stage}' '{kind} ({who}) : {stage}')
      #(#'city.ui.hiddenAffair' 'hidden since week {since}: {kind} ({who})' 'cachée depuis la semaine {since} : {kind} ({who})')
      #(#'city.ui.matrix' 'Opinions by group and topic' 'Opinions par groupe et par sujet')
      #(#'city.ui.affairs' 'Affairs' 'Affaires')
      #(#'city.ui.crime' 'organised crime' 'crime organisé')
      #(#'city.ui.askList' 'List:' 'Liste :')
      #(#'city.ui.askCouncillor' 'Councillor:' 'Élu :')
      #(#'city.ui.askResponse' 'Answer:' 'Réponse :')
      #(#'city.ui.askPerson' 'Person:' 'Personne :')
      #(#'city.list.mayor' 'Your list' 'Votre liste')
      #(#'city.list.opposition' 'The opposition''s list' 'La liste d''opposition')
      #(#'city.list.citizens' 'A citizens'' list' 'Une liste citoyenne')
      #(#'city.promiseState.pending' 'pending' 'en cours')
      #(#'city.promiseState.kept' 'kept' 'tenue')
      #(#'city.promiseState.broken' 'broken' 'non tenue')
      #(#'city.price.delegation' 'a delegation' 'une délégation')
      #(#'city.price.equipment' 'an equipment in his district (30 k€)' 'un équipement dans son quartier (30 k€)')
      #(#'city.price.paid' 'paid' 'payé')
      #(#'city.climate.calm' 'calm' 'calme')
      #(#'city.climate.uneasy' 'uneasy' 'inquiet')
      #(#'city.climate.afraid' 'afraid' 'apeuré')
      #(#'city.affair.bribe' 'a developer''s bribe' 'un pot-de-vin d''un promoteur')
      #(#'city.affair.riggedTender' 'a rigged tender' 'un marché truqué')
      #(#'city.affair.conflictOfInterest' 'a conflict of interest' 'un conflit d''intérêts')
      #(#'city.affair.racket' 'racketeering' 'un racket')
      #(#'city.affair.infiltration' 'infiltration of public contracts' 'l''infiltration des marchés publics')
      #(#'city.affair.collusion' 'collusion with a gang' 'une collusion avec une bande')
      #(#'city.affair.campaignAbuse' 'campaign communication at public expense' 'une communication de campagne aux frais de la commune')
      #(#'city.response.deny' 'deny' 'nier')
      #(#'city.response.minimise' 'minimise' 'minimiser')
      #(#'city.response.scapegoat' 'blame a member of staff' 'sacrifier un agent')
      #(#'city.response.assume' 'take responsibility' 'assumer')
      #(#'city.response.counterattack' 'counter-attack' 'contre-attaquer')
      #(#'city.stage.article' 'in the paper' 'dans le journal')
      #(#'city.stage.investigation' 'preliminary investigation' 'enquête préliminaire')
      #(#'city.stage.indictment' 'indictment' 'mise en examen')
      #(#'city.stage.trial' 'trial' 'procès')
      #(#'city.verdict.dropped' 'case dropped' 'classée sans suite')
      #(#'city.verdict.acquitted' 'acquitted' 'relaxe')
      #(#'city.verdict.convicted' 'convicted' 'condamnation')
      #(#'city.verdict.ineligible' 'convicted, ineligible' 'condamnation, inéligibilité')
      #(#'city.topicShort.cleanliness' 'Cln' 'Prop') #(#'city.topicShort.safety' 'Saf' 'Séc')
      #(#'city.topicShort.taxes' 'Tax' 'Imp') #(#'city.topicShort.school' 'Sch' 'Éco')
      #(#'city.topicShort.housing' 'Hou' 'Log') #(#'city.topicShort.transport' 'Tra' 'Tra')
      #(#'city.topicShort.jobs' 'Job' 'Emp') #(#'city.topicShort.living' 'Liv' 'Vie')
      #(#'city.topicShort.integrity' 'Int' 'Int') #(#'city.topicShort.health' 'Hea' 'San')
      #(#'city.tier.village' 'village' 'village')
      #(#'city.tier.smallTown' 'small town' 'bourg')
      #(#'city.note.tierUp' 'The town has {population} inhabitants: it is now a {tier}.' 'La commune compte {population} habitants : c''est désormais un {tier}.')
      #(#'city.note.tierDown' 'Down to {population} inhabitants, the town is a {tier} again.' 'Retombée à {population} habitants, la commune redevient un {tier}.')
      #(#'city.note.zoning' 'The zoning plan is being revised: {choice}.' 'Le plan d''urbanisme est en révision : {choice}.')
      #(#'city.note.zoningDone' 'The new zoning plan is in force: {choice}.' 'Le nouveau plan d''urbanisme est en vigueur : {choice}.')
      #(#'city.note.socialOrdered' '{count} social homes are ordered.' '{count} logements sociaux sont commandés.')
      #(#'city.note.socialDone' '{count} social homes are delivered.' '{count} logements sociaux sont livrés.')
      #(#'city.note.socialPenalty' 'Social-housing quota: {missing} homes missing, a penalty of {amount}.' 'Quota de logements sociaux : {missing} logements manquent, pénalité de {amount}.')
      #(#'city.mnote.header' 'Note from {name}, general manager ({month}):' 'Note de {name}, directeur général des services ({month}) :')
      #(#'city.mnote.indicator' '- {indicator}: {value}' '- {indicator} : {value}')
      #(#'city.mnote.dossiers' '- dossiers waiting for you: {count}.' '- dossiers en attente : {count}.')
      #(#'city.mnote.union' '- the staff''s mood: {mood}/100.' '- le moral du personnel : {mood}/100.')
      #(#'city.mnote.social' '- social housing: {missing} homes short of the quota.' '- logements sociaux : {missing} logements sous le quota.')
      #(#'city.mnote.zoning' '- the zoning plan revision is under way.' '- la révision du plan d''urbanisme suit son cours.')
      #(#'city.ui.notes' 'The manager''s notes' 'Notes du directeur général')
      #(#'city.ui.noNotes' 'no note yet' 'pas encore de note')
      #(#'city.ui.tier' 'A {tier} of {population} inhabitants' 'Un {tier} de {population} habitants')
      #(#'city.ui.nextTier' 'at {count} inhabitants the town changes category' 'à {count} habitants la commune change de catégorie')
      #(#'city.ui.zoning' 'Zoning plan: {state}' 'Plan d''urbanisme : {state}')
      #(#'city.ui.social' 'Social housing: {units} homes for {households} households' 'Logements sociaux : {units} logements pour {households} ménages')
      #(#'city.ui.socialMissing' '{missing} homes short of the quota: {amount} of penalty a year' '{missing} logements sous le quota : {amount} de pénalité par an')
      #(#'city.ui.socialLater' 'the quota applies from {count} inhabitants' 'le quota s''applique à partir de {count} habitants')
      #(#'city.ui.noMedia' 'No local paper yet.' 'Pas encore de journal local.')
      #(#'city.ui.medium' '{name} (line toward the mayor: {line})' '{name} (ligne envers le maire : {line})')
      #(#'city.ui.headlineGood' 'a kind article on {topic}' 'un article bienveillant sur {topic}')
      #(#'city.ui.headlineBad' 'a harsh article on {topic}' 'un article sévère sur {topic}')
      #(#'city.ui.askZoning' 'Zoning plan:' 'Plan d''urbanisme :')
      #(#'city.ui.askUnits' 'Social homes to order (10 to 300, 1 500 € each):' 'Logements sociaux à commander (10 à 300, 1 500 € chacun) :')
      #(#'city.medium.paper' 'L''Écho du canton' 'L''Écho du canton')
      #(#'city.zoning.none' 'the old plan' 'l''ancien plan')
      #(#'city.zoning.revising' 'under revision' 'en révision')
      #(#'city.zoning.dense' 'land open for building' 'terrains ouverts à la construction')
      #(#'city.zoning.green' 'land protected' 'terres protégées')
      #(#'city.zoning.densify' 'open land for building' 'ouvrir des terrains à bâtir')
      #(#'city.zoning.protect' 'protect the land' 'protéger les terres')
      #(#'city.topic.zoning' 'the zoning plan' 'le plan d''urbanisme')
      #(#'city.topic.socialHousing' 'social housing' 'les logements sociaux')
      #(#'city.role.manager' 'general manager' 'directeur général des services')
      #(#'city.role.adminHead' 'head of administration' 'responsable du pôle administration')
      #(#'city.role.worksHead' 'head of technical services' 'responsable du pôle technique')
      #(#'city.role.childhoodHead' 'head of childhood and local life' 'responsable du pôle enfance et vie locale')
      #(#'city.ui.attention' 'Attention: {left} of {capacity} slots left this week' 'Attention : {left} créneaux sur {capacity} cette semaine')
      #(#'city.ui.perceived' '{indicator}: {value} ({range}; {source}, measured week {measured}, received week {received})' '{indicator} : {value} ({range} ; {source}, mesuré semaine {measured}, reçu semaine {received})')
      #(#'city.ui.unknown' 'no information yet' 'pas encore d''information')
      #(#'city.ui.exact' 'exact' 'exact')
      #(#'city.ui.range' 'between {low} and {high}' 'entre {low} et {high}')
      #(#'city.ui.indicators' 'What you know (Enter: order an audit)' 'Ce que vous savez (Entrée : commander un audit)')
      #(#'city.ui.sources' 'Your sources' 'Vos sources')
      #(#'city.ui.unchecked' 'not checked yet' 'pas encore vérifiée')
      #(#'city.ui.reliable' 'reliable' 'fiable')
      #(#'city.ui.optimistic' 'optimistic by {gap}' 'optimiste de {gap}')
      #(#'city.ui.pessimistic' 'pessimistic by {gap}' 'pessimiste de {gap}')
      #(#'city.ui.hearsay' 'Heard lately' 'Entendu récemment')
      #(#'city.ui.mayorLine' 'Mayor: {name}' 'Maire : {name}')
      #(#'city.ui.vacant' 'vacant (Enter: recruit)' 'vacant (Entrée : recruter)')
      #(#'city.ui.load' 'load {load} %' 'charge {load} %')
      #(#'city.ui.competence' 'competence: {word}' 'compétence : {word}')
      #(#'city.ui.strong' 'strong' 'solide')
      #(#'city.ui.average' 'average' 'moyenne')
      #(#'city.ui.weak' 'weak' 'faible')
      #(#'city.ui.exposed' 'hid things from you' 'vous a caché des choses')
      #(#'city.ui.delegates' 'handles {list}' 'traite {list}')
      #(#'city.ui.union' 'Union section: {count} agents, mood {mood}' 'Section syndicale : {count} agents, climat {mood}')
      #(#'city.ui.moodCalm' 'calm' 'calme')
      #(#'city.ui.moodTense' 'tense' 'tendu')
      #(#'city.ui.moodAngry' 'angry' 'en colère')
      #(#'city.ui.demand' 'Demand: a {percent} rise before week 44 (Enter: negotiate)' 'Revendication : {percent} de hausse avant la semaine 44 (Entrée : négocier)')
      #(#'city.ui.inherited' 'What you received, what you leave:' 'Ce que vous avez reçu, ce que vous laissez :')
      #(#'city.inherited.population' 'inhabitants' 'habitants') #(#'city.inherited.debt' 'debt per inhabitant (€)' 'dette par habitant (€)')
      #(#'city.inherited.savings' 'net savings per inhabitant (€)' 'épargne nette par habitant (€)') #(#'city.inherited.quality' 'services (out of 100)' 'services (sur 100)')
      #(#'city.ui.onStrike' 'The staff is on strike.' 'Le personnel est en grève.')
      #(#'city.ui.cabinetRule' 'The law allows {count} cabinet collaborator(s) (Enter: appoint)' 'La loi permet {count} collaborateur(s) de cabinet (Entrée : nommer)')
      #(#'city.ui.replayLater' 'The replay opens at the end of the game.' 'Le rejeu s''ouvre à la fin de la partie.')
      #(#'city.ui.replayTitle' 'What you saw, and what was true' 'Ce que vous avez vu, et ce qui était vrai')
      #(#'city.ui.replaySummary' '{indicator}: {count} readings, {gaps} notably wrong' '{indicator} : {count} relevés, {gaps} nettement faux')
      #(#'city.ui.gap' '{week}/{year} — {indicator}: {value} according to {source}, in truth {truth}' 'semaine {week} de {year} — {indicator} : {value} selon {source}, en réalité {truth}')
      #(#'city.ui.falseRumour' '{week}/{year} — false rumour about {topic}' 'semaine {week} de {year} — fausse rumeur sur {topic}')
      #(#'city.ui.fact' 'Hidden by the {role} from week {since}: {indicator} ({how})' 'Caché par le poste « {role} » depuis la semaine {since} : {indicator} ({how})')
      #(#'city.ui.neverKnown' 'you never knew' 'vous ne l''avez jamais su')
      #(#'city.how.breakout' 'it broke out' 'l''affaire a éclaté')
      #(#'city.how.visit' 'found on a visit' 'découvert lors d''une visite')
      #(#'city.how.audit' 'found by an audit' 'découvert par un audit')
      #(#'city.ui.askStatus' 'Status:' 'Statut :')
      #(#'city.ui.askProfile' 'Whom?' 'Qui ?')
      #(#'city.ui.askPost' 'Which post?' 'Quel poste ?')
      #(#'city.ui.askTopic' 'Which dossiers?' 'Quels dossiers ?')
      #(#'city.ui.askInstruction' 'Instruction:' 'Consigne :')
      #(#'city.ui.askRaise' 'Pay rise offered to the staff (percent):' 'Hausse proposée au personnel (en %) :')
      #(#'city.ui.askGroup' 'Meet which group?' 'Rencontrer quel groupe ?')
      #(#'city.ui.askDistrict' 'Visit where?' 'Visiter où ?')
      #(#'city.ui.askIndicator' 'Audit what?' 'Auditer quoi ?')
      #(#'city.indicator.population' 'Population' 'Population')
      #(#'city.indicator.pupils' 'Pupils' 'Élèves')
      #(#'city.indicator.cash' 'Cash' 'Trésorerie')
      #(#'city.indicator.approval' 'Approval of the mayor' 'Approbation du maire')
      #(#'city.indicator.roads' 'State of the roads' 'État des routes')
      #(#'city.indicatorOf.population' 'the population' 'la population')
      #(#'city.indicatorOf.pupils' 'the number of pupils' 'le nombre d''élèves')
      #(#'city.indicatorOf.cash' 'the cash' 'la trésorerie')
      #(#'city.indicatorOf.approval' 'the approval of the mayor' 'l''approbation du maire')
      #(#'city.indicatorOf.roads' 'the state of the roads' 'l''état des routes')
      #(#'city.source.registry' 'the register (clerk)' 'le registre (secrétaire)')
      #(#'city.source.teacher' 'the teacher' 'l''institutrice')
      #(#'city.source.accounts' 'the accounts (clerk)' 'les comptes (secrétaire)')
      #(#'city.source.cafe' 'the café' 'le café')
      #(#'city.source.works' 'the technician''s report' 'le rapport du technicien')
      #(#'city.source.census' 'the census' 'le recensement')
      #(#'city.source.meeting' 'a meeting' 'une rencontre')
      #(#'city.source.visit' 'your visit' 'votre visite')
      #(#'city.source.audit' 'the audit' 'l''audit')
      #(#'city.source.press' 'the newspaper' 'le journal')
      #(#'city.segment.modestFamilies' 'modest families' 'familles modestes')
      #(#'city.segment.wealthyFamilies' 'well-off families' 'familles aisées')
      #(#'city.segment.youngWorkers' 'young workers' 'jeunes actifs')
      #(#'city.segment.students' 'students' 'étudiants')
      #(#'city.segment.executives' 'executives' 'cadres')
      #(#'city.segment.modestRetirees' 'modest retirees' 'retraités modestes')
      #(#'city.segment.wealthyRetirees' 'well-off retirees' 'retraités aisés')
      #(#'city.segment.precarious' 'people in hardship' 'précaires')
      #(#'city.instruction.cost' 'cost first' 'priorité au coût')
      #(#'city.instruction.calm' 'no waves' 'pas de vague')
      #(#'city.instruction.election' 'whatever it takes before the election' 'coûte que coûte avant l''élection')
      #(#'city.status.titular' 'titular' 'titulaire')
      #(#'city.status.contract' 'contract' 'contractuel')
      #(#'city.status.cabinet' 'cabinet' 'cabinet')
      #(#'city.profile.professional' 'a professional' 'un professionnel')
      #(#'city.profile.loyal' 'someone you trust' 'un proche')
      #(#'city.role.cabinet' 'cabinet collaborator' 'collaborateur de cabinet')
      #(#'city.topic.all' 'all dossiers' 'tous les dossiers')
      #(#'city.result.noTime' 'No attention left this week.' 'Plus de créneau cette semaine.')
      #(#'city.note.noTime' 'No time left this week ({what}).' 'Plus le temps cette semaine ({what}).')
      #(#'city.note.hearsay' 'At the café they say that {topic} is going badly.' 'Au café, on dit que ça va mal : {topic}.')
      #(#'city.note.met' 'You met the {group}.' 'Vous avez rencontré les {group}.')
      #(#'city.note.visited' 'You went to see {district}.' 'Vous êtes allé voir {district}.')
      #(#'city.note.audit' 'Audit ordered on {indicator}: the answer in {weeks} weeks.' 'Audit commandé sur {indicator} : réponse dans {weeks} semaines.')
      #(#'city.note.crony' '{name}, a friend of the mayor, becomes {role}.' '{name}, un proche du maire, devient {role}.')
      #(#'city.note.tenured' 'The {role} is titular: no dismissal without a fault.' 'Le poste « {role} » est tenu par un titulaire : pas de licenciement sans faute.')
      #(#'city.note.procedure' 'Dismissal procedure started against the {role}.' 'Procédure de licenciement engagée contre le titulaire du poste « {role} ».')
      #(#'city.note.delegation' 'Delegation to the {role}: {topic}, {instruction} (in force in a few weeks).' 'Délégation au poste « {role} » : {topic}, {instruction} (en vigueur dans quelques semaines).')
      #(#'city.note.delegated' '{name} decided: {title}: {choice}.' '{name} a tranché : {title} : {choice}.')
      #(#'city.note.driftOut' 'Scandal: {indicator} had been going wrong for {weeks} weeks; the {role} hid it.' 'Scandale : {indicator} se dégradait depuis {weeks} semaines ; le poste « {role} » le cachait.')
      #(#'city.note.driftFound' 'You found out that the {role} had hidden {indicator} from you for {weeks} weeks.' 'Vous découvrez que le poste « {role} » vous cachait {indicator} depuis {weeks} semaines.')
      #(#'city.note.left' '{name} leaves for a better contract.' '{name} part pour un meilleur contrat.')
      #(#'city.note.strike' 'The staff goes on strike: canteen closed, streets not cleaned.' 'Le personnel est en grève : cantine fermée, rues non nettoyées.')
      #(#'city.note.strikeOver' 'The strike is over.' 'La grève est finie.')
      #(#'city.note.unionDemand' 'The union asks for a {percent} pay rise.' 'Le syndicat demande {percent} de hausse des salaires.')
      #(#'city.note.unionAngry' 'No answer to the union: the staff is bitter.' 'Pas de réponse au syndicat : le personnel est amer.')
      #(#'city.note.agreement' 'Agreement with the union: {percent} pay rise.' 'Accord avec le syndicat : {percent} de hausse.')
      #(#'city.ui.header' '{city} — {month} {year}, week {week} (term {term}, year {termYear})' '{city} — {month} {year}, semaine {week} (mandat {term}, année {termYear})')
      #(#'city.ui.book' 'Signature book: {count} open dossiers (first deadline: week {week})' 'Parapheur : {count} dossiers ouverts (première échéance : semaine {week})')
      #(#'city.ui.bookEmpty' 'Signature book: nothing waiting' 'Parapheur : rien en attente')
      #(#'city.ui.budgetVoted' 'Budget {year}: voted' 'Budget {year} : voté')
      #(#'city.ui.budgetDue' 'Budget {year}: to be voted by week {week}' 'Budget {year} : à voter avant la semaine {week}')
      #(#'city.ui.councilForecast' 'Council: {yes} of {seats} would vote with you' 'Conseil : {yes} sur {seats} voteraient avec vous')
      #(#'city.ui.hint' 'Tip from the town clerk: {text}' 'Astuce de la secrétaire : {text}')
      #(#'city.ui.news' 'What people are saying' 'Ce qu''on dit au village')
      #(#'city.ui.newsTown' 'The week in town' 'La semaine dans la commune')
      #(#'city.ui.weekShort' 'wk {week}' 'sem. {week}')
      #(#'city.ui.deadline' 'Deadline: week {week} (otherwise: {default})' 'Échéance : semaine {week} (sinon : {default})')
      #(#'city.ui.operating' 'Operating section (this year, at the current state)' 'Section de fonctionnement (année en cours, à l''état actuel)')
      #(#'city.ui.investment' 'Investment section' 'Section d''investissement')
      #(#'city.ui.goldenOk' '  Golden rule kept: gross savings cover the capital repaid' '  Règle d''or respectée : l''épargne brute couvre le capital remboursé')
      #(#'city.ui.goldenBroken' '  Golden rule broken: gross savings do not cover the capital repaid' '  Règle d''or non respectée : l''épargne brute ne couvre pas le capital remboursé')
      #(#'city.ui.project' 'Work in progress: {project} ({left} weeks left)' 'Chantier en cours : {project} (encore {left} semaines)')
      #(#'city.ui.rates' 'Tax rates (Enter to change, before the budget vote)' 'Taux des impôts (Entrée pour changer, avant le vote du budget)')
      #(#'city.ui.accounts' 'Past accounts' 'Comptes des années passées')
      #(#'city.ui.account' 'gross savings {gross} · capital {capital} · investment {investment}' 'épargne brute {gross} · capital {capital} · investissement {investment}')
      #(#'city.ui.councilTitle' 'Municipal council ({seats} seats)' 'Conseil municipal ({seats} sièges)')
      #(#'city.ui.majority' 'majority' 'majorité')
      #(#'city.ui.opposition' 'opposition' 'opposition')
      #(#'city.ui.budgetForecast' 'Forecast for the budget: {yes} for, {no} against' 'Pointage du budget : {yes} pour, {no} contre')
      #(#'city.ui.sessions' 'Sessions: weeks 10, 24, 38 and 50' 'Séances : semaines 10, 24, 38 et 50')
      #(#'city.ui.status' '{city} · week {week} of {year} · Ctrl-N: next week' '{city} · semaine {week} de {year} · Ctrl-N : semaine suivante')
      #(#'city.ui.askRate' 'New rate of {tax} (percent):' 'Nouveau taux de {tax} (en %) :')
      #(#'city.ui.askAmount' 'New amount for {line} (euros a year):' 'Nouveau montant de {line} (euros par an) :')
      #(#'city.ui.askBorrow' 'Loan: amount and years' 'Emprunt : montant et durée en années')
      #(#'city.ui.askHire' 'Hire a {role}: (c)ontract or (t)itular?' 'Recruter {role} : (c)ontractuel ou (t)itulaire ?')
      #(#'city.ui.noVacancy' 'No vacant post' 'Aucun poste vacant')
      #(#'city.ui.askSave' 'Save the game in (directory):' 'Enregistrer la partie dans (répertoire) :')
      #(#'city.ui.askLoad' 'Open the game saved in (directory):' 'Ouvrir la partie enregistrée dans (répertoire) :')
      #(#'city.ui.saved' 'Saved in {path}' 'Enregistrée dans {path}')
      #(#'city.ui.electionResult' 'Election: {share} % for your list, {seats} seats against {opposition}, turnout {turnout} %' 'Élection : {share} % pour votre liste, {seats} sièges contre {opposition}, participation {turnout} %')
      #(#'city.ui.legacy' 'Legacy: finances {finance}/20, quality of life {quality}/20, cohesion {cohesion}/20, integrity {integrity}/20, facilities {equipment}/20' 'Bilan : finances {finance}/20, qualité de vie {quality}/20, cohésion {cohesion}/20, intégrité {integrity}/20, équipements {equipment}/20')
      #(#'city.ui.observer.historian' 'The local historian' 'L''historien local')
      #(#'city.ui.observer.economist' 'The economist' 'L''économiste')
      #(#'city.ui.observer.party' 'Your supporters' 'Vos soutiens')
      #(#'city.ui.observer.opposition' 'The opposition' 'L''opposition')
      #(#'city.ui.outcome.completed' 'The game is over: you finished your terms.' 'La partie est finie : vous avez achevé vos mandats.')
      #(#'city.ui.outcome.defeated' 'The game is over: you lost the election.' 'La partie est finie : vous avez perdu l''élection.')
      #(#'city.ui.outcome.trusteeship' 'The game is over: the State took over the budget.' 'La partie est finie : l''État a pris le budget en main.')
      #(#'city.ui.outcome.desert' 'The game is over: the village is deserted.' 'La partie est finie : le village s''est vidé.')
      #(#'city.result.ok' 'Done.' 'C''est fait.')
      #(#'city.result.refused' 'Refused.' 'Refusé.')
      #(#'city.result.rejected' 'The council said no.' 'Le conseil a dit non.')
      #(#'city.note.player' 'Note: {text}' 'Note : {text}')
      #(#'city.note.advice' 'You asked: {question} Chief of staff: {text}' 'Vous avez demandé : {question} Directeur de cabinet : {text}')
      #(#'city.note.refused' 'Not possible now ({what}).' 'Impossible pour l''instant ({what}).')
      #(#'city.note.decided' '{title}: {choice}.' '{title} : {choice}.')
      #(#'city.note.ratesVoted' 'Rates are voted with the budget: next year.' 'Les taux se votent avec le budget : l''an prochain.')
      #(#'city.note.budgetUnbalanced' 'The budget breaks the golden rule: the prefecture sends it back.' 'Le budget ne respecte pas la règle d''or : la préfecture le renvoie.')
      #(#'city.note.budgetByClerk' 'The clerk had the council vote a continuation budget for {year}.' 'La secrétaire a fait voter un budget de reconduction pour {year}.')
      #(#'city.note.budgetVoted' 'The council voted the {year} budget.' 'Le conseil a voté le budget {year}.')
      #(#'city.note.loan' 'Loan of {amount} € over {years} years at {rate} basis points.' 'Emprunt de {amount} € sur {years} ans à {rate} points de base.')
      #(#'city.note.competition' 'A competition is opened for the post of {role}.' 'Un concours est ouvert pour le poste de {role}.')
      #(#'city.note.hired' '{name} takes up the post of {role}.' '{name} prend le poste de {role}.')
      #(#'city.note.vacant' 'The post of {role} is vacant.' 'Le poste de {role} est vacant.')
      #(#'city.note.voteYes' 'Council: {what} adopted, {yes} for, {no} against.' 'Conseil : {what} adopté, {yes} pour, {no} contre.')
      #(#'city.note.voteNo' 'Council: {what} rejected, {yes} for, {no} against.' 'Conseil : {what} rejeté, {yes} pour, {no} contre.')
      #(#'city.note.noClerk' 'Nobody at the town hall knows how to prepare the budget.' 'Personne à la mairie ne sait préparer le budget.')
      #(#'city.note.stalled' 'Works stopped for lack of cash: {project}.' 'Chantier arrêté faute de trésorerie : {project}.')
      #(#'city.note.projectDone' 'Works finished: {project}.' 'Chantier terminé : {project}.')
      #(#'city.note.projectStarted' 'Works start: {project}.' 'Début du chantier : {project}.')
      #(#'city.note.stateBudget' 'No budget voted in time: the prefect settled it and raised the property tax.' 'Pas de budget voté à temps : le préfet l''a réglé et a relevé la taxe foncière.')
      #(#'city.note.goldenRuleBroken' 'The {year} accounts break the golden rule.' 'Les comptes {year} ne respectent pas la règle d''or.')
      #(#'city.note.defection' '{name} leaves the majority.' '{name} quitte la majorité.')
      #(#'city.note.session' 'Council session.' 'Séance du conseil municipal.')
      #(#'city.note.rumour' 'Word goes round that {topic} is going badly.' 'Le bruit court que ça va mal : {topic}.')
      #(#'city.note.favouritism' 'People talk of favouritism at the town hall.' 'On parle de favoritisme à la mairie.')
      #(#'city.note.expired' '{title}: handled by default ({choice}).' '{title} : traité par défaut ({choice}).')
      #(#'city.note.dossier' 'New dossier: {title}.' 'Nouveau dossier : {title}.')
      #(#'city.note.end.completed' 'End of the game: terms completed.' 'Fin de la partie : mandats achevés.')
      #(#'city.note.end.defeated' 'End of the game: defeated at the election.' 'Fin de la partie : battu aux élections.')
      #(#'city.note.end.trusteeship' 'End of the game: the budget is under State trusteeship.' 'Fin de la partie : budget sous tutelle de l''État.')
      #(#'city.note.end.desert' 'End of the game: the village is deserted.' 'Fin de la partie : le village est vide.')
      #(#'city.note.election' 'Municipal election: {share} % for your list, {seats} seats against {opposition}.' 'Élections municipales : {share} % pour votre liste, {seats} sièges contre {opposition}.')
      #(#'city.note.reelected' 'You are re-elected mayor.' 'Vous êtes réélu maire.')
      #(#'city.note.welcome' 'You are the mayor of {city} ({population} inhabitants).' 'Vous êtes maire de {city} ({population} habitants).')
      #(#'city.topic.cleanliness' 'cleanliness' 'la propreté')
      #(#'city.topic.safety' 'safety' 'la sécurité')
      #(#'city.topic.taxes' 'taxes' 'les impôts')
      #(#'city.topic.school' 'the school' 'l''école')
      #(#'city.topic.housing' 'housing' 'le logement')
      #(#'city.topic.transport' 'roads and transport' 'les routes')
      #(#'city.topic.jobs' 'jobs and shops' 'l''emploi et les commerces')
      #(#'city.topic.living' 'quality of life' 'le cadre de vie')
      #(#'city.topic.integrity' 'integrity' 'l''intégrité')
      #(#'city.topic.health' 'health' 'la santé')
      #(#'city.topic.budget' 'the budget' 'le budget')
      #(#'city.topic.loan' 'the loan' 'l''emprunt')
      #(#'city.role.mayor' 'mayor' 'maire')
      #(#'city.role.deputy' 'deputy' 'adjoint')
      #(#'city.role.councillor' 'councillor' 'conseiller')
      #(#'city.role.clerk' 'town clerk' 'secrétaire de mairie')
      #(#'city.role.technician' 'technician' 'agent technique')
      #(#'city.role.roadworker' 'road worker' 'cantonnier')
      #(#'city.role.schoolAssistant' 'school assistant' 'agent d''école')
      #(#'city.role.cook' 'canteen cook' 'cuisinier')
      #(#'city.role.former' 'former' 'ancien')
      #(#'city.project.schoolRenovation' 'school renovation' 'rénovation de l''école')
      #(#'city.project.bakery' 'bakery premises' 'murs de la boulangerie')
      #(#'city.project.churchRoof' 'church roof' 'toit de l''église')
      #(#'city.project.roadsProgram' 'road programme' 'programme de voirie')
      #(#'city.project.healthCentre' 'health centre' 'maison de santé')
      #(#'city.project.pitch' 'football pitch' 'terrain de foot')
      #(#'city.project.nursery' 'nursery' 'crèche')
      #(#'city.project.parking' 'station car park' 'parking de la gare')
      #(#'city.project.bikeLanes' 'cycle lanes' 'pistes cyclables')
      #(#'city.project.sportsHall' 'sports hall roof' 'toit du gymnase')
      #(#'city.project.mill' 'old mill' 'vieux moulin')
      #(#'city.project.stadium' 'stadium renovation' 'rénovation du stade')
      #(#'city.project.housingRehab' 'housing restoration' 'réhabilitation des logements')
      #(#'city.project.cemetery' 'cemetery extension' 'extension du cimetière')
      #(#'city.project.shop' 'village shop' 'commerce multiservice')
      #(#'city.project.waterNetwork' 'water network' 'réseau d''eau')
      #(#'city.hint.signBook' 'open the signature book and decide on a dossier (Enter on it).' 'ouvrez le parapheur et tranchez un dossier (Entrée dessus).')
      #(#'city.hint.budget' 'have the budget voted before week 15 (Town hall menu).' 'faites voter le budget avant la semaine 15 (menu Mairie).')
      #(#'city.hint.school' 'the school needs 26 pupils: bring families back.' 'l''école a besoin de 26 élèves : faites revenir des familles.')
      #(#'city.hint.project' 'finish a first project: the village must see its mayor act.' 'menez un premier chantier à bout : le village doit voir son maire agir.')
      #(#'city.hint.country' 'the country moves too: lobby against a law or join the mayors'' association (Country menu).' 'le pays bouge aussi : faites pression contre une loi ou adhérez à l''association des maires (menu Pays).')
      #(#'city.line.property' 'Property tax' 'Taxe foncière')
      #(#'city.line.secondHomes' 'Second homes tax' 'Taxe sur les résidences secondaires')
      #(#'city.line.business' 'Business tax' 'Taxe économique')
      #(#'city.line.grant' 'State grant' 'Dotation de l''État')
      #(#'city.line.canteen' 'School meals' 'Cantine')
      #(#'city.line.hall' 'Village hall rental' 'Location de la salle')
      #(#'city.line.otherRevenue' 'Other revenue' 'Autres recettes')
      #(#'city.line.totalRevenue' 'Operating revenue' 'Recettes de fonctionnement')
      #(#'city.line.staff' 'Staff' 'Personnel')
      #(#'city.line.maintenance' 'Maintenance' 'Entretien')
      #(#'city.line.general' 'General charges' 'Charges générales')
      #(#'city.line.subsidies' 'Subsidies to associations' 'Subventions aux associations')
      #(#'city.line.intercommunal' 'Intercommunal bodies' 'Syndicats intercommunaux')
      #(#'city.line.interest' 'Interest on debt' 'Intérêts de la dette')
      #(#'city.line.otherExpense' 'Other expenses' 'Autres dépenses')
      #(#'city.line.totalExpenses' 'Operating expenses' 'Dépenses de fonctionnement')
      #(#'city.line.gross' 'Gross savings' 'Épargne brute')
      #(#'city.line.capital' 'Capital repaid' 'Capital remboursé')
      #(#'city.line.net' 'Net savings' 'Épargne nette')
      #(#'city.line.debt' 'Debt' 'Dette')
      #(#'city.line.debtYears' 'Years to repay the debt' 'Capacité de désendettement (ans)')
      #(#'city.line.cash' 'Cash' 'Trésorerie')
      #(#'city.month.1' 'January' 'janvier') #(#'city.month.2' 'February' 'février') #(#'city.month.3' 'March' 'mars')
      #(#'city.month.4' 'April' 'avril') #(#'city.month.5' 'May' 'mai') #(#'city.month.6' 'June' 'juin')
      #(#'city.month.7' 'July' 'juillet') #(#'city.month.8' 'August' 'août') #(#'city.month.9' 'September' 'septembre')
      #(#'city.month.10' 'October' 'octobre') #(#'city.month.11' 'November' 'novembre') #(#'city.month.12' 'December' 'décembre')
    )
  ]
  "roles of the figures (not on the council or the staff)"
  CityTexts class >> figureRoles [
    ^#(#(#teacher 'teacher' 'institutrice') #(#farmer 'farmer' 'agriculteur') #(#hunters 'hunters'' president' 'président de la chasse')
       #(#baker 'baker' 'boulanger') #(#cafe 'café owner' 'patron du café') #(#newcomers 'newcomers'' spokesman' 'porte-parole des nouveaux')
       #(#parents 'parents'' association' 'association des parents') #(#retirees 'senior club' 'club des aînés')
       #(#correspondent 'newspaper correspondent' 'correspondant du journal') #(#subprefect 'sub-prefect' 'sous-préfet')
       #(#banker 'banker' 'banquier') #(#developer 'developer' 'promoteur')
       #(#shopkeeper 'shopkeepers'' union' 'union des commerçants') #(#clubPresident 'football club president' 'président du club de foot')
       #(#residents 'residents'' association' 'association des riverains') #(#landlord 'social landlord' 'bailleur social')
       #(#editor 'editor of the local paper' 'rédacteur en chef du journal')
       #(#environmentalists 'environmental association' 'association environnementale') #(#employer 'main employer' 'principal employeur')
       #(#candidate 'candidate' 'candidat'))
  ]
  CityTexts class >> install [
    self entries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    self figureRoles do: [:e | I18n registerMessage: ('city.role.' , (e at: 1)) asSymbol english: (e at: 2) french: (e at: 3)].
    CityEventCatalog textEntries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    City economyTexts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    City nationTexts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    City largeTexts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    City metroTexts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    City warTexts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    City originTexts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    City worldTexts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    CityArtTexts all do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    CityExport texts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    CityAdviserDialogue texts do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)].
    CityAdviser registerTexts.
    I18n register: #'app.cityhall' english: 'City Hall' french: 'Hôtel de Ville'.
    I18n register: #'app.category.games' english: 'Games' french: 'Jeux'.
    I18n register: #'city.menu.game' english: 'Game' french: 'Partie'.
    I18n register: #'city.menu.townHall' english: 'Town hall' french: 'Mairie'.
    I18n register: #'city.menu.field' english: 'Field' french: 'Terrain'.
    I18n register: #'city.menu.politics' english: 'Politics' french: 'Politique'.
    I18n register: #'city.menu.country' english: 'Country' french: 'Pays'.
    #(#(#openIso 'View from above (drawing)' 'Vue du ciel (dessin)') #(#openSkyline 'Skyline (drawing)' 'Silhouette de la ville (dessin)')
      #(#openArms 'Heraldry: the coat of arms (drawing)' 'Héraldique : le blason (dessin)') #(#openFrontPage 'Newspaper front page (drawing)' 'Une du journal (dessin)')
      #(#openPoster 'Giant campaign poster (drawing)' 'Grande affiche de campagne (dessin)') #(#openLeaflet 'Doorstep leaflet (drawing)' 'Tract de campagne (dessin)')
      #(#newSandbox 'Create a town (sandbox)…' 'Créer une ville (bac à sable)…') #(#newAfterScandal 'Life after the scandal: new game' 'Lendemain du scandale : nouvelle partie')
      #(#nextWeek 'Next week' 'Semaine suivante') #(#nextMonth 'Four weeks' 'Quatre semaines') #(#newGame 'New game' 'Nouvelle partie')
      #(#saveGame 'Save…' 'Enregistrer…') #(#loadGame 'Open…' 'Ouvrir…') #(#submitBudget 'Vote the budget' 'Voter le budget')
      #(#borrow 'Borrow…' 'Emprunter…') #(#hire 'Hire…' 'Recruter…') #(#delegate 'Delegate…' 'Déléguer…')
      #(#dismiss 'Dismiss…' 'Licencier…') #(#negotiate 'Negotiate with the union…' 'Négocier avec le syndicat…')
      #(#newTown 'Small town: new game' 'Bourg : nouvelle partie') #(#zoning 'Zoning plan…' 'Plan d''urbanisme…')
      #(#socialHousing 'Order social housing…' 'Commander des logements sociaux…')
      #(#promise 'Promise…' 'Promettre…') #(#merge 'Merge with a list…' 'Fusionner avec une liste…')
      #(#bargain 'Bargain with a councillor…' 'Négocier avec un élu…') #(#respond 'Answer an affair…' 'Répondre à une affaire…')
      #(#pressConference 'Press conference…' 'Conférence de presse…') #(#protect 'Place under protection…' 'Mettre sous protection…')
      #(#staffing 'Set staff levels…' 'Fixer les effectifs…') #(#newMid 'Mid-size town: new game' 'Ville moyenne : nouvelle partie')
      #(#survey 'Poll (15 k€)' 'Sondage (15 k€)')
      #(#newLarge 'Large city: new game' 'Grande ville : nouvelle partie') #(#newMine 'Mine town: new game' 'Mine : nouvelle partie')
      #(#tram 'Tram…' 'Tramway…') #(#consult 'Neighbourhoods: consult a council…' 'Quartiers : consulter un conseil…')
      #(#director 'Satellites: appoint a director…' 'Satellites : nommer un directeur…') #(#reconvert 'Reconversion…' 'Reconversion…')
      #(#newMetro 'Metropolis presidency: new game' 'Présidence de métropole : nouvelle partie') #(#directive 'Metropolis: directives…' 'Métropole : directives…')
      #(#centreShare 'Investment: the central city''s share…' 'Investissements : part de la ville-centre…')
      #(#rentControl 'Planning: control rents (or not)' 'Urbanisme : encadrer les loyers (ou non)') #(#metroStrategy 'Attractiveness or neighbourhoods…' 'Attractivité ou quartiers…')
      #(#baronDeal 'Barons: a deal with a mayor…' 'Barons : accord avec un maire…') #(#crisisCell 'Manage the crisis (crisis cell)' 'Gérer la crise (cellule de crise)')
      #(#openMap 'Town map (drawing)' 'Plan de la ville (dessin)') #(#exportBudget 'Budget in the spreadsheet' 'Budget dans le tableur')
      #(#exportProgramme 'Programme book (outline)' 'Cahier du programme (plan)') #(#exportAgenda 'Agenda (iCalendar)…' 'Agenda (iCalendar)…')
      #(#exportSvg 'Export the map as SVG…' 'Exporter le plan en SVG…')
      #(#askAdviser 'Ask the chief of staff…' 'Demander au directeur de cabinet…')
      #(#toggleLlm 'Language model for the advisers (on or off)' 'Modèle de langue des conseillers (activer ou non)')
      #(#installMod 'Install a mod (new game)…' 'Installer une extension (nouvelle partie)…')
      #(#newHomeFront 'Home front: new game (war, explicit option)…' 'Arrière : nouvelle partie (guerre, option explicite)…')
      #(#stance 'Opposition, exile or collaboration: your stance…' 'Opposition, exil ou collaboration : votre position…')
      #(#refugees 'War: take in refugees…' 'Guerre : accueillir des réfugiés…') #(#shelters 'Maintain the shelters (300 k€ a year)' 'Entretenir les abris (300 k€ par an)')
      #(#justice 'Transitional justice: purge or amnesty…' 'Justice transitionnelle : épuration ou amnistie…')
      #(#oldDebts 'Debts of the old regime…' 'Dettes de l''ancien régime…') #(#rebuild 'How to rebuild…' 'Manière de reconstruire…')
      #(#lobby 'Lobby on a law…' 'Faire pression sur une loi…') #(#association 'Mayors'' association' 'Association des maires')
      #(#mergerPartner 'Grouping: partners…' 'Intercommunalité : partenaires…') #(#mergerSeats 'Seats offered…' 'Sièges proposés…')
      #(#mergerCompetence 'Competences transferred…' 'Compétences transférées…') #(#mergerTax 'Harmonised rate…' 'Taux harmonisé…')
      #(#mergerSign 'Propose the agreement' 'Proposer l''accord')
      #(#meet 'Meet a group…' 'Rencontrer un groupe…') #(#visit 'Visit a hamlet…' 'Visiter un hameau…') #(#audit 'Order an audit…' 'Commander un audit…'))
      do: [:e | (I18n sources includesKey: (e at: 3)) ifFalse: [
        I18n register: ('city.action.' , (e at: 1)) asSymbol english: (e at: 2) french: (e at: 3)]]
  ]
]

Eval [
  CityTexts install.
  Smalltalk at: 'cityhall' put: CityHallCommand new.
  Application register: CityHallTool
]

"requires: Application Array City CityAdviser CityAdviserDialogue CityArtTexts CityDrawing CityError
  CityEventCatalog CityExport CityHallSettings CityInfo CityMerger CityMetro CityMod CityOptions CityOrigin
  CityReplay CitySave CitySim CityText CityWorld Command Constraint Decision Delay Desktop Error Fs Horizontal
  I18n ListView Object OrderedCollection OutlineTool RunError Sha256 SheetTool Smalltalk StatusBar String Utf8
  VecView Vertical WriteStream"
