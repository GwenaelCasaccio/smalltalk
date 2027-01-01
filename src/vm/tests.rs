use super::*;
use Instr::*;

const MEM: usize = 64;

fn vm(code: Vec<Instr>) -> Vm {
    Vm::with_memory(code, MEM).unwrap()
}

fn run(code: Vec<Instr>) -> Vm {
    let mut v = vm(code);
    v.run().unwrap();
    v
}

fn run_err(code: Vec<Instr>) -> VmError {
    vm(code).run().unwrap_err()
}

// ---- étape 1 : pile et contrôle de base ----

#[test]
fn halt_stops_cleanly() {
    let v = run(vec![Halt]);
    assert_eq!(v.sp(), 0);
}

#[test]
fn nop_does_nothing() {
    let v = run(vec![Nop, Nop, Halt]);
    assert_eq!(v.stack(), vec![]);
}

#[test]
fn push_and_pop() {
    let v = run(vec![Push(1), Push(2), Push(3), Pop, Halt]);
    assert_eq!(v.stack(), vec![1, 2]);
}

#[test]
fn dup_duplicates_top() {
    let v = run(vec![Push(7), Dup, Halt]);
    assert_eq!(v.stack(), vec![7, 7]);
}

#[test]
fn print_pops_and_outputs_signed() {
    let v = run(vec![Push(5), Print, Push(-3i64 as u64), Print, Halt]);
    assert_eq!(v.output(), &[5, -3]);
    assert_eq!(v.sp(), 0);
}

#[test]
fn pop_on_empty_underflows() {
    assert_eq!(run_err(vec![Pop]), VmError::StackUnderflow);
}

#[test]
fn dup_on_empty_underflows() {
    assert_eq!(run_err(vec![Dup]), VmError::StackUnderflow);
}

#[test]
fn print_on_empty_underflows() {
    assert_eq!(run_err(vec![Print]), VmError::StackUnderflow);
}

#[test]
fn push_beyond_memory_overflows() {
    let code: Vec<Instr> = (0..=MEM as u64).map(Push).collect();
    assert_eq!(run_err(code), VmError::StackOverflow);
}

#[test]
fn filling_memory_exactly_is_ok() {
    let mut code: Vec<Instr> = (0..MEM as u64).map(Push).collect();
    code.push(Halt);
    assert_eq!(run(code).sp(), MEM as u64);
}

#[test]
fn running_off_the_end_is_an_error() {
    assert_eq!(run_err(vec![Push(1)]), VmError::IpOutOfRange(1));
    assert_eq!(run_err(vec![]), VmError::IpOutOfRange(0));
}

#[test]
fn step_reports_status() {
    let mut v = vm(vec![Nop, Halt]);
    assert_eq!(v.step().unwrap(), Status::Running);
    assert_eq!(v.step().unwrap(), Status::Halted);
}

// ---- étapes 2-4 : arithmétique, overflow, bits, comparaisons ----

fn bin(op: Instr, a: i64, b: i64) -> Vec<i64> {
    run(vec![Push(a as u64), Push(b as u64), op, Halt])
        .stack()
        .into_iter()
        .map(|x| x as i64)
        .collect()
}

fn bin_err(op: Instr, a: i64, b: i64) -> VmError {
    run_err(vec![Push(a as u64), Push(b as u64), op, Halt])
}

#[test]
fn arithmetic_basic() {
    assert_eq!(bin(Add, 2, 3), [5]);
    assert_eq!(bin(Add, -2, -3), [-5]);
    assert_eq!(bin(Sub, 2, 5), [-3]);
    assert_eq!(bin(Mul, -4, 6), [-24]);
    assert_eq!(bin(Div, 7, 2), [3]);
    assert_eq!(bin(Div, -7, 2), [-3]);
    assert_eq!(bin(Mod, 7, 3), [1]);
    assert_eq!(bin(Mod, -7, 3), [-1]);
}

#[test]
fn operand_order_is_a_then_b() {
    assert_eq!(bin(Sub, 10, 3), [7]);
    assert_eq!(bin(Div, 10, 5), [2]);
}

#[test]
fn arithmetic_overflow_is_an_error() {
    assert_eq!(bin_err(Add, i64::MAX, 1), VmError::Overflow);
    assert_eq!(bin_err(Sub, i64::MIN, 1), VmError::Overflow);
    assert_eq!(bin_err(Mul, i64::MAX, 2), VmError::Overflow);
    assert_eq!(bin_err(Div, i64::MIN, -1), VmError::Overflow);
    assert_eq!(bin_err(Mod, i64::MIN, -1), VmError::Overflow);
}

#[test]
fn arithmetic_at_the_limits_is_fine() {
    assert_eq!(bin(Add, i64::MAX, 0), [i64::MAX]);
    assert_eq!(bin(Sub, i64::MIN, 0), [i64::MIN]);
    assert_eq!(bin(Add, i64::MAX, i64::MIN), [-1]);
}

#[test]
fn division_by_zero() {
    assert_eq!(bin_err(Div, 1, 0), VmError::DivByZero);
    assert_eq!(bin_err(Mod, 1, 0), VmError::DivByZero);
}

#[test]
fn neg() {
    let r = |a: i64| run(vec![Push(a as u64), Neg, Halt]).stack()[0] as i64;
    assert_eq!(r(5), -5);
    assert_eq!(r(-5), 5);
    assert_eq!(r(0), 0);
    assert_eq!(run_err(vec![Push(i64::MIN as u64), Neg]), VmError::Overflow);
}

#[test]
fn overflow_variants_push_result_then_flag() {
    assert_eq!(bin(AddOvf, 1, 2), [3, 0]);
    assert_eq!(bin(AddOvf, i64::MAX, 1), [i64::MIN, 1]);
    assert_eq!(bin(SubOvf, 5, 3), [2, 0]);
    assert_eq!(bin(SubOvf, i64::MIN, 1), [i64::MAX, 1]);
    assert_eq!(bin(MulOvf, 6, 7), [42, 0]);
    assert_eq!(bin(MulOvf, i64::MAX, 2), [-2, 1]);
    assert_eq!(bin(MulOvf, i64::MIN, -1), [i64::MIN, 1]);
}

#[test]
fn binary_operations_underflow() {
    for op in [
        Add, Sub, Mul, Div, Mod, AddOvf, SubOvf, MulOvf, And, Or, Xor, Shl, Shr, Shru, Eq, Neq, Gt, Gte, Lt, Lte,
    ] {
        assert_eq!(run_err(vec![op]), VmError::StackUnderflow, "{op:?} sans opérande");
        assert_eq!(run_err(vec![Push(1), op]), VmError::StackUnderflow, "{op:?} à 1 opérande");
    }
    assert_eq!(run_err(vec![Neg]), VmError::StackUnderflow);
    assert_eq!(run_err(vec![Not]), VmError::StackUnderflow);
}

#[test]
fn bitwise() {
    assert_eq!(bin(And, 0b1100, 0b1010), [0b1000]);
    assert_eq!(bin(Or, 0b1100, 0b1010), [0b1110]);
    assert_eq!(bin(Xor, 0b1100, 0b1010), [0b0110]);
    assert_eq!(bin(Xor, 5, -1), [!5]);
    assert_eq!(bin(And, -1, i64::MIN), [i64::MIN]);
}

#[test]
fn logical_not() {
    let r = |a: i64| run(vec![Push(a as u64), Not, Halt]).stack()[0];
    assert_eq!(r(0), 1);
    assert_eq!(r(1), 0);
    assert_eq!(r(-7), 0);
}

#[test]
fn shifts() {
    assert_eq!(bin(Shl, 1, 4), [16]);
    assert_eq!(bin(Shl, 1, 63), [i64::MIN]);
    assert_eq!(bin(Shr, -16, 2), [-4]);
    assert_eq!(bin(Shr, 16, 2), [4]);
    assert_eq!(bin(Shru, -1, 60), [15]);
    assert_eq!(bin(Shru, -1, 0), [-1]);
    assert_eq!(bin_err(Shl, 1, 64), VmError::InvalidShift(64));
    assert_eq!(bin_err(Shr, 1, 100), VmError::InvalidShift(100));
    assert_eq!(bin_err(Shru, 1, 64), VmError::InvalidShift(64));
    // un décalage "négatif" est un très grand u64
    assert_eq!(bin_err(Shl, 1, -1), VmError::InvalidShift(u64::MAX));
}

#[test]
fn comparisons_are_signed() {
    assert_eq!(bin(Eq, 3, 3), [1]);
    assert_eq!(bin(Eq, 3, 4), [0]);
    assert_eq!(bin(Neq, 3, 4), [1]);
    assert_eq!(bin(Neq, 3, 3), [0]);
    assert_eq!(bin(Gt, 4, 3), [1]);
    assert_eq!(bin(Gt, 3, 3), [0]);
    assert_eq!(bin(Gte, 3, 3), [1]);
    assert_eq!(bin(Gte, 2, 3), [0]);
    assert_eq!(bin(Lt, 2, 3), [1]);
    assert_eq!(bin(Lt, 3, 3), [0]);
    assert_eq!(bin(Lte, 3, 3), [1]);
    assert_eq!(bin(Lte, 4, 3), [0]);
    // -1 est plus petit que 0 (et non u64::MAX)
    assert_eq!(bin(Lt, -1, 0), [1]);
    assert_eq!(bin(Gt, -1, 0), [0]);
    assert_eq!(bin(Gt, i64::MAX, i64::MIN), [1]);
}

#[test]
fn operations_leave_rest_of_stack_untouched() {
    let v = run(vec![Push(9), Push(2), Push(3), Add, Halt]);
    assert_eq!(v.stack(), vec![9, 5]);
}

// ---- étape 5 : sauts ----

#[test]
fn jump_skips_instructions() {
    let v = run(vec![Jump(3), Push(1), Push(2), Push(3), Halt]);
    assert_eq!(v.stack(), vec![3]);
}

#[test]
fn jump_backwards_loops() {
    // 0: push 0 ; 1: push 1 ; 2: add ; 3: dup ; 4: push 3 ; 5: lt ; 6: jmp_if_true 1 ; halt
    let v = run(vec![Push(0), Push(1), Add, Dup, Push(3), Lt, JmpIfTrue(1), Halt]);
    assert_eq!(v.stack(), vec![3]);
}

#[test]
fn conditional_jumps() {
    let taken = |cond: i64, instr: fn(u64) -> Instr| {
        let v = run(vec![Push(cond as u64), instr(3), Push(100), Halt]);
        v.stack().is_empty()
    };
    assert!(taken(1, JmpIfTrue));
    assert!(taken(-5, JmpIfTrue));
    assert!(!taken(0, JmpIfTrue));
    assert!(taken(0, JmpIfFalse));
    assert!(!taken(1, JmpIfFalse));
}

#[test]
fn conditional_jumps_pop_condition() {
    let v = run(vec![Push(7), Push(1), JmpIfTrue(3), Halt]);
    assert_eq!(v.stack(), vec![7]);
}

#[test]
fn conditional_jump_underflow() {
    assert_eq!(run_err(vec![JmpIfTrue(0)]), VmError::StackUnderflow);
    assert_eq!(run_err(vec![JmpIfFalse(0)]), VmError::StackUnderflow);
}

#[test]
fn bad_jump_targets() {
    assert_eq!(run_err(vec![Jump(1)]), VmError::BadJump(1));
    assert_eq!(run_err(vec![Push(1), JmpIfTrue(99), Halt]), VmError::BadJump(99));
    assert_eq!(run_err(vec![Push(0), JmpIfFalse(u64::MAX), Halt]), VmError::BadJump(u64::MAX));
}

/// Table de sauts : `[Push(i), JumpTable(3), Jump(7), Jump(9), Jump(11), défaut…]`.
fn jump_table_with(i: u64) -> Vm {
    run(vec![
        Push(i),
        JumpTable(3),
        Jump(7),
        Jump(9),
        Jump(11),
        Push(99),
        Halt,
        Push(10),
        Halt,
        Push(11),
        Halt,
        Push(12),
        Halt,
    ])
}

#[test]
fn jump_table_selects_by_index_and_defaults_outside() {
    for (i, want, n) in [
        (0, 10, 5),
        (1, 11, 5),
        (2, 12, 5),
        (3, 99, 4),
        (u64::MAX, 99, 4),
        (i64::MAX as u64, 99, 4),
        (i64::MIN as u64, 99, 4),
    ] {
        let v = jump_table_with(i);
        assert_eq!(v.stack(), vec![want], "index {i}");
        assert_eq!(v.instructions(), n, "index {i}");
    }
    // table vide : toujours le défaut, l'instruction qui suit
    assert_eq!(run(vec![Push(0), JumpTable(0), Push(7), Halt]).stack(), vec![7]);
}

#[test]
fn jump_table_errors() {
    assert_eq!(run_err(vec![JumpTable(1), Halt]), VmError::StackUnderflow);
    // cible hors du code, au-delà de la fin, ou adresse qui dépasse 64 bits
    assert_eq!(run_err(vec![Push(0), JumpTable(1)]), VmError::BadJump(2));
    assert_eq!(run_err(vec![Push(5), JumpTable(u64::MAX), Halt]), VmError::BadJump(7));
    assert_eq!(run_err(vec![Push(u64::MAX), JumpTable(u64::MAX), Halt]), VmError::BadJump(u64::MAX));
}

#[test]
fn untaken_jump_with_bad_target_is_not_an_error() {
    run(vec![Push(0), JmpIfTrue(99), Halt]);
}

// ---- étape 6 : alloc/free, load/store ----

#[test]
fn alloc_reserves_zeroed_cells() {
    let v = run(vec![Alloc(3), Halt]);
    assert_eq!(v.stack(), vec![0, 0, 0]);
}

#[test]
fn alloc_zeroes_stale_data() {
    let v = run(vec![Push(9), Push(9), Pop, Pop, Alloc(2), Halt]);
    assert_eq!(v.stack(), vec![0, 0]);
}

#[test]
fn alloc_zero_is_a_noop() {
    assert_eq!(run(vec![Alloc(0), Halt]).sp(), 0);
}

#[test]
fn alloc_overflow() {
    assert_eq!(run_err(vec![Alloc(MEM as u64 + 1)]), VmError::StackOverflow);
    assert_eq!(run_err(vec![Alloc(u64::MAX)]), VmError::StackOverflow);
    assert_eq!(run_err(vec![Push(1), Alloc(MEM as u64)]), VmError::StackOverflow);
    assert_eq!(run(vec![Alloc(MEM as u64), Halt]).sp(), MEM as u64);
}

#[test]
fn free_releases_cells() {
    let v = run(vec![Push(1), Alloc(4), Free(3), Halt]);
    assert_eq!(v.stack(), vec![1, 0]);
    assert_eq!(run(vec![Alloc(2), Free(2), Halt]).sp(), 0);
    assert_eq!(run(vec![Free(0), Halt]).sp(), 0);
}

#[test]
fn free_too_many_underflows() {
    assert_eq!(run_err(vec![Free(1)]), VmError::StackUnderflow);
    assert_eq!(run_err(vec![Push(1), Free(2)]), VmError::StackUnderflow);
}

#[test]
fn local_load_store() {
    let v = run(vec![
        Alloc(2),
        Push(11),
        StoreLocal(1),
        Push(22),
        StoreLocal(0),
        LoadLocal(1),
        LoadLocal(0),
        Halt,
    ]);
    assert_eq!(v.stack(), vec![22, 11, 11, 22]);
}

#[test]
fn local_access_outside_stack_fails() {
    assert!(matches!(run_err(vec![LoadLocal(0)]), VmError::BadAddress(_)));
    assert!(matches!(run_err(vec![Alloc(1), LoadLocal(1)]), VmError::BadAddress(_)));
    assert!(matches!(run_err(vec![Push(1), StoreLocal(5)]), VmError::BadAddress(_)));
    assert!(matches!(run_err(vec![Alloc(1), LoadLocal(-1)]), VmError::BadAddress(_)));
    assert!(matches!(run_err(vec![Alloc(1), LoadLocal(i64::MIN)]), VmError::BadAddress(_)));
}

#[test]
fn store_local_needs_a_value() {
    assert_eq!(run_err(vec![StoreLocal(0)]), VmError::StackUnderflow);
}

#[test]
fn indirect_load_store() {
    // les adresses sont en octets : la cellule 1 est à l'adresse 8
    let v = run(vec![Alloc(3), Push(8), Push(77), Store, Push(8), Load, Halt]);
    assert_eq!(v.stack(), vec![0, 77, 0, 77]);
}

#[test]
fn sized_loads_zero_and_sign_extend() {
    let w = 0x8180_7F01_FFEE_DDCCu64;
    let load = |i: Instr, addr: u64| run(vec![Alloc(1), Push(0), Push(w), Store, Push(addr), i, Halt]).stack()[1];
    assert_eq!(load(Load8, 0), 0xCC);
    assert_eq!(load(Load8S, 0), 0xFFFF_FFFF_FFFF_FFCC);
    assert_eq!(load(Load8S, 4), 1);
    assert_eq!(load(Load16, 0), 0xDDCC);
    assert_eq!(load(Load16S, 2), 0xFFFF_FFFF_FFFF_FFEE);
    assert_eq!(load(Load16S, 6), 0xFFFF_FFFF_FFFF_8180);
    assert_eq!(load(Load32, 0), 0xFFEE_DDCC);
    assert_eq!(load(Load32S, 0), 0xFFFF_FFFF_FFEE_DDCC);
    assert_eq!(load(Load32S, 4), 0xFFFF_FFFF_8180_7F01);
    assert_eq!(load(Load, 0), w);
    // accès non aligné
    assert_eq!(load(Load16, 1), 0xEEDD);
}

#[test]
fn sized_stores_write_only_their_bytes() {
    let store = |i: Instr, addr: u64| run(vec![Alloc(2), Push(addr), Push(u64::MAX), i, Halt]).stack();
    assert_eq!(store(Store8, 1), vec![0xFF00, 0]);
    assert_eq!(store(Store16, 7), vec![0xFF << 56, 0xFF]);
    assert_eq!(store(Store32, 4), vec![0xFFFF_FFFF << 32, 0]);
    assert_eq!(store(Store, 8), vec![0, u64::MAX]);
}

#[test]
fn sized_access_must_fit_below_sp() {
    // sp = 1 cellule = 8 octets
    assert_eq!(run_err(vec![Alloc(1), Push(8), Load8]), VmError::BadAddress(8));
    assert_eq!(run_err(vec![Alloc(1), Push(7), Load16]), VmError::BadAddress(7));
    assert_eq!(run_err(vec![Alloc(1), Push(5), Load32S]), VmError::BadAddress(5));
    assert_eq!(run_err(vec![Alloc(1), Push(1), Load]), VmError::BadAddress(1));
    assert_eq!(run_err(vec![Alloc(1), Push(8), Push(1), Store8]), VmError::BadAddress(8));
    assert_eq!(run_err(vec![Alloc(1), Push(u64::MAX), Load8]), VmError::BadAddress(u64::MAX));
    assert!(run(vec![Alloc(1), Push(7), Load8, Halt]).stack().len() == 2);
}

#[test]
fn putchar_logs_low_byte_in_order_with_print() {
    let v = run(vec![Push(72), PutChar, Push(7), Print, Push(0x1_41), PutChar, Halt]);
    assert_eq!(v.log(), [Out::Char(72), Out::Int(7), Out::Char(0x41)]);
    assert_eq!(v.output(), &[7]);
    assert_eq!(v.text(), b"HA");
    assert_eq!(run_err(vec![PutChar]), VmError::StackUnderflow);
}

#[test]
fn the_irq_key_is_polled_sparsely_and_consumed() {
    let ctrl_c = u64::from(b'c') | crate::term::CTRL;
    let code = |n: usize| {
        let mut c = vec![Push(ctrl_c), SetIrqKey];
        for _ in 0..n {
            c.extend([Sti, Cli]);
        }
        c.extend([ReadKey, ReadKey, Halt]);
        c
    };
    let mut v = vm(code(511));
    v.feed_keys([65, ctrl_c, 66]);
    v.run().unwrap();
    assert_eq!(v.pending_interrupts(), 0);
    assert_eq!(v.stack(), [65, ctrl_c]);
    let mut v = vm(code(512));
    v.feed_keys([65, ctrl_c, 66]);
    v.run().unwrap();
    assert_eq!(v.pending_interrupts(), 1 << crate::signal::SIGINT);
    assert_eq!(v.stack(), [65, 66]);
}

#[test]
fn readkey_reads_fed_events_then_eof() {
    let mut v = vm(vec![ReadKey, ReadKey, ReadKey, Halt]);
    v.feed_keys([65, 66]);
    v.run().unwrap();
    assert_eq!(v.stack(), [65, 66, u64::MAX]);
}

#[test]
fn termsize_and_flush() {
    let mut v = vm(vec![Flush, TermSize, Halt]);
    v.set_term_size(100, 30);
    v.run().unwrap();
    assert_eq!(v.stack(), [100 * 65536 + 30]);
}

struct Capture(alloc::sync::Arc<crate::sys::Mutex<Vec<u8>>>);
impl crate::term::Io for Capture {
    fn read_key(&mut self) -> Option<u64> {
        Some(7)
    }
    fn put(&mut self, b: u8) {
        self.0.lock().unwrap().push(b);
    }
    fn flush(&mut self) {
        self.0.lock().unwrap().push(b'!');
    }
    fn size(&self) -> (u16, u16) {
        (1, 2)
    }
    fn suspend(&mut self) {
        self.0.lock().unwrap().push(b'<');
    }
    fn resume(&mut self) {
        self.0.lock().unwrap().push(b'>');
    }
}

#[test]
fn exec_tty_releases_the_terminal_and_prints_the_result_afterwards() {
    let buf = Default::default();
    let mut code = sys(fs::EXEC_TTY, 400, 5, 0, 0);
    code.extend(sys(fs::LEN, 0, 0, 0, 0));
    code.push(Halt);
    let mut v = vm(code);
    v.mem.write_bytes(400, b"echo\0").unwrap();
    v.set_fs(Box::new(fs::MemFs::new()));
    v.set_io(Box::new(Capture(alloc::sync::Arc::clone(&buf))));
    v.run().unwrap();
    assert_eq!(*buf.lock().unwrap(), b"<>\n");
    assert_eq!(v.stack(), [0, 0]);
}

#[test]
fn io_receives_output_instead_of_the_log() {
    let buf = Default::default();
    let mut v = vm(vec![Push(65), PutChar, Flush, ReadKey, TermSize, Halt]);
    v.set_io(Box::new(Capture(alloc::sync::Arc::clone(&buf))));
    v.run().unwrap();
    assert_eq!(*buf.lock().unwrap(), b"A!");
    assert!(v.text().is_empty());
    assert_eq!(v.stack(), [7, 65538]);
}

fn sys(op: u64, p1: u64, l1: u64, p2: u64, l2: u64) -> Vec<Instr> {
    vec![Push(p1), Push(l1), Push(p2), Push(l2), Push(op), Sys]
}

#[test]
fn sys_without_fs_is_enosys() {
    let mut v = vm([sys(fs::CWD, 0, 0, 0, 0), vec![Halt]].concat());
    v.run().unwrap();
    assert_eq!(v.stack(), [(-fs::ENOSYS) as u64]);
}

#[test]
fn sys_reads_strings_and_fetches_results() {
    let mut code = sys(fs::WRITE_FILE, 400, 1, 410, 5); // "f" <- "hello"
    code.extend(sys(fs::READ_FILE, 400, 1, 0, 0));
    code.extend(sys(fs::LEN, 0, 0, 0, 0));
    code.extend(sys(fs::FETCH, 300, 3, 0, 0)); // capacité 3 : copie tronquée
    code.extend(sys(fs::STAT_KIND, 400, 1, 0, 0));
    code.extend(sys(fs::STAT_KIND, 410, 1, 0, 0)); // "h" n'existe pas
    code.push(Halt);
    let mut v = vm(code);
    v.mem.write_bytes(400, b"f").unwrap();
    v.mem.write_bytes(410, b"hello").unwrap();
    v.set_fs(Box::new(fs::MemFs::new()));
    v.run().unwrap();
    assert_eq!(v.stack(), [0, 5, 5, 3, 0, (-fs::ENOENT) as u64]);
    assert_eq!(v.mem.read_bytes(300, 3).unwrap(), b"hel");
}

#[test]
fn sys_with_bad_address_is_an_error() {
    let mut v = vm([sys(fs::MKDIR, 1 << 40, 4, 0, 0), vec![Halt]].concat());
    v.set_fs(Box::new(fs::MemFs::new()));
    assert!(matches!(v.run().unwrap_err(), VmError::BadAddress(_)));
}

#[test]
fn sized_underflow() {
    assert_eq!(run_err(vec![Load8]), VmError::StackUnderflow);
    assert_eq!(run_err(vec![Push(0), Store16]), VmError::StackUnderflow);
}

#[test]
fn indirect_access_must_be_below_sp() {
    assert_eq!(run_err(vec![Push(0), Load, Halt]), VmError::BadAddress(0));
    assert_eq!(run_err(vec![Push(5), Load]), VmError::BadAddress(5));
    assert_eq!(run_err(vec![Alloc(1), Push(8), Push(9), Store]), VmError::BadAddress(8));
    assert_eq!(run_err(vec![Push(u64::MAX), Load]), VmError::BadAddress(u64::MAX));
}

#[test]
fn indirect_underflow() {
    assert_eq!(run_err(vec![Load]), VmError::StackUnderflow);
    assert_eq!(run_err(vec![Push(0), Store]), VmError::StackUnderflow);
}

#[test]
fn loop_with_locals_sums_1_to_5() {
    let v = run(vec![
        Alloc(2),
        Push(5),
        StoreLocal(0),
        LoadLocal(0), // 3
        JmpIfFalse(14),
        LoadLocal(1),
        LoadLocal(0),
        Add,
        StoreLocal(1),
        LoadLocal(0),
        Push(1),
        Sub,
        StoreLocal(0),
        Jump(3),
        LoadLocal(1), // 14
        Print,
        Halt,
    ]);
    assert_eq!(v.output(), &[15]);
}

// ---- étape 7 : call / ret ----

/// add2(a, b) = a + b, placée à l'index 6.
fn with_add2(mut main: Vec<Instr>) -> Vec<Instr> {
    assert!(main.len() <= 6);
    main.resize(6, Halt);
    main.extend([LoadLocal(-2), LoadLocal(-1), Add, Ret(1)]);
    main
}

#[test]
fn call_and_return_a_value() {
    let v = run(with_add2(vec![Push(2), Push(3), Call { addr: 6, nargs: 2 }, Halt]));
    assert_eq!(v.stack(), vec![5]);
    assert_eq!(v.fp(), 0);
}

#[test]
fn arguments_are_in_push_order() {
    let code = vec![
        Push(10),
        Push(3),
        Call { addr: 4, nargs: 2 },
        Halt,
        LoadLocal(-2), // premier argument
        LoadLocal(-1), // dernier argument
        Sub,
        Ret(1),
    ];
    assert_eq!(run(code).stack(), vec![7]);
}

#[test]
fn call_preserves_caller_stack() {
    let v = run(with_add2(vec![Push(99), Push(2), Push(3), Call { addr: 6, nargs: 2 }, Halt]));
    assert_eq!(v.stack(), vec![99, 5]);
}

#[test]
fn call_pushes_frame_and_sets_fp() {
    let mut v = vm(vec![Push(1), Call { addr: 3, nargs: 1 }, Halt, Nop, Halt]);
    v.step().unwrap();
    v.step().unwrap();
    // [arg, ret_ip, old_fp, nargs]
    assert_eq!(v.stack(), vec![1, 2, 0, 1]);
    assert_eq!(v.fp(), 4);
    assert_eq!(v.ip(), 3);
}

#[test]
fn ret_with_several_values() {
    let code = vec![Push(1), Call { addr: 3, nargs: 1 }, Halt, Push(10), Push(20), Ret(2)];
    assert_eq!(run(code).stack(), vec![10, 20]);
}

#[test]
fn ret_with_no_value_cleans_everything() {
    let code = vec![Push(1), Call { addr: 3, nargs: 1 }, Halt, Alloc(5), Ret(0)];
    let v = run(code);
    assert_eq!(v.stack(), vec![]);
    assert_eq!(v.fp(), 0);
}

#[test]
fn ret_discards_callee_temporaries() {
    let code = vec![Push(7), Call { addr: 3, nargs: 0 }, Halt, Alloc(4), Push(42), Ret(1)];
    assert_eq!(run(code).stack(), vec![7, 42]);
}

#[test]
fn callee_locals_via_alloc() {
    let code = vec![
        Push(6),
        Call { addr: 3, nargs: 1 },
        Halt,
        Alloc(1),
        LoadLocal(-1),
        LoadLocal(-1),
        Mul,
        StoreLocal(0),
        LoadLocal(0),
        Ret(1),
    ];
    assert_eq!(run(code).stack(), vec![36]);
}

#[test]
fn callee_cannot_pop_into_its_frame() {
    let code = vec![Push(1), Call { addr: 3, nargs: 1 }, Halt, Pop];
    assert_eq!(run_err(code), VmError::StackUnderflow);
    let code = vec![Push(1), Call { addr: 3, nargs: 1 }, Halt, Free(1)];
    assert_eq!(run_err(code), VmError::StackUnderflow);
}

#[test]
fn argument_access_is_bounded_by_nargs() {
    let code = vec![Push(1), Push(2), Call { addr: 3, nargs: 1 }, LoadLocal(-2)];
    assert!(matches!(run_err(code), VmError::BadAddress(_)));
    let code = vec![Push(1), Call { addr: 2, nargs: 0 }, LoadLocal(-1)];
    assert!(matches!(run_err(code), VmError::BadAddress(_)));
}

#[test]
fn store_local_can_modify_an_argument() {
    let code = vec![
        Push(1),
        Call { addr: 3, nargs: 1 },
        Halt,
        Push(50),
        StoreLocal(-1),
        LoadLocal(-1),
        Ret(1),
    ];
    assert_eq!(run(code).stack(), vec![50]);
}

#[test]
fn ret_outside_call() {
    assert_eq!(run_err(vec![Ret(0)]), VmError::NoFrame);
}

#[test]
fn ret_with_too_many_values() {
    let code = vec![Call { addr: 1, nargs: 0 }, Ret(1)];
    assert_eq!(run_err(code), VmError::StackUnderflow);
}

#[test]
fn bad_call_target_and_args() {
    assert_eq!(run_err(vec![Call { addr: 5, nargs: 0 }]), VmError::BadJump(5));
    assert_eq!(run_err(vec![Push(1), Call { addr: 0, nargs: 2 }]), VmError::StackUnderflow);
}

#[test]
fn nested_calls_restore_frames() {
    // main -> f(1) -> g(2) ; f retourne g(2) + 1
    let code = vec![
        Push(1),
        Call { addr: 3, nargs: 1 }, // f
        Halt,
        Push(2), // f: 3
        Call { addr: 9, nargs: 1 },
        LoadLocal(-1),
        Add,
        Ret(1),
        Halt,
        LoadLocal(-1), // g: 9
        Push(10),
        Mul,
        Ret(1),
    ];
    assert_eq!(run(code).stack(), vec![21]);
}

#[test]
fn recursive_factorial() {
    let code = vec![
        Push(5),
        Call { addr: 4, nargs: 1 },
        Print,
        Halt,
        LoadLocal(-1), // 4
        Push(1),
        Lte,
        JmpIfFalse(10),
        Push(1),
        Ret(1),
        LoadLocal(-1), // 10
        LoadLocal(-1),
        Push(1),
        Sub,
        Call { addr: 4, nargs: 1 },
        Mul,
        Ret(1),
    ];
    let v = run(code);
    assert_eq!(v.output(), &[120]);
    assert_eq!(v.sp(), 0);
}

#[test]
fn infinite_recursion_overflows_the_stack() {
    assert_eq!(run_err(vec![Call { addr: 0, nargs: 0 }]), VmError::StackOverflow);
}

// ---- CallIndirect ----

#[test]
fn call_indirect_calls_the_popped_address() {
    // add2 est à l'index 6 ; l'adresse est empilée après les arguments
    let v = run(with_add2(vec![Push(2), Push(3), Push(6), CallIndirect { nargs: 2 }, Halt]));
    assert_eq!(v.stack(), vec![5]);
    assert_eq!(v.fp(), 0);
}

#[test]
fn call_indirect_with_bad_target() {
    assert_eq!(run_err(vec![Push(99), CallIndirect { nargs: 0 }]), VmError::BadJump(99));
}

#[test]
fn call_indirect_needs_address_and_arguments() {
    assert_eq!(run_err(vec![CallIndirect { nargs: 0 }]), VmError::StackUnderflow);
    assert_eq!(run_err(vec![Push(0), CallIndirect { nargs: 1 }]), VmError::StackUnderflow);
}

#[test]
fn trap_stops_with_its_code() {
    assert_eq!(run_err(vec![Push(1), Trap(42), Halt]), VmError::Trap(42));
    assert_eq!(VmError::Trap(42).to_string(), "trap 42");
}

fn failing_vm() -> Vm {
    use crate::asm::Asm;
    let code = Asm::new()
        .call("a", 0)
        .halt()
        .label("a")
        .push(7)
        .call("b", 1)
        .ret(1)
        .label("b")
        .trap(5)
        .build()
        .unwrap();
    let mut vm = Vm::with_memory(code, 64).unwrap();
    assert_eq!(vm.run(), Err(VmError::Trap(5)));
    vm
}

#[test]
fn backtrace_lists_the_last_instruction_of_each_frame() {
    // 0: call a | 1: halt | 2: push 7 | 3: call b | 4: ret | 5: trap
    assert_eq!(failing_vm().backtrace(), vec![5, 3, 0]);
}

#[test]
fn backtrace_of_a_fresh_or_finished_vm() {
    assert_eq!(Vm::with_memory(vec![Halt], 8).unwrap().backtrace(), Vec::<u64>::new());
    let v = run(vec![Halt]);
    assert_eq!(v.backtrace(), vec![0]);
}

#[test]
fn top_returns_the_last_cells() {
    let v = run(vec![Push(1), Push(2), Push(3), Halt]);
    assert_eq!(v.top(2), vec![2, 3]);
    assert_eq!(v.top(10), vec![1, 2, 3]);
    assert_eq!(v.top(0), Vec::<u64>::new());
    assert_eq!(v.code().len(), 4);
}

// ---- interruptions ----

/// Enregistre `handler` pour le vecteur `n` (3 instructions).
fn set_handler(n: u64, handler: u64) -> Vec<Instr> {
    vec![Push(n), Push(handler), SetHandler]
}

/// Handler qui imprime son numéro de vecteur.
const PRINT_VECTOR: [Instr; 3] = [LoadLocal(-1), Print, Ret(0)];

#[test]
fn interrupts_are_masked_at_startup() {
    // 0-2 handler | 3 push 3 | 4 raise | 5 nop | 6 halt | 7 handler
    let mut code = set_handler(3, 7);
    code.extend([Push(3), Raise, Nop, Halt]);
    code.extend(PRINT_VECTOR);
    let v = run(code);
    assert_eq!(v.output(), &[] as &[i64]);
    assert_eq!(v.pending_interrupts(), 1 << 3);
    assert!(!v.interrupts_enabled());
}

#[test]
fn irq_wanted_tells_whether_a_handled_interrupt_is_pending() {
    // rien en attente : 0 ; vecteur en attente sans handler : 0 ; avec handler : 1, sans livraison
    // (IF fermé), puis 0 après sa livraison par Sti
    // 0 irq_wanted | 1 push 3 | 2 raise | 3 irq_wanted | 4-6 handler | 7 irq_wanted | 8 sti
    // 9 cli | 10 irq_wanted | 11 halt | 12 handler
    let mut code = vec![IrqWanted, Push(3), Raise, IrqWanted];
    code.extend(set_handler(3, 12));
    code.extend([IrqWanted, Sti, Cli, IrqWanted, Halt]);
    code.extend(PRINT_VECTOR);
    let v = run(code);
    assert_eq!(v.stack(), vec![0, 0, 1, 0]);
    assert_eq!(v.output(), &[3]);
    assert_eq!(v.pending_interrupts(), 0);
}

#[test]
fn sti_delivers_a_pending_interrupt_before_the_next_instruction() {
    // 0-2 | 3 push 3 | 4 raise | 5 push 42 | 6 sti | 7 push 1 | 8 halt | 9 handler
    let mut code = set_handler(3, 9);
    code.extend([Push(3), Raise, Push(42), Sti, Push(1), Halt]);
    code.extend(PRINT_VECTOR);
    let v = run(code);
    assert_eq!(v.output(), &[3]);
    assert_eq!(v.stack(), vec![42, 1]);
    assert_eq!(v.pending_interrupts(), 0);
    assert!(v.interrupts_enabled());
    assert_eq!(v.fp(), 0);
}

#[test]
fn delivery_and_return_restore_the_exact_state() {
    // fonction appelée (fp != 0) interrompue au milieu de son calcul
    // 0-2 | 3 push 10 | 4 call 7 | 5 print | 6 halt | 7 sti | 8 load_local -1 | 9 push 5 | 10 add | 11 ret 1 | 12 handler
    let mut code = set_handler(2, 12);
    code.extend([Push(10), Call { addr: 7, nargs: 1 }, Print, Halt]);
    code.extend([Sti, LoadLocal(-1), Push(5), Add, Ret(1)]);
    code.extend([Push(77), Push(88), Ret(2)]);
    let mut v = vm(code);
    for _ in 0..6 {
        v.step().unwrap(); // jusqu'à `sti` compris
    }
    let (sp, fp, ip, stack) = (v.sp(), v.fp(), v.ip(), v.stack());
    v.raise(2).unwrap();
    v.step().unwrap(); // livraison + première instruction du handler
    assert!(!v.interrupts_enabled());
    assert_eq!(v.fp(), sp + 4);
    v.step().unwrap();
    v.step().unwrap(); // ret 2 : valeurs jetées
    assert_eq!((v.sp(), v.fp(), v.ip(), v.stack()), (sp, fp, ip, stack));
    assert!(v.interrupts_enabled());
    v.run().unwrap();
    assert_eq!(v.output(), &[15]);
}

#[test]
fn a_lisp_style_handler_returning_a_value_does_not_disturb_the_stack() {
    // 0-2 | 3 push 9 | 4 raise | 5 sti | 6 halt | 7 handler : ret 1
    let mut code = set_handler(9, 7);
    code.extend([Push(9), Raise, Sti, Halt]);
    code.extend([LoadLocal(-1), Ret(1)]);
    let v = run(code);
    assert_eq!(v.stack(), vec![]);
}

#[test]
fn no_nesting_while_a_handler_runs() {
    // le handler 3 lève 4 : livré seulement après son retour
    // 0-2 | 3-5 | 6 push 3 | 7 raise | 8 sti | 9 halt | 10 h3 | 15 h4
    let mut code = set_handler(3, 10);
    code.extend(set_handler(4, 15));
    code.extend([Push(3), Raise, Sti, Halt]);
    code.extend([Push(4), Raise, Push(30), Print, Ret(0)]);
    code.extend([Push(40), Print, Ret(0)]);
    let v = run(code);
    assert_eq!(v.output(), &[30, 40]);
    assert!(v.interrupts_enabled());
}

#[test]
fn a_handler_may_reenable_interrupts_explicitly() {
    // h3 fait `sti` : 4 est livré à l'intérieur ; chaque retour rétablit IF
    // 0-2 | 3-5 | 6 push 3 | 7 raise | 8 sti | 9 halt | 10 h3 | 17 h4
    let mut code = set_handler(3, 10);
    code.extend(set_handler(4, 17));
    code.extend([Push(3), Raise, Sti, Halt]);
    code.extend([Sti, Push(4), Raise, Nop, Push(30), Print, Ret(0)]);
    code.extend([Push(40), Print, Ret(0)]);
    let v = run(code);
    assert_eq!(v.output(), &[40, 30]);
    assert!(v.interrupts_enabled());
}

#[test]
fn lowest_vector_is_delivered_first() {
    // 0-2 | 3-5 | 6 push 5 | 7 raise | 8 push 2 | 9 raise | 10 sti | 11 push 1 | 12 print | 13 halt | 14 handler
    let mut code = set_handler(2, 14);
    code.extend(set_handler(5, 14));
    code.extend([Push(5), Raise, Push(2), Raise, Sti, Push(1), Print, Halt]);
    code.extend(PRINT_VECTOR);
    assert_eq!(run(code).output(), &[2, 5, 1]);
}

#[test]
fn an_interrupt_without_handler_stays_pending() {
    // 0 push 6 | 1 raise | 2 sti | 3-5 handler | 6 nop | 7 halt | 8 handler
    let mut code = vec![Push(6), Raise, Sti];
    code.extend(set_handler(6, 8));
    code.extend([Nop, Halt]);
    code.extend(PRINT_VECTOR);
    let mut v = vm(code);
    for _ in 0..3 {
        v.step().unwrap();
    }
    assert_eq!(v.pending_interrupts(), 1 << 6);
    v.run().unwrap();
    assert_eq!(v.output(), &[6]);
}

#[test]
fn removing_a_handler_keeps_the_interrupt_pending() {
    // 0-2 | 3 push 1 | 4 push -1 | 5 set_handler | 6 push 1 | 7 raise | 8 sti | 9 halt | 10 handler
    let mut code = set_handler(1, 10);
    code.extend([Push(1), Push(NO_HANDLER), SetHandler, Push(1), Raise, Sti, Halt]);
    code.extend(PRINT_VECTOR);
    let v = run(code);
    assert_eq!(v.output(), &[] as &[i64]);
    assert_eq!(v.pending_interrupts(), 1 << 1);
}

#[test]
fn cli_masks_again() {
    // 0-2 | 3 sti | 4 cli | 5 push 0 | 6 raise | 7 halt | 8 handler
    let mut code = set_handler(0, 8);
    code.extend([Sti, Cli, Push(0), Raise, Halt]);
    code.extend(PRINT_VECTOR);
    let v = run(code);
    assert_eq!(v.output(), &[] as &[i64]);
    assert_eq!(v.pending_interrupts(), 1);
}

#[test]
fn an_external_interrupt_breaks_an_infinite_loop() {
    // 0-2 | 3 sti | 4 jump 4 | 5 handler : push 99, print, halt
    let mut code = set_handler(7, 5);
    code.extend([Sti, Jump(4), Push(99), Print, Halt]);
    let mut v = vm(code);
    for _ in 0..100 {
        v.step().unwrap();
    }
    v.raise(7).unwrap();
    v.run().unwrap();
    assert_eq!(v.output(), &[99]);
}

#[test]
fn interrupt_errors() {
    let last = VECTORS - 1;
    assert_eq!(run_err(vec![Push(VECTORS), Push(0), SetHandler]), VmError::BadVector(VECTORS));
    assert_eq!(run_err(vec![Push(VECTORS), Raise]), VmError::BadVector(VECTORS));
    assert_eq!(run_err(vec![Push(last), Push(3), SetHandler]), VmError::BadJump(3));
    assert_eq!(run_err(vec![Push(0), SetHandler]), VmError::StackUnderflow);
    assert_eq!(run_err(vec![Raise]), VmError::StackUnderflow);
    assert_eq!(vm(vec![Halt]).raise(VECTORS), Err(VmError::BadVector(VECTORS)));
    // le dernier vecteur est utilisable
    let mut code = set_handler(last, 5);
    code.extend([Sti, Halt]);
    code.extend(PRINT_VECTOR);
    let mut v = vm(code);
    v.raise(last).unwrap();
    v.run().unwrap();
    assert_eq!(v.output(), &[last as i64]);
}

#[test]
fn delivery_overflowing_the_stack_is_an_error() {
    // 0-2 | 3 alloc (remplit la pile) | 4 sti | 5 halt | 6 handler
    let mut code = set_handler(0, 6);
    code.extend([Alloc(MEM as u64 - 1), Sti, Halt]);
    code.extend(PRINT_VECTOR);
    let mut v = vm(code);
    v.raise(0).unwrap();
    assert_eq!(v.run(), Err(VmError::StackOverflow));
}

#[test]
fn readkey_returns_key_signal_while_a_deliverable_interrupt_is_pending() {
    // 0-2 | 3 push 4 | 4 raise | 5 readkey | 6 sti | 7 readkey | 8 halt | 9 handler
    let mut code = set_handler(4, 9);
    code.extend([Push(4), Raise, ReadKey, Sti, ReadKey, Halt]);
    code.extend(PRINT_VECTOR);
    let mut v = vm(code);
    v.feed_keys([u64::from(b'a')]);
    v.run().unwrap();
    assert_eq!(v.stack(), vec![term::KEY_SIGNAL, u64::from(b'a')]);
    assert_eq!(v.output(), &[4]);
}

#[test]
fn readkey_ignores_interrupts_without_handler() {
    let mut v = vm(vec![Push(4), Raise, ReadKey, Halt]);
    v.feed_keys([u64::from(b'a')]);
    v.run().unwrap();
    assert_eq!(v.stack(), vec![u64::from(b'a')]);
}

#[test]
fn the_irq_key_raises_sigint_when_interrupts_are_open() {
    let ctrl_c = u64::from(b'c') | term::CTRL;
    // 0-2 | 3 push key | 4 set_irq_key | 5 push 1000 | 6 sti | 7 cli | 8 push 1 | 9 sub | 10 dup
    // 11 jmp_if_true 6 | 12 pop | 13 readkey | 14 readkey | 15 halt | 16 handler
    let mut code = set_handler(signal::SIGINT, 16);
    code.extend([Push(ctrl_c), SetIrqKey, Push(1000), Sti, Cli, Push(1), Sub, Dup, JmpIfTrue(6)]);
    code.extend([Pop, ReadKey, ReadKey, Halt]);
    code.extend(PRINT_VECTOR);
    let mut v = vm(code);
    v.feed_keys([u64::from(b'a'), ctrl_c, u64::from(b'b')]);
    v.run().unwrap();
    assert_eq!(v.output(), &[signal::SIGINT as i64]);
    assert_eq!(v.stack(), vec![u64::from(b'a'), u64::from(b'b')]);
}

#[test]
fn without_irq_key_ctrl_c_stays_an_ordinary_key() {
    let ctrl_c = u64::from(b'c') | term::CTRL;
    // 0-2 | 3 push 1000 | 4 sti | 5 cli | 6 push 1 | 7 sub | 8 dup | 9 jmp_if_true 4 | 10 pop | 11 readkey | 12 halt
    let mut code = set_handler(signal::SIGINT, 13);
    code.extend([Push(1000), Sti, Cli, Push(1), Sub, Dup, JmpIfTrue(4), Pop, ReadKey, Halt]);
    code.extend(PRINT_VECTOR);
    let mut v = vm(code);
    v.feed_keys([ctrl_c]);
    v.run().unwrap();
    assert_eq!(v.output(), &[] as &[i64]);
    assert_eq!(v.stack(), vec![ctrl_c]);
}

// ---- tranches de temps, horloge, attente ----

#[test]
fn set_quantum_raises_tick_every_n_instructions() {
    // 0-2 handler TICK | 3 push 10 | 4 set_quantum | 5 sti | 6 nop | 7 jump 6 | 8 handler
    let mut code = set_handler(TICK, 8);
    code.extend([Push(10), SetQuantum, Sti, Nop, Jump(6), Push(1), Print, Ret(0)]);
    let mut v = vm(code);
    for _ in 0..1005 {
        v.step().unwrap();
    }
    // une tranche toutes les 10 instructions, handler compris
    assert!((99..=101).contains(&v.output().len()), "{}", v.output().len());
}

#[test]
fn quantum_zero_disables_ticks_and_ticks_are_counted_even_with_if_closed() {
    // sans handler ni IF : le tick reste simplement en attente
    let mut v = vm(vec![Push(3), SetQuantum, Nop, Nop, Nop, Nop, Halt]);
    v.run().unwrap();
    assert_eq!(v.pending_interrupts(), 1 << TICK);
    let mut v = vm(vec![Push(3), SetQuantum, Push(0), SetQuantum, Nop, Nop, Nop, Nop, Halt]);
    v.run().unwrap();
    assert_eq!(v.pending_interrupts(), 0);
}

#[test]
fn the_tick_count_is_deterministic() {
    let run_ticks = || {
        let mut code = set_handler(TICK, 9);
        // 3 push 7 | 4 set_quantum | 5 sti | 6 push 1 | 7 pop | 8 jump 6 | 9 handler
        code.extend([Push(7), SetQuantum, Sti, Push(1), Pop, Jump(6), LoadLocal(-1), Print, Ret(0)]);
        let mut v = vm(code);
        for _ in 0..10_000 {
            v.step().unwrap();
        }
        v.output().len()
    };
    assert_eq!(run_ticks(), run_ticks());
}

/// Instruction indexes at which the `TICK` handler ran, over `steps` steps with a slice of 100
/// instructions and the rhythm seed `seed`.
fn tick_instants(seed: u64, steps: usize) -> Vec<usize> {
    let mut code = set_handler(TICK, 8);
    code.extend([Push(100), SetQuantum, Sti, Nop, Jump(6), Push(1), Print, Ret(0)]);
    let mut v = vm(code);
    v.set_rhythm(seed);
    let mut at = Vec::new();
    for i in 0..steps {
        let n = v.output().len();
        v.step().unwrap();
        if v.output().len() > n {
            at.push(i);
        }
    }
    at
}

#[test]
fn the_rhythm_seed_moves_the_ticks_deterministically_and_zero_keeps_regular_slices() {
    let regular = tick_instants(0, 5000);
    let gaps = |t: &[usize]| t.windows(2).map(|w| w[1] - w[0]).collect::<Vec<_>>();
    // without a seed every slice is 100 instructions, the handler's included
    assert!(gaps(&regular).iter().all(|&g| g == 100), "{:?}", gaps(&regular));
    let a = tick_instants(7, 5000);
    assert_eq!(a, tick_instants(7, 5000), "same seed, same ticks");
    assert_ne!(a, tick_instants(8, 5000), "another seed, other ticks");
    assert_ne!(a, regular);
    // each slice stays within half and one and a half of the quantum
    assert!(gaps(&a).iter().all(|&g| (50..=150).contains(&g)), "{:?}", gaps(&a));
}

#[test]
fn clock_is_monotonic() {
    let v = run(vec![Clock, Clock, Halt]);
    let s = v.stack();
    assert!(s[1] >= s[0]);
}

#[test]
fn virtual_clock_only_advances_while_idle() {
    let mut v = vm(vec![Clock, Push(2500), Idle, Clock, Push(NO_HANDLER), Idle, Halt]);
    v.set_virtual_clock();
    v.run().unwrap();
    // 0 au départ, délai écoulé, l'horloge a sauté de 2500 µs, puis rien ne peut arriver
    assert_eq!(v.stack(), vec![0, 0, 2500, 3]);
}

#[test]
fn idle_reports_input_and_deliverable_interrupts() {
    let mut v = vm(vec![Push(NO_HANDLER), Idle, ReadKey, Halt]);
    v.feed_keys([65]);
    v.run().unwrap();
    assert_eq!(v.stack(), vec![1, 65]);
    // 0-2 handler 5 | 3 push 5 | 4 raise | 5 push -1 | 6 idle | 7 halt | 8 handler
    let mut code = set_handler(5, 8);
    code.extend([Push(5), Raise, Push(NO_HANDLER), Idle, Halt]);
    code.extend(PRINT_VECTOR);
    assert_eq!(run(code).stack(), vec![2]);
}

#[test]
fn real_idle_waits_for_the_delay() {
    let v = run(vec![Clock, Push(3000), Idle, Clock, Halt]);
    let s = v.stack();
    assert_eq!(s[1], 0);
    assert!(s[2] - s[0] >= 3000, "{s:?}");
}

#[test]
fn the_virtual_clock_advances_with_executed_instructions() {
    // 0 clock | 1..=1000 nop | 1001 clock | 1002 halt
    let mut code = vec![Clock];
    code.extend(core::iter::repeat_n(Nop, 1000));
    code.extend([Clock, Halt]);
    let mut v = vm(code);
    v.set_virtual_clock();
    v.run().unwrap();
    assert_eq!(v.stack(), vec![0, 1001 / VIRTUAL_IPS]);
    assert_eq!(v.instructions(), 1003);
}

#[test]
fn scheduled_keys_arrive_at_their_time() {
    // 0 input_ready | 1 push -1 | 2 idle | 3 clock | 4 readkey | 5 input_ready | 6 halt
    let mut v = vm(vec![InputReady, Push(NO_HANDLER), Idle, Clock, ReadKey, InputReady, Halt]);
    v.set_virtual_clock();
    v.feed_keys_at(5000, [65]);
    v.run().unwrap();
    // pas encore là ; idle saute jusqu'à son arrivée (raison 1) ; puis fin de l'entrée
    assert_eq!(v.stack(), vec![0, 1, 5000, 65, 1]);
}

#[test]
fn readkey_waits_for_a_scheduled_key_and_idle_quiet_ignores_input() {
    let mut v = vm(vec![ReadKey, Clock, Halt]);
    v.set_virtual_clock();
    v.feed_keys_at(7000, [66]);
    v.run().unwrap();
    assert_eq!(v.stack(), vec![66, 7000]);
    // idle_quiet ne se réveille pas pour une touche disponible : délai écoulé
    let mut v = vm(vec![Push(2000), IdleQuiet, Push(NO_HANDLER), IdleQuiet, Halt]);
    v.set_virtual_clock();
    v.feed_keys([67]);
    v.run().unwrap();
    assert_eq!(v.stack(), vec![0, 3]);
}

#[test]
fn idle_quiet_watches_the_armed_irq_key() {
    // un processus attend un programme muet (tail -f) : seule la touche d'interruption armée
    // réveille l'attente (raison 2) ; la touche ordinaire arrivée avant reste en file
    let ctrl_c = u64::from(b'c') | term::CTRL;
    // 0-2 handler 11 | 3 push key | 4 set_irq_key | 5 push -1 | 6 idle_quiet | 7 clock | 8 sti
    // 9 readkey | 10 halt | 11 handler
    let mut code = set_handler(signal::SIGINT, 11);
    code.extend([Push(ctrl_c), SetIrqKey, Push(NO_HANDLER), IdleQuiet, Clock, Sti, ReadKey, Halt]);
    code.extend(PRINT_VECTOR);
    let mut v = vm(code);
    v.set_virtual_clock();
    v.feed_keys_at(3000, [65]);
    v.feed_keys_at(5000, [ctrl_c]);
    v.run().unwrap();
    assert_eq!(v.output(), &[signal::SIGINT as i64]);
    assert_eq!(v.stack(), vec![2, 5000, 65]);
}

#[cfg(feature = "native")]
#[test]
fn job_events_wake_an_idle_vm() {
    #[cfg(feature = "native")]
    use crate::fs::{JOBS_VECTOR, RealFs};
    // handler JOBS : imprime le vecteur ; idle sans délai : réveillé par la sortie du programme
    // 0 push JOBS | 1 push 3 | 2 set_handler | 3 push -1 | 4 idle | 5 halt | 6 handler
    let code = vec![
        Push(JOBS_VECTOR),
        Push(6),
        SetHandler,
        Push(NO_HANDLER),
        Idle,
        Halt,
        LoadLocal(-1),
        Print,
        Ret(0),
    ];
    let mut v = vm(code);
    v.set_fs(Box::new(RealFs::default()));
    let job =
        v.fs.as_mut()
            .unwrap()
            .call(crate::fs::JOB_START, b"sh\0-c\0sleep 0.05; echo x\0", b"")
            .0;
    assert!(job > 0);
    v.run().unwrap();
    assert_eq!(v.stack(), vec![2]);
    // sans job vivant ni signal : rien ne peut arriver
    let mut v = vm(vec![Push(NO_HANDLER), Idle, Halt]);
    v.set_fs(Box::new(RealFs::default()));
    v.run().unwrap();
    assert_eq!(v.stack(), vec![3]);
}

// ---- instructions de mémoire par blocs ----

/// 4 cellules (32 octets) initialisées avec `words`, puis `code` ; renvoie la pile finale.
fn with_block(words: [u64; 4], code: Vec<Instr>) -> Result<Vec<u64>, VmError> {
    let mut all = vec![Alloc(4)];
    for (i, w) in words.iter().enumerate() {
        all.extend([Push(8 * i as u64), Push(*w), Store]);
    }
    all.extend(code);
    all.push(Halt);
    let mut v = vm(all);
    v.run()?;
    Ok(v.stack())
}

fn bytes_word(b: &[u8]) -> u64 {
    let mut buf = [0u8; 8];
    buf[..b.len()].copy_from_slice(b);
    u64::from_le_bytes(buf)
}

#[test]
fn mem_copy_copies_bytes_and_handles_overlap() {
    let w = [bytes_word(b"abcdefgh"), bytes_word(b"ijklmnop"), 0, 0];
    let s = with_block(w, vec![Push(16), Push(1), Push(5), MemCopy]).unwrap();
    assert_eq!(s[2], bytes_word(b"bcdef"));
    // chevauchement vers l'avant et vers l'arrière
    let s = with_block(w, vec![Push(2), Push(0), Push(10), MemCopy]).unwrap();
    assert_eq!(&s[0].to_le_bytes(), b"ababcdef");
    assert_eq!(&s[1].to_le_bytes()[..4], b"ghij");
    let s = with_block(w, vec![Push(0), Push(3), Push(6), MemCopy]).unwrap();
    assert_eq!(&s[0].to_le_bytes(), b"defghigh");
    // n = 0 : rien, même à la limite
    assert_eq!(with_block(w, vec![Push(32), Push(32), Push(0), MemCopy]).unwrap()[..2], w[..2]);
    assert_eq!(
        with_block(w, vec![Push(0), Push(30), Push(3), MemCopy]),
        Err(VmError::BadAddress(30))
    );
    assert_eq!(
        with_block(w, vec![Push(30), Push(0), Push(3), MemCopy]),
        Err(VmError::BadAddress(30))
    );
    assert_eq!(
        with_block(w, vec![Push(0), Push(0), Push(u64::MAX), MemCopy]),
        Err(VmError::BadAddress(0))
    );
    assert_eq!(run_err(vec![Push(0), Push(0), MemCopy]), VmError::StackUnderflow);
}

#[test]
fn mem_fill_writes_words() {
    let s = with_block([1, 2, 3, 4], vec![Push(8), Push(2), Push(u64::MAX), MemFill]).unwrap();
    assert_eq!(s, vec![1, u64::MAX, u64::MAX, 4]);
    // non aligné
    let s = with_block([0; 4], vec![Push(4), Push(1), Push(u64::MAX), MemFill]).unwrap();
    assert_eq!(s, vec![0xFFFF_FFFF << 32, 0xFFFF_FFFF, 0, 0]);
    assert_eq!(with_block([0; 4], vec![Push(32), Push(0), Push(7), MemFill]).unwrap(), vec![0; 4]);
    assert_eq!(
        with_block([0; 4], vec![Push(8), Push(4), Push(7), MemFill]),
        Err(VmError::BadAddress(8))
    );
    assert_eq!(
        with_block([0; 4], vec![Push(0), Push(u64::MAX), Push(7), MemFill]),
        Err(VmError::BadAddress(0))
    );
}

#[test]
fn mem_cmp_returns_byte_difference() {
    let w = [bytes_word(b"abcdefgh"), bytes_word(b"abcxefgh"), bytes_word(b"ab\xffd"), 0];
    let cmp = |a: u64, b: u64, n: u64| with_block(w, vec![Push(a), Push(b), Push(n), MemCmp]).map(|s| s[4] as i64);
    assert_eq!(cmp(0, 8, 3), Ok(0));
    assert_eq!(cmp(0, 8, 8), Ok(b'd' as i64 - b'x' as i64));
    assert_eq!(cmp(8, 0, 8), Ok(b'x' as i64 - b'd' as i64));
    // octets non signés
    assert_eq!(cmp(16, 0, 3), Ok(0xFF - b'c' as i64));
    assert_eq!(cmp(0, 0, 32), Ok(0));
    assert_eq!(cmp(32, 32, 0), Ok(0));
    assert_eq!(cmp(0, 25, 8), Err(VmError::BadAddress(25)));
}

#[test]
fn str_len_stops_at_zero_below_sp() {
    let w = [bytes_word(b"hello"), u64::MAX, u64::MAX, u64::MAX];
    let len = |a: u64| with_block(w, vec![Push(a), StrLen]).map(|s| s[4]);
    assert_eq!(len(0), Ok(5));
    assert_eq!(len(3), Ok(2));
    assert_eq!(len(5), Ok(0));
    // pas de zéro avant sp
    assert_eq!(len(8), Err(VmError::BadAddress(8)));
    assert_eq!(len(32), Err(VmError::BadAddress(32)));
    assert_eq!(len(u64::MAX), Err(VmError::BadAddress(u64::MAX)));
}

#[test]
fn mem_find_finds_first_occurrence() {
    let w = [bytes_word(b"abcabcab"), bytes_word(b"cab"), bytes_word(b"zz"), 0];
    let find = |a: u64, n: u64, b: u64, m: u64| with_block(w, vec![Push(a), Push(n), Push(b), Push(m), MemFind]).map(|s| s[4] as i64);
    assert_eq!(find(0, 8, 8, 3), Ok(2));
    assert_eq!(find(3, 5, 8, 3), Ok(2));
    assert_eq!(find(0, 4, 8, 3), Ok(-1));
    assert_eq!(find(0, 8, 16, 2), Ok(-1));
    assert_eq!(find(0, 8, 0, 8), Ok(0));
    assert_eq!(find(0, 2, 0, 3), Ok(-1));
    assert_eq!(find(0, 0, 8, 0), Ok(0));
    assert_eq!(find(0, 33, 8, 1), Err(VmError::BadAddress(0)));
    assert_eq!(find(0, 8, 30, 3), Err(VmError::BadAddress(30)));
}

#[test]
fn mem_find_bills_the_bytes_scanned() {
    // 4096 zero bytes with a 1 at byte 640, the needle (a 1) at byte 4096
    let billed = |n: u64, needle: u64| {
        let mut v = Vm::with_memory(
            vec![
                Alloc(520),
                Push(640),
                Push(1),
                Store,
                Push(4096),
                Push(needle),
                Store,
                Push(0),
                Push(n),
                Push(4096),
                Push(1),
                MemFind,
                Halt,
            ],
            1024,
        )
        .unwrap();
        v.run().unwrap();
        (v.stack()[520] as i64, v.billed())
    };
    // found: billed up to the match, not the whole range given
    assert_eq!(billed(4096, 1), (640, 641 / BULK_BYTES_PER_INSTR));
    // not found: the whole range
    assert_eq!(billed(4096, 2), (-1, 4096 / BULK_BYTES_PER_INSTR));
}

#[test]
fn mem_hash_is_djb2_on_32_bits() {
    let w = [bytes_word(b"abcdefgh"), u64::MAX, u64::MAX, u64::MAX];
    let djb2 = |b: &[u8]| b.iter().fold(5381u64, |h, &c| (h * 33 + c as u64) & 0xFFFF_FFFF);
    let hash = |a: u64, n: u64| with_block(w, vec![Push(a), Push(n), MemHash]).map(|s| s[4]);
    assert_eq!(hash(0, 0), Ok(5381));
    assert_eq!(hash(0, 3), Ok(djb2(b"abc")));
    assert_eq!(hash(0, 32), Ok(djb2(&[b"abcdefgh".as_slice(), &[0xFF; 24]].concat())));
    assert_eq!(hash(1, 32), Err(VmError::BadAddress(1)));
}

// ---- opérations atomiques ----

/// Comme `with_block`, en ne gardant que les valeurs empilées par `code` et les 4 mots.
fn atomic(words: [u64; 4], code: Vec<Instr>) -> Result<(Vec<u64>, Vec<u64>), VmError> {
    let s = with_block(words, code)?;
    Ok((s[..4].to_vec(), s[4..].to_vec()))
}

#[test]
fn cas_writes_only_when_the_word_matches() {
    let w = [5, 7, 0, 0];
    assert_eq!(atomic(w, vec![Push(0), Push(5), Push(9), Cas]), Ok((vec![9, 7, 0, 0], vec![5])));
    // raté : mot inchangé, ancienne valeur rendue
    assert_eq!(atomic(w, vec![Push(8), Push(5), Push(9), Cas]), Ok((vec![5, 7, 0, 0], vec![7])));
    // bornes et valeurs négatives (comparaison bit à bit)
    let w = [i64::MIN as u64, i64::MAX as u64, u64::MAX, 0];
    let (m, s) = atomic(w, vec![Push(16), Push(u64::MAX), Push(i64::MIN as u64), Cas]).unwrap();
    assert_eq!((m[2], s), (i64::MIN as u64, vec![u64::MAX]));
    let (m, _) = atomic(w, vec![Push(0), Push(i64::MIN as u64), Push(i64::MAX as u64), Cas]).unwrap();
    assert_eq!(m[0], i64::MAX as u64);
}

#[test]
fn xchg_and_fetch_ops_return_the_old_word() {
    let w = [0b1100, 10, 0, 0];
    assert_eq!(atomic(w, vec![Push(0), Push(3), Xchg]), Ok((vec![3, 10, 0, 0], vec![0b1100])));
    assert_eq!(
        atomic(w, vec![Push(8), Push(-4i64 as u64), FetchAdd]),
        Ok((vec![0b1100, 6, 0, 0], vec![10]))
    );
    assert_eq!(
        atomic(w, vec![Push(0), Push(0b1010), FetchAnd]),
        Ok((vec![0b1000, 10, 0, 0], vec![0b1100]))
    );
    assert_eq!(
        atomic(w, vec![Push(0), Push(0b1010), FetchOr]),
        Ok((vec![0b1110, 10, 0, 0], vec![0b1100]))
    );
    assert_eq!(
        atomic(w, vec![Push(0), Push(0b1010), FetchXor]),
        Ok((vec![0b0110, 10, 0, 0], vec![0b1100]))
    );
    // plusieurs opérations à la suite
    let code = vec![
        Push(8),
        Push(1),
        FetchAdd,
        Pop,
        Push(8),
        Push(1),
        FetchAdd,
        Pop,
        Push(8),
        Push(12),
        Push(0),
        Cas,
    ];
    assert_eq!(atomic(w, code), Ok((vec![0b1100, 0, 0, 0], vec![12])));
}

#[test]
fn fetch_add_overflow_leaves_the_word_unchanged() {
    let w = [i64::MAX as u64, i64::MIN as u64, 0, 0];
    assert_eq!(atomic(w, vec![Push(0), Push(1), FetchAdd]), Err(VmError::Overflow));
    assert_eq!(atomic(w, vec![Push(8), Push(u64::MAX), FetchAdd]), Err(VmError::Overflow));
    assert_eq!(
        atomic(w, vec![Push(0), Push(i64::MIN as u64), FetchAdd]),
        Ok((vec![u64::MAX, i64::MIN as u64, 0, 0], vec![i64::MAX as u64]))
    );
    // le mot n'est pas écrit avant l'erreur
    let mut v = vm(vec![
        Alloc(1),
        Push(0),
        Push(i64::MAX as u64),
        Store,
        Push(0),
        Push(1),
        FetchAdd,
        Halt,
    ]);
    assert_eq!(v.run(), Err(VmError::Overflow));
    assert_eq!(v.stack()[0], i64::MAX as u64);
}

#[test]
fn atomic_errors() {
    let w = [0; 4];
    for op in [Xchg, FetchAdd, FetchAnd, FetchOr, FetchXor] {
        assert_eq!(atomic(w, vec![Push(4), Push(1), op]), Err(VmError::Misaligned(4)), "{op}");
        assert_eq!(atomic(w, vec![Push(32), Push(1), op]), Err(VmError::BadAddress(32)), "{op}");
        assert_eq!(
            atomic(w, vec![Push(u64::MAX - 7), Push(1), op]),
            Err(VmError::BadAddress(u64::MAX - 7)),
            "{op}"
        );
        assert_eq!(run_err(vec![Push(0), op]), VmError::StackUnderflow, "{op}");
    }
    assert_eq!(atomic(w, vec![Push(1), Push(0), Push(1), Cas]), Err(VmError::Misaligned(1)));
    // le mot doit tenir sous sp : la cellule 4 (adresse 32) est celle des opérandes dépilés
    assert_eq!(atomic(w, vec![Push(32), Push(0), Push(1), Cas]), Err(VmError::BadAddress(32)));
    assert_eq!(run_err(vec![Push(0), Push(0), Cas]), VmError::StackUnderflow);
    assert_eq!(VmError::Misaligned(3).to_string(), "misaligned atomic access at 3");
}

/// Boucle principale qui incrémente le mot 0 `n` fois pendant qu'un handler TICK (toutes les
/// `quantum` instructions) l'incrémente aussi ; rend (mot 0, nombre de ticks). `atomic` : par
/// `FetchAdd`, sinon `Load` + `Add` + `Store` (le handler peut tomber entre la lecture et l'écriture).
fn race(n: i64, quantum: i64, atomic: bool) -> (u64, u64) {
    let mut a = crate::asm::Asm::new()
        .alloc(3)
        .push(TICK as i64)
        .push_label("tick")
        .set_handler()
        .push(quantum)
        .set_quantum()
        .sti()
        .label("loop");
    a = if atomic {
        a.push(0).push(1).fetch_add().pop()
    } else {
        a.push(0).push(0).load().push(1).add().store()
    };
    let code = a
        // compteur de boucle : mot 1
        .push(8)
        .push(1)
        .fetch_add()
        .push(n - 1)
        .lt()
        .jmp_if_true("loop")
        .cli()
        .halt()
        .label("tick")
        .push(0)
        .push(1)
        .fetch_add()
        .pop()
        .push(16)
        .push(1)
        .fetch_add()
        .pop()
        .ret(0)
        .build()
        .unwrap();
    let mut v = vm(code);
    v.run().unwrap();
    let s = v.stack();
    (s[0], s[2])
}

#[test]
fn fetch_add_is_not_split_by_interrupts() {
    let (total, ticks) = race(2000, 23, true);
    assert!(ticks > 100, "{ticks}");
    assert_eq!(total, 2000 + ticks);
    // le même calcul sans opération atomique perd des incréments
    let (total, ticks) = race(2000, 23, false);
    assert!(ticks > 100 && total < 2000 + ticks, "{total} {ticks}");
}

#[test]
fn atomic_ops_disassemble_and_assemble() {
    let code = crate::asm::Asm::new()
        .cas()
        .xchg()
        .fetch_add()
        .fetch_and()
        .fetch_or()
        .fetch_xor()
        .build()
        .unwrap();
    assert_eq!(code, vec![Cas, Xchg, FetchAdd, FetchAnd, FetchOr, FetchXor]);
    let names: Vec<String> = code.iter().map(|i| i.to_string()).collect();
    assert_eq!(names, ["cas", "xchg", "fetch_add", "fetch_and", "fetch_or", "fetch_xor"]);
}

// ---- introspection : Fp, DEBUG_INFO, CODE_READ, CODE_SIZE ----

#[test]
fn fp_pushes_the_frame_pointer() {
    // cadre principal : 0 ; dans f (appelée avec 1 argument après 1 case) : sp au moment de
    // l'appel + 3 cellules du cadre
    let v = run(vec![Fp, Push(9), Call { addr: 5, nargs: 1 }, Halt, Nop, Fp, Ret(1)]);
    assert_eq!(v.stack(), [0, 5]);
}

#[test]
fn code_read_returns_encoded_instructions_within_bounds() {
    let mut code = sys(fs::CODE_READ, 400, 3, 0, 0); // "1 2"
    code.extend(sys(fs::FETCH, 304, 48, 0, 0));
    code.extend(sys(fs::CODE_READ, 410, 5, 0, 0)); // "25 9" : au-delà de la fin → tronqué
    code.extend(sys(fs::CODE_READ, 420, 2, 0, 0)); // "x" : invalide
    code.extend(sys(fs::CODE_SIZE, 0, 0, 0, 0));
    code.push(Halt);
    let n = code.len() as u64;
    let mut v = vm(code.clone());
    v.mem.write_bytes(400, b"1 2").unwrap();
    v.mem.write_bytes(410, b"25 9 ").unwrap();
    v.mem.write_bytes(420, b"x ").unwrap();
    v.run().unwrap();
    assert_eq!(v.stack(), [2, 48, n - 25, (-fs::EINVAL) as u64, n]);
    let words: Vec<u64> = (0..6).map(|i| v.mem.read(304 / 8 + i).unwrap()).collect();
    assert_eq!(&words[..3], &code[1].encode());
    assert_eq!(&words[3..], &code[2].encode());
}

#[test]
fn instr_count_returns_the_instructions_executed_so_far() {
    // sys = 6 instructions (5 empilements + Sys, compté) : la première lecture vaut 6 ; entre deux
    // lectures, 2 Nop + les 6 de la seconde
    let code = [
        sys(fs::INSTR_COUNT, 0, 0, 0, 0),
        vec![Nop, Nop],
        sys(fs::INSTR_COUNT, 0, 0, 0, 0),
        vec![Halt],
    ]
    .concat();
    let mut v = vm(code);
    v.run().unwrap();
    assert_eq!(v.stack(), [6, 14]);
}

#[test]
fn clock_hide_stops_the_virtual_clock_but_not_the_instruction_count() {
    // 500 Nop + sys (6) comptés ; puis 1000 Nop + sys (6) retirés ; puis 300 Nop + Clock comptés :
    // 807 instructions → 8 µs ; une valeur autre que 0 ou 1 est refusée
    let code = [
        vec![Nop; 500],
        sys(fs::CLOCK_HIDE, 0, 1, 0, 0),
        vec![Nop; 1000],
        sys(fs::CLOCK_HIDE, 0, 0, 0, 0),
        vec![Nop; 300],
        vec![Clock],
        sys(fs::CLOCK_HIDE, 0, 7, 0, 0),
        vec![Halt],
    ]
    .concat();
    let mut v = vm(code.clone());
    v.set_virtual_clock();
    v.run().unwrap();
    assert_eq!(v.stack(), [0, 0, 8, (-fs::EINVAL) as u64]);
    assert_eq!(v.instructions(), 1820);
    // horloge réelle : sans effet, rien n'est refusé
    let mut v = vm(code);
    v.run().unwrap();
    assert_eq!(v.stack()[0..2], [0, 0]);
    // une tranche qui finit pendant le retrait : le temps reste arrêté jusqu'à la fin
    let code = [
        sys(fs::CLOCK_HIDE, 0, 1, 0, 0),
        vec![Nop; 1000],
        vec![Clock],
        sys(fs::CLOCK_HIDE, 0, 0, 0, 0),
        vec![Clock, Halt],
    ]
    .concat();
    let mut v = vm(code);
    v.set_virtual_clock();
    v.run_slice(500).unwrap();
    v.run().unwrap();
    assert_eq!(v.stack(), [0, 0, 0, 0]);
}

#[test]
fn exit_status_is_kept_for_the_cli() {
    let mut v = vm(vec![Halt]);
    v.run().unwrap();
    assert_eq!(v.exit_status(), None);
    // "3" puis "x" (refusé)
    let code = [sys(fs::EXIT_STATUS, 400, 1, 0, 0), sys(fs::EXIT_STATUS, 410, 1, 0, 0), vec![Halt]].concat();
    let mut v = vm(code);
    v.mem.write_bytes(400, b"3").unwrap();
    v.mem.write_bytes(410, b"x").unwrap();
    v.run().unwrap();
    assert_eq!(v.stack(), [0, (-fs::EINVAL) as u64]);
    assert_eq!(v.exit_status(), Some(3));
}

#[test]
fn debug_info_is_absent_unless_set() {
    let code = [sys(fs::DEBUG_INFO, 0, 0, 0, 0), sys(fs::FETCH, 300, 8, 0, 0), vec![Halt]].concat();
    let mut v = vm(code.clone());
    v.run().unwrap();
    assert_eq!(v.stack()[0], (-fs::ENOENT) as u64);
    let mut v = vm(code);
    v.set_debug_info(b"LDBG1\nxy".to_vec());
    v.run().unwrap();
    assert_eq!(v.stack(), [8, 8]);
    assert_eq!(v.mem.read_bytes(300, 8).unwrap(), b"LDBG1\nxy");
}

// ---- code ajouté à l'exécution : CODE_APPEND, CODE_PATCH, image ----

/// VM de 1024 cellules (tampons d'instructions encodées).
fn big(code: Vec<Instr>) -> Vm {
    Vm::with_memory(code, 1024).unwrap()
}

fn encoded(instrs: &[Instr]) -> Vec<u8> {
    instrs.iter().flat_map(|i| i.encode()).flat_map(|w| w.to_le_bytes()).collect()
}

#[test]
fn code_append_adds_valid_code_and_refuses_the_rest() {
    // le programme ajoute une fonction (x -> x * 10 + 1) puis l'appelle par l'adresse rendue
    let code = [
        vec![Push(4)],
        sys(fs::CODE_APPEND, 400, 6 * 24, 0, 0),
        vec![CallIndirect { nargs: 1 }, Halt],
    ]
    .concat();
    let n = code.len() as u64;
    let mut v = big(code);
    let f = [LoadLocal(-1), Push(10), Mul, Push(1), Add, Ret(1)];
    v.mem.write_bytes(400, &encoded(&f)).unwrap();
    v.run().unwrap();
    assert_eq!(v.stack(), [41]);
    assert_eq!(v.code().len() as u64, n + 6);
    // refus : taille, opcode inconnu, saut hors du nouveau code ; le code ne change pas
    for bad in [
        vec![1u8; 23],
        [7u64, 0, 0, 999, 0, 0].iter().flat_map(|w| w.to_le_bytes()).collect(),
        encoded(&[Jump(100)]),
    ] {
        let mut v = big([sys(fs::CODE_APPEND, 400, bad.len() as u64, 0, 0), vec![Halt]].concat());
        v.mem.write_bytes(400, &bad).unwrap();
        v.run().unwrap();
        assert_eq!(v.stack(), [(-fs::EINVAL) as u64]);
        assert_eq!(v.code().len(), 7);
    }
    // un saut vers le code ajouté lui-même est valide
    let mut v = big([sys(fs::CODE_APPEND, 400, 48, 0, 0), vec![Halt]].concat());
    v.mem.write_bytes(400, &encoded(&[Jump(8), Halt])).unwrap();
    v.run().unwrap();
    assert_eq!(v.stack(), [7]);
}

#[test]
fn code_patch_replaces_one_instruction() {
    // remplace le `push 1` (adresse 7) par `push 99`
    let code = [sys(fs::CODE_PATCH, 400, 1, 410, 24), vec![Pop, Push(1), Halt]].concat();
    let mut v = big(code);
    v.mem.write_bytes(400, b"7").unwrap();
    v.mem.write_bytes(410, &encoded(&[Push(99)])).unwrap();
    v.run().unwrap();
    assert_eq!(v.stack(), [99]);
    // adresse hors du code, cible hors du code, deux instructions
    for (addr, instrs) in [
        (&b"9"[..], vec![Nop]),
        (b"7", vec![Jump(50)]),
        (b"7", vec![Nop, Nop]),
        (b"x", vec![Nop]),
    ] {
        let mut v = big([
            sys(fs::CODE_PATCH, 400, addr.len() as u64, 410, 24 * instrs.len() as u64),
            vec![Halt],
        ]
        .concat());
        v.mem.write_bytes(400, addr).unwrap();
        v.mem.write_bytes(410, &encoded(&instrs)).unwrap();
        v.run().unwrap();
        assert_eq!(v.stack(), [(-fs::EINVAL) as u64], "{addr:?} {instrs:?}");
    }
}

#[test]
fn images_keep_appended_and_patched_code() {
    // nom unique sans std::process::id (absent sous WASI)
    let stamp = crate::sys::SystemTime::now()
        .duration_since(crate::sys::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    // std::env::temp_dir n'existe pas sous WASI
    let tmp = std::env::var_os("TMPDIR").map_or_else(|| std::path::PathBuf::from("/tmp"), std::path::PathBuf::from);
    let dir = tmp.join(format!("vm-code-image-{stamp}"));
    let path = dir.join("t.img");
    let cfg = |load| ImageConfig {
        path: path.clone(),
        fingerprint: [7; 32],
        load,
        save: true,
    };
    // programme : charge l'image (0 la première fois) ; sinon ajoute du code, remplace
    // l'instruction 30, sauve l'image
    let mut code = sys(fs::IMAGE_LOAD, 300, 1, 0, 0); // "0"
    code.extend([JmpIfTrue(29)]);
    code.extend(sys(fs::CODE_APPEND, 400, 48, 0, 0));
    code.extend(sys(fs::CODE_PATCH, 500, 2, 510, 24));
    code.extend(sys(fs::IMAGE_SAVE, 600, 4, 0, 0)); // "4096"
    code.extend([Halt, Nop, Nop, Nop, Nop, Nop, Nop]);
    assert_eq!(code.len(), 32);
    code[28] = Halt;
    code[29] = Halt;
    code[30] = Push(1);
    code[31] = Halt;
    let prepare = |v: &mut Vm| {
        v.mem.write_bytes(300, b"0").unwrap();
        v.mem.write_bytes(400, &encoded(&[Push(5), Halt])).unwrap();
        v.mem.write_bytes(500, b"30").unwrap();
        v.mem.write_bytes(510, &encoded(&[Push(2)])).unwrap();
        v.mem.write_bytes(600, b"4096").unwrap();
    };
    let mut v = big(code.clone());
    v.set_image(cfg(false));
    prepare(&mut v);
    v.run().unwrap();
    assert!(
        v.image_notes().iter().any(|n| n.starts_with("image written")),
        "{:?}",
        v.image_notes()
    );
    let (saved_code, _) = (v.code().to_vec(), ());
    assert_eq!(saved_code.len(), 34);
    // nouvelle VM, même programme : l'image rétablit le code ajouté et remplacé
    let mut w = big(code.clone());
    w.set_image(cfg(true));
    prepare(&mut w);
    w.run().unwrap();
    assert!(
        w.image_notes().iter().any(|n| n.starts_with("image loaded")),
        "{:?}",
        w.image_notes()
    );
    assert_eq!(w.code(), &saved_code[..]);
    assert_eq!(w.code()[30], Push(2));
    // loading counts each instruction once (the Sys op's six, the jump, Halt), run whole or in
    // slices: the instructions done before the load were counted twice (research track #97)
    assert_eq!(w.instructions(), 8);
    let mut s = big(code.clone());
    s.set_image(cfg(true));
    prepare(&mut s);
    while s.run_slice(2).unwrap() != Status::Halted {}
    assert_eq!(s.instructions(), 8);
    // une image dont le code ne convient pas (autre longueur d'origine) est ignorée
    let mut other = code.clone();
    other.push(Nop);
    let mut x = big(other);
    x.set_image(cfg(true));
    prepare(&mut x);
    x.run().unwrap();
    assert!(x.image_notes().iter().any(|n| n.contains("image ignored")), "{:?}", x.image_notes());
    let _ = std::fs::remove_dir_all(&dir);
}

// ---- flottants IEEE 754 (bits dans un mot) ----

fn f(x: f64) -> Instr {
    Push(x.to_bits())
}

fn top_f(v: &Vm) -> f64 {
    f64::from_bits(v.top(1)[0])
}

#[test]
fn float_arithmetic_and_comparisons_follow_ieee() {
    assert_eq!(top_f(&run(vec![f(1.5), f(2.25), FAdd, Halt])), 3.75);
    assert_eq!(top_f(&run(vec![f(1.5), f(2.25), FSub, Halt])), -0.75);
    assert_eq!(top_f(&run(vec![f(1.5), f(-2.0), FMul, Halt])), -3.0);
    assert_eq!(top_f(&run(vec![f(1.0), f(4.0), FDiv, Halt])), 0.25);
    // division par zéro : infini (jamais d'erreur), 0/0 : NaN
    assert_eq!(top_f(&run(vec![f(1.0), f(0.0), FDiv, Halt])), f64::INFINITY);
    assert!(top_f(&run(vec![f(0.0), f(0.0), FDiv, Halt])).is_nan());
    assert_eq!(top_f(&run(vec![f(2.5), FNeg, Halt])), -2.5);
    assert_eq!(run(vec![f(0.0), FNeg, Halt]).top(1)[0], (-0.0f64).to_bits());
    for (a, b, lt, le, eq) in [
        (1.0, 2.0, 1, 1, 0),
        (2.0, 2.0, 0, 1, 1),
        (f64::NAN, 1.0, 0, 0, 0),
        (-0.0, 0.0, 0, 1, 1),
    ] {
        assert_eq!(run(vec![f(a), f(b), FLt, Halt]).top(1)[0], lt);
        assert_eq!(run(vec![f(a), f(b), FLte, Halt]).top(1)[0], le);
        assert_eq!(run(vec![f(a), f(b), FEq, Halt]).top(1)[0], eq);
    }
}

#[test]
fn float_conversions_are_checked() {
    assert_eq!(top_f(&run(vec![Push((-7i64) as u64), IToF, Halt])), -7.0);
    assert_eq!(top_f(&run(vec![Push(i64::MAX as u64), IToF, Halt])), i64::MAX as f64);
    assert_eq!(run(vec![f(-7.9), FToI, Halt]).top(1)[0] as i64, -7);
    assert_eq!(run(vec![f(7.9), FToI, Halt]).top(1)[0] as i64, 7);
    assert_eq!(run(vec![f(i64::MIN as f64), FToI, Halt]).top(1)[0] as i64, i64::MIN);
    for bad in [f64::NAN, f64::INFINITY, -(i64::MIN as f64), -1e19] {
        assert_eq!(run_err(vec![f(bad), FToI, Halt]), VmError::Overflow);
    }
}

#[test]
fn float_functions() {
    let m = |k: u64, x: f64| top_f(&run(vec![Push(k), f(x), FMath, Halt]));
    assert_eq!(m(0, 9.0), 3.0);
    assert_eq!(m(8, 1.0), 0.0);
    assert_eq!(m(10, -1.5), -2.0);
    assert_eq!(m(11, -1.5), -1.0);
    assert_eq!(m(12, 2.5), 3.0);
    assert_eq!(m(12, -2.5), -3.0);
    assert_eq!(m(13, -2.7), -2.0);
    assert!(m(0, -1.0).is_nan());
    assert_eq!(run_err(vec![Push(14), f(1.0), FMath, Halt]), VmError::Overflow);
    let b = |k: u64, x: f64, y: f64| top_f(&run(vec![Push(k), f(x), f(y), FBin, Halt]));
    assert_eq!(b(0, 2.0, 10.0), 1024.0);
    assert_eq!(b(2, -7.5, 2.0), -1.5);
    assert_eq!(b(1, 1.0, 1.0), core::f64::consts::FRAC_PI_4);
    assert_eq!(run_err(vec![Push(3), f(1.0), f(1.0), FBin, Halt]), VmError::Overflow);
}

fn top_f_bits(v: &Vm) -> u64 {
    v.top(1)[0]
}

/// Code qui empile `text` (mots de 8 octets, à partir de l'adresse 0) puis le lit par `TextToF`.
fn text_code(text: &str) -> Vec<Instr> {
    let mut code: Vec<Instr> = text
        .as_bytes()
        .chunks(8)
        .map(|c| {
            let mut w = [0u8; 8];
            w[..c.len()].copy_from_slice(c);
            Push(u64::from_le_bytes(w))
        })
        .collect();
    if code.is_empty() {
        code.push(Push(0));
    }
    code.extend([Push(0), Push(text.len() as u64), TextToF, Halt]);
    code
}

#[test]
fn floats_are_written_shortest_and_read_back() {
    // la pile sert de tampon : 4 cellules (32 octets) réservées à l'adresse 0
    for x in [
        1.5,
        0.1,
        1e300,
        1e-7,
        -0.0,
        123456789.0,
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::MIN_POSITIVE,
        2.0f64.powi(-1074),
    ] {
        let v = run(vec![Alloc(4), f(x), Push(0), FToText, Halt]);
        let n = v.top(1)[0];
        let text = String::from_utf8(v.mem.read_bytes(0, n).unwrap()).unwrap();
        assert_eq!(text.parse::<f64>().unwrap().to_bits(), x.to_bits(), "{text}");
        // relu par TextToF : le texte empilé par mots de 8 octets
        assert_eq!(top_f_bits(&run(text_code(&text))), x.to_bits(), "{text}");
    }
    let v = run(vec![Alloc(4), f(f64::NAN), Push(0), FToText, Halt]);
    assert_eq!(v.mem.read_bytes(0, v.top(1)[0]).unwrap(), b"NaN");
    // texte invalide : u64::MAX ; hors de la pile : BadAddress
    for bad in ["1x3", "", " 1", "1.0 ", "--1"] {
        assert_eq!(top_f_bits(&run(text_code(bad))), u64::MAX, "{bad:?}");
    }
    assert_eq!(run_err(vec![f(1.0), Push(0), FToText, Halt]), VmError::BadAddress(0));
}

/// VM de 8 Ko de mémoire (tests de la facturation des gros blocs).
fn bulk_vm(code: Vec<Instr>) -> Vm {
    Vm::with_memory(code, 9000).unwrap()
}

#[test]
fn bulk_instructions_bill_virtual_time_without_changing_the_instruction_count() {
    // 0 alloc 1000 | 1 clock | 2 push 0 | 3 push 1000 | 4 push 7 | 5 memfill | 6 clock | 7 halt
    let code = vec![Alloc(1000), Clock, Push(0), Push(1000), Push(7), MemFill, Clock, Halt];
    let mut v = bulk_vm(code);
    v.set_virtual_clock();
    v.run().unwrap();
    // 8000 octets remplis = 125 instructions de temps
    assert_eq!(v.billed(), 8000 / BULK_BYTES_PER_INSTR);
    assert_eq!(v.instructions(), 8);
    let s = v.stack();
    assert_eq!(s[s.len() - 1] - s[s.len() - 2], (5 + 125) / VIRTUAL_IPS);
    // moins de 64 octets : rien
    let mut v = vm(vec![Alloc(8), Push(0), Push(7), Push(1), MemFill, Halt]);
    v.run().unwrap();
    assert_eq!(v.billed(), 0);
}

#[test]
fn billed_work_shortens_the_current_slice() {
    // tranche de 50 instructions ; un remplissage de 64 000 octets (1000 instructions de temps)
    // l'épuise : TICK en attente juste après
    let mut v = bulk_vm(vec![
        Alloc(8000),
        Push(50),
        SetQuantum,
        Push(0),
        Push(8000),
        Push(0),
        MemFill,
        Nop,
        Halt,
    ]);
    v.run().unwrap();
    assert_eq!(v.pending_interrupts(), 1 << TICK);
    // sans le remplissage, la tranche n'est pas finie
    let mut v = bulk_vm(vec![
        Alloc(8000),
        Push(50),
        SetQuantum,
        Push(0),
        Push(8000),
        Push(0),
        Pop,
        Pop,
        Pop,
        Nop,
        Halt,
    ]);
    v.run().unwrap();
    assert_eq!(v.pending_interrupts(), 0);
}

#[test]
fn clock_hide_also_hides_billed_work() {
    use crate::fs::CLOCK_HIDE;
    let sys = |l1: u64| [Push(0), Push(l1), Push(0), Push(0), Push(CLOCK_HIDE), Sys, Pop];
    let mut code = vec![Alloc(1000)];
    code.extend(sys(1));
    code.extend([Push(0), Push(1000), Push(7), MemFill]);
    code.extend(sys(0));
    code.push(Halt);
    let mut v = bulk_vm(code);
    v.set_virtual_clock();
    v.run().unwrap();
    assert_eq!(v.billed(), 0);
}

#[test]
fn mem_digest_covers_the_live_zones_only() {
    // 40 cellules de pile ; zones : [0, 128) sans [64, 96), puis la pile depuis 256
    let mut v = vm([vec![Push(0); 40], vec![Halt]].concat());
    v.run().unwrap();
    let d = v.memory_digest("128 256 64 96");
    assert!(d > 0);
    assert_eq!(v.memory_digest("128 256 64 96"), d);
    v.mem.write(9, 5).unwrap(); // zone sautée
    v.mem.write(20, 5).unwrap(); // entre la fin et la pile
    assert_eq!(v.memory_digest("128 256 64 96"), d);
    v.mem.write(35, 5).unwrap(); // pile
    let d2 = v.memory_digest("128 256 64 96");
    assert_ne!(d2, d);
    v.mem.write(3, 5).unwrap(); // [0, fin)
    assert_ne!(v.memory_digest("128 256 64 96"), d2);
    assert_ne!(v.memory_digest("128 256"), v.memory_digest("128 256 64 96"));
    for bad in ["", "128", "128 100", "128 256 100 200", "128 999999", "99999999 99999999"] {
        assert_eq!(v.memory_digest(bad), -fs::EINVAL, "{bad}");
    }
    // par l'op : statut positif (la pile s'arrête sous les arguments de l'op)
    let mut v = vm([vec![Push(0); 40], sys(fs::MEM_DIGEST, 400, 6, 0, 0), vec![Halt]].concat());
    v.mem.write_bytes(400, b"64 128").unwrap();
    v.run().unwrap();
    let r = *v.stack().last().unwrap() as i64;
    assert!(r > 0);
}

#[test]
fn fmath_gives_the_same_bits_everywhere() {
    // valeurs de libm (Rust pur), les mêmes sur toutes les cibles ; NaN canonique
    use crate::vm::{CANONICAL_NAN, fbin, fmath};
    assert_eq!(fmath(1, 1.0), Some(0.8414709848078965));
    assert_eq!(fmath(2, 1.0e22), Some(0.523214785395139));
    assert_eq!(fmath(7, 30.0), Some(10686474581524.463));
    assert_eq!(fmath(8, 1.0e-310), Some(-713.8013788281542));
    assert_eq!(fbin(0, 1.7, 30.0), Some(8193465.725814759));
    assert_eq!(fbin(1, 1.0e5, -2.5), Some(1.5708213267948916));
    for v in [
        fmath(0, -1.0),
        fmath(8, -3.5),
        fmath(1, f64::INFINITY),
        fbin(2, 1.0, 0.0),
        fbin(0, -1.0, 0.5),
    ] {
        assert_eq!(v.map(f64::to_bits), Some(CANONICAL_NAN));
    }
    assert_eq!(fmath(14, 1.0), None);
    assert_eq!(fbin(3, 1.0, 1.0), None);
}

#[test]
fn replica_clock_comes_from_inputs_only() {
    // hors du mode réplique : refusée
    let mut v = vm([sys(fs::REPLICA_CLOCK, 400, 4, 0, 0), vec![Halt]].concat());
    v.mem.write_bytes(400, b"9000").unwrap();
    v.run().unwrap();
    assert_eq!(v.stack(), [(-fs::EPERM) as u64]);
    // heure 5000 µs, puis 9000 (figée pendant 300 Nop), puis 100 (jamais en arrière), puis un
    // texte faux
    let code = [
        vec![Clock],
        sys(fs::REPLICA_CLOCK, 400, 4, 0, 0),
        vec![Clock],
        vec![Nop; 300],
        vec![Clock],
        sys(fs::REPLICA_CLOCK, 410, 3, 0, 0),
        vec![Clock],
        sys(fs::REPLICA_CLOCK, 420, 2, 0, 0),
        vec![Halt],
    ]
    .concat();
    let mut v = vm(code);
    v.mem.write_bytes(400, b"9000").unwrap();
    v.mem.write_bytes(410, b"100").unwrap();
    v.mem.write_bytes(420, b"x1").unwrap();
    v.set_virtual_clock();
    v.enter_replica(5000);
    v.run().unwrap();
    assert_eq!(v.stack(), [5000, 0, 9000, 9000, 0, 9000, (-fs::EINVAL) as u64]);
    // une échéance future n'échoit pas toute seule : rien ne peut arriver (3), sans saut de l'heure
    let mut v = vm(vec![Push(1000), Idle, Clock, Push(0), Idle, Halt]);
    v.set_virtual_clock();
    v.enter_replica(7000);
    v.run().unwrap();
    let s = v.stack();
    assert_eq!(s[0], 3);
    assert_eq!(s[1], 7000);
    // échéance déjà là : rendue tout de suite
    assert_eq!(s[2], 0);
    // l'instantané garde le mode et l'heure
    let mut v = vm(vec![Nop, Nop, Halt]);
    v.enter_replica(123_456);
    v.run().unwrap();
    let snap = v.snapshot().unwrap();
    let mut w = vm(vec![Nop, Nop, Halt]);
    w.restore_snapshot(&snap).unwrap();
    assert_eq!(w.clock_us(), v.clock_us());
    assert!(w.replica.is_some());
}

#[test]
fn replica_is_sealed_from_the_host() {
    // TIME (heure de la réplique), CRYPTO random deux fois, sha256 (permis), READ_FILE, GETENV et
    // CWD (refusés), puis une op permise (CODE_SIZE)
    let code = [
        sys(fs::TIME, 0, 0, 0, 0),
        sys(fs::CRYPTO, 400, 8, 0, 0),
        sys(fs::FETCH, 600, 16, 0, 0),
        sys(fs::CRYPTO, 400, 8, 0, 0),
        sys(fs::FETCH, 700, 16, 0, 0),
        sys(fs::CRYPTO, 420, 6, 0, 0),
        sys(fs::READ_FILE, 440, 4, 0, 0),
        sys(fs::GETENV, 450, 4, 0, 0),
        sys(fs::CWD, 0, 0, 0, 0),
        sys(fs::CODE_SIZE, 0, 0, 0, 0),
        vec![Halt],
    ]
    .concat();
    let run = |t: u64| {
        let mut v = Vm::with_memory(code.clone(), 256).unwrap();
        v.set_fs(Box::new(fs::MemFs::new()));
        v.mem.write_bytes(400, b"random 8").unwrap();
        v.mem.write_bytes(420, b"sha256").unwrap();
        v.mem.write_bytes(440, b"/etc").unwrap();
        v.mem.write_bytes(450, b"HOME").unwrap();
        v.enter_replica(t);
        // 100 cellules de pile au-dessus des données (lectures et écritures sous son sommet)
        v.sp = 100;
        v.run().unwrap();
        let a = v.mem.read_bytes(600, 16).unwrap();
        let b = v.mem.read_bytes(700, 16).unwrap();
        (v.stack()[100..].to_vec(), a, b, v.sys_result.clone())
    };
    let (s, a, b, _) = run(3_000_250);
    let eperm = (-fs::EPERM) as u64;
    assert_eq!(s[0], 7, "TIME : « 3 250 0 »");
    assert_eq!(&s[1..6], [16, 16, 16, 16, 64]);
    assert_eq!(&s[6..9], [eperm, eperm, eperm]);
    assert!(s[9] > 0);
    // aléa : change d'un appel à l'autre, le même pour une autre réplique de la même heure, autre
    // pour une autre heure
    assert_ne!(a, b);
    let (_, a2, b2, _) = run(3_000_250);
    assert_eq!((a.clone(), b.clone()), (a2, b2));
    let (_, a3, _, _) = run(9);
    assert_ne!(a, a3);
    let mut v = vm(sys(fs::TIME, 0, 0, 0, 0));
    v.code.push(Halt);
    v.enter_replica(3_000_250);
    v.run().unwrap();
    assert_eq!(v.sys_result, b"3 250 0");
    // hors du mode réplique : rien n'est refusé
    let mut v = vm([sys(fs::GETENV, 450, 4, 0, 0), vec![Halt]].concat());
    v.set_fs(Box::new(fs::MemFs::new()));
    v.mem.write_bytes(450, b"HOME").unwrap();
    v.run().unwrap();
    assert_ne!(v.stack(), [eperm]);
    // l'instantané garde l'état de l'aléa
    let mut v = vm(vec![Nop, Halt]);
    v.enter_replica(77);
    v.replica_rng = 0xDEAD_BEEF;
    v.run().unwrap();
    let mut w = vm(vec![Nop, Halt]);
    w.restore_snapshot(&v.snapshot().unwrap()).unwrap();
    assert_eq!(w.replica_rng, 0xDEAD_BEEF);
    // et le temps virtuel (travail facturé, instructions cachées) : le GC règle son rythme dessus
    let mut v = vm(vec![Nop, Nop, Nop, Halt]);
    v.enter_replica(77);
    v.run().unwrap();
    v.bill(64 * 1000, 64);
    v.hidden = 2;
    let mut w = vm(vec![Nop, Nop, Nop, Halt]);
    w.restore_snapshot(&v.snapshot().unwrap()).unwrap();
    assert_eq!((w.timed(), w.billed(), w.instructions()), (v.timed(), v.billed(), v.instructions()));
    assert_eq!(v.timed(), v.instructions() - 2 + 1000);
    // des instructions cachées au-delà des instructions exécutées : refusé (jamais de soustraction qui déborde)
    let mut snap = v.snapshot().unwrap();
    let k = snap.len() - 8;
    snap[k..].copy_from_slice(&u64::MAX.to_le_bytes());
    assert!(vm(vec![Nop, Halt]).restore_snapshot(&snap).is_err());
}

fn input_journal(code: Vec<Instr>) -> String {
    let log = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
    let mut v = vm(code);
    v.set_virtual_clock();
    v.set_fs(Box::new(fs::MemFs::new()));
    v.mem.write_bytes(400, b"f").unwrap();
    let sink = std::sync::Arc::clone(&log);
    v.trace_inputs(Box::new(move |line: &str| sink.lock().unwrap().extend_from_slice(line.as_bytes())));
    v.run().unwrap();
    drop(v);
    String::from_utf8(log.lock().unwrap().clone()).unwrap()
}

#[test]
fn the_input_journal_notes_sys_results_and_clock_reads_with_the_instruction_count() {
    let code = [
        vec![Clock, Pop],
        sys(fs::STAT_KIND, 400, 1, 0, 0),
        vec![Pop, Push(1), Push(2), Add, Pop, Clock, Pop],
        sys(fs::CWD, 0, 0, 0, 0),
        vec![Pop, Halt],
    ]
    .concat();
    let j = input_journal(code.clone());
    let lines: Vec<Vec<&str>> = j.lines().map(|l| l.split(' ').collect()).collect();
    let kinds: Vec<&str> = lines.iter().map(|l| l[1]).collect();
    assert_eq!(kinds, ["clock", "sys", "clock", "sys"]);
    // the instruction count at each event, the instruction that reads the input included
    let counts: Vec<u64> = lines.iter().map(|l| l[0].parse().unwrap()).collect();
    assert_eq!(counts, [1, 8, 14, 21]);
    assert_eq!(
        (lines[1][2], lines[3][2]),
        (fs::STAT_KIND.to_string().as_str(), fs::CWD.to_string().as_str())
    );
    // the same program on the virtual clock: the same journal
    assert_eq!(input_journal(code), j);
}

#[test]
fn the_input_journal_tells_two_sys_results_apart() {
    // "f" absent, then written: STAT_KIND answers differently, and so does the journal line
    let mut code = sys(fs::STAT_KIND, 400, 1, 0, 0);
    code.extend(sys(fs::WRITE_FILE, 400, 1, 400, 1));
    code.extend(sys(fs::STAT_KIND, 400, 1, 0, 0));
    code.push(Halt);
    let j = input_journal(code);
    let lines: Vec<&str> = j.lines().collect();
    assert_eq!(lines.len(), 3);
    let digest = |l: &str| l.split(' ').nth(3).unwrap().to_string();
    assert_ne!(digest(lines[0]), digest(lines[2]));
}

/// Runs `code` with an input journal, on the real clock unless `replay` is given (then fed back).
fn journaled(code: Vec<Instr>, files: &[&str], replay: Option<&str>) -> (Vm, String) {
    let log = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
    let mut v = vm(code);
    let mut mfs = fs::MemFs::new();
    for f in files {
        mfs.call(fs::WRITE_FILE, f.as_bytes(), b"x");
    }
    v.set_fs(Box::new(mfs));
    v.mem.write_bytes(400, b"/f").unwrap();
    let sink = std::sync::Arc::clone(&log);
    v.trace_inputs(Box::new(move |line: &str| sink.lock().unwrap().extend_from_slice(line.as_bytes())));
    if let Some(j) = replay {
        v.replay_inputs(j.lines().filter_map(InputEvent::parse).collect());
    }
    v.run().unwrap();
    let j = String::from_utf8(log.lock().unwrap().clone()).unwrap();
    (v, j)
}

#[test]
fn a_replayed_journal_gives_back_the_host_answers_without_asking_the_host() {
    let code = [
        vec![Clock],
        sys(fs::STAT_KIND, 400, 2, 0, 0),
        sys(fs::READ_FILE, 400, 2, 0, 0),
        vec![Clock, Halt],
    ]
    .concat();
    let (rec, journal) = journaled(code.clone(), &["/f"], None);
    // replayed where the file does not exist: the answers are the recorded ones
    let (rep, again) = journaled(code.clone(), &[], Some(&journal));
    assert_eq!(rep.stack(), rec.stack());
    assert_eq!(again, journal);
    assert_eq!(rep.state_digest(), rec.state_digest());
    let r = rep.replay_report().unwrap();
    assert_eq!((r.remaining, r.substituted, r.divergence), (0, 2, None));
    // without replay, the host answers: the file is missing
    let (live, _) = journaled(code, &[], None);
    assert_ne!(live.stack()[1], rec.stack()[1]);
}

#[test]
fn a_replay_that_reaches_another_input_point_stops_and_says_where() {
    let code = [sys(fs::STAT_KIND, 400, 2, 0, 0), vec![Halt]].concat();
    let (_, journal) = journaled(code, &["/f"], None);
    // another op at the same point, then an input the journal does not have
    let other = [sys(fs::CWD, 0, 0, 0, 0), vec![Clock, Halt]].concat();
    let (rep, _) = journaled(other.clone(), &["/f"], Some(&journal));
    let d = rep.replay_report().unwrap().divergence.unwrap();
    assert!(d.contains(&format!("sys op {}", fs::CWD)), "{d}");
    let (rep, _) = journaled([vec![Nop], other].concat(), &["/f"], Some(&journal));
    let d = rep.replay_report().unwrap().divergence.unwrap();
    assert!(d.contains("sys read at 7") && d.contains("journal has sys at 6"), "{d}");
    // an input after the end of the journal
    let more = [sys(fs::STAT_KIND, 400, 2, 0, 0), vec![Clock, Halt]].concat();
    let (rep, _) = journaled(more, &["/f"], Some(&journal));
    let d = rep.replay_report().unwrap().divergence.unwrap();
    assert!(d.contains("clock read at 7, journal has the end of the journal"), "{d}");
}

#[test]
fn journal_lines_parse_back_with_the_sys_result() {
    let line = super::replay::sys_line(42, fs::READ_FILE, 3, b"a\x00\xff");
    let e = InputEvent::parse(&line).unwrap();
    assert_eq!(
        (e.at, e.kind, e.a, e.status, e.data.as_slice()),
        (42, InputKind::Sys, fs::READ_FILE, 3, &b"a\x00\xff"[..])
    );
    let empty = InputEvent::parse(&super::replay::sys_line(1, fs::CWD, -2, b"")).unwrap();
    assert_eq!((empty.status, empty.data.len()), (-2, 0));
    assert_eq!(
        InputEvent::parse("5 clock 77 0").map(|e| (e.kind, e.a)),
        Some((InputKind::Clock, 77))
    );
    // a delivery is a consequence, not an input; malformed lines are skipped
    for bad in ["5 irq 30 0", "x clock 1 0", "5 sys 1 2 3 abc", "5 sys 1 2", ""] {
        assert_eq!(InputEvent::parse(bad), None, "{bad}");
    }
}
