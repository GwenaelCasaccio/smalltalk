"Compilateur en Smalltalk, étape 1 : jetons de StScanner sur des cas limites, #(genre texte valeur
 ligne début) ; attendus relevés quand le lexer du runtime servait d'oracle (retiré, épique #299,
 étape 7f : ils étaient identiques)"
Eval [
  | cases show |
  show := [:src | (StScanner tokensOf: src) do: [:t | Transcript showCr: t printString]].
  cases := {
    'x := 3 + 4'. 'foo: a bar: b [ ^a , b ]'. 'a:=b a: =b a :=b a:b'.
    '#(1 -1 $a #foo:bar: ''str'''' x'' true nil foo #(a) #[1 2] -16rFF)'.
    '-16rFF 16r-ff 2r101 36rZZ 99r1 3r 16r 16rG 16rFG 2r102 1e3'.
    '4611686018427387903 4611686018427387904 -4611686018427387904 -4611686018427387905'.
    '1234567890123456789012 -16r4000000000000000 16r-4000000000000001'.
    '"comment" ^ self ; . | || |> a:=b #+ #''q q'' ${ $  -'.
    'a-1 a -1 (1)-1 #x-1 x--1 3 - -2'.
    '#[1 2] {1. 2} ! ==> x <primitive: 1>'.
    '#foo:bar: #foo:= #a:b #+ #-> #'''' #'.
    '''unterminated'. '"unterminated comment'. 'x := $'. 'x := #'. 'x := #$'. 'é ç'.
    (String with: $a with: (Character value: 0) with: $b).
    'a', (String with: (Character value: 10)), 'b', (String with: (Character value: 13) with: (Character value: 10)), '''x', (String with: (Character value: 10)), 'y'' c'.
    '_foo foo_bar: _'. ''. '   '. '""'}.
  cases do: [:src | Transcript showCr: '--- ' , src printString. show value: src].
  "quelques jetons détaillés : #(genre texte valeur ligne début)"
  show value: 'a := #(1 -1) , ''it''''s'''.
  show value: '-16rFF x-1'.
  show value: '#foo:bar: #''q q'''.
  show value: 'x', (String with: (Character value: 10)), '"c', (String with: (Character value: 10)), '" $a'.
  show value: '16rG'.
  'fin' printNl
]
