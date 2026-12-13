"JIT adaptatif, étape 9 : chaque primitive d'accélération dont le repli fait le même calcul, comparée
 à son repli (copie de la méthode sans la primitive, zzfb…, compilée en mémoire) chauffé, puis
 optimisé (Optimizer optimize:) : instructions de la VM et microsecondes par appel (appel par
 perform:withArguments: compris, ≈ 2 500 instructions). Lancer : ./target/release/st --st-jit 1
 bench/realtime/fallbacks.st (temps réel ; n'écrit aucun fichier). Résultats et décision :
 docs/journal/jit.md (étape 9)."
Object subclass: FallbackBench [
  FallbackBench class >> count [ ^Lisp evaluate: '(instr-count)' ]
  FallbackBench class >> per: aBlock n: n [ | t0 base us |
    aBlock value.
    t0 := self count. n timesRepeat: [nil]. base := self count - t0.
    us := Delay clock. t0 := self count. n timesRepeat: aBlock.
    ^(self count - t0 - base) // n -> (Delay clock - us // n) ]
  "copie de cls>>sel sans sa primitive, sous zzfb<Sel>"
  FallbackBench class >> fallbackOf: cls sel: sel [ | src new i j |
    src := (cls >> sel) sourceString.
    i := src indexOfSubstring: '<primitive: #'. j := i.
    [(src at: j) = $>] whileFalse: [j := j + 1].
    src := (src copyFrom: 1 to: i - 1) , (src copyFrom: j + 1 to: src size).
    new := 'zzfb' , (String with: src first asUppercase) , (src copyFrom: 2 to: src size).
    cls compile: new.
    ^('zzfb' , (String with: sel first asUppercase) , (sel copyFrom: 2 to: sel size)) asSymbol ]
  FallbackBench class >> case: label class: k sel: sel rcv: r args: args n: n [ | fb m a b c opt cls |
    ^[self run: label class: k sel: sel rcv: r args: args n: n] on: Error do: [:e | Transcript showCr: label , ' ERREUR ' , e messageText] ]
  FallbackBench class >> run: label class: k sel: sel rcv: r args: args n: n [ | fb m a b c opt cls |
    cls := k whichClassIncludesSelector: sel.
    fb := self fallbackOf: cls sel: sel.
    ((r perform: sel withArguments: args) = (r perform: fb withArguments: args)) ifFalse: [Transcript showCr: label , ' : RÉSULTATS DIFFÉRENTS'].
    a := self per: [r perform: sel withArguments: args] n: n.
    m := cls >> fb.
    1 to: 3000 do: [:i | r perform: fb withArguments: args].
    b := self per: [r perform: fb withArguments: args] n: n.
    Optimizer forget: m.
    opt := Optimizer optimize: m.
    c := self per: [r perform: fb withArguments: args] n: n.
    Transcript showCr: label , ' : primitive ' , a key printString , ' (' , a value printString , ' µs), repli ' , b key printString , ' (' , b value printString , ' µs), optimisé ' , c key printString , ' (' , c value printString , ' µs)' , (opt isNil ifTrue: [', refusé par l''optimiseur'] ifFalse: ['']) ]
]
Eval [ | s nl tbl hex big |
  s := 'abcdefghij' , (String new: 180 withAll: $x) , 'klmnopqrst'.
  nl := String new: 200 withAll: $a. 1 to: 200 by: 20 do: [:i | nl at: i put: (Character value: 10)].
  tbl := ByteArray new: 256 withAll: 1.
  hex := '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'.
  big := 100 factorial.
  FallbackBench case: 'commonSuffix (200)' class: String sel: #primCommonSuffix: rcv: s args: {'zz' , (s copyFrom: 3 to: s size)} n: 200.
  FallbackBench case: 'commonPrefix (200)' class: String sel: #primCommonPrefix: rcv: s args: {(s copyFrom: 1 to: s size - 2) , 'zz'} n: 200.
  FallbackBench case: 'count nl (200)' class: String sel: #primCount:from:to: rcv: nl args: {10. 1. 200} n: 200.
  FallbackBench case: 'span (200)' class: String sel: #primSpan:mask:from:to: rcv: s args: {tbl. 1. 1. 200} n: 200.
  FallbackBench case: 'symbolFrom:to: (8)' class: String sel: #primSymbolFrom:to: rcv: s args: {1. 8} n: 200.
  FallbackBench case: 'indexOfSubstringIgnoringCase (200)' class: String sel: #indexOfSubstringIgnoringCase: rcv: s args: {'KLMN'} n: 200.
  FallbackBench case: 'hexToBytes (64)' class: String sel: #hexToBytes rcv: hex args: #() n: 200.
  FallbackBench case: 'printString: 12345' class: SmallInteger sel: #printString: rcv: 12345 args: {10} n: 200.
  FallbackBench case: 'printString: 2**62' class: LargePositiveInteger sel: #printString: rcv: (2 raisedTo: 62) args: {10} n: 200.
  FallbackBench case: 'printString: 100!' class: LargePositiveInteger sel: #printString: rcv: big args: {10} n: 50.
  FallbackBench case: 'readFrom:radix: (9 ch)' class: Integer class sel: #readFrom:radix: rcv: Integer args: {'123456789'. 10} n: 200.
  FallbackBench case: 'readFrom:radix: (158 ch)' class: Integer class sel: #readFrom:radix: rcv: Integer args: {big printString. 10} n: 20.
  FallbackBench case: 'allStringsMax (20)' class: Array sel: #primAllStringsMax: rcv: ((1 to: 20) collect: [:i | i printString]) args: {8} n: 200.
  FallbackBench case: 'replaceFrom (100)' class: Array sel: #primReplaceFrom:to:with:startingAt: rcv: (Array new: 100) args: {1. 100. (1 to: 100) asArray. 1} n: 200.
  FallbackBench case: 'digitDivide 100!/30!' class: LargePositiveInteger sel: #primDigitDivide:negative: rcv: big args: {30 factorial. false} n: 50.
  FallbackBench case: 'digitMultiply 100!*30!' class: LargePositiveInteger sel: #primDigitMultiply:negative: rcv: big args: {30 factorial. false} n: 50 ]
