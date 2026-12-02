import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.SortAddr.Hit
import InitECandidate.Solver.MemSafe.PtC.K2
import InitECandidate.Solver.KeyL.Ins

/-!
# `process_transaction`: the access-list key copy loop is bounded by the memory domain

The inner body is priced with short `memcpy` lengths (`KeyL.costK`, `Copy.memcpy_small`).

`while i < nal { var acc2 = …; var ns = …; var j = 0; while j < ns { memcpy(al_keys + 52 k, …, 20);
memcpy(…, 32); k = k + 1; j = j + 1 } … }`: a completed inner iteration's first `memcpy` (length `20`)
returned, so it wrote `al_keys + 52 k` (`SortAddr.memcpy_spec`), a mapped address moving by 52
(`Bnm.cost_while_hit`). The outer loop keeps the counter rule (`cost_while_inc_less`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

theorem al_hits : InitECandidate.Solver.Bnm.HitsAt (σ := σ) (nm "al_keys") (nm "k") 52 ptS213 := by
  intro t ht hc
  unfold ptS213 at hc
  have h1 := seq_completes (noCont_call (fun _ _ _ _ h => by cases h)) hc
  have H : Hoare σ guestCtx (fun s => s = t) ptS215
      (fun r _ => r = none → ∃ R I : BitVec 64, t.locals.lookup (nm "al_keys") = some (.val (.word R)) ∧
        t.locals.lookup (nm "k") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 52)) := by
    unfold ptS215 callD
    refine hoare_callD (InitECandidate.Solver.SortAddr.memcpy_spec guestCtx_code) ?_
    intro s _ hst vs hvs callee v st hR _
    subst hst
    intro _
    obtain ⟨a, r1, rfl, ha, h2⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, -, h3⟩ := evs_cons_inv h2
    obtain ⟨c, r3, rfl, hc', h4⟩ := evs_cons_inv h3
    rw [evs_nil] at h4
    cases h4
    rw [ev_cw] at hc'
    cases hc'
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv ha
    obtain ⟨R, I, hR', hI', hW⟩ := InitECandidate.Solver.Bnm.stride_inv ha
    refine ⟨R, I, hR', hI', ?_⟩
    rw [← hW]
    exact hR v rfl (x + y) (BitVec.ofNat 64 20) rfl rfl (by decide)
  have h1' : (evaluateHOLFiniteState t ptS215).1 = none := h1
  exact H t ht rfl (by rw [h1']; trivial) h1'

/-- The inner body (`memcpy(al_keys + 52 k, …, 20); memcpy(…, 32); k = k + 1; j = j + 1`) with the short-copy
price of `Copy.memcpy_small` for the two literal lengths (`KeyL.costK`; was `274877907018`). -/
theorem c213 : Cost σ guestCtx ptS213 32778 :=
  Inv.cost_of_costP_true (Inv.CostP.pre
    (KeyL.costK_sound KeyL.tU0 (KeyL.tCof KeyL.tcl0) Walk.HChunk.hd22_sound.1 (KeyL.tCof_sound KeyL.tcl0_ok)
      ptS213 [] 32778 (by decide_cbv))
    (fun _ _ _ f hf => by simp at hf))

theorem c212 : Cost σ guestCtx ptS212 ((2 ^ 35 + 9) * (32778 + 1)) :=
  InitECandidate.Solver.Bnm.cost_while_hit (base := nm "al_keys") (i := nm "k") (k := 52)
    (by decide) (by decide) c213 al_hits (by decide_cbv) (by decide_cbv)

theorem c208 : Cost σ guestCtx ptS208 alBodyPrice :=
  cost_dec (cost_dec (cost_dec (cost_seq c212 (cost_assign _ _ _))))

theorem alLoop_cost : Cost σ guestCtx ptS61 (cbd ptS61) := by
  rw [cbdAlLoop]
  unfold ptS61 alLoopPrice
  have hs : Steps σ (nm "i") (· + 1) ptS208 := by
    have h := stepsB_sound (σ := σ) (nm "i") true ptS208 (by decide_cbv)
    simpa [stepFun] using h
  exact cost_while_inc_less c208 hs

#print axioms alLoop_cost

end InitECandidate.Solver.MemSafe.PtC
