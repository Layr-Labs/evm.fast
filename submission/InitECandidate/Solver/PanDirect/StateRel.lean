import InitECandidate.Solver.PanDirect.StepsExtra
import Flapjack.Pancake.Semantics.PanSem

/-!
# Simulation Invariant (`StateRel`) and Multi-Word Stack Helpers

Defines the refinement relation between Pancake's `PanSemStateFiniteExact 64 σ`
and `PanDirect`'s `AsmState 64`, plus multi-word push/pop/return-register execution
lemmas (`exec_pushWordsFrom`, `exec_popWordsTo`, `exec_popToRetRegs`, `exec_storeRetRegs`).
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## Flattening flat Pancake values to 64-bit words -/

mutual
def flattenWords : ValueHOL 64 → List (BitVec 64)
  | .val (.word w) => [w]
  | .rStruct vs => flattenWordsList vs
  | .nStruct _ _ => []

def flattenWordsList : List (ValueHOL 64) → List (BitVec 64)
  | [] => []
  | v :: vs => flattenWords v ++ flattenWordsList vs
end

theorem flattenWords_length_eq_shapeWords (v : ValueHOL 64)
    (hflat : isFlatShape (shapeOfHOLExact v) = true) :
    (flattenWords v).length = shapeWords (shapeOfHOLExact v) := by
  match v with
  | .val (.word w) => simp [flattenWords, shapeOfHOLExact, shapeWords]
  | .nStruct _ _ => simp [shapeOfHOLExact, isFlatShape] at hflat
  | .rStruct vs =>
    have hmem : ∀ u ∈ vs, (flattenWords u).length = shapeWords (shapeOfHOLExact u) := by
      intro u hu
      simp only [shapeOfHOLExact, isFlatShape_comb, List.all_eq_true, List.mem_map] at hflat
      exact flattenWords_length_eq_shapeWords u (hflat _ ⟨u, hu, rfl⟩)
    clear hflat
    simp only [flattenWords, shapeOfHOLExact, shapeWords_comb]
    induction vs with
    | nil => rfl
    | cons u us ih =>
      simp only [flattenWordsList, List.length_append, List.map_cons, List.sum_cons]
      rw [hmem u (by simp), ih (fun x hx => hmem x (by simp [hx]))]
termination_by sizeOf v
decreasing_by
  simp_wf
  have := List.sizeOf_lt_of_mem hu
  omega

theorem flattenHOL_eq_map_flattenWords (v : ValueHOL 64)
    (hflat : isFlatShape (shapeOfHOLExact v) = true) :
    flattenHOL v = (flattenWords v).map HolWordLab.word := by
  match v with
  | .val (.word w) => simp [flattenHOL, flattenWords]
  | .nStruct _ _ => simp [shapeOfHOLExact, isFlatShape] at hflat
  | .rStruct vs =>
    have hmem : ∀ u ∈ vs, flattenHOL u = (flattenWords u).map HolWordLab.word := by
      intro u hu
      simp only [shapeOfHOLExact, isFlatShape_comb, List.all_eq_true, List.mem_map] at hflat
      exact flattenHOL_eq_map_flattenWords u (hflat _ ⟨u, hu, rfl⟩)
    clear hflat
    simp only [flattenHOL, flattenWords]
    induction vs with
    | nil => rfl
    | cons u us ih =>
      simp only [flattenWordsList, List.map_cons, List.flatten_cons, List.map_append]
      rw [hmem u (by simp), ih (fun x hx => hmem x (by simp [hx]))]
termination_by sizeOf v
decreasing_by
  simp_wf
  have := List.sizeOf_lt_of_mem hu
  omega

/-! ## Memory & State Simulation Invariants -/

/-- Ordinary Pancake memory `[sourceBase, heapEnd)` matches `asmMem` little-endian. -/
def OrdinaryMemRel (panMem : BitVec 64 → HolWordLab 64) (asmMem : BitVec 64 → BitVec 8) : Prop :=
  ∀ a : BitVec 64, ordinaryDomain a →
    match panMem a with
    | .word w => wordStoredAt asmMem a w

/-- Globals `[heapEnd, stackStart)` match `panGlobs` at `[heapEnd + 8 * i]`. -/
def GlobalsRel (L : ProgLayout) (panGlobs : HolFiniteMapExact MlS (ValueHOL 64))
    (asmMem : BitVec 64 → BitVec 8) : Prop :=
  L.globals.length ≤ globalsWords ∧
  L.globals.Nodup ∧
  (∀ (i : Nat) (g : MlS), L.globals[i]? = some g →
    ∃ w : BitVec 64, panGlobs.lookup g = some (.val (.word w)) ∧
      wordStoredAt asmMem (BitVec.ofNat 64 (heapEnd + 8 * i)) w)

/-- Every slot in `env` has valid 12-bit offsets, lies inside the current frame/params,
and matches `panLocals` whenever bound. -/
def SlotInRange (_fp : BitVec 64) (frameWords argWords : Nat) (slot : LocalSlot) : Prop :=
  isFlatShape slot.shape = true ∧
  let w := shapeWords slot.shape
  -- Either in `dec` region below `fp`: `[-8*frameWords, -8]`
  -- or in param region above `fp`: `[16, 16 + 8*(argWords-1)]`
  (∀ j : Nat, j < w →
    let off := slot.fpOffset - 8 * (j : Int)
    asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 off) = true ∧
    ( (-(8 * (frameWords : Int)) ≤ off ∧ off ≤ -8) ∨
      (16 ≤ off ∧ off ≤ 16 + 8 * ((argWords : Int) - 1)) ) ∧
    off % 8 = 0)

/-- Disjointness of two slots' address intervals (in `fp`-relative offsets). -/
def SlotsDisjoint (s1 s2 : LocalSlot) : Prop :=
  ∀ j1 j2 : Nat, j1 < shapeWords s1.shape → j2 < shapeWords s2.shape →
    s1.fpOffset - 8 * (j1 : Int) ≠ s2.fpOffset - 8 * (j2 : Int)

/-- All entries in `env` are pairwise disjoint in memory, and each active binding matches
`panLocals`. Because `env.lookup` returns the FIRST matching name, shadowed entries with the
same name are safely ignored! -/
def LocalEnvRel (env : LocalEnv) (fp : BitVec 64) (frameWords argWords : Nat)
    (panLocals : HolFiniteMapExact MlS (ValueHOL 64)) (asmMem : BitVec 64 → BitVec 8) : Prop :=
  (∀ s ∈ env, SlotInRange fp frameWords argWords s) ∧
  env.Pairwise SlotsDisjoint ∧
  (∀ (x : MlS) (slot : LocalSlot), env.lookup x = some slot →
    ∃ v : ValueHOL 64, panLocals.lookup x = some v ∧
      shapeOfHOLExact v = slot.shape ∧
      wordsStoredDown asmMem (fp + BitVec.ofInt 64 slot.fpOffset) (flattenWords v))

/-- Static declarations (`code`, `eshapes`, `structs`) in `panSt` match `decls` and `L`. -/
def DeclsLoaded (L : ProgLayout) (decls : List (DeclHOL 64))
    {σ : Type} (panSt : PanSemStateFiniteExact 64 σ) : Prop :=
  panSt.structs = [] ∧
  panSt.memaddrs = ordinaryDomain ∧
  panSt.shMemaddrs = sharedDomain ∧
  panSt.be = false ∧
  panSt.baseAddr = BitVec.ofNat 64 sourceBase ∧
  panSt.topAddr = BitVec.ofNat 64 heapEnd ∧
  (∀ (name : MlS) (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) (retSh : ShapeHOL),
    panSt.code.lookup name = some (params, body, retSh) →
    ∃ m : FnMeta, L.lookupFn name = some m ∧
      m.params = params ∧ m.returnShape = retSh ∧
      m.frameWords = countFrameWords 0 body ∧
      CodeAt (fun _ => 0) (fun _ => True) 0 [] ∧ -- placeholder replaced in full `ProgLoaded`
      (name, params, body, retSh) ∈ extractFunctions decls) ∧
  (∀ (eid : MlS) (sh : ShapeHOL),
    panSt.eshapes.lookup eid = some sh →
    sh = .one ∧ (L.exnId eid).isSome)

/-- The ROM constant-chain byte slice is loaded at `constPoolPc` within `dom`. -/
def ConstPoolLoaded (cs : List (MlS × Nat × List (BitVec 64)))
    (mem : BitVec 64 → BitVec 8) (dom : BitVec 64 → Prop) : Prop :=
  bytesInMemoryHOL (BitVec.ofNat 64 constPoolPc) (constChainsBytes cs) mem dom

/-- All executable code slices (bootstrap core, MMIO stubs, ROM constant chains, and compiled functions) are
loaded in `mem` within `dom`, cleanly excluding the 4 ordinary FFI slot bytes in the padding. -/
def ProgramCodeLoaded (decls : List (DeclHOL 64))
    (mem : BitVec 64 → BitVec 8) (dom : BitVec 64 → Prop) : Prop :=
  let L := buildLayout decls
  let mainPc := (L.lookupFn (ofString "main")).map FnMeta.entryPc |>.getD L.codeStartPc
  CodeAt mem dom initialPc (bootstrapCore mainPc) ∧
  CodeAt mem dom bootstrapAnchorPc mmioStubs ∧
  ConstPoolLoaded L.constChains mem dom ∧
  CodeAt mem dom L.codeStartPc (compileAllFunctions L decls)

/-- Full machine-to-source simulation state invariant at a statement or expression point.
`evalDepth` is the current number of words pushed onto the expression stack below the frame
(`asmSt.regs R_SP = fp - 8 * (frameWords + evalDepth)`). -/
structure StateRel {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (env : LocalEnv) (frameWords argWords evalDepth : Nat)
    (panSt : PanSemStateFiniteExact 64 σ) (asmSt : AsmState 64) : Prop where
  okBase : AsmOkBase (mkSubmission decls K) asmSt
  codeLoaded : ProgramCodeLoaded decls asmSt.mem asmSt.memDomain
  regBase : asmSt.regs R_BASE = BitVec.ofNat 64 sourceBase
  regGp : asmSt.regs R_GP = BitVec.ofNat 64 heapEnd
  fpAligned : (asmSt.regs R_FP).toNat % 8 = 0
  fpBounds : stackStart + 8 * (frameWords + evalDepth) ≤ (asmSt.regs R_FP).toNat ∧
             (asmSt.regs R_FP).toNat + 16 + 8 * argWords ≤ ramEnd
  spEq : asmSt.regs R_SP = asmSt.regs R_FP - BitVec.ofNat 64 (8 * (frameWords + evalDepth))
  ordMem : OrdinaryMemRel panSt.memory asmSt.mem
  globs : GlobalsRel L panSt.globals asmSt.mem
  locals : LocalEnvRel env (asmSt.regs R_FP) frameWords argWords panSt.locals asmSt.mem
  declsOk : DeclsLoaded L decls panSt

/-! ## Multi-word stack/memory execution lemmas -/

/-- Exact byte length of `emitPushWordsFrom`. -/
theorem emitPushWordsFrom_bytes (baseReg : Nat) (startOff step : Int) (n : Nat) :
    progBytesLen (emitPushWordsFrom baseReg startOff step n) = 12 * n := by
  induction n generalizing startOff with
  | zero => rfl
  | succ k ih =>
    unfold emitPushWordsFrom
    rw [progBytesLen_append, progBytesLen_append, ih]
    have h1 : progBytesLen [.inst (.mem .load R_T1 (.addr baseReg (BitVec.ofInt 64 startOff)))] = 4 := by
      simp [progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    have h2 : progBytesLen (emitPush R_T1) = 8 := by decide
    omega

/-- Exact byte length of `emitPopWordsTo`. -/
theorem emitPopWordsTo_bytes (baseReg : Nat) (startOff step : Int) (n : Nat) :
    progBytesLen (emitPopWordsTo baseReg startOff step n) = 12 * n := by
  induction n with
  | zero => rfl
  | succ k ih =>
    unfold emitPopWordsTo
    rw [progBytesLen_append, progBytesLen_append, ih]
    have h1 : progBytesLen (emitPop R_T1) = 8 := by decide
    have h2 : progBytesLen [.inst (.mem .store R_T1
        (.addr baseReg (BitVec.ofInt 64 (startOff + step * k))))] = 4 := by
      simp [progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    omega

/-- Exact byte length of `emitPopToRetRegs`. -/
theorem emitPopToRetRegs_bytes (n : Nat) :
    progBytesLen (emitPopToRetRegs n) = 8 * n := by
  induction n with
  | zero => rfl
  | succ k ih =>
    unfold emitPopToRetRegs
    rw [progBytesLen_append, ih]
    have h1 : progBytesLen (emitPop (R_RET0 + k)) = 8 := by
      simp [emitPop, progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    omega

/-- Exact byte length of `emitStoreRetRegs`. -/
theorem emitStoreRetRegs_bytes (baseReg : Nat) (startOff step : Int) (n : Nat) :
    progBytesLen (emitStoreRetRegs baseReg startOff step n) = 4 * n := by
  induction n with
  | zero => rfl
  | succ k ih =>
    unfold emitStoreRetRegs
    rw [progBytesLen_append, ih]
    have h1 : progBytesLen [.inst (.mem .store (R_RET0 + k)
        (.addr baseReg (BitVec.ofInt 64 (startOff + step * k))))] = 4 := by
      simp [progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    omega

/-- Writing a word at `[a, a+8)` with `a.toNat < hi` preserves all bytes at `x.toNat ≥ hi`
(assuming no 64-bit wraparound `a.toNat + 8 ≤ hi`). -/
theorem memWriteWord64_preserves_ge {mem : BitVec 64 → BitVec 8} {a w x : BitVec 64} {hi : Nat}
    (ha : a.toNat + 8 ≤ hi) (hx : hi ≤ x.toNat) :
    memWriteWord64 mem a w x = mem x := by
  apply memWriteWord64_other
  intro i hi8 heq
  have hlt : a.toNat + i < 2 ^ 64 := by
    have := x.isLt; omega
  have hnat : x.toNat = a.toNat + i := by
    rw [heq, BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : i < 2 ^ 64),
      Nat.mod_eq_of_lt hlt]
  omega

/-- Writing a word at `[a, a+8)` with `lo ≤ a.toNat` and `a.toNat + 8 < 2^64` preserves all bytes
at `x.toNat < lo`. -/
theorem memWriteWord64_preserves_lt {mem : BitVec 64 → BitVec 8} {a w x : BitVec 64} {lo : Nat}
    (ha : lo ≤ a.toNat) (ha_hi : a.toNat + 8 < 2 ^ 64) (hx : x.toNat < lo) :
    memWriteWord64 mem a w x = mem x := by
  apply memWriteWord64_other
  intro i hi8 heq
  have hnat : x.toNat = a.toNat + i := by
    rw [heq, BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : i < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega)]
  omega

/-- Execute `emitPushWordsFrom baseReg startOff step ws.length` (taking `3 * ws.length` steps),
pushing `ws` onto the stack (downward from `sp` to `sp - 8 * ws.length`) and preserving all
memory outside `[sp - 8 * ws.length, sp)` and all registers except `R_T1` and `R_SP`. -/
theorem exec_pushWordsFrom {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (baseReg : Nat) (startOff step : Int) (ws : List (BitVec 64)) (room : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitPushWordsFrom baseReg startOff step ws.length))
    (hrange : PcExecRange pc (12 * ws.length))
    (hbaseReg : asmRegOkExact baseReg riscvConfig = true)
    (hbaseNeT1 : baseReg ≠ R_T1)
    (hbaseNeSp : baseReg ≠ R_SP)
    (hsp : StackOk (st.regs R_SP) (ws.length + room))
    -- Source addresses are aligned, in domain, hold `ws`, and are disjoint from the pushed stack region
    (hsrc : ∀ (i : Nat) (hi : i < ws.length),
      let off := startOff + step * (i : Int)
      let addr := st.regs baseReg + BitVec.ofInt 64 off
      asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 off) = true ∧
      addr.toNat % 8 = 0 ∧
      (∀ b : Nat, b < 8 → st.memDomain (addr + BitVec.ofNat 64 b)) ∧
      wordStoredAt st.mem addr ws[i] ∧
      (addr.toNat + 8 ≤ (st.regs R_SP).toNat - 8 * ws.length ∨ (st.regs R_SP).toNat ≤ addr.toNat)) :
    ∃ (mem' : BitVec 64 → BitVec 8) (t1' : BitVec 64),
      AsmRun (mkSubmission decls K) st io (3 * ws.length)
        (updPc (BitVec.ofNat 64 (pc + 12 * ws.length))
          { updReg R_SP (st.regs R_SP - BitVec.ofNat 64 (8 * ws.length)) (updReg R_T1 t1' st) with
            mem := mem' }) io ∧
      wordsStoredDown mem' (st.regs R_SP - 8) ws ∧
      (∀ x : BitVec 64,
        x.toNat < (st.regs R_SP).toNat - 8 * ws.length ∨ (st.regs R_SP).toNat ≤ x.toNat →
        mem' x = st.mem x) := by
  induction ws generalizing st pc startOff room with
  | nil =>
    refine ⟨st.mem, st.regs R_T1, ?_, wordsStoredDown_nil _ _, fun _ _ => rfl⟩
    simp only [List.length_nil, Nat.mul_zero, Nat.add_zero]
    have h0 : BitVec.ofNat 64 0 = 0 := rfl
    have heq : updPc (BitVec.ofNat 64 pc)
        { updReg R_SP (st.regs R_SP - BitVec.ofNat 64 0) (updReg R_T1 (st.regs R_T1) st) with
          mem := st.mem } = st := by
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp only [h0, updPc, updReg]
        rw [show regs R_SP - (0 : BitVec 64) = regs R_SP by simp]
        have hpc' : BitVec.ofNat 64 pc = pc0 := hpc.symm
        rw [hpc']
        congr 1
        funext r
        split_ifs with h1 h2 <;> simp_all
    rw [heq]
    exact AsmRun.refl _ _ _
  | cons w rest ih =>
    simp only [List.length_cons] at hcode hrange hsp hsrc ⊢
    unfold emitPushWordsFrom at hcode
    rw [codeAt_append, codeAt_append] at hcode
    obtain ⟨⟨hcLoad, hcPush⟩, hcRest⟩ := hcode
    have hloadBytes : progBytesLen [.inst (.mem .load R_T1 (.addr baseReg (BitVec.ofInt 64 startOff)))] = 4 := by
      simp [progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    have hpushBytes : progBytesLen (emitPush R_T1) = 8 := by decide
    rw [hloadBytes] at hcPush
    rw [progBytesLen_append, hloadBytes, hpushBytes] at hcRest
    have h0 := hsrc 0 (by omega)
    simp only [Int.ofNat_zero, mul_zero, add_zero, List.getElem_cons_zero] at h0
    rcases h0 with ⟨hoff0, halign0, hdom0, hword0, _⟩
    -- Step 1: load `w` into `R_T1`
    have hrun1 := exec_load64 decls K st io pc R_T1 baseReg (BitVec.ofInt 64 startOff) w
      hok hpc hcLoad (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      (by decide) hbaseReg hoff0 halign0 hdom0 hword0
    let st1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg R_T1 w st)
    have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have hsp1_eq : st1.regs R_SP = st.regs R_SP := by simp [st1, updPc, updReg, R_SP, R_T1]
    have hsp1 : StackOk (st1.regs R_SP) ((rest.length + room) + 1) := by
      rw [hsp1_eq]
      rcases hsp with ⟨a, b, c⟩
      exact ⟨a, by omega, c⟩
    -- Step 2: push `R_T1` (= `w`) onto stack
    have hrun2 := exec_push decls K hadm st1 io (pc + 4) R_T1 (rest.length + room)
      hok1 rfl hcPush (pcExecRange_sub hrange (by omega) (by omega))
      (by decide) (by decide) hsp1
    let newSp := st.regs R_SP - 8
    have hnewSp_eq : st1.regs R_SP + BitVec.ofInt 64 (-8) = newSp := by
      dsimp only [newSp]
      rw [hsp1_eq, show BitVec.ofInt 64 (-8) = (-8 : BitVec 64) by decide, ← BitVec.sub_eq_add_neg]
    have ht1_eq : st1.regs R_T1 = w := by simp [st1, updPc, updReg]
    let st2 := updPc (BitVec.ofNat 64 (pc + 12))
      { updReg R_SP newSp st1 with mem := memWriteWord64 st.mem newSp w }
    have hrun12 : AsmRun (mkSubmission decls K) st io 3 st2 io := by
      have hst2_eq : updPc (BitVec.ofNat 64 (pc + 4 + 8))
          { updReg R_SP (st1.regs R_SP + BitVec.ofInt 64 (-8)) st1 with
            mem := memWriteWord64 st1.mem (st1.regs R_SP + BitVec.ofInt 64 (-8)) (st1.regs R_T1) } = st2 := by
        rw [hnewSp_eq, ht1_eq]; rfl
      dsimp only at hrun2
      rw [hst2_eq] at hrun2
      exact AsmRun.trans hrun1 hrun2
    have hsp_ge8 : 8 ≤ (st.regs R_SP).toNat := by
      rcases hsp with ⟨_, hlo, _⟩
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlo; omega
    have hnewSp_toNat : newSp.toNat = (st.regs R_SP).toNat - 8 := by
      simp only [newSp]
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]
      simp
    have hnewSp_hi : newSp.toNat + 8 < 2 ^ 64 := by
      rcases hsp with ⟨_, _, hhi⟩
      simp only [ramEnd, ramStart, ramSize] at hhi; omega
    have hnewSp_ge_src : sourceBase ≤ newSp.toNat := by
      rcases hsp with ⟨_, hlo, _⟩
      have hd := regions_disjoint
      simp only [heapStart] at hd; omega
    -- `st2` preserves code!
    have hcode_rest2 : CodeAt st2.mem st2.memDomain (pc + 12)
        (emitPushWordsFrom baseReg (startOff + step) step rest.length) := by
      have hrange_rest : PcExecRange (pc + 12) (12 * rest.length) :=
        pcExecRange_sub hrange (by omega) (by omega)
      have hlo_c : initialPc ≤ pc + 12 := by
        rcases hrange_rest with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · have : initialPc ≤ bootstrapAnchorPc := by decide
          omega
      have hhi_c : pc + 12 + progBytesLen (emitPushWordsFrom baseReg (startOff + step) step rest.length) ≤
          initialPc + codeSizeLimit := by
        rw [emitPushWordsFrom_bytes]
        rcases hrange_rest with ⟨_, b⟩ | ⟨_, b⟩
        · have : bootstrapAnchorPc - 4 * ffiOffset ≤ initialPc + codeSizeLimit := by decide
          omega
        · exact b
      apply codeAt_preserved_by_ram_write hlo_c hhi_c
      · change CodeAt st.mem st.memDomain (pc + 12) _
        simpa only [show pc + (4 + 8) = pc + 12 by omega] using hcRest
      · intro x hx
        exact memWriteWord64_preserves_lt hnewSp_ge_src hnewSp_hi hx
    have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have hsp2 : StackOk (st2.regs R_SP) (rest.length + room) := by
      simp only [st2, updPc, updReg, ↓reduceIte, StackOk, hnewSp_toNat]
      rcases hsp with ⟨a, b, c⟩
      exact ⟨by omega, by omega, by omega⟩
    have hbase2 : st2.regs baseReg = st.regs baseReg := by
      simp [st2, st1, updPc, updReg, hbaseNeSp, hbaseNeT1]
    -- Apply IH to `rest`
    obtain ⟨mem', t1', hrunRest, hwordsRest, hpresRest⟩ :=
      ih st2 (pc + 12) (startOff + step) room hok2 rfl hcode_rest2
        (pcExecRange_sub hrange (by omega) (by omega)) hsp2
        (by
          intro i hi
          have hi' := hsrc (i + 1) (by omega)
          simp only [List.getElem_cons_succ] at hi'
          have hoff_eq : startOff + step + step * (i : Int) = startOff + step * ((i + 1 : Nat) : Int) := by
            rw [Int.natCast_add, Int.natCast_one, Int.mul_add, Int.mul_one]; omega
          rw [hoff_eq, hbase2]
          rcases hi' with ⟨h1, h2, h3, h4, h5⟩
          refine ⟨h1, h2, h3, ?_, ?_⟩
          · apply wordStoredAt_congr h4
            intro b hb
            rcases h5 with hlo_a | hhi_a
            · exact memWriteWord64_preserves_lt (lo := (st.regs R_SP).toNat - 8)
                (by omega) hnewSp_hi (by
                  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
                  have hlt2 : (st.regs baseReg + BitVec.ofInt 64 (startOff + step * ((i + 1 : Nat) : Int))).toNat + b < 2 ^ 64 := by
                    have := (st.regs R_SP).isLt; omega
                  rw [Nat.mod_eq_of_lt hlt2]; omega)
            · exact memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat)
                (by omega) (by
                  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
                  have hlt2 : (st.regs baseReg + BitVec.ofInt 64 (startOff + step * ((i + 1 : Nat) : Int))).toNat + b < 2 ^ 64 := by
                    have := (st.regs baseReg + BitVec.ofInt 64 (startOff + step * ((i + 1 : Nat) : Int))).isLt
                    omega
                  rw [Nat.mod_eq_of_lt hlt2]; omega)
          · simp only [st2, updPc, updReg, ↓reduceIte, hnewSp_toNat]
            omega)
    -- Combine `hrun12` and `hrunRest`
    refine ⟨mem', t1', ?_, ?_, ?_⟩
    · have hcomb := AsmRun.trans hrun12 hrunRest
      have hst_final : updPc (BitVec.ofNat 64 (pc + 12 + 12 * rest.length))
          { updReg R_SP (st2.regs R_SP - BitVec.ofNat 64 (8 * rest.length))
              (updReg R_T1 t1' st2) with mem := mem' } =
          updPc (BitVec.ofNat 64 (pc + 12 * (rest.length + 1)))
          { updReg R_SP (st.regs R_SP - BitVec.ofNat 64 (8 * (rest.length + 1)))
              (updReg R_T1 t1' st) with mem := mem' } := by
        have hpc_eq : pc + 12 + 12 * rest.length = pc + 12 * (rest.length + 1) := by omega
        have hsp_eq' : st2.regs R_SP - BitVec.ofNat 64 (8 * rest.length) =
            st.regs R_SP - BitVec.ofNat 64 (8 * (rest.length + 1)) := by
          simp only [st2, updPc, updReg, ↓reduceIte, newSp]
          rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, BitVec.sub_sub, ← BitVec.ofNat_add]
          congr 2; omega
        rw [hpc_eq, hsp_eq']
        cases st with
        | mk regs fpRegs mem memDomain pc0 lr align be failed =>
          simp only [st2, st1, updPc, updReg]
          congr 1
          funext r
          split_ifs <;> rfl
      rw [hst_final] at hcomb
      simpa only [show 3 + 3 * rest.length = 3 * (rest.length + 1) by omega] using hcomb
    · -- `wordsStoredDown mem' (st.regs R_SP - 8) (w :: rest)`
      intro i hi
      cases i with
      | zero =>
        simp only [Nat.mul_zero, List.getElem_cons_zero]
        rw [show st.regs R_SP - 8 - BitVec.ofNat 64 0 = st.regs R_SP - 8 by simp]
        apply wordStoredAt_congr (wordStoredAt_memWriteWord64 st.mem newSp w)
        intro b hb
        apply hpresRest
        right
        simp only [st2, updPc, updReg, ↓reduceIte, hnewSp_toNat]
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega)]
        omega
      | succ k =>
        simp only [List.getElem_cons_succ]
        have hk := hwordsRest k (by simpa using hi)
        have haddr : st2.regs R_SP - 8 - BitVec.ofNat 64 (8 * k) =
            st.regs R_SP - 8 - BitVec.ofNat 64 (8 * (k + 1)) := by
          simp only [st2, updPc, updReg, ↓reduceIte, newSp]
          rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl,
            BitVec.sub_sub, BitVec.sub_sub, BitVec.sub_sub,
            ← BitVec.ofNat_add, ← BitVec.ofNat_add, ← BitVec.ofNat_add]
          congr 2; omega
        rwa [haddr] at hk
    · -- Memory preservation outside `[sp - 8*(rest.length+1), sp)`
      intro x hx
      have h1 : mem' x = st2.mem x := by
        apply hpresRest
        simp only [st2, updPc, updReg, ↓reduceIte, hnewSp_toNat]
        omega
      rw [h1]
      rcases hx with hlt | hge
      · exact memWriteWord64_preserves_lt (lo := (st.regs R_SP).toNat - 8) (by omega) hnewSp_hi (by omega)
      · exact memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat) (by omega) hge

end InitECandidate.Solver.PanDirect
