; étiquette des flottants immédiats (SmallFloat64, codage de Spur) : aller-retour exact des bits,
; classes, et objets qui contiennent des flottants à travers les collectes et le compactage
(om-init! 65536)
(define (bits s) (text->float s (strlen s)))
(define (rt s) (let ((w (bits s))) (if (float-imm-ok? w) (= (float-imm-bits (float-imm w)) w) -1)))
(define one (float-imm (bits "1.5")))

(define (test-round-trip-of-the-bits)
  (expect-eq (rt "1.0") 1)
  (expect-eq (rt "-1.0") 1)
  (expect-eq (rt "0.0") 1)
  (expect-eq (rt "-0.0") 1)
  (expect-eq (rt "3.141592653589793") 1)
  (expect-eq (rt "1e38") 1)
  (expect-eq (rt "-1e-38") -1)
  (expect-eq (rt "1.2e-38") 1)
  (expect-eq (rt "5e-324") -1)
  (expect-eq (rt "1e300") -1)
  (expect-eq (rt "inf") -1)
  (expect-eq (rt "NaN") -1))

; bornes de l'exposant : 897..1151 immédiats, 896 et 1152 non
(define (test-exponent-bounds)
  (expect-eq (float-imm-ok? (<< 897 52)) 1)
  (expect-eq (float-imm-ok? (<< 1151 52)) 1)
  (expect-eq (float-imm-ok? (<< 896 52)) 0)
  (expect-eq (float-imm-ok? (<< 1152 52)) 0)
  (expect-eq (float-imm-bits (float-imm (| (<< 1151 52) float-low-mask))) (| (<< 1151 52) float-low-mask)))

; un flottant immédiat n'est ni un entier ni un pointeur ; sa classe est SmallFloat64 ; ±0 sont
; distincts
(define (test-classes)
  (expect-eq (float? one) 1)
  (expect-eq (int? one) 0)
  (expect-eq (ptr? one) 0)
  (expect-ne (imm? one) 0)
  (expect-eq (oop-class one) cls-smallfloat)
  (expect-eq (class-super cls-smallfloat) cls-float)
  (expect-eq (oop-class (st-int 3)) cls-smallint)
  (expect-eq (ptr? st-nil) 1)
  (expect-ne (float-imm (bits "0.0")) (float-imm (bits "-0.0"))))

; des flottants rangés dans des objets survivent aux collectes et au compactage
(define (test-floats-in-objects-survive-collections)
  (let ((arr (array-new 50)) (r 0) (a2 0))
    (dotimes (i 50) (oop-at-put! arr i (float-imm (float-imm-bits one))))
    (oop-at-put! arr 7 (float-imm (bits "-0.0")))
    (oop-at-put! arr 8 (float-imm (bits "0.0")))
    (set! r (root-add! arr))
    (dotimes (i 200) (array-new 20))
    (gc!)
    (expect-eq (heap-verify) 0)
    (gc-compact!)
    (expect-eq (heap-verify) 0)
    (set! a2 (root-get r))
    (expect-eq (oop-at a2 0) one)
    (expect-eq (oop-at a2 49) one)
    (expect-eq (float-imm-bits (oop-at a2 7)) (<< 1 63))
    (expect-eq (float-imm-bits (oop-at a2 8)) 0)))

; propriétés (étape 6b des tests Lisp) : n'importe quels bits d'un flottant dont l'exposant est
; immédiat (ou ±0.0, trouvé par la propriété) font l'aller-retour, sont un flottant (ni entier ni
; pointeur) ; les autres sont refusés
(define (float-bits-ok w)
  (let ((e (& (>>> w 52) 2047)) (zero (= (& w 9223372036854775807) 0)))
    (if (float-imm-ok? w)
        (and (or zero (and (>= e 897) (<= e 1151)))
             (= (float-imm-bits (float-imm w)) w)
             (float? (float-imm w)) (not (int? (float-imm w))) (not (ptr? (float-imm w))))
        (and (not zero) (or (< e 897) (> e 1151))))))
(define (test-float-tag-property)
  (expect-property (gen-int -9223372036854775808 9223372036854775807) float-bits-ok)
  ; exposants près des bornes : des bits bas au hasard, l'exposant dans [890, 1160]
  (expect-property (gen-int (<< 890 52) (- (<< 1161 52) 1)) float-bits-ok))

; SmallInteger : tout entier de 63 bits fait l'aller-retour et reste un entier
(define (small-int-ok n)
  (and (= (int-val (st-int n)) n) (int? (st-int n)) (not (float? (st-int n))) (not (ptr? (st-int n)))))
(define (test-small-int-tag-property)
  (expect-property (gen-int -4611686018427387904 4611686018427387903) small-int-ok))
