import InitECandidate.Solver.MemSafe.Calls.HK
import InitECandidate.Solver.M6.GetAcctG2
import InitECandidate.Solver.MemSafe.Calls.KitB

/-! # The call kit, paired (`HC`), part 2 -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Calls
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

section rules
variable {X : Ctx 64} {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}

theorem hc_callA {k : VarKind} {x f : MlS} {args : List (ExpHOL 64)}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf : Nat}
    (hf : FunSpec σ X f R) (hc : Inv.CalleeCostP σ X f Pre Bf)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hret : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee v (st : State σ),
        R vs (callEntryStateHOLFinite s callee) (.returned v) st → InCtx st X →
        isValidValueHOLExact s.toExact k x v = true →
        Q none (setKvarHOLFinite k x v { st with locals := s.locals }))
    (habn : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee r (st : State σ),
        R vs (callEntryStateHOLFinite s callee) r st → InCtx st X → Abn r →
        Q (some r) (emptyLocalsHOLFinite st)) :
    HC σ X P (.call (some (some (k, x), none)) f args) Q (1 + Bf + 0) :=
  ⟨hoareG_callA hf hret habn, Inv.costP_call hc hpre (by intro _ _ _ _ h; cases h)⟩

theorem hc_unseq {p : ProgHOL 64} {B : Nat} (h : HC σ X P (.seq p .skip) Q B) : HC σ X P p Q B := by
  refine ⟨hoareG_unseq h.1, fun s hs hp hg => ?_⟩
  have h2 := h.2 s hs hp
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq p .skip)] at h2
  dsimp only at h2
  cases h1 : (evaluateHOLFiniteState s p).1 with
  | none =>
      simp only [h1, evaluateHOLFiniteState_skip] at h2
      exact h2 (by simp [Good])
  | some r =>
      simp only [h1] at h2
      rw [h1] at hg
      exact h2 hg

end rules

section steps
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
  {rest : List Frame}
variable [Fact (ChainOf s0 fs)]

local notation "KC" => KCall Γ0 s0 p0 fs
local notation "QC" => QCall Γ0 s0

/-- **`charge_state_gas(183600); k`** on `KCall []` (`d ≥ 1`). -/
theorem hcq_csg (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : PostOKC Γ0 s0 p0 fs Q) {k : ProgHOL 64} {d : Nat}
    {u0 : State σ} (hu : KC [] d u0) (hd1 : 1 ≤ d)
    {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx (nm "charge_state_gas") Bf)
    (hc : ∀ st : State σ, KC [] d st → (∀ j, j ≠ 72 → j ≠ 64 → j ≠ 192 → j < 280 →
        fld st.memory e j = fld u0.memory e j) →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0)
      (.seq (callD (nm "charge_state_gas") [cw 183600]) k) Q ((1 + Bf + 0) + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have he := gk_gword hfs (kcall_gk hu)
  have key : ∀ vs callee r (st : State σ),
      SumRelX guestC (Hooks.guestHooksR (σ := σ)) (sg1 []) (fun _ s Γ => Chain guestC tEV tCK Γ s)
        (fun _ s Γ a => ProtCell guestC Γ a ∧ ¬ KCell guestC Γ a) (QGasN guestC tEV tCK) vs
        (callEntryStateHOLFinite u0 callee) r st →
      (Good (some r) → ∃ e' a, vs = [.val (.word a)] ∧
        gword (callEntryStateHOLFinite u0 callee) nmEv = some e' ∧
        st.globals = (callEntryStateHOLFinite u0 callee).globals ∧
        CsgCase (callEntryStateHOLFinite u0 callee).memory e' a r st.memory) →
      st.memaddrs = (callEntryStateHOLFinite u0 callee).memaddrs →
      st.be = (callEntryStateHOLFinite u0 callee).be →
      Good (some r) → ¬ Abortive r → KC [] d st ∧ (∀ j, j ≠ 72 → j ≠ 64 → j ≠ 192 → j < 280 →
        fld st.memory e j = fld u0.memory e j) := by
    intro vs callee r st hR hE hd hbe hg hna
    have hue : KC [] d (callEntryStateHOLFinite u0 callee) := kcall_congr hu rfl rfl rfl rfl
    obtain ⟨e', a, rfl, he', hglob, hcase⟩ := hE hg
    have he1 : e' = e := by
      have : gword u0 nmEv = some e' := he'
      rw [he] at this; exact (Option.some.inj this).symm
    subst he1
    have hmod : ModifiesOnly (TopCells e' c) (callEntryStateHOLFinite u0 callee).memory st.memory := by
      rcases hcase with ⟨_, _, hm⟩ | ⟨_, _, _, hm⟩ | ⟨_, _, _, hm⟩
      · rw [hm]
        exact modifiesOnly_upd (modifiesOnly_refl _ _) (Or.inl ⟨9, by simp [evDriverSlots], rfl⟩) _
      · rw [hm]
        unfold csgMem
        refine modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_refl _ _) ?_ _)
          ?_ _) ?_ _
        · exact Or.inl ⟨9, by simp [evDriverSlots], rfl⟩
        · exact Or.inl ⟨8, by simp [evDriverSlots], rfl⟩
        · exact Or.inl ⟨24, by simp [evDriverSlots], rfl⟩
      · rw [hm]; exact modifiesOnly_refl _ _
    obtain ⟨hk1, -, -⟩ := kcall_top hfs hue hmod hglob hd hbe (d' := d) hd1
      fun Γ1 hG1 hch1 _ _ => by
        have hpe : ∃ p, ptrsOf (callEntryStateHOLFinite u0 callee) = some p ∧
            ArgsOK guestC Γ1 p (sg1 []).params [.val (.word a)] := by
          obtain ⟨p, hp, -⟩ := hG1
          exact ⟨p, hp, argsOK_any (any_sg1 []) rfl⟩
        obtain ⟨Γ', -, -, -, -, -, hΦ⟩ := hR hg hna Γ1 hG1 hpe ⟨fs, hch1⟩
        omega
    refine ⟨hk1, fun j h72 h64 h192 hj => ?_⟩
    rcases hcase with ⟨_, _, hm⟩ | ⟨_, _, _, hm⟩ | ⟨_, _, _, hm⟩
    · rw [hm]; exact fld_upd_ne _ (off_ne e' (by omega) (by decide) h72)
    · rw [hm]; exact fld_csg _ _ _ (by omega) h72 h64 h192
    · rw [hm]; rfl
  refine hcq_callD (Q := Q)
    (FunSpec.and (sumSpecA_relX (sumSpecA_of_sumSpec (csg_sumSpec guestCtx_code hF)))
      (FunSpec.and (csg_spec guestCtx_code) (funSpec_dom _))) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) hQ.locA (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨hR, hE, hd, hbe⟩ habn
    exact hQ.abn r st [] d habn fun hna => (key vs callee r st hR hE hd hbe (good_of_abn habn) hna).1
  · intro vs hvs callee v st ⟨hR, hE, hd, hbe⟩
    obtain ⟨hk1, hkj⟩ := key vs callee _ st hR hE hd hbe (by simp [Good]) (not_abortive_ret v)
    exact hc st hk1 hkj

/-- **`credit_state_gas_refund(183600); k`** on `KCall []` (`d ≥ 1`). -/
theorem hcq_credit (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : PostOKC Γ0 s0 p0 fs Q) {k : ProgHOL 64} {d : Nat}
    {u0 : State σ} (hu : KC [] d u0) (hd1 : 1 ≤ d)
    {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx (nm "credit_state_gas_refund") Bf)
    (hc : ∀ st : State σ, KC [] d st →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0)
      (.seq (callD (nm "credit_state_gas_refund") [cw 183600]) k) Q ((1 + Bf + 0) + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have he := gk_gword hfs (kcall_gk hu)
  have key : ∀ vs callee r (st : State σ),
      SumRelX guestC (Hooks.guestHooksR (σ := σ)) (sg1 []) (fun _ s Γ => Chain guestC tEV tCK Γ s)
        (fun _ s Γ a => ProtCell guestC Γ a ∧ ¬ KCell guestC Γ a) (QGasN guestC tEV tCK) vs
        (callEntryStateHOLFinite u0 callee) r st →
      (Good (some r) → ∃ e' a, vs = [.val (.word a)] ∧
        gword (callEntryStateHOLFinite u0 callee) nmEv = some e' ∧ r = .returned (.val (.word 0)) ∧
        st.globals = (callEntryStateHOLFinite u0 callee).globals ∧
        st.memory = creditMem (callEntryStateHOLFinite u0 callee).memory e' a) →
      st.memaddrs = (callEntryStateHOLFinite u0 callee).memaddrs →
      st.be = (callEntryStateHOLFinite u0 callee).be →
      Good (some r) → ¬ Abortive r → KC [] d st := by
    intro vs callee r st hR hE hd hbe hg hna
    have hue : KC [] d (callEntryStateHOLFinite u0 callee) := kcall_congr hu rfl rfl rfl rfl
    obtain ⟨e', a, rfl, he', -, hglob, hm⟩ := hE hg
    have he1 : e' = e := by
      have : gword u0 nmEv = some e' := he'
      rw [he] at this; exact (Option.some.inj this).symm
    subst he1
    have hmod : ModifiesOnly (TopCells e' c) (callEntryStateHOLFinite u0 callee).memory st.memory := by
      rw [hm]
      unfold creditMem
      refine modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_refl _ _) ?_ _)
        ?_ _) ?_ _
      · exact Or.inl ⟨8, by simp [evDriverSlots], rfl⟩
      · exact Or.inl ⟨24, by simp [evDriverSlots], rfl⟩
      · exact Or.inl ⟨9, by simp [evDriverSlots], rfl⟩
    refine (kcall_top hfs hue hmod hglob hd hbe (d' := d) hd1 fun Γ1 hG1 hch1 _ _ => ?_).1
    have hpe : ∃ p, ptrsOf (callEntryStateHOLFinite u0 callee) = some p ∧
        ArgsOK guestC Γ1 p (sg1 []).params [.val (.word a)] := by
      obtain ⟨p, hp, -⟩ := hG1
      exact ⟨p, hp, argsOK_any (any_sg1 []) rfl⟩
    obtain ⟨Γ', -, -, -, -, -, hΦ⟩ := hR hg hna Γ1 hG1 hpe ⟨fs, hch1⟩
    omega
  refine hcq_callD (Q := Q)
    (FunSpec.and (sumSpecA_relX (sumSpecA_of_sumSpec (credit_sumSpec guestCtx_code hF)))
      (FunSpec.and (credit_spec guestCtx_code) (funSpec_dom _))) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) hQ.locA (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨hR, hE, hd, hbe⟩ habn
    exact hQ.abn r st [] d habn fun hna => key vs callee r st hR hE hd hbe (good_of_abn habn) hna
  · intro vs hvs callee v st ⟨hR, hE, hd, hbe⟩
    exact hc st (key vs callee _ st hR hE hd hbe (by simp [Good]) (not_abortive_ret v))

/-- **`set_retdata(a, b); k`** on `KCall`. -/
theorem hcq_sd (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : PostOKC Γ0 s0 p0 fs Q) {a b : ExpHOL 64} {k : ProgHOL 64}
    {Bs : List (BitVec 64)} {d : Nat} {u0 : State σ} (hu : KC Bs d u0)
    {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx (nm "set_retdata") Bf)
    (hc : ∀ st : State σ, KC Bs d st →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD (nm "set_retdata") [a, b]) k) Q ((1 + Bf + 0) + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hsd := sd_spec (σ := σ) (X := guestCtx) Rec.foldOK_guestR Hooks.drvCfg_guestHooksR
    Hooks.rdHooks_guestR (Wire.keepsFp_guest (by decide_cbv))
  have hfp : KeepsFp σ guestCtx (nm "set_retdata") := Wire.keepsFp_guest (by decide_cbv)
  have key : ∀ vs, evs u0 [a, b] = some vs → ∀ callee r (st : State σ),
      SumRelX guestC (Hooks.guestHooksR (σ := σ)) (sgA 2 [])
        (fun _ s Γ => ∃ e, EvRun tEV Γ s e ∧ Frames.RetOK guestC Γ s.memory e.base)
        (fun vs s Γ a => ProtCell guestC Γ a ∧ PWtopM tEV tCK [18, 19, 27] vs s Γ a)
        (fun vs s Γ r t Γ' => Frames.FQ vs s Γ r t Γ' ∧ ∀ e, gword s nmEv = some e →
          Frames.RetOK guestC Γ' t.memory e) vs
        (callEntryStateHOLFinite u0 callee) r st →
      (Good (some r) → ¬ Abortive r →
        st.globals.lookup gFrame = (callEntryStateHOLFinite u0 callee).globals.lookup gFrame) →
      Good (some r) → ¬ Abortive r → KC Bs d st := by
    intro vs hvs callee r st hR hfk hg hna
    obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, hΦ0, hact0⟩ := hu
    obtain ⟨o, hevo, hob⟩ := gk_head hfs hch
    have he0 : gword (callEntryStateHOLFinite u0 callee) nmEv = some e := by
      rw [← hob]; exact hevo.2.2
    have hlen : vs.length = 2 := by rw [evs_len hvs]; rfl
    obtain ⟨Γ2, p2, hrun2, hch2, hE2, hΦ2, hJ2, hact2, -, hBuf, -, -, -⟩ := kc_coreB hF hfs
      (sg := sgA 2 []) (fun g h => by simp [sgA] at h) (by simp [sgA]) (by simp [sgA, jrOut_iff])
      (ks := [18, 19, 27]) (by decide) (by decide) (by decide) hrun hch hE hJ hR (hfk hg hna) hg hna
      (argsOK_any (sgA_any 2 []) (by rw [hlen]; rfl))
      ⟨o, hevo, by rw [hob]; exact hch.retd (e, c) (by rw [hfs]; simp)⟩
      (fun a _ h => h) (Or.inl ⟨by decide, by decide⟩) (Or.inr fun Γ2 hq => hq.2 e he0)
    refine ⟨hJ2, ⟨Γ2, p2, hrun2, hch2, hE2, fun b hb => hBuf _ _ (hB b hb)⟩, by omega, ?_⟩
    rw [hact2]; omega
  refine hcq_callD (Q := Q) (FunSpec.and (sumSpecA_relX hsd) hfp) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) hQ.locA (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st ⟨hR, hfk⟩ habn
    exact hQ.abn r st Bs d habn fun hna => key vs hvs callee r st hR hfk (good_of_abn habn) hna
  · intro vs hvs callee v st ⟨hR, hfk⟩
    exact hc st (key vs hvs callee _ st hR hfk (by simp [Good]) (not_abortive_ret v))

/-- **`extend_memory(x); k`** on `KCall []`, also keeping `EV 112`. -/
theorem hcq_emX (hfs : fs = (e, c) :: rest) {x : ExpHOL 64} {k : ProgHOL 64} {d : Nat}
    {X : BitVec 64} {u0 : State σ} (hu : KC [] d u0) (hx : ev u0 x = some (.val (.word X)))
    (h32 : X.toNat % 32 = 0) (hb : (fld u0.memory e 32).toNat + X.toNat ≤ 2 ^ 40)
    {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx (nm "extend_memory") Bf)
    (hk : ∀ st : State σ, KC [] d st →
      (fld st.memory e 32).toNat = (fld u0.memory e 32).toNat + X.toNat →
      (∀ j ∈ evProtSlots, j ∉ [4, 5] → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD (nm "extend_memory") [x]) k) QC ((1 + Bf + 0) + Bk) := by
  have hvs0 : evs u0 [x] = some [.val (.word X)] := evs_cons hx evs_nil
  refine hcq_callD (Q := QC) (funSpec_em (σ := σ)) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) (fun ro t l h => qcall_loc h l) (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st hR habn
    rw [hvs0] at hvs
    cases hvs
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨⟨v, hv⟩, -⟩ := gk_em hfs (kcall_gk hu) h32 hb hR (good_of_abn habn) hna
      exact absurd hv (Struct.abn_ne_ret habn v)
  · intro vs hvs callee v st hR
    rw [hvs0] at hvs
    cases hvs
    obtain ⟨-, hk1, hlen, hkeep⟩ := gk_em hfs (kcall_gk hu) h32 hb hR (by simp [Good])
      (not_abortive_ret v)
    exact hk st (kcall_of_gk hk1) hlen hkeep (em_keep112 hfs hu h32 hb hR)

/-- **`extend_memory(x); k`** on `KCall Bs`, also keeping `EV 112`. -/
theorem hcq_emB (hfs : fs = (e, c) :: rest) {x : ExpHOL 64} {k : ProgHOL 64} {d : Nat}
    {Bs : List (BitVec 64)} {X : BitVec 64} {u0 : State σ} (hu : KC Bs d u0)
    (hx : ev u0 x = some (.val (.word X)))
    (h32 : X.toNat % 32 = 0) (hb : (fld u0.memory e 32).toNat + X.toNat ≤ 2 ^ 40)
    {Bf Bk : Nat} (hcf : CalleeCost σ guestCtx (nm "extend_memory") Bf)
    (hk : ∀ st : State σ, KC Bs d st →
      (fld st.memory e 32).toNat = (fld u0.memory e 32).toNat + X.toNat →
      (∀ j ∈ evProtSlots, j ∉ [4, 5] → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      HC σ guestCtx (fun t => t = { st with locals := u0.locals }) k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (callD (nm "extend_memory") [x]) k) QC ((1 + Bf + 0) + Bk) := by
  have hvs0 : evs u0 [x] = some [.val (.word X)] := evs_cons hx evs_nil
  refine hcq_callD (Q := QC) (funSpec_em (σ := σ)) (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf) (fun ro t l h => qcall_loc h l) (fun _ _ _ => trivial) ?_ ?_
  · intro vs hvs callee r st hR habn
    rw [hvs0] at hvs
    cases hvs
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨⟨v, hv⟩, -⟩ := kcall_em hfs hu h32 hb hR (good_of_abn habn) hna
      exact absurd hv (Struct.abn_ne_ret habn v)
  · intro vs hvs callee v st hR
    rw [hvs0] at hvs
    cases hvs
    obtain ⟨-, hk1, hlen, hkeep⟩ := kcall_em hfs hu h32 hb hR (by simp [Good])
      (not_abortive_ret v)
    exact hk st hk1 hlen hkeep (em_keep112 hfs hu h32 hb hR)

private theorem gaCaps_reqOK_c {s : State σ} {Γ : Gam} : ReqOK M6.GetAcctG.gaCaps s Γ := by
  intro c hc hne
  simp only [M6.GetAcctG.gaCaps, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    exact (hne rfl).elim

private theorem ecoCaps_reqOK_c {s : State σ} {Γ : Gam}
    (hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ s) (hJ : JrNZ s) :
    ReqOK M6.GetAcctG.ecoCaps s Γ := by
  intro c hc hne
  simp only [M6.GetAcctG.ecoCaps, List.mem_append, List.mem_singleton] at hc
  rcases hc with hga | rfl
  · exact gaCaps_reqOK_c c hga hne
  · obtain ⟨e, he, het, hgw⟩ := Frames.sk_obj hG hJ
    exact ⟨e, he, het, hgw⟩

/-- **`var rn = f(args); k`** for a tab26 callee priced conditionally under `G` (`gaSig`/`gaCaps`). -/
theorem hcq_tab_G (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {E : GEnv}
    (hgw : ∀ g ∈ E.gw, g ∈ [Hooks.gJn]) {f : MlS} {cs : List Cap} {n : Nat}
    (hmem : (f, M6.GetAcctG.gaSig, cs) ∈ ShardsJL.tab26) (hkf : KeepsFp σ guestCtx f)
    (hok : PlainOKB E f M6.GetAcctG.gaSig cs n)
    {Rx : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (hx : FunSpec σ guestCtx f Rx) {rn : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {Bs : List (BitVec 64)} {d : Nat} {Bf Bk : Nat}
    (hcf : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f M6.GetAcctG.gaSig
      (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) Bf)
    {u0 : State σ} (hu : KC Bs d u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) → ArgsOK guestC Γ1 p1 M6.GetAcctG.gaSig.params vs)
    (hk : ∀ vs, evs u0 args = some vs → ∀ callee v (st : State σ), KC Bs d st →
      (∀ j ∈ evProtSlots, j ∉ evKs cs → fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      Rx vs (callEntryStateHOLFinite u0 callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := u0.locals }) k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn sh f args k) QC (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  refine hcq_decCall (Q := QC)
    (FunSpec.and (FunSpec.and (sumSpecA_relX (tabJL_guestR f M6.GetAcctG.gaSig cs hmem)) hkf) hx)
    hcf (fun ro t l h => qcall_loc h l) ?_ ?_ ?_
  · intro vs hvs callee
    obtain ⟨_, ⟨Γ1, p1, hrun, hch, hE, hB⟩, -, -⟩ := hu
    exact ⟨Γ1, p1, (G_locFree hF.hooks u0 _ _).mpr hrun.2.2.2.2.2.1,
      (ptrsOf_congr rfl).trans hrun.2.1, hA vs hvs Γ1 p1 hrun hch hE hB, gaCaps_reqOK_c⟩
  · intro vs hvs callee r st ⟨⟨hR, hfk⟩, _⟩ habn
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨hk1, -⟩ := kcall_tab hfs hgw hok hu (hA vs hvs) hR (hfk (good_of_abn habn) hna)
        (good_of_abn habn) hna
      exact qcall_of_gk ha0 (kcall_gk hk1) (by rw [rbd_abn habn]; exact Nat.zero_le _) r rfl hna
  · intro vs hvs callee v st ⟨⟨hR, hfk⟩, hRx⟩ hsh
    obtain ⟨hk1, hkE, hkX⟩ := kcall_tab hfs hgw hok hu (hA vs hvs) hR
      (hfk (by simp [Good]) (not_abortive_ret v)) (by simp [Good]) (not_abortive_ret v)
    exact hk vs hvs callee v st hk1 hkE hkX hRx hsh

/-- **`var dl = calculate_delegation_cost(to); k`** (`to = ev + 240`): `dl = <a, b, c>` with
`a = 0 → b = to`, and `b` a tracked block afterwards. -/
theorem hcq_dlg (hD : DlgHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {rn : MlS}
    {x : ExpHOL 64} {k : ProgHOL 64} {d : Nat} {u0 : State σ} (hu : KC [] d u0)
    (hx : ev u0 x = some (.val (.word (e + BitVec.ofNat 64 240))))
    {Bf Bk : Nat}
    (hcf : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "calculate_delegation_cost")
      M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.ecoCaps s Γ) Bf)
    (hk : ∀ (a b cc : BitVec 64) (st : State σ), KC [b] d st → (a = 0 → b = e + BitVec.ofNat 64 240) →
      (∀ j ∈ evProtSlots, fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn (wv [a, b, cc]) { st with locals := u0.locals })
        k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn (shK 3) (nm "calculate_delegation_cost") [x] k)
      QC (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hvs0 : evs u0 [x] = some [.val (.word (e + BitVec.ofNat 64 240))] := evs_cons hx evs_nil
  have hA : ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      (∀ b ∈ ([] : List (BitVec 64)), BufOK guestC Γ1 p1 b.toNat 20) →
      ArgsOK guestC Γ1 p1 dlgSg.params [.val (.word (e + BitVec.ofNat 64 240))] := by
    intro Γ1 p1 hrun hch _ _
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | i
    · simp only [dlgSg, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      exact ⟨_, rfl, addr_bufOK hfs hrun hch⟩
    · simp [dlgSg] at hpt
  refine hcq_decCall (Q := QC) (FunSpec.and (FunSpec.and (sumSpecA_relX hD) dlg_fp)
      (dlg_val guestCtx_code)) hcf (fun ro t l h => qcall_loc h l) ?_ ?_ ?_
  · intro vs hvs callee
    rw [hvs0] at hvs; cases hvs
    obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, -, -⟩ := hu
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hrun.2.2.2.2.2.1
    exact ⟨Γ1, p1, hGe, (ptrsOf_congr rfl).trans hrun.2.1,
      hA Γ1 p1 hrun hch hE hB, ecoCaps_reqOK_c hGe (jrNZ_congr rfl hJ)⟩
  · intro vs hvs callee r st ⟨⟨hR, hfk⟩, _⟩ habn
    rw [hvs0] at hvs
    cases hvs
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨hJ2, ⟨Γ1, Γ2, p2, hrun2, hch2, hE2, -, -⟩, hΦ2, hact2, -, -⟩ := kcall_tabQ hfs
        (fun g h => h) dlgE_dlg hu hA hR
        (hfk (good_of_abn habn) hna) (good_of_abn habn) hna
      exact qcall_of_gk ha0 (d := 0)
        ⟨⟨hJ2, Γ2, p2, hrun2, hch2, hE2⟩, by omega, hact2⟩ (by rw [rbd_abn habn]) r rfl hna
  · intro vs hvs callee v st ⟨⟨hR, hfk⟩, hV⟩ hsh
    rw [hvs0] at hvs
    cases hvs
    have hg : Good (some (PanSemResultExact.returned v)) := by simp [Good]
    obtain ⟨hJ2, ⟨Γ1, Γ2, p2, hrun2, hch2, hE2, -, hQ⟩, hΦ2, hact2, hkE, hkX⟩ := kcall_tabQ hfs
      (fun g h => h) dlgE_dlg hu hA hR (hfk hg (not_abortive_ret v)) hg
      (not_abortive_ret v)
    obtain ⟨a, b, cc, rfl, hab⟩ := hV hg v rfl
    have hab' : a = 0 → b = e + BitVec.ofNat 64 240 := fun h => by
      have := hab h
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at this
      exact this.symm
    refine hk a b cc st ⟨hJ2, ⟨Γ2, p2, hrun2, hch2, hE2, fun b' hb' => ?_⟩, hΦ2, hact2⟩ hab'
      (fun j hj => hkE j hj (by rw [evKs_dlg]; simp)) hkX
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hb'
    subst b'
    by_cases ha : a = 0
    · rw [hab' ha]; exact addr_bufOK hfs hrun2 hch2
    · exact hQ a b cc rfl ha p2 hrun2.2.1

/-- **`var code = ext_code_of(x); k`** with `x` a tracked block: `code = <c, n>`,
`n + 63 < 2^64`. -/
theorem hcq_eco (hE0 : EcoHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {rn : MlS}
    {x : ExpHOL 64} {k : ProgHOL 64} {d : Nat} {b : BitVec 64} {u0 : State σ} (hu : KC [b] d u0)
    (hx : ev u0 x = some (.val (.word b)))
    {Bf Bk : Nat}
    (hcf : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "ext_code_of")
      M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.ecoCaps s Γ) Bf)
    (hk : ∀ (cc n : BitVec 64) (st : State σ), KC [] d st → n.toNat + 63 < 2 ^ 64 →
      (∀ j ∈ evProtSlots, fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn (wv [cc, n]) { st with locals := u0.locals })
        k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn (shK 2) (nm "ext_code_of") [x] k) QC (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hvs0 : evs u0 [x] = some [.val (.word b)] := evs_cons hx evs_nil
  have hA : ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      (∀ b' ∈ [b], BufOK guestC Γ1 p1 b'.toNat 20) →
      ArgsOK guestC Γ1 p1 eocSg.params [.val (.word b)] := by
    intro Γ1 p1 hrun hch hE hB
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | i
    · simp only [eocSg, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      exact ⟨_, rfl, hB b (by simp)⟩
    · simp [eocSg] at hpt
  refine hcq_decCall (Q := QC) (FunSpec.and (sumSpecA_relX hE0) eoc_fp) hcf
    (fun ro t l h => qcall_loc h l) ?_ ?_ ?_
  · intro vs hvs callee
    rw [hvs0] at hvs; cases hvs
    obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, -, -⟩ := hu
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hrun.2.2.2.2.2.1
    exact ⟨Γ1, p1, hGe, (ptrsOf_congr rfl).trans hrun.2.1,
      hA Γ1 p1 hrun hch hE hB, ecoCaps_reqOK_c hGe (jrNZ_congr rfl hJ)⟩
  · intro vs hvs callee r st ⟨hR, hfk⟩ habn
    rw [hvs0] at hvs
    cases hvs
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨hJ2, ⟨Γ1, Γ2, p2, hrun2, hch2, hE2, -, -⟩, hΦ2, hact2, -, -⟩ := kcall_tabQ hfs
        (fun g h => h) dlgE_eco hu hA hR (hfk (good_of_abn habn) hna) (good_of_abn habn) hna
      exact qcall_of_gk ha0 (d := 0)
        ⟨⟨hJ2, Γ2, p2, hrun2, hch2, hE2⟩, by omega, hact2⟩ (by rw [rbd_abn habn]) r rfl hna
  · intro vs hvs callee v st ⟨hR, hfk⟩ hsh
    rw [hvs0] at hvs
    cases hvs
    have hg : Good (some (PanSemResultExact.returned v)) := by simp [Good]
    obtain ⟨hJ2, ⟨Γ1, Γ2, p2, hrun2, hch2, hE2, -, hQ⟩, hΦ2, hact2, hkE, hkX⟩ := kcall_tabQ hfs
      (fun g h => h) dlgE_eco hu hA hR (hfk hg (not_abortive_ret v)) hg (not_abortive_ret v)
    obtain ⟨cc, n, rfl⟩ := wv2_of hsh
    exact hk cc n st ⟨hJ2, ⟨Γ2, p2, hrun2, hch2, hE2, fun b' hb' => by cases hb'⟩, hΦ2, hact2⟩
      (hQ cc n rfl) (fun j hj => hkE j hj (by rw [evKs_eoc]; simp)) hkX

/-- **`var dl = calculate_delegation_cost(to); k`** (`to = ev + 240`): `dl = <a, b, c>` with
`a = 0 → b = to`, and `b` a tracked block afterwards. -/
theorem hcq_dlgB (hD : DlgHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {rn : MlS}
    {x : ExpHOL 64} {k : ProgHOL 64} {Bs : List (BitVec 64)} {d : Nat} {u0 : State σ} (hu : KC Bs d u0)
    (hx : ev u0 x = some (.val (.word (e + BitVec.ofNat 64 240))))
    {Bf Bk : Nat}
    (hcf : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "calculate_delegation_cost")
      M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.ecoCaps s Γ) Bf)
    (hk : ∀ (a b cc : BitVec 64) (st : State σ), KC (b :: Bs) d st → (a = 0 → b = e + BitVec.ofNat 64 240) →
      (∀ j ∈ evProtSlots, fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn (wv [a, b, cc]) { st with locals := u0.locals })
        k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn (shK 3) (nm "calculate_delegation_cost") [x] k)
      QC (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hvs0 : evs u0 [x] = some [.val (.word (e + BitVec.ofNat 64 240))] := evs_cons hx evs_nil
  have hA : ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) →
      ArgsOK guestC Γ1 p1 dlgSg.params [.val (.word (e + BitVec.ofNat 64 240))] := by
    intro Γ1 p1 hrun hch _ _
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | i
    · simp only [dlgSg, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      exact ⟨_, rfl, addr_bufOK hfs hrun hch⟩
    · simp [dlgSg] at hpt
  refine hcq_decCall (Q := QC) (FunSpec.and (FunSpec.and (sumSpecA_relX hD) dlg_fp)
      (dlg_val guestCtx_code)) hcf (fun ro t l h => qcall_loc h l) ?_ ?_ ?_
  · intro vs hvs callee
    rw [hvs0] at hvs; cases hvs
    obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, -, -⟩ := hu
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hrun.2.2.2.2.2.1
    exact ⟨Γ1, p1, hGe, (ptrsOf_congr rfl).trans hrun.2.1,
      hA Γ1 p1 hrun hch hE hB, ecoCaps_reqOK_c hGe (jrNZ_congr rfl hJ)⟩
  · intro vs hvs callee r st ⟨⟨hR, hfk⟩, _⟩ habn
    rw [hvs0] at hvs
    cases hvs
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨hJ2, ⟨Γ1, Γ2, p2, hrun2, hch2, hE2, -, -⟩, hΦ2, hact2, -, -⟩ := kcall_tabQ hfs
        (fun g h => h) dlgE_dlg hu hA hR
        (hfk (good_of_abn habn) hna) (good_of_abn habn) hna
      exact qcall_of_gk ha0 (d := 0)
        ⟨⟨hJ2, Γ2, p2, hrun2, hch2, hE2⟩, by omega, hact2⟩ (by rw [rbd_abn habn]) r rfl hna
  · intro vs hvs callee v st ⟨⟨hR, hfk⟩, hV⟩ hsh
    rw [hvs0] at hvs
    cases hvs
    have hg : Good (some (PanSemResultExact.returned v)) := by simp [Good]
    obtain ⟨hJ2, ⟨Γ1, Γ2, p2, hrun2, hch2, hE2, hBs, hQ⟩, hΦ2, hact2, hkE, hkX⟩ := kcall_tabQ hfs
      (fun g h => h) dlgE_dlg hu hA hR (hfk hg (not_abortive_ret v)) hg
      (not_abortive_ret v)
    obtain ⟨a, b, cc, rfl, hab⟩ := hV hg v rfl
    have hab' : a = 0 → b = e + BitVec.ofNat 64 240 := fun h => by
      have := hab h
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at this
      exact this.symm
    refine hk a b cc st ⟨hJ2, ⟨Γ2, p2, hrun2, hch2, hE2, fun b' hb' => ?_⟩, hΦ2, hact2⟩ hab'
      (fun j hj => hkE j hj (by rw [evKs_dlg]; simp)) hkX
    rcases List.mem_cons.mp hb' with hb' | hb'
    · subst b'
      by_cases ha : a = 0
      · rw [hab' ha]; exact addr_bufOK hfs hrun2 hch2
      · exact hQ a b cc rfl ha p2 hrun2.2.1
    · exact hBs _ hb'

/-- **`var code = ext_code_of(x); k`** with `x` a tracked block: `code = <c, n>`,
`n + 63 < 2^64`. -/
theorem hcq_ecoB (hE0 : EcoHyp σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {rn : MlS}
    {x : ExpHOL 64} {k : ProgHOL 64} {d : Nat} {b : BitVec 64} {Bs : List (BitVec 64)} {u0 : State σ} (hu : KC Bs d u0) (hbB : b ∈ Bs)
    (hx : ev u0 x = some (.val (.word b)))
    {Bf Bk : Nat}
    (hcf : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "ext_code_of")
      M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.ecoCaps s Γ) Bf)
    (hk : ∀ (cc n : BitVec 64) (st : State σ), KC Bs d st → n.toNat + 63 < 2 ^ 64 →
      (∀ j ∈ evProtSlots, fld st.memory e (8 * j) = fld u0.memory e (8 * j)) →
      fld st.memory e 112 = fld u0.memory e 112 →
      HC σ guestCtx (fun t => t = setVarHOLFinite rn (wv [cc, n]) { st with locals := u0.locals })
        k QC Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn (shK 2) (nm "ext_code_of") [x] k) QC (1 + Bf + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hvs0 : evs u0 [x] = some [.val (.word b)] := evs_cons hx evs_nil
  have hA : ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      (∀ b' ∈ Bs, BufOK guestC Γ1 p1 b'.toNat 20) →
      ArgsOK guestC Γ1 p1 eocSg.params [.val (.word b)] := by
    intro Γ1 p1 hrun hch hE hB
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | i
    · simp only [eocSg, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      exact ⟨_, rfl, hB b hbB⟩
    · simp [eocSg] at hpt
  refine hcq_decCall (Q := QC) (FunSpec.and (sumSpecA_relX hE0) eoc_fp) hcf
    (fun ro t l h => qcall_loc h l) ?_ ?_ ?_
  · intro vs hvs callee
    rw [hvs0] at hvs; cases hvs
    obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, -, -⟩ := hu
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hrun.2.2.2.2.2.1
    exact ⟨Γ1, p1, hGe, (ptrsOf_congr rfl).trans hrun.2.1,
      hA Γ1 p1 hrun hch hE hB, ecoCaps_reqOK_c hGe (jrNZ_congr rfl hJ)⟩
  · intro vs hvs callee r st ⟨hR, hfk⟩ habn
    rw [hvs0] at hvs
    cases hvs
    exact fun r' hr' hna => by
      cases hr'
      obtain ⟨hJ2, ⟨Γ1, Γ2, p2, hrun2, hch2, hE2, -, -⟩, hΦ2, hact2, -, -⟩ := kcall_tabQ hfs
        (fun g h => h) dlgE_eco hu hA hR (hfk (good_of_abn habn) hna) (good_of_abn habn) hna
      exact qcall_of_gk ha0 (d := 0)
        ⟨⟨hJ2, Γ2, p2, hrun2, hch2, hE2⟩, by omega, hact2⟩ (by rw [rbd_abn habn]) r rfl hna
  · intro vs hvs callee v st ⟨hR, hfk⟩ hsh
    rw [hvs0] at hvs
    cases hvs
    have hg : Good (some (PanSemResultExact.returned v)) := by simp [Good]
    obtain ⟨hJ2, ⟨Γ1, Γ2, p2, hrun2, hch2, hE2, hBs, hQ⟩, hΦ2, hact2, hkE, hkX⟩ := kcall_tabQ hfs
      (fun g h => h) dlgE_eco hu hA hR (hfk hg (not_abortive_ret v)) hg (not_abortive_ret v)
    obtain ⟨cc, n, rfl⟩ := wv2_of hsh
    exact hk cc n st ⟨hJ2, ⟨Γ2, p2, hrun2, hch2, hE2, hBs⟩, hΦ2, hact2⟩
      (hQ cc n rfl) (fun j hj => hkE j hj (by rw [evKs_eoc]; simp)) hkX


/-- **`st ev + 64, GAS + y; kont`** on `KCall []`: `Φ` grows by at most `y`. -/
theorem hcq_st64 (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {e1 : ExpHOL 64} {kont : ProgHOL 64} {d : Nat}
    {y : BitVec 64} {u0 : State σ} (hu : KC [] d u0)
    (hx : ∀ v, ev u0 e1 = some v → v = .val (.word (fld u0.memory e 64 + y))) (hd : y.toNat + 1 ≤ d)
    {Bs' Bk : Nat} (hcs : Cost σ guestCtx (stG "ev" 64 e1) Bs')
    (hc : ∀ st : State σ, KC [] (d - y.toNat) st → st.locals = u0.locals →
      HC σ guestCtx (fun t => t = st) kont Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (stG "ev" 64 e1) kont) Q (Bs' + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hgk := kcall_gk hu
  refine hc_seq (R := fun ro t => ro = none ∧ KC [] (d - y.toNat) t ∧ t.locals = u0.locals) (hc_cost ?_ hcs)
    (fun r t _ hr _ h => absurd h.1 hr) (hc_pt fun t ⟨_, h1, h2⟩ => hc t h1 h2)
  refine hoareG_stG fun s _ hs G v hG hv => ?_
  subst s
  rw [gk_gword hfs hgk, Option.some.injEq] at hG
  subst hG
  rw [hx v hv]
  refine ⟨_, rfl, fun _ => ⟨rfl, ?_, rfl⟩⟩
  refine (kcall_top hfs hu (d' := d - y.toNat)
    (t := { u0 with memory := upd u0.memory (e + BitVec.ofNat 64 64) (fld u0.memory e 64 + y) })
    (modifiesOnly_upd (modifiesOnly_refl _ _)
    (show TopCells e c (e + BitVec.ofNat 64 64) from Or.inl ⟨8, by simp [evDriverSlots], rfl⟩) _)
    rfl rfl rfl (by omega) fun Γ1 hG1 hch1 hch2 hrest => ?_).1
  have := phi_store64 hF hfs hG1 hch1 hch2 (x := fld u0.memory e 64 + y) rfl hrest
  have h2 := Calls.add_toNat_le (fld u0.memory e 64) y
  omega

/-- **`st ev + 64, GAS + y; kont`** on `KCall Bs`: `Φ` grows by at most `y`. -/
theorem hcq_st64B (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {e1 : ExpHOL 64} {kont : ProgHOL 64} {Bs : List (BitVec 64)} {d : Nat}
    {y : BitVec 64} {u0 : State σ} (hu : KC Bs d u0)
    (hx : ∀ v, ev u0 e1 = some v → v = .val (.word (fld u0.memory e 64 + y))) (hd : y.toNat + 1 ≤ d)
    {Bs' Bk : Nat} (hcs : Cost σ guestCtx (stG "ev" 64 e1) Bs')
    (hc : ∀ st : State σ, KC Bs (d - y.toNat) st → st.locals = u0.locals →
      HC σ guestCtx (fun t => t = st) kont Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (stG "ev" 64 e1) kont) Q (Bs' + Bk) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hgk := kcall_gk hu
  refine hc_seq (R := fun ro t => ro = none ∧ KC Bs (d - y.toNat) t ∧ t.locals = u0.locals) (hc_cost ?_ hcs)
    (fun r t _ hr _ h => absurd h.1 hr) (hc_pt fun t ⟨_, h1, h2⟩ => hc t h1 h2)
  refine hoareG_stG fun s _ hs G v hG hv => ?_
  subst s
  rw [gk_gword hfs hgk, Option.some.injEq] at hG
  subst hG
  rw [hx v hv]
  refine ⟨_, rfl, fun _ => ⟨rfl, ?_, rfl⟩⟩
  refine (kcall_top hfs hu (d' := d - y.toNat)
    (t := { u0 with memory := upd u0.memory (e + BitVec.ofNat 64 64) (fld u0.memory e 64 + y) })
    (modifiesOnly_upd (modifiesOnly_refl _ _)
    (show TopCells e c (e + BitVec.ofNat 64 64) from Or.inl ⟨8, by simp [evDriverSlots], rfl⟩) _)
    rfl rfl rfl (by omega) fun Γ1 hG1 hch1 hch2 hrest => ?_).1
  have := phi_store64 hF hfs hG1 hch1 hch2 (x := fld u0.memory e 64 + y) rfl hrest
  have h2 := Calls.add_toNat_le (fld u0.memory e 64) y
  omega

/-- **`st ev + k, e1; kont`** into a driver slot `j ∉ {8, 24, 13}` on `KCall Bs`. -/
theorem hcq_stB (hfs : fs = (e, c) :: rest) {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {j k : Nat} (hk : k = 8 * j) (hj : j ∈ evDriverSlots)
    (hj8 : j ≠ 8) (hj24 : j ≠ 24) (hj13 : j ≠ 13) {e1 : ExpHOL 64} {kont : ProgHOL 64}
    {Bs : List (BitVec 64)} {d : Nat} {u0 : State σ} (hu : KC Bs d u0)
    (hx : ∀ v, ev u0 e1 = some v → ∃ x, v = .val (.word x))
    {Bs' Bk : Nat} (hcs : Cost σ guestCtx (stG "ev" k e1) Bs')
    (hc : ∀ (x : BitVec 64) (st : State σ), KC Bs d st →
      st.memory = upd u0.memory (e + BitVec.ofNat 64 k) x →
      st.locals = u0.locals → HC σ guestCtx (fun t => t = st) kont Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.seq (stG "ev" k e1) kont) Q (Bs' + Bk) := by
  have hgk := kcall_gk hu
  refine hc_seq (R := fun ro t => ro = none ∧ ∃ x, KC Bs d t ∧
      t.memory = upd u0.memory (e + BitVec.ofNat 64 k) x ∧ t.locals = u0.locals) (hc_cost ?_ hcs)
    (fun r t _ hr _ h => absurd h.1 hr)
    (hc_pt fun t ⟨_, x, h1, h2, h3⟩ => hc x t h1 h2 h3)
  refine hoareG_stG fun s _ hs G v hG hv => ?_
  subst s
  rw [gk_gword hfs hgk, Option.some.injEq] at hG
  subst hG
  obtain ⟨x, rfl⟩ := hx v hv
  refine ⟨x, rfl, fun _ => ⟨rfl, x, ?_, rfl, rfl⟩⟩
  subst hk
  exact kcall_topOther hfs hu hj hj8 hj24 hj13 rfl rfl rfl rfl

end steps

section gc
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
  {rest : List Frame}
variable [Fact (ChainOf s0 fs)] [Fact (Phi s0 ≤ 30000002)]

local notation "KC" => KCall Γ0 s0 p0 fs
local notation "QC" => QCall Γ0 s0

/-- **`x = generic_call(args)`** from `KCall [] d` with `d ≥ gas + 3`. -/
theorem hcq_gc (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) {x : MlS} {args : List (ExpHOL 64)}
    {d : Nat} {u0 : State σ} (hu : KC [] d u0)
    {gas res tgt ca tr st is isz os osz code cn dp nac : BitVec 64} {value : ValueHOL 64}
    (hargs : ∀ vs, evs u0 args = some vs → ∃ caller : BitVec 64,
      vs = gcArgs gas res value caller tgt ca tr st is isz os osz code cn dp nac ∧
      ∀ (Γ1 : Gam) (p1 : Ptrs),
        RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
        ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
        BufOK guestC Γ1 p1 caller.toNat 20 ∧ BufOK guestC Γ1 p1 tgt.toNat 20)
    (hsp : (fld u0.memory e evSp).toNat < (fld u0.memory e evStackCap).toNat)
    (hout : osz = 0 ∨ os.toNat + osz.toNat ≤ (fld u0.memory e evMemLen).toNat)
    (hisz : isz.toNat < 2 ^ 32)
    (hcn : cn.toNat + 63 < 2 ^ 64)
    (hd : gas.toNat + 3 ≤ d) {Bgc : Nat}
    (hcg : ∀ M, M ≤ 30000002 → CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "generic_call")
      (sgA 16 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))) (PreGC M) Bgc) :
    HC σ guestCtx (fun t => t = u0) (.call (some (some (.local, x), none)) (nm "generic_call") args)
      (QJ Γ0 s0) (1 + Bgc + 0) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, -⟩, hΦ0, -⟩ := hu
  have hG1 := hrun.2.2.2.2.2.1
  have hp1 := hrun.2.1
  have hspec := gc_sumSpecT_guestRh (σ := σ) hP (M := Phi u0 + gas.toNat + 2)
  have hpreC : ∀ vs, evs u0 args = some vs → ∀ callee,
      ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u0 callee) ∧
        ptrsOf (callEntryStateHOLFinite u0 callee) = some p ∧
        ArgsOK guestC Γ p (sgA 16 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))).params vs ∧
        PreGC (Phi u0 + gas.toNat + 2) vs (callEntryStateHOLFinite u0 callee) Γ := by
    intro vs hvs callee
    obtain ⟨caller, rfl, hbuf⟩ := hargs vs hvs
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hG1
    have hpe : ptrsOf (callEntryStateHOLFinite u0 callee) = some p1 := (ptrsOf_congr rfl).trans hp1
    obtain ⟨hb1, hb2⟩ := hbuf Γ1 p1 hrun hch hE
    exact ⟨Γ1, p1, hGe, hpe, argsOK_any (sgA_any 16 _) rfl,
      gas, res, caller, tgt, ca, tr, st, is, isz, os, osz, code, cn, dp, nac, value, rfl, fs, e, c,
        rest, chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch, hfs, hsp,
        hout, hisz, by have := phi_locFree.entry (σ := σ) u0 callee; omega, hcn, jrNZ_congr rfl hJ,
        chainE_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hE,
        fun p hp => by
          rw [hpe, Option.some.injEq] at hp
          subst hp
          exact ⟨hb1, hb2⟩⟩
  -- the summary's facts, for any result
  have key : ∀ vs, evs u0 args = some vs → ∀ callee r (stt : State σ),
      SumRelX guestC (Hooks.guestHooksR (σ := σ))
        (sgA 16 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))) (PreGC (Phi u0 + gas.toNat + 2))
        (fun _ _ Γ a => ¬ KCell guestC Γ a) QGC vs (callEntryStateHOLFinite u0 callee) r stt →
      Good (some r) → ¬ Abortive r →
      ∃ Γ', G guestC (Hooks.guestHooksR (σ := σ)) Γ' stt ∧ (∃ p', ptrsOf stt = some p') ∧
        JrNZ stt ∧ (∀ v, r = .returned v → ChainX guestC tEV tCK GP GR Γ' stt ∧ Phi stt + 1 ≤ Phi s0) ∧
        (∀ v, r = .exception nmEvmErr v → ChainX guestC tEV tCK GP GR Γ' stt ∧
          Phi stt + 1 ≤ Phi s0) ∧ KeepH guestC Γ0 Γ' s0 stt ∧
        (∀ v, r = .returned v → RootK s0 stt) ∧ (∀ v, r = .exception nmEvmErr v → RootK s0 stt) ∧
        BKeep guestC Γ0 s0 stt ∧ Ext Γ0 Γ' := by
    intro vs hvs callee r stt hR hg hna
    obtain ⟨caller, rfl, hbuf⟩ := hargs vs hvs
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hG1
    have hpe : ptrsOf (callEntryStateHOLFinite u0 callee) = some p1 := (ptrsOf_congr rfl).trans hp1
    obtain ⟨hb1, hb2⟩ := hbuf Γ1 p1 hrun hch hE
    have hpre : PreGC (Phi u0 + gas.toNat + 2)
        (gcArgs gas res value caller tgt ca tr st is isz os osz code cn dp nac)
        (callEntryStateHOLFinite u0 callee) Γ1 :=
      ⟨gas, res, caller, tgt, ca, tr, st, is, isz, os, osz, code, cn, dp, nac, value, rfl, fs, e, c,
        rest, chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch, hfs, hsp,
        hout, hisz, by have := phi_locFree.entry (σ := σ) u0 callee; omega, hcn, jrNZ_congr rfl hJ,
        chainE_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hE,
        fun p hp => by
          rw [hpe, Option.some.injEq] at hp
          subst hp
          exact ⟨hb1, hb2⟩⟩
    obtain ⟨Γ', q, q', hc, hQ⟩ := hR hg hna Γ1 hGe ⟨p1, hpe,
      argsOK_any (sgA_any 16 _) rfl⟩ hpre
    obtain rfl : q = p1 := Option.some.inj (hc.1.symm.trans hpe)
    have hΦe : Phi (callEntryStateHOLFinite u0 callee) = Phi u0 := phi_locFree.entry u0 callee
    obtain ⟨hq1, hq2⟩ := hQ gas rfl
    have hR0 : RootK s0 (callEntryStateHOLFinite u0 callee) :=
      rootK_congr (s := s0) (t := u0) rfl rfl rfl rfl (rootK_of_same (Fact.out : ChainOf s0 fs) hch.chain)
    have hcc : ChainOf (callEntryStateHOLFinite u0 callee) fs :=
      (chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch).chain
    refine ⟨Γ', hc.2.2.2.2.2.1, ⟨q', hc.2.1⟩,
      jrNZ_sumCore (by decide) (by decide) hc (jrNZ_congr rfl hJ), fun v hv => ?_, fun v hv => ?_,
      keepH_of_runT_sumCore hrun rfl hc,
      fun v hv => rootK_trans hR0 (hq1 v hv).2.2 ⟨fs, hcc⟩,
      fun v hv => rootK_trans hR0 (hq2 v hv).2.2 ⟨fs, hcc⟩,
      ⟨bkeep_of_runT_sumCore hrun rfl hGe (argsOK_any (sgA_any 16 _) rfl) hc (fun _ h => h),
        ext_trans hrun.2.2.2.1 hc.2.2.2.1⟩⟩
    · obtain ⟨h1, h2, -⟩ := hq1 v hv
      exact ⟨h1, by omega⟩
    · obtain ⟨h1, h2, -⟩ := hq2 v hv
      exact ⟨h1, by omega⟩
  refine hc_callA hspec (hcg (Phi u0 + gas.toNat + 2) (by have := (Fact.out : Phi s0 ≤ 30000002); omega)) (fun s _ hs vs hvs callee => by subst hs; exact hpreC vs hvs callee) ?_ ?_
  · intro s _ hs vs hvs callee v stt hR _ _
    subst hs
    obtain ⟨Γ', hG', ⟨q', hq'⟩, hJ', hret, -, hKe, hrk, -, hbk, hex⟩ := key vs hvs callee _ stt hR (by simp [Good])
      (not_abortive_ret v)
    obtain ⟨⟨fs', hch', hE'⟩, hΦ'⟩ := hret v rfl
    refine Or.inl ⟨rfl, kf1_congr (u := stt) ⟨hJ', ⟨Γ', q', fs', hG', hq', hch', hE', hKe, hrk v rfl, hbk, hex⟩, hΦ'⟩
      rfl rfl rfl rfl⟩
  · intro s _ hs vs hvs callee r stt hR _ habn
    subst hs
    refine Or.inr ⟨by simp, fun r' hr' hna => ?_⟩
    cases hr'
    obtain ⟨Γ', hG', -, hJ', hret, hexc, hKe, hrk, hrke, hbk, -⟩ := key vs hvs callee r stt hR (good_of_abn habn) hna
    refine ⟨Γ', (G_locFree hF.hooks stt _ _).mpr hG', ⟨fun v hv => ?_, fun v hv => ?_⟩,
      fun _ _ => jrNZ_congr rfl hJ', fun _ _ => jrNZ_congr rfl hJ',
      fun _ _ => keepH_congr rfl rfl hKe, fun _ _ => keepH_congr rfl rfl hKe,
      fun v hv => rootK_congr (s := s0) (t := stt) rfl rfl rfl rfl (hrk v hv),
      fun v hv => rootK_congr (s := s0) (t := stt) rfl rfl rfl rfl (hrke v hv),
      fun _ _ => bkeep_congr rfl rfl hbk, fun _ _ => bkeep_congr rfl rfl hbk⟩
    · obtain ⟨h1, h2⟩ := hret v hv
      have hpe : Phi (emptyLocalsHOLFinite stt) = Phi stt := phi_locFree stt _ _
      exact ⟨chainX_locFree.loc stt _ |>.mpr h1, by omega⟩
    · obtain ⟨h1, h2⟩ := hexc v hv
      have hpe : Phi (emptyLocalsHOLFinite stt) = Phi stt := phi_locFree stt _ _
      exact ⟨chainX_locFree.loc stt _ |>.mpr h1, by omega⟩

/-- **`x = generic_call(args)`** from `KCall [] d` with `d ≥ gas + 3`. -/
theorem hcq_gcB (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) {x : MlS} {args : List (ExpHOL 64)}
    {Bs : List (BitVec 64)} {d : Nat} {u0 : State σ} (hu : KC Bs d u0)
    {gas res tgt ca tr st is isz os osz code cn dp nac : BitVec 64} {value : ValueHOL 64}
    (hargs : ∀ vs, evs u0 args = some vs → ∃ caller : BitVec 64,
      vs = gcArgs gas res value caller tgt ca tr st is isz os osz code cn dp nac ∧
      ∀ (Γ1 : Gam) (p1 : Ptrs),
        RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
        ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
        (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) →
        BufOK guestC Γ1 p1 caller.toNat 20 ∧ BufOK guestC Γ1 p1 tgt.toNat 20)
    (hsp : (fld u0.memory e evSp).toNat < (fld u0.memory e evStackCap).toNat)
    (hout : osz = 0 ∨ os.toNat + osz.toNat ≤ (fld u0.memory e evMemLen).toNat)
    (hisz : isz.toNat < 2 ^ 32)
    (hcn : cn.toNat + 63 < 2 ^ 64)
    (hd : gas.toNat + 3 ≤ d) {Bgc : Nat}
    (hcg : ∀ M, M ≤ 30000002 → CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "generic_call")
      (sgA 16 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))) (PreGC M) Bgc) :
    HC σ guestCtx (fun t => t = u0) (.call (some (some (.local, x), none)) (nm "generic_call") args)
      (QJ Γ0 s0) (1 + Bgc + 0) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, hΦ0, -⟩ := hu
  have hG1 := hrun.2.2.2.2.2.1
  have hp1 := hrun.2.1
  have hspec := gc_sumSpecT_guestRh (σ := σ) hP (M := Phi u0 + gas.toNat + 2)
  have hpreC : ∀ vs, evs u0 args = some vs → ∀ callee,
      ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u0 callee) ∧
        ptrsOf (callEntryStateHOLFinite u0 callee) = some p ∧
        ArgsOK guestC Γ p (sgA 16 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))).params vs ∧
        PreGC (Phi u0 + gas.toNat + 2) vs (callEntryStateHOLFinite u0 callee) Γ := by
    intro vs hvs callee
    obtain ⟨caller, rfl, hbuf⟩ := hargs vs hvs
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hG1
    have hpe : ptrsOf (callEntryStateHOLFinite u0 callee) = some p1 := (ptrsOf_congr rfl).trans hp1
    obtain ⟨hb1, hb2⟩ := hbuf Γ1 p1 hrun hch hE hB
    exact ⟨Γ1, p1, hGe, hpe, argsOK_any (sgA_any 16 _) rfl,
      gas, res, caller, tgt, ca, tr, st, is, isz, os, osz, code, cn, dp, nac, value, rfl, fs, e, c,
        rest, chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch, hfs, hsp,
        hout, hisz, by have := phi_locFree.entry (σ := σ) u0 callee; omega, hcn, jrNZ_congr rfl hJ,
        chainE_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hE,
        fun p hp => by
          rw [hpe, Option.some.injEq] at hp
          subst hp
          exact ⟨hb1, hb2⟩⟩
  -- the summary's facts, for any result
  have key : ∀ vs, evs u0 args = some vs → ∀ callee r (stt : State σ),
      SumRelX guestC (Hooks.guestHooksR (σ := σ))
        (sgA 16 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))) (PreGC (Phi u0 + gas.toNat + 2))
        (fun _ _ Γ a => ¬ KCell guestC Γ a) QGC vs (callEntryStateHOLFinite u0 callee) r stt →
      Good (some r) → ¬ Abortive r →
      ∃ Γ', G guestC (Hooks.guestHooksR (σ := σ)) Γ' stt ∧ (∃ p', ptrsOf stt = some p') ∧
        JrNZ stt ∧ (∀ v, r = .returned v → ChainX guestC tEV tCK GP GR Γ' stt ∧ Phi stt + 1 ≤ Phi s0) ∧
        (∀ v, r = .exception nmEvmErr v → ChainX guestC tEV tCK GP GR Γ' stt ∧
          Phi stt + 1 ≤ Phi s0) ∧ KeepH guestC Γ0 Γ' s0 stt ∧
        (∀ v, r = .returned v → RootK s0 stt) ∧ (∀ v, r = .exception nmEvmErr v → RootK s0 stt) ∧
        BKeep guestC Γ0 s0 stt ∧ Ext Γ0 Γ' := by
    intro vs hvs callee r stt hR hg hna
    obtain ⟨caller, rfl, hbuf⟩ := hargs vs hvs
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
      (G_locFree hF.hooks u0 _ _).mpr hG1
    have hpe : ptrsOf (callEntryStateHOLFinite u0 callee) = some p1 := (ptrsOf_congr rfl).trans hp1
    obtain ⟨hb1, hb2⟩ := hbuf Γ1 p1 hrun hch hE hB
    have hpre : PreGC (Phi u0 + gas.toNat + 2)
        (gcArgs gas res value caller tgt ca tr st is isz os osz code cn dp nac)
        (callEntryStateHOLFinite u0 callee) Γ1 :=
      ⟨gas, res, caller, tgt, ca, tr, st, is, isz, os, osz, code, cn, dp, nac, value, rfl, fs, e, c,
        rest, chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch, hfs, hsp,
        hout, hisz, by have := phi_locFree.entry (σ := σ) u0 callee; omega, hcn, jrNZ_congr rfl hJ,
        chainE_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hE,
        fun p hp => by
          rw [hpe, Option.some.injEq] at hp
          subst hp
          exact ⟨hb1, hb2⟩⟩
    obtain ⟨Γ', q, q', hc, hQ⟩ := hR hg hna Γ1 hGe ⟨p1, hpe,
      argsOK_any (sgA_any 16 _) rfl⟩ hpre
    obtain rfl : q = p1 := Option.some.inj (hc.1.symm.trans hpe)
    have hΦe : Phi (callEntryStateHOLFinite u0 callee) = Phi u0 := phi_locFree.entry u0 callee
    obtain ⟨hq1, hq2⟩ := hQ gas rfl
    have hR0 : RootK s0 (callEntryStateHOLFinite u0 callee) :=
      rootK_congr (s := s0) (t := u0) rfl rfl rfl rfl (rootK_of_same (Fact.out : ChainOf s0 fs) hch.chain)
    have hcc : ChainOf (callEntryStateHOLFinite u0 callee) fs :=
      (chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch).chain
    refine ⟨Γ', hc.2.2.2.2.2.1, ⟨q', hc.2.1⟩,
      jrNZ_sumCore (by decide) (by decide) hc (jrNZ_congr rfl hJ), fun v hv => ?_, fun v hv => ?_,
      keepH_of_runT_sumCore hrun rfl hc,
      fun v hv => rootK_trans hR0 (hq1 v hv).2.2 ⟨fs, hcc⟩,
      fun v hv => rootK_trans hR0 (hq2 v hv).2.2 ⟨fs, hcc⟩,
      ⟨bkeep_of_runT_sumCore hrun rfl hGe (argsOK_any (sgA_any 16 _) rfl) hc (fun _ h => h),
        ext_trans hrun.2.2.2.1 hc.2.2.2.1⟩⟩
    · obtain ⟨h1, h2, -⟩ := hq1 v hv
      exact ⟨h1, by omega⟩
    · obtain ⟨h1, h2, -⟩ := hq2 v hv
      exact ⟨h1, by omega⟩
  refine hc_callA hspec (hcg (Phi u0 + gas.toNat + 2) (by have := (Fact.out : Phi s0 ≤ 30000002); omega)) (fun s _ hs vs hvs callee => by subst hs; exact hpreC vs hvs callee) ?_ ?_
  · intro s _ hs vs hvs callee v stt hR _ _
    subst hs
    obtain ⟨Γ', hG', ⟨q', hq'⟩, hJ', hret, -, hKe, hrk, -, hbk, hex⟩ := key vs hvs callee _ stt hR (by simp [Good])
      (not_abortive_ret v)
    obtain ⟨⟨fs', hch', hE'⟩, hΦ'⟩ := hret v rfl
    refine Or.inl ⟨rfl, kf1_congr (u := stt) ⟨hJ', ⟨Γ', q', fs', hG', hq', hch', hE', hKe, hrk v rfl, hbk, hex⟩, hΦ'⟩
      rfl rfl rfl rfl⟩
  · intro s _ hs vs hvs callee r stt hR _ habn
    subst hs
    refine Or.inr ⟨by simp, fun r' hr' hna => ?_⟩
    cases hr'
    obtain ⟨Γ', hG', -, hJ', hret, hexc, hKe, hrk, hrke, hbk, -⟩ := key vs hvs callee r stt hR (good_of_abn habn) hna
    refine ⟨Γ', (G_locFree hF.hooks stt _ _).mpr hG', ⟨fun v hv => ?_, fun v hv => ?_⟩,
      fun _ _ => jrNZ_congr rfl hJ', fun _ _ => jrNZ_congr rfl hJ',
      fun _ _ => keepH_congr rfl rfl hKe, fun _ _ => keepH_congr rfl rfl hKe,
      fun v hv => rootK_congr (s := s0) (t := stt) rfl rfl rfl rfl (hrk v hv),
      fun v hv => rootK_congr (s := s0) (t := stt) rfl rfl rfl rfl (hrke v hv),
      fun _ _ => bkeep_congr rfl rfl hbk, fun _ _ => bkeep_congr rfl rfl hbk⟩
    · obtain ⟨h1, h2⟩ := hret v hv
      have hpe : Phi (emptyLocalsHOLFinite stt) = Phi stt := phi_locFree stt _ _
      exact ⟨chainX_locFree.loc stt _ |>.mpr h1, by omega⟩
    · obtain ⟨h1, h2⟩ := hexc v hv
      have hpe : Phi (emptyLocalsHOLFinite stt) = Phi stt := phi_locFree stt _ _
      exact ⟨chainX_locFree.loc stt _ |>.mpr h1, by omega⟩


end gc

end InitECandidate.Solver.MemSafe.Calls
#print axioms InitECandidate.Solver.MemSafe.Calls.hc_callA
#print axioms InitECandidate.Solver.MemSafe.Calls.hc_unseq
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_csg
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_credit
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_sd
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_emX
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_emB
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_dlg
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_eco
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_dlgB
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_ecoB
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_st64
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_st64B
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_stB
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_gc
#print axioms InitECandidate.Solver.MemSafe.Calls.hcq_gcB
