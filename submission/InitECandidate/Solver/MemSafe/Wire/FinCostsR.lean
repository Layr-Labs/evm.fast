import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.MemSafe.Wire.Guest
import InitECandidate.Solver.MemSafe.Frames.FinRbFast
import InitECandidate.Solver.MemSafe.Wire.FinCosts
import InitECandidate.Solver.MemSafe.Rec.WireR
import InitECandidate.Solver.MemSafe.ShardsJL.AllR
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.MemSafe.Hooks.Rec
import InitECandidate.Solver.MemSafe.Inc.IcsCost
import InitECandidate.Solver.MemSafe.Frames.CfCost
import InitECandidate.Solver.MemSafe.Frames.SrCostG
import InitECandidate.Solver.MemSafe.Frames.IcsWire
import InitECandidate.Solver.Dst.SetCode

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Wire
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

/-- The callee costs of `finish_child` for the final hook family `guestHooksR`. -/
theorem finCosts_guestR {σ : Type} :
    Frames.FinCosts σ guestCtx Types.guestC (Hooks.guestHooksR (σ := σ)) Types.tEV Inc.IcsX [Hooks.gJn] [] finBsGuest where
  sr := Frames.state_restore_condCostG Hooks.jHooks_guestR Rec.foldOK_guestR
  rf := calleeCost_guest (by decide_cbv)
  fh := calleeCost_guest (by decide_cbv)
  cf := Inv.CalleeCostP.mono (Frames.cf_condCost Rec.foldOK_guestR Hooks.drvCfg_guestHooksR
    Frames.setCode_guestR (InitECandidate.Solver.Walk.hFind23_cost (B := 2) (by decide_cbv))
    (InitECandidate.Solver.Walk.hFind23_cost (B := 0) (by decide_cbv))
    (InitECandidate.Solver.Walk.hFind23_cost (B := 1) (by decide_cbv))
    (InitECandidate.Solver.Walk.hFind23_cost (B := 2) (by decide_cbv))
    (InitECandidate.Solver.Walk.hFind23_cost (B := 9663676429) (by decide_cbv))
    (fun vs body callee rs hl => (Dst.sc_cost (σ := σ) vs body callee rs hl).pre
      fun s _ ⟨hloc, Γ, p, hG, hp, ha, hJ, hL⟩ =>
        ⟨hloc, Γ, p, hG, hp, ha, Frames.reqOK_jrs Frames.setCaps_g hG hJ, hL⟩))
    (by decide +kernel)
  rb := Frames.rb_condCost_fast (hF := Rec.foldOK_guestR (σ := σ)) (hT := Hooks.htabHooks_guestR)
  ie := calleeCost_guest (by decide_cbv)
  cr := calleeCost_guest (by decide_cbv)
  sd := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  sp := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  ios := Inc.ios_condCost Rec.foldOK_guestR Hooks.guestHooksR_mono Hooks.lstHooks_guestR
    Hooks.htabHooks_guestR Hooks.guestHooksR_hookEV
  au := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  mn := calleeCost_guest (by decide_cbv)
  mc := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  scr := calleeCost_guest (by decide_cbv)
  fmr := calleeCost_guest (by decide_cbv)
  pc := calleeCost_guest (by decide_cbv)

end InitECandidate.Solver.MemSafe.Wire

#print axioms InitECandidate.Solver.MemSafe.Wire.finCosts_guestR
