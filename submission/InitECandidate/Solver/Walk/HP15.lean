import InitECandidate.Solver.Walk.HP14
import InitECandidate.Solver.Walk.HD15

/-! Replay chunk 15: the table step over these functions maps `hd14` to `hd15`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames15 : List String :=
  ["decode_access_list", "tx_scalar_item", "tx_scalar_u256", "tx_scalar_word", "decode_authorizations", "decode_blob_hashes", "tx_bytes_item", "tx_to_item", "decode_transaction_rlp", "decode_transaction", "ext_code_of", "get_pre_tx_account", "idx_start_account", "set_code", "create_finish", "increment_nonce", "get_pre_state_account", "is_account_alive"]

theorem hp15 : (ThirdNamedCostReplay.entries hnames15).foldl InitECandidate.Solver.Tight.mstep hd14 = hd15 := by
  decide_cbv

theorem hd15_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd15 := by
  rw [← hp15]
  exact InitECandidate.Solver.Tight.replay_sound hnames15 hd14_sound

end InitECandidate.Solver.Walk.HChunk
