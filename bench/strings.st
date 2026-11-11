"unités: 2000 — concaténation, printString, WriteStream, comparaison de chaînes"
Eval [ | ws s |
  ws := WriteStream on: (String new: 16).
  1 to: 1000 do: [:i | ws nextPutAll: i printString; nextPut: $ ].
  s := ''.
  1 to: 500 do: [:i | s := 'abc' , 'def'].
  1 to: 500 do: [:i | 'abcdef' < 'abcdeg'] ]
