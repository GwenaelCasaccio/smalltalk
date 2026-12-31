"File kinds and the applications that open them (epic #573 step 9), read from the host's freedesktop
 data: shared-mime-info (globs2 and magic under DATA/mime), desktop entries (DATA/applications/*.desktop),
 mimeapps.list and mimeinfo.cache. These files are written by other programs: every parser is bounded
 and raises only its format's error (FileKindError for the MIME data, DesktopEntryError for key files,
 desktop entries and their Exec lines). The directories come from the Platform (Platform >>
 dataDirectories, configDirectories), so a host without them (macOS, the web page, a light vat that
 cannot read them) falls back to a small built-in table of extensions. Launching goes through the
 Platform too: a program is never started through a shell."

Error subclass: FileKindError [
  description [ ^'malformed MIME data' ]
]
Error subclass: DesktopEntryError [
  description [ ^'malformed desktop entry' ]
]

"globs2 of shared-mime-info: lines weight:type:glob[:flags], # comments. Lookup of a name (spec of
 shared-mime-info): literal names first, then *.ext suffixes (the longest), then other globs; case
 folded unless the cs flag; among matches the highest weight, then the longest pattern. Bounds: 2 MiB,
 50 000 lines, 255 bytes a pattern or a type."
Object subclass: MimeGlobs [
  | literals suffixes others |
  MimeGlobs class >> maxBytes [ ^2097152 ]
  MimeGlobs class >> maxLines [ ^50000 ]
  MimeGlobs class >> new [ ^self basicNew initGlobs ]
  MimeGlobs class >> fail: aString [ ^FileKindError new signal: aString ]
  MimeGlobs class >> parse: aString [ ^self new addText: aString ]
  initGlobs [ literals := Dictionary new. suffixes := Dictionary new. others := OrderedCollection new ]
  isEmpty [ ^literals isEmpty and: [suffixes isEmpty and: [others isEmpty]] ]
  size [ ^literals size + suffixes size + others size ]
  "adds the lines of a globs2 text (a later text does not replace an earlier entry of the same pattern)"
  addText: aString [
    | n |
    aString isString ifFalse: [^MimeGlobs fail: 'not a text'].
    aString size > MimeGlobs maxBytes ifTrue: [^MimeGlobs fail: 'globs too large'].
    n := 0.
    aString splitLines do: [:l |
      n := n + 1.
      n > MimeGlobs maxLines ifTrue: [^MimeGlobs fail: 'too many lines'].
      (l isEmpty or: [l first = $#]) ifFalse: [self addLine: l]].
    ^self
  ]
  addLine: l [
    | f w type glob cs |
    f := l splitOn: $:.
    (f size between: 3 and: 4) ifFalse: [^MimeGlobs fail: 'not weight:type:glob'].
    w := f at: 1.
    (w notEmpty and: [w size <= 3 and: [w allSatisfy: [:c | c isDigit]]]) ifFalse: [^MimeGlobs fail: 'bad weight'].
    type := f at: 2. glob := f at: 3.
    (MimeGlobs isType: type) ifFalse: [^MimeGlobs fail: 'bad type'].
    (glob isEmpty or: [glob size > 255 or: [glob includes: $/]]) ifTrue: [^MimeGlobs fail: 'bad glob'].
    cs := f size = 4 and: [((f at: 4) splitOn: $,) includes: 'cs'].
    self add: glob type: type weight: (Integer readFrom: w radix: 10) caseSensitive: cs
  ]
  "type/subtype: printable ASCII without spaces, one slash"
  MimeGlobs class >> isType: t [
    | i |
    (t isString and: [t size between: 3 and: 255]) ifFalse: [^false].
    (t allSatisfy: [:c | c value > 32 and: [c value < 127 and: [c ~= $:]]]) ifFalse: [^false].
    i := t indexOf: $/.
    ^i > 1 and: [i < t size and: [((t copyFrom: i + 1 to: t size) includes: $/) not]]
  ]
  add: glob type: type weight: w caseSensitive: cs [
    | key rec rest |
    rec := {type. w. glob size. cs. glob}.
    (glob anySatisfy: [:c | '*?[' includes: c]) ifFalse: [
      key := cs ifTrue: [glob] ifFalse: [glob asLowercase].
      (literals includesKey: key) ifFalse: [literals at: key put: rec].
      ^self].
    rest := glob copyFrom: 2 to: glob size.
    ((glob startsWith: '*.') and: [(rest anySatisfy: [:c | '*?[' includes: c]) not]) ifTrue: [
      key := cs ifTrue: [rest] ifFalse: [rest asLowercase].
      (suffixes includesKey: key) ifFalse: [suffixes at: key put: rec].
      ^self].
    others add: rec
  ]
  "an entry for a key: a case-sensitive one under the exact key, another under the folded key"
  in: aDictionary key: k lower: low [
    | r |
    r := aDictionary at: k ifAbsent: [nil].
    (r notNil and: [r at: 4]) ifTrue: [^r].
    r := aDictionary at: low ifAbsent: [nil].
    (r notNil and: [(r at: 4) not]) ifTrue: [^r].
    ^nil
  ]
  "the type of a file name, or nil"
  typeOf: aName [
    | low best r |
    low := aName asLowercase.
    r := self in: literals key: aName lower: low.
    r isNil ifFalse: [^r first].
    "suffixes: the longest first (from the first dot)"
    1 to: aName size do: [:i |
      (aName at: i) = $. ifTrue: [
        r := self in: suffixes key: (aName copyFrom: i to: aName size) lower: (low copyFrom: i to: low size).
        r isNil ifFalse: [^r first]]].
    best := nil.
    others do: [:r |
      ((r at: 4) ifTrue: [Glob match: (r at: 5) name: aName] ifFalse: [Glob match: (r at: 5) asLowercase name: low])
        ifTrue: [(best isNil or: [(r at: 2) > (best at: 2) or: [(r at: 2) = (best at: 2) and: [(r at: 3) > (best at: 3)]]]) ifTrue: [best := r]]].
    ^best isNil ifTrue: [nil] ifFalse: [best first]
  ]
]

"magic of shared-mime-info: MIME-Magic header, sections [priority:type] of rules
 [indent]>offset=length(2 bytes, big endian) value [&mask] [~word size] [+range] newline. A rule
 matches when its line matches and, if it has deeper lines, one of them does. Bounds: 4 MiB, 20 000
 sections, 200 000 lines, indent 32, a value of 4096 bytes, an offset plus range plus value within
 the first 64 KiB of a file (a rule beyond is dropped)."
Object subclass: MimeMagic [
  | sections extent |
  MimeMagic class >> maxBytes [ ^4194304 ]
  MimeMagic class >> maxExtent [ ^65536 ]
  MimeMagic class >> fail: aString [ ^FileKindError new signal: aString ]
  MimeMagic class >> new [ ^self basicNew setSections ]
  MimeMagic class >> parse: aString [ ^self new addData: aString ]
  setSections [ sections := OrderedCollection new. extent := 0 ]
  sections [ ^sections ]
  isEmpty [ ^sections isEmpty ]
  "bytes of a file's head the rules look at"
  extent [ ^extent ]
  addData: s [
    | pos header lines sec |
    s isString ifFalse: [^MimeMagic fail: 'not a text'].
    s size > MimeMagic maxBytes ifTrue: [^MimeMagic fail: 'magic too large'].
    header := 'MIME-Magic' , (String with: (Character value: 0) with: (Character value: 10)).
    (s startsWith: header) ifFalse: [^MimeMagic fail: 'not a magic file'].
    pos := header size + 1.
    lines := 0.
    sec := nil.
    [pos <= s size] whileTrue: [
      (s at: pos) = $[
        ifTrue: [| e f p |
          e := pos.
          [e <= s size and: [(s at: e) value ~= 10]] whileTrue: [e := e + 1].
          e > s size ifTrue: [e := 0].
          (e = 0 or: [e - pos > 300]) ifTrue: [^MimeMagic fail: 'bad section'].
          (s at: e - 1) = $] ifFalse: [^MimeMagic fail: 'bad section'].
          f := (s copyFrom: pos + 1 to: e - 2) splitOn: $:.
          f size = 2 ifFalse: [^MimeMagic fail: 'bad section'].
          p := f first.
          (p notEmpty and: [p size <= 3 and: [p allSatisfy: [:c | c isDigit]]]) ifFalse: [^MimeMagic fail: 'bad priority'].
          (MimeGlobs isType: f last) ifFalse: [^MimeMagic fail: 'bad type'].
          sections size >= 20000 ifTrue: [^MimeMagic fail: 'too many sections'].
          sec := {Integer readFrom: p radix: 10. f last. OrderedCollection new}.
          sections add: sec.
          pos := e + 1]
        ifFalse: [
          sec isNil ifTrue: [^MimeMagic fail: 'a rule outside a section'].
          lines := lines + 1.
          lines > 200000 ifTrue: [^MimeMagic fail: 'too many rules'].
          pos := self rule: s at: pos into: (sec at: 3)]].
    sections := (sections asSortedCollection: [:a :b | a first >= b first]) asOrderedCollection.
    ^self
  ]
  "a decimal number at pos up to a byte of stop (or the line's end when stop is nil): {value. next}"
  number: s at: pos max: m [
    | i v |
    i := pos. v := 0.
    [i <= s size and: [(s at: i) isDigit]] whileTrue: [
      v := v * 10 + (s at: i) digitValue.
      v > m ifTrue: [^MimeMagic fail: 'number too large'].
      i := i + 1].
    i = pos ifTrue: [^MimeMagic fail: 'a number expected'].
    ^{v. i}
  ]
  rule: s at: start into: rules [
    | pos indent offset len value mask word range r |
    pos := start. indent := 0.
    (s at: pos) = $> ifFalse: [r := self number: s at: pos max: 32. indent := r first. pos := r last].
    (pos <= s size and: [(s at: pos) = $>]) ifFalse: [^MimeMagic fail: 'a > expected'].
    r := self number: s at: pos + 1 max: MimeMagic maxExtent * 16. offset := r first. pos := r last.
    (pos <= s size and: [(s at: pos) = $=]) ifFalse: [^MimeMagic fail: 'a = expected'].
    pos + 2 > s size ifTrue: [^MimeMagic fail: 'truncated rule'].
    len := (s at: pos + 1) value * 256 + (s at: pos + 2) value.
    (len between: 1 and: 4096) ifFalse: [^MimeMagic fail: 'bad value length'].
    pos := pos + 3.
    pos + len - 1 > s size ifTrue: [^MimeMagic fail: 'truncated value'].
    value := s copyFrom: pos to: pos + len - 1.
    pos := pos + len.
    mask := nil. word := 1. range := 1.
    (pos <= s size and: [(s at: pos) = $&]) ifTrue: [
      pos + len > s size ifTrue: [^MimeMagic fail: 'truncated mask'].
      mask := s copyFrom: pos + 1 to: pos + len.
      pos := pos + len + 1].
    (pos <= s size and: [(s at: pos) = $~]) ifTrue: [
      r := self number: s at: pos + 1 max: 4. word := r first. pos := r last.
      (#(0 1 2 4) includes: word) ifFalse: [^MimeMagic fail: 'bad word size']].
    (pos <= s size and: [(s at: pos) = $+]) ifTrue: [
      r := self number: s at: pos + 1 max: MimeMagic maxExtent. range := r first max: 1. pos := r last].
    (pos <= s size and: [(s at: pos) value = 10]) ifFalse: [^MimeMagic fail: 'end of rule expected'].
    (word > 1 and: [len \\ word ~= 0]) ifTrue: [^MimeMagic fail: 'value not a multiple of the word size'].
    "values of words are big endian in the file, compared in the host's order (little endian)"
    word > 1 ifTrue: [value := self swap: value word: word. mask isNil ifFalse: [mask := self swap: mask word: word]].
    offset + range + len - 1 <= MimeMagic maxExtent ifTrue: [
      extent := extent max: offset + range + len - 1.
      rules add: {indent. offset. value. mask. range}].
    ^pos + 1
  ]
  swap: aString word: w [
    | r |
    r := aString copy.
    1 to: aString size by: w do: [:i | 0 to: w - 1 do: [:k | r at: i + k put: (aString at: i + w - 1 - k)]].
    ^r
  ]
  "--- matching a file's head (a string of its first bytes)"
  typeOfHead: head minPriority: p [
    sections do: [:sec | (sec first >= p and: [self rules: (sec at: 3) match: head]) ifTrue: [^sec at: 2]].
    ^nil
  ]
  typeOfHead: head [ ^self typeOfHead: head minPriority: 0 ]
  rules: rules match: head [
    | i |
    i := 1.
    [i <= rules size] whileTrue: [| r j |
      r := rules at: i.
      j := i + 1.
      [j <= rules size and: [(rules at: j) first > r first]] whileTrue: [j := j + 1].
      ((r first = 0) and: [self rule: r matches: head children: rules from: i + 1 to: j - 1]) ifTrue: [^true].
      i := j].
    ^false
  ]
  rule: r matches: head children: rules from: a to: b [
    | i |
    (self line: r matches: head) ifFalse: [^false].
    a > b ifTrue: [^true].
    i := a.
    [i <= b] whileTrue: [| c j |
      c := rules at: i.
      j := i + 1.
      [j <= b and: [(rules at: j) first > c first]] whileTrue: [j := j + 1].
      (self rule: c matches: head children: rules from: i + 1 to: j - 1) ifTrue: [^true].
      i := j].
    ^false
  ]
  line: r matches: head [
    | off v m |
    off := r at: 2. v := r at: 3. m := r at: 4.
    0 to: (r at: 5) - 1 do: [:d | | o ok |
      o := off + d.
      o + v size > head size ifTrue: [^false].
      ok := true.
      1 to: v size do: [:k | | b |
        ok ifTrue: [
          b := (head at: o + k) value.
          m isNil
            ifTrue: [b = (v at: k) value ifFalse: [ok := false]]
            ifFalse: [(b bitAnd: (m at: k) value) = ((v at: k) value bitAnd: (m at: k) value) ifFalse: [ok := false]]]].
      ok ifTrue: [^true]].
    ^false
  ]
]

"Key files of the freedesktop specifications (desktop entries, mimeapps.list, mimeinfo.cache):
 [Group] lines then key=value, # comments; a key is letters, digits and -, with an optional [locale].
 Answers {group name. Dictionary of key -> raw value} in order; the first of two same keys wins.
 Keys are printable ASCII without = [ ] (mimeapps.list uses MIME types as keys). Bounds: maxBytes
 (given), 20 000 lines, 200 groups."
Object subclass: KeyFile [
  KeyFile class >> fail: aString [ ^DesktopEntryError new signal: aString ]
  KeyFile class >> parse: aString maxBytes: n [
    | groups cur count |
    aString isString ifFalse: [^self fail: 'not a text'].
    aString size > n ifTrue: [^self fail: 'too large'].
    groups := OrderedCollection new. cur := nil. count := 0.
    aString splitLines do: [:l0 | | l |
      count := count + 1.
      count > 20000 ifTrue: [^self fail: 'too many lines'].
      l := (l0 notEmpty and: [l0 last value = 13]) ifTrue: [l0 copyFrom: 1 to: l0 size - 1] ifFalse: [l0].
      (l isEmpty or: [l first = $#]) ifFalse: [
        l first = $[
          ifTrue: [| name |
            (l last = $] and: [l size > 2]) ifFalse: [^self fail: 'bad group'].
            name := l copyFrom: 2 to: l size - 1.
            (name anySatisfy: [:c | c = $[ or: [c = $] or: [c value < 32]]]) ifTrue: [^self fail: 'bad group'].
            groups size >= 200 ifTrue: [^self fail: 'too many groups'].
            cur := {name. Dictionary new}.
            groups add: cur]
          ifFalse: [| i k v |
            cur isNil ifTrue: [^self fail: 'a key outside a group'].
            i := l indexOf: $=.
            i = 0 ifTrue: [^self fail: 'not a key'].
            k := (l copyFrom: 1 to: i - 1) trimSeparators.
            v := (l copyFrom: i + 1 to: l size) trimSeparators.
            (self isKey: k) ifFalse: [^self fail: 'bad key'].
            ((cur at: 2) includesKey: k) ifFalse: [(cur at: 2) at: k put: v]]]].
    ^groups
  ]
  KeyFile class >> isKey: k [
    | i base |
    k isEmpty ifTrue: [^false].
    i := k indexOf: $[.
    base := i = 0 ifTrue: [k] ifFalse: [k copyFrom: 1 to: i - 1].
    (base notEmpty and: [base allSatisfy: [:c | c value > 32 and: [c value < 127 and: [c ~= $= and: [c ~= $]]]]]]) ifFalse: [^false].
    i = 0 ifTrue: [^true].
    ^k last = $] and: [i < (k size - 1) and: [((k copyFrom: i + 1 to: k size - 1) includes: $[) not]]
  ]
  "a string value: \s \n \t \r \\ (a lone or unknown escape is kept)"
  KeyFile class >> unescape: v [
    | w i |
    (v includes: $\) ifFalse: [^v].
    w := WriteStream on: (String new: v size).
    i := 1.
    [i <= v size] whileTrue: [| c |
      c := v at: i.
      (c = $\ and: [i < v size])
        ifTrue: [| d |
          d := v at: i + 1.
          d = $s ifTrue: [w nextPut: $ ] ifFalse: [
          d = $n ifTrue: [w nextPut: (Character value: 10)] ifFalse: [
          d = $t ifTrue: [w nextPut: (Character value: 9)] ifFalse: [
          d = $r ifTrue: [w nextPut: (Character value: 13)] ifFalse: [
          d = $\ ifTrue: [w nextPut: $\] ifFalse: [w nextPut: c; nextPut: d]]]]].
          i := i + 2]
        ifFalse: [w nextPut: c. i := i + 1]].
    ^w contents
  ]
  "a list value, separated by ; (\; inside an item), empty items dropped"
  KeyFile class >> list: v [
    | r w i |
    r := OrderedCollection new.
    w := WriteStream on: String new.
    i := 1.
    [i <= v size] whileTrue: [| c |
      c := v at: i.
      (c = $\ and: [i < v size and: [(v at: i + 1) = $;]])
        ifTrue: [w nextPut: $;. i := i + 2]
        ifFalse: [
          c = $; ifTrue: [r add: w contents. w := WriteStream on: String new] ifFalse: [w nextPut: c].
          i := i + 1]].
    r add: w contents.
    ^(r reject: [:x | x isEmpty]) asArray
  ]
  "the group named aName, a Dictionary, or nil"
  KeyFile class >> group: aName in: groups [ ^(groups detect: [:g | g first = aName] ifNone: [nil]) ifNotNil: [:g | g at: 2] ]
]

"A desktop entry (.desktop) of type Application: name, Exec line, MIME types, flags. Exec is split
 into arguments by the rules of the specification (double quotes, with backslash escapes of the quote, backquote, dollar and backslash inside),
 then field codes expand: %f %u one file (one launch a file when there are several), %F %U the
 files (a whole argument), %c the name, %i --icon and the icon, %k the entry's file, %% a percent,
 deprecated codes dropped; another code is an error. Bounds: 64 KiB a file, an Exec of 4096 bytes and
 256 arguments, a name of 256 bytes, 256 MIME types."
Object subclass: DesktopEntry [
  | id name exec mimeTypes noDisplay terminal icon path |
  DesktopEntry class >> maxBytes [ ^65536 ]
  DesktopEntry class >> fail: aString [ ^DesktopEntryError new signal: aString ]
  "an entry from its text; nil when it is hidden, not an application, or has no Exec"
  DesktopEntry class >> id: anId text: aString path: aPath [
    | g type e |
    g := KeyFile group: 'Desktop Entry' in: (KeyFile parse: aString maxBytes: self maxBytes).
    g isNil ifTrue: [^self fail: 'no [Desktop Entry] group'].
    type := g at: 'Type' ifAbsent: [nil].
    type isNil ifTrue: [^self fail: 'no Type'].
    (g at: 'Hidden' ifAbsent: ['false']) = 'true' ifTrue: [^nil].
    type = 'Application' ifFalse: [^nil].
    (g includesKey: 'Exec') ifFalse: [^nil].
    e := self basicNew.
    e setId: anId name: (KeyFile unescape: (g at: 'Name' ifAbsent: [^self fail: 'no Name']))
      exec: (KeyFile unescape: (g at: 'Exec'))
      mimeTypes: (KeyFile list: (g at: 'MimeType' ifAbsent: ['']))
      noDisplay: (g at: 'NoDisplay' ifAbsent: ['false']) = 'true'
      terminal: (g at: 'Terminal' ifAbsent: ['false']) = 'true'
      icon: (g at: 'Icon' ifAbsent: [nil])
      path: aPath.
    e checkBounds.
    ^e
  ]
  setId: i name: n exec: x mimeTypes: m noDisplay: nd terminal: t icon: ic path: p [
    id := i. name := n. exec := x. mimeTypes := m. noDisplay := nd. terminal := t. icon := ic. path := p
  ]
  checkBounds [
    (name isEmpty or: [name size > 256]) ifTrue: [^DesktopEntry fail: 'bad Name'].
    (name anySatisfy: [:c | c value < 32]) ifTrue: [^DesktopEntry fail: 'control character in Name'].
    exec size > 4096 ifTrue: [^DesktopEntry fail: 'Exec too long'].
    (exec anySatisfy: [:c | c value < 32]) ifTrue: [^DesktopEntry fail: 'control character in Exec'].
    mimeTypes size > 256 ifTrue: [^DesktopEntry fail: 'too many MIME types'].
    (icon notNil and: [icon size > 1024]) ifTrue: [icon := nil].
    self arguments
  ]
  id [ ^id ]
  name [ ^name ]
  exec [ ^exec ]
  mimeTypes [ ^mimeTypes ]
  noDisplay [ ^noDisplay ]
  terminal [ ^terminal ]
  icon [ ^icon ]
  path [ ^path ]
  handles: aType [ ^mimeTypes includes: aType ]
  printOn: aStream [ aStream nextPutAll: 'DesktopEntry('; nextPutAll: (id ifNil: ['?']); nextPutAll: ')' ]
  "the Exec line split into arguments (field codes left)"
  arguments [
    | args w i quoted started |
    args := OrderedCollection new.
    w := WriteStream on: String new.
    i := 1. quoted := false. started := false.
    [i <= exec size] whileTrue: [| c |
      c := exec at: i.
      quoted
        ifTrue: [
          (c = $\ and: [i < exec size and: [('"`$\' includes: (exec at: i + 1))]])
            ifTrue: [w nextPut: (exec at: i + 1). i := i + 1]
            ifFalse: [c = $" ifTrue: [quoted := false] ifFalse: [w nextPut: c]]]
        ifFalse: [
          c = $"
            ifTrue: [quoted := true. started := true]
            ifFalse: [
              c value = 32
                ifTrue: [started ifTrue: [args add: w contents. w := WriteStream on: String new. started := false]]
                ifFalse: [w nextPut: c. started := true]]].
      args size > 256 ifTrue: [^DesktopEntry fail: 'too many arguments'].
      i := i + 1].
    quoted ifTrue: [^DesktopEntry fail: 'unterminated quote'].
    started ifTrue: [args add: w contents].
    args isEmpty ifTrue: [^DesktopEntry fail: 'empty Exec'].
    (args first includes: $%) ifTrue: [^DesktopEntry fail: 'field code in the program'].
    args do: [:a | self checkCodes: a].
    ^args asArray
  ]
  checkCodes: a [
    | i |
    i := 1.
    [i <= a size] whileTrue: [
      (a at: i) = $% ifTrue: [| d |
        i = a size ifTrue: [^DesktopEntry fail: 'lone %'].
        d := a at: i + 1.
        ('fFuUick%dDnNvm' includes: d) ifFalse: [^DesktopEntry fail: 'unknown field code'].
        (('FU' includes: d) and: [a size ~= 2]) ifTrue: [^DesktopEntry fail: '%F or %U inside an argument'].
        i := i + 1].
      i := i + 1]
  ]
  "argument vectors to run for paths: one, or one a file for %f %u with several files"
  argvsFor: paths [
    | args single multi |
    args := self arguments.
    single := args anySatisfy: [:a | (a indexOfSubstring: '%f') > 0 or: [(a indexOfSubstring: '%u') > 0]].
    multi := args anySatisfy: [:a | a = '%F' or: [a = '%U']].
    (single and: [multi not and: [paths size > 1]]) ifTrue: [^paths collect: [:p | self expand: args files: {p}]].
    ^{self expand: args files: paths}
  ]
  expand: args files: paths [
    | r |
    r := OrderedCollection new.
    args do: [:a |
      (a = '%F' or: [a = '%U'])
        ifTrue: [r addAll: paths]
        ifFalse: [
          a = '%i'
            ifTrue: [icon isNil ifFalse: [r add: '--icon'; add: icon]]
            ifFalse: [
              ((a size = 2 and: [a first = $% and: ['dDnNvm' includes: a last]]) or: [(a = '%f' or: [a = '%u']) and: [paths isEmpty]])
                ifFalse: [r add: (self expandCodes: a files: paths)]]]].
    ^r asArray
  ]
  expandCodes: a files: paths [
    | w i |
    (a includes: $%) ifFalse: [^a].
    w := WriteStream on: String new.
    i := 1.
    [i <= a size] whileTrue: [| c |
      c := a at: i.
      c = $%
        ifTrue: [| d |
          d := a at: i + 1.
          d = $% ifTrue: [w nextPut: $%].
          ('fu' includes: d) ifTrue: [paths isEmpty ifFalse: [w nextPutAll: paths first]].
          d = $c ifTrue: [w nextPutAll: name].
          d = $k ifTrue: [path isNil ifFalse: [w nextPutAll: path]].
          i := i + 2]
        ifFalse: [w nextPut: c. i := i + 1]].
    ^w contents
  ]
]

"Associations of types and applications: mimeapps.list files (in precedence order; [Default
 Applications], [Added Associations], [Removed Associations]) and the mimeinfo.cache of each
 applications folder ([MIME Cache]); desktop entries found by id in the applications folders (a
 subfolder gives an id with - : kde/a.desktop is kde-a.desktop, one level)."
Object subclass: MimeApps [
  | lists caches appDirs entries |
  MimeApps class >> lists: listTexts caches: cacheTexts applicationDirs: dirs [ ^self new setLists: listTexts caches: cacheTexts dirs: dirs ]
  "from the directories of the platform: a file that cannot be read or is malformed is left out"
  MimeApps class >> configDirs: configDirs dataDirs: dataDirs [
    | ls cs ads read |
    read := [:p | [((Fs exists: p) and: [(Fs size: p) <= 1048576]) ifTrue: [KeyFile parse: (Fs read: p) maxBytes: 1048576] ifFalse: [nil]]
      on: DesktopEntryError, FileError do: [:e | e return: nil]].
    ls := OrderedCollection new.
    configDirs do: [:d | (read value: d , '/mimeapps.list') ifNotNil: [:g | ls add: g]].
    dataDirs do: [:d | (read value: d , '/applications/mimeapps.list') ifNotNil: [:g | ls add: g]].
    cs := OrderedCollection new.
    ads := dataDirs collect: [:d | d , '/applications'].
    ads do: [:d | (read value: d , '/mimeinfo.cache') ifNotNil: [:g | cs add: g]].
    ^self new setLists: ls caches: cs dirs: ads
  ]
  setLists: ls caches: cs dirs: ds [ lists := ls. caches := cs. appDirs := ds. entries := Dictionary new ]
  idsIn: aGroupName for: aType of: groupsList [
    | r |
    r := OrderedCollection new.
    groupsList do: [:gs | | g |
      g := KeyFile group: aGroupName in: gs.
      g isNil ifFalse: [(g at: aType ifAbsent: [nil]) ifNotNil: [:v | (KeyFile list: v) do: [:x | (r includes: x) ifFalse: [r add: x]]]]].
    ^r
  ]
  "the ids of the applications for a type, the default first, without the removed ones"
  idsFor: aType [
    | removed r |
    removed := self idsIn: 'Removed Associations' for: aType of: lists.
    r := OrderedCollection new.
    (self idsIn: 'Default Applications' for: aType of: lists) , (self idsIn: 'Added Associations' for: aType of: lists)
      , (self idsIn: 'MIME Cache' for: aType of: caches)
      do: [:x | ((removed includes: x) or: [r includes: x]) ifFalse: [r add: x]].
    ^r
  ]
  "the applications (DesktopEntry) for a type, the default first; text types also get text/plain's"
  applicationsFor: aType [
    | ids |
    ids := self idsFor: aType.
    ((aType startsWith: 'text/') and: [aType ~= 'text/plain']) ifTrue: [
      (self idsFor: 'text/plain') do: [:x | (ids includes: x) ifFalse: [ids add: x]]].
    ^((ids collect: [:x | self entryAt: x]) reject: [:e | e isNil]) asArray
  ]
  defaultFor: aType [ | a | a := self applicationsFor: aType. ^a isEmpty ifTrue: [nil] ifFalse: [a first] ]
  "a desktop entry by id, nil when missing, hidden or broken"
  entryAt: anId [
    ^entries at: anId ifAbsent: [entries at: anId put: (self loadEntry: anId)]
  ]
  loadEntry: anId [
    (anId size > 255 or: [(anId endsWith: '.desktop') not or: [anId includes: $/]]) ifTrue: [^nil].
    appDirs do: [:d | | cands |
      cands := OrderedCollection with: d , '/' , anId.
      (anId indexOf: $-) > 0 ifTrue: [| i | i := anId indexOf: $-. cands add: d , '/' , (anId copyFrom: 1 to: i - 1) , '/' , (anId copyFrom: i + 1 to: anId size)].
      cands do: [:p |
        ([Fs exists: p] on: FileError do: [:e | e return: false]) ifTrue: [
          ^[(Fs size: p) > DesktopEntry maxBytes ifTrue: [nil] ifFalse: [DesktopEntry id: anId text: (Fs read: p) path: p]]
            on: DesktopEntryError, FileError do: [:e | e return: nil]]]].
    ^nil
  ]
]

"The kinds of files: a MIME type from the name (globs), then from the first bytes (magic) when the
 name says nothing; a description and a glyph for the file manager. FileKind current is the
 domain's database, built from the platform's data directories (MimeGlobs and MimeMagic of each
 DATA/mime, the user's first) or, without them, from the built-in table; FileKind reset forgets it."
Object subclass: FileKind [
  | globs magic apps dataDirs configDirs |
  Current := DomainLocal new.
  FileKind class >> current [ ^Current value ifNil: [Current value: self fromPlatform] ]
  FileKind class >> current: aFileKindOrNil [ Current value: aFileKindOrNil ]
  FileKind class >> reset [ Current value: nil ]
  FileKind class >> globs: g magic: m apps: a [ ^self new setGlobs: g magic: m apps: a ]
  FileKind class >> fromPlatform [ ^self dataDirs: Platform current dataDirectories configDirs: Platform current configDirectories ]
  "MIME data of each dir/mime (earlier dirs take precedence); unreadable or malformed files left out"
  "(the magic and the applications are read when first needed)"
  FileKind class >> dataDirs: dataDirs configDirs: configDirs [
    | g |
    g := MimeGlobs new.
    dataDirs do: [:d | | p |
      p := d , '/mime/globs2'.
      [((Fs exists: p) and: [(Fs size: p) <= MimeGlobs maxBytes]) ifTrue: [g addText: (Fs read: p)]] on: FileKindError, FileError do: [:e | nil]].
    g isEmpty ifTrue: [g := self builtinGlobs].
    ^(self globs: g magic: nil apps: nil) setDataDirs: dataDirs configDirs: configDirs
  ]
  "common extensions, where the host has no shared-mime-info"
  FileKind class >> builtinGlobs [
    | g |
    g := MimeGlobs new.
    #(#('txt' 'text/plain') #('md' 'text/markdown') #('st' 'text/x-smalltalk') #('c' 'text/x-csrc') #('h' 'text/x-chdr')
      #('rs' 'text/rust') #('py' 'text/x-python') #('js' 'text/javascript') #('json' 'application/json') #('html' 'text/html')
      #('css' 'text/css') #('xml' 'application/xml') #('csv' 'text/csv') #('sh' 'application/x-shellscript') #('log' 'text/x-log')
      #('png' 'image/png') #('jpg' 'image/jpeg') #('jpeg' 'image/jpeg') #('gif' 'image/gif') #('svg' 'image/svg+xml') #('webp' 'image/webp')
      #('mp3' 'audio/mpeg') #('ogg' 'audio/ogg') #('wav' 'audio/x-wav') #('flac' 'audio/flac') #('mp4' 'video/mp4') #('mkv' 'video/x-matroska') #('webm' 'video/webm')
      #('pdf' 'application/pdf') #('zip' 'application/zip') #('tar' 'application/x-tar') #('gz' 'application/gzip') #('tgz' 'application/x-compressed-tar')
      #('xz' 'application/x-xz') #('bz2' 'application/x-bzip2') #('7z' 'application/x-7z-compressed') #('odt' 'application/vnd.oasis.opendocument.text')
      #('ods' 'application/vnd.oasis.opendocument.spreadsheet') #('docx' 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'))
      do: [:p | g add: '*.' , p first type: p last weight: 50 caseSensitive: false].
    g add: '*.tar.gz' type: 'application/x-compressed-tar' weight: 50 caseSensitive: false.
    ^g
  ]
  setGlobs: g magic: m apps: a [ globs := g. magic := m. apps := a. dataDirs := #(). configDirs := #() ]
  setDataDirs: d configDirs: c [ dataDirs := d. configDirs := c ]
  globs [ ^globs ]
  magic [
    magic isNil ifTrue: [
      magic := MimeMagic new.
      dataDirs do: [:d | | p |
        p := d , '/mime/magic'.
        [((Fs exists: p) and: [(Fs size: p) <= MimeMagic maxBytes]) ifTrue: [magic addData: (Fs read: p)]] on: FileKindError, FileError do: [:e | nil]]].
    ^magic
  ]
  apps [ apps isNil ifTrue: [apps := MimeApps configDirs: configDirs dataDirs: dataDirs]. ^apps ]
  "the applications for a type (desktop entries), the default first"
  applicationsFor: aType [ ^aType isNil ifTrue: [#()] ifFalse: [self apps applicationsFor: aType] ]
  "the type from the name alone (nil when the name says nothing)"
  typeOfName: aName [ ^globs typeOf: aName ]
  "the type of a FileEntry: a folder, a link, then the name, then the content (heads are read only
   when the name says nothing and content is true)"
  typeOf: anEntry content: aBoolean [
    | t |
    anEntry isDirectory ifTrue: [^'inode/directory'].
    anEntry isLink ifTrue: [^'inode/symlink'].
    t := self typeOfName: anEntry name.
    t isNil ifFalse: [^t].
    aBoolean ifFalse: [^nil].
    anEntry size = 0 ifTrue: [^'application/x-zerosize'].
    ^self typeOfPath: anEntry path size: anEntry size
  ]
  typeOf: anEntry [ ^self typeOf: anEntry content: true ]
  "from the first bytes of a file: magic, else text or binary by a NUL in its first 4 KiB"
  typeOfPath: aPath size: n [
    | head t |
    head := [Fs data: 44 a: aPath b: '0 ' , ((n min: (self magic extent max: 4096)) max: 1) printString] on: FileError do: [:e | e return: nil].
    head isNil ifTrue: [^'application/octet-stream'].
    t := self magic typeOfHead: head.
    t isNil ifFalse: [^t].
    ^((head copyFrom: 1 to: (head size min: 4096)) anySatisfy: [:c | c value = 0])
      ifTrue: ['application/octet-stream'] ifFalse: ['text/plain']
  ]
  "--- words and glyphs"
  FileKind class >> descriptions [
    ^#(#('text/plain' 'plain text') #('inode/directory' 'folder') #('inode/symlink' 'link') #('application/x-zerosize' 'empty file')
      #('application/octet-stream' 'binary file') #('application/pdf' 'PDF document') #('application/zip' 'Zip archive')
      #('application/x-tar' 'Tar archive') #('application/gzip' 'Gzip archive') #('application/x-compressed-tar' 'Tar archive (gzip)')
      #('application/json' 'JSON') #('application/xml' 'XML') #('text/html' 'HTML page') #('application/x-executable' 'program')
      #('application/x-sharedlib' 'library') #('application/x-shellscript' 'shell script') #('text/markdown' 'Markdown')
      #('text/x-smalltalk' 'Smalltalk source'))
  ]
  FileKind class >> describe: aType [
    | i major sub |
    aType isNil ifTrue: [^'file'].
    self descriptions do: [:p | p first = aType ifTrue: [^p last]].
    i := aType indexOf: $/.
    major := aType copyFrom: 1 to: i - 1.
    sub := aType copyFrom: i + 1 to: aType size.
    (sub startsWith: 'x-') ifTrue: [sub := sub copyFrom: 3 to: sub size].
    (sub startsWith: 'vnd.') ifTrue: [sub := (sub splitOn: $.) last].
    (#('image' 'audio' 'video') includes: major) ifTrue: [^sub asUppercase , ' ' , major].
    major = 'text' ifTrue: [^sub , ' text'].
    ^sub , ' file'
  ]
  "#folder #link #text #image #audio #video #archive #program #document #other"
  FileKind class >> categoryOf: aType [
    | major |
    aType isNil ifTrue: [^#other].
    aType = 'inode/directory' ifTrue: [^#folder].
    aType = 'inode/symlink' ifTrue: [^#link].
    major := aType copyFrom: 1 to: (aType indexOf: $/) - 1.
    major = 'text' ifTrue: [^#text].
    (#('image' 'audio' 'video') includes: major) ifTrue: [^major asSymbol].
    (#('application/zip' 'application/x-tar' 'application/gzip' 'application/x-compressed-tar' 'application/x-xz' 'application/x-bzip2'
      'application/x-7z-compressed' 'application/vnd.rar' 'application/x-rar' 'application/zstd' 'application/x-zstd-compressed-tar') includes: aType)
      ifTrue: [^#archive].
    (#('application/x-executable' 'application/x-sharedlib' 'application/x-pie-executable' 'application/x-mach-binary') includes: aType) ifTrue: [^#program].
    (#('application/json' 'application/xml' 'application/x-shellscript' 'application/javascript') includes: aType) ifTrue: [^#text].
    ((aType startsWith: 'application/vnd.oasis') or: [(aType startsWith: 'application/vnd.openxmlformats') or: [aType = 'application/pdf']])
      ifTrue: [^#document].
    ^#other
  ]
  FileKind class >> glyphOf: aCategory [
    ^(#(#(#folder '▸ ') #(#link '↪ ') #(#text '≡ ') #(#image '■ ') #(#audio '▶ ') #(#video '▶ ') #(#archive '▦ ')
      #(#program '◆ ') #(#document '¶ ')) detect: [:p | p first == aCategory] ifNone: [#(#other '  ')]) last
  ]
]

"requires: Array Character Dictionary DomainLocal Error FileError Fs Glob Integer Object OrderedCollection Platform String
  WriteStream"
