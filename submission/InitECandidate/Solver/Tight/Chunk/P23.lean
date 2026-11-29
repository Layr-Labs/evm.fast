import InitECandidate.Solver.Tight.Chunk.P22
import InitECandidate.Solver.Tight.Chunk.D22
import InitECandidate.Solver.Tight.Chunk.D23

/-! Replay chunk 23: the accepted table step over these functions maps table `d22` to `d23`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names23 : List String :=
  ["attempt_l4", "attempt_l5", "attempt_l6", "attempt_l7", "bn254_pairing", "evm_init", "fork_init", "fp12_sqr", "get_transaction_hash", "header_init", "htab_copy_scratch", "merkleize", "pack_bytes", "htr_bytes_vector", "htr_u64_at", "htr_bdep", "htr_bexit", "mix_in_length", "htr_bytes_list"]

theorem p23 : (ThirdNamedCostReplay.entries names23).foldl InitECandidate.Solver.Tight.mstep d22 = d23 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
