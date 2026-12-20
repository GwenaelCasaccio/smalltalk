"Croquet, étape 9 : session chiffrée — 'salle#secret' : le réflecteur et un client qui écoute la
 salle ne voient que des octets opaques ; deux participants qui ont le secret s'entendent (arrivée
 par instantané chiffré) ; un intrus avec un autre secret n'obtient pas l'instantané et ses
 entrées ne sont pour les autres que des tops"
Eval [
  | waitFor r spy seen s1 s2 s3 results plain got has |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  "les résultats publiés, gardés (outputs rend chaque publication une seule fois)"
  got := IdentityDictionary new.
  results := [:s | (got at: s ifAbsentPut: [OrderedCollection new])
    addAll: ((s outputs select: [:o | (o isKindOf: Array) and: [o first = #result]]) collect: [:o | o at: 2]);
    yourself].
  has := [:s :v | waitFor value: [(results value: s) includes: v]].
  "la clé : la même pour le même secret et la même salle, une autre sinon"
  {(Crypto keyFor: 'sésame' room: 'coffre') size.
   (Crypto keyFor: 'sésame' room: 'coffre') = (Crypto keyFor: 'sésame' room: 'coffre').
   (Crypto keyFor: 'sésame' room: 'coffre') = (Crypto keyFor: 'sésame' room: 'autre').
   (Crypto open: (Crypto seal: 'abc' key: (Crypto keyFor: 'x' room: 'y')) key: (Crypto keyFor: 'x' room: 'y')).
   (Crypto open: (Crypto seal: 'abc' key: (Crypto keyFor: 'x' room: 'y')) key: (Crypto keyFor: 'z' room: 'y'))} printNl.
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47644.
  seen := OrderedCollection new.
  s1 := ReplicatedSession join: 'coffre#sésame' at: 'localhost:47644'.
  spy := ReflectorClient connect: 'localhost:47644' room: 'coffre'.
  spy onEvent: [:e | e first = #message ifTrue: [seen add: (e at: 5)]].
  s1 isEncrypted printNl.
  plain := 'une phrase très secrète'.
  s1 eval: '''' , plain , ''' size'.
  (has value: s1 value: '25') printNl.
  s2 := ReplicatedSession join: 'coffre#sésame' at: 'localhost:47644'.
  (s2 waitReadyMs: 30000) printNl.
  s2 eval: '6 * 7'.
  (has value: s1 value: '42') printNl.
  (has value: s2 value: '42') printNl.
  "l'espion a tout reçu, sans rien en lire (il note les messages dans son propre processus : attendre)"
  (waitFor value: [seen size >= 2]) printNl.
  (seen anySatisfy: [:p | (p includesSubstring: 'secr') or: [p includesSubstring: '6 * 7']]) printNl.
  "un intrus : pas d'instantané (les autres ne lisent pas sa demande)"
  s3 := ReplicatedSession join: 'coffre#autre' at: 'localhost:47644'.
  (s3 waitReadyMs: 2000) printNl.
  s3 submit: {#eval. '#intrus'}.
  s1 eval: '#apres'.
  (has value: s2 value: '#apres') printNl.
  ((results value: s1) , (results value: s2) includes: '#intrus') printNl.
  {s1 divergences. s2 divergences. s1 lastError. s2 lastError} printNl.
  s3 close. s2 close. s1 close. spy close.
  r close.
  'fin' displayNl
]
