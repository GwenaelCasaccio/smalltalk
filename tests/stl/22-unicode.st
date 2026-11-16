"UTF-8 : points de code des String, caractères au-delà d'ASCII, casse simple, regex"
Object subclass: UniLit [
  euro [ ^$€ ]
  both [ ^{$é. $€. $漢. $a} ]
]

Eval [
  | s w r |
  s := 'été € 漢字 a'.
  s size printNl.
  s utf8Size printNl.
  s codePoints printNl.
  (s utf8At: 1) printNl.
  (s utf8At: 5) printNl.
  (s utf8At: 8) printNl.
  (s utf8CopyFrom: 5 to: 8) printNl.
  [s utf8At: 20] on: Error do: [:e | 'hors bornes' printNl].
  s characters printNl.
  w := WriteStream on: String new.
  s charactersDo: [:c | w nextPutCharacter: c; nextPut: $.].
  w contents printNl.
  s reverse printNl.
  s reverse reverse = s.
  (s reverse reverse = s) printNl.

  "casse simple (même longueur en octets)"
  s asUppercase printNl.
  'ÀÉÎÕÜ Ÿ ΑΒΓ ΆΈΌΏ АБВ ЁЖ ĀĹŽ İ' asLowercase printNl.
  'àéîõü ÿ αβγ ς άέόώ абв ёж āĺž ß ı ſ' asUppercase printNl.
  ('àéîõü ÿ' asUppercase size = 'àéîõü ÿ' size) printNl.
  #'été' asUppercase printNl.

  "caractères"
  ($é = (Character value: 233)) printNl.
  ($€ = (Character value: 8364)) printNl.
  ($€ = $e) printNl.
  ($€ == $€) printNl.
  $€ value printNl.
  $€ printString printNl.
  $€ displayString printNl.
  $€ asUtf8String size printNl.
  UniLit new euro printNl.
  UniLit new both printNl.
  (UniLit new both collect: [:c | c value]) printNl.
  {$é isLetter. $é isUnicodeLetter. $É isUnicodeUppercase. $é isUnicodeLowercase. $ß isUnicodeLowercase. $ß isUnicodeUppercase} printNl.
  {$é asUnicodeUppercase. $Ω asUnicodeLowercase. $ж asUnicodeUppercase. $a asUnicodeUppercase. $1 asUnicodeUppercase} printNl.
  {$1 isUnicodeLetter. $漢 isUnicodeLetter. $€ isUnicodeLetter. $α isUnicodeLetter. $× isUnicodeLetter} printNl.
  ($a isAscii & $é isAscii not) printNl.

  "construction"
  (String fromCodePoints: #(104 233 8364 128512)) printNl.
  (String fromCodePoints: #(104 233 8364 128512)) size printNl.
  (String fromCharacters: {$a. $é. $€}) printNl.
  [String fromCodePoints: #(55296)] on: Error do: [:e | 'demi-codet refusé' printNl].
  [String fromCodePoints: #(1114112)] on: Error do: [:e | 'hors Unicode refusé' printNl].

  "validité"
  {'abc' isAscii. 'é' isAscii. 'é' isValidUtf8. (String with: (Character value: 233)) isValidUtf8} printNl.
  (String with: (Character value: 233)) utf8Size printNl.
  (String with: (Character value: 233) with: $a) codePoints printNl.
  ('a' , (String with: (Character value: 226) with: (Character value: 130)) , 'b') codePoints printNl.
  (String with: (Character value: 192) with: (Character value: 128)) codePoints printNl.

  "recherche sans casse"
  ('Été' indexOfSubstringIgnoringCase: 'ÉTÉ') printNl.
  ('xx DéJÀ vu' indexOfSubstringIgnoringCase: 'déjà') printNl.
  ('ΑΒΓ' indexOfSubstringIgnoringCase: 'βγ') printNl.
  ('abc' indexOfSubstringIgnoringCase: 'é') printNl.
  ('Hello' indexOfSubstringIgnoringCase: 'LLO') printNl.

  "regex : un élément = un caractère"
  ((Regex on: 'é+') search: 'caféééé!') printNl.
  ((Regex on: '^.$') fullMatches: '€') printNl.
  ((Regex on: '^...$') fullMatches: '漢字a') printNl.
  ((Regex on: '[à-ü]+') search: 'Voilà über') printNl.
  ((Regex on: '[^a-z]') search: 'abcé') printNl.
  ((Regex on: 'ÉTÉ' ignoreCase: true) matches: 'un été') printNl.
  ((Regex on: 'x.y') allMatches: 'x€y xay x漢y') printNl.
  r := (Regex on: 'b') search: 'ébé'.
  r printNl.
  ('ébé' copyFrom: (r at: 1) to: (r at: 2) - 1) printNl.
  ((Regex on: 'a?é') search: 'zzé') printNl
]
