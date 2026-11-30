import InitECandidate.Solver.Divm.Chunks
import InitECandidate.Solver.Divm.HitDec
import InitECandidate.Solver.Tight.Prim

/-!
# `divmnu`'s normalisation and copy-out loops bounded by the memory domain

Each loop body of `dmc2`, `dmc6` (countdown, `st vn + 8 i, …; i = i - 1`) and of the two loops of `dmc9`
(`st q + 8 j, 0; j = j + 1`, `st r + 8 i, …; i = i + 1`) starts with a store at `base + 8 · index`, so a completed
iteration hit that mapped address (`Bnm.stBody_hits`): `2^35 + 9` iterations (`cost_while_hit_dec`,
`Bnm.cost_while_hit`) instead of `2^64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

theorem val_or (t : PanSemStateFiniteExact 64 σ) (a b : ExpHOL 64) (x : ValueHOL 64)
    (h : ev t (.op .or [a, b]) = some x) : ∃ w, x = .val w := by
  obtain ⟨x1, y1, -, -, he⟩ := InitECandidate.Solver.Spec.Inv.ev_op2_inv h
  rw [he] at h
  cases hw : wordOpHOL .or [x1, y1] with
  | none => rw [hw] at h; cases h
  | some w => rw [hw] at h; cases h; exact ⟨_, rfl⟩

def wb : ProgHOL 64 → ProgHOL 64 | .while _ b => b | p => p

theorem dmc2_cost : Cost σ guestCtx dmc2 ((2 ^ 35 + 9) * (0 + 1)) :=
  cost_while_hit_dec (base := nm "vn") (i := nm "i") (k := 8) (by decide) (by decide)
    (InitECandidate.Solver.Tight.cost_guest_costAP (p := wb dmc2) (by decide_cbv))
    (Bnm.stBody_hits (σ := σ) (fun t x h => Bnm.val_and t _ _ x h)) (by decide_cbv) (by decide_cbv)

theorem dmc6_cost : Cost σ guestCtx dmc6 ((2 ^ 35 + 9) * (0 + 1)) :=
  cost_while_hit_dec (base := nm "un") (i := nm "i") (k := 8) (by decide) (by decide)
    (InitECandidate.Solver.Tight.cost_guest_costAP (p := wb dmc6) (by decide_cbv))
    (Bnm.stBody_hits (σ := σ) (fun t x h => Bnm.val_and t _ _ x h)) (by decide_cbv) (by decide_cbv)

abbrev dmc9B : Nat := 0 + ((2 ^ 35 + 9) * (0 + 1) + (0 + ((2 ^ 35 + 9) * (0 + 1) + 0)))

theorem dmc9_cost : Cost σ guestCtx dmc9 dmc9B := by
  unfold dmc9
  refine cost_seq (cost_assign _ _ _) (cost_seq ?_ (cost_seq (cost_assign _ _ _) (cost_seq ?_ (cost_return _))))
  · exact Bnm.cost_while_hit (base := nm "q") (i := nm "j") (k := 8) (by decide) (by decide)
      (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv))
      (Bnm.stBody_hits (σ := σ) (fun t x h => Bnm.val_cw t 0 x h)) (by decide_cbv) (by decide_cbv)
  · exact Bnm.cost_while_hit (base := nm "r") (i := nm "i") (k := 8) (by decide) (by decide)
      (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv))
      (Bnm.stBody_hits (σ := σ) (fun t x h => val_or t _ _ x h)) (by decide_cbv) (by decide_cbv)

#print axioms dmc9_cost

end InitECandidate.Solver.Divm
