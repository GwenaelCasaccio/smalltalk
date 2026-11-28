"Longue session (plan de la mémoire Lisp, étape 0) : chaque travail est répété ; on mesure ce qu'un
 tour fait grossir la mémoire Lisp (malloc, jamais rendue) et le code de la VM (code ajouté : JIT
 des méthodes, unités Lisp), après un tour de mise en route. Lancer :
 ./target/release/st bench/realtime/session.st (compilateur Smalltalk, comme une session au bureau ;
 ne touche à aucun fichier). Smalltalk memoryReport donne les mêmes chiffres à tout moment."
Eval [
  | rounds mem d w b ed measure report total0 |
  rounds := 200.
  mem := [Smalltalk lispMemory].
  report := OrderedCollection new.
  measure := [:name :blk | | m0 m1 |
    blk value: 0.
    m0 := mem value.
    1 to: rounds do: [:i | blk value: i].
    m1 := mem value.
    report add: name -> {((m1 at: 1) - (m0 at: 1)) / rounds. ((m1 at: 3) - (m0 at: 3)) / rounds}].
  total0 := mem value.
  d := Desktop on: (Screen width: 120 height: 40).
  w := Workspace openIn: d.
  b := Browser openIn: d.
  ed := TextEditor openIn: d.
  d draw.
  measure value: 'Workspace : évaluation (texte différent)' value: [:i |
    w editor text: '| a | a := (1 to: ' , (i \\ 50 + 1) printString , ') inject: 0 into: [:x :y | x + y]. a printString'.
    w editor selectAll. w evaluate: [:r | ]].
  measure value: 'Browser : choisir une classe' value: [:i | b selectClass: (i odd ifTrue: [OrderedCollection] ifFalse: [Dictionary])].
  measure value: 'compile: (méthode redéfinie)' value: [:i | Object compile: 'zzSessionTmp ^' , i printString].
  measure value: 'compile: (méthode nouvelle)' value: [:i | Object compile: 'zzSessionTmp' , i printString , ' ^' , i printString].
  measure value: 'éditeur : frappe et dessin' value: [:i | ed view insert: 'ligne ' , i printString. ed view newline. d draw].
  measure value: 'dessin complet du bureau' value: [:i | d invalidate. d draw].
  measure value: 'conteneur créé, évalué, détruit' value: [:i | | c | c := VmWorld new. c evaluate: '3 + 4'. c kill].
  measure value: 'compilateur du runtime : Compiler evaluate:' value: [:i | | old |
    old := Compiler usesSmalltalk. Compiler useSmalltalk: false.
    [Compiler evaluate: '3 + ' , i printString] ensure: [Compiler useSmalltalk: old]].
  measure value: 'compilateur du runtime : compile:' value: [:i | | old |
    old := Compiler usesSmalltalk. Compiler useSmalltalk: false.
    [Object compile: 'zzSessionRt ^' , i printString] ensure: [Compiler useSmalltalk: old]].
  measure value: 'Lisp evaluate: (unité Lisp à chaud)' value: [:i | Lisp evaluate: '(define (zz-session x) (+ x ' , i printString , '))'].
  Transcript showCr: 'par tour (' , rounds printString , ' tours, après un tour de mise en route) :'.
  report do: [:a |
    Transcript showCr: '  ' , a key , ' : ' , (a value at: 1) rounded printString , ' octets Lisp, '
      , (a value at: 2) rounded printString , ' instructions de code'].
  Transcript showCr: 'en tout : ' , (((mem value at: 1) - (total0 at: 1)) // 1024) printString , ' Ko Lisp, '
    , ((mem value at: 3) - (total0 at: 3)) printString , ' instructions de code ; '
    , 'mémoire Lisp utilisée ' , ((mem value at: 1) // 1048576) printString , ' Mo, code '
    , (mem value at: 3) printString , ' instructions'
]
