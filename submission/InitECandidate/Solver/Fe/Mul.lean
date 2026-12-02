import InitECandidate.Solver.Fe.Ops
import InitECandidate.Solver.Fe.Nf

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def mA : ProgHOL 64 := match b_fe_mul with | .seq (.ite _ a _) _ => a | p => p
def mB : ProgHOL 64 := match b_fe_mul with | .seq _ (.seq (.ite _ b _) _) => b | p => p
def mC : ProgHOL 64 := match b_fe_mul with | .seq _ (.seq _ c) => c | p => p
def cEq (k : Nat) : ExpHOL 64 := .cmp .equal (.var .local fldN) (cw k)

theorem e_mul : b_fe_mul = .seq (.ite (cEq 1) mA .skip) (.seq (.ite (cEq 2) mB .skip) mC) := rfl

/-- After `if c { …; return } else skip` completes normally, `c` was false. -/
theorem ite_ret_false {c : ExpHOL 64} {a : ProgHOL 64} (ha : nf a = true) {s : PanSemStateFiniteExact 64 σ}
    (hn : (evaluateHOLFiniteState s (.ite c a .skip)).1 = none) :
    ev s c = some (.val (.word 0)) ∧ (evaluateHOLFiniteState s (.ite c a .skip)).2 = s := by
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)]
  dsimp only
  split
  · rename_i w hw
    split
    · rename_i h0
      subst h0
      intro _
      rw [evaluateHOLFiniteState_skip]
      exact ⟨hw, rfl⟩
    · intro hn; exact absurd hn (nf_sound a ha s)
  · intro hn; simp at hn

theorem fld_ne {s : PanSemStateFiniteExact 64 σ} {F : BitVec 64} {k : Nat}
    (hF : s.locals.lookup fldN = some (.val (.word F))) (h : ev s (cEq k) = some (.val (.word 0))) :
    F ≠ BitVec.ofNat 64 k := by
  intro hk
  subst hk
  rw [cEq, ev_cmp (show ev s (ExpHOL.var .local fldN) = some (.val (.word (BitVec.ofNat 64 k))) from hF) (ev_cw s k)] at h
  simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at h

theorem fe_mul_body : Inv.CostP σ guestCtx F12 b_fe_mul (max 3 0 + (max 21 0 + 0)) := by
  rw [e_mul]
  refine Inv.costP_seq (R := fun t => t.locals.lookup fldN = some (.val (.word (BitVec.ofNat 64 2))))
    (Inv.costP_of_cost (cost_ite (InitECandidate.Solver.Walk.cost_guest_costAH (p := mA) (by decide_cbv)) cost_skip)) ?_ ?_
  · intro s _ ⟨F, hF, h1, h2⟩ _ hn
    obtain ⟨hc, hs⟩ := ite_ret_false (by decide_cbv) hn
    rw [hs, hF]
    have := fld_ne hF hc
    congr
    apply BitVec.eq_of_toNat_eq
    have h1' : F.toNat ≠ 1 := fun h => this (BitVec.eq_of_toNat_eq (by simp [h]))
    simp; omega
  refine Inv.costP_seq (R := fun _ => False)
    (Inv.costP_of_cost (cost_ite (InitECandidate.Solver.Walk.cost_guest_costAH (p := mB) (by decide_cbv)) cost_skip)) ?_
    (fun s _ h => h.elim)
  intro s _ hF _ hn
  obtain ⟨hc, -⟩ := ite_ret_false (by decide_cbv) hn
  exact fld_ne hF hc rfl

theorem fe_mul_c : Inv.CalleeCostP σ guestCtx (nm "fe_mul") PreF (max 3 0 + (max 21 0 + 0)) :=
  callee_of code_fe_mul ⟨by decide, rfl⟩ fe_mul_body

end InitECandidate.Solver.Fe
