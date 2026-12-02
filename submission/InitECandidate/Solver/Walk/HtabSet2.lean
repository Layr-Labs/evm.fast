import InitECandidate.Solver.Walk.HtabSet
import InitECandidate.Solver.Walk.WalkS2

/-!
# `htab_find_leaf` and `htab_set` with the residue-class walk bound

The same proofs as `Walk/FindLeaf` and `Walk/HtabSet`, with `cost_while_walkS2` (`walkK2 + 1 = 2^35 + 33`
iterations instead of `walkK + 1 ≈ 2^40`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

theorem loop_cost2 : Cost σ guestCtx (.while flCond flLoopB) ((walkK2 + 1) * (0 + 1)) := by
  have hok : loopOkWalk flCond flLoopB = true := by decide_cbv
  unfold loopOkWalk at hok
  split at hok
  · rename_i n hn
    have hnn : n = nm "n" := by
      have : walkVar flCond = some (nm "n") := rfl
      rw [this] at hn; exact (Option.some.inj hn).symm
    subst hnn
    simp only [Bool.and_eq_true] at hok
    obtain ⟨⟨⟨⟨hokn, hcr⟩, hni⟩, has⟩, hnc⟩ := hok
    exact cost_while_walkS2 (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv))
      (niB_sound _ _ hni) (assignsB_sound _ _ has) (noContB_sound _ hnc) hokn hcr (walkVar_word hn)
      (nm "nodes") (by decide) 24 fl_hit
  · cases hok

def flP2 : Nat := 34359738401

theorem fl_cost2 : CalleeCost σ guestCtx (nm "htab_find_leaf") flP2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_fl] at h
  have : actual = flBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this, eFl]
  have e : flP2 = (walkK2 + 1) * (0 + 1) + 0 := by unfold flP2 walkK2; decide
  rw [e]
  exact cost_dec (cost_dec (cost_dec (cost_seq loop_cost2 (cost_return _))))

theorem loop2_cost2 : Cost σ guestCtx LP2 ((walkK2 + 1) * (0 + 1)) := by
  rw [eLP2]
  have hok : loopOkWalk flCond LB2 = true := by decide_cbv
  unfold loopOkWalk at hok
  split at hok
  · rename_i n hn
    have hnn : n = nm "n" := by
      have : walkVar flCond = some (nm "n") := rfl
      rw [this] at hn; exact (Option.some.inj hn).symm
    subst hnn
    simp only [Bool.and_eq_true] at hok
    obtain ⟨⟨⟨⟨hokn, hcr⟩, hni⟩, has⟩, hnc⟩ := hok
    exact cost_while_walkS2 (InitECandidate.Solver.Tight.cost_guest_costAT (B := 0) (by decide_cbv))
      (niB_sound _ _ hni) (assignsB_sound _ _ has) (noContB_sound _ hnc) hokn hcr (walkVar_word hn)
      (nm "nodes") (by decide) 24 hs_hit
  · cases hok

def hsP2 : Nat := 1 + flP2 + (549755814048 + (1 + 137438953508 + (0 + (1 + 343597383770 +
  ((walkK2 + 1) * (0 + 1) + 962072674587)))))

theorem hs_body2 : Cost σ guestCtx hsBody hsP2 := by
  have hK3 : Cost σ guestCtx HK3 ((walkK2 + 1) * (0 + 1) + 962072674587) :=
    cost_seq loop2_cost2 (InitECandidate.Solver.Tight.cost_guest_costAT (p := REST) (by decide_cbv))
  have hmeq : CalleeCost σ guestCtx (nm "memeq") 137438953508 := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
  have hfd : CalleeCost σ guestCtx (nm "htab_first_diff") 343597383770 := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
  unfold hsBody hsP2
  refine cost_dec (cost_dec (cost_decCall fl_cost2 (cost_dec (cost_seq
    (InitECandidate.Solver.Tight.cost_guest_costAT (p := ITE1) (by decide_cbv))
    (cost_decCall hmeq (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAT (p := ITE2) (by decide_cbv))
      (cost_decCall hfd (cost_dec (cost_dec (cost_dec hK3))))))))))

theorem hs_cost2 : CalleeCost σ guestCtx (nm "htab_set") hsP2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_hs] at h
  have : actual = hsBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact hs_body2

theorem hsP2_eq : hsP2 = 2061584302718 := by unfold hsP2 flP2 walkK2; decide

end InitECandidate.Solver.Walk

#print axioms InitECandidate.Solver.Walk.hs_cost2
#print axioms InitECandidate.Solver.Walk.fl_cost2
