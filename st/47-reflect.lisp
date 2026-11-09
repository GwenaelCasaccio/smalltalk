; Réflexion et compilation depuis Smalltalk (outils : navigateur, inspecteur, espace de travail).
; Prims 140 Compiler class>>primCompile:for:, 141 CompiledMethod>>valueWithReceiver:,
; 142 Behavior>>primRemoveSelector:, 143 Behavior>>primCompile:, 144 Object>>instVarAt:,
; 145 Object>>instVarAt:put:, 146 Object>>primInstSize (nombre de champs nommés).
; Une erreur de compilation est rendue sous forme d'Array (ligne message).

(define (compile-error-array line msg)
  (let ((a (array-new 2)))
    (oop-at-put! a 0 (st-int line))
    (let ((s (st-string (if (= msg 0) "compile error" msg))))
      (oop-at-put! a 1 s))
    a))

; instructions d'un espace de travail (`| t | instr. instr`) : nœud n-eval ou 0
(define (parse-doit-source src)
  (parse-init! src)
  (let ((temps (vec-new)))
    (parse-temps temps)
    (let ((stmts (parse-statements t-eof)))
      (if pe-failed 0 (mk n-eval temps stmts 0)))))

; classe de n'importe quelle valeur (SmallInteger compris)
(define (value-class v) (if (int? v) cls-smallint (oop-class v)))

; champs nommés de `o` (0 pour un SmallInteger ou un objet d'octets)
(define (inst-size o)
  (if (or (int? o) (!= (oop-fmt o) fmt-ptr)) 0 (min (class-fixed (oop-class o)) (oop-size o))))

; retire `sel` de la table de méthodes de `c` en réinsérant les autres ; 1 si trouvé
(define (class-remove-method! c sel)
  (let ((d (oop-at c cls-methods)) (found 0))
    (if (!= d st-nil)
        (let ((n (oop-size d)) (i 0))
          (oop-at-put! c cls-methods (array-new n))
          (oop-at-put! c cls-mcount (st-int 0))
          (while (< i n)
            (let ((s (oop-at d i)))
              (if (!= s st-nil)
                  (if (= s sel)
                      (set! found 1)
                      (class-add-method! c s (oop-at d (+ i 1))))))
            (set! i (+ i 2)))))
    (mc-flush!)
    found))

(define (run-prim4! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ((= n 140)
       (if (bytes-obj? (arg! argc 1))
           (begin
             (gc-ensure! (+ 65536 (* 64 (oop-size (arg! argc 1)))))
             (let ((e (parse-doit-source (oop-cstr (arg! argc 1)))))
               (if (= e 0)
                   (prim-return! argc (compile-error-array pe-line pe-msg))
                   (let ((m (compile-doit-for! (value-class (arg! argc 2)) (node-a e) (node-b e))))
                     (if (= m 0)
                         (prim-return! argc (compile-error-array cg-err-line cg-msg))
                         (prim-return! argc m))))))
           0))
      ((= n 141)
       (if (and (not (int? rcv)) (= (oop-class rcv) cls-method) (= (meth-nargs rcv) 0))
           (begin
             (gc-ensure! (+ 1024 (* 8 (+ c-fixed (meth-ntemps rcv) (meth-stack rcv)))))
             (let ((m (arg! argc 0)))
               ; le receveur prend la place de la méthode, l'argument est retiré
               (oop-at-put! ip-ctx (arg-slot argc 0) (arg! argc 1))
               (set! ip-sp (- ip-sp 1))
               (activate! m 0 st-nil)
               1))
           0))
      ((= n 142)
       (if (class-obj? rcv)
           (begin
             (gc-ensure! (+ 1024 (* 16 (oop-size (oop-at rcv cls-methods)))))
             (prim-return! argc (st-bool (class-remove-method! (arg! argc 0) (arg! argc 1)))))
           0))
      ((= n 143)
       (if (and (class-obj? rcv) (bytes-obj? (arg! argc 1)))
           (begin
             (gc-ensure! (+ 65536 (* 64 (oop-size (arg! argc 1)))))
             (let ((node (parse-method-source (oop-cstr (arg! argc 1)))))
               (if (= node 0)
                   (prim-return! argc (compile-error-array pe-line pe-msg))
                   (let ((m (compile-method! (arg! argc 0) node)))
                     (if (= m 0)
                         (prim-return! argc (compile-error-array cg-err-line cg-msg))
                         (prim-return! argc m))))))
           0))
      ((= n 144)
       (let ((i (arg! argc 1)))
         (if (and (int? i) (>= (int-val i) 1) (<= (int-val i) (inst-size rcv)))
             (prim-return! argc (oop-at rcv (- (int-val i) 1)))
             0)))
      ((= n 145)
       (let ((i (arg! argc 1)))
         (if (and (int? i) (>= (int-val i) 1) (<= (int-val i) (inst-size rcv)))
             (begin
               (oop-at-put! rcv (- (int-val i) 1) (arg! argc 2))
               (prim-return! argc (arg! argc 2)))
             0)))
      ((= n 146) (prim-return! argc (st-int (inst-size rcv))))
      ((= n 147)
       ; SystemDictionary>>interruptsEnabled: : Ctrl-C sondé ou non ; renvoie l'ancien état
       (let ((old st-intr-on))
         (set! st-intr-on (if (= (arg! argc 1) st-true) 1 0))
         (prim-return! argc (st-bool old))))
      (else (run-prim5! n argc)))))
