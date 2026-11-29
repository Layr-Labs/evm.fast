import InitECandidate.Solver.Tight.Chunk.P12
import InitECandidate.Solver.Tight.Chunk.D12
import InitECandidate.Solver.Tight.Chunk.D13

/-! Replay chunk 13: the accepted table step over these functions maps table `d12` to `d13`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names13 : List String :=
  ["pre_bls_pairing", "secp256k1_address_of_point", "secp256k1_ecrecover", "pre_ecrecover", "kzg_decompress_g1", "kzg_load_g1", "g2_neg", "kzg_verify", "kzg_point_evaluation_exec", "pre_kzg_point_evaluation", "bn_mod", "modexp", "pre_modexp", "pre_p256verify", "ripemd160", "pre_ripemd160", "pre_sha256", "run_precompile", "frame_prologue"]

theorem p13 : (ThirdNamedCostReplay.entries names13).foldl InitECandidate.Solver.Tight.mstep d12 = d13 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
