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
"lecture d'un fichier .feature : GherkinGrammar lit le tableau de ses lignes (entrée structurée : un
 élément = une ligne, la position = le numéro de ligne). Grammaire totale : tout texte est lu, ou
 refusé par une GherkinError signalée par une action, à la ligne fautive. Les vérifications qui
 dépendent de ce qui précède (un seul Background, avant les scénarios) passent par les paramètres
 de items (règle récursive : un élément puis la suite)."
Grammar subclass: GherkinGrammar [
  GherkinGrammar class >> grammar [ ^'
document    = ign(true)*:ts
              ( end -> [self document: nil]
              | ![pos]:p ?[(self sectionAt: p) = ''Feature''] head(GhFeature, "Feature", ts):f items(false, nil, 0):cs
                -> [self document: (self children: cs of: f)]
              | ![pos]:p ![self failAt: p message: ''Feature: attendu''] )
-- ligne vide, commentaire (langue vérifiée avant la Feature) ou tags : les tags de la ligne
ign(before) = ![pos]:p :l ?[self isIgnorable: l] -> [self ignore: l before: before at: p]
blank       = :l ?[self isBlankOrComment: l]
comment     = :l ?[self isComment: l]
-- en-tête d un élément nommé : mot-clé et nom, puis description (lignes jusqu au prochain mot-clé)
head(cls, kw, ts) = ![pos]:p :l (:d ?[self isDescription: d] -> [d])*:ds
              -> [self fill: cls new keyword: kw line: l at: p tags: ts description: ds]
-- éléments d une Feature ou d une Rule : {background. éléments}
items(r, bg, n) = ?[r] &(ign(false)* :l ?[(self sectionOf: l) = ''Rule'']) -> [{bg. OrderedCollection new}]
            | ign(false)*:ts
              ( end -> [{bg. OrderedCollection new}]
              | ![pos]:p ![self sectionAt: p]:k item(r, bg, n, ts, k, p) )
item(r, bg, n, ts, k, p) = ?[k isNil] ![self failAt: p message: ''mot-clé attendu (Scenario, Background, Rule…) : '' , (self trimmedAt: p)]
            | ?[k = ''Feature''] ![self failAt: p message: ''une seule Feature par fichier'']
            | ?[k = ''Rule''] head(GhRule, "Rule", ts):h items(true, nil, 0):cs items(r, bg, [n + 1]):rest
              -> [self add: (self children: cs of: h) to: rest]
            | ?[k = ''Background'']
              ( ?[bg notNil] ![self failAt: p message: ''un seul Background'']
              | ?[n > 0] ![self failAt: p message: ''Background doit précéder les scénarios'']
              | ?[self hasTags: ts] ![self failAt: p message: ''pas de tags sur un Background'']
              | head(GhBackground, "Background", ts):b steps:ss items(r, [self steps: ss of: b], n):rest -> [rest] )
            | ?[k = ''Examples'' or: [k = ''Scenarios'']] ![self examplesOutside: k at: p]
            | scenario(k, ts):s items(r, bg, [n + 1]):rest -> [self add: s to: rest]
scenario(k, ts) = ![pos]:p head(GhScenario, k, ts):s steps:ss examples([self isOutline: k]):es
              -> [self scenario: s keyword: k steps: ss examples: es at: p]
examples(outline) = (ign(false)*:ts ![pos]:p ?[self isExamplesAt: p]
                    ( ?[outline] head(GhExamples, [self sectionAt: p], ts):e blank* table?:t -> [self examples: e table: t]
                    | ![self failAt: p message: ''Examples: seulement dans un Scenario Outline''] ))*
-- étapes : mot-clé, texte, puis une table ou une doc string (après des lignes vides ou des commentaires)
steps       = step*
step        = blank* ![pos]:p :l ![self stepOf: l]:kw ?[kw notNil] blank* (table | docString)?:a
              -> [self step: kw line: l at: p argument: a]
table       = ![pos]:p (row:r comment* -> [r])+:rs -> [self table: rs at: p]
row         = ![pos]:p :l ?[self isRow: l] -> [{self cellsOf: l trimSeparators at: p. p}]
docString   = ![pos]:p :open ?[self isDocOpen: open] ![self delimiterOf: open]:dl (:l ?[l trimSeparators ~= dl] -> [l])*:ls
              ( :c -> [self docString: open delimiter: dl lines: ls at: p]
              | ![self failAt: p message: ''doc string non fermée''] )
' ]
  GherkinGrammar class >> stepKeywords [ ^#(#('Given ' #context) #('When ' #action) #('Then ' #outcome) #('And ' #conjunction) #('But ' #conjunction) #('* ' #conjunction)) ]
  GherkinGrammar class >> sectionKeywords [ ^#('Feature' 'Rule' 'Background' 'Scenario Outline' 'Scenario Template' 'Scenario' 'Example' 'Examples' 'Scenarios') ]

  failAt: n message: aString [ ^GherkinError new line: n; signal: aString ]
  examplesOutside: k at: n [ ^self failAt: n message: k , ': hors d''un Scenario Outline' ]
  trimmedAt: i [ ^(input at: i) trimSeparators ]
  "--- lignes"
  isIgnorable: l [ | t | t := l trimSeparators. ^t isEmpty or: [t first = $# or: [t first = $@]] ]
  isBlankOrComment: l [ | t | t := l trimSeparators. ^t isEmpty or: [t first = $#] ]
  isComment: l [ | t | t := l trimSeparators. ^t notEmpty and: [t first = $#] ]
  isRow: l [ ^l trimSeparators startsWith: '|' ]
  isDocOpen: l [ | t | t := l trimSeparators. ^(t startsWith: '"""') or: [t startsWith: '```'] ]
  delimiterOf: l [ ^(l trimSeparators startsWith: '"""') ifTrue: ['"""'] ifFalse: ['```'] ]
  "mot-clé de section en tête de la ligne (avec ses deux-points), ou nil"
  sectionOf: l [
    | t |
    t := l trimSeparators.
    self class sectionKeywords do: [:k | (t startsWith: k , ':') ifTrue: [^k]].
    ^nil
  ]
  sectionAt: i [ ^i <= limit ifTrue: [self sectionOf: (input at: i)] ifFalse: [nil] ]
  isExamplesAt: i [ | k | k := self sectionAt: i. ^k = 'Examples' or: [k = 'Scenarios'] ]
  isOutline: k [ ^k = 'Scenario Outline' or: [k = 'Scenario Template'] ]
  stepOf: l [
    | t |
    t := l trimSeparators.
    self class stepKeywords do: [:p | (t startsWith: (p at: 1)) ifTrue: [^p]].
    t = '*' ifTrue: [^#('* ' #conjunction)].
    ^nil
  ]
  isDescription: l [
    | t |
    (self sectionOf: l) isNil ifFalse: [^false].
    (self stepOf: l) isNil ifFalse: [^false].
    t := l trimSeparators.
    ^((t startsWith: '@') or: [(t startsWith: '#') or: [t startsWith: '|']]) not
  ]
  "ligne ignorable : ses tags (rien pour une ligne vide ou un commentaire)"
  ignore: l before: before at: n [
    | t lang words |
    t := l trimSeparators.
    t isEmpty ifTrue: [^#()].
    t first = $# ifTrue: [
      (before and: [(t indexOfSubstring: 'language:') > 0]) ifTrue: [
        lang := (t copyFrom: (t indexOfSubstring: 'language:') + 9 to: t size) trimSeparators.
        lang = 'en' ifFalse: [^self failAt: n message: 'langue non prise en charge : ' , lang , ' (seulement en)']].
      ^#()].
    words := (t copyFrom: 1 to: ((t indexOfSubstring: ' #') = 0 ifTrue: [t size] ifFalse: [(t indexOfSubstring: ' #') - 1])) substrings.
    words do: [:w | (w first = $@ and: [w size > 1]) ifFalse: [^self failAt: n message: 'tag invalide : ' , w]].
    ^words asArray
  ]
  "--- arbre"
  document: aFeature [ | d | d := GhDocument new. d line: 1. aFeature isNil ifFalse: [d feature: aFeature]. ^d ]
  fill: aNode keyword: k line: l at: n tags: tagLists description: lines [
    | d tags name |
    name := (l trimSeparators copyFrom: k size + 2 to: l trimSeparators size) trimSeparators.
    tags := OrderedCollection new.
    tagLists do: [:ts | tags addAll: ts].
    d := WriteStream on: (String new: 64).
    lines do: [:x | | t |
      t := x trimSeparators.
      (t isEmpty and: [d contents isEmpty]) ifFalse: [d contents isEmpty ifFalse: [d nl]. d nextPutAll: t]].
    aNode keyword: k; name: name; tags: tags asArray; line: n.
    aNode description: d contents trimSeparators.
    ^aNode
  ]
  children: pair of: aFeature [
    "(la vérification d'un Background y créait children)"
    (pair at: 1) isNil ifFalse: [aFeature children. aFeature background: (pair at: 1)].
    "children et examples sont créés à la première écriture (comme le parseur d'avant)"
    (pair at: 2) do: [:c | aFeature children add: c].
    ^aFeature
  ]
  hasTags: tagLists [ ^tagLists anySatisfy: [:ts | ts notEmpty] ]
  add: aNode to: pair [ (pair at: 2) addFirst: aNode. ^pair ]
  steps: aCollection of: aNode [ aNode steps addAll: aCollection. ^aNode ]
  scenario: s keyword: k steps: ss examples: es at: n [
    s keyword: (k = 'Example' ifTrue: ['Scenario'] ifFalse: [k = 'Scenario Template' ifTrue: ['Scenario Outline'] ifFalse: [k]]).
    s steps addAll: ss.
    es do: [:e | s examples add: e].
    (s isOutline and: [s examples isEmpty]) ifTrue: [^self failAt: n message: 'Scenario Outline sans Examples'].
    ^s
  ]
  examples: e table: t [ t isNil ifFalse: [e table: t]. ^e ]
  step: kw line: l at: n argument: a [
    | st t |
    t := l trimSeparators.
    st := GhStep new.
    st line: n; keyword: (kw at: 1) trimSeparators; keywordType: (kw at: 2).
    st text: (t size < (kw at: 1) size ifTrue: [''] ifFalse: [(t copyFrom: (kw at: 1) size + 1 to: t size) trimSeparators]).
    a isNil ifFalse: [st argument: a].
    ^st
  ]
  table: rows at: n [
    | t width |
    t := GhDataTable new.
    t line: n.
    width := (rows first at: 1) size.
    rows do: [:r | (r at: 1) size = width ifFalse: [
      ^self failAt: (r at: 2) message: 'nombre de cellules différent (' , (r at: 1) size printString , ' au lieu de ' , width printString , ')']].
    ^t raw: (rows collect: [:r | r at: 1]) asArray; lines: (rows collect: [:r | r at: 2]) asArray; yourself
  ]
  "cellules d'une ligne | a | b | (échappements \| \\ \n), blancs retirés"
  cellsOf: aLine at: n [
    | cells cur i c |
    (aLine last = $|) ifFalse: [^self failAt: n message: 'une rangée de table finit par |'].
    "une rangée commence par | (isRow:) : la première cellule s'ouvre après lui"
    (aLine first = $|) ifFalse: [^self failAt: n message: 'une rangée de table commence par |'].
    cells := OrderedCollection new. cur := WriteStream on: (String new: 16). i := 2.
    [i <= aLine size] whileTrue: [
      c := aLine at: i.
      c = $| ifTrue: [cells add: cur contents trimSeparators. cur := WriteStream on: (String new: 16)] ifFalse: [
      (c = $\ and: [i < aLine size]) ifTrue: [
        i := i + 1. c := aLine at: i.
        c = $n ifTrue: [cur nextPut: (Character value: 10)] ifFalse: [(c = $| or: [c = $\]) ifTrue: [cur nextPut: c] ifFalse: [cur nextPut: $\; nextPut: c]]]
      ifFalse: [cur nextPut: c]].
      i := i + 1].
    ^cells asArray
  ]
  docString: open delimiter: delim lines: ls at: n [
    | d indent out first line |
    d := GhDocString new.
    d line: n.
    indent := (open indexOfSubstring: delim) - 1.
    d delimiter: delim.
    line := (open trimSeparators copyFrom: 4 to: open trimSeparators size) trimSeparators.
    d mediaType: (line isEmpty ifTrue: [nil] ifFalse: [line]).
    out := WriteStream on: (String new: 128). first := true.
    ls do: [:x |
      "indentation de l'ouverture retirée"
      line := (x size >= indent and: [(x copyFrom: 1 to: indent) trimSeparators isEmpty])
        ifTrue: [x copyFrom: indent + 1 to: x size] ifFalse: [x trimSeparators].
      delim = '"""' ifTrue: [line := self replace: '\"\"\"' with: '"""' in: line].
      first ifFalse: [out nl]. first := false.
      out nextPutAll: line].
    ^d content: out contents; yourself
  ]
  replace: old with: new in: aString [
    | i r |
    r := aString. i := r indexOfSubstring: old.
    [i > 0] whileTrue: [r := (r copyFrom: 1 to: i - 1) , new , (r copyFrom: i + old size to: r size). i := r indexOfSubstring: old startingAt: i + new size].
    ^r
  ]
]

Eval [ GherkinGrammar compileGrammar ]

Object subclass: GherkinParser [
  GherkinParser class >> parse: aString [
    ^GherkinGrammar parse: (aString copyReplacing: (Character value: 13) with: (Character value: 32)) linesWithFinal asArray
  ]
  GherkinParser class >> parse: aString uri: aPath [ ^(self parse: aString) uri: aPath; yourself ]
  "mots-clés des étapes et leur genre"
  GherkinParser class >> stepKeywords [ ^GherkinGrammar stepKeywords ]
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
    values keysAndValuesDo: [:k :v | r := GherkinGrammar new replace: '<' , k , '>' with: v in: r].
    ^r
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Character Dictionary Error Grammar Object OrderedCollection String WriteStream"
