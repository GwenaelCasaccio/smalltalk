"ReadStream : next:, upTo:, skipTo:, peekFor:, position ; readStream, streamContents:, WriteStream sur un Array ; instVarNamed:"
Object subclass: SpPoint [ | x y | x: ax y: ay [ x := ax. y := ay ] ]
Eval [
  | in out p |
  in := 'key=value;rest' readStream.
  {in upTo: $=. in upTo: $;. in upToEnd. in atEnd. in upTo: $x} printNl.
  in := ReadStream on: #(1 2 3 4 5).
  {in next: 2. in next: 0. in next: -1. in position. in next: 10. in next: 1} printNl.
  in reset.
  {in skipTo: 3. in next. in skipTo: 9. in atEnd} printNl.
  in position: 1.
  {in peekFor: 2. in peekFor: 9. in next. in position} printNl.
  in position: 99. in position printNl. in position: -3. in position printNl.
  ('abc' readStream upTo: $z) printNl.
  ((1 to: 5) readStream next: 3) printNl.
  (String streamContents: [:s | s nextPutAll: 'Total: '; print: 7]) printNl.
  (Array streamContents: [:s | s nextPut: 1; nextPutAll: #(2 3); nextPutAll: 'ab']) printNl.
  out := WriteStream on: (Array new: 0).
  1 to: 40 do: [:i | out nextPut: i].
  {out contents size. out contents class. out contents last} printNl.
  out := WriteStream on: String new.
  out nextPutAll: #(1 2) printString; nextPutAll: #sym.
  out contents printNl.
  p := SpPoint new x: 3 y: 4.
  {p instVarNamed: 'x'. p instVarNamed: #y. p instVarNamed: 'x' put: 9. p instVarNamed: 'x'} printNl.
  ([p instVarNamed: 'z'] on: NotFound do: [:e | e messageText]) printNl.
  ([3 instVarNamed: 'z'] on: NotFound do: [:e | #notFound]) printNl
]
Eval [ {(1 to: 5) copyFrom: 2 to: 3. (1 to: 3) , (7 to: 8). (1 to: 3) readStream upToEnd} printNl ]
