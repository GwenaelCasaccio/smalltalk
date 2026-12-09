; Bibliothèque standard, chargée avant le programme.

; --- macros (src/lang/macros.rs) : développées à l'appel, sans code à elles.
; when/unless valent 0 si le corps n'est pas évalué ; dotimes réévalue n à chaque tour.
(define-syntax (when c body ...) (if c (begin body ...)))
(define-syntax (unless c body ...) (if c 0 (begin body ...)))
(define-syntax (dotimes (i n) body ...) (let ((i 0)) (while (< i n) body ... (set! i (+ i 1)))))
(define-syntax (inc! x) (set! x (+ x 1)))
(define-syntax (dec! x) (set! x (- x 1)))

; --- allocation : chaque bloc est précédé d'un mot (sa taille en octets, multiple de 8, au moins 8).
; free le range dans une liste par classe de taille : taille exacte jusqu'à 256 octets (classes
; 0-31), puis par puissance de 2 (32-47). malloc prend d'abord dans sa classe (pour une grande
; taille : le premier bloc assez grand, découpé si le reste vaut au moins 64 octets ; puis les
; classes plus grandes), sinon au bout de la mémoire utilisée (heap-ptr, qui ne recule jamais :
; tout ce qui copie [0, heap-ptr) reste juste). La mémoire rendue est toujours à zéro (un bloc
; réutilisé est remis à zéro : du code s'y fie). Renvoie 0 si le tas est épuisé.
(define heap-ptr (heap-base))
(define mfree-heads 0)
(define mfree-bytes 0)

(define (mfree-class n)
  (if (<= n 256)
      (- (>> n 3) 1)
      (let ((c 32) (s 512))
        (while (and (< s n) (< c 47)) (set! s (<< s 1)) (set! c (+ c 1)))
        c)))

(define (mfree-init!)
  (set! mfree-heads heap-ptr)
  (set! heap-ptr (+ heap-ptr 384))
  (mem-fill! mfree-heads 48 0))

; au bout de la mémoire utilisée
(define (mbump n)
  (let ((p heap-ptr))
    (if (> (+ p (+ n 8)) (heap-end))
        0
        (begin
          (store p n)
          (set! heap-ptr (+ p (+ n 8)))
          (+ p 8)))))

; grand bloc d'au moins n octets pris dans les listes (classe c et au-dessus), ou 0
(define (mfree-take-large! n c)
  (let ((b c) (prev 0) (p 0) (size 0))
    (while (<= b 47)
      (set! prev 0)
      (set! p (aref mfree-heads b))
      (while (!= p 0)
        (set! size (load (- p 8)))
        (if (>= size n)
            (begin
              (if (= prev 0) (aset! mfree-heads b (load p)) (store prev (load p)))
              (set! mfree-bytes (- mfree-bytes (+ size 8)))
              (if (>= (- size n) 64)
                  (begin
                    (store (- p 8) n)
                    (store (+ p n) (- (- size n) 8))
                    (free (+ p (+ n 8)))
                    (set! size n)))
              (mem-fill! p (>> size 3) 0)
              (return p)))
        (set! prev p)
        (set! p (load p)))
      (set! b (+ b 1)))
    0))

(define (malloc n)
  (let ((n (if (< n 8) 8 (& (+ n 7) -8))) (c 0) (p 0))
    (if (= mfree-heads 0) (mfree-init!))
    (set! c (mfree-class n))
    (if (< c 32)
        (begin
          (set! p (aref mfree-heads c))
          (if (!= p 0)
              (begin
                (aset! mfree-heads c (load p))
                (set! mfree-bytes (- mfree-bytes (+ n 8)))
                (mem-fill! p (>> n 3) 0)
                (return p))))
        (begin
          (set! p (mfree-take-large! n c))
          (if (!= p 0) (return p))))
    (mbump n)))

; rend un bloc de malloc (0, ou un bloc d'une arène : rien) ; ne plus s'en servir ensuite
(define (free p)
  (if (and (!= p 0) (= (& (load (- p 8)) 1) 0))
      (let ((n (load (- p 8))))
        (if (= mfree-heads 0) (mfree-init!))
        (let ((c (mfree-class n)))
          (store p (aref mfree-heads c))
          (aset! mfree-heads c p)
          (set! mfree-bytes (+ mfree-bytes (+ n 8)))))))

; octets rangés dans les listes libres
(define (mfree-total) mfree-bytes)

; --- arènes : blocs pris par morceaux de 64 Ko (malloc) et tous rendus d'un coup, pour ce qui ne
; sert que le temps d'un travail (arbres et tampons d'une compilation). En-tête comme malloc, la
; taille marquée du bit 0 : free ignore un tel bloc, et un vec ou un sbuf d'une arène grandit dans
; l'arène. (region-enter!) ouvre une arène et rend la précédente ; (region-leave! r) rend tous les
; blocs de l'arène ouverte et rétablit r (à faire dans l'ordre inverse : portées imbriquées). Sans
; arène ouverte, ralloc est xmalloc. Mémoire toujours à zéro.
(define cur-region 0)
(define region-chunk 65536)
; arène : [morceau courant][place libre][fin du morceau] ; morceau : [suivant][blocs…]
(define (region-enter!)
  (let ((old cur-region) (r (xmalloc 24)))
    (set! cur-region r)
    old))

(define (region-leave! old)
  (let ((c (load cur-region)) (next 0))
    (while (!= c 0)
      (set! next (load c))
      (free c)
      (set! c next))
    (free cur-region)
    (set! cur-region old)))

(define (ralloc n)
  (if (= cur-region 0) (return (xmalloc n)))
  (let ((n (if (< n 8) 8 (& (+ n 7) -8))) (r cur-region) (p 0) (c 0) (size 0))
    (if (> (+ (load (+ r 8)) (+ n 8)) (load (+ r 16)))
        (begin
          (set! size (max region-chunk (+ n 16)))
          (set! c (xmalloc size))
          (store c (load r))
          (store r c)
          (store (+ r 8) (+ c 8))
          (store (+ r 16) (+ c size))))
    (set! p (load (+ r 8)))
    (store p (| n 1))
    (store (+ r 8) (+ p (+ n 8)))
    (+ p 8)))

(define (region-block? p) (& (load (- p 8)) 1))

; même chose que strdup, dans l'arène ouverte
(define (rstrdup s)
  (let ((n (strlen s)))
    (memcpy (ralloc (+ n 1)) s (+ n 1))))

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

; vec dans l'arène ouverte (y grandit)
(define (rvec-new)
  (let ((v (ralloc (sizeof vec))))
    (set-vec-cap! v 4)
    (set-vec-data! v (ralloc 32))
    v))

(define (vec-get v i) (aref (vec-data v) i))
(define (vec-set! v i x) (aset! (vec-data v) i x))

(define (vec-push! v x)
  (let ((n (vec-len v)))
    (if (= n (vec-cap v))
        (let ((d (if (region-block? (vec-data v)) (ralloc (* 16 (vec-cap v))) (xmalloc (* 16 (vec-cap v))))))
          (memcpy d (vec-data v) (* 8 n))
          (free (vec-data v))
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
          (let ((d (if (region-block? (sbuf-data b)) (ralloc cap) (xmalloc cap))))
            (memcpy d (sbuf-data b) n)
            (free (sbuf-data b))
            (set-sbuf-data! b d)
            (set-sbuf-cap! b cap))))))

; sbuf dans l'arène ouverte (y grandit)
(define (rsb-new)
  (let ((b (ralloc (sizeof sbuf))))
    (set-sbuf-cap! b 16)
    (set-sbuf-data! b (ralloc 16))
    b))

; rend le tampon et sa structure (ne plus s'en servir)
(define (sb-free! b) (free (sbuf-data b)) (free b))

(define (sb-putc! b c)
  (let ((n (sbuf-len b)))
    (if (= (+ n 1) (sbuf-cap b)) (sb-grow! b 1))
    (aset! u8 (sbuf-data b) n c)
    (aset! u8 (sbuf-data b) (+ n 1) 0)
    (set-sbuf-len! b (+ n 1))
    b))

; ajoute les `k` octets de `p`
; (l'octet nul final est toujours écrit, même pour 0 octet : un tampon dont on a remis la
; longueur à 0 rend alors le texte vide, pas le précédent)
(define (sb-putn! b p k)
  (if (> k 0)
      (let ((n (sbuf-len b)))
        (if (>= (+ n k) (sbuf-cap b)) (sb-grow! b k))
        (mem-copy! (+ (sbuf-data b) n) p k)
        (aset! u8 (sbuf-data b) (+ n k) 0)
        (set-sbuf-len! b (+ n k)))
      (aset! u8 (sbuf-data b) (sbuf-len b) 0))
  b)

(define (sb-puts! b s) (sb-putn! b s (str-len s)))

; ajoute l'écriture décimale de `n`
(define (sb-int! b n)
  (if (< n 0)
      (begin
        (sb-putc! b 45)
        ; (- n) déborde pour le plus petit entier : les chiffres de -(n / 10), puis le dernier
        (if (<= n -10) (sb-uint! b (- (/ n 10))))
        (sb-putc! b (- 48 (mod n 10))))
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
  (let ((ok (htab-keys h)) (ov (htab-vals h)) (oh (htab-hashes h)) (n (htab-cap h)) (i 0))
    (hash-init! h (* 2 n))
    (while (< i n)
      (if (aref ok i) (hash-put! h (aref ok i) (aref ov i)))
      (set! i (+ i 1)))
    (free ok) (free ov) (free oh)))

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
