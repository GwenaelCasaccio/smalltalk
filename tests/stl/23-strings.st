Eval [
  | s ws rs |
  ('abc' , 'def') printNl.
  'hello' size printNl.
  ('hello' at: 1) printNl.
  'hello' asUppercase printNl.
  'hello' reverse printNl.
  ('abc' = 'abc') printNl.
  ('abc' = 'abd') printNl.
  ('abc' < 'abd') printNl.
  ('abc' = #abc) printNl.
  (#abc == #abc) printNl.
  'abc' asSymbol printNl.
  #abc asString printNl.
  'hello world foo' substrings printNl.
  '1234' asInteger printNl.
  (String new: 2) size printNl.
  ('hello' copyFrom: 2 to: 4) printNl.
  ('hello' indexOf: $l) printNl.
  ('hello' includes: $z) printNl.
  ws := WriteStream on: String new.
  ws nextPutAll: 'x='; print: 42; nextPut: $!; space; print: 'q'; tab.
  ws contents size printNl.
  ws contents displayNl.
  rs := ReadStream on: #(1 2 3).
  [rs atEnd] whileFalse: [rs next printNl].
  -42 printString printNl.
  (255 printString: 16) printNl.
  Transcript show: 'a'; show: 'b'; cr.
  Transcript display: 'x'; print: 'x'; nl; tab; show: 'y'; cr.
  1000000000 printNl.
  (3 max: 9) printNl.
  (17 \\ 5) printNl.
  (-17 \\ 5) printNl.
  (-17 // 5) printNl.
  (12 gcd: 18) printNl.
  (2 raisedTo: 20) printNl.
  7 isPrime printNl.
  (3 between: 1 and: 5) printNl.
  3 class printNl.
  3 class class printNl.
  3 class class class printNl.
  Object superclass printNl.
  SmallInteger superclass printNl.
  (3 isKindOf: Number) printNl.
  (3 respondsTo: #printNl) printNl.
  (3 respondsTo: #foo) printNl.
  (Smalltalk at: #Foo put: 12) printNl.
  (Smalltalk at: #Foo) printNl.
  [:a :b | a + b] numArgs printNl.
  ([:a :b | a + b] value: 1 value: 2) printNl
]
