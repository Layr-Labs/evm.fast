import InitECandidate.Solver.Walk.HD23F

/-! Literal table after replay chunk 23G (`AddrX.stepX` over `hd23F`): new entries in front. -/

set_option autoImplicit false

namespace InitECandidate.Solver.Walk.HChunk
open InitECandidate.Solver.Spec

def hd23G : InitECandidate.Solver.SourceCost.TblState :=
  ([(nm "op_smod", 1701411834604692317741148150863824420925), (nm "op_slt", 9663676440), (nm "op_slotnum", 9663676438), (nm "warm_storage_key", 199715979516), (nm "is_warm_storage_key", 63350767694), (nm "op_signextend", 9663676446), (nm "op_shr", 9663676440), (nm "op_shl", 9663676440), (nm "op_sgt", 9663676441), (nm "op_selfdestruct", 7368222208876646064028985301127), (nm "op_selfbalance", 617135823335249854641664), (nm "op_sdiv", 1701411834604692317741148150863824420925), (nm "op_sar", 9663676443), (nm "op_revert", 19327352890), (nm "op_returndatasize", 9663676437), (nm "op_returndatacopy", 28991029328), (nm "op_return", 19327352890), (nm "op_push", 63350767684), (nm "op_prevrandao", 44023414819), (nm "op_pc", 9663676437), (nm "op_origin", 44023414819), (nm "op_or", 9663676438), (nm "op_number", 9663676438), (nm "op_not", 9663676437), (nm "op_mulmod", 5104235503814076953186550964424726806656), (nm "op_mul", 9663676446), (nm "op_mstore8", 19327352892), (nm "op_mstore", 19327352913), (nm "op_msize", 9663676437), (nm "op_mod", 1701411834604692317741148150863824420919), (nm "op_mload", 63350767707), (nm "charge_with_memory", 19327352887), (nm "op_mcopy", 38654705784), (nm "op_lt", 9663676440), (nm "op_log", 424275113743638069393), (nm "op_keccak", 3154393236942562001406), (nm "op_iszero", 9663676439), (nm "op_gt", 9663676441), (nm "op_gasprice", 9663676436), (nm "op_gaslimit", 9663676438), (nm "op_gas", 9663676437), (nm "op_extcodesize", 617135823335825380260047), (nm "op_extcodehash", 617135823335518290097981), (nm "op_extcodecopy", 617135823335854371289368), (nm "op_exp", 350488137410145157173), (nm "op_eq", 9663676440), (nm "stack_push_bool", 9663676434), (nm "op_dupn", 9663676438), (nm "op_dup", 9663676436), (nm "op_div", 1701411834604692317741148150863824420919), (nm "op_delegatecall", 722542636840853059645983982949969662812541354248641632848562884973026899111215653), (nm "op_create2", 722542636840853059645983982949969662812541354248649001070160934582227646736719640)] ++ hd23F.1, hd23F.2)

end InitECandidate.Solver.Walk.HChunk
