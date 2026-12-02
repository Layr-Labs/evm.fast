import InitECandidate.Solver.Walk.HP19
import InitECandidate.Solver.Walk.HD20
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 20 with `AddrX.stepX` (`costAX`: strided-address loops found through expressions and declaration
prefixes, downward byte stores, shift loops): the table step over these functions maps `hd19` to `hd20`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames20 : List String :=
  ["decode_header", "rlp_put_u256", "encode_header", "header_hash", "validate_headers", "validate_header", "nibble_list_to_compact", "mpt_nibble_key", "mpt_get", "rlp_value_encoded_len", "_node_rlp_begin", "_node_rlp_finish", "encode_account", "tx_scalar_u256", "decode_authorizations", "decode_transaction_rlp", "decode_transaction", "tx_put_u256", "tx_put_to", "access_list_payload_len", "tx_put_access_list", "tx_put_blob_hashes", "auth_payload_len", "auth_list_payload_len", "tx_put_authorizations", "tx_encode_bound", "tx_encode_generic", "encode_transaction", "tx_signing_hash_mode", "signing_hash_pre155", "signing_hash_155", "signing_hash_2930", "signing_hash_1559", "signing_hash_4844", "signing_hash_7702", "signature_recovery_parameters"]

theorem hp20 : (ThirdNamedCostReplay.entries hnames20).foldl InitECandidate.Solver.AddrX.stepX hd19 = hd20 := by
  decide_cbv

theorem hd20_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd20 := by
  rw [← hp20]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames20 hd19_sound

end InitECandidate.Solver.Walk.HChunk
