"Archives (epic #573 step 10): tar (ustar, pax and GNU long names), gzip and zip, read and written in
 Smalltalk with no new primitive: CRC-32, inflate (RFC 1951) and a deflate compressor (fixed Huffman
 codes, LZ77 over a 32 KiB window). Archives are untrusted bytes: every reader is bounded and raises
 only ArchiveError; extraction (IoExtractJob, 86-iojobs.st) adds the checks that make a hostile archive
 harmless (names, links, sizes, ratios, counts)."

Error subclass: ArchiveError [
  description [ ^'malformed archive' ]
]

"CRC-32 (IEEE, reflected, as in gzip and zip)"
Object subclass: Crc32 [
  "the table of the 256 byte values (a literal: no class state)"
  Crc32 class >> table [
    ^#(0 1996959894 3993919788 2567524794 124634137 1886057615 3915621685 2657392035 249268274 2044508324 3772115230
    2547177864 162941995 2125561021 3887607047 2428444049 498536548 1789927666 4089016648 2227061214 450548861
    1843258603 4107580753 2211677639 325883990 1684777152 4251122042 2321926636 335633487 1661365465 4195302755
    2366115317 997073096 1281953886 3579855332 2724688242 1006888145 1258607687 3524101629 2768942443 901097722
    1119000684 3686517206 2898065728 853044451 1172266101 3705015759 2882616665 651767980 1373503546 3369554304
    3218104598 565507253 1454621731 3485111705 3099436303 671266974 1594198024 3322730930 2970347812 795835527
    1483230225 3244367275 3060149565 1994146192 31158534 2563907772 4023717930 1907459465 112637215 2680153253
    3904427059 2013776290 251722036 2517215374 3775830040 2137656763 141376813 2439277719 3865271297 1802195444
    476864866 2238001368 4066508878 1812370925 453092731 2181625025 4111451223 1706088902 314042704 2344532202
    4240017532 1658658271 366619977 2362670323 4224994405 1303535960 984961486 2747007092 3569037538 1256170817
    1037604311 2765210733 3554079995 1131014506 879679996 2909243462 3663771856 1141124467 855842277 2852801631
    3708648649 1342533948 654459306 3188396048 3373015174 1466479909 544179635 3110523913 3462522015 1591671054
    702138776 2966460450 3352799412 1504918807 783551873 3082640443 3233442989 3988292384 2596254646 62317068
    1957810842 3939845945 2647816111 81470997 1943803523 3814918930 2489596804 225274430 2053790376 3826175755
    2466906013 167816743 2097651377 4027552580 2265490386 503444072 1762050814 4150417245 2154129355 426522225
    1852507879 4275313526 2312317920 282753626 1742555852 4189708143 2394877945 397917763 1622183637 3604390888
    2714866558 953729732 1340076626 3518719985 2797360999 1068828381 1219638859 3624741850 2936675148 906185462
    1090812512 3747672003 2825379669 829329135 1181335161 3412177804 3160834842 628085408 1382605366 3423369109
    3138078467 570562233 1426400815 3317316542 2998733608 733239954 1555261956 3268935591 3050360625 752459403
    1541320221 2607071920 3965973030 1969922972 40735498 2617837225 3943577151 1913087877 83908371 2512341634
    3803740692 2075208622 213261112 2463272603 3855990285 2094854071 198958881 2262029012 4057260610 1759359992
    534414190 2176718541 4139329115 1873836001 414664567 2282248934 4279200368 1711684554 285281116 2405801727
    4167216745 1634467795 376229701 2685067896 3608007406 1308918612 956543938 2808555105 3495958263 1231636301
    1047427035 2932959818 3654703836 1088359270 936918000 2847714899 3736837829 1202900863 817233897 3183342108
    3401237130 1404277552 615818150 3134207493 3453421203 1423857449 601450431 3009837614 3294710456 1567103746
    711928724 3020668471 3272380065 1510334235 755167117)
  ]
  "crc of aString after crc (start with 0)"
  Crc32 class >> update: crc with: aString [ ^self update: crc with: aString from: 1 to: aString size ]
  Crc32 class >> update: crc with: aString from: a to: b [
    | c t |
    c := crc bitXor: 16rFFFFFFFF.
    t := self table.
    a to: b do: [:i | c := (t at: ((c bitXor: (aString at: i) value) bitAnd: 255) + 1) bitXor: (c bitShift: -8)].
    ^c bitXor: 16rFFFFFFFF
  ]
  Crc32 class >> of: aString [ ^self update: 0 with: aString ]
]

"Sources of bytes for the readers: next: n answers up to n bytes (fewer only at the end), skip: n,
 position. ByteSource on: aString, or reading: [:pos :n | bytes] size: total for a file (the block
 reads with the job's capability and checkpoints)."
Object subclass: ByteSource [
  | buffer bpos reader size filePos position |
  ByteSource class >> on: aString [ ^self new setBuffer: aString ]
  ByteSource class >> reading: aBlock size: n [ ^self new setReader: aBlock size: n ]
  setBuffer: aString [ buffer := aString. bpos := 1. reader := nil. size := aString size. filePos := size. position := 0 ]
  setReader: aBlock size: n [ buffer := ''. bpos := 1. reader := aBlock. size := n. filePos := 0. position := 0 ]
  size [ ^size ]
  position [ ^position ]
  atEnd [ ^bpos > buffer size and: [filePos >= size] ]
  fill [
    | chunk |
    (bpos > buffer size and: [reader notNil and: [filePos < size]]) ifFalse: [^self].
    chunk := reader value: filePos value: (65536 min: size - filePos).
    (chunk isNil or: [chunk isEmpty]) ifTrue: [^ArchiveError new signal: 'file shorter than its size'].
    filePos := filePos + chunk size.
    buffer := chunk. bpos := 1
  ]
  "up to n bytes (n at most 16 MiB)"
  next: n [
    | w k |
    (n between: 0 and: 16777216) ifFalse: [^ArchiveError new signal: 'bad read size'].
    self fill.
    (bpos = 1 and: [buffer size = n]) ifTrue: [bpos := n + 1. position := position + n. ^buffer].
    bpos + n - 1 <= buffer size ifTrue: [| r | r := buffer copyFrom: bpos to: bpos + n - 1. bpos := bpos + n. position := position + n. ^r].
    w := WriteStream on: (String new: n).
    k := n.
    [k > 0 and: [self atEnd not]] whileTrue: [| m |
      self fill.
      m := k min: buffer size - bpos + 1.
      w nextPutAll: (buffer copyFrom: bpos to: bpos + m - 1).
      bpos := bpos + m. k := k - m].
    position := position + (n - k).
    ^w contents
  ]
  "a chunk of whatever is buffered (at most n bytes), empty at the end"
  nextChunk: n [
    | m r |
    self fill.
    m := n min: buffer size - bpos + 1.
    m <= 0 ifTrue: [^''].
    r := buffer copyFrom: bpos to: bpos + m - 1.
    bpos := bpos + m. position := position + m.
    ^r
  ]
  skip: n [
    | k |
    k := n.
    [k > 0 and: [self atEnd not]] whileTrue: [| m |
      bpos > buffer size ifTrue: [
        "skip whole file chunks without reading them"
        (reader notNil and: [k > 65536]) ifTrue: [| j | j := (k - 65536) min: size - filePos. filePos := filePos + j. position := position + j. k := k - j].
        self fill].
      m := k min: buffer size - bpos + 1.
      bpos := bpos + m. position := position + m. k := k - m].
    k > 0 ifTrue: [^ArchiveError new signal: 'truncated archive']
  ]
  "unread: bytes given back (what an inflater read past its stream's end)"
  unread: aString [
    aString isEmpty ifTrue: [^self].
    buffer := aString , (buffer copyFrom: bpos to: buffer size). bpos := 1.
    position := position - aString size
  ]
]

"Inflate (RFC 1951), pulled by chunks: next answers the next piece of output (at most about 64 KiB)
 or nil at the end. Input comes from a ByteSource; what is read past the end of the stream is given
 back to it. maxOutput bounds the output (ArchiveError beyond). Codes of up to 9 bits are decoded
 by a table, longer ones bit by bit."
Object subclass: Inflater [
  | src in ipos bitbuf bitcnt buf bpos flushed total maxOutput state final storedLeft litFast litCounts litSymbols distFast distCounts distSymbols
    lenBase lenExtra distBase distExtra |
  "the tables of RFC 1951 (literals: no class state)"
  Inflater class >> lenBase [ ^#(3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31 35 43 51 59 67 83 99 115 131 163 195 227 258) ]
  Inflater class >> lenExtra [ ^#(0 0 0 0 0 0 0 0 1 1 1 1 2 2 2 2 3 3 3 3 4 4 4 4 5 5 5 5 0) ]
  Inflater class >> distBase [ ^#(1 2 3 4 5 7 9 13 17 25 33 49 65 97 129 193 257 385 513 769 1025 1537 2049 3073 4097 6145 8193 12289 16385 24577) ]
  Inflater class >> distExtra [ ^#(0 0 0 0 1 1 2 2 3 3 4 4 5 5 6 6 7 7 8 8 9 9 10 10 11 11 12 12 13 13) ]
  Inflater class >> clOrder [ ^#(16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15) ]
  Inflater class >> on: aByteSource maxOutput: n [ ^self new setSource: aByteSource max: n ]
  Inflater class >> inflate: aString maxOutput: n [
    | f w c |
    f := self on: (ByteSource on: aString) maxOutput: n.
    w := WriteStream on: String new.
    [(c := f next) notNil] whileTrue: [w nextPutAll: c].
    ^w contents
  ]
  Inflater class >> fail: aString [ ^ArchiveError new signal: aString ]
  setSource: s max: n [
    src := s. in := ''. ipos := 1. bitbuf := 0. bitcnt := 0.
    buf := String new: 98304. bpos := 0. flushed := 0. total := 0. maxOutput := n.
    state := #header. final := false.
    lenBase := Inflater lenBase. lenExtra := Inflater lenExtra. distBase := Inflater distBase. distExtra := Inflater distExtra
  ]
  total [ ^total ]
  "--- bits"
  byte [
    | b |
    ipos > in size ifTrue: [
      in := src nextChunk: 65536.
      ipos := 1.
      in isEmpty ifTrue: [^Inflater fail: 'truncated deflate stream']].
    b := (in at: ipos) value.
    ipos := ipos + 1.
    ^b
  ]
  need: n [ [bitcnt < n] whileTrue: [bitbuf := bitbuf bitOr: (self byte bitShift: bitcnt). bitcnt := bitcnt + 8] ]
  bits: n [
    | v |
    n = 0 ifTrue: [^0].
    self need: n.
    v := bitbuf bitAnd: (1 bitShift: n) - 1.
    bitbuf := bitbuf bitShift: 0 - n.
    bitcnt := bitcnt - n.
    ^v
  ]
  "try to have n bits without failing at the end of the input"
  want: n [
    [bitcnt < n] whileTrue: [
      ipos > in size ifTrue: [in := src nextChunk: 65536. ipos := 1. in isEmpty ifTrue: [^self]].
      bitbuf := bitbuf bitOr: ((in at: ipos) value bitShift: bitcnt).
      ipos := ipos + 1.
      bitcnt := bitcnt + 8]
  ]
  "--- Huffman tables: {fast. counts. symbols} from code lengths"
  tableOf: lengths count: n [
    | counts offs symbols left fast next code |
    counts := Array new: 16 withAll: 0.
    1 to: n do: [:i | | l | l := lengths at: i. counts at: l + 1 put: (counts at: l + 1) + 1].
    left := 1.
    1 to: 15 do: [:len | left := left * 2 - (counts at: len + 1). left < 0 ifTrue: [^Inflater fail: 'over-subscribed code']].
    offs := Array new: 16 withAll: 0.
    1 to: 14 do: [:len | offs at: len + 2 put: (offs at: len + 1) + (counts at: len + 1)].
    symbols := Array new: n withAll: 0.
    1 to: n do: [:i | | l | l := lengths at: i. l > 0 ifTrue: [symbols at: (offs at: l + 1) + 1 put: i - 1. offs at: l + 1 put: (offs at: l + 1) + 1]].
    "fast table: canonical codes of up to 9 bits, bit-reversed"
    fast := Array new: 512 withAll: 0.
    next := Array new: 16 withAll: 0.
    code := 0.
    "next code of each length (RFC 1951 3.2.2; codes of length 0 do not count)"
    1 to: 15 do: [:len | code := (code + (len = 1 ifTrue: [0] ifFalse: [counts at: len])) bitShift: 1. next at: len + 1 put: code].
    1 to: n do: [:i | | l c r |
      l := lengths at: i.
      l > 0 ifTrue: [
        c := next at: l + 1. next at: l + 1 put: c + 1.
        l <= 9 ifTrue: [
          r := 0.
          1 to: l do: [:k | r := (r bitShift: 1) bitOr: ((c bitShift: 1 - k) bitAnd: 1)].
          r + 1 to: 512 by: (1 bitShift: l) do: [:j | fast at: j put: (i - 1) * 16 + l]]]].
    ^{fast. counts. symbols}
  ]
  decode: fast counts: counts symbols: symbols [
    | e code first index |
    self want: 9.
    e := fast at: (bitbuf bitAnd: 511) + 1.
    (e > 0 and: [(e bitAnd: 15) <= bitcnt]) ifTrue: [
      bitbuf := bitbuf bitShift: 0 - (e bitAnd: 15).
      bitcnt := bitcnt - (e bitAnd: 15).
      ^e bitShift: -4].
    code := 0. first := 0. index := 0.
    1 to: 15 do: [:len | | count |
      code := code bitOr: (self bits: 1).
      count := counts at: len + 1.
      code - first < count ifTrue: [^symbols at: index + (code - first) + 1].
      index := index + count.
      first := (first + count) bitShift: 1.
      code := code bitShift: 1].
    ^Inflater fail: 'bad code'
  ]
  "--- blocks"
  header [
    | type |
    final ifTrue: [^self finish].
    final := (self bits: 1) = 1.
    type := self bits: 2.
    type = 0 ifTrue: [| len nlen |
      bitbuf := bitbuf bitShift: 0 - (bitcnt \\ 8). bitcnt := bitcnt - (bitcnt \\ 8).
      len := self bits: 16. nlen := self bits: 16.
      (len bitXor: 16rFFFF) = nlen ifFalse: [^Inflater fail: 'bad stored length'].
      storedLeft := len.
      ^state := #stored].
    type = 1 ifTrue: [self fixedTables. ^state := #codes].
    type = 2 ifTrue: [self dynamicTables. ^state := #codes].
    ^Inflater fail: 'bad block type'
  ]
  fixedTables [
    | l d t |
    l := Array new: 288.
    1 to: 144 do: [:i | l at: i put: 8]. 145 to: 256 do: [:i | l at: i put: 9].
    257 to: 280 do: [:i | l at: i put: 7]. 281 to: 288 do: [:i | l at: i put: 8].
    t := self tableOf: l count: 288.
    litFast := t first. litCounts := t at: 2. litSymbols := t at: 3.
    d := Array new: 30 withAll: 5.
    t := self tableOf: d count: 30.
    distFast := t first. distCounts := t at: 2. distSymbols := t at: 3
  ]
  dynamicTables [
    | nlen ndist ncode lengths cl t i |
    nlen := (self bits: 5) + 257. ndist := (self bits: 5) + 1. ncode := (self bits: 4) + 4.
    (nlen > 286 or: [ndist > 30]) ifTrue: [^Inflater fail: 'bad code counts'].
    cl := Array new: 19 withAll: 0.
    1 to: ncode do: [:k | cl at: (Inflater clOrder at: k) + 1 put: (self bits: 3)].
    t := self tableOf: cl count: 19.
    lengths := Array new: nlen + ndist withAll: 0.
    i := 1.
    [i <= (nlen + ndist)] whileTrue: [| sym rep val |
      sym := self decode: t first counts: (t at: 2) symbols: (t at: 3).
      sym < 16
        ifTrue: [lengths at: i put: sym. i := i + 1]
        ifFalse: [
          sym = 16
            ifTrue: [i = 1 ifTrue: [^Inflater fail: 'repeat with no length']. val := lengths at: i - 1. rep := 3 + (self bits: 2)]
            ifFalse: [val := 0. rep := sym = 17 ifTrue: [3 + (self bits: 3)] ifFalse: [11 + (self bits: 7)]].
          i + rep - 1 > (nlen + ndist) ifTrue: [^Inflater fail: 'too many lengths'].
          rep timesRepeat: [lengths at: i put: val. i := i + 1]]].
    (lengths at: 257) = 0 ifTrue: [^Inflater fail: 'no end-of-block code'].
    t := self tableOf: (lengths copyFrom: 1 to: nlen) count: nlen.
    litFast := t first. litCounts := t at: 2. litSymbols := t at: 3.
    t := self tableOf: (lengths copyFrom: nlen + 1 to: nlen + ndist) count: ndist.
    distFast := t first. distCounts := t at: 2. distSymbols := t at: 3
  ]
  "--- output"
  room [ ^bpos < (buf size - 258) ]
  put: b [
    bpos := bpos + 1.
    buf at: bpos put: (Character value: b).
    total := total + 1
  ]
  "the output decoded since the last flush; the last 32 KiB are kept as the window"
  flush [
    | r |
    bpos = flushed ifTrue: [^nil].
    r := buf copyFrom: flushed + 1 to: bpos.
    bpos > 32768 ifTrue: [
      buf primReplaceFrom: 1 to: 32768 with: buf startingAt: bpos - 32767.
      bpos := 32768].
    flushed := bpos.
    total > maxOutput ifTrue: [^Inflater fail: 'more output than allowed'].
    ^r
  ]
  codes [
    [self room] whileTrue: [| sym len dist k from |
      sym := self decode: litFast counts: litCounts symbols: litSymbols.
      sym < 256
        ifTrue: [self put: sym]
        ifFalse: [
          sym = 256 ifTrue: [^state := #header].
          k := sym - 256.
          k > 29 ifTrue: [^Inflater fail: 'bad length code'].
          len := (lenBase at: k) + (self bits: (lenExtra at: k)).
          k := self decode: distFast counts: distCounts symbols: distSymbols.
          k > 29 ifTrue: [^Inflater fail: 'bad distance code'].
          dist := (distBase at: k + 1) + (self bits: (distExtra at: k + 1)).
          dist > (total min: 32768) ifTrue: [^Inflater fail: 'distance too far back'].
          from := bpos - dist.
          dist >= len
            ifTrue: [buf primReplaceFrom: bpos + 1 to: bpos + len with: buf startingAt: from + 1. bpos := bpos + len. total := total + len]
            ifFalse: [1 to: len do: [:j | bpos := bpos + 1. buf at: bpos put: (buf at: bpos - dist)]. total := total + len]].
      total > maxOutput ifTrue: [^Inflater fail: 'more output than allowed']]
  ]
  stored [
    [storedLeft > 0 and: [self room]] whileTrue: [| m |
      bitcnt >= 8
        ifTrue: [self put: (self bits: 8). storedLeft := storedLeft - 1]
        ifFalse: [
          ipos > in size ifTrue: [in := src nextChunk: 65536. ipos := 1. in isEmpty ifTrue: [^Inflater fail: 'truncated stored block']].
          m := (storedLeft min: in size - ipos + 1) min: buf size - 258 - bpos.
          buf primReplaceFrom: bpos + 1 to: bpos + m with: in startingAt: ipos.
          bpos := bpos + m. ipos := ipos + m. total := total + m. storedLeft := storedLeft - m]].
    total > maxOutput ifTrue: [^Inflater fail: 'more output than allowed'].
    storedLeft = 0 ifTrue: [state := #header]
  ]
  "the end: whole bytes left in the bit buffer and the rest of the chunk go back to the source"
  finish [
    | back |
    bitbuf := bitbuf bitShift: 0 - (bitcnt \\ 8). bitcnt := bitcnt - (bitcnt \\ 8).
    back := WriteStream on: String new.
    [bitcnt > 0] whileTrue: [back nextPut: (Character value: (bitbuf bitAnd: 255)). bitbuf := bitbuf bitShift: -8. bitcnt := bitcnt - 8].
    ipos <= in size ifTrue: [back nextPutAll: (in copyFrom: ipos to: in size)].
    src unread: back contents.
    in := ''. ipos := 1.
    state := #done
  ]
  next [
    [state ~~ #done and: [self room]] whileTrue: [
      state == #header ifTrue: [self header] ifFalse: [
      state == #codes ifTrue: [self codes] ifFalse: [
      state == #stored ifTrue: [self stored]]]].
    ^self flush
  ]
  atEnd [ ^state == #done and: [bpos = flushed] ]
]

"Deflate compressor: one block of fixed Huffman codes, LZ77 matches of 3 to 258 bytes found by a
 hash of 3 bytes (the last position of each), over a 32 KiB window kept across chunks. Fast and
 simple rather than tight (journal fichiers.md, step 10)."
Object subclass: Deflater [
  | out bitbuf bitcnt hist base head started |
  Deflater class >> new [ ^self basicNew init ]
  Deflater class >> deflate: aString [ | d | d := self new. ^(d deflate: aString) , d finish ]
  init [ out := WriteStream on: String new. bitbuf := 0. bitcnt := 0. hist := ''. base := 0. head := Array new: 32768 withAll: 0. started := false ]
  "bits LSB first"
  put: v bits: n [
    bitbuf := bitbuf bitOr: (v bitShift: bitcnt).
    bitcnt := bitcnt + n.
    [bitcnt >= 8] whileTrue: [out nextPut: (Character value: (bitbuf bitAnd: 255)). bitbuf := bitbuf bitShift: -8. bitcnt := bitcnt - 8]
  ]
  "a Huffman code (MSB first) of n bits"
  code: c bits: n [
    | r |
    r := 0.
    1 to: n do: [:k | r := (r bitShift: 1) bitOr: ((c bitShift: 1 - k) bitAnd: 1)].
    self put: r bits: n
  ]
  literal: sym [
    sym < 144 ifTrue: [^self code: 48 + sym bits: 8].
    sym < 256 ifTrue: [^self code: 400 + sym - 144 bits: 9].
    sym < 280 ifTrue: [^self code: sym - 256 bits: 7].
    ^self code: 192 + sym - 280 bits: 8
  ]
  length: len distance: dist [
    | k |
    k := 29.
    [(Inflater lenBase at: k) > len] whileTrue: [k := k - 1].
    self literal: 256 + k.
    self put: len - (Inflater lenBase at: k) bits: (Inflater lenExtra at: k).
    k := 30.
    [(Inflater distBase at: k) > dist] whileTrue: [k := k - 1].
    self code: k - 1 bits: 5.
    self put: dist - (Inflater distBase at: k) bits: (Inflater distExtra at: k)
  ]
  hashAt: i in: s [ ^((((s at: i) value bitShift: 10) bitXor: ((s at: i + 1) value bitShift: 5)) bitXor: (s at: i + 2) value) bitAnd: 32767 ]
  "compresses a chunk; answers the bytes ready so far"
  deflate: chunk [
    | s off i n r |
    started ifFalse: [started := true. self put: 1 bits: 1. self put: 1 bits: 2].
    s := hist , chunk.
    off := base - hist size.
    "absolute position of s at: i is off + i"
    i := hist size + 1.
    n := s size.
    [i <= n] whileTrue: [| len cand |
      len := 0.
      i + 2 <= n ifTrue: [| h c |
        h := self hashAt: i in: s.
        c := (head at: h + 1) - off.
        head at: h + 1 put: off + i.
        (c >= 1 and: [i - c <= 32768 and: [c < i]]) ifTrue: [| m lim |
          m := 0. lim := (258 min: n - i + 1).
          [m < lim and: [(s at: c + m) = (s at: i + m)]] whileTrue: [m := m + 1].
          m >= 3 ifTrue: [len := m. cand := c]]].
      len >= 3
        ifTrue: [
          self length: len distance: i - cand.
          i + 1 to: ((i + len - 1) min: n - 2) do: [:j | head at: (self hashAt: j in: s) + 1 put: off + j].
          i := i + len]
        ifFalse: [self literal: (s at: i) value. i := i + 1]].
    base := base + chunk size.
    hist := s size > 32768 ifTrue: [s copyFrom: s size - 32767 to: s size] ifFalse: [s].
    r := out contents.
    out := WriteStream on: String new.
    ^r
  ]
  finish [
    | r |
    started ifFalse: [started := true. self put: 1 bits: 1. self put: 1 bits: 2].
    self literal: 256.
    bitcnt > 0 ifTrue: [self put: 0 bits: 8 - bitcnt].
    r := out contents.
    out := WriteStream on: String new.
    ^r
  ]
]

"little-endian integers of archives"
Object subclass: ArchiveBytes [
  ArchiveBytes class >> u16: s at: i [ ^(s at: i) value + ((s at: i + 1) value bitShift: 8) ]
  ArchiveBytes class >> u32: s at: i [ ^(self u16: s at: i) + ((self u16: s at: i + 2) bitShift: 16) ]
  ArchiveBytes class >> le: v size: n [
    | s x |
    s := String new: n. x := v.
    1 to: n do: [:i | s at: i put: (Character value: (x bitAnd: 255)). x := x bitShift: -8].
    ^s
  ]
]

"A gzip stream (RFC 1952) read as a ByteSource: members one after another, each with its header
 (FEXTRA, FNAME, FCOMMENT, FHCRC skipped within bounds), its deflate data and its CRC-32 and size
 checked. maxOutput bounds the whole output."
Object subclass: GzipSource [
  | src inflater chunk cpos crc memberSize total maxOutput position done name |
  GzipSource class >> on: aByteSource maxOutput: n [ ^self new setSource: aByteSource max: n ]
  GzipSource class >> gunzip: aString maxOutput: n [ | g | g := self on: (ByteSource on: aString) maxOutput: n. ^g next: n + 1 ]
  GzipSource class >> fail: s [ ^ArchiveError new signal: s ]
  setSource: s max: n [ src := s. maxOutput := n. total := 0. position := 0. chunk := ''. cpos := 1. done := false. self member ]
  "the original name of the first member, or nil"
  name [ ^name ]
  position [ ^position ]
  "compressed bytes read so far"
  inputPosition [ ^src position ]
  header [
    | h flags |
    h := src next: 10.
    h size < 10 ifTrue: [^GzipSource fail: 'truncated gzip header'].
    ((h at: 1) value = 31 and: [(h at: 2) value = 139]) ifFalse: [^GzipSource fail: 'not gzip'].
    (h at: 3) value = 8 ifFalse: [^GzipSource fail: 'not deflate'].
    flags := (h at: 4) value.
    flags > 31 ifTrue: [^GzipSource fail: 'reserved flags'].
    (flags bitAnd: 4) = 0 ifFalse: [| x | x := src next: 2. x size < 2 ifTrue: [^GzipSource fail: 'truncated extra']. src skip: (ArchiveBytes u16: x at: 1)].
    (flags bitAnd: 8) = 0 ifFalse: [| n | n := self zeroTerminated. name isNil ifTrue: [name := n]].
    (flags bitAnd: 16) = 0 ifFalse: [self zeroTerminated].
    (flags bitAnd: 2) = 0 ifFalse: [src skip: 2]
  ]
  zeroTerminated [
    | w b |
    w := WriteStream on: String new.
    [b := src next: 1.
     b isEmpty ifTrue: [^GzipSource fail: 'truncated name'].
     b first value = 0] whileFalse: [
        w nextPutAll: b.
        w size > 4096 ifTrue: [^GzipSource fail: 'name too long']].
    ^w contents
  ]
  member [
    self header.
    inflater := Inflater on: src maxOutput: maxOutput - total.
    crc := 0. memberSize := 0
  ]
  trailer [
    | t |
    t := src next: 8.
    t size < 8 ifTrue: [^GzipSource fail: 'truncated gzip trailer'].
    (ArchiveBytes u32: t at: 1) = crc ifFalse: [^GzipSource fail: 'CRC mismatch'].
    (ArchiveBytes u32: t at: 5) = (memberSize bitAnd: 16rFFFFFFFF) ifFalse: [^GzipSource fail: 'size mismatch'].
    "another member, or zeros padding, or the end"
    src atEnd ifTrue: [^done := true].
    t := src next: 2.
    (t size = 2 and: [(t at: 1) value = 31 and: [(t at: 2) value = 139]]) ifFalse: [
      (t allSatisfy: [:c | c value = 0]) ifTrue: [^done := true].
      ^GzipSource fail: 'trailing garbage'].
    src unread: t.
    self member
  ]
  fillChunk [
    [cpos > chunk size and: [done not]] whileTrue: [| c |
      c := inflater next.
      c isNil
        ifTrue: [self trailer]
        ifFalse: [
          crc := Crc32 update: crc with: c. memberSize := memberSize + c size. total := total + c size.
          total > maxOutput ifTrue: [^GzipSource fail: 'more output than allowed'].
          chunk := c. cpos := 1]]
  ]
  atEnd [ self fillChunk. ^cpos > chunk size ]
  nextChunk: n [
    | m r |
    self fillChunk.
    m := n min: chunk size - cpos + 1.
    m <= 0 ifTrue: [^''].
    r := chunk copyFrom: cpos to: cpos + m - 1. cpos := cpos + m. position := position + m.
    ^r
  ]
  next: n [
    | w k |
    w := WriteStream on: (String new: (n min: 65536)).
    k := n.
    [k > 0 and: [self atEnd not]] whileTrue: [| c | c := self nextChunk: k. w nextPutAll: c. k := k - c size].
    ^w contents
  ]
  skip: n [
    | k |
    k := n.
    [k > 0 and: [self atEnd not]] whileTrue: [k := k - (self nextChunk: k) size].
    k > 0 ifTrue: [^GzipSource fail: 'truncated archive']
  ]
  unread: s [ s isEmpty ifFalse: [chunk := s , (chunk copyFrom: cpos to: chunk size). cpos := 1. position := position - s size] ]
]

"An entry of an archive: name as written, kind (#file #directory #symlink #hardlink #other), size,
 mode, link target, and where its data is (zip: offset, compressed size, method, crc)"
Object subclass: ArchiveEntry [
  | name kind size mode link offset csize method crc |
  ArchiveEntry class >> name: n kind: k size: s mode: m link: l [ ^self new setName: n kind: k size: s mode: m link: l ]
  setName: n kind: k size: s mode: m link: l [ name := n. kind := k. size := s. mode := m. link := l ]
  name [ ^name ]
  kind [ ^kind ]
  size [ ^size ]
  mode [ ^mode ]
  link [ ^link ]
  offset [ ^offset ]
  csize [ ^csize ]
  method [ ^method ]
  crc [ ^crc ]
  zipOffset: o csize: c method: m crc: x [ offset := o. csize := c. method := m. crc := x ]
  isFile [ ^kind == #file ]
  isDirectory [ ^kind == #directory ]
  isSymlink [ ^kind == #symlink ]
  printOn: aStream [ aStream nextPutAll: 'ArchiveEntry('; print: kind; space; nextPutAll: name; nextPut: $) ]
]

"Tar (POSIX ustar, pax x headers for path, linkpath and size, GNU L and K long names): entries read
 one after another from a ByteSource (a file or a GzipSource). Bounds: a name of 4096 bytes, a pax
 header of 64 KiB, sizes in octal (base-256 refused), the header checksum checked."
Object subclass: TarReader [
  | src dataLeft pad ended |
  TarReader class >> on: aByteSource [ ^self new setSource: aByteSource ]
  TarReader class >> fail: s [ ^ArchiveError new signal: s ]
  setSource: s [ src := s. dataLeft := 0. pad := 0. ended := false ]
  octal: s from: a to: b [
    | v any |
    v := 0. any := false.
    a to: b do: [:i | | c |
      c := s at: i.
      (c value = 0 or: [c = $ ]) ifTrue: [any ifTrue: [^v]] ifFalse: [
        (c between: $0 and: $7) ifFalse: [^TarReader fail: 'bad octal number'].
        any := true.
        v := v * 8 + c digitValue.
        v > 68719476735 ifTrue: [^TarReader fail: 'number too large']]].
    ^v
  ]
  string: s from: a to: b [
    | e |
    e := a.
    [e <= b and: [(s at: e) value ~= 0]] whileTrue: [e := e + 1].
    ^s copyFrom: a to: e - 1
  ]
  "the data of the current entry not read: skipped before the next header"
  skipPending [ dataLeft + pad > 0 ifTrue: [src skip: dataLeft + pad. dataLeft := 0. pad := 0] ]
  "the next entry, or nil at the end; its data is then read with read:"
  nextEntry [
    | h sum chk paxPath paxLink paxSize longName longLink type name size e |
    self skipPending.
    ended ifTrue: [^nil].
    [h := src next: 512.
     h isEmpty ifTrue: [ended := true. ^nil].
     h size < 512 ifTrue: [^TarReader fail: 'truncated header'].
     (h allSatisfy: [:c | c value = 0]) ifTrue: [ended := true. ^nil].
     sum := 0.
     1 to: 512 do: [:i | sum := sum + ((i between: 149 and: 156) ifTrue: [32] ifFalse: [(h at: i) value])].
     chk := self octal: h from: 149 to: 156.
     chk = sum ifFalse: [^TarReader fail: 'bad header checksum'].
     type := h at: 157.
     size := self octal: h from: 125 to: 136.
     (paxSize notNil and: [type ~= $x and: [type ~= $g]]) ifTrue: [size := paxSize].
     (type = $x or: [type = $g or: [type = $L or: [type = $K]]])
       ifTrue: [| data |
         size > 65536 ifTrue: [^TarReader fail: 'extended header too large'].
         data := src next: size.
         data size < size ifTrue: [^TarReader fail: 'truncated extended header'].
         src skip: (512 - (size \\ 512)) \\ 512.
         type = $x ifTrue: [| d | d := self pax: data. paxPath := d at: 'path' ifAbsent: [paxPath]. paxLink := d at: 'linkpath' ifAbsent: [paxLink].
           (d includesKey: 'size') ifTrue: [paxSize := self decimal: (d at: 'size')]].
         type = $L ifTrue: [longName := self string: data from: 1 to: data size].
         type = $K ifTrue: [longLink := self string: data from: 1 to: data size].
         true]
       ifFalse: [false]] whileTrue.
    name := paxPath ifNil: [longName].
    name isNil ifTrue: [| prefix |
      name := self string: h from: 1 to: 100.
      ((h copyFrom: 258 to: 262) = 'ustar') ifTrue: [
        prefix := self string: h from: 346 to: 500.
        prefix isEmpty ifFalse: [name := prefix , '/' , name]]].
    name size > 4096 ifTrue: [^TarReader fail: 'name too long'].
    name isEmpty ifTrue: [^TarReader fail: 'empty name'].
    e := ArchiveEntry
      name: name
      kind: (self kindOf: type name: name)
      size: size
      mode: (self octal: h from: 101 to: 108)
      link: (paxLink ifNil: [longLink ifNil: [self string: h from: 158 to: 257]]).
    "data follows files (and, unread, any other entry that declares a size)"
    dataLeft := size.
    pad := (512 - (size \\ 512)) \\ 512.
    ^e
  ]
  kindOf: type name: name [
    (type = $0 or: [type value = 0 or: [type = $7]]) ifTrue: [^(name endsWith: '/') ifTrue: [#directory] ifFalse: [#file]].
    type = $5 ifTrue: [^#directory].
    type = $2 ifTrue: [^#symlink].
    type = $1 ifTrue: [^#hardlink].
    ^#other
  ]
  decimal: s [
    (s notEmpty and: [s size <= 12 and: [s allSatisfy: [:c | c isDigit]]]) ifFalse: [^TarReader fail: 'bad pax size'].
    ^Integer readFrom: s radix: 10
  ]
  "pax records: «length key=value\n»"
  pax: data [
    | d i |
    d := Dictionary new.
    i := 1.
    [i <= data size] whileTrue: [| sp len rec eq |
      sp := i.
      [sp <= data size and: [(data at: sp) ~= $ ]] whileTrue: [sp := sp + 1].
      sp > data size ifTrue: [sp := 0].
      (sp = 0 or: [sp - i > 6]) ifTrue: [^TarReader fail: 'bad pax record'].
      len := self decimal: (data copyFrom: i to: sp - 1).
      (len < 5 or: [i + len - 1 > data size]) ifTrue: [^TarReader fail: 'bad pax record'].
      rec := data copyFrom: sp + 1 to: i + len - 2.
      (data at: i + len - 1) value = 10 ifFalse: [^TarReader fail: 'bad pax record'].
      eq := rec indexOf: $=.
      eq = 0 ifTrue: [^TarReader fail: 'bad pax record'].
      d at: (rec copyFrom: 1 to: eq - 1) put: (rec copyFrom: eq + 1 to: rec size).
      i := i + len].
    ^d
  ]
  "the next up to n bytes of the current entry's data ('' at its end)"
  read: n [
    | m r |
    m := dataLeft min: n.
    m <= 0 ifTrue: [^''].
    r := src next: m.
    r size < m ifTrue: [^TarReader fail: 'truncated data'].
    dataLeft := dataLeft - m.
    ^r
  ]
]

"A zip archive read from its central directory: the end record searched in the last 64 KiB, at
 most 65 535 entries, zip64, encryption and multi-disk refused, methods stored and deflate. Each
 entry's local header is checked against the central one when its data is read."
Object subclass: ZipReader [
  | reader size entries |
  ZipReader class >> reading: aBlock size: n [ ^self new setReader: aBlock size: n ]
  ZipReader class >> on: aString [ ^self reading: [:p :n | aString copyFrom: p + 1 to: ((p + n) min: aString size)] size: aString size ]
  ZipReader class >> fail: s [ ^ArchiveError new signal: s ]
  setReader: b size: n [ reader := b. size := n ]
  read: pos count: n [
    | r |
    (pos < 0 or: [pos + n > size]) ifTrue: [^ZipReader fail: 'outside the archive'].
    n = 0 ifTrue: [^''].
    r := reader value: pos value: n.
    (r isNil or: [r size < n]) ifTrue: [^ZipReader fail: 'archive shorter than its size'].
    ^r
  ]
  entries [ entries isNil ifTrue: [entries := self readDirectory]. ^entries ]
  readDirectory [
    | tailSize tail e count cdSize cdOffset cd p r |
    size < 22 ifTrue: [^ZipReader fail: 'not a zip archive'].
    tailSize := size min: 65557.
    tail := self read: size - tailSize count: tailSize.
    e := 0.
    tailSize - 21 to: 1 by: -1 do: [:i |
      (e = 0 and: [(tail at: i) value = 80 and: [(ArchiveBytes u32: tail at: i) = 16r06054B50]]) ifTrue: [e := i]].
    e = 0 ifTrue: [^ZipReader fail: 'no end of central directory'].
    ((ArchiveBytes u16: tail at: e + 4) = 0 and: [(ArchiveBytes u16: tail at: e + 6) = 0]) ifFalse: [^ZipReader fail: 'multi-disk archive'].
    count := ArchiveBytes u16: tail at: e + 10.
    cdSize := ArchiveBytes u32: tail at: e + 12.
    cdOffset := ArchiveBytes u32: tail at: e + 16.
    (count = 16rFFFF or: [cdOffset = 16rFFFFFFFF or: [cdSize = 16rFFFFFFFF]]) ifTrue: [^ZipReader fail: 'zip64 is not supported'].
    cdOffset + cdSize > (size - tailSize + e - 1) ifTrue: [^ZipReader fail: 'bad central directory'].
    cdSize > 16777216 ifTrue: [^ZipReader fail: 'central directory too large'].
    cd := self read: cdOffset count: cdSize.
    r := OrderedCollection new.
    p := 1.
    count timesRepeat: [| nlen xlen clen flags method made attrs name usize csize off mode kind |
      p + 45 > cd size ifTrue: [^ZipReader fail: 'truncated central directory'].
      (ArchiveBytes u32: cd at: p) = 16r02014B50 ifFalse: [^ZipReader fail: 'bad central directory entry'].
      made := (cd at: p + 5) value.
      flags := ArchiveBytes u16: cd at: p + 8.
      method := ArchiveBytes u16: cd at: p + 10.
      csize := ArchiveBytes u32: cd at: p + 20.
      usize := ArchiveBytes u32: cd at: p + 24.
      nlen := ArchiveBytes u16: cd at: p + 28. xlen := ArchiveBytes u16: cd at: p + 30. clen := ArchiveBytes u16: cd at: p + 32.
      attrs := ArchiveBytes u32: cd at: p + 38.
      off := ArchiveBytes u32: cd at: p + 42.
      p + 45 + nlen > cd size ifTrue: [^ZipReader fail: 'truncated name'].
      name := cd copyFrom: p + 46 to: p + 45 + nlen.
      (flags bitAnd: 1) = 0 ifFalse: [^ZipReader fail: 'encrypted entry: ' , name].
      (csize = 16rFFFFFFFF or: [usize = 16rFFFFFFFF or: [off = 16rFFFFFFFF]]) ifTrue: [^ZipReader fail: 'zip64 is not supported'].
      (#(0 8) includes: method) ifFalse: [^ZipReader fail: 'unsupported method ' , method printString].
      (method = 0 and: [csize ~= usize]) ifTrue: [^ZipReader fail: 'stored sizes differ'].
      off + 30 + csize > cdOffset ifTrue: [^ZipReader fail: 'entry data outside the archive'].
      mode := made = 3 ifTrue: [attrs bitShift: -16] ifFalse: [0].
      kind := (name endsWith: '/') ifTrue: [#directory] ifFalse: [
        (mode bitAnd: 8r170000) = 8r120000 ifTrue: [#symlink] ifFalse: [
        ((mode bitAnd: 8r170000) = 0 or: [(mode bitAnd: 8r170000) = 8r100000]) ifTrue: [#file] ifFalse: [
        (mode bitAnd: 8r170000) = 8r40000 ifTrue: [#directory] ifFalse: [#other]]]].
      r add: ((ArchiveEntry name: name kind: kind size: usize mode: (mode bitAnd: 8r7777) link: nil)
        zipOffset: off csize: csize method: method crc: (ArchiveBytes u32: cd at: p + 16); yourself).
      p := p + 46 + nlen + xlen + clen].
    ^r asArray
  ]
  "a ByteSource of the entry's data, inflated; the caller checks its CRC (crcOf:) at the end"
  sourceOf: anEntry [
    | h start raw |
    h := self read: anEntry offset count: 30.
    (ArchiveBytes u32: h at: 1) = 16r04034B50 ifFalse: [^ZipReader fail: 'bad local header'].
    start := anEntry offset + 30 + (ArchiveBytes u16: h at: 27) + (ArchiveBytes u16: h at: 29).
    start + anEntry csize > size ifTrue: [^ZipReader fail: 'entry data outside the archive'].
    raw := ByteSource reading: [:p :n | self read: start + p count: n] size: anEntry csize.
    anEntry method = 0 ifTrue: [^raw].
    ^InflaterSource on: (Inflater on: raw maxOutput: anEntry size)
  ]
]

"An Inflater seen as a ByteSource (zip entries)"
Object subclass: InflaterSource [
  | inflater chunk cpos position |
  InflaterSource class >> on: anInflater [ ^self new setInflater: anInflater ]
  setInflater: i [ inflater := i. chunk := ''. cpos := 1. position := 0 ]
  position [ ^position ]
  atEnd [
    [cpos > chunk size] whileTrue: [| c | c := inflater next. c isNil ifTrue: [^true]. chunk := c. cpos := 1].
    ^false
  ]
  nextChunk: n [
    | m r |
    self atEnd ifTrue: [^''].
    m := n min: chunk size - cpos + 1.
    r := chunk copyFrom: cpos to: cpos + m - 1. cpos := cpos + m. position := position + m.
    ^r
  ]
  next: n [
    | w k |
    w := WriteStream on: String new. k := n.
    [k > 0 and: [self atEnd not]] whileTrue: [| c | c := self nextChunk: k. w nextPutAll: c. k := k - c size].
    ^w contents
  ]
]

"Writers: tar (ustar, a pax header for a name or link that does not fit), zip (deflate or stored,
 sizes in a data descriptor), gzip. Each answers bytes to append; the job writes them."
Object subclass: TarWriter [
  TarWriter class >> octal: v width: w [
    | s |
    s := v printString: 8.
    s size > (w - 1) ifTrue: [^ArchiveError new signal: 'number too large for tar'].
    ^(String new: w - 1 - s size withAll: $0) , s , (String with: (Character value: 0))
  ]
  TarWriter class >> field: s width: w [
    s size > w ifTrue: [^ArchiveError new signal: 'field too long'].
    ^s , (String new: w - s size withAll: (Character value: 0))
  ]
  "the header block(s) of an entry: type $0 $5 $2"
  TarWriter class >> headerFor: aName type: t size: n mode: m mtime: secs link: l [
    | pre name prefix |
    pre := ''.
    name := aName. prefix := ''.
    name size > 100 ifTrue: [| i |
      i := name size min: 156.
      [i > 0 and: [(name at: i) ~= $/]] whileTrue: [i := i - 1].
      (i > 1 and: [name size - i <= 100]) ifTrue: [prefix := name copyFrom: 1 to: i - 1. name := name copyFrom: i + 1 to: name size]].
    (name size > 100 or: [(l notNil and: [l size > 100])]) ifTrue: [| rec |
      rec := WriteStream on: String new.
      rec nextPutAll: (self paxRecord: 'path' value: aName).
      l isNil ifFalse: [rec nextPutAll: (self paxRecord: 'linkpath' value: l)].
      pre := (self block: 'PaxHeader' type: $x size: rec contents size mode: 8r644 mtime: secs link: '' prefix: '') , (self padded: rec contents).
      name := (aName copyFrom: 1 to: (aName size min: 100)). prefix := ''].
    ^pre , (self block: name type: t size: n mode: m mtime: secs link: ((l ifNil: ['']) copyFrom: 1 to: ((l ifNil: ['']) size min: 100)) prefix: prefix)
  ]
  TarWriter class >> paxRecord: k value: v [
    | body n |
    body := ' ' , k , '=' , v , (String with: (Character value: 10)).
    n := body size + 1.
    [(n printString size + body size) = n] whileFalse: [n := n printString size + body size].
    ^n printString , body
  ]
  TarWriter class >> padded: s [ ^s , (String new: (512 - (s size \\ 512)) \\ 512 withAll: (Character value: 0)) ]
  TarWriter class >> block: name type: t size: n mode: m mtime: secs link: l prefix: prefix [
    | h sum |
    h := (self field: name width: 100) , (self octal: (m bitAnd: 8r7777) width: 8) , (self octal: 0 width: 8) , (self octal: 0 width: 8)
      , (self octal: n width: 12) , (self octal: secs width: 12) , '        ' , (String with: t) , (self field: l width: 100)
      , 'ustar' , (String with: (Character value: 0)) , '00' , (self field: '' width: 32) , (self field: '' width: 32)
      , (self octal: 0 width: 8) , (self octal: 0 width: 8) , (self field: prefix width: 155) , (String new: 12 withAll: (Character value: 0)).
    sum := 0.
    h do: [:c | sum := sum + c value].
    ^(h copyFrom: 1 to: 148) , ((self octal: sum width: 7) , ' ') , (h copyFrom: 157 to: 512)
  ]
  TarWriter class >> end [ ^String new: 1024 withAll: (Character value: 0) ]
]

Object subclass: ZipWriter [
  | central count offset |
  ZipWriter class >> new [ ^self basicNew init ]
  init [ central := WriteStream on: String new. count := 0. offset := 0 ]
  count [ ^count ]
  offset [ ^offset ]
  "the local header of an entry whose data follows (sizes in the descriptor written by end:)"
  begin: aName directory: isDir mode: m method: method [
    | h |
    count >= 65535 ifTrue: [^ArchiveError new signal: 'too many entries for zip'].
    aName size > 65535 ifTrue: [^ArchiveError new signal: 'name too long'].
    h := (ArchiveBytes le: 16r04034B50 size: 4) , (ArchiveBytes le: 20 size: 2) , (ArchiveBytes le: 8 size: 2)
      , (ArchiveBytes le: method size: 2) , (ArchiveBytes le: 0 size: 4) , (ArchiveBytes le: 0 size: 12)
      , (ArchiveBytes le: aName size size: 2) , (ArchiveBytes le: 0 size: 2) , aName.
    ^{h. aName. isDir. m. method. offset}
  ]
  "the data descriptor after an entry's data, and its central record"
  end: begun crc: crc csize: c usize: u [
    | d name local mode |
    (c > 16rFFFFFFFE or: [u > 16rFFFFFFFE]) ifTrue: [^ArchiveError new signal: 'entry too large for zip (no zip64)'].
    d := (ArchiveBytes le: 16r08074B50 size: 4) , (ArchiveBytes le: crc size: 4) , (ArchiveBytes le: c size: 4) , (ArchiveBytes le: u size: 4).
    name := begun at: 2.
    local := begun at: 6.
    "the type bits given (a link: 8r120000), else folder or file"
    mode := ((begun at: 4) bitAnd: 8r170000) = 0
      ifTrue: [((begun at: 3) ifTrue: [8r40000] ifFalse: [8r100000]) bitOr: ((begun at: 4) bitAnd: 8r777)]
      ifFalse: [(begun at: 4) bitAnd: 8r177777].
    central nextPutAll: (ArchiveBytes le: 16r02014B50 size: 4); nextPutAll: (ArchiveBytes le: 3 * 256 + 20 size: 2);
      nextPutAll: (ArchiveBytes le: 20 size: 2); nextPutAll: (ArchiveBytes le: 8 size: 2); nextPutAll: (ArchiveBytes le: (begun at: 5) size: 2);
      nextPutAll: (ArchiveBytes le: 0 size: 4); nextPutAll: (ArchiveBytes le: crc size: 4); nextPutAll: (ArchiveBytes le: c size: 4);
      nextPutAll: (ArchiveBytes le: u size: 4); nextPutAll: (ArchiveBytes le: name size size: 2); nextPutAll: (ArchiveBytes le: 0 size: 6);
      nextPutAll: (ArchiveBytes le: 0 size: 2); nextPutAll: (ArchiveBytes le: (mode bitShift: 16) size: 4); nextPutAll: (ArchiveBytes le: local size: 4);
      nextPutAll: name.
    count := count + 1.
    ^d
  ]
  "bytes were appended: offsets move"
  wrote: n [ offset := offset + n ]
  finish [
    | c e |
    c := central contents.
    offset > 16rFFFFFFFE ifTrue: [^ArchiveError new signal: 'archive too large for zip (no zip64)'].
    e := (ArchiveBytes le: 16r06054B50 size: 4) , (ArchiveBytes le: 0 size: 4) , (ArchiveBytes le: count size: 2) , (ArchiveBytes le: count size: 2)
      , (ArchiveBytes le: c size size: 4) , (ArchiveBytes le: offset size: 4) , (ArchiveBytes le: 0 size: 2).
    ^c , e
  ]
]

Object subclass: GzipWriter [
  GzipWriter class >> header [ ^(String withAll: ((#(31 139 8 0 0 0 0 0 0 3)) collect: [:b | Character value: b])) ]
  GzipWriter class >> trailerCrc: crc size: n [ ^(ArchiveBytes le: crc size: 4) , (ArchiveBytes le: (n bitAnd: 16rFFFFFFFF) size: 4) ]
  GzipWriter class >> gzip: aString [
    | d |
    d := Deflater new.
    ^self header , (d deflate: aString) , d finish , (self trailerCrc: (Crc32 of: aString) size: aString size)
  ]
]

"The format of an archive by its name: #tar #tgz #gz #zip, or nil"
Object subclass: ArchiveFormat [
  ArchiveFormat class >> ofName: aName [
    | n |
    n := aName asLowercase.
    ((n endsWith: '.tar.gz') or: [n endsWith: '.tgz']) ifTrue: [^#tgz].
    (n endsWith: '.tar') ifTrue: [^#tar].
    (n endsWith: '.gz') ifTrue: [^#gz].
    (n endsWith: '.zip') ifTrue: [^#zip].
    ^nil
  ]
  "the name without the archive's extension"
  ArchiveFormat class >> stemOf: aName [
    | n |
    n := aName asLowercase.
    #('.tar.gz' '.tgz' '.tar' '.gz' '.zip') do: [:x | ((n endsWith: x) and: [aName size > x size]) ifTrue: [^aName copyFrom: 1 to: aName size - x size]].
    ^aName
  ]
  "a name inside an archive made safe, or nil when hostile: relative, no . or .. segment, no NUL,
   no backslash, at most 4096 bytes and 64 segments; a trailing / is dropped"
  ArchiveFormat class >> safeName: aName [
    | n segs |
    n := aName.
    [n notEmpty and: [n last = $/]] whileTrue: [n := n copyFrom: 1 to: n size - 1].
    (n isEmpty or: [n size > 4096]) ifTrue: [^nil].
    (n first = $/ or: [(n includes: $\) or: [n anySatisfy: [:c | c value < 32]]]) ifTrue: [^nil].
    (n startsWith: './') ifTrue: [n := n copyFrom: 3 to: n size. n isEmpty ifTrue: [^nil]].
    segs := n splitOn: $/.
    segs size > 64 ifTrue: [^nil].
    (segs anySatisfy: [:s | s isEmpty or: [s = '.' or: [s = '..']]]) ifTrue: [^nil].
    ^n
  ]
  "a link target that stays inside the extraction folder from the link at entryName"
  ArchiveFormat class >> safeLink: target from: entryName [
    | depth |
    (target isNil or: [target isEmpty or: [target first = $/ or: [target size > 4096 or: [target anySatisfy: [:c | c value < 32]]]]]) ifTrue: [^false].
    depth := (entryName splitOn: $/) size - 1.
    (target splitOn: $/) do: [:s |
      s = '..' ifTrue: [depth := depth - 1] ifFalse: [(s isEmpty or: [s = '.']) ifFalse: [depth := depth + 1]].
      depth < 0 ifTrue: [^false]].
    ^true
  ]
]

"requires: Array Character Dictionary Error Integer Object OrderedCollection String WriteStream"
