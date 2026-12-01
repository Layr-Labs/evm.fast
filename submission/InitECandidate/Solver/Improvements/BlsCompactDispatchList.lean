import InitECandidate.Solver.Divm.OpsReplay
import InitECandidate.Solver.Divm.MulmodReplay
import InitECandidate.Solver.Divm.Blob
import InitECandidate.Solver.Improvements.CompactSelfdestruct
import InitECandidate.Solver.Improvements.BlsSmallOpCall
import InitECandidate.Solver.Improvements.BlsSmallOpCallcode
import InitECandidate.Solver.Improvements.BlsSmallOpCreate
import InitECandidate.Solver.Improvements.BlsSmallOpCreate2
import InitECandidate.Solver.Improvements.BlsSmallOpDelegatecall
import InitECandidate.Solver.Improvements.BlsSmallOpStaticcall
import InitECandidate.Solver.Improvements.BlsSmallStart
import InitECandidate.Solver.Band.DispPrices
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Tight.Find
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactDispatch
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
def state : TblState := overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (ThirdCombinedSmallCryptoTable.state) (nm "op_call") 31916575955754664138092925942130867550) (nm "op_callcode") 31914465317503164845052340159348460575) (nm "op_create") 31923072665087259165226707394174426858) (nm "op_create2") 31920962026835762897452150249514299282) (nm "op_delegatecall") 31912354679251665552011754514005007105) (nm "op_staticcall") 31912354679251665552011754514005007105) (nm "op_blobbasefee") 3248354680590797967637853767518) (nm "op_selfdestruct") 10717985835590440375012780977570839) (nm "op_selfbalance") 2110638251499293040585782782406982) (nm "op_balance") 2110638251499293040591211621071388) (nm "op_extcodehash") 2110638251499311487335422769576521) (nm "op_extcodesize") 2110638251499293040599664116713485) (nm "op_extcodecopy") 2110638251499293040600076433574043) (nm "op_mulmod") 2600990914942802594978) (nm "op_div") 313532613568) (nm "op_sdiv") 313532613574) (nm "op_mod") 313532613568) (nm "op_smod") 313532613574) (nm "op_addmod") 1586419990751338301386) (nm "op_keccak") 3172839981365237645883) (nm "op_tstore") 8452495642133

theorem state_sound {σ : Type} : StateSound σ guestCtx state := overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (ThirdCombinedSmallCryptoTable.sound) BlsCompactOpCall.op_cost) BlsCompactOpCallcode.op_cost) BlsCompactOpCreate.op_cost) BlsCompactOpCreate2.op_cost) BlsCompactOpDelegatecall.op_cost) BlsCompactOpStaticcall.op_cost) InitECandidate.Solver.Divm.Blob.op_blobbasefee_cost) CompactSelfdestruct.cost) (InitECandidate.Solver.Walk.hFind_cost (f := nm "op_selfbalance") (B := 2110638251499293040585782782406982) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "op_balance") (B := 2110638251499293040591211621071388) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "op_extcodehash") (B := 2110638251499311487335422769576521) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "op_extcodesize") (B := 2110638251499293040599664116713485) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "op_extcodecopy") (B := 2110638251499293040600076433574043) (by decide_cbv))) InitECandidate.Solver.MulmodB.opmm_cost) InitECandidate.Solver.OpsR.o_div_cost) InitECandidate.Solver.OpsR.o_sdiv_cost) InitECandidate.Solver.OpsR.o_mod_cost) InitECandidate.Solver.OpsR.o_smod_cost) InitECandidate.Solver.OpsR.o_addmod_cost) (InitECandidate.Solver.Walk.hFind_cost (f := nm "op_keccak") (B := 3172839981365237645883) (by decide_cbv))) (InitECandidate.Solver.Walk.hFind_cost (f := nm "op_tstore") (B := 8452495642133) (by decide_cbv))

def odTab : List MlS := [nm "op_stop", nm "op_add", nm "op_mul", nm "op_sub", nm "op_div",
  nm "op_sdiv", nm "op_mod", nm "op_smod", nm "op_addmod", nm "op_mulmod", nm "op_exp",
  nm "op_signextend", nm "op_lt", nm "op_gt", nm "op_slt", nm "op_sgt", nm "op_eq", nm "op_iszero",
  nm "op_and", nm "op_or", nm "op_xor", nm "op_not", nm "op_byte", nm "op_shl", nm "op_shr",
  nm "op_sar", nm "op_clz", nm "op_keccak", nm "op_address", nm "op_balance", nm "op_origin",
  nm "op_caller", nm "op_callvalue", nm "op_calldataload", nm "op_calldatasize",
  nm "op_calldatacopy", nm "op_codesize", nm "op_codecopy", nm "op_gasprice", nm "op_extcodesize",
  nm "op_extcodecopy", nm "op_returndatasize", nm "op_returndatacopy", nm "op_extcodehash",
  nm "op_blockhash", nm "op_coinbase", nm "op_timestamp", nm "op_number", nm "op_prevrandao",
  nm "op_gaslimit", nm "op_chainid", nm "op_selfbalance", nm "op_basefee", nm "op_blobhash",
  nm "op_blobbasefee", nm "op_slotnum", nm "op_pop", nm "op_mload", nm "op_mstore",
  nm "op_mstore8", nm "op_jump", nm "op_jumpi", nm "op_pc", nm "op_msize", nm "op_gas",
  nm "op_jumpdest", nm "op_tload", nm "op_tstore", nm "op_mcopy", nm "op_push", nm "op_dup",
  nm "op_swap", nm "op_log", nm "op_dupn", nm "op_swapn", nm "op_exchange", nm "op_create",
  nm "op_call", nm "op_callcode", nm "op_return", nm "op_delegatecall", nm "op_create2",
  nm "op_staticcall", nm "op_revert", nm "op_selfdestruct"]

def bound : Nat := 31923072665087259165226707394174426858
def tabLe (names : List MlS) : Bool := names.all fun n => match state.1.lookup n with
  | some b => Nat.ble b bound
  | none => false

theorem table_le : tabLe odTab = true := by
  simp only [tabLe, state, overrideCost, InitECandidate.Solver.Band.DispPrices.state_prices]
  decide +kernel

theorem handler_cost {σ : Type} {f : MlS} (hf : f ∈ odTab) :
    CalleeCost σ guestCtx f bound := by
  have hall := table_le
  unfold tabLe at hall
  have h := List.all_eq_true.mp hall f hf
  revert h
  split
  · rename_i price lookup
    intro hle
    exact (calleeCost_of_tbl (state_sound (σ := σ)).1 lookup).mono' (Nat.le_of_ble_eq_true hle)
  · intro impossible
    cases impossible
#print axioms handler_cost
end BlsCompactDispatch
