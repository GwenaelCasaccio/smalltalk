; Ramasse-miettes copiant (Cheney). Bit 4 de la méta = objet déjà copié (la classe contient
; alors l'adresse de la copie).

(define (root-add! o) (vec-push! st-roots o))
(define (root-get i) (vec-get st-roots i))

(define (copy-words dst src n)
  (let ((i 0))
    (while (< i n)
      (aset! dst i (aref src i))
      (set! i (+ i 1)))))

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

(define (gc-forward-roots!)
  (set! st-nil (gc-forward st-nil))
  (set! st-true (gc-forward st-true))
  (set! st-false (gc-forward st-false))
  (set! cls-object (gc-forward cls-object))
  (set! cls-class (gc-forward cls-class))
  (set! cls-metaclass (gc-forward cls-metaclass))
  (set! cls-undefined (gc-forward cls-undefined))
  (set! cls-boolean (gc-forward cls-boolean))
  (set! cls-true (gc-forward cls-true))
  (set! cls-false (gc-forward cls-false))
  (set! cls-smallint (gc-forward cls-smallint))
  (set! cls-array (gc-forward cls-array))
  (set! cls-string (gc-forward cls-string))
  (set! cls-symbol (gc-forward cls-symbol))
  (set! cls-bytearray (gc-forward cls-bytearray))
  (set! cls-method (gc-forward cls-method))
  (set! cls-context (gc-forward cls-context))
  (set! cls-block (gc-forward cls-block))
  (set! cls-assoc (gc-forward cls-assoc))
  (set! cls-character (gc-forward cls-character))
  (set! st-chartab (gc-forward st-chartab))
  (set! st-globals (gc-forward st-globals))
  (if ip-ctx (set! ip-ctx (gc-forward ip-ctx)))
  (if st-result (set! st-result (gc-forward st-result)))
  (if st-procs (set! st-procs (gc-forward st-procs)))
  (if ip-proc (set! ip-proc (gc-forward ip-proc)))
  (if st-irq-rcv (set! st-irq-rcv (gc-forward st-irq-rcv)))
  (if st-irq-method (set! st-irq-method (gc-forward st-irq-method)))
  (if st-idle-proc (set! st-idle-proc (gc-forward st-idle-proc)))
  (if st-inject-method (set! st-inject-method (gc-forward st-inject-method)))
  (if st-input-sem (set! st-input-sem (gc-forward st-input-sem)))
  (if st-sys-early (set! st-sys-early (gc-forward st-sys-early)))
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

; collecte : à n'appeler qu'à un point sûr (toute valeur vivante accessible depuis les racines)
(define (gc!)
  ; un monde invité mort ne collecte plus (son autre demi-espace sert d'objets de secours)
  (if world-dead (return gc-count))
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
  (mc-flush!)
  ; conteneur : si la collecte ne libère pas assez de place (données vivantes au-delà de la marge),
  ; le quota mémoire est atteint : le monde meurt au lieu de collecter à chaque envoi
  (if (and world-cur (> om-free om-mark)) (st-fatal! 2))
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
  (let ((starts (hash-new 0)) (o om-base) (bad 0))
    (while (< o om-free)
      (hash-put! starts (- o om-base -8) 1)
      (set! o (+ o (* 8 (+ 3 (data-words (oop-fmt o) (oop-size o)))))))
    ; le dernier objet finit exactement à om-free
    (if (!= o om-free) (begin (print -2) (print (- o om-free)) (set! bad (+ bad 1))))
    (set! o om-base)
    (while (< o om-free)
      (let ((i 0) (n (if (= (oop-fmt o) fmt-ptr) (oop-size o) 0)))
        (if (not (hash-has starts (+ (- (load o) om-base) 8)))
            (begin (print -1) (print (- o om-base)) (print (load o)) (set! bad (+ bad 1))))
        (while (< i n)
          (let ((v (oop-at o i)))
            (if (and (not (int? v)) (not (hash-has starts (+ (- v om-base) 8))))
                (begin (print (- o om-base)) (print i) (print (- v om-base)) (set! bad (+ bad 1)))))
          (set! i (+ i 1))))
      (set! o (+ o (* 8 (+ 3 (data-words (oop-fmt o) (oop-size o)))))))
    bad))
