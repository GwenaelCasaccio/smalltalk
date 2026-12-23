"Opérations atomiques : une instruction de la VM, jamais coupée par une interruption ; un handler
 et la boucle principale incrémentent le même compteur sans rien perdre"
SysModule subclass: VmAtomic [
  P := 0.
  Ticks := 0.
  Order := 0.
  VmAtomic class >> note: k value: v [
    Order := Order * 10 + k.
    ^v
  ]
  VmAtomic class >> try: q from: old to: new [
    ^(Memory at: q compareAndSwap: old with: new) = old ifTrue: [100] ifFalse: [200]
  ]
  VmAtomic class >> onTick: n [
    Memory at: P atomicAdd: 1.
    Ticks := Ticks + 1.
    ^0
  ]
  VmAtomic class >> main [
    <lisp: 'main!'>
    | max i |
    P := Memory heapBase.
    Memory at: P put: 5.
    Sys print: (Memory at: P compareAndSwap: 5 with: 9).
    Sys print: (Memory at: P).
    Sys print: (Memory at: P compareAndSwap: 5 with: 1).
    Sys print: (Memory at: P).
    Sys print: (Memory at: P atomicSwap: 7).
    Sys print: (Memory at: P atomicAdd: 10).
    Sys print: (Memory at: P atomicAdd: -20).
    Sys print: (Memory at: P).
    Memory at: P put: 12.
    Sys print: (Memory at: P atomicAnd: 10).
    Sys print: (Memory at: P).
    Sys print: (Memory at: P atomicOr: 3).
    Sys print: (Memory at: P).
    Sys print: (Memory at: P atomicXor: 9).
    Sys print: (Memory at: P).
    "valeur ignorée : compilée pour son effet"
    Memory at: P atomicAdd: 5.
    Memory at: P compareAndSwap: 7 with: 70.
    Sys print: (Memory at: P).
    "ordre d'évaluation des arguments"
    Memory at: (self note: 1 value: P) compareAndSwap: (self note: 2 value: 70) with: (self note: 3 value: 0).
    Sys print: Order.
    Sys print: (Memory at: P).
    Sys print: (self try: P from: 0 to: 4).
    Sys print: (self try: P from: 0 to: 4).
    "bornes"
    max := 9223372036854775807.
    Memory at: P + 8 put: max.
    Sys print: (Memory at: P + 8 compareAndSwap: max with: max negated - 1).
    Sys print: (Memory at: P + 8).
    "un handler de tranche et la boucle incrémentent le même compteur"
    Memory at: P put: 0.
    Sys handler: #onTick: at: 30.
    Sys quantum: 50.
    i := 0.
    [i < 5000] whileTrue: [Sys enableInterrupts. Sys disableInterrupts. Memory at: P atomicAdd: 1. i := i + 1].
    Sys quantum: 0.
    Sys print: Ticks > 10.
    Sys print: (Memory at: P) = (5000 + Ticks).
    ^0
  ]
]
