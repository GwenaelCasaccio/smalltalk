"Démarrage à chaud et outil « Optimiseur » (épique #69, #68 ; st/kernel/85-optimizer.st,
 99-optimizertool.st) : une méthode optimisée est notée avec ses profils avant l'écriture d'une image
 préservée, puis réoptimisée d'après eux dans le monde importé (sa traduction et son profil n'y sont
 plus) ; événements de l'optimiseur (versions, gardes, portées inlinées, refus, version défaite et sa
 cause), texte de l'outil, marque « (optimisée) » du Browser, outil ouvert dans un bureau de test."
"(abaissement par l'IR ouvert : la version gardée par l'image porte son IR, étape 5 de l'épique #437)"
Eval [ Optimizer profileSends. Optimizer lowersThroughIr: true ]
Object subclass: OwPoint [
  | x y |
  x [ ^x ] y [ ^y ]
  setX: ax y: ay [ x := ax. y := ay ]
  dot: p [ ^(x * p x) + (y * p y) ]
]
Object subclass: OwBench [
  loop: p n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (p dot: p) + p x]. ^s ]
  plain [ ^3 + 4 ]
]
Eval [
  | m p b n opt t v |
  Processor timeSlice: 0.
  p := OwPoint new setX: 3 y: 4.
  b := OwBench new.
  m := OwBench >> #loop:n:.
  n := 0.
  [m sendProfile isNil and: [n < 30000]] whileTrue: [b loop: p n: 3. n := n + 1].
  5 timesRepeat: [b loop: p n: 3].
  opt := Optimizer optimize: m.
  (opt notNil) printNl.
  (b loop: p n: 10) printNl.
  "événements : la version, ses gardes et ses portées inlinées ; un refus et sa raison"
  (Optimizer optimize: OwBench >> #plain) printNl.
  v := Optimizer events last.
  v kind printNl.
  v detail printNl.
  v := Optimizer events detect: [:e | e method == m].
  v kind printNl.
  (v detail collect: [:g | g at: 2]) printNl.
  v isLive printNl.
  t := OptimizerView text.
  ((t indexOfSubstring: 'OwBench>>loop:n:') > 0) printNl.
  ((t indexOfSubstring: 'inlinée au pc') > 0) printNl.
  ((t indexOfSubstring: 'garde au pc') > 0) printNl.
  ((t indexOfSubstring: 'refusée OwBench>>plain') > 0) printNl.
  ((t indexOfSubstring: 'Raisons (décisions') > 0) printNl.
  "marque du Browser (sur sa liste des sélecteurs)"
  [| scr dk br |
   ToolJob grace: 100000.
   scr := Screen width: 160 height: 40.
   dk := Desktop on: scr.
   br := Browser openIn: dk.
   br selectClass: OwBench.
   (br selectorLabel: #loop:n:) printNl.
   (br selectorLabel: #plain) printNl] value.
  "notée pour l'image avec ses profils (la sienne et celle de OwPoint>>dot:, inlinée)"
  Optimizer rememberForImage printNl.
  (Optimizer remembered includes: m) printNl.
  Fs mkdir: '/ow'.
  Smalltalk gcAtOnce.
  ImageWriter snapshot writeTo: '/ow/a.stimage'.
  ImageLoader install: '/ow/a.stimage' thenEvaluate: '
    | m2 |
    m2 := OwBench >> #loop:n:.
    Transcript showCr: ''imported, linked: '' , m2 optimizedVersion notNil printString.
    Transcript showCr: ''remembered: '' , (Optimizer remembered includes: m2) printString.
    Transcript showCr: ''reoptimized: '' , Optimizer reoptimizeRemembered printString.
    Transcript showCr: ''linked: '' , m2 optimizedVersion notNil printString , '' '' , (OwBench new loop: (OwPoint new setX: 3 y: 4) n: 10) printString.
    "(#image : la version gardée par l''image porte son IR, liée sans réoptimiser ; épique #437, étape 5)"
    Transcript showCr: ''warm event: '' , (Optimizer events last kind) printString.
    "redéfinie : la version est défaite, avec sa cause"
    OwBench compile: ''loop: p n: n [ ^0 ]''.
    Transcript showCr: ''undone: '' , (Optimizer events detect: [:e | e kind == #image]) undoneCause.
    "l''outil dans un bureau de test"
    [| scr d tool |
     scr := Screen width: 100 height: 30.
     d := Desktop on: scr.
     ToolJob grace: 100000.
     tool := OptimizerTool openIn: d.
     Transcript showCr: ''tool: '' , tool window title , '' '' , ((tool text text indexOfSubstring: ''Versions défaites'') > 0) printString] value.
    true'
]
