; Flottants IEEE 754 64 bits (plan des nombres, étape 3) : primitives du onzième groupe.
; Une valeur flottante est un SmallFloat64 immédiat (10-object : float-imm) ou un BoxedFloat64 (objet
; d'un mot brut : exposants extrêmes, infinis, NaN). Les calculs se font sur les bits du double par
; les instructions de la VM (f+, f<…). Un argument SmallInteger est converti (généralité) ; tout
; autre argument fait échouer la primitive (le repli Smalltalk décide).
;
;   320 + 321 - 322 * 323 /  324 < 325 > 326 <= 327 >= 328 = 329 ~=   (Float)
;   330 truncated  331 Integer>>asFloat  332 primPrintString  333 primMath:  334 Float class>>readFrom:
;   335 primBin:with:  336 hash

(define (boxed-float? o) (and (ptr? o) (= (load o) cls-boxedfloat)))
(define (float-value? o) (or (float? o) (boxed-float? o)))
; bits IEEE d'un flottant (immédiat ou objet)
(define (float-bits o) (if (float? o) (float-imm-bits o) (load (+ o 24))))

; nombre -> bits IEEE ; fl-ok = 0 si ce n'est ni un flottant ni un SmallInteger
(define fl-ok 1)
(define (num-bits o)
  (set! fl-ok 1)
  (cond ((int? o) (int->float (int-val o)))
        ((float-value? o) (float-bits o))
        (else (set! fl-ok 0) 0)))

; bits IEEE -> flottant Smalltalk ; peut allouer (point sûr : appelé après la lecture des arguments)
(define (st-float w0)
  (let ((w (float-canon w0)))
    (if (float-imm-ok? w)
        (float-imm w)
        (begin
          (gc-ensure! 32)
          (let ((b (new-sized cls-boxedfloat 1)))
            (store (+ b 24) w)
            ; une valeur : gelée, comme un grand entier
            (freeze! b)
            b)))))

; 2^62 en flottant : les SmallIntegers sont dans ]-2^62 - 1, 2^62[
(define fl-two62 0)
(define (fl-two62!) (if (= fl-two62 0) (set! fl-two62 (int->float 4611686018427387904))) fl-two62)
; le flottant tronqué tient-il dans un SmallInteger ?
(define (fl-int-ok? w) (and (f< w (fl-two62!)) (f<= (fneg (fl-two62!)) w)))

; texte d'un flottant qui se relit comme un flottant : écriture la plus courte, avec « .0 » si elle
; n'a ni point ni exposant ni lettre (1e16 serait un entier en Smalltalk : 1.0e16)
(define fl-buf 0)
(define (fl-text! w)
  (if (= fl-buf 0) (set! fl-buf (xmalloc 48)))
  (let ((p (+ fl-buf 8)) (n (float->text w (+ fl-buf 8))) (i 0) (dot 0) (word 0) (e -1))
    (while (< i n)
      (let ((c (load u8 (+ p i))))
        (cond ((= c 46) (set! dot 1))
              ((= c 101) (if (< e 0) (set! e i)))
              ((or (= c 105) (= c 78)) (set! word 1))))
      (set! i (+ i 1)))
    (cond ((or dot word) n)
          ((>= e 0)
           ; 1e16 -> 1.0e16
           (mem-copy! (+ p e 2) (+ p e) (- n e))
           (store u8 (+ p e) 46)
           (store u8 (+ p e 1) 48)
           (+ n 2))
          (else (store u8 (+ p n) 46) (store u8 (+ p n 1) 48) (+ n 2)))))

; hachage cohérent avec = : un flottant entier a le hachage de l'entier égal ; 0 (la primitive
; échoue, repli `self truncated hash`) pour un flottant entier au-delà des SmallIntegers
(define (fl-hash w)
  (cond ((and (fl-int-ok? w) (f= (fmath 13 w) w)) (st-int (float->int w)))
        ((and (f= (fmath 13 w) w) (f= (f- w w) (int->float 0))) 0)
        (else (st-int (& (^ w (>>> w 29)) 1073741823)))))

(define (run-prim11! n argc)
  (cond
    ((and (>= n 320) (<= n 329))
     (let ((r (arg! argc 0)) (a (arg! argc 1)))
       (if (not (float-value? r))
           0
           (let ((x (float-bits r)) (y (num-bits a)))
             (cond
               ; ni flottant ni SmallInteger : le repli décide (généralité, ou = faux)
               ((not fl-ok) 0)
               ((= n 320) (prim-return! argc (st-float (f+ x y))))
               ((= n 321) (prim-return! argc (st-float (f- x y))))
               ((= n 322) (prim-return! argc (st-float (f* x y))))
               ((= n 323) (prim-return! argc (st-float (f/ x y))))
               ((= n 324) (prim-return! argc (st-bool (f< x y))))
               ((= n 325) (prim-return! argc (st-bool (f< y x))))
               ((= n 326) (prim-return! argc (st-bool (f<= x y))))
               ((= n 327) (prim-return! argc (st-bool (f<= y x))))
               ((= n 328) (prim-return! argc (st-bool (f= x y))))
               (else (prim-return! argc (st-bool (not (f= x y))))))))))
    ((= n 330)
     (let ((r (arg! argc 0)))
       (if (and (float-value? r) (fl-int-ok? (float-bits r)))
           (prim-return! argc (st-int (float->int (float-bits r))))
           0)))
    ((= n 331)
     (let ((r (arg! argc 0)))
       (if (int? r) (prim-return! argc (st-float (int->float (int-val r)))) 0)))
    ((= n 332)
     (let ((r (arg! argc 0)))
       (if (float-value? r)
           (let ((k (fl-text! (float-bits r))))
             (gc-ensure! (+ 32 k))
             (let ((s (oop-alloc cls-string fmt-bytes k)))
               (memcpy (+ s 24) (+ fl-buf 8) k)
               (prim-return! argc s)))
           0)))
    ((= n 333)
     (let ((r (arg! argc 0)) (k (arg! argc 1)))
       (if (and (float-value? r) (int? k) (>= (int-val k) 0) (<= (int-val k) 13))
           (prim-return! argc (st-float (fmath (int-val k) (float-bits r))))
           0)))
    ((= n 334)
     (let ((s (arg! argc 1)))
       (if (bytes-obj? s)
           (let ((w (text->float (+ s 24) (oop-size s))))
             (prim-return! argc (if (= w -1) st-nil (st-float w))))
           0)))
    ((= n 335)
     (let ((r (arg! argc 0)) (k (arg! argc 1)) (a (arg! argc 2)))
       (if (and (float-value? r) (int? k) (>= (int-val k) 0) (<= (int-val k) 2))
           (let ((x (float-bits r)) (y (num-bits a)))
             (if fl-ok (prim-return! argc (st-float (fbin (int-val k) x y))) 0))
           0)))
    ((= n 336)
     (let ((r (arg! argc 0)))
       (if (float-value? r)
           (let ((h (fl-hash (float-bits r)))) (if h (prim-return! argc h) 0))
           0)))
    ((and (>= n 337) (<= n 341)) (lg-prim! n argc))
    (else prim-unknown)))
