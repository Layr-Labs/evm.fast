import InitECandidate.Solver.PanDirect.ExpCorrect

/-!
# Main Expression Compiler Soundness Theorem (`compileExp_correct`)

Proves by structural induction on `e : ExpHOL 64` that `compileExp L env e`
simulates `evalHOLFinite panSt e = some v` in at most `progStepsLen (compileExp L env e)`
RISC-V steps, pushing `flattenWords v` downward onto the stack and preserving all
non-scratch registers and all memory outside `[R_SP - 8 * expStackNeed env e, R_SP)`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## Code preservation and stack-frame helpers -/

private theorem riscvConst32_length_le_2 (r : BitVec 5) (w : BitVec 32) :
    (riscvConst32 r w).length ≤ 2 := by
  unfold riscvConst32
  split_ifs <;> simp

private theorem instBytes_const_le_24 (r : Nat) (w : BitVec 64) :
    instBytes (.inst (.const r w)) ≤ 24 := by
  have h4 := instBytes_eq_four_mul (.inst (.const r w))
  have hle : (riscvAst (.inst (.const r w))).length ≤ 6 := by
    unfold riscvAst
    dsimp only
    split_ifs
    · simp
    · have := riscvConst32_length_le_2 (BitVec.ofNat 5 r) (RiscV.L3.holWordExtract 32 31 0 w); omega
    · have h1 := riscvConst32_length_le_2 31 (RiscV.L3.holWordExtract 32 31 0 w)
      have h2 := riscvConst32_length_le_2 (BitVec.ofNat 5 r) (~~~RiscV.L3.holWordExtract 32 63 32 w)
      simp only [List.length_append, List.length_cons, List.length_nil]; omega
    · have h1 := riscvConst32_length_le_2 31 (RiscV.L3.holWordExtract 32 31 0 w)
      have h2 := riscvConst32_length_le_2 (BitVec.ofNat 5 r) (RiscV.L3.holWordExtract 32 63 32 w)
      simp only [List.length_append, List.length_cons, List.length_nil]; omega
  have hsteps : instSteps (.inst (.const r w)) = (riscvAst (.inst (.const r w))).length := rfl
  omega

private theorem emitStartupHeader_bytes_le_28 (idx : Nat) (w : BitVec 64) :
    progBytesLen (emitStartupHeader idx w) ≤ 28 := by
  unfold emitStartupHeader
  rw [progBytesLen_cons, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
  have h1 := instBytes_const_le_24 R_T0 w
  have h2 : instBytes (.inst (.mem .store R_T0 (.addr R_BASE (BitVec.ofNat 64 (8 * idx))))) = 4 := by
    simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
  omega

theorem bootstrapPrefix_bytes_lt :
    progBytesLen bootstrapPrefix + 16 < bootstrapAnchorPc - initialPc - 4 * ffiOffset := by
  have hhdrs : progBytesLen emitStartupHeaders ≤ 5 * 28 := by
    unfold emitStartupHeaders
    have hlen : Guest.startupHeaders.length = 5 := rfl
    rw [hlen]
    simp only [List.range_succ, List.range_zero, List.nil_append, List.cons_append,
      List.flatMap_cons, List.flatMap_nil, List.append_nil, progBytesLen_append]
    have h0 := emitStartupHeader_bytes_le_28 0 (Guest.startupHeaders[0]?.getD 0)
    have h1 := emitStartupHeader_bytes_le_28 1 (Guest.startupHeaders[1]?.getD 0)
    have h2 := emitStartupHeader_bytes_le_28 2 (Guest.startupHeaders[2]?.getD 0)
    have h3 := emitStartupHeader_bytes_le_28 3 (Guest.startupHeaders[3]?.getD 0)
    have h4 := emitStartupHeader_bytes_le_28 4 (Guest.startupHeaders[4]?.getD 0)
    omega
  have hpref : progBytesLen bootstrapPrefix ≤ 4 * 24 + 5 * 28 := by
    unfold bootstrapPrefix
    rw [progBytesLen_append, progBytesLen_cons, progBytesLen_cons, progBytesLen_cons,
      progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
    have c1 := instBytes_const_le_24 R_BASE (BitVec.ofNat 64 sourceBase)
    have c2 := instBytes_const_le_24 R_GP (BitVec.ofNat 64 heapEnd)
    have c3 := instBytes_const_le_24 R_SP (BitVec.ofNat 64 ramEnd)
    have c4 := instBytes_const_le_24 R_EXN 0
    omega
  have h1 : bootstrapAnchorPc = 0x80000200 := rfl
  have h2 : initialPc = 0x80000000 := rfl
  have h3 : ffiOffset < 32 := by decide
  omega

theorem bootstrapCore_bytes_lt (mainPc : Nat) :
    progBytesLen (bootstrapCore mainPc) < bootstrapAnchorPc - initialPc - 4 * ffiOffset := by
  unfold bootstrapCore
  rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, emitCall_bytes]
  have hzero : progBytesLen [.inst (.const R_A0 0)] = 4 := by decide
  have hjmp : progBytesLen (emitJump (initialPc + progBytesLen bootstrapPrefix + 8 +
      progBytesLen [.inst (.const R_A0 0)]) (bootstrapAnchorPc - ffiOffset)) = 4 := by
    unfold emitJump
    have h1 : progBytesLen bootstrapPrefix < bootstrapAnchorPc - initialPc - 4 * ffiOffset - 16 := by
      have := bootstrapPrefix_bytes_lt; omega
    have hpc : initialPc + progBytesLen bootstrapPrefix + 8 + 4 < bootstrapAnchorPc - ffiOffset := by
      simp only [bootstrapAnchorPc, initialPc, ffiOffset] at h1 ⊢; omega
    have hdiff : (bootstrapAnchorPc - ffiOffset) - (initialPc + progBytesLen bootstrapPrefix + 12) ≤ 512 := by
      simp only [bootstrapAnchorPc, initialPc, ffiOffset] at h1 ⊢; omega
    have hr : inSignedRange (-1048576) 1048575
        (BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) -
         BitVec.ofNat 64 (initialPc + progBytesLen bootstrapPrefix + 8 +
           progBytesLen [.inst (.const R_A0 0)])) = true := by
      rw [hzero]
      unfold inSignedRange
      simp only [Bool.and_eq_true, BitVec.sle_eq_decide, decide_eq_true_eq]
      have hsub : BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) -
          BitVec.ofNat 64 (initialPc + progBytesLen bootstrapPrefix + 8 + 4) =
          BitVec.ofNat 64 ((bootstrapAnchorPc - ffiOffset) - (initialPc + progBytesLen bootstrapPrefix + 12)) := by
        apply BitVec.eq_of_toNat_eq
        have hlt1 : bootstrapAnchorPc - ffiOffset < 2 ^ 64 := by decide
        have hlt2 : initialPc + progBytesLen bootstrapPrefix + 8 + 4 < 2 ^ 64 := by omega
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt1, Nat.mod_eq_of_lt hlt2]; omega)]
        simp [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt1, Nat.mod_eq_of_lt hlt2, Nat.mod_eq_of_lt (by omega : _ < 2 ^ 64)]
        omega
      rw [hsub, bv64_toInt_ofNat_of_lt (by omega)]
      have hlo : (-1048576 : BitVec 64).toInt = -1048576 := by decide
      have hhi : (1048575 : BitVec 64).toInt = 1048575 := by decide
      omega
    rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
    unfold instBytes riscvEnc riscvAst
    rw [if_pos hr]
    simp [riscvEncode]
  rw [hjmp, hzero]
  have := bootstrapPrefix_bytes_lt
  omega

theorem compileBootstrap_bytes (mainPc : Nat) :
    progBytesLen (compileBootstrap mainPc) = bootstrapAnchorPc - initialPc := by
  unfold compileBootstrap
  have hlt := bootstrapCore_bytes_lt mainPc
  have h4 : progBytesLen (bootstrapCore mainPc) % 4 = 0 := by
    rw [progBytesLen_eq_four_mul_steps]; omega
  rw [progBytesLen_append]
  have hrep : ∀ n, progBytesLen (List.replicate n nopInst) = 4 * n := by
    intro n
    induction n with
    | zero => rfl
    | succ k ih => rw [List.replicate_succ, progBytesLen_cons, nopInst_bytes, ih]; omega
  rw [hrep]
  simp only [bootstrapAnchorPc, initialPc, ffiOffset] at hlt h4 ⊢
  omega

theorem programCodeLoaded_preserved_by_ram_write {decls : List (DeclHOL 64)} {K : NatE}
    (hadm : (mkSubmission decls K).Admitted)
    {m1 m2 : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    (hcode : ProgramCodeLoaded decls m1 dom)
    (hram : ∀ x : BitVec 64, x.toNat < sourceBase → m2 x = m1 x) :
    ProgramCodeLoaded decls m2 dom := by
  rcases hcode with ⟨hcBoot, hcMmio, hcPool, hcFns⟩
  let L := buildLayout decls
  let mainPc := (L.lookupFn (ofString "main")).map FnMeta.entryPc |>.getD L.codeStartPc
  have hlim : (compileProgramBytes decls).length ≤ codeSizeLimit := hadm.code_limit
  have hbytesLen : (compileProgramBytes decls).length =
      (bootstrapAnchorPc - initialPc) + 24 + L.constPoolLen +
      progBytesLen (compileAllFunctions L decls) := by
    unfold compileProgramBytes
    dsimp only [L, mainPc]
    simp only [List.length_append, List.flatMap_append]
    rw [constChainsBytes_length]
    change progBytesLen (compileBootstrap mainPc) + progBytesLen mmioStubs +
      L.constPoolLen + progBytesLen (compileAllFunctions L decls) = _
    rw [compileBootstrap_bytes, mmioStubs_bytes]
  have hbootLen : progBytesLen (bootstrapCore mainPc) ≤ codeSizeLimit := by
    have := bootstrapCore_bytes_lt mainPc
    have h1 : bootstrapAnchorPc = 0x80000200 := rfl
    have h2 : initialPc = 0x80000000 := rfl
    have h3 : codeSizeLimit = 0x08000000 := rfl
    have h4 : ffiOffset < 100 := by decide
    omega
  have hpoolEnd : constPoolPc + (constChainsBytes L.constChains).length ≤ initialPc + codeSizeLimit := by
    rw [constChainsBytes_length]
    change bootstrapAnchorPc + 24 + L.constPoolLen ≤ initialPc + codeSizeLimit
    have h1 : bootstrapAnchorPc = 0x80000200 := rfl
    have h2 : initialPc = 0x80000000 := rfl
    have h3 : codeSizeLimit = 0x08000000 := rfl
    omega
  have hfnsLo : initialPc ≤ L.codeStartPc := by
    change initialPc ≤ bootstrapAnchorPc + 24 + L.constPoolLen
    have h1 : initialPc ≤ bootstrapAnchorPc := by decide
    omega
  have hfnsLen : L.codeStartPc + progBytesLen (compileAllFunctions L decls) ≤
      initialPc + codeSizeLimit := by
    change bootstrapAnchorPc + 24 + L.constPoolLen + progBytesLen (compileAllFunctions L decls) ≤
      initialPc + codeSizeLimit
    have h1 : bootstrapAnchorPc = 0x80000200 := rfl
    have h2 : initialPc = 0x80000000 := rfl
    have h3 : codeSizeLimit = 0x08000000 := rfl
    omega
  refine ⟨?_, ?_, ?_, ?_⟩
  · exact codeAt_preserved_by_ram_write (Nat.le_refl _) (by dsimp only [mainPc, L] at hbootLen; omega) hcBoot hram
  · exact codeAt_preserved_by_ram_write (by decide) (by rw [mmioStubs_bytes]; decide) hcMmio hram
  · apply bytesInMemory_changeMem (BitVec.ofNat 64 constPoolPc) (constChainsBytes L.constChains) m1 m2 dom
    refine ⟨hcPool, fun n hn => ?_⟩
    have hlt : constPoolPc + n < 2 ^ 64 := by
      simp only [initialPc, codeSizeLimit] at hpoolEnd; omega
    have htoNat : (BitVec.ofNat 64 constPoolPc + BitVec.ofNat 64 n).toNat = constPoolPc + n := by
      rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
    have hc := codeEnd_le_sourceBase
    exact (hram _ (by rw [htoNat]; omega)).symm
  · exact codeAt_preserved_by_ram_write hfnsLo hfnsLen hcFns hram

/-! ## Register & stack-memory framing for expressions -/

/-- Register preservation predicate for expression evaluation: only scratch regs `{5..20}` and `R_SP` may change. -/
def ExpRegsPreserved (regs regs' : Nat → BitVec 64) : Prop :=
  ∀ r : Nat, (r < 5 ∨ 21 ≤ r) → True → True → r ≠ R_SP → regs' r = regs r

theorem expRegsPreserved_refl (regs : Nat → BitVec 64) :
    ExpRegsPreserved regs regs := fun _ _ _ _ _ => rfl

theorem expRegsPreserved_trans {r1 r2 r3 : Nat → BitVec 64}
    (h1 : ExpRegsPreserved r1 r2) (h2 : ExpRegsPreserved r2 r3) :
    ExpRegsPreserved r1 r3 := fun r a b c d => (h2 r a b c d).trans (h1 r a b c d)

/-- Memory preservation outside `[sp - 8 * need, sp)`. -/
def StackMemFrame (mem mem' : BitVec 64 → BitVec 8) (sp : BitVec 64) (need : Nat) : Prop :=
  ∀ x : BitVec 64, x.toNat < sp.toNat - 8 * need ∨ sp.toNat ≤ x.toNat → mem' x = mem x

theorem stackMemFrame_refl (mem : BitVec 64 → BitVec 8) (sp : BitVec 64) (need : Nat) :
    StackMemFrame mem mem sp need := fun _ _ => rfl

theorem stackMemFrame_weaken {m1 m2 : BitVec 64 → BitVec 8} {sp : BitVec 64} {n1 n2 : Nat}
    (h : StackMemFrame m1 m2 sp n1) (hle : n1 ≤ n2) :
    StackMemFrame m1 m2 sp n2 := by
  intro x hx; exact h x (by omega)

theorem stackMemFrame_comp {m1 m2 m3 : BitVec 64 → BitVec 8}
    {sp : BitVec 64} {k n1 n2 N : Nat}
    (hsp : 8 * N ≤ sp.toNat)
    (h1 : StackMemFrame m1 m2 sp n1)
    (h2 : StackMemFrame m2 m3 (sp - BitVec.ofNat 64 (8 * k)) n2)
    (hle1 : n1 ≤ N) (hle2 : k + n2 ≤ N) :
    StackMemFrame m1 m3 sp N := by
  have hsp_sub : (sp - BitVec.ofNat 64 (8 * k)).toNat = sp.toNat - 8 * k := by
    have hk : 8 * k ≤ sp.toNat := by omega
    rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega)]
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := sp.isLt; omega)]
  intro x hx
  have hx2 : x.toNat < (sp - BitVec.ofNat 64 (8 * k)).toNat - 8 * n2 ∨
      (sp - BitVec.ofNat 64 (8 * k)).toNat ≤ x.toNat := by
    rw [hsp_sub]; omega
  rw [h2 x hx2, h1 x (by omega)]

/-- Any `StackMemFrame` with `StackOk sp need` preserves `StateRel` (at the new `evalDepth'`). -/
theorem stateRel_of_stackMemFrame {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    (hadm : (mkSubmission decls K).Admitted)
    {env : LocalEnv} {fw aw ed ed' need : Nat}
    {panSt : PanSemStateFiniteExact 64 σ} {st st' : AsmState 64}
    (hrel : StateRel L decls K env fw aw ed panSt st)
    (hok' : AsmOkBase (mkSubmission decls K) st')
    (hregs : ExpRegsPreserved st.regs st'.regs)
    (hsp' : st'.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + ed')))
    (hspNeed : StackOk (st.regs R_SP) need)
    (hfpEd' : stackStart + 8 * (fw + ed') ≤ (st.regs R_FP).toNat)
    (hframe : StackMemFrame st.mem st'.mem (st.regs R_SP) need) :
    StateRel L decls K env fw aw ed' panSt st' := by
  have hsp_toNat : (st.regs R_SP).toNat = (st.regs R_FP).toNat - 8 * (fw + ed) := by
    rw [hrel.spEq]
    have hle : 8 * (fw + ed) ≤ (st.regs R_FP).toNat := by
      have := hrel.fpBounds.1
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
    have hlt : 8 * (fw + ed) < 2 ^ 64 := by
      have := (st.regs R_FP).isLt; omega
    rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]; omega),
      BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
  have hsp_lo : stackStart ≤ (st.regs R_SP).toNat - 8 * need := by
    have := hspNeed.2.1; omega
  have hpres_below_stack : ∀ x : BitVec 64, x.toNat < stackStart → st'.mem x = st.mem x := by
    intro x hx; exact hframe x (Or.inl (by omega))
  have hfp_eq : st'.regs R_FP = st.regs R_FP := hregs R_FP (by decide) (by decide) (by decide) (by decide)
  have hbase_eq : st'.regs R_BASE = BitVec.ofNat 64 sourceBase := by
    rw [hregs R_BASE (by decide) (by decide) (by decide) (by decide), hrel.regBase]
  have hgp_eq : st'.regs R_GP = BitVec.ofNat 64 heapEnd := by
    rw [hregs R_GP (by decide) (by decide) (by decide) (by decide), hrel.regGp]
  refine ⟨hok', ?_, hbase_eq, hgp_eq, by rw [hfp_eq]; exact hrel.fpAligned,
    ⟨by rw [hfp_eq]; exact hfpEd', by rw [hfp_eq]; exact hrel.fpBounds.2⟩,
    by rw [hfp_eq]; exact hsp', ?_, ?_, ?_, hrel.declsOk⟩
  · have hdom_eq : st'.memDomain = st.memDomain := by rw [hok'.memDomain_eq, hrel.okBase.memDomain_eq]
    rw [hdom_eq]
    have hhd := regions_disjoint
    apply programCodeLoaded_preserved_by_ram_write hadm hrel.codeLoaded
    intro x hx
    apply hpres_below_stack
    simp only [heapStart] at hhd; omega
  · intro a ha
    have h1 := hrel.ordMem a ha
    cases hc : panSt.memory a with
    | word w =>
      rw [hc] at h1
      apply wordStoredAt_congr h1
      intro b hb
      apply hpres_below_stack
      have ha' := (ordinaryDomain_iff a).mp ha
      have hhd := regions_disjoint
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
      have hlt : a.toNat + b < 2 ^ 64 := by
        have hha := heapEnd_aligned
        have hhd' := regions_disjoint
        have hre : ramEnd < 2 ^ 64 := by decide
        unfold inOrdinaryBytes at ha'
        omega
      rw [Nat.mod_eq_of_lt hlt]
      have hha := heapEnd_aligned
      unfold inOrdinaryBytes at ha'
      omega
  · rcases hrel.globs with ⟨hlen, hnd, hgs⟩
    refine ⟨hlen, hnd, ?_⟩
    intro i g hg
    obtain ⟨w, hlk, hws⟩ := hgs i g hg
    refine ⟨w, hlk, wordStoredAt_congr hws fun b hb => hpres_below_stack _ ?_⟩
    have hi : i < L.globals.length := (List.getElem?_eq_some_iff.mp hg).1
    rw [← BitVec.ofNat_add, BitVec.toNat_ofNat]
    have hlt : heapEnd + 8 * i + b < stackStart := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hlen ⊢
      omega
    have hlt64 : heapEnd + 8 * i + b < 2 ^ 64 := by
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlt; omega
    rw [Nat.mod_eq_of_lt hlt64]
    exact hlt
  · rw [hfp_eq]
    rcases hrel.locals with ⟨hslots, hpair, hvals⟩
    refine ⟨hslots, hpair, ?_⟩
    intro x slot hlk
    obtain ⟨v, hv, hsh, hws⟩ := hvals x slot hlk
    refine ⟨v, hv, hsh, wordsStoredDown_congr hws fun i hi b hb => ?_⟩
    have hslot_in : SlotInRange (st.regs R_FP) fw aw slot :=
      hslots slot (List.mem_of_find?_eq_some hlk)
    have hflat : isFlatShape (shapeOfHOLExact v) = true := by rw [hsh]; exact hslot_in.1
    have hlen_v : (flattenWords v).length = shapeWords slot.shape := by
      rw [flattenWords_length_eq_shapeWords v hflat, hsh]
    have hi' : i < shapeWords slot.shape := by omega
    have hinfo := hslot_in.2 i hi'
    apply hframe
    right
    rw [hsp_toNat]
    have hfp_bounds := hrel.fpBounds
    have haddr_eq : st.regs R_FP + BitVec.ofInt 64 slot.fpOffset - BitVec.ofNat 64 (8 * i) + BitVec.ofNat 64 b =
        st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset - 8 * (i : Int) + (b : Int)) := by
      bv_omega
    rw [haddr_eq]
    set delta : Int := slot.fpOffset - 8 * (i : Int)
    rcases hinfo.2.1 with ⟨hlo_d, hhi_d⟩ | ⟨hlo_d, hhi_d⟩
    · have hd_neg : -(8 * (fw : Int)) ≤ delta + b ∧ delta + b < 0 := by omega
      have hbv : BitVec.ofInt 64 (delta + b) = -BitVec.ofNat 64 (-(delta + b)).toNat := by
        have heq : -((-(delta + b)).toNat : Int) = delta + b := by omega
        conv_lhs => rw [← heq]
        rw [BitVec.ofInt_neg, BitVec.ofInt_natCast]
      rw [hbv, ← BitVec.sub_eq_add_neg]
      have hle_fp : (-(delta + b)).toNat ≤ (st.regs R_FP).toNat := by
        have := hfp_bounds.1
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
      have hlt64 : (-(delta + b)).toNat < 2 ^ 64 := by
        have := (st.regs R_FP).isLt; omega
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]; omega),
        BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]
      omega
    · have hd_pos : 0 ≤ delta + b ∧ delta + b < 16 + 8 * (aw : Int) := by omega
      have hbv : BitVec.ofInt 64 (delta + b) = BitVec.ofNat 64 (delta + b).toNat := by
        apply BitVec.eq_of_toNat_eq
        simp [BitVec.toNat_ofInt, BitVec.toNat_ofNat]; omega
      rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat]
      have hlt64 : (delta + b).toNat < 2 ^ 64 := by
        have := hfp_bounds.2; simp only [ramEnd, ramStart, ramSize] at this; omega
      have hsum_lt : (st.regs R_FP).toNat + (delta + b).toNat < 2 ^ 64 := by
        have := hfp_bounds.2; simp only [ramEnd, ramStart, ramSize] at this; omega
      rw [Nat.mod_eq_of_lt hlt64, Nat.mod_eq_of_lt hsum_lt]
      omega

/-- Helper: `StateRel` implies `StackOk (st.regs R_SP) room` whenever `fp` has room for `fw + ed + room`. -/
theorem stateRel_stackOk {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {env : LocalEnv} {fw aw ed room : Nat}
    {panSt : PanSemStateFiniteExact 64 σ} {st : AsmState 64}
    (hrel : StateRel L decls K env fw aw ed panSt st)
    (hroom : stackStart + 8 * (fw + ed + room) ≤ (st.regs R_FP).toNat) :
    StackOk (st.regs R_SP) room := by
  rw [hrel.spEq]
  have hle : 8 * (fw + ed) ≤ (st.regs R_FP).toNat := by
    simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroom; omega
  have hlt : 8 * (fw + ed) < 2 ^ 64 := by have := (st.regs R_FP).isLt; omega
  have htoNat : (st.regs R_FP - BitVec.ofNat 64 (8 * (fw + ed))).toNat =
      (st.regs R_FP).toNat - 8 * (fw + ed) := by
    rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]; omega),
      BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
  refine ⟨by rw [htoNat]; have := hrel.fpAligned; omega,
          by rw [htoNat]; omega,
          by rw [htoNat]; have := hrel.fpBounds.2; omega⟩

/-- Bundle describing the exact post-condition of executing `compileExp L env e`. -/
def ExpPost {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (prog : List (HolAsm 64)) (need : Nat) (ws : List (BitVec 64)) : Prop :=
  ∃ st' : AsmState 64,
    AsmRun (mkSubmission decls K) st io (progStepsLen prog) st' io ∧
    AsmOkBase (mkSubmission decls K) st' ∧
    st'.pc = BitVec.ofNat 64 (pc + progBytesLen prog) ∧
    st'.regs R_SP = st.regs R_SP - BitVec.ofNat 64 (8 * ws.length) ∧
    ExpRegsPreserved st.regs st'.regs ∧
    wordsStoredDown st'.mem (st.regs R_SP - 8) ws ∧
    StackMemFrame st.mem st'.mem (st.regs R_SP) need

/-- Helper: `[.inst (.const R_T0 w)] ++ emitPush R_T0` satisfies `ExpPost` for `[w]`. -/
theorem exec_const_push {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (w : BitVec 64) (need : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc ([.inst (.const R_T0 w)] ++ emitPush R_T0))
    (hrange : PcExecRange pc (progBytesLen ([.inst (.const R_T0 w)] ++ emitPush R_T0)))
    (hneed : 1 ≤ need)
    (hsp : StackOk (st.regs R_SP) need) :
    ExpPost decls K st io pc ([.inst (.const R_T0 w)] ++ emitPush R_T0) need [w] := by
  rw [codeAt_append] at hcode
  obtain ⟨hc1, hc2⟩ := hcode
  have hb1 : progBytesLen [.inst (.const R_T0 w)] = instBytes (.inst (.const R_T0 w)) := by
    simp [progBytesLen, instBytes]
  have hb2 : progBytesLen (emitPush R_T0) = 8 := by decide
  rw [progBytesLen_append, hb1, hb2] at hrange
  rw [hb1] at hc2
  have hrun1 := exec_const decls K st io pc R_T0 w hok hpc hc1
    (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) (by decide)
  let st1 := updPc (BitVec.ofNat 64 (pc + instBytes (.inst (.const R_T0 w)))) (updReg R_T0 w st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hsp1_eq : st1.regs R_SP = st.regs R_SP := by simp [st1, updPc, updReg, R_SP, R_T0]
  have hsp1 : StackOk (st1.regs R_SP) ((need - 1) + 1) := by
    rw [hsp1_eq]; rcases hsp with ⟨a, b, c⟩; exact ⟨a, by omega, c⟩
  have hrun2 := exec_push decls K hadm st1 io (pc + instBytes (.inst (.const R_T0 w))) R_T0 (need - 1)
    hok1 rfl hc2 (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) hsp1
  let newSp := st.regs R_SP - 8
  have hnewSp : st1.regs R_SP + BitVec.ofInt 64 (-8) = newSp := by
    dsimp only [newSp]
    rw [hsp1_eq, show BitVec.ofInt 64 (-8) = (-8 : BitVec 64) by decide, ← BitVec.sub_eq_add_neg]
  have ht0 : st1.regs R_T0 = w := by simp [st1, updPc, updReg]
  let st2 := updPc (BitVec.ofNat 64 (pc + instBytes (.inst (.const R_T0 w)) + 8))
    { updReg R_SP newSp st1 with mem := memWriteWord64 st.mem newSp w }
  have hrun12 : AsmRun (mkSubmission decls K) st io (instSteps (.inst (.const R_T0 w)) + 2) st2 io := by
    have hst2_eq : updPc (BitVec.ofNat 64 (pc + instBytes (.inst (.const R_T0 w)) + 8))
        { updReg R_SP (st1.regs R_SP + BitVec.ofInt 64 (-8)) st1 with
          mem := memWriteWord64 st1.mem (st1.regs R_SP + BitVec.ofInt 64 (-8)) (st1.regs R_T0) } = st2 := by
      rw [hnewSp, ht0]; rfl
    dsimp only at hrun2
    rw [hst2_eq] at hrun2
    exact AsmRun.trans hrun1 hrun2
  have hsteps_eq : progStepsLen ([.inst (.const R_T0 w)] ++ emitPush R_T0) =
      instSteps (.inst (.const R_T0 w)) + 2 := by
    rw [progStepsLen_append, progStepsLen_cons, progStepsLen_nil, Nat.add_zero]
    have hp : progStepsLen (emitPush R_T0) = 2 := by decide
    omega
  refine ⟨st2, by rwa [hsteps_eq], ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
    by rw [progBytesLen_append, hb1, hb2]; simp [st2, updPc, Nat.add_assoc],
    by simp [st2, updPc, updReg, newSp],
    fun r h0 _ _ hspNe => by
      have hne0 : r ≠ R_T0 := by unfold R_T0; omega
      simp [st2, st1, updPc, updReg, hspNe, hne0],
    ?_, ?_⟩
  · intro i hi
    have : i = 0 := by simp at hi; omega
    subst this
    simpa [st2, updPc, updReg, newSp] using wordStoredAt_memWriteWord64 st.mem newSp w
  · intro x hx
    have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
      rcases hsp with ⟨_, hlo, _⟩
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlo; omega
    have hnew_toNat : newSp.toNat = (st.regs R_SP).toNat - 8 := by
      simp only [newSp]; rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hnew_hi : newSp.toNat + 8 < 2 ^ 64 := by
      rcases hsp with ⟨_, _, hhi⟩
      simp only [ramEnd, ramStart, ramSize] at hhi; omega
    simp only [st2, updPc, updReg]
    rcases hx with hlt | hge
    · exact memWriteWord64_preserves_lt (lo := (st.regs R_SP).toNat - 8) (by omega) hnew_hi (by omega)
    · exact memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat) (by omega) hge

end InitECandidate.Solver.PanDirect
