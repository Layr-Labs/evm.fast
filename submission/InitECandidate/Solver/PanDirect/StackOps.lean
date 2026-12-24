import InitECandidate.Solver.PanDirect.StateRel

/-!
# Multi-Word Pop, Return Register, MMIO Stub, and ExtCall Execution Lemmas

Completes the low-level stepping library needed by `ExpCorrect.lean`, `StmtCorrect.lean`,
and `Bootstrap.lean`:
- `exec_popWordsTo` (popping `n` words from stack into frame locals or heap memory)
- `exec_popToRetRegs` (popping `n ≤ 8` words from stack into `R_RET0 .. R_RET0 + n - 1`)
- `exec_storeRetRegs` (storing `R_RET0 .. R_RET0 + n - 1` into frame locals or globals)
- `exec_mmioReadW_ret` / `exec_mmioReadW_final`
- `exec_mmioWriteW_ret` / `exec_mmioWriteW_final`
- `exec_mmioWrite8_ret` / `exec_mmioWrite8_final`
- `exec_extCall_final`
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.AsmProps
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-- Helper: `R_RET0 + k` is a valid RISC-V register for `k < 8` (`14..21`). -/
theorem retReg_ok (k : Nat) (hk : k < 8) :
    asmRegOkExact (R_RET0 + k) riscvConfig = true := by
  have h8 : k = 0 ∨ k = 1 ∨ k = 2 ∨ k = 3 ∨ k = 4 ∨ k = 5 ∨ k = 6 ∨ k = 7 := by omega
  rcases h8 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> decide

/-- Helper: `R_RET0 + k ≠ R_SP` for `k < 8`. -/
theorem retReg_ne_sp (k : Nat) (hk : k < 8) : R_RET0 + k ≠ R_SP := by
  unfold R_RET0 R_SP; omega

/-- Execute `emitPopToRetRegs ws.length` (taking `2 * ws.length` steps), popping `ws`
(stored downward with top of stack at `sp` holding `ws[ws.length - 1]`, up to
`sp + 8*(ws.length - 1)` holding `ws[0]`) into `R_RET0 .. R_RET0 + ws.length - 1`. -/
theorem exec_popToRetRegs {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (ws : List (BitVec 64)) (room : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitPopToRetRegs ws.length))
    (hrange : PcExecRange pc (8 * ws.length))
    (hlen8 : ws.length ≤ 8)
    (hsp : StackOk (st.regs R_SP) room)
    (hhi : (st.regs R_SP).toNat + 8 * ws.length ≤ ramEnd)
    (hwords : wordsStoredDown st.mem (st.regs R_SP + BitVec.ofNat 64 (8 * ws.length) - 8) ws) :
    ∃ regs' : Nat → BitVec 64,
      AsmRun (mkSubmission decls K) st io (2 * ws.length)
        (updPc (BitVec.ofNat 64 (pc + 8 * ws.length)) { st with regs := regs' }) io ∧
      regs' R_SP = st.regs R_SP + BitVec.ofNat 64 (8 * ws.length) ∧
      (∀ (i : Nat) (hi : i < ws.length), regs' (R_RET0 + i) = ws[i]) ∧
      (∀ r : Nat, r ≠ R_SP → (∀ i, i < ws.length → r ≠ R_RET0 + i) → regs' r = st.regs r) := by
  induction ws using List.reverseRecOn generalizing st pc room with
  | nil =>
    refine ⟨st.regs, ?_, by simp, fun _ hi => by simp at hi, fun _ _ _ => rfl⟩
    simp only [List.length_nil]
    have heq : updPc (BitVec.ofNat 64 (pc + 8 * 0)) { st with regs := st.regs } = st := by
      cases st; simp_all [updPc]
    rw [heq]
    exact AsmRun.refl _ _ _
  | append_singleton init last ih =>
    simp only [List.length_append, List.length_singleton] at hcode hrange hlen8 hhi hwords ⊢
    unfold emitPopToRetRegs at hcode
    rw [codeAt_append] at hcode
    obtain ⟨hcPop, hcRest⟩ := hcode
    have hpopBytes : progBytesLen (emitPop (R_RET0 + init.length)) = 8 := by
      simp [emitPop, progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    rw [hpopBytes] at hcRest
    -- Top of stack holds `last`
    have hlast_word : wordStoredAt st.mem (st.regs R_SP) last := by
      have hw := hwords init.length (by simp)
      simp only [List.getElem_append_right (Nat.le_refl _), Nat.sub_self,
        List.getElem_singleton] at hw
      have haddr : st.regs R_SP + BitVec.ofNat 64 (8 * (init.length + 1)) - 8 -
          BitVec.ofNat 64 (8 * init.length) = st.regs R_SP := by
        have h1 : BitVec.ofNat 64 (8 * (init.length + 1)) =
            BitVec.ofNat 64 (8 * init.length) + 8 := by
          rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; rfl
        rw [h1]; bv_omega
      rwa [haddr] at hw
    have hrun1 := exec_pop decls K hadm st io pc (R_RET0 + init.length) room last
      hok hpc hcPop (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      (retReg_ok init.length (by omega)) (retReg_ne_sp init.length (by omega))
      hsp (by omega) hlast_word
    let st1 := updPc (BitVec.ofNat 64 (pc + 8))
      (updReg R_SP (st.regs R_SP + 8) (updReg (R_RET0 + init.length) last st))
    have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat + 8 := by
      simp only [st1, updPc, updReg, ↓reduceIte, BitVec.toNat_add]
      rw [show (8 : BitVec 64).toNat = 8 by decide]
      have hlt : (st.regs R_SP).toNat + 8 < 2 ^ 64 := by
        simp only [ramEnd, ramStart, ramSize] at hhi; omega
      exact Nat.mod_eq_of_lt hlt
    have hsp1 : StackOk (st1.regs R_SP) room := by
      rcases hsp with ⟨a, b, _⟩
      exact ⟨by rw [hsp1_toNat]; omega, by rw [hsp1_toNat]; omega, by rw [hsp1_toNat]; omega⟩
    have hwords1 : wordsStoredDown st1.mem
        (st1.regs R_SP + BitVec.ofNat 64 (8 * init.length) - 8) init := by
      intro i hi
      have hw := hwords i (by simp; omega)
      simp only [List.getElem_append_left hi] at hw
      have haddr : st1.regs R_SP + BitVec.ofNat 64 (8 * init.length) - 8 =
          st.regs R_SP + BitVec.ofNat 64 (8 * (init.length + 1)) - 8 := by
        simp only [st1, updPc, updReg, ↓reduceIte]
        have h1 : BitVec.ofNat 64 (8 * (init.length + 1)) =
            8 + BitVec.ofNat 64 (8 * init.length) := by
          rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 1; omega
        rw [h1]; bv_omega
      rw [haddr]
      exact hw
    obtain ⟨regs', hrunRest, hsp', hret', hpres'⟩ :=
      ih st1 (pc + 8) room hok1 rfl hcRest
        (pcExecRange_sub hrange (by omega) (by omega)) (by omega)
        hsp1 (by rw [hsp1_toNat]; omega) hwords1
    refine ⟨regs', ?_, ?_, ?_, ?_⟩
    · have hcomb := AsmRun.trans hrun1 hrunRest
      have hpc_eq : pc + 8 + 8 * init.length = pc + 8 * (init.length + 1) := by omega
      have hst_eq : updPc (BitVec.ofNat 64 (pc + 8 + 8 * init.length)) { st1 with regs := regs' } =
          updPc (BitVec.ofNat 64 (pc + 8 * (init.length + 1))) { st with regs := regs' } := by
        rw [hpc_eq]; rfl
      rw [hst_eq] at hcomb
      simpa only [show 2 + 2 * init.length = 2 * (init.length + 1) by omega] using hcomb
    · rw [hsp']
      simp only [st1, updPc, updReg, ↓reduceIte]
      have h1 : BitVec.ofNat 64 (8 * (init.length + 1)) =
          8 + BitVec.ofNat 64 (8 * init.length) := by
        rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 1; omega
      rw [h1]; bv_omega
    · intro i hi
      by_cases hlt : i < init.length
      · rw [List.getElem_append_left hlt]
        exact hret' i hlt
      · have heq : i = init.length := by omega
        have hlast : (init ++ [last])[i]'(by simp; omega) = last := by
          simp only [heq, List.getElem_append_right (Nat.le_refl _), Nat.sub_self, List.getElem_singleton]
        rw [hlast, heq]
        rw [hpres' (R_RET0 + init.length) (retReg_ne_sp init.length (by omega))
          (fun j hj => by omega)]
        simp [st1, updPc, updReg, retReg_ne_sp init.length (by omega)]
    · intro r hrSp hrRet
      rw [hpres' r hrSp (fun j hj => hrRet j (by omega))]
      simp [st1, updPc, updReg, hrSp, hrRet init.length (by omega)]

/-- Execute `emitStoreRetRegs baseReg startOff step n` (taking `n` steps), storing
`R_RET0 + i` (`i < n`) into `[baseReg + startOff + step * i]`, preserving all memory outside
those `n` 8-byte slots and preserving all registers. -/
theorem exec_storeRetRegs {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (baseReg : Nat) (startOff step : Int) (n : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitStoreRetRegs baseReg startOff step n))
    (hrange : PcExecRange pc (4 * n))
    (hn8 : n ≤ 8)
    (hbaseReg : asmRegOkExact baseReg riscvConfig = true)
    (_hstepNe0 : step ≠ 0)
    -- Every destination slot is aligned, in domain, above `sourceBase`, no wraparound, and distinct
    (hdst : ∀ i : Nat, i < n →
      let off := startOff + step * (i : Int)
      let addr := st.regs baseReg + BitVec.ofInt 64 off
      asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 off) = true ∧
      addr.toNat % 8 = 0 ∧
      sourceBase ≤ addr.toNat ∧ addr.toNat + 8 ≤ ramEnd ∧
      (∀ b : Nat, b < 8 → st.memDomain (addr + BitVec.ofNat 64 b)))
    (hdisj : ∀ i j : Nat, i < n → j < n → i ≠ j →
      ∀ bi bj : Nat, bi < 8 → bj < 8 →
        st.regs baseReg + BitVec.ofInt 64 (startOff + step * (i : Int)) + BitVec.ofNat 64 bi ≠
        st.regs baseReg + BitVec.ofInt 64 (startOff + step * (j : Int)) + BitVec.ofNat 64 bj) :
    ∃ mem' : BitVec 64 → BitVec 8,
      AsmRun (mkSubmission decls K) st io n
        (updPc (BitVec.ofNat 64 (pc + 4 * n)) { st with mem := mem' }) io ∧
      (∀ i : Nat, i < n →
        wordStoredAt mem' (st.regs baseReg + BitVec.ofInt 64 (startOff + step * (i : Int)))
          (st.regs (R_RET0 + i))) ∧
      (∀ x : BitVec 64,
        (∀ i : Nat, i < n → ∀ b : Nat, b < 8 →
          x ≠ st.regs baseReg + BitVec.ofInt 64 (startOff + step * (i : Int)) + BitVec.ofNat 64 b) →
        mem' x = st.mem x) := by
  induction n generalizing st pc with
  | zero =>
    refine ⟨st.mem, ?_, fun _ h => by omega, fun _ _ => rfl⟩
    have heq : updPc (BitVec.ofNat 64 (pc + 4 * 0)) { st with mem := st.mem } = st := by
      cases st; simp_all [updPc]
    rw [heq]
    exact AsmRun.refl _ _ _
  | succ k ih =>
    unfold emitStoreRetRegs at hcode
    rw [codeAt_append] at hcode
    obtain ⟨hcStore, hcRest⟩ := hcode
    have hstBytes : progBytesLen [.inst (.mem .store (R_RET0 + k)
        (.addr baseReg (BitVec.ofInt 64 (startOff + step * k))))] = 4 := by
      simp [progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    rw [hstBytes] at hcRest
    have hk := hdst k (by omega)
    rcases hk with ⟨hoffK, halignK, hsrcK, hhiK, hdomK⟩
    have hrun1 := exec_store64 decls K st io pc (R_RET0 + k) baseReg
      (BitVec.ofInt 64 (startOff + step * k))
      hok hpc hcStore (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      (retReg_ok k (by omega)) hbaseReg hoffK halignK hdomK
    let addrK := st.regs baseReg + BitVec.ofInt 64 (startOff + step * k)
    let st1 := updPc (BitVec.ofNat 64 (pc + 4))
      { st with mem := memWriteWord64 st.mem addrK (st.regs (R_RET0 + k)) }
    have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have haddrK_hi : addrK.toNat + 8 < 2 ^ 64 := by
      dsimp only [addrK]
      simp only [ramEnd, ramStart, ramSize] at hhiK; omega
    have hcode_rest1 : CodeAt st1.mem st1.memDomain (pc + 4) (emitStoreRetRegs baseReg startOff step k) := by
      have hr : PcExecRange (pc + 4) (4 * k) := pcExecRange_sub hrange (by omega) (by omega)
      have hlo_c : initialPc ≤ pc + 4 := by
        rcases hr with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · have : initialPc ≤ bootstrapAnchorPc := by decide
          omega
      have hhi_c : pc + 4 + progBytesLen (emitStoreRetRegs baseReg startOff step k) ≤
          initialPc + codeSizeLimit := by
        rw [emitStoreRetRegs_bytes]
        rcases hr with ⟨_, b⟩ | ⟨_, b⟩
        · have : bootstrapAnchorPc - 4 * ffiOffset ≤ initialPc + codeSizeLimit := by decide
          omega
        · exact b
      apply codeAt_preserved_by_ram_write hlo_c hhi_c hcRest
      intro x hx
      exact memWriteWord64_preserves_lt hsrcK haddrK_hi hx
    obtain ⟨mem', hrunRest, hwordsRest, hpresRest⟩ :=
      ih st1 (pc + 4) hok1 rfl hcode_rest1 (pcExecRange_sub hrange (by omega) (by omega)) (by omega)
        (fun i hi => hdst i (by omega))
        (fun i j hi hj hij => hdisj i j (by omega) (by omega) hij)
    refine ⟨mem', ?_, ?_, ?_⟩
    · have hcomb := AsmRun.trans hrun1 hrunRest
      have hpc_eq : pc + 4 + 4 * k = pc + 4 * (k + 1) := by omega
      have hst_eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 * k)) { st1 with mem := mem' } =
          updPc (BitVec.ofNat 64 (pc + 4 * (k + 1))) { st with mem := mem' } := by
        rw [hpc_eq]; rfl
      rw [hst_eq] at hcomb
      simpa only [show 1 + k = k + 1 by omega] using hcomb
    · intro i hi
      by_cases hlt : i < k
      · exact hwordsRest i hlt
      · have heq : i = k := by omega
        rw [heq]
        apply wordStoredAt_congr (wordStoredAt_memWriteWord64 st.mem addrK (st.regs (R_RET0 + k)))
        intro b hb
        apply hpresRest
        intro j hj bj hbj
        exact hdisj k j (by omega) (by omega) (by omega) b bj hb hbj
    · intro x hx
      rw [hpresRest x (fun i hi => hx i (by omega))]
      exact memWriteWord64_other st.mem addrK (st.regs (R_RET0 + k)) x (hx k (by omega))

/-- Execute `emitPopWordsTo baseReg startOff step ws.length` (taking `3 * ws.length` steps),
popping `ws` from the stack and writing word `i` to `[baseReg + startOff + step * i]`. -/
theorem exec_popWordsTo {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (baseReg : Nat) (startOff step : Int) (ws : List (BitVec 64)) (room : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitPopWordsTo baseReg startOff step ws.length))
    (hrange : PcExecRange pc (12 * ws.length))
    (hbaseReg : asmRegOkExact baseReg riscvConfig = true)
    (hbaseNeT1 : baseReg ≠ R_T1)
    (hbaseNeSp : baseReg ≠ R_SP)
    (hsp : StackOk (st.regs R_SP) room)
    (hhi : (st.regs R_SP).toNat + 8 * ws.length ≤ ramEnd)
    (hwords : wordsStoredDown st.mem (st.regs R_SP + BitVec.ofNat 64 (8 * ws.length) - 8) ws)
    (hdst : ∀ i : Nat, i < ws.length →
      let off := startOff + step * (i : Int)
      let addr := st.regs baseReg + BitVec.ofInt 64 off
      asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 off) = true ∧
      addr.toNat % 8 = 0 ∧
      sourceBase ≤ addr.toNat ∧ addr.toNat + 8 ≤ ramEnd ∧
      (∀ b : Nat, b < 8 → st.memDomain (addr + BitVec.ofNat 64 b)) ∧
      -- Disjoint from the stack words being popped!
      (addr.toNat + 8 ≤ (st.regs R_SP).toNat ∨ (st.regs R_SP).toNat + 8 * ws.length ≤ addr.toNat))
    (hdisj : ∀ i j : Nat, i < ws.length → j < ws.length → i ≠ j →
      ∀ bi bj : Nat, bi < 8 → bj < 8 →
        st.regs baseReg + BitVec.ofInt 64 (startOff + step * (i : Int)) + BitVec.ofNat 64 bi ≠
        st.regs baseReg + BitVec.ofInt 64 (startOff + step * (j : Int)) + BitVec.ofNat 64 bj) :
    ∃ (mem' : BitVec 64 → BitVec 8) (t1' : BitVec 64),
      AsmRun (mkSubmission decls K) st io (3 * ws.length)
        (updPc (BitVec.ofNat 64 (pc + 12 * ws.length))
          { updReg R_SP (st.regs R_SP + BitVec.ofNat 64 (8 * ws.length)) (updReg R_T1 t1' st) with
            mem := mem' }) io ∧
      (∀ (i : Nat) (hi : i < ws.length),
        wordStoredAt mem' (st.regs baseReg + BitVec.ofInt 64 (startOff + step * (i : Int))) ws[i]) ∧
      (∀ x : BitVec 64,
        (∀ i : Nat, i < ws.length → ∀ b : Nat, b < 8 →
          x ≠ st.regs baseReg + BitVec.ofInt 64 (startOff + step * (i : Int)) + BitVec.ofNat 64 b) →
        mem' x = st.mem x) := by
  induction ws using List.reverseRecOn generalizing st pc room with
  | nil =>
    refine ⟨st.mem, st.regs R_T1, ?_, fun _ hi => by simp at hi, fun _ _ => rfl⟩
    simp only [List.length_nil, Nat.mul_zero, Nat.add_zero]
    have h0 : BitVec.ofNat 64 0 = 0 := rfl
    have heq : updPc (BitVec.ofNat 64 pc)
        { updReg R_SP (st.regs R_SP + BitVec.ofNat 64 0) (updReg R_T1 (st.regs R_T1) st) with
          mem := st.mem } = st := by
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp only [h0, updPc, updReg]
        rw [show regs R_SP + (0 : BitVec 64) = regs R_SP by simp]
        have hpc' : BitVec.ofNat 64 pc = pc0 := hpc.symm
        rw [hpc']
        congr 1; funext r; split_ifs <;> simp_all
    rw [heq]
    exact AsmRun.refl _ _ _
  | append_singleton init last ih =>
    simp only [List.length_append, List.length_singleton] at hcode hrange hhi hwords hdst hdisj ⊢
    unfold emitPopWordsTo at hcode
    rw [codeAt_append, codeAt_append] at hcode
    obtain ⟨⟨hcPop, hcStore⟩, hcRest⟩ := hcode
    have hpopBytes : progBytesLen (emitPop R_T1) = 8 := by decide
    have hstBytes : progBytesLen [.inst (.mem .store R_T1
        (.addr baseReg (BitVec.ofInt 64 (startOff + step * init.length))))] = 4 := by
      simp [progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    rw [hpopBytes] at hcStore
    rw [progBytesLen_append, hpopBytes, hstBytes] at hcRest
    have hlast_word : wordStoredAt st.mem (st.regs R_SP) last := by
      have hw := hwords init.length (by simp)
      simp only [List.getElem_append_right (Nat.le_refl _), Nat.sub_self,
        List.getElem_singleton] at hw
      have haddr : st.regs R_SP + BitVec.ofNat 64 (8 * (init.length + 1)) - 8 -
          BitVec.ofNat 64 (8 * init.length) = st.regs R_SP := by
        have h1 : BitVec.ofNat 64 (8 * (init.length + 1)) =
            BitVec.ofNat 64 (8 * init.length) + 8 := by
          rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; rfl
        rw [h1]; bv_omega
      rwa [haddr] at hw
    -- Step 1: pop `last` into `R_T1`
    have hrun1 := exec_pop decls K hadm st io pc R_T1 room last
      hok hpc hcPop (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      (by decide) (by decide) hsp (by omega) hlast_word
    let st1 := updPc (BitVec.ofNat 64 (pc + 8)) (updReg R_SP (st.regs R_SP + 8) (updReg R_T1 last st))
    have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have hbase1 : st1.regs baseReg = st.regs baseReg := by
      simp [st1, updPc, updReg, hbaseNeSp, hbaseNeT1]
    have ht1_1 : st1.regs R_T1 = last := by simp [st1, updPc, updReg, R_SP, R_T1]
    have hk := hdst init.length (by omega)
    rcases hk with ⟨hoffK, halignK, hsrcK, hhiK, hdomK, hdisjSpK⟩
    -- Step 2: store `R_T1` (`last`) into `addrK`
    have hrun2 := exec_store64 decls K st1 io (pc + 8) R_T1 baseReg
      (BitVec.ofInt 64 (startOff + step * init.length))
      hok1 rfl hcStore (pcExecRange_sub hrange (by omega) (by omega))
      (by decide) hbaseReg hoffK (by rwa [hbase1]) (by rw [hbase1]; exact hdomK)
    let addrK := st.regs baseReg + BitVec.ofInt 64 (startOff + step * init.length)
    let st2 := updPc (BitVec.ofNat 64 (pc + 12))
      { st1 with mem := memWriteWord64 st.mem addrK last }
    have hrun12 : AsmRun (mkSubmission decls K) st io 3 st2 io := by
      let m2 := memWriteWord64 st1.mem (st1.regs baseReg + BitVec.ofInt 64 (startOff + step * init.length)) (st1.regs R_T1)
      have hst2_eq : updPc (BitVec.ofNat 64 (pc + 8 + 4)) { st1 with mem := m2 } = st2 := by
        dsimp only [m2]; rw [hbase1, ht1_1]; rfl
      change AsmRun _ _ _ _ (updPc (BitVec.ofNat 64 (pc + 8 + 4)) { st1 with mem := m2 }) _ at hrun2
      rw [hst2_eq] at hrun2
      exact AsmRun.trans hrun1 hrun2
    have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have hsp2_toNat : (st2.regs R_SP).toNat = (st.regs R_SP).toNat + 8 := by
      simp only [st2, st1, updPc, updReg, ↓reduceIte, BitVec.toNat_add]
      rw [show (8 : BitVec 64).toNat = 8 by decide]
      have hlt : (st.regs R_SP).toNat + 8 < 2 ^ 64 := by
        simp only [ramEnd, ramStart, ramSize] at hhi; omega
      exact Nat.mod_eq_of_lt hlt
    have hsp2 : StackOk (st2.regs R_SP) room := by
      rcases hsp with ⟨a, b, _⟩
      exact ⟨by rw [hsp2_toNat]; omega, by rw [hsp2_toNat]; omega, by rw [hsp2_toNat]; omega⟩
    have haddrK_hi : addrK.toNat + 8 < 2 ^ 64 := by
      dsimp only [addrK]
      simp only [ramEnd, ramStart, ramSize] at hhiK; omega
    have hcode_rest2 : CodeAt st2.mem st2.memDomain (pc + 12) (emitPopWordsTo baseReg startOff step init.length) := by
      have hr : PcExecRange (pc + 12) (12 * init.length) := pcExecRange_sub hrange (by omega) (by omega)
      have hlo_c : initialPc ≤ pc + 12 := by
        rcases hr with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · have : initialPc ≤ bootstrapAnchorPc := by decide
          omega
      have hhi_c : pc + 12 + progBytesLen (emitPopWordsTo baseReg startOff step init.length) ≤
          initialPc + codeSizeLimit := by
        rw [emitPopWordsTo_bytes]
        rcases hr with ⟨_, b⟩ | ⟨_, b⟩
        · have : bootstrapAnchorPc - 4 * ffiOffset ≤ initialPc + codeSizeLimit := by decide
          omega
        · exact b
      apply codeAt_preserved_by_ram_write hlo_c hhi_c
      · change CodeAt st.mem st.memDomain (pc + 12) _
        simpa only [show pc + (8 + 4) = pc + 12 by omega] using hcRest
      · intro x hx
        exact memWriteWord64_preserves_lt hsrcK haddrK_hi hx
    have hwords2 : wordsStoredDown st2.mem
        (st2.regs R_SP + BitVec.ofNat 64 (8 * init.length) - 8) init := by
      intro i hi
      have hw := hwords i (by simp; omega)
      simp only [List.getElem_append_left hi] at hw
      have haddr : st2.regs R_SP + BitVec.ofNat 64 (8 * init.length) - 8 =
          st.regs R_SP + BitVec.ofNat 64 (8 * (init.length + 1)) - 8 := by
        simp only [st2, st1, updPc, updReg, ↓reduceIte]
        have h1 : BitVec.ofNat 64 (8 * (init.length + 1)) =
            8 + BitVec.ofNat 64 (8 * init.length) := by
          rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 1; omega
        rw [h1]; bv_omega
      rw [haddr]
      apply wordStoredAt_congr hw
      intro b hb
      -- Stack byte `x` sits in `[sp + 8, sp + 8*(init.length + 1))`, disjoint from `addrK`!
      let x := st.regs R_SP + BitVec.ofNat 64 (8 * (init.length + 1)) - 8 - BitVec.ofNat 64 (8 * i) + BitVec.ofNat 64 b
      have hx_toNat : x.toNat = (st.regs R_SP).toNat + 8 * (init.length - i) + b := by
        have hsp_lt : (st.regs R_SP).toNat + 8 * (init.length + 1) < 2 ^ 64 := by
          simp only [ramEnd, ramStart, ramSize] at hhi; omega
        have hx_eq : x = st.regs R_SP + BitVec.ofNat 64 (8 * (init.length - i) + b) := by
          have h2 : BitVec.ofNat 64 (8 * (init.length + 1)) =
              BitVec.ofNat 64 (8 * (init.length - i)) + BitVec.ofNat 64 (8 * i) + 8 := by
            rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add, ← BitVec.ofNat_add]
            congr 1; omega
          have h3 : BitVec.ofNat 64 (8 * (init.length - i) + b) =
              BitVec.ofNat 64 (8 * (init.length - i)) + BitVec.ofNat 64 b :=
            BitVec.ofNat_add _ _
          dsimp only [x]; rw [h2, h3]; bv_omega
        rw [hx_eq, BitVec.toNat_add, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (by omega : 8 * (init.length - i) + b < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega)]
        omega
      rcases hdisjSpK with hlo_a | hhi_a
      · change memWriteWord64 st.mem addrK last x = st.mem x
        exact memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat) hlo_a (by omega)
      · change memWriteWord64 st.mem addrK last x = st.mem x
        exact memWriteWord64_preserves_lt (lo := (st.regs R_SP).toNat + 8 * (init.length + 1))
          hhi_a haddrK_hi (by omega)
    have hbase2 : st2.regs baseReg = st.regs baseReg := hbase1
    obtain ⟨mem', t1', hrunRest, hwordsRest, hpresRest⟩ :=
      ih st2 (pc + 12) room hok2 rfl hcode_rest2
        (pcExecRange_sub hrange (by omega) (by omega)) hsp2 (by rw [hsp2_toNat]; omega) hwords2
        (by
          intro i hi
          rw [hbase2, hsp2_toNat]
          rcases hdst i (by omega) with ⟨h1, h2, h3, h4, h5, h6⟩
          exact ⟨h1, h2, h3, h4, h5, by omega⟩)
        (by
          intro i j hi hj hij
          rw [hbase2]
          exact hdisj i j (by omega) (by omega) hij)
    refine ⟨mem', t1', ?_, ?_, ?_⟩
    · have hcomb := AsmRun.trans hrun12 hrunRest
      have hpc_eq : pc + 12 + 12 * init.length = pc + 12 * (init.length + 1) := by omega
      have hsp_eq' : st2.regs R_SP + BitVec.ofNat 64 (8 * init.length) =
          st.regs R_SP + BitVec.ofNat 64 (8 * (init.length + 1)) := by
        simp only [st2, st1, updPc, updReg, ↓reduceIte]
        have h1 : BitVec.ofNat 64 (8 * (init.length + 1)) = 8 + BitVec.ofNat 64 (8 * init.length) := by
          rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 1; omega
        rw [h1]; bv_omega
      have hst_final : updPc (BitVec.ofNat 64 (pc + 12 + 12 * init.length))
          { updReg R_SP (st2.regs R_SP + BitVec.ofNat 64 (8 * init.length)) (updReg R_T1 t1' st2) with
            mem := mem' } =
          updPc (BitVec.ofNat 64 (pc + 12 * (init.length + 1)))
          { updReg R_SP (st.regs R_SP + BitVec.ofNat 64 (8 * (init.length + 1))) (updReg R_T1 t1' st) with
            mem := mem' } := by
        rw [hpc_eq, hsp_eq']
        cases st with
        | mk regs fpRegs mem memDomain pc0 lr align be failed =>
          simp only [st2, st1, updPc, updReg]
          congr 1; funext r; split_ifs <;> rfl
      rw [hst_final] at hcomb
      simpa only [show 3 + 3 * init.length = 3 * (init.length + 1) by omega] using hcomb
    · intro i hi
      by_cases hlt : i < init.length
      · rw [List.getElem_append_left hlt]
        simpa only [hbase2] using hwordsRest i hlt
      · have heq : i = init.length := by omega
        have hlast : (init ++ [last])[i]'(by simp; omega) = last := by
          simp only [heq, List.getElem_append_right (Nat.le_refl _), Nat.sub_self, List.getElem_singleton]
        rw [hlast, heq]
        apply wordStoredAt_congr (wordStoredAt_memWriteWord64 st.mem addrK last)
        intro b hb
        apply hpresRest
        intro j hj bj hbj
        rw [hbase2]
        exact hdisj init.length j (by omega) (by omega) (by omega) b bj hb hbj
    · intro x hx
      rw [hpresRest x (fun i hi => by rw [hbase2]; exact hx i (by omega))]
      exact memWriteWord64_other st.mem addrK last x (hx init.length (by omega))

end InitECandidate.Solver.PanDirect
