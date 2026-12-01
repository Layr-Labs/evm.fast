import InitECandidate.Solver.Divm.Addmod
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay

/-!
# The arithmetic opcodes over the bounded u256 division

The walk-repriced table `Walk.HChunk.hd6` with `u256_divmod ≤ udmPrice` (`Divm.udm_cost`), `u256_mulmod ≤ mmB` and
`u256_addmod ≤ amB` (`MulmodB`), replayed through the division helpers and the opcodes `op_div`, `op_sdiv`,
`op_mod`, `op_smod`, `op_addmod`, `op_mulmod`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.OpsR
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def replayNames : List String := ["u256_div", "u256_mod", "u256_sdiv", "u256_smod",
  "op_div", "op_sdiv", "op_mod", "op_smod", "op_addmod", "op_mulmod"]

def state : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames
    (overrideCost (overrideCost (overrideCost InitECandidate.Solver.Walk.HChunk.hd6 (nm "u256_divmod")
      InitECandidate.Solver.Divm.udmPrice) (nm "u256_mulmod") InitECandidate.Solver.MulmodB.mmB)
      (nm "u256_addmod") InitECandidate.Solver.MulmodB.amB)

theorem state_sound {σ : Type} : StateSound σ guestCtx state :=
  ThirdNamedCostReplay.replayNamed_sound replayNames
    (overrideCost_sound (overrideCost_sound (overrideCost_sound InitECandidate.Solver.Walk.HChunk.hd6_sound
      InitECandidate.Solver.Divm.udm_cost) InitECandidate.Solver.MulmodB.mm_callee) InitECandidate.Solver.MulmodB.am_callee)

theorem o_div_cost {σ : Type} : CalleeCost σ guestCtx (nm "op_div") 313532613568 :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

theorem o_sdiv_cost {σ : Type} : CalleeCost σ guestCtx (nm "op_sdiv") 313532613574 :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

theorem o_mod_cost {σ : Type} : CalleeCost σ guestCtx (nm "op_mod") 313532613568 :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

theorem o_smod_cost {σ : Type} : CalleeCost σ guestCtx (nm "op_smod") 313532613574 :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

theorem o_addmod_cost {σ : Type} : CalleeCost σ guestCtx (nm "op_addmod") 1586419990751338301386 :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

end InitECandidate.Solver.OpsR
