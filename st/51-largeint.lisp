; Grands entiers (plan des nombres, étape 5). LargePositiveInteger et LargeNegativeInteger (créées
; par om-init!) sont des objets d'octets : la magnitude, petit-boutiste, sans octet nul en tête, et
; toujours hors des SmallIntegers (un résultat qui tient redevient un SmallInteger : lg-make).
; Primitives génériques sur les magnitudes (337-341, groupe de 50-float.lisp) : le receveur et
; l'argument sont des entiers quelconques (SmallInteger ou grand), seule leur valeur absolue compte ;
; le signe du résultat est donné. Le reste (signes, division arrondie vers -infini, comparaisons,
; bits, conversions) est en Smalltalk (30-number.st). Chiffres de 8 bits : les calculs tiennent
; toujours dans un mot sans débordement.

(define cls-lpi 0)
(define cls-lni 0)

; taille d'un grand entier au plus (octets, ≈ 79 000 chiffres décimaux ; 10000 factorial en fait
; 15 Ko) : au-delà, la primitive échoue (« integer too large »). Une primitive n'est jamais
; préemptée et la multiplication est quadratique : la borne garde chaque opération sous la seconde.
(define lg-max 32768)

; tampons de travail (mémoire Lisp, agrandis au besoin ; un ancien tampon n'est pas rendu)
(define lg-cap 0)
(define lg-a 0)
(define lg-b 0)
(define lg-r 0)
(define lg-q 0)
(define lg-qn 0)
(define lg-rn 0)
(define lg-pneg 0)

(define (lg-ensure! n)
  (if (> (+ n 16) lg-cap)
      (let ((c (max (* 2 lg-cap) (+ n 1024))))
        (set! lg-a (xmalloc (+ c 16)))
        (set! lg-b (xmalloc (+ c 16)))
        (set! lg-q (xmalloc (+ c 16)))
        (set! lg-r (xmalloc (+ (* 2 c) 16)))
        (set! lg-cap c))))

(define (large? o) (and (ptr? o) (let ((c (load o))) (or (= c cls-lpi) (= c cls-lni)))))
(define (lg-int? o) (or (int? o) (large? o)))
(define (lg-neg? o) (if (int? o) (< (int-val o) 0) (= (load o) cls-lni)))
; octets de la magnitude (borne pour un SmallInteger : 8)
(define (lg-size o) (if (int? o) 8 (oop-size o)))

; magnitude de o dans buf → longueur sans octet nul en tête
(define (lg-load! o buf)
  (if (int? o)
      (let ((v (int-val o)) (n 0))
        ; |minVal| = 2^62 tient dans un mot
        (if (< v 0) (set! v (- 0 v)))
        (while (> v 0)
          (aset! u8 buf n (& v 255))
          (set! v (>> v 8))
          (set! n (+ n 1)))
        n)
      (let ((n (oop-size o)))
        (mem-copy! buf (+ o 24) n)
        (lg-trim buf n))))

(define (lg-trim buf n)
  (while (and (> n 0) (= (aref u8 buf (- n 1)) 0)) (set! n (- n 1)))
  n)

; la magnitude buf (n octets, sans zéro en tête) et le signe donnent-ils un SmallInteger ?
(define (lg-small? buf n neg)
  (or (< n 8)
      (and (= n 8)
           (or (< (aref u8 buf 7) 64)
               (and neg (= (aref u8 buf 7) 64)
                    (let ((i 0) (z 1))
                      (while (< i 7) (if (!= (aref u8 buf i) 0) (set! z 0)) (set! i (+ i 1)))
                      z))))))

; valeur (signée) d'une magnitude qui tient : accumulée avec son signe (-2^62 tient, 2^62 non)
(define (lg-small-val buf n neg)
  (let ((v 0) (i (- n 1)))
    (while (>= i 0)
      (set! v (if neg (- (* v 256) (aref u8 buf i)) (+ (* v 256) (aref u8 buf i))))
      (set! i (- i 1)))
    v))

; entier Smalltalk de la magnitude buf (n octets) et du signe, sans collecte (la place doit être
; là : `lg-room`) ; 0 si trop grand
(define (lg-make buf n neg)
  (let ((m (lg-trim buf n)))
    (cond ((lg-small? buf m neg) (st-int (lg-small-val buf m neg)))
          ((> m lg-max) 0)
          (else
           (let ((o (new-sized (if neg cls-lni cls-lpi) m)))
             (memcpy (+ o 24) buf m)
             ; une valeur : gelée (ses octets ne changent plus, elle passe telle quelle d'un vat à l'autre)
             (freeze! o)
             o)))))

(define (lg-room n) (+ 48 n))

; même chose avec la place réservée d'abord (point sûr : les tampons sont hors du tas)
(define (lg-result buf n neg)
  (if (> n lg-max)
      0
      (begin (gc-ensure! (lg-room n)) (lg-make buf n neg))))

; --- opérations sur les magnitudes. Addition et soustraction par chiffres de 32 bits (deux chiffres
; et la retenue tiennent dans un mot) ; quatre octets nuls posés après chaque magnitude.
(define (lg-pad! a na) (aset! u8 a na 0) (aset! u8 a (+ na 1) 0) (aset! u8 a (+ na 2) 0) (aset! u8 a (+ na 3) 0))
(define (lg-add! a na b nb r)
  (lg-pad! a na)
  (lg-pad! b nb)
  (let ((n (max na nb)) (i 0) (c 0))
    (while (< i n)
      (let ((s (+ c (if (< i na) (load u32 (+ a i)) 0) (if (< i nb) (load u32 (+ b i)) 0))))
        (store u32 (+ r i) (& s 4294967295))
        (set! c (>> s 32)))
      (set! i (+ i 4)))
    ; i : n arrondi au chiffre suivant (les octets de n à i - 1 sont ceux de la somme) ; retenue
    ; à l'octet i ; longueur sans octet nul en tête (lg-result compare à lg-max)
    (store u32 (+ r i) c)
    (lg-trim r (+ i 1))))

; a - b, a >= b
(define (lg-sub! a na b nb r)
  (lg-pad! a na)
  (lg-pad! b nb)
  (let ((i 0) (br 0))
    (while (< i na)
      (let ((s (- (load u32 (+ a i)) (if (< i nb) (load u32 (+ b i)) 0) br)))
        (if (< s 0) (begin (set! s (+ s 4294967296)) (set! br 1)) (set! br 0))
        (store u32 (+ r i) s))
      (set! i (+ i 4)))
    na))

(define (lg-cmp a na b nb)
  (if (!= na nb)
      (if (< na nb) -1 1)
      (let ((i (- na 1)) (r 0))
        (while (and (= r 0) (>= i 0))
          (let ((x (aref u8 a i)) (y (aref u8 b i)))
            (if (!= x y) (set! r (if (< x y) -1 1))))
          (set! i (- i 1)))
        r)))

; produit des magnitudes par chiffres de 16 bits (un produit plus deux chiffres et la retenue
; tiennent dans un mot) : quatre fois moins de produits qu'en octets. Un octet nul est posé après
; chaque magnitude (un nombre impair d'octets lit un dernier chiffre complet).
(define (lg-mul! a na b nb r)
  (aset! u8 a na 0)
  (aset! u8 b nb 0)
  (let ((ae (+ a (* 2 (/ (+ na 1) 2)))) (be (+ b (* 2 (/ (+ nb 1) 2)))) (ap a) (p r))
    (mem-fill! r (+ (/ (+ na nb) 8) 2) 0)
    (while (< ap ae)
      (let ((x (load u16 ap)))
        (if (!= x 0)
            (let ((q p) (bp b) (c 0))
              (while (< bp be)
                (let ((t (+ (load u16 q) (* x (load u16 bp)) c)))
                  (store u16 q (& t 65535))
                  (set! c (>> t 16)))
                (set! q (+ q 2))
                (set! bp (+ bp 2)))
              (store u16 q c))))
      (set! ap (+ ap 2))
      (set! p (+ p 2)))
    (+ na nb)))

; travail d'une multiplication en produits de chiffres de 16 bits : au-delà de lg-mul-work, la
; primitive échoue et son code de repli découpe (Karatsuba, 30-number.st : même résultat, chaque
; appel de la primitive borné) ; 30 000 produits ≈ 1 million d'instructions, une tranche de 10 ms
(define lg-mul-work 30000)
(define (lg-mul-cost na nb) (* (/ (+ na 1) 2) (/ (+ nb 1) 2)))

; a / b (b non nul) : quotient dans lg-q (lg-qn octets), reste dans lg-r (lg-rn octets) ;
; a (lg-a) et b (lg-b) sont abîmés
(define (lg-divmod! a na b nb)
  (cond
    ((< na nb)
     (set! lg-qn 0)
     (mem-copy! lg-r a na)
     (set! lg-rn na))
    ((<= nb 6)
     ; division courte : le reste reste sous 2^48, rem * 256 + octet sous 2^56
     (let ((d (lg-small-val b nb 0)) (rem 0) (i (- na 1)))
       (while (>= i 0)
         (let ((cur (+ (* rem 256) (aref u8 a i))))
           (let ((qd (/ cur d)))
             (aset! u8 lg-q i qd)
             (set! rem (- cur (* qd d)))))
         (set! i (- i 1)))
       (set! lg-qn na)
       (let ((n 0))
         (while (> rem 0)
           (aset! u8 lg-r n (& rem 255))
           (set! rem (>> rem 8))
           (set! n (+ n 1)))
         (set! lg-rn n))))
    (else (lg-knuth! a na b nb))))

; algorithme D de Knuth en base 65536 (chiffres de 16 bits : quatre fois moins d'opérations qu'en
; octets ; nb > 6, donc au moins 4 chiffres). Octets nuls posés après les magnitudes.
(define (h16 p i) (load u16 (+ p (* 2 i))))
(define (h16! p i x) (store u16 (+ p (* 2 i)) x))
(define (lg-knuth! u na v nb)
  (aset! u8 u na 0) (aset! u8 u (+ na 1) 0) (aset! u8 u (+ na 2) 0) (aset! u8 u (+ na 3) 0)
  (aset! u8 v nb 0)
  (let ((m (/ (+ na 1) 2)) (n (/ (+ nb 1) 2)) (s 0))
    (let ((t (h16 v (- n 1))))
      (while (< t 32768) (set! t (* t 2)) (set! s (+ s 1))))
    ; v et u décalés de s bits (en place, du haut vers le bas) ; u gagne un chiffre
    (let ((i (- n 1)))
      (while (> i 0)
        (h16! v i (& (| (<< (h16 v i) s) (>> (h16 v (- i 1)) (- 16 s))) 65535))
        (set! i (- i 1)))
      (h16! v 0 (& (<< (h16 v 0) s) 65535)))
    (h16! u m (>> (h16 u (- m 1)) (- 16 s)))
    (let ((i (- m 1)))
      (while (> i 0)
        (h16! u i (& (| (<< (h16 u i) s) (>> (h16 u (- i 1)) (- 16 s))) 65535))
        (set! i (- i 1)))
      (h16! u 0 (& (<< (h16 u 0) s) 65535)))
    (let ((j (- m n)) (v1 (h16 v (- n 1))) (v2 (h16 v (- n 2))))
      (set! lg-qn (* 2 (+ j 1)))
      (while (>= j 0)
        (let ((num (+ (* (h16 u (+ j n)) 65536) (h16 u (+ j n -1)))))
          (let ((qhat (/ num v1)) (go 1))
            (let ((rhat (- num (* qhat v1))))
              (while go
                (if (or (>= qhat 65536) (> (* qhat v2) (+ (* rhat 65536) (h16 u (+ j n -2)))))
                    (begin
                      (set! qhat (- qhat 1))
                      (set! rhat (+ rhat v1))
                      (if (>= rhat 65536) (set! go 0)))
                    (set! go 0))))
            ; u[j .. j+n] -= qhat * v
            (let ((up (+ u (* 2 j))) (vp v) (ve (+ v (* 2 n))) (carry 0) (br 0))
              (while (< vp ve)
                (let ((p (+ (* qhat (load u16 vp)) carry)))
                  (set! carry (>> p 16))
                  (let ((d (- (load u16 up) (& p 65535) br)))
                    (if (< d 0) (begin (set! d (+ d 65536)) (set! br 1)) (set! br 0))
                    (store u16 up d)))
                (set! up (+ up 2))
                (set! vp (+ vp 2)))
              (let ((d (- (load u16 up) carry br)))
                (if (< d 0)
                    ; qhat était trop grand d'un : on rajoute v
                    (let ((k 0) (c 0))
                      (store u16 up (& (+ d 65536) 65535))
                      (set! qhat (- qhat 1))
                      (while (< k n)
                        (let ((sm (+ (h16 u (+ k j)) (h16 v k) c)))
                          (h16! u (+ k j) (& sm 65535))
                          (set! c (>> sm 16)))
                        (set! k (+ k 1)))
                      (h16! u (+ j n) (& (+ (h16 u (+ j n)) c) 65535)))
                    (store u16 up d))))
            (h16! lg-q j qhat)))
        (set! j (- j 1))))
    ; reste = u[0 .. n-1] décalé de s bits vers la droite
    (let ((i 0))
      (while (< i (- n 1))
        (h16! lg-r i (& (| (>> (h16 u i) s) (<< (h16 u (+ i 1)) (- 16 s))) 65535))
        (set! i (+ i 1)))
      (h16! lg-r (- n 1) (>> (h16 u (- n 1)) s)))
    (set! lg-rn (* 2 n))))

; travail d'une division : chiffres du quotient (en 16 bits) au plus max(2, lg-div-work / chiffres du
; diviseur), ≈ 1 million d'instructions (un peu plus pour un diviseur de plus de 20 Ko : deux
; chiffres de quotient passent toujours) ; au-delà, la primitive échoue et son repli divise par
; tranches (30-number.st)
(define lg-div-work 20000)
(define (lg-div-too-long? na nb)
  (let ((n (/ (+ nb 1) 2)))
    (and (> nb 6) (> (+ (- (/ (+ na 1) 2) n) 1) (max 2 (/ lg-div-work n))))))
; écriture : au-delà de lg-print-max octets, la primitive échoue et son repli divise pour régner
(define lg-print-max 512)
; lecture : au-delà de lg-read-max caractères, même chose
(define lg-read-max 1200)

; --- texte. Les chiffres vont par paquets de lg-chunk-digits (base^c < 2^47 : un paquet fois un
; octet tient dans un mot) : lecture et écriture en O(n²/c) au lieu de O(n²).
(define (lg-chunk-digits base)
  (let ((c 0) (p 1))
    (while (< (* p base) 140737488355328) (set! p (* p base)) (set! c (+ c 1)))
    c))
(define (lg-pow base c)
  (let ((p 1)) (while (> c 0) (set! p (* p base)) (set! c (- c 1))) p))

; magnitude a (n octets) * m + d (m, d < 2^47) en place → nouvelle longueur
(define (lg-mul-add! a n m d)
  (let ((k 0) (c d))
    (while (< k n)
      (let ((t (+ (* (aref u8 a k) m) c)))
        (aset! u8 a k (& t 255))
        (set! c (>> t 8)))
      (set! k (+ k 1)))
    (while (> c 0)
      (aset! u8 a n (& c 255))
      (set! c (>> c 8))
      (set! n (+ n 1)))
    n))

; chiffres (0-9 A-Z a-z) en base 2 à 36 → magnitude dans lg-a (rend sa longueur, ou -1 si un
; chiffre est invalide) ; signe `-` en tête noté dans lg-pneg
(define (lg-parse! s len base)
  (lg-ensure! len)
  (set! lg-pneg 0)
  (let ((i 0) (n 0) (ok 1) (c (lg-chunk-digits base)) (acc 0) (k 0))
    (if (and (> len 0) (= (aref u8 s 0) 45)) (begin (set! lg-pneg 1) (set! i 1)))
    (if (>= i len) (set! ok 0))
    (while (and ok (< i len))
      (let ((d (digit-value (aref u8 s i))))
        (if (>= d base)
            (set! ok 0)
            (begin
              (set! acc (+ (* acc base) d))
              (set! k (+ k 1))
              (if (= k c)
                  (begin (set! n (lg-mul-add! lg-a n (lg-pow base c) acc)) (set! acc 0) (set! k 0))))))
      (set! i (+ i 1)))
    (if (> k 0) (set! n (lg-mul-add! lg-a n (lg-pow base k) acc)))
    (if ok n -1)))

; chiffres de la magnitude lg-a (n octets, abîmée) en base `base`, à l'envers dans lg-r → nombre
(define (lg-digits! n base)
  (let ((k 0) (c (lg-chunk-digits base)))
    (let ((d (lg-pow base c)))
      (while (> n 0)
        (let ((rem 0) (i (- n 1)))
          (while (>= i 0)
            (let ((cur (+ (* rem 256) (aref u8 lg-a i))))
              (let ((qd (/ cur d)))
                (aset! u8 lg-a i qd)
                (set! rem (- cur (* qd d)))))
            (set! i (- i 1)))
          (let ((j 0))
            (while (< j c)
              (let ((x (- rem (* (/ rem base) base))))
                (aset! u8 lg-r k (if (< x 10) (+ 48 x) (+ 55 x)))
                (set! rem (/ rem base))
                (set! k (+ k 1)))
              (set! j (+ j 1))))
          (set! n (lg-trim lg-a n)))))
    ; zéros du dernier paquet (en tête du nombre)
    (while (and (> k 1) (= (aref u8 lg-r (- k 1)) 48)) (set! k (- k 1)))
    (if (= k 0) (begin (aset! u8 lg-r 0 48) (set! k 1)))
    k))

; écriture décimale (ou en base b) d'un grand entier dans un sbuf (parse-dump)
(define (lg-put-text! sb text base)
  ; place des chiffres réservée d'abord : agrandir les tampons ensuite perdrait la magnitude
  (lg-ensure! (* 8 (+ (strlen text) 2)))
  (let ((n (lg-parse! text (strlen text) base)))
    (let ((neg lg-pneg))
      (let ((k (lg-digits! n 10)))
        (if neg (sb-putc! sb 45))
        (while (> k 0) (set! k (- k 1)) (sb-putc! sb (aref u8 lg-r k)))))))

; littéral du compilateur (texte du lexer, base) → entier, sans collecte
(define (lg-literal text base)
  (let ((n (lg-parse! text (strlen text) base)))
    (lg-make lg-a n lg-pneg)))

; place que prend le littéral (oracle des jetons, prim 232)
(define (lg-literal-room text) (lg-room (strlen text)))

; Integer>>printString: base pour un grand entier
(define (lg-print-string o base)
  (let ((sz (oop-size o)))
    (lg-ensure! (* 8 (+ sz 1)))
    (let ((n (lg-load! o lg-a)) (neg (lg-neg? o)))
      (let ((k (lg-digits! n base)))
        (gc-ensure! (+ 48 k))
        (let ((s (oop-alloc cls-string fmt-bytes (+ k (if neg 1 0)))) (i 0) (p 0))
          (if neg (begin (store u8 (+ s 24) 45) (set! p 1)))
          (while (< i k)
            (store u8 (+ s 24 p i) (aref u8 lg-r (- k i 1)))
            (set! i (+ i 1)))
          s)))))

; Integer class>>readFrom:radix: au-delà des SmallIntegers (texte valide déjà vérifié) ; 0 si trop
; grand (la primitive échoue)
(define (lg-read s base)
  (let ((len (oop-size s)))
    (lg-ensure! len)
    (let ((n (lg-parse! (+ s 24) len base)))
      (if (< n 0) st-nil (lg-result lg-a n lg-pneg)))))

; --- primitives 337-341 (Integer) : primDigitAdd: b negative: s, primDigitSubtract:negative:
; (|a| - |b|, |a| >= |b|), primDigitMultiply:negative:, primDigitDivide:negative: (→ {quotient
; du signe donné. reste du signe du receveur}), primDigitCompare: (-1 0 1 des magnitudes)
(define (lg-prim! n argc)
  (let ((a (arg! argc 0)) (b (arg! argc 1)) (s (if (= n 341) st-false (arg! argc 2))))
    (if (not (and (lg-int? a) (lg-int? b) (or (= s st-true) (= s st-false))))
        0
        (let ((neg (= s st-true)) (aneg (lg-neg? a)))
          (lg-ensure! (+ (lg-size a) (lg-size b) 8))
          (let ((na (lg-load! a lg-a)) (nb (lg-load! b lg-b)))
            (cond
              ((and (or (= n 337) (= n 339)) (> (if (= n 337) (+ (max na nb) 1) (+ na nb)) lg-max)) 0)
              ((and (= n 339) (> (lg-mul-cost na nb) lg-mul-work)) 0)
              ((= n 337)
               (let ((r (lg-result lg-r (lg-add! lg-a na lg-b nb lg-r) neg)))
                 (if r (prim-return! argc r) 0)))
              ((= n 338)
               (if (< (lg-cmp lg-a na lg-b nb) 0)
                   0
                   (let ((r (lg-result lg-r (lg-sub! lg-a na lg-b nb lg-r) neg)))
                     (if r (prim-return! argc r) 0))))
              ((= n 339)
               (let ((r (lg-result lg-r (lg-mul! lg-a na lg-b nb lg-r) neg)))
                 (if r (prim-return! argc r) 0)))
              ((= n 340)
               (if (or (= nb 0) (lg-div-too-long? na nb))
                   0
                   (begin
                     (lg-divmod! lg-a na lg-b nb)
                     ; une seule réserve pour le quotient, le reste et le tableau (une collecte
                     ; entre deux allocations déplacerait le premier objet)
                     (gc-ensure! (+ (lg-room lg-qn) (lg-room lg-rn) 64))
                     (let ((q (lg-make lg-q lg-qn neg)))
                       (let ((r (lg-make lg-r lg-rn aneg)))
                         (if (and q r)
                             (let ((arr (array-new 2)))
                               (oop-at-put! arr 0 q)
                               (oop-at-put! arr 1 r)
                               (prim-return! argc arr))
                             0))))))
              (else (prim-return! argc (st-int (lg-cmp lg-a na lg-b nb))))))))))
