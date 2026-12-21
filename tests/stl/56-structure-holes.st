"Plan des vats légers, étape 0 : inventaire des trous de la structure du runtime. Chaque attaque
 tourne dans un conteneur neuf (copie du système : une corruption y reste contenue) et rend son
 issue — valeur, erreur ordinaire, refus, mort du conteneur, délai dépassé — puis l'état du tas
 (heap-verify : 0 = cohérent). Ce fichier fixe l'état actuel : quand un trou sera bouché
 (étapes 1, 2 et 5), sa ligne deviendra un refus et la sortie attendue changera.
 Opcodes utilisés : 4 PUSH_LIT, 6 PUSH_IVAR, 10 STORE_IVAR, 17 RETURN_TOP."
Eval [
  | attack attackOn prelude |
  "classes d'essai : trois variables d'instance, des méthodes qui les lisent et les écrivent"
  prelude := 'Object subclass: #AtkA instanceVariableNames: ''a b c'' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''.
    AtkA compile: ''c: x [ c := x ]''. AtkA compile: ''c [ ^c ]''. AtkA compile: ''foo [ ^42 ]''. AtkA compile: ''tr [ ^Transcript ]''. '.
  attack := [:label :code | | w r hv | attackOn value: label value: code value: true].
  "heap: faux = l'état du tas n'est pas montré (il dépend du placement des objets, donc du GC)"
  attackOn := [:label :code :heap | | w r hv |
    w := VmWorld new.
    w evaluate: prelude.
    r := [(w evaluate: code timeoutMs: 5000) printString] on: Error do: [:e | 'erreur : ' , e messageText].
    "même refus, préfixe selon le compilateur : erreur de compilation (runtime) ou à l'installation"
    #('erreur : line 1: ' 'erreur : invalid method: ') do: [:p |
      (r startsWith: p) ifTrue: [r := 'refusé : ' , (r copyFrom: p size + 1 to: r size)]].
    r size > 70 ifTrue: [r := (r copyFrom: 1 to: 70) , '…'].
    hv := heap not ifTrue: ['(non montré)'] ifFalse: [w isAlive
      ifTrue: [[ | v | v := w evaluate: 'Lisp evaluate: ''(heap-verify)''' timeoutMs: 30000. v = 0 ifTrue: ['cohérent'] ifFalse: ['INCOHÉRENT (heap-verify ≠ 0)']] on: Error do: [:e | 'erreur : ' , e messageText]]
      ifFalse: ['(conteneur mort : ' , (w deathReason ifNil: ['détruit']) , ')']].
    w isAlive ifTrue: [w kill].
    (label , ' → ' , r , ' ; tas : ' , hv) displayNl.
    "bloqué : toute la VM (boucle dans le runtime, sans fenêtre d'interruption), ou seulement le
     processus qui attaque ? (l'attaque dans un processus de basse priorité, le principal attend 200 ms)"
    (r startsWith: 'erreur : temps dépassé') ifTrue: [ | w2 r2 |
      w2 := VmWorld new.
      w2 evaluate: prelude.
      r2 := [w2 evaluate: '[' , code , '] forkAt: 2. (Delay forMilliseconds: 200) wait. #autresProcessusVivants' timeoutMs: 5000]
        on: Error do: [:e | #toutLeConteneurBloque].
      w2 isAlive ifTrue: [w2 kill].
      ('    bloqué : ' , r2) displayNl]].
  'référence : classe d''essai saine' displayNl.
  attack value: '0 témoin' value: '| o | o := AtkA new. o c: 3. o c'.

  '--- A. primitive réflexive instVarAt:put: (prim 145) sur un objet du runtime' displayNl.
  attackOn value: 'A1 classe : taille des instances (cls-fixed) à 0 ; écrire c écrit dans l''objet voisin (taille du tableau voisin : 1 → 0)'
    value: '| o p | AtkA instVarAt: 4 put: 0. o := AtkA new. p := Array new: 1. o c: 7. {o c. p basicSize}' value: false.
  attack value: 'A2 classe : dictionnaire de méthodes remplacé par 42'
    value: 'AtkA instVarAt: 2 put: 42. AtkA new foo'.
  attack value: 'A3 classe : superclasse = elle-même (recherche sans fin)'
    value: 'AtkA instVarAt: 1 put: AtkA. AtkA new zork'.
  attack value: 'A4 Character : $a value remplacé par une chaîne (caractère partagé)'
    value: '$a instVarAt: 1 put: ''pas un entier''. (''abc'' at: 1) value + 1'.
  attack value: 'A5 CompiledMethod : bytecodes remplacés par un entier'
    value: '(AtkA compiledMethodAt: #foo) instVarAt: 5 put: 3. AtkA new foo'.
  attack value: 'A6 Context : pc d''un processus en attente mis à 99999'
    value: '| s p | s := Semaphore new. p := [s wait. 1 + 1] fork. Processor yield. (p instVarAt: 1) instVarAt: 2 put: 99999. s signal. Processor yield. #fini'.
  attack value: 'A7 Process : priorité remplacée par une chaîne'
    value: '| s p | s := Semaphore new. p := [s wait. 1 + 1] fork. Processor yield. p instVarAt: 2 put: ''x''. s signal. Processor yield. #fini'.
  attack value: 'A8 Semaphore : compteur remplacé par une chaîne'
    value: '| s | s := Semaphore new. s instVarAt: 1 put: ''x''. s signal. #fini'.

  attack value: 'A10 Context basicNew redémarré (primRestart)'
    value: 'Context basicNew primRestart. #fini'.
  attack value: 'A11 copie d''un processus en attente, reprise'
    value: '| s p | s := Semaphore new. p := [s wait. 1 + 1] fork. Processor yield. p shallowCopy == p ifTrue: [#copieRefusee] ifFalse: [p shallowCopy resume. #copieReprise]'.
  attack value: 'A12 classe faite par basicNew sur une métaclasse, puis instanciée'
    value: 'AtkA class basicNew new'.
  attack value: 'A13 sous-classe de Context, instance vide'
    value: '(Context subclass: #AtkCtx) basicNew primRestart. #fini'.
  attack value: 'A9 classe du runtime : variable ajoutée sans migrer les instances (prim 77)'
    value: 'Character primAddInstVarNames: ''atk''. Character compile: ''atk [ ^atk ]''. Character compile: ''atk: v [ atk := v ]''. $a atk: 7. {$a atk. $b value}'.

  attack value: 'A14 variable ajoutée côté classe (la classe, unique instance, n''est pas agrandie)'
    value: 'AtkA class primAddInstVarNames: ''atk''. AtkA class compile: ''atk: v [ atk := v ]''. AtkA atk: 7. #fini'.
  attack value: 'A15 Character redéfinie sous une autre superclasse (prim 74)'
    value: '(Array subclass: #Character) == Character'.
  attack value: 'A16 changement de forme de Character (prim 186)'
    value: 'Behavior primReshape: {{Character. #(#value #atk). #(0 -1). nil}}. $a value'.
  attack value: 'A17 superclasse = sa propre sous-classe (prim 186)'
    value: '| b | b := AtkA subclass: #AtkB. Behavior primReshape: {{AtkA. #(#a #b #c). #(0 1 2). b}}. AtkA new zork'.

  attack value: 'A18 variable ajoutée à une classe qui a des instances (prim 77) : instances migrées'
    value: '| o | o := AtkA new. o c: 3. AtkA instanceVariableNames: ''a b c d''. AtkA compile: ''d: x [ d := x ]''. AtkA compile: ''d [ ^d ]''. o d: 9. {o c. o d}'.
  attack value: 'A19 variable ajoutée à une classe qui a une sous-classe (prim 77)'
    value: '(AtkA subclass: #AtkS) instanceVariableNames: ''s''. AtkA instanceVariableNames: ''a b c d'''.
  attack value: 'A20 forme rapetissée par la prim 186 seule : méthodes qui en dépendent retirées'
    value: '| o | o := AtkA new. Behavior primReshape: {{AtkA. #(#a). #(0). nil}}. {AtkA includesSelector: #c:. AtkA includesSelector: #foo. [o c: 5] on: Error do: [:e | #refuse]}'.
  attack value: 'A21 forme rapetissée pendant qu''une closure de l''ancienne forme vit'
    value: '| k | AtkA compile: ''blk [ ^[:x | c := x] ]''. k := AtkA new blk. Behavior primReshape: {{AtkA. #(#a). #(0). nil}}'.

  '--- B. écriture par nom (STORE_IVAR) dans une extension d''une classe du runtime' displayNl.
  attack value: 'B1 CompiledMethod extend : bytecodes := 3'
    value: 'CompiledMethod compile: ''atkBytes: b [ bytecodes := b ]''. (AtkA compiledMethodAt: #foo) atkBytes: 3. AtkA new foo'.
  attack value: 'B2 Character extend : value := nil'
    value: 'Character compile: ''atkValue: v [ value := v ]''. $b atkValue: nil. {$b value. (''abc'' at: 2) value}'.
  attack value: 'B3 Context extend : sender := 3 (contexte courant)'
    value: 'Context compile: ''atkSender: s [ sender := s ]''. [:x | x] value: 1. self primContext atkSender: 3. #fini'.

  attack value: 'B4 Process extend : priority := une chaîne'
    value: 'Process compile: ''atkPrio: x [ priority := x ]''. Processor activeProcess atkPrio: ''x''. #fini'.
  attack value: 'B5 BlockClosure : outerContext remplacé par 3 (prim 145)'
    value: '| y b | y := 5. b := [y]. b instVarAt: 1 put: 3. b value'.
  attack value: 'B6 Process : nom et environnement restent modifiables'
    value: '| p | p := [1] newProcess. p name: ''atk''. p instVarAt: 4 put: ''atk2''. p environment at: #k put: 1. {p name. p environment at: #k}'.

  '--- C. bytecodes et méthodes forgés (non vérifiés)' displayNl.
  attack value: 'C1 méthode vide (CompiledMethod new) installée par primInstall:selector:'
    value: 'AtkA primInstall: CompiledMethod new selector: #foo. AtkA new foo'.
  attack value: 'C2 bytecodes modifiés en place : PUSH_LIT 200 (littéral hors du tableau)'
    value: '| b | b := (AtkA compiledMethodAt: #foo) instVarAt: 5. b at: 1 put: 4; at: 2 put: 200; at: 3 put: 17. AtkA new foo. #luSansErreur'.
  attack value: 'C3 bytecodes forgés : PUSH_IVAR 50 sur un objet sans champ'
    value: '| m | m := AtkA compiledMethodAt: #foo. m instVarAt: 5 put: (ByteArray new: 3). (m instVarAt: 5) at: 1 put: 6; at: 2 put: 50; at: 3 put: 17. Object new perform: #yourself. AtkA new foo'.
  attack value: 'C4 bytecodes forgés : STORE_IVAR 50 (écrit après la fin de l''objet)'
    value: '| m | m := AtkA compiledMethodAt: #foo. m instVarAt: 5 put: (ByteArray new: 4). (m instVarAt: 5) at: 1 put: 0; at: 2 put: 10; at: 3 put: 50; at: 4 put: 17. AtkA new foo. #fini'.
  attack value: 'C5 littéral d''une globale remplacé par 3 (PUSH_GLOBAL lit le champ 2 de 3)'
    value: '(AtkA compiledMethodAt: #tr) literals at: 1 put: 3. AtkA new tr'.

  '--- D. structure faussée sans erreur' displayNl.
  attack value: 'D1 Symbol : octets d''un symbole changés (#size devient #zize)'
    value: '#size basicAt: 1 put: 122. {#(1 2) size. ''size'' asSymbol == #size. #size printString}'.

  '--- F. tables d''une classe et clés des Associations (étape 5 : gel)' displayNl.
  attack value: 'F1 dictionnaire de méthodes : toutes ses cases remplacées par 42 (at:put:)'
    value: '| d | d := AtkA instVarAt: 2. 1 to: d size do: [:i | d at: i put: 42]. AtkA new foo'.
  attack value: 'F2 noms des variables d''instance remplacés par 42, puis compilation'
    value: '(AtkA instVarAt: 7) at: 1 put: 42. AtkA compile: ''zz [ ^a ]''. AtkA new zz'.
  attack value: 'F3 variables de classe : la table remplacée en place'
    value: 'AtkA primClassVariables: {''K'' -> 1}. (AtkA instVarAt: 8) at: 1 put: 42. AtkA compile: ''zz [ ^K ]''. AtkA new zz'.
  attack value: 'F4 variable de classe : clé de son Association remplacée par 3, puis compilation'
    value: 'AtkA primClassVariables: {''K'' -> 1}. (AtkA instVarAt: 8) first instVarAt: 1 put: 3. AtkA compile: ''zz [ ^K ]''. AtkA new zz'.
  attack value: 'F5 globale : clé de son Association remplacée par 3, puis noms des globales et retrait d''une autre'
    value: '| a | Smalltalk at: #AtkG1 put: 1. Smalltalk at: #AtkG2 put: 2. a := StCompiler primGlobalAt: #AtkG2 create: false. a instVarAt: 1 put: 3. Smalltalk removeKey: #AtkG1. {Smalltalk globalNames size > 0. Smalltalk at: #AtkG2}'.

  "--- P. mandataires (épique #259, #266) : un gestionnaire qui garde sa cible (AtkGuard : seul size
   passe, déballage refusé) ; aucune attaque ne doit rendre 'secret'"
  '--- P. mandataires : contournements d''un gestionnaire qui garde sa cible' displayNl.
  attack value: 'P1 perform:'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. p perform: #c'.
  attack value: 'P2 instVarAt:'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. p instVarAt: 3'.
  attack value: 'P3 miroir : champ de la cible'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. (ObjectMirror on: p) fieldAt: 1'.
  attack value: 'P4 primitive avec le mandataire en argument'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. (Array new: 4) at: p'.
  attack value: 'P5 become: puis lecture par un miroir'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. x := Array new: 3. x become: p. {(ObjectMirror on: x) objectClass name. (ObjectMirror on: p) objectClass name}'.
  attack value: 'P6 becomeForward: envoyé au mandataire'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. p becomeForward: 3'.
  attack value: 'P7 targetOf: d''un autre gestionnaire de même classe'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. AtkGuard new targetOf: p'.
  attack value: 'P8 Wire encode:'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. Wire encode: p'.
  attack value: 'P9 seul le protocole permis passe'
    value: '| p x | ProxyHandler subclass: #AtkGuard instanceVariableNames: '''' classVariableNames: '''' poolDictionaries: '''' category: ''Atk''. AtkGuard compile: ''allowsUnwrapping [ ^false ]''. AtkGuard compile: ''proxy: p target: t send: s [ s == #size ifTrue: [^3]. ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s with: a with: b [ ^Error new signal: ''''gardé'''' ]''. AtkGuard compile: ''proxy: p target: t send: s withArguments: a [ ^Error new signal: ''''gardé'''' ]''. p := Proxy target: (AtkA new c: ''secret''; yourself) handler: AtkGuard new. p size'.

  '--- E. déjà refusé (garde-fous existants)' displayNl.
  attack value: 'E1 becomeForward: d''une classe'
    value: 'AtkA becomeForward: Object new'.
  attack value: 'E2 become: avec un contexte'
    value: '(Array with: self primContext) elementsExchangeIdentityWith: (Array with: Object new)'.
  attack value: 'E3 basicAt:put: hors des bornes'
    value: '(Array new: 2) basicAt: 3 put: 1'
]
