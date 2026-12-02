import InitECandidate.Solver.Walk.HBase23b

/-! Literal table after replay chunk 23B (`AddrX.stepX` over `hd23b`): new entries in front. -/

set_option autoImplicit false

namespace InitECandidate.Solver.Walk.HChunk
open InitECandidate.Solver.Spec

def hd23B : InitECandidate.Solver.SourceCost.TblState :=
  ([(nm "htab_keys", 178263365933795920700780838930), (nm "add_touched_account", 224412041539), (nm "add_storage_write", 18446744532197311086), (nm "add_storage_read", 404800668194), (nm "add_nonce_change", 18446744307785269590), (nm "add_code_change", 18446744307785269591), (nm "add_balance_change", 18446744307785269591), (nm "lst_upsert_idx", 18446744083373228051), (nm "lst_push", 9663676433), (nm "bal_ensure_account", 224412041538), (nm "acct_copy", 9663676433), (nm "account_exists_and_is_empty", 617135823335249854641654), (nm "acct_is_empty", 9663676431), (nm "account_exists", 617135823335240190965222), (nm "account_deployable", 1234271646670138932030001), (nm "get_account", 617135823335240190965227), (nm "get_account_optional", 617135823335240190965221), (nm "get_pre_state_account_optional", 617135823335015778923732), (nm "account_has_storage", 617135823334889077388342), (nm "ws_account_has_storage", 617135823334620641932019), (nm "ws_storage_root_of", 617135823334610978255588), (nm "ws_get_account_optional", 617135823334610978255587), (nm "decode_account_from_leaf", 36893631059234687650), (nm "record_pre_state_read", 180388626655), (nm "access_gas_cost", 44023414834), (nm "is_warm_address", 44023414833), (nm "htab_has", 44023414832), (nm "_node_rlp_finish", 58188284749085869761816495498689706459913), (nm "rlp_encode_bytes", 44023414876), (nm "node_write_ref", 3154393236908202262986), (nm "_split_extension", 9663676443), (nm "_insert_into_leaf", 18446744093036904496), (nm "_delete_ext_finish", 19327352873), (nm "_resolve_step", 25882546673987), (nm "nodedb_lookup", 44023414833), (nm "htab_get", 44023414832), (nm "_decode_step", 91303488542894), (nm "_create_branch_from_two_leaves", 9663676442), (nm "node_new_branch", 9663676433), (nm "_collapse_branch", 18446744093036904502), (nm "nibbles_concat", 19327352863)] ++ hd23b.1, hd23b.2)

end InitECandidate.Solver.Walk.HChunk
