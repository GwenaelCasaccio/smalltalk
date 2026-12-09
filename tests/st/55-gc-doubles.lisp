; Doublures dans le runtime : un chemin d'erreur qu'on n'atteint pas autrement (l'ancien tas qui ne
; peut plus grandir avant son maximum) et un espion sur une fonction du GC
; ancien tas de 1 Mo au départ, 8 Mo au plus : il grandit
(set! gc-heap-initial 1048576)
(om-init! 8388608)

; 64 gros tableaux enracinés (64 Ko chacun, alloués dans l'ancien tas, après gc-ensure! comme une
; primitive) : 4 Mo
(define (fill!)
  (dotimes (i 64) (gc-ensure! 65560) (root-add! (array-new 8192)))
  0)

(define (test-the-old-heap-grows)
  (let ((before gc-grows))
    (fill!)
    (expect-eq (heap-verify) 0)
    (expect (> gc-grows before))))

; sans croissance, le tas est plein bien avant son maximum : trap 2
(define (fill-without-growth)
  (stub-value! "heap-grow!" 0)
  (fill!))

(define (test-without-growth-the-heap-is-full)
  (expect-error "trap 2" fill-without-growth))

(define (test-spy-on-heap-growth)
  (expect (spy! "heap-grow!"))
  (fill!)
  (expect (> (spy-count "heap-grow!") 0))
  ; la taille demandée : au moins un tableau
  (expect (>= (spy-arg "heap-grow!" 0 0) (* 8 8192)))
  (expect-eq (heap-verify) 0))
