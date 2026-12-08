"Noyau : terminal (touches, couleurs ANSI, coloration syntaxique)"

Object subclass: Terminal [
  "événement clavier : code sur 24 bits + modificateurs (shift 1, alt 2, ctrl 4, super 8) * 2^24 ; -1 = fin d'entrée"
  "attend un événement (seul le processus appelant attend : les autres continuent de tourner) ;
   un signal reçu pendant l'attente est traité"
  Terminal class >> readEvent [
    | ev |
    [ev := self readEventOrSignal. ev = Key signal] whileTrue.
    ^ev
  ]
  "comme readEvent, mais rend `Key signal` quand l'attente a été interrompue (signal, wakeUp)"
  Terminal class >> readEventOrSignal [
    self primInputReady ifFalse: [
      self primWaitInput: InputSemaphore.
      InputSemaphore wait.
      self primInputReady ifFalse: [^Key signal]].
    ^self primReadEvent
  ]
  Terminal class >> primReadEvent [ <primitive: #terminalReadEvent> ^-1 ]
  Terminal class >> primInputReady [ <primitive: #terminalInputReady> ^true ]
  Terminal class >> primWaitInput: aSemaphore [ <primitive: #terminalWaitInput> ^self ]
  Terminal class >> primWakeInput [ <primitive: #terminalWakeInput> ^self ]
  "réveille le processus qui attend l'entrée (son readEventOrSignal rend Key signal)"
  Terminal class >> wakeUp [ self primWakeInput ]
  "SIGWINCH (action par défaut) : réveille le lecteur ; le bureau relit alors la taille"
  Terminal class >> resized [ self wakeUp ]
  Terminal class >> flush [ <primitive: #terminalFlush> ^self ]
  Terminal class >> sizeCode [ <primitive: #terminalSizeCode> ^80 * 65536 + 24 ]
  Terminal class >> columns [ ^self sizeCode // 65536 ]
  Terminal class >> rows [ ^self sizeCode \\ 65536 ]
  Terminal class >> show: aString [ Transcript show: aString ]
  Terminal class >> showCr: aString [ Transcript showCr: aString ]
]

Eval [ InputSemaphore := Semaphore new ]

Object subclass: Key [
  Key class >> code: ev [ ^ev \\ 16777216 ]
  Key class >> shift: ev [ ^ev // 16777216 \\ 2 = 1 ]
  Key class >> alt: ev [ ^ev // 33554432 \\ 2 = 1 ]
  Key class >> ctrl: ev [ ^ev // 67108864 \\ 2 = 1 ]
  Key class >> super: ev [ ^ev // 134217728 \\ 2 = 1 ]
  Key class >> enter [ ^13 ]
  Key class >> tab [ ^9 ]
  Key class >> escape [ ^27 ]
  Key class >> backspace [ ^127 ]
  Key class >> up [ ^1114113 ]
  Key class >> down [ ^1114114 ]
  Key class >> right [ ^1114115 ]
  Key class >> left [ ^1114116 ]
  Key class >> home [ ^1114117 ]
  Key class >> end [ ^1114118 ]
  Key class >> pageUp [ ^1114119 ]
  Key class >> pageDown [ ^1114120 ]
  Key class >> insert [ ^1114121 ]
  Key class >> delete [ ^1114122 ]
  Key class >> pasteStart [ ^1114152 ]
  Key class >> pasteEnd [ ^1114153 ]
  "rendu par readEventOrSignal quand un signal a interrompu l'attente"
  Key class >> signal [ ^1114154 ]
  Key class >> isSpecial: code [ ^code >= 1114112 ]
  "souris : code = 1114176 + bouton*4 + action, colonne aux bits 32.., ligne aux bits 46.."
  Key class >> mouseBase [ ^1114176 ]
  Key class >> isMouse: ev [ | c | c := self code: ev. ^c >= 1114176 and: [c < 1114208] ]
  "F1 = 1114128"
  Key class >> function: n [ ^1114127 + n ]

  "nom lisible : ctrl+alt+up, super+s, F5, ..."
  Key class >> describe: ev [
    | s code |
    s := WriteStream on: (String new: 16).
    (self ctrl: ev) ifTrue: [s nextPutAll: 'ctrl+'].
    (self alt: ev) ifTrue: [s nextPutAll: 'alt+'].
    (self shift: ev) ifTrue: [s nextPutAll: 'shift+'].
    (self super: ev) ifTrue: [s nextPutAll: 'super+'].
    code := self code: ev.
    code = 13 ifTrue: [s nextPutAll: 'enter'] ifFalse: [
    code = 9 ifTrue: [s nextPutAll: 'tab'] ifFalse: [
    code = 27 ifTrue: [s nextPutAll: 'esc'] ifFalse: [
    code = 127 ifTrue: [s nextPutAll: 'backspace'] ifFalse: [
    code = 32 ifTrue: [s nextPutAll: 'space'] ifFalse: [
    (self isMouse: ev) ifTrue: [s nextPutAll: (MouseEvent from: ev) describe] ifFalse: [
    code >= 1114128 ifTrue: [s nextPut: $F; nextPutAll: (code - 1114127) printString] ifFalse: [
    code >= 1114112 ifTrue: [s nextPutAll: (#('up' 'down' 'right' 'left' 'home' 'end' 'pageup' 'pagedown' 'insert' 'delete') at: code - 1114112)] ifFalse: [
    code < 128 ifTrue: [s nextPut: (Character value: code)] ifFalse: [s nextPutAll: (Utf8 encode: code)]]]]]]]]].
    ^s contents
  ]
]

Object subclass: MouseEvent [
  | button action x y mods |
  "boutons : 0 gauche 1 milieu 2 droit 3 aucun (déplacement) 4/5 molette haut/bas 6/7 gauche/droite ;
   actions : 0 appui 1 relâche 2 glisser ; x, y à partir de 0"
  MouseEvent class >> from: ev [ ^self basicNew setFrom: ev ]
  MouseEvent class >> button: b action: a x: px y: py [ ^self basicNew setButton: b action: a x: px y: py mods: 0 ]
  "événement brut, comme le décode le terminal (tests)"
  MouseEvent class >> encode: b action: a x: px y: py mods: m [
    ^(((Key mouseBase + (b * 4) + a) bitOr: (m bitShift: 24)) bitOr: (px bitShift: 32)) bitOr: (py bitShift: 46)
  ]
  setFrom: ev [
    | c |
    c := (Key code: ev) - Key mouseBase.
    button := c // 4. action := c \\ 4.
    x := (ev bitShift: -32) bitAnd: 16383. y := (ev bitShift: -46) bitAnd: 16383.
    mods := (ev bitShift: -24) bitAnd: 15
  ]
  setButton: b action: a x: px y: py mods: m [ button := b. action := a. x := px. y := py. mods := m ]
  button [ ^button ]
  action [ ^action ]
  x [ ^x ]
  y [ ^y ]
  mods [ ^mods ]
  isPress [ ^action = 0 and: [button < 3] ]
  isRelease [ ^action = 1 ]
  isDrag [ ^action = 2 ]
  "mouvement sans bouton (survol, mode 1003)"
  isMove [ ^action = 2 and: [button = 3] ]
  isLeft [ ^button = 0 ]
  isMiddle [ ^button = 1 ]
  isRight [ ^button = 2 ]
  isWheel [ ^button >= 4 ]
  isWheelUp [ ^button = 4 ]
  isWheelDown [ ^button = 5 ]
  shift [ ^mods \\ 2 = 1 ]
  alt [ ^mods // 2 \\ 2 = 1 ]
  ctrl [ ^mods // 4 \\ 2 = 1 ]
  describe [
    | s |
    s := WriteStream on: (String new: 24).
    s nextPutAll: 'mouse-'.
    s nextPutAll: (#('left' 'middle' 'right' 'none' 'wheelup' 'wheeldown' 'wheelleft' 'wheelright') at: button + 1).
    button < 4 ifTrue: [s nextPut: $-; nextPutAll: (#('press' 'release' 'drag' '?') at: action + 1)].
    s nextPut: $@; print: x; nextPut: $,; print: y.
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'MouseEvent('; nextPutAll: self describe; nextPut: $) ]
]

Object subclass: Utf8 [
  Utf8 class >> encode: c [
    | s |
    s := WriteStream on: (String new: 4).
    c < 128 ifTrue: [s nextPut: (Character value: c)] ifFalse: [
    c < 2048 ifTrue: [
      s nextPut: (Character value: 192 + (c // 64)).
      s nextPut: (Character value: 128 + (c \\ 64))] ifFalse: [
    c < 65536 ifTrue: [
      s nextPut: (Character value: 224 + (c // 4096)).
      s nextPut: (Character value: 128 + (c // 64 \\ 64)).
      s nextPut: (Character value: 128 + (c \\ 64))] ifFalse: [
      s nextPut: (Character value: 240 + (c // 262144)).
      s nextPut: (Character value: 128 + (c // 4096 \\ 64)).
      s nextPut: (Character value: 128 + (c // 64 \\ 64)).
      s nextPut: (Character value: 128 + (c \\ 64))]]].
    ^s contents
  ]
  "octet de continuation (10xxxxxx) ?"
  Utf8 class >> isContinuation: b [ ^b >= 128 and: [b < 192] ]
  "colonnes d'affichage (et non octets) des octets 1 à n de aString"
  Utf8 class >> widthOf: aString upTo: n [ ^aString primColumnsUpTo: n ]
]

Object subclass: Ansi [
  Ansi class >> escape [ ^(String new: 1) at: 1 put: (Character value: 27); yourself ]
  Ansi class >> csi: s [ ^self escape, '[', s ]
  Ansi class >> reset [ ^self csi: '0m' ]
  Ansi class >> bold [ ^self csi: '1m' ]
  Ansi class >> dim [ ^self csi: '2m' ]
  Ansi class >> underline [ ^self csi: '4m' ]
  Ansi class >> inverse [ ^self csi: '7m' ]
  "couleurs 0..7 (noir rouge vert jaune bleu magenta cyan blanc), 8..15 = vives, jusqu'à 255"
  Ansi class >> fg: n [ ^self csi: '38;5;', n printString, 'm' ]
  Ansi class >> bg: n [ ^self csi: '48;5;', n printString, 'm' ]
  Ansi class >> rgb: r g: g b: b [ ^self csi: '38;2;', r printString, ';', g printString, ';', b printString, 'm' ]
  Ansi class >> clearLine [ ^self csi: '2K' ]
  Ansi class >> clearToEnd [ ^self csi: 'K' ]
  Ansi class >> clearScreen [ ^self csi: '2J', (self csi: 'H') ]
  Ansi class >> column: n [ ^self csi: n printString, 'G' ]
  Ansi class >> up: n [ ^self csi: n printString, 'A' ]
  Ansi class >> down: n [ ^self csi: n printString, 'B' ]
  Ansi class >> right: n [ ^self csi: n printString, 'C' ]
  Ansi class >> left: n [ ^self csi: n printString, 'D' ]
  Ansi class >> hideCursor [ ^self csi: '?25l' ]
  "ligne, colonne à partir de 1"
  Ansi class >> moveTo: row column: col [ ^self csi: row printString, ';', col printString, 'H' ]
  Ansi class >> altScreenOn [ ^self csi: '?1049h' ]
  Ansi class >> altScreenOff [ ^self csi: '?1049l' ]
  "clic, glisser (1002), tout mouvement (1003 : survol) et coordonnées SGR (1006)"
  Ansi class >> mouseOn [ ^(self csi: '?1000h'), (self csi: '?1002h'), (self csi: '?1003h'), (self csi: '?1006h') ]
  Ansi class >> mouseOff [ ^(self csi: '?1006l'), (self csi: '?1003l'), (self csi: '?1002l'), (self csi: '?1000l') ]
  Ansi class >> showCursor [ ^self csi: '?25h' ]
  Ansi class >> wrap: aString with: code [ ^(self csi: code, 'm'), aString, self reset ]
  Ansi class >> black: s [ ^self wrap: s with: '30' ]
  Ansi class >> red: s [ ^self wrap: s with: '31' ]
  Ansi class >> green: s [ ^self wrap: s with: '32' ]
  Ansi class >> yellow: s [ ^self wrap: s with: '33' ]
  Ansi class >> blue: s [ ^self wrap: s with: '34' ]
  Ansi class >> magenta: s [ ^self wrap: s with: '35' ]
  Ansi class >> cyan: s [ ^self wrap: s with: '36' ]
  Ansi class >> white: s [ ^self wrap: s with: '37' ]
  Ansi class >> gray: s [ ^self wrap: s with: '90' ]
  Ansi class >> bold: s [ ^self wrap: s with: '1' ]
  Ansi class >> underline: s [ ^self wrap: s with: '4' ]
]

TextCollector extend [
  colored: aString with: code [ self show: (Ansi wrap: aString with: code) ]
  red: aString [ self show: (Ansi red: aString) ]
  green: aString [ self show: (Ansi green: aString) ]
  yellow: aString [ self show: (Ansi yellow: aString) ]
  blue: aString [ self show: (Ansi blue: aString) ]
  magenta: aString [ self show: (Ansi magenta: aString) ]
  cyan: aString [ self show: (Ansi cyan: aString) ]
  gray: aString [ self show: (Ansi gray: aString) ]
  bold: aString [ self show: (Ansi bold: aString) ]
  flush [ Terminal flush ]
]

"Coloration syntaxique de Smalltalk. scan:from:do: découpe une ligne en segments (début, fin, genre :
 #string #comment #char #symbol #number #keyword #pseudo #class #special #newline, nil = texte
 ordinaire) ; l'état passe d'une ligne à la suivante (commentaire ou chaîne pas encore fermés).
 highlight: rend une ligne avec des séquences ANSI (REPL) ; TextView>>highlight: colore les éditeurs."
Object subclass: Highlighter [
  Highlighter class >> isLetter: b [ ^(b >= 97 and: [b <= 122]) or: [(b >= 65 and: [b <= 90]) or: [b = 95]] ]
  Highlighter class >> isDigit: b [ ^b >= 48 and: [b <= 57] ]
  Highlighter class >> isWordByte: b [ ^(self isLetter: b) or: [self isDigit: b] ]
  Highlighter class >> pseudo [ ^#('self' 'super' 'nil' 'true' 'false' 'thisContext') ]

  "indice de la ' qui ferme la chaîne ouverte en i (exclu ; '' = apostrophe), 0 si elle ne se ferme pas"
  Highlighter class >> closeString: s from: i [
    | j n |
    n := s size. j := i + 1.
    [j <= n] whileTrue: [
      (s at: j) value = 39
        ifTrue: [(j < n and: [(s at: j + 1) value = 39]) ifTrue: [j := j + 2] ifFalse: [^j]]
        ifFalse: [j := j + 1]].
    ^0
  ]
  "indice du guillemet qui ferme le commentaire ouvert en i (exclu), 0 s'il ne se ferme pas"
  Highlighter class >> closeComment: s from: i [
    | j n |
    n := s size. j := i + 1.
    [j <= n] whileTrue: [(s at: j) value = 34 ifTrue: [^j]. j := j + 1].
    ^0
  ]
  "fin (indice du dernier octet) d'une chaîne qui commence en i, ou n si non fermée"
  Highlighter class >> stringEnd: s from: i [ | j | j := self closeString: s from: i. ^j = 0 ifTrue: [s size] ifFalse: [j] ]
  Highlighter class >> commentEnd: s from: i [ | j | j := self closeComment: s from: i. ^j = 0 ifTrue: [s size] ifFalse: [j] ]
  Highlighter class >> wordEnd: s from: i [
    | j n |
    n := s size. j := i.
    [j < n and: [self isWordByte: (s at: j + 1) value]] whileTrue: [j := j + 1].
    ^j
  ]
  Highlighter class >> numberEnd: s from: i [
    | j n go b |
    n := s size. j := i. go := true.
    [go and: [j < n]] whileTrue: [
      b := (s at: j + 1) value.
      (self isWordByte: b)
        ifTrue: [j := j + 1]
        ifFalse: [
          ((b = 46 or: [b = 45 and: [(s at: j) value = 101]]) and: [j + 1 < n and: [self isDigit: (s at: j + 2) value]])
            ifTrue: [j := j + 1] ifFalse: [go := false]]].
    ^j
  ]

  Highlighter class >> kinds [ ^#(#string #comment #char #symbol #number #keyword #pseudo #class #special #newline) ]
  "segments colorés de s : Array (état de fin, puis début fin genre…), genres numérotés comme kinds,
   états 0 aucun, 1 commentaire, 2 chaîne (st/48-screen.lisp) ; nil si la primitive échoue"
  Highlighter class >> primScan: s state: n [ <primitive: #highlighterScanState> ^nil ]
  "découpe s en segments colorés : aBlock value: début value: fin value: genre (octets, fin
   comprise ; le texte ordinaire n'a pas de segment) ; state = nil, #comment ou #string (ouvert à la
   ligne précédente) ; renvoie l'état en fin de s"
  Highlighter class >> scan: s from: state do: aBlock [
    | r k |
    r := self primScan: s state: (state == #comment ifTrue: [1] ifFalse: [state == #string ifTrue: [2] ifFalse: [0]]).
    r isNil ifTrue: [^self scanSlow: s from: state do: [:i :j :kind | kind isNil ifFalse: [aBlock value: i value: j value: kind]]].
    k := self kinds.
    2 to: r size by: 3 do: [:i | aBlock value: (r at: i) value: (r at: i + 1) value: (k at: (r at: i + 2))].
    ^#(nil #comment #string) at: (r at: 1) + 1
  ]
  "même découpage en Smalltalk (repli de la primitive ; les segments ordinaires ont le genre nil)"
  Highlighter class >> scanSlow: s from: state do: aBlock [
    | i n b j kind out piece c |
    n := s size. i := 1. out := nil.
    (state == #comment or: [state == #string]) ifTrue: [
      c := state == #comment ifTrue: [self closeComment: s from: 0] ifFalse: [self closeString: s from: 0].
      c = 0
        ifTrue: [n > 0 ifTrue: [aBlock value: 1 value: n value: state]. ^state]
        ifFalse: [aBlock value: 1 value: c value: state. i := c + 1]].
    [i <= n] whileTrue: [
      b := (s at: i) value.
      kind := nil. j := i.
      b = 39 ifTrue: [
        c := self closeString: s from: i.
        c = 0 ifTrue: [j := n. out := #string] ifFalse: [j := c].
        kind := #string].
      b = 34 ifTrue: [
        c := self closeComment: s from: i.
        c = 0 ifTrue: [j := n. out := #comment] ifFalse: [j := c].
        kind := #comment].
      b = 36 ifTrue: [
        j := i + 1.
        [j < n and: [Utf8 isContinuation: (s at: j + 1) value]] whileTrue: [j := j + 1].
        j > n ifTrue: [j := n].
        kind := #char].
      b = 35 ifTrue: [
        [j < n and: [(self isWordByte: (s at: j + 1) value) or: [(s at: j + 1) value = 58]]] whileTrue: [j := j + 1].
        kind := #symbol].
      (self isDigit: b) ifTrue: [j := self numberEnd: s from: i. kind := #number].
      (self isLetter: b) ifTrue: [
        j := self wordEnd: s from: i.
        (j < n and: [(s at: j + 1) value = 58 and: [j + 1 = n or: [(s at: j + 2) value ~= 61]]])
          ifTrue: [j := j + 1. kind := #keyword]
          ifFalse: [
            piece := s copyFrom: i to: j.
            (self pseudo includes: piece)
              ifTrue: [kind := #pseudo]
              ifFalse: [(b >= 65 and: [b <= 90]) ifTrue: [kind := #class]]]].
      b = 94 ifTrue: [kind := #special].
      "==> (pipe)"
      (b = 61 and: [i + 1 < n and: [(s at: i + 1) value = 61 and: [(s at: i + 2) value = 62]]])
        ifTrue: [j := i + 2. kind := #special].
      (b = 58 and: [i < n and: [(s at: i + 1) value = 61]]) ifTrue: [j := i + 1. kind := #special].
      b = 10 ifTrue: [kind := #newline].
      aBlock value: i value: j value: kind.
      i := j + 1].
    ^out
  ]

  Highlighter class >> ansiCode: kind [
    kind == #string ifTrue: [^'32'].
    kind == #comment ifTrue: [^'90'].
    kind == #char ifTrue: [^'32'].
    kind == #symbol ifTrue: [^'36'].
    kind == #number ifTrue: [^'33'].
    kind == #keyword ifTrue: [^'34'].
    kind == #pseudo ifTrue: [^'35;1'].
    kind == #class ifTrue: [^'1'].
    kind == #special ifTrue: [^'31'].
    ^nil
  ]
  Highlighter class >> put: piece on: out code: code [
    code isNil
      ifTrue: [out nextPutAll: piece]
      ifFalse: [out nextPutAll: (Ansi csi: code, 'm'); nextPutAll: piece; nextPutAll: Ansi reset]
  ]

  Highlighter class >> highlight: s [
    | out p |
    out := WriteStream on: (String new: 64).
    p := 1.
    self scan: s from: nil do: [:i :j :kind |
      i > p ifTrue: [out nextPutAll: (s copyFrom: p to: i - 1)].
      kind == #newline
        ifTrue: [self put: (Utf8 encode: 8629) on: out code: '2']
        ifFalse: [self put: (s copyFrom: i to: j) on: out code: (self ansiCode: kind)].
      p := j + 1].
    p <= s size ifTrue: [out nextPutAll: (s copyFrom: p to: s size)].
    ^out contents
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Character InputSemaphore Object Semaphore String TextCollector Transcript WriteStream"
