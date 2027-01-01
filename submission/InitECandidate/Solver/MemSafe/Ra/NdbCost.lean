import InitECandidate.Solver.MemSafe.Ini.Code
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Walk.HtabSet3
import InitECandidate.Solver.Divm.IncLoop
import InitECandidate.Solver.MemSafe.IvvhCost.Loop
import InitECandidate.Solver.Spec.Mpt.Fill.Cost

/-!
# Node database cost at the slice count supplied by the caller

Both callers pass a slice array in the 240 MiB heap. A slice occupies
16 bytes. Capture its count in the local n, which the capacity loop,
table allocation and insertion loop all preserve.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Ini
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev ndbBodyB : Nat :=
  (1 + InitECandidate.Solver.Tight.KeccakFast.bKeccakFast + 0) +
  ((1 + InitECandidate.Solver.Walk.hsP3 + 0) + 0)

def NdbCount (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ a n : BitVec 64, vs = [.val (.word a), .val (.word n)] ∧ n.toNat ≤ IvvhCost.ntxMax

abbrev ndbPrice : Nat := 65 + (1 + 12 + ((IvvhCost.ntxMax + 1) * (ndbBodyB + 1) + 0))

theorem ndb_cost : Inv.CalleeCostP σ guestCtx (nm "nodedb_build") NdbCount ndbPrice := by
  intro vs actual callee rs lookup
  rw [guestCtx_code] at lookup
  obtain ⟨rfl, -, _, bind⟩ := lookupCode_gen code_ndb lookup
  have hb : Cost σ guestCtx ndbLoopBody ndbBodyB := by
    unfold ndbLoopBody ndbBodyB
    exact cost_seq
      (cost_call (Bh := 0) InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast (by intro _ _ _ _ h; cases h))
      (cost_seq
        (cost_call (Bh := 0) InitECandidate.Solver.Walk.hs_cost3 (by intro _ _ _ _ h; cases h))
        (cost_assign _ _ _))
  have hcap : Cost σ guestCtx ndbCapLoop 65 := InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)
  have hnew : CalleeCost σ guestCtx (nm "htab_new") 12 :=
    calleeCost_of_tbl (InitECandidate.Solver.SourceCost.Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  rintro s hs ⟨hloc, a, n, rfl, hle⟩
  let I := fun t : State σ => t.locals.lookup (nm "n") = some (.val (.word n))
  have h0 : I s := by
    unfold I
    rw [hloc]
    exact (bind 1 (by decide) (by simp)).1
  have loop : Inv.CostP σ guestCtx (fun t => I t ∧ ∃ i : BitVec 64,
      t.locals.lookup (nm "i") = some (.val (.word i)) ∧ i.toNat ≤ IvvhCost.ntxMax)
      ndbLoop ((IvvhCost.ntxMax + 1) * (ndbBodyB + 1)) := by
    refine Divm.costP_while_inc_lowerV (I := I) (C := IvvhCost.ntxMax) (by decide)
      (fun _ h => h) (Inv.costP_of_cost hb) ?_ (noContB_sound _ (by decide_cbv))
      (stepsB_sound _ true _ (by decide_cbv)) ?_
    · intro t _ ht _ hr
      exact (keepsB_sound (nm "n") ndbLoopBody (by decide_cbv) t (Or.inl hr)).trans ht.1
    · intro t ht z hz
      unfold I at ht
      rw [ht] at hz
      cases hz
      exact hle
  suffices b : Inv.CostP σ guestCtx I ndbBody ndbPrice from b s hs h0
  unfold ndbBody ndbK2 ndbK3 ndbPrice
  refine Inv.costP_dec fun t _ ht v _ _ => ?_
  refine Inv.costP_seq (R := I) (Inv.costP_of_cost hcap) ?_ ?_
  · intro u _ hu _ hr
    subst u
    unfold I
    rw [keepsB_sound (nm "n") ndbCapLoop (by decide_cbv) _ (Or.inl hr), lk_set_ne _ _ (by decide)]
    exact ht
  refine Mpt.costP_decCall hnew (funSpec_true _) ?_
  intro u _ hu _ _ _ _ _ _ _
  refine Inv.costP_dec fun t' _ ht' i hi _ => ?_
  subst t'
  rw [ev_cw] at hi
  cases hi
  refine Inv.costP_seq (R := fun _ => True) (loop.pre ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  intro z _ hz
  subst z
  exact ⟨by unfold I; rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu,
    _, lk_set_self _ _ _, by decide⟩

end InitECandidate.Solver.MemSafe.Ini

#print axioms InitECandidate.Solver.MemSafe.Ini.ndb_cost
