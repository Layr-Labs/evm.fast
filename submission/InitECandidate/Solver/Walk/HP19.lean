import InitECandidate.Solver.Walk.HP18
import InitECandidate.Solver.Walk.HD19
import InitECandidate.Solver.Addr35.StepX

/-! Replay chunk 19 with `AddrX.stepX` (`costAX`: strided-address loops found through expressions and declaration
prefixes, downward byte stores, shift loops): the table step over these functions maps `hd18` to `hd19`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames19 : List String :=
  ["input_blob", "ceil_log2", "u256_from_be", "u256_to_be_min", "rlp_be_len", "rlp_put_be", "rlp_write_header", "rlp_header_len", "rlp_encode_bytes", "rlp_encode_word", "rlp_encode_list_header", "rlp_bytes_encoded_len", "rlp_list_header_len", "rlp_word_encoded_len", "secp256k1_recover", "secp256k1_ecrecover", "merkleize", "merkleize_progressive", "htr_plist_chunks", "htr_pbytes", "htr_pcontainer", "htr_bytes_vector", "htr_bytes_list", "decode_host_input", "htr_withdrawal", "htr_list_roots", "htr_payload", "htr_deposit", "htr_wdreq", "htr_cons", "htr_bdep", "htr_bexit", "htr_request_list", "htr_requests", "htr_new_payload_request", "hdr_u256_field"]

theorem hp19 : (ThirdNamedCostReplay.entries hnames19).foldl InitECandidate.Solver.AddrX.stepX hd18 = hd19 := by
  decide_cbv

theorem hd19_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd19 := by
  rw [← hp19]
  exact InitECandidate.Solver.AddrX.replayX_sound hnames19 hd18_sound

end InitECandidate.Solver.Walk.HChunk
