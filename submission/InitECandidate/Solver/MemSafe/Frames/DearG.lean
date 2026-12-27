import InitECandidate.Solver.MemSafe.Frames.ScG
import InitECandidate.Solver.MemSafe.Frames.GcC
import InitECandidate.Solver.MemSafe.Frames.GcrC4
import InitECandidate.Solver.MemSafe.Frames.GcrJL
import InitECandidate.Solver.MemSafe.Ops7.HCrE
import InitECandidate.Solver.MemSafe.Ops7.HCr2
import InitECandidate.Solver.MemSafe.Calls.HCc
import InitECandidate.Solver.MemSafe.Calls.HSc
import InitECandidate.Solver.MemSafe.Calls.HDc
import InitECandidate.Solver.MemSafe.Calls.All
import InitECandidate.Solver.MemSafe.Cca.All
import InitECandidate.Solver.MemSafe.Sc.EcoFinal
import InitECandidate.Solver.MemSafe.FramesAsm
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.Tight.CreateFast
import InitECandidate.Solver.M6.GetAcctG

/-! # The `start_child` handlers under `G`, for the guest

`generic_call` / `generic_create` priced under `G` with `start_child`'s guest cost (`sc_cost_guest`), and
the six handlers that reach them (`op_create`, `op_create2`, `op_call`, `op_callcode`, `op_staticcall`,
`op_delegatecall`) as conditional costs at `PreOpX`, every hypothesis discharged. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 3200000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.DearG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

theorem preHyps_g : PreHyps σ := fhypsB_of_stage.preHyps

def bGcG : Nat := bBodyC bScG

theorem gc_cost_guest : Calls.GcC σ bGcG := fun M hM =>
  gc_condCost Rec.foldOK_guestR Hooks.drvCfg_guestHooksR Hooks.guestHooksR_guest
    Hooks.rdHooks_guestR msgHook_guestR (Wire.keepsFp_guest (by decide_cbv))
    (Wire.keepsFp_guest (by decide_cbv)) (sc_sumSpecX_guestRh preHyps_g)
    ⟨fun h => Walk.cost_guest_costAH23 h, fun h => Walk.hFind23_cost h, sc_cost_guest preHyps_g hM⟩

def bGcrG : Nat := bBodyG Dst.bIN bScG

theorem gcr_cost_guest {M : Nat} (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "generic_create")
      (sgA 4 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))) (PreGCR M) bGcrG :=
  gcr_condCost Hooks.drvCfg_guestHooksR Rec.foldOK_guestR Hooks.guestHooksR_guest msgHook_guestR
    (gcrCallees_guestR preHyps_g)
    ⟨fun h => Walk.cost_guest_costAH23 h, fun h => Walk.hFind23_cost h,
      condCost_weak (Dst.in_cost (σ := σ)) fun _ _ _ hG hJ => reqOK_jrs incCaps_g hG hJ,
      sc_cost_guest preHyps_g hM,
      M6.GetAcctG.account_deployable_cost_G,
      M6.GetAcctG.is_account_alive_cost_G,
      M6.GetAcctG.get_account_cost_G⟩

theorem crCosts_g : Ops7.CrCosts σ bGcrG where
  gc := fun _ hM => gcr_cost_guest hM
  pc := Walk.hFind23_cost (by decide_cbv)
  ret0 := Walk.cost_guest_costAH23 (by decide_cbv)
  sw := Walk.hFind23_cost (by decide_cbv)
  cca := Tight.CreateFast.cca_cost_fast
  al := Walk.hFind23_cost (by decide_cbv)
  ga := M6.GetAcctG.get_account_cost_G
  em := (Walk.hFind23_cost (B := 19327352863) (by decide_cbv)).mono' (by decide)
  emc := Walk.hFind23_cost (by decide_cbv)
  wo := Walk.hFind23_cost (by decide_cbv)
  as := Walk.hFind23_cost (by decide_cbv)
  cg := Walk.hFind23_cost (by decide_cbv)
  sp := Walk.hFind23_cost (by decide_cbv)
  rns := Walk.hFind23_cost (by decide_cbv)

theorem cr2Costs_g : Ops7.Cr2Costs σ bGcrG where
  base := crCosts_g
  c2 := Tight.CreateFast.c2_cost_fast
  u2b := Walk.hFind23_cost (by decide_cbv)

theorem callHyps_g : Calls.CallHyps σ := Calls.callHyps_of_eco Sc.ecoHyp_proved

def bCreateG : Nat := Ops7.bCrC bGcrG
def bCreate2G : Nat := Ops7.bCr2 bGcrG
def bCallG : Nat := Calls.bBodyO bGcG
def bCallcodeG : Nat := Calls.cBody bGcG
def bStaticG : Nat := Calls.scBodyB bGcG
def bDelegateG : Nat := Calls.dcBodyB bGcG

section
variable {M : Nat} (hM : M ≤ 30000002)
include hM

theorem create_g : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_create") (sg0 [])
    (PreOpX guestC tEV tCK GP GR M) bCreateG :=
  Ops7.op_create_condCost Cca.ccaHyp_proved crCosts_g hM

theorem create2_g : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_create2") (sg0 [])
    (PreOpX guestC tEV tCK GP GR M) bCreate2G :=
  Ops7.op_create2_condCost cr2Costs_g hM

theorem call_g : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_call") (sg0 [])
    (PreOpX guestC tEV tCK GP GR M) bCallG :=
  Calls.op_call_condCost preHyps_g callHyps_g gc_cost_guest hM

theorem callcode_g : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_callcode") (sg0 [])
    (PreOpX guestC tEV tCK GP GR M) bCallcodeG :=
  Calls.op_callcode_condCost preHyps_g callHyps_g gc_cost_guest hM

theorem static_g : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_staticcall") (sg0 [])
    (PreOpX guestC tEV tCK GP GR M) bStaticG :=
  Calls.op_staticcall_condCost preHyps_g callHyps_g gc_cost_guest hM

theorem delegate_g : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_delegatecall") (sg0 [])
    (PreOpX guestC tEV tCK GP GR M) bDelegateG :=
  Calls.op_delegatecall_condCost preHyps_g callHyps_g gc_cost_guest hM

end

end InitECandidate.Solver.MemSafe.DearG


#print axioms InitECandidate.Solver.MemSafe.DearG.create_g
#print axioms InitECandidate.Solver.MemSafe.DearG.create2_g
#print axioms InitECandidate.Solver.MemSafe.DearG.call_g
#print axioms InitECandidate.Solver.MemSafe.DearG.callcode_g
#print axioms InitECandidate.Solver.MemSafe.DearG.static_g
#print axioms InitECandidate.Solver.MemSafe.DearG.delegate_g
