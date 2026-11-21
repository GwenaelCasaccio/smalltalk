"Conteneurs selon leur placement (plan des conteneurs unifiés, étape 0 = référence) : green (dans
 le fil du parent), natif (un fil système), groupe de fils. Lancer :
 ./target/release/st --compiler lisp bench/realtime/placements.st (ne touche à aucun fichier)."
Eval [
  | ms report one pair |
  ms := [:blk :k | | t0 | t0 := Delay clock. k timesRepeat: blk. (Delay clock - t0) // k].
  report := [:label :us | Transcript showCr: label , ' : ' , us printString , ' µs'].
  one := [:opts | | w t r |
    t := Delay clock. w := VmWorld spawn: opts. r := Delay clock - t.
    w evaluate: 'nil'.
    report value: '[' , opts , '] création' value: r.
    report value: '[' , opts , '] evaluate: ''1''' value: (ms value: [w evaluate: '1'] value: 200).
    report value: '[' , opts , '] root ping (vats, aller-retour)' value: (ms value: [w root ping wait] value: 200).
    t := Delay clock.
    w evaluate: '| s | s := 0. 1 to: 300000 do: [:i | s := s + i]. s'.
    report value: '[' , opts , '] calcul de 300 000 tours' value: Delay clock - t.
    w kill].
  #('' 'native' 'pool') do: [:o | one value: o].
  "parts : deux conteneurs qui tournent 300 ms (temps réel), priorités 9 et 5 ; instructions de la VM"
  pair := [:opts | | a b q ra rb |
    a := VmWorld spawn: opts , ' priority=9'. b := VmWorld spawn: opts.
    a evaluate: 'nil'. b evaluate: 'nil'.
    q := '| i0 | i0 := Fs primSys: 74 a: '''' b: ''''. [Delay millisecondClock < ' , (Delay millisecondClock + 300) printString ,
      '] whileTrue: []. (Fs primSys: 74 a: '''' b: '''') - i0'.
    ra := a evaluateLater: q. rb := b evaluateLater: q.
    Transcript showCr: '[' , opts , '] 9/5 : ' , ra value printString , ' / ' , rb value printString , ' instructions'.
    a kill. b kill].
  #('' 'native' 'pool') do: [:o | pair value: o]
]
