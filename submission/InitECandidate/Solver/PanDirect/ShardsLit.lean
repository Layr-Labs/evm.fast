import InitECandidate.Solver.Band7.Ch

/-!
# Batched `Shards.finalState.1` + `Band7.tbL` Lookups (`PanDirect/ShardsLit.lean`)

Minimal-import leaf module so `decide_cbv` evaluates `Shards.finalState.1` once in a
small environment, and `PanDirect.GuestKProof` never re-runs `decide_cbv` when
downstream bounds change.
-/

namespace InitECandidate.Solver.PanDirect

open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

private def checkAllShards (tL tS : List (MlS × Nat))
    (psX psN : List (MlS × Nat)) : Bool :=
  psX.all (fun p => (match tL.lookup p.1 with | some B => some B | none => tS.lookup p.1) == some p.2) &&
  psN.all (fun p => (tS.lookup p.1).getD 0 == p.2)

private theorem all_shards :
    checkAllShards InitECandidate.Solver.Band7.tbL Shards.finalState.1
      [(nm "htab_copy", 38654705732), (nm "htab_new", 12), (nm "alloc", 2),
       (nm "htab_set", 180388626654), (nm "ws_storage_root_of", 4580463078302),
       (nm "htab_has", 44023414832), (nm "htab_item", 0),
       (nm "u256_is_zero", 0), (nm "u256_to_be_min", 72)]
      [(nm "mem_init", 0), (nm "sha256_init", 6), (nm "keccak_init", 9), (nm "ssz_init", 9),
       (nm "u256_ws_init", 3), (nm "secp256k1_init", 0), (nm "bn254_init", 6),
       (nm "bls_precompiles_init", 8), (nm "ripemd160_init", 12), (nm "blake2_init", 9),
       (nm "header_init", 73786976294838206472), (nm "fork_init", 166020696663385964671),
       (nm "serialize_result", 73786976294838206472), (nm "output_write", 18446744073709551617),
       (nm "alloc", 2), (nm "decode_host_input", 885443715538058477776),
       (nm "memzero", 73786976294838206468)] = true := by
  decide_cbv

theorem all_tbX :
    [(nm "htab_copy", 38654705732), (nm "htab_new", 12), (nm "alloc", 2),
     (nm "htab_set", 180388626654), (nm "ws_storage_root_of", 4580463078302),
     (nm "htab_has", 44023414832), (nm "htab_item", 0),
     (nm "u256_is_zero", 0), (nm "u256_to_be_min", 72)].all
      (fun p => (match InitECandidate.Solver.Band7.tbL.lookup p.1 with
        | some B => some B | none => Shards.finalState.1.lookup p.1) == some p.2) = true :=
  (Bool.and_eq_true _ _ |>.mp all_shards).1

theorem all_tbN :
    [(nm "mem_init", 0), (nm "sha256_init", 6), (nm "keccak_init", 9), (nm "ssz_init", 9),
     (nm "u256_ws_init", 3), (nm "secp256k1_init", 0), (nm "bn254_init", 6),
     (nm "bls_precompiles_init", 8), (nm "ripemd160_init", 12), (nm "blake2_init", 9),
     (nm "header_init", 73786976294838206472), (nm "fork_init", 166020696663385964671),
     (nm "serialize_result", 73786976294838206472), (nm "output_write", 18446744073709551617),
     (nm "alloc", 2), (nm "decode_host_input", 885443715538058477776),
     (nm "memzero", 73786976294838206468)].all
      (fun p => (Shards.finalState.1.lookup p.1).getD 0 == p.2) = true :=
  (Bool.and_eq_true _ _ |>.mp all_shards).2

theorem tb_of_tbX {f : MlS} {v : Nat}
    (h1 : f ≠ nm "mpt_set") (h2 : f ≠ nm "mpt_root") (h3 : f ≠ nm "mpt_from_witness")
    (hl : InitECandidate.Solver.Band7.tbX f = some v) :
    InitECandidate.Solver.Band7.tb f = v := by
  simp only [InitECandidate.Solver.Band7.tb, if_neg h1, if_neg h2, if_neg h3, hl, Option.getD]

end InitECandidate.Solver.PanDirect
