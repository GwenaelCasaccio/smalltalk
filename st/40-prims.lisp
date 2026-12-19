; Primitives numérotées. Une primitive qui échoue (renvoie 0) laisse la pile intacte et la
; méthode exécute son code de repli.
;
;   1 + 2 - 3 * 4 // 5 \\ 6 < 7 > 8 <= 9 >= 10 = 11 ~= 12 bitAnd: 13 bitOr: 14 bitXor:
;   15 bitShift: 16 quo:                                   (SmallInteger)
;   20 == 21 class 22 basicSize 23 basicAt: 24 basicAt:put:
;   27 perform: 28 perform:with: 29 perform:with:with:      (Object)
;   40 basicNew 41 basicNew:                                (Class)
;   50 primPutChar: 51 primPrintInt:                        (Object)
; SmallIntegers sur 63 bits (-2^62 .. 2^62 - 1) pour toutes les opérations : un résultat qui ne
; tient pas fait échouer la primitive (pas de grands entiers : le repli signale le dépassement).

(define (prim-return! argc v)
  (set! ip-sp (- ip-sp (+ argc 1)))
  (push! v)
  1)

(define (st-bool b) (if b st-true st-false))

; entier tagué qui tient sur 63 bits ?
(define (fits-int? r) (= (>> (<< r 1) 1) r))

; case de pile du receveur (i = 0) ou du i-ème argument
(define (arg-slot argc i) (- ip-sp (+ (- argc i) 1)))
(define (arg! argc i) (oop-at ip-ctx (arg-slot argc i)))

; division entière arrondie vers -infini
(define (floor-div a b)
  (let ((q (/ a b)))
    (if (and (!= (mod a b) 0) (!= (< a 0) (< b 0))) (- q 1) q)))

(define (floor-mod a b) (- a (* b (floor-div a b))))

; produit de deux SmallIntegers en SmallInteger, ou 0 s'il ne tient pas sur 63 bits (le repli de
; `*?` en cas de dépassement sur 64 bits, i64::MIN, ne tient jamais sur 63 bits)
(define (int-mul a b)
  (let ((r (*? a b -9223372036854775808)))
    (if (fits-int? r) (st-int r) 0)))

; quotient en SmallInteger, ou 0 s'il ne tient pas (seul cas : minVal par -1)
(define (int-result r) (if (fits-int? r) (st-int r) 0))

(define (prim-int n a b)
  (cond ((= n 1) (let ((r (+ a b))) (if (fits-int? r) (st-int r) 0)))
        ((= n 2) (let ((r (- a b))) (if (fits-int? r) (st-int r) 0)))
        ((= n 3) (int-mul a b))
        ((= n 4) (if (= b 0) 0 (int-result (floor-div a b))))
        ((= n 5) (if (= b 0) 0 (st-int (floor-mod a b))))
        ((= n 6) (st-bool (< a b)))
        ((= n 7) (st-bool (> a b)))
        ((= n 8) (st-bool (<= a b)))
        ((= n 9) (st-bool (>= a b)))
        ((= n 10) (st-bool (= a b)))
        ((= n 11) (st-bool (!= a b)))
        ((= n 12) (st-int (& a b)))
        ((= n 13) (st-int (| a b)))
        ((= n 14) (st-int (^ a b)))
        ((= n 15)
         (cond ((<= b -63) (st-int (if (< a 0) -1 0)))
               ((< b 0) (st-int (>> a (- 0 b))))
               ((> b 62) 0)
               (else (let ((r (<< a b))) (if (= (>> r b) a) (if (fits-int? r) (st-int r) 0) 0)))))
        ((= n 16) (if (= b 0) 0 (int-result (/ a b))))
        (else 0)))

; indice (1..) d'un élément indexable de `o`, ou 0 s'il est hors bornes
(define (indexed-slot o i)
  (if (imm? o)
      -1
      (let ((fixed (if (= (oop-fmt o) fmt-bytes) 0 (class-fixed (oop-class o)))))
        (if (and (int? i) (>= (int-val i) 1) (<= (int-val i) (- (oop-size o) fixed)))
            (+ fixed (- (int-val i) 1))
            -1))))

(define (put-int n)
  (if (< n 0)
      (begin (st-putc 45) (put-int (- 0 n)))
      (begin
        (if (>= n 10) (put-int (/ n 10)))
        (st-putc (+ 48 (mod n 10))))))

; résultat d'un groupe de primitives pour un numéro qui n'est pas le sien (voir run-prim-dispatch!)
(define prim-unknown -7777)

; primitives 1 à 24 (arithmétique, ==, class, size, at:, at:put:) : ni allocation ni point sûr,
; ni changement de contexte (chemin rapide de SEND_SPECIAL dans la boucle : 30-interp,
; special-inline!) ; 0 en échec ou pour un autre numéro
(define (run-prim-fast! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ((< n 20)
       (if (and (int? rcv) (int? (arg! argc 1)))
           (let ((r (prim-int n (int-val rcv) (int-val (arg! argc 1)))))
             (if r (prim-return! argc r) 0))
           0))
      ((= n 20) (prim-return! argc (st-bool (= rcv (arg! argc 1)))))
      ; 21-23 avec un argument de plus (miroirs, LiveObjectMirror>>primClassOf:, primBasicSizeOf:,
      ; primBasicAt:of:) : l'objet visé est cet argument, à qui rien n'est envoyé (un mandataire, 33-proxy)
      ((= n 21) (prim-return! argc (oop-class (if (= argc 1) (arg! argc 1) rcv))))
      ((= n 22)
       (let ((o (if (= argc 1) (arg! argc 1) rcv)))
         (if (imm? o)
             0
             (prim-return! argc (st-int (- (oop-size o) (if (= (oop-fmt o) fmt-bytes) 0 (class-fixed (oop-class o)))))))))
      ((= n 23)
       (let ((o (if (= argc 2) (arg! argc 2) rcv)))
         (let ((s (indexed-slot o (arg! argc 1))))
           (cond ((< s 0) 0)
                 ((= (oop-fmt o) fmt-bytes) (prim-return! argc (st-int (oop-byte-at o s))))
                 ((= (oop-fmt o) fmt-words) (prim-return! argc (st-int (oop-at o s))))
                 (else (prim-return! argc (oop-at o s)))))))
      ((= n 24)
       (let ((s (if (frozen? rcv) -1 (indexed-slot rcv (arg! argc 1)))) (v (arg! argc 2)))
         (if (>= s 0) (barrier! rcv))
         (cond ((< s 0) 0)
               ((= (oop-fmt rcv) fmt-bytes)
                (if (and (int? v) (>= (int-val v) 0) (<= (int-val v) 255))
                    (begin (oop-byte-at-put! rcv s (int-val v)) (prim-return! argc v))
                    0))
               ((= (oop-fmt rcv) fmt-words)
                (if (int? v) (begin (oop-at-put! rcv s (int-val v)) (prim-return! argc v)) 0))
               (else (oop-at-put! rcv s v) (prim-return! argc v)))))
      (else 0))))

(define (run-prim! n argc)
  (let ((rcv (arg! argc 0)))
    (case n
      ((0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24) (run-prim-fast! n argc))
      ((27 28 29)
       ; supprime le sélecteur de la pile et envoie
       (let ((sel (arg! argc 1)) (j 2))
         (while (<= j argc)
           (oop-at-put! ip-ctx (arg-slot argc (- j 1)) (arg! argc j))
           (set! j (+ j 1)))
         (set! ip-sp (- ip-sp 1))
         (send! sel (- argc 1) 0)
         1))
      ((40)
       (if (runtime-made-class? rcv)
           0
           (begin
             ; travail borné du GC seulement : sans place, échec (repli : collecte en Smalltalk)
             (if (gc-ensure-bounded! (+ 24 (* 8 (class-fixed rcv))))
                 (prim-return! argc (new-instance (arg! argc 0)))
                 0))))
      ((41)
       (let ((k (arg! argc 1)))
         (if (and (int? k) (>= (int-val k) 0) (< (int-val k) 1000000000) (not (runtime-made-class? rcv)))
             ; taille calculée avant tout point sûr (new-too-big? et gc-ensure! peuvent collecter :
             ; le receveur est relu ensuite)
             (let ((bytes (new-size-bytes rcv (int-val k))))
               (if (and budgets-on (alloc-over? bytes))
                   ; budget d'allocation d'un vat léger dépassé : refusée, VatQuotaError signalée
                   (begin (raise quota-vector) 0)
                   (cond ((new-too-big? bytes)
                          ; ne tiendrait pas dans le tas, même à sa taille maximale vide : la
                          ; primitive échoue (repli : erreur ordinaire), au lieu du tas plein fatal
                          0)
                         ; travail borné du GC seulement : sans place (ou sans bloc d'un seul tenant
                         ; pour un gros objet), échec ; le repli collecte en Smalltalk et refait l'essai
                         ((= (gc-ensure-bounded! bytes) 0) 0)
                         (else (prim-return! argc (new-sized (arg! argc 0) (int-val (arg! argc 1))))))))
             0)))
      ((50)
       (if (int? (arg! argc 1)) (begin (st-putc (int-val (arg! argc 1))) (prim-return! argc rcv)) 0))
      ((51)
       (if (int? (arg! argc 1)) (begin (put-int (int-val (arg! argc 1))) (prim-return! argc rcv)) 0))
      (else prim-unknown))))

; un objet de `bytes` octets ne tiendrait-il pas dans le tas ? (place libre, sinon après une
; collecte complète : la prim 41 est un point sûr) ; plus de young-max octets, l'objet va dans l'ancien
; tas : seule sa place libre compte (celle de l'eden ne lui sert pas ; gc-ensure! en fait ensuite un
; bloc d'un seul tenant, par compactage s'il le faut)
; taille en octets d'une instance de c à n éléments indexables (objet d'octets : n octets arrondis au
; mot, sinon n mots) ; compter n mots pour une chaîne refusait une chaîne de 512 Ko quand 2 Mo d'un
; seul tenant étaient libres
(define (new-size-bytes c n)
  (if (= (class-fmt c) fmt-bytes)
      (+ 24 (* 8 (>> (+ (class-fixed c) n 7) 3)))
      (+ 24 (* 8 (+ (class-fixed c) n)))))

(define (new-too-big? bytes)
  ; plus grand que l'ancien tas à sa taille maximale (sans collecte : la primitive n'en fait plus ;
  ; un objet qui tiendrait après une collecte passe par l'échec de gc-ensure-bounded! et le repli)
  (> bytes (- sth-max sth-base)))

(define (def-prim! c sel nargs n)
  (method-install! c (st-symbol sel) (make-prim-method nargs n (st-symbol sel) c)))

(define (install-prims!)
  (def-prim! cls-smallint "+" 1 1)
  (def-prim! cls-smallint "-" 1 2)
  (def-prim! cls-smallint "*" 1 3)
  (def-prim! cls-smallint "//" 1 4)
  (def-prim! cls-smallint "\\\\" 1 5)
  (def-prim! cls-smallint "<" 1 6)
  (def-prim! cls-smallint ">" 1 7)
  (def-prim! cls-smallint "<=" 1 8)
  (def-prim! cls-smallint ">=" 1 9)
  (def-prim! cls-smallint "=" 1 10)
  (def-prim! cls-smallint "~=" 1 11)
  (def-prim! cls-smallint "bitAnd:" 1 12)
  (def-prim! cls-smallint "bitOr:" 1 13)
  (def-prim! cls-smallint "bitXor:" 1 14)
  (def-prim! cls-smallint "bitShift:" 1 15)
  (def-prim! cls-smallint "quo:" 1 16)
  (def-prim! cls-object "==" 1 20)
  (def-prim! cls-object "class" 0 21)
  (def-prim! cls-object "basicSize" 0 22)
  (def-prim! cls-object "basicAt:" 1 23)
  (def-prim! cls-object "basicAt:put:" 2 24)
  (def-prim! cls-object "perform:" 1 27)
  (def-prim! cls-object "perform:with:" 2 28)
  (def-prim! cls-object "perform:with:with:" 3 29)
  (def-prim! cls-class "basicNew" 0 40)
  (def-prim! cls-class "basicNew:" 1 41)
  (def-prim! cls-object "primPutChar:" 1 50)
  (def-prim! cls-object "primPrintInt:" 1 51))
