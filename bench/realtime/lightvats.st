"Plan des vats légers, étape 0 : ce que coûte un vat isolé (VmWorld : une VM à part, messages
 copiés par Wire) et ce que coûterait au mieux un vat léger dans la même VM (un processus, une file
 de tours, des références sans copie). Temps réel. Lancer :
 ./target/release/st --compiler lisp bench/realtime/lightvats.st (lit /proc/self/status, n'écrit rien)."
Eval [
  | us report rss worlds w arr small big r0 done n t0 lv lref |
  us := [:blk :k | | t | t := Delay clock. k timesRepeat: blk. (Delay clock - t) // k].
  report := [:label :v :unit | Transcript showCr: label , ' : ' , v printString , ' ' , unit].
  "mémoire résidente du processus (Ko), 0 si /proc manque"
  rss := [[((Fs read: '/proc/self/status') splitLines detect: [:l | l startsWith: 'VmRSS:']) substrings at: 2]
    on: Error do: [:e | '0']].
  arr := (1 to: 10000) asArray.
  small := #(1 2 3).

  Transcript showCr: '--- vat isolé (VmWorld, groupe de fils)'.
  w := VmWorld new. w evaluate: 'nil'.
  report value: 'création' value: (us value: [VmWorld new kill] value: 10) value: 'µs'.
  report value: 'evaluate: ''1'' (aller-retour)' value: (us value: [w evaluate: '1'] value: 200) value: 'µs'.
  report value: 'root ping (vats, aller-retour)' value: (us value: [w root ping wait] value: 200) value: 'µs'.
  report value: 'root evaluate:with: un tableau de 3 (aller-retour)' value: (us value: [(w root evaluate: '[:a | a size]' with: small) wait] value: 200) value: 'µs'.
  report value: 'root evaluate:with: un tableau de 10 000 (copié)' value: (us value: [(w root evaluate: '[:a | a size]' with: arr) wait] value: 20) value: 'µs'.
  r0 := rss value asNumber.
  worlds := (1 to: 5) collect: [:i | VmWorld new evaluate: 'nil'; yourself].
  report value: 'mémoire résidente par conteneur (5 créés)' value: (rss value asNumber - r0) // 5 value: 'Ko'.
  worlds do: [:x | x kill].
  w kill.

  Transcript showCr: '--- dans la même VM (borne basse d''un vat léger)'.
  report value: 'processus créé, lancé et fini' value: (us value: [| s | s := Semaphore new. [s signal] fork. s wait] value: 2000) value: 'µs'.
  report value: 'envoi différé à un objet local (promesse, aller-retour)' value: (us value: [(3 eventual + 4) wait] value: 2000) value: 'µs'.
  report value: 'envoi différé avec un tableau de 10 000 (sans copie)' value: (us value: [(arr eventual size) wait] value: 2000) value: 'µs'.
  "débit : 10 000 envois différés en vol, puis toutes les réponses"
  n := 10000.
  t0 := Delay clock.
  done := (1 to: n) collect: [:i | i eventual + 1].
  done do: [:p | p wait].
  report value: 'débit : envois différés (10 000 en vol)' value: (Delay clock - t0) * 1000 // n value: 'ns par envoi'.
  Transcript showCr: '--- vat léger (Vat light, étape 3)'.
  report value: 'création d''un vat léger et premier tour' value: (us value: [((Vat light) run: [3]) wait] value: 500) value: 'µs'.
  lv := Vat light.
  lref := (lv run: [OrderedCollection new]) wait.
  report value: 'envoi à un objet d''un vat léger (aller-retour)' value: (us value: [lref size wait] value: 2000) value: 'µs'.
  report value: 'tableau de 10 000 rendu (copie élément par élément)' value: (us value: [(lv run: [arr]) wait] value: 50) value: 'µs'.
  t0 := Delay clock.
  done := (1 to: n) collect: [:i | lref size].
  done do: [:p | p wait].
  report value: 'débit : envois à un vat léger (10 000 en vol)' value: (Delay clock - t0) * 1000 // n value: 'ns par envoi'.
  report value: 'envoi synchrone ordinaire (référence)' value: (us value: [3 + 4. arr size] value: 100000) value: 'µs'
]
