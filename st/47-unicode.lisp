; Unicode pour les String (octets UTF-8) et les Character (points de code) : décodage vérifié,
; casse simple, lettres. Primitives (groupe de 48-screen.lisp) : 252 String>>primUtf8Info:,
; 253 primCodePoints, 254 String class>>primFromCodePoints:, 255 String>>primUtf8Case:,
; 256 Character>>primUnicode:, 257 String>>primUtf8Reverse, 258 String>>primByteIndexOfCodePoint:,
; 259 String>>primCodePointAt:, 260 Character>>= (par valeur).
; La casse ne change jamais la longueur UTF-8 d'un caractère (seules les paires de même longueur
; sont prises : ASCII, Latin-1, Latin étendu A, grec, cyrillique ; pas ı İ ſ) : une chaîne passée en
; minuscules garde la position de chaque caractère.

; point de code de la séquence qui commence à l'octet i de s (objet d'octets, i < taille) ;
; u8-next = octet suivant ; une séquence invalide (octet de continuation seul, tronquée, trop
; longue, demi-codet, au-delà de U+10FFFF) rend son premier octet et u8-next = i + 1
(define u8-next 0)
(define (u8-decode s i) (u8-decode-raw (+ s 24) (oop-size s) i))

; idem sur les n octets à l'adresse p (texte d'un source : lexer)
(define (u8-decode-raw p n i)
  (let ((b (load u8 (+ p i))))
    (let ((k (cond ((< b 128) 0) ((< b 194) -1) ((< b 224) 1) ((< b 240) 2) ((< b 245) 3) (else -1))))
      (set! u8-next (+ i 1))
      (if (<= k 0)
          b
          (if (>= (+ i k) n)
              b
              (let ((c (& b (cond ((= k 1) 31) ((= k 2) 15) (else 7)))) (j 1) (ok 1))
                (while (and ok (<= j k))
                  (let ((d (load u8 (+ p i j))))
                    (if (and (>= d 128) (< d 192))
                        (set! c (| (<< c 6) (& d 63)))
                        (set! ok 0)))
                  (set! j (+ j 1)))
                (if (and ok (or (and (= k 2) (< c 2048)) (and (= k 3) (< c 65536))
                                (and (>= c 55296) (< c 57344)) (> c 1114111)))
                    (set! ok 0))
                (if ok (begin (set! u8-next (+ i k 1)) c) b)))))))

; longueur UTF-8 d'un point de code valide
(define (u8-size c) (cond ((< c 128) 1) ((< c 2048) 2) ((< c 65536) 3) (else 4)))

; écrit le point de code c à l'adresse p (u8-size c octets)
(define (u8-store! p c)
  (cond ((< c 128) (store u8 p c))
        ((< c 2048) (store u8 p (| 192 (>> c 6))) (store u8 (+ p 1) (| 128 (& c 63))))
        ((< c 65536) (store u8 p (| 224 (>> c 12))) (store u8 (+ p 1) (| 128 (& (>> c 6) 63)))
                     (store u8 (+ p 2) (| 128 (& c 63))))
        (else (store u8 p (| 240 (>> c 18))) (store u8 (+ p 1) (| 128 (& (>> c 12) 63)))
              (store u8 (+ p 2) (| 128 (& (>> c 6) 63))) (store u8 (+ p 3) (| 128 (& c 63))))))

(define (cp-valid? c) (and (>= c 0) (<= c 1114111) (or (< c 55296) (>= c 57344))))

; Latin étendu A (U+0100-U+017F) : paires majuscule paire / minuscule impaire, ou l'inverse
(define (cp-even-pairs? c)
  (or (and (>= c 256) (<= c 303)) (and (>= c 306) (<= c 311)) (and (>= c 330) (<= c 375))))
(define (cp-odd-pairs? c) (or (and (>= c 313) (<= c 328)) (and (>= c 377) (<= c 382))))

(define (cp-lower c)
  (cond ((< c 65) c)
        ((<= c 90) (+ c 32))
        ((< c 192) c)
        ((<= c 222) (if (= c 215) c (+ c 32)))
        ((< c 256) c)
        ((< c 384)
         (cond ((= c 376) 255)
               ((cp-even-pairs? c) (if (= (& c 1) 0) (+ c 1) c))
               ((cp-odd-pairs? c) (if (= (& c 1) 1) (+ c 1) c))
               (else c)))
        ((< c 902) c)
        ((= c 902) 940)
        ((and (>= c 904) (<= c 906)) (+ c 37))
        ((= c 908) 972)
        ((and (>= c 910) (<= c 911)) (+ c 63))
        ((and (>= c 913) (<= c 937)) (if (= c 930) c (+ c 32)))
        ((< c 1024) c)
        ((< c 1040) (+ c 80))
        ((< c 1072) (+ c 32))
        (else c)))

(define (cp-upper c)
  (cond ((< c 97) c)
        ((<= c 122) (- c 32))
        ((< c 224) c)
        ((<= c 254) (if (= c 247) c (- c 32)))
        ((= c 255) 376)
        ((< c 256) c)
        ((< c 384)
         (cond ((cp-even-pairs? c) (if (= (& c 1) 1) (- c 1) c))
               ((cp-odd-pairs? c) (if (= (& c 1) 0) (- c 1) c))
               (else c)))
        ((< c 940) c)
        ((= c 940) 902)
        ((and (>= c 941) (<= c 943)) (- c 37))
        ((= c 962) 931)
        ((and (>= c 945) (<= c 969)) (- c 32))
        ((= c 972) 908)
        ((and (>= c 973) (<= c 974)) (- c 63))
        ((< c 1072) c)
        ((< c 1104) (- c 32))
        ((< c 1120) (- c 80))
        (else c)))

; minuscules sans majuscule de même longueur : ß ĸ ŉ ı ſ ª º µ
(define (cp-lower-only? c)
  (or (= c 223) (= c 312) (= c 329) (= c 305) (= c 383) (= c 170) (= c 186) (= c 181)))

(define (cp-is-upper? c) (!= (cp-lower c) c))
(define (cp-is-lower? c) (or (!= (cp-upper c) c) (cp-lower-only? c)))

; lettre (approximation par blocs : latin, grec, cyrillique, arménien, hébreu, arabe, kana,
; idéogrammes CJC, hangûl)
(define (cp-letter? c)
  (cond ((< c 128) (or (and (>= c 65) (<= c 90)) (and (>= c 97) (<= c 122))))
        ((< c 256) (or (= c 170) (= c 181) (= c 186) (and (>= c 192) (!= c 215) (!= c 247))))
        ((< c 688) 1)
        ((< c 902) 0)
        ((< c 1024) (and (!= c 903) (!= c 1014)))
        ((< c 1154) 1)
        ((< c 1162) 0)
        ((< c 1328) 1)
        ((< c 1329) 0)
        ((<= c 1366) 1)
        ((and (>= c 1377) (<= c 1415)) 1)
        ((and (>= c 1488) (<= c 1514)) 1)
        ((and (>= c 1568) (<= c 1610)) 1)
        ((and (>= c 7680) (<= c 8188)) 1)
        ((and (>= c 12353) (<= c 12438)) 1)
        ((and (>= c 12449) (<= c 12538)) 1)
        ((and (>= c 13312) (<= c 19903)) 1)
        ((and (>= c 19968) (<= c 40959)) 1)
        ((and (>= c 44032) (<= c 55203)) 1)
        ((and (>= c 63744) (<= c 64255)) 1)
        (else 0)))

; nombre de points de code de s (séquences invalides : un par octet)
(define (u8-count s)
  (let ((i 0) (n (oop-size s)) (k 0))
    (while (< i n)
      (if (< (oop-byte-at s i) 128) (set! i (+ i 1)) (begin (u8-decode s i) (set! i u8-next)))
      (set! k (+ k 1)))
    k))

; UTF-8 valide d'un bout à l'autre
(define (u8-valid? s)
  (let ((i 0) (n (oop-size s)) (ok 1))
    (while (and ok (< i n))
      (if (< (oop-byte-at s i) 128)
          (set! i (+ i 1))
          (begin
            (u8-decode s i)
            (if (= u8-next (+ i 1)) (set! ok 0))
            (set! i u8-next))))
    ok))

(define (u8-ascii? s)
  (let ((i 0) (n (oop-size s)) (ok 1))
    (while (and ok (< i n))
      (if (>= (oop-byte-at s i) 128) (set! ok 0))
      (set! i (+ i 1)))
    ok))

; octet (0..) du début du point de code d'indice k (0..) ; la taille si k dépasse
(define (u8-byte-index s k)
  (let ((i 0) (n (oop-size s)) (j 0))
    (while (and (< i n) (< j k))
      (if (< (oop-byte-at s i) 128) (set! i (+ i 1)) (begin (u8-decode s i) (set! i u8-next)))
      (set! j (+ j 1)))
    i))

; minuscules (k = 2) ou majuscules (k = 1) de s dans d (même taille) ; octets invalides recopiés
(define (u8-case-into! s d k)
  (let ((i 0) (n (oop-size s)))
    (while (< i n)
      (let ((b (oop-byte-at s i)))
        (if (< b 128)
            (begin
              (oop-byte-at-put! d i (if (= k 1) (cp-upper b) (cp-lower b)))
              (set! i (+ i 1)))
            (let ((c (u8-decode s i)) (e u8-next))
              (if (= e (+ i 1))
                  (oop-byte-at-put! d i b)
                  (u8-store! (+ d 24 i) (if (= k 1) (cp-upper c) (cp-lower c))))
              (set! i e)))))))

; points de code de s en ordre inverse dans d (même taille) ; octets invalides : un par un
(define (u8-reverse-into! s d)
  (let ((i 0) (n (oop-size s)))
    (while (< i n)
      (u8-decode s i)
      (let ((e u8-next))
        (mem-copy! (+ d 24 (- n e)) (+ s 24 i) (- e i))
        (set! i e)))))

; position (1..) de b (m octets) dans a (n octets) sans tenir compte de la casse (points de code,
; casse simple), 0 si absente
(define (ci-find-u a b)
  (let ((n (oop-size a)) (m (oop-size b)) (i 0) (found 0))
    (while (and (= found 0) (<= (+ i m) n))
      (let ((p i) (q 0) (ok 1))
        (while (and ok (< q m))
          (if (>= p n)
              (set! ok 0)
              (let ((x (u8-decode a p)) (pn u8-next))
                (let ((y (u8-decode b q)) (qn u8-next))
                  (if (= (cp-lower x) (cp-lower y)) (begin (set! p pn) (set! q qn)) (set! ok 0))))))
        (if ok (set! found (+ i 1))))
      ; début suivant : au prochain caractère
      (u8-decode a i)
      (set! i u8-next))
    found))
