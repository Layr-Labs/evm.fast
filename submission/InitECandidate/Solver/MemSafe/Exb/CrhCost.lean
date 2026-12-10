import InitECandidate.Solver.MemSafe.Exb.CrhCode
import InitECandidate.Solver.CallLd.Rule
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Walk.HFind23

/-! Each completed request-hash iteration reads its slice descriptor. The
address rank therefore bounds the loop even before establishing a caller's
typed request count. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000

namespace InitECandidate.Solver.MemSafe.Exb
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def nextSlice : ProgHOL 64 :=
  .assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])

private def hashIteration : ProgHOL 64 :=
  CallLd.cBody (nm "sha256") (nm "arr") (nm "i") 16 [crhSl8, crhDst] nextSlice

private abbrev shaPrice : Nat := 73786976314165559336

abbrev requestsHashPrice : Nat :=
  1 + 0 + (1 + 2 + ((2 ^ 35 + 9) * ((1 + shaPrice + 0 + 0) + 1)
    + ((1 + shaPrice + 0) + ((1 + 0 + 0) + 0))))

theorem requestsHash_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "compute_requests_hash") requestsHashPrice := by
  intro vs actual callee rs hlookup
  obtain ⟨ps, hcode⟩ := SourceCost.lookupCode_some hlookup
  rw [guestCtx_code, code_crh] at hcode
  have hbody : actual = crhBody :=
    (congrArg (fun row => row.2.1) (Option.some.inj hcode)).symm
  rw [hbody]
  have hsha : CalleeCost σ guestCtx (nm "sha256") shaPrice :=
    Walk.hFind23_cost (by decide_cbv)
  have hmark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (by decide_cbv)
  have halloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (by decide_cbv)
  have hrelease : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (by decide_cbv)
  have hhash (args) : Cost σ guestCtx (callD (nm "sha256") args) (1 + shaPrice + 0) :=
    cost_call hsha (by intro _ _ _ _ h; cases h)
  have hstep : Cost σ guestCtx hashIteration (1 + shaPrice + 0 + 0) :=
    cost_seq (hhash _) (cost_assign _ _ _)
  have hloop : Cost σ guestCtx crhLoop ((2 ^ 35 + 9) * ((1 + shaPrice + 0 + 0) + 1)) :=
    CallLd.cost_while_callld (by decide) (by decide) hstep (by decide_cbv)
      (by decide_cbv)
  have htail : Cost σ guestCtx crhTail ((1 + shaPrice + 0) + ((1 + 0 + 0) + 0)) :=
    cost_seq (hhash _) (cost_seq (cost_call hrelease (by intro _ _ _ _ h; cases h))
      (cost_return _))
  exact cost_decCall hmark (cost_decCall halloc (cost_dec (cost_seq hloop htail)))

#print axioms requestsHash_cost
end InitECandidate.Solver.MemSafe.Exb
