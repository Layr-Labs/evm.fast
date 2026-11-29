import InitECandidate.Solver.MemSafe.Ra.AttKit2
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Divm.Replay
import InitECandidate.Solver.MemSafe.IvvhCost.Main

/-!
# `run_attempt`: the table costs of its unconditional callees
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Att
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe

variable {σ : Type}

def cVh : Nat := 170633239345446806210268721601662223118011528391265463
def cHh : Nat := 4132070674984840725659
def cVhd : Nat := 187072209637224423042888229588659934890833408427026
def cCgl : Nat := 18446744073709551620
def cNdb : Nat := 58868849519154824008075153718784219415592
def cIvvh : Nat := 22052281729726815355037019101162557098461350644

theorem cc_vh : CalleeCost σ guestCtx (nm "validate_headers") cVh := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
theorem cc_hh : CalleeCost σ guestCtx (nm "header_hash") cHh := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
set_option cbv.maxSteps 4000000000 in
theorem cc_vhd : CalleeCost σ guestCtx (nm "validate_header") cVhd :=
  calleeCost_of_tbl (InitECandidate.Solver.Divm.state_sound (σ := σ)).1 (by decide_cbv)
theorem cc_cgl : CalleeCost σ guestCtx (nm "check_gas_limit") cCgl := Wire.calleeCost_guest (by rfl)
theorem cc_ndb : CalleeCost σ guestCtx (nm "nodedb_build") cNdb := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
theorem cc_ivvh : CalleeCost σ guestCtx (nm "is_valid_versioned_hashes") 1093625362980336675717454084738337606401068794996552958490750410787397221396093237444694864707157356 := Wire.calleeCost_guest (by rfl)

end InitECandidate.Solver.MemSafe.Att

namespace InitECandidate.Solver.MemSafe.Att
 theorem cc_ivvh_cond {σ : Type} : InitECandidate.Solver.Spec.Inv.CalleeCostP σ
     InitECandidate.Solver.SourceCost.guestCtx (InitECandidate.Solver.Spec.nm "is_valid_versioned_hashes")
     InitECandidate.Solver.MemSafe.IvvhCost.Pre cIvvh :=
   InitECandidate.Solver.MemSafe.IvvhCost.callee_cost
end InitECandidate.Solver.MemSafe.Att
