"Apprendre (epic #753), step 10: history.
 - HistEvent: a dated event of the corpus (year, optional month and day, negative years before
   J.-C.), its keywords, its place on the map, its source and its status: #checked (the date was
   found in the article cited), #provisional (to review) or #reviewed (by a person).
 - SourceNote: a sourced note on a period, grouping events.
 - SourceCorpus: the events and notes. Every date shown by the history tools is written by the
   corpus (dateTextOf:) from one of its events; the corpus grows with notes written by the language
   model from open sources, provisional until a person reviews them, and refused when a date
   contradicts the corpus or an event has no source.
 - HistDate: French date writing and the reading of a learner's year (1789, 52 av. J.-C., -52,
   XVIIIe siècle).
 - FactChecker: the years of a text, sentence by sentence, checked against the events the sentence
   names: supported, contradicted or unknown.
 - Timeline: multi-scale timelines (axis from the first to the last event shown, ticks by the
   scale) as console lines and vector scenes. DatedMap: the places of the events around a date.
 - HistDocument and DocumentStudy: a public-domain document, situated by questions whose answers are
   checked against the corpus.
 - EssayCorrector: an essay corrected on method and argument (by the model when there is one,
   otherwise by built-in checks), its facts checked against the corpus, and a correction that cites
   the corpus sources; a model comment whose dates are not the corpus's is dropped.
 - HistoryItem, OrderItem and HistoryGenerator: date and chronology questions.
 - HistoryCatalog: the history notions."

Object subclass: HistEvent [
  | id label year month day keywords place source note status |
  HistEvent class >> fromData: x [ ^self new setData: x ]
  "#(id 'label' year month day #('keyword'…) place 'source article' note)"
  setData: x [
    (x isArray and: [x size = 9]) ifFalse: [^LearnError signal: 'learn: an event has 9 fields'].
    ((x at: 1) isSymbol and: [(x at: 2) isString and: [(x at: 2) size between: 1 and: 120]]) ifFalse: [^LearnError signal: 'learn: bad event'].
    ((x at: 3) isInteger and: [((x at: 3) between: -3000 and: 2100) and: [(x at: 3) ~= 0]]) ifFalse: [^LearnError signal: 'learn: bad year'].
    ((x at: 4) isNil or: [(x at: 4) isInteger and: [(x at: 4) between: 1 and: 12]]) ifFalse: [^LearnError signal: 'learn: bad month'].
    ((x at: 5) isNil or: [(x at: 4) notNil and: [(x at: 5) isInteger and: [(x at: 5) between: 1 and: 31]]]) ifFalse: [^LearnError signal: 'learn: bad day'].
    (((x at: 6) isArray and: [(x at: 6) size between: 1 and: 4]) and: [(x at: 6) allSatisfy: [:k | k isString and: [k size between: 3 and: 40]]]) ifFalse: [^LearnError signal: 'learn: bad keywords'].
    ((x at: 8) isString and: [(x at: 8) size between: 3 and: 200]) ifFalse: [^LearnError signal: 'learn: an event needs a source'].
    id := x at: 1. label := x at: 2. year := x at: 3. month := x at: 4. day := x at: 5.
    keywords := (x at: 6) collect: [:k | k asLowercase].
    place := x at: 7. source := x at: 8. note := x at: 9. status := #provisional
  ]
  id [ ^id ]
  label [ ^label ]
  year [ ^year ]
  month [ ^month ]
  day [ ^day ]
  keywords [ ^keywords ]
  place [ ^place ]
  source [ ^source ]
  note [ ^note ]
  note: aSymbol [ note := aSymbol ]
  "#provisional until its date was found in its source (#checked) or a person reviewed it (#reviewed)"
  status [ ^status ]
  isReviewed [ ^status == #reviewed ]
  needsReview [ ^status == #provisional ]
  provisional [ status := #provisional ]
  checked [ status := #checked ]
  review [ status := #reviewed ]
  "a number that orders events in time"
  sortKey [ ^(year * 10000) + ((month ifNil: [0]) * 100) + (day ifNil: [0]) ]
  dateText [ ^HistDate year: year month: month day: day ]
  "the open source this event comes from"
  citation [ ^'Wikipédia (fr), « ' , source , ' »' ]
  "true when the lowercase text names this event"
  isNamedIn: aLowercaseText [ ^keywords anySatisfy: [:k | aLowercaseText includesSubstring: k] ]
  printOn: aStream [ aStream nextPutAll: 'HistEvent('; nextPutAll: id; nextPut: $) ]
]

Object subclass: SourceNote [
  | id title text events reviewed origin |
  SourceNote class >> id: i title: t text: x events: e [ ^self new setId: i title: t text: x events: e ]
  setId: i title: t text: x events: e [ id := i. title := t. text := x. events := e. reviewed := false. origin := #builtIn ]
  id [ ^id ]
  title [ ^title ]
  text [ ^text ]
  "the ids of its events"
  events [ ^events ]
  "written by a language model in every case: false until a person reviewed it"
  isReviewed [ ^reviewed ]
  origin [ ^origin ]
  fromModel [ origin := #model ]
  review [ reviewed := true ]
]

Object subclass: HistDate [
  HistDate class >> months [ ^#('janvier' 'février' 'mars' 'avril' 'mai' 'juin' 'juillet' 'août' 'septembre' 'octobre' 'novembre' 'décembre') ]
  "the French writing of a date: 14 juillet 1789, avril 1598, 52 av. J.-C."
  HistDate class >> year: y month: m day: d [
    | s |
    s := WriteStream on: String new.
    d isNil ifFalse: [s print: d. d = 1 ifTrue: [s nextPutAll: 'er']. s space].
    m isNil ifFalse: [s nextPutAll: (self months at: m); space].
    s nextPutAll: (self yearText: y).
    ^s contents
  ]
  HistDate class >> yearText: y [ ^y < 0 ifTrue: [y negated printString , ' av. J.-C.'] ifFalse: [y printString] ]
  "the century of a year: 18 for 1789, -1 for 52 av. J.-C."
  HistDate class >> centuryOf: y [ ^y > 0 ifTrue: [(y - 1) // 100 + 1] ifFalse: [((y negated - 1) // 100 + 1) negated] ]
  HistDate class >> romanValues [ ^{$M -> 1000. $D -> 500. $C -> 100. $L -> 50. $X -> 10. $V -> 5. $I -> 1} ]
  "the value of a Roman numeral (uppercase), or nil"
  HistDate class >> roman: aString [
    | total prev |
    (aString notEmpty and: [aString size <= 8]) ifFalse: [^nil].
    total := 0. prev := 0.
    aString reverse do: [:c | | v |
      v := (self romanValues detect: [:a | a key = c] ifNone: [^nil]) value.
      v < prev ifTrue: [total := total - v] ifFalse: [total := total + v. prev := v]].
    ^total
  ]
  HistDate class >> strip: prefixes from: s [
    | t |
    t := s.
    prefixes do: [:p | (t startsWith: p) ifTrue: [t := (t copyFrom: p size + 1 to: t size) trimSeparators]].
    ^t
  ]
  "a learner's answer: {#year. n}, {#century. n} (negative before J.-C.), or nil"
  HistDate class >> parseAnswer: aString [
    | s bc digits t |
    (aString isString and: [aString size between: 1 and: 60]) ifFalse: [^nil].
    s := aString trimSeparators asLowercase.
    bc := false.
    #('av. j.-c.' 'av j.-c.' 'av. j-c' 'av j-c' 'avant j.-c.' 'avant jésus-christ' 'av. jc' 'av jc' 'bc' 'bce') do: [:m |
      (s endsWith: m) ifTrue: [bc := true. s := (s copyFrom: 1 to: s size - m size) trimSeparators]].
    #('ap. j.-c.' 'apr. j.-c.' 'après j.-c.') do: [:m | (s endsWith: m) ifTrue: [s := (s copyFrom: 1 to: s size - m size) trimSeparators]].
    s := self strip: #('en l''an ' 'l''an ' 'en ' 'vers ' 'au ') from: s.
    "a century: XVIIIe siècle, 18e siècle"
    #(' siècle' 'siècle') do: [:m | (s endsWith: m) ifTrue: [s := (s copyFrom: 1 to: s size - m size) trimSeparators.
      #('ème' 'eme' 'er' 'e') do: [:e | (s endsWith: e) ifTrue: [s := s copyFrom: 1 to: s size - e size]].
      t := (s allSatisfy: [:c | c isDigit]) & s notEmpty ifTrue: [s asNumber] ifFalse: [self roman: s asUppercase].
      (t isNil or: [t < 1 or: [t > 21]]) ifTrue: [^nil].
      ^{#century. bc ifTrue: [t negated] ifFalse: [t]}]].
    "a century without the word: XVIIIe, 18e"
    #('ème' 'eme' 'er' 'e') do: [:e | | r |
      ((s endsWith: e) and: [s size > e size]) ifTrue: [
        r := s copyFrom: 1 to: s size - e size.
        t := (r allSatisfy: [:c | c isDigit]) ifTrue: [r asNumber] ifFalse: [self roman: r asUppercase].
        (t notNil and: [t between: 1 and: 21]) ifTrue: [^{#century. bc ifTrue: [t negated] ifFalse: [t]}]]].
    digits := (s notEmpty and: [s first = $-]) ifTrue: [bc := true. s copyFrom: 2 to: s size] ifFalse: [s].
    ((digits size between: 1 and: 4) and: [digits allSatisfy: [:c | c isDigit]]) ifFalse: [^nil].
    t := digits asNumber ifNil: [^nil].
    t = 0 ifTrue: [^nil].
    ^{#year. bc ifTrue: [t negated] ifFalse: [t]}
  ]
]

Object subclass: SourceCorpus [
  | events notes |
  SourceCorpus class >> maxEvents [ ^2000 ]
  SourceCorpus class >> empty [ ^self new setEvents: #() notes: #() ]
  SourceCorpus class >> builtIn [
    ^self new setEvents: (self eventData collect: [:x | | e |
      e := HistEvent fromData: x.
      (self uncertain includes: e id) ifFalse: [e checked].
      e]) notes: self noteData
  ]
  "built-in events whose date the cited article gives as debated: shown as to review. The date of
   every other one was looked up in its article (2027-01-02, docs/journal/apprendre.md)."
  SourceCorpus class >> uncertain [ ^#(#capet) ]
  "the built-in corpus with the reviews kept in a LearnerStore (key #reviewedNotes)"
  SourceCorpus class >> for: aStoreOrNil [
    | c ids |
    c := self builtIn.
    (aStoreOrNil isNil or: [(aStoreOrNil db includesKey: #reviewedNotes) not]) ifTrue: [^c].
    ids := aStoreOrNil db at: #reviewedNotes.
    (ids isKindOf: Array) ifTrue: [ids do: [:i | (c includesNote: i) ifTrue: [c review: i]]].
    ^c
  ]
  setEvents: e notes: n [
    events := Dictionary new. notes := Dictionary new.
    e do: [:x | self addEvent: x].
    n do: [:x | | note |
      note := SourceNote id: x first title: (x at: 2) text: (x at: 3) events: ((e select: [:v | v note == x first]) collect: [:v | v id]).
      notes at: note id put: note]
  ]
  addEvent: anEvent [
    (events includesKey: anEvent id) ifTrue: [^LearnError signal: 'learn: repeated event ' , anEvent id].
    events size >= SourceCorpus maxEvents ifTrue: [^LearnError signal: 'learn: corpus full'].
    events at: anEvent id put: anEvent
  ]
  "events in time order"
  events [ ^(events values asArray sort: [:a :b | a sortKey <= b sortKey]) asArray ]
  notes [ ^notes values asArray sort: [:a :b | a id <= b id] ]
  size [ ^events size ]
  at: anId [ ^events at: anId ifAbsent: [LearnError signal: 'learn: no event ' , anId printString] ]
  includes: anId [ ^events includesKey: anId ]
  includesNote: anId [ ^notes includesKey: anId ]
  noteAt: anId [ ^notes at: anId ifAbsent: [LearnError signal: 'learn: no note ' , anId printString] ]
  "the only way a date is written in the history tools"
  dateTextOf: anId [ | e | e := self at: anId. ^e dateText , (e needsReview ifTrue: [' (à relire)'] ifFalse: ['']) ]
  citationOf: anId [ ^(self at: anId) citation ]
  "the years of the corpus"
  years [ ^(events values collect: [:e | e year]) asSet ]
  eventsBetween: y1 and: y2 [ ^self events select: [:e | e year between: y1 and: y2] ]
  eventsOfNote: aNoteId [ ^(self noteAt: aNoteId) events collect: [:i | self at: i] ]
  "events named in a lowercase text"
  eventsNamedIn: aLowercaseText [ ^self events select: [:e | e isNamedIn: aLowercaseText] ]
  "a note written by the model from open sources: JSON
   {title, text, events: [{id, label, year, month, day, keywords, source}]}; every event needs a
   source, no date may contradict the corpus, the text may only hold dates of the corpus or of its
   events; accepted, it is provisional until review: answers the note or nil"
  extendFrom: aClient topic: aString [
    | req v note new |
    aClient isNil ifTrue: [^nil].
    req := LlmRequest
      system: 'Tu rédiges une fiche d''histoire à partir de sources ouvertes (Wikipédia, Gallica, Légifrance). Réponds uniquement par un objet JSON : {"title": "...", "text": "...", "events": [{"id": "identifiant-en-minuscules", "label": "...", "year": n, "month": n ou null, "day": n ou null, "keywords": ["mot"], "source": "titre de l''article source"}]}. Années négatives avant J.-C.'
      prompt: 'Sujet : ' , aString
      model: nil maxChars: 8000.
    v := [Json parse: (Explanation jsonPartOf: (aClient ask: req) text)] on: LlmError, JsonError do: [:e | ^nil].
    ^[self acceptNote: v topic: aString] on: LearnError do: [:e | nil]
  ]
  acceptNote: v topic: aString [
    | title text list new id checker |
    (v isKindOf: Dictionary) ifFalse: [^LearnError signal: 'learn: not a note'].
    title := v at: 'title' ifAbsent: [nil]. text := v at: 'text' ifAbsent: [nil]. list := v at: 'events' ifAbsent: [nil].
    ((title isString and: [title size between: 1 and: 120]) and: [(text isString and: [text size between: 1 and: 3000]) and: [list isArray and: [list size between: 1 and: 30]]])
      ifFalse: [^LearnError signal: 'learn: bad note'].
    id := ('model-' , (notes size + 1) printString) asSymbol.
    new := list collect: [:x | | ev |
      (x isKindOf: Dictionary) ifFalse: [^LearnError signal: 'learn: bad event'].
      ev := HistEvent fromData: {((x at: 'id' ifAbsent: ['']) ifNil: ['']) asSymbol. x at: 'label' ifAbsent: [nil]. x at: 'year' ifAbsent: [nil].
        x at: 'month' ifAbsent: [nil]. x at: 'day' ifAbsent: [nil]. ((x at: 'keywords' ifAbsent: [nil]) isArray ifTrue: [(x at: 'keywords') asArray] ifFalse: [nil]). nil. x at: 'source' ifAbsent: [nil]. id}.
      (Notion new checkId: ev id) ifFalse: [^LearnError signal: 'learn: bad event id'].
      "the same event named with another date contradicts the corpus"
      (events at: ev id ifAbsent: [nil]) ifNotNil: [:old | old year = ev year ifFalse: [^LearnError signal: 'learn: contradicts ' , old id]].
      (self events anySatisfy: [:old | old label = ev label and: [old year ~= ev year]]) ifTrue: [^LearnError signal: 'learn: contradicts the corpus'].
      ev provisional.
      ev].
    new := new reject: [:ev | events includesKey: ev id].
    "the note's text: only dates of the corpus or of its own events"
    checker := FactChecker corpus: self extra: new.
    (checker isClean: text) ifFalse: [^LearnError signal: 'learn: a date of the note is not in the corpus'].
    new do: [:ev | self addEvent: ev].
    ^notes at: id put: ((SourceNote id: id title: title text: text events: (new collect: [:ev | ev id])) fromModel; yourself)
  ]
  "a person reviewed a note: it and its events are no longer provisional"
  review: aNoteId [ | n | n := self noteAt: aNoteId. n review. n events do: [:i | (self at: i) review]. ^n ]
  SourceCorpus class >> noteData [
    ^#(#(#antiquity 'Rome et la Gaule' 'La conquête de la Gaule par César s''achève à Alésia ; la Gaule romaine dure jusqu''à la fin de l''Empire romain d''Occident.')
       #(#'middle-ages' 'Le Moyen Âge' 'Des royaumes francs aux Capétiens : l''empire de Charlemagne est partagé, la dynastie capétienne s''installe, les croisades commencent, la peste noire frappe l''Europe.')
       #(#'modern-times' 'Les Temps modernes' 'Grandes découvertes, guerres d''Italie, guerres de Religion, puis affirmation de la monarchie absolue.')
       #(#revolution 'La Révolution et l''Empire' 'La monarchie absolue s''effondre ; la souveraineté nationale et les droits de l''homme sont proclamés, puis Napoléon fonde l''Empire.')
       #(#'nineteenth' 'Le XIXe siècle' 'La République s''enracine : abolition de l''esclavage, école gratuite, laïque et obligatoire, séparation des Églises et de l''État.')
       #(#'world-wars' 'Les guerres mondiales' 'Deux guerres totales et la crise des années trente bouleversent l''Europe et le monde.')
       #(#'after-1945' 'Le monde depuis 1945' 'Construction européenne, Ve République, décolonisation, fin de la guerre froide.'))
  ]
  "#(id 'label' year month day #('keywords') place 'Wikipédia article' note)"
  SourceCorpus class >> eventData [
    ^#(#(#alesia 'Bataille d''Alésia' -52 nil nil #('alésia' 'alesia' 'vercingétorix') #alesia 'Siège d''Alésia' #antiquity)
       #(#'fall-of-rome' 'Fin de l''Empire romain d''Occident' 476 9 nil #('empire romain d''occident' 'romulus augustule') nil 'Déclin de l''Empire romain d''Occident' #antiquity)
       #(#charlemagne 'Couronnement impérial de Charlemagne' 800 12 25 #('charlemagne') nil 'Charlemagne' #'middle-ages')
       #(#verdun 'Traité de Verdun' 843 8 nil #('traité de verdun' 'partage de verdun') #verdun 'Traité de Verdun' #'middle-ages')
       #(#capet 'Avènement d''Hugues Capet' 987 7 3 #('hugues capet' 'capétien') nil 'Hugues Capet' #'middle-ages')
       #(#hastings 'Bataille d''Hastings' 1066 10 14 #('hastings' 'guillaume le conquérant') nil 'Bataille d''Hastings' #'middle-ages')
       #(#clermont 'Appel de Clermont à la croisade' 1095 11 27 #('clermont' 'première croisade') #clermont 'Première croisade' #'middle-ages')
       #(#bouvines 'Bataille de Bouvines' 1214 7 27 #('bouvines') #bouvines 'Bataille de Bouvines' #'middle-ages')
       #(#'black-death' 'Arrivée de la peste noire à Marseille' 1347 11 nil #('peste noire' 'grande peste') #marseille 'Peste noire' #'middle-ages')
       #(#orleans 'Jeanne d''Arc délivre Orléans' 1429 5 8 #('orléans' 'jeanne d''arc') #orleans 'Jeanne d''Arc' #'middle-ages')
       #(#constantinople 'Prise de Constantinople' 1453 5 29 #('constantinople') nil 'Chute de Constantinople' #'middle-ages')
       #(#columbus 'Christophe Colomb atteint l''Amérique' 1492 10 12 #('colomb' 'amérique') nil 'Christophe Colomb' #'modern-times')
       #(#marignan 'Bataille de Marignan' 1515 9 13 #('marignan') nil 'Bataille de Marignan' #'modern-times')
       #(#'villers-cotterets' 'Ordonnance de Villers-Cotterêts' 1539 8 nil #('villers-cotterêts' 'villers-cotterets') #'villers-cotterets' 'Ordonnance de Villers-Cotterêts' #'modern-times')
       #(#'saint-barthelemy' 'Massacre de la Saint-Barthélemy' 1572 8 24 #('saint-barthélemy' 'saint-barthelemy') #paris 'Massacre de la Saint-Barthélemy' #'modern-times')
       #(#nantes 'Édit de Nantes' 1598 4 nil #('édit de nantes' 'edit de nantes') #nantes 'Édit de Nantes' #'modern-times')
       #(#'henri-iv' 'Assassinat d''Henri IV' 1610 5 14 #('henri iv' 'ravaillac') #paris 'Assassinat d''Henri IV' #'modern-times')
       #(#'louis-xiv-reign' 'Début du règne personnel de Louis XIV' 1661 3 9 #('règne personnel') nil 'Louis XIV' #'modern-times')
       #(#fontainebleau 'Révocation de l''édit de Nantes' 1685 10 18 #('révocation' 'fontainebleau') #fontainebleau 'Édit de Fontainebleau' #'modern-times')
       #(#'louis-xiv-death' 'Mort de Louis XIV' 1715 9 1 #('mort de louis xiv') #versailles 'Louis XIV' #'modern-times')
       #(#'us-independence' 'Déclaration d''indépendance des États-Unis' 1776 7 4 #('indépendance des états-unis' 'indépendance américaine') nil 'Déclaration d''indépendance des États-Unis' #revolution)
       #(#bastille 'Prise de la Bastille' 1789 7 14 #('bastille') #paris 'Prise de la Bastille' #revolution)
       #(#ddhc 'Déclaration des droits de l''homme et du citoyen' 1789 8 26 #('droits de l''homme' 'ddhc') #versailles 'Déclaration des droits de l''homme et du citoyen de 1789' #revolution)
       #(#'republic-1' 'Abolition de la royauté' 1792 9 21 #('abolition de la royauté' 'première république') #paris 'Proclamation de l''abolition de la royauté' #revolution)
       #(#sacre 'Sacre de Napoléon Ier' 1804 12 2 #('sacre de napoléon' 'sacre') #paris 'Sacre de Napoléon Ier' #revolution)
       #(#waterloo 'Bataille de Waterloo' 1815 6 18 #('waterloo') nil 'Bataille de Waterloo' #revolution)
       #(#slavery 'Abolition de l''esclavage' 1848 4 27 #('esclavage') #paris 'Décret d''abolition de l''esclavage du 27 avril 1848' #'nineteenth')
       #(#'republic-3' 'Proclamation de la IIIe République' 1870 9 4 #('iiie république' 'troisième république') #paris 'Proclamation de la République française du 4 septembre 1870' #'nineteenth')
       #(#ferry 'Loi Ferry sur l''école obligatoire et laïque' 1882 3 28 #('ferry' 'école obligatoire') nil 'Lois Jules Ferry' #'nineteenth')
       #(#laicite 'Loi de séparation des Églises et de l''État' 1905 12 9 #('séparation des églises' 'laïcité') #paris 'Loi de séparation des Églises et de l''État' #'nineteenth')
       #(#'ww1' 'L''Allemagne déclare la guerre à la France' 1914 8 3 #('première guerre mondiale' 'grande guerre') nil 'Chronologie de la France pendant la Première Guerre mondiale' #'world-wars')
       #(#armistice 'Armistice de Rethondes' 1918 11 11 #('armistice' 'rethondes') #compiegne 'Armistice de 1918' #'world-wars')
       #(#crash 'Krach de Wall Street' 1929 10 24 #('krach' 'wall street' 'jeudi noir') nil 'Krach de 1929' #'world-wars')
       #(#matignon 'Accords de Matignon' 1936 6 nil #('matignon' 'front populaire') #paris 'Accords de Matignon (1936)' #'world-wars')
       #(#'ww2' 'Invasion de la Pologne' 1939 9 1 #('seconde guerre mondiale' 'pologne') nil 'Invasion de la Pologne' #'world-wars')
       #(#'women-vote' 'Droit de vote des femmes' 1944 4 21 #('vote des femmes' 'droit de vote') nil 'Droit de vote des femmes en France' #'world-wars')
       #(#overlord 'Débarquement de Normandie' 1944 6 6 #('débarquement' 'normandie') #normandie 'Débarquement de Normandie' #'world-wars')
       #(#capitulation 'Capitulation de l''Allemagne' 1945 5 8 #('capitulation' '8 mai') nil 'Capitulation de l''Allemagne nazie' #'world-wars')
       #(#rome 'Traité de Rome' 1957 3 25 #('traité de rome') nil 'Traité de Rome' #'after-1945')
       #(#'fifth-republic' 'Constitution de la Ve République' 1958 10 4 #('ve république' 'cinquième république') #paris 'Constitution française du 4 octobre 1958' #'after-1945')
       #(#evian 'Accords d''Évian' 1962 3 18 #('évian' 'evian') #evian 'Accords d''Évian' #'after-1945')
       #(#moon 'Premiers pas sur la Lune' 1969 7 nil #('lune' 'apollo') nil 'Apollo 11' #'after-1945')
       #(#berlin 'Chute du mur de Berlin' 1989 11 9 #('mur de berlin') nil 'Chute du mur de Berlin' #'after-1945')
       #(#maastricht 'Traité de Maastricht' 1992 2 7 #('maastricht') nil 'Traité de Maastricht' #'after-1945'))
  ]
]

"years of a text checked against the events each sentence names"
Object subclass: FactChecker [
  | corpus extra |
  FactChecker class >> corpus: c [ ^self corpus: c extra: #() ]
  FactChecker class >> corpus: c extra: e [ ^self new setCorpus: c extra: e ]
  setCorpus: c extra: e [ corpus := c. extra := e ]
  events [ ^corpus events , extra asArray ]
  "sentences, with 'av. J.-C.' kept whole"
  sentencesOf: aString [
    | s out cur |
    s := self markBeforeChrist: aString.
    #('ap. j.-c.' 'apr. j.-c.') do: [:m | s := Units replace: m with: ' ' in: s].
    out := OrderedCollection new. cur := WriteStream on: String new.
    s do: [:c | (c = $. or: [c = $! or: [c = $? or: [c = $; or: [c = (Character value: 10)]]]])
      ifTrue: [out add: cur contents. cur := WriteStream on: String new]
      ifFalse: [cur nextPut: c]].
    out add: cur contents.
    ^(out reject: [:x | x trimSeparators isEmpty]) asArray
  ]
  "the lowercase text with 'av. J.-C.' as one word; its final point ends the sentence only when a
   capital follows in the original"
  markBeforeChrist: original [
    | lower out i n |
    lower := original asLowercase.
    lower size = original size ifFalse: [^lower].
    out := WriteStream on: String new. i := 1. n := lower size.
    [i <= n] whileTrue: [| m |
      m := #('av. j.-c.' 'avant j.-c.' 'av j.-c.' 'av. jc') detect: [:x | i + x size - 1 <= n and: [(lower copyFrom: i to: i + x size - 1) = x]] ifNone: [nil].
      m isNil
        ifTrue: [out nextPut: (lower at: i). i := i + 1]
        ifFalse: [| j ends |
          j := i + m size.
          [j <= n and: [(original at: j) = $ ]] whileTrue: [j := j + 1].
          ends := j > n or: [(original at: j) isUppercase or: [(original at: j) value = 16rC3 and: [j < n and: [(original at: j + 1) value < 16rA0]]]].
          out nextPutAll: (ends ifTrue: [' avjc. '] ifFalse: [' avjc ']).
          i := i + m size]].
    ^out contents
  ]
  "the years of a sentence: numbers of 3 or 4 digits, or any number followed by avjc"
  yearsOf: aSentence [
    | out i n |
    out := OrderedCollection new. i := 1. n := aSentence size.
    [i <= n] whileTrue: [
      (aSentence at: i) isDigit
        ifTrue: [| j v rest |
          j := i.
          [j <= n and: [(aSentence at: j) isDigit]] whileTrue: [j := j + 1].
          v := (aSentence copyFrom: i to: j - 1) asNumber.
          rest := (aSentence copyFrom: j to: (j + 5 min: n)) trimSeparators.
          (rest startsWith: 'avjc')
            ifTrue: [out add: v negated]
            ifFalse: [(j - i between: 3 and: 4) ifTrue: [out add: v]].
          i := j]
        ifFalse: [i := i + 1]].
    ^out asArray
  ]
  "{sentence. year. verdict. event} for every year of the text: #supported when the sentence names an
   event of that year, #contradicted when it names events of the corpus and none has that year,
   #unknown otherwise"
  check: aString [
    | out |
    out := OrderedCollection new.
    (self sentencesOf: aString) do: [:s | | named |
      named := self events select: [:e | e isNamedIn: s].
      (self yearsOf: s) do: [:y | | hit |
        hit := named detect: [:e | e year = y] ifNone: [nil].
        hit notNil
          ifTrue: [out add: {s trimSeparators. y. #supported. hit}]
          ifFalse: [named isEmpty
            ifTrue: [out add: {s trimSeparators. y. #unknown. (self events detect: [:e | e year = y] ifNone: [nil])}]
            ifFalse: [out add: {s trimSeparators. y. #contradicted. named first}]]]].
    ^out asArray
  ]
  "true when every year of the text is the date of a named event of the corpus (or, without a named
   event, a year of the corpus)"
  isClean: aString [ ^(self check: aString) allSatisfy: [:c | (c at: 3) == #supported or: [(c at: 3) == #unknown and: [(c at: 4) notNil]]] ]
]

"a timeline at the scale of its span"
Object subclass: Timeline [
  | corpus events |
  Timeline class >> corpus: c from: y1 to: y2 [ ^self new setCorpus: c events: (c eventsBetween: y1 and: y2) ]
  Timeline class >> corpus: c note: aNoteId [ ^self new setCorpus: c events: ((c eventsOfNote: aNoteId) asArray sort: [:a :b | a sortKey <= b sortKey]) ]
  setCorpus: c events: e [
    e isEmpty ifTrue: [^LearnError signal: 'learn: no event in this period'].
    corpus := c. events := e
  ]
  events [ ^events ]
  first [ ^events first year ]
  last [ ^events last year ]
  span [ ^(self last - self first) max: 1 ]
  "years between ticks: the scale of the timeline"
  step [
    #(1 5 10 25 50 100 250 500 1000) do: [:s | self span // s <= 12 ifTrue: [^s]].
    ^1000
  ]
  scale [ | s | s := self step. s >= 100 ifTrue: [^#millennia]. s >= 10 ifTrue: [^#centuries]. ^#years ]
  "one line per event, its date written by the corpus"
  lines [ ^(events collect: [:e | (corpus dateTextOf: e id) , ' — ' , e label]) asArray ]
  "the axis from the first to the last event (their dates as labels), unlabelled ticks by the step,
   one mark per event and its label on staggered rows"
  scene [
    | s w x0 xw x |
    w := 320. x0 := 20. xw := w - 40.
    s := VecScene width: w height: 40 + (4 * 12).
    x := [:y | x0 + ((y - self first) * xw / self span)].
    s add: (VecLine x1: x0 y1: 20 x2: x0 + xw y2: 20) style: (VecStyle stroke: PhysicsFigures ink width: 1.5).
    (self first // self step + 1 to: self last // self step) do: [:k | | tx |
      tx := x value: k * self step.
      s add: (VecLine x1: tx y1: 17 x2: tx y2: 23) style: (VecStyle stroke: PhysicsFigures ink width: 0.5)].
    s add: (VecText x: x0 - 4 y: 12 text: (corpus dateTextOf: events first id) size: 6) style: PhysicsFigures textStyle.
    s add: (VecText x: x0 + xw - 24 y: 12 text: (corpus dateTextOf: events last id) size: 6) style: PhysicsFigures textStyle.
    events doWithIndex: [:e :i | | ex row |
      ex := x value: e year. row := i - 1 \\ 4.
      s add: (VecCircle cx: ex cy: 20 r: 2) style: (VecStyle stroke: PhysicsFigures ink width: 0.5 fill: (e needsReview ifTrue: [16rB0B0B0] ifFalse: [PhysicsFigures accent])).
      s add: (VecLine x1: ex y1: 22 x2: ex y2: 30 + (row * 12)) style: (VecStyle stroke: 16r909090 width: 0.5).
      s add: (VecText x: ex + 1 y: 36 + (row * 12) text: e label size: 5) style: PhysicsFigures textStyle].
    ^s
  ]
]

"the places of the corpus around the date of an event"
Object subclass: DatedMap [
  | corpus event span |
  DatedMap class >> places [
    ^{#paris -> #(50 24). #versailles -> #(47 25). #alesia -> #(66 40). #orleans -> #(46 34). #bouvines -> #(58 9). #verdun -> #(70 22).
      #normandie -> #(33 19). #nantes -> #(24 42). #'villers-cotterets' -> #(55 20). #fontainebleau -> #(52 30). #evian -> #(82 52).
      #marseille -> #(72 84). #clermont -> #(55 56). #compiegne -> #(54 18)}
  ]
  "a rough outline of France, in a 100 × 100 box"
  DatedMap class >> outline [ ^#(50 2 62 8 78 12 88 22 82 40 86 56 80 72 70 86 55 92 40 90 28 86 22 72 26 56 12 44 4 34 20 28 30 22 40 10) ]
  DatedMap class >> corpus: c at: anId span: years [ ^self new setCorpus: c event: (c at: anId) span: years ]
  setCorpus: c event: e span: n [
    (n isInteger and: [n between: 0 and: 3000]) ifFalse: [^LearnError signal: 'learn: bad span'].
    corpus := c. event := e. span := n
  ]
  placeOf: aSymbol [ ^(DatedMap places detect: [:a | a key == aSymbol] ifNone: [^nil]) value ]
  "events placed on the map, up to the event's date, over the span"
  events [ ^corpus events select: [:e | e place notNil and: [(e year between: event year - span and: event year) and: [e sortKey <= event sortKey]]] ]
  title [ ^'La France : ' , (corpus dateTextOf: event id) ]
  scene [
    | s k |
    k := 2.
    s := VecScene width: 100 * k + 80 height: 100 * k + 20.
    s add: (VecPolyline points: (DatedMap outline collect: [:v | v * k]) closed: true) style: (VecStyle stroke: PhysicsFigures ink width: 1 fill: 16rF1EBDD).
    s add: (VecText x: 4 y: 100 * k + 14 text: self title size: 7) style: PhysicsFigures textStyle.
    self events do: [:e | | p |
      p := self placeOf: e place.
      p isNil ifFalse: [
        s add: (VecCircle cx: p first * k cy: p last * k r: (e == event ifTrue: [4] ifFalse: [2.5]))
          style: (VecStyle stroke: PhysicsFigures ink width: 0.5 fill: (e == event ifTrue: [PhysicsFigures accent] ifFalse: [16r808080])).
        s add: (VecText x: p first * k + 5 y: p last * k + 3 text: e label size: 5) style: PhysicsFigures textStyle]].
    ^s
  ]
]

"a public-domain document and the event it belongs to"
Object subclass: HistDocument [
  | id title text event nature author |
  HistDocument class >> all [
    ^{self id: #ddhc title: 'Déclaration des droits de l''homme et du citoyen, articles 1 et 3'
        text: 'Art. 1er. Les hommes naissent et demeurent libres et égaux en droits. Les distinctions sociales ne peuvent être fondées que sur l''utilité commune. Art. 3. Le principe de toute souveraineté réside essentiellement dans la Nation.'
        event: #ddhc nature: 'texte juridique' author: 'Assemblée nationale constituante'.
      self id: #laicite title: 'Loi de séparation des Églises et de l''État, articles 1 et 2'
        text: 'Article 1er. La République assure la liberté de conscience. Elle garantit le libre exercice des cultes sous les seules restrictions édictées ci-après dans l''intérêt de l''ordre public. Article 2. La République ne reconnaît, ne salarie ni ne subventionne aucun culte.'
        event: #laicite nature: 'texte de loi' author: 'Parlement'}
  ]
  HistDocument class >> id: i title: t text: x event: e nature: n author: a [ ^self new setId: i title: t text: x event: e nature: n author: a ]
  HistDocument class >> named: anId [ ^self all detect: [:d | d id == anId] ifNone: [LearnError signal: 'learn: no document ' , anId printString] ]
  setId: i title: t text: x event: e nature: n author: a [ id := i. title := t. text := x. event := e. nature := n. author := a ]
  id [ ^id ]
  title [ ^title ]
  text [ ^text ]
  event [ ^event ]
  nature [ ^nature ]
  author [ ^author ]
]

"situating a document: its date checked against the corpus, its nature and author by their words,
 its context by the events it must name"
Object subclass: DocumentStudy [
  | corpus document |
  DocumentStudy class >> corpus: c document: d [ ^self new setCorpus: c document: d ]
  setCorpus: c document: d [ (c includes: d event) ifFalse: [^LearnError signal: 'learn: the document''s event is not in the corpus']. corpus := c. document := d ]
  document [ ^document ]
  event [ ^corpus at: document event ]
  questions [ ^#(#date #nature #author #context) ]
  statementOf: q [
    q == #date ifTrue: [^'En quelle année ce document a-t-il été adopté ?'].
    q == #nature ifTrue: [^'Quelle est la nature de ce document ?'].
    q == #author ifTrue: [^'Qui en est l''auteur ?'].
    ^'Dans quel contexte historique s''inscrit-il ? Nomme l''événement ou la période.'
  ]
  "the lines of the study: the document, then its questions"
  lines [ ^{document title. document text. ''} , (self questions collect: [:q | self statementOf: q]) ]
  "a verdict for an answer to one question"
  answer: aString to: q [
    | s words |
    (aString isString and: [aString size between: 1 and: 2000]) ifFalse: [^Verdict verdict: #unreadable misconception: nil detail: nil].
    q == #date ifTrue: [^(HistoryItem corpus: corpus event: self event id seed: 0) correct: aString].
    s := aString asLowercase.
    q == #context ifTrue: [
      (self event isNamedIn: s) ifTrue: [^Verdict verdict: #correct misconception: nil detail: nil].
      ((corpus noteAt: self event note) title asLowercase substrings anySatisfy: [:w | w size > 4 and: [s includesSubstring: w]])
        ifTrue: [^Verdict verdict: #correct misconception: nil detail: nil].
      ^Verdict verdict: #wrong misconception: #paraphrase detail: nil].
    words := ((q == #nature ifTrue: [document nature] ifFalse: [document author]) asLowercase substrings) select: [:w | w size > 3].
    (words anySatisfy: [:w | s includesSubstring: w]) ifTrue: [^Verdict verdict: #correct misconception: nil detail: nil].
    ^Verdict verdict: #wrong misconception: nil detail: nil
  ]
  "the expected answers, with the date written by the corpus"
  key [ ^{corpus dateTextOf: self event id. document nature. document author. self event label} ]
]

"the correction of an essay: method, argument, facts and sources"
Object subclass: EssayCorrection [
  | method argument facts sources grade dropped origin |
  EssayCorrection class >> method: m argument: a facts: f sources: s grade: g dropped: d origin: o [ ^self new setMethod: m argument: a facts: f sources: s grade: g dropped: d origin: o ]
  setMethod: m argument: a facts: f sources: s grade: g dropped: d origin: o [ method := m. argument := a. facts := f. sources := s. grade := g. dropped := d. origin := o ]
  "comments on the method"
  method [ ^method ]
  "comments on the argument"
  argument [ ^argument ]
  "the checked facts: {sentence. year. verdict. event}"
  facts [ ^facts ]
  "ids of the corpus events cited"
  sources [ ^sources ]
  "out of 20, or nil"
  grade [ ^grade ]
  "comments of the model dropped because their dates are not the corpus's"
  dropped [ ^dropped ]
  origin [ ^origin ]
  contradictions [ ^(facts select: [:f | (f at: 3) == #contradicted]) asArray ]
]

Object subclass: EssayCorrector [
  | corpus client |
  EssayCorrector class >> corpus: c client: aClientOrNil [ ^self new setCorpus: c client: aClientOrNil ]
  EssayCorrector class >> maxEssay [ ^20000 ]
  setCorpus: c client: cl [ corpus := c. client := cl ]
  "paragraphs: runs of lines between blank lines"
  paragraphsOf: aText [
    | out cur |
    out := OrderedCollection new. cur := WriteStream on: String new.
    (aText splitLines , #('')) do: [:l |
      l trimSeparators isEmpty
        ifTrue: [cur contents isEmpty ifFalse: [out add: cur contents. cur := WriteStream on: String new]]
        ifFalse: [cur contents isEmpty ifFalse: [cur space]. cur nextPutAll: l trimSeparators]].
    ^out asArray
  ]
  "the built-in checks of method"
  methodOf: aText [
    | ps out intro last |
    ps := self paragraphsOf: aText.
    out := OrderedCollection new.
    ps isEmpty ifTrue: [^{'La copie est vide.'}].
    intro := ps first asLowercase. last := ps last asLowercase.
    ((intro includesSubstring: '?') or: [(intro includesSubstring: 'problématique') or: [intro includesSubstring: 'nous verrons']])
      ifTrue: [out add: 'Introduction : la problématique est posée.']
      ifFalse: [out add: 'Introduction : pose une problématique, sous forme de question.'].
    ps size >= 4
      ifTrue: [out add: 'Plan : ' , (ps size - 2) printString , ' parties entre l''introduction et la conclusion.']
      ifFalse: [out add: 'Plan : organise le développement en deux ou trois parties, un paragraphe chacune.'].
    (#('en conclusion' 'pour conclure' 'ainsi' 'finalement') anySatisfy: [:w | last startsWith: w])
      ifTrue: [out add: 'Conclusion : elle répond à la problématique.']
      ifFalse: [out add: 'Conclusion : commence par une formule de conclusion et réponds à la question posée.'].
    ^out asArray
  ]
  "the built-in remarks on the argument, from the facts"
  argumentOf: facts [
    | out sup |
    out := OrderedCollection new.
    sup := facts select: [:f | (f at: 3) == #supported].
    sup size >= 2
      ifTrue: [out add: 'Arguments appuyés sur ' , sup size printString , ' faits datés et exacts.']
      ifFalse: [out add: 'Appuie chaque argument sur un fait daté (un événement et sa date).'].
    (facts select: [:f | (f at: 3) == #contradicted]) do: [:f |
      out add: 'Date à vérifier : ' , (f at: 4) label , ' — ' , (corpus dateTextOf: (f at: 4) id) , ' selon la source.'].
    ^out asArray
  ]
  "the correction; the model, when there is one, comments on the method and the argument"
  correct: aText question: aQuestion [
    | facts checker method argument sources grade dropped origin v |
    (aText isString and: [aText size between: 1 and: EssayCorrector maxEssay]) ifFalse: [^LearnError signal: 'learn: an essay of 1 to 20000 characters'].
    checker := FactChecker corpus: corpus.
    facts := checker check: aText.
    method := self methodOf: aText. argument := self argumentOf: facts.
    sources := (facts select: [:f | (f at: 4) notNil and: [(f at: 3) ~~ #unknown]]) collect: [:f | (f at: 4) id].
    grade := nil. dropped := OrderedCollection new. origin := #builtIn.
    v := self askModel: aText question: aQuestion.
    v isNil ifFalse: [| keep |
      origin := #model.
      keep := [:list | (list select: [:c | (checker isClean: c) or: [dropped add: c. false]]) asArray].
      method := (keep value: (v at: 1)) , method.
      argument := (keep value: (v at: 2)) , argument.
      sources := sources , ((v at: 3) select: [:i | corpus includes: i]).
      grade := v at: 4].
    "a contradicted date caps the grade"
    (grade notNil and: [(facts anySatisfy: [:f | (f at: 3) == #contradicted]) and: [grade > 14]]) ifTrue: [grade := 14].
    "an essay with no checked fact still cites the sources of its period"
    sources isEmpty ifTrue: [sources := self periodSourcesOf: aText , ' ' , aQuestion].
    ^EssayCorrection method: method argument: argument facts: facts sources: (self unique: sources) grade: grade dropped: dropped asArray origin: origin
  ]
  unique: ids [ | seen | seen := Set new. ^(ids select: [:i | (seen includes: i) not and: [seen add: i. true]]) asArray ]
  "the events of the notes the text names, else of the notes of the question's events"
  periodSourcesOf: aText [
    | s hits |
    s := aText asLowercase.
    hits := corpus notes select: [:n | n title asLowercase substrings anySatisfy: [:w | w size > 5 and: [s includesSubstring: w]]].
    hits isEmpty ifTrue: [hits := (corpus eventsNamedIn: s) collect: [:e | corpus noteAt: e note]].
    ^(hits inject: OrderedCollection new into: [:acc :n | acc addAll: n events. acc]) asArray
  ]
  "{method comments. argument comments. cited ids. grade} from the model, or nil"
  askModel: aText question: aQuestion [
    | req v m a c g ok |
    client isNil ifTrue: [^nil].
    req := LlmRequest
      system: 'Tu corriges une copie d''histoire sur la méthode et l''argumentation, sans réécrire la copie. Réponds uniquement par un objet JSON : {"method": ["remarque"], "argument": ["remarque"], "citations": ["identifiant d''événement du corpus"], "grade": note sur 20}. Corpus : ' , (self corpusSummary)
      prompt: 'Sujet : ' , aQuestion , (String with: (Character value: 10)) , 'Copie : ' , aText
      model: nil maxChars: 6000.
    v := [Json parse: (Explanation jsonPartOf: (client ask: req) text)] on: LlmError, JsonError do: [:e | ^nil].
    (v isKindOf: Dictionary) ifFalse: [^nil].
    m := v at: 'method' ifAbsent: [nil]. a := v at: 'argument' ifAbsent: [nil]. c := v at: 'citations' ifAbsent: [#()]. g := v at: 'grade' ifAbsent: [nil].
    ok := [:l | l isArray and: [l size <= 10 and: [l allSatisfy: [:x | x isString and: [x size between: 1 and: 400]]]]].
    ((ok value: m) and: [(ok value: a) and: [(ok value: c) and: [g isNil or: [g isNumber and: [g between: 0 and: 20]]]]]) ifFalse: [^nil].
    ^{m asArray. a asArray. (c collect: [:i | i asSymbol]) asArray. g}
  ]
  "the events the model may cite: id, label and date, all from the corpus"
  corpusSummary [
    | s |
    s := WriteStream on: String new.
    corpus events do: [:e | s nextPutAll: e id; nextPutAll: ' = '; nextPutAll: e label; nextPutAll: ' ('; nextPutAll: (corpus dateTextOf: e id); nextPutAll: ') ; '].
    ^s contents
  ]
  "the lines of the correction: comments, facts with their sources (dates by the corpus)"
  linesOf: c [
    | out |
    out := OrderedCollection new.
    out add: 'Méthode'. c method do: [:m | out add: '  ' , m].
    out add: 'Argumentation'. c argument do: [:m | out add: '  ' , m].
    c grade isNil ifFalse: [out add: 'Note : ' , c grade printString , '/20'].
    out add: 'Sources'.
    c sources do: [:i | out add: '  ' , (corpus at: i) label , ' (' , (corpus dateTextOf: i) , ') — ' , (corpus citationOf: i)].
    ^out asArray
  ]
]

"when an event took place: the answer is a year"
Object subclass: HistoryItem [
  | corpus event seed distractors |
  HistoryItem class >> corpus: c event: anId seed: s [ ^self new setCorpus: c event: (c at: anId) seed: s ]
  setCorpus: c event: e seed: s [
    corpus := c. event := e. seed := s.
    "events of the same period, for the confusions"
    distractors := ((c eventsOfNote: e note) reject: [:x | x == e or: [x year = e year]]) collect: [:x | {#'event-confusion'. x year}]
  ]
  notion [ ^#chronology ]
  kind [ ^#'event-date' ]
  seed [ ^seed ]
  event [ ^event ]
  statement [ ^'En quelle année : ' , event label , ' ?' ]
  task [ ^self statement ]
  answer [ ^HistDate yearText: event year ]
  "what is shown after the answer"
  feedback [ ^event label , ' : ' , (corpus dateTextOf: event id) , ' — ' , event citation ]
  distractors [ ^distractors ]
  figure [ ^nil ]
  form [ ^#year ]
  replay [ ^(HistoryGenerator forKind: #'event-date') itemFor: seed ]
  correct: aString [
    | p v y |
    p := HistDate parseAnswer: aString.
    p isNil ifTrue: [^Verdict verdict: #unreadable misconception: nil detail: nil].
    y := event year.
    p first == #century ifTrue: [
      p last = (HistDate centuryOf: y) ifTrue: [^Verdict verdict: #wrongForm misconception: nil detail: #'learn.form.year'].
      ^Verdict verdict: #wrong misconception: nil detail: nil].
    v := p last.
    v = y ifTrue: [^Verdict verdict: #correct misconception: nil detail: nil].
    v = y negated ifTrue: [^Verdict verdict: #wrong misconception: #'bc-sign' detail: nil].
    (v between: 1 and: 21) & (v = (HistDate centuryOf: y)) ifTrue: [^Verdict verdict: #wrongForm misconception: nil detail: #'learn.form.year'].
    (v - y) abs = 100 ifTrue: [^Verdict verdict: #wrong misconception: #'century-shift' detail: nil].
    distractors do: [:d | d last = v ifTrue: [^Verdict verdict: #wrong misconception: d first detail: nil]].
    ^Verdict verdict: #wrong misconception: nil detail: nil
  ]
  printOn: aStream [ aStream nextPutAll: 'HistoryItem('; nextPutAll: event id; nextPut: $) ]
]

"four events to put in chronological order: the answer is their letters"
Object subclass: OrderItem [
  | corpus events seed |
  OrderItem class >> corpus: c events: ids seed: s [ ^self new setCorpus: c events: (ids collect: [:i | c at: i]) seed: s ]
  setCorpus: c events: e seed: s [
    (e size between: 2 and: 6) ifFalse: [^LearnError signal: 'learn: 2 to 6 events'].
    (e collect: [:x | x sortKey]) asSet size = e size ifFalse: [^LearnError signal: 'learn: events at the same date'].
    corpus := c. events := e. seed := s
  ]
  notion [ ^#chronology ]
  kind [ ^#chronology ]
  seed [ ^seed ]
  task [ ^self statement ]
  letters [ ^(1 to: events size) collect: [:i | Character value: 64 + i] ]
  statement [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'Range dans l''ordre chronologique :'.
    events doWithIndex: [:e :i | s nextPutAll: ' '; nextPut: (self letters at: i); nextPutAll: '. '; nextPutAll: e label; nextPutAll: (i = events size ifTrue: ['.'] ifFalse: [' ;'])].
    ^s contents
  ]
  answer [
    | sorted s |
    sorted := (1 to: events size) asArray sort: [:a :b | (events at: a) sortKey <= (events at: b) sortKey].
    s := WriteStream on: String new.
    sorted do: [:i | s nextPut: (self letters at: i)] separatedBy: [s space].
    ^s contents
  ]
  feedback [ ^((1 to: events size) asArray sort: [:a :b | (events at: a) sortKey <= (events at: b) sortKey]) collect: [:i | (corpus dateTextOf: (events at: i) id) , ' — ' , (events at: i) label] ]
  distractors [ ^#() ]
  figure [ ^nil ]
  form [ ^#letters ]
  replay [ ^(HistoryGenerator forKind: #chronology) itemFor: seed ]
  correct: aString [
    | got want |
    (aString isString and: [aString size <= 60]) ifFalse: [^Verdict verdict: #unreadable misconception: nil detail: nil].
    got := (aString asUppercase select: [:c | c isLetter]) asArray.
    want := (self answer select: [:c | c isLetter]) asArray.
    (got size = want size and: [(got asSet size = got size) and: [got allSatisfy: [:c | self letters includes: c]]])
      ifFalse: [^Verdict verdict: #unreadable misconception: nil detail: nil].
    got = want ifTrue: [^Verdict verdict: #correct misconception: nil detail: nil].
    ^Verdict verdict: #wrong misconception: #'chronology-order' detail: nil
  ]
]

Object subclass: HistoryGenerator [
  | kind |
  HistoryGenerator class >> kinds [ ^#(#chronology #'event-date') ]
  HistoryGenerator class >> forKind: aSymbol [
    (self kinds includes: aSymbol) ifFalse: [^LearnError signal: 'learn: no history question ' , aSymbol printString].
    ^self new setKind: aSymbol
  ]
  HistoryGenerator class >> forNotion: anId [ ^anId == #chronology ifTrue: [self all] ifFalse: [#()] ]
  HistoryGenerator class >> all [ ^self kinds collect: [:k | self forKind: k] ]
  setKind: k [ kind := k ]
  kind [ ^kind ]
  corpus [ ^SourceCorpus builtIn ]
  itemFor: aSeed [
    | r c ev |
    r := LearnRandom seed: aSeed stream: kind.
    c := self corpus.
    ev := c events.
    kind == #'event-date' ifTrue: [^HistoryItem corpus: c event: (r pick: ev) id seed: aSeed].
    ^OrderItem corpus: c events: (self pick: 4 of: ev random: r) seed: aSeed
  ]
  "n events of distinct dates, in the random order"
  pick: n of: list random: r [
    | out keys |
    out := OrderedCollection new. keys := Set new.
    [out size < n] whileTrue: [| e |
      e := r pick: list.
      (keys includes: e sortKey) ifFalse: [keys add: e sortKey. out add: e id]].
    ^out asArray
  ]
]

Object subclass: HistoryCatalog [
  HistoryCatalog class >> notions [
    ^#(
  #(#chronology 'Se repérer dans le temps' #'6e' #periods #()
    #('Placer un événement sur une frise' 'Relier une année et son siècle' 'Compter les années avant J.-C.')
    #(#(#'century-shift' 'Se tromper de siècle (1789 est au XVIIIe siècle)') #(#'bc-sign' 'Oublier que les années avant J.-C. se comptent à rebours')
      #(#'event-confusion' 'Confondre deux événements de la même période') #(#'chronology-order' 'Intervertir des événements dans la chronologie'))
    #(#timeline #numeric)
    'Temps historique et temps social : les échelles de Braudel, l''histoire des calendriers.')
  #(#antiquity 'Rome et la Gaule' #'6e' #periods #(#chronology)
    #('Raconter la conquête de la Gaule' 'Décrire la Gaule romaine')
    #(#(#'anachronism' 'Projeter des réalités d''une autre époque'))
    #(#timeline #map #verbal)
    'Romanisation, acculturation et historiographie des Gaulois.')
  #(#'middle-ages' 'Le Moyen Âge' #'5e' #periods #(#chronology)
    #('Situer Carolingiens et Capétiens' 'Expliquer les croisades')
    #(#(#'dark-ages' 'Voir le Moyen Âge comme une époque uniforme et obscure'))
    #(#timeline #map)
    'Féodalité, Église et royauté : débats historiographiques sur le Moyen Âge.')
  #(#'modern-times' 'Les Temps modernes' #'5e' #periods #(#'middle-ages')
    #('Décrire les guerres de Religion' 'Définir la monarchie absolue')
    #(#(#'absolute-total' 'Confondre monarchie absolue et pouvoir sans limite'))
    #(#timeline #verbal)
    'L''État moderne, l''absolutisme et ses limites.')
  #(#revolution 'La Révolution et l''Empire' #'4e' #periods #(#'modern-times')
    #('Expliquer la fin de la monarchie absolue' 'Analyser la Déclaration des droits')
    #(#(#'revolution-one-day' 'Réduire la Révolution à la prise de la Bastille'))
    #(#timeline #map #verbal)
    'Historiographie de la Révolution : Michelet, Jaurès, Furet.')
  #(#'nineteenth' 'Le XIXe siècle et la République' #'4e' #periods #(#revolution)
    #('Expliquer l''enracinement de la République' 'Définir la laïcité')
    #(#(#'laicite-atheism' 'Confondre laïcité et rejet des religions'))
    #(#timeline #verbal)
    'Citoyenneté, école et laïcité : la construction républicaine.')
  #(#'world-wars' 'Les guerres mondiales' #'3e' #periods #(#'nineteenth')
    #('Caractériser une guerre totale' 'Situer les grandes étapes des deux guerres')
    #(#(#'wars-merged' 'Confondre les deux guerres mondiales'))
    #(#timeline #map)
    'Violence de masse, brutalisation et mémoire des guerres.')
  #(#'after-1945' 'Le monde depuis 1945' #'3e' #periods #(#'world-wars')
    #('Situer la construction européenne' 'Expliquer la fin de la guerre froide')
    #(#(#'europe-one-step' 'Croire l''Union européenne née d''un seul traité'))
    #(#timeline #verbal)
    'Histoire du temps présent : sources, témoins et archives.')
  #(#'document-study' 'Étudier un document' #'3e' #sources #(#chronology)
    #('Identifier la nature, l''auteur et la date' 'Situer le document dans son contexte')
    #(#(#paraphrase 'Paraphraser le document sans le situer'))
    #(#verbal)
    'Critique des sources : authenticité, intention, contexte.')
  #(#essay 'Rédiger une réponse argumentée' #'2nde' #sources #(#'document-study')
    #('Poser une problématique' 'Organiser un plan' 'Appuyer chaque argument sur un fait daté')
    #(#(#'no-problem' 'Écrire sans problématique') #(#narrative 'Raconter au lieu d''argumenter'))
    #(#verbal)
    'La dissertation historique et l''administration de la preuve.'))
  ]
]

KnowledgeGraph class extend [
  "the notions of history (99-learnhistory.st)"
  history [ ^self fromData: HistoryCatalog notions subject: #history ]
]

LearnTexts class extend [
  historyEntries [ ^#(#(#'learn.form.year' 'a year, not a century' 'une année, pas un siècle')) ]
  installHistory [ self historyEntries do: [:e | I18n registerMessage: (e at: 1) english: (e at: 2) french: (e at: 3)] ]
]

Eval [ LearnTexts installHistory ]

"requires: Array Character Dictionary Explanation I18n Json JsonError KnowledgeGraph LearnError LearnRandom LearnTexts LlmError LlmRequest
  Notion Object OrderedCollection PhysicsFigures Set String Units VecCircle VecLine VecPolyline VecScene VecStyle VecText Verdict WriteStream"
