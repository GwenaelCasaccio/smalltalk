"Entrées trouvées par le fuzzer (tests/fuzz.rs ; docs/fuzz.md), une par défaut corrigé : rejouées
 ici sur la VM ordinaire (sans le mode fuzz)"
TestCase subclass: FuzzRegressionTest [
  bytes: anArray [ | s | s := String new: anArray size. anArray doWithIndex: [:b :i | s at: i put: (Character value: b)]. ^s ]

  "Wire : caractère au-delà d'Unicode (le code Smalltalk de référence laissait passer jusqu'à
   Character value: : Error au lieu de WireError)"
  testWireCharacterBeyondUnicode [
    | b |
    b := self bytes: #(7 172 255 109).
    (self expect: [Wire decode: b]) to raise: WireError.
    (self expect: [Wire slowDecode: b]) to raise: WireError
  ]

  codec [ ^DbCodec on: DbSchema new ]
  decode: anArray [ ^self codec decode: (self bytes: anArray) resolve: [:oid | nil] ]

  "base objet : numéro de forme 0 (IndexOutOfRange au lieu de DbError)"
  testDbUnknownClassIdZero [ (self expect: [self decode: #(0)]) to raise: DbError ]
  "taille indexée démesurée : boucle sans fin, Error, ou tas plein fatal (trap 2)"
  testDbHugeIndexedSize [
    | c |
    c := self codec.
    c encode: #(1 2) refs: [:o | 1].
    #(#(1 255 255 255 255 255 0) #(1 133 235 112) #(1 255 255 6 255 255 255)) do: [:b |
      (self expect: [c decode: (self bytes: b) resolve: [:oid | nil]]) to raise: DbError]
  ]
  "caractère au-delà d'Unicode (Error, et la primitive l'acceptait)"
  testDbCharacterBeyondUnicode [
    | c |
    c := self codec.
    c encode: #(1) refs: [:o | 1].
    (self expect: [c decode: (self bytes: #(1 1 5 139 255 127)) resolve: [:oid | nil]]) to raise: DbError.
    (self expect: [(c slowOnly: true; yourself) decode: (self bytes: #(1 1 5 139 255 127)) resolve: [:oid | nil]]) to raise: DbError
  ]
  "symbole vide décodé après un autre : la primitive 219 rendait le texte du précédent (#sy)"
  testDbEmptySymbolAfterAnother [
    | c b |
    c := self codec.
    b := c encode: {#sym. '' asSymbol. #x. '' asSymbol} refs: [:o | 1].
    (self expect: (c decode: b resolve: [:oid | nil])) to equal: {#sym. '' asSymbol. #x. '' asSymbol}
  ]
  "un objet qui ne tiendrait pas dans le tas : erreur ordinaire, pas le tas plein fatal (trap 2)"
  testHugeAllocationIsAnOrdinaryError [
    (self expect: [Array new: 400000000]) to raise: Error.
    (self expect: (Array new: 3) size) to equal: 3
  ]
  "parser du runtime : un pragma était sauté jusqu'au premier >, même dans un tableau littéral
   (<a: #(>) accepté, <a: #(x >) > refusé) ; StParser lit le tableau en entier (le parser du runtime,
   retiré à l'étape 7f de #299, a été corrigé et comparé à lui)"
  testPragmaLiteralArrays [
    #('o<z:#(>' 'o<o:#(' 'o<z:#(1 2>') do: [:src |
      (self expect: ([StParser parseMethod: src. nil] on: StParseError do: [:e | e messageText])) to equal: ''')'' expected'].
    #('o<z:#(a)>' 'o<z:#(x>) >' 'o <a: #(1 #(2 >) $>) b: 3> ^1') do: [:src |
      (self expect: ([StParser parseMethod: src. true] on: StParseError do: [:e | false])) to beTrue].
    (self expect: (StCompiler compile: 'o <z: #(x >) > ^1' in: Object install: false) isCompileError) to beFalse
  ]
  "cible grammar : un texte en UTF-8 invalide décalait les positions (computeOffsets comptait 2 octets
   pour un octet invalide décodé en lui-même) : les noms capturés perdaient leur première lettre"
  testGrammarCaptureAfterInvalidUtf8 [
    | b s |
    b := #[45 45 32 255 10 103 114 97 109 32 61 32 34 120 34].
    s := String new: b size.
    1 to: b size do: [:i | s basicAt: i put: (b at: i)].
    (self expect: (MetaGrammar parse: s) rules first name) to equal: 'gram'
  ]
  "cible grammar : un ( collé à un nom engage les arguments ; MetaGrammar revenait à un appel suivi
   d'un groupe là où l'amorce refuse"
  testGrammarGluedArgumentsAreCommitted [
    (self expect: (MetaGrammar matches: 'a = token(st*op)')) to beFalse.
    (self expect: [GrammarBootParser parse: 'a = token(st*op)']) to raise: GrammarDefinitionError.
    (self expect: (MetaGrammar parse: 'a = token (st* op)') printString) to equal: (GrammarBootParser parse: 'a = token (st* op)') printString
  ]

  "police (91-fonts.st) : glyphe démesuré (coordonnées 16 bits, petit unitsPerEm) rastérisé jusqu'à
   4 Mpx : plus de 400 millions d'instructions. Entrée : 576 octets, ceux qui ne sont pas nuls en
   couples position (depuis 0) valeur"
  testFontHugeGlyphIsRefused [
    | b sparse |
    sparse := #(1 1 5 9 28 99 29 109 30 97 31 112 39 252 44 103 45 108 46 121 47 102 54 1 55 56 59 96 60 104 61 101 62 97 63 100 70 1 71 152 76 104 77 104 78 101 79 97 86 1 87 208 92 104 93 109 94 116 95 120 107 16 108 108 109 111 110 99 111 97 118 2 119 4 124 109 125 97 126 120 127 112 255 1 263 12 265 4 267 48 313 1 348 255 359 35 361 1 367 3 369 1 370 109 372 120 427 232 459 1 499 4 527 36 531 64).
    b := ByteArray new: 576.
    1 to: sparse size by: 2 do: [:i | b at: (sparse at: i) + 1 put: (sparse at: i + 1)].
    (self expect: [ | f font |
      f := FontFace fromBytes: b.
      font := Font face: f size: 11.
      0 to: (f numGlyphs min: 5) - 1 do: [:g | font glyph: g]]) to raise: FontError
  ]
  "cible ics : un UID échappé (\;) était relu tel quel, et chaque réécriture doublait les \"
  testICalendarUidEscapesRoundTrip [
    | nl c t |
    nl := String with: (Character value: 10).
    c := EventCalendar fromICalendar: 'BEGIN:VCALENDAR' , nl , 'BEGIN:VEVENT' , nl , 'UID:;' , nl , 'DTSTART:20260131' , nl , 'END:VEVENT' , nl , 'END:VCALENDAR'.
    t := c asICalendar.
    (self expect: (EventCalendar fromICalendar: t) asICalendar) to equal: t.
    (self expect: (EventCalendar fromICalendar: t) events first uid) to equal: ';'
  ]
  "target changelog: a step name read as a number (step 1 8 8) was written with nextPutAll:, which
   sent do: to the integer; a quoted name with a space was written bare and read back as another name"
  testChangelogStepNameThatIsNotAWord [
    #('step 1 8 8' 'step 1 2 #sym' 'step 1 2 ''a b''' 'step 1 2 true' 'step 1 2 @G') do: [:in | | s again |
      s := (ImageChangelog fromText: in) steps first.
      again := ImageMigrationStep fromText: s text.
      (self expect: again text) to equal: s text.
      (self expect: again digest) to equal: s digest].
    (self expect: (ImageChangelog fromText: 'step 1 8 8') steps first name) to equal: '8'.
    (self expect: (ImageChangelog fromText: 'step 1 2 nom') steps first text) to equal: 'step 1 2 nom' , (String with: (Character value: 10))
  ]

  "netip (#627): a FIN forged with the connection's own numbers (a 20-byte segment, flags FIN PSH
   ACK, window 0) makes the two ends disagree on the sequence numbers; each answered the other's
   ACKs with an ACK, for ever (20501 odd segments, 10 G instructions, in 10 s of simulated time). The answers to odd
   segments are now one per 500 ms"
  testTcpForgedFinNoAckWar [
    | in a b w l ca cb now seg g |
    in := self bytes: #(0 0 0 0 0 0 0 0 0 0 0 0 80 25 0 0 0 0 0 0).
    now := 0.
    a := IpStack mac: '52:54:00:00:00:0a'. a address: '10.0.0.10' prefix: 24.
    b := IpStack mac: '52:54:00:00:00:0b'. b address: '10.0.0.1' prefix: 24.
    a clock: [now]. b clock: [now].
    a tcp secret: 1. b tcp secret: 2.
    w := SimulatedWire new. w connect: a to: b.
    l := b tcpListen: 80.
    ca := a tcpConnect: '10.0.0.1' port: 80.
    w flush: 1000.
    cb := l acceptNow.
    seg := [:bytes :sport | | x |
      x := bytes copy.
      NetBytes put16: x at: 1 value: sport.
      NetBytes put16: x at: 3 value: 80.
      NetBytes put16: x at: 17 value: (NetBytes fold: (NetBytes sum: x from: 1 to: x size initial: (TcpSegment pseudoSum: a ip dst: b ip length: x size))).
      b receiveFrame: (EthernetFrame dst: b mac src: a mac type: 16r0800 payload: (Ipv4Packet src: a ip dst: b ip protocol: 6 payload: x) bytes) bytes].
    seg value: in value: 40000.
    seg value: in value: ca localPort.
    g := in copy.
    NetBytes put32: g at: 5 value: cb rcvNxt.
    NetBytes put32: g at: 9 value: cb sndNxt.
    seg value: g value: ca localPort.
    (self expect: cb state) to equal: #closeWait.
    w flush: 1000.
    1 to: 40 do: [:i | now := now + 250. a tick. b tick. w flush: 1000].
    ca write: 'ping'. cb write: 'pong'.
    1 to: 40 do: [:i | now := now + 250. a tick. b tick. w flush: 1000].
    (self expect: (cb counter: #unacceptable)) to beAtMost: 100
  ]
  "dbindex: a checkpoint whose schema gives Dictionary other field names left the loaded root
   dictionary without its tables, and a lookup in it raised ZeroDivide instead of DbError"
  testDbIndexDictionaryWithoutTable [
    | db every in r |
    every := ObjectDB checkpointEvery.
    ObjectDB checkpointEvery: nil.
    [db := ObjectDB openUnshared: '/fzdictseed'.
     db transaction: [1 to: 40 do: [:i | db at: i put: (Array with: i with: 'x')]].
     db transaction: [db at: 7 put: 'sept'].
     db checkpoint.
     db close] ensure: [ObjectDB checkpointEvery: every].
    Fs mkdir: '/fzdict'.
    #('log-000001' 'pages-000001') do: [:n | Fs write: '/fzdict/' , n with: (Fs read: '/fzdictseed/' , n)].
    in := self bytes: #(79 68 66 73 68 88 50 10 0 1 242 7 47 4 1 6 68 98 82 111 111 116 1 5 118 97 108 117 101 0 2 10 68 105
      99 116 105 111 110 97 114 121 3 4 0 0 0 0 6 0 0 0 0 0 0 5 0 0 0 0 0 0 3 5 0 0 0 0 0 0 0 4 6 0 0 0 0
      0 0 0 0 0 0 1 0 128 123 38 122 232 186 242 41).
    Fs write: '/fzdict/index-0000000002' with: in , (DbLog sha256: in).
    r := ObjectDB read: '/fzdict'.
    [(self expect: [r root. r at: 7]) to raise: DbError] ensure: [r close]
  ]
]
