import InitECandidate.Solver.MemSafe.Ops7.HCr

/-! # `op_create`'s conditional cost under the dispatcher's precondition -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option linter.unusedVariables false

namespace InitECandidate.Solver.MemSafe.Ops7
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

/-- **`op_create` under `PreOpX … M`**: `generic_create` priced under `PreGCR`. -/
theorem op_create_condCost (hcca : CcaHyp σ) {Bgc : Nat} (hCr : CrCosts σ Bgc) {M : Nat}
    (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_create") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) (bCrC Bgc) := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_create) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 599) (by decide)) ⟨_, rfl⟩
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ, p, hG, hps0, _, hpre⟩
  obtain ⟨⟨⟨fs, hch, hE⟩, hΦM, hrdy⟩, hJ⟩ := hpre
  rw [guestCtx_code] at hl
  obtain ⟨ps', hps, -⟩ := lookupCode_k hl
  rw [show nm "op_create" = (declPair Guest.Software.guestFn_op_create).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨-, rfl, -⟩ := hps
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch.chain
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ s0 p fs 0 s0 :=
    ⟨⟨hJ, Γ, p, runT_refl hG hps0, hch, hE⟩, by omega, Or.inl rfl⟩
  haveI : Fact (ChainOf s0 fs) := ⟨hch.chain⟩
  haveI : Fact (Phi s0 ≤ 30000002) := ⟨le_trans hΦM hM⟩
  rw [crBody_eq]
  exact (hcr_main hCr preHyps_proved hcca hfs (by unfold act; rw [if_pos hrdy]) hk0 (by omega)).2
    s0 hs0 rfl

end InitECandidate.Solver.MemSafe.Ops7

#print axioms InitECandidate.Solver.MemSafe.Ops7.op_create_condCost
