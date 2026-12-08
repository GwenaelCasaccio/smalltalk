"Plans (étape 8) : exports par visiteurs. OutlineExporter (OutlineVisitor qui écrit dans un flux ;
 profondeur, enfants groupés en listes : tâches et cases consécutives) ; formats enregistrés
 (OutlineExporter formats : #text #markdown #html #org → classe ; register:class: pour en ajouter ;
 extension de fichier par défaut : extension) :
 - #text : plan indenté (libellés de l'arbre), notes, grilles, code et résultats ;
 - #markdown : titres pour les sections (le plan = #), listes de tâches - [ ] / - [x], tableaux
   GFM, blocs ``` ; ancres HTML (id nN) sur les cibles de liens internes ;
 - #html : page autonome (UTF-8, style intégré), sections, listes de tâches, tableaux, code ;
 - #org : relisible par Emacs (titres *, TODO/DONE, [#A], :étiquettes:, DEADLINE, #+BEGIN_SRC).
 Un genre de nœud sans méthode dédiée s'exporte par son outlineLabel (visitNode:). Outline
 exportAs: #fmt (texte), exportAs:to: (fichier) ; outil : Plan ▸ Exporter ▸ ; commande des shells
 outline export: 'plan.st' as: #html (texte), export:as:to:."

OutlineVisitor subclass: OutlineExporter [
  | out depth outline targets |
  Formats := nil.
  OutlineExporter class >> formats [
    ^Formats ifNil: [Formats := Dictionary new
      at: #text put: OutlineTextExporter;
      at: #markdown put: OutlineMarkdownExporter;
      at: #html put: OutlineHtmlExporter;
      at: #org put: OutlineOrgExporter;
      yourself]
  ]
  OutlineExporter class >> register: aSymbol class: anExporterClass [ self formats at: aSymbol put: anExporterClass ]
  OutlineExporter class >> formatNames [ ^self formats keys sortedCopyBy: [:a :b | a <= b] ]
  OutlineExporter class >> for: aSymbol [
    ^self formats at: aSymbol ifAbsent: [OutlineError signal: 'unknown export format ' , aSymbol printString]
  ]
  "extension des fichiers produits"
  OutlineExporter class >> extension [ ^'txt' ]
  OutlineExporter class >> label [ ^self name ]
  export: anOutline [
    outline := anOutline.
    out := WriteStream on: (String new: 1024).
    depth := 0.
    targets := Set new.
    anOutline allDo: [:n | (n isLink and: [n isInternal]) ifTrue: [targets add: n target]].
    self visit: anOutline.
    ^out contents
  ]
  out [ ^out ]
  nl [ out nextPut: (Character value: 10) ]
  "le nœud est visé par un lien interne : son ancre"
  isTarget: aNode [ ^aNode rawId notNil and: [targets includes: aNode rawId] ]
  anchorOf: aNode [ ^'n' , aNode rawId printString ]
  "les enfants d'un nœud, un niveau plus bas ; tâches et cases consécutives forment une liste
   (startList / endList)"
  childrenOf: aNode [
    | inList |
    aNode hasChildren ifFalse: [^self].
    depth := depth + 1.
    inList := false.
    aNode children do: [:c |
      (self isListItem: c)
        ifTrue: [inList ifFalse: [self startList. inList := true]]
        ifFalse: [inList ifTrue: [self endList. inList := false]].
      c accept: self].
    inList ifTrue: [self endList].
    depth := depth - 1
  ]
  isListItem: aNode [ ^aNode isTask or: [aNode isCheckItem] ]
  startList [ ]
  endList [ ]
  visitNode: aNode [ self childrenOf: aNode ]
  "texte d'une cellule"
  cell: v [ ^v isNil ifTrue: [''] ifFalse: [v displayString] ]
  dueText: aTask [ ^aTask due isNil ifTrue: [nil] ifFalse: [aTask due displayString] ]
  "cible d'un lien vers l'extérieur, ou nil si elle n'est pas sûre : seuls http, https, mailto et
   les chemins relatifs ou absolus sans schéma ; aucun caractère de contrôle ni blanc (un schéma
   déguisé, java\tscript:, est refusé)"
  safeHref: aString [
    | colon stop scheme |
    aString isString ifFalse: [^nil].
    aString isEmpty ifTrue: [^nil].
    (aString detect: [:c | c value < 33 or: [c value = 127]] ifNone: [nil]) isNil ifFalse: [^nil].
    colon := aString indexOf: $:.
    colon = 0 ifTrue: [^aString].
    stop := (aString detect: [:c | '/?#' includes: c] ifNone: [nil]).
    (stop notNil and: [(aString indexOf: stop) < colon]) ifTrue: [^aString].
    scheme := (aString copyFrom: 1 to: colon - 1) asLowercase.
    ^(#('http' 'https' 'mailto') includes: scheme) ifTrue: [aString] ifFalse: [nil]
  ]
  "caractères de s qui satisfont aBlock (String)"
  keep: s where: aBlock [ | w | w := WriteStream on: (String new: s size). s do: [:c | (aBlock value: c) ifTrue: [w nextPut: c]]. ^w contents ]
  percentAngles: s [
    | w |
    w := WriteStream on: (String new: s size).
    s do: [:c | c = $< ifTrue: [w nextPutAll: '%3C'] ifFalse: [c = $> ifTrue: [w nextPutAll: '%3E'] ifFalse: [w nextPut: c]]].
    ^w contents
  ]
  linkHref: aLink [ ^aLink isInternal ifTrue: ['#n' , aLink target printString] ifFalse: [self safeHref: aLink target displayString] ]
  lines: aString [ ^aString linesWithFinal ]
]

"--- texte"
OutlineExporter subclass: OutlineTextExporter [
  OutlineTextExporter class >> label [ ^'texte' ]
  indent [ ^String new: (depth - 1 max: 0) * 2 withAll: $  ]
  block: aString [ (self lines: aString) do: [:l | out nextPutAll: self indent; nextPutAll: '  '; nextPutAll: l. self nl] ]
  visitOutline: o [
    out nextPutAll: o title. self nl.
    out nextPutAll: (String new: (Utf8 columnsOf: o title) withAll: $=). self nl.
    self childrenOf: o
  ]
  visitNode: n [ out nextPutAll: self indent; nextPutAll: n outlineLabel. self nl. self childrenOf: n ]
  visitNote: n [ out nextPutAll: self indent; nextPutAll: '¶'. self nl. self block: n text. self childrenOf: n ]
  visitTable: n [
    out nextPutAll: self indent; nextPutAll: n outlineLabel. self nl.
    self block: n outlineDetail.
    self childrenOf: n
  ]
  visitCode: n [
    out nextPutAll: self indent; nextPutAll: '» code ('; nextPutAll: n language; nextPutAll: ')'. self nl.
    self block: n source.
    n result isNil ifFalse: [
      (n result includes: (Character value: 10))
        ifTrue: [out nextPutAll: self indent; nextPutAll: '  →'. self nl. self block: n result]
        ifFalse: [out nextPutAll: self indent; nextPutAll: '  → '; nextPutAll: n result. self nl]].
    self childrenOf: n
  ]
]

"--- Markdown"
OutlineExporter subclass: OutlineMarkdownExporter [
  | listDepth |
  OutlineMarkdownExporter class >> extension [ ^'md' ]
  OutlineMarkdownExporter class >> label [ ^'Markdown' ]
  listIndent [ ^String new: ((listDepth ifNil: [0]) - 1 max: 0) * 2 withAll: $  ]
  inList [ ^(listDepth ifNil: [0]) > 0 ]
  anchor: n [ (self isTarget: n) ifTrue: [out nextPutAll: '<a id="'; nextPutAll: (self anchorOf: n); nextPutAll: '"></a>'] ]
  "paragraphe : dans une liste, indenté sous l'élément"
  paragraph: aString [
    | pre |
    pre := self inList ifTrue: [self listIndent , '  '] ifFalse: [''].
    self nl.
    (self lines: (self md: aString)) do: [:l | out nextPutAll: pre; nextPutAll: l. self nl].
    self inList ifFalse: [self nl]
  ]
  escape: s [
    | w |
    w := WriteStream on: (String new: s size).
    s do: [:c | c = $< ifTrue: [w nextPutAll: '&lt;'] ifFalse: [('|\' includes: c) ifTrue: [w nextPut: $\]. w nextPut: c]].
    ^w contents
  ]
  "texte : pas de HTML brut (< échappé)"
  md: s [
    | w |
    w := WriteStream on: (String new: s size).
    s do: [:c | c = $< ifTrue: [w nextPutAll: '&lt;'] ifFalse: [w nextPut: c]].
    ^w contents
  ]
  "libellé d'un lien : pas de lien forgé ([ ] échappés)"
  mdLabel: s [
    | w |
    w := WriteStream on: (String new: s size).
    (self md: s) do: [:c | ('[]\' includes: c) ifTrue: [w nextPut: $\]. w nextPut: c].
    ^w contents
  ]
  "clôture d'un bloc de code : plus longue que toute suite d'accents graves du contenu"
  fenceFor: aString [
    | run best |
    run := 0. best := 0.
    aString do: [:c | c = $` ifTrue: [run := run + 1. best := best max: run] ifFalse: [run := 0]].
    ^String new: (best + 1 max: 3) withAll: $`
  ]
  visitOutline: o [
    out nextPutAll: '# '; nextPutAll: (self md: o title). self nl.
    self childrenOf: o
  ]
  visitSection: n [
    | saved |
    self nl.
    out nextPutAll: (String new: (depth + 1 min: 6) withAll: $#); space.
    self anchor: n.
    out nextPutAll: (self md: n title); nextPutAll: n progressSuffix. self nl.
    saved := listDepth. listDepth := 0.
    self childrenOf: n.
    listDepth := saved
  ]
  startList [ self inList ifFalse: [self nl] ]
  "une ligne vide après une liste de premier niveau (liste « serrée » : pas entre les éléments)"
  endList [ self inList ifFalse: [self nl] ]
  item: aNode do: aBlock [
    listDepth := (listDepth ifNil: [0]) + 1.
    out nextPutAll: self listIndent; nextPutAll: '- '.
    aBlock value.
    "ancre en fin de ligne : la case [ ] doit suivre « - » (listes de tâches GFM)"
    (self isTarget: aNode) ifTrue: [out space. self anchor: aNode].
    self nl.
    self childrenOf: aNode.
    listDepth := listDepth - 1
  ]
  visitTask: n [
    self item: n do: [| d |
      out nextPutAll: (n isComplete ifTrue: ['[x] '] ifFalse: ['[ ] ']).
      (n state == n workflow initialState or: [n isComplete]) ifFalse: [out nextPutAll: '*'; nextPutAll: n state; nextPutAll: '* '].
      n priority isNil ifFalse: [out nextPutAll: '**#'; print: n priority; nextPutAll: '** '].
      out nextPutAll: (self md: n title).
      d := self dueText: n.
      d isNil ifFalse: [out nextPutAll: ' — échéance '; nextPutAll: (self md: d)].
      n tags do: [:t | out nextPutAll: ' `'; nextPutAll: t; nextPut: $`]]
  ]
  visitCheckItem: n [ self item: n do: [out nextPutAll: (n isChecked ifTrue: ['[x] '] ifFalse: ['[ ] ']); nextPutAll: (self md: n label)] ]
  visitChecklist: n [
    self inList
      ifTrue: [self item: n do: [out nextPutAll: '**'; nextPutAll: (self md: n title); nextPutAll: '**'; nextPutAll: n progressSuffix]]
      ifFalse: [self nl. self anchor: n. out nextPutAll: '**'; nextPutAll: (self md: n title); nextPutAll: '**'; nextPutAll: n progressSuffix. self nl. self childrenOf: n]
  ]
  visitNote: n [ self anchor: n. self paragraph: n text. self childrenOf: n ]
  visitTable: n [
    | pre |
    pre := self inList ifTrue: [self listIndent , '  '] ifFalse: [''].
    self nl.
    n title isEmpty ifFalse: [out nextPutAll: pre; nextPutAll: '*'; nextPutAll: (self md: n title); nextPutAll: '*'. self nl. self nl].
    n rows doWithIndex: [:r :i |
      out nextPutAll: pre; nextPut: $|.
      r do: [:v | out space; nextPutAll: (self escape: (self cell: v)); nextPutAll: ' |'].
      self nl.
      i = 1 ifTrue: [out nextPutAll: pre; nextPut: $|. r do: [:v | out nextPutAll: ' --- |']. self nl]].
    self nl.
    self childrenOf: n
  ]
  visitCode: n [
    | pre f lang |
    pre := self inList ifTrue: [self listIndent , '  '] ifFalse: [''].
    self nl.
    f := self fenceFor: n source.
    "le langage suit la clôture : seulement lettres, chiffres, - et _"
    lang := self keep: n language asString where: [:c | c isLetter or: [c isDigit or: ['-_' includes: c]]].
    out nextPutAll: pre; nextPutAll: f; nextPutAll: lang. self nl.
    (self lines: n source) do: [:l | out nextPutAll: pre; nextPutAll: l. self nl].
    out nextPutAll: pre; nextPutAll: f. self nl.
    n result isNil ifFalse: [
      f := self fenceFor: n result.
      out nextPutAll: pre; nextPutAll: 'Résultat :'. self nl.
      out nextPutAll: pre; nextPutAll: f. self nl.
      (self lines: n result) do: [:l | out nextPutAll: pre; nextPutAll: l. self nl].
      out nextPutAll: pre; nextPutAll: f. self nl].
    self nl.
    self childrenOf: n
  ]
  "lien sûr : [libellé](cible) ; sinon le libellé seul"
  linkText: n [
    | href |
    href := self linkHref: n.
    ^href isNil
      ifTrue: [self mdLabel: n label]
      ifFalse: ['[' , (self mdLabel: n label) , '](<' , (self percentAngles: href) , '>)']
  ]
  visitLink: n [
    self inList
      ifTrue: [self item: n do: [out nextPutAll: (self linkText: n)]]
      ifFalse: [self nl. out nextPutAll: (self linkText: n). self nl. self nl. self childrenOf: n]
  ]
  visitNode: n [ self paragraph: n outlineLabel. self childrenOf: n ]
]

"--- HTML"
OutlineExporter subclass: OutlineHtmlExporter [
  OutlineHtmlExporter class >> extension [ ^'html' ]
  OutlineHtmlExporter class >> label [ ^'HTML' ]
  OutlineHtmlExporter class >> style [
    ^'body{font-family:sans-serif;max-width:50em;margin:2em auto;padding:0 1em;line-height:1.4}
ul.tasks{list-style:none;padding-left:1.2em}
.done{color:#777;text-decoration:line-through}
.prio{font-weight:bold;color:#b00}
.state{font-size:.8em;text-transform:uppercase;color:#05a}
.tag{font-size:.8em;background:#eee;border-radius:3px;padding:0 .3em;margin-left:.3em}
time{color:#a60}
table{border-collapse:collapse}td,th{border:1px solid #ccc;padding:.2em .6em}th{background:#f3f3f3}
pre{background:#f6f6f6;padding:.5em}pre.result{background:#eef6ee}'
  ]
  esc: s [
    | w |
    w := WriteStream on: (String new: s size + 8).
    s do: [:c |
      c = $& ifTrue: [w nextPutAll: '&amp;'] ifFalse: [
      c = $< ifTrue: [w nextPutAll: '&lt;'] ifFalse: [
      c = $> ifTrue: [w nextPutAll: '&gt;'] ifFalse: [
      c = $" ifTrue: [w nextPutAll: '&quot;'] ifFalse: [w nextPut: c]]]]].
    ^w contents
  ]
  idAttr: n [ ^(self isTarget: n) ifTrue: [' id="' , (self anchorOf: n) , '"'] ifFalse: [''] ]
  visitOutline: o [
    out nextPutAll: '<!DOCTYPE html>'. self nl.
    out nextPutAll: '<html><head><meta charset="utf-8"><title>'; nextPutAll: (self esc: o title); nextPutAll: '</title>'. self nl.
    out nextPutAll: '<style>'; nextPutAll: self class style; nextPutAll: '</style></head><body>'. self nl.
    out nextPutAll: '<h1>'; nextPutAll: (self esc: o title); nextPutAll: '</h1>'. self nl.
    self childrenOf: o.
    out nextPutAll: '</body></html>'. self nl
  ]
  visitSection: n [
    | h |
    h := (depth + 1 min: 6) printString.
    out nextPutAll: '<section'; nextPutAll: (self idAttr: n); nextPutAll: '><h'; nextPutAll: h; nextPutAll: '>';
      nextPutAll: (self esc: n title); nextPutAll: (self esc: n progressSuffix); nextPutAll: '</h'; nextPutAll: h; nextPutAll: '>'. self nl.
    self childrenOf: n.
    out nextPutAll: '</section>'. self nl
  ]
  startList [ out nextPutAll: '<ul class="tasks">'. self nl ]
  endList [ out nextPutAll: '</ul>'. self nl ]
  checkbox: aBoolean [ out nextPutAll: '<input type="checkbox" disabled'; nextPutAll: (aBoolean ifTrue: [' checked'] ifFalse: ['']); nextPutAll: '> ' ]
  visitTask: n [
    | d |
    out nextPutAll: '<li'; nextPutAll: (self idAttr: n); nextPutAll: '>'.
    self checkbox: n isComplete.
    (n state == n workflow initialState or: [n isComplete]) ifFalse: [out nextPutAll: '<span class="state">'; nextPutAll: (self esc: n state); nextPutAll: '</span> '].
    n priority isNil ifFalse: [out nextPutAll: '<span class="prio">#'; print: n priority; nextPutAll: '</span> '].
    out nextPutAll: '<span'; nextPutAll: (n isComplete ifTrue: [' class="done"'] ifFalse: ['']); nextPutAll: '>'; nextPutAll: (self esc: n title); nextPutAll: '</span>'.
    d := self dueText: n.
    d isNil ifFalse: [out nextPutAll: ' <time>'; nextPutAll: (self esc: d); nextPutAll: '</time>'].
    n tags do: [:t | out nextPutAll: '<span class="tag">'; nextPutAll: (self esc: t); nextPutAll: '</span>'].
    n hasChildren ifTrue: [self nl. self childrenOf: n].
    out nextPutAll: '</li>'. self nl
  ]
  visitCheckItem: n [
    out nextPutAll: '<li'; nextPutAll: (self idAttr: n); nextPutAll: '>'.
    self checkbox: n isChecked.
    out nextPutAll: (self esc: n label).
    n hasChildren ifTrue: [self nl. self childrenOf: n].
    out nextPutAll: '</li>'. self nl
  ]
  visitChecklist: n [
    out nextPutAll: '<p'; nextPutAll: (self idAttr: n); nextPutAll: '><strong>'; nextPutAll: (self esc: n title); nextPutAll: '</strong>'; nextPutAll: (self esc: n progressSuffix); nextPutAll: '</p>'. self nl.
    self childrenOf: n
  ]
  visitNote: n [
    out nextPutAll: '<p'; nextPutAll: (self idAttr: n); nextPutAll: '>'.
    (n text splitLines) do: [:l | out nextPutAll: (self esc: l)] separatedBy: [out nextPutAll: '<br>'].
    out nextPutAll: '</p>'. self nl.
    self childrenOf: n
  ]
  visitTable: n [
    out nextPutAll: '<table'; nextPutAll: (self idAttr: n); nextPutAll: '>'. self nl.
    n title isEmpty ifFalse: [out nextPutAll: '<caption>'; nextPutAll: (self esc: n title); nextPutAll: '</caption>'. self nl].
    n rows doWithIndex: [:r :i | | tag |
      tag := i = 1 ifTrue: ['th'] ifFalse: ['td'].
      out nextPutAll: '<tr>'.
      r do: [:v | out nextPutAll: '<'; nextPutAll: tag; nextPutAll: '>'; nextPutAll: (self esc: (self cell: v)); nextPutAll: '</'; nextPutAll: tag; nextPutAll: '>'].
      out nextPutAll: '</tr>'. self nl].
    out nextPutAll: '</table>'. self nl.
    self childrenOf: n
  ]
  visitCode: n [
    out nextPutAll: '<pre'; nextPutAll: (self idAttr: n); nextPutAll: '><code class="language-'; nextPutAll: (self esc: n language); nextPutAll: '">';
      nextPutAll: (self esc: n source); nextPutAll: '</code></pre>'. self nl.
    n result isNil ifFalse: [out nextPutAll: '<pre class="result">'; nextPutAll: (self esc: n result); nextPutAll: '</pre>'. self nl].
    self childrenOf: n
  ]
  "lien sûr ; sinon le libellé seul (cible refusée : javascript:, data:…)"
  visitLink: n [
    | href |
    href := self linkHref: n.
    href isNil
      ifTrue: [out nextPutAll: '<p>'; nextPutAll: (self esc: n label); nextPutAll: '</p>']
      ifFalse: [out nextPutAll: '<p><a href="'; nextPutAll: (self esc: href); nextPutAll: '">'; nextPutAll: (self esc: n label); nextPutAll: '</a></p>'].
    self nl.
    self childrenOf: n
  ]
  visitNode: n [ out nextPutAll: '<p>'; nextPutAll: (self esc: n outlineLabel); nextPutAll: '</p>'. self nl. self childrenOf: n ]
]

"--- Org (Emacs) : sections et tâches = titres ; le reste dans le corps"
OutlineExporter subclass: OutlineOrgExporter [
  OutlineOrgExporter class >> extension [ ^'org' ]
  OutlineOrgExporter class >> label [ ^'Org (Emacs)' ]
  stars [ ^String new: (depth max: 1) withAll: $* ]
  dayAbbrev: aDate [ ^#('Mon' 'Tue' 'Wed' 'Thu' 'Fri' 'Sat' 'Sun') at: aDate dayOfWeek ]
  customId: n [
    (self isTarget: n) ifTrue: [
      out nextPutAll: ':PROPERTIES:'. self nl.
      out nextPutAll: ':CUSTOM_ID: '; nextPutAll: (self anchorOf: n). self nl.
      out nextPutAll: ':END:'. self nl]
  ]
  "les tâches et cases sont des titres (tâches) ou des listes (cases) : pas de liste HTML ici"
  isListItem: aNode [ ^false ]
  visitOutline: o [
    out nextPutAll: '#+TITLE: '; nextPutAll: o title. self nl.
    out nextPutAll: '#+TODO: '.
    (o workflow states reject: [:s | o workflow isDone: s]) do: [:s | out nextPutAll: s asUppercase; space].
    out nextPutAll: '|'.
    o workflow doneStates do: [:s | out space; nextPutAll: s asUppercase].
    self nl.
    self childrenOf: o
  ]
  visitSection: n [
    out nextPutAll: self stars; space; nextPutAll: n title; nextPutAll: n progressSuffix. self nl.
    self customId: n.
    self childrenOf: n
  ]
  visitTask: n [
    out nextPutAll: self stars; space; nextPutAll: n state asUppercase; space.
    n priority isNil ifFalse: [out nextPutAll: '[#'; nextPut: (n priority <= 26 ifTrue: [Character value: 64 + n priority] ifFalse: [$Z]); nextPutAll: '] '].
    out nextPutAll: n title.
    n tags isEmpty ifFalse: [out nextPutAll: ' :'. n tags do: [:t | out nextPutAll: t; nextPut: $:]].
    self nl.
    (n due isKindOf: Date) ifTrue: [out nextPutAll: 'DEADLINE: <'; nextPutAll: n due isoString; space; nextPutAll: (self dayAbbrev: n due); nextPutAll: '>'. self nl].
    self customId: n.
    self childrenOf: n
  ]
  visitChecklist: n [ out nextPutAll: n title; nextPutAll: n progressSuffix. self nl. self childrenOf: n. self nl ]
  visitCheckItem: n [ out nextPutAll: '- '; nextPutAll: (n isChecked ifTrue: ['[X] '] ifFalse: ['[ ] ']); nextPutAll: n label. self nl. self childrenOf: n ]
  visitNote: n [ (self lines: n text) do: [:l | out nextPutAll: l. self nl]. self nl. self childrenOf: n ]
  visitTable: n [
    n title isEmpty ifFalse: [out nextPutAll: '#+CAPTION: '; nextPutAll: n title. self nl].
    n rows doWithIndex: [:r :i |
      out nextPut: $|.
      r do: [:v | out space. (self cell: v) do: [:c | out nextPut: (c = $| ifTrue: [$/] ifFalse: [c])]. out nextPutAll: ' |'].
      self nl.
      i = 1 ifTrue: [
        out nextPut: $|.
        r doWithIndex: [:v :k | out nextPutAll: '---'. k < r size ifTrue: [out nextPut: $+]].
        out nextPut: $|. self nl]].
    self nl.
    self childrenOf: n
  ]
  visitCode: n [
    out nextPutAll: '#+BEGIN_SRC '; nextPutAll: n language. self nl.
    (self lines: n source) do: [:l | out nextPutAll: l. self nl].
    out nextPutAll: '#+END_SRC'. self nl.
    n result isNil ifFalse: [
      out nextPutAll: '#+RESULTS:'. self nl.
      (self lines: n result) do: [:l | out nextPutAll: ': '; nextPutAll: l. self nl]].
    self nl.
    self childrenOf: n
  ]
  "lien sûr : [[cible][libellé]] (http, https, mailto tels quels ; un chemin en file:) ; sinon le libellé"
  visitLink: n [
    | href label |
    href := self linkHref: n.
    label := self keep: n label where: [:c | ('[]' includes: c) not].
    href isNil
      ifTrue: [out nextPutAll: label]
      ifFalse: [
        (n isInternal not and: [(href indexOf: $:) > 0 and: [((href copyFrom: 1 to: (href indexOf: $:) - 1) detect: [:c | '/?#' includes: c] ifNone: [nil]) isNil]])
          ifFalse: [n isInternal ifFalse: [href := 'file:' , href]].
        out nextPutAll: '[['; nextPutAll: (self keep: href where: [:c | ('[]' includes: c) not]); nextPutAll: ']['; nextPutAll: label; nextPutAll: ']]'].
    self nl. self nl.
    self childrenOf: n
  ]
  visitNode: n [ out nextPutAll: n outlineLabel. self nl. self childrenOf: n ]
]

Outline extend [
  exportAs: aFormat [ ^(OutlineExporter for: aFormat) new export: self ]
  exportAs: aFormat to: aPath [ Fs write: aPath with: (self exportAs: aFormat). ^aPath ]
]

OutlineTool extend [
  "Plan ▸ Exporter ▸ un format : chemin proposé = fichier du plan avec l'extension du format"
  exportEntries [
    ^OutlineExporter formatNames collect: [:f | ((OutlineExporter for: f) label , '…') -> [self exportAs: f]]
  ]
  exportAs: aFormat [
    | ext base |
    ext := (OutlineExporter for: aFormat) extension.
    base := path isNil
      ifTrue: [outline title , '.' , ext]
      ifFalse: [((path endsWith: '.st') ifTrue: [path copyFrom: 1 to: path size - 3] ifFalse: [path]) , '.' , ext].
    desktop chooseNewFile: 'Exporter (' , (OutlineExporter for: aFormat) label , ')' initial: base then: [:p | | failed |
      failed := false.
      [outline exportAs: aFormat to: p] on: Error do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true].
      failed ifFalse: [desktop message: 'Exporté : ' , p]]
  ]
]

OutlineCommand extend [
  "texte de l'export du plan du fichier"
  export: aPath as: aFormat [ ^(Outline load: (Fs absolute: aPath)) exportAs: aFormat ]
  export: aPath as: aFormat to: aTarget [ ^(Outline load: (Fs absolute: aPath)) exportAs: aFormat to: (Fs absolute: aTarget) ]
  helpText [ ^'outline              open an empty outline (desktop)
  outline file: path  open an outline file (created when saved if it does not exist)
  outline export: path as: #markdown           export (text: #text #markdown #html #org)
  outline export: path as: #html to: target    export to a file' ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Character Date Dictionary Error Fs Outline OutlineCommand OutlineError OutlineTool OutlineVisitor
  Set String Utf8 WriteStream"
