(om-init! 1048576)

; interruptions livrées au code Smalltalk : trampoline, masque, reprise exacte

(define (ev src)
  (let ((items (parse-program src)))
    (if (= items 0)
        (begin (put-str pe-msg) (putchar 10) (trap 1)))
    (let ((e (vec-get items 0)))
      (let ((m (compile-doit! (node-a e) (node-b e))))
        (if (= m 0)
            (begin (put-str cg-msg) (putchar 10) (trap 1)))
        (int-val (st-run-method m st-nil))))))

(define (test-interruptions-livrees-au-code-smalltalk-trampoline)
  (expect-eq (st-load! "Object subclass: Irq [
    Count := 0.
    Seq := 0.
    Irq class >> on: n enable: b [ <primitive: 158> ^nil ]
    Irq class >> mask: b [ <primitive: 159> ^nil ]
    Irq class >> raise: n [ <primitive: 161> ^nil ]
    Irq class >> gc [ <primitive: 93> ^nil ]
    Irq class >> count [ ^Count ]
    Irq class >> seq [ ^Seq ]
    Irq class >> reset [ Count := 0. Seq := 0 ]
    Irq class >> handleInterrupt: n [
      Count := Count + 1.
      Seq := Seq * 100 + n.
      n = 11 ifTrue: [self raise: 10].
      n = 12 ifTrue: [self gc].
      ^999 ]
  ]") 1)
  ; sans handler activé : l'interruption reste en attente dans la VM
  (expect-eq (ev "Eval [ Irq raise: 10. 1 to: 20 do: [:i | ]. Irq count ]") 0)
  ; activation : livrée à la prochaine fenêtre, au milieu de la boucle ; résultat intact
  (expect-eq (ev "Eval [ | s | Irq on: 10 enable: true. s := 0. 1 to: 100 do: [:i | s := s + i]. s ]") 5050)
  (expect-eq (ev "Eval [ Irq seq ]") 10)
  (expect-eq (ev "Eval [ | s | Irq reset. s := 0. 1 to: 100 do: [:i | i = 50 ifTrue: [Irq raise: 10]. s := s + i]. s ]") 5050)
  (expect-eq (ev "Eval [ Irq count ]") 1)
  ; au milieu d'une expression : la pile de l'expression interrompue est intacte
  (expect-eq (ev "Eval [ 7 * (1 + ((Irq raise: 10) == Irq ifTrue: [2] ifFalse: [0])) ]") 21)
  (expect-eq (ev "Eval [ Irq count ]") 2)
  ; masque : différée jusqu'au démasquage
  (expect-eq (ev "Eval [ Irq reset. Irq mask: true. Irq raise: 10. 1 to: 10 do: [:i | ]. Irq count ]") 0)
  (expect-eq (ev "Eval [ Irq mask: false. 1 to: 10 do: [:i | ]. Irq count ]") 1)
  ; pas d'imbrication : 10 levée par le handler de 11 est livrée après son retour
  (expect-eq (ev "Eval [ Irq reset. Irq on: 11 enable: true. Irq raise: 11. 1 to: 10 do: [:i | ]. Irq seq ]") 1110)
  ; deux vecteurs en attente : le plus petit d'abord
  (expect-eq (ev "Eval [ Irq reset. Irq mask: true. Irq raise: 11. Irq raise: 10. Irq mask: false. 1 to: 10 do: [:i | ]. Irq seq ]") 101110)
  ; GC pendant le handler
  (expect-eq (ev "Eval [ | x b | Irq reset. Irq on: 12 enable: true. x := 42. b := [x]. Irq raise: 12. 1 to: 10 do: [:i | ]. b value + Irq count ]") 43)
  (expect-eq (heap-verify) 0)
  ; désactivation
  (expect-eq (ev "Eval [ Irq reset. Irq on: 10 enable: false. Irq raise: 10. 1 to: 10 do: [:i | ]. Irq count ]") 0)
  (expect-eq st-irq-mask 0))
