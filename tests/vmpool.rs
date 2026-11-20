//! Groupe de fils des VM enfants (`vm::vm::pool`, placement `pool` de `fs::VM_SPAWN`) : binaire à
//! part, un seul test (la taille du groupe est celle du processus). Beaucoup d'enfants garés
//! n'occupent pas de fil ; un fil coincé dans une instruction longue est relevé par un autre.

use vm::lang::{CompileOptions, compile_named};
use vm::vm::pool;

const LIB: &str = r#"
(define num-b (sb-new))
(define (num-str n) (set-sbuf-len! num-b 0) (sb-uint! num-b n) num-b)
(define int-b (sb-new))
(define (vm-spawn-pool)
  (let ((b (sb-new)))
    (sb-puts! b "pool ") (sb-uint! b (heap-end)) (sb-putc! b 32) (sb-uint! b (heap-end))
    (sys 76 (sb-str b) (sb-len b) 0 0)))
(define (vm-send id s n) (let ((b (num-str id))) (sys 77 (sb-str b) (sb-len b) s n)))
(define vm-buf (malloc 4096))
(define (vm-state id) (let ((b (num-str id))) (sys 79 (sb-str b) (sb-len b) 0 0)))
(define (vm-recv id)
  (let ((b (num-str id)) (n 0))
    (set! n (sys 78 (sb-str b) (sb-len b) 0 0))
    (if (>= n 0) (sys 21 vm-buf 4096 0 0))
    n))
(define (on-msg n) 0)
(set-handler 19 on-msg)
(define (parse-int n)
  (let ((i 0) (v 0) (neg 0))
    (if (= (load u8 vm-buf) 45) (begin (set! neg 1) (set! i 1)))
    (while (< i n) (set! v (+ (* v 10) (- (load u8 (+ vm-buf i)) 48))) (set! i (+ i 1)))
    (if neg (- v) v)))
(define (send-int id v) (set-sbuf-len! int-b 0) (sb-int! int-b v) (vm-send id (sb-str int-b) (sb-len int-b)))
(define (recv-int id)
  (let ((n (vm-recv id)))
    (while (< n 0) (idle -1) (sti) (cli) (set! n (vm-recv id)))
    (parse-int n)))
; message de id avant us microsecondes, ou -1
(define (recv-before id us)
  (let ((n (vm-recv id)) (end (+ (clock) us)))
    (while (and (< n 0) (< (clock) end)) (idle 1000) (sti) (cli) (set! n (vm-recv id)))
    (if (< n 0) -1 (parse-int n))))
"#;

fn run(src: &str, heap_cells: u64) -> Vec<i64> {
    let full = format!("{LIB}\n{src}");
    let opts = CompileOptions {
        heap_cells,
        ..CompileOptions::default()
    };
    let compiled = compile_named(&[("prog", &full)], &opts).unwrap_or_else(|e| panic!("{e}"));
    let mut m = compiled.vm(1 << 16).unwrap();
    m.set_jit_options(true, 1, false);
    assert_eq!(m.run(), Ok(()));
    m.output().to_vec()
}

#[test]
fn the_pool_runs_many_children_on_few_threads_and_relieves_a_stuck_one() {
    // 200 enfants, chacun garé jusqu'à sa demande, sur 2 fils
    pool::set_threads(2);
    let out = run(
        "(define n 200)
(define ids (malloc (* 8 n)))
(define i 0)
(define child 0)
(while (< i n)
  (let ((id (vm-spawn-pool)))
    (if (= id 0)
        (begin (set! child 1) (set! i n))
        (begin (store (+ ids (* 8 i)) id) (set! i (+ i 1))))))
(if child
    (let ((k (recv-int 0)) (s 0) (j 0))
      (while (< j k) (set! s (+ s j)) (set! j (+ j 1)))
      (send-int 0 s))
    (let ((t 0) (j 0))
      (set! j 0)
      (while (< j n) (send-int (load (+ ids (* 8 j))) (+ 1000 j)) (set! j (+ j 1)))
      (set! j 0)
      (while (< j n) (set! t (+ t (recv-int (load (+ ids (* 8 j)))))) (set! j (+ j 1)))
      (print t)))",
        1 << 16,
    );
    let expected: i64 = (0..200i64).map(|j| (1000 + j) * (999 + j) / 2).sum();
    assert_eq!(out, vec![expected]);
    let st = pool::stats();
    assert_eq!(st.tasks, 200);
    // un fil par enfant aurait fait 200 fils ; seuls 2, plus d'éventuels fils de relève (une
    // tranche ralentie par une machine chargée)
    assert!(st.spawned as usize <= 2 + st.relief as usize, "{st:?}");
    assert!(st.threads <= 2 + st.stuck, "{st:?}");

    // un seul fil : A reste dans une tranche sans fin (chaque instruction compare deux zones de
    // 64 Mo jamais écrites, dans la moitié haute du tas : le début porte les tampons de `malloc`,
    // `mem-cmp` s'y arrêterait au premier octet) ; B ne répond que si un fil de relève vient
    // prendre le relais
    pool::set_threads(1);
    let before = pool::stats().relief;
    let (from, n) = (1u64 << 27, 1u64 << 26);
    let out = run(
        &format!(
            "(define a (vm-spawn-pool))
(if (= a 0)
    (while 1 (mem-cmp (+ (heap-base) {from}) (+ (heap-base) {from} {n}) {n}))
    (let ((b (vm-spawn-pool)))
      (if (= b 0)
          (send-int 0 (+ 1 (recv-int 0)))
          (begin (send-int b 41) (print (recv-before b 20000000)) (print (vm-state a))))))"
        ),
        1 << 25,
    );
    assert_eq!(out, vec![42, 1], "B répond, A tourne encore");
    let st = pool::stats();
    assert!(st.relief > before, "aucun fil de relève : {st:?}");
}
