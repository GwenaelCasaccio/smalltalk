"The network card's driver in Smalltalk against a card simulated in Smalltalk (#624,
 SimulatedE1000): set-up (address, rings, receiver and transmitter on), frames received in order
 across the ring's end and given to the packet file, frames sent from it, a full ring, and
 frames waiting for descriptors (in the packet file), descriptors a hostile card may write (lengths outside the buffer, errors, a frame without its
 end) dropped without reading outside the buffers; then the card stopped."
Eval [
  | sim pf d frame got ok n |
  sim := SimulatedE1000 new.
  pf := SimulatedPacketFile new.
  d := E1000Driver objects: (sim objects: pf).
  d setUp.
  Transcript showCr: 'address: ' , (d mac collect: [:b | b printString: 16]) printString.
  Transcript showCr: 'up: ' , (pf mac = d mac) printString , ', receiving ' , (((sim reg: 16r100) bitAnd: 2) = 2) printString , ', sending ' , (((sim reg: 16r400) bitAnd: 2) = 2) printString.
  frame := [:i | (String new: 60 withAll: (Character value: i \\ 256))].
  "100 frames, 10 at a time: the ring of 32 goes round three times"
  ok := true.
  1 to: 10 do: [:k |
    1 to: 10 do: [:i | ok := ok & (sim receive: (frame value: k * 10 + i))].
    d poll].
  got := pf delivered.
  Transcript showCr: 'received: ' , got size printString , ' accepted ' , ok printString , ' in order ' , ((1 to: 100) allSatisfy: [:i | (got at: i) = (frame value: i + 10)]) printString.
  "a full ring: 31 descriptors free (the one at the tail is the card's)"
  n := 0. [sim receive: (frame value: 1)] whileTrue: [n := n + 1].
  Transcript showCr: 'free descriptors: ' , n printString.
  d poll.
  Transcript showCr: 'after a pass: ' , (sim receive: (frame value: 2)) printString , ', delivered ' , (pf delivered size - 100) printString.
  d poll.
  "hostile descriptors"
  pf clear.
  sim hostileLength: 65535 status: 3 errors: 0.
  sim hostileLength: 2049 status: 3 errors: 0.
  sim hostileLength: 13 status: 3 errors: 0.
  sim hostileLength: 0 status: 3 errors: 0.
  sim hostileLength: 60 status: 3 errors: 16r80.
  sim hostileLength: 60 status: 1 errors: 0.
  sim hostileLength: 2048 status: 3 errors: 0.
  d poll.
  Transcript showCr: 'hostile: ' , pf delivered size printString , ' delivered (' , (pf delivered collect: [:f | f size]) asArray printString , '), ' , d dropped printString , ' dropped'.
  "frames sent: in order, across the ring's end"
  1 to: 40 do: [:i | pf send: (frame value: i)].
  d poll.
  1 to: 40 do: [:i | pf send: (frame value: i + 40)].
  d poll.
  Transcript showCr: 'one pass: ' , sim wire size printString , ' sent, ' , pf count printString , ' waiting'.
  d poll.
  Transcript showCr: 'sent: ' , sim wire size printString , ' in order ' , ((1 to: 80) allSatisfy: [:i | (sim wire at: i) = (frame value: i)]) printString , ', counted ' , d sent printString , ', waiting ' , pf count printString.
  "a card that does not finish: 31 descriptors in flight at most, the other frames wait"
  sim longAt: 16r400 put: 0.
  1 to: 120 do: [:i | pf send: (frame value: i)].
  d poll.
  Transcript showCr: 'stuck card: ' , (d sent - 80) printString , ' given, ' , pf count printString , ' waiting, ' , (d dropped - 6) printString , ' dropped'.
  d stop.
  Transcript showCr: 'stopped: receiving ' , (((sim reg: 16r100) bitAnd: 2) = 2) printString , ', a frame taken ' , (sim receive: (frame value: 3)) printString
]
