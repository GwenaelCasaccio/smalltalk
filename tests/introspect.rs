//! Introspection du Lisp par lui-même (prélude `debug.lisp`) : le compilateur Rust sert d'oracle
//! (désassembleur, mnémoniques, piles d'appels, métadonnées).

use vm::instr::{Instr, OPCODES};
use vm::lang::{CompileOptions, Compiled, compile_named};

fn compiled(src: &str) -> Compiled {
    let opts = CompileOptions {
        heap_cells: 1 << 17,
        prelude: true,
    };
    compile_named(&[("prog.lisp", src)], &opts).unwrap_or_else(|e| panic!("compile error: {e}"))
}

/// Texte écrit par le programme, et la VM (pour comparer à ce que voit Rust).
fn run(c: &Compiled) -> (String, vm::Vm) {
    let mut vm = c.vm(1 << 14).unwrap();
    let r = vm.run();
    let text = String::from_utf8(vm.text()).unwrap();
    assert!(r.is_ok() || matches!(r, Err(vm::VmError::Trap(_))), "{r:?} {text}");
    (text, vm)
}

fn text(src: &str) -> String {
    run(&compiled(src)).0
}

#[test]
fn the_lisp_disassembler_matches_the_vm_disassembler() {
    // tout le programme, prélude compris : même texte à l'octet près
    let src = "(define (f x) (if (< x 0) (- x) (let ((i 0)) (while (< i x) (set! i (+ i 1))) i)))
               (define (g) (call f 3))
               (print (g))
               (dbg-disasm-range-into! (dbg-out-reset!) 0 (dbg-code-size))
               (put-str (sb-str dbg-out))";
    let c = compiled(src);
    let (text, _) = run(&c);
    assert_eq!(text, c.disasm());
    // une seule fonction : sa section du listing
    let c = compiled("(define (f x) (while (> x 0) (set! x (- x 1))) x) (dbg-disasm \"f\") (print (dbg-disasm \"absente\"))");
    let (text, vm) = run(&c);
    let full = c.disasm();
    let start = full.find("\nf:\n").unwrap() + 1;
    let section: String = full[start..]
        .lines()
        .take_while(|l| !l.ends_with(':') || l.starts_with("f:") || l.starts_with('L'))
        .map(|l| format!("{l}\n"))
        .collect();
    assert_eq!(text, section);
    assert_eq!(vm.output(), [0]);
}

#[test]
fn every_opcode_has_the_vm_mnemonic_and_operands() {
    // chaque opcode, opérandes 5 et 2 quand il en a : même texte que Display de Instr
    let c = compiled(
        "(let ((op 0) (b (sb-new)))
           (while (< op (dbg-opcode-count))
             (dbg-instr-into! b op 5 2 0)
             (sb-putc! b 10)
             (set! op (+ op 1)))
           (put-str (sb-str b)))",
    );
    let (text, _) = run(&c);
    let want: String = (0..OPCODES)
        .map(|op| {
            let i = [[op, 5, 2], [op, 5, 0], [op, 0, 0]].into_iter().find_map(Instr::decode).unwrap();
            format!("{i}\n")
        })
        .collect();
    assert_eq!(text, want);
    assert_eq!(text.lines().count() as u64, OPCODES);
}

#[test]
fn the_lisp_backtrace_matches_the_rust_backtrace() {
    let src = "(define (leaf a b)
  (let ((q (+ a b)) (r 0))
    (dbg-backtrace)
    (trap 3)
    (return q)))
(define (node n)
  (let ((m (* n 3)))
    (return (leaf n m))))
(define (top) (return (node -4)))
(top)
";
    let c = compiled(src);
    let (text, vm) = run(&c);
    let rust = c.detailed_backtrace(&vm);
    let lisp: Vec<&str> = text.lines().collect();
    assert_eq!(lisp.len(), rust.len());
    // le cadre le plus interne : à l'appel de dbg-backtrace dans Lisp, au trap pour Rust
    let strip = |s: &str| s.split_once(' ').map(|(_, rest)| rest.to_string()).unwrap();
    assert!(lisp[0].starts_with("#0 leaf+"), "{}", lisp[0]);
    assert!(lisp[0].ends_with("(prog.lisp:3) a=-4 b=-12 q=-16 r=0"), "{}", lisp[0]);
    assert!(rust[0].ends_with("(prog.lisp:4) a=-4 b=-12 q=-16 r=0"), "{}", rust[0]);
    for (i, (l, r)) in lisp.iter().zip(&rust).enumerate().skip(1) {
        assert_eq!(*l, format!("#{i} {r}"), "cadre {i}");
    }
    assert_eq!(strip(lisp[1]), strip(&format!("#1 {}", rust[1])));
    assert!(lisp[3].starts_with("#3 main+"), "{}", lisp[3]);
}

#[test]
fn metadata_queries_from_lisp() {
    let src = "(struct pt x (y i16))
(struct box (lo pt) (hi pt) (tag u8) (s i8) (w u16) (z u32) (n i32))
(define counter 41)
(let ((hidden 3)) (print hidden))
(define (twice v)
  (return (* 2 v)))
(define (show)
  (let ((f (dbg-function-named \"twice\")) (b (sb-new)))
    (print (= (dbg-function-at (dbg-fn-entry f)) f))
    (print (= (dbg-function-at (- (dbg-fn-end f) 1)) f))
    (print (dbg-line-at (dbg-fn-entry f)))
    (put-str (dbg-source-at (dbg-fn-entry f))) (putchar 10)
    (put-str (sb-str (dbg-source-into! b f))) (putchar 10)
    (print (vec-len (dbg-fn-params f)))
    (print (dbg-global-value (dbg-global-named \"counter\")))
    (print (dbg-global-flags (dbg-global-named \"hidden\")))
    (print (dbg-global-named \"absente\"))
    (print (dbg-function-named \"absente\"))
    (print (dbg-function-at 1000000000))
    (print (dbg-struct-size (dbg-struct-named \"box\")))
    (return 0)))
(show)
(let ((p (malloc (sizeof box))))
  (set-pt-x! (box-lo p) -9) (set-pt-y! (box-lo p) -2) (set-pt-x! (box-hi p) 7) (set-pt-y! (box-hi p) 300)
  (set-box-tag! p 255) (set-box-s! p -1) (set-box-w! p 65535) (set-box-z! p 4294967295) (set-box-n! p -5)
  (dbg-describe p \"box\") (putchar 10)
  (dbg-describe p \"inconnue\") (putchar 10))
(print (twice counter))
";
    let c = compiled(src);
    let (text, vm) = run(&c);
    assert_eq!(
        text,
        "prog.lisp\n(define (twice v)\n  (return (* 2 v)))\n\
         box{lo=pt{x=-9 y=-2} hi=pt{x=7 y=300} tag=255 s=-1 w=65535 z=4294967295 n=-5}\ninconnue?\n"
    );
    let size = c.debug.structs.iter().find(|s| s.name == "box").unwrap().size as i64;
    // entrée de twice (sans locaux, donc sans alloc) : sa première instruction, ligne 6
    assert_eq!(vm.output(), [3, 1, 1, 6, 1, 41, 1, 0, 0, 0, size, 82]);
}

#[test]
fn programs_without_metadata_get_nothing() {
    // une VM créée sans les métadonnées : les recherches rendent 0, rien ne plante
    let c = compiled(
        "(print (dbg-load!)) (print (dbg-function-count)) (print (dbg-function-at 3)) (print (dbg-line-at 3)) (print (dbg-source-at 3)) (print (dbg-global-named \"x\"))",
    );
    let mut vm = vm::Vm::with_memory(c.code.clone(), c.memory_cells as usize + 4096).unwrap();
    vm.run().unwrap();
    assert_eq!(vm.output(), [0, 0, 0, 0, 0, 0]);
}

#[test]
fn frame_pointer_form() {
    // 0 au niveau principal ; dans une fonction (non inlinée : return), son propre cadre, dont
    // l'ancien fp est celui de l'appelant (lu tant que le cadre existe)
    let out = text(
        "(define (caller-of-me) (return (dbg-caller-fp (frame-pointer))))
         (define (inner outer-fp) (return (= (dbg-caller-fp (frame-pointer)) outer-fp)))
         (define (outer) (return (inner (frame-pointer))))
         (put-str (if (= (frame-pointer) 0) \"main0 \" \"?\"))
         (put-str (if (= (caller-of-me) 0) \"caller0 \" \"?\"))
         (put-str (if (outer) \"nested\" \"?\"))",
    );
    assert_eq!(out, "main0 caller0 nested");
}
