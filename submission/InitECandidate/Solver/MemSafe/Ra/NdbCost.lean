import InitECandidate.Solver.MemSafe.Ini.Code
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Walk.HtabSet3
import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.Bnm.HitDiv
import InitECandidate.Solver.Walk.FindLeaf

/-!
# `nodedb_build` bounded by the memory domain

`nodedb_build(slice_arr, n)` loops `while i <+ n { keccak256(lds (slice_arr + 16 i), …); htab_set(…); i = i + 1 }`.
The unsigned test against an arbitrary `n` gives the tight table `2^64` iterations. Every completed
iteration evaluated the word load at `slice_arr + 16 i` (the first argument of `keccak256`), so the loop
is bounded by `2^35 + 9` iterations (`Bnm.cost_while_hit`, stride `16`), as `Pair.izb_cost` does for
`is_zero_bytes`.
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

theorem ndb_hits : InitECandidate.Solver.Bnm.HitsAt (σ := σ) (nm "slice_arr") (nm "i") 16 ndbLoopBody := by
  intro t ht hc
  let F : Prop := ∃ R I : BitVec 64, t.locals.lookup (nm "slice_arr") = some (.val (.word R)) ∧
    t.locals.lookup (nm "i") = some (.val (.word I)) ∧ Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 16)
  have H : Hoare σ guestCtx (fun s => s = t) ndbLoopBody
      (fun r _ => r = none ∨ r = some .continue → F) := by
    refine hoare_seq (R := fun r _ => r = none ∧ F) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_callD (funSpec_true _) fun s hs hst vs hvs callee v st _ _ => ⟨rfl, ?_⟩
      subst hst
      obtain ⟨v1, r1, rfl, h1, -⟩ := evs_cons_inv hvs
      obtain ⟨w, hw, hm⟩ := InitECandidate.Solver.Walk.load_hitE h1
      obtain ⟨x, y, hx, hy, he⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw
      obtain ⟨a, b, ha, hb, he2⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
      rw [ev_cw] at hb
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hb he he2
      subst hb he2 he
      refine ⟨x, a, hx, ha, Or.inl ?_⟩
      rw [← hs.2.1]
      exact hm
    · refine hoare_seq (R := fun r _ => r = none ∧ F) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · exact hoare_callD (funSpec_true _) fun s _ hF _ _ _ _ _ _ _ => ⟨rfl, hF.2⟩
      · exact hoare_assign fun s _ hF _ _ _ => fun _ => hF.2
  have htr : Tracked (evaluateHOLFiniteState t ndbLoopBody).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  exact H t ht rfl htr hc

abbrev ndbBodyB : Nat :=
  (1 + InitECandidate.Solver.Tight.KeccakFast.bKeccakFast + 0) +
  ((1 + InitECandidate.Solver.Walk.hsP3 + 0) + 0)

/-- `nodedb_build`'s price with the memory-domain loop bound (`7.945 × 10^{21}`, down `13.8 billion×`!). -/
abbrev ndbPrice : Nat := 65 + (1 + 12 + (((2 ^ 35 + 8) / 16 + 2) * (ndbBodyB + 1) + 0))

theorem ndb_cost : CalleeCost σ guestCtx (nm "nodedb_build") ndbPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_ndb] at hc
  have : actual = ndbBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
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
  have hloop : Cost σ guestCtx ndbLoop (((2 ^ 35 + 8) / 16 + 2) * (ndbBodyB + 1)) :=
    InitECandidate.Solver.Bnm.cost_while_hitX_div guestCtx_bounded (by decide) (by decide) hb ndb_hits (by decide_cbv) (by decide_cbv)
  unfold ndbBody ndbK2 ndbK3
  exact cost_dec (cost_seq hcap (cost_decCall hnew (cost_dec (cost_seq hloop (cost_return _)))))


end InitECandidate.Solver.MemSafe.Ini

#print axioms InitECandidate.Solver.MemSafe.Ini.ndb_cost
