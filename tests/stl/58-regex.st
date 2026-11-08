Eval [
  | r |
  (Regex on: 'abc') matches: 'xxabcxx'.
  ((Regex on: 'abc') matches: 'xxabcxx') printNl.
  ((Regex on: 'abc') matches: 'xxabxcx') printNl.
  ((Regex on: 'a.c') search: 'zzabc') printNl.
  ((Regex on: 'a*b') search: 'caaab') printNl.
  ((Regex on: 'a+') search: 'bbb') printNl.
  ((Regex on: 'colou?r') allMatches: 'color colour colouur') printNl.
  ((Regex on: '^ab') matches: 'xab') printNl.
  ((Regex on: 'ab$') matches: 'xab') printNl.
  ((Regex on: '^$') matches: '') printNl.
  ((Regex on: '[0-9]+') search: 'ab 1234 c') printNl.
  ((Regex on: '[^a-c]') search: 'abcd') printNl.
  ((Regex on: '\d+\.\d+') allMatches: 'v1.25 and 3.5') printNl.
  ((Regex on: '\w+') allMatches: 'foo_1, bar') printNl.
  ((Regex on: 'a\s+b') matches: 'a  b') printNl.
  ((Regex on: '\Dx') search: '1x ax') printNl.
  ((Regex on: 'cat|dog') allMatches: 'hotdog catalog') printNl.
  ((Regex on: '^(a)') matches: 'a') printNl.
  ((Regex on: 'a\.b') matches: 'axb') printNl.
  ((Regex on: '[]x]+') search: ']x]') printNl.
  ((Regex on: '[a\-z]+') search: '-az') printNl.
  ((Regex on: 'HeLLo' ignoreCase: true) matches: 'say hello') printNl.
  ((Regex on: '[a-c]+' ignoreCase: true) search: 'xABCx') printNl.
  ((Regex on: 'a.*b') search: 'xaabab') printNl.
  ((Regex on: '.*') search: '') printNl.
  ((Regex on: 'abc') fullMatches: 'abc') printNl.
  ((Regex on: 'abc') fullMatches: 'abcd') printNl.
  ((Regex on: 'x*') allMatches: 'axxb') printNl.
  [Regex on: '*a'] on: RegexError do: [:e | e messageText displayNl].
  [Regex on: 'a[bc'] on: RegexError do: [:e | e messageText displayNl].
  [Regex on: 'a\'] on: RegexError do: [:e | e messageText displayNl].
  [Regex on: '[z-a]'] on: RegexError do: [:e | e messageText displayNl].
  (Regex on: 'a+b') printNl.
]
