import InitECandidate.Solver.Tight.Chunk.P2
import InitECandidate.Solver.Tight.Chunk.D2
import InitECandidate.Solver.Tight.Chunk.D3

/-! Replay chunk 3: the accepted table step over these functions maps table `d2` to `d3`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk

def names3 : List String :=
  ["htab_set", "record_pre_state_read", "decode_account_from_leaf", "trie_walk", "trie_lookup", "ws_account_leaf", "ws_get_account_optional", "ws_storage_root_of", "ws_account_has_storage", "account_has_storage", "get_pre_state_account_optional", "get_account_optional", "get_account", "account_deployable", "account_exists", "acct_is_empty", "account_exists_and_is_empty", "acct_copy", "bal_ensure_account"]

theorem p3 : (ThirdNamedCostReplay.entries names3).foldl InitECandidate.Solver.Tight.mstep d2 = d3 := by
  decide_cbv

end InitECandidate.Solver.Tight.Chunk
