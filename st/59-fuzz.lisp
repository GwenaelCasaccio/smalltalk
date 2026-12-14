; Couverture des bytecodes Smalltalk pour notre fuzzer (src/fuzz.rs, tests/fuzz.rs) : la couverture
; des ip du Lisp ne voit que les gestionnaires de bytecodes, les mêmes pour tout le code Smalltalk ;
; ici chaque bytecode exécuté note la transition (adresse du précédent, adresse de celui-ci) dans une
; table de 64 Ko, déclarée à la VM par l'op FUZZ_NEXT.
;
; (fuzz-st-cov-on!) : la table d'aiguillage (op-table) est recopiée et chacune de ses entrées
; remplacée par fuzz-op-h, qui note puis appelle le vrai gestionnaire (aucun coût tant que ce n'est
; pas posé) ; les traductions du JIT des méthodes sont oubliées (une méthode traduite ne passe plus
; par la table : jitState remis à nil, et le seuil à 0 pour qu'aucune ne le soit plus) ; rend
; l'adresse de la table.

(define fuzz-map 0)
(define fuzz-prev 0)
(define fuzz-saved 0)

(define (fuzz-op-h)
  (let ((a (+ ip-code (- ip-pc 1))) (k 0))
    (set! k (& (^ a (<< fuzz-prev 1)) 65535))
    (if (< (aref u8 fuzz-map k) 255) (aset! u8 fuzz-map k (+ (aref u8 fuzz-map k) 1)))
    (set! fuzz-prev a)
    (call (aref fuzz-saved (load u8 a)))))

(define (fuzz-st-cov-on!)
  (if (= fuzz-map 0)
      (let ((i 0) (o 0))
        (set! fuzz-map (xmalloc 65536))
        (set! fuzz-saved (xmalloc 2048))
        (mem-copy! fuzz-saved op-table 2048)
        (while (< i 256)
          (aset! op-table i fuzz-op-h)
          (set! i (+ i 1)))
        ; tous les bytecodes par la table : boucle run-hooked! (30-interp)
        (op-hook!)
        (stjit-configure! 1)
        (set! o (heap-first))
        (while (!= o 0)
          (if (and (ptr? o) (= (oop-class o) cls-method) (> (oop-size o) m-jit))
              (oop-at-put! o m-jit st-nil))
          (set! o (heap-after o)))
        ; le contexte actif reprend son vrai code
        (ctx-cache!)))
  fuzz-map)
