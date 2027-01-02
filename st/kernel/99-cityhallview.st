"City Hall (epic #734), step 15: the town's own screen and the pictures in the desktop.
 - CityScreens, screen #view: where the town comes from, its arms, its skyline, the town from above,
   the faces of the council; outlines in Braille cells here, in pixels in the picture windows.
 - CityIsoView: the isometric town in a window. + and - zoom (town, district, block, street), the
   arrows change district, h moves the hour. It keeps one CityIso, so only the districts that changed
   are drawn up again.
 - CityHallTool opens the pictures (menu Outils, or Enter on a line of the screen)."

CityScreens extend [
  "a list of words, separated by commas"
  listed: someWords [ ^someWords inject: '' into: [:s :w | s isEmpty ifTrue: [w] ifFalse: [s , ', ' , w]] ]
  viewScreen [
    | o |
    self header.
    o := CityArt originOf: city.
    self add: (self t: #'city.ui.view' with: {#name -> city name. #relief -> (self t: ('city.relief.' , o relief) asSymbol with: {#river -> o river}).
      #culture -> (self t: ('city.culture.' , o culture) asSymbol). #profile -> (self t: ('city.profile.' , o profile) asSymbol)}).
    self add: (self t: #'city.ui.past' with: {#list -> (self listed: (o eras collect: [:e | (self t: ('city.era.' , e first) asSymbol) , ' (' , (e at: 2) printString , ')']))}).
    o employers isEmpty ifFalse: [
      self add: (self t: #'city.ui.employers' with: {#list -> (self listed: (o employers collect: [:e | e first]))})].
    self add: (self t: #'city.ui.arms' with: {#text -> (CityArms of: city) blazon}) action: #(#picture #arms).
    (CityLogo isUsedBy: city) ifTrue: [self add: (self t: #'city.ui.logo') action: #(#picture #logo)].
    self add: ''.
    self add: (self t: #'city.ui.skyline') action: #(#picture #skyline).
    ((CitySkyline of: city) brailleColumns: 60 rows: 5) do: [:l | self add: l action: #(#picture #skyline)].
    self add: (self t: #'city.ui.iso') action: #(#picture #iso).
    (((CityIso on: city) scene: #town) brailleColumns: 60 rows: 14) do: [:l | self add: l action: #(#picture #iso)].
    self add: ''.
    city media isEmpty ifFalse: [self add: (self t: #'city.ui.frontPage') action: #(#picture #frontPage)].
    self add: (self t: #'city.ui.poster') action: #(#picture #poster).
    self add: (self t: #'city.ui.leaflet') action: #(#picture #leaflet).
    self add: ''.
    self add: (self t: #'city.ui.faces').
    city councillors do: [:p | p isNil ifFalse: [
      self add: '  ' , (CityFormat pad: p name to: 24) , (self t: ('city.role.' , p role) asSymbol) action: {#picture. #face. p id}]]
  ]
]

"the town from above, in a window"
VecView subclass: CityIsoView [
  | iso zoom district |
  CityIsoView class >> on: aCity [ ^self new setCity: aCity; yourself ]
  setCity: aCity [ iso := CityIso on: aCity. zoom := 1. district := 1. self refresh ]
  iso [ ^iso ]
  zoom [ ^CityIso zooms at: zoom ]
  district [ ^district ]
  canFocus [ ^true ]
  refresh [ self scene: (iso scene: self zoom district: district). self redraw ]
  handleKey: ev [
    | k |
    k := Key code: ev.
    k = $+ value ifTrue: [zoom := zoom + 1 min: 4. self refresh. ^true].
    k = $- value ifTrue: [zoom := zoom - 1 max: 1. self refresh. ^true].
    k = Key right ifTrue: [district := district \\ iso districts + 1. self refresh. ^true].
    k = Key left ifTrue: [district := district - 2 \\ iso districts + 1. self refresh. ^true].
    k = $h value ifTrue: [iso hour: iso hour + 3. self refresh. ^true].
    ^false
  ]
]

CityHallTool extend [
  "the pictures are made when asked for; the town from above follows the game while it is open"
  openPicture: aKey [
    | v |
    v := aKey == #iso ifTrue: [CityIsoView on: self city] ifFalse: [VecView on: (self pictureOf: aKey)].
    self open: v title: self city name.
    ^v
  ]
  pictureOf: aKey [
    aKey == #arms ifTrue: [^(CityArms of: self city) scene].
    aKey == #logo ifTrue: [^CityLogo of: self city].
    aKey == #skyline ifTrue: [^CitySkyline of: self city].
    aKey == #frontPage ifTrue: [^CityPress frontPage: self city].
    aKey == #poster ifTrue: [^CityPress poster: self city].
    ^CityPress leaflet: self city
  ]
  openFace: anId [
    | p |
    p := self city person: anId.
    p isNil ifTrue: [^self].
    self open: (VecView on: (CityPortrait of: p in: self city)) title: p name
  ]
  "a new generated town: '12 village calm', each word may be left out"
  askSandbox [
    desktop prompt: (CityText at: #'city.ui.askSandbox') initial: self class defaultSeed printString , ' any any' then: [:s |
      [self setSim: (self class sandbox: s)] on: CityError do: [:e | status left: e messageText]]
  ]
  CityHallTool class >> sandbox: aString [
    | words o seed tier profile second third |
    words := aString substrings.
    (words size between: 1 and: 3) ifFalse: [^CityError signal: 'city: seed, size, times'].
    (words first size <= 9 and: [words first allSatisfy: [:ch | ch isDigit]]) ifFalse: [^CityError signal: 'city: the seed is a number'].
    seed := words first asNumber.
    second := words size > 1 ifTrue: [words at: 2] ifFalse: ['any']. third := words size > 2 ifTrue: [words at: 3] ifFalse: ['any'].
    tier := CityOptions tiers detect: [:t | t asString = second] ifNone: [^CityError signal: 'city: unknown size'].
    profile := third = 'any' ifTrue: [nil]
      ifFalse: [CityOptions profiles detect: [:t | t asString = third] ifNone: [^CityError signal: 'city: unknown profile']].
    o := CityOptions default startTier: tier; profile: profile; yourself.
    ^CitySim scenario: #sandbox seed: seed options: o
  ]
]

"requires: Array CityArms CityArt CityError CityFormat CityHallTool CityIso CityLogo CityOptions CityPortrait
  CityPress CityScreens CitySim CitySkyline CityText Key VecView"
