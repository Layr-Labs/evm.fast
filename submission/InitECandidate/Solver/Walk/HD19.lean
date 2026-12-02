import InitECandidate.Solver.Walk.HD18

/-! Literal table after replay chunk 19 (`AddrX.stepX`): new entries in front of `hd18`. -/

set_option autoImplicit false

namespace InitECandidate.Solver.Walk.HChunk
open InitECandidate.Solver.Spec

def hd19 : InitECandidate.Solver.SourceCost.TblState :=
  ([(nm "hdr_u256_field", 25872882997530), (nm "htr_new_payload_request", 828577429258114074837538172958524288647274913346913243819949), (nm "htr_requests", 3862885430843168375488692600854119148736249), (nm "htr_request_list", 763593631679892658699652867226898024900840), (nm "htr_bexit", 7304910655937761511143), (nm "htr_bdep", 7304910656350078371671), (nm "htr_cons", 9739880874766933952870), (nm "htr_wdreq", 7304910656212639418162), (nm "htr_deposit", 7304910656624956278690), (nm "htr_payload", 828577429258114070929735469671650831165737524298821924822079), (nm "htr_list_roots", 2434970218416855581198), (nm "htr_withdrawal", 4869940437933222790473), (nm "decode_host_input", 866996971498708664536), (nm "htr_bytes_list", 2434970218691733488222), (nm "htr_bytes_vector", 2434970218829172441726), (nm "htr_pcontainer", 44917272443705081990428264719629024232038), (nm "htr_pbytes", 44917272443705081990409817975830192587445), (nm "htr_plist_chunks", 44917272443705081990409817975555314680420), (nm "merkleize_progressive", 44917272443705081990409817975417875726905), (nm "merkleize", 2434970218279416627683), (nm "secp256k1_ecrecover", 10208471007628153915153752108362554197392), (nm "secp256k1_recover", 10208471007628153911999358871345904010181), (nm "rlp_word_encoded_len", 66), (nm "rlp_list_header_len", 67), (nm "rlp_bytes_encoded_len", 67), (nm "rlp_encode_list_header", 34359738446), (nm "rlp_encode_word", 34359738445), (nm "rlp_encode_bytes", 171798691955), (nm "rlp_header_len", 66), (nm "rlp_write_header", 34359738445), (nm "rlp_put_be", 34359738378), (nm "rlp_be_len", 65), (nm "u256_to_be_min", 68719476760), (nm "u256_from_be", 34359738381), (nm "ceil_log2", 65), (nm "input_blob", 34359738381)] ++ hd18.1, hd18.2)

end InitECandidate.Solver.Walk.HChunk
