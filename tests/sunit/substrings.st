"String>>substrings (50-string.st) : mots séparés par des blancs (espace, tabulation, LF, CR,
 comme Character>>isSeparator), lus sur les octets ; comparé à l'écriture caractère par caractère
 d'avant (référence ci-dessous), sur des textes choisis et des textes au hasard."
TestCase subclass: SubstringsTest [
  "référence : un caractère à la fois, par isSeparator"
  reference: aString [
    | r s |
    r := OrderedCollection new.
    s := WriteStream on: (String new: 8).
    aString do: [:c |
      c isSeparator
        ifTrue: [s isEmpty ifFalse: [r add: s contents. s reset]]
        ifFalse: [s nextPut: c]].
    s isEmpty ifFalse: [r add: s contents].
    ^r asArray
  ]
  check: aString [ (self expect: aString substrings asArray) to equal: (self reference: aString) ]
  testWords [
    (self expect: 'piece 12 abc' substrings asArray) to equal: #('piece' '12' 'abc').
    (self expect: ('a' , (String with: Character tab) , 'b' , (String with: Character cr) , 'c' , (String with: Character lf) , 'd') substrings asArray)
      to equal: #('a' 'b' 'c' 'd')
  ]
  testBlanksAtTheEndsAndRepeated [
    (self expect: '   a    b   ' substrings asArray) to equal: #('a' 'b').
    (self expect: 'seul' substrings asArray) to equal: #('seul')
  ]
  testEmptyAndBlankOnly [
    (self expect: '' substrings isEmpty) to equal: true.
    (self expect: '  	  ' substrings isEmpty) to equal: true
  ]
  "un saut de page (12) n'est pas un séparateur, comme pour Character>>isSeparator"
  testFormFeedIsNotASeparator [ self check: 'a' , (String with: (Character value: 12)) , 'b c' ]
  "octets UTF-8 au-delà de 127 : gardés dans les mots"
  testUtf8 [ self check: 'été à  ç' ]
  "mots rendus : des String, même pour un Symbol"
  testWordsAreStrings [
    #'a b' substrings do: [:w | (self expect: w class == String) to equal: true]
  ]
  "textes pseudo-aléatoires (générateur congruentiel, graine fixe)"
  testRandomTextsAgreeWithTheReference [
    | x s alphabet next |
    x := 42.
    next := [:n | x := x * 1103515245 + 12345 \\ 2147483648. x // 65536 \\ n + 1].
    alphabet := {$a. $b. $Z. $0. $ . $ . Character tab. Character cr. Character lf. Character value: 12. Character value: 233}.
    200 timesRepeat: [
      s := WriteStream on: String new.
      (next value: 40) timesRepeat: [s nextPut: (alphabet at: (next value: alphabet size))].
      self check: s contents]
  ]
]
