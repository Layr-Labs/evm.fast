import InitECandidate.Solver.Tight.Chunk.P23
import InitECandidate.Solver.Tight.Chunk.D23
import InitECandidate.Solver.Tight.Chunk.D24

/-! Replay chunk 24: the accepted table step over these functions maps table `d23` to `d24`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names24 : List String :=
  ["htr_cons", "htr_deposit", "htr_list_roots", "merkleize_progressive", "htr_plist_chunks", "htr_pbytes", "htr_pcontainer", "htr_withdrawal", "htr_payload", "htr_wdreq", "htr_request_list", "htr_requests", "htr_new_payload_request", "mpt_init", "serialize_result", "verify_stateless_new_payload", "main", "mpt_get", "recover_sender"]

theorem p24 : (ThirdNamedCostReplay.entries names24).foldl InitECandidate.Solver.Tight.mstep d23 = d24 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
