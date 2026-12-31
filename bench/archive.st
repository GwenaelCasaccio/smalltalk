"unités: 32768 — bytes of text through Deflater, Inflater and Crc32 (86-archives.st: a round trip in Smalltalk, as an archive job does)"
Eval [ | w data z r |
  w := WriteStream on: String new.
  [w size < 32768] whileTrue: [w nextPutAll: 'The quick brown fox jumps over the lazy dog, then naps; '; print: w size; nl].
  data := w contents copyFrom: 1 to: 32768.
  z := Deflater deflate: data.
  r := Inflater inflate: z maxOutput: data size.
  (r = data and: [(Crc32 of: r) = (Crc32 of: data)]) ifFalse: [self error: 'archive bench: round trip failed'] ]
