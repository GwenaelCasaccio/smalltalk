"Research track #97 (epic #93): inventory of the host's inputs. The same work (a loop, Delays, a process,
 a child VM in the deterministic queue, one in the thread pool, dictionaries), to run twice with the
 journal of the values that enter the VM (VM_TRACE_INPUTS=FILE, src/vm.rs Vm::trace_inputs), on the real
 clock or on the virtual one (VM_VIRTUAL_CLOCK=1), with or without --no-jit, then compare the journals:
   VM_VIRTUAL_CLOCK=1 VM_TRACE_INPUTS=/tmp/a ./target/release/st bench/realtime/hostinputs.st
   VM_VIRTUAL_CLOCK=1 VM_TRACE_INPUTS=/tmp/b ./target/release/st bench/realtime/hostinputs.st
   cmp /tmp/a /tmp/b
 Each line: instruction count, kind (sys, clock, idle, key, pending, irq), values. Writes no other file.
 Replay (step 2): VM_REPLAY_INPUTS=/tmp/a VM_STATE_DIGEST=1 ./target/release/st bench/realtime/hostinputs.st
 gives the digest of the recording run (VM_STATE_DIGEST=1 there too); VM_SNAPSHOT_AT=N VM_SNAPSHOT_FILE=F
 while recording, VM_RESUME_SNAPSHOT=F while replaying, to start from instruction N.
 Results: docs/journal/recherche/piste-97-debogage-omniscient.md."
Eval [
  | s w p sem |
  s := 0.
  1 to: 200000 do: [:i | s := s + (i \\ 7)].
  Transcript showCr: 'sum ' , s printString.
  (Delay forMilliseconds: 5) wait.
  Transcript showCr: 'clock read'.
  sem := Semaphore new.
  p := [(Delay forMilliseconds: 3) wait. s := s + 1. sem signal] fork.
  sem wait.
  w := VmWorld new.
  Transcript showCr: 'child ' , (w evaluate: '(1 to: 1000) inject: 0 into: [:a :b | a + b]') printString.
  w kill.
  w := VmWorld pooled.
  Transcript showCr: 'pooled child ' , (w evaluate: '(1 to: 1000) inject: 0 into: [:a :b | a + b]') printString.
  w kill.
  1 to: 3 do: [:k | | d | d := Dictionary new. 1 to: 20000 do: [:i | d at: i printString put: i]. s := s + d size].
  Transcript showCr: 'done ' , s printString
]
