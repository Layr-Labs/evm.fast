import InitECandidate.Solver.MemSafe.Frames.ScCost
import InitECandidate.Solver.Dst.Inc
import InitECandidate.Solver.Dst.Ds
import InitECandidate.Solver.MemSafe.Frames.ProJL
import InitECandidate.Solver.MemSafe.Frames.StartXJL
import InitECandidate.Solver.M6.RunPreFastG

/-! # `start_child` under `G` for the guest (`guestHooksR`) -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 3200000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types

variable {σ : Type} {X : Ctx 64}

/-- Weakening a conditional cost's precondition (under `G`). -/
theorem condCost_weak {C : Cfg} {H : Hooks σ} {f : MlS} {sg : Sig}
    {Pre Pre' : List (ValueHOL 64) → State σ → Gam → Prop} {B : Nat}
    (h : CondCost σ X C H f sg Pre B)
    (hw : ∀ vs (s : State σ) Γ, G C H Γ s → Pre' vs s Γ → Pre vs s Γ) :
    CondCost σ X C H f sg Pre' B :=
  fun vs body callee rs hl => (h vs body callee rs hl).pre
    fun s _ ⟨hl, Γ, p, hG, hp, ha, hpre⟩ => ⟨hl, Γ, p, hG, hp, ha, hw vs s Γ hG hpre⟩

/-- An all-states callee cost is a conditional one. -/
theorem condCost_of_cc {C : Cfg} {H : Hooks σ} {f : MlS} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop} {B : Nat} (h : CalleeCost σ X f B) :
    CondCost σ X C H f sg Pre B :=
  Inv.calleeCostP_of_calleeCost h

def bScG : Nat := bSCB Dst.bDS 180388626655 Dst.bIN 63350767708 M6.RunPreFastG.bFstFast

/-- **`start_child` under `G`** for the guest (`M ≤ MCap`). -/
theorem sc_cost_guest (hP : PreHyps σ) {M : Nat} (hM : M ≤ InitECandidate.Solver.Pair.GasPp.MCap) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "start_child")
      (sgSC ([Hooks.gJn] ++ [] ++ [Hooks.gJn])) (PreSCX guestC guestSt tEV tCK M NewPreG XPG) bScG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hD := Hooks.drvCfg_guestHooksR (σ := σ)
  have hNH := Hooks.newHooksL_guestR (σ := σ)
  have hT := tab26_guestR (σ := σ)
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have hns : CSumm σ guestCtx guestC Hooks.guestHooksR (nm "htab_new_scratch")
      ⟨[.eq 20, .eq 4], [.fits (.ptr tHTs20)], [], true⟩ [] :=
    ctab% hT
  have hcnt : CSumm σ guestCtx guestC Hooks.guestHooksR (nm "htab_count")
      { params := [.any], grows := false } [] :=
    ctab% hT
  have fp : ∀ f, f ∈ Shards.fptab26 → KeepsFp σ guestCtx f := fun f h => Shards.fptab_sound hF.hX f h
  have cinc : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "increment_nonce")
      (sgB [Hooks.gJn]) (fun _ s _ => JrNZ s) Dst.bIN :=
    condCost_weak (Dst.in_cost (σ := σ)) fun _ _ _ hG hJ => reqOK_jrs incCaps_g hG hJ
  unfold bScG
  refine sc_cost hF.hX hD guestSt_frames guestSt_blockTys (by decide) (by decide) ?_ newPreG_loc
    (fun _ _ _ _ _ h hpk hx => newPreG_keepS h hpk hx) stSum_ds (stSum_mac hF.hX hT) stSum_inc
    (open_sumSpec_guest hF hD hNH hns (fp _ (by decide_cbv)) hcnt (fp _ (by decide_cbv))
      (fp _ (by decide_cbv)) (fp _ (by decide_cbv)))
    (noEvm_fopen hF.hX) (P := GP) (R := GR) (XP := XPG) (keepEH_guest hD.fc) (pushEH_guest hD.fc)
    (fst_sumSpecX_guestRh hP) noEvm_fstart_guestR
    (fun h => Walk.cost_guest_costAH23 h)
    (Dst.ds_cost _ _) (condCost_of_cc (Walk.hFind23_cost (by decide_cbv))) cinc
    (Walk.hFind23_cost (by decide_cbv)) (Walk.hFind23_cost (by decide_cbv)) (M6.RunPreFastG.fst_cost_fast hM)
  intro g hg
  simp only [List.cons_append, List.nil_append, List.append_nil, List.mem_cons, not_or]
  rcases jrGs_cases hg with rfl | rfl <;> decide

end InitECandidate.Solver.MemSafe.Frames

#print axioms InitECandidate.Solver.MemSafe.Frames.sc_cost_guest
