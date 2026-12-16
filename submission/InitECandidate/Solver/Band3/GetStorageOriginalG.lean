import InitECandidate.Solver.Band3.GetStorageOriginal
import InitECandidate.Solver.Band3.WsGetStorageG
import InitECandidate.Solver.Walk.HFind23

/-!
# Fast `get_storage_original` (`gsoBFast`)

Replaces the old `HFind` prices for `htab_has` (`1,236,950,581,831`),
`stor_lookup` (`2,473,901,163,664`) and `record_pre_state_read`
(`4,191,888,082,559`) with the already-proven `Walk.hFind23` entries
(`44,023,414,832`, `88,046,829,666`, `180,388,626,655`) and the fast nested
`ws_get_storage` cost `wgsBFast`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Band3
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe

variable {σ : Type}

def bHasFast : Nat := 44023414832
def bStorFast : Nat := 88046829666
def bRpsrFast : Nat := 180388626655

def gsoBFast : Nat :=
  1 + bHasFast + (max 0 0 + (1 + bStorFast + (max 0 0 +
    (1 + bRpsrFast + 0 + (1 + wgsBFast + 0)))))

set_option linter.unusedVariables false in
/-- **Band item #17**: `get_storage_original`'s conditional cost with fast prices. -/
theorem gso_condCost_fast
    (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    CondCost σ guestCtx Types.guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage_original")
      gsoSig (fun _ _ _ => True) gsoBFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_gso (by decide) hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, -⟩ hg
  obtain ⟨w, hw, hbw⟩ := auxA_init2 (sg := gsoSig) rfl hargs (callee := callee) hA
  have main : Inv.CostP σ guestCtx (PGt Types.guestC (Hooks.guestHooksR (σ := σ))
      (AuxA (nm "addr") 20)) gsoBody gsoBFast := by
    unfold gsoBody gsoBFast
    refine costP_decCall_S hH (Aux' := AuxA (nm "addr") 20) (PreC := fun _ _ => True) cs_has
      (Inv.calleeCostP_of_calleeCost
        (InitECandidate.Solver.Walk.hFind23_cost (f := nm "htab_has") (B := bHasFast) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ _ vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v _ hG hA hvs _ hcore hq =>
        auxA_step hA (stp_of_core_s hH hG hcore) (lk_sv (by decide) v st s.locals)) ?_
    refine costP_guard ?_
    refine costP_decCall_S hH (Aux' := AuxA (nm "addr") 20) (PreC := fun _ _ => True) cs_stor
      (Inv.calleeCostP_of_calleeCost
        (InitECandidate.Solver.Walk.hFind23_cost (f := nm "stor_lookup") (B := bStorFast) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ _ vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v _ hG hA hvs _ hcore hq =>
        auxA_step hA (stp_of_core_s hH hG hcore) (lk_sv (by decide) v st s.locals)) ?_
    refine costP_guard ?_
    refine costP_seq_callD_S hH (Aux' := AuxA (nm "addr") 20) (PreC := fun _ _ => True) cs_rpsr
      (Inv.calleeCostP_of_calleeCost
        (InitECandidate.Solver.Walk.hFind23_cost (f := nm "record_pre_state_read") (B := bRpsrFast) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ hA vs hvs callee => by
        obtain ⟨A, hAl, hb⟩ := hA
        exact ⟨argsOK_addr20 rfl hAl hb hvs, reqOK_anyG rpsrCaps_any⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq =>
        auxA_step hA (stp_of_core_s hH hG hcore) rfl) ?_
    refine Band.costP_decCall (wgs_condCost_fast (σ := σ) hGT) ?_ (funSpec_true _) ?_
    · intro s _ hP vs hvs callee
      obtain ⟨Γ, p, hG, hp, -⟩ := hP
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        hargs_any (by simp [wgsSig]) rfl hvs, trivial⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_return _)
  exact main s hs ⟨Γ, p, hG, hp, w, by rw [hloc]; exact hw, hbw⟩ hg

#eval ("gsoBFast", gsoBFast)

end InitECandidate.Solver.Band3

#print axioms InitECandidate.Solver.Band3.gso_condCost_fast
