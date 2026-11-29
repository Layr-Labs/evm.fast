import InitECandidate.Solver.Tight.Step

/-! Literal table after replay chunk 2 (entries in front of `Tight.primBase`). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk
open InitECandidate.Solver.Spec

def d2 : InitECandidate.Solver.SourceCost.TblState :=
  InitECandidate.Solver.Tight.mk
    [(nm "htab_new_leaf", 549755814047), (nm "htab_new_internal", 412316860538), (nm "htab_new_node", 412316860537), (nm "htab_grow", 412316860536), (nm "access_gas_cost", 18446744211148505129), (nm "is_warm_address", 18446744211148505128), (nm "htab_has", 18446744211148505127), (nm "_node_rlp_finish", 58188284756156983267598093434884102029907), (nm "rlp_encode_bytes", 36893488284858056746), (nm "node_write_ref", 3154393237291528094223), (nm "node_hash_cached", 3154393236879211233694), (nm "_mpt_insert_node", 50216814444310075070339398204542921812486968624456520433986), (nm "_split_extension", 137438953522), (nm "_insert_into_leaf", 18446744348587458654), (nm "_delete_ext_finish", 274877907031), (nm "_resolve_step", 324518554007900293377574817509878), (nm "nodedb_lookup", 18446744211148505128), (nm "htab_get", 18446744211148505127), (nm "_decode_step", 1137082589628294307964357791755911), (nm "rlp_list_to_slices", 163526927604611874575981926684910), (nm "rlp_item_total_unchecked", 68719476758), (nm "rlp_decode_fully", 324518554007881846633363669004744), (nm "rlp_item", 324518554007881846633363669004742), (nm "rlp_list_count", 162259277003940923316647474763986), (nm "rlp_item_total", 4722366486717935911616), (nm "rlp_validate_items", 4722366486649216434846), (nm "_rlp_validate_items_body", 4722366486649216434842), (nm "rlp_item_header", 68719476768), (nm "_create_branch_from_two_leaves", 137438953521), (nm "node_new_branch", 137438953512), (nm "_collapse_branch", 18446744348587458660), (nm "nibbles_concat", 274877907021)]
    [nm "access_gas_cost", nm "is_warm_address", nm "htab_has", nm "rlp_encode_bytes", nm "nodedb_lookup", nm "htab_get"]
    []

end InitECandidate.Solver.Tight.Chunk
