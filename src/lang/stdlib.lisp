; Bibliothèque standard, chargée avant le programme.

; --- allocation (bump, sans libération) : `n` octets arrondis à 8, renvoie 0 si le tas est épuisé
(define heap-ptr (heap-base))

(define (malloc n)
  (let ((n (& (+ n 7) -8)) (p heap-ptr))
    (if (> (+ p n) (heap-end))
        0
        (begin (set! heap-ptr (+ p n)) p))))

; comme malloc, mais arrête le programme (trap 2) si la mémoire manque : pour les structures de la
; bibliothèque, qui ne testent pas le résultat (un 0 ferait écrire sur les globales)
(define (xmalloc n)
  (let ((p (malloc n)))
    (if (= p 0) (trap 2))
    p))

; --- numérique
(define (abs x) (if (< x 0) (- x) x))
(define (min a b) (if (< a b) a b))
(define (max a b) (if (> a b) a b))

; --- atomiques (mot de 64 bits aligné) : rendent l'ancienne valeur
(define (atomic-inc! p) (atomic-add! p 1))
(define (atomic-dec! p) (atomic-add! p -1))

; --- mémoire (copie `n` octets)
(define (memcpy dst src n)
  (if (> n 0) (mem-copy! dst src n))
  dst)

; --- chaînes d'octets (UTF-8) terminées par 0
(define (strlen s) (str-len s))

; différence des premiers octets qui diffèrent (0 si égales)
(define (strcmp a b)
  (let ((la (str-len a)) (lb (str-len b)))
    (mem-cmp a b (+ (if (< la lb) la lb) 1))))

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
  (let ((p (xmalloc 16)))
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

; --- tests : affiche attendu/obtenu puis déclenche `trap 1` si différents
(define (check-eq actual expected)
  (if (= actual expected)
      0
      (begin (print actual) (print expected) (trap 1))))

; --- vecteur de mots extensible : taille, capacité, données
(struct vec data len cap)

(define (vec-new)
  (let ((v (xmalloc (sizeof vec))))
    (set-vec-cap! v 4)
    (set-vec-len! v 0)
    (set-vec-data! v (xmalloc 32))
    v))

(define (vec-get v i) (aref (vec-data v) i))
(define (vec-set! v i x) (aset! (vec-data v) i x))

(define (vec-push! v x)
  (let ((n (vec-len v)))
    (if (= n (vec-cap v))
        (let ((d (xmalloc (* 16 (vec-cap v)))))
          (memcpy d (vec-data v) (* 8 n))
          (set-vec-data! v d)
          (set-vec-cap! v (* 2 (vec-cap v)))))
    (aset! (vec-data v) n x)
    (set-vec-len! v (+ n 1))
    n))

(define (vec-pop! v)
  (let ((n (- (vec-len v) 1)))
    (set-vec-len! v n)
    (aref (vec-data v) n)))

; --- tampon d'octets extensible (constructeur de chaînes) : données, taille, capacité
(struct sbuf data len cap)

(define (sb-new)
  (let ((b (xmalloc (sizeof sbuf))))
    (set-sbuf-cap! b 16)
    (set-sbuf-len! b 0)
    (set-sbuf-data! b (xmalloc 16))
    b))

; place pour `need` octets de plus et le 0 final
(define (sb-grow! b need)
  (let ((n (sbuf-len b)) (cap (sbuf-cap b)))
    (if (>= (+ n need) cap)
        (begin
          (while (>= (+ n need) cap) (set! cap (* 2 cap)))
          (let ((d (xmalloc cap)))
            (memcpy d (sbuf-data b) n)
            (set-sbuf-data! b d)
            (set-sbuf-cap! b cap))))))

(define (sb-putc! b c)
  (let ((n (sbuf-len b)))
    (if (= (+ n 1) (sbuf-cap b)) (sb-grow! b 1))
    (aset! u8 (sbuf-data b) n c)
    (aset! u8 (sbuf-data b) (+ n 1) 0)
    (set-sbuf-len! b (+ n 1))
    b))

; ajoute les `k` octets de `p`
(define (sb-putn! b p k)
  (if (> k 0)
      (let ((n (sbuf-len b)))
        (if (>= (+ n k) (sbuf-cap b)) (sb-grow! b k))
        (mem-copy! (+ (sbuf-data b) n) p k)
        (aset! u8 (sbuf-data b) (+ n k) 0)
        (set-sbuf-len! b (+ n k))))
  b)

(define (sb-puts! b s) (sb-putn! b s (str-len s)))

; ajoute l'écriture décimale de `n`
(define (sb-int! b n)
  (if (< n 0)
      (begin (sb-putc! b 45) (sb-uint! b (- n)))
      (sb-uint! b n)))

(define (sb-uint! b n)
  (if (>= n 10) (sb-uint! b (/ n 10)))
  (sb-putc! b (+ 48 (mod n 10)))
  b)

; chaîne terminée par 0 (valide jusqu'à la prochaine écriture)
(define (sb-str b) (sbuf-data b))
(define (sb-len b) (sbuf-len b))

; copie d'une chaîne
(define (strdup s)
  (let ((n (strlen s)))
    (memcpy (xmalloc (+ n 1)) s (+ n 1))))

; --- table de hachage à adressage ouvert ; clés non nulles
; mode 0 : clés entières ; mode 1 : clés chaînes (comparées par contenu ; le hachage de chaque clé
; est gardé dans `hashes` : une case de hachage différent est écartée sans comparer les chaînes)
(struct htab keys vals cap count mode hashes)

(define (hash-new mode)
  (let ((h (xmalloc (sizeof htab))))
    (set-htab-mode! h mode)
    (hash-init! h 8)
    h))

(define (hash-init! h cap)
  (set-htab-cap! h cap)
  (set-htab-count! h 0)
  (set-htab-keys! h (xmalloc (* 8 cap)))
  (set-htab-vals! h (xmalloc (* 8 cap)))
  (set-htab-hashes! h (if (= (htab-mode h) 1) (xmalloc (* 8 cap)) 0))
  (mem-fill! (htab-keys h) cap 0))

(define (hash-of h k)
  (if (= (htab-mode h) 1)
      (mem-hash k (str-len k))
      (* (& k 4294967295) 40503)))

(define (hash-same h a b)
  (if (= (htab-mode h) 1) (= (strcmp a b) 0) (= a b)))

; hachage de la dernière clé cherchée par hash-slot (mode 1), pour hash-put!
(define hash-last 0)

; index de la case contenant `k`, ou de la première case libre
(define (hash-slot h k)
  (let ((mask (- (htab-cap h) 1)) (hv (hash-of h k)) (i 0) (done 0))
    (set! hash-last hv)
    ; chaînes : les bits de poids faible de djb2 dépendent du dernier octet ; entiers : multiples de 8
    (set! i (& (if (= (htab-mode h) 1) hv (>>> hv 3)) mask))
    (if (= (htab-mode h) 1)
        (let ((keys (htab-keys h)) (hashes (htab-hashes h)))
          (while (not done)
            (let ((c (aref keys i)))
              (if (or (= c 0) (and (= (aref hashes i) hv) (= (strcmp c k) 0)))
                  (set! done 1)
                  (set! i (& (+ i 1) mask))))))
        (let ((keys (htab-keys h)))
          (while (not done)
            (let ((c (aref keys i)))
              (if (or (= c 0) (= c k))
                  (set! done 1)
                  (set! i (& (+ i 1) mask)))))))
    i))

(define (hash-has h k) (!= (aref (htab-keys h) (hash-slot h k)) 0))

(define (hash-get h k)
  (let ((i (hash-slot h k)))
    (if (aref (htab-keys h) i) (aref (htab-vals h) i) 0)))

(define (hash-put! h k v)
  (let ((i (hash-slot h k)))
    (if (= (aref (htab-keys h) i) 0)
        (begin
          (set-htab-count! h (+ (htab-count h) 1))
          (aset! (htab-keys h) i k)
          (if (= (htab-mode h) 1) (aset! (htab-hashes h) i hash-last))))
    (aset! (htab-vals h) i v)
    (if (> (* 2 (htab-count h)) (htab-cap h)) (hash-grow! h))
    v))

(define (hash-grow! h)
  (let ((ok (htab-keys h)) (ov (htab-vals h)) (n (htab-cap h)) (i 0))
    (hash-init! h (* 2 n))
    (while (< i n)
      (if (aref ok i) (hash-put! h (aref ok i) (aref ov i)))
      (set! i (+ i 1)))))

; retire la clé `k` (s'il y en a une) ; renvoie 1 si elle était présente. Les clés suivantes de la
; même grappe sont réinsérées (adressage ouvert linéaire : pas de case « supprimée »)
(define (hash-remove! h k)
  (let ((i (hash-slot h k)) (mask (- (htab-cap h) 1)))
    (if (= (aref (htab-keys h) i) 0)
        0
        (let ((j (& (+ i 1) mask)))
          (aset! (htab-keys h) i 0)
          (set-htab-count! h (- (htab-count h) 1))
          (while (!= (aref (htab-keys h) j) 0)
            (let ((kk (aref (htab-keys h) j)) (vv (aref (htab-vals h) j)))
              (aset! (htab-keys h) j 0)
              (set-htab-count! h (- (htab-count h) 1))
              (hash-put! h kk vv))
            (set! j (& (+ j 1) mask)))
          1))))

(define (hash-count h) (htab-count h))

; --- symboles : chaînes internées (même contenu = même adresse)
(define symtab 0)

(define (intern s)
  (if (= symtab 0) (set! symtab (hash-new 1)))
  (let ((k (aref (htab-keys symtab) (hash-slot symtab s))))
    (if k
        k
        (let ((c (strdup s)))
          (hash-put! symtab c c)
          c))))
