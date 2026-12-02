import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Walk.FirstDiff
import InitECandidate.Solver.Spec.Mpt.Leaves.BelowDel
import InitECandidate.Solver.Addr35.CostX
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost

/-!
# The trie delete callees: `common_prefix_length` and `_collapse_branch`

* `cpl_cost`: `common_prefix_length`'s byte loop `while i <+ n { if ld8(a + i) != ld8(b + i) { return i } i = i + 1 }`
  reads the mapped byte `a + i` in every completed iteration and steps `i` by one, so it makes at most `L + 9`
  iterations (`cost_while_addr`); the table priced it at `2^64`.
* `collapse_cost`: `_collapse_branch`'s child scan `while i < 16` (signed, from `i = 0`, step one) makes at most 16
  iterations (`less_const_cost`); the tail is priced over `hd23I`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.Spec.Mpt InitECandidate.Solver.Spec.Mpt.Leaves

variable {σ : Type}

theorem cplLoop_cost : Cost σ guestCtx (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) cplLoopBody)
    ((InitECandidate.Solver.CopyS.Lw + 1) * (0 + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hSize⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by omega
  have hb : Cost σ guestCtx cplLoopBody 0 :=
    (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)).mono (by simp)
  have hst : Steps σ (nm "i") (· + BitVec.ofNat 64 1) cplLoopBody :=
    InitECandidate.Solver.CopyS.stepsKB_sound _ _ _ (by decide)
  refine Cost.mono (cost_while_addr (addrOf (lv (nm "a")) (nm "i")) lo (L + alignSlack 64) 1
    (by rw [alignSlack_64] at hLs ⊢; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hg := seq_completes (noContB_sound _ (by rfl)) hc
    have hEval : ∃ v, ev t (.cmp .notEqual (.loadByte (.op .add [lv (nm "a"), lv (nm "i")]))
        (.loadByte (.op .add [lv (nm "b"), lv (nm "i")]))) = some v := by
      rw [evaluateHOLFiniteState_eq_evaluate_def] at hg
      dsimp only at hg
      split at hg
      · exact ⟨_, by assumption⟩
      · contradiction
    obtain ⟨_, hv⟩ := hEval
    obtain ⟨_, _, hx, _, _⟩ := ev_cmp_inv hv
    obtain ⟨w, hw, hhit⟩ := ev_loadByte_hit hx
    have haddr := eval_addr _ (by decide : isBase (nm "i") (lv (nm "a") : ExpHOL 64) = true) hw
    refine ⟨w, haddr, hit_offset hdom hLs (ht.2.1 ▸ hhit), BitVec.ofNat 64 1, by decide, by decide, ?_⟩
    have hv' := haddr
    unfold addrOf at hv'
    cases hidx : wordLocal t (nm "i") with
    | none => rw [hidx] at hv'; split at hv' <;> simp_all
    | some v =>
      have hlocal := wordLocal_some hidx
      exact addrOf_step haddr hlocal (hst t v hlocal hc) (baseKept (by decide) hc)
  · unfold InitECandidate.Solver.CopyS.Lw
    rw [alignSlack_64] at hLs ⊢
    omega

abbrev cplP2 : Nat := 1 + 0 + ((InitECandidate.Solver.CopyS.Lw + 1) * (0 + 1) + 0)

theorem cplP2_eq : cplP2 = 34359738378 := by decide

theorem cpl_cost : CalleeCost σ guestCtx (nm "common_prefix_length") cplP2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_common_prefix_length] at h
  have : actual = cplBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  unfold cplBody
  exact cost_decCall (calleeCost_of_tbl HChunk.hd22_sound.1 (by decide_cbv))
    (cost_dec (cost_seq cplLoop_cost (cost_return _)))

def cE (p : ProgHOL 64) : Option Nat :=
  costAX (fun g => HChunk.hd23I.1.lookup g) (fun g => HChunk.hd23I.2.1.contains g)
    (fun g => HChunk.hd23I.2.1.contains g || HChunk.hd23I.2.2.contains g) p

theorem slt_iffC {J : BitVec 64} {c : Nat} (hc : c < 2 ^ 63) (hJ : J.toNat ≤ c) :
    Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less J (BitVec.ofNat 64 c) = decide (J.toNat < c) := by
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess]
  have h1 : J.toNat < 2 ^ (64 - 1) := by omega
  have h2 : (BitVec.ofNat 64 c).toNat < 2 ^ (64 - 1) := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega
  rw [if_pos h1, if_pos h2]
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]

def CI (i : MlS) (c : Nat) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ J : BitVec 64, t.locals.lookup i = some (.val (.word J)) ∧ J.toNat ≤ c

def cμ (i : MlS) (c : Nat) (t : PanSemStateFiniteExact 64 σ) : Nat :=
  match t.locals.lookup i with
  | some (.val (.word J)) => c - J.toNat
  | _ => 0

theorem ci_cond {t : PanSemStateFiniteExact 64 σ} {i : MlS} {c : Nat} (hc : c < 2 ^ 63) {J : BitVec 64}
    (hj : t.locals.lookup i = some (.val (.word J))) (hJ : J.toNat ≤ c)
    (h : CondTrue t (.cmp .less (lv i) (cw c))) : J.toNat < c := by
  obtain ⟨w, hw, hw0⟩ := h
  obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
  rw [ev_lv, hj] at hx1; cases hx1
  rw [ev_cw] at hy1; cases hy1
  rw [slt_iffC hc hJ] at hxy
  simpa using hxy

/-- A signed `while i < c` from `i ≤ c` whose body steps `i` by one: at most `c` iterations. -/
theorem less_const_cost {i : MlS} {c : Nat} (hc : c < 2 ^ 63) {body : ProgHOL 64}
    (hb : Cost σ guestCtx body 0) (hst : Steps σ i (· + BitVec.ofNat 64 1) body) :
    Inv.CostP σ guestCtx (CI i c) (.while (.cmp .less (lv i) (cw c)) body) (c * (0 + 1)) := by
  refine AcceptedExactWhileCost.costP_while_exact (cμ i c) c (fun s h => h) (fun s => rfl)
    (Inv.costP_of_cost hb) ?_ ?_ ?_ ?_
  · intro s _ ⟨⟨J, hj, hJ⟩, hcd⟩ _ hexit
    have hlt := ci_cond hc hj hJ hcd
    have hs := hst s J hj (by rcases hexit with h | h <;> simp [h])
    refine ⟨J + BitVec.ofNat 64 1, hs, ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  · intro s _ ⟨J, hj, hJ⟩ _
    simp only [cμ, hj]; omega
  · intro s _ ⟨J, hj, hJ⟩ hcd
    have hlt := ci_cond hc hj hJ hcd
    simp only [cμ, hj]; omega
  · intro k s _ ⟨⟨J, hj, hJ⟩, hcd, hk⟩ _ hexit
    have hlt := ci_cond hc hj hJ hcd
    have hs := hst s J hj (by rcases hexit with h | h <;> simp [h])
    simp only [cμ, hj] at hk
    simp only [cμ, hs]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]
    omega

theorem cbLoop_cost : Inv.CostP σ guestCtx (CI (nm "i") 16)
    (.while (.cmp .less (lv (nm "i")) (cw 16)) cbLoopBody) (16 * (0 + 1)) :=
  less_const_cost (by decide)
    ((cost_seq (cost_ite (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)) cost_skip) (cost_assign _ _ _)).mono (by simp))
    (InitECandidate.Solver.CopyS.stepsKB_sound _ _ _ (by decide))

theorem cbTail_cost : Cost σ guestCtx (.dec (nm "vl") .one (.load .one (.op .add [lv (nm "node"), cw 168])) cbTail)
    19327352885 :=
  InitECandidate.Solver.AddrX.cost_of_costAX HChunk.hd23I_sound (by decide_cbv)

abbrev collapseP : Nat := 16 * (0 + 1) + 19327352885

theorem collapseP_eq : collapseP = 19327352901 := by decide

theorem collapse_cost : CalleeCost σ guestCtx (nm "_collapse_branch") collapseP := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_collapse_branch] at h
  have : actual = cbBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  unfold cbBody
  refine Inv.cost_of_costP_true (Inv.costP_dec fun s _ _ v hv _ => ?_)
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  rw [ev_cw] at hv2; cases hv2
  refine Inv.costP_seq (R := fun _ => True) (cbLoop_cost.pre ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost cbTail_cost)
  rintro u _ rfl
  exact ⟨BitVec.ofNat 64 0, by simp [setVarHOLFinite, FUPDATE], by decide⟩

#print axioms collapse_cost
#print axioms cpl_cost

end InitECandidate.Solver.Walk
