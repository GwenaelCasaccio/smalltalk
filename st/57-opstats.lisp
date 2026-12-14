; Mesures de l'interpréteur (épique #105, étape 0) : opcodes et paires d'opcodes consécutifs exécutés,
; classes des receveurs par site d'envoi, genres de retours. `st --opstats` : compté depuis la fin du
; chargement du noyau, rapport sur la sortie standard à la fin des fichiers.
;
; Aucun coût tant que ce n'est pas posé : comme la couverture du fuzz (59-fuzz.lisp), opst-start!
; recopie la table d'aiguillage (op-table) et remplace chacune de ses entrées par opst-op-h, qui
; compte puis appelle le vrai gestionnaire ; run! reste inchangé. Les traductions du JIT des méthodes
; sont oubliées et le JIT coupé (une méthode traduite ne passe plus par la table) : on mesure
; l'interpréteur seul (lancer aussi avec --st-opt 0 : une version optimisée est du code traduit).
;
; Site d'envoi = adresse de son bytecode (une méthode jeune qui bouge compte pour deux sites : les
; méthodes installées sont dans l'ancien tas) ; au plus 4 classes notées par site, au-delà « plus
; de 4 ». SEND_ARITH entre deux SmallIntegers (ou ==) ne cherche pas de méthode : compté à part, hors
; des sites.

(define opst-on 0)
(define opst-saved 0)
(define opst-ops 0)
(define opst-pairs 0)
(define opst-prev 0)
(define opst-total 0)
; sites : opst-nsites entrées de 7 mots [adresse appels classe1 classe2 classe3 classe4 nclasses]
(define opst-nsites 65536)
(define opst-sites 0)
(define opst-used 0)
(define opst-lost 0)
(define opst-arith-fast 0)
; retours (RETURN_TOP, RETURN_SELF, BLOCK_RETURN) : total, sans appelant, vers la même méthode,
; vers un appelant de l'ancien tas, depuis un contexte non recyclable (échappé ou ancien)
(define opst-ret 0)
(define opst-ret-base 0)
(define opst-ret-same 0)
(define opst-ret-old 0)
(define opst-ret-keep 0)

(define (opst-cell i k) (+ opst-sites (* 8 (+ (* 7 i) k))))

; note la classe du receveur au site a (bytecode d'envoi, argc arguments)
(define (opst-site! a argc)
  (let ((cls (oop-class (oop-at ip-ctx (- ip-sp (+ argc 1)))))
        (i (& (^ (>> a 3) (>> a 15)) (- opst-nsites 1)))
        (done 0))
    (while (not done)
      (let ((key (load (opst-cell i 0))))
        (cond ((= key a) (set! done 1))
              ((= key 0)
               ; table aux trois quarts : les sites nouveaux ne sont plus notés
               (if (< (* 4 opst-used) (* 3 opst-nsites))
                   (begin (store (opst-cell i 0) a) (set! opst-used (+ opst-used 1)) (set! done 1))
                   (begin (set! opst-lost (+ opst-lost 1)) (set! i -1) (set! done 1))))
              (else (set! i (& (+ i 1) (- opst-nsites 1)))))))
    (if (>= i 0)
        (let ((n (load (opst-cell i 6))) (k 0) (seen 0))
          (store (opst-cell i 1) (+ (load (opst-cell i 1)) 1))
          (while (and (< k n) (< k 4) (not seen))
            (if (= (load (opst-cell i (+ 2 k))) cls) (set! seen 1))
            (set! k (+ k 1)))
          (if (and (not seen) (< n 5))
              (begin
                (if (< n 4) (store (opst-cell i (+ 2 n)) cls))
                (store (opst-cell i 6) (+ n 1))))))))

(define (opst-return!)
  (let ((sender (oop-at ip-ctx c-sender)) (meta (load (+ ip-ctx 16))))
    (set! opst-ret (+ opst-ret 1))
    (if (or (!= (& meta meta-escaped) 0) (< ip-ctx nur-lo) (>= ip-ctx nur-hi)) (set! opst-ret-keep (+ opst-ret-keep 1)))
    (if (= sender st-nil)
        (set! opst-ret-base (+ opst-ret-base 1))
        (begin
          (if (= (oop-at sender c-method) (oop-at ip-ctx c-method)) (set! opst-ret-same (+ opst-ret-same 1)))
          (if (or (< sender nur-lo) (>= sender nur-hi)) (set! opst-ret-old (+ opst-ret-old 1)))))))

(define (opst-op-h)
  (let ((a (+ ip-code (- ip-pc 1))))
    (let ((op (load u8 a)))
      (aset! opst-ops op (+ (aref opst-ops op) 1))
      (let ((p (+ (* opst-prev 256) op)))
        (aset! opst-pairs p (+ (aref opst-pairs p) 1)))
      (set! opst-prev op)
      (set! opst-total (+ opst-total 1))
      (cond ((or (= op op-send) (= op op-super-send) (= op op-send-special)) (opst-site! a (load u8 (+ a 2))))
            ((or (= op op-send-arith) (= op op-int-arith))
             (let ((x (oop-at ip-ctx (- ip-sp 2))) (y (oop-at ip-ctx (- ip-sp 1))))
               (if (or (= (load u8 (+ a 2)) 9) (and (int? x) (int? y)))
                   (set! opst-arith-fast (+ opst-arith-fast 1))
                   (opst-site! a 1))))
            ((or (= op op-return-top) (= op op-return-self) (= op op-block-return)) (opst-return!)))
      (call (aref opst-saved op)))))

(define (opst-start!)
  (if (= opst-on 0)
      (let ((i 0) (o 0))
        (set! opst-on 1)
        (set! opst-saved (xmalloc 2048))
        (set! opst-ops (xmalloc 2048))
        (set! opst-pairs (xmalloc (* 8 65536)))
        (set! opst-sites (xmalloc (* 8 7 opst-nsites)))
        (mem-copy! opst-saved op-table 2048)
        (while (< i 256)
          (aset! op-table i opst-op-h)
          (set! i (+ i 1)))
        ; tous les bytecodes par la table : boucle run-hooked! (30-interp)
        (op-hook!)
        (stjit-configure! 1)
        (set! o (heap-first))
        (while (!= o 0)
          (if (and (ptr? o) (= (oop-class o) cls-method) (> (oop-size o) m-jit))
              (oop-at-put! o m-jit st-nil))
          (set! o (heap-after o)))
        (ctx-cache!))))

; --- rapport
; n / total en pour cent, une décimale
(define (opst-pct! n total)
  (let ((pm (if (> total 0) (/ (+ (* n 1000) (/ total 2)) total) 0)))
    (put-int (/ pm 10)) (st-putc 46) (put-int (mod pm 10)) (st-putc 37)))

(define (opst-name! op)
  (cond ((< op (vec-len op-names)) (st-puts (vec-get op-names op)))
        ((= op stjit-op) (st-puts "(jit)"))
        ((= op step-op) (st-puts "(pas)"))
        ((= op opt-dead-op) (st-puts "(opt-dead)"))
        (else (st-puts "#") (put-int op))))

(define (opst-line! n total)
  (st-puts "  ") (opst-pct! n total) (st-puts "  ") (put-int n) (st-puts "  "))

; les k plus grands de v (n mots) : choix répétés du plus grand (marqués par une copie à part)
(define (opst-top! v n k pairs)
  (let ((taken (xmalloc (* 8 n))) (j 0))
    (mem-fill! taken n 0)
    (while (< j k)
      (let ((best -1) (bv 0) (i 0))
        (while (< i n)
          (if (and (= (aref taken i) 0) (> (aref v i) bv)) (begin (set! best i) (set! bv (aref v i))))
          (set! i (+ i 1)))
        (if (< best 0)
            (set! j k)
            (begin
              (aset! taken best 1)
              (opst-line! bv opst-total)
              (if pairs
                  (begin (opst-name! (/ best 256)) (st-puts " ") (opst-name! (mod best 256)))
                  (opst-name! best))
              (st-putc 10)
              (set! j (+ j 1))))))
    (free taken)))

(define (opst-report!)
  (if opst-on
      (let ((b-calls (xmalloc 40)) (b-sites (xmalloc 40)) (i 0) (calls 0))
        (mem-fill! b-calls 5 0)
        (mem-fill! b-sites 5 0)
        (st-puts "--- opstats : ") (put-int opst-total) (st-puts " bytecodes interprétés") (st-putc 10)
        (st-puts "opcodes :") (st-putc 10)
        (opst-top! opst-ops 256 40 0)
        (st-puts "paires (les 40 plus fréquentes) :") (st-putc 10)
        (opst-top! opst-pairs 65536 40 1)
        ; sites par nombre de classes vues : 1, 2, 3, 4, plus de 4
        (while (< i opst-nsites)
          (if (load (opst-cell i 0))
              (let ((n (- (load (opst-cell i 6)) 1)) (c (load (opst-cell i 1))))
                (aset! b-calls n (+ (aref b-calls n) c))
                (aset! b-sites n (+ (aref b-sites n) 1))
                (set! calls (+ calls c))))
          (set! i (+ i 1)))
        (st-puts "envois avec recherche : ") (put-int calls) (st-puts " à ") (put-int opst-used) (st-puts " sites")
        (if opst-lost (begin (st-puts " (") (put-int opst-lost) (st-puts " non notés : table pleine)")))
        (st-putc 10)
        (set! i 0)
        (while (< i 5)
          (st-puts "  ")
          (if (< i 4) (begin (put-int (+ i 1)) (st-puts " classe(s)")) (st-puts "plus de 4"))
          (st-puts " : ") (opst-pct! (aref b-calls i) calls) (st-puts " des envois, ")
          (put-int (aref b-sites i)) (st-puts " sites") (st-putc 10)
          (set! i (+ i 1)))
        (st-puts "SEND_ARITH entre entiers (ou ==), sans recherche : ") (put-int opst-arith-fast) (st-putc 10)
        (st-puts "retours : ") (put-int opst-ret) (st-putc 10)
        (st-puts "  vers la même méthode : ") (opst-pct! opst-ret-same opst-ret) (st-putc 10)
        (st-puts "  vers un appelant de l'ancien tas : ") (opst-pct! opst-ret-old opst-ret) (st-putc 10)
        (st-puts "  depuis un contexte non recyclable (échappé ou ancien) : ") (opst-pct! opst-ret-keep opst-ret) (st-putc 10)
        (st-puts "  sans appelant (fin d'un run! ou d'un processus) : ") (opst-pct! opst-ret-base opst-ret) (st-putc 10)
        (free b-calls)
        (free b-sites))))
