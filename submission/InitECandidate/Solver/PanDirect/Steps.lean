import InitECandidate.Solver.PanDirect.Admitted

/-!
# Reusable Execution Lemmas for `PanDirect` Code Primitives

Provides `CodeLoaded`, `AsmOkBase`, stack-frame helpers, and exact step-bounded
`AsmRun` / `AsmHalt` lemmas for every instruction sequence emitted by `Compiler.lean`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.AsmProps
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget
open Flapjack.Compiler.Backend.Semantics.TargetProps

set_option autoImplicit false

/-! ## Code loading & preservation across RAM writes -/

/-- The assembly sequence `prog` is loaded in `mem` at address `pc` within `dom`.
Defined as a 1-field `structure` so `whnf` never unfolds `prog.flatMap riscvEnc` unnecessarily. -/
structure CodeAt (mem : BitVec 64 → BitVec 8) (dom : BitVec 64 → Prop)
    (pc : Nat) (prog : List (HolAsm 64)) : Prop where
  bytes : bytesInMemoryHOL (BitVec.ofNat 64 pc) (prog.flatMap riscvEnc) mem dom

theorem codeAt_nil (mem : BitVec 64 → BitVec 8) (dom : BitVec 64 → Prop) (pc : Nat) :
    CodeAt mem dom pc [] := ⟨trivial⟩

theorem codeAt_append {mem : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    {pc : Nat} {p1 p2 : List (HolAsm 64)} :
    CodeAt mem dom pc (p1 ++ p2) ↔
      CodeAt mem dom pc p1 ∧ CodeAt mem dom (pc + progBytesLen p1) p2 := by
  constructor
  · intro h
    have hb := h.bytes
    rw [List.flatMap_append, bytesInMemory_append, ← BitVec.ofNat_add] at hb
    exact ⟨⟨hb.1⟩, ⟨hb.2⟩⟩
  · rintro ⟨h1, h2⟩
    refine ⟨?_⟩
    rw [List.flatMap_append, bytesInMemory_append, ← BitVec.ofNat_add]
    exact ⟨h1.bytes, h2.bytes⟩

theorem codeAt_cons {mem : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    {pc : Nat} {i : HolAsm 64} {rest : List (HolAsm 64)} :
    CodeAt mem dom pc (i :: rest) ↔
      bytesInMemoryHOL (BitVec.ofNat 64 pc) (riscvEnc i) mem dom ∧
      CodeAt mem dom (pc + instBytes i) rest := by
  have h : i :: rest = [i] ++ rest := rfl
  have hlen : progBytesLen [i] = instBytes i := by simp [progBytesLen, instBytes]
  rw [h, codeAt_append, hlen]
  constructor
  · rintro ⟨h1, h2⟩
    refine ⟨?_, h2⟩
    have hb := h1.bytes
    simpa [List.flatMap_cons, List.flatMap_nil] using hb
  · rintro ⟨h1, h2⟩
    refine ⟨⟨?_⟩, h2⟩
    simpa [List.flatMap_cons, List.flatMap_nil] using h1

/-- Any memory update touching only addresses outside `[pc, pc + progBytesLen prog)`
preserves `CodeAt`. -/
theorem codeAt_changeMem {m1 m2 : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    {pc : Nat} {prog : List (HolAsm 64)}
    (hcode : CodeAt m1 dom pc prog)
    (hagree : ∀ n, n < progBytesLen prog →
      m1 (BitVec.ofNat 64 pc + BitVec.ofNat 64 n) =
      m2 (BitVec.ofNat 64 pc + BitVec.ofNat 64 n)) :
    CodeAt m2 dom pc prog :=
  ⟨bytesInMemory_changeMem (BitVec.ofNat 64 pc) (prog.flatMap riscvEnc) m1 m2 dom ⟨hcode.bytes, hagree⟩⟩

/-- Writing any byte at a RAM address (`a.toNat ≥ sourceBase`) preserves any code loaded inside
`[initialPc, initialPc + codeSizeLimit)`. -/
theorem codeAt_preserved_by_ram_write {m1 m2 : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    {pc : Nat} {prog : List (HolAsm 64)}
    (hlo : initialPc ≤ pc) (hhi : pc + progBytesLen prog ≤ initialPc + codeSizeLimit)
    (hcode : CodeAt m1 dom pc prog)
    (hram : ∀ x : BitVec 64, x.toNat < sourceBase → m2 x = m1 x) :
    CodeAt m2 dom pc prog := by
  apply codeAt_changeMem hcode
  intro n hn
  have hlt : pc + n < 2 ^ 64 := by
    simp only [initialPc, codeSizeLimit] at hhi; omega
  have htoNat : (BitVec.ofNat 64 pc + BitVec.ofNat 64 n).toNat = pc + n := by
    rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
  have hltSrc : (BitVec.ofNat 64 pc + BitVec.ofNat 64 n).toNat < sourceBase := by
    rw [htoNat]
    have hc := codeEnd_le_sourceBase
    omega
  exact (hram _ hltSrc).symm

/-! ## Base `AsmState 64` well-formedness -/

/-- Persistent machine configuration invariants on `AsmState 64`. -/
structure AsmOkBase (sub : Submission) (st : AsmState 64) : Prop where
  memDomain_eq : st.memDomain = sub.programDomain
  lr_eq : st.lr = 1
  be_eq : st.be = false
  align_eq : st.align = 2
  not_failed : st.failed = false

/-- Instruction PC range valid for normal execution (disjoint from `ffiEntryPcs` and inside code). -/
def PcExecRange (pc len : Nat) : Prop :=
  (initialPc ≤ pc ∧ pc + len ≤ bootstrapAnchorPc - 4 * ffiOffset) ∨
  (bootstrapAnchorPc + 24 ≤ pc ∧ pc + len ≤ initialPc + codeSizeLimit)

theorem pcExecRange_disjoint (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (pc len : Nat)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hrange : PcExecRange pc len) :
    ffiEntryPcsDisjoint (mkSubmission decls K).machineConfig st len := by
  apply ffiEntryPcsDisjoint_of_range
  have hanch : bootstrapAnchorPc = 0x80000200 := rfl
  have hffi : ffiOffset = 16 := rfl
  have hinit : initialPc = 0x80000000 := rfl
  have hlim : codeSizeLimit = 0x08000000 := rfl
  have htoNat : st.pc.toNat = pc := by
    rw [hpc, BitVec.toNat_ofNat]
    rcases hrange with ⟨_, hhi⟩ | ⟨_, hhi⟩
    · exact Nat.mod_eq_of_lt (by omega)
    · exact Nat.mod_eq_of_lt (by omega)
  rw [htoNat]
  rcases hrange with ⟨_, hhi⟩ | ⟨hlo, hhi⟩
  · exact Or.inl hhi
  · refine Or.inr ⟨hlo, by omega⟩

theorem pcExecRange_sub {pc len pc' len' : Nat}
    (h : PcExecRange pc len) (hlo : pc ≤ pc') (hhi : pc' + len' ≤ pc + len) :
    PcExecRange pc' len' := by
  rcases h with ⟨a, b⟩ | ⟨a, b⟩
  · exact Or.inl ⟨by omega, by omega⟩
  · exact Or.inr ⟨by omega, by omega⟩

/-! ## Stack region predicate -/

/-- A stack pointer `sp` has at least `needWords` words of free room above `stackStart`,
is 8-byte aligned, and sits in `[stackStart, ramEnd]`. -/
def StackOk (sp : BitVec 64) (needWords : Nat) : Prop :=
  sp.toNat % 8 = 0 ∧
  stackStart + 8 * needWords ≤ sp.toNat ∧
  sp.toNat ≤ ramEnd

theorem stackOk_push_domain {sub : Submission} (hadm : sub.Admitted)
    {sp : BitVec 64} {n : Nat} (hsp : StackOk sp (n + 1)) :
    ∀ i : Nat, i < 8 → sub.programDomain ((sp + BitVec.ofInt 64 (-8)) + BitVec.ofNat 64 i) := by
  rcases hsp with ⟨halign, hlo, hhi⟩
  have hsub : (sp + BitVec.ofInt 64 (-8)).toNat = sp.toNat - 8 := by
    have hsp8 : 8 ≤ sp.toNat := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlo; omega
    have hneg : BitVec.ofInt 64 (-8) = -(BitVec.ofNat 64 8) := by decide
    rw [hneg, ← BitVec.sub_eq_add_neg, BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]
    simp
  intro i hi
  apply stackByte_in_programDomain sub hadm
  unfold inStackBytes
  rw [BitVec.toNat_add, hsub, BitVec.toNat_ofNat]
  have hlt1 : i < 2 ^ 64 := by omega
  rw [Nat.mod_eq_of_lt hlt1]
  have hlt2 : sp.toNat - 8 + i < 2 ^ 64 := by
    simp only [ramEnd, ramStart, ramSize] at hhi; omega
  rw [Nat.mod_eq_of_lt hlt2]
  omega

theorem stackOk_top_domain {sub : Submission} (hadm : sub.Admitted)
    {sp : BitVec 64} {n : Nat} (hsp : StackOk sp n) (hlt : sp.toNat + 8 ≤ ramEnd) :
    ∀ i : Nat, i < 8 → sub.programDomain (sp + BitVec.ofNat 64 i) := by
  rcases hsp with ⟨_, hlo, _⟩
  intro i hi
  apply stackByte_in_programDomain sub hadm
  unfold inStackBytes
  rw [BitVec.toNat_add, BitVec.toNat_ofNat]
  have hlt1 : i < 2 ^ 64 := by omega
  rw [Nat.mod_eq_of_lt hlt1]
  have hlt2 : sp.toNat + i < 2 ^ 64 := by
    simp only [ramEnd, ramStart, ramSize] at hlt; omega
  rw [Nat.mod_eq_of_lt hlt2]
  omega

theorem holAligned_3_of_mod8 (a : BitVec 64) (h : a.toNat % 8 = 0) :
    holAligned (holLOG2 (64 / 8)) a = true := by
  rw [holLOG2_eq_log2 (by decide), Flapjack.holAligned_iff]
  exact h

theorem holAligned_0 (a : BitVec 64) :
    holAligned (holLOG2 1) a = true := by
  rw [holLOG2_eq_log2 (by decide), Flapjack.holAligned_iff]
  exact Nat.mod_one _

theorem holAligned_2_of_mod4 (pc : Nat) (h4 : pc % 4 = 0) (hlt : pc < 2 ^ 64) :
    holAligned 2 (BitVec.ofNat 64 pc) = true := by
  rw [Flapjack.holAligned_iff, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
  exact h4

/-! ## Single-instruction execution helpers -/

/-- Execute `.inst (.const r w)` at `pc`. -/
theorem exec_const {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (r : Nat) (w : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.const r w)])
    (hrange : PcExecRange pc (instBytes (.inst (.const r w))))
    (hreg : asmRegOkExact r riscvConfig = true) :
    AsmRun (mkSubmission decls K) st io (instSteps (.inst (.const r w)))
      (updPc (BitVec.ofNat 64 (pc + instBytes (.inst (.const r w)))) (updReg r w st)) io := by
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.const r w))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc hrange)
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by simp [asmUpd, instUpd, hpc, instBytes, BitVec.ofNat_add])
    (by simp [updPc, updReg, hok.not_failed])
    (by simp [asmOkExact, asmInstOkExact, hreg])

/-- Execute `.inst (.arith (.binop bop rd rs1 (.reg rs2)))` at `pc` (1 step, 4 bytes). -/
theorem exec_binop_reg {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (bop : BinOp) (rd rs1 rs2 : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.arith (.binop bop rd rs1 (.reg rs2)))])
    (hrange : PcExecRange pc 4)
    (hrd : asmRegOkExact rd riscvConfig = true)
    (hrs1 : asmRegOkExact rs1 riscvConfig = true)
    (hrs2 : asmRegOkExact rs2 riscvConfig = true) :
    AsmRun (mkSubmission decls K) st io 1
      (updPc (BitVec.ofNat 64 (pc + 4))
        (binopUpd rd bop (st.regs rs1) (st.regs rs2) st)) io := by
  have hsteps : instSteps (.inst (.arith (.binop bop rd rs1 (.reg rs2)))) = 1 := by
    cases bop <;> rfl
  have hbytes : (riscvEnc (.inst (.arith (.binop bop rd rs1 (.reg rs2))))).length = 4 := by
    change instBytes _ = 4; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.arith (.binop bop rd rs1 (.reg rs2))))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by simp [asmUpd, instUpd, arithUpd, readReg, regImm, hpc, hbytes, BitVec.ofNat_add])
    (by simp [updPc, binopUpd, updReg, hok.not_failed])
    (by
      simp only [asmOkExact, asmInstOkExact, asmArithOkExact, asmRegImmOkExact, hrd, hrs1, hrs2,
        Bool.and_true]
      simp [riscvConfig])

/-- Execute `.inst (.arith (.binop bop rd rs1 (.imm imm)))` at `pc` (1 step, 4 bytes). -/
theorem exec_binop_imm {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (bop : BinOp) (rd rs1 : Nat) (imm : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.arith (.binop bop rd rs1 (.imm imm)))])
    (hrange : PcExecRange pc 4)
    (hrd : asmRegOkExact rd riscvConfig = true)
    (hrs1 : asmRegOkExact rs1 riscvConfig = true)
    (himm : riscvValidImm (.inl bop) imm = true) :
    AsmRun (mkSubmission decls K) st io 1
      (updPc (BitVec.ofNat 64 (pc + 4)) (binopUpd rd bop (st.regs rs1) imm st)) io := by
  have hsteps : instSteps (.inst (.arith (.binop bop rd rs1 (.imm imm)))) = 1 := by
    cases bop <;> rfl
  have hbytes : (riscvEnc (.inst (.arith (.binop bop rd rs1 (.imm imm))))).length = 4 := by
    change instBytes _ = 4; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.arith (.binop bop rd rs1 (.imm imm))))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by simp [asmUpd, instUpd, arithUpd, readReg, regImm, hpc, hbytes, BitVec.ofNat_add])
    (by simp [updPc, binopUpd, updReg, hok.not_failed])
    (by
      simp only [asmOkExact, asmInstOkExact, asmArithOkExact, asmRegImmOkExact, hrd, hrs1,
        Bool.and_true]
      simp only [riscvConfig, Bool.not_false, Bool.true_or, Bool.true_and, Bool.or_eq_true]
      exact Or.inr himm)

/-- Execute `.inst (.arith (.binop .add rd rs1 (.imm imm)))` at `pc` (1 step, 4 bytes). -/
theorem exec_addi {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (rd rs1 : Nat) (imm : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.arith (.binop .add rd rs1 (.imm imm)))])
    (hrange : PcExecRange pc 4)
    (hrd : asmRegOkExact rd riscvConfig = true)
    (hrs1 : asmRegOkExact rs1 riscvConfig = true)
    (himm : riscvValidImm (.inl .add) imm = true) :
    AsmRun (mkSubmission decls K) st io 1
      (updPc (BitVec.ofNat 64 (pc + 4)) (updReg rd (st.regs rs1 + imm) st)) io :=
  exec_binop_imm decls K st io pc .add rd rs1 imm hok hpc hcode hrange hrd hrs1 himm

/-- Execute `.inst (.arith (.shift sh rd rs1 (.imm imm)))` at `pc` (when `0 < imm.toNat < 64`, or `sh = .lsl` and `imm.toNat < 64`). -/
theorem exec_shift_imm {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (sh : Shift) (rd rs1 : Nat) (imm : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.arith (.shift sh rd rs1 (.imm imm)))])
    (hrange : PcExecRange pc (instBytes (.inst (.arith (.shift sh rd rs1 (.imm imm))))))
    (hrd : asmRegOkExact rd riscvConfig = true)
    (hrs1 : asmRegOkExact rs1 riscvConfig = true)
    (hshamt : imm.toNat < 64)
    (hpos : sh = .lsl ∨ 0 < imm.toNat) :
    AsmRun (mkSubmission decls K) st io (instSteps (.inst (.arith (.shift sh rd rs1 (.imm imm)))))
      (updPc (BitVec.ofNat 64 (pc + instBytes (.inst (.arith (.shift sh rd rs1 (.imm imm))))))
        (updReg rd (wordShift sh (st.regs rs1) imm.toNat) st)) io := by
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.arith (.shift sh rd rs1 (.imm imm))))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc hrange)
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hnf := hok.not_failed
      simp only [asmUpd, instUpd, arithUpd, readReg, regImm, hpc, instBytes, BitVec.ofNat_add]
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp_all [updPc, updReg, assertState])
    (by simp [updPc, updReg, hok.not_failed])
    (by
      simp only [asmOkExact, asmInstOkExact, asmArithOkExact, hrd, hrs1, Bool.and_true]
      cases sh with
      | lsl => simp [hshamt]; exact Or.inl rfl
      | lsr | asr | ror =>
        rcases hpos with h | h
        · cases h
        · have hne : imm ≠ 0#64 := by intro heq; subst heq; simp at h
          simp [hshamt, hne]; exact Or.inl rfl)

/-- Execute `.inst (.arith (.shift sh rd rs1 (.reg rs2)))` at `pc` (when `(st.regs rs2).toNat < 64`). -/
theorem exec_shift_reg {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (sh : Shift) (rd rs1 rs2 : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.arith (.shift sh rd rs1 (.reg rs2)))])
    (hrange : PcExecRange pc (instBytes (.inst (.arith (.shift sh rd rs1 (.reg rs2))))))
    (hrd : asmRegOkExact rd riscvConfig = true)
    (hrs1 : asmRegOkExact rs1 riscvConfig = true)
    (hrs2 : asmRegOkExact rs2 riscvConfig = true)
    (hshamt : (st.regs rs2).toNat < 64) :
    AsmRun (mkSubmission decls K) st io (instSteps (.inst (.arith (.shift sh rd rs1 (.reg rs2)))))
      (updPc (BitVec.ofNat 64 (pc + instBytes (.inst (.arith (.shift sh rd rs1 (.reg rs2))))))
        (updReg rd (wordShift sh (st.regs rs1) (st.regs rs2).toNat) st)) io := by
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.arith (.shift sh rd rs1 (.reg rs2))))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc hrange)
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hnf := hok.not_failed
      simp only [asmUpd, instUpd, arithUpd, readReg, regImm, hpc, instBytes, BitVec.ofNat_add,
        decide_eq_true_eq.mpr hshamt]
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp_all [updPc, updReg, assertState])
    (by simp [updPc, updReg, hok.not_failed])
    (by
      simp only [asmOkExact, asmInstOkExact, asmArithOkExact, hrd, hrs1, hrs2,
        Bool.and_true]
      simp [riscvConfig])

/-- Execute `.inst (.arith (.longMul rhi rlo rs1 rs2))` at `pc` (2 steps, 8 bytes). -/
theorem exec_longMul {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (rhi rlo rs1 rs2 : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.arith (.longMul rhi rlo rs1 rs2))])
    (hrange : PcExecRange pc 8)
    (hrhi : asmRegOkExact rhi riscvConfig = true)
    (hrlo : asmRegOkExact rlo riscvConfig = true)
    (hrs1 : asmRegOkExact rs1 riscvConfig = true)
    (hrs2 : asmRegOkExact rs2 riscvConfig = true)
    (hne1 : rhi ≠ rs1) (hne2 : rhi ≠ rs2) :
    AsmRun (mkSubmission decls K) st io 2
      (updPc (BitVec.ofNat 64 (pc + 8))
        (updReg rlo (st.regs rs1 * st.regs rs2)
          (updReg rhi (BitVec.ofNat 64 (((st.regs rs1).toNat * (st.regs rs2).toNat) / 2 ^ 64)) st)))
      io := by
  have hsteps : instSteps (.inst (.arith (.longMul rhi rlo rs1 rs2))) = 2 := rfl
  have hbytes : (riscvEnc (.inst (.arith (.longMul rhi rlo rs1 rs2)))).length = 8 := by
    change instBytes _ = 8; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.arith (.longMul rhi rlo rs1 rs2)))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hmul : BitVec.ofNat 64 ((st.regs rs1).toNat * (st.regs rs2).toNat) =
          st.regs rs1 * st.regs rs2 := by
        apply BitVec.eq_of_toNat_eq
        simp [BitVec.toNat_mul, BitVec.toNat_ofNat]
      simp only [asmUpd, instUpd, arithUpd, readReg, hpc, hbytes, hmul, ← BitVec.ofNat_add]
      rfl)
    (by simp [updPc, updReg, hok.not_failed])
    (by
      simp only [asmOkExact, asmInstOkExact, asmArithOkExact, hrhi, hrlo, hrs1, hrs2,
        Bool.and_true]
      simp [riscvConfig, hne1, hne2])

/-- Execute `.inst (.mem .load rd (.addr rb off))` at `pc` (1 step, 4 bytes). -/
theorem exec_load64 {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (rd rb : Nat) (off w : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.mem .load rd (.addr rb off))])
    (hrange : PcExecRange pc 4)
    (hrd : asmRegOkExact rd riscvConfig = true)
    (hrb : asmRegOkExact rb riscvConfig = true)
    (hoff : asmAddrOffsetOkExact riscvConfig off = true)
    (halign : (st.regs rb + off).toNat % 8 = 0)
    (hdom : ∀ i : Nat, i < 8 → st.memDomain ((st.regs rb + off) + BitVec.ofNat 64 i))
    (hword : wordStoredAt st.mem (st.regs rb + off) w) :
    AsmRun (mkSubmission decls K) st io 1
      (updPc (BitVec.ofNat 64 (pc + 4)) (updReg rd w st)) io := by
  have hsteps : instSteps (.inst (.mem .load rd (.addr rb off))) = 1 := rfl
  have hbytes : (riscvEnc (.inst (.mem .load rd (.addr rb off)))).length = 4 := by
    change instBytes _ = 4; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.mem .load rd (.addr rb off)))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hnf := hok.not_failed
      simp only [asmUpd, instUpd, memOp, memLoad, addrHOL, readReg, hok.be_eq,
        Bool.false_eq_true, ↓reduceIte, hpc, hbytes, BitVec.ofNat_add]
      rw [readMemWord_8_le st (st.regs rb + off) w hok.be_eq hok.not_failed hdom hword]
      have ha : holAligned (holLOG2 (64 / 8)) (st.regs rb + off) = true :=
        holAligned_3_of_mod8 _ halign
      rw [ha]
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp_all [updPc, updReg, assertState])
    (by simp [updPc, updReg, hok.not_failed])
    (by simp [asmOkExact, asmInstOkExact, hrd, hrb, hoff])

/-- Execute `.inst (.mem .store rs (.addr rb off))` at `pc` (1 step, 4 bytes). -/
theorem exec_store64 {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (rs rb : Nat) (off : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.mem .store rs (.addr rb off))])
    (hrange : PcExecRange pc 4)
    (hrs : asmRegOkExact rs riscvConfig = true)
    (hrb : asmRegOkExact rb riscvConfig = true)
    (hoff : asmAddrOffsetOkExact riscvConfig off = true)
    (halign : (st.regs rb + off).toNat % 8 = 0)
    (hdom : ∀ i : Nat, i < 8 → st.memDomain ((st.regs rb + off) + BitVec.ofNat 64 i)) :
    AsmRun (mkSubmission decls K) st io 1
      (updPc (BitVec.ofNat 64 (pc + 4))
        { st with mem := memWriteWord64 st.mem (st.regs rb + off) (st.regs rs) }) io := by
  have hsteps : instSteps (.inst (.mem .store rs (.addr rb off))) = 1 := rfl
  have hbytes : (riscvEnc (.inst (.mem .store rs (.addr rb off)))).length = 4 := by
    change instBytes _ = 4; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.mem .store rs (.addr rb off)))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hnf := hok.not_failed
      have hbe := hok.be_eq
      simp only [asmUpd, instUpd, memOp, memStore, addrHOL, readReg, hok.be_eq,
        Bool.false_eq_true, ↓reduceIte, hpc, hbytes, BitVec.ofNat_add]
      rw [writeMemWord_8_le st (st.regs rb + off) (st.regs rs) hok.be_eq hok.not_failed hdom]
      have ha : holAligned (holLOG2 (64 / 8)) (st.regs rb + off) = true :=
        holAligned_3_of_mod8 _ halign
      rw [ha]
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp_all [updPc, assertState])
    (by simp [updPc, hok.not_failed])
    (by simp [asmOkExact, asmInstOkExact, hrs, hrb, hoff])

/-- Execute `.inst (.mem .load8 rd (.addr rb off))` at `pc` (1 step, 4 bytes). -/
theorem exec_load8 {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (rd rb : Nat) (off : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.mem .load8 rd (.addr rb off))])
    (hrange : PcExecRange pc 4)
    (hrd : asmRegOkExact rd riscvConfig = true)
    (hrb : asmRegOkExact rb riscvConfig = true)
    (hoff : asmByteOffsetOkExact riscvConfig off = true)
    (hdom : st.memDomain (st.regs rb + off)) :
    AsmRun (mkSubmission decls K) st io 1
      (updPc (BitVec.ofNat 64 (pc + 4))
        (updReg rd (BitVec.setWidth 64 (st.mem (st.regs rb + off))) st)) io := by
  have hsteps : instSteps (.inst (.mem .load8 rd (.addr rb off))) = 1 := rfl
  have hbytes : (riscvEnc (.inst (.mem .load8 rd (.addr rb off)))).length = 4 := by
    change instBytes _ = 4; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.mem .load8 rd (.addr rb off)))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hnf := hok.not_failed
      simp only [asmUpd, instUpd, memOp, memLoad, addrHOL, readReg, hok.be_eq,
        Bool.false_eq_true, ↓reduceIte, hpc, hbytes, BitVec.ofNat_add]
      rw [readMemWord_1_le st (st.regs rb + off) hok.not_failed hdom, holAligned_0]
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp_all [updPc, updReg, assertState])
    (by simp [updPc, updReg, hok.not_failed])
    (by simp [asmOkExact, asmInstOkExact, hrd, hrb, hoff])

/-- Execute `.inst (.mem .store8 rs (.addr rb off))` at `pc` (1 step, 4 bytes). -/
theorem exec_store8 {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (rs rb : Nat) (off : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.mem .store8 rs (.addr rb off))])
    (hrange : PcExecRange pc 4)
    (hrs : asmRegOkExact rs riscvConfig = true)
    (hrb : asmRegOkExact rb riscvConfig = true)
    (hoff : asmByteOffsetOkExact riscvConfig off = true)
    (hdom : st.memDomain (st.regs rb + off)) :
    AsmRun (mkSubmission decls K) st io 1
      (updPc (BitVec.ofNat 64 (pc + 4))
        (updMem (st.regs rb + off) (BitVec.setWidth 8 (st.regs rs)) st)) io := by
  have hsteps : instSteps (.inst (.mem .store8 rs (.addr rb off))) = 1 := rfl
  have hbytes : (riscvEnc (.inst (.mem .store8 rs (.addr rb off)))).length = 4 := by
    change instBytes _ = 4; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.mem .store8 rs (.addr rb off)))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hnf := hok.not_failed
      simp only [asmUpd, instUpd, memOp, memStore, addrHOL, readReg, hok.be_eq,
        Bool.false_eq_true, ↓reduceIte, hpc, hbytes, BitVec.ofNat_add]
      rw [writeMemWord_1_le st (st.regs rb + off) (st.regs rs) hok.not_failed hdom, holAligned_0]
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp_all [updPc, updMem, assertState])
    (by simp [updPc, updMem, hok.not_failed])
    (by simp [asmOkExact, asmInstOkExact, hrs, hrb, hoff])

/-- Execute `.jump off` from `pc` to `targetPc` (within `jumpOffset`). -/
theorem exec_jump {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc targetPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitJump pc targetPc))
    (hrange : PcExecRange pc (instBytes (.jump (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 pc))))
    (hoffOk : asmJumpOffsetOkExact riscvConfig (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 pc) = true) :
    AsmRun (mkSubmission decls K) st io
      (instSteps (.jump (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 pc)))
      (updPc (BitVec.ofNat 64 targetPc) st) io := by
  let off := BitVec.ofNat 64 targetPc - BitVec.ofNat 64 pc
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.jump off)
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc hrange)
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      simp only [asmUpd, jumpToOffset, hpc, off]
      rw [add_sub_cancel])
    (by simp [updPc, hok.not_failed])
    (by simp only [asmOkExact]; exact hoffOk)

/-- Execute `.jumpReg R_RA` at `pc` (1 step, 4 bytes), jumping to `st.regs R_RA`. -/
theorem exec_jumpReg_ra {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.jumpReg R_RA])
    (hrange : PcExecRange pc 4)
    (halign : holAligned 2 (st.regs R_RA) = true) :
    AsmRun (mkSubmission decls K) st io 1 (updPc (st.regs R_RA) st) io := by
  have hsteps : instSteps (.jumpReg R_RA) = 1 := rfl
  have hbytes : (riscvEnc (.jumpReg R_RA)).length = 4 := by
    change instBytes _ = 4; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.jumpReg R_RA)
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hnf := hok.not_failed
      simp only [asmUpd, readReg, hok.align_eq, halign]
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp_all [updPc, assertState])
    (by simp [updPc, hok.not_failed])
    (by decide)

/-- Execute `emitPush r` at `pc` (2 steps, 8 bytes): decrements `R_SP` by 8 and stores `st.regs r`. -/
theorem exec_push {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (r : Nat) (n : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitPush r))
    (hrange : PcExecRange pc 8)
    (hreg : asmRegOkExact r riscvConfig = true)
    (hne : r ≠ R_SP)
    (hsp : StackOk (st.regs R_SP) (n + 1)) :
    let newSp := st.regs R_SP + BitVec.ofInt 64 (-8)
    AsmRun (mkSubmission decls K) st io 2
      (updPc (BitVec.ofNat 64 (pc + 8))
        { updReg R_SP newSp st with mem := memWriteWord64 st.mem newSp (st.regs r) }) io := by
  intro newSp
  unfold emitPush at hcode
  obtain ⟨hc1, hc2⟩ := codeAt_cons.mp hcode
  have hc1' : CodeAt st.mem st.memDomain pc
      [.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-8)))))] :=
    codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩
  have h1 := exec_addi decls K st io pc R_SP R_SP (BitVec.ofInt 64 (-8))
    hok hpc hc1' (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
    (by decide) (by decide) (by decide)
  let st1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg R_SP newSp st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hsp_align : (st1.regs R_SP + 0).toNat % 8 = 0 := by
    have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
      rcases hsp with ⟨_, hlo, _⟩
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlo; omega
    have hneg : BitVec.ofInt 64 (-8) = -(BitVec.ofNat 64 8) := by decide
    have hle8 : BitVec.ofNat 64 8 ≤ st.regs R_SP := by simp [BitVec.le_def]; omega
    have hsub : (st.regs R_SP - BitVec.ofNat 64 8).toNat = (st.regs R_SP).toNat - 8 := by
      rw [BitVec.toNat_sub_of_le hle8]; simp
    have hst1sp : st1.regs R_SP + 0 = st.regs R_SP - BitVec.ofNat 64 8 := by
      simp only [st1, updPc, updReg, ↓reduceIte, add_zero, newSp, hneg, ← BitVec.sub_eq_add_neg]
    rw [hst1sp, hsub]
    have h8 := hsp.1
    omega
  have hdom1 : ∀ i : Nat, i < 8 → st1.memDomain ((st1.regs R_SP + 0) + BitVec.ofNat 64 i) := by
    intro i hi
    have hst1sp : st1.regs R_SP + 0 = st.regs R_SP + BitVec.ofInt 64 (-8) := by
      simp only [st1, updPc, updReg, ↓reduceIte, add_zero, newSp]
    rw [hst1sp]
    change st.memDomain _
    rw [hok.memDomain_eq]
    exact stackOk_push_domain hadm hsp i hi
  have hc2' : CodeAt st1.mem st1.memDomain (pc + 4) [.inst (.mem .store r (.addr R_SP 0))] := by
    have hlen : instBytes (.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-8)))))) = 4 := by
      decide
    rw [hlen] at hc2
    exact hc2
  have h2 := exec_store64 decls K st1 io (pc + 4) r R_SP 0
    hok1 rfl hc2' (pcExecRange_sub hrange (by omega) (by omega))
    hreg (by decide) (by decide) hsp_align hdom1
  have hreg_r : st1.regs r = st.regs r := by simp [st1, updPc, updReg, hne]
  have hreg_sp : st1.regs R_SP + 0 = newSp := by simp [st1, updPc, updReg]
  have heq : updPc (BitVec.ofNat 64 (pc + 4 + 4))
      { st1 with mem := memWriteWord64 st1.mem (st1.regs R_SP + 0) (st1.regs r) } =
      updPc (BitVec.ofNat 64 (pc + 8))
        { updReg R_SP newSp st with mem := memWriteWord64 st.mem newSp (st.regs r) } := by
    rw [hreg_r, hreg_sp]
    simp [st1, updPc, updReg]
  rw [heq] at h2
  exact AsmRun.trans h1 h2

/-- Execute `emitPop r` at `pc` (2 steps, 8 bytes): loads word at `R_SP` into `r` and increments `R_SP` by 8. -/
theorem exec_pop {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (r : Nat) (n : Nat) (w : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitPop r))
    (hrange : PcExecRange pc 8)
    (hreg : asmRegOkExact r riscvConfig = true)
    (hne : r ≠ R_SP)
    (hsp : StackOk (st.regs R_SP) n)
    (hlt : (st.regs R_SP).toNat + 8 ≤ ramEnd)
    (hword : wordStoredAt st.mem (st.regs R_SP) w) :
    AsmRun (mkSubmission decls K) st io 2
      (updPc (BitVec.ofNat 64 (pc + 8))
        (updReg R_SP (st.regs R_SP + 8) (updReg r w st))) io := by
  unfold emitPop at hcode
  obtain ⟨hc1, hc2⟩ := codeAt_cons.mp hcode
  have hc1' : CodeAt st.mem st.memDomain pc [.inst (.mem .load r (.addr R_SP 0))] :=
    codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩
  have h1 := exec_load64 decls K st io pc r R_SP 0 w
    hok hpc hc1' (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
    hreg (by decide) (by decide)
    (by simpa using hsp.1)
    (by intro i hi; rw [hok.memDomain_eq, add_zero]; exact stackOk_top_domain hadm hsp hlt i hi)
    (by simpa using hword)
  let st1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg r w st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hc2' : CodeAt st1.mem st1.memDomain (pc + 4)
      [.inst (.arith (.binop .add R_SP R_SP (.imm 8)))] := by
    have hlen : instBytes (.inst (.mem .load r (.addr R_SP 0))) = 4 := by
      simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    rw [hlen] at hc2
    exact hc2
  have h2 := exec_addi decls K st1 io (pc + 4) R_SP R_SP 8
    hok1 rfl hc2' (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) (by decide)
  have hsp1 : st1.regs R_SP = st.regs R_SP := by simp [st1, updPc, updReg, hne.symm]
  have heq : updPc (BitVec.ofNat 64 (pc + 4 + 4)) (updReg R_SP (st1.regs R_SP + 8) st1) =
      updPc (BitVec.ofNat 64 (pc + 8)) (updReg R_SP (st.regs R_SP + 8) (updReg r w st)) := by
    rw [hsp1]
    simp [st1, updPc, updReg]
  rw [heq] at h2
  exact AsmRun.trans h1 h2

end InitECandidate.Solver.PanDirect
