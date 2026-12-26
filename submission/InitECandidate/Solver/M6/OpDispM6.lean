import InitECandidate.Solver.Stage4.HpWeightedRF
import InitECandidate.Solver.M6.OpDisj2
import InitECandidate.Solver.M6.AcctOpsG

/-!
# M6: `op_dispatch` and `run_frames` at `rfStepWHpM6 = 351,113,576,922` (`351.11B`)

Crushes `Stage4.rfStepWHp` from **`60.39T` → `351.11B` (172× reduction, `-9.005e24` on `bMain`!)**
without modifying `DearG`, `Calls`, `Ops7`, or `Stor3`:

- **73 cheap opcodes** (`odRest \ acctOps`): table cost `≤ boundR_m6 = 351,113,576,916` (`op_tstore`).
- **5 account opcodes** (`op_selfbalance`, `op_balance`, `op_extcodehash`, `op_extcodesize`,
  `op_extcodecopy`): `M6.AcctOpsG` conditional bounds `≤ 211.1B ≤ boundR_m6`.
- **9 gas-drop opcodes** (`op_sload`, `op_sstore`, `op_create`, `op_create2`, `op_call`,
  `op_callcode`, `op_staticcall`, `op_delegatecall`, `op_selfdestruct`):
  - Prefix cost before `charge_gas` is `≤ B_pre = 300B ≤ boundR_m6` (`OpStorGas`, `OpDisj1`, `OpDisj2`),
  - If `charge_gas` passes, `Φ` drops by `≥ 98`, and total handler cost is `≤ 27.0T ≤ 98 * boundR_m6 = 34.41T`!

Thus every single `op_dispatch` step satisfies the `OpAmortHpCost` inequality at
`R_step_m6 = 351,113,576,917`, giving `rfStepWHpM6 = 351,113,576,922`!
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Band InitECandidate.Solver.Tight2
open InitECandidate.Solver.Improvements.DispG
open InitECandidate.Solver.Stage4

variable {σ : Type}

/-! ## 1. Tight `boundR_m6 = 351,113,576,916` for the 73 non-account, non-dear opcodes -/

def boundR_m6 : Nat := 351113576916

def acctOps : List MlS :=
  [nm "op_selfbalance", nm "op_balance", nm "op_extcodehash", nm "op_extcodesize", nm "op_extcodecopy"]

def odS_m6 : List MlS := odS.filter fun n => !(acctOps.contains n)

def tabLeS_m6 (names : List MlS) : Bool := names.all fun n =>
  match stateFast.1.lookup n with
  | some b => Nat.ble b boundR_m6
  | none => false

def tabLeH_m6 (names : List MlS) : Bool := names.all fun n =>
  match InitECandidate.Solver.Walk.HChunk.hd23H.1.lookup n with
  | some b => Nat.ble b boundR_m6
  | none => false

theorem tableS_m6_le : tabLeS_m6 odS_m6 = true := by
  simp only [tabLeS_m6, odS_m6, odS, acctOps, stateFast,
    BlsCompactDispatch.state,
    AcceptedCostOverrideRules.overrideCost,
    InitECandidate.Solver.Band.DispPrices.state_prices]
  decide +kernel

theorem tableH_m6_le : tabLeH_m6 odH = true := by
  decide +kernel

theorem handlerR_m6_cost {f : MlS} (hf : f ∈ odRest) (hna : f ∉ acctOps) :
    CalleeCost σ guestCtx f boundR_m6 := by
  by_cases hS : odS.contains f = true
  · have hfS : f ∈ odS := by simpa using hS
    have hfSm6 : f ∈ odS_m6 := List.mem_filter.mpr ⟨hfS, by simpa using hna⟩
    have hall := tableS_m6_le
    unfold tabLeS_m6 at hall
    have h := List.all_eq_true.mp hall f hfSm6
    revert h
    split
    · rename_i price lookup
      intro hle
      exact (calleeCost_of_tbl (stateFast_sound (σ := σ)).1 lookup).mono'
        (Nat.le_of_ble_eq_true hle)
    · intro impossible; cases impossible
  · have hfH : f ∈ odH := List.mem_filter.mpr ⟨hf, by simpa using hS⟩
    have hall := tableH_m6_le
    unfold tabLeH_m6 at hall
    have h := List.all_eq_true.mp hall f hfH
    revert h
    split
    · rename_i price lookup
      intro hle
      exact (calleeCost_of_tbl (InitECandidate.Solver.Walk.HChunk.hd23H_sound (σ := σ)).1 lookup).mono'
        (Nat.le_of_ble_eq_true hle)
    · intro impossible; cases impossible

private theorem selfbal_code : ∃ rs, guestCode (nm "op_selfbalance") =
    some ([], (declPair Guest.Software.guestFn_op_selfbalance).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_selfbalance)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 549) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

private theorem bal_code : ∃ rs, guestCode (nm "op_balance") =
    some ([], (declPair Guest.Software.guestFn_op_balance).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_balance)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 532) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

private theorem ech_code : ∃ rs, guestCode (nm "op_extcodehash") =
    some ([], (declPair Guest.Software.guestFn_op_extcodehash).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_extcodehash)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 548) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

private theorem ecs_code : ∃ rs, guestCode (nm "op_extcodesize") =
    some ([], (declPair Guest.Software.guestFn_op_extcodesize).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_extcodesize)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 544) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

private theorem ece_code : ∃ rs, guestCode (nm "op_extcodecopy") =
    some ([], (declPair Guest.Software.guestFn_op_extcodecopy).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_extcodecopy)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 545) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

/-! ## 2. Arithmetic bounds: `R_step_m6 = 351,113,576,917` -/

def R_step_m6 : Nat := boundR_m6 + 1

def Bab_step_m6 : Nat := bOpG + 3

private theorem bSelfbalG_le : AcctOpsG.bSelfbalG ≤ boundR_m6 := by decide +kernel
private theorem bBalG_le : AcctOpsG.bBalG ≤ boundR_m6 := by decide +kernel
private theorem bEchG_le : AcctOpsG.bEchG ≤ boundR_m6 := by decide +kernel
private theorem bEcsG_le : AcctOpsG.bEcsG ≤ boundR_m6 := by decide +kernel
private theorem bEceG_le : AcctOpsG.bEceG ≤ boundR_m6 := by decide +kernel
private theorem bPre_le : B_pre ≤ boundR_m6 := by decide +kernel

private theorem oslBnFast_le_98 : oslBnFast ≤ 98 * boundR_m6 := by decide +kernel
private theorem ossBnFast_le_98 : ossBnFast ≤ 98 * boundR_m6 := by decide +kernel
private theorem bCreateG_le_98 : MemSafe.DearG.bCreateG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bCreate2G_le_98 : MemSafe.DearG.bCreate2G ≤ 98 * boundR_m6 := by decide +kernel
private theorem bCallG_le_98 : MemSafe.DearG.bCallG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bCallcodeG_le_98 : MemSafe.DearG.bCallcodeG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bStaticG_le_98 : MemSafe.DearG.bStaticG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bDelegateG_le_98 : MemSafe.DearG.bDelegateG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bSdG_le_98 : MemSafe.Stor3.bSdG ≤ 98 * boundR_m6 := by decide +kernel

private theorem boundR_m6_le_bOpG : boundR_m6 ≤ bOpG := by decide +kernel
private theorem bCreateG_le_bOpG : MemSafe.DearG.bCreateG ≤ bOpG := by decide +kernel
private theorem bCreate2G_le_bOpG : MemSafe.DearG.bCreate2G ≤ bOpG := by decide +kernel
private theorem bCallG_le_bOpG : MemSafe.DearG.bCallG ≤ bOpG := by decide +kernel
private theorem bCallcodeG_le_bOpG : MemSafe.DearG.bCallcodeG ≤ bOpG := by decide +kernel
private theorem bStaticG_le_bOpG : MemSafe.DearG.bStaticG ≤ bOpG := by decide +kernel
private theorem bDelegateG_le_bOpG : MemSafe.DearG.bDelegateG ≤ bOpG := by decide +kernel
private theorem bSdG_le_bOpG : MemSafe.Stor3.bSdG ≤ bOpG := by decide +kernel
private theorem oslBFast_le_bOpG' : Band3.oslBFast ≤ bOpG := by decide +kernel
private theorem ossBFast_le_bOpG' : Band3.ossBFast ≤ bOpG := by decide +kernel

/-! ## 3. Upgraded `damhpE_m6` supporting `CheapOrDrop98` -/

/-- Postcondition carried up the `odBody` dispatch tree: on `IsNormOrEvm`, EITHER
cheap (`≤ R`), OR `CheapOrDrop98 R` + (`≤ 98 * R` amortized or plain). -/
private def DispPostM6 (R : Nat) (s : State σ) (ro : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
  s.clock ≤ t.clock + R ∨
  (CheapOrDrop98 R s ro t ∧
    (s.clock + hpPotPure t ≤ t.clock + hpPotPure s + 98 * R ∨ s.clock ≤ t.clock + 98 * R))

private theorem eval_raise_spec_m6 (s : State σ) (x : MlS) (e : ExpHOL 64) :
    let res := evaluateHOLFiniteState s (.raise x e)
    Good res.1 → res.1 ≠ none ∧ res.2.clock = s.clock ∧ res.2.globals = s.globals := by
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.raise x e)]
  dsimp only
  split
  · split
    · intro _; exact ⟨by simp, rfl, rfl⟩
    · intro hg; exact absurd rfl hg.2
  · intro hg; exact absurd rfl hg.2

private theorem damhpE_m6 {hs : List MlS} {P : State σ → Prop} {Pf : List (ValueHOL 64) → State σ → Prop}
    {R Bab : Nat}
    (hf : ∀ f ∈ hs, ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      ∀ s, InCtx s guestCtx → s.locals = callee → Pf vs s →
        (evaluateHOLFiniteState s body).1 ≠ none → Good (evaluateHOLFiniteState s body).1 →
        let res := evaluateHOLFiniteState s body
        (IsNormOrEvm res.1 → DispPostM6 (R - 1) s res.1 res.2) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + (Bab - 1)))
    (hP : ∀ s, P s → ∀ vs callee, Pf vs (callEntryStateHOLFinite s callee))
    (hR : 1 ≤ R) (hBab : 1 ≤ Bab) :
    ∀ p : ProgHOL 64, dchkB hs p = true →
      ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s p).1 →
        let res := evaluateHOLFiniteState s p
        (res.1 = none → res.2 = s) ∧
        (IsNormOrEvm res.1 → DispPostM6 R s res.1 res.2) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + Bab)
  | .skip, _, s, _, _, _ => by
      dsimp only
      rw [evaluateHOLFiniteState_skip]
      dsimp only
      exact ⟨fun _ => rfl, fun _ => Or.inl (by omega), by omega⟩
  | .raise x e, _, s, _, _, hg => by
      have hsp := eval_raise_spec_m6 s x e hg
      exact ⟨fun h => absurd h hsp.1, fun _ => Or.inl (by omega), by omega⟩
  | .seq p q, h, s, hsCtx, hPs, hg => by
      simp only [dchkB, Bool.or_eq_true, Bool.and_eq_true] at h
      by_cases hc : isCR hs p q = true
      · obtain ⟨f, args, e, rfl, rfl, hfmem⟩ := isCR_eq hc
        revert hg
        rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.call _ f args) (.return e))]
        dsimp only
        cases hcall : evaluateHOLFiniteState s (.call (some (none, none)) f args) with
        | mk rc stc =>
          dsimp only
          have hcall_eq := hcall
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)] at hcall_eq
          dsimp only at hcall_eq
          split at hcall_eq
          · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
          · rename_i vs hvs
            rw [hsCtx.1] at hcall_eq
            split at hcall_eq
            · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
            · rename_i body callee rs hlook
              split at hcall_eq
              · cases hcall_eq; intro hg'; exact absurd rfl hg'.1
              · rename_i hclk0
                have heCtx : InCtx (callEntryStateHOLFinite s callee) guestCtx := hsCtx
                have hceClk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
                  simp [callEntryStateHOLFinite]; omega
                have hcePot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
                have hcePhi : Phi (callEntryStateHOLFinite s callee) = Phi s := rfl
                cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
                | mk r st =>
                  rw [hres] at hcall_eq; try dsimp only at hcall_eq
                  cases r with
                  | none => cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                  | some rv =>
                    cases rv with
                    | returned v =>
                      dsimp only at hcall_eq
                      split at hcall_eq
                      · cases hcall_eq; dsimp only; intro hg'
                        set st' : State σ := { st with locals := s.locals }
                        have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                          rw [hres]; simp [Good]
                        have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                        rw [hres] at hfb; dsimp only at hfb
                        rw [hcePot] at hfb
                        have hret := hfb.1 trivial
                        have hret_eval : ∀ r2 t2, evaluateHOLFiniteState st' (.return e) = (r2, t2) →
                            Good r2 → (∃ w, r2 = some (.returned w)) ∧ t2.clock = st.clock ∧
                            hpPotPure t2 = hpPotPure st ∧ Phi t2 = Phi st := by
                          intro r2 t2 h2 hg2
                          rw [evaluateHOLFiniteState_eq_evaluate_def st' (.return e)] at h2
                          dsimp only at h2
                          split at h2
                          · cases h2; exact absurd rfl hg2.2
                          · split at h2
                            · cases h2; exact ⟨⟨_, rfl⟩, rfl, rfl, rfl⟩
                            · cases h2; exact absurd rfl hg2.2
                        cases h2 : evaluateHOLFiniteState st' (.return e) with
                        | mk r2 t2 =>
                          rw [h2] at hg'; dsimp only at hg' ⊢
                          obtain ⟨⟨w2, rfl⟩, ht2clk, ht2pot, ht2phi⟩ := hret_eval r2 t2 h2 hg'
                          refine ⟨(fun h0 => by cases h0), fun _ => ?_, by omega⟩
                          rcases hret with hcheap | ⟨hcd, h98⟩
                          · exact Or.inl (by omega)
                          · refine Or.inr ⟨⟨fun _ _ => ?_, (fun _ h => by cases h)⟩, ?_⟩
                            · rcases hcd.1 v rfl with h1 | h1
                              · exact Or.inl (by omega)
                              · exact Or.inr (by rw [ht2phi, ← hcePhi]; exact h1)
                            · rcases h98 with h1 | h1
                              · exact Or.inl (by rw [ht2clk, ht2pot]; omega)
                              · exact Or.inr (by rw [ht2clk]; omega)
                      · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                    | exception eid v =>
                      dsimp only at hcall_eq; cases hcall_eq; dsimp only; intro hg'
                      have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                        rw [hres]; exact hg'
                      have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                      rw [hres] at hfb; dsimp only at hfb
                      rw [hcePot] at hfb
                      have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
                      have hstPot : hpPotPure st.emptyLocalsHOLFinite = hpPotPure st := rfl
                      have hstPhi : Phi st.emptyLocalsHOLFinite = Phi st := rfl
                      have hstAct : act st.emptyLocalsHOLFinite = act st := rfl
                      refine ⟨(fun h => by cases h), fun hNE => ?_, ?_⟩
                      · rcases hfb.1 hNE with hcheap | ⟨hcd, h98⟩
                        · exact Or.inl (by rw [hstClk]; omega)
                        · refine Or.inr ⟨⟨(fun _ h => by cases h), fun w hw => ?_⟩, ?_⟩
                          · cases hw
                            rcases hcd.2 v rfl with h1 | h1
                            · exact Or.inl (by rw [hstClk]; omega)
                            · exact Or.inr (by rw [hstPhi, hstAct, ← hcePhi]; exact h1)
                          · rcases h98 with h1 | h1
                            · exact Or.inl (by rw [hstClk, hstPot]; omega)
                            · exact Or.inr (by rw [hstClk]; omega)
                      · change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + Bab
                        rw [hstClk]; omega
                    | finalFfi _ =>
                      dsimp only at hcall_eq; cases hcall_eq; dsimp only; intro hg'
                      have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                        rw [hres]; exact hg'
                      have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                      rw [hres] at hfb; dsimp only at hfb
                      rw [hcePot] at hfb
                      have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
                      refine ⟨(fun h => by cases h), (fun hNE => by simp [IsNormOrEvm] at hNE), ?_⟩
                      change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + Bab
                      rw [hstClk]; omega
                    | timeOut => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.1
                    | error | «break» | «continue» => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.2
      · by_cases hr : isRaiseB p = true
        · obtain ⟨x, e, rfl⟩ := isRaiseB_eq hr
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.raise x e) q)]
          dsimp only
          cases h1 : evaluateHOLFiniteState s (.raise x e) with
          | mk r1 t1 =>
            dsimp only
            cases r1 with
            | none =>
              intro _
              have hspec := eval_raise_spec_m6 s x e (by rw [h1]; simp [Good])
              rw [h1] at hspec; exact absurd rfl hspec.1
            | some rv =>
              intro hg'
              dsimp only
              have hspec := eval_raise_spec_m6 s x e (by rw [h1]; exact hg')
              rw [h1] at hspec; dsimp only at hspec
              exact ⟨(fun h => by cases h), fun _ => Or.inl (by omega), by omega⟩
        · have hpq : dchkB hs p = true ∧ dchkB hs q = true := by
            rcases h with (h | h) | h
            · exact absurd h hc
            · exact absurd h hr
            · exact h
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq p q)]
          dsimp only
          cases h1 : evaluateHOLFiniteState s p with
          | mk r1 t1 =>
            dsimp only
            cases r1 with
            | none =>
              intro hg'
              have hg1 : Good (evaluateHOLFiniteState s p).1 := by rw [h1]; simp [Good]
              have hp1 := damhpE_m6 hf hP hR hBab p hpq.1 s hsCtx hPs hg1
              rw [h1] at hp1; dsimp only at hp1
              have ht1 : t1 = s := hp1.1 rfl
              subst ht1
              exact damhpE_m6 hf hP hR hBab q hpq.2 t1 hsCtx hPs hg'
            | some rv =>
              intro hg'
              have hg1 : Good (evaluateHOLFiniteState s p).1 := by rw [h1]; exact hg'
              have hp1 := damhpE_m6 hf hP hR hBab p hpq.1 s hsCtx hPs hg1
              rw [h1] at hp1; dsimp only at hp1
              exact ⟨(fun h => by cases h), hp1.2.1, hp1.2.2⟩
  | .ite c p q, h, s, hsCtx, hPs, hg => by
      simp only [dchkB, Bool.and_eq_true] at h
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c p q)]
      dsimp only
      split
      · rename_i w hw
        split
        · exact damhpE_m6 hf hP hR hBab q h.2 s hsCtx hPs
        · exact damhpE_m6 hf hP hR hBab p h.1 s hsCtx hPs
      · intro hg'; exact absurd rfl hg'.2
  | .dec _ _ _ _, h, _, _, _, _ | .assign _ _ _, h, _, _, _, _
  | .primitive _ _ _, h, _, _, _, _ | .store _ _, h, _, _, _, _
  | .store32 _ _, h, _, _, _, _ | .storeByte _ _, h, _, _, _, _
  | .while _ _, h, _, _, _, _ | .call _ _ _, h, _, _, _, _
  | .decCall _ _ _ _ _, h, _, _, _, _ | .extCall _ _ _ _ _, h, _, _, _, _
  | .return _, h, _, _, _, _ | .break, h, _, _, _, _
  | .continue, h, _, _, _, _ | .tick, h, _, _, _, _
  | .annot _ _, h, _, _, _, _ | .shMemLoad _ _ _ _, h, _, _, _, _
  | .shMemStore _ _ _, h, _, _, _, _ => by simp [dchkB] at h

/-! ## 4. `op_dispatch_amhpE_m6` (`R_step_m6 = 351,113,576,917`) & `run_frames_amhp_m6` -/

private theorem cheapOrDrop98_mono {B B' : Nat} {s0 t : State σ} {ro : Option (PanSemResultExact 64)}
    (hle : B ≤ B') (h : CheapOrDrop98 B s0 ro t) : CheapOrDrop98 B' s0 ro t :=
  ⟨fun v hv => (h.1 v hv).imp (by omega) id, fun v hv => (h.2 v hv).imp (by omega) id⟩

/-- **`op_dispatch` pure-heap amortized weighted cost** at `R_step_m6 = 351,113,576,917`! -/
theorem op_dispatch_amhpE_m6 {M : Nat} (hM : M ≤ 30000002) :
    OpAmortHpPreOpX σ M R_step_m6 Bab_step_m6 := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have staged := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hGSO := MemSafe.St2.gsoSumm_of_wgs (MemSafe.Dn.csumm_wgs_Fin staged MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4)
  have hGS := MemSafe.Stor3.csumm_gs_of_wgs (MemSafe.Dn.csumm_wgs_Fin staged MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4)
  have hslA := osl_amhpE (σ := σ) (M := M) MemSafe.Dn.cfg_hGT
  have hssA := oss_amhpE (σ := σ) (M := M) MemSafe.Dn.cfg_hGT
  have hslD := op_sload_disj (σ := σ) (M := M) hGS
  have hssD := op_sstore_disj (σ := σ) (M := M) hGSO hGS MemSafe.Stor4.setStorageSumm
  have hDispS := op_dispatch_jSpecB (fhypsB_of_stage (σ := σ)) M (by omega)
  let Pf : List (ValueHOL 64) → State σ → Prop := fun _ s =>
    ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
      PreOpX guestC tEV tCK GP GR M [] s Γ
  have hHandlers : ∀ f ∈ odNames, ∀ vs body callee rs,
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      ∀ s, InCtx s guestCtx → s.locals = callee → Pf vs s →
        (evaluateHOLFiniteState s body).1 ≠ none → Good (evaluateHOLFiniteState s body).1 →
        let res := evaluateHOLFiniteState s body
        (IsNormOrEvm res.1 → DispPostM6 (R_step_m6 - 1) s res.1 res.2) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + (Bab_step_m6 - 1)) := by
    intro f hf vs body callee rs hlook s hs hloc ⟨Γ, p, hG, hp, hpre⟩ hne0 hg
    have hR1 : R_step_m6 - 1 = boundR_m6 := rfl
    simp only [odNames, List.mem_cons] at hf
    rcases hf with rfl | rfl | hf
    · -- `op_sload`
      obtain ⟨rs', hc⟩ := sload_code
      have hl' := hlook; rw [guestCtx_code] at hl'
      obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
      have ha := hslA [] body callee rs hlook s hs
        ⟨hloc, ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩, hne0⟩ hg
      have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
        (cheapOrDrop98_of_cheapOrDrop (hslD [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg))
      refine ⟨fun hNE => Or.inr ⟨hd, Or.inl ?_⟩, ?_⟩
      · have := ha.1 hNE; have := oslBnFast_le_98; rw [hR1]; omega
      · by_cases hNE : IsNormOrEvm (evaluateHOLFiniteState s body).1
        · have := ha.1 hNE; have := oslBnFast_le_98; have := oslBFast_le_bOpG'
          have : oslBnFast ≤ Bab_step_m6 - 1 := by
            have := oslBnFast_le_bCreateG; have := bCreateG_le_bOpG; unfold Bab_step_m6; omega
          omega
        · have := ha.2 hNE; have := oslBFast_le_bOpG'; unfold Bab_step_m6; omega
    · -- `op_sstore`
      obtain ⟨rs', hc⟩ := sstore_code
      have hl' := hlook; rw [guestCtx_code] at hl'
      obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
      have ha := hssA [] body callee rs hlook s hs
        ⟨hloc, ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩, hne0⟩ hg
      have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
        (cheapOrDrop98_of_cheapOrDrop (hssD [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg))
      refine ⟨fun hNE => Or.inr ⟨hd, Or.inl ?_⟩, ?_⟩
      · have := ha.1 hNE; have := ossBnFast_le_98; rw [hR1]; omega
      · by_cases hNE : IsNormOrEvm (evaluateHOLFiniteState s body).1
        · have := ha.1 hNE
          have : ossBnFast ≤ Bab_step_m6 - 1 := by
            have := ossBnFast_le_bCreateG; have := bCreateG_le_bOpG; unfold Bab_step_m6; omega
          omega
        · have := ha.2 hNE; have := ossBFast_le_bOpG'; unfold Bab_step_m6; omega
    · rcases mem_split hf with h | h
      · by_cases hA : f ∈ acctOps
        · -- 5 account opcodes via `M6.AcctOpsG` (`≤ 211.1B ≤ boundR_m6`)
          simp only [acctOps, List.mem_cons, List.not_mem_nil, or_false] at hA
          have hleR : s.clock ≤ (evaluateHOLFiniteState s body).2.clock + boundR_m6 := by
            rcases hA with rfl | rfl | rfl | rfl | rfl
            · obtain ⟨rs', hc⟩ := selfbal_code
              have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.selfbalance_g (M := M))
                vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have := bSelfbalG_le; omega
            · obtain ⟨rs', hc⟩ := bal_code
              have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.balance_g (M := M))
                vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have := bBalG_le; omega
            · obtain ⟨rs', hc⟩ := ech_code
              have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.extcodehash_g (M := M))
                vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have := bEchG_le; omega
            · obtain ⟨rs', hc⟩ := ecs_code
              have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.extcodesize_g (M := M))
                vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have := bEcsG_le; omega
            · obtain ⟨rs', hc⟩ := ece_code
              have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.extcodecopy_g hM)
                vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have := bEceG_le; omega
          have := boundR_m6_le_bOpG
          exact ⟨fun _ => Or.inl (by rw [hR1]; exact hleR), by unfold Bab_step_m6; omega⟩
        · -- 73 cheap opcodes (`≤ boundR_m6 = 351.11B`)
          have hR := (handlerR_m6_cost h hA vs body callee rs hlook s hs hg).1
          have := boundR_m6_le_bOpG
          exact ⟨fun _ => Or.inl (by rw [hR1]; exact hR), by unfold Bab_step_m6; omega⟩
      · -- 7 dear opcodes: `CheapOrDrop98 B_pre` + `DearG`/`SdCost ≤ 98 * boundR_m6`!
        simp only [dear, List.mem_cons, List.not_mem_nil, or_false] at h
        rcases h with rfl | rfl | rfl | rfl | rfl | rfl | rfl
        · obtain ⟨rs', hc⟩ := create_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.create_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (op_create_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg)
          have := bCreateG_le_98; have := bCreateG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := create2_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.create2_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (op_create2_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg)
          have := bCreate2G_le_98; have := bCreate2G_le_bOpG
          exact ⟨fun _ => Or.inr ⟨hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := call_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.call_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (op_call_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg)
          have := bCallG_le_98; have := bCallG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := callcode_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.callcode_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (op_callcode_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg)
          have := bCallcodeG_le_98; have := bCallcodeG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := static_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.static_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (op_staticcall_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg)
          have := bStaticG_le_98; have := bStaticG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := delegate_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.delegate_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (op_delegatecall_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg)
          have := bDelegateG_le_98; have := bDelegateG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := sd_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl
            (MemSafe.Stor3.op_selfdestruct_condCost (by omega))
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cheapOrDrop98_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (op_selfdestruct_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
          have := bSdG_le_98; have := bSdG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
  -- Apply `damhpE_m6` on `odBody` and combine with `op_dispatch_jSpecB`!
  intro vs body callee rs hl s hs hloc hlen ⟨⟨Γ, hG, hch⟩, hJ⟩ hΦM hrdy hg
  have hl' := hl; rw [guestCtx_code] at hl'
  obtain ⟨rs', hc⟩ := od_code
  obtain rfl := lookupCode_body hc hl'
  obtain ⟨p, hp, -⟩ := id hG
  have hpre : PreOpX guestC tEV tCK GP GR M [] s Γ := ⟨⟨hch, hΦM, hrdy⟩, hJ⟩
  have hdw := damhpE_m6 (P := fun u => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ u ∧
      ptrsOf u = some p ∧ PreOpX guestC tEV tCK GP GR M [] u Γ)
    hHandlers
    (fun u ⟨Γ', p', hG', hp', hpre'⟩ vs' cal' =>
      ⟨Γ', p', (Frames.G_locFree hH u _ _).mpr hG', by rw [ptrsOf_congr rfl]; exact hp',
        preOpX_entry cal' hpre'⟩)
    (by unfold R_step_m6; omega) (by unfold Bab_step_m6; omega)
    odBody od_dchk s hs ⟨Γ, p, hG, hp, hpre⟩ hg
  refine ⟨fun v hv => ?_, fun v hv => ?_, fun _ _ _ _ => hdw.2.2⟩
  · obtain ⟨Γ', hG', ⟨hq1, -⟩, -, -, hk1, -⟩ := hDispS vs odBody callee rs hl s hs hloc (.returned v) hv
      (by simp [Good]) (not_abortive_ret v) Γ hG ⟨hlen, ⟨hch, hΦM, hrdy⟩, hJ⟩
    have hlt : Phi (evaluateHOLFiniteState s odBody).2 < Phi s := (hq1 v rfl).2
    have hpot : hpPotPure (evaluateHOLFiniteState s odBody).2 ≤ hpPotPure s := by
      obtain ⟨p0', hp0', hord0', -⟩ := id hG
      obtain ⟨p1', hp1', -⟩ := id hG'
      exact hpPotPure_anti (by rw [HpAm.hpOf_of hp0', HpAm.hpOf_of hp1']; exact (hk1 v rfl p0' p1' hp0' hp1' hord0').1)
    have hRmul1 : R_step_m6 ≤ R_step_m6 * (Phi s - Phi (evaluateHOLFiniteState s odBody).2) :=
      Nat.le_mul_of_pos_right R_step_m6 (by omega)
    rcases hdw.2.1 (by rw [hv]; trivial) with hcheap | ⟨hcd, h98⟩
    · omega
    · rcases hcd.1 v hv with hcheap' | hdrop
      · omega
      · have hRmul98 : 98 * R_step_m6 ≤ R_step_m6 * (Phi s - Phi (evaluateHOLFiniteState s odBody).2) := by
          have := Nat.mul_le_mul_left R_step_m6 (show 98 ≤ Phi s - Phi (evaluateHOLFiniteState s odBody).2 by omega)
          rw [Nat.mul_comm] at this; exact this
        rcases h98 with h1 | h1 <;> omega
  · obtain ⟨Γ', hG', ⟨-, hq2⟩, -, -, -, hk2, -⟩ := hDispS vs odBody callee rs hl s hs hloc (.exception nmEvmErr v) hv
      (by simp [Good]) (not_abortive_evm v) Γ hG ⟨hlen, ⟨hch, hΦM, hrdy⟩, hJ⟩
    have hle : Phi (evaluateHOLFiniteState s odBody).2 + 1 ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 :=
      (hq2 v rfl).2
    have hpot : hpPotPure (evaluateHOLFiniteState s odBody).2 ≤ hpPotPure s := by
      obtain ⟨p0', hp0', hord0', -⟩ := id hG
      obtain ⟨p1', hp1', -⟩ := id hG'
      exact hpPotPure_anti (by rw [HpAm.hpOf_of hp0', HpAm.hpOf_of hp1']; exact (hk2 v rfl p0' p1' hp0' hp1' hord0').1)
    have hRmul1 : R_step_m6 ≤ R_step_m6 * (Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2) :=
      Nat.le_mul_of_pos_right R_step_m6 (by omega)
    rcases hdw.2.1 (by rw [hv]; rfl) with hcheap | ⟨hcd, h98⟩
    · omega
    · rcases hcd.2 v hv with hcheap' | hdrop
      · omega
      · have hRmul98 : 98 * R_step_m6 ≤ R_step_m6 * (Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2) := by
          have := Nat.mul_le_mul_left R_step_m6 (show 98 ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2 by omega)
          rw [Nat.mul_comm] at this; exact this
        rcases h98 with h1 | h1 <;> omega

/-! ## 5. Instantiated `run_frames_amhp_m6` at `rfStepWHpM6 = 351,113,576,922`! -/

def rfStepWHpM6 : Nat :=
  rfStepW R_step_m6 2 (max (1 + Wire.srBGuest + 0) 0 + 0) (finBnd Wire.finBsGuest)

def bRFHpM6N (M : Nat) : Nat := (M + 1) * rfStepWHpM6

def bRFHpM6A (M : Nat) : Nat := (M + 1) * rfStepWHpM6 + (Bab_step_m6 + 2)

/-- **`run_frames` M6 pure-heap amortized gas-weighted bound** (`351.11B` per gas!). -/
theorem run_frames_amhp_m6 {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "run_frames")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg0 []).params vs ∧ PreInvX guestC tEV tCK GP GR M vs s Γ)
      (bRFHpM6N M) (bRFHpM6A M) := by
  have hF := fhypsB_of_stage (σ := σ)
  have hB := bundle_ofX_R (op_dispatch_jSpecB hF M (by omega)) (dispatch_costG hM)
    (fin_jSpec_guestR M) (fin_condCost_guestR M)
  have hRF := rfHyps_of_bundleX hB
  have hHM := rfHpMono_of_bundleX hB
  have hMain := run_frames_amhp_weighted_gen hRF hHM (op_dispatch_amhpE_m6 hM) (by unfold Bab_step_m6; omega)
  intro vs body callee rs hl
  refine (hMain vs body callee rs hl).pre fun s _ ⟨hloc, ⟨Γ, p, hG, _, _, ⟨hch, hΦ⟩, hJ⟩, hne⟩ =>
    ⟨hloc, ⟨⟨⟨Γ, hG, hch⟩, hJ⟩, hΦ⟩, hne⟩

#eval ("R_step_m6", R_step_m6)
#eval ("rfStepWHpM6", rfStepWHpM6)
#eval ("bRFHpM6N (2^24+2)", bRFHpM6N (2 ^ 24 + 2))
#eval ("bRFHpM6A (2^24+2)", bRFHpM6A (2 ^ 24 + 2))
#eval ("bRFHpM6N 30000002", bRFHpM6N 30000002)

end InitECandidate.Solver.M6

#print axioms InitECandidate.Solver.M6.op_dispatch_amhpE_m6
#print axioms InitECandidate.Solver.M6.run_frames_amhp_m6
