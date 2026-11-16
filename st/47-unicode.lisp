; Unicode pour les String (octets UTF-8) et les Character (points de code) : décodage vérifié,
; casse simple, lettres. Primitives (groupe de 48-screen.lisp) : 252 String>>primUtf8Info:,
; 253 primCodePoints, 254 String class>>primFromCodePoints:, 255 String>>primUtf8Case:,
; 256 Character>>primUnicode:, 257 String>>primUtf8Reverse, 258 String>>primByteIndexOfCodePoint:,
; 259 String>>primCodePointAt:, 260 Character>>= (par valeur), 261 String>>primCharStep:by:
; (curseur : caractère suivant ou précédent, marques de largeur nulle comprises) ; largeur
; d'affichage : 155 et 156 (colonnes), 256 (k = 6).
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

; --- largeur d'affichage (colonnes d'un terminal, d'après EastAsianWidth et les marques
; combinantes ; approximation par blocs) : 0 marque combinante ou caractère de largeur nulle
; (ZWJ, sélecteurs de variante, BOM), 2 idéogrammes, kana, hangûl, pleine chasse, emoji, 1 sinon
(define (cp-in? c lo hi) (and (>= c lo) (<= c hi)))
(define (cp-width c)
  (cond ((< c 768) 1)
        ((< c 4352)
         (if (or (cp-in? c 768 879) (cp-in? c 1155 1161) (cp-in? c 1425 1469) (= c 1471) (cp-in? c 1473 1474)
                 (cp-in? c 1476 1477) (= c 1479) (cp-in? c 1552 1562) (cp-in? c 1611 1631) (= c 1648)
                 (cp-in? c 1750 1756) (cp-in? c 1759 1764) (cp-in? c 1767 1768) (cp-in? c 1770 1773)
                 (= c 3633) (cp-in? c 3636 3642) (cp-in? c 3655 3662))
             0 1))
        ((< c 4448) 2)
        ((< c 4608) 0)
        ((< c 8203) (if (or (cp-in? c 6832 6911) (cp-in? c 7616 7679)) 0 1))
        ((< c 8208) 0)
        ((< c 8986)
         (if (or (cp-in? c 8234 8238) (cp-in? c 8288 8292) (cp-in? c 8400 8447)) 0 1))
        ((< c 11904)
         (if (or (cp-in? c 8986 8987) (cp-in? c 9001 9002) (cp-in? c 9193 9196) (= c 9200) (= c 9203)
                 (cp-in? c 9725 9726) (cp-in? c 9748 9749) (cp-in? c 9800 9811) (= c 9855) (= c 9875)
                 (= c 9889) (cp-in? c 9898 9899) (cp-in? c 9917 9918) (cp-in? c 9924 9925) (= c 9934)
                 (= c 9940) (= c 9962) (cp-in? c 9970 9971) (= c 9973) (= c 9978) (= c 9981) (= c 9989)
                 (cp-in? c 9994 9995) (= c 10024) (= c 10060) (= c 10062) (cp-in? c 10067 10069) (= c 10071)
                 (cp-in? c 10133 10135) (= c 10160) (= c 10175) (cp-in? c 11035 11036) (= c 11088) (= c 11093))
             2 1))
        ((< c 12351) 2)
        ((= c 12351) 1)
        ((< c 42192) 2)
        ((< c 44032) (if (cp-in? c 43360 43391) 2 1))
        ((< c 55204) 2)
        ((< c 63744) 1)
        ((< c 64256) 2)
        ((< c 65024) 1)
        ((< c 65040) 0)
        ((< c 65050) 2)
        ((< c 65056) 1)
        ((< c 65072) 0)
        ((< c 65136) 2)
        ((= c 65279) 0)
        ((< c 65281) 1)
        ((< c 65377) 2)
        ((< c 65504) 1)
        ((< c 65511) 2)
        ((< c 94176) 1)
        ((< c 101632) (if (or (cp-in? c 94176 94180) (>= c 94208)) 2 1))
        ((< c 110592) 1)
        ((< c 111360) 2)
        ((< c 126980) 1)
        ((< c 131072)
         (if (or (= c 126980) (= c 127183) (= c 127374) (cp-in? c 127377 127386) (cp-in? c 127488 127490)
                 (cp-in? c 127504 127547) (cp-in? c 127552 127560) (cp-in? c 127568 127569) (cp-in? c 127584 127589)
                 (cp-in? c 127744 128591) (cp-in? c 128640 128767) (cp-in? c 128992 129003)
                 (cp-in? c 129280 129535) (cp-in? c 129648 129791))
             2 1))
        ((< c 262142) 2)
        ((< c 917504) 1)
        ((< c 917632) 0)
        ((< c 917760) 1)
        ((< c 918000) 0)
        (else 1)))

; largeur (colonnes) des n premiers octets de s
(define (u8-width-upto s n)
  (let ((i 0) (lim (min n (oop-size s))) (w 0))
    (while (< i lim)
      (let ((b (oop-byte-at s i)))
        (if (< b 128)
            (begin (set! w (+ w 1)) (set! i (+ i 1)))
            (begin (set! w (+ w (cp-width (u8-decode s i)))) (set! i u8-next)))))
    w))

; octet (0..) où commence le caractère affiché à la colonne col (0..) : un caractère large
; occupe deux colonnes (la seconde rend son début) ; les marques de largeur nulle restent avec
; le caractère qui les précède
(define (u8-byte-at-column s col)
  (let ((i 0) (n (oop-size s)) (c 0) (stop 0))
    (while (and (not stop) (< i n))
      (let ((b (oop-byte-at s i)))
        (let ((cp (if (< b 128) b (u8-decode s i))) (e (if (< b 128) (+ i 1) u8-next)))
          (let ((w (if (< b 128) 1 (cp-width cp))))
            (cond ((= w 0) (set! i e))
                  ((>= c col) (set! stop 1))
                  ((> (+ c w) col) (set! stop 1))
                  (else (set! c (+ c w)) (set! i e)))))))
    i))

; début du caractère précédent la position i (octets), en reculant aussi sur les marques de
; largeur nulle ; 0 au plus
(define (u8-prev-start s i)
  (let ((j (- i 1)))
    (if (< j 0)
        0
        (begin
          ; un point de code : jusqu'à 3 octets de continuation en arrière, vérifié en relisant
          (let ((k j) (back 0))
            (while (and (> k 0) (< back 3) (let ((b (oop-byte-at s k))) (and (>= b 128) (< b 192))))
              (set! k (- k 1))
              (set! back (+ back 1)))
            (u8-decode s k)
            (if (= u8-next i) (set! j k)))
          j))))

(define (u8-prev-char s i)
  (let ((p (u8-prev-start s i)))
    (while (and (> p 0) (= (cp-width (u8-decode s p)) 0))
      (set! p (u8-prev-start s p)))
    p))

; fin du caractère qui commence en i et des marques de largeur nulle qui le suivent
(define (u8-next-char s i)
  (let ((n (oop-size s)))
    (if (>= i n)
        n
        (begin
          (u8-decode s i)
          (let ((p u8-next) (go 1))
            (while (and go (< p n))
              (if (= (cp-width (u8-decode s p)) 0) (set! p u8-next) (set! go 0)))
            p)))))
