"Vérificateur des méthodes (plan des vats légers, étape 1, point 1 ; st/22-verify.lisp) : une
 méthode forgée par règle (primVerifyIn: rend nil ou la raison du refus), gel d'une méthode vérifiée
 (bytecodes, littéraux), installation et exécution refusées, blocs (chaîne des contextes
 englobants), méthodes du noyau toutes gelées.
 Opcodes : 0 PUSH_SELF 1 PUSH_NIL 2 PUSH_TRUE 4 PUSH_LIT 5 PUSH_TEMP 6 PUSH_IVAR 7 PUSH_GLOBAL
 8 PUSH_OUTER 10 STORE_IVAR 13 POP 15 SEND 17 RETURN_TOP 18 RETURN_SELF 19 BLOCK_RETURN 20 JUMP
 21 JUMP_FALSE 23 PUSH_BLOCK 24 IRQ_RETURN 26 SEND_ARITH 27 RETURN_HOME 28 SEND_SPECIAL"
Eval [
  | bytes mk check m b blk n bad |
  bytes := [:arr | | x | x := ByteArray new: arr size. arr doWithIndex: [:v :i | x at: i put: v]. x].
  "méthode : bytecodes, littéraux, arguments, temporaires, pile, primitive"
  "{bytecodes. littéraux. arguments. temporaires. pile. primitive}"
  mk := [:spec | | x |
    x := CompiledMethod basicNew.
    x instVarAt: 1 put: (spec at: 3); instVarAt: 2 put: (spec at: 4); instVarAt: 3 put: (spec at: 5); instVarAt: 4 put: (spec at: 2);
      instVarAt: 5 put: (bytes value: (spec at: 1)); instVarAt: 6 put: #atk; instVarAt: 7 put: Object; instVarAt: 8 put: (spec at: 6).
    x].
  check := [:label :meth :cls | (label , ' : ' , ((meth primVerifyIn: cls) ifNil: ['accepté'])) displayNl].
  '--- règles' displayNl.
  check value: 'nil ^' value: (mk value: {#(1 17). #(). 0. 0. 4. 0}) value: Object.
  check value: 'opcode 99' value: (mk value: {#(99). #(). 0. 0. 4. 0}) value: Object.
  check value: 'IRQ_RETURN' value: (mk value: {#(24). #(). 0. 0. 4. 0}) value: Object.
  check value: 'instruction coupée' value: (mk value: {#(4). #(). 0. 0. 4. 0}) value: Object.
  check value: 'PUSH_LIT 3 (un littéral)' value: (mk value: {#(4 3 17). #(1). 0. 0. 4. 0}) value: Object.
  check value: 'PUSH_GLOBAL d''un entier' value: (mk value: {#(7 0 17). #(42). 0. 0. 4. 0}) value: Object.
  check value: 'PUSH_TEMP 5 (une case)' value: (mk value: {#(5 5 17). #(). 0. 1. 4. 0}) value: Object.
  check value: 'PUSH_IVAR 0 sur Object' value: (mk value: {#(6 0 17). #(). 0. 0. 4. 0}) value: Object.
  check value: 'STORE_IVAR dans un Context' value: (mk value: {#(1 10 0 18). #(). 0. 0. 4. 0}) value: Context.
  check value: 'STORE_IVAR côté classe' value: (mk value: {#(1 10 2 18). #(). 0. 0. 4. 0}) value: Object class.
  check value: 'PUSH_OUTER dans une méthode' value: (mk value: {#(8 1 0 17). #(). 0. 0. 4. 0}) value: Object.
  check value: 'SEND d''un entier' value: (mk value: {#(0 15 0 0 17). #(3). 0. 0. 4. 0}) value: Object.
  check value: 'SEND_ARITH opération 12' value: (mk value: {#(0 0 26 0 12 17). #(#+). 0. 0. 4. 0}) value: Object.
  check value: 'SEND à 3 arguments, pile de 1' value: (mk value: {#(0 15 0 3 17). #(#a:b:c:). 0. 0. 6. 0}) value: Object.
  check value: 'SEND_SPECIAL size' value: (mk value: {#(0 28 0 0 17). #(#size). 0. 0. 4. 0}) value: Object.
  check value: 'SEND_SPECIAL d''un entier' value: (mk value: {#(0 28 0 0 17). #(3). 0. 0. 4. 0}) value: Object.
  check value: 'SEND_SPECIAL à 2 arguments, pile de 1' value: (mk value: {#(0 28 0 2 17). #(#at:put:). 0. 0. 6. 0}) value: Object.
  check value: 'JUMP hors du code' value: (mk value: {#(20 200 0). #(). 0. 0. 4. 0}) value: Object.
  check value: 'JUMP au milieu d''une instruction' value: (mk value: {#(4 0 20 1 0 17). #(1). 0. 0. 4. 0}) value: Object.
  check value: 'BLOCK_RETURN dans une méthode' value: (mk value: {#(1 19). #(). 0. 0. 4. 0}) value: Object.
  check value: 'RETURN_TOP pile vide' value: (mk value: {#(17). #(). 0. 0. 4. 0}) value: Object.
  check value: 'pile plus haute que stackSize' value: (mk value: {#(1 1 1 17). #(). 0. 0. 4. 0}) value: Object.
  check value: 'profondeurs différentes' value: (mk value: {#(2 21 5 0 1 17). #(). 0. 0. 4. 0}) value: Object.
  check value: 'saut arrière, même profondeur' value: (mk value: {#(1 13 2 21 0 0 1 17). #(). 0. 0. 4. 0}) value: Object.
  check value: 'tombe au bout du code' value: (mk value: {#(1 13). #(). 0. 0. 4. 0}) value: Object.
  check value: 'getter rapide hors de l''objet' value: (mk value: {#(18). #(). 0. 0. 4. -7}) value: Object.
  check value: 'constante rapide true' value: (mk value: {#(2 17). #(). 0. 0. 4. -1000001}) value: Object.
  check value: 'constante rapide, littéral 0 sur 1' value: (mk value: {#(4 0 17). #(7). 0. 0. 4. -1000003}) value: Object.
  check value: 'constante rapide, littéral 1 sur 1' value: (mk value: {#(4 0 17). #(7). 0. 0. 4. -1000004}) value: Object.
  check value: 'bytecodes = un entier' value: ((mk value: {#(18). #(). 0. 0. 4. 0}) instVarAt: 5 put: 3; yourself) value: Object.
  check value: 'pas une méthode' value: (mk value: {#(18). #(). 0. 0. 4. nil}) value: Object.
  '--- blocs' displayNl.
  b := mk value: {#(8 1 0 19). #(). 0. 0. 4. 0}.
  b instVarAt: 6 put: nil.
  check value: 'bloc lisant la case 0 de sa méthode' value: (mk value: {#(23 0 17). {b}. 0. 1. 4. 0}) value: Object.
  b := mk value: {#(8 1 5 19). #(). 0. 0. 4. 0}.
  b instVarAt: 6 put: nil.
  check value: 'bloc lisant la case 5 de sa méthode' value: (mk value: {#(23 0 17). {b}. 0. 1. 4. 0}) value: Object.
  check value: 'PUSH_BLOCK d''un entier' value: (mk value: {#(23 0 17). #(3). 0. 1. 4. 0}) value: Object.
  b := mk value: {#(1 27 19). #(). 0. 0. 4. 0}.
  check value: 'RETURN_HOME suivi de BLOCK_RETURN dans un bloc' value: (mk value: {#(23 0 17). {b}. 0. 0. 4. 0}) value: Object.
  '--- gel' displayNl.
  m := mk value: {#(1 17). #(#x). 0. 0. 4. 0}.
  m isReadOnlyObject printNl.
  (m primVerifyIn: Object) printNl.
  {m isReadOnlyObject. (m instVarAt: 5) isReadOnlyObject. (m instVarAt: 4) isReadOnlyObject} printNl.
  ([m instVarAt: 1 put: 3] on: ModificationForbidden do: [:e | e messageText]) printNl.
  ([(m instVarAt: 5) at: 1 put: 2] on: ModificationForbidden do: [:e | e messageText]) printNl.
  ([(m instVarAt: 4) at: 1 put: #y] on: ModificationForbidden do: [:e | e messageText]) printNl.
  ([m becomeForward: Object new] on: Error do: [:e | e messageText]) printNl.
  m shallowCopy isReadOnlyObject printNl.
  '--- installation et exécution' displayNl.
  Object primInstall: m selector: #atkNil.
  3 atkNil printNl.
  ([Object primInstall: (mk value: {#(99). #(). 0. 0. 4. 0}) selector: #atkBad]
    on: InvalidMethod do: [:e | e messageText]) printNl.
  (3 respondsTo: #atkBad) printNl.
  Object removeSelector: #atkNil.
  "do-it compilé pour une classe à variables d'instance, exécuté avec un autre receveur"
  m := Compiler compile: '^key' for: (3 -> 4).
  (m valueWithReceiver: (5 -> 6)) printNl.
  ([m valueWithReceiver: 7] on: Error do: [:e | e messageText]) printNl.
  "bloc dont la méthode n'a pas été vérifiée (le champ method d'une closure ne s'écrit plus : refusé
   avant même l'activation)"
  blk := [:x | x].
  ([blk instVarAt: 2 put: (mk value: {#(5 0 17). #(). 1. 0. 4. 0}). blk value: 1] on: Error do: [:e | 'refusé']) printNl.
  "closure créée sans méthode (basicNew) : activation refusée"
  ([BlockClosure basicNew value] on: Error do: [:e | 'refusé']) printNl.
  ([Context basicNew printString] on: Error do: [:e | 'refusé']) printNl.
  "--- tout le noyau : chaque méthode installée est gelée (donc vérifiée)"
  n := 0. bad := OrderedCollection new.
  Smalltalk allClasses do: [:c |
    {c. c class} do: [:k |
      k selectors do: [:s | | cm |
        cm := k compiledMethodAt: s.
        n := n + 1.
        cm isReadOnlyObject ifFalse: [bad add: k name , '>>' , s]]]].
  (n > 5000) printNl.
  bad printNl
]
