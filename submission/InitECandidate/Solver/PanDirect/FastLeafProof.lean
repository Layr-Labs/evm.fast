import InitECandidate.Solver.PanDirect.StmtComp

/-!
# Soundness of Register-Allocating Straight-Line Leaf Compiler (`FastLeafProof.lean`)

Proves `fastCompileBody_correct`: for any function satisfying `canFastLeaf params body = true`,
executing `fastCompileBody params bodyPc epiPc body` from a prologue-entered `StateRel`
produces the exact `StmtPost` expected by `StmtCall.exec_call_body_step` within
`fastBodySteps params body` RISC-V steps.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false
set_option linter.style.haveILetI false

/-! ## 1. Register, Scratch, and BinOp Helpers -/

theorem fastSlotReg_props {k r : Nat} (h : fastSlotReg k = some r) :
    regValid r = true ∧ r ≠ R_SP ∧ r ≠ R_FP ∧ r ≠ R_GP ∧ r ≠ R_BASE ∧ (r < 5 ∨ 9 ≤ r) := by
  unfold fastSlotReg at h
  split at h <;> cases h <;> decide

theorem fastSlotReg_inj {k1 k2 r : Nat}
    (h1 : fastSlotReg k1 = some r) (h2 : fastSlotReg k2 = some r) : k1 = k2 := by
  unfold fastSlotReg at h1 h2
  split at h1 <;> cases h1 <;> (split at h2 <;> simp at h2 ⊢)

theorem fastScratchReg_props {s : Nat} (hs : s < 4) :
    regValid (fastScratchReg s) = true ∧
    fastScratchReg s ≠ R_SP ∧ fastScratchReg s ≠ R_FP ∧
    fastScratchReg s ≠ R_GP ∧ fastScratchReg s ≠ R_BASE := by
  have h4 : s = 0 ∨ s = 1 ∨ s = 2 ∨ s = 3 := by omega
  rcases h4 with rfl | rfl | rfl | rfl <;> decide

theorem fastDstOk_props {dst sidx : Nat} (h : fastDstOk dst sidx = true) :
    regValid dst = true ∧ dst ≠ R_SP ∧ dst ≠ R_FP ∧ dst ≠ R_GP ∧ dst ≠ R_BASE ∧
    (∀ k : Nat, sidx ≤ k → k < 4 → dst ≠ fastScratchReg k) := by
  simp only [fastDstOk, Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, decide_eq_true_eq] at h
  obtain ⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩ := h
  refine ⟨h1, h2, h3, h4, h5, fun k hk1 hk2 => ?_⟩
  unfold fastScratchReg
  rcases h6 with hlt | hge <;> omega

theorem fastDstOk_of_slotReg {k r sidx : Nat} (h : fastSlotReg k = some r) :
    fastDstOk r sidx = true := by
  obtain ⟨h1, h2, h3, h4, h5, h6⟩ := fastSlotReg_props h
  simp only [fastDstOk, Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, decide_eq_true_eq]
  exact ⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, by rcases h6 with hlt | hge; exact Or.inl (by omega); exact Or.inr hge⟩

theorem fastDstOk_of_scratch {s : Nat} (hs : s < 4) :
    fastDstOk (fastScratchReg s) (s + 1) = true := by
  obtain ⟨h1, h2, h3, h4, h5⟩ := fastScratchReg_props hs
  simp only [fastDstOk, Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, decide_eq_true_eq]
  exact ⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, Or.inl (by unfold fastScratchReg; omega)⟩

theorem fastScratchReg_bounds {k : Nat} (hk : k < 4) :
    5 ≤ fastScratchReg k ∧ fastScratchReg k < 9 := by
  unfold fastScratchReg; omega

theorem instSteps_const_eq_fastConstSteps (r : Nat) (w : BitVec 64) :
    instSteps (.inst (.const r w)) = fastConstSteps w := by
  unfold fastConstSteps instSteps riscvAst; dsimp only
  have hr32 : ∀ reg i, (riscvConst32 reg i).length = 2 := fun reg i => by
    unfold riscvConst32; split_ifs <;> rfl
  split_ifs <;> simp [hr32]

theorem instSteps_shift_imm (sh : Flapjack.Shift) (rd rs : Nat) (k : BitVec 64) :
    instSteps (.inst (.arith (.shift sh rd rs (.imm k)))) =
      (match sh with | .ror => 3 | _ => 1) := by
  cases sh <;> rfl

theorem instBytes_shift_imm (sh : Flapjack.Shift) (rd rs : Nat) (k : BitVec 64) :
    instBytes (.inst (.arith (.shift sh rd rs (.imm k)))) =
      4 * (match sh with | .ror => 3 | _ => 1) := by
  rw [instBytes_eq_four_mul, instSteps_shift_imm]

/-- Register preservation predicate for `fastCompileExp env dst sidx`:
every register other than `dst` and scratch registers `{5+k | sidx ≤ k < 4}` is untouched. -/
def PresRegs (dst sidx : Nat) (st st' : AsmState 64) : Prop :=
  ∀ r : Nat, r ≠ dst → (∀ k : Nat, sidx ≤ k → k < 4 → r ≠ fastScratchReg k) →
    st'.regs r = st.regs r

theorem presRegs_refl (dst sidx : Nat) (st : AsmState 64) : PresRegs dst sidx st st :=
  fun _ _ _ => rfl

theorem presRegs_trans {dst sidx : Nat} {s1 s2 s3 : AsmState 64}
    (h12 : PresRegs dst sidx s1 s2) (h23 : PresRegs dst sidx s2 s3) :
    PresRegs dst sidx s1 s3 :=
  fun r h1 h2 => (h23 r h1 h2).trans (h12 r h1 h2)

theorem presRegs_updReg_dst {dst sidx : Nat} {st : AsmState 64} (pc' w : BitVec 64) :
    PresRegs dst sidx st (updPc pc' (updReg dst w st)) :=
  fun r hne _ => by simp [updPc, updReg, hne]

theorem presRegs_updReg_scratch {dst sidx k : Nat} {st : AsmState 64}
    (hk1 : sidx ≤ k) (hk2 : k < 4) (pc' w : BitVec 64) :
    PresRegs dst sidx st (updPc pc' (updReg (fastScratchReg k) w st)) :=
  fun r _ hne => by simp [updPc, updReg, hne k hk1 hk2]

theorem presRegs_weaken_scratch {dst sidx k : Nat} {s1 s2 : AsmState 64}
    (hk1 : sidx ≤ k) (hk2 : k < 4)
    (h : PresRegs (fastScratchReg k) (k + 1) s1 s2) :
    PresRegs dst sidx s1 s2 := by
  intro r _ hscr
  exact h r (hscr k hk1 hk2) (fun j hj1 hj2 => hscr j (by omega) hj2)

theorem presRegs_of_ge {dst sidx sidx' : Nat} {s1 s2 : AsmState 64}
    (hle : sidx ≤ sidx') (h : PresRegs dst sidx' s1 s2) :
    PresRegs dst sidx s1 s2 :=
  fun r h1 h2 => h r h1 (fun k hk1 hk2 => h2 k (by omega) hk2)

def evalBinOp64 : BinOp → BitVec 64 → BitVec 64 → BitVec 64
  | .add => (· + ·)
  | .sub => (· - ·)
  | .and => (· &&& ·)
  | .or  => (· ||| ·)
  | .xor => (· ^^^ ·)

theorem binopUpd_eq_updReg (rd : Nat) (bop : BinOp) (w1 w2 : BitVec 64) (st : AsmState 64) :
    binopUpd rd bop w1 w2 st = updReg rd (evalBinOp64 bop w1 w2) st := by
  cases bop <;> rfl

theorem evalBinOp64_comm {bop : BinOp} (hc : isCommutativeBinOp bop = true) (a b : BitVec 64) :
    evalBinOp64 bop a b = evalBinOp64 bop b a := by
  cases bop with
  | add => exact BitVec.add_comm a b
  | and => exact BitVec.and_comm a b
  | or => exact BitVec.or_comm a b
  | xor => exact BitVec.xor_comm a b
  | sub => simp [isCommutativeBinOp] at hc

theorem evalBinOp64_assoc {bop : BinOp} (hc : isCommutativeBinOp bop = true) (a b c : BitVec 64) :
    evalBinOp64 bop (evalBinOp64 bop a b) c = evalBinOp64 bop a (evalBinOp64 bop b c) := by
  cases bop with
  | add => exact BitVec.add_assoc a b c
  | and => exact BitVec.and_assoc a b c
  | or => exact BitVec.or_assoc a b c
  | xor => exact BitVec.xor_assoc a b c
  | sub => simp [isCommutativeBinOp] at hc

private theorem bv_and_not0 (w : BitVec 64) : w &&& ~~~(0 : BitVec 64) = w := by
  rw [show ~~~(0 : BitVec 64) = BitVec.allOnes 64 by decide]
  exact BitVec.and_allOnes

private theorem bv_or_zero (w : BitVec 64) : w ||| (0 : BitVec 64) = w :=
  BitVec.or_zero

private theorem bv_xor_zero (w : BitVec 64) : w ^^^ (0 : BitVec 64) = w :=
  BitVec.xor_zero

theorem wordOpHOL_one (bop : BinOp) (hc : isCommutativeBinOp bop = true) (w : BitVec 64) :
    wordOpHOL bop [w] = some w := by
  cases bop with
  | add => simp [wordOpHOL, wordOp]
  | and =>
    simp only [wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil, Option.some.injEq]
    exact bv_and_not0 w
  | or =>
    simp only [wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil, Option.some.injEq]
    exact bv_or_zero w
  | xor =>
    simp only [wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil, Option.some.injEq]
    exact bv_xor_zero w
  | sub => simp [isCommutativeBinOp] at hc

theorem wordOpHOL_two (bop : BinOp) (w1 w2 : BitVec 64) :
    wordOpHOL bop [w1, w2] = some (evalBinOp64 bop w1 w2) := by
  cases bop with
  | add => simp [wordOpHOL, wordOp, evalBinOp64]
  | sub => simp [wordOpHOL, wordOp, evalBinOp64]
  | and =>
    simp only [wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil, Option.some.injEq, evalBinOp64]
    exact congrArg (w1 &&& ·) (bv_and_not0 w2)
  | or =>
    simp only [wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil, Option.some.injEq, evalBinOp64]
    exact congrArg (w1 ||| ·) (bv_or_zero w2)
  | xor =>
    simp only [wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil, Option.some.injEq, evalBinOp64]
    exact congrArg (w1 ^^^ ·) (bv_xor_zero w2)

theorem wordOpHOL_foldl_eq {bop : BinOp} (hc : isCommutativeBinOp bop = true)
    (w0 : BitVec 64) (ws : List (BitVec 64)) :
    wordOpHOL bop (w0 :: ws) = some (ws.foldl (evalBinOp64 bop) w0) := by
  have hfold : ∀ (acc : BitVec 64) (xs : List (BitVec 64)),
      xs.foldl (evalBinOp64 bop) acc =
        evalBinOp64 bop acc (match bop with
          | .add => xs.foldr (· + ·) 0
          | .and => xs.foldr (· &&& ·) (~~~0)
          | .or  => xs.foldr (· ||| ·) 0
          | .xor => xs.foldr (· ^^^ ·) 0
          | .sub => 0) := by
    intro acc xs
    induction xs generalizing acc with
    | nil =>
      cases bop with
      | add => simp [evalBinOp64]
      | and => simp only [List.foldl_nil, List.foldr_nil, evalBinOp64]; exact (bv_and_not0 acc).symm
      | or => simp only [List.foldl_nil, List.foldr_nil, evalBinOp64]; exact (bv_or_zero acc).symm
      | xor => simp only [List.foldl_nil, List.foldr_nil, evalBinOp64]; exact (bv_xor_zero acc).symm
      | sub => simp [isCommutativeBinOp] at hc
    | cons x rest ih =>
      simp only [List.foldl_cons, List.foldr_cons]
      rw [ih (evalBinOp64 bop acc x), evalBinOp64_assoc hc]
      cases bop with
      | add | and | or | xor => rfl
      | sub => simp [isCommutativeBinOp] at hc
  cases bop with
  | add => simp only [wordOpHOL, wordOp, List.foldr_cons]; rw [hfold w0 ws]; rfl
  | and => simp only [wordOpHOL, wordOp, List.foldr_cons]; rw [hfold w0 ws]; rfl
  | or => simp only [wordOpHOL, wordOp, List.foldr_cons]; rw [hfold w0 ws]; rfl
  | xor => simp only [wordOpHOL, wordOp, List.foldr_cons]; rw [hfold w0 ws]; rfl
  | sub => simp [isCommutativeBinOp] at hc

theorem fastExpReg?_eq_some {env : FastEnv} {e : ExpHOL 64} {r : Nat}
    (h : fastExpReg? env e = some r) :
    ∃ (x : MlS) (s : FastSlot), e = .var .local x ∧ env.lookup x = some s ∧ s.reg = some r := by
  cases e with
  | var vk x =>
    cases vk with
    | «local» =>
      simp only [fastExpReg?] at h
      cases hlu : env.lookup x with
      | none => simp [hlu] at h
      | some s =>
        rw [hlu] at h; exact ⟨x, s, rfl, hlu, h⟩
    | global => simp [fastExpReg?] at h
  | _ => simp [fastExpReg?] at h

theorem fastRegMentionedList_cons {env : FastEnv} {r : Nat} {a : ExpHOL 64} {rest : List (ExpHOL 64)} :
    fastRegMentionedList env r (a :: rest) = false →
    fastRegMentioned env r a = false ∧ fastRegMentionedList env r rest = false := by
  simp [fastRegMentionedList]

theorem fastRegMentioned_of_mem_list {env : FastEnv} {r : Nat} {es : List (ExpHOL 64)}
    (h : fastRegMentionedList env r es = false) {a : ExpHOL 64} (ha : a ∈ es) :
    fastRegMentioned env r a = false := by
  induction es with
  | nil => cases ha
  | cons y ys ih =>
    obtain ⟨hy, hys⟩ := fastRegMentionedList_cons h
    simp only [List.mem_cons] at ha
    rcases ha with rfl | hm
    · exact hy
    · exact ih hys hm

/-! ## 2. `FastRel` Invariant and State Transitions -/

/-- Simulation invariant for straight-line register-allocated leaf functions. -/
structure FastRel {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (fenv : FastEnv) (nextSlot fw aw : Nat)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64) : Prop where
  okBase : AsmOkBase (mkSubmission decls K) st
  codeLoaded : ProgramCodeLoaded decls st.mem st.memDomain
  regBase : st.regs R_BASE = BitVec.ofNat 64 sourceBase
  regGp : st.regs R_GP = BitVec.ofNat 64 heapEnd
  fpAligned : (st.regs R_FP).toNat % 8 = 0
  fpBounds : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd
  ordMem : OrdinaryMemRel panSt.memory st.mem
  globs : GlobalsRel L panSt.globals st.mem
  declsOk : DeclsLoaded L decls panSt
  namesNodup : (fenv.map FastSlot.name).Nodup
  regsOk : ∀ s ∈ fenv, ∀ r, s.reg = some r →
    regValid r = true ∧ r ≠ R_SP ∧ r ≠ R_FP ∧ r ≠ R_GP ∧ r ≠ R_BASE ∧ (r < 5 ∨ 9 ≤ r)
  regsInj : ∀ s1 ∈ fenv, ∀ s2 ∈ fenv, ∀ r, s1.reg = some r → s2.reg = some r → s1 = s2
  regsAbove : ∀ s ∈ fenv, ∀ k, nextSlot ≤ k → ∀ r, fastSlotReg k = some r → s.reg ≠ some r
  stackSlotsOk : ∀ s ∈ fenv, s.reg = none →
    SlotInRange (st.regs R_FP) fw aw { name := s.name, shape := .one, fpOffset := s.fpOffset } ∧
    (-8 * (nextSlot : Int) ≤ s.fpOffset ∨ 16 ≤ s.fpOffset)
  stackSlotsDisj : ∀ s1 ∈ fenv, ∀ s2 ∈ fenv, s1 ≠ s2 → s1.reg = none → s2.reg = none →
    s1.fpOffset ≠ s2.fpOffset
  locals : ∀ x slot, fenv.lookup x = some slot →
    ∃ w : BitVec 64,
      panSt.locals.lookup x = some (.val (.word w)) ∧
      match slot.reg with
      | some r => st.regs r = w
      | none => wordStoredAt st.mem (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset) w

private theorem fastEnv_lookup_mem {env : FastEnv} {x : MlS} {s : FastSlot}
    (h : env.lookup x = some s) : s ∈ env ∧ s.name = x :=
  ⟨List.mem_of_find?_eq_some h, beq_iff_eq.mp (by simpa [FastEnv.lookup] using List.find?_some h)⟩

private theorem fastEnv_lookup_eq_of_mem_nodup {env : FastEnv}
    (hnd : (env.map FastSlot.name).Nodup) {s : FastSlot} (hm : s ∈ env) :
    env.lookup s.name = some s := by
  induction env with
  | nil => cases hm
  | cons a rest ih =>
    simp only [List.map_cons, List.nodup_cons, List.mem_map] at hnd
    simp only [List.mem_cons] at hm
    simp only [FastEnv.lookup, List.find?_cons]
    rcases hm with rfl | hrest
    · simp
    · have hne : a.name ≠ s.name := fun heq => hnd.1 ⟨s, hrest, heq.symm⟩
      have hbf : (a.name == s.name) = false := beq_eq_false_iff_ne.mpr hne
      rw [hbf]
      exact ih hnd.2 hrest

private theorem initParamEnvAux_map_name (aw cur : Nat) (ps : List (MlS × ShapeHOL)) :
    (initParamEnvAux aw cur ps).map LocalSlot.name = ps.map Prod.fst := by
  induction ps generalizing cur with
  | nil => rfl
  | cons p rest ih => simp [initParamEnvAux, ih]

private theorem initParamEnvAux_shape_one (aw cur : Nat) (ps : List (MlS × ShapeHOL))
    (h1 : ps.all (fun p => isOneShape p.2) = true) :
    ∀ s ∈ initParamEnvAux aw cur ps, s.shape = .one := by
  induction ps generalizing cur with
  | nil => intro _ h; cases h
  | cons p rest ih =>
    simp only [List.all_cons, Bool.and_eq_true] at h1
    intro s hs
    simp only [initParamEnvAux, List.mem_cons] at hs
    rcases hs with rfl | hr
    · cases hp : p.2 <;> simp [isOneShape, hp] at h1; rfl
    · exact ih _ h1.2 s hr

private theorem initParamEnv_lookup_map (ps : List (MlS × ShapeHOL)) (x : MlS) :
    (initFastEnv ps).lookup x =
      ((initParamEnv ps).lookup x).map (fun s => { name := s.name, fpOffset := s.fpOffset, reg := none }) := by
  unfold initFastEnv FastEnv.lookup LocalEnv.lookup
  induction (initParamEnv ps) with
  | nil => rfl
  | cons a rest ih =>
    simp only [List.map_cons, List.find?_cons]
    cases (a.name == x) <;> simp [ih]

/-- Convert `StateRel` at function body entry (after prologue) into `FastRel`. -/
theorem fastRel_of_stateRel {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {params : List (MlS × ShapeHOL)} {fw : Nat}
    {panSt : PanSemStateFiniteExact 64 σ} {st : AsmState 64}
    (hrel : StateRel L decls K (initParamEnv params) fw (paramsWords params) 0 panSt st)
    (habove : EnvSlotsAbove 0 (initParamEnv params))
    (hone : params.all (fun p => isOneShape p.2) = true)
    (hnd : (params.map Prod.fst).Nodup) :
    FastRel L decls K (initFastEnv params) 0 fw (paramsWords params) panSt st := by
  have hshAll : ∀ s ∈ initParamEnv params, s.shape = .one :=
    initParamEnvAux_shape_one (paramsWords params) 0 params hone
  refine ⟨hrel.okBase, hrel.codeLoaded, hrel.regBase, hrel.regGp, hrel.fpAligned,
    ⟨by simpa using hrel.fpBounds.1, hrel.fpBounds.2⟩,
    hrel.ordMem, hrel.globs, hrel.declsOk, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · unfold initFastEnv
    rw [List.map_map]
    have : (FastSlot.name ∘ fun s : LocalSlot => ({ name := s.name, fpOffset := s.fpOffset, reg := none } : FastSlot)) =
        LocalSlot.name := rfl
    rw [this, initParamEnv, initParamEnvAux_map_name]
    exact hnd
  · intro s hs r hr
    unfold initFastEnv at hs
    simp only [List.mem_map] at hs
    obtain ⟨_, _, rfl⟩ := hs
    cases hr
  · intro s1 hs1 _ _ r hr
    unfold initFastEnv at hs1
    simp only [List.mem_map] at hs1
    obtain ⟨_, _, rfl⟩ := hs1
    cases hr
  · intro s hs k _ r _ hr
    unfold initFastEnv at hs
    simp only [List.mem_map] at hs
    obtain ⟨_, _, rfl⟩ := hs
    cases hr
  · intro s hs _
    unfold initFastEnv at hs
    simp only [List.mem_map] at hs
    obtain ⟨ls, hls, rfl⟩ := hs
    have hsh := hshAll ls hls
    have hsir := hrel.locals.1 ls hls
    have hab := habove ls hls
    refine ⟨?_, ?_⟩
    · have : ({ name := ls.name, shape := ShapeHOL.one, fpOffset := ls.fpOffset } : LocalSlot) = ls := by
        cases ls; simp_all
      rw [this]; exact hsir
    · have hab0 := hab 0 (by rw [hsh]; decide)
      simp only [Nat.cast_zero, mul_zero, sub_zero] at hab0 ⊢
      exact Or.inl hab0
  · intro s1 hs1 s2 hs2 hne _ _
    unfold initFastEnv at hs1 hs2
    simp only [List.mem_map] at hs1 hs2
    obtain ⟨l1, hl1, rfl⟩ := hs1
    obtain ⟨l2, hl2, rfl⟩ := hs2
    have hlne : l1 ≠ l2 := fun h => hne (by subst h; rfl)
    have hdisj := pairwise_slotsDisjoint_of_ne hrel.locals.2.1 hl1 hl2 hlne
    have h1 := hshAll l1 hl1
    have h2 := hshAll l2 hl2
    have h0 := hdisj 0 0 (by rw [h1]; decide) (by rw [h2]; decide)
    simp only [Nat.cast_zero, mul_zero, sub_zero] at h0
    exact h0
  · intro x slot hlu
    rw [initParamEnv_lookup_map] at hlu
    cases hlu0 : (initParamEnv params).lookup x with
    | none => simp [hlu0] at hlu
    | some ls =>
      rw [hlu0] at hlu; simp only [Option.map_some, Option.some.injEq] at hlu; subst hlu
      obtain ⟨v, hvl, hvsh, hws⟩ := hrel.locals.2.2 x ls hlu0
      have hsh1 : ls.shape = .one := hshAll ls (List.mem_of_find?_eq_some hlu0)
      rw [hsh1] at hvsh
      cases v with
      | rStruct _ | nStruct _ _ => simp [shapeOfHOLExact] at hvsh
      | val wl =>
        cases wl with
        | word w =>
          refine ⟨w, hvl, ?_⟩
          have hw0 := hws 0 (by simp [flattenWords])
          simpa [flattenWords] using hw0

/-! ## 3. Expression Evaluation Soundness (`fastCompileExp_correct`) -/

/-- Live-locals hypothesis needed to evaluate `e` in `st`:
stack-resident locals hold their exact words in `st.mem`, and register-resident locals
whose register is mentioned in `e` hold their exact words in `st.regs`. -/
def FastExpLive {σ : Type} (fenv : FastEnv) (panSt : PanSemStateFiniteExact 64 σ)
    (st : AsmState 64) (e : ExpHOL 64) : Prop :=
  ∀ x slot, fenv.lookup x = some slot →
    ∃ w : BitVec 64,
      panSt.locals.lookup x = some (.val (.word w)) ∧
      match slot.reg with
      | some r => fastRegMentioned fenv r e = true → st.regs r = w
      | none => wordStoredAt st.mem (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset) w

theorem fastExpLive_of_fastRel {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {fenv : FastEnv} {nextSlot fw aw : Nat} {panSt : PanSemStateFiniteExact 64 σ} {st : AsmState 64}
    (hrel : FastRel L decls K fenv nextSlot fw aw panSt st) (e : ExpHOL 64) :
    FastExpLive fenv panSt st e := by
  intro x slot hlu
  obtain ⟨w, hvl, hval⟩ := hrel.locals x slot hlu
  refine ⟨w, hvl, ?_⟩
  cases hr : slot.reg with
  | none => rw [hr] at hval; exact hval
  | some r => rw [hr] at hval; intro _; exact hval

theorem fastExpLive_mono {σ : Type} {fenv : FastEnv} {panSt : PanSemStateFiniteExact 64 σ}
    {st : AsmState 64} {e1 e2 : ExpHOL 64}
    (h : FastExpLive fenv panSt st e2)
    (himp : ∀ r, fastRegMentioned fenv r e1 = true → fastRegMentioned fenv r e2 = true) :
    FastExpLive fenv panSt st e1 := by
  intro x slot hlu
  obtain ⟨w, hvl, hval⟩ := h x slot hlu
  refine ⟨w, hvl, ?_⟩
  cases hr : slot.reg with
  | none => rw [hr] at hval; exact hval
  | some r => rw [hr] at hval; intro hm; exact hval (himp r hm)

theorem fastExpLive_step {σ : Type} {fenv : FastEnv} {panSt : PanSemStateFiniteExact 64 σ}
    {st st1 : AsmState 64} {dst sidx : Nat} {e : ExpHOL 64}
    (hregsOk : ∀ s ∈ fenv, ∀ r, s.reg = some r →
      regValid r = true ∧ r ≠ R_SP ∧ r ≠ R_FP ∧ r ≠ R_GP ∧ r ≠ R_BASE ∧ (r < 5 ∨ 9 ≤ r))
    (hlive : FastExpLive fenv panSt st e)
    (hmem : st1.mem = st.mem)
    (hfp : st1.regs R_FP = st.regs R_FP)
    (hpres : PresRegs dst sidx st st1)
    (hnotMent : fastRegMentioned fenv dst e = false) :
    FastExpLive fenv panSt st1 e := by
  intro x slot hlu
  obtain ⟨w, hvl, hval⟩ := hlive x slot hlu
  refine ⟨w, hvl, ?_⟩
  cases hr : slot.reg with
  | none => rw [hr] at hval; rw [hmem, hfp]; exact hval
  | some r =>
    rw [hr] at hval
    intro hm
    have hneDst : r ≠ dst := by intro heq; subst heq; rw [hnotMent] at hm; cases hm
    have hprops := hregsOk slot (fastEnv_lookup_mem hlu).1 r hr
    have hneScr : ∀ k, sidx ≤ k → k < 4 → r ≠ fastScratchReg k := by
      intro k _ hk2; unfold fastScratchReg; rcases hprops.2.2.2.2.2 with h1 | h2 <;> omega
    rw [hpres r hneDst hneScr]
    exact hval hm

/-- Postcondition for `fastCompileExp fenv dst sidx e`. -/
def FastExpPost {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (fenv : FastEnv) (dst sidx pc : Nat) (e : ExpHOL 64)
    (st : AsmState 64) (io : HolFfiState σ) (w : BitVec 64) : Prop :=
  ∃ st' : AsmState 64,
    AsmRun (mkSubmission decls K) st io (fastExpSteps fenv dst sidx e) st' io ∧
    AsmOkBase (mkSubmission decls K) st' ∧
    st'.pc = BitVec.ofNat 64 (pc + 4 * fastExpSteps fenv dst sidx e) ∧
    st'.mem = st.mem ∧
    st'.regs dst = w ∧
    PresRegs dst sidx st st'

private theorem exec_fast_load_core {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (fenv : FastEnv) (dst sidx pc : Nat)
    (b : ExpHOL 64) (off baseW w : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hord : OrdinaryMemRel panSt.memory st.mem)
    (hregsOk : ∀ s ∈ fenv, ∀ r, s.reg = some r →
      regValid r = true ∧ r ≠ R_SP ∧ r ≠ R_FP ∧ r ≠ R_GP ∧ r ≠ R_BASE ∧ (r < 5 ∨ 9 ≤ r))
    (hdstOk : fastDstOk dst sidx = true)
    (hoff12 : isImm12 off = true)
    (hdomOrd : ordinaryDomain (baseW + off))
    (hmemEq : panSt.memory (baseW + off) = .word w)
    (hlive : FastExpLive fenv panSt st b)
    (hb : ∀ (hnone : fastExpReg? fenv b = none),
      FastExpPost decls K fenv dst sidx pc b st panSt.ffi baseW)
    (hbeval : ∀ x s r, b = .var .local x → fenv.lookup x = some s → s.reg = some r →
      panSt.locals.lookup x = some (.val (.word baseW)))
    (hcode : CodeAt st.mem st.memDomain pc
      (match fastExpReg? fenv b with
       | some rb => [.inst (.mem .load dst (.addr rb off))]
       | none => fastCompileExp fenv dst sidx b ++ [.inst (.mem .load dst (.addr dst off))]))
    (hrange : PcExecRange pc
      (4 * (match fastExpReg? fenv b with
            | some _ => 1
            | none => fastExpSteps fenv dst sidx b + 1))) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi
        (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)
        st' panSt.ffi ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = BitVec.ofNat 64 (pc + 4 * (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)) ∧
      st'.mem = st.mem ∧
      st'.regs dst = w ∧
      PresRegs dst sidx st st' := by
  have hd := fastDstOk_props hdstOk
  have hordD := (ordinaryDomain_iff (baseW + off)).mp hdomOrd
  have hhe8 : heapEnd % 8 = 0 := by decide
  have hword : wordStoredAt st.mem (baseW + off) w := by
    have := hord (baseW + off) hdomOrd; rwa [hmemEq] at this
  have hdomBytes : ∀ i : Nat, i < 8 → (mkSubmission decls K).programDomain ((baseW + off) + BitVec.ofNat 64 i) := by
    intro i hi
    apply ordinaryByte_in_programDomain _ hadm
    unfold inOrdinaryBytes at hordD ⊢
    have h64 : (baseW + off).toNat + i < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hordD; omega
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : i < 2 ^ 64), Nat.mod_eq_of_lt h64]
    omega
  cases hreg : fastExpReg? fenv b with
  | some rb =>
    simp only [hreg] at hcode hrange ⊢
    obtain ⟨x, s, rfl, hlu, hsreg⟩ := fastExpReg?_eq_some hreg
    have hrbOk := (hregsOk s (fastEnv_lookup_mem hlu).1 rb hsreg).1
    obtain ⟨w0, hvl0, hrv0⟩ := hlive x s hlu
    have hbe0 := hbeval x s rb rfl hlu hsreg
    rw [hbe0, Option.some.injEq] at hvl0
    have hw0Eq : w0 = baseW := by cases hvl0; rfl
    rcases hw0Eq.symm with rfl
    rw [hsreg] at hrv0
    have hment : fastRegMentioned fenv rb (.var .local x) = true := by
      simp [fastRegMentioned, hlu, hsreg]
    have hrbVal : st.regs rb = baseW := hrv0 hment
    have hrun := exec_load64 decls K st panSt.ffi pc dst rb off w
      hok hpc hcode hrange hd.1 hrbOk (isImm12_addrOk off hoff12)
      (by rw [hrbVal]; exact hordD.1)
      (by intro i hi; rw [hok.memDomain_eq, hrbVal]; exact hdomBytes i hi)
      (by rw [hrbVal]; exact hword)
    exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
      rfl, rfl, by simp [updPc, updReg], presRegs_updReg_dst _ _⟩
  | none =>
    simp only [hreg, Nat.mul_add, Nat.mul_one] at hcode hrange ⊢
    rw [codeAt_append, fastCompileExp_bytes] at hcode
    obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hreg1, hpres1⟩ := hb hreg
    have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hok.memDomain_eq]
    have hrun2 := exec_load64 decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv dst sidx b) dst dst off w
      hok1 hpc1 (by rw [hmem1, hdom1]; exact hcode.2)
      (pcExecRange_sub hrange (by omega) (by omega))
      hd.1 hd.1 (isImm12_addrOk off hoff12)
      (by rw [hreg1]; exact hordD.1)
      (by intro i hi; rw [hok1.memDomain_eq, hreg1]; exact hdomBytes i hi)
      (by rw [hmem1, hreg1]; exact hword)
    exact ⟨_, AsmRun.trans hrun1 hrun2,
      ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
      by simp [updPc, Nat.add_assoc],
      by simpa [updPc, updReg] using hmem1,
      by simp [updPc, updReg],
      presRegs_trans hpres1 (presRegs_updReg_dst _ _)⟩

private theorem exec_fast_loadByte_core {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (fenv : FastEnv) (dst sidx pc : Nat)
    (b : ExpHOL 64) (off baseW : BitVec 64) (byteU : UInt8)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hregsOk : ∀ s ∈ fenv, ∀ r, s.reg = some r →
      regValid r = true ∧ r ≠ R_SP ∧ r ≠ R_FP ∧ r ≠ R_GP ∧ r ≠ R_BASE ∧ (r < 5 ∨ 9 ≤ r))
    (hdstOk : fastDstOk dst sidx = true)
    (hoff12 : isImm12 off = true)
    (hinOrd : inOrdinaryBytes (baseW + off))
    (hvalEq : BitVec.setWidth 64 (st.mem (baseW + off)) = BitVec.ofNat 64 byteU.toNat)
    (hlive : FastExpLive fenv panSt st b)
    (hb : ∀ (hnone : fastExpReg? fenv b = none),
      FastExpPost decls K fenv dst sidx pc b st panSt.ffi baseW)
    (hbeval : ∀ x s r, b = .var .local x → fenv.lookup x = some s → s.reg = some r →
      panSt.locals.lookup x = some (.val (.word baseW)))
    (hcode : CodeAt st.mem st.memDomain pc
      (match fastExpReg? fenv b with
       | some rb => [.inst (.mem .load8 dst (.addr rb off))]
       | none => fastCompileExp fenv dst sidx b ++ [.inst (.mem .load8 dst (.addr dst off))]))
    (hrange : PcExecRange pc
      (4 * (match fastExpReg? fenv b with
            | some _ => 1
            | none => fastExpSteps fenv dst sidx b + 1))) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi
        (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)
        st' panSt.ffi ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = BitVec.ofNat 64 (pc + 4 * (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)) ∧
      st'.mem = st.mem ∧
      st'.regs dst = BitVec.ofNat 64 byteU.toNat ∧
      PresRegs dst sidx st st' := by
  have hd := fastDstOk_props hdstOk
  cases hreg : fastExpReg? fenv b with
  | some rb =>
    simp only [hreg] at hcode hrange ⊢
    obtain ⟨x, s, rfl, hlu, hsreg⟩ := fastExpReg?_eq_some hreg
    have hrbOk := (hregsOk s (fastEnv_lookup_mem hlu).1 rb hsreg).1
    obtain ⟨w0, hvl0, hrv0⟩ := hlive x s hlu
    have hbe0 := hbeval x s rb rfl hlu hsreg
    rw [hbe0, Option.some.injEq] at hvl0
    have hw0Eq : w0 = baseW := by cases hvl0; rfl
    rcases hw0Eq.symm with rfl
    rw [hsreg] at hrv0
    have hrbVal : st.regs rb = baseW := hrv0 (by simp [fastRegMentioned, hlu, hsreg])
    have hrun := exec_load8 decls K st panSt.ffi pc dst rb off
      hok hpc hcode hrange hd.1 hrbOk (isImm12_byteOk off hoff12)
      (by rw [hok.memDomain_eq, hrbVal]; exact ordinaryByte_in_programDomain _ hadm _ hinOrd)
    exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
      rfl, rfl, by simp [updPc, updReg, hrbVal, hvalEq], presRegs_updReg_dst _ _⟩
  | none =>
    simp only [hreg, Nat.mul_add, Nat.mul_one] at hcode hrange ⊢
    rw [codeAt_append, fastCompileExp_bytes] at hcode
    obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hreg1, hpres1⟩ := hb hreg
    have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hok.memDomain_eq]
    have hrun2 := exec_load8 decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv dst sidx b) dst dst off
      hok1 hpc1 (by rw [hmem1, hdom1]; exact hcode.2)
      (pcExecRange_sub hrange (by omega) (by omega))
      hd.1 hd.1 (isImm12_byteOk off hoff12)
      (by rw [hok1.memDomain_eq, hreg1]; exact ordinaryByte_in_programDomain _ hadm _ hinOrd)
    exact ⟨_, AsmRun.trans hrun1 hrun2,
      ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
      by simp [updPc, Nat.add_assoc],
      by simpa [updPc, updReg] using hmem1,
      by simp [updPc, updReg, hmem1, hreg1, hvalEq],
      presRegs_trans hpres1 (presRegs_updReg_dst _ _)⟩

private theorem exec_fast_sigmaSpilled {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (fenv : FastEnv) (fw aw dst sidx pc : Nat)
    (x : MlS) (off : Int) (k1 k2 k3 k4 k5 w : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hfpA : (st.regs R_FP).toNat % 8 = 0)
    (hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd)
    (hsir : SlotInRange (st.regs R_FP) fw aw { name := x, shape := .one, fpOffset := off })
    (hws : wordStoredAt st.mem (st.regs R_FP + BitVec.ofInt 64 off) w)
    (hdstOk : fastDstOk dst sidx = true)
    (hsidx : sidx + 2 < 4)
    (hk1 : 0 < k1.toNat ∧ k1.toNat < 64) (hk2 : k2.toNat < 64)
    (hk3 : 0 < k3.toNat ∧ k3.toNat < 64) (hk4 : k4.toNat < 64)
    (hk5 : 0 < k5.toNat ∧ k5.toNat < 64)
    (hcode : CodeAt st.mem st.memDomain pc
      [ .inst (.mem .load (fastScratchReg sidx) (.addr R_FP (BitVec.ofInt 64 off))),
        .inst (.arith (.shift .lsr dst (fastScratchReg sidx) (.imm k1))),
        .inst (.arith (.shift .lsl (fastScratchReg (sidx + 1)) (fastScratchReg sidx) (.imm k2))),
        .inst (.arith (.binop .or dst dst (.reg (fastScratchReg (sidx + 1))))),
        .inst (.arith (.shift .lsr (fastScratchReg (sidx + 1)) (fastScratchReg sidx) (.imm k3))),
        .inst (.arith (.shift .lsl (fastScratchReg (sidx + 2)) (fastScratchReg sidx) (.imm k4))),
        .inst (.arith (.binop .or (fastScratchReg (sidx + 1)) (fastScratchReg (sidx + 1)) (.reg (fastScratchReg (sidx + 2))))),
        .inst (.arith (.binop .xor dst dst (.reg (fastScratchReg (sidx + 1))))),
        .inst (.arith (.shift .lsr (fastScratchReg (sidx + 1)) (fastScratchReg sidx) (.imm k5))),
        .inst (.arith (.binop .xor dst dst (.reg (fastScratchReg (sidx + 1))))) ])
    (hrange : PcExecRange pc 40) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi 10 st' panSt.ffi ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = BitVec.ofNat 64 (pc + 40) ∧
      st'.mem = st.mem ∧
      st'.regs dst =
        ((wordShift .lsr w k1.toNat ||| wordShift .lsl w k2.toNat) ^^^
         (wordShift .lsr w k3.toNat ||| wordShift .lsl w k4.toNat)) ^^^
         wordShift .lsr w k5.toNat ∧
      PresRegs dst sidx st st' := by
  have hd := fastDstOk_props hdstOk
  have hvr := fastScratchReg_props (s := sidx) (by omega)
  have ht1 := fastScratchReg_props (s := sidx + 1) (by omega)
  have ht2 := fastScratchReg_props (s := sidx + 2) (by omega)
  set vr := fastScratchReg sidx
  set t1 := fastScratchReg (sidx + 1)
  set t2 := fastScratchReg (sidx + 2)
  have hne_dst_vr : dst ≠ vr := hd.2.2.2.2.2 sidx (Nat.le_refl _) (by omega)
  have hne_dst_t1 : dst ≠ t1 := hd.2.2.2.2.2 (sidx + 1) (by omega) (by omega)
  have hne_dst_t2 : dst ≠ t2 := hd.2.2.2.2.2 (sidx + 2) (by omega) (by omega)
  have hne_vr_t1 : vr ≠ t1 := by dsimp only [vr, t1, fastScratchReg]; omega
  have hne_vr_t2 : vr ≠ t2 := by dsimp only [vr, t2, fastScratchReg]; omega
  have hne_t1_t2 : t1 ≠ t2 := by dsimp only [t1, t2, fastScratchReg]; omega
  have hslot := slotWord_addr_props hadm hfpA hfpB hsir 0 (by simp [shapeWords])
  simp only [Nat.cast_zero, mul_zero, sub_zero] at hslot
  -- Unpack 10 instructions
  obtain ⟨c0, hcode⟩ := codeAt_cons.mp hcode
  have hb4 : ∀ (i : HolAsm 64), instSteps i = 1 → instBytes i = 4 := fun i hi => by rw [instBytes_eq_four_mul, hi]
  rw [hb4 _ rfl] at hcode; obtain ⟨c1, hcode⟩ := codeAt_cons.mp hcode
  rw [hb4 _ rfl] at hcode; obtain ⟨c2, hcode⟩ := codeAt_cons.mp hcode
  rw [hb4 _ rfl] at hcode; obtain ⟨c3, hcode⟩ := codeAt_cons.mp hcode
  rw [hb4 _ rfl] at hcode; obtain ⟨c4, hcode⟩ := codeAt_cons.mp hcode
  rw [hb4 _ rfl] at hcode; obtain ⟨c5, hcode⟩ := codeAt_cons.mp hcode
  rw [hb4 _ rfl] at hcode; obtain ⟨c6, hcode⟩ := codeAt_cons.mp hcode
  rw [hb4 _ rfl] at hcode; obtain ⟨c7, hcode⟩ := codeAt_cons.mp hcode
  rw [hb4 _ rfl] at hcode; obtain ⟨c8, hcode⟩ := codeAt_cons.mp hcode
  rw [hb4 _ rfl] at hcode; obtain ⟨c9, _⟩ := codeAt_cons.mp hcode
  have hlsr4 : ∀ rd rs k, instBytes (.inst (.arith (.shift .lsr rd rs (.imm k)))) = 4 := fun _ _ _ => by
    rw [instBytes_eq_four_mul]; rfl
  have hlsl4 : ∀ rd rs k, instBytes (.inst (.arith (.shift .lsl rd rs (.imm k)))) = 4 := fun _ _ _ => by
    rw [instBytes_eq_four_mul]; rfl
  -- Step 1: ld vr, off(FP)
  have r1 := exec_load64 decls K st panSt.ffi pc vr R_FP (BitVec.ofInt 64 off) w
    hok hpc (codeAt_cons.mpr ⟨c0, codeAt_nil _ _ _⟩) (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
    hvr.1 (by decide) hslot.1 hslot.2.1 (by intro i hi; rw [hok.memDomain_eq]; exact hslot.2.2.2.2.2.2 i hi) hws
  let s1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg vr w st)
  have ok1 : AsmOkBase (mkSubmission decls K) s1 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 2: srli dst, vr, k1
  have r2 := exec_shift_imm decls K s1 panSt.ffi (pc + 4) .lsr dst vr k1
    ok1 rfl (codeAt_cons.mpr ⟨c1, codeAt_nil _ _ _⟩) (by rw [hlsr4]; exact pcExecRange_sub hrange (by omega) (by omega))
    hd.1 hvr.1 hk1.2 (Or.inr hk1.1)
  let s2 := updPc (BitVec.ofNat 64 (pc + 4 + 4)) (updReg dst (wordShift .lsr w k1.toNat) s1)
  have s2eq : updPc (BitVec.ofNat 64 (pc + 4 + instBytes (.inst (.arith (.shift .lsr dst vr (.imm k1)))))) (updReg dst (wordShift .lsr (s1.regs vr) k1.toNat) s1) = s2 := by
    simp [s2, s1, updPc, updReg, hlsr4]
  rw [s2eq] at r2
  have ok2 : AsmOkBase (mkSubmission decls K) s2 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 3: slli t1, vr, k2
  have r3 := exec_shift_imm decls K s2 panSt.ffi (pc + 4 + 4) .lsl t1 vr k2
    ok2 rfl (codeAt_cons.mpr ⟨c2, codeAt_nil _ _ _⟩) (by rw [hlsl4]; exact pcExecRange_sub hrange (by omega) (by omega))
    ht1.1 hvr.1 hk2 (Or.inl rfl)
  let s3 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4)) (updReg t1 (wordShift .lsl w k2.toNat) s2)
  have s3eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 + instBytes (.inst (.arith (.shift .lsl t1 vr (.imm k2)))))) (updReg t1 (wordShift .lsl (s2.regs vr) k2.toNat) s2) = s3 := by
    simp [s3, s2, s1, updPc, updReg, hlsl4, hne_dst_vr.symm]
  rw [s3eq] at r3
  have ok3 : AsmOkBase (mkSubmission decls K) s3 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 4: or dst, dst, t1
  have r4 := exec_binop_reg decls K s3 panSt.ffi (pc + 4 + 4 + 4) .or dst dst t1
    ok3 rfl (codeAt_cons.mpr ⟨c3, codeAt_nil _ _ _⟩) (pcExecRange_sub hrange (by omega) (by omega))
    hd.1 hd.1 ht1.1
  let wA := wordShift .lsr w k1.toNat ||| wordShift .lsl w k2.toNat
  let s4 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4)) (updReg dst wA s3)
  have s4eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4)) (binopUpd dst .or (s3.regs dst) (s3.regs t1) s3) = s4 := by
    rw [binopUpd_eq_updReg]; simp [s4, s3, s2, updPc, updReg, evalBinOp64, wA, hne_dst_t1]
  rw [s4eq] at r4
  have ok4 : AsmOkBase (mkSubmission decls K) s4 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 5: srli t1, vr, k3
  have r5 := exec_shift_imm decls K s4 panSt.ffi (pc + 4 + 4 + 4 + 4) .lsr t1 vr k3
    ok4 rfl (codeAt_cons.mpr ⟨c4, codeAt_nil _ _ _⟩) (by rw [hlsr4]; exact pcExecRange_sub hrange (by omega) (by omega))
    ht1.1 hvr.1 hk3.2 (Or.inr hk3.1)
  let s5 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4)) (updReg t1 (wordShift .lsr w k3.toNat) s4)
  have s5eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + instBytes (.inst (.arith (.shift .lsr t1 vr (.imm k3)))))) (updReg t1 (wordShift .lsr (s4.regs vr) k3.toNat) s4) = s5 := by
    simp [s5, s4, s3, s2, s1, updPc, updReg, hlsr4, hne_dst_vr.symm, hne_vr_t1]
  rw [s5eq] at r5
  have ok5 : AsmOkBase (mkSubmission decls K) s5 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 6: slli t2, vr, k4
  have r6 := exec_shift_imm decls K s5 panSt.ffi (pc + 4 + 4 + 4 + 4 + 4) .lsl t2 vr k4
    ok5 rfl (codeAt_cons.mpr ⟨c5, codeAt_nil _ _ _⟩) (by rw [hlsl4]; exact pcExecRange_sub hrange (by omega) (by omega))
    ht2.1 hvr.1 hk4 (Or.inl rfl)
  let s6 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + 4)) (updReg t2 (wordShift .lsl w k4.toNat) s5)
  have s6eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + instBytes (.inst (.arith (.shift .lsl t2 vr (.imm k4)))))) (updReg t2 (wordShift .lsl (s5.regs vr) k4.toNat) s5) = s6 := by
    simp [s6, s5, s4, s3, s2, s1, updPc, updReg, hlsl4, hne_dst_vr.symm, hne_vr_t1]
  rw [s6eq] at r6
  have ok6 : AsmOkBase (mkSubmission decls K) s6 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 7: or t1, t1, t2
  have r7 := exec_binop_reg decls K s6 panSt.ffi (pc + 4 + 4 + 4 + 4 + 4 + 4) .or t1 t1 t2
    ok6 rfl (codeAt_cons.mpr ⟨c6, codeAt_nil _ _ _⟩) (pcExecRange_sub hrange (by omega) (by omega))
    ht1.1 ht1.1 ht2.1
  let wB := wordShift .lsr w k3.toNat ||| wordShift .lsl w k4.toNat
  let s7 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4)) (updReg t1 wB s6)
  have s7eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4)) (binopUpd t1 .or (s6.regs t1) (s6.regs t2) s6) = s7 := by
    rw [binopUpd_eq_updReg]; simp [s7, s6, s5, updPc, updReg, evalBinOp64, wB, hne_t1_t2]
  rw [s7eq] at r7
  have ok7 : AsmOkBase (mkSubmission decls K) s7 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 8: xor dst, dst, t1
  have r8 := exec_binop_reg decls K s7 panSt.ffi (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4) .xor dst dst t1
    ok7 rfl (codeAt_cons.mpr ⟨c7, codeAt_nil _ _ _⟩) (pcExecRange_sub hrange (by omega) (by omega))
    hd.1 hd.1 ht1.1
  let s8 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4)) (updReg dst (wA ^^^ wB) s7)
  have s8eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4)) (binopUpd dst .xor (s7.regs dst) (s7.regs t1) s7) = s8 := by
    rw [binopUpd_eq_updReg]; simp [s8, s7, s6, s5, s4, updPc, updReg, evalBinOp64, hne_dst_t1, hne_dst_t2]
  rw [s8eq] at r8
  have ok8 : AsmOkBase (mkSubmission decls K) s8 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 9: srli t1, vr, k5
  have r9 := exec_shift_imm decls K s8 panSt.ffi (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4) .lsr t1 vr k5
    ok8 rfl (codeAt_cons.mpr ⟨c8, codeAt_nil _ _ _⟩) (by rw [hlsr4]; exact pcExecRange_sub hrange (by omega) (by omega))
    ht1.1 hvr.1 hk5.2 (Or.inr hk5.1)
  let s9 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4)) (updReg t1 (wordShift .lsr w k5.toNat) s8)
  have s9eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4 + instBytes (.inst (.arith (.shift .lsr t1 vr (.imm k5)))))) (updReg t1 (wordShift .lsr (s8.regs vr) k5.toNat) s8) = s9 := by
    simp [s9, s8, s7, s6, s5, s4, s3, s2, s1, updPc, updReg, hlsr4, hne_dst_vr.symm, hne_vr_t1, hne_vr_t2]
  rw [s9eq] at r9
  have ok9 : AsmOkBase (mkSubmission decls K) s9 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 10: xor dst, dst, t1
  have r10 := exec_binop_reg decls K s9 panSt.ffi (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4) .xor dst dst t1
    ok9 rfl (codeAt_cons.mpr ⟨c9, codeAt_nil _ _ _⟩) (pcExecRange_sub hrange (by omega) (by omega))
    hd.1 hd.1 ht1.1
  let s10 := updPc (BitVec.ofNat 64 (pc + 40)) (updReg dst ((wA ^^^ wB) ^^^ wordShift .lsr w k5.toNat) s9)
  have s10eq : updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4)) (binopUpd dst .xor (s9.regs dst) (s9.regs t1) s9) = s10 := by
    rw [binopUpd_eq_updReg]; simp [s10, s9, s8, updPc, updReg, evalBinOp64, hne_dst_t1, show pc + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4 + 4 = pc + 40 by omega]
  rw [s10eq] at r10
  have hrunAll : AsmRun (mkSubmission decls K) st panSt.ffi 10 s10 panSt.ffi :=
    AsmRun.trans r1 (AsmRun.trans r2 (AsmRun.trans r3 (AsmRun.trans r4
      (AsmRun.trans r5 (AsmRun.trans r6 (AsmRun.trans r7 (AsmRun.trans r8 (AsmRun.trans r9 r10))))))))
  refine ⟨s10, hrunAll, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
    rfl, rfl, by simp [s10, updPc, updReg, wA, wB], ?_⟩
  intro r hrDst hrScr
  have hne1 : r ≠ vr := hrScr sidx (Nat.le_refl _) (by omega)
  have hne2 : r ≠ t1 := hrScr (sidx + 1) (by omega) (by omega)
  have hne3 : r ≠ t2 := hrScr (sidx + 2) (by omega) (by omega)
  simp [s10, s9, s8, s7, s6, s5, s4, s3, s2, s1, updPc, updReg, hrDst, hne1, hne2, hne3]

private theorem evalHOLExact_add_const1 {σ : Type} (panSt : PanSemStateFiniteExact 64 σ)
    [DecidablePred panSt.memaddrs] (b : ExpHOL 64) (c a : BitVec 64)
    (h : evalHOLExact panSt.toExact (.op .add [b, .const c]) = some (.val (.word a))) :
    ∃ bw : BitVec 64, evalHOLExact panSt.toExact b = some (.val (.word bw)) ∧ a = bw + c := by
  simp only [evalHOLExact, evalListHOLExact] at h
  cases hb : evalHOLExact panSt.toExact b with
  | none => simp [hb] at h
  | some vb =>
    cases vb with
    | rStruct _ | nStruct _ _ => simp [hb, valueIsWord] at h
    | val wl =>
      cases wl with
      | word bw =>
        simp only [hb, Option.map, List.all_cons, List.all_nil, Bool.and_true, valueIsWord, ↓reduceIte,
          wordOpHOL, wordOp, List.map_cons, List.map_nil, valueWord, List.foldr_cons, List.foldr_nil,
          Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h
        rw [add_zero] at h
        exact ⟨bw, rfl, h.symm⟩

private theorem evalHOLExact_add_const2 {σ : Type} (panSt : PanSemStateFiniteExact 64 σ)
    [DecidablePred panSt.memaddrs] (b : ExpHOL 64) (c1 c2 a : BitVec 64)
    (h : evalHOLExact panSt.toExact (.op .add [b, .const c1, .const c2]) = some (.val (.word a))) :
    ∃ bw : BitVec 64, evalHOLExact panSt.toExact b = some (.val (.word bw)) ∧ a = bw + (c1 + c2) := by
  simp only [evalHOLExact, evalListHOLExact] at h
  cases hb : evalHOLExact panSt.toExact b with
  | none => simp [hb] at h
  | some vb =>
    cases vb with
    | rStruct _ | nStruct _ _ => simp [hb, valueIsWord] at h
    | val wl =>
      cases wl with
      | word bw =>
        simp only [hb, Option.map, List.all_cons, List.all_nil, Bool.and_true, valueIsWord, ↓reduceIte,
          wordOpHOL, wordOp, List.map_cons, List.map_nil, valueWord, List.foldr_cons, List.foldr_nil,
          Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h
        rw [add_zero] at h
        exact ⟨bw, rfl, h.symm⟩

private theorem wordShiftHOL_of_lt {sh : Shift} {w : BitVec 64} {k : Nat} (hk : k < 64) :
    wordShiftHOL sh w k = some (wordShift sh w k) := by
  unfold wordShiftHOL
  rw [if_neg (by omega)]
  cases sh <;> rfl

private theorem evalList_words_of_op {σ : Type} (panSt : PanSemStateFiniteExact 64 σ)
    [DecidablePred panSt.memaddrs] {bop : BinOp} {es : List (ExpHOL 64)} {w : BitVec 64}
    (h : evalHOLExact panSt.toExact (.op bop es) = some (.val (.word w))) :
    ∃ ws : List (BitVec 64),
      evalListHOLExact panSt.toExact es = some (ws.map (fun x => ValueHOL.val (.word x))) ∧
      wordOpHOL bop ws = some w := by
  simp only [evalHOLExact] at h
  cases hl : evalListHOLExact panSt.toExact es with
  | none => simp [hl] at h
  | some vs =>
    simp only [hl] at h
    split_ifs at h with hall
    · cases hwop : wordOpHOL bop (vs.map valueWord) with
      | none => simp [hwop] at h
      | some wr =>
        simp only [hwop, Option.map, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h
        subst h
        refine ⟨vs.map valueWord, ?_, hwop⟩
        congr 1
        clear hl hwop
        induction vs with
        | nil => rfl
        | cons v rest ih =>
          simp only [List.all_cons, Bool.and_eq_true] at hall
          cases v with
          | rStruct _ | nStruct _ _ => simp [valueIsWord] at hall
          | val wl =>
            cases wl with
            | word w0 => simp only [List.map_cons, valueWord]; exact congrArg _ (ih hall.2)

private theorem fastCompileOpRest_step_bytes (fenv : FastEnv) (bop : BinOp) (acc nextS : Nat) (a : ExpHOL 64) :
    progBytesLen (match fastExpReg? fenv a with
      | some ra => [.inst (.arith (.binop bop acc acc (.reg ra)))]
      | none => match a with
        | .const w => if isBinopImmOk bop w then [.inst (.arith (.binop bop acc acc (.imm w)))]
            else [.inst (.const (fastScratchReg nextS) w), .inst (.arith (.binop bop acc acc (.reg (fastScratchReg nextS))))]
        | _ => fastCompileExp fenv (fastScratchReg nextS) (nextS + 1) a ++
            [.inst (.arith (.binop bop acc acc (.reg (fastScratchReg nextS))))]) =
    4 * (match fastExpReg? fenv a with
      | some _ => 1
      | none => match a with
        | .const w => if isBinopImmOk bop w then 1 else fastConstSteps w + 1
        | _ => fastExpSteps fenv (fastScratchReg nextS) (nextS + 1) a + 1) := by
  rw [progBytesLen_eq_four_mul_steps]; congr 1
  cases fastExpReg? fenv a with
  | some _ => simp only [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; cases bop <;> rfl
  | none =>
    cases a with
    | const w =>
      dsimp only; split_ifs
      · simp only [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; cases bop <;> rfl
      · simp only [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]
        have hcs : instSteps (.inst (.const (fastScratchReg nextS) w)) = fastConstSteps w := by
          unfold fastConstSteps instSteps riscvAst; dsimp only
          have hr32 : ∀ r i, (riscvConst32 r i).length = 2 := fun r i => by unfold riscvConst32; split_ifs <;> rfl
          split_ifs <;> simp [hr32]
        have hb1 : instSteps (.inst (.arith (.binop bop acc acc (.reg (fastScratchReg nextS))))) = 1 := by cases bop <;> rfl
        rw [hcs, hb1]
    | _ =>
      dsimp only
      rw [progStepsLen_append, fastCompileExp_steps, progStepsLen_cons, progStepsLen_nil, Nat.add_zero]
      have hb1 : instSteps (.inst (.arith (.binop bop acc acc (.reg (fastScratchReg nextS))))) = 1 := by cases bop <;> rfl
      rw [hb1]

private def fastOpBody (env : FastEnv) (bop : BinOp) (acc nextS : Nat)
    (e0 : ExpHOL 64) (rest : List (ExpHOL 64)) : List (HolAsm 64) :=
  match rest with
  | [] => fastCompileExp env acc nextS e0
  | [a] =>
      match fastExpReg? env e0, fastExpReg? env a with
      | some r0, some ra => [.inst (.arith (.binop bop acc r0 (.reg ra)))]
      | some r0, none =>
          match a with
          | .const wc =>
              if isBinopImmOk bop wc then [.inst (.arith (.binop bop acc r0 (.imm wc)))]
              else [.inst (.const (fastScratchReg nextS) wc),
                    .inst (.arith (.binop bop acc r0 (.reg (fastScratchReg nextS))))]
          | _ =>
              if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a then
                fastCompileExp env acc nextS a ++ [.inst (.arith (.binop bop acc acc (.reg r0)))]
              else
                fastCompileExp env (fastScratchReg nextS) (nextS + 1) a ++
                [.inst (.arith (.binop bop acc r0 (.reg (fastScratchReg nextS))))]
      | none, some ra =>
          if acc != ra && !fastRegMentioned env acc e0 then
            fastCompileExp env acc nextS e0 ++ [.inst (.arith (.binop bop acc acc (.reg ra)))]
          else
            fastCompileExp env (fastScratchReg nextS) (nextS + 1) e0 ++
            [.inst (.arith (.binop bop acc (fastScratchReg nextS) (.reg ra)))]
      | none, none => fastCompileExp env acc nextS e0 ++ fastCompileOpRest env bop acc nextS [a]
  | a1 :: rest2 =>
      match fastExpReg? env e0 with
      | some r0 =>
          if isCommutativeBinOp bop && acc != r0 &&
             !fastRegMentioned env acc a1 && (fastExpReg? env a1).isNone then
            fastCompileExp env acc nextS a1 ++
            [.inst (.arith (.binop bop acc acc (.reg r0)))] ++
            fastCompileOpRest env bop acc nextS rest2
          else
            fastCompileExp env acc nextS e0 ++ fastCompileOpRest env bop acc nextS (a1 :: rest2)
      | none => fastCompileExp env acc nextS e0 ++ fastCompileOpRest env bop acc nextS (a1 :: rest2)

private def fastOpBodySteps (env : FastEnv) (bop : BinOp) (acc nextS : Nat)
    (e0 : ExpHOL 64) (rest : List (ExpHOL 64)) : Nat :=
  match rest with
  | [] => fastExpSteps env acc nextS e0
  | [a] =>
      match fastExpReg? env e0, fastExpReg? env a with
      | some _, some _ => 1
      | some r0, none =>
          match a with
          | .const wc => if isBinopImmOk bop wc then 1 else fastConstSteps wc + 1
          | _ =>
              if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a then
                fastExpSteps env acc nextS a + 1
              else fastExpSteps env (fastScratchReg nextS) (nextS + 1) a + 1
      | none, some ra =>
          if acc != ra && !fastRegMentioned env acc e0 then fastExpSteps env acc nextS e0 + 1
          else fastExpSteps env (fastScratchReg nextS) (nextS + 1) e0 + 1
      | none, none => fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS [a]
  | a1 :: rest2 =>
      match fastExpReg? env e0 with
      | some r0 =>
          if isCommutativeBinOp bop && acc != r0 &&
             !fastRegMentioned env acc a1 && (fastExpReg? env a1).isNone then
            fastExpSteps env acc nextS a1 + 1 + fastExpOpRestSteps env bop nextS rest2
          else fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS (a1 :: rest2)
      | none => fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS (a1 :: rest2)

private def fastOpBodyOk (env : FastEnv) (bop : BinOp) (acc nextS : Nat)
    (e0 : ExpHOL 64) (rest : List (ExpHOL 64)) : Bool :=
  match rest with
  | [] => fastExpOk env acc nextS e0
  | [a] =>
      match fastExpReg? env e0, fastExpReg? env a with
      | some _, some _ => true
      | some r0, none =>
          match a with
          | .const wc => if isBinopImmOk bop wc then true else decide (nextS < 4)
          | _ =>
              if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a then
                fastExpOk env acc nextS a
              else decide (nextS < 4) && fastExpOk env (fastScratchReg nextS) (nextS + 1) a
      | none, some ra =>
          if acc != ra && !fastRegMentioned env acc e0 then fastExpOk env acc nextS e0
          else decide (nextS < 4) && fastExpOk env (fastScratchReg nextS) (nextS + 1) e0
      | none, none => fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS [a]
  | a1 :: rest2 =>
      match fastExpReg? env e0 with
      | some r0 =>
          if isCommutativeBinOp bop && acc != r0 &&
             !fastRegMentioned env acc a1 && (fastExpReg? env a1).isNone then
            fastExpOk env acc nextS a1 && fastExpOpRestOk env bop nextS rest2
          else fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS (a1 :: rest2)
      | none => fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS (a1 :: rest2)

private theorem fastCompileExp_op_eq (env : FastEnv) (dst sidx : Nat) (bop : BinOp)
    (e0 : ExpHOL 64) (rest : List (ExpHOL 64))
    (hsig : matchSigmaSpilled env sidx bop (e0 :: rest) = none) :
    let needScratch := fastRegMentionedList env dst rest
    let acc := if !needScratch then dst else fastScratchReg sidx
    let nextS := if !needScratch then sidx else sidx + 1
    fastCompileExp env dst sidx (.op bop (e0 :: rest)) =
      if needScratch then fastOpBody env bop acc nextS e0 rest ++ [.inst (.arith (.binop .or dst acc (.reg acc)))]
      else fastOpBody env bop acc nextS e0 rest := by
  dsimp only; unfold fastCompileExp; simp only [hsig]; unfold fastOpBody
  cases rest with
  | nil => rfl
  | cons a r2 =>
    cases r2 with
    | nil =>
      cases fastExpReg? env e0 <;> cases fastExpReg? env a
      · rfl
      · rfl
      · cases a <;> rfl
      · rfl
    | cons a2 r3 => rfl

private theorem fastExpSteps_op_eq (env : FastEnv) (dst sidx : Nat) (bop : BinOp)
    (e0 : ExpHOL 64) (rest : List (ExpHOL 64))
    (hsig : matchSigmaSpilled env sidx bop (e0 :: rest) = none) :
    let needScratch := fastRegMentionedList env dst rest
    let acc := if !needScratch then dst else fastScratchReg sidx
    let nextS := if !needScratch then sidx else sidx + 1
    fastExpSteps env dst sidx (.op bop (e0 :: rest)) =
      fastOpBodySteps env bop acc nextS e0 rest + (if needScratch then 1 else 0) := by
  dsimp only; unfold fastExpSteps; simp only [hsig]; unfold fastOpBodySteps
  cases rest with
  | nil => rfl
  | cons a r2 =>
    cases r2 with
    | nil =>
      cases fastExpReg? env e0 <;> cases fastExpReg? env a
      · rfl
      · rfl
      · cases a <;> rfl
      · rfl
    | cons a2 r3 => rfl

private theorem fastExpOk_op_eq (env : FastEnv) (dst sidx : Nat) (bop : BinOp)
    (e0 : ExpHOL 64) (rest : List (ExpHOL 64))
    (hsig : matchSigmaSpilled env sidx bop (e0 :: rest) = none) :
    let needScratch := fastRegMentionedList env dst rest
    let acc := if !needScratch then dst else fastScratchReg sidx
    let nextS := if !needScratch then sidx else sidx + 1
    fastExpOk env dst sidx (.op bop (e0 :: rest)) =
      (fastDstOk dst sidx &&
        (isCommutativeBinOp bop || decide (rest.length == 1)) &&
        (!needScratch || decide (sidx < 4)) &&
        fastOpBodyOk env bop acc nextS e0 rest) := by
  dsimp only; unfold fastExpOk; simp only [hsig]; unfold fastOpBodyOk
  cases rest with
  | nil => simp only [Bool.and_assoc]
  | cons a r2 =>
    cases r2 with
    | nil =>
      cases h1 : fastExpReg? env e0 <;> cases h2 : fastExpReg? env a
      · simp only [h1, h2, Bool.and_assoc]
      · simp only [h1, h2, Bool.and_assoc]
      · cases a <;> simp only [h1, h2, Bool.and_assoc]
      · simp only [h1, h2, Bool.and_assoc]
    | cons a2 r3 =>
      cases h1 : fastExpReg? env e0 <;> simp only [h1, Bool.and_assoc]

private theorem fastExpOk_load_long (env : FastEnv) (dst sidx : Nat) (b x y z : ExpHOL 64) (tail : List (ExpHOL 64)) :
    fastExpOk env dst sidx (.load .one (.op .add (b :: x :: y :: z :: tail))) =
      (fastDstOk dst sidx &&
        match fastExpReg? env (.op .add (b :: x :: y :: z :: tail)) with
        | some _ => true
        | none => fastExpOk env dst sidx (.op .add (b :: x :: y :: z :: tail))) := by
  conv_lhs => unfold fastExpOk
  cases x with
  | const _ => cases y with | const _ => rfl | _ => rfl
  | _ => rfl

private theorem fastCompileExp_load_long (env : FastEnv) (dst sidx : Nat) (b x y z : ExpHOL 64) (tail : List (ExpHOL 64)) :
    fastCompileExp env dst sidx (.load .one (.op .add (b :: x :: y :: z :: tail))) =
      match fastExpReg? env (.op .add (b :: x :: y :: z :: tail)) with
      | some rb => [.inst (.mem .load dst (.addr rb 0))]
      | none => fastCompileExp env dst sidx (.op .add (b :: x :: y :: z :: tail)) ++ [.inst (.mem .load dst (.addr dst 0))] := by
  conv_lhs => unfold fastCompileExp
  cases x with
  | const _ => cases y with | const _ => rfl | _ => rfl
  | _ => rfl

private theorem fastExpSteps_load_long (env : FastEnv) (dst sidx : Nat) (b x y z : ExpHOL 64) (tail : List (ExpHOL 64)) :
    fastExpSteps env dst sidx (.load .one (.op .add (b :: x :: y :: z :: tail))) =
      match fastExpReg? env (.op .add (b :: x :: y :: z :: tail)) with
      | some _ => 1
      | none => fastExpSteps env dst sidx (.op .add (b :: x :: y :: z :: tail)) + 1 := by
  conv_lhs => unfold fastExpSteps
  cases x with
  | const _ => cases y with | const _ => rfl | _ => rfl
  | _ => rfl

private theorem fastExpOk_loadByte_long (env : FastEnv) (dst sidx : Nat) (b x y z : ExpHOL 64) (tail : List (ExpHOL 64)) :
    fastExpOk env dst sidx (.loadByte (.op .add (b :: x :: y :: z :: tail))) =
      (fastDstOk dst sidx &&
        match fastExpReg? env (.op .add (b :: x :: y :: z :: tail)) with
        | some _ => true
        | none => fastExpOk env dst sidx (.op .add (b :: x :: y :: z :: tail))) := by
  conv_lhs => unfold fastExpOk
  cases x with
  | const _ => cases y with | const _ => rfl | _ => rfl
  | _ => rfl

private theorem fastCompileExp_loadByte_long (env : FastEnv) (dst sidx : Nat) (b x y z : ExpHOL 64) (tail : List (ExpHOL 64)) :
    fastCompileExp env dst sidx (.loadByte (.op .add (b :: x :: y :: z :: tail))) =
      match fastExpReg? env (.op .add (b :: x :: y :: z :: tail)) with
      | some rb => [.inst (.mem .load8 dst (.addr rb 0))]
      | none => fastCompileExp env dst sidx (.op .add (b :: x :: y :: z :: tail)) ++ [.inst (.mem .load8 dst (.addr dst 0))] := by
  conv_lhs => unfold fastCompileExp
  cases x with
  | const _ => cases y with | const _ => rfl | _ => rfl
  | _ => rfl

private theorem fastExpSteps_loadByte_long (env : FastEnv) (dst sidx : Nat) (b x y z : ExpHOL 64) (tail : List (ExpHOL 64)) :
    fastExpSteps env dst sidx (.loadByte (.op .add (b :: x :: y :: z :: tail))) =
      match fastExpReg? env (.op .add (b :: x :: y :: z :: tail)) with
      | some _ => 1
      | none => fastExpSteps env dst sidx (.op .add (b :: x :: y :: z :: tail)) + 1 := by
  conv_lhs => unfold fastExpSteps
  cases x with
  | const _ => cases y with | const _ => rfl | _ => rfl
  | _ => rfl

private def fastOpStepSteps (env : FastEnv) (bop : BinOp) (nextS : Nat) (a : ExpHOL 64) : Nat :=
  match fastExpReg? env a with
  | some _ => 1
  | none => match a with
    | .const w => if isBinopImmOk bop w then 1 else fastConstSteps w + 1
    | _ => fastExpSteps env (fastScratchReg nextS) (nextS + 1) a + 1

private theorem fastExpOpRestSteps_cons (env : FastEnv) (bop : BinOp) (nextS : Nat)
    (a : ExpHOL 64) (rest : List (ExpHOL 64)) :
    fastExpOpRestSteps env bop nextS (a :: rest) =
      fastOpStepSteps env bop nextS a + fastExpOpRestSteps env bop nextS rest := by
  conv_lhs => unfold fastExpOpRestSteps
  unfold fastOpStepSteps
  cases fastExpReg? env a with
  | some _ => rfl
  | none => cases a <;> rfl

set_option maxHeartbeats 2400000 in
theorem fastCompileExp_correct_aux {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (fenv : FastEnv) (fw aw : Nat)
    (panSt : PanSemStateFiniteExact 64 σ) [DecidablePred panSt.memaddrs]
    (hdomEq : panSt.memaddrs = ordinaryDomain) (hbeEq : panSt.be = false)
    (hregsOk : ∀ s ∈ fenv, ∀ r, s.reg = some r →
      regValid r = true ∧ r ≠ R_SP ∧ r ≠ R_FP ∧ r ≠ R_GP ∧ r ≠ R_BASE ∧ (r < 5 ∨ 9 ≤ r))
    (hstackOk : ∀ (fp : BitVec 64), fp.toNat % 8 = 0 →
      stackStart + 8 * fw ≤ fp.toNat ∧ fp.toNat + 16 + 8 * aw ≤ ramEnd →
      ∀ s ∈ fenv, s.reg = none →
      SlotInRange fp fw aw { name := s.name, shape := .one, fpOffset := s.fpOffset }) :
    ∀ (n : Nat) (dst sidx pc : Nat) (e : ExpHOL 64) (st : AsmState 64) (w : BitVec 64),
      sizeOf e ≤ n →
      AsmOkBase (mkSubmission decls K) st →
      st.pc = BitVec.ofNat 64 pc →
      (st.regs R_FP).toNat % 8 = 0 →
      (stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd) →
      OrdinaryMemRel panSt.memory st.mem →
      FastExpLive fenv panSt st e →
      fastExpOk fenv dst sidx e = true →
      evalHOLExact panSt.toExact e = some (.val (.word w)) →
      CodeAt st.mem st.memDomain pc (fastCompileExp fenv dst sidx e) →
      PcExecRange pc (4 * fastExpSteps fenv dst sidx e) →
      FastExpPost decls K fenv dst sidx pc e st panSt.ffi w := by
  intro n
  induction n with
  | zero => intro _ _ _ e _ _ he; cases e <;> simp at he
  | succ n ih =>
    -- Helper: fold `fastCompileOpRest` left into `acc`
    have ihOpRest : ∀ (bop : BinOp) (hc : isCommutativeBinOp bop = true)
        (acc nextS pc : Nat) (es : List (ExpHOL 64)) (st : AsmState 64)
        (initW : BitVec 64) (ws : List (BitVec 64)),
        sizeOf es ≤ n →
        AsmOkBase (mkSubmission decls K) st →
        st.pc = BitVec.ofNat 64 pc →
        (st.regs R_FP).toNat % 8 = 0 →
        (stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd) →
        OrdinaryMemRel panSt.memory st.mem →
        st.regs acc = initW →
        fastDstOk acc nextS = true →
        fastRegMentionedList fenv acc es = false →
        (∀ a ∈ es, FastExpLive fenv panSt st a) →
        fastExpOpRestOk fenv bop nextS es = true →
        evalListHOLExact panSt.toExact es = some (ws.map (fun x => ValueHOL.val (.word x))) →
        CodeAt st.mem st.memDomain pc (fastCompileOpRest fenv bop acc nextS es) →
        PcExecRange pc (4 * fastExpOpRestSteps fenv bop nextS es) →
        ∃ st' : AsmState 64,
          AsmRun (mkSubmission decls K) st panSt.ffi (fastExpOpRestSteps fenv bop nextS es) st' panSt.ffi ∧
          AsmOkBase (mkSubmission decls K) st' ∧
          st'.pc = BitVec.ofNat 64 (pc + 4 * fastExpOpRestSteps fenv bop nextS es) ∧
          st'.mem = st.mem ∧
          st'.regs acc = ws.foldl (evalBinOp64 bop) initW ∧
          PresRegs acc nextS st st' := by
      intro bop hc acc nextS pc es
      induction es generalizing pc with
      | nil =>
        intro st initW ws _ hok hpc _ _ _ hacc _ _ _ _ heval _ _
        simp only [evalListHOLExact, Option.some.injEq] at heval
        have hws : ws = [] := by cases ws <;> simp at heval ⊢
        subst hws
        exact ⟨st, AsmRun.refl _ _ _, hok, by simpa [fastExpOpRestSteps] using hpc, rfl, hacc, presRegs_refl _ _ _⟩
      | cons a rest ihr =>
        intro st initW ws hes hok hpc hfpA hfpB hord hacc haccOk hnotM hliveAll hokRest heval hcode hrange
        have haccP := fastDstOk_props haccOk
        simp only [fastExpOpRestOk, Bool.and_eq_true] at hokRest
        obtain ⟨hnotMA, hnotMR⟩ := fastRegMentionedList_cons hnotM
        cases ws with
        | nil =>
          simp only [evalListHOLExact, List.map_nil] at heval
          cases ha : evalHOLExact panSt.toExact a with
          | none => simp [ha] at heval
          | some _ =>
            cases hr : evalListHOLExact panSt.toExact rest with
            | none => simp [ha, hr] at heval
            | some _ => simp [ha, hr] at heval
        | cons wa wr =>
          simp only [evalListHOLExact, List.map_cons] at heval
          cases ha : evalHOLExact panSt.toExact a with
          | none => simp [ha] at heval
          | some va =>
            cases hr : evalListHOLExact panSt.toExact rest with
            | none => simp [ha, hr] at heval
            | some vr =>
              simp only [ha, hr, Option.some.injEq, List.cons.injEq] at heval
              obtain ⟨rfl, hvr⟩ := heval
              rw [hvr] at hr
              set stepS : Nat := fastOpStepSteps fenv bop nextS a
              have hstepEq : fastExpOpRestSteps fenv bop nextS (a :: rest) =
                  stepS + fastExpOpRestSteps fenv bop nextS rest :=
                fastExpOpRestSteps_cons fenv bop nextS a rest
              rw [hstepEq] at hrange ⊢
              simp only [fastCompileOpRest, codeAt_append] at hcode
              obtain ⟨hcStep, hcRest⟩ := hcode
              -- Execute one step combining `acc` with `a`
              have hstep : ∃ st1 : AsmState 64,
                  AsmRun (mkSubmission decls K) st panSt.ffi stepS st1 panSt.ffi ∧
                  AsmOkBase (mkSubmission decls K) st1 ∧
                  st1.pc = BitVec.ofNat 64 (pc + 4 * stepS) ∧
                  st1.mem = st.mem ∧
                  st1.regs acc = evalBinOp64 bop initW wa ∧
                  PresRegs acc nextS st st1 := by
                cases hregA : fastExpReg? fenv a with
                | some ra =>
                  rw [hregA] at hcStep; dsimp only at hcStep
                  have hstepS : stepS = 1 := by simp [stepS, fastOpStepSteps, hregA]
                  rw [hstepS] at hrange ⊢
                  obtain ⟨xa, sa, haVar, hluA, hsregA⟩ := fastExpReg?_eq_some hregA
                  have hraOk := (hregsOk sa (fastEnv_lookup_mem hluA).1 ra hsregA).1
                  obtain ⟨wa', hva', hrva'⟩ := hliveAll a (by simp) xa sa hluA
                  rw [haVar] at ha; simp only [evalHOLExact] at ha
                  rw [ha, Option.some.injEq] at hva'
                  have hwaEq : wa' = wa := by cases hva'; rfl
                  rcases hwaEq.symm with rfl; rw [hsregA] at hrva'
                  have hraVal : st.regs ra = wa := hrva' (by rw [haVar]; simp [fastRegMentioned, hluA, hsregA])
                  have hrun := exec_binop_reg decls K st panSt.ffi pc bop acc acc ra
                    hok hpc hcStep (pcExecRange_sub hrange (Nat.le_refl _) (by simp only [Nat.mul_add, Nat.mul_one]; omega))
                    haccP.1 haccP.1 hraOk
                  rw [binopUpd_eq_updReg, hacc, hraVal] at hrun
                  exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
                    rfl, rfl, by simp [updPc, updReg], presRegs_updReg_dst _ _⟩
                | none =>
                  rw [hregA] at hokRest hcStep; dsimp only at hokRest hcStep
                  simp only [stepS, fastOpStepSteps, hregA] at hrange ⊢
                  cases a with
                  | const w =>
                    simp only [evalHOLExact, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha
                    subst ha
                    dsimp only at hokRest hcStep hrange ⊢
                    split_ifs at hokRest hcStep hrange ⊢ with himm
                    · have hrun := exec_binop_imm decls K st panSt.ffi pc bop acc acc w
                        hok hpc hcStep (pcExecRange_sub hrange (Nat.le_refl _) (by simp only [Nat.mul_add, Nat.mul_one]; omega))
                        haccP.1 haccP.1 (isBinopImmOk_valid bop w himm)
                      rw [binopUpd_eq_updReg, hacc] at hrun
                      exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
                        rfl, rfl, by simp [updPc, updReg], presRegs_updReg_dst _ _⟩
                    · have hnsLt : nextS < 4 := of_decide_eq_true hokRest.1
                      have hsrP := fastScratchReg_props hnsLt
                      have hneAccSr : acc ≠ fastScratchReg nextS := haccP.2.2.2.2.2 nextS (Nat.le_refl _) hnsLt
                      obtain ⟨hcC, hcB⟩ := codeAt_cons.mp hcStep
                      have hcsEq : instSteps (.inst (.const (fastScratchReg nextS) w)) = fastConstSteps w :=
                        instSteps_const_eq_fastConstSteps _ w
                      have hcbEq : instBytes (.inst (.const (fastScratchReg nextS) w)) = 4 * fastConstSteps w := by
                        rw [instBytes_eq_four_mul, hcsEq]
                      rw [hcbEq] at hcB
                      simp only [Nat.mul_add, Nat.mul_one] at hrange ⊢
                      have hr1 := exec_const decls K st panSt.ffi pc (fastScratchReg nextS) w
                        hok hpc (codeAt_cons.mpr ⟨hcC, codeAt_nil _ _ _⟩)
                        (by rw [hcbEq]; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hsrP.1
                      rw [hcsEq, hcbEq] at hr1
                      let s1 := updPc (BitVec.ofNat 64 (pc + 4 * fastConstSteps w)) (updReg (fastScratchReg nextS) w st)
                      have ok1 : AsmOkBase (mkSubmission decls K) s1 :=
                        ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
                      have hr2 := exec_binop_reg decls K s1 panSt.ffi (pc + 4 * fastConstSteps w) bop acc acc (fastScratchReg nextS)
                        ok1 rfl hcB (pcExecRange_sub hrange (by omega) (by omega)) haccP.1 haccP.1 hsrP.1
                      rw [binopUpd_eq_updReg] at hr2
                      have hs1Acc : s1.regs acc = initW := by simp [s1, updPc, updReg, hneAccSr, hacc]
                      have hs1Sr : s1.regs (fastScratchReg nextS) = w := by simp [s1, updPc, updReg]
                      rw [hs1Acc, hs1Sr] at hr2
                      exact ⟨_, AsmRun.trans hr1 hr2,
                        ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
                        by simp [updPc, Nat.add_assoc], rfl, by simp [updPc, updReg],
                        presRegs_trans (presRegs_updReg_scratch (Nat.le_refl _) hnsLt _ _) (presRegs_updReg_dst _ _)⟩
                  | _ =>
                    simp only [Bool.and_eq_true, decide_eq_true_eq] at hokRest
                    simp only [Nat.mul_add, Nat.mul_one] at hrange ⊢
                    have hnsLt : nextS < 4 := hokRest.1.1
                    have hsrP := fastScratchReg_props hnsLt
                    have hneAccSr : acc ≠ fastScratchReg nextS := haccP.2.2.2.2.2 nextS (Nat.le_refl _) hnsLt
                    rw [codeAt_append, fastCompileExp_bytes] at hcStep
                    obtain ⟨st1, hr1, ok1, pc1, mem1, sr1, pres1⟩ :=
                      ih (fastScratchReg nextS) (nextS + 1) pc _ st wa (by simp at hes ⊢; omega)
                        hok hpc hfpA hfpB hord (hliveAll _ (by simp)) hokRest.1.2 ha hcStep.1
                        (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                    have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                    have hst1Acc : st1.regs acc = initW := by
                      rw [pres1 acc hneAccSr (fun k hk1 hk2 => haccP.2.2.2.2.2 k (by omega) hk2), hacc]
                    have hr2 := exec_binop_reg decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv (fastScratchReg nextS) (nextS + 1) _)
                      bop acc acc (fastScratchReg nextS) ok1 pc1 (by rw [mem1, hdom1]; exact hcStep.2)
                      (pcExecRange_sub hrange (by omega) (by omega)) haccP.1 haccP.1 hsrP.1
                    rw [binopUpd_eq_updReg, hst1Acc, sr1] at hr2
                    exact ⟨_, AsmRun.trans hr1 hr2,
                      ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                      by simp [updPc, Nat.add_assoc],
                      by simpa [updPc, updReg] using mem1, by simp [updPc, updReg],
                      presRegs_trans (presRegs_weaken_scratch (Nat.le_refl _) hnsLt pres1) (presRegs_updReg_dst _ _)⟩
              obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hacc1, hpres1⟩ := hstep
              have hcRest' : CodeAt st.mem st.memDomain (pc + 4 * stepS) (fastCompileOpRest fenv bop acc nextS rest) := by
                cases hra' : fastExpReg? fenv a with
                | some ra =>
                  rw [hra'] at hcRest; dsimp only at hcRest
                  simp only [stepS, fastOpStepSteps, hra']
                  have hlen : progBytesLen [.inst (.arith (.binop bop acc acc (.reg ra)))] = 4 := by
                    rw [progBytesLen_eq_four_mul_steps, progStepsLen_cons, progStepsLen_nil, Nat.add_zero]
                    cases bop <;> rfl
                  simpa only [hlen, Nat.mul_one] using hcRest
                | none =>
                  rw [hra'] at hcRest; dsimp only at hcRest
                  simp only [stepS, fastOpStepSteps, hra']
                  cases a with
                  | const wc =>
                    dsimp only at hcRest ⊢
                    split_ifs at hcRest ⊢
                    · have hlen : progBytesLen [.inst (.arith (.binop bop acc acc (.imm wc)))] = 4 := by
                        rw [progBytesLen_eq_four_mul_steps, progStepsLen_cons, progStepsLen_nil, Nat.add_zero]
                        cases bop <;> rfl
                      simpa only [hlen, Nat.mul_one] using hcRest
                    · have hlen : progBytesLen [.inst (.const (fastScratchReg nextS) wc),
                          .inst (.arith (.binop bop acc acc (.reg (fastScratchReg nextS))))] =
                          4 * (fastConstSteps wc + 1) := by
                        rw [progBytesLen_eq_four_mul_steps, progStepsLen_cons, progStepsLen_cons, progStepsLen_nil, Nat.add_zero]
                        have hcs := instSteps_const_eq_fastConstSteps (fastScratchReg nextS) wc
                        have hb1 : instSteps (.inst (.arith (.binop bop acc acc (.reg (fastScratchReg nextS))))) = 1 := by cases bop <;> rfl
                        rw [hcs, hb1]
                      simpa only [hlen] using hcRest
                  | _ =>
                    dsimp only at hcRest ⊢
                    have hlen : ∀ x : ExpHOL 64, progBytesLen (fastCompileExp fenv (fastScratchReg nextS) (nextS + 1) x ++
                        [.inst (.arith (.binop bop acc acc (.reg (fastScratchReg nextS))))]) =
                        4 * (fastExpSteps fenv (fastScratchReg nextS) (nextS + 1) x + 1) := by
                      intro x
                      rw [progBytesLen_eq_four_mul_steps, progStepsLen_append, fastCompileExp_steps,
                        progStepsLen_cons, progStepsLen_nil, Nat.add_zero]
                      have hb1 : instSteps (.inst (.arith (.binop bop acc acc (.reg (fastScratchReg nextS))))) = 1 := by cases bop <;> rfl
                      rw [hb1]
                    simpa only [hlen] using hcRest
              have hfp1 : st1.regs R_FP = st.regs R_FP :=
                hpres1 R_FP haccP.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
              have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hok.memDomain_eq]
              have hliveRest : ∀ b ∈ rest, FastExpLive fenv panSt st1 b := fun b hb =>
                fastExpLive_step hregsOk (hliveAll b (by simp [hb])) hmem1 hfp1 hpres1
                  (fastRegMentioned_of_mem_list hnotMR hb)
              have hrange' : PcExecRange pc (4 * stepS + 4 * fastExpOpRestSteps fenv bop nextS rest) := by
                simpa only [Nat.mul_add] using hrange
              obtain ⟨st2, hrun2, hok2, hpc2, hmem2, hacc2, hpres2⟩ :=
                ihr (pc + 4 * stepS) st1 (evalBinOp64 bop initW wa) wr (by simp at hes; omega)
                  hok1 hpc1 (by rw [hfp1]; exact hfpA) (by rw [hfp1]; exact hfpB) (by rw [hmem1]; exact hord)
                  hacc1 haccOk hnotMR hliveRest hokRest.2 hr
                  (by rw [hmem1, hdom1]; exact hcRest')
                  (pcExecRange_sub hrange' (by omega) (by omega))
              exact ⟨st2, AsmRun.trans hrun1 hrun2, hok2,
                by dsimp only [stepS] at hpc2 ⊢; simpa only [Nat.mul_add, Nat.add_assoc] using hpc2,
                hmem2.trans hmem1, hacc2, presRegs_trans hpres1 hpres2⟩
    intro dst sidx pc e st w he hok hpc hfpA hfpB hord hlive hokE heval hcode hrange
    cases e with
    | const w0 =>
      simp only [evalHOLExact, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at heval
      subst heval
      have hd := fastDstOk_props hokE
      have hcs : instSteps (.inst (.const dst w0)) = fastConstSteps w0 := by
        unfold fastConstSteps instSteps riscvAst; dsimp only
        have hr32 : ∀ r i, (riscvConst32 r i).length = 2 := fun r i => by unfold riscvConst32; split_ifs <;> rfl
        split_ifs <;> simp [hr32]
      have hcb : instBytes (.inst (.const dst w0)) = 4 * fastConstSteps w0 := by
        rw [instBytes_eq_four_mul, hcs]
      have hrun := exec_const decls K st panSt.ffi pc dst w0 hok hpc hcode
        (by rw [hcb]; exact hrange) hd.1
      rw [hcs, hcb] at hrun
      exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
        rfl, rfl, by simp [updPc, updReg], presRegs_updReg_dst _ _⟩
    | var vk x =>
      cases vk with
      | global => simp [fastExpOk] at hokE
      | «local» =>
        simp only [fastExpOk, Bool.and_eq_true] at hokE
        have hd := fastDstOk_props hokE.1
        cases hlu : fenv.lookup x with
        | none => simp [hlu] at hokE
        | some s =>
          obtain ⟨w0, hvl0, hval0⟩ := hlive x s hlu
          simp only [evalHOLExact, PanSemStateFiniteExact.toExact, hvl0,
            Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at heval
          subst heval
          simp only [FastExpPost, fastCompileExp, fastExpSteps, hlu] at hcode hrange ⊢
          cases hr : s.reg with
          | some r =>
            simp only [hr] at hcode hrange hval0 ⊢
            have hrVal : st.regs r = w0 := hval0 (by simp [fastRegMentioned, hlu, hr])
            by_cases heq : r = dst
            · subst heq
              simp only [beq_self_eq_true, ↓reduceIte, Nat.mul_zero, Nat.add_zero]
              exact ⟨st, AsmRun.refl _ _ _, hok, hpc, rfl, hrVal, presRegs_refl _ _ _⟩
            · have hbf : (r == dst) = false := beq_eq_false_iff_ne.mpr heq
              simp only [hbf, Bool.false_eq_true, ↓reduceIte] at hcode hrange ⊢
              have hrOk := (hregsOk s (fastEnv_lookup_mem hlu).1 r hr).1
              have hrun := exec_binop_reg decls K st panSt.ffi pc .or dst r r hok hpc hcode hrange hd.1 hrOk hrOk
              rw [binopUpd_eq_updReg, hrVal] at hrun
              exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
                rfl, rfl, by simp [updPc, updReg, evalBinOp64], presRegs_updReg_dst _ _⟩
          | none =>
            simp only [hr] at hcode hrange hval0 ⊢
            have hsir := hstackOk (st.regs R_FP) hfpA hfpB s (fastEnv_lookup_mem hlu).1 hr
            have hslot := slotWord_addr_props hadm hfpA hfpB hsir 0 (by simp [shapeWords])
            simp only [Nat.cast_zero, mul_zero, sub_zero] at hslot
            have hrun := exec_load64 decls K st panSt.ffi pc dst R_FP (BitVec.ofInt 64 s.fpOffset) w0
              hok hpc hcode hrange hd.1 (by decide) hslot.1 hslot.2.1
              (by intro i hi; rw [hok.memDomain_eq]; exact hslot.2.2.2.2.2.2 i hi) hval0
            exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
              rfl, rfl, by simp [updPc, updReg], presRegs_updReg_dst _ _⟩
    | load sh addr =>
      cases sh with
      | comb _ | named _ => simp [fastExpOk] at hokE
      | one =>
        simp only [evalHOLExact] at heval
        cases ha : evalHOLExact panSt.toExact addr with
        | none => simp [ha] at heval
        | some va =>
          cases va with
          | rStruct _ | nStruct _ _ => simp [ha] at heval
          | val wl =>
            cases wl with
            | word a =>
              simp only [ha] at heval
              have hdomOrd : ordinaryDomain a ∧ panSt.memory a = .word w := by
                simp only [isWfShapeExactHOL, ↓reduceIte, memLoadHOLExact] at heval
                split_ifs at heval with hdA
                rw [hdomEq] at hdA
                cases hm : panSt.memory a with
                | word wa =>
                  simp only [hm, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at heval
                  exact ⟨hdA, by rw [heval]⟩
              have hdoBase : ∀ (b : ExpHOL 64) (off baseW : BitVec 64),
                  sizeOf b ≤ n → a = baseW + off → isImm12 off = true →
                  fastDstOk dst sidx = true →
                  (match fastExpReg? fenv b with | some _ => true | none => fastExpOk fenv dst sidx b) = true →
                  evalHOLExact panSt.toExact b = some (.val (.word baseW)) →
                  FastExpLive fenv panSt st b →
                  CodeAt st.mem st.memDomain pc
                    (match fastExpReg? fenv b with
                     | some rb => [.inst (.mem .load dst (.addr rb off))]
                     | none => fastCompileExp fenv dst sidx b ++ [.inst (.mem .load dst (.addr dst off))]) →
                  PcExecRange pc (4 * (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)) →
                  ∃ st' : AsmState 64,
                    AsmRun (mkSubmission decls K) st panSt.ffi
                      (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)
                      st' panSt.ffi ∧
                    AsmOkBase (mkSubmission decls K) st' ∧
                    st'.pc = BitVec.ofNat 64 (pc + 4 * (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)) ∧
                    st'.mem = st.mem ∧ st'.regs dst = w ∧ PresRegs dst sidx st st' := by
                intro b off baseW hsz haEq hoff12 hdOk hbok hbev hblive hbc hbr
                apply exec_fast_load_core decls K hadm fenv dst sidx pc b off baseW w panSt st hok hpc hord hregsOk
                  hdOk hoff12 (haEq ▸ hdomOrd.1) (haEq ▸ hdomOrd.2) hblive
                  (fun hnone => ih dst sidx pc b st baseW hsz hok hpc hfpA hfpB hord hblive
                    (by rw [hnone] at hbok; exact hbok) hbev
                    (by rw [hnone, codeAt_append] at hbc; exact hbc.1)
                    (by rw [hnone] at hbr; simp only [Nat.mul_add, Nat.mul_one] at hbr; exact pcExecRange_sub hbr (Nat.le_refl _) (by omega)))
                  (fun x s r hbeq _ _ => by subst hbeq; simpa [evalHOLExact, PanSemStateFiniteExact.toExact] using hbev)
                  hbc hbr
              have hdoFallback : ∀ (haddrSz : sizeOf addr ≤ n),
                  fastDstOk dst sidx = true →
                  fastExpOk fenv dst sidx addr = true →
                  CodeAt st.mem st.memDomain pc (fastCompileExp fenv dst sidx addr ++ [.inst (.mem .load dst (.addr dst 0))]) →
                  PcExecRange pc (4 * (fastExpSteps fenv dst sidx addr + 1)) →
                  ∃ st' : AsmState 64,
                    AsmRun (mkSubmission decls K) st panSt.ffi (fastExpSteps fenv dst sidx addr + 1) st' panSt.ffi ∧
                    AsmOkBase (mkSubmission decls K) st' ∧
                    st'.pc = BitVec.ofNat 64 (pc + 4 * (fastExpSteps fenv dst sidx addr + 1)) ∧
                    st'.mem = st.mem ∧ st'.regs dst = w ∧ PresRegs dst sidx st st' := by
                intro hsz hdOk haok hcA hrA
                rw [codeAt_append, fastCompileExp_bytes] at hcA
                obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                  ih dst sidx pc addr st a hsz hok hpc hfpA hfpB hord
                    (fastExpLive_mono hlive (fun r hm => hm)) haok ha hcA.1
                    (pcExecRange_sub hrA (Nat.le_refl _) (by omega))
                have hordD := (ordinaryDomain_iff a).mp hdomOrd.1
                have hhe8 : heapEnd % 8 = 0 := by decide
                have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                have hd := fastDstOk_props hdOk
                have hrun2 := exec_load64 decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv dst sidx addr) dst dst 0 w
                  ok1 pc1 (by rw [mem1, hdom1]; exact hcA.2) (pcExecRange_sub hrA (by omega) (by omega))
                  hd.1 hd.1 (isImm12_addrOk 0 (by decide))
                  (by rw [reg1, add_zero]; exact hordD.1)
                  (by intro i hi; rw [ok1.memDomain_eq, reg1, add_zero]
                      apply ordinaryByte_in_programDomain _ hadm; unfold inOrdinaryBytes at hordD ⊢
                      have h64 : a.toNat + i < 2 ^ 64 := by
                        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hordD; omega
                      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : i < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega)
                  (by rw [mem1, reg1, add_zero]; have := hord a hdomOrd.1; rwa [hdomOrd.2] at this)
                exact ⟨_, AsmRun.trans hr1 hrun2,
                  ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                  by simp [updPc, Nat.mul_add, Nat.mul_one, Nat.add_assoc], by simpa [updPc, updReg] using mem1,
                  by simp [updPc, updReg], presRegs_trans pres1 (presRegs_updReg_dst _ _)⟩
              have hdoPlain : fastDstOk dst sidx = true →
                  (match fastExpReg? fenv addr with | some _ => true | none => fastExpOk fenv dst sidx addr) = true →
                  CodeAt st.mem st.memDomain pc
                    (match fastExpReg? fenv addr with
                     | some rb => [.inst (.mem .load dst (.addr rb 0))]
                     | none => fastCompileExp fenv dst sidx addr ++ [.inst (.mem .load dst (.addr dst 0))]) →
                  PcExecRange pc (4 * (match fastExpReg? fenv addr with | some _ => 1 | none => fastExpSteps fenv dst sidx addr + 1)) →
                  ∃ st' : AsmState 64,
                    AsmRun (mkSubmission decls K) st panSt.ffi
                      (match fastExpReg? fenv addr with | some _ => 1 | none => fastExpSteps fenv dst sidx addr + 1)
                      st' panSt.ffi ∧
                    AsmOkBase (mkSubmission decls K) st' ∧
                    st'.pc = BitVec.ofNat 64 (pc + 4 * (match fastExpReg? fenv addr with | some _ => 1 | none => fastExpSteps fenv dst sidx addr + 1)) ∧
                    st'.mem = st.mem ∧ st'.regs dst = w ∧ PresRegs dst sidx st st' := fun hdOk haok hcA hrA =>
                hdoBase addr 0 a (by simp at he; omega) (by simp) (by decide) hdOk haok ha
                  (fastExpLive_mono hlive (fun r hm => hm)) hcA hrA
              cases addr with
              | op bop es =>
                cases bop with
                | add =>
                  rcases es with _ | ⟨b, _ | ⟨x, _ | ⟨y, _ | ⟨z, tail⟩⟩⟩⟩
                  · unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                  · unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                  · cases x with
                    | const c =>
                      unfold FastExpPost; unfold fastExpOk at hokE; unfold fastCompileExp at hcode; unfold fastExpSteps at hrange ⊢
                      simp only [Bool.and_eq_true] at hokE
                      split_ifs at hokE hcode hrange ⊢ with hc12
                      · obtain ⟨bw, hbv, haEq⟩ := evalHOLExact_add_const1 panSt b c a ha
                        exact hdoBase b c bw (by simp at he; omega) haEq hc12 hokE.1 hokE.2 hbv
                          (fastExpLive_mono hlive (fun r hm => by simp [fastRegMentioned, fastRegMentionedList, hm])) hcode hrange
                      · exact hdoFallback (by simp at he ⊢; omega) hokE.1 hokE.2 hcode hrange
                    | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                  · cases x with
                    | const c1 =>
                      cases y with
                      | const c2 =>
                        unfold FastExpPost; unfold fastExpOk at hokE; unfold fastCompileExp at hcode; unfold fastExpSteps at hrange ⊢
                        dsimp only at hokE hcode hrange ⊢
                        simp only [Bool.and_eq_true] at hokE
                        split_ifs at hokE hcode hrange ⊢ with hc12
                        · obtain ⟨bw, hbv, haEq⟩ := evalHOLExact_add_const2 panSt b c1 c2 a ha
                          exact hdoBase b (c1 + c2) bw (by simp at he; omega) haEq hc12 hokE.1 hokE.2 hbv
                            (fastExpLive_mono hlive (fun r hm => by simp [fastRegMentioned, fastRegMentionedList, hm])) hcode hrange
                        · exact hdoFallback (by simp at he ⊢; omega) hokE.1 hokE.2 hcode hrange
                      | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                    | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                  · unfold FastExpPost
                    rw [fastExpOk_load_long] at hokE
                    rw [fastCompileExp_load_long] at hcode
                    rw [fastExpSteps_load_long] at hrange ⊢
                    simp only [Bool.and_eq_true] at hokE
                    exact hdoPlain hokE.1 hokE.2 hcode hrange
                | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
              | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
    | loadByte addr =>
      simp only [evalHOLExact] at heval
      cases ha : evalHOLExact panSt.toExact addr with
      | none => simp [ha] at heval
      | some va =>
        cases va with
        | rStruct _ | nStruct _ _ => simp [ha] at heval
        | val wl =>
          cases wl with
          | word a =>
            simp only [ha] at heval
            cases hlb : panMemLoadByteHOL panSt.memory panSt.memaddrs panSt.be a with
            | none => simp [hlb] at heval
            | some byteU =>
              simp only [hlb, Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at heval
              subst heval
              -- Extract `inOrdinaryBytes a` and `BitVec.setWidth 64 (st.mem a) = BitVec.ofNat 64 byteU.toNat`
              have hlbInfo : inOrdinaryBytes a ∧ BitVec.setWidth 64 (st.mem a) = BitVec.ofNat 64 byteU.toNat := by
                unfold panMemLoadByteHOL at hlb
                dsimp only at hlb
                cases hcell : panSt.memory (panByteAlignHOL a) with
                | word cell =>
                  simp only [hcell, hbeEq] at hlb
                  split_ifs at hlb with hdomA
                  rw [hdomEq] at hdomA
                  simp only [Option.some.injEq] at hlb
                  have hordA := (ordinaryDomain_iff (panByteAlignHOL a)).mp hdomA
                  have hhe8 : heapEnd % 8 = 0 := by decide
                  have hba : (panByteAlignHOL a).toNat = (a.toNat / 8) * 8 := panByteAlignHOL_64_toNat a
                  have hinA : inOrdinaryBytes a := by
                    unfold inOrdinaryBytes at hordA ⊢; omega
                  have hwsCell : wordStoredAt st.mem (panByteAlignHOL a) cell := by
                    have := hord (panByteAlignHOL a) hdomA; rwa [hcell] at this
                  have hbyte_mem : st.mem a = byteOfWord cell (a.toNat % 8) := by
                    have hmod : a.toNat % 8 < 8 := Nat.mod_lt _ (by omega)
                    have h1 := hwsCell (a.toNat % 8) hmod
                    rwa [panByteAlignHOL_add_mod] at h1
                  refine ⟨hinA, ?_⟩
                  rw [hbyte_mem, ← hlb, panGetByteHOL_toNat_eq_byteOfWord]
                  apply BitVec.eq_of_toNat_eq
                  simp [BitVec.toNat_setWidth, BitVec.toNat_ofNat]
              have hdoBase : ∀ (b : ExpHOL 64) (off baseW : BitVec 64),
                  sizeOf b ≤ n → a = baseW + off → isImm12 off = true →
                  fastDstOk dst sidx = true →
                  (match fastExpReg? fenv b with | some _ => true | none => fastExpOk fenv dst sidx b) = true →
                  evalHOLExact panSt.toExact b = some (.val (.word baseW)) →
                  FastExpLive fenv panSt st b →
                  CodeAt st.mem st.memDomain pc
                    (match fastExpReg? fenv b with
                     | some rb => [.inst (.mem .load8 dst (.addr rb off))]
                     | none => fastCompileExp fenv dst sidx b ++ [.inst (.mem .load8 dst (.addr dst off))]) →
                  PcExecRange pc (4 * (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)) →
                  ∃ st' : AsmState 64,
                    AsmRun (mkSubmission decls K) st panSt.ffi
                      (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)
                      st' panSt.ffi ∧
                    AsmOkBase (mkSubmission decls K) st' ∧
                    st'.pc = BitVec.ofNat 64 (pc + 4 * (match fastExpReg? fenv b with | some _ => 1 | none => fastExpSteps fenv dst sidx b + 1)) ∧
                    st'.mem = st.mem ∧ st'.regs dst = BitVec.ofNat 64 byteU.toNat ∧ PresRegs dst sidx st st' := by
                intro b off baseW hsz haEq hoff12 hdOk hbok hbev hblive hbc hbr
                apply exec_fast_loadByte_core decls K hadm fenv dst sidx pc b off baseW byteU panSt st hok hpc hregsOk
                  hdOk hoff12 (haEq ▸ hlbInfo.1) (haEq ▸ hlbInfo.2) hblive
                  (fun hnone => ih dst sidx pc b st baseW hsz hok hpc hfpA hfpB hord hblive
                    (by rw [hnone] at hbok; exact hbok) hbev
                    (by rw [hnone, codeAt_append] at hbc; exact hbc.1)
                    (by rw [hnone] at hbr; simp only [Nat.mul_add, Nat.mul_one] at hbr; exact pcExecRange_sub hbr (Nat.le_refl _) (by omega)))
                  (fun x s r hbeq _ _ => by subst hbeq; simpa [evalHOLExact, PanSemStateFiniteExact.toExact] using hbev)
                  hbc hbr
              have hdoFallback : ∀ (haddrSz : sizeOf addr ≤ n),
                  fastDstOk dst sidx = true →
                  fastExpOk fenv dst sidx addr = true →
                  CodeAt st.mem st.memDomain pc (fastCompileExp fenv dst sidx addr ++ [.inst (.mem .load8 dst (.addr dst 0))]) →
                  PcExecRange pc (4 * (fastExpSteps fenv dst sidx addr + 1)) →
                  ∃ st' : AsmState 64,
                    AsmRun (mkSubmission decls K) st panSt.ffi (fastExpSteps fenv dst sidx addr + 1) st' panSt.ffi ∧
                    AsmOkBase (mkSubmission decls K) st' ∧
                    st'.pc = BitVec.ofNat 64 (pc + 4 * (fastExpSteps fenv dst sidx addr + 1)) ∧
                    st'.mem = st.mem ∧ st'.regs dst = BitVec.ofNat 64 byteU.toNat ∧ PresRegs dst sidx st st' := by
                intro hsz hdOk haok hcA hrA
                rw [codeAt_append, fastCompileExp_bytes] at hcA
                obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                  ih dst sidx pc addr st a hsz hok hpc hfpA hfpB hord
                    (fastExpLive_mono hlive (fun r hm => hm)) haok ha hcA.1
                    (pcExecRange_sub hrA (Nat.le_refl _) (by omega))
                have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                have hd := fastDstOk_props hdOk
                have hrun2 := exec_load8 decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv dst sidx addr) dst dst 0
                  ok1 pc1 (by rw [mem1, hdom1]; exact hcA.2) (pcExecRange_sub hrA (by omega) (by omega))
                  hd.1 hd.1 (isImm12_byteOk 0 (by decide))
                  (by rw [ok1.memDomain_eq, reg1, add_zero]; exact ordinaryByte_in_programDomain _ hadm a hlbInfo.1)
                exact ⟨_, AsmRun.trans hr1 hrun2,
                  ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                  by simp [updPc, Nat.mul_add, Nat.mul_one, Nat.add_assoc], by simpa [updPc, updReg] using mem1,
                  by simp [updPc, updReg, mem1, reg1, hlbInfo.2], presRegs_trans pres1 (presRegs_updReg_dst _ _)⟩
              have hdoPlain : fastDstOk dst sidx = true →
                  (match fastExpReg? fenv addr with | some _ => true | none => fastExpOk fenv dst sidx addr) = true →
                  CodeAt st.mem st.memDomain pc
                    (match fastExpReg? fenv addr with
                     | some rb => [.inst (.mem .load8 dst (.addr rb 0))]
                     | none => fastCompileExp fenv dst sidx addr ++ [.inst (.mem .load8 dst (.addr dst 0))]) →
                  PcExecRange pc (4 * (match fastExpReg? fenv addr with | some _ => 1 | none => fastExpSteps fenv dst sidx addr + 1)) →
                  ∃ st' : AsmState 64,
                    AsmRun (mkSubmission decls K) st panSt.ffi
                      (match fastExpReg? fenv addr with | some _ => 1 | none => fastExpSteps fenv dst sidx addr + 1)
                      st' panSt.ffi ∧
                    AsmOkBase (mkSubmission decls K) st' ∧
                    st'.pc = BitVec.ofNat 64 (pc + 4 * (match fastExpReg? fenv addr with | some _ => 1 | none => fastExpSteps fenv dst sidx addr + 1)) ∧
                    st'.mem = st.mem ∧ st'.regs dst = BitVec.ofNat 64 byteU.toNat ∧ PresRegs dst sidx st st' := fun hdOk haok hcA hrA =>
                hdoBase addr 0 a (by simp at he; omega) (by simp) (by decide) hdOk haok ha
                  (fastExpLive_mono hlive (fun r hm => hm)) hcA hrA
              cases addr with
              | op bop es =>
                cases bop with
                | add =>
                  rcases es with _ | ⟨b, _ | ⟨x, _ | ⟨y, _ | ⟨z, tail⟩⟩⟩⟩
                  · unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                  · unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                  · cases x with
                    | const c =>
                      unfold FastExpPost; unfold fastExpOk at hokE; unfold fastCompileExp at hcode; unfold fastExpSteps at hrange ⊢
                      simp only [Bool.and_eq_true] at hokE
                      split_ifs at hokE hcode hrange ⊢ with hc12
                      · obtain ⟨bw, hbv, haEq⟩ := evalHOLExact_add_const1 panSt b c a ha
                        exact hdoBase b c bw (by simp at he; omega) haEq hc12 hokE.1 hokE.2 hbv
                          (fastExpLive_mono hlive (fun r hm => by simp [fastRegMentioned, fastRegMentionedList, hm])) hcode hrange
                      · exact hdoFallback (by simp at he ⊢; omega) hokE.1 hokE.2 hcode hrange
                    | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                  · cases x with
                    | const c1 =>
                      cases y with
                      | const c2 =>
                        unfold FastExpPost; unfold fastExpOk at hokE; unfold fastCompileExp at hcode; unfold fastExpSteps at hrange ⊢
                        dsimp only at hokE hcode hrange ⊢
                        simp only [Bool.and_eq_true] at hokE
                        split_ifs at hokE hcode hrange ⊢ with hc12
                        · obtain ⟨bw, hbv, haEq⟩ := evalHOLExact_add_const2 panSt b c1 c2 a ha
                          exact hdoBase b (c1 + c2) bw (by simp at he; omega) haEq hc12 hokE.1 hokE.2 hbv
                            (fastExpLive_mono hlive (fun r hm => by simp [fastRegMentioned, fastRegMentionedList, hm])) hcode hrange
                        · exact hdoFallback (by simp at he ⊢; omega) hokE.1 hokE.2 hcode hrange
                      | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                    | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
                  · unfold FastExpPost
                    rw [fastExpOk_loadByte_long] at hokE
                    rw [fastCompileExp_loadByte_long] at hcode
                    rw [fastExpSteps_loadByte_long] at hrange ⊢
                    simp only [Bool.and_eq_true] at hokE
                    exact hdoPlain hokE.1 hokE.2 hcode hrange
                | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
              | _ => unfold FastExpPost; unfold fastExpOk at hokE; simp only [Bool.and_eq_true] at hokE; exact hdoPlain hokE.1 hokE.2 hcode hrange
    | shift sh e1 e2 =>
      cases e2 with
      | const k =>
        simp only [fastExpOk, Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, decide_eq_true_eq] at hokE
        obtain ⟨⟨⟨hdOk, hkLt⟩, hkPos⟩, he1Ok⟩ := hokE
        have hd := fastDstOk_props hdOk
        simp only [evalHOLExact] at heval
        cases he1 : evalHOLExact panSt.toExact e1 with
        | none => simp [he1] at heval
        | some v1 =>
          cases v1 with
          | rStruct _ | nStruct _ _ => simp [he1] at heval
          | val wl =>
            cases wl with
            | word w1 =>
              simp only [he1, wordShiftHOL_of_lt hkLt, Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at heval
              subst heval
              simp only [FastExpPost, fastCompileExp, fastExpSteps] at hcode hrange ⊢
              cases hreg1 : fastExpReg? fenv e1 with
              | some r1 =>
                rw [hreg1] at hcode hrange; dsimp only at hcode hrange
                simp only [hreg1]
                obtain ⟨x1, s1, he1Var, hlu1, hsreg1⟩ := fastExpReg?_eq_some hreg1
                have hr1Ok := (hregsOk s1 (fastEnv_lookup_mem hlu1).1 r1 hsreg1).1
                obtain ⟨w1', hv1', hr1v⟩ := hlive x1 s1 hlu1
                rw [he1Var] at he1; simp only [evalHOLExact, PanSemStateFiniteExact.toExact] at he1
                rw [he1, Option.some.injEq] at hv1'
                have hw1Eq : w1' = w1 := by cases hv1'; rfl
                rcases hw1Eq.symm with rfl; rw [hsreg1] at hr1v
                have hr1Val : st.regs r1 = w1 := hr1v (by rw [he1Var]; simp [fastRegMentioned, hlu1, hsreg1])
                have hrun := exec_shift_imm decls K st panSt.ffi pc sh dst r1 k hok hpc hcode
                  (by rw [instBytes_shift_imm]; exact hrange) hd.1 hr1Ok hkLt hkPos
                rw [instSteps_shift_imm, instBytes_shift_imm, hr1Val] at hrun
                exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
                  rfl, rfl, by simp [updPc, updReg], presRegs_updReg_dst _ _⟩
              | none =>
                rw [hreg1] at he1Ok hcode hrange; dsimp only at he1Ok hcode hrange
                simp only [hreg1, Nat.mul_add] at hrange ⊢
                rw [codeAt_append, fastCompileExp_bytes] at hcode
                obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                  ih dst sidx pc e1 st w1 (by simp at he; omega) hok hpc hfpA hfpB hord
                    (fastExpLive_mono hlive (fun r hm => by simp [fastRegMentioned, hm])) he1Ok he1 hcode.1
                    (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                have hrun2 := exec_shift_imm decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv dst sidx e1) sh dst dst k
                  ok1 pc1 (by rw [mem1, hdom1]; exact hcode.2)
                  (by rw [instBytes_shift_imm]; cases sh <;> (dsimp only at hrange ⊢; exact pcExecRange_sub hrange (by omega) (by omega))) hd.1 hd.1 hkLt hkPos
                rw [instSteps_shift_imm, instBytes_shift_imm, reg1] at hrun2
                exact ⟨_, AsmRun.trans hr1 hrun2,
                  ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                  by cases sh <;> simp [updPc, Nat.add_assoc], by simpa [updPc, updReg] using mem1,
                  by simp [updPc, updReg], presRegs_trans pres1 (presRegs_updReg_dst _ _)⟩
      | _ => simp [fastExpOk] at hokE
    | op bop es =>
      cases hsig : matchSigmaSpilled fenv sidx bop es with
      | some tup =>
        unfold FastExpPost; unfold fastExpOk at hokE; unfold fastCompileExp at hcode; unfold fastExpSteps at hrange ⊢
        simp only [Bool.and_eq_true] at hokE
        obtain ⟨hdOk, hokOp⟩ := hokE
        have hd := fastDstOk_props hdOk
        rcases tup with ⟨x1, off, k1, k2, k3, k4, k5⟩
        simp only [hsig, decide_eq_true_eq] at hokOp hcode hrange ⊢
        -- Unpack `matchSigmaSpilled`
        unfold matchSigmaSpilled at hsig
        split_ifs at hsig
        split at hsig
        · rename_i x1' k1' x2' k2' x3' k3' x4' k4' x5' k5'
          split_ifs at hsig with hcond
          · cases hlu : fenv.lookup x1' with
            | none => simp [hlu] at hsig
            | some s =>
              rw [hlu] at hsig
              dsimp only at hsig
              split_ifs at hsig with hrnone
              simp only [Option.some.injEq, Prod.mk.injEq] at hsig
              obtain ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩ := hsig
              simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hcond
              obtain ⟨⟨⟨⟨⟨⟨⟨⟨hx2, hx3⟩, hx4⟩, hx5⟩, hk1⟩, hk2⟩, hk3⟩, hk4⟩, hk5⟩ := hcond
              subst hx2 hx3 hx4 hx5
              have hsregNone : s.reg = none := Option.isNone_iff_eq_none.mp hrnone
              obtain ⟨wx, hvlx, hwsx⟩ := hlive x1' s hlu
              rw [hsregNone] at hwsx
              have hsir := hstackOk (st.regs R_FP) hfpA hfpB s (fastEnv_lookup_mem hlu).1 hsregNone
              -- Evaluate Pancake expression for sigma
              have hwEq : w = ((wordShift .lsr wx k1'.toNat ||| wordShift .lsl wx k2'.toNat) ^^^
                  (wordShift .lsr wx k3'.toNat ||| wordShift .lsl wx k4'.toNat)) ^^^
                  wordShift .lsr wx k5'.toNat := by
                simp only [evalHOLExact, evalListHOLExact, PanSemStateFiniteExact.toExact, hvlx,
                  wordShiftHOL_of_lt hk1.2, wordShiftHOL_of_lt hk2, wordShiftHOL_of_lt hk3.2,
                  wordShiftHOL_of_lt hk4, wordShiftHOL_of_lt hk5.2,
                  Option.map_some, List.all_cons, List.all_nil, Bool.and_true, valueIsWord, ↓reduceIte,
                  wordOpHOL, wordOp, List.map_cons, List.map_nil, valueWord,
                  List.foldr_cons, List.foldr_nil, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at heval
                rw [← heval]
                have h1 : ∀ a : BitVec 64, OrOp.or a 0 = a := fun a => BitVec.or_zero
                simp only [h1, bv_xor_zero, BitVec.xor_assoc]
                rfl
              rw [hwEq]
              exact exec_fast_sigmaSpilled decls K hadm fenv fw aw dst sidx pc x1' s.fpOffset k1' k2' k3' k4' k5' wx
                panSt st hok hpc hfpA hfpB hsir hwsx hdOk hokOp hk1 hk2 hk3 hk4 hk5 hcode hrange
        · simp at hsig
      | none =>
        cases es with
        | nil => unfold fastExpOk at hokE; simp [hsig] at hokE
        | cons e0 rest =>
          unfold FastExpPost
          rw [fastExpOk_op_eq fenv dst sidx bop e0 rest hsig] at hokE
          rw [fastCompileExp_op_eq fenv dst sidx bop e0 rest hsig] at hcode
          rw [fastExpSteps_op_eq fenv dst sidx bop e0 rest hsig] at hrange ⊢
          set needScratch := fastRegMentionedList fenv dst rest
          set acc := if !needScratch then dst else fastScratchReg sidx
          set nextS := if !needScratch then sidx else sidx + 1
          simp only [Bool.and_eq_true] at hokE
          obtain ⟨⟨⟨hdOk, hcommOr2⟩, hokAcc⟩, hokBody⟩ := hokE
          have hd := fastDstOk_props hdOk
          obtain ⟨ws, hevalList, hwop⟩ := evalList_words_of_op panSt heval
          cases ws with
          | nil =>
            simp only [evalListHOLExact, List.map_nil] at hevalList
            cases h0 : evalHOLExact panSt.toExact e0 with
            | none => simp [h0] at hevalList
            | some _ => cases hr : evalListHOLExact panSt.toExact rest <;> simp [h0, hr] at hevalList
          | cons w0 wsRest =>
            simp only [evalListHOLExact, List.map_cons] at hevalList
            cases he0 : evalHOLExact panSt.toExact e0 with
            | none => simp [he0] at hevalList
            | some v0 =>
              cases hrest : evalListHOLExact panSt.toExact rest with
              | none => simp [he0, hrest] at hevalList
              | some vr =>
                simp only [he0, hrest, Option.some.injEq, List.cons.injEq] at hevalList
                obtain ⟨rfl, hvr⟩ := hevalList
                rw [hvr] at hrest
                have haccOk : fastDstOk acc nextS = true := by
                  by_cases hns : needScratch = true
                  · simp only [acc, nextS, hns, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
                    have hsLt : sidx < 4 := by simpa [hns] using hokAcc
                    exact fastDstOk_of_scratch hsLt
                  · have hnsf : needScratch = false := Bool.eq_false_iff.mpr hns
                    simp only [acc, nextS, hnsf, Bool.not_false, ↓reduceIte]
                    exact hdOk
                have haccP := fastDstOk_props haccOk
                have hnotMRest : fastRegMentionedList fenv acc rest = false := by
                  by_cases hns : needScratch = true
                  · simp only [acc, hns, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
                    -- `fastScratchReg sidx` is never in any `s.reg` since all `s.reg` satisfy `r < 5 ∨ 9 ≤ r`
                    have hnsLt : sidx < 4 := by simpa [hns] using hokAcc
                    have hsb := fastScratchReg_bounds hnsLt
                    have hnotMExp : ∀ e' : ExpHOL 64, fastRegMentioned fenv (fastScratchReg sidx) e' = false := by
                      intro e'
                      suffices ∀ m (x : ExpHOL 64), sizeOf x ≤ m → fastRegMentioned fenv (fastScratchReg sidx) x = false from this _ e' (Nat.le_refl _)
                      intro m; induction m with
                      | zero => intro x hx; cases x <;> simp at hx
                      | succ m ihm =>
                        intro x hx; cases x with
                        | var vk nm =>
                          cases vk with
                          | global => rfl
                          | «local» =>
                            simp only [fastRegMentioned]
                            cases hlu : fenv.lookup nm with
                            | none => simp [hlu]
                            | some s =>
                              cases hr : s.reg with
                              | none => simp [hlu, hr]
                              | some r =>
                                have hp := hregsOk s (fastEnv_lookup_mem hlu).1 r hr
                                simp only [hlu, hr, beq_eq_false_iff_ne, ne_eq, Option.some.injEq]
                                rcases hp.2.2.2.2.2 with h1 | h2 <;> omega
                        | load _ a | loadByte a => exact ihm a (by simp at hx; omega)
                        | shift _ a b => simp [fastRegMentioned, ihm a (by simp at hx; omega), ihm b (by simp at hx; omega)]
                        | op _ xs =>
                          simp only [fastRegMentioned]
                          have hxsSz : sizeOf xs ≤ m := by simp at hx; omega
                          clear hx; induction xs with
                          | nil => rfl
                          | cons y ys ihy => simp [fastRegMentionedList, ihm y (by simp at hxsSz; omega), ihy (by simp at hxsSz; omega)]
                        | _ => rfl
                    suffices ∀ xs, fastRegMentionedList fenv (fastScratchReg sidx) xs = false from this rest
                    intro xs; induction xs with
                    | nil => rfl
                    | cons y ys ihy => simp [fastRegMentionedList, hnotMExp y, ihy]
                  · have hnsf : needScratch = false := Bool.eq_false_iff.mpr hns
                    simp only [acc, hnsf, Bool.not_false, ↓reduceIte]
                    exact hnsf
                -- Live locals for `e0` and elements of `rest`
                have hliveE0 : FastExpLive fenv panSt st e0 :=
                  fastExpLive_mono hlive (fun r hm => by simp [fastRegMentioned, fastRegMentionedList, hm])
                have hliveRest0 : ∀ a ∈ rest, FastExpLive fenv panSt st a := by
                  intro a ha
                  apply fastExpLive_mono hlive
                  intro r hm
                  simp only [fastRegMentioned, fastRegMentionedList, Bool.or_eq_true]
                  right
                  suffices ∀ xs, a ∈ xs → fastRegMentionedList fenv r xs = true from this rest ha
                  intro xs hax; induction xs with
                  | nil => cases hax
                  | cons y ys ihy =>
                    simp only [List.mem_cons] at hax
                    simp only [fastRegMentionedList, Bool.or_eq_true]
                    rcases hax with rfl | hm'
                    · exact Or.inl hm
                    · exact Or.inr (ihy hm')
                -- Compile body into `acc`
                set bodyAsm : List (HolAsm 64) := fastOpBody fenv bop acc nextS e0 rest
                set bodyS : Nat := fastOpBodySteps fenv bop acc nextS e0 rest
                have hbodyBytes : progBytesLen bodyAsm = 4 * bodyS := by
                  have hfull := fastCompileExp_bytes fenv dst sidx (.op bop (e0 :: rest))
                  rw [fastCompileExp_op_eq fenv dst sidx bop e0 rest hsig,
                      fastExpSteps_op_eq fenv dst sidx bop e0 rest hsig] at hfull
                  dsimp only [bodyAsm, bodyS, acc, nextS, needScratch]
                  by_cases hns : needScratch = true
                  · simp only [needScratch] at hns
                    simp only [hns, Bool.not_true, Bool.false_eq_true, ↓reduceIte,
                      progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_zero] at hfull ⊢
                    have : instBytes (.inst (.arith (.binop .or dst (fastScratchReg sidx) (.reg (fastScratchReg sidx))))) = 4 := by
                      rw [instBytes_eq_four_mul]; rfl
                    omega
                  · have hnsf : needScratch = false := Bool.eq_false_iff.mpr hns
                    simp only [needScratch] at hnsf
                    simp only [hnsf, Bool.not_false, Bool.false_eq_true, ↓reduceIte, Nat.add_zero] at hfull ⊢
                    exact hfull
                have hcodeBody : CodeAt st.mem st.memDomain pc bodyAsm := by
                  by_cases hns : needScratch = true
                  · simp only [hns, ↓reduceIte, codeAt_append] at hcode; exact hcode.1
                  · have hnsf : needScratch = false := Bool.eq_false_iff.mpr hns
                    simp only [hnsf, Bool.false_eq_true, ↓reduceIte] at hcode; exact hcode
                have hrangeBody : PcExecRange pc (4 * bodyS) := by
                  by_cases hns : needScratch = true
                  · simp only [hns, ↓reduceIte, Nat.mul_add, Nat.mul_one] at hrange; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega)
                  · have hnsf : needScratch = false := Bool.eq_false_iff.mpr hns
                    simp only [hnsf, Bool.false_eq_true, ↓reduceIte, Nat.add_zero] at hrange; exact hrange
                -- Helper to wrap `bodyAsm` execution with optional trailing `or dst, acc, acc`
                have hfinish : (∃ stB : AsmState 64,
                    AsmRun (mkSubmission decls K) st panSt.ffi bodyS stB panSt.ffi ∧
                    AsmOkBase (mkSubmission decls K) stB ∧
                    stB.pc = BitVec.ofNat 64 (pc + 4 * bodyS) ∧
                    stB.mem = st.mem ∧ stB.regs acc = w ∧ PresRegs acc nextS st stB) →
                    ∃ st' : AsmState 64,
                      AsmRun (mkSubmission decls K) st panSt.ffi (bodyS + if needScratch = true then 1 else 0) st' panSt.ffi ∧
                      AsmOkBase (mkSubmission decls K) st' ∧
                      st'.pc = BitVec.ofNat 64 (pc + 4 * (bodyS + if needScratch = true then 1 else 0)) ∧
                      st'.mem = st.mem ∧ st'.regs dst = w ∧ PresRegs dst sidx st st' := by
                  rintro ⟨stB, hrB, okB, pcB, memB, regB, presB⟩
                  by_cases hns : needScratch = true
                  · simp only [hns, ↓reduceIte, Nat.mul_add, Nat.mul_one] at hcode hrange ⊢
                    have hsLt : sidx < 4 := by simpa [hns] using hokAcc
                    rw [codeAt_append, hbodyBytes] at hcode
                    have hdomB : stB.memDomain = st.memDomain := by rw [okB.memDomain_eq, hok.memDomain_eq]
                    have hmv := exec_binop_reg decls K stB panSt.ffi (pc + 4 * bodyS) .or dst acc acc
                      okB pcB (by rw [memB, hdomB]; exact hcode.2)
                      (pcExecRange_sub hrange (by omega) (by omega)) hd.1 haccP.1 haccP.1
                    rw [binopUpd_eq_updReg, regB] at hmv
                    have hpresB' : PresRegs dst sidx st stB := by
                      have haccEq : acc = fastScratchReg sidx := by simp [acc, hns]
                      have hnextEq : nextS = sidx + 1 := by simp [nextS, hns]
                      rw [haccEq, hnextEq] at presB
                      exact presRegs_weaken_scratch (Nat.le_refl _) hsLt presB
                    exact ⟨_, AsmRun.trans hrB hmv,
                      ⟨okB.memDomain_eq, okB.lr_eq, okB.be_eq, okB.align_eq, okB.not_failed⟩,
                      by simp [updPc, Nat.add_assoc], by simpa [updPc, updReg] using memB,
                      by simp [updPc, updReg, evalBinOp64], presRegs_trans hpresB' (presRegs_updReg_dst _ _)⟩
                  · have hnsf : needScratch = false := Bool.eq_false_iff.mpr hns
                    have haccEq : acc = dst := by simp [acc, hnsf]
                    have hnextEq : nextS = sidx := by simp [nextS, hnsf]
                    simp only [hnsf, Bool.false_eq_true, ↓reduceIte, Nat.add_zero]
                    rw [haccEq] at regB
                    rw [haccEq, hnextEq] at presB
                    exact ⟨stB, hrB, okB, pcB, memB, regB, presB⟩
                apply hfinish
                -- Dispatch on `rest`: `[]`, `[a]`, `a1 :: a2 :: rest3`
                cases rest with
                | nil =>
                  simp only [evalListHOLExact, Option.some.injEq] at hrest
                  have hws0 : wsRest = [] := by cases wsRest <;> simp at hrest ⊢
                  subst hws0
                  have hcomm : isCommutativeBinOp bop = true := by simp at hcommOr2; exact hcommOr2
                  rw [wordOpHOL_one bop hcomm w0, Option.some.injEq] at hwop; subst hwop
                  dsimp only [bodyAsm, bodyS, fastOpBody, fastOpBodySteps] at hcodeBody hrangeBody ⊢
                  dsimp only [fastOpBodyOk] at hokBody
                  exact ih acc nextS pc e0 st w0 (by simp at he; omega) hok hpc hfpA hfpB hord hliveE0 hokBody he0 hcodeBody hrangeBody
                | cons a rest2 =>
                  cases wsRest with
                  | nil =>
                    simp only [evalListHOLExact, List.map_nil] at hrest
                    cases ha : evalHOLExact panSt.toExact a with
                    | none => simp [ha] at hrest
                    | some _ => cases hr : evalListHOLExact panSt.toExact rest2 <;> simp [ha, hr] at hrest
                  | cons wa wsRest2 =>
                    simp only [evalListHOLExact, List.map_cons] at hrest
                    cases ha : evalHOLExact panSt.toExact a with
                    | none => simp [ha] at hrest
                    | some va =>
                      cases hr2 : evalListHOLExact panSt.toExact rest2 with
                      | none => simp [ha, hr2] at hrest
                      | some vr2 =>
                        simp only [ha, hr2, Option.some.injEq, List.cons.injEq] at hrest
                        obtain ⟨rfl, hvr2⟩ := hrest
                        rw [hvr2] at hr2
                        cases rest2 with
                        | nil =>
                          have hws2 : wsRest2 = [] := by
                            simp only [evalListHOLExact, Option.some.injEq] at hr2
                            cases wsRest2 <;> simp at hr2 ⊢
                          subst hws2
                          rw [wordOpHOL_two bop w0 wa, Option.some.injEq] at hwop; subst hwop
                          dsimp only [bodyAsm, bodyS, fastOpBody, fastOpBodySteps] at hcodeBody hrangeBody ⊢
                          dsimp only [fastOpBodyOk] at hokBody
                          have hliveA : FastExpLive fenv panSt st a := hliveRest0 a (by simp)
                          cases hreg0 : fastExpReg? fenv e0 with
                          | some r0 =>
                            obtain ⟨x0, s0, he0Var, hlu0, hsreg0⟩ := fastExpReg?_eq_some hreg0
                            have hr0Ok := (hregsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0).1
                            obtain ⟨w0', hv0', hr0v⟩ := hliveE0 x0 s0 hlu0
                            rw [he0Var] at he0; simp only [evalHOLExact, PanSemStateFiniteExact.toExact] at he0
                            rw [he0, Option.some.injEq] at hv0'
                            have hw0Eq : w0' = w0 := by cases hv0'; rfl
                            rcases hw0Eq.symm with rfl; rw [hsreg0] at hr0v
                            have hr0Val : st.regs r0 = w0 := hr0v (by rw [he0Var]; simp [fastRegMentioned, hlu0, hsreg0])
                            cases hregA : fastExpReg? fenv a with
                            | some ra =>
                              simp only [hreg0, hregA] at hcodeBody hrangeBody ⊢
                              obtain ⟨xa, sa, haVar, hluA, hsregA⟩ := fastExpReg?_eq_some hregA
                              have hraOk := (hregsOk sa (fastEnv_lookup_mem hluA).1 ra hsregA).1
                              obtain ⟨wa', hva', hrav⟩ := hliveA xa sa hluA
                              rw [haVar] at ha; simp only [evalHOLExact, PanSemStateFiniteExact.toExact] at ha
                              rw [ha, Option.some.injEq] at hva'
                              have hwaEq : wa' = wa := by cases hva'; rfl
                              rcases hwaEq.symm with rfl; rw [hsregA] at hrav
                              have hraVal : st.regs ra = wa := hrav (by rw [haVar]; simp [fastRegMentioned, hluA, hsregA])
                              have hrun := exec_binop_reg decls K st panSt.ffi pc bop acc r0 ra hok hpc hcodeBody hrangeBody haccP.1 hr0Ok hraOk
                              rw [binopUpd_eq_updReg, hr0Val, hraVal] at hrun
                              exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
                                rfl, rfl, by simp [updPc, updReg], presRegs_updReg_dst _ _⟩
                            | none =>
                              rw [hreg0, hregA] at hokBody hcodeBody hrangeBody; dsimp only at hokBody hcodeBody hrangeBody
                              simp only [hreg0, hregA]
                              cases a with
                              | const wc =>
                                simp only [evalHOLExact, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha
                                subst ha
                                dsimp only at hokBody hcodeBody hrangeBody ⊢
                                split_ifs at hokBody hcodeBody hrangeBody ⊢ with himm
                                · have hrun := exec_binop_imm decls K st panSt.ffi pc bop acc r0 wc hok hpc hcodeBody hrangeBody haccP.1 hr0Ok (isBinopImmOk_valid bop wc himm)
                                  rw [binopUpd_eq_updReg, hr0Val] at hrun
                                  exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
                                    rfl, rfl, by simp [updPc, updReg], presRegs_updReg_dst _ _⟩
                                · simp only [Nat.mul_add, Nat.mul_one] at hrangeBody ⊢
                                  have hnsLt : nextS < 4 := of_decide_eq_true hokBody
                                  have hsrP := fastScratchReg_props hnsLt
                                  have hneR0Sr : r0 ≠ fastScratchReg nextS := by
                                    have hp := (hregsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0).2.2.2.2.2
                                    have hsb := fastScratchReg_bounds hnsLt
                                    rcases hp with h1 | h2 <;> omega
                                  obtain ⟨hcC, hcB⟩ := codeAt_cons.mp hcodeBody
                                  have hcsEq := instSteps_const_eq_fastConstSteps (fastScratchReg nextS) wc
                                  have hcbEq : instBytes (.inst (.const (fastScratchReg nextS) wc)) = 4 * fastConstSteps wc := by
                                    rw [instBytes_eq_four_mul, hcsEq]
                                  rw [hcbEq] at hcB
                                  have hr1 := exec_const decls K st panSt.ffi pc (fastScratchReg nextS) wc hok hpc
                                    (codeAt_cons.mpr ⟨hcC, codeAt_nil _ _ _⟩)
                                    (by rw [hcbEq]; exact pcExecRange_sub hrangeBody (Nat.le_refl _) (by omega)) hsrP.1
                                  rw [hcsEq, hcbEq] at hr1
                                  let s1 := updPc (BitVec.ofNat 64 (pc + 4 * fastConstSteps wc)) (updReg (fastScratchReg nextS) wc st)
                                  have ok1 : AsmOkBase (mkSubmission decls K) s1 := ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
                                  have hr2 := exec_binop_reg decls K s1 panSt.ffi (pc + 4 * fastConstSteps wc) bop acc r0 (fastScratchReg nextS)
                                    ok1 rfl hcB (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 hr0Ok hsrP.1
                                  rw [binopUpd_eq_updReg] at hr2
                                  have hs1r0 : s1.regs r0 = w0 := by simp [s1, updPc, updReg, hneR0Sr, hr0Val]
                                  have hs1sr : s1.regs (fastScratchReg nextS) = wc := by simp [s1, updPc, updReg]
                                  rw [hs1r0, hs1sr] at hr2
                                  exact ⟨_, AsmRun.trans hr1 hr2,
                                    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
                                    by simp [updPc, Nat.add_assoc], rfl, by simp [updPc, updReg],
                                    presRegs_trans (presRegs_updReg_scratch (Nat.le_refl _) hnsLt _ _) (presRegs_updReg_dst _ _)⟩
                              | _ =>
                                dsimp only at hokBody hcodeBody hrangeBody ⊢
                                split_ifs at hokBody hcodeBody hrangeBody ⊢ with hcf
                                · simp only [Bool.and_eq_true, bne_iff_ne, Bool.not_eq_true'] at hcf
                                  simp only [Nat.mul_add, Nat.mul_one] at hrangeBody ⊢
                                  rw [codeAt_append, fastCompileExp_bytes] at hcodeBody
                                  obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                                    ih acc nextS pc _ st wa (by simp at he ⊢; omega) hok hpc hfpA hfpB hord hliveA hokBody ha hcodeBody.1
                                      (pcExecRange_sub hrangeBody (Nat.le_refl _) (by omega))
                                  have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                                  have hr0St1 : st1.regs r0 = w0 := by
                                    have hp := (hregsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0).2.2.2.2.2
                                    rw [pres1 r0 hcf.1.2.symm (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega), hr0Val]
                                  have hr2 := exec_binop_reg decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv acc nextS _) bop acc acc r0
                                    ok1 pc1 (by rw [mem1, hdom1]; exact hcodeBody.2)
                                    (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 haccP.1 hr0Ok
                                  rw [binopUpd_eq_updReg, reg1, hr0St1, evalBinOp64_comm hcf.1.1] at hr2
                                  exact ⟨_, AsmRun.trans hr1 hr2,
                                    ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                                    by simp [updPc, Nat.add_assoc], by simpa [updPc, updReg] using mem1,
                                    by simp [updPc, updReg], presRegs_trans pres1 (presRegs_updReg_dst _ _)⟩
                                · simp only [Bool.and_eq_true, decide_eq_true_eq] at hokBody
                                  simp only [Nat.mul_add, Nat.mul_one] at hrangeBody ⊢
                                  have hnsLt : nextS < 4 := hokBody.1
                                  have hsrP := fastScratchReg_props hnsLt
                                  rw [codeAt_append, fastCompileExp_bytes] at hcodeBody
                                  obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                                    ih (fastScratchReg nextS) (nextS + 1) pc _ st wa (by simp at he ⊢; omega)
                                      hok hpc hfpA hfpB hord hliveA hokBody.2 ha hcodeBody.1
                                      (pcExecRange_sub hrangeBody (Nat.le_refl _) (by omega))
                                  have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                                  have hr0St1 : st1.regs r0 = w0 := by
                                    have hp := (hregsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0).2.2.2.2.2
                                    have hsb0 := fastScratchReg_bounds hnsLt
                                    rw [pres1 r0 (by rcases hp with h1 | h2 <;> omega)
                                      (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega), hr0Val]
                                  have hr2 := exec_binop_reg decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv (fastScratchReg nextS) (nextS + 1) _)
                                    bop acc r0 (fastScratchReg nextS) ok1 pc1 (by rw [mem1, hdom1]; exact hcodeBody.2)
                                    (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 hr0Ok hsrP.1
                                  rw [binopUpd_eq_updReg, hr0St1, reg1] at hr2
                                  exact ⟨_, AsmRun.trans hr1 hr2,
                                    ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                                    by simp [updPc, Nat.add_assoc], by simpa [updPc, updReg] using mem1,
                                    by simp [updPc, updReg],
                                    presRegs_trans (presRegs_weaken_scratch (Nat.le_refl _) hnsLt pres1) (presRegs_updReg_dst _ _)⟩
                          | none =>
                            cases hregA : fastExpReg? fenv a with
                            | some ra =>
                              rw [hreg0, hregA] at hokBody hcodeBody hrangeBody; dsimp only at hokBody hcodeBody hrangeBody
                              simp only [hreg0, hregA]
                              obtain ⟨xa, sa, haVar, hluA, hsregA⟩ := fastExpReg?_eq_some hregA
                              have hraOk := (hregsOk sa (fastEnv_lookup_mem hluA).1 ra hsregA).1
                              obtain ⟨wa', hva', hrav⟩ := hliveA xa sa hluA
                              rw [haVar] at ha; simp only [evalHOLExact, PanSemStateFiniteExact.toExact] at ha
                              rw [ha, Option.some.injEq] at hva'
                              have hwaEq : wa' = wa := by cases hva'; rfl
                              rcases hwaEq.symm with rfl; rw [hsregA] at hrav
                              have hraVal : st.regs ra = wa := hrav (by rw [haVar]; simp [fastRegMentioned, hluA, hsregA])
                              split_ifs at hokBody hcodeBody hrangeBody ⊢ with hcf
                              · simp only [Bool.and_eq_true, bne_iff_ne, Bool.not_eq_true'] at hcf
                                simp only [Nat.mul_add, Nat.mul_one] at hrangeBody ⊢
                                rw [codeAt_append, fastCompileExp_bytes] at hcodeBody
                                obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                                  ih acc nextS pc e0 st w0 (by simp at he; omega) hok hpc hfpA hfpB hord hliveE0 hokBody he0 hcodeBody.1
                                    (pcExecRange_sub hrangeBody (Nat.le_refl _) (by omega))
                                have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                                have hraSt1 : st1.regs ra = wa := by
                                  have hp := (hregsOk sa (fastEnv_lookup_mem hluA).1 ra hsregA).2.2.2.2.2
                                  rw [pres1 ra hcf.1.symm (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega), hraVal]
                                have hr2 := exec_binop_reg decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv acc nextS e0) bop acc acc ra
                                  ok1 pc1 (by rw [mem1, hdom1]; exact hcodeBody.2)
                                  (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 haccP.1 hraOk
                                rw [binopUpd_eq_updReg, reg1, hraSt1] at hr2
                                exact ⟨_, AsmRun.trans hr1 hr2,
                                  ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                                  by simp [updPc, Nat.add_assoc], by simpa [updPc, updReg] using mem1,
                                  by simp [updPc, updReg], presRegs_trans pres1 (presRegs_updReg_dst _ _)⟩
                              · simp only [Bool.and_eq_true, decide_eq_true_eq] at hokBody
                                simp only [Nat.mul_add, Nat.mul_one] at hrangeBody ⊢
                                have hnsLt : nextS < 4 := hokBody.1
                                have hsrP := fastScratchReg_props hnsLt
                                rw [codeAt_append, fastCompileExp_bytes] at hcodeBody
                                obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                                  ih (fastScratchReg nextS) (nextS + 1) pc e0 st w0 (by simp at he; omega)
                                    hok hpc hfpA hfpB hord hliveE0 hokBody.2 he0 hcodeBody.1
                                    (pcExecRange_sub hrangeBody (Nat.le_refl _) (by omega))
                                have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                                have hraSt1 : st1.regs ra = wa := by
                                  have hp := (hregsOk sa (fastEnv_lookup_mem hluA).1 ra hsregA).2.2.2.2.2
                                  have hsb0 := fastScratchReg_bounds hnsLt
                                  rw [pres1 ra (by rcases hp with h1 | h2 <;> omega)
                                    (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega), hraVal]
                                have hr2 := exec_binop_reg decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv (fastScratchReg nextS) (nextS + 1) e0)
                                  bop acc (fastScratchReg nextS) ra ok1 pc1 (by rw [mem1, hdom1]; exact hcodeBody.2)
                                  (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 hsrP.1 hraOk
                                rw [binopUpd_eq_updReg, reg1, hraSt1] at hr2
                                exact ⟨_, AsmRun.trans hr1 hr2,
                                  ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                                  by simp [updPc, Nat.add_assoc], by simpa [updPc, updReg] using mem1,
                                  by simp [updPc, updReg],
                                  presRegs_trans (presRegs_weaken_scratch (Nat.le_refl _) hnsLt pres1) (presRegs_updReg_dst _ _)⟩
                            | none =>
                              simp only [hreg0, hregA, Bool.and_eq_true, Nat.mul_add] at hokBody hcodeBody hrangeBody ⊢
                              rw [codeAt_append, fastCompileExp_bytes] at hcodeBody
                              obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                                ih acc nextS pc e0 st w0 (by simp at he; omega) hok hpc hfpA hfpB hord hliveE0 hokBody.1 he0 hcodeBody.1
                                  (pcExecRange_sub hrangeBody (Nat.le_refl _) (by omega))
                              have hfp1 : st1.regs R_FP = st.regs R_FP :=
                                pres1 R_FP haccP.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                              have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                              have hnotMA := (fastRegMentionedList_cons hnotMRest).1
                              have hliveA1 := fastExpLive_step hregsOk hliveA mem1 hfp1 pres1 hnotMA
                              -- Execute single step for `[a]` (works for ALL 5 `BinOp`s including `.sub`!)
                              simp only [fastCompileOpRest, fastExpOpRestSteps, fastExpOpRestOk, hregA,
                                List.append_nil, Nat.add_zero, Bool.and_true] at hokBody hcodeBody hrangeBody ⊢
                              cases a with
                              | const wc =>
                                simp only [evalHOLExact, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha
                                subst ha
                                dsimp only at hokBody hcodeBody hrangeBody ⊢
                                split_ifs at hokBody hcodeBody hrangeBody ⊢ with himm
                                · have hr2 := exec_binop_imm decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv acc nextS e0)
                                    bop acc acc wc ok1 pc1 (by rw [mem1, hdom1]; exact hcodeBody.2)
                                    (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 haccP.1 (isBinopImmOk_valid bop wc himm)
                                  rw [binopUpd_eq_updReg, reg1] at hr2
                                  exact ⟨_, AsmRun.trans hr1 hr2,
                                    ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                                    by simp [updPc, Nat.add_assoc], by simpa [updPc, updReg] using mem1,
                                    by simp [updPc, updReg], presRegs_trans pres1 (presRegs_updReg_dst _ _)⟩
                                · simp only [Nat.mul_add, Nat.mul_one] at hrangeBody ⊢
                                  have hnsLt : nextS < 4 := of_decide_eq_true hokBody.2
                                  have hsrP := fastScratchReg_props hnsLt
                                  have hneAccSr : acc ≠ fastScratchReg nextS := haccP.2.2.2.2.2 nextS (Nat.le_refl _) hnsLt
                                  obtain ⟨hcC, hcB⟩ := codeAt_cons.mp hcodeBody.2
                                  have hcsEq := instSteps_const_eq_fastConstSteps (fastScratchReg nextS) wc
                                  have hcbEq : instBytes (.inst (.const (fastScratchReg nextS) wc)) = 4 * fastConstSteps wc := by
                                    rw [instBytes_eq_four_mul, hcsEq]
                                  rw [hcbEq] at hcB
                                  have hr2 := exec_const decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv acc nextS e0)
                                    (fastScratchReg nextS) wc ok1 pc1 (by rw [mem1, hdom1]; exact codeAt_cons.mpr ⟨hcC, codeAt_nil _ _ _⟩)
                                    (by rw [hcbEq]; exact pcExecRange_sub hrangeBody (by omega) (by omega)) hsrP.1
                                  rw [hcsEq, hcbEq] at hr2
                                  let st2 := updPc (BitVec.ofNat 64 (pc + 4 * fastExpSteps fenv acc nextS e0 + 4 * fastConstSteps wc))
                                    (updReg (fastScratchReg nextS) wc st1)
                                  have ok2 : AsmOkBase (mkSubmission decls K) st2 := ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩
                                  have hr3 := exec_binop_reg decls K st2 panSt.ffi (pc + 4 * fastExpSteps fenv acc nextS e0 + 4 * fastConstSteps wc)
                                    bop acc acc (fastScratchReg nextS) ok2 rfl (by change CodeAt st1.mem st1.memDomain _ _; rw [mem1, hdom1]; exact hcB)
                                    (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 haccP.1 hsrP.1
                                  rw [binopUpd_eq_updReg] at hr3
                                  have hst2Acc : st2.regs acc = w0 := by simp [st2, updPc, updReg, hneAccSr, reg1]
                                  have hst2Sr : st2.regs (fastScratchReg nextS) = wc := by simp [st2, updPc, updReg]
                                  rw [hst2Acc, hst2Sr] at hr3
                                  exact ⟨_, AsmRun.trans hr1 (AsmRun.trans hr2 hr3),
                                    ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩,
                                    by simp [updPc, Nat.add_assoc], by simpa [st2, updPc, updReg] using mem1,
                                    by simp [updPc, updReg],
                                    presRegs_trans pres1 (presRegs_trans (presRegs_updReg_scratch (Nat.le_refl _) hnsLt _ _) (presRegs_updReg_dst _ _))⟩
                              | _ =>
                                simp only [Bool.and_eq_true, decide_eq_true_eq] at hokBody
                                simp only [Nat.mul_add, Nat.mul_one] at hrangeBody ⊢
                                have hnsLt : nextS < 4 := hokBody.2.1
                                have hsrP := fastScratchReg_props hnsLt
                                have hneAccSr : acc ≠ fastScratchReg nextS := haccP.2.2.2.2.2 nextS (Nat.le_refl _) hnsLt
                                rw [codeAt_append, fastCompileExp_bytes] at hcodeBody
                                obtain ⟨st2, hr2, ok2, pc2, mem2, sr2, pres2⟩ :=
                                  ih (fastScratchReg nextS) (nextS + 1) (pc + 4 * fastExpSteps fenv acc nextS e0) _ st1 wa
                                    (by simp at he ⊢; omega) ok1 pc1 (by rw [hfp1]; exact hfpA) (by rw [hfp1]; exact hfpB)
                                    (by rw [mem1]; exact hord) hliveA1 hokBody.2.2 ha (by rw [mem1, hdom1]; exact hcodeBody.2.1)
                                    (pcExecRange_sub hrangeBody (by omega) (by omega))
                                have hdom2 : st2.memDomain = st.memDomain := by rw [ok2.memDomain_eq, hok.memDomain_eq]
                                have hst2Acc : st2.regs acc = w0 := by
                                  rw [pres2 acc hneAccSr (fun k hk1 hk2 => haccP.2.2.2.2.2 k (by omega) hk2), reg1]
                                have hr3 := exec_binop_reg decls K st2 panSt.ffi
                                  (pc + 4 * fastExpSteps fenv acc nextS e0 + 4 * fastExpSteps fenv (fastScratchReg nextS) (nextS + 1) _)
                                  bop acc acc (fastScratchReg nextS) ok2 pc2 (by rw [mem2, mem1, hdom2]; exact hcodeBody.2.2)
                                  (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 haccP.1 hsrP.1
                                rw [binopUpd_eq_updReg, hst2Acc, sr2] at hr3
                                exact ⟨_, AsmRun.trans hr1 (AsmRun.trans hr2 hr3),
                                  ⟨ok2.memDomain_eq, ok2.lr_eq, ok2.be_eq, ok2.align_eq, ok2.not_failed⟩,
                                  by simp [updPc, Nat.add_assoc], by simpa [updPc, updReg] using mem2.trans mem1,
                                  by simp [updPc, updReg],
                                  presRegs_trans pres1 (presRegs_trans (presRegs_weaken_scratch (Nat.le_refl _) hnsLt pres2) (presRegs_updReg_dst _ _))⟩
                        | cons a2 rest3 =>
                          have hcomm : isCommutativeBinOp bop = true := by
                            simp only [Bool.or_eq_true, decide_eq_true_eq, beq_iff_eq, List.length_cons] at hcommOr2
                            rcases hcommOr2 with hc | hlen; exact hc; omega
                          rw [wordOpHOL_foldl_eq hcomm w0 (wa :: wsRest2), Option.some.injEq] at hwop; subst hwop
                          dsimp only [bodyAsm, bodyS, fastOpBody, fastOpBodySteps] at hcodeBody hrangeBody ⊢
                          dsimp only [fastOpBodyOk] at hokBody
                          have hrunStd : fastExpOk fenv acc nextS e0 = true →
                              fastExpOpRestOk fenv bop nextS (a :: a2 :: rest3) = true →
                              CodeAt st.mem st.memDomain pc (fastCompileExp fenv acc nextS e0 ++ fastCompileOpRest fenv bop acc nextS (a :: a2 :: rest3)) →
                              PcExecRange pc (4 * (fastExpSteps fenv acc nextS e0 + fastExpOpRestSteps fenv bop nextS (a :: a2 :: rest3))) →
                              ∃ stB : AsmState 64,
                                AsmRun (mkSubmission decls K) st panSt.ffi
                                  (fastExpSteps fenv acc nextS e0 + fastExpOpRestSteps fenv bop nextS (a :: a2 :: rest3)) stB panSt.ffi ∧
                                AsmOkBase (mkSubmission decls K) stB ∧
                                stB.pc = BitVec.ofNat 64 (pc + 4 * (fastExpSteps fenv acc nextS e0 + fastExpOpRestSteps fenv bop nextS (a :: a2 :: rest3))) ∧
                                stB.mem = st.mem ∧
                                stB.regs acc = List.foldl (evalBinOp64 bop) w0 (wa :: wsRest2) ∧
                                PresRegs acc nextS st stB := by
                            intro h0ok hrok hcS hrS
                            simp only [Nat.mul_add] at hrS
                            rw [codeAt_append, fastCompileExp_bytes] at hcS
                            obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                              ih acc nextS pc e0 st w0 (by simp at he; omega) hok hpc hfpA hfpB hord hliveE0 h0ok he0 hcS.1
                                (pcExecRange_sub hrS (Nat.le_refl _) (by omega))
                            have hfp1 : st1.regs R_FP = st.regs R_FP :=
                              pres1 R_FP haccP.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                            have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                            have hliveR1 : ∀ b ∈ (a :: a2 :: rest3), FastExpLive fenv panSt st1 b := fun b hb =>
                              fastExpLive_step hregsOk (hliveRest0 b hb) mem1 hfp1 pres1
                                (fastRegMentioned_of_mem_list hnotMRest hb)
                            have hevalR : evalListHOLExact panSt.toExact (a :: a2 :: rest3) =
                                some ((wa :: wsRest2).map (fun x => ValueHOL.val (.word x))) := by
                              unfold evalListHOLExact; rw [ha, hr2]; rfl
                            obtain ⟨st2, hr2', ok2, pc2, mem2, reg2, pres2⟩ :=
                              ihOpRest bop hcomm acc nextS (pc + 4 * fastExpSteps fenv acc nextS e0)
                                (a :: a2 :: rest3) st1 w0 (wa :: wsRest2) (by simp at he ⊢; omega)
                                ok1 pc1 (by rw [hfp1]; exact hfpA) (by rw [hfp1]; exact hfpB) (by rw [mem1]; exact hord)
                                reg1 haccOk hnotMRest hliveR1 hrok hevalR (by rw [mem1, hdom1]; exact hcS.2)
                                (pcExecRange_sub hrS (by omega) (by omega))
                            exact ⟨st2, AsmRun.trans hr1 hr2', ok2,
                              by simpa only [Nat.mul_add, Nat.add_assoc] using pc2,
                              mem2.trans mem1, reg2, presRegs_trans pres1 pres2⟩
                          cases hreg0 : fastExpReg? fenv e0 with
                          | none =>
                            simp only [hreg0, Bool.and_eq_true] at hokBody hcodeBody hrangeBody ⊢
                            exact hrunStd hokBody.1 hokBody.2 hcodeBody hrangeBody
                          | some r0 =>
                            simp only [hreg0] at hokBody hcodeBody hrangeBody ⊢
                            split_ifs at hokBody hcodeBody hrangeBody ⊢ with hcf
                            · simp only [Bool.and_eq_true, bne_iff_ne, Bool.not_eq_true'] at hcf hokBody
                              obtain ⟨x0, s0, he0Var, hlu0, hsreg0⟩ := fastExpReg?_eq_some hreg0
                              have hr0Ok := (hregsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0).1
                              obtain ⟨w0', hv0', hr0v⟩ := hliveE0 x0 s0 hlu0
                              rw [he0Var] at he0; simp only [evalHOLExact, PanSemStateFiniteExact.toExact] at he0
                              rw [he0, Option.some.injEq] at hv0'
                              have hw0Eq : w0' = w0 := by cases hv0'; rfl
                              rcases hw0Eq.symm with rfl; rw [hsreg0] at hr0v
                              have hr0Val : st.regs r0 = w0 := hr0v (by rw [he0Var]; simp [fastRegMentioned, hlu0, hsreg0])
                              rw [codeAt_append, codeAt_append, progBytesLen_append, fastCompileExp_bytes,
                                progBytesLen_cons, progBytesLen_nil, Nat.add_zero] at hcodeBody
                              have hb1 : instBytes (.inst (.arith (.binop bop acc acc (.reg r0)))) = 4 := by
                                rw [instBytes_eq_four_mul]; cases bop <;> rfl
                              rw [hb1] at hcodeBody
                              simp only [Nat.mul_add, Nat.mul_one] at hrangeBody ⊢
                              obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                                ih acc nextS pc a st wa (by simp at he; omega) hok hpc hfpA hfpB hord
                                  (hliveRest0 a (by simp)) hokBody.1 ha hcodeBody.1.1
                                  (pcExecRange_sub hrangeBody (Nat.le_refl _) (by omega))
                              have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hok.memDomain_eq]
                              have hr0St1 : st1.regs r0 = w0 := by
                                have hp := (hregsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0).2.2.2.2.2
                                rw [pres1 r0 hcf.1.1.2.symm (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega), hr0Val]
                              have hr2' := exec_binop_reg decls K st1 panSt.ffi (pc + 4 * fastExpSteps fenv acc nextS a)
                                bop acc acc r0 ok1 pc1 (by rw [mem1, hdom1]; exact hcodeBody.1.2)
                                (pcExecRange_sub hrangeBody (by omega) (by omega)) haccP.1 haccP.1 hr0Ok
                              rw [binopUpd_eq_updReg, reg1, hr0St1, evalBinOp64_comm hcomm] at hr2'
                              let st2 := updPc (BitVec.ofNat 64 (pc + 4 * fastExpSteps fenv acc nextS a + 4))
                                (updReg acc (evalBinOp64 bop w0 wa) st1)
                              have ok2 : AsmOkBase (mkSubmission decls K) st2 :=
                                ⟨ok1.memDomain_eq, ok1.lr_eq, ok1.be_eq, ok1.align_eq, ok1.not_failed⟩
                              have pres12 : PresRegs acc nextS st st2 := presRegs_trans pres1 (presRegs_updReg_dst _ _)
                              have hfp2 : st2.regs R_FP = st.regs R_FP :=
                                pres12 R_FP haccP.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                              have hnotMR2 := (fastRegMentionedList_cons hnotMRest).2
                              have hliveR2 : ∀ b ∈ (a2 :: rest3), FastExpLive fenv panSt st2 b := fun b hb =>
                                fastExpLive_step hregsOk (hliveRest0 b (by simp [hb]))
                                  (by simpa [st2, updPc, updReg] using mem1) hfp2 pres12
                                  (fastRegMentioned_of_mem_list hnotMR2 hb)
                              obtain ⟨st3, hr3', ok3, pc3, mem3, reg3, pres3⟩ :=
                                ihOpRest bop hcomm acc nextS (pc + (4 * fastExpSteps fenv acc nextS a + 4))
                                  (a2 :: rest3) st2 (evalBinOp64 bop w0 wa) wsRest2 (by simp at he ⊢; omega)
                                  ok2 (by simp [st2, updPc, Nat.add_assoc])
                                  (by rw [hfp2]; exact hfpA) (by rw [hfp2]; exact hfpB)
                                  (by change OrdinaryMemRel panSt.memory st1.mem; rw [mem1]; exact hord)
                                  (by simp [st2, updPc, updReg]) haccOk hnotMR2 hliveR2 hokBody.2 hr2
                                  (by change CodeAt st1.mem st1.memDomain _ _; rw [mem1, hdom1]; exact hcodeBody.2)
                                  (pcExecRange_sub hrangeBody (by omega) (by omega))
                              exact ⟨st3, AsmRun.trans (AsmRun.trans hr1 hr2') hr3', ok3,
                                by simpa only [Nat.mul_add, Nat.mul_one, Nat.add_assoc] using pc3,
                                mem3.trans (by simpa [st2, updPc, updReg] using mem1),
                                by simpa only [List.foldl_cons] using reg3,
                                presRegs_trans pres12 pres3⟩
                            · simp only [Bool.and_eq_true] at hokBody
                              exact hrunStd hokBody.1 hokBody.2 hcodeBody hrangeBody
    | _ => simp [fastExpOk] at hokE

theorem fastCompileExp_correct {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (fenv : FastEnv) (nextSlot fw aw dst sidx pc : Nat)
    (e : ExpHOL 64) (panSt : PanSemStateFiniteExact 64 σ) [DecidablePred panSt.memaddrs]
    (st : AsmState 64) (w : BitVec 64)
    (hrel : FastRel L decls K fenv nextSlot fw aw panSt st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hokE : fastExpOk fenv dst sidx e = true)
    (heval : evalHOLExact panSt.toExact e = some (.val (.word w)))
    (hcode : CodeAt st.mem st.memDomain pc (fastCompileExp fenv dst sidx e))
    (hrange : PcExecRange pc (4 * fastExpSteps fenv dst sidx e)) :
    FastExpPost decls K fenv dst sidx pc e st panSt.ffi w := by
  have hstackOk : ∀ (fp : BitVec 64), fp.toNat % 8 = 0 →
      stackStart + 8 * fw ≤ fp.toNat ∧ fp.toNat + 16 + 8 * aw ≤ ramEnd →
      ∀ s ∈ fenv, s.reg = none →
      SlotInRange fp fw aw { name := s.name, shape := .one, fpOffset := s.fpOffset } := by
    intro fp _ _ s hs hnone
    have ⟨hsir, _⟩ := hrel.stackSlotsOk s hs hnone
    -- `SlotInRange` does not actually depend on `fp`!
    exact hsir
  exact fastCompileExp_correct_aux decls K hadm fenv fw aw panSt
    hrel.declsOk.2.1 hrel.declsOk.2.2.2.1 hrel.regsOk hstackOk
    (sizeOf e) dst sidx pc e st w (Nat.le_refl _)
    hrel.okBase hpc hrel.fpAligned hrel.fpBounds hrel.ordMem
    (fastExpLive_of_fastRel hrel e) hokE heval hcode hrange

/-! ## 4. Statement Soundness (`fastCompileStmt_correct` & `fastCompileBody_correct`) -/

/-- Postcondition for `fastCompileStmt` (either normal fallthrough preserving `FastRel`, or
early `.returned v` establishing `StmtPost`). -/
def FastStmtPost {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (fenv : FastEnv) (nextSlot fw aw curPc epiPc : Nat)
    (p : ProgHOL 64) (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (steps : Nat) (res : Option (PanSemResultExact 64)) (panSt' : PanSemStateFiniteExact 64 σ) : Prop :=
  panSt'.clock = panSt.clock ∧
  panSt'.ffi = panSt.ffi ∧
  match res with
  | none =>
      ∃ st' : AsmState 64,
        AsmRun (mkSubmission decls K) st panSt.ffi steps st' panSt'.ffi ∧
        FastRel L decls K fenv nextSlot fw aw panSt' st' ∧
        st'.pc = BitVec.ofNat 64 (curPc + fastStmtBytes fenv nextSlot p) ∧
        st'.regs R_FP = st.regs R_FP ∧
        wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
        wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
        CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem
  | some (.returned v) =>
      StmtPost L decls K [] 0 fw aw curPc epiPc none p savedFp savedRa panSt st steps (some (.returned v)) panSt'
  | some _ => False

private theorem fastRel_after_stack_write {σ : Type}
    {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    (hadm : (mkSubmission decls K).Admitted)
    {fenv : FastEnv} {nextSlot fw aw : Nat}
    {panSt : PanSemStateFiniteExact 64 σ} {st : AsmState 64}
    (hrel : FastRel L decls K fenv nextSlot fw aw panSt st)
    (off : Int) (w : BitVec 64) (pc' : BitVec 64)
    (hsir : SlotInRange (st.regs R_FP) fw aw { name := ofString "", shape := .one, fpOffset := off })
    (hneg : off ≤ -8)
    (savedFp savedRa : BitVec 64)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    let addr := st.regs R_FP + BitVec.ofInt 64 off
    let st' := updPc pc' { st with mem := memWriteWord64 st.mem addr w }
    AsmOkBase (mkSubmission decls K) st' ∧
    ProgramCodeLoaded decls st'.mem st'.memDomain ∧
    OrdinaryMemRel panSt.memory st'.mem ∧
    GlobalsRel L panSt.globals st'.mem ∧
    wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
    wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
    CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
    (∀ off' : Int, off' ≠ off →
      SlotInRange (st.regs R_FP) fw aw { name := ofString "", shape := .one, fpOffset := off' } →
      ∀ b : Nat, b < 8 →
        st'.mem (st.regs R_FP + BitVec.ofInt 64 off' + BitVec.ofNat 64 b) =
        st.mem (st.regs R_FP + BitVec.ofInt 64 off' + BitVec.ofNat 64 b)) := by
  have hslot := slotWord_addr_props hadm hrel.fpAligned hrel.fpBounds hsir 0 (by simp [shapeWords])
  simp only [Nat.cast_zero, mul_zero, sub_zero] at hslot
  set addr := st.regs R_FP + BitVec.ofInt 64 off
  set st' := updPc pc' { st with mem := memWriteWord64 st.mem addr w }
  have hltFp : addr.toNat + 8 ≤ (st.regs R_FP).toNat := by omega
  have hlt64 : addr.toNat + 8 < 2 ^ 64 := by
    simp only [ramEnd, ramStart, ramSize] at hslot; omega
  have hpresLt : ∀ x : BitVec 64, x.toNat < stackStart → st'.mem x = st.mem x := fun x hx =>
    memWriteWord64_preserves_lt (lo := stackStart) hslot.2.2.2.2.1 hlt64 hx
  have hpresGe : ∀ x : BitVec 64, (st.regs R_FP).toNat ≤ x.toNat → st'.mem x = st.mem x := fun x hx =>
    memWriteWord64_preserves_ge (hi := (st.regs R_FP).toNat) hltFp hx
  have hd := regions_disjoint
  have hhe8 : heapEnd % 8 = 0 := by decide
  refine ⟨⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
    programCodeLoaded_preserved_by_ram_write hadm hrel.codeLoaded (fun x hx => hpresLt x (by simp only [heapStart] at hd; omega)),
    ?_, ?_, ?_, ?_, ?_, ?_⟩
  · intro a ha
    have h1 := hrel.ordMem a ha
    cases hm : panSt.memory a with
    | word wa =>
      rw [hm] at h1
      apply wordStoredAt_congr h1; intro b hb; apply hpresLt
      have haD := (ordinaryDomain_iff a).mp ha; unfold inOrdinaryBytes at haD
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]
      simp only [heapStart] at hd; omega
  · refine ⟨hrel.globs.1, hrel.globs.2.1, fun i g hg => ?_⟩
    obtain ⟨wg, hlu, hws⟩ := hrel.globs.2.2 i g hg
    refine ⟨wg, hlu, wordStoredAt_congr hws fun b hb => hpresLt _ ?_⟩
    have hi : i < globalsWords := Nat.lt_of_lt_of_le (List.getElem?_eq_some_iff.mp hg).1 hrel.globs.1
    have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hi ⊢; omega
    rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
    simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hi ⊢; omega
  · apply wordStoredAt_congr hwsFp; intro b hb; apply hpresGe
    have h64 : (st.regs R_FP).toNat + b < 2 ^ 64 := by
      have := hrel.fpBounds.2; simp only [ramEnd, ramStart, ramSize] at this; omega
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega
  · apply wordStoredAt_congr hwsRa; intro b hb; apply hpresGe
    have h64 : (st.regs R_FP).toNat + 8 + b < 2 ^ 64 := by
      have := hrel.fpBounds.2; simp only [ramEnd, ramStart, ramSize] at this; omega
    rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat,
      show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : (st.regs R_FP).toNat + 8 < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega
  · intro x hx; apply hpresGe; omega
  · intro off' hoffNe hsir' b hb
    have hslot' := slotWord_addr_props hadm hrel.fpAligned hrel.fpBounds hsir' 0 (by simp [shapeWords])
    simp only [Nat.cast_zero, mul_zero, sub_zero] at hslot'
    apply memWriteWord64_other
    intro b' hb' hbeq
    have h64' : (st.regs R_FP + BitVec.ofInt 64 off').toNat + b < 2 ^ 64 := by
      simp only [ramEnd, ramStart, ramSize] at hslot'; omega
    have hnat := congrArg BitVec.toNat hbeq
    rw [BitVec.toNat_add (x := st.regs R_FP + BitVec.ofInt 64 off'), BitVec.toNat_add (x := addr),
      BitVec.toNat_ofNat, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt (by omega : b' < 2 ^ 64),
      Nat.mod_eq_of_lt h64', Nat.mod_eq_of_lt (by omega : addr.toNat + b' < 2 ^ 64)] at hnat
    omega

private theorem fastExpOk_eval_isWord {σ : Type} {fenv : FastEnv} {panSt : PanSemStateFiniteExact 64 σ}
    [DecidablePred panSt.memaddrs] {dst sidx : Nat} {e : ExpHOL 64} {v : ValueHOL 64}
    (hloc : ∀ x s, fenv.lookup x = some s → ∃ w, panSt.locals.lookup x = some (.val (.word w)))
    (hok : fastExpOk fenv dst sidx e = true)
    (he : evalHOLExact panSt.toExact e = some v) :
    ∃ w : BitVec 64, v = .val (.word w) := by
  cases e with
  | const w =>
    simp only [evalHOLExact, Option.some.injEq] at he; exact ⟨w, he.symm⟩
  | var vk x =>
    cases vk with
    | global => simp [fastExpOk] at hok
    | «local» =>
      simp only [fastExpOk, Bool.and_eq_true] at hok
      cases hlu : fenv.lookup x with
      | none => simp [hlu] at hok
      | some s =>
        obtain ⟨w, hvl⟩ := hloc x s hlu
        simp only [evalHOLExact, PanSemStateFiniteExact.toExact, hvl, Option.some.injEq] at he
        exact ⟨w, he.symm⟩
  | load sh a0 =>
    cases sh with
    | comb _ | named _ => simp [fastExpOk] at hok
    | one =>
      simp only [evalHOLExact] at he
      cases ha : evalHOLExact panSt.toExact a0 with
      | none => simp [ha] at he
      | some va =>
        cases va with
        | rStruct _ | nStruct _ _ => simp [ha] at he
        | val wla =>
          cases wla with
          | word a =>
            simp only [ha, isWfShapeExactHOL, ↓reduceIte, memLoadHOLExact] at he
            split_ifs at he
            cases hm : panSt.memory a with
            | word w => simp only [hm, Option.some.injEq] at he; exact ⟨w, he.symm⟩
  | loadByte a0 =>
    simp only [evalHOLExact] at he
    cases ha : evalHOLExact panSt.toExact a0 with
    | none => simp [ha] at he
    | some va =>
      cases va with
      | rStruct _ | nStruct _ _ => simp [ha] at he
      | val wla =>
        cases wla with
        | word a =>
          simp only [ha] at he
          cases hlb : panMemLoadByteHOL panSt.memory panSt.memaddrs panSt.be a with
          | none => simp [hlb] at he
          | some b => simp only [hlb, Option.map_some, Option.some.injEq] at he; exact ⟨BitVec.ofNat 64 b.toNat, he.symm⟩
  | op bop es =>
    simp only [evalHOLExact] at he
    cases hl : evalListHOLExact panSt.toExact es with
    | none => simp [hl] at he
    | some vs =>
      simp only [hl] at he
      split_ifs at he
      cases hw : wordOpHOL bop (vs.map valueWord) with
      | none => simp [hw] at he
      | some w => simp only [hw, Option.map_some, Option.some.injEq] at he; exact ⟨w, he.symm⟩
  | shift sh e1 e2 =>
    cases e2 with
    | const k =>
      simp only [evalHOLExact] at he
      cases h1 : evalHOLExact panSt.toExact e1 with
      | none => simp [h1] at he
      | some v1 =>
        cases v1 with
        | rStruct _ | nStruct _ _ => simp [h1] at he
        | val wl1 =>
          cases wl1 with
          | word w1 =>
            simp only [h1] at he
            cases hws : wordShiftHOL sh w1 k.toNat with
            | none => simp [hws] at he
            | some w => simp only [hws, Option.map_some, Option.some.injEq] at he; exact ⟨w, he.symm⟩
    | _ => simp [fastExpOk] at hok
  | _ => simp [fastExpOk] at hok

theorem fastCompileStmt_correct {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (fenv : FastEnv) (nextSlot fw aw curPc epiPc : Nat)
    (savedFp savedRa : BitVec 64)
    (p : ProgHOL 64) (panSt panSt' : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (res : Option (PanSemResultExact 64))
    (hrel : FastRel L decls K fenv nextSlot fw aw panSt st)
    (hfw256 : fw ≤ 256)
    (hcfw : countFrameWords nextSlot p ≤ fw)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeLoadedAt decls curPc (fastCompileStmt fenv nextSlot curPc epiPc p))
    (hrange : PcExecRange curPc (fastStmtBytes fenv nextSlot p))
    (hcur4 : curPc % 4 = 0) (hepi4 : epiPc % 4 = 0) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + fastStmtBytes fenv nextSlot p ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hok : fastStmtOk fenv nextSlot p = true)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (heval : evaluateHOLFiniteState panSt p = (res, panSt'))
    (hnoErr : res ≠ some .error) (hnoTo : res ≠ some .timeOut) :
    FastStmtPost L decls K fenv nextSlot fw aw curPc epiPc p savedFp savedRa
      panSt st (fastStmtSteps fenv nextSlot p) res panSt' := by
  letI : DecidablePred panSt.memaddrs := fun a => Classical.propDecidable (panSt.memaddrs a)
  letI : DecidablePred panSt.shMemaddrs := fun a => Classical.propDecidable (panSt.shMemaddrs a)
  match p with
  | .seq p1 p2 =>
    simp only [fastStmtOk, Bool.and_eq_true] at hok
    simp only [countFrameWords, Nat.max_le] at hcfw
    have hsplitB : fastStmtBytes fenv nextSlot (.seq p1 p2) =
        fastStmtBytes fenv nextSlot p1 + fastStmtBytes fenv nextSlot p2 := by
      simp only [fastStmtBytes, fastStmtSteps]; omega
    rw [hsplitB] at hrange hcurLeEpi
    simp only [fastCompileStmt, codeLoadedAt_append] at hcode
    have hb1 : progBytesLen (fastCompileStmt fenv nextSlot curPc epiPc p1) = fastStmtBytes fenv nextSlot p1 :=
      fastCompileStmt_bytesLen fenv nextSlot curPc epiPc p1 hok.1 (by omega) hepi63 (by omega) hfnSize
    rw [hb1] at hcode
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval; dsimp only at heval
    cases h1 : evaluateHOLFiniteState panSt p1 with
    | mk r1 panSt1 =>
      rw [h1] at heval; dsimp only at heval
      cases r1 with
      | none =>
        have hpost1 := fastCompileStmt_correct L decls K hadm fenv nextSlot fw aw curPc epiPc
          savedFp savedRa p1 panSt panSt1 st none hrel hfw256 hcfw.1 hpc hcode.1
          (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hcur4 hepi4 hepi63 (by omega) hfnSize
          hok.1 hwsFp hwsRa h1 (by simp) (by simp)
        obtain ⟨hclk1, hffi1, st1, hrun1, hrel1, hpc1, hfp1, hsf1, hsr1, hcs1⟩ := hpost1
        have hb1_4 : fastStmtBytes fenv nextSlot p1 % 4 = 0 := by unfold fastStmtBytes; omega
        have hpost2 := fastCompileStmt_correct L decls K hadm fenv nextSlot fw aw
          (curPc + fastStmtBytes fenv nextSlot p1) epiPc savedFp savedRa p2 panSt1 panSt' st1 res
          hrel1 hfw256 hcfw.2 hpc1 hcode.2 (pcExecRange_sub hrange (by omega) (by omega))
          (by omega) hepi4 hepi63 (by omega) (by omega) hok.2 (by rw [hfp1]; exact hsf1) (by rw [hfp1]; exact hsr1)
          heval hnoErr hnoTo
        obtain ⟨hclk2, hffi2, hres2⟩ := hpost2
        refine ⟨hclk2.trans hclk1, hffi2.trans hffi1, ?_⟩
        cases res with
        | none =>
          obtain ⟨st2, hrun2, hrel2, hpc2, hfp2, hsf2, hsr2, hcs2⟩ := hres2
          rw [hfp1] at hsf2 hsr2 hcs2
          exact ⟨st2, AsmRun.trans hrun1 hrun2, hrel2,
            by rw [hpc2, hsplitB, Nat.add_assoc], hfp2.trans hfp1, hsf2, hsr2,
            callerStackPreserved_trans hcs1 hcs2⟩
        | some r =>
          cases r with
          | returned v =>
            obtain ⟨hf, hl, st2, hrun2, hok2, hcd2, hpc2, hfp2, hbase2, hgp2, hexn2, hret2, hord2, hgl2, hdl2, hsf2, hsr2, hcs2⟩ := hres2
            rw [hfp1] at hsf2 hsr2 hcs2
            exact ⟨hf, hl, st2, AsmRun.trans hrun1 hrun2, hok2, hcd2, hpc2, hfp2.trans hfp1,
              hbase2, hgp2, hexn2, hret2, hord2, hgl2, hdl2, hsf2, hsr2, callerStackPreserved_trans hcs1 hcs2⟩
          | _ => exact hres2
      | some r =>
        simp only [Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
        have hpost1 := fastCompileStmt_correct L decls K hadm fenv nextSlot fw aw curPc epiPc
          savedFp savedRa p1 panSt panSt1 st (some r) hrel hfw256 hcfw.1 hpc hcode.1
          (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hcur4 hepi4 hepi63 (by omega) hfnSize
          hok.1 hwsFp hwsRa h1 hnoErr hnoTo
        obtain ⟨hclk1, hffi1, hres1⟩ := hpost1
        refine ⟨hclk1, hffi1, ?_⟩
        cases r with
        | returned v =>
          obtain ⟨hf, hl, st1, hrun1, hrest1⟩ := hres1
          exact ⟨hf, hl, st1, hrun1.weaken (by simp [fastStmtSteps]), hrest1⟩
        | _ => exact hres1
  | .dec x sh e body =>
    cases sh with
    | comb _ | named _ => simp [fastStmtOk] at hok
    | one =>
      simp only [fastStmtOk, Bool.and_eq_true, Bool.not_eq_true'] at hok
      obtain ⟨hfresh, hokInit, hokBody⟩ := hok
      have hxNotMem : x ∉ fenv.map FastSlot.name := by
        intro hm; simp only [List.mem_map] at hm; obtain ⟨s, hs, rfl⟩ := hm
        have : fenv.any (fun s => s.name == s.name) = true := List.any_eq_true.mpr ⟨s, hs, by simp⟩
        rw [List.any_eq_false] at hfresh; exact absurd (by simp : (s.name == s.name) = true) (hfresh s hs)
      rw [evaluateHOLFiniteState_eq_evaluate_def] at heval; dsimp only at heval
      cases he : evalHOLExact panSt.toExact e with
      | none => simp [he] at heval; exact absurd heval.1.symm hnoErr
      | some v =>
        simp only [he] at heval
        split_ifs at heval with hsh
        · cases v with
          | rStruct _ | nStruct _ _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh
          | val wl =>
            cases wl with
            | word wv =>
              set off : Int := -8 * ((nextSlot + 1 : Nat) : Int)
              set r? := fastSlotReg nextSlot
              set fenv' : FastEnv := { name := x, fpOffset := off, reg := r? } :: fenv
              set initS := match r? with | some r => fastExpSteps fenv r 0 e | none => fastExpSteps fenv (fastScratchReg 0) 1 e + 1
              have hsplitB : fastStmtBytes fenv nextSlot (.dec x .one e body) =
                  4 * initS + fastStmtBytes fenv' (nextSlot + 1) body := by
                simp only [fastStmtBytes, fastStmtSteps, initS, fenv', off, r?]
                cases fastSlotReg nextSlot <;> simp only [Nat.mul_add, Nat.mul_one] <;> omega
              rw [hsplitB] at hrange hcurLeEpi
              simp only [fastCompileStmt, codeLoadedAt_append] at hcode
              have hinitB : progBytesLen (match fastSlotReg nextSlot with
                  | some r => fastCompileExp fenv r 0 e
                  | none => fastCompileExp fenv (fastScratchReg 0) 1 e ++
                      [.inst (.mem .store (fastScratchReg 0) (.addr R_FP (BitVec.ofInt 64 (-8 * ((nextSlot + 1 : Nat) : Int)))))]) = 4 * initS := by
                dsimp only [initS, r?]; cases fastSlotReg nextSlot with
                | some r => exact fastCompileExp_bytes fenv r 0 e
                | none =>
                  rw [progBytesLen_append, fastCompileExp_bytes, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
                  have : instBytes (.inst (.mem .store (fastScratchReg 0) (.addr R_FP (BitVec.ofInt 64 (-8 * ((nextSlot + 1 : Nat) : Int)))))) = 4 := by
                    rw [instBytes_eq_four_mul]; rfl
                  simp only [Nat.mul_add, Nat.mul_one]; omega
              have hcode1 := hcode.1
              have hcode2 : CodeLoadedAt decls (curPc + 4 * initS)
                  (fastCompileStmt fenv' (nextSlot + 1) (curPc + 4 * initS) epiPc body) := by
                have hc2 := hcode.2
                dsimp only [initS, fenv', off, r?] at hc2 ⊢
                cases hr' : fastSlotReg nextSlot with
                | some r =>
                  simp only [hr', fastCompileExp_bytes] at hc2 ⊢; exact hc2
                | none =>
                  simp only [hr', progBytesLen_append, fastCompileExp_bytes, progBytesLen_cons, progBytesLen_nil, Nat.add_zero] at hc2 ⊢
                  have h4 : instBytes (.inst (.mem .store (fastScratchReg 0) (.addr R_FP (BitVec.ofInt 64 (-8 * ((nextSlot + 1 : Nat) : Int)))))) = 4 := by
                    rw [instBytes_eq_four_mul]; rfl
                  rw [h4] at hc2
                  simpa only [Nat.mul_add, Nat.mul_one] using hc2
              clear hcode
              have hcode := And.intro hcode1 hcode2
              have hcfwBody : countFrameWords (nextSlot + 1) body ≤ fw := by
                simpa only [countFrameWords, shapeWords] using hcfw
              have hnsLtFw : nextSlot + 1 ≤ fw := by
                have hle : ∀ (ns : Nat) (q : ProgHOL 64), ns ≤ countFrameWords ns q := by
                  intro ns q; suffices ∀ m ns q, sizeOf q ≤ m → ns ≤ countFrameWords ns q from this _ ns q (Nat.le_refl _)
                  intro m; induction m with
                  | zero => intro _ q hq; cases q <;> simp at hq
                  | succ m ihm =>
                    intro ns q hq; cases q with
                    | seq a b => simp only [countFrameWords]; have := ihm ns a (by simp at hq; omega); omega
                    | ite _ a b => simp only [countFrameWords]; have := ihm ns a (by simp at hq; omega); omega
                    | «while» _ b => exact ihm ns b (by simp at hq; omega)
                    | dec _ sh _ b => have := ihm (ns + shapeWords sh) b (by simp at hq; omega); simp only [countFrameWords]; omega
                    | decCall _ sh _ _ c => have := ihm (ns + shapeWords sh) c (by simp at hq; omega); simp only [countFrameWords]; omega
                    | call info _ _ =>
                      cases info with
                      | none => exact Nat.le_refl _
                      | some p =>
                        rcases p with ⟨_, hopt⟩
                        cases hopt with
                        | none => exact Nat.le_refl _
                        | some h =>
                          rcases h with ⟨_, _, hb⟩
                          exact ihm ns hb (by simp at hq; omega)
                    | _ => exact Nat.le_refl _
                exact Nat.le_trans (hle _ body) hcfwBody
              -- Execute init expression and build `FastRel` for `fenv'`
              have hinitExec : ∃ st1 : AsmState 64,
                  AsmRun (mkSubmission decls K) st panSt.ffi initS st1 panSt.ffi ∧
                  FastRel L decls K fenv' (nextSlot + 1) fw aw (setVarHOLFinite x (.val (.word wv)) panSt) st1 ∧
                  st1.pc = BitVec.ofNat 64 (curPc + 4 * initS) ∧
                  st1.regs R_FP = st.regs R_FP ∧
                  wordStoredAt st1.mem (st.regs R_FP) savedFp ∧
                  wordStoredAt st1.mem (st.regs R_FP + 8) savedRa ∧
                  CallerStackPreserved (st.regs R_FP) aw st.mem st1.mem := by
                cases hr? : fastSlotReg nextSlot with
                | some r =>
                  have hinitS : initS = fastExpSteps fenv r 0 e := by simp [initS, r?, hr?]
                  have hr?Eq : r? = some r := hr?
                  rw [hinitS] at hrange ⊢
                  rw [hr?Eq] at hokInit; dsimp only at hokInit
                  simp only [hr?] at hcode
                  obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hreg1, hpres1⟩ :=
                    fastCompileExp_correct L decls K hadm fenv nextSlot fw aw r 0 curPc e panSt st wv
                      hrel hpc hokInit he (hcode.1 _ _ hrel.codeLoaded) (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                  have hrP := fastSlotReg_props hr?
                  have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
                  have hfp1 : st1.regs R_FP = st.regs R_FP :=
                    hpres1 R_FP hrP.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                  have hrel1 : FastRel L decls K fenv' (nextSlot + 1) fw aw (setVarHOLFinite x (.val (.word wv)) panSt) st1 := by
                    refine ⟨hok1, by rw [hmem1, hdom1]; exact hrel.codeLoaded,
                      by rw [hpres1 R_BASE hrP.2.2.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.2.symm), hrel.regBase],
                      by rw [hpres1 R_GP hrP.2.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.1.symm), hrel.regGp],
                      by rw [hfp1]; exact hrel.fpAligned, by rw [hfp1]; exact hrel.fpBounds,
                      by rw [hmem1]; exact hrel.ordMem, by rw [hmem1]; exact hrel.globs, hrel.declsOk,
                      List.nodup_cons.mpr ⟨hxNotMem, hrel.namesNodup⟩, ?_, ?_, ?_, ?_, ?_, ?_⟩
                    · intro s hs r0 hr0
                      simp only [fenv', List.mem_cons] at hs
                      rcases hs with rfl | hs'
                      · rw [hr?Eq] at hr0; simp only [Option.some.injEq] at hr0; subst hr0; exact hrP
                      · exact hrel.regsOk s hs' r0 hr0
                    · intro s1 hs1 s2 hs2 r0 h1 h2
                      simp only [fenv', List.mem_cons] at hs1 hs2
                      rcases hs1 with rfl | hs1' <;> rcases hs2 with rfl | hs2'
                      · rfl
                      · rw [hr?Eq] at h1; simp only [Option.some.injEq] at h1; subst h1
                        exact absurd h2 (hrel.regsAbove s2 hs2' nextSlot (Nat.le_refl _) r hr?)
                      · rw [hr?Eq] at h2; simp only [Option.some.injEq] at h2; subst h2
                        exact absurd h1 (hrel.regsAbove s1 hs1' nextSlot (Nat.le_refl _) r hr?)
                      · exact hrel.regsInj s1 hs1' s2 hs2' r0 h1 h2
                    · intro s hs k hk r0 hr0
                      simp only [fenv', List.mem_cons] at hs
                      rcases hs with rfl | hs'
                      · rw [hr?Eq]; intro heq; simp only [Option.some.injEq] at heq; subst heq
                        have := fastSlotReg_inj hr? hr0; omega
                      · exact hrel.regsAbove s hs' k (by omega) r0 hr0
                    · intro s hs hnone
                      simp only [fenv', List.mem_cons] at hs
                      rcases hs with rfl | hs'
                      · rw [hr?Eq] at hnone; cases hnone
                      · obtain ⟨hsir, hge⟩ := hrel.stackSlotsOk s hs' hnone
                        exact ⟨by rw [hfp1]; exact hsir, by rcases hge with h1 | h2; exact Or.inl (by omega); exact Or.inr h2⟩
                    · intro s1 hs1 s2 hs2 hne hn1 hn2
                      simp only [fenv', List.mem_cons] at hs1 hs2
                      rcases hs1 with rfl | hs1' <;> rcases hs2 with rfl | hs2'
                      · exact absurd rfl hne
                      · rw [hr?Eq] at hn1; cases hn1
                      · rw [hr?Eq] at hn2; cases hn2
                      · exact hrel.stackSlotsDisj s1 hs1' s2 hs2' hne hn1 hn2
                    · intro y slot hlu
                      simp only [fenv', FastEnv.lookup, List.find?_cons] at hlu
                      by_cases hyx : y = x
                      · subst hyx; simp only [beq_self_eq_true, Option.some.injEq] at hlu; subst hlu
                        refine ⟨wv, ?_, ?_⟩
                        · change (panSt.locals.update (y, .val (.word wv))).lookup y = _
                          rw [HolFiniteMapExact.lookup_update_pointwise]; simp
                        · rw [hr?Eq]; exact hreg1
                      · have hbf : (x == y) = false := beq_eq_false_iff_ne.mpr (Ne.symm hyx)
                        rw [hbf] at hlu
                        obtain ⟨wy, hvly, hvaly⟩ := hrel.locals y slot hlu
                        refine ⟨wy, ?_, ?_⟩
                        · change (panSt.locals.update (x, .val (.word wv))).lookup y = _
                          rw [HolFiniteMapExact.lookup_update_pointwise]; dsimp only; rw [if_neg hyx]; exact hvly
                        · cases hrs : slot.reg with
                          | none => rw [hrs] at hvaly; rw [hmem1, hfp1]; exact hvaly
                          | some ry =>
                            rw [hrs] at hvaly; dsimp only
                            have hne : ry ≠ r := fun heq => hrel.regsAbove slot (fastEnv_lookup_mem hlu).1 nextSlot (Nat.le_refl _) r hr? (by rw [hrs, heq])
                            have hp := (hrel.regsOk slot (fastEnv_lookup_mem hlu).1 ry hrs).2.2.2.2.2
                            rw [hpres1 ry hne (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega)]
                            exact hvaly
                  exact ⟨st1, hrun1, hrel1, hpc1, hfp1, by rw [hmem1]; exact hwsFp, by rw [hmem1]; exact hwsRa,
                    fun a _ => by rw [hmem1]⟩
                | none =>
                  have hinitS : initS = fastExpSteps fenv (fastScratchReg 0) 1 e + 1 := by simp [initS, r?, hr?]
                  have hr?Eq : r? = none := hr?
                  rw [hinitS] at hrange ⊢
                  simp only [Nat.mul_add, Nat.mul_one] at hrange ⊢
                  rw [hr?Eq] at hokInit; dsimp only at hokInit
                  simp only [hr?] at hcode
                  have hcInit := hcode.1 _ _ hrel.codeLoaded
                  rw [codeAt_append, fastCompileExp_bytes] at hcInit
                  obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hreg1, hpres1⟩ :=
                    fastCompileExp_correct L decls K hadm fenv nextSlot fw aw (fastScratchReg 0) 1 curPc e panSt st wv
                      hrel hpc hokInit he hcInit.1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                  have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
                  have hfp1 : st1.regs R_FP = st.regs R_FP :=
                    hpres1 R_FP (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                  have hsirNew : SlotInRange (st.regs R_FP) fw aw { name := x, shape := .one, fpOffset := off } := by
                    refine ⟨rfl, fun j hj => ?_⟩
                    have hj0 : j = 0 := by simp [shapeWords] at hj; omega
                    subst hj0
                    simp only [Nat.cast_zero, mul_zero, sub_zero, off]
                    refine ⟨?_, Or.inl ⟨by omega, by omega⟩, by omega⟩
                    simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
                    have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
                    have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
                    have hto : (BitVec.ofInt 64 (-8 * ((nextSlot + 1 : Nat) : Int))).toInt = -8 * ((nextSlot + 1 : Nat) : Int) := by
                      rw [BitVec.toInt_ofInt, Int.bmod_eq_of_le (by omega) (by omega)]
                    rw [hlo, hhi, hto]
                    exact ⟨⟨by omega, by omega⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩
                  have hslotNew := slotWord_addr_props hadm hrel.fpAligned hrel.fpBounds hsirNew 0 (by simp [shapeWords])
                  simp only [Nat.cast_zero, mul_zero, sub_zero] at hslotNew
                  have hrun2 := exec_store64 decls K st1 panSt.ffi (curPc + 4 * fastExpSteps fenv (fastScratchReg 0) 1 e)
                    (fastScratchReg 0) R_FP (BitVec.ofInt 64 off) hok1 hpc1 (by rw [hmem1, hdom1]; exact hcInit.2)
                    (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hslotNew.1
                    (by rw [hfp1]; exact hslotNew.2.1)
                    (by intro i hi; rw [hok1.memDomain_eq, hfp1]; exact hslotNew.2.2.2.2.2.2 i hi)
                  let st2 := updPc (BitVec.ofNat 64 (curPc + 4 * initS))
                    { st1 with mem := memWriteWord64 st.mem (st.regs R_FP + BitVec.ofInt 64 off) wv }
                  have hst2Eq : updPc (BitVec.ofNat 64 (curPc + 4 * fastExpSteps fenv (fastScratchReg 0) 1 e + 4))
                      { st1 with mem := memWriteWord64 st1.mem (st1.regs R_FP + BitVec.ofInt 64 off) (st1.regs (fastScratchReg 0)) } = st2 := by
                    simp only [st2, hmem1, hfp1, hreg1, initS]; congr 2; omega
                  rw [hst2Eq] at hrun2
                  have hrelSt1 : FastRel L decls K fenv nextSlot fw aw panSt st1 :=
                    ⟨hok1, by rw [hmem1, hdom1]; exact hrel.codeLoaded,
                      by rw [hpres1 R_BASE (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.2.symm), hrel.regBase],
                      by rw [hpres1 R_GP (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.1.symm), hrel.regGp],
                      by rw [hfp1]; exact hrel.fpAligned, by rw [hfp1]; exact hrel.fpBounds,
                      by rw [hmem1]; exact hrel.ordMem, by rw [hmem1]; exact hrel.globs, hrel.declsOk,
                      hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                      fun s hs hn => by rw [hfp1]; exact hrel.stackSlotsOk s hs hn,
                      hrel.stackSlotsDisj,
                      fun y slot hlu => by
                        obtain ⟨wy, hvly, hvaly⟩ := hrel.locals y slot hlu
                        refine ⟨wy, hvly, ?_⟩
                        cases hrs : slot.reg with
                        | none => rw [hrs] at hvaly; dsimp only; rw [hmem1, hfp1]; exact hvaly
                        | some ry =>
                          rw [hrs] at hvaly; dsimp only
                          have hp := (hrel.regsOk slot (fastEnv_lookup_mem hlu).1 ry hrs).2.2.2.2.2
                          rw [hpres1 ry (by unfold fastScratchReg; rcases hp with h1 | h2 <;> omega)
                            (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega)]
                          exact hvaly⟩
                  have hsw := fastRel_after_stack_write hadm hrelSt1 off wv (BitVec.ofNat 64 (curPc + 4 * initS))
                    (by rw [hfp1]; exact hsirNew) (by dsimp only [off]; omega) savedFp savedRa
                    (by rw [hmem1, hfp1]; exact hwsFp) (by rw [hmem1, hfp1]; exact hwsRa)
                  dsimp only at hsw
                  have hst2Match : updPc (BitVec.ofNat 64 (curPc + 4 * initS))
                      { st1 with mem := memWriteWord64 st1.mem (st1.regs R_FP + BitVec.ofInt 64 off) wv } = st2 := by
                    simp only [st2, hmem1, hfp1]
                  rw [hst2Match] at hsw
                  have hfp2 : st2.regs R_FP = st.regs R_FP := hfp1
                  have hrel2 : FastRel L decls K fenv' (nextSlot + 1) fw aw (setVarHOLFinite x (.val (.word wv)) panSt) st2 := by
                    refine ⟨hsw.1, hsw.2.1, hrelSt1.regBase, hrelSt1.regGp, hrelSt1.fpAligned, hrelSt1.fpBounds,
                      hsw.2.2.1, hsw.2.2.2.1, hrel.declsOk, List.nodup_cons.mpr ⟨hxNotMem, hrel.namesNodup⟩,
                      ?_, ?_, ?_, ?_, ?_, ?_⟩
                    · intro s hs r0 hr0
                      simp only [fenv', List.mem_cons] at hs
                      rcases hs with rfl | hs'
                      · rw [hr?Eq] at hr0; cases hr0
                      · exact hrel.regsOk s hs' r0 hr0
                    · intro s1 hs1 s2 hs2 r0 h1 h2
                      simp only [fenv', List.mem_cons] at hs1 hs2
                      rcases hs1 with rfl | hs1' <;> rcases hs2 with rfl | hs2'
                      · rfl
                      · rw [hr?Eq] at h1; cases h1
                      · rw [hr?Eq] at h2; cases h2
                      · exact hrel.regsInj s1 hs1' s2 hs2' r0 h1 h2
                    · intro s hs k hk r0 hr0
                      simp only [fenv', List.mem_cons] at hs
                      rcases hs with rfl | hs'
                      · rw [hr?Eq]; intro h; cases h
                      · exact hrel.regsAbove s hs' k (by omega) r0 hr0
                    · intro s hs hnone
                      simp only [fenv', List.mem_cons] at hs
                      rcases hs with rfl | hs'
                      · exact ⟨by rw [hfp2]; exact hsirNew, Or.inl (by dsimp only [off]; omega)⟩
                      · obtain ⟨hsir', hge⟩ := hrel.stackSlotsOk s hs' hnone
                        exact ⟨by rw [hfp2]; exact hsir', by rcases hge with h1 | h2; exact Or.inl (by omega); exact Or.inr h2⟩
                    · intro s1 hs1 s2 hs2 hne hn1 hn2
                      simp only [fenv', List.mem_cons] at hs1 hs2
                      rcases hs1 with rfl | hs1' <;> rcases hs2 with rfl | hs2'
                      · exact absurd rfl hne
                      · have hge := (hrel.stackSlotsOk s2 hs2' hn2).2
                        dsimp only [off]; rcases hge with h1 | h2 <;> omega
                      · have hge := (hrel.stackSlotsOk s1 hs1' hn1).2
                        dsimp only [off]; rcases hge with h1 | h2 <;> omega
                      · exact hrel.stackSlotsDisj s1 hs1' s2 hs2' hne hn1 hn2
                    · intro y slot hlu
                      simp only [fenv', FastEnv.lookup, List.find?_cons] at hlu
                      by_cases hyx : y = x
                      · subst hyx; simp only [beq_self_eq_true, Option.some.injEq] at hlu; subst hlu
                        refine ⟨wv, ?_, ?_⟩
                        · change (panSt.locals.update (y, .val (.word wv))).lookup y = _
                          rw [HolFiniteMapExact.lookup_update_pointwise]; simp
                        · rw [hr?Eq]; dsimp only; rw [hfp2]; exact wordStoredAt_memWriteWord64 st.mem _ wv
                      · have hbf : (x == y) = false := beq_eq_false_iff_ne.mpr (Ne.symm hyx)
                        rw [hbf] at hlu
                        obtain ⟨wy, hvly, hvaly⟩ := hrelSt1.locals y slot hlu
                        refine ⟨wy, ?_, ?_⟩
                        · change (panSt.locals.update (x, .val (.word wv))).lookup y = _
                          rw [HolFiniteMapExact.lookup_update_pointwise]; dsimp only; rw [if_neg hyx]; exact hvly
                        · cases hrs : slot.reg with
                          | none =>
                            rw [hrs] at hvaly; dsimp only
                            have ⟨hsirY, hgeY⟩ := hrelSt1.stackSlotsOk slot (fastEnv_lookup_mem hlu).1 hrs
                            have hoffNe : slot.fpOffset ≠ off := by dsimp only [off]; rcases hgeY with h1 | h2 <;> omega
                            exact wordStoredAt_congr hvaly fun b hb => hsw.2.2.2.2.2.2.2 slot.fpOffset hoffNe hsirY b hb
                          | some ry => rw [hrs] at hvaly; exact hvaly
                  have hsf2 := hsw.2.2.2.2.1; rw [hfp1] at hsf2
                  have hsr2 := hsw.2.2.2.2.2.1; rw [hfp1] at hsr2
                  exact ⟨st2, AsmRun.trans hrun1 hrun2, hrel2,
                    by dsimp only [st2]; rw [hinitS]; simp only [Nat.mul_add, Nat.mul_one]; rfl, hfp2,
                    hsf2, hsr2,
                    fun a ha => by rw [hsw.2.2.2.2.2.2.1 a (by rw [hfp1]; exact ha), hmem1]⟩
              obtain ⟨st1, hrun1, hrel1, hpc1, hfp1, hsf1, hsr1, hcs1⟩ := hinitExec
              cases hb : evaluateHOLFiniteState (setVarHOLFinite x (.val (.word wv)) panSt) body with
              | mk rb sb =>
                rw [hb] at heval; simp only [Prod.mk.injEq] at heval
                obtain ⟨rfl, rfl⟩ := heval
                have hpostB := fastCompileStmt_correct L decls K hadm fenv' (nextSlot + 1) fw aw
                  (curPc + 4 * initS) epiPc savedFp savedRa body
                  (setVarHOLFinite x (.val (.word wv)) panSt) sb st1 rb
                  hrel1 hfw256 hcfwBody hpc1 hcode.2 (pcExecRange_sub hrange (by omega) (by omega))
                  (by omega) hepi4 hepi63 (by omega) (by omega) hokBody
                  (by rw [hfp1]; exact hsf1) (by rw [hfp1]; exact hsr1) hb hnoErr hnoTo
                obtain ⟨hclkB, hffiB, hresB⟩ := hpostB
                refine ⟨hclkB, hffiB, ?_⟩
                cases rb with
                | none =>
                  obtain ⟨st2, hrun2, hrel2, hpc2, hfp2, hsf2, hsr2, hcs2⟩ := hresB
                  rw [hfp1] at hsf2 hsr2 hcs2
                  -- Restrict `FastRel` back from `fenv'` to `fenv` (restoring `x` doesn't affect any `y ∈ fenv` since `x ∉ fenv`!)
                  have hrelOut : FastRel L decls K fenv nextSlot fw aw
                      { sb with locals := HolFiniteMapExact.resVarEq sb.locals (x, panSt.locals.lookup x) } st2 := by
                    refine ⟨hrel2.okBase, hrel2.codeLoaded, hrel2.regBase, hrel2.regGp, hrel2.fpAligned,
                      hrel2.fpBounds, hrel2.ordMem, hrel2.globs, hrel2.declsOk, hrel.namesNodup,
                      hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                      fun s hs hn => ⟨(hrel2.stackSlotsOk s (by simp [fenv', hs]) hn).1, (hrel.stackSlotsOk s hs hn).2⟩,
                      hrel.stackSlotsDisj, ?_⟩
                    intro y slot hlu
                    have hyNe : y ≠ x := by
                      intro heq; subst heq
                      exact hxNotMem (List.mem_map.mpr ⟨slot, (fastEnv_lookup_mem hlu).1, (fastEnv_lookup_mem hlu).2⟩)
                    have hlu' : fenv'.lookup y = some slot := by
                      simp only [fenv', FastEnv.lookup, List.find?_cons, beq_eq_false_iff_ne.mpr (Ne.symm hyNe)]
                      exact hlu
                    obtain ⟨wy, hvly, hvaly⟩ := hrel2.locals y slot hlu'
                    refine ⟨wy, ?_, hvaly⟩
                    change (HolFiniteMapExact.resVarEq sb.locals (x, panSt.locals.lookup x)).lookup y = _
                    unfold HolFiniteMapExact.resVarEq
                    cases panSt.locals.lookup x with
                    | none => simp [HolFiniteMapExact.eraseEq, FDOMSUB_HOL, hyNe]; exact hvly
                    | some old => simp [HolFiniteMapExact.updateEq, FUPDATE_HOL, hyNe]; exact hvly
                  exact ⟨st2, AsmRun.trans hrun1 hrun2, hrelOut,
                    by rw [hpc2, hsplitB, Nat.add_assoc], hfp2.trans hfp1, hsf2, hsr2,
                    callerStackPreserved_trans hcs1 hcs2⟩
                | some r =>
                  cases r with
                  | returned v =>
                    obtain ⟨hf, hl, st2, hrun2, hok2, hcd2, hpc2, hfp2, hbase2, hgp2, hexn2, hret2, hord2, hgl2, hdl2, hsf2, hsr2, hcs2⟩ := hresB
                    rw [hfp1] at hsf2 hsr2 hcs2
                    exact ⟨hf, hl, st2, AsmRun.trans hrun1 hrun2, hok2, hcd2, hpc2, hfp2.trans hfp1,
                      hbase2, hgp2, hexn2, hret2, hord2, hgl2, hdl2, hsf2, hsr2, callerStackPreserved_trans hcs1 hcs2⟩
                  | _ => exact hresB
        · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
  | .assign vk x e =>
    cases vk with
    | global => simp [fastStmtOk] at hok
    | «local» =>
      simp only [fastStmtOk] at hok
      cases hlu : fenv.lookup x with
      | none => simp [hlu] at hok
      | some slot =>
        simp only [hlu] at hok
        rw [evaluateHOLFiniteState_eq_evaluate_def] at heval; dsimp only at heval
        cases he : evalHOLExact panSt.toExact e with
        | none => simp [he] at heval; exact absurd heval.1.symm hnoErr
        | some v =>
          simp only [he] at heval
          obtain ⟨wOld, hvlOld, _⟩ := hrel.locals x slot hlu
          cases v with
          | rStruct _ | nStruct _ _ =>
            have hokExp : ∃ d s, fastExpOk fenv d s e = true := by
              cases hr' : slot.reg with
              | some r => rw [hr'] at hok; exact ⟨r, 0, hok⟩
              | none => rw [hr'] at hok; exact ⟨fastScratchReg 0, 1, hok⟩
            obtain ⟨d, s, hokE⟩ := hokExp
            obtain ⟨_, hw⟩ := fastExpOk_eval_isWord (fun y sy hl => let ⟨w, h, _⟩ := hrel.locals y sy hl; ⟨w, h⟩) hokE he
            cases hw
          | val wl =>
            cases wl with
            | word wv =>
              split_ifs at heval with hcond
              swap
              · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
              simp only [Prod.mk.injEq] at heval
              obtain ⟨rfl, rfl⟩ := heval
              refine ⟨rfl, rfl, ?_⟩
              simp only [fastCompileStmt, fastStmtBytes, fastStmtSteps, hlu] at hcode hrange ⊢
              cases hr : slot.reg with
              | some r =>
                simp only [hr] at hok hcode hrange ⊢
                obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hreg1, hpres1⟩ :=
                  fastCompileExp_correct L decls K hadm fenv nextSlot fw aw r 0 curPc e panSt st wv
                    hrel hpc hok he (hcode _ _ hrel.codeLoaded) hrange
                have hrP := hrel.regsOk slot (fastEnv_lookup_mem hlu).1 r hr
                have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
                have hfp1 : st1.regs R_FP = st.regs R_FP :=
                  hpres1 R_FP hrP.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                have hrel1 : FastRel L decls K fenv nextSlot fw aw (setVarHOLFinite x (.val (.word wv)) panSt) st1 := by
                  refine ⟨hok1, by rw [hmem1, hdom1]; exact hrel.codeLoaded,
                    by rw [hpres1 R_BASE hrP.2.2.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.2.symm), hrel.regBase],
                    by rw [hpres1 R_GP hrP.2.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.1.symm), hrel.regGp],
                    by rw [hfp1]; exact hrel.fpAligned, by rw [hfp1]; exact hrel.fpBounds,
                    by rw [hmem1]; exact hrel.ordMem, by rw [hmem1]; exact hrel.globs, hrel.declsOk,
                    hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                    fun s hs hn => by rw [hfp1]; exact hrel.stackSlotsOk s hs hn, hrel.stackSlotsDisj, ?_⟩
                  intro y sy hly
                  by_cases hyx : y = x
                  · subst hyx; rw [hlu, Option.some.injEq] at hly; subst hly
                    refine ⟨wv, ?_, ?_⟩
                    · change (panSt.locals.update (y, .val (.word wv))).lookup y = _
                      rw [HolFiniteMapExact.lookup_update_pointwise]; simp
                    · rw [hr]; exact hreg1
                  · obtain ⟨wy, hvly, hvaly⟩ := hrel.locals y sy hly
                    refine ⟨wy, ?_, ?_⟩
                    · change (panSt.locals.update (x, .val (.word wv))).lookup y = _
                      rw [HolFiniteMapExact.lookup_update_pointwise]; dsimp only; rw [if_neg hyx]; exact hvly
                    · cases hry : sy.reg with
                      | none => rw [hry] at hvaly; rw [hmem1, hfp1]; exact hvaly
                      | some ry =>
                        rw [hry] at hvaly
                        have hneS : sy ≠ slot := fun heq => hyx ((fastEnv_lookup_mem hly).2.symm.trans (by rw [heq]; exact (fastEnv_lookup_mem hlu).2))
                        have hneR : ry ≠ r := fun heq => hneS (hrel.regsInj sy (fastEnv_lookup_mem hly).1 slot (fastEnv_lookup_mem hlu).1 r (by rw [hry, heq]) hr)
                        have hp := (hrel.regsOk sy (fastEnv_lookup_mem hly).1 ry hry).2.2.2.2.2
                        exact (hpres1 ry hneR (fun k _ hk2 => by unfold fastScratchReg; rcases hp with h1 | h2 <;> omega)).trans hvaly
                exact ⟨st1, hrun1, hrel1, hpc1, hfp1, by rw [hmem1]; exact hwsFp, by rw [hmem1]; exact hwsRa,
                  fun a _ => by rw [hmem1]⟩
              | none =>
                simp only [hr, Nat.mul_add, Nat.mul_one] at hok hcode hrange ⊢
                have hcAll := hcode _ _ hrel.codeLoaded
                rw [codeAt_append, fastCompileExp_bytes] at hcAll
                obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hreg1, hpres1⟩ :=
                  fastCompileExp_correct L decls K hadm fenv nextSlot fw aw (fastScratchReg 0) 1 curPc e panSt st wv
                    hrel hpc hok he hcAll.1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
                have hfp1 : st1.regs R_FP = st.regs R_FP :=
                  hpres1 R_FP (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                have ⟨hsir, hge⟩ := hrel.stackSlotsOk slot (fastEnv_lookup_mem hlu).1 hr
                have hslot := slotWord_addr_props hadm hrel.fpAligned hrel.fpBounds hsir 0 (by simp [shapeWords])
                simp only [Nat.cast_zero, mul_zero, sub_zero] at hslot
                have hrun2 := exec_store64 decls K st1 panSt.ffi (curPc + 4 * fastExpSteps fenv (fastScratchReg 0) 1 e)
                  (fastScratchReg 0) R_FP (BitVec.ofInt 64 slot.fpOffset) hok1 hpc1 (by rw [hmem1, hdom1]; exact hcAll.2)
                  (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hslot.1
                  (by rw [hfp1]; exact hslot.2.1)
                  (by intro i hi; rw [hok1.memDomain_eq, hfp1]; exact hslot.2.2.2.2.2.2 i hi)
                let st2 := updPc (BitVec.ofNat 64 (curPc + (4 * fastExpSteps fenv (fastScratchReg 0) 1 e + 4)))
                  { st1 with mem := memWriteWord64 st.mem (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset) wv }
                have hst2Eq : updPc (BitVec.ofNat 64 (curPc + 4 * fastExpSteps fenv (fastScratchReg 0) 1 e + 4))
                    { st1 with mem := memWriteWord64 st1.mem (st1.regs R_FP + BitVec.ofInt 64 slot.fpOffset) (st1.regs (fastScratchReg 0)) } = st2 := by
                  simp only [st2, hmem1, hfp1, hreg1, Nat.add_assoc]
                rw [hst2Eq] at hrun2
                have hlt64 : (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset).toNat + 8 < 2 ^ 64 := by
                  simp only [ramEnd, ramStart, ramSize] at hslot; omega
                have hpresLt : ∀ a : BitVec 64, a.toNat < stackStart → st2.mem a = st.mem a := fun a ha =>
                  memWriteWord64_preserves_lt (lo := stackStart) hslot.2.2.2.2.1 hlt64 ha
                have hpresOut : ∀ a : BitVec 64,
                    (st.regs R_FP).toNat ≤ a.toNat ∧ a.toNat < (st.regs R_FP).toNat + 16 ∨
                    (st.regs R_FP).toNat + 16 + 8 * aw ≤ a.toNat → st2.mem a = st.mem a := by
                  intro a ha
                  apply memWriteWord64_other
                  intro b hb hbeq
                  have hnat := congrArg BitVec.toNat hbeq
                  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                    Nat.mod_eq_of_lt (by omega : (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset).toNat + b < 2 ^ 64)] at hnat
                  rcases hslot.2.2.2.1 with ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> rcases ha with ⟨h3, h4⟩ | h3 <;> omega
                have hd := regions_disjoint
                have hhe8 : heapEnd % 8 = 0 := by decide
                have hfp2 : st2.regs R_FP = st.regs R_FP := hfp1
                have hrel2 : FastRel L decls K fenv nextSlot fw aw (setVarHOLFinite x (.val (.word wv)) panSt) st2 := by
                  refine ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
                    programCodeLoaded_preserved_by_ram_write hadm (by change ProgramCodeLoaded decls st.mem st1.memDomain; rw [hdom1]; exact hrel.codeLoaded)
                      (fun a ha => hpresLt a (by simp only [heapStart] at hd; omega)),
                    by change st1.regs R_BASE = _; rw [hpres1 R_BASE (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.2.symm), hrel.regBase],
                    by change st1.regs R_GP = _; rw [hpres1 R_GP (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.1.symm), hrel.regGp],
                    by rw [hfp2]; exact hrel.fpAligned, by rw [hfp2]; exact hrel.fpBounds,
                    ?_, ?_, hrel.declsOk, hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                    fun s hs hn => by rw [hfp2]; exact hrel.stackSlotsOk s hs hn, hrel.stackSlotsDisj, ?_⟩
                  · intro a ha
                    have h1 := hrel.ordMem a ha
                    cases hm : panSt.memory a with
                    | word wa =>
                      rw [hm] at h1; simp only [setVarHOLFinite, hm]; apply wordStoredAt_congr h1; intro b hb; apply hpresLt
                      have haD := (ordinaryDomain_iff a).mp ha; unfold inOrdinaryBytes at haD
                      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                        Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]
                      simp only [heapStart] at hd; omega
                  · refine ⟨hrel.globs.1, hrel.globs.2.1, fun i g hg => ?_⟩
                    obtain ⟨wg, hglu, hws⟩ := hrel.globs.2.2 i g hg
                    refine ⟨wg, hglu, wordStoredAt_congr hws fun b hb => hpresLt _ ?_⟩
                    have hi : i < globalsWords := Nat.lt_of_lt_of_le (List.getElem?_eq_some_iff.mp hg).1 hrel.globs.1
                    have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
                      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hi ⊢; omega
                    rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
                    simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hi ⊢; omega
                  · intro y sy hly
                    by_cases hyx : y = x
                    · subst hyx; rw [hlu, Option.some.injEq] at hly; subst hly
                      refine ⟨wv, ?_, ?_⟩
                      · change (panSt.locals.update (y, .val (.word wv))).lookup y = _
                        rw [HolFiniteMapExact.lookup_update_pointwise]; simp
                      · rw [hr, hfp2]; exact wordStoredAt_memWriteWord64 st.mem _ wv
                    · obtain ⟨wy, hvly, hvaly⟩ := hrel.locals y sy hly
                      refine ⟨wy, ?_, ?_⟩
                      · change (panSt.locals.update (x, .val (.word wv))).lookup y = _
                        rw [HolFiniteMapExact.lookup_update_pointwise]; dsimp only; rw [if_neg hyx]; exact hvly
                      · cases hry : sy.reg with
                        | none =>
                          rw [hry] at hvaly; rw [hfp2]
                          have hneS : sy ≠ slot := fun heq => hyx ((fastEnv_lookup_mem hly).2.symm.trans (by rw [heq]; exact (fastEnv_lookup_mem hlu).2))
                          have hoffNe := hrel.stackSlotsDisj sy (fastEnv_lookup_mem hly).1 slot (fastEnv_lookup_mem hlu).1 hneS hry hr
                          have hsirY := (hrel.stackSlotsOk sy (fastEnv_lookup_mem hly).1 hry).1
                          have hslotY := slotWord_addr_props hadm hrel.fpAligned hrel.fpBounds hsirY 0 (by simp [shapeWords])
                          simp only [Nat.cast_zero, mul_zero, sub_zero] at hslotY
                          apply wordStoredAt_congr hvaly; intro b hb
                          apply memWriteWord64_other; intro b' hb' hbeq
                          have h64Y : (st.regs R_FP + BitVec.ofInt 64 sy.fpOffset).toNat + b < 2 ^ 64 := by
                            simp only [ramEnd, ramStart, ramSize] at hslotY; omega
                          have hnat := congrArg BitVec.toNat hbeq
                          rw [BitVec.toNat_add (x := st.regs R_FP + BitVec.ofInt 64 sy.fpOffset),
                            BitVec.toNat_add (x := st.regs R_FP + BitVec.ofInt 64 slot.fpOffset),
                            BitVec.toNat_ofNat, BitVec.toNat_ofNat,
                            Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt (by omega : b' < 2 ^ 64),
                            Nat.mod_eq_of_lt h64Y, Nat.mod_eq_of_lt (by omega : (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset).toNat + b' < 2 ^ 64)] at hnat
                          omega
                        | some ry =>
                          rw [hry] at hvaly
                          have hp := (hrel.regsOk sy (fastEnv_lookup_mem hly).1 ry hry).2.2.2.2.2
                          exact (hpres1 ry (by unfold fastScratchReg; rcases hp with h1 | h2 <;> omega)
                            (fun k _ hk2 => by unfold fastScratchReg; rcases hp with h1 | h2 <;> omega)).trans hvaly
                refine ⟨st2, AsmRun.trans hrun1 hrun2, hrel2, rfl, hfp2, ?_, ?_, fun a ha => hpresOut a (Or.inr ha.1)⟩
                · apply wordStoredAt_congr hwsFp; intro b hb; apply hpresOut; left
                  have h64 : (st.regs R_FP).toNat + b < 2 ^ 64 := by
                    have := hrel.fpBounds.2; simp only [ramEnd, ramStart, ramSize] at this; omega
                  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega
                · apply wordStoredAt_congr hwsRa; intro b hb; apply hpresOut; left
                  have h64 : (st.regs R_FP).toNat + 8 + b < 2 ^ 64 := by
                    have := hrel.fpBounds.2; simp only [ramEnd, ramStart, ramSize] at this; omega
                  rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat,
                    show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                    Nat.mod_eq_of_lt (by omega : (st.regs R_FP).toNat + 8 < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega
  | .store addr e =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval; dsimp only at heval
    cases ha : evalHOLExact panSt.toExact addr with
    | none => simp [ha] at heval; exact absurd heval.1.symm hnoErr
    | some va =>
      cases va with
      | rStruct _ | nStruct _ _ => simp [ha] at heval; exact absurd heval.1.symm hnoErr
      | val wla =>
        cases wla with
        | word a =>
          cases he : evalHOLExact panSt.toExact e with
          | none => simp [ha, he] at heval; exact absurd heval.1.symm hnoErr
          | some ve =>
            cases ve with
            | rStruct _ | nStruct _ _ =>
              simp only [fastStmtOk, Bool.and_eq_true] at hok
              have hvalWord : False := by
                cases hre : fastExpReg? fenv e with
                | some re =>
                  obtain ⟨xe, se, rfl, hlue, _⟩ := fastExpReg?_eq_some hre
                  obtain ⟨we, hvle, _⟩ := hrel.locals xe se hlue
                  simp [evalHOLExact, PanSemStateFiniteExact.toExact, hvle] at he
                | none =>
                  rw [hre] at hok
                  obtain ⟨_, hw⟩ := fastExpOk_eval_isWord (fun x s hlu => let ⟨w, h, _⟩ := hrel.locals x s hlu; ⟨w, h⟩) hok.2 he
                  cases hw
              exact False.elim hvalWord
            | val wle =>
              cases wle with
              | word wv =>
                simp only [ha, he, flattenHOL] at heval
                cases hstM : panMemStoresHOL a [.word wv] panSt.memaddrs panSt.memory with
                | none => simp [hstM] at heval; exact absurd heval.1.symm hnoErr
                | some m' =>
                  simp only [hstM, Prod.mk.injEq] at heval; obtain ⟨rfl, rfl⟩ := heval
                  have hdomOrd : ordinaryDomain a ∧ m' = fun x => if x = a then .word wv else panSt.memory x := by
                    simp only [panMemStoresHOL, panMemStoreHOL] at hstM
                    split_ifs at hstM with hdA
                    rw [hrel.declsOk.2.1] at hdA; simp only [Option.some.injEq] at hstM; exact ⟨hdA, hstM.symm⟩
                  -- Split `addr` via `splitAddrImm`
                  rcases hsp : splitAddrImm addr with ⟨baseExp, imm⟩
                  have hbaseEval : ∃ baseW : BitVec 64,
                      evalHOLExact panSt.toExact baseExp = some (.val (.word baseW)) ∧
                      a = baseW + imm ∧ isImm12 imm = true := by
                    unfold splitAddrImm at hsp
                    split at hsp
                    · rename_i b c; split_ifs at hsp with hc
                      · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                        obtain ⟨bw, hbv, haEq⟩ := evalHOLExact_add_const1 panSt b c a ha
                        exact ⟨bw, hbv, haEq, hc⟩
                      · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                        exact ⟨a, ha, (BitVec.add_zero a).symm, by decide⟩
                    · rename_i b c1 c2; dsimp only at hsp; split_ifs at hsp with hc
                      · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                        obtain ⟨bw, hbv, haEq⟩ := evalHOLExact_add_const2 panSt b c1 c2 a ha
                        exact ⟨bw, hbv, haEq, hc⟩
                      · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                        exact ⟨a, ha, (BitVec.add_zero a).symm, by decide⟩
                    · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                      exact ⟨a, ha, (BitVec.add_zero a).symm, by decide⟩
                  obtain ⟨baseW, hbaseEv, haEq, hoff12⟩ := hbaseEval
                  simp only [fastStmtOk, hsp, Bool.and_eq_true] at hok
                  simp only [fastCompileStmt, fastStmtBytes, fastStmtSteps, hsp] at hcode hrange ⊢
                  have hcAll := hcode _ _ hrel.codeLoaded
                  rw [codeAt_append, codeAt_append] at hcAll
                  set baseS := match fastExpReg? fenv baseExp with | some _ => 0 | none => fastExpSteps fenv (fastScratchReg 0) 1 baseExp
                  set sNext := match fastExpReg? fenv baseExp with | some _ => 0 | none => 1
                  set valS := match fastExpReg? fenv e with | some _ => 0 | none => fastExpSteps fenv (fastScratchReg sNext) (sNext + 1) e
                  set rb := match fastExpReg? fenv baseExp with | some r => r | none => fastScratchReg 0
                  set rv := match fastExpReg? fenv e with | some r => r | none => fastScratchReg sNext
                  have hbytesEq : fastStmtBytes fenv nextSlot (.store addr e) = 4 * (baseS + valS + 1) := by
                    dsimp only [fastStmtBytes, fastStmtSteps, baseS, valS, sNext]
                    rw [hsp]; dsimp only
                    cases fastExpReg? fenv baseExp <;> cases fastExpReg? fenv e <;> rfl
                  have hrangeS : PcExecRange curPc (4 * (baseS + valS + 1)) := by
                    have hr0 := hrange
                    simp only [fastStmtBytes, fastStmtSteps, hsp] at hbytesEq
                    rw [← hbytesEq]; exact hr0
                  have hhc1 := hcAll.1.1
                  have hhc2 : CodeAt st.mem st.memDomain (curPc + 4 * baseS)
                      (match fastExpReg? fenv e with
                       | some r => (r, ([] : List (HolAsm 64)))
                       | none => (fastScratchReg sNext, fastCompileExp fenv (fastScratchReg sNext) (sNext + 1) e)).2 := by
                    have h2 := hcAll.1.2
                    dsimp only [baseS, sNext] at h2 ⊢
                    cases hrb' : fastExpReg? fenv baseExp with
                    | some _ => simp only [hrb', progBytesLen_nil, Nat.mul_zero] at h2 ⊢; exact h2
                    | none => simp only [hrb', fastCompileExp_bytes] at h2 ⊢; exact h2
                  have hhc3 : CodeAt st.mem st.memDomain (curPc + (4 * baseS + 4 * valS))
                      [.inst (.mem .store rv (.addr rb imm))] := by
                    have h3 := hcAll.2
                    dsimp only [baseS, sNext, valS, rb, rv] at h3 ⊢
                    cases hrb' : fastExpReg? fenv baseExp <;> cases hrv' : fastExpReg? fenv e <;>
                      simp only [hrb', hrv', progBytesLen_append, progBytesLen_nil, fastCompileExp_bytes, Nat.mul_zero] at h3 ⊢ <;>
                      exact h3
                  clear hcAll
                  have hcAll := And.intro (And.intro hhc1 hhc2) hhc3
                  have hstep1 : ∃ st1 : AsmState 64,
                      AsmRun (mkSubmission decls K) st panSt.ffi baseS st1 panSt.ffi ∧
                      FastRel L decls K fenv nextSlot fw aw panSt st1 ∧
                      st1.pc = BitVec.ofNat 64 (curPc + 4 * baseS) ∧
                      st1.mem = st.mem ∧ st1.regs R_FP = st.regs R_FP ∧
                      st1.regs rb = baseW ∧ regValid rb = true ∧
                      (rb = fastScratchReg 0 ∨ rb < 5 ∨ 9 ≤ rb) := by
                    cases hrb : fastExpReg? fenv baseExp with
                    | some r0 =>
                      have hb0 : baseS = 0 := by simp [baseS, hrb]
                      have hrbEq : rb = r0 := by simp [rb, hrb]
                      rw [hb0, hrbEq]
                      obtain ⟨x0, s0, hEq0, hlu0, hsreg0⟩ := fastExpReg?_eq_some hrb
                      obtain ⟨w0, hv0, hr0v⟩ := hrel.locals x0 s0 hlu0
                      rw [hEq0] at hbaseEv; simp only [evalHOLExact, PanSemStateFiniteExact.toExact, hv0, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hbaseEv
                      subst hbaseEv; rw [hsreg0] at hr0v
                      have hp := hrel.regsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0
                      exact ⟨st, AsmRun.refl _ _ _, hrel, by simpa using hpc, rfl, rfl, hr0v, hp.1, Or.inr hp.2.2.2.2.2⟩
                    | none =>
                      have hbN : baseS = fastExpSteps fenv (fastScratchReg 0) 1 baseExp := by simp [baseS, hrb]
                      have hrbEq : rb = fastScratchReg 0 := by simp [rb, hrb]
                      rw [hbN, hrbEq]
                      simp only [hrb] at hok hcAll
                      obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                        fastCompileExp_correct L decls K hadm fenv nextSlot fw aw (fastScratchReg 0) 1 curPc baseExp panSt st baseW
                          hrel hpc hok.1 hbaseEv hcAll.1.1 (pcExecRange_sub hrangeS (Nat.le_refl _) (by rw [hbN]; omega))
                      have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hrel.okBase.memDomain_eq]
                      have hfp1 : st1.regs R_FP = st.regs R_FP := pres1 R_FP (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                      have hrel1 : FastRel L decls K fenv nextSlot fw aw panSt st1 :=
                        ⟨ok1, by rw [mem1, hdom1]; exact hrel.codeLoaded,
                          by rw [pres1 R_BASE (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.2.symm), hrel.regBase],
                          by rw [pres1 R_GP (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.1.symm), hrel.regGp],
                          by rw [hfp1]; exact hrel.fpAligned, by rw [hfp1]; exact hrel.fpBounds,
                          by rw [mem1]; exact hrel.ordMem, by rw [mem1]; exact hrel.globs, hrel.declsOk,
                          hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                          fun s hs hn => by rw [hfp1]; exact hrel.stackSlotsOk s hs hn, hrel.stackSlotsDisj,
                          fun y sy hly => by
                            obtain ⟨wy, hvly, hvaly⟩ := hrel.locals y sy hly
                            refine ⟨wy, hvly, ?_⟩
                            cases hry : sy.reg with
                            | none => rw [hry] at hvaly; rw [mem1, hfp1]; exact hvaly
                            | some ry =>
                              rw [hry] at hvaly
                              have hp := (hrel.regsOk sy (fastEnv_lookup_mem hly).1 ry hry).2.2.2.2.2
                              exact (pres1 ry (by unfold fastScratchReg; rcases hp with h1 | h2 <;> omega)
                                (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega)).trans hvaly⟩
                      exact ⟨st1, hr1, hrel1, pc1, mem1, hfp1, reg1, (fastScratchReg_props (by decide)).1, Or.inl rfl⟩
                  obtain ⟨st1, hrun1, hrel1, hpc1, hmem1, hfp1, hrbVal1, hrbOk, hrbKind⟩ := hstep1
                  have hdom1 : st1.memDomain = st.memDomain := by rw [hrel1.okBase.memDomain_eq, hrel.okBase.memDomain_eq]
                  -- Step 2: evaluate value `e` into `rv` (preserving `rb`!)
                  have hstep2 : ∃ st2 : AsmState 64,
                      AsmRun (mkSubmission decls K) st1 panSt.ffi valS st2 panSt.ffi ∧
                      FastRel L decls K fenv nextSlot fw aw panSt st2 ∧
                      st2.pc = BitVec.ofNat 64 (curPc + 4 * baseS + 4 * valS) ∧
                      st2.mem = st.mem ∧ st2.regs R_FP = st.regs R_FP ∧
                      st2.regs rb = baseW ∧ st2.regs rv = wv ∧ regValid rv = true := by
                    cases hrv : fastExpReg? fenv e with
                    | some r1 =>
                      have hv0 : valS = 0 := by simp [valS, hrv]
                      have hrvEq : rv = r1 := by simp [rv, hrv]
                      rw [hv0, hrvEq]
                      obtain ⟨x1, s1, hEq1, hlu1, hsreg1⟩ := fastExpReg?_eq_some hrv
                      obtain ⟨w1, hv1, hr1v⟩ := hrel1.locals x1 s1 hlu1
                      rw [hEq1] at he; simp only [evalHOLExact, PanSemStateFiniteExact.toExact, hv1, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at he
                      subst he; rw [hsreg1] at hr1v
                      have hp := hrel1.regsOk s1 (fastEnv_lookup_mem hlu1).1 r1 hsreg1
                      exact ⟨st1, AsmRun.refl _ _ _, hrel1, by simpa using hpc1, hmem1, hfp1, hrbVal1, hr1v, hp.1⟩
                    | none =>
                      have hvN : valS = fastExpSteps fenv (fastScratchReg sNext) (sNext + 1) e := by simp [valS, hrv]
                      have hrvEq : rv = fastScratchReg sNext := by simp [rv, hrv]
                      rw [hvN, hrvEq]
                      simp only [hrv] at hok hcAll
                      have hsNextLt : sNext < 4 := by dsimp only [sNext]; cases fastExpReg? fenv baseExp <;> (dsimp only; omega)
                      obtain ⟨st2, hr2, ok2, pc2, mem2, reg2, pres2⟩ :=
                        fastCompileExp_correct L decls K hadm fenv nextSlot fw aw (fastScratchReg sNext) (sNext + 1)
                          (curPc + 4 * baseS) e panSt st1 wv hrel1 hpc1 hok.2 he (by rw [hmem1, hdom1]; exact hcAll.1.2)
                          (pcExecRange_sub hrangeS (by omega) (by rw [hvN]; omega))
                      have hdom2 : st2.memDomain = st.memDomain := by rw [ok2.memDomain_eq, hrel.okBase.memDomain_eq]
                      have hmem2 : st2.mem = st.mem := mem2.trans hmem1
                      have hfp2 : st2.regs R_FP = st.regs R_FP :=
                        (pres2 R_FP (fastScratchReg_props hsNextLt).2.2.1.symm
                          (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)).trans hfp1
                      have hrbSt2 : st2.regs rb = baseW := by
                        rcases hrbKind with h0 | hloc
                        · have hsn1 : sNext = 1 := by
                            dsimp only [sNext]; cases hrb : fastExpReg? fenv baseExp with
                            | none => rfl
                            | some r0 =>
                              obtain ⟨x0, s0, _, hlu0, hsreg0⟩ := fastExpReg?_eq_some hrb
                              have hp := (hrel.regsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0).2.2.2.2.2
                              have : rb = r0 := by simp [rb, hrb]
                              rw [h0] at this; unfold fastScratchReg at this; rcases hp with h1 | h2 <;> omega
                          rw [pres2 rb (by rw [h0, hsn1]; decide) (fun k hk1 hk2 => by rw [h0, hsn1] at *; unfold fastScratchReg; omega), hrbVal1]
                        · have hsb := fastScratchReg_bounds hsNextLt
                          rw [pres2 rb (by rcases hloc with h1 | h2 <;> omega)
                            (fun k _ hk2 => by have hsbk := fastScratchReg_bounds hk2; rcases hloc with h1 | h2 <;> omega), hrbVal1]
                      have hrel2 : FastRel L decls K fenv nextSlot fw aw panSt st2 :=
                        ⟨ok2, by rw [hmem2, hdom2]; exact hrel.codeLoaded,
                          by rw [pres2 R_BASE (fastScratchReg_props hsNextLt).2.2.2.2.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.2.symm), hrel1.regBase],
                          by rw [pres2 R_GP (fastScratchReg_props hsNextLt).2.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.1.symm), hrel1.regGp],
                          by rw [hfp2]; exact hrel.fpAligned, by rw [hfp2]; exact hrel.fpBounds,
                          by rw [hmem2]; exact hrel.ordMem, by rw [hmem2]; exact hrel.globs, hrel.declsOk,
                          hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                          fun s hs hn => by rw [hfp2]; exact hrel.stackSlotsOk s hs hn, hrel.stackSlotsDisj,
                          fun y sy hly => by
                            obtain ⟨wy, hvly, hvaly⟩ := hrel1.locals y sy hly
                            refine ⟨wy, hvly, ?_⟩
                            cases hry : sy.reg with
                            | none => rw [hry] at hvaly; rw [mem2, hfp2, ← hfp1]; exact hvaly
                            | some ry =>
                              rw [hry] at hvaly
                              have hp := (hrel.regsOk sy (fastEnv_lookup_mem hly).1 ry hry).2.2.2.2.2
                              have hsb := fastScratchReg_bounds hsNextLt
                              exact (pres2 ry (by rcases hp with h1 | h2 <;> omega)
                                (fun k _ hk2 => by have hsbk := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega)).trans hvaly⟩
                      exact ⟨st2, hr2, hrel2, pc2, hmem2, hfp2, hrbSt2, reg2, (fastScratchReg_props hsNextLt).1⟩
                  obtain ⟨st2, hrun2, hrel2, hpc2, hmem2, hfp2, hrb2, hrv2, hrvOk⟩ := hstep2
                  have hdom2 : st2.memDomain = st.memDomain := by rw [hrel2.okBase.memDomain_eq, hrel.okBase.memDomain_eq]
                  -- Step 3: `sd rv, imm(rb)`
                  have hordA := (ordinaryDomain_iff a).mp hdomOrd.1
                  have hhe8 : heapEnd % 8 = 0 := by decide
                  have haHi8 : a.toNat + 8 ≤ heapEnd := by unfold inOrdinaryBytes at hordA; omega
                  have ha64 : a.toNat + 8 < 2 ^ 64 := by
                    simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at haHi8; omega
                  have hrun3 := exec_store64 decls K st2 panSt.ffi (curPc + 4 * baseS + 4 * valS) rv rb imm
                    hrel2.okBase hpc2 (by rw [hmem2, hdom2]; simpa only [Nat.add_assoc] using hcAll.2)
                    (pcExecRange_sub hrangeS (by omega) (by omega)) hrvOk hrbOk (isImm12_addrOk imm hoff12)
                    (by rw [hrb2, ← haEq]; exact hordA.1)
                    (by intro i hi; rw [hrel2.okBase.memDomain_eq, hrb2, ← haEq]
                        apply ordinaryByte_in_programDomain _ hadm; unfold inOrdinaryBytes at hordA ⊢
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : i < 2 ^ 64), Nat.mod_eq_of_lt (by omega : a.toNat + i < 2 ^ 64)]; omega)
                  let st3 := updPc (BitVec.ofNat 64 (curPc + 4 * (baseS + valS + 1))) { st2 with mem := memWriteWord64 st.mem a wv }
                  have hst3Eq : updPc (BitVec.ofNat 64 (curPc + 4 * baseS + 4 * valS + 4))
                      { st2 with mem := memWriteWord64 st2.mem (st2.regs rb + imm) (st2.regs rv) } = st3 := by
                    simp only [st3, hmem2, hrb2, hrv2, ← haEq, show curPc + 4 * baseS + 4 * valS + 4 = curPc + 4 * (baseS + valS + 1) by omega]
                  rw [hst3Eq] at hrun3
                  have hpresLt : ∀ x : BitVec 64, x.toNat < sourceBase → st3.mem x = st.mem x := fun x hx =>
                    memWriteWord64_preserves_lt (lo := sourceBase) hordA.2.1 ha64 hx
                  have hpresGe : ∀ x : BitVec 64, heapEnd ≤ x.toNat → st3.mem x = st.mem x := fun x hx =>
                    memWriteWord64_preserves_ge (hi := heapEnd) haHi8 hx
                  have hleH := heapEnd_le_stackStart
                  have hfpLeR := hrel.fpBounds.2
                  have hfpGeS := hrel.fpBounds.1
                  have hrel3 : FastRel L decls K fenv nextSlot fw aw { panSt with memory := m' } st3 := by
                    refine ⟨⟨hrel2.okBase.memDomain_eq, hrel2.okBase.lr_eq, hrel2.okBase.be_eq, hrel2.okBase.align_eq, hrel2.okBase.not_failed⟩,
                      programCodeLoaded_preserved_by_ram_write hadm (by change ProgramCodeLoaded decls st.mem st2.memDomain; rw [hdom2]; exact hrel.codeLoaded) hpresLt,
                      hrel2.regBase, hrel2.regGp, hrel2.fpAligned, hrel2.fpBounds,
                      ?_, ?_, hrel.declsOk, hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                      hrel2.stackSlotsOk, hrel.stackSlotsDisj, ?_⟩
                    · intro x hx
                      rw [hdomOrd.2]
                      by_cases hxa : x = a
                      · subst hxa; simp only [↓reduceIte]; exact wordStoredAt_memWriteWord64 st.mem x wv
                      · simp only [hxa, ↓reduceIte]
                        have hoX := hrel.ordMem x hx
                        cases hm : panSt.memory x with
                        | word wx =>
                          rw [hm] at hoX; apply wordStoredAt_congr hoX; intro b hb
                          apply memWriteWord64_other; intro b' hb' hbeq
                          have hxD := (ordinaryDomain_iff x).mp hx; unfold inOrdinaryBytes at hxD
                          have hx64 : x.toNat + b < 2 ^ 64 := by
                            simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hxD; omega
                          have hnat := congrArg BitVec.toNat hbeq
                          rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
                            Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt (by omega : b' < 2 ^ 64),
                            Nat.mod_eq_of_lt hx64, Nat.mod_eq_of_lt (by omega : a.toNat + b' < 2 ^ 64)] at hnat
                          exact hxa (BitVec.eq_of_toNat_eq (by omega))
                    · refine ⟨hrel.globs.1, hrel.globs.2.1, fun i g hg => ?_⟩
                      obtain ⟨wg, hglu, hws⟩ := hrel.globs.2.2 i g hg
                      refine ⟨wg, hglu, wordStoredAt_congr hws fun b hb => hpresGe _ ?_⟩
                      have hi : i < globalsWords := Nat.lt_of_lt_of_le (List.getElem?_eq_some_iff.mp hg).1 hrel.globs.1
                      have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
                        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hi ⊢; omega
                      rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]; omega
                    · intro y sy hly
                      obtain ⟨wy, hvly, hvaly⟩ := hrel2.locals y sy hly
                      refine ⟨wy, hvly, ?_⟩
                      cases hry : sy.reg with
                      | some ry => rw [hry] at hvaly; exact hvaly
                      | none =>
                        rw [hry] at hvaly
                        have hsirY := (hrel2.stackSlotsOk sy (fastEnv_lookup_mem hly).1 hry).1
                        have hslotY := slotWord_addr_props hadm hrel2.fpAligned hrel2.fpBounds hsirY 0 (by simp [shapeWords])
                        simp only [Nat.cast_zero, mul_zero, sub_zero] at hslotY
                        rw [hmem2] at hvaly
                        apply wordStoredAt_congr hvaly; intro b hb; apply hpresGe
                        have h64Y : (st2.regs R_FP + BitVec.ofInt 64 sy.fpOffset).toNat + b < 2 ^ 64 := by
                          simp only [ramEnd, ramStart, ramSize] at hslotY; omega
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt h64Y]; omega
                  refine ⟨rfl, rfl, st3, AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3, hrel3, by rw [hbytesEq]; rfl, hfp2, ?_, ?_,
                    fun x hx => hpresGe x (by omega)⟩
                  · apply wordStoredAt_congr hwsFp; intro b hb; apply hpresGe
                    have h64 : (st.regs R_FP).toNat + b < 2 ^ 64 := by simp only [ramEnd, ramStart, ramSize] at hfpLeR; omega
                    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega
                  · apply wordStoredAt_congr hwsRa; intro b hb; apply hpresGe
                    have h64 : (st.regs R_FP).toNat + 8 + b < 2 ^ 64 := by simp only [ramEnd, ramStart, ramSize] at hfpLeR; omega
                    rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat,
                      show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                      Nat.mod_eq_of_lt (by omega : (st.regs R_FP).toNat + 8 < 2 ^ 64), Nat.mod_eq_of_lt h64]; omega
  | .storeByte addr e =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at heval; dsimp only at heval
    cases ha : evalHOLExact panSt.toExact addr with
    | none => simp [ha] at heval; exact absurd heval.1.symm hnoErr
    | some va =>
      cases va with
      | rStruct _ | nStruct _ _ => simp [ha] at heval; exact absurd heval.1.symm hnoErr
      | val wla =>
        cases wla with
        | word a =>
          cases he : evalHOLExact panSt.toExact e with
          | none => simp [ha, he] at heval; exact absurd heval.1.symm hnoErr
          | some ve =>
            cases ve with
            | rStruct _ | nStruct _ _ => simp [ha, he] at heval; exact absurd heval.1.symm hnoErr
            | val wle =>
              cases wle with
              | word wv =>
                simp only [ha, he] at heval
                cases hsb : panMemStoreByteWord8HOL panSt.memory panSt.memaddrs panSt.be a (BitVec.setWidth 8 wv) with
                | none => simp [hsb] at heval; exact absurd heval.1.symm hnoErr
                | some m' =>
                  simp [hsb] at heval; obtain ⟨rfl, rfl⟩ := heval
                  -- Unpack `panMemStoreByteWord8HOL`
                  have hsbInfo : ∃ cell : BitVec 64,
                      ordinaryDomain (panByteAlignHOL a) ∧ inOrdinaryBytes a ∧
                      panSt.memory (panByteAlignHOL a) = .word cell ∧
                      m' = fun current =>
                        if current = panByteAlignHOL a then
                          .word (panSetByteHOL a (BitVec.ofNat 64 (BitVec.ofNat 8 wv.toNat).toNat) cell false)
                        else panSt.memory current := by
                    have hsw : BitVec.setWidth 8 wv = BitVec.ofNat 8 wv.toNat := by
                      apply BitVec.eq_of_toNat_eq; simp
                    rw [hsw] at hsb
                    unfold panMemStoreByteWord8HOL at hsb
                    dsimp only at hsb
                    cases hcell : panSt.memory (panByteAlignHOL a) with
                    | word cell =>
                      simp only [hcell, hrel.declsOk.2.2.2.1] at hsb
                      split_ifs at hsb with hdomA
                      · rw [hrel.declsOk.2.1] at hdomA
                        simp only [Option.some.injEq] at hsb
                        have hordA := (ordinaryDomain_iff (panByteAlignHOL a)).mp hdomA
                        have hhe8 : heapEnd % 8 = 0 := by decide
                        have hba : (panByteAlignHOL a).toNat = (a.toNat / 8) * 8 := panByteAlignHOL_64_toNat a
                        have hinA : inOrdinaryBytes a := by unfold inOrdinaryBytes at hordA ⊢; omega
                        exact ⟨cell, hdomA, hinA, rfl, hsb.symm⟩
                  obtain ⟨cell, hdomOrd, hinOrd, hcell, hm'Eq⟩ := hsbInfo
                  rcases hsp : splitAddrImm addr with ⟨baseExp, imm⟩
                  have hbaseEval : ∃ baseW : BitVec 64,
                      evalHOLExact panSt.toExact baseExp = some (.val (.word baseW)) ∧
                      a = baseW + imm ∧ isImm12 imm = true := by
                    unfold splitAddrImm at hsp
                    split at hsp
                    · rename_i b c; split_ifs at hsp with hc
                      · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                        obtain ⟨bw, hbv, haEq⟩ := evalHOLExact_add_const1 panSt b c a ha
                        exact ⟨bw, hbv, haEq, hc⟩
                      · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                        exact ⟨a, ha, (BitVec.add_zero a).symm, by decide⟩
                    · rename_i b c1 c2; dsimp only at hsp; split_ifs at hsp with hc
                      · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                        obtain ⟨bw, hbv, haEq⟩ := evalHOLExact_add_const2 panSt b c1 c2 a ha
                        exact ⟨bw, hbv, haEq, hc⟩
                      · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                        exact ⟨a, ha, (BitVec.add_zero a).symm, by decide⟩
                    · simp only [Prod.mk.injEq] at hsp; obtain ⟨rfl, rfl⟩ := hsp
                      exact ⟨a, ha, (BitVec.add_zero a).symm, by decide⟩
                  obtain ⟨baseW, hbaseEv, haEq, hoff12⟩ := hbaseEval
                  simp only [fastStmtOk, hsp, Bool.and_eq_true] at hok
                  simp only [fastCompileStmt, fastStmtBytes, fastStmtSteps, hsp] at hcode hrange ⊢
                  have hcAll := hcode _ _ hrel.codeLoaded
                  rw [codeAt_append, codeAt_append] at hcAll
                  set baseS := match fastExpReg? fenv baseExp with | some _ => 0 | none => fastExpSteps fenv (fastScratchReg 0) 1 baseExp
                  set sNext := match fastExpReg? fenv baseExp with | some _ => 0 | none => 1
                  set valS := match fastExpReg? fenv e with | some _ => 0 | none => fastExpSteps fenv (fastScratchReg sNext) (sNext + 1) e
                  set rb := match fastExpReg? fenv baseExp with | some r => r | none => fastScratchReg 0
                  set rv := match fastExpReg? fenv e with | some r => r | none => fastScratchReg sNext
                  have hbytesEq : fastStmtBytes fenv nextSlot (.storeByte addr e) = 4 * (baseS + valS + 1) := by
                    dsimp only [fastStmtBytes, fastStmtSteps, baseS, valS, sNext]
                    rw [hsp]; dsimp only
                    cases fastExpReg? fenv baseExp <;> cases fastExpReg? fenv e <;> rfl
                  have hrangeS : PcExecRange curPc (4 * (baseS + valS + 1)) := by
                    have hr0 := hrange
                    simp only [fastStmtBytes, fastStmtSteps, hsp] at hbytesEq
                    rw [← hbytesEq]; exact hr0
                  have hhc1 := hcAll.1.1
                  have hhc2 : CodeAt st.mem st.memDomain (curPc + 4 * baseS)
                      (match fastExpReg? fenv e with
                       | some r => (r, ([] : List (HolAsm 64)))
                       | none => (fastScratchReg sNext, fastCompileExp fenv (fastScratchReg sNext) (sNext + 1) e)).2 := by
                    have h2 := hcAll.1.2
                    dsimp only [baseS, sNext] at h2 ⊢
                    cases hrb' : fastExpReg? fenv baseExp with
                    | some _ => simp only [hrb', progBytesLen_nil, Nat.mul_zero] at h2 ⊢; exact h2
                    | none => simp only [hrb', fastCompileExp_bytes] at h2 ⊢; exact h2
                  have hhc3 : CodeAt st.mem st.memDomain (curPc + (4 * baseS + 4 * valS))
                      [.inst (.mem .store8 rv (.addr rb imm))] := by
                    have h3 := hcAll.2
                    dsimp only [baseS, sNext, valS, rb, rv] at h3 ⊢
                    cases hrb' : fastExpReg? fenv baseExp <;> cases hrv' : fastExpReg? fenv e <;>
                      simp only [hrb', hrv', progBytesLen_append, progBytesLen_nil, fastCompileExp_bytes, Nat.mul_zero] at h3 ⊢ <;>
                      exact h3
                  clear hcAll
                  have hcAll := And.intro (And.intro hhc1 hhc2) hhc3
                  have hstep1 : ∃ st1 : AsmState 64,
                      AsmRun (mkSubmission decls K) st panSt.ffi baseS st1 panSt.ffi ∧
                      FastRel L decls K fenv nextSlot fw aw panSt st1 ∧
                      st1.pc = BitVec.ofNat 64 (curPc + 4 * baseS) ∧
                      st1.mem = st.mem ∧ st1.regs R_FP = st.regs R_FP ∧
                      st1.regs rb = baseW ∧ regValid rb = true ∧
                      (rb = fastScratchReg 0 ∨ rb < 5 ∨ 9 ≤ rb) := by
                    cases hrb : fastExpReg? fenv baseExp with
                    | some r0 =>
                      have hb0 : baseS = 0 := by simp [baseS, hrb]
                      have hrbEq : rb = r0 := by simp [rb, hrb]
                      rw [hb0, hrbEq]
                      obtain ⟨x0, s0, hEq0, hlu0, hsreg0⟩ := fastExpReg?_eq_some hrb
                      obtain ⟨w0, hv0, hr0v⟩ := hrel.locals x0 s0 hlu0
                      rw [hEq0] at hbaseEv; simp only [evalHOLExact, PanSemStateFiniteExact.toExact, hv0, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hbaseEv
                      subst hbaseEv; rw [hsreg0] at hr0v
                      have hp := hrel.regsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0
                      exact ⟨st, AsmRun.refl _ _ _, hrel, by simpa using hpc, rfl, rfl, hr0v, hp.1, Or.inr hp.2.2.2.2.2⟩
                    | none =>
                      have hbN : baseS = fastExpSteps fenv (fastScratchReg 0) 1 baseExp := by simp [baseS, hrb]
                      have hrbEq : rb = fastScratchReg 0 := by simp [rb, hrb]
                      rw [hbN, hrbEq]
                      simp only [hrb] at hok hcAll
                      obtain ⟨st1, hr1, ok1, pc1, mem1, reg1, pres1⟩ :=
                        fastCompileExp_correct L decls K hadm fenv nextSlot fw aw (fastScratchReg 0) 1 curPc baseExp panSt st baseW
                          hrel hpc hok.1 hbaseEv hcAll.1.1 (pcExecRange_sub hrangeS (Nat.le_refl _) (by rw [hbN]; omega))
                      have hdom1 : st1.memDomain = st.memDomain := by rw [ok1.memDomain_eq, hrel.okBase.memDomain_eq]
                      have hfp1 : st1.regs R_FP = st.regs R_FP := pres1 R_FP (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)
                      have hrel1 : FastRel L decls K fenv nextSlot fw aw panSt st1 :=
                        ⟨ok1, by rw [mem1, hdom1]; exact hrel.codeLoaded,
                          by rw [pres1 R_BASE (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.2.symm), hrel.regBase],
                          by rw [pres1 R_GP (by decide) (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.1.symm), hrel.regGp],
                          by rw [hfp1]; exact hrel.fpAligned, by rw [hfp1]; exact hrel.fpBounds,
                          by rw [mem1]; exact hrel.ordMem, by rw [mem1]; exact hrel.globs, hrel.declsOk,
                          hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                          fun s hs hn => by rw [hfp1]; exact hrel.stackSlotsOk s hs hn, hrel.stackSlotsDisj,
                          fun y sy hly => by
                            obtain ⟨wy, hvly, hvaly⟩ := hrel.locals y sy hly
                            refine ⟨wy, hvly, ?_⟩
                            cases hry : sy.reg with
                            | none => rw [hry] at hvaly; rw [mem1, hfp1]; exact hvaly
                            | some ry =>
                              rw [hry] at hvaly
                              have hp := (hrel.regsOk sy (fastEnv_lookup_mem hly).1 ry hry).2.2.2.2.2
                              exact (pres1 ry (by unfold fastScratchReg; rcases hp with h1 | h2 <;> omega)
                                (fun k _ hk2 => by have hsb := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega)).trans hvaly⟩
                      exact ⟨st1, hr1, hrel1, pc1, mem1, hfp1, reg1, (fastScratchReg_props (by decide)).1, Or.inl rfl⟩
                  obtain ⟨st1, hrun1, hrel1, hpc1, hmem1, hfp1, hrbVal1, hrbOk, hrbKind⟩ := hstep1
                  have hdom1 : st1.memDomain = st.memDomain := by rw [hrel1.okBase.memDomain_eq, hrel.okBase.memDomain_eq]
                  have hstep2 : ∃ st2 : AsmState 64,
                      AsmRun (mkSubmission decls K) st1 panSt.ffi valS st2 panSt.ffi ∧
                      FastRel L decls K fenv nextSlot fw aw panSt st2 ∧
                      st2.pc = BitVec.ofNat 64 (curPc + 4 * baseS + 4 * valS) ∧
                      st2.mem = st.mem ∧ st2.regs R_FP = st.regs R_FP ∧
                      st2.regs rb = baseW ∧ st2.regs rv = wv ∧ regValid rv = true := by
                    cases hrv : fastExpReg? fenv e with
                    | some r1 =>
                      have hv0 : valS = 0 := by simp [valS, hrv]
                      have hrvEq : rv = r1 := by simp [rv, hrv]
                      rw [hv0, hrvEq]
                      obtain ⟨x1, s1, hEq1, hlu1, hsreg1⟩ := fastExpReg?_eq_some hrv
                      obtain ⟨w1, hv1, hr1v⟩ := hrel1.locals x1 s1 hlu1
                      rw [hEq1] at he; simp only [evalHOLExact, PanSemStateFiniteExact.toExact, hv1, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at he
                      subst he; rw [hsreg1] at hr1v
                      have hp := hrel1.regsOk s1 (fastEnv_lookup_mem hlu1).1 r1 hsreg1
                      exact ⟨st1, AsmRun.refl _ _ _, hrel1, by simpa using hpc1, hmem1, hfp1, hrbVal1, hr1v, hp.1⟩
                    | none =>
                      have hvN : valS = fastExpSteps fenv (fastScratchReg sNext) (sNext + 1) e := by simp [valS, hrv]
                      have hrvEq : rv = fastScratchReg sNext := by simp [rv, hrv]
                      rw [hvN, hrvEq]
                      simp only [hrv] at hok hcAll
                      have hsNextLt : sNext < 4 := by dsimp only [sNext]; cases fastExpReg? fenv baseExp <;> (dsimp only; omega)
                      obtain ⟨st2, hr2, ok2, pc2, mem2, reg2, pres2⟩ :=
                        fastCompileExp_correct L decls K hadm fenv nextSlot fw aw (fastScratchReg sNext) (sNext + 1)
                          (curPc + 4 * baseS) e panSt st1 wv hrel1 hpc1 hok.2 he (by rw [hmem1, hdom1]; exact hcAll.1.2)
                          (pcExecRange_sub hrangeS (by omega) (by rw [hvN]; omega))
                      have hdom2 : st2.memDomain = st.memDomain := by rw [ok2.memDomain_eq, hrel.okBase.memDomain_eq]
                      have hmem2 : st2.mem = st.mem := mem2.trans hmem1
                      have hfp2 : st2.regs R_FP = st.regs R_FP :=
                        (pres2 R_FP (fastScratchReg_props hsNextLt).2.2.1.symm
                          (fun k _ hk2 => (fastScratchReg_props hk2).2.2.1.symm)).trans hfp1
                      have hrbSt2 : st2.regs rb = baseW := by
                        rcases hrbKind with h0 | hloc
                        · have hsn1 : sNext = 1 := by
                            dsimp only [sNext]; cases hrb : fastExpReg? fenv baseExp with
                            | none => rfl
                            | some r0 =>
                              obtain ⟨x0, s0, _, hlu0, hsreg0⟩ := fastExpReg?_eq_some hrb
                              have hp := (hrel.regsOk s0 (fastEnv_lookup_mem hlu0).1 r0 hsreg0).2.2.2.2.2
                              have : rb = r0 := by simp [rb, hrb]
                              rw [h0] at this; unfold fastScratchReg at this; rcases hp with h1 | h2 <;> omega
                          rw [pres2 rb (by rw [h0, hsn1]; decide) (fun k hk1 hk2 => by rw [h0, hsn1] at *; unfold fastScratchReg; omega), hrbVal1]
                        · have hsb := fastScratchReg_bounds hsNextLt
                          rw [pres2 rb (by rcases hloc with h1 | h2 <;> omega)
                            (fun k _ hk2 => by have hsbk := fastScratchReg_bounds hk2; rcases hloc with h1 | h2 <;> omega), hrbVal1]
                      have hrel2 : FastRel L decls K fenv nextSlot fw aw panSt st2 :=
                        ⟨ok2, by rw [hmem2, hdom2]; exact hrel.codeLoaded,
                          by rw [pres2 R_BASE (fastScratchReg_props hsNextLt).2.2.2.2.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.2.symm), hrel1.regBase],
                          by rw [pres2 R_GP (fastScratchReg_props hsNextLt).2.2.2.1.symm (fun k _ hk2 => (fastScratchReg_props hk2).2.2.2.1.symm), hrel1.regGp],
                          by rw [hfp2]; exact hrel.fpAligned, by rw [hfp2]; exact hrel.fpBounds,
                          by rw [hmem2]; exact hrel.ordMem, by rw [hmem2]; exact hrel.globs, hrel.declsOk,
                          hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                          fun s hs hn => by rw [hfp2]; exact hrel.stackSlotsOk s hs hn, hrel.stackSlotsDisj,
                          fun y sy hly => by
                            obtain ⟨wy, hvly, hvaly⟩ := hrel1.locals y sy hly
                            refine ⟨wy, hvly, ?_⟩
                            cases hry : sy.reg with
                            | none => rw [hry] at hvaly; rw [mem2, hfp2, ← hfp1]; exact hvaly
                            | some ry =>
                              rw [hry] at hvaly
                              have hp := (hrel.regsOk sy (fastEnv_lookup_mem hly).1 ry hry).2.2.2.2.2
                              have hsb := fastScratchReg_bounds hsNextLt
                              exact (pres2 ry (by rcases hp with h1 | h2 <;> omega)
                                (fun k _ hk2 => by have hsbk := fastScratchReg_bounds hk2; rcases hp with h1 | h2 <;> omega)).trans hvaly⟩
                      exact ⟨st2, hr2, hrel2, pc2, hmem2, hfp2, hrbSt2, reg2, (fastScratchReg_props hsNextLt).1⟩
                  obtain ⟨st2, hrun2, hrel2, hpc2, hmem2, hfp2, hrb2, hrv2, hrvOk⟩ := hstep2
                  have hdom2 : st2.memDomain = st.memDomain := by rw [hrel2.okBase.memDomain_eq, hrel.okBase.memDomain_eq]
                  have hrun3 := exec_store8 decls K st2 panSt.ffi (curPc + 4 * baseS + 4 * valS) rv rb imm
                    hrel2.okBase hpc2 (by rw [hmem2, hdom2]; simpa only [Nat.add_assoc] using hcAll.2)
                    (pcExecRange_sub hrangeS (by omega) (by omega)) hrvOk hrbOk (isImm12_byteOk imm hoff12)
                    (by rw [hrel2.okBase.memDomain_eq, hrb2, ← haEq]; exact ordinaryByte_in_programDomain _ hadm a hinOrd)
                  let mem3 := fun x => if x = a then BitVec.setWidth 8 wv else st.mem x
                  let st3 := updPc (BitVec.ofNat 64 (curPc + 4 * (baseS + valS + 1))) { st2 with mem := mem3 }
                  have hst3Eq : updPc (BitVec.ofNat 64 (curPc + 4 * baseS + 4 * valS + 4))
                      (updMem (st2.regs rb + imm) (BitVec.setWidth 8 (st2.regs rv)) st2) = st3 := by
                    simp only [st3, mem3, updMem, hmem2, hrb2, hrv2, ← haEq, show curPc + 4 * baseS + 4 * valS + 4 = curPc + 4 * (baseS + valS + 1) by omega]
                  rw [hst3Eq] at hrun3
                  have hpresNe : ∀ x : BitVec 64, x ≠ a → st3.mem x = st.mem x := fun x hx => by
                    simp [st3, mem3, updPc, hx]
                  have hleH := heapEnd_le_stackStart
                  have hfpLeR := hrel.fpBounds.2
                  have hfpGeS := hrel.fpBounds.1
                  have hrel3 : FastRel L decls K fenv nextSlot fw aw { panSt with memory := m' } st3 := by
                    refine ⟨⟨hrel2.okBase.memDomain_eq, hrel2.okBase.lr_eq, hrel2.okBase.be_eq, hrel2.okBase.align_eq, hrel2.okBase.not_failed⟩,
                      programCodeLoaded_preserved_by_ram_write hadm (by change ProgramCodeLoaded decls st.mem st2.memDomain; rw [hdom2]; exact hrel.codeLoaded)
                        (fun x hx => hpresNe x (by intro heq; subst heq; unfold inOrdinaryBytes at hinOrd; omega)),
                      hrel2.regBase, hrel2.regGp, hrel2.fpAligned, hrel2.fpBounds,
                      ?_, ?_, hrel.declsOk, hrel.namesNodup, hrel.regsOk, hrel.regsInj, hrel.regsAbove,
                      hrel2.stackSlotsOk, hrel.stackSlotsDisj, ?_⟩
                    · intro x hx
                      rw [hm'Eq]
                      by_cases hxA : x = panByteAlignHOL a
                      · subst hxA; dsimp only; rw [if_pos rfl]
                        have hwsCell : wordStoredAt st.mem (panByteAlignHOL a) cell := by
                          have := hrel.ordMem (panByteAlignHOL a) hdomOrd; rwa [hcell] at this
                        have hbEq : (BitVec.ofNat 8 wv.toNat).toNat = (UInt8.ofNat wv.toNat).toNat := by simp
                        rw [hbEq]; exact wordStoredAt_updMem_byte st.mem a cell wv hwsCell
                      · dsimp only; rw [if_neg hxA]
                        have h1 := hrel.ordMem x hx
                        cases hm : panSt.memory x with
                        | word wx =>
                          rw [hm] at h1; apply wordStoredAt_congr h1; intro b hb
                          apply hpresNe; intro heq
                          have hxDom := (ordinaryDomain_iff x).mp hx; unfold inOrdinaryBytes at hxDom
                          have hd := regions_disjoint
                          have hba : panByteAlignHOL a = x := by
                            rw [← heq]; apply BitVec.eq_of_toNat_eq
                            rw [panByteAlignHOL_64_toNat, BitVec.toNat_add, BitVec.toNat_ofNat,
                              Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : x.toNat + b < 2 ^ 64)]; omega
                          exact hxA hba.symm
                    · refine ⟨hrel.globs.1, hrel.globs.2.1, fun i g hg => ?_⟩
                      obtain ⟨wg, hglu, hws⟩ := hrel.globs.2.2 i g hg
                      refine ⟨wg, hglu, wordStoredAt_congr hws fun b hb => hpresNe _ fun heq => ?_⟩
                      have hi : i < globalsWords := Nat.lt_of_lt_of_le (List.getElem?_eq_some_iff.mp hg).1 hrel.globs.1
                      have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
                        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hi ⊢; omega
                      have hnat := congrArg BitVec.toNat heq
                      rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt] at hnat
                      unfold inOrdinaryBytes at hinOrd; omega
                    · intro y sy hly
                      obtain ⟨wy, hvly, hvaly⟩ := hrel2.locals y sy hly
                      refine ⟨wy, hvly, ?_⟩
                      cases hry : sy.reg with
                      | some ry => rw [hry] at hvaly; exact hvaly
                      | none =>
                        rw [hry] at hvaly
                        have hsirY := (hrel2.stackSlotsOk sy (fastEnv_lookup_mem hly).1 hry).1
                        have hslotY := slotWord_addr_props hadm hrel2.fpAligned hrel2.fpBounds hsirY 0 (by simp [shapeWords])
                        simp only [Nat.cast_zero, mul_zero, sub_zero] at hslotY
                        rw [hmem2] at hvaly
                        apply wordStoredAt_congr hvaly; intro b hb; apply hpresNe; intro heq
                        have h64Y : (st2.regs R_FP + BitVec.ofInt 64 sy.fpOffset).toNat + b < 2 ^ 64 := by
                          simp only [ramEnd, ramStart, ramSize] at hslotY; omega
                        have hnat := congrArg BitVec.toNat heq
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt h64Y] at hnat
                        unfold inOrdinaryBytes at hinOrd; omega
                  refine ⟨rfl, rfl, st3, AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3, hrel3, by rw [hbytesEq]; rfl, hfp2, ?_, ?_,
                    fun x hx => hpresNe x (by intro heq; subst heq; unfold inOrdinaryBytes at hinOrd; omega)⟩
                  · apply wordStoredAt_congr hwsFp; intro b hb; apply hpresNe; intro heq
                    have h64 : (st.regs R_FP).toNat + b < 2 ^ 64 := by simp only [ramEnd, ramStart, ramSize] at hfpLeR; omega
                    have hnat := congrArg BitVec.toNat heq
                    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt h64] at hnat
                    unfold inOrdinaryBytes at hinOrd; omega
                  · apply wordStoredAt_congr hwsRa; intro b hb; apply hpresNe; intro heq
                    have h64 : (st.regs R_FP).toNat + 8 + b < 2 ^ 64 := by simp only [ramEnd, ramStart, ramSize] at hfpLeR; omega
                    have hnat := congrArg BitVec.toNat heq
                    rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat,
                      show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                      Nat.mod_eq_of_lt (by omega : (st.regs R_FP).toNat + 8 < 2 ^ 64), Nat.mod_eq_of_lt h64] at hnat
                    unfold inOrdinaryBytes at hinOrd; omega
  | .return e =>
    cases e with
    | const w =>
      by_cases hw : w = 0#64
      · subst hw
        rw [evaluateHOLFiniteState_eq_evaluate_def] at heval; dsimp only at heval
        have hsz1 : sizeOfShapeWithContextHOL panSt.structs (shapeOfHOLExact (.val (.word (0#64 : BitVec 64)))) ≤ 32 := by
          simp [sizeOfShapeWithContextHOL, shapeOfHOLExact, shapeWords]
        simp only [evalHOLExact, hsz1, ↓reduceIte, Prod.mk.injEq] at heval
        obtain ⟨rfl, rfl⟩ := heval
        simp only [fastCompileStmt, fastStmtBytes, fastStmtSteps] at hcode hrange hcurLeEpi ⊢
        have hcAll := hcode _ _ hrel.codeLoaded
        rw [codeAt_append] at hcAll
        have hp8 : progBytesLen [.inst (.const R_RET0 0), .inst (.const R_EXN 0)] = 8 := by decide
        rw [hp8] at hcAll
        obtain ⟨hc1, hc2⟩ := codeAt_cons.mp hcAll.1
        have hb1 : instBytes (.inst (.const R_RET0 0)) = 4 := by decide
        rw [hb1] at hc2
        have hrun1 := exec_const decls K st panSt.ffi curPc R_RET0 0 hrel.okBase hpc
          (codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩) (by rw [hb1]; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega)) (by decide)
        let st1 := updPc (BitVec.ofNat 64 (curPc + 4)) (updReg R_RET0 0 st)
        have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
          ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩
        have hb2 : instBytes (.inst (.const R_EXN 0)) = 4 := by decide
        have hrun2 := exec_const decls K st1 panSt.ffi (curPc + 4) R_EXN 0 hok1 rfl hc2
          (by rw [hb2]; exact pcExecRange_sub hrange (by omega) (by omega)) (by decide)
        let st2 := updPc (BitVec.ofNat 64 (curPc + 8)) (updReg R_EXN 0 st1)
        have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
          ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩
        have hjOk : asmJumpOffsetOkExact riscvConfig (BitVec.ofNat 64 epiPc - BitVec.ofNat 64 (curPc + 8)) = true :=
          asmJumpOffsetOk_of_diff (by omega) hepi63 (by omega) hepi4 (Or.inl ⟨by omega, by omega⟩)
        have hjB : instBytes (.jump (BitVec.ofNat 64 epiPc - BitVec.ofNat 64 (curPc + 8))) = 4 := by
          have := emitJump_bytes_4 (curPc := curPc + 8) (targetPc := epiPc) (by omega) hepi63 (Or.inl ⟨by omega, by omega⟩)
          simpa [emitJump, progBytesLen, instBytes] using this
        have hjS : instSteps (.jump (BitVec.ofNat 64 epiPc - BitVec.ofNat 64 (curPc + 8))) = 1 := by
          rw [instBytes_eq_four_mul] at hjB; omega
        have hrun3 := exec_jump decls K st2 panSt.ffi (curPc + 8) epiPc hok2 rfl hcAll.2
          (by rw [hjB]; exact pcExecRange_sub hrange (by omega) (by omega)) hjOk
        rw [hjS] at hrun3
        let st3 := updPc (BitVec.ofNat 64 epiPc) st2
        have hs1 : instSteps (.inst (.const R_RET0 0)) = 1 := by decide
        have hs2 : instSteps (.inst (.const R_EXN 0)) = 1 := by decide
        rw [hs1, hb1] at hrun1
        rw [hs2, hb2] at hrun2
        have hst2Eq : updPc (BitVec.ofNat 64 (curPc + 4 + 4)) (updReg R_EXN 0 st1) = st2 := by
          simp only [st2, show curPc + 4 + 4 = curPc + 8 by omega]
        rw [hst2Eq] at hrun2
        refine ⟨rfl, rfl, by simp [isFlatShape, shapeOfHOLExact], by decide, st3, AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3,
          ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
          hrel.codeLoaded, rfl,
          by dsimp only [st3, st2, st1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide)],
          by dsimp only [st3, st2, st1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide)]; exact hrel.regBase,
          by dsimp only [st3, st2, st1, updPc, updReg]; rw [if_neg (by decide), if_neg (by decide)]; exact hrel.regGp,
          by dsimp only [st3, st2, st1, updPc, updReg]; rw [if_pos rfl],
          fun i hi => by
            have hi0 : i = 0 := by simp [flattenWords] at hi; omega
            subst hi0
            dsimp only [st3, st2, st1, updPc, updReg, flattenWords, List.getElem_cons_zero]
            rw [Nat.add_zero, if_neg (by decide), if_pos rfl]
            rfl,
          hrel.ordMem, hrel.globs, hrel.declsOk, hwsFp, hwsRa, callerStackPreserved_refl _ _ _⟩
      · exfalso
        unfold fastStmtOk at hok
        split at hok <;> try contradiction
        rename_i h; cases h; exact hw rfl
    | _ => simp [fastStmtOk] at hok
  | .skip | .store32 _ _ | .ite _ _ _ | .while _ _ | .break | .continue
  | .raise _ _ | .tick | .annot _ _ | .shMemLoad _ _ _ _ | .shMemStore _ _ _ | .extCall _ _ _ _ _
  | .primitive _ _ _ | .call _ _ _ | .decCall _ _ _ _ _ => simp [fastStmtOk] at hok

/-- Top-level soundness theorem for a `FastLeaf`-compiled callee body, matching `exec_call_body_step`. -/
theorem fastCompileBody_correct {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (params : List (MlS × ShapeHOL)) (body : ProgHOL 64)
    (fw bodyPc epiPc : Nat) (savedFp savedRa : BitVec 64)
    (panSt panSt' : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (res : Option (PanSemResultExact 64))
    (hfl : canFastLeaf params body = true)
    (hnd : (params.map Prod.fst).Nodup)
    (hrel : StateRel L decls K (initParamEnv params) fw (paramsWords params) 0 panSt st)
    (habove : EnvSlotsAbove 0 (initParamEnv params))
    (hfw256 : fw ≤ 256)
    (hcfw : countFrameWords 0 body ≤ fw)
    (hpc : st.pc = BitVec.ofNat 64 bodyPc)
    (hcode : CodeLoadedAt decls bodyPc (fastCompileBody params bodyPc epiPc body))
    (hrange : PcExecRange bodyPc (fastBodyBytes params body))
    (hcur4 : bodyPc % 4 = 0) (hepi4 : epiPc % 4 = 0) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : bodyPc + fastBodyBytes params body ≤ epiPc)
    (hfnSize : epiPc - bodyPc ≤ 1000000)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (heval : evaluateHOLFiniteState panSt body = (res, panSt'))
    (hresGood : res = none ∨ res = some .break ∨ res = some .continue ∨
      res = some .error ∨ res = some .timeOut → False) :
    panSt'.clock ≤ panSt.clock ∧
    panSt'.ffi.oracle = panSt.ffi.oracle ∧
    StmtPost L decls K (initParamEnv params) 0 fw (paramsWords params) bodyPc epiPc none body
      savedFp savedRa panSt st (fastBodySteps params body) res panSt' := by
  simp only [canFastLeaf, Bool.and_eq_true] at hfl
  have hfrel := fastRel_of_stateRel hrel habove hfl.1.2 hnd
  have hnoErr : res ≠ some .error := fun h => hresGood (Or.inr (Or.inr (Or.inr (Or.inl h))))
  have hnoTo : res ≠ some .timeOut := fun h => hresGood (Or.inr (Or.inr (Or.inr (Or.inr h))))
  have hpost := fastCompileStmt_correct L decls K hadm (initFastEnv params) 0 fw (paramsWords params)
    bodyPc epiPc savedFp savedRa body panSt panSt' st res hfrel hfw256 hcfw hpc hcode hrange
    hcur4 hepi4 hepi63 hcurLeEpi hfnSize hfl.2 hwsFp hwsRa heval hnoErr hnoTo
  obtain ⟨hclk, hffi, hres⟩ := hpost
  refine ⟨by omega, congrArg HolFfiState.oracle hffi, ?_⟩
  cases res with
  | none => exact False.elim (hresGood (Or.inl rfl))
  | some r =>
    cases r with
    | returned v => exact hres
    | «break» | «continue» | error | timeOut | exception _ _ | finalFfi _ => exact False.elim hres

end InitECandidate.Solver.PanDirect
