"Vats, étape 1 : boucle d'événements par tours et promesses locales (envoi différé, rappels dans un
 nouveau tour, ordre, chaînage, messages à une promesse, promesse rompue, attente hors d'un tour
 seulement : E strict)"
Object subclass: VatProbe [
  | log |
  log [ ^log ifNil: [log := OrderedCollection new] ]
  note: x [ self log add: x. ^x ]
  add: a to: b [ ^a + b ]
  fail [ ^self error: 'échec voulu' ]
  me [ ^self ]
  waitInside: p [ ^p wait ]
]
Eval [
  | v o p q r log ps a b sem w slice |
  "ordre exact entre le processus principal et celui des tours : pas de tranches de temps"
  slice := Processor timeSlice: 0.
  v := Vat local.
  o := VatProbe new.
  "envoi différé : rien n'est fait avant le tour"
  p := o eventual note: 1.
  o log isEmpty printNl.
  (Promise isPromise: p) printNl.
  p wait printNl.
  o log asArray printNl.
  p printString printNl.
  "ordre : les messages d'une même référence dans l'ordre d'envoi, les rappels dans un nouveau tour"
  log := OrderedCollection new.
  1 to: 5 do: [:i | (o eventual note: i * 10) then: [:x | log add: x]].
  log add: #avant.
  v waitIdle.
  log asArray printNl.
  "chaînage : then: rend une promesse ; une valeur promesse est suivie"
  ((o eventual add: 3 to: 4) then: [:x | o eventual add: x to: 100]) wait printNl.
  "message à une promesse : remis à la valeur une fois résolue (le résultat aussi une promesse)"
  r := PromiseResolver new.
  q := r promise add: 1 to: 2.
  (Promise isPromise: q) printNl.
  q isPending printNl.
  r resolve: o.
  q wait printNl.
  ((o eventual me) add: 5 to: 6) wait printNl.
  "rompue : l'erreur du tour, catch:, wait signale BrokenPromise ; un message à une promesse rompue"
  p := o eventual fail.
  ([p wait] on: BrokenPromise do: [:e | e reason messageText]) printNl.
  p isBroken printNl.
  (p catch: [:e | 'rattrapé : ' , e messageText]) wait printNl.
  ([(p add: 1 to: 2) wait] on: BrokenPromise do: [:e | e reason messageText]) printNl.
  (p then: [:x | 'jamais']) isPending printNl.
  v waitIdle.
  "E strict : pas d'attente pendant un tour"
  p := (Promise fulfilled: 3) then: [:x | (Promise fulfilled: x) wait].
  ([p wait] on: BrokenPromise do: [:e | e reason class name , ' : ' , e reason messageText]) printNl.
  ([(o eventual waitInside: (Promise fulfilled: 1)) wait] on: BrokenPromise do: [:e | e reason class name]) printNl.
  v isInTurn printNl.
  "délai d'attente"
  ([PromiseResolver new promise waitMs: 20] on: PromiseTimeout do: [:e | e messageText]) printNl.
  "résolution unique, auto-résolution, promesses déjà résolues, Promise all:"
  r := PromiseResolver new.
  (r resolve: 1) printNl.
  (r resolve: 2) printNl.
  r promise wait printNl.
  r := PromiseResolver new.
  r resolve: r promise.
  ([r promise wait] on: BrokenPromise do: [:e | e reason messageText]) printNl.
  (Promise broken: 'raison') printString printNl.
  (Promise all: {o eventual add: 1 to: 1. 7. o eventual add: 2 to: 2}) wait printNl.
  ([(Promise all: {o eventual add: 1 to: 1. o eventual fail}) wait] on: BrokenPromise do: [:e | 'rompue']) printNl.
  (Promise all: #()) wait printNl.
  "whenResolved:, une promesse ne comprend que son protocole (le reste est transmis)"
  ((Promise fulfilled: 4) whenResolved: [:x | x value * 2]) wait printNl.
  p := Promise fulfilled: 'abc'.
  p size wait printNl.
  (p , 'def') wait printNl.
  p isNil printNl.
  (p = p) printNl.
  (p eventual == p) printNl.
  "plusieurs processus attendent la même promesse"
  r := PromiseResolver new.
  ps := OrderedCollection new.
  sem := Semaphore new.
  (1 to: 3) do: [:i | [ps add: r promise wait * i. sem signal] fork].
  Processor yield.
  r resolve: 10.
  3 timesRepeat: [sem wait].
  ps asArray asSortedCollection asArray printNl.
  "tours comptés"
  (v turnCount > 10) printNl.
  "dans un conteneur : son propre vat (refait après la copie)"
  w := VmWorld new.
  (w evaluate: '((3 eventual + 4) then: [:x | x * 10]) wait') printNl.
  (w evaluate: 'Vat local turnCount') printNl.
  w kill.
  w := VmWorld pooled.
  (w evaluate: '(#(3 1 2) eventual asSortedCollection) wait asArray') printNl.
  w kill.
  Processor timeSlice: slice
]
