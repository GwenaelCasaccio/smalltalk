; Propriétés des structures du prélude (plan des tests Lisp, étape 6b) : vec, table de hachage
; comparée à un modèle simple, tampons de chaînes et écriture des entiers

; une propriété tourne des centaines de fois : elle rend ce qu'elle alloue
(define (vec-free! v) (free (vec-data v)) (free v))
(define (hash-free! h) (free (htab-keys h)) (free (htab-vals h)) (free (htab-hashes h)) (free h))

; vec : ce qu'on empile se relit dans l'ordre, et se dépile à l'envers
(define (push-pop-ok xs)
  (let ((v (vec-new)) (i 0) (ok 1))
    (while (< i (vec-len xs)) (vec-push! v (vec-get xs i)) (set! i (+ i 1)))
    (if (!= (vec-len v) (vec-len xs)) (set! ok 0))
    (set! i 0)
    (while (< i (vec-len xs))
      (if (!= (vec-get v i) (vec-get xs i)) (set! ok 0))
      (set! i (+ i 1)))
    (while (> i 0)
      (set! i (- i 1))
      (if (!= (vec-pop! v) (vec-get xs i)) (set! ok 0)))
    (if (!= (vec-len v) 0) (set! ok 0))
    (vec-free! v)
    ok))

(define (test-vec-push-pop)
  (expect-property (gen-vec (gen-int -9223372036854775808 9223372036854775807) 200) push-pop-ok))

; table de hachage (clés entières) : une suite d'opérations (k > 0 : mettre k -> k * 3 ; k < 0 :
; retirer -k) donne le même contenu qu'un tableau indexé par la clé
(define model (xmalloc (* 8 41)))
(define (hash-model-ok ops)
  (let ((h (hash-new 0)) (i 0) (k 0) (ok 1) (n 0))
    (mem-fill! model 41 0)
    (while (< i (vec-len ops))
      (set! k (vec-get ops i))
      (cond ((> k 0) (hash-put! h k (* k 3)) (aset! model k (* k 3)))
            ((< k 0)
             (if (!= (hash-remove! h (- 0 k)) (if (aref model (- 0 k)) 1 0)) (set! ok 0))
             (aset! model (- 0 k) 0)))
      (set! i (+ i 1)))
    (set! k 1)
    (while (<= k 40)
      (if (!= (hash-get h k) (aref model k)) (set! ok 0))
      (if (!= (hash-has h k) (!= (aref model k) 0)) (set! ok 0))
      (if (aref model k) (set! n (+ n 1)))
      (set! k (+ k 1)))
    (if (!= (hash-count h) n) (set! ok 0))
    (hash-free! h)
    ok))

(define (test-hash-table-matches-a-model)
  (expect-property (gen-vec (gen-int -40 40) 300) hash-model-ok))

; table de hachage (clés chaînes) : chaque chaîne mise se retrouve, même par une copie
(define (string-keys-ok keys)
  (let ((h (hash-new 1)) (i 0) (ok 1) (c 0))
    (while (< i (vec-len keys))
      (hash-put! h (vec-get keys i) i)
      (set! i (+ i 1)))
    (set! i 0)
    (while (< i (vec-len keys))
      (set! c (strdup (vec-get keys i)))
      (if (not (hash-has h c)) (set! ok 0))
      (free c)
      (set! i (+ i 1)))
    (hash-free! h)
    ok))

(define (test-hash-table-string-keys)
  (expect-property (gen-vec (gen-string 6) 100) string-keys-ok))

; tampon de chaîne : les morceaux mis bout à bout donnent la longueur et le texte attendus
(define (sb-concat-ok parts)
  (let ((b (sb-new)) (i 0) (n 0) (p 0) (ok 1))
    (while (< i (vec-len parts))
      (sb-puts! b (vec-get parts i))
      (set! n (+ n (str-len (vec-get parts i))))
      (set! i (+ i 1)))
    (if (!= (sb-len b) n) (set! ok 0))
    (set! i 0)
    (while (< i (vec-len parts))
      (if (!= (mem-cmp (+ (sb-str b) p) (vec-get parts i) (str-len (vec-get parts i))) 0) (set! ok 0))
      (set! p (+ p (str-len (vec-get parts i))))
      (set! i (+ i 1)))
    (sb-free! b)
    ok))

(define (test-sb-concatenation)
  (expect-property (gen-vec (gen-string 20) 50) sb-concat-ok))

; écriture décimale d'un entier : relue chiffre par chiffre, elle redonne l'entier (bornes comprises)
(define (read-decimal s)
  (let ((neg (= (load u8 s) 45)) (i 0) (v 0))
    (if neg (set! i 1))
    (while (!= (load u8 (+ s i)) 0)
      ; accumulé en négatif : -9223372036854775808 se relit sans dépassement
      (set! v (- (* v 10) (- (load u8 (+ s i)) 48)))
      (set! i (+ i 1)))
    (if neg v (- 0 v))))

(define (decimal-ok n)
  (let ((b (sb-new)) (ok 0))
    (sb-int! b n)
    (sb-putc! b 0)
    (set! ok (= (read-decimal (sb-str b)) n))
    (sb-free! b)
    ok))

(define (test-decimal-round-trip)
  (expect-property (gen-int -9223372036854775808 9223372036854775807) decimal-ok))

; les générateurs : mêmes valeurs pour la même graine et le même test, dans l'intervalle
(define (in-range-ok n) (and (>= n -3) (<= n 5)))
(define (short-ok s) (<= (str-len s) 4))
(define (test-generators-stay-in-bounds)
  (expect-property (gen-int -3 5) in-range-ok)
  (expect-property (gen-string 4) short-ok))
