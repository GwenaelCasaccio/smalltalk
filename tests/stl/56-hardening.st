"Durcissements transverses : caractères de contrôle neutralisés au rendu de l'écran, imbrication
 bornée dans le parser et le générateur (plus de débordement de la pile commune), liens et code sûrs
 dans les exports"
Eval [
  | s c out esc t o html md deep r w link |
  esc := String with: (Character value: 27).
  "--- écran : ESC (OSC 52, titre), C1 et DEL n'arrivent pas au terminal"
  s := Screen width: 40 height: 2.
  c := Canvas on: s.
  c text: 'a' , esc , ']52;c;cGlyYXRl' , (String with: (Character value: 7)) , 'b' x: 0 y: 0 attr: 0.
  c text: 'x' , (String with: (Character value: 155)) , '2J' , (String with: (Character value: 127)) , 'y' x: 0 y: 1 attr: 0.
  out := s render.
  ((out indexOfSubstring: esc , ']') = 0) printNl.
  ((out indexOfSubstring: (String with: (Character value: 7))) = 0) printNl.
  ((out indexOfSubstring: (String with: (Character value: 127))) = 0) printNl.
  "U+FFFD (EF BF BD) à la place"
  ((out indexOfSubstring: (String with: (Character value: 239) with: (Character value: 191) with: (Character value: 189))) > 0) printNl.
  "les séquences de l'écran lui-même restent (ESC [ … H, SGR)"
  ((out indexOfSubstring: esc , '[') > 0) printNl.
  "--- imbrication : erreur de compilation au lieu d'arrêter la session"
  deep := [:open :close :n | (String new: n withAll: open) , '1' , (String new: n withAll: close)].
  ([Compiler evaluate: (deep value: $( value: $) value: 50)] on: Error do: [:e | e messageText]) printNl.
  ([Compiler evaluate: (deep value: $( value: $) value: 5000)] on: Error do: [:e | e messageText]) printNl.
  ([Compiler evaluate: (deep value: $[ value: $] value: 5000)] on: Error do: [:e | e messageText]) printNl.
  t := WriteStream on: String new. 5000 timesRepeat: [t nextPutAll: '#(']. t nextPut: $1. 5000 timesRepeat: [t nextPut: $)].
  ([Compiler evaluate: t contents] on: Error do: [:e | e messageText]) printNl.
  t := WriteStream on: String new. t nextPut: $1. 5000 timesRepeat: [t nextPutAll: ' + 1'].
  ([Compiler evaluate: t contents] on: Error do: [:e | e messageText]) printNl.
  t := WriteStream on: String new. t nextPut: $1. 500 timesRepeat: [t nextPutAll: ' + 1'].
  ([Compiler evaluate: t contents] on: Error do: [:e | e messageText]) printNl.
  "dans un conteneur et dans le bac à sable des plans : idem, l'hôte continue"
  w := World new: 16777216.
  ([w evaluate: (deep value: $( value: $) value: 5000)] on: WorldError do: [:e | e messageText]) printNl.
  OutlineSandbox totalMs: 2000.
  ([Outline fromString: (deep value: $( value: $) value: 5000)] on: OutlineError do: [:e | e messageText]) printNl.
  (3 + 4) printNl.
  "--- exports : liens"
  o := Outline title: 'liens' do: [:n1 |
    #('javascript:alert(1)' 'JaVaScRiPt:alert(2)' 'data:text/html,<b>x</b>' 'vbscript:x'
      'https://exemple.org/a?b=1' 'http://exemple.org' 'mailto:moi@exemple.org' 'notes.txt' 'dir/a:b.txt' '/abs/x.html')
      do: [:target | n1 link: 'L' to: target].
    n1 link: 'tab' to: 'java' , (String with: (Character value: 9)) , 'script:x'.
    n1 link: 'x](javascript:alert(3)) [y' to: 'notes.txt'.
    n1 code: 'a' , (String with: (Character value: 10)) , '```' , (String with: (Character value: 10)) , '<script>alert(4)</script>' language: #'sh"onload'].
  html := o exportAs: #html.
  ((html asLowercase indexOfSubstring: 'href="javascript') = 0 and: [(html asLowercase indexOfSubstring: 'href="java') = 0]) printNl.
  ((html indexOfSubstring: 'href="data:') = 0 and: [(html indexOfSubstring: 'href="vbscript') = 0]) printNl.
  ((html indexOfSubstring: '<script>') = 0) printNl.
  ((html indexOfSubstring: '"onload') = 0) printNl.
  (html splitLines select: [:l | (l indexOfSubstring: '<a href') > 0]) do: [:l | l displayNl].
  md := o exportAs: #markdown.
  (md splitLines reject: [:l | l isEmpty]) do: [:l | l displayNl].
  ((o exportAs: #org) splitLines select: [:l | (l indexOfSubstring: '[[') > 0]) do: [:l | l displayNl]
]
