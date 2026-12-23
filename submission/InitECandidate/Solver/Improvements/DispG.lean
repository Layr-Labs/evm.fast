import InitECandidate.Solver.Improvements.BlsDispatchCost
import InitECandidate.Solver.Improvements.FastPrimitives
import InitECandidate.Solver.MemSafe.Frames.DearG
import InitECandidate.Solver.MemSafe.Stor3.SdCost
import InitECandidate.Solver.Band3.OpSstoreFast
import InitECandidate.Solver.Tight2.BlobTight
import InitECandidate.Solver.Walk.HFind23

/-! # `op_dispatch` with the `start_child` handlers priced under `G`

`op_create`, `op_create2`, `op_call`, `op_callcode`, `op_staticcall`, `op_delegatecall` and `op_selfdestruct` enter
`op_dispatch`'s price through their conditional costs at `PreOpX` (`MemSafe.DearG`); every other
handler keeps its table price, now bounded by `boundR` (the table maximum without those six). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000

namespace InitECandidate.Solver.Improvements.DispG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Band
open AcceptedCostOverrideRules

def dear : List MlS := [nm "op_create", nm "op_create2", nm "op_call", nm "op_callcode",
  nm "op_staticcall", nm "op_delegatecall", nm "op_selfdestruct"]

def odRest : List MlS := BlsCompactDispatch.odTab.filter fun n => !(dear.contains n)

def stateFast : TblState :=
  overrideCost (overrideCost (overrideCost BlsCompactDispatch.state
    (nm "op_log") InitECandidate.Solver.Improvements.FastPrimitives.opLogPFast)
    (nm "op_exp") InitECandidate.Solver.Improvements.FastPrimitives.opExpPFast)
    (nm "op_blobbasefee") InitECandidate.Solver.Tight2.bOpBlobbasefeeTight

theorem stateFast_sound {σ : Type} : StateSound σ guestCtx stateFast :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (BlsCompactDispatch.state_sound (σ := σ))
    InitECandidate.Solver.Improvements.FastPrimitives.op_log_cost_fast)
    InitECandidate.Solver.Improvements.FastPrimitives.op_exp_cost_fast)
    InitECandidate.Solver.Tight2.op_blobbasefee_cost_tight

def boundR : Nat := 20000000000000

def odS : List MlS :=
  [nm "op_stop", nm "op_div", nm "op_sdiv", nm "op_mod", nm "op_smod", nm "op_addmod",
   nm "op_mulmod", nm "op_exp", nm "op_keccak", nm "op_balance", nm "op_extcodesize",
   nm "op_extcodecopy", nm "op_extcodehash", nm "op_selfbalance", nm "op_blobbasefee",
   nm "op_pop", nm "op_jump", nm "op_jumpi", nm "op_jumpdest", nm "op_swap", nm "op_log",
   nm "op_swapn", nm "op_exchange"]

def odH : List MlS := odRest.filter fun n => !(odS.contains n)

def tabLeS (names : List MlS) : Bool := names.all fun n =>
  match stateFast.1.lookup n with
  | some b => Nat.ble b boundR
  | none => false

def tabLeH (names : List MlS) : Bool := names.all fun n =>
  match InitECandidate.Solver.Walk.HChunk.hd23H.1.lookup n with
  | some b => Nat.ble b boundR
  | none => false

theorem tableS_le : tabLeS odS = true := by
  simp only [tabLeS, odS, stateFast, BlsCompactDispatch.state, overrideCost,
    InitECandidate.Solver.Band.DispPrices.state_prices]
  decide +kernel

theorem tableH_le : tabLeH odH = true := by
  decide +kernel

theorem handlerR_cost {σ : Type} {f : MlS} (hf : f ∈ odRest) : CalleeCost σ guestCtx f boundR := by
  by_cases hS : odS.contains f = true
  · have hfS : f ∈ odS := by simpa using hS
    have hall := tableS_le
    unfold tabLeS at hall
    have h := List.all_eq_true.mp hall f hfS
    revert h
    split
    · rename_i price lookup
      intro hle
      exact (calleeCost_of_tbl (stateFast_sound (σ := σ)).1 lookup).mono'
        (Nat.le_of_ble_eq_true hle)
    · intro impossible; cases impossible
  · have hfH : f ∈ odH := List.mem_filter.mpr ⟨hf, by simpa using hS⟩
    have hall := tableH_le
    unfold tabLeH at hall
    have h := List.all_eq_true.mp hall f hfH
    revert h
    split
    · rename_i price lookup
      intro hle
      exact (calleeCost_of_tbl (InitECandidate.Solver.Walk.HChunk.hd23H_sound (σ := σ)).1 lookup).mono'
        (Nat.le_of_ble_eq_true hle)
    · intro impossible; cases impossible

theorem mem_split {f : MlS} (hf : f ∈ BlsCompactDispatch.odTab) : f ∈ odRest ∨ f ∈ dear := by
  by_cases h : dear.contains f = true
  · exact Or.inr (by simpa using h)
  · exact Or.inl (List.mem_filter.mpr ⟨hf, by simpa using h⟩)

theorem create_code : ∃ rs, guestCode (nm "op_create") =
    some ([], (declPair Guest.Software.guestFn_op_create).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_create)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 599) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

theorem create2_code : ∃ rs, guestCode (nm "op_create2") =
    some ([], (declPair Guest.Software.guestFn_op_create2).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_create2)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 600) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

theorem call_code : ∃ rs, guestCode (nm "op_call") =
    some ([], (declPair Guest.Software.guestFn_op_call).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_call)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 603) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

theorem callcode_code : ∃ rs, guestCode (nm "op_callcode") =
    some ([], (declPair Guest.Software.guestFn_op_callcode).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_callcode)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 604) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

theorem delegate_code : ∃ rs, guestCode (nm "op_delegatecall") =
    some ([], (declPair Guest.Software.guestFn_op_delegatecall).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_delegatecall)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 605) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

theorem static_code : ∃ rs, guestCode (nm "op_staticcall") =
    some ([], (declPair Guest.Software.guestFn_op_staticcall).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_staticcall)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 606) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

theorem sd_code : ∃ rs, guestCode (nm "op_selfdestruct") =
    some ([], (declPair Guest.Software.guestFn_op_selfdestruct).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_selfdestruct)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 570) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

open DearG in
/-- The dispatch price with the six `start_child` handlers under `G`. -/
abbrev bOpG : Nat :=
  odCostFactor * (1 + max boundR (max Band3.oslBFast (max Band3.ossBFast (max bCreateG (max bCreate2G
    (max bCallG (max bCallcodeG (max bStaticG (max bDelegateG Stor3.bSdG)))))))))

open DearG in
theorem dispatch_costG {σ : Type} {M : Nat} (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) bOpG := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have staged := Dn.staged_of_tv (σ := σ) Dn.vty_tVAL Dn.nval_tVAL
  have hGSO := St2.gsoSumm_of_wgs (Dn.csumm_wgs_Fin staged Dn.cfg_hWSz Dn.cfg_hWS4)
  have hsl := Band3.osl_condCost_fast (σ := σ) (M := M) Dn.cfg_hGT
  have hss := Band3.oss_condCost_fast (σ := σ) (M := M) Dn.cfg_hGT hGSO
  let Pf : List (ValueHOL 64) → State σ → Prop := fun _ s =>
    ∃ Γ p, G guestC Hooks.guestHooksR Γ s ∧ ptrsOf s = some p ∧ PreOpX guestC tEV tCK GP GR M [] s Γ
  have hf : ∀ f ∈ odNames, Inv.CalleeCostP σ guestCtx f Pf (max boundR (max Band3.oslBFast
      (max Band3.ossBFast (max bCreateG (max bCreate2G (max bCallG (max bCallcodeG
        (max bStaticG (max bDelegateG Stor3.bSdG))))))))) := by
    intro f hf
    simp only [odNames, List.mem_cons] at hf
    rcases hf with rfl | rfl | hf
    · obtain ⟨rs, hc⟩ := sload_code
      exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl hsl).mono (by omega)
    · obtain ⟨rs, hc⟩ := sstore_code
      exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl hss).mono (by omega)
    · rcases mem_split hf with h | h
      · exact (Inv.calleeCostP_of_calleeCost (handlerR_cost h)).mono (by omega)
      · simp only [dear, List.mem_cons, List.not_mem_nil, or_false] at h
        rcases h with rfl | rfl | rfl | rfl | rfl | rfl | rfl
        · obtain ⟨rs, hc⟩ := create_code
          exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl (create_g hM)).mono (by omega)
        · obtain ⟨rs, hc⟩ := create2_code
          exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl (create2_g hM)).mono (by omega)
        · obtain ⟨rs, hc⟩ := call_code
          exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl (call_g hM)).mono (by omega)
        · obtain ⟨rs, hc⟩ := callcode_code
          exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl (callcode_g hM)).mono (by omega)
        · obtain ⟨rs, hc⟩ := static_code
          exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl (static_g hM)).mono (by omega)
        · obtain ⟨rs, hc⟩ := delegate_code
          exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl (delegate_g hM)).mono (by omega)
        · obtain ⟨rs, hc⟩ := sd_code
          exact (condCost_nil (by rw [guestCtx_code]; exact hc) rfl
            (Stor3.op_selfdestruct_condCost (by omega))).mono (by omega)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rs', hc⟩ := od_code
  obtain rfl := lookupCode_body hc hl
  refine (dcost_one hf ?_ odBody od_dchk).mono (by simp [odCostFactor])
  rintro s ⟨-, Γ, p, hG, hp, -, hpre⟩ vs' callee'
  exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, by rw [ptrsOf_congr rfl]; exact hp,
    preOpX_entry callee' hpre⟩

end InitECandidate.Solver.Improvements.DispG

#eval ("DispG.bOpG", InitECandidate.Solver.Improvements.DispG.bOpG)
#print axioms InitECandidate.Solver.Improvements.DispG.dispatch_costG
