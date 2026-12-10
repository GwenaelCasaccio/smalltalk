"Allers-retours (plan des primitives distantes, étape 0 : mesures de référence). Ce que coûterait une
 primitive exécutée ailleurs, par transport : appel direct d'une primitive d'autorité, codage Wire
 d'un appel et de sa réponse, deux processus de la VM (sémaphores), demande à une VM enfant, ligne
 renvoyée par un programme (tubes d'un Job), ligne renvoyée par une socket TCP locale.
 Lancer : ./target/release/st --compiler lisp bench/realtime/roundtrip.st
 (lance cat, écoute sur 127.0.0.1:47321 et sur la socket /tmp/roundtrip-bench.sock, retirée à la fin)."
Eval [
  | us nl call reply a b w job line srv cli |
  us := [:blk :k | | t0 | t0 := Delay clock. k timesRepeat: blk. (Delay clock - t0) * 1000 // k].
  nl := String with: (Character value: 10).
  Transcript showCr: '(en nanosecondes par aller-retour)'.
  Transcript showCr: 'primitive d''autorité directe (Smalltalk classGeneration) : ' ,
    (us value: [Smalltalk classGeneration] value: 100000) printString.
  call := {1. 42. #fsSys. 'Fs'. {3. '/home/user/projet/fichier.txt'. nil}}.
  reply := {2. 42. 0. 'contenu du fichier, quelques dizaines d''octets'}.
  Transcript showCr: 'Wire : appel codé puis décodé : ' ,
    (us value: [Wire decode: (Wire encode: call)] value: 20000) printString ,
    ', réponse : ' , (us value: [Wire decode: (Wire encode: reply)] value: 20000) printString ,
    ' (appel : ' , (Wire encode: call) size printString , ' octets)'.
  a := Semaphore new. b := Semaphore new.
  [[true] whileTrue: [a wait. b signal]] fork.
  Transcript showCr: 'deux processus de la VM, sémaphores : ' , (us value: [a signal. b wait] value: 10000) printString.
  w := VmWorld new.
  w evaluate: 'Smalltalk at: #Zz put: 1'.
  Transcript showCr: 'VM enfant, at: (demande, copie, réponse) : ' , (us value: [w at: 'Zz'] value: 500) printString.
  Transcript showCr: 'VM enfant, evaluate: ''1'' (avec compilation) : ' ,
    (us value: [w evaluate: '1'] value: 200) printString.
  w kill.
  job := Job open: #('cat').
  Transcript showCr: 'tubes d''un Job (cat), une ligne : ' ,
    (us value: [job write: 'ligne de test' , nl. line := job nextLine] value: 500) printString.
  job closeInput. job wait.
  srv := ServerSocket listenOn: 47321 host: '127.0.0.1' options: ''.
  [| c l | c := srv accept. [(l := c nextLine) notNil] whileTrue: [c send: l , nl]. c close] fork.
  cli := Socket connectTo: '127.0.0.1' port: 47321.
  cli waitConnected.
  Transcript showCr: 'socket TCP locale, une ligne : ' ,
    (us value: [cli send: 'ligne de test' , nl. line := cli nextLine] value: 500) printString.
  cli close. srv close.
  srv := ServerSocket listenOnUnix: '/tmp/roundtrip-bench.sock'.
  [| c l | c := srv accept. [(l := c nextLine) notNil] whileTrue: [c send: l , nl]. c close] fork.
  cli := Socket connectToUnix: '/tmp/roundtrip-bench.sock'.
  cli waitConnected.
  Transcript showCr: 'socket Unix, une ligne : ' ,
    (us value: [cli send: 'ligne de test' , nl. line := cli nextLine] value: 500) printString.
  cli close. srv close
]
