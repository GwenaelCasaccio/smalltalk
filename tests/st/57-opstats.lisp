(om-init! 262144)

; mesures de l'interpréteur (57-opstats) : opcodes, paires, classes par site, retours

(define (method-ret-lit nargs lit owner sel)
  (let ((a (asm-new nargs 0)))
    (asm-op! a op-push-lit (asm-lit! a lit) 0)
    (asm-op! a op-return-top 0 0)
    (asm-finish! a (st-symbol sel) owner)))

(define A (make-class "A" cls-object fmt-ptr 0))
(define B (make-class "B" cls-object fmt-ptr 0))
; A>>m ^1 ; B>>m ^2
(method-install! A (st-symbol "m") (method-ret-lit 0 (st-int 1) A "m"))
(method-install! B (st-symbol "m") (method-ret-lit 0 (st-int 2) B "m"))
; A>>call: x ^x m : un seul site d'envoi, qui verra deux classes
(define cm (asm-new 1 0))
(asm-op! cm op-push-temp 0 0)
(asm-op! cm op-send (asm-lit! cm (st-symbol "m")) 0)
(asm-op! cm op-return-top 0 0)
(method-install! A (st-symbol "call:") (asm-finish! cm (st-symbol "call:") A))
(define a (new-instance A))
(define b (new-instance B))

; sites qui ont vu n classes
(define (sites-with n)
  (let ((i 0) (k 0))
    (while (< i opst-nsites)
      (if (and (load (opst-cell i 0)) (= (load (opst-cell i 6)) n)) (set! k (+ k 1)))
      (set! i (+ i 1)))
    k))

(define (test-coupe-par-defaut)
  ; aucun coût tant que ce n'est pas posé : la table garde les vrais gestionnaires
  (expect-eq opst-on 0)
  (expect-ne (aref op-table op-send) opst-op-h)
  (expect-eq (int-val (st-send1 a (st-symbol "call:") a)) 1))

(define (test-opcodes-paires-sites-retours)
  (opst-start!)
  (expect-eq (aref op-table op-send) opst-op-h)
  (expect-eq (int-val (st-send1 a (st-symbol "call:") a)) 1)
  (expect-eq (int-val (st-send1 a (st-symbol "call:") b)) 2)
  ; par appel depuis le Lisp : la méthode d'appel (SEND, RETURN_TOP : receveur et argument empilés
  ; par st-send), call: (PUSH_TEMP, SEND, RETURN_TOP), m (PUSH_LIT, RETURN_TOP)
  (expect-eq (aref opst-ops op-send) 4)
  (expect-eq (aref opst-ops op-push-temp) 2)
  (expect-eq (aref opst-ops op-return-top) 6)
  (expect-eq opst-total 14)
  (expect-eq (aref opst-pairs (+ (* 256 op-push-temp) op-send)) 2)
  (expect-eq (aref opst-pairs (+ (* 256 op-send) op-push-lit)) 2)
  ; le site de call: a vu A et B ; les méthodes d'appel, une par appel, une classe chacune
  (expect-eq (sites-with 2) 1)
  (expect-eq (sites-with 1) 2)
  (expect-eq opst-used 3)
  ; retours : m vers call:, call: vers la méthode d'appel, celle-ci sans appelant
  (expect-eq opst-ret 6)
  (expect-eq opst-ret-base 2)
  (expect-eq opst-ret-same 0)
  (expect-eq opst-ret-old 0)
  ; une seconde mise en route ne change rien
  (opst-start!)
  (expect-eq (aref op-table op-send) opst-op-h)
  (expect-eq (int-val (st-send1 a (st-symbol "call:") a)) 1)
  (expect-eq (aref opst-ops op-send) 6))
