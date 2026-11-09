Eval [
  | a b h |
  "1. identityHash retourne un entier > 0 pour un objet"
  a := Object new.
  (a identityHash > 0) printNl.

  "2. identityHash est stable (même valeur à chaque appel)"
  (a identityHash = a identityHash) printNl.

  "3. deux objets distincts ont des hash différents"
  b := Object new.
  (a identityHash ~= b identityHash) printNl.

  "4. SmallInteger identityHash = sa valeur"
  42 identityHash printNl.

  "5. String identityHash > 0"
  h := 'hello' identityHash.
  (h > 0) printNl.

  "6. hash par défaut = identityHash"
  (a hash = a identityHash) printNl.

  "7. survie au GC"
  h := a identityHash.
  Smalltalk gc.
  (a identityHash = h) printNl.
]
