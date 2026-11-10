"Découpage en lignes et recherche de sous-chaîne (primitive)"
Eval [
  | nl |
  nl := String with: (Character value: 10).
  '' splitLines asArray printNl.
  'a' splitLines asArray printNl.
  ('a', nl) splitLines asArray printNl.
  ('a', nl, nl) splitLines asArray printNl.
  (nl, 'b') splitLines asArray printNl.
  '' linesWithFinal asArray printNl.
  ('a', nl) linesWithFinal asArray printNl.
  ('abcabc' indexOfSubstring: 'ca') printNl.
  ('abcabc' indexOfSubstring: 'bc' startingAt: 3) printNl.
  ('abcabc' indexOfSubstring: 'x') printNl.
  ('abc' indexOfSubstring: '') printNl.
  ('ab' indexOfSubstring: 'abc') printNl.
  ('héllo' indexOfSubstring: 'llo') printNl.
  (TextView new text: 'x', nl, 'y', nl; lineCount) printNl
]
