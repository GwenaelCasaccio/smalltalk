"Gherkin (plan des tests, étape 6) : lecture des fichiers .feature (mots-clés anglais) et
 scénarios à exécuter (pickles).
   Feature, Rule, Background, Scenario / Example, Scenario Outline / Scenario Template,
   Examples / Scenarios, étapes Given When Then And But *, doc strings (trois guillemets doubles
   ou trois accents graves, type après l'ouverture), tables (| a | b |, échappements \| \\ \n), tags (@x), commentaires (#).
 GherkinParser parse: texte → GhDocument (ou GherkinError : ligne, message) ; document pickles →
 GhPickle (nom, tags, étapes : contexte puis scénario, paramètres <x> d'un plan remplacés)."

Error subclass: GherkinError [
  | line |
  line [ ^line ]
  line: n [ line := n ]
  messageText [ ^'ligne ' , line printString , ' : ' , super messageText ]
]

"--- arbre"
Object subclass: GhNode [
  | line |
  line [ ^line ]
  line: n [ line := n ]
]

GhNode subclass: GhDocument [
  | feature uri comments |
  feature [ ^feature ]
  feature: f [ feature := f ]
  uri [ ^uri ]
  uri: aString [ uri := aString ]
  comments [ ^comments ifNil: [#()] ]
  comments: c [ comments := c ]
  "scénarios à exécuter (vide sans Feature)"
  pickles [ ^feature isNil ifTrue: [#()] ifFalse: [GhPickler new picklesOf: self] ]
]

"élément nommé : mot-clé, nom, description, tags"
GhNode subclass: GhNamed [
  | keyword name description tags |
  keyword [ ^keyword ]
  keyword: s [ keyword := s ]
  name [ ^name ]
  name: s [ name := s ]
  description [ ^description ifNil: [''] ]
  description: s [ description := s ]
  tags [ ^tags ifNil: [#()] ]
  tags: t [ tags := t ]
]

"Feature et Rule : contexte, scénarios, règles (Feature seulement)"
GhNamed subclass: GhFeature [
  | language background children |
  language [ ^language ifNil: ['en'] ]
  language: s [ language := s ]
  background [ ^background ]
  background: b [ background := b ]
  children [ ^children ifNil: [children := OrderedCollection new] ]
  scenarios [ ^self children select: [:c | c isScenario] ]
  rules [ ^self children select: [:c | c isRule] ]
  isRule [ ^false ]
  isScenario [ ^false ]
]
GhFeature subclass: GhRule [ isRule [ ^true ] ]

GhNamed subclass: GhBackground [
  | steps |
  steps [ ^steps ifNil: [steps := OrderedCollection new] ]
]

GhNamed subclass: GhScenario [
  | steps examples |
  steps [ ^steps ifNil: [steps := OrderedCollection new] ]
  examples [ ^examples ifNil: [examples := OrderedCollection new] ]
  isOutline [ ^(keyword = 'Scenario Outline') or: [keyword = 'Scenario Template'] ]
  isScenario [ ^true ]
  isRule [ ^false ]
]

GhNamed subclass: GhExamples [
  | table |
  table [ ^table ]
  table: t [ table := t ]
]

"étape : mot-clé (Given…), genre (#context #action #outcome #conjunction #unknown), texte,
 argument (GhDocString, GhDataTable ou nil)"
GhNode subclass: GhStep [
  | keyword keywordType text argument |
  keyword [ ^keyword ]
  keyword: s [ keyword := s ]
  keywordType [ ^keywordType ]
  keywordType: s [ keywordType := s ]
  text [ ^text ]
  text: s [ text := s ]
  argument [ ^argument ]
  argument: a [ argument := a ]
  printOn: aStream [ aStream nextPutAll: keyword; nextPutAll: ' '; nextPutAll: text ]
]

GhNode subclass: GhDocString [
  | content mediaType delimiter |
  content [ ^content ]
  content: s [ content := s ]
  mediaType [ ^mediaType ]
  mediaType: s [ mediaType := s ]
  delimiter [ ^delimiter ]
  delimiter: s [ delimiter := s ]
  isDocString [ ^true ]
  isDataTable [ ^false ]
]

"table : rangées de cellules (chaînes) ; header, rows (sans l'en-tête), hashes (une Dictionary par
 rangée, clés = en-tête), rowsHash (deux colonnes : clé → valeur)"
GhNode subclass: GhDataTable [
  | raw lines |
  raw [ ^raw ]
  raw: rows [ raw := rows ]
  lines [ ^lines ]
  lines: anArray [ lines := anArray ]
  header [ ^raw isEmpty ifTrue: [#()] ifFalse: [raw first] ]
  rows [ ^raw isEmpty ifTrue: [#()] ifFalse: [raw copyFrom: 2 to: raw size] ]
  hashes [
    | h |
    h := self header.
    ^self rows collect: [:r | | d | d := Dictionary new. h doWithIndex: [:k :i | d at: k put: (r at: i)]. d]
  ]
  rowsHash [ | d | d := Dictionary new. raw do: [:r | d at: (r at: 1) put: (r at: 2)]. ^d ]
  isDocString [ ^false ]
  isDataTable [ ^true ]
]

"--- lecture"
Object subclass: GherkinParser [
  | lines pos document tags lastStep |
  GherkinParser class >> parse: aString [ ^self new parse: aString ]
  GherkinParser class >> parse: aString uri: aPath [ ^(self new parse: aString) uri: aPath; yourself ]
  "mots-clés des étapes et leur genre"
  GherkinParser class >> stepKeywords [ ^#(#('Given ' #context) #('When ' #action) #('Then ' #outcome) #('And ' #conjunction) #('But ' #conjunction) #('* ' #conjunction)) ]

  parse: aString [
    lines := (aString copyReplacing: (Character value: 13) with: (Character value: 32)) linesWithFinal asArray.
    pos := 1.
    document := GhDocument new.
    document line: 1.
    tags := OrderedCollection new.
    self parseDocument.
    ^document
  ]
  fail: aString [ ^GherkinError new line: pos; signal: aString ]
  fail: aString at: n [ ^GherkinError new line: n; signal: aString ]
  atEnd [ ^pos > lines size ]
  current [ ^lines at: pos ]
  trimmed [ ^self current trimSeparators ]
  "une ligne vide, un commentaire ou des tags : consommés (les tags sont gardés pour l'élément suivant)"
  skipIgnorable [
    [self atEnd not] whileTrue: [ | t |
      t := self trimmed.
      t isEmpty ifFalse: [
        (t first = $#) ifTrue: [self noteComment: t] ifFalse: [
          (t first = $@) ifTrue: [self readTags: t] ifFalse: [^self]]].
      pos := pos + 1]
  ]
  noteComment: t [
    | lang |
    ((t indexOfSubstring: 'language:') > 0 and: [document feature isNil]) ifTrue: [
      lang := (t copyFrom: (t indexOfSubstring: 'language:') + 9 to: t size) trimSeparators.
      lang = 'en' ifFalse: [^self fail: 'langue non prise en charge : ' , lang , ' (seulement en)']]
  ]
  readTags: t [
    | words |
    words := (t copyFrom: 1 to: ((t indexOfSubstring: ' #') = 0 ifTrue: [t size] ifFalse: [(t indexOfSubstring: ' #') - 1])) substrings.
    words do: [:w | (w first = $@ and: [w size > 1]) ifFalse: [^self fail: 'tag invalide : ' , w]. tags add: w].
  ]
  takeTags [ | t | t := tags asArray. tags := OrderedCollection new. ^t ]
  "mot-clé de section en tête de ligne (avec ses deux-points) → nom, ou nil"
  keyword: aKeyword [
    | t |
    t := self trimmed.
    (t startsWith: aKeyword , ':') ifFalse: [^nil].
    ^(t copyFrom: aKeyword size + 2 to: t size) trimSeparators
  ]
  sectionKeyword [
    #('Feature' 'Rule' 'Background' 'Scenario Outline' 'Scenario Template' 'Scenario' 'Example' 'Examples' 'Scenarios') do: [:k |
      (self keyword: k) notNil ifTrue: [^k]].
    ^nil
  ]
  stepKeyword [
    | t |
    t := self trimmed.
    GherkinParser stepKeywords do: [:p | (t startsWith: (p at: 1)) ifTrue: [^p]].
    (t = '*') ifTrue: [^#('* ' #conjunction)].
    ^nil
  ]

  parseDocument [
    | t f |
    self skipIgnorable.
    self atEnd ifTrue: [^self].
    (self keyword: 'Feature') isNil ifTrue: [^self fail: 'Feature: attendu'].
    f := GhFeature new.
    self fillNamed: f keyword: 'Feature'.
    document feature: f.
    self parseChildrenOf: f inRule: false.
    self skipIgnorable.
    self atEnd ifFalse: [t := self trimmed. ^self fail: 'inattendu : ' , t]
  ]
  "nom, tags, ligne puis description (lignes jusqu'au prochain mot-clé)"
  fillNamed: aNode keyword: aKeyword [
    | d |
    aNode keyword: aKeyword; name: (self keyword: aKeyword); tags: self takeTags; line: pos.
    pos := pos + 1.
    d := WriteStream on: (String new: 64).
    [self atEnd not and: [self sectionKeyword isNil and: [self stepKeyword isNil and: [(self trimmed startsWith: '@') not and: [(self trimmed startsWith: '#') not and: [(self trimmed startsWith: '|') not]]]]]] whileTrue: [
      (self trimmed isEmpty and: [d contents isEmpty]) ifFalse: [d contents isEmpty ifFalse: [d nl]. d nextPutAll: self trimmed].
      pos := pos + 1].
    aNode description: d contents trimSeparators
  ]
  parseChildrenOf: aFeature inRule: inRule [
    | k |
    [self skipIgnorable. self atEnd] whileFalse: [
      k := self sectionKeyword.
      k isNil ifTrue: [^self fail: 'mot-clé attendu (Scenario, Background, Rule…) : ' , self trimmed].
      k = 'Feature' ifTrue: [^self fail: 'une seule Feature par fichier'].
      k = 'Rule' ifTrue: [
        inRule ifTrue: [^self].
        aFeature children add: (self parseRule)] ifFalse: [
      k = 'Background' ifTrue: [
        aFeature background notNil ifTrue: [^self fail: 'un seul Background'].
        aFeature children isEmpty ifFalse: [^self fail: 'Background doit précéder les scénarios'].
        aFeature background: self parseBackground] ifFalse: [
      (k = 'Examples' or: [k = 'Scenarios']) ifTrue: [^self fail: k , ': hors d''un Scenario Outline'] ifFalse: [
      aFeature children add: (self parseScenario: k)]]]]
  ]
  parseRule [
    | r |
    r := GhRule new.
    self fillNamed: r keyword: 'Rule'.
    self parseChildrenOf: r inRule: true.
    ^r
  ]
  parseBackground [
    | b |
    b := GhBackground new.
    tags isEmpty ifFalse: [^self fail: 'pas de tags sur un Background'].
    self fillNamed: b keyword: 'Background'.
    self parseStepsInto: b steps.
    ^b
  ]
  parseScenario: k [
    | s |
    s := GhScenario new.
    self fillNamed: s keyword: k.
    s keyword: (k = 'Example' ifTrue: ['Scenario'] ifFalse: [k = 'Scenario Template' ifTrue: ['Scenario Outline'] ifFalse: [k]]).
    self parseStepsInto: s steps.
    [self skipIgnorable. self atEnd not and: [(self keyword: 'Examples') notNil or: [(self keyword: 'Scenarios') notNil]]] whileTrue: [
      s isOutline ifFalse: [^self fail: 'Examples: seulement dans un Scenario Outline'].
      s examples add: self parseExamples].
    (s isOutline and: [s examples isEmpty]) ifTrue: [^self fail: 'Scenario Outline sans Examples' at: s line].
    ^s
  ]
  parseExamples [
    | e k |
    e := GhExamples new.
    k := (self keyword: 'Examples') notNil ifTrue: ['Examples'] ifFalse: ['Scenarios'].
    self fillNamed: e keyword: k.
    self skipBlankAndComments.
    (self atEnd not and: [self trimmed startsWith: '|']) ifTrue: [e table: self parseTable].
    ^e
  ]
  skipBlankAndComments [
    [self atEnd not and: [self trimmed isEmpty or: [self trimmed first = $#]]] whileTrue: [pos := pos + 1]
  ]
  parseStepsInto: aCollection [
    | p st |
    [self skipBlankAndComments. self atEnd not and: [(p := self stepKeyword) notNil]] whileTrue: [
      tags isEmpty ifFalse: [^self fail: 'pas de tags sur une étape'].
      st := GhStep new.
      st line: pos; keyword: (p at: 1) trimSeparators; keywordType: (p at: 2).
      st text: (self trimmed size < (p at: 1) size ifTrue: [''] ifFalse: [(self trimmed copyFrom: (p at: 1) size + 1 to: self trimmed size) trimSeparators]).
      pos := pos + 1.
      self skipBlankAndComments.
      self atEnd ifFalse: [
        (self trimmed startsWith: '|') ifTrue: [st argument: self parseTable] ifFalse: [
        ((self trimmed startsWith: '"""') or: [self trimmed startsWith: '```']) ifTrue: [st argument: self parseDocString]]].
      aCollection add: st]
  ]
  parseTable [
    | rows nlines width t |
    rows := OrderedCollection new. nlines := OrderedCollection new.
    t := GhDataTable new.
    t line: pos.
    [self atEnd not and: [self trimmed startsWith: '|']] whileTrue: [
      rows add: (self cellsOf: self trimmed).
      nlines add: pos.
      pos := pos + 1.
      [self atEnd not and: [self trimmed notEmpty and: [self trimmed first = $#]]] whileTrue: [pos := pos + 1]].
    width := rows first size.
    rows doWithIndex: [:r :i | r size = width ifFalse: [^self fail: 'nombre de cellules différent (' , r size printString , ' au lieu de ' , width printString , ')' at: (nlines at: i)]].
    ^t raw: rows asArray; lines: nlines asArray; yourself
  ]
  "cellules d'une ligne | a | b | (échappements \| \\ \n), blancs retirés"
  cellsOf: aLine [
    | cells cur i c |
    (aLine last = $|) ifFalse: [^self fail: 'une rangée de table finit par |'].
    cells := OrderedCollection new. cur := nil. i := 1.
    [i <= aLine size] whileTrue: [
      c := aLine at: i.
      c = $| ifTrue: [cur isNil ifFalse: [cells add: cur contents trimSeparators]. cur := WriteStream on: (String new: 16)] ifFalse: [
      (c = $\ and: [i < aLine size]) ifTrue: [
        i := i + 1. c := aLine at: i.
        c = $n ifTrue: [cur nextPut: (Character value: 10)] ifFalse: [(c = $| or: [c = $\]) ifTrue: [cur nextPut: c] ifFalse: [cur nextPut: $\; nextPut: c]]]
      ifFalse: [cur nextPut: c]].
      i := i + 1].
    ^cells asArray
  ]
  parseDocString [
    | d open indent delim out first line |
    d := GhDocString new.
    d line: pos.
    open := self current.
    indent := (open indexOfSubstring: (delim := (open trimSeparators startsWith: '"""') ifTrue: ['"""'] ifFalse: ['```'])) - 1.
    d delimiter: delim.
    line := (open trimSeparators copyFrom: 4 to: open trimSeparators size) trimSeparators.
    d mediaType: (line isEmpty ifTrue: [nil] ifFalse: [line]).
    pos := pos + 1.
    out := WriteStream on: (String new: 128). first := true.
    [self atEnd ifTrue: [^self fail: 'doc string non fermée' at: d line].
     self trimmed = delim] whileFalse: [
      line := self current.
      "indentation de l'ouverture retirée"
      line := (line size >= indent and: [(line copyFrom: 1 to: indent) trimSeparators isEmpty])
        ifTrue: [line copyFrom: indent + 1 to: line size] ifFalse: [line trimSeparators].
      delim = '"""' ifTrue: [line := self replace: '\"\"\"' with: '"""' in: line].
      first ifFalse: [out nl]. first := false.
      out nextPutAll: line.
      pos := pos + 1].
    pos := pos + 1.
    ^d content: out contents; yourself
  ]
  replace: old with: new in: aString [
    | i r |
    r := aString. i := r indexOfSubstring: old.
    [i > 0] whileTrue: [r := (r copyFrom: 1 to: i - 1) , new , (r copyFrom: i + old size to: r size). i := r indexOfSubstring: old startingAt: i + new size].
    ^r
  ]
]

String extend [
  "copie où chaque caractère a est remplacé par b"
  copyReplacing: a with: b [ | r | r := self copy. 1 to: r size do: [:i | (r at: i) = a ifTrue: [r at: i put: b]]. ^r ]
]

"--- scénarios à exécuter"
"un scénario prêt : nom, tags, étapes (contexte compris, paramètres remplacés), ligne, ligne de la
 rangée d'exemple d'un plan, chemin du fichier"
Object subclass: GhPickle [
  | name tags steps line exampleLine uri featureName ruleName |
  name [ ^name ]
  name: s [ name := s ]
  tags [ ^tags ]
  tags: t [ tags := t ]
  steps [ ^steps ]
  steps: s [ steps := s ]
  line [ ^line ]
  line: n [ line := n ]
  exampleLine [ ^exampleLine ]
  exampleLine: n [ exampleLine := n ]
  uri [ ^uri ]
  uri: s [ uri := s ]
  featureName [ ^featureName ]
  featureName: s [ featureName := s ]
  ruleName [ ^ruleName ]
  ruleName: s [ ruleName := s ]
  hasTag: aString [ ^tags includes: aString ]
  location [ ^(uri ifNil: ['']) , ':' , (exampleLine ifNil: [line]) printString ]
  printOn: aStream [ aStream nextPutAll: 'Scenario: '; nextPutAll: name ]
]

"une étape d'un pickle : celle du fichier, texte et argument avec les paramètres remplacés"
Object subclass: GhPickleStep [
  | step text argument |
  GhPickleStep class >> step: aStep text: aString argument: anArgument [ ^self new setStep: aStep text: aString argument: anArgument ]
  setStep: aStep text: aString argument: anArgument [ step := aStep. text := aString. argument := anArgument ]
  step [ ^step ]
  keyword [ ^step keyword ]
  keywordType [ ^step keywordType ]
  text [ ^text ]
  argument [ ^argument ]
  line [ ^step line ]
  printOn: aStream [ aStream nextPutAll: step keyword; nextPutAll: ' '; nextPutAll: text ]
]

Object subclass: GhPickler [
  picklesOf: aDocument [
    | f r |
    f := aDocument feature.
    r := OrderedCollection new.
    f children do: [:c |
      c isRule
        ifTrue: [c scenarios do: [:s | self add: s feature: f rule: c uri: aDocument uri into: r]]
        ifFalse: [self add: c feature: f rule: nil uri: aDocument uri into: r]].
    ^r asArray
  ]
  backgroundSteps: f rule: aRule [
    | r |
    r := OrderedCollection new.
    f background isNil ifFalse: [r addAll: f background steps].
    (aRule notNil and: [aRule background notNil]) ifTrue: [r addAll: aRule background steps].
    ^r
  ]
  add: s feature: f rule: aRule uri: aPath into: r [
    | bg baseTags |
    bg := self backgroundSteps: f rule: aRule.
    baseTags := f tags , (aRule isNil ifTrue: [#()] ifFalse: [aRule tags]) , s tags.
    s isOutline ifFalse: [
      ^r add: (self pickle: s name tags: baseTags steps: (bg , s steps) values: nil line: s line exampleLine: nil uri: aPath feature: f rule: aRule)].
    s examples do: [:ex |
      ex table isNil ifFalse: [
        ex table rows doWithIndex: [:row :i | | values |
          values := Dictionary new.
          ex table header doWithIndex: [:h :k | values at: h put: (row at: k)].
          r add: (self pickle: s name tags: baseTags , ex tags steps: (bg , s steps) values: values
            line: s line exampleLine: (ex table lines at: i + 1) uri: aPath feature: f rule: aRule)]]]
  ]
  pickle: aName tags: t steps: steps values: values line: n exampleLine: m uri: aPath feature: f rule: aRule [
    ^GhPickle new
      name: (self subst: aName with: values);
      tags: t asArray;
      steps: (steps collect: [:st | GhPickleStep step: st text: (self subst: st text with: values) argument: (self substArgument: st argument with: values)]) asArray;
      line: n; exampleLine: m; uri: aPath; featureName: f name; ruleName: (aRule isNil ifTrue: [nil] ifFalse: [aRule name]);
      yourself
  ]
  substArgument: arg with: values [
    | t |
    (arg isNil or: [values isNil]) ifTrue: [^arg].
    arg isDocString ifTrue: [^GhDocString new line: arg line; mediaType: arg mediaType; delimiter: arg delimiter; content: (self subst: arg content with: values); yourself].
    t := GhDataTable new.
    ^t line: arg line; lines: arg lines; raw: (arg raw collect: [:row | row collect: [:c | self subst: c with: values]]); yourself
  ]
  "paramètres <nom> remplacés par leur valeur (les noms inconnus restent tels quels)"
  subst: aString with: values [
    | r |
    (values isNil or: [aString isNil]) ifTrue: [^aString].
    r := aString.
    values keysAndValuesDo: [:k :v | r := GherkinParser new replace: '<' , k , '>' with: v in: r].
    ^r
  ]
]
