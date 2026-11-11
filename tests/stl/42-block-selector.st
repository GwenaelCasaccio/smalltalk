"Closures qui portent un sélecteur (withSelector:) : elles répondent à ce message comme à value…"
Object subclass: Asker [
  ask: o [ ^o run ]
  ask: o with: x [ ^o + x ]
]
Eval [
  | run plus atPut b c r n big e store |
  "--- unaire, binaire, mots-clés"
  run := [42] withSelector: #run.
  run run printNl.
  run value printNl.
  run selector printNl.
  run printNl.
  n := 10.
  plus := [:x | n + x] withSelector: #+.
  (plus + 5) printNl.
  n := 20.
  (plus + 5) printNl.
  store := Dictionary new.
  atPut := [:k :v | store at: k put: v. v * 2] withSelector: #at:put:.
  (atPut at: #a put: 3) printNl.
  (store at: #a) printNl.
  "--- perform: et perform:withArguments:, polymorphisme"
  (run perform: #run) printNl.
  (atPut perform: #at:put: with: #b with: 4) printNl.
  (atPut perform: #at:put: withArguments: #(#c 5)) printNl.
  (Asker new ask: run) printNl.
  (Asker new ask: plus with: 1) printNl.
  "--- respondsTo:, la closure d'origine ne change pas"
  (run respondsTo: #run) printNl.
  (run respondsTo: #value) printNl.
  (run respondsTo: #other) printNl.
  b := [:x | x * 3].
  c := b withSelector: #triple:.
  (c triple: 7) printNl.
  b selector printNl.
  (b respondsTo: #triple:) printNl.
  ((c withSelector: nil) respondsTo: #triple:) printNl.
  "--- erreurs"
  r := [[1] withSelector: #foo:] on: Error do: [:ex | ex messageText].
  r printNl.
  r := [[:a | a] withSelector: #value:] on: Error do: [:ex | ex messageText].
  r printNl.
  r := [[:a | a] withSelector: 'x:'] on: Error do: [:ex | ex messageText].
  r printNl.
  "message inconnu : doesNotUnderstand comme avant"
  r := [run other] on: MessageNotUnderstood do: [:ex | ex messageText].
  r printNl.
  r := [c triple: 1 with: 2] on: MessageNotUnderstood do: [:ex | #dnu].
  r printNl.
  "--- après des collectes, beaucoup de closures"
  big := OrderedCollection new.
  1 to: 300 do: [:i | big add: ([:x | x + 1000] withSelector: #shift:)].
  Smalltalk gc.
  Smalltalk gc.
  e := 0.
  big do: [:blk | e := e + (blk shift: 1)].
  e printNl.
  (run run) printNl.
  "--- dans un autre processus, et dans un handler"
  r := nil.
  [r := run run + 1] fork.
  "attendre le processus (une tranche de temps peut retarder son exécution)"
  [r isNil] whileTrue: [Processor yield].
  r printNl.
  r := [1/0] on: ZeroDivide do: ([:ex | #zero] withSelector: #handle:).
  r printNl
]
