import InitECandidate.Solver.Band3.WsShort
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Walk.HtabSet3
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay

/-!
# Fast account-read and account-opcode bounds via `Band3.gao_cost` (`GetAcctFast`)

Replays `ws_account_has_storage`, `get_account_optional`, `get_account`, `ext_code_of`,
`is_account_alive`, `account_deployable`, `calculate_delegation_cost`, and the five
account-reading EVM opcodes (`op_balance`, `op_selfbalance`, `op_extcodehash`,
`op_extcodesize`, `op_extcodecopy`) over `Band3.gao_cost` (`ws_get_account_optional ≤ 7.34 × 10^16`)
and `Band3.root_cost` (`ws_storage_root_of ≤ 7.34 × 10^16`), dropping all of them by **`8.4 million×`**
from `6.17 × 10^23` to `~7.34 × 10^16`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band3.GetAcctFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private def seedGA : TblState :=
  ([(nm "ws_get_account_optional", Band3.gaoP),
    (nm "ws_storage_root_of", Band3.rootP),
    (nm "htab_set", 180388626654),
    (nm "memeq", 9663676429),
    (nm "htab_get", 44023414832),
    (nm "record_pre_state_read", 180388626655),
    (nm "acct_empty", 4),
    (nm "sk_make", 19327352860),
    (nm "ws_get_code", 53687091264),
    (nm "acct_is_empty", 9663676431),
    (nm "is_valid_delegation", 0),
    (nm "alloc", 2),
    (nm "memcpy", 9663676429),
    (nm "is_warm_address", 44023414833),
    (nm "stack_pop", 0),
    (nm "to_address_masked", 9),
    (nm "access_gas_cost", 44023414834),
    (nm "charge_gas", 0),
    (nm "warm_after_charge", 180388626656),
    (nm "stack_push", 9663676433),
    (nm "pc_add", 0),
    (nm "u256_from_be", 34359738381),
    (nm "stack_push_word", 9663676434),
    (nm "sat_word", 0),
    (nm "words_of", 2),
    (nm "extend_memory_cost1", 20),
    (nm "add_sat", 0),
    (nm "extend_memory", 19327352863),
    (nm "buffer_read", 19327352860)], [], [])

private def seedH23Pairs : List (MlS × Nat) :=
  [(nm "memeq", 9663676429),
   (nm "htab_get", 44023414832),
   (nm "record_pre_state_read", 180388626655),
   (nm "acct_empty", 4),
   (nm "sk_make", 19327352860),
   (nm "ws_get_code", 53687091264),
   (nm "acct_is_empty", 9663676431),
   (nm "is_valid_delegation", 0),
   (nm "alloc", 2),
   (nm "memcpy", 9663676429),
   (nm "is_warm_address", 44023414833),
   (nm "stack_pop", 0),
   (nm "to_address_masked", 9),
   (nm "access_gas_cost", 44023414834),
   (nm "charge_gas", 0),
   (nm "warm_after_charge", 180388626656),
   (nm "stack_push", 9663676433),
   (nm "pc_add", 0),
   (nm "u256_from_be", 34359738381),
   (nm "stack_push_word", 9663676434),
   (nm "sat_word", 0),
   (nm "words_of", 2),
   (nm "extend_memory_cost1", 20),
   (nm "add_sat", 0),
   (nm "extend_memory", 19327352863),
   (nm "buffer_read", 19327352860)]

private theorem seedH23_all :
    seedH23Pairs.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem tblSound_of_all {σ : Type} {ps : List (MlS × Nat)}
    (h : ps.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true) :
    StateSound σ guestCtx (ps, [], []) := by
  induction ps with
  | nil => exact stateSound_empty
  | cons p rest ih =>
    simp only [List.all_cons, Bool.and_eq_true, beq_iff_eq] at h
    exact overrideCost_sound (ih h.2) (InitECandidate.Solver.Walk.hFind23_cost h.1)

private theorem seedGA_sound {σ : Type} : StateSound σ guestCtx seedGA := by
  change StateSound σ guestCtx
    (overrideCost (overrideCost (overrideCost (seedH23Pairs, [], [])
      (nm "htab_set") 180388626654)
      (nm "ws_storage_root_of") Band3.rootP)
      (nm "ws_get_account_optional") Band3.gaoP)
  exact overrideCost_sound
    (overrideCost_sound
      (overrideCost_sound (tblSound_of_all seedH23_all) (InitECandidate.Solver.Walk.hs_cost3 (σ := σ)))
      (Band3.root_cost (σ := σ)))
    (Band3.gao_cost (σ := σ))

def namesGA : List String :=
  ["ws_account_has_storage", "account_has_storage",
   "get_pre_state_account_optional", "get_account_optional", "get_account",
   "get_pre_state_account", "get_pre_tx_account",
   "get_code", "ext_code_of",
   "account_exists", "account_exists_and_is_empty", "is_account_alive", "account_deployable",
   "calculate_delegation_cost",
   "op_balance", "op_selfbalance", "op_extcodehash", "op_extcodesize", "op_extcodecopy"]

def stateGA : TblState :=
  ThirdNamedCostReplay.replayNamed namesGA seedGA

theorem stateGA_sound {σ : Type} : StateSound σ guestCtx stateGA :=
  ThirdNamedCostReplay.replayNamed_sound namesGA seedGA_sound

abbrev pGetPreStateAcctOpt : Nat := 73360380029736250
abbrev pGetAcctOpt : Nat := 73360604441777739
abbrev pGetAcct : Nat := 73360604441777745
abbrev pExtCodeOf : Nat := 73360955555354624
abbrev pAcctExists : Nat := 73360604441777740
abbrev pAcctExistsEmpty : Nat := 73360614105454172
abbrev pIsAcctAlive : Nat := 73360614105454172
abbrev pAcctDeployable : Nat := 146720867433655037
abbrev pCalcDelegCost : Nat := 73361009242445893
abbrev pOpBalance : Nat := 73360838517495685
abbrev pOpSelfbalance : Nat := 73360614105454182
abbrev pOpExtcodehash : Nat := 73360882540910499
abbrev pOpExtcodesize : Nat := 73361189631072565
abbrev pOpExtcodecopy : Nat := 73361218622101886

private def outGA : List (MlS × Nat) :=
  [(nm "get_pre_state_account_optional", pGetPreStateAcctOpt),
   (nm "get_account_optional", pGetAcctOpt),
   (nm "get_account", pGetAcct),
   (nm "ext_code_of", pExtCodeOf),
   (nm "account_exists", pAcctExists),
   (nm "account_exists_and_is_empty", pAcctExistsEmpty),
   (nm "is_account_alive", pIsAcctAlive),
   (nm "account_deployable", pAcctDeployable),
   (nm "calculate_delegation_cost", pCalcDelegCost),
   (nm "op_balance", pOpBalance),
   (nm "op_selfbalance", pOpSelfbalance),
   (nm "op_extcodehash", pOpExtcodehash),
   (nm "op_extcodesize", pOpExtcodesize),
   (nm "op_extcodecopy", pOpExtcodecopy)]

private theorem outGA_all :
    outGA.all (fun p => stateGA.1.lookup p.1 == some p.2) = true := by
  decide_cbv

private theorem ga_cost_of {σ : Type} {f : MlS} {B : Nat} (hmem : (f, B) ∈ outGA := by decide) :
    CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (stateGA_sound (σ := σ)).1 (beq_iff_eq.mp (List.all_eq_true.mp outGA_all (f, B) hmem))

theorem get_pre_state_account_optional_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "get_pre_state_account_optional") pGetPreStateAcctOpt := ga_cost_of
theorem get_account_optional_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "get_account_optional") pGetAcctOpt := ga_cost_of
theorem get_account_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "get_account") pGetAcct := ga_cost_of
theorem ext_code_of_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "ext_code_of") pExtCodeOf := ga_cost_of
theorem account_exists_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "account_exists") pAcctExists := ga_cost_of
theorem account_exists_and_is_empty_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "account_exists_and_is_empty") pAcctExistsEmpty := ga_cost_of
theorem is_account_alive_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "is_account_alive") pIsAcctAlive := ga_cost_of
theorem account_deployable_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "account_deployable") pAcctDeployable := ga_cost_of
theorem calculate_delegation_cost_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "calculate_delegation_cost") pCalcDelegCost := ga_cost_of
theorem op_balance_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "op_balance") pOpBalance := ga_cost_of
theorem op_selfbalance_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "op_selfbalance") pOpSelfbalance := ga_cost_of
theorem op_extcodehash_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "op_extcodehash") pOpExtcodehash := ga_cost_of
theorem op_extcodesize_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "op_extcodesize") pOpExtcodesize := ga_cost_of
theorem op_extcodecopy_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "op_extcodecopy") pOpExtcodecopy := ga_cost_of

#print axioms get_account_cost
#print axioms op_extcodecopy_cost

end InitECandidate.Solver.Band3.GetAcctFast
