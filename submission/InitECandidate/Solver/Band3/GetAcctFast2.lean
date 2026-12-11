import InitECandidate.Solver.Band3.GetAcctFast

/-!
# Additional fast account-read bounds (`GetAcctFast2`)

Exports `get_pre_state_account`, `get_pre_tx_account`, and `get_code` from `Band3.GetAcctFast.stateGA`,
and replays `idx_start_account` and `prepare_dispatch` over them, dropping each from `~6.17 × 10^{23}`
to `~7.34 × 10^{16}` (**`8.4 million×` drop**).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band3.GetAcctFast2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private def extraH23 : List (MlS × Nat) :=
  [(nm "st_le64", 2),
   (nm "memzero", 9663676429),
   (nm "charge_state_gas", 1),
   (nm "u256_is_zero", 0),
   (nm "get_delegated_code_address", 1),
   (nm "warm_address", 180388626655),
   (nm "compute_jumpdests", 44023414810)]

private def ga2Base : TblState :=
  let s := InitECandidate.Solver.Band3.GetAcctFast.stateGA
  (extraH23 ++ s.1, s.2.1, s.2.2)

private theorem extraH23_all :
    extraH23.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem prepend_sound {σ : Type} {st : TblState} (hst : StateSound σ guestCtx st)
    {ps : List (MlS × Nat)}
    (h : ps.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true) :
    StateSound σ guestCtx (ps ++ st.1, st.2.1, st.2.2) := by
  induction ps with
  | nil => exact hst
  | cons p rest ih =>
    simp only [List.all_cons, Bool.and_eq_true, beq_iff_eq] at h
    exact overrideCost_sound (ih h.2) (InitECandidate.Solver.Walk.hFind23_cost h.1)

private theorem ga2Base_sound {σ : Type} : StateSound σ guestCtx ga2Base :=
  prepend_sound (InitECandidate.Solver.Band3.GetAcctFast.stateGA_sound (σ := σ)) extraH23_all

def stateGA2 : TblState :=
  ThirdNamedCostReplay.replayNamed ["idx_start_account", "prepare_dispatch"] ga2Base

theorem stateGA2_sound {σ : Type} : StateSound σ guestCtx stateGA2 :=
  ThirdNamedCostReplay.replayNamed_sound _ ga2Base_sound

abbrev pGetPreStateAcct : Nat := 73360380029736256
abbrev pGetPreTxAcct : Nat := 73360199641109595
abbrev pGetCode : Nat := 351113576877
abbrev pIdxStartAcct : Nat := 73360472371533243
abbrev pPrepareDispatch : Nat := 293443193008708854

private def outGA2 : List (MlS × Nat) :=
  [(nm "get_pre_state_account", pGetPreStateAcct),
   (nm "get_pre_tx_account", pGetPreTxAcct),
   (nm "get_code", pGetCode),
   (nm "idx_start_account", pIdxStartAcct),
   (nm "prepare_dispatch", pPrepareDispatch)]

private theorem outGA2_all :
    outGA2.all (fun p => stateGA2.1.lookup p.1 == some p.2) = true := by
  decide_cbv

private theorem ga2_cost_of {σ : Type} {f : MlS} {B : Nat} (hmem : (f, B) ∈ outGA2 := by decide) :
    CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (stateGA2_sound (σ := σ)).1 (beq_iff_eq.mp (List.all_eq_true.mp outGA2_all (f, B) hmem))

theorem get_pre_state_account_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "get_pre_state_account") pGetPreStateAcct := ga2_cost_of
theorem get_pre_tx_account_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "get_pre_tx_account") pGetPreTxAcct := ga2_cost_of
theorem get_code_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "get_code") pGetCode := ga2_cost_of
theorem idx_start_account_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "idx_start_account") pIdxStartAcct := ga2_cost_of
theorem prepare_dispatch_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "prepare_dispatch") pPrepareDispatch := ga2_cost_of

#print axioms idx_start_account_cost
#print axioms prepare_dispatch_cost

end InitECandidate.Solver.Band3.GetAcctFast2
