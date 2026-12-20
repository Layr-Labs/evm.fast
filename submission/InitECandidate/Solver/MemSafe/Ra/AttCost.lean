import InitECandidate.Solver.MemSafe.Ra.AttKit2
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Divm.Replay
import InitECandidate.Solver.Divm.Vhd
import InitECandidate.Solver.MemSafe.IvvhCost.Main
import InitECandidate.Solver.Wave4.IvvhHeapFast
import InitECandidate.Solver.Vh.Cost
import InitECandidate.Solver.MemSafe.Ra.NdbCost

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

def cVh : Nat := InitECandidate.Solver.Vh.vhPrice
def cHh : Nat := 4132070674984840725659
def cVhd : Nat := InitECandidate.Solver.Divm.Vhd.vhdPrice
def cCgl : Nat := 18446744073709551620
def cNdb : Nat := InitECandidate.Solver.MemSafe.Ini.ndbPrice
def cIvvh : Nat := InitECandidate.Solver.Wave4.IvvhHeapFast.ivvhBoundHeap

theorem cc_vh : CalleeCost σ guestCtx (nm "validate_headers") cVh := InitECandidate.Solver.Vh.vh_cost
theorem cc_hh : CalleeCost σ guestCtx (nm "header_hash") cHh := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
theorem cc_vhd : CalleeCost σ guestCtx (nm "validate_header") cVhd :=
  InitECandidate.Solver.Divm.Vhd.validate_header_cost
theorem cc_cgl : CalleeCost σ guestCtx (nm "check_gas_limit") cCgl := Wire.calleeCost_guest (by rfl)
theorem cc_ndb : CalleeCost σ guestCtx (nm "nodedb_build") cNdb := InitECandidate.Solver.MemSafe.Ini.ndb_cost
theorem cc_ivvh : CalleeCost σ guestCtx (nm "is_valid_versioned_hashes") 1093625362980336675717454084738337606401068794996552958490750410787397221396093237444694864707157356 := Wire.calleeCost_guest (by rfl)

end InitECandidate.Solver.MemSafe.Att

namespace InitECandidate.Solver.MemSafe.Att
 theorem cc_ivvh_cond {σ : Type} : InitECandidate.Solver.Spec.Inv.CalleeCostP σ
     InitECandidate.Solver.SourceCost.guestCtx (InitECandidate.Solver.Spec.nm "is_valid_versioned_hashes")
     InitECandidate.Solver.Wave4.IvvhHeapFast.IvvhPreH cIvvh :=
   InitECandidate.Solver.Wave4.IvvhHeapFast.ivvh_cost_heap
end InitECandidate.Solver.MemSafe.Att
