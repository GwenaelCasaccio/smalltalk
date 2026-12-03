"Méthodes rapides constantes (30-interp : quick-const) : ^nil ^true ^false ^littéral, arguments
 ignorés, exécutées sans contexte (champ primitive -1000000 - k : k = 0 nil, 1 true, 2 false,
 3 + j littéral j) ; les deux compilateurs les reconnaissent ; redéfinitions et recompilations."
Object subclass: K [
  n [ ^nil ] t [ ^true ] f [ ^false ] i [ ^42 ] s [ ^#sym ] str [ ^'abc' ] c [ ^$x ] fl [ ^1.5 ]
  big [ ^100000000000000000000 ] neg [ ^-7 ] arr [ ^#(1 2) ] max [ ^4611686018427387903 ]
  a: x b: y [ ^#deux ]
  other [ ^K ]
  K class >> kind [ ^#classe ]
]
K subclass: K2 [ t [ ^false ] ]
Object subclass: Hot2 [
  "assez d'entrées pour la compilation par le JIT des méthodes (seuil : 10000)"
  Hot2 class >> run: k [ | r | 1 to: 12000 do: [:i | r := {k n. k t. k f. k i. k str. k a: i b: i}]. ^r ]
]
Eval [ | k prim |
  prim := [:cls :sel | (cls compiledMethodAt: sel) instVarAt: 8].
  k := K new.
  {k n. k t. k f. k i. k s. k str. k c. k fl. k big. k neg. k arr. k max. k a: 1 b: 2. K kind} printNl.
  (k str == k str) printNl.
  "genres : nil, true, false, littéral 0 ; global (^K) : pas une constante"
  {prim value: K value: #n. prim value: K value: #t. prim value: K value: #f. prim value: K value: #i.
   prim value: K value: #a:b:. prim value: K value: #other} printNl.
  k other printNl.
  "sous-classe, recompilation (constante → autre → constante)"
  {K2 new t. K2 new f} printNl.
  K compile: 'i [ ^43 ]'. k i printNl.
  K compile: 'i [ ^self n ]'. k i printNl. (prim value: K value: #i) printNl.
  K compile: 'i [ ^false ]'. k i printNl.
  K2 compile: 'n [ ^#k2 ]'. {k n. K2 new n} printNl.
  K2 removeSelector: #n. K2 new n printNl.
  "noyau"
  {3 isNil. nil isNil. nil notNil. 3 notNil. 'x' isString. 3 isString} printNl.
  (prim value: Object value: #isNil) printNl.
  "code compilé"
  (Hot2 run: k) printNl.
  (Hot2 run: K2 new) printNl
]
