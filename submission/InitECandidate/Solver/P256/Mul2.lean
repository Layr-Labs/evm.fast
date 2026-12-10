import InitECandidate.Solver.Improvements.AcceptedBitLengthReturn
import InitECandidate.Solver.Improvements.BoundedCountdown
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Spec.Mpt.Fill.Cost
import InitECandidate.Solver.MemSafe.Bn.Code
import InitECandidate.Solver.P256.FpMulFast
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay

/-!
# `p256_ec_mul2`: the double-and-add loop runs at most 256 times

`i = max(u256_bit_length(k1), u256_bit_length(k2))`; both bit lengths are at most `256`
(`AcceptedBitLengthReturn.funSpec_u256_bit_length_le`) and `max` returns one of its arguments, so the countdown
`while 0 <+ i { i = i - 1; … }` runs at most `256` times (`BoundedCountdown.loop_cost`) instead of `2^64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.P256
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def v (s : String) : ExpHOL 64 := lv (nm s)

def maxBody : ProgHOL 64 :=
  .seq (.ite (.cmp .lower (v "b") (v "a")) (.return (v "a")) .skip) (.return (v "b"))

theorem code_max : guestCode (nm "max") = some ([(nm "a", .one), (nm "b", .one)], maxBody, .one) := by
  have hm : Guest.Software.guestFn_max ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 32) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

def m2Iter : ProgHOL 64 :=
  .seq (.assign .local (nm "i") (.op .sub [v "i", cw 1]))
    (.seq (.call (some (none, none)) (nm "p256_ec_double") [v "out"])
      (.decCall (nm "bit1") .one (nm "u256_bit") [v "k1", v "i"]
        (.seq (.ite (.cmp .equal (v "bit1") (cw 1))
            (.call (some (none, none)) (nm "p256_ec_add_affine") [v "out", v "ax", v "ay"]) .skip)
          (.decCall (nm "bit2") .one (nm "u256_bit") [v "k2", v "i"]
            (.ite (.cmp .equal (v "bit2") (cw 1))
              (.call (some (none, none)) (nm "p256_ec_add_affine") [v "out", v "bx", v "by"]) .skip)))))

def m2Loop : ProgHOL 64 := .while (.cmp .lower (cw 0) (v "i")) m2Iter

def m2Body : ProgHOL 64 :=
  .seq (.call (some (none, none)) (nm "p256_set_infinity") [v "out"])
    (.decCall (nm "len1") .one (nm "u256_bit_length") [v "k1"]
      (.decCall (nm "len2") .one (nm "u256_bit_length") [v "k2"]
        (.decCall (nm "i") .one (nm "max") [v "len1", v "len2"] (.seq m2Loop (.return (cw 0))))))

def u4 : ShapeHOL := .comb [.one, .one, .one, .one]

theorem code_m2 : guestCode (nm "p256_ec_mul2") =
    some ([(nm "out", .one), (nm "k1", u4), (nm "ax", u4), (nm "ay", u4), (nm "k2", u4), (nm "bx", u4),
      (nm "by", u4)], m2Body, .one) := by
  have hm : Guest.Software.guestFn_p256_ec_mul2 ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 641) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

variable {σ : Type}

/-- `max` returns one of its two word arguments. -/
theorem max_spec : FunSpec σ guestCtx (nm "max") (fun vs _ r _ => ∀ w, r = .returned w →
    ∀ A B : BitVec 64, vs = [.val (.word A), .val (.word B)] → w = .val (.word A) ∨ w = .val (.word B)) := by
  intro vs body callee rs hl s0 hs hloc r hr w hw A B hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, B0, rfl, -, -, ha, hb⟩ := lookupCode_two code_max (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have ha' : s0.locals.lookup (nm "a") = some (.val (.word A)) := by rw [hloc]; exact ha
  have hb' : s0.locals.lookup (nm "b") = some (.val (.word B)) := by rw [hloc]; exact hb
  have H : Hoare σ guestCtx (fun t => t.locals.lookup (nm "a") = some (.val (.word A)) ∧
      t.locals.lookup (nm "b") = some (.val (.word B))) maxBody
      (fun r _ => ∀ w, r = some (.returned w) → w = .val (.word A) ∨ w = .val (.word B)) := by
    unfold maxBody
    refine hoare_seq (R := fun r t => (r = none → t.locals.lookup (nm "b") = some (.val (.word B))) ∧
        (∀ w, r = some (.returned w) → w = .val (.word A) ∨ w = .val (.word B))) ?_
      (fun _ _ _ _ _ h => h.2) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_return fun t _ ⟨⟨h1, _⟩, _⟩ u hu => ?_
        unfold v at hu; rw [ev_lv, h1] at hu
        refine ⟨fun h => (by cases h), fun w hw => ?_⟩
        cases hw; exact Or.inl (Option.some.inj hu).symm
      · refine hoare_skip fun t _ ⟨⟨_, h2⟩, _⟩ => ⟨fun _ => h2, fun w hw => ?_⟩
        cases hw
    · refine hoare_return fun t _ ⟨h2, _⟩ u hu => ?_
      have h2 := h2 rfl
      unfold v at hu; rw [ev_lv, h2] at hu
      intro w hw; cases hw; exact Or.inr (Option.some.inj hu).symm
  have := H s0 hs ⟨ha', hb'⟩ (by rw [hr, hw]; trivial)
  rw [hr, hw] at this
  exact this w rfl

open AcceptedCostOverrideRules in
private def fpState : TblState :=
  ThirdNamedCostReplay.replayNamed ["p256_fp_inv", "p256_ec_double", "p256_ec_add_affine"]
    (overrideCost (overrideCost InitECandidate.Solver.Tight.state (nm "p256_fp_mul") fpMulPrice)
      (nm "p256_fp_sqr") fpMulPrice)

open AcceptedCostOverrideRules in
private theorem fpState_sound : StateSound σ guestCtx fpState :=
  ThirdNamedCostReplay.replayNamed_sound ["p256_fp_inv", "p256_ec_double", "p256_ec_add_affine"]
    (overrideCost_sound (overrideCost_sound InitECandidate.Solver.Tight.state_sound fp_mul_cost) fp_sqr_cost)

private theorem cDbl : CalleeCost σ guestCtx (nm "p256_ec_double") 171798691981 :=
  calleeCost_of_tbl (fpState_sound (σ := σ)).1 (by decide_cbv)
private theorem cAddAff : CalleeCost σ guestCtx (nm "p256_ec_add_affine") 408021893389 :=
  calleeCost_of_tbl (fpState_sound (σ := σ)).1 (by decide_cbv)
private theorem cBit : CalleeCost σ guestCtx (nm "u256_bit") 1 :=
  InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv)

theorem iter_cost : Cost σ guestCtx m2Iter 987842478766 := by
  unfold m2Iter
  refine Cost.mono (cost_seq (cost_assign _ _ _)
    (cost_seq (cost_call (Bh := 0) cDbl (by intro _ _ _ _ h; cases h))
      (cost_decCall cBit
        (cost_seq (cost_ite (cost_call (Bh := 0) cAddAff (by intro _ _ _ _ h; cases h)) cost_skip)
          (cost_decCall cBit
            (cost_ite (cost_call (Bh := 0) cAddAff (by intro _ _ _ _ h; cases h)) cost_skip))))))
    (by decide)

theorem hBL : CalleeCost σ guestCtx (nm "u256_bit_length") 4 :=
  InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv)
theorem hMx : CalleeCost σ guestCtx (nm "max") 0 :=
  InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv)
theorem hSI : Cost σ guestCtx (.call (some (none, none)) (nm "p256_set_infinity") [v "out"]) 1 :=
  InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)

abbrev m2Price : Nat := 1 + (1 + 4 + (1 + 4 + (1 + 0 + (256 * (987842478766 + 1) + 0))))

theorem m2_body_cost : Cost σ guestCtx m2Body m2Price := by
  apply Inv.cost_of_costP_true
  unfold m2Body
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost hSI) (fun _ _ _ _ _ => trivial) ?_
  refine Spec.Mpt.costP_decCall hBL (AcceptedBitLengthReturn.funSpec_u256_bit_length_le guestCtx_code)
    fun s1 _ _ _ _ c1 v1 st1 hR1 _ => ?_
  obtain ⟨N1, rfl, hN1⟩ := hR1 v1 rfl
  refine Spec.Mpt.costP_decCall hBL (AcceptedBitLengthReturn.funSpec_u256_bit_length_le guestCtx_code)
    fun s2 _ hs2 _ _ c2 v2 st2 hR2 _ => ?_
  obtain ⟨N2, rfl, hN2⟩ := hR2 v2 rfl
  subst hs2
  refine Spec.Mpt.costP_decCall hMx max_spec fun s3 _ hs3 vs3 hvs3 c3 v3 st3 hR3 _ => ?_
  subst hs3
  have l1 : (setVarHOLFinite (nm "len2") (.val (.word N2)) { st2 with locals :=
      (setVarHOLFinite (nm "len1") (.val (.word N1)) { st1 with locals := s1.locals }).locals }).locals.lookup
      (nm "len1") = some (.val (.word N1)) := by
    simp (config := { decide := true }) only [setVarHOLFinite, lookup_update_ne, lookup_update_self, ne_eq]
  have l2 : (setVarHOLFinite (nm "len2") (.val (.word N2)) { st2 with locals :=
      (setVarHOLFinite (nm "len1") (.val (.word N1)) { st1 with locals := s1.locals }).locals }).locals.lookup
      (nm "len2") = some (.val (.word N2)) := lk_set_self _ _ _
  unfold v at hvs3
  rw [evs_cons (ev_lw l1) (evs_cons (ev_lw l2) evs_nil)] at hvs3
  cases hvs3
  have hv3 := hR3 v3 rfl N1 N2 rfl
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.CostP.pre (BoundedCountdown.loop_cost (cap := 256) (nonzero_lower_zero _)
      (stepsB_sound _ false m2Iter (by decide_cbv)) iter_cost) (fun t _ ht => ?_))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  subst ht
  rcases hv3 with rfl | rfl <;> simp only [wordOf, lk_set_self] <;> omega

theorem m2_cost : CalleeCost σ guestCtx (nm "p256_ec_mul2") m2Price := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_m2] at hc
  have : actual = m2Body := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  exact m2_body_cost

#print axioms m2_cost

end InitECandidate.Solver.P256
