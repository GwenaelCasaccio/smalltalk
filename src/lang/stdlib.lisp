; Bibliothèque standard, chargée avant le programme.

; --- allocation (bump, sans libération) : `n` octets arrondis à 8, renvoie 0 si le tas est épuisé
(define heap-ptr (heap-base))

(define (malloc n)
  (let ((n (& (+ n 7) -8)) (p heap-ptr))
    (if (> (+ p n) (heap-end))
        0
        (begin (set! heap-ptr (+ p n)) p))))

; --- numérique
(define (abs x) (if (< x 0) (- x) x))
(define (min a b) (if (< a b) a b))
(define (max a b) (if (> a b) a b))

; --- mémoire (copie `n` octets)
(define (memcpy dst src n)
  (let ((i 0))
    (while (< i n)
      (aset! u8 dst i (aref u8 src i))
      (set! i (+ i 1)))
    dst))

; --- chaînes d'octets (UTF-8) terminées par 0
(define (strlen s)
  (let ((n 0))
    (while (aref u8 s n) (set! n (+ n 1)))
    n))

(define (strcmp a b)
  (let ((i 0))
    (while (and (aref u8 a i) (= (aref u8 a i) (aref u8 b i)))
      (set! i (+ i 1)))
    (- (aref u8 a i) (aref u8 b i))))

; affiche chaque octet comme un entier
(define (print-str s)
  (let ((i 0))
    (while (aref u8 s i)
      (print (aref u8 s i))
      (set! i (+ i 1)))))

; écrit la chaîne comme texte
(define (put-str s)
  (let ((i 0))
    (while (aref u8 s i)
      (putchar (aref u8 s i))
      (set! i (+ i 1)))))

; --- listes chaînées (fin de liste = 0)
(define (cons a d)
  (let ((p (malloc 16)))
    (store p a)
    (store (+ p 8) d)
    p))
(define (car p) (load p))
(define (cdr p) (load (+ p 8)))

(define (list-length l)
  (let ((n 0))
    (while l
      (set! n (+ n 1))
      (set! l (cdr l)))
    n))
