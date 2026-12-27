import InitECandidate.Solver.Walk.HFind23

/-!
# Batched `Walk.HChunk.hd23I.1` Lookups for `PtC` (`MemSafe/PtC/HFind23Lit.lean`)

Minimal-import leaf module so `decide_cbv` evaluates `Walk.HChunk.hd23I.1` in a small
environment and `MemSafe/PtC/Eq0.lean` does not re-run it when `PmcLit` changes.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def checkAllLookup (t : List (MlS × Nat)) (ps : List (MlS × Nat)) : Bool :=
  ps.all (fun p => t.lookup p.1 == some p.2)

theorem all_hFind23 : checkAllLookup InitECandidate.Solver.Walk.HChunk.hd23I.1 [(nm "alloc", 2), (nm "calculate_total_blob_gas", 0), (nm "clear_account_preserving_balance", 7368219740333352722054609157026), (nm "fee_mul", 17), (nm "frame_mem_release", 0), (nm "htab_item", 0), (nm "htab_new", 12), (nm "htab_set", 180388626654), (nm "lst_new", 6), (nm "lst_push", 9663676433), (nm "max", 0), (nm "memcpy", 9663676429), (nm "min", 0), (nm "msg_new", 9663676433), (nm "scratch_release", 0), (nm "state_fresh_tx", 107), (nm "te_new", 9663676433), (nm "tx_chain_id", 4), (nm "tx_has_access_list", 0), (nm "tx_is_blob", 0), (nm "tx_is_setcode", 0), (nm "u256_sub", 0)] = true := by
  decide_cbv

end InitECandidate.Solver.MemSafe.PtC
