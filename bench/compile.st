"unités: 100 — compilation de méthodes par le compilateur du runtime (parser et générateur de bytecodes écrits en Lisp)"
Object subclass: BenchCompiled [ ]
Eval [ 1 to: 100 do: [:i | BenchCompiled compile: 'm', i printString, ' [ | a b | a := 1. b := a + 2 * 3. ^(1 to: b) inject: 0 into: [:x :y | x + y] ]'] ]
