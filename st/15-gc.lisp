; Ramasse-miettes copiant (Cheney). Bit 4 de la méta = objet déjà copié (la classe contient
; alors l'adresse de la copie).

(define (root-add! o) (vec-push! st-roots o))

; --- parcours du tas, indépendant de son organisation (le code hors du GC ne lit jamais om-base,
; om-free…) : (heap-first) = premier objet ou 0, (heap-after o) = objet suivant ou 0 ; un objet alloué
; pendant un parcours peut être vu ou non (relever d'abord ce qu'on veut modifier) ; (heap-contains? p)
; = p est dans une zone d'objets ; (gc-full!) = collecte complète ; ensuite tous les objets sont dans
; [heap-lo, heap-hi) (contigu : clonage d'un monde) ; (gc-image-skips! b) = zones à ne pas écrire dans
; une image (paires « début fin » ajoutées au tampon)
(define (heap-next o) (+ o (* 8 (+ 3 (data-words (oop-fmt o) (oop-size o))))))
(define (heap-first) (if (< om-base om-free) om-base 0))
(define (heap-after o) (let ((n (heap-next o))) (if (< n om-free) n 0)))
(define (heap-contains? p) (and (>= p om-base) (< p om-free)))
(define (gc-full!) (gc!))
(define (heap-lo) om-base)
(define (heap-hi) om-free)
(define (gc-image-skips! b)
  (sb-putc! b 32) (sb-int! b om-other) (sb-putc! b 32) (sb-int! b (+ om-other om-size))
  (sb-putc! b 32) (sb-int! b om-free) (sb-putc! b 32) (sb-int! b om-limit))
(define (root-get i) (vec-get st-roots i))

(define (copy-words dst src n)
  (if (> n 0) (mem-copy! dst src (* 8 n))))

; objet remplacé (becomeForward, changement de forme) : bit 5 de la méta ; le mot de classe
; contient alors le remplaçant, et la collecte suivante redirige toutes les références vers lui
(define meta-replaced 32)

(define (mark-replaced! old new)
  (store (+ old 16) (| (load (+ old 16)) meta-replaced))
  (store old new))

; copie `o` dans l'espace destination (une seule fois) et renvoie la nouvelle adresse
(define (gc-forward o)
  (if (int? o)
      o
      (let ((meta (load (+ o 16))))
        (cond
          ((& meta 16) (load o))
          ((& meta meta-replaced) (gc-forward (load o)))
          (else
            (let ((words (+ 3 (data-words (& meta 15) (>> meta 8)))) (new gc-free))
              (copy-words new o words)
              (set! gc-free (+ gc-free (* 8 words)))
              (store (+ o 16) (| meta 16))
              (store o new)
              new))))))

(define (gc-scan-object! o)
  (let ((meta (load (+ o 16))))
    (store o (gc-forward (load o)))
    (if (= (& meta 15) fmt-ptr)
        (let ((i 0) (n (>> meta 8)))
          (while (< i n)
            (oop-at-put! o i (gc-forward (oop-at o i)))
            (set! i (+ i 1)))))
    (+ o (* 8 (+ 3 (data-words (& meta 15) (>> meta 8)))))))

; globales Lisp qui désignent des objets Smalltalk (racines du GC) : f appliquée à chacune ; sert au
; GC (gc-forward) et au clonage d'un monde (relocalisation : seules ces globales sont des pointeurs,
; un entier brut qui ressemblerait à une adresse ne doit pas être décalé)
(define (roots-map! f)
  (set! st-nil (call f st-nil))
  (set! st-true (call f st-true))
  (set! st-false (call f st-false))
  (set! cls-object (call f cls-object))
  (set! cls-class (call f cls-class))
  (set! cls-metaclass (call f cls-metaclass))
  (set! cls-undefined (call f cls-undefined))
  (set! cls-boolean (call f cls-boolean))
  (set! cls-true (call f cls-true))
  (set! cls-false (call f cls-false))
  (set! cls-smallint (call f cls-smallint))
  (set! cls-array (call f cls-array))
  (set! cls-string (call f cls-string))
  (set! cls-symbol (call f cls-symbol))
  (set! cls-bytearray (call f cls-bytearray))
  (set! cls-method (call f cls-method))
  (set! cls-context (call f cls-context))
  (set! cls-block (call f cls-block))
  (set! cls-assoc (call f cls-assoc))
  (set! cls-character (call f cls-character))
  (set! st-chartab (call f st-chartab))
  (set! st-globals (call f st-globals))
  (if ip-ctx (set! ip-ctx (call f ip-ctx)))
  (if st-result (set! st-result (call f st-result)))
  (if st-procs (set! st-procs (call f st-procs)))
  (if ip-proc (set! ip-proc (call f ip-proc)))
  (if st-irq-rcv (set! st-irq-rcv (call f st-irq-rcv)))
  (if st-irq-method (set! st-irq-method (call f st-irq-method)))
  (if st-idle-proc (set! st-idle-proc (call f st-idle-proc)))
  (if st-inject-method (set! st-inject-method (call f st-inject-method)))
  (if st-input-sem (set! st-input-sem (call f st-input-sem)))
  (if st-sys-early (set! st-sys-early (call f st-sys-early)))
  (if st-dirty (set! st-dirty (call f st-dirty))))

(define (gc-forward-roots!)
  (roots-map! gc-forward)
  (let ((i 0))
    (while (< i (vec-len st-roots))
      (vec-set! st-roots i (gc-forward (vec-get st-roots i)))
      (set! i (+ i 1))))
  (if sym-table
      (let ((i 0))
        (while (< i (htab-cap sym-table))
          (if (aref (htab-keys sym-table) i)
              (aset! (htab-vals sym-table) i (gc-forward (aref (htab-vals sym-table) i))))
          (set! i (+ i 1))))))

(define gc-t0 0)
(define (gc-note-time! live)
  (let ((d (- (clock) gc-t0)))
    (set! gc-time-last d)
    (set! gc-time-total (+ gc-time-total d))
    (if (> d gc-time-max) (set! gc-time-max d))
    (set! gc-bytes-total (+ gc-bytes-total live))
    (set! gc-live-last live)))

; collecte : à n'appeler qu'à un point sûr (toute valeur vivante accessible depuis les racines)
(define (gc!)
  ; un monde invité mort ne collecte plus (son autre demi-espace sert d'objets de secours)
  (if world-dead (return gc-count))
  ; contextes libres (30-interp) : abandonnés (des objets morts)
  (if ctx-free (ctx-free-clear!))
  (set! gc-t0 (clock))
  (set! gc-free om-other)
  (set! gc-scan om-other)
  (gc-forward-roots!)
  (while (< gc-scan gc-free)
    (set! gc-scan (gc-scan-object! gc-scan)))
  (let ((old om-base))
    (set! om-base om-other)
    (set! om-other old))
  (set! om-free gc-free)
  (set! om-limit (+ om-base om-size))
  (set! om-mark (- om-limit (max 8192 (/ om-size 8))))
  (set! gc-count (+ gc-count 1))
  (gc-note-time! (- om-free om-base))
  (mc-flush!)
  ; conteneur : si la collecte ne libère pas assez de place (données vivantes au-delà de la marge),
  ; le quota mémoire est atteint : le monde meurt au lieu de collecter à chaque envoi
  (if (and world-cur (> om-free om-mark)) (st-fatal! 2))
  ; hôte : les données vivantes entament déjà la réserve ; collecter à chaque point sûr recopierait
  ; tout le tas à chaque envoi (programme figé, jamais en erreur) : la collecte suivante attend que
  ; la moitié de la place restante soit prise (au bout, l'allocation échoue : tas plein)
  (if (> om-free om-mark) (set! om-mark (+ om-free (/ (- om-limit om-free) 2))))
  ; registres de l'interpréteur (code et littéraux de la méthode active ont bougé) : après le
  ; balayage, quand le contexte copié pointe vers la méthode copiée
  (if ip-ctx (ctx-cache!))
  gc-count)

; point sûr : déclenche une collecte si la réserve est entamée
(define (gc-check!)
  (if (> om-free om-mark) (gc!)))

; garantit `bytes` octets libres (collecte si besoin) ; les valeurs locales sont à relire ensuite
(define (gc-ensure! bytes)
  (if (> (+ om-free bytes) om-limit) (gc!)))

(define (gc-free-bytes) (- om-limit om-free))

; --- vérification du tas (débogage) : renvoie le nombre de pointeurs invalides
(define (heap-verify)
  (let ((starts (hash-new 0)) (o (heap-first)) (bad 0) (last 0))
    (while o
      (hash-put! starts o 1)
      (set! last o)
      (set! o (heap-after o)))
    ; le dernier objet finit exactement à la fin de sa zone
    (if (and last (!= (heap-next last) om-free)) (begin (print -2) (print (- (heap-next last) om-free)) (set! bad (+ bad 1))))
    (set! o (heap-first))
    (while o
      (let ((i 0) (n (if (= (oop-fmt o) fmt-ptr) (oop-size o) 0)))
        (if (not (hash-has starts (load o)))
            (begin (print -1) (print o) (print (load o)) (set! bad (+ bad 1))))
        (while (< i n)
          (let ((v (oop-at o i)))
            (if (and (not (int? v)) (not (hash-has starts v)))
                (begin (print o) (print i) (print v) (set! bad (+ bad 1)))))
          (set! i (+ i 1))))
      (set! o (heap-after o)))
    bad))
