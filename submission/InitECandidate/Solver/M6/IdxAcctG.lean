import InitECandidate.Solver.Band6.GptsK
import InitECandidate.Solver.Band3.WsShortFastG
import InitECandidate.Solver.MemSafe.Bal.IdxAcct
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Band5.Idx

/-!
# G-aware `get_pre_tx_account` (`289B` vs `4.80T`) and `idx_start_account` (`533B` vs `5.08T`)

Using `Band3.WsShortFastG.gao_cost_G` (`64.90B`) inside `get_pre_tx_account` and `idx_start_account`,
drops `ubLoop1` in `update_builder_from_tx` from `0.200 × 10^24` down to `~0.010 × 10^24`!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.M6.IdxAcctG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Bal InitECandidate.Solver.Band3
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.Band6

variable {σ : Type}

/-! ## 1. `get_pre_tx_account` under `G ∧ RprPre` (`bGptaG ≈ 289.3B`) -/

def bHtabGetH23 : Nat := 44023414832
def bRpsrH23 : Nat := 180388626655
def bHtabSetH23 : Nat := 180388626654
def bCopyH23 : Nat := 9663676429

private theorem cHtabGetH23 : CalleeCost σ guestCtx (nm "htab_get") bHtabGetH23 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
private theorem cRpsrH23 : CalleeCost σ guestCtx (nm "record_pre_state_read") bRpsrH23 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
private theorem cHtabSetH23 : CalleeCost σ guestCtx (nm "htab_set") bHtabSetH23 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
private theorem cMemzeroH23 : CalleeCost σ guestCtx (nm "memzero") bCopyH23 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
private theorem cMemcpyH23 : CalleeCost σ guestCtx (nm "memcpy") bCopyH23 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
private theorem cStleH23 : CalleeCost σ guestCtx (nm "st_le64") 2 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
private theorem cAllocH23 : CalleeCost σ guestCtx (nm "alloc") 2 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

def bGptaG : Nat :=
  1 + bHtabGetH23 + ((1 + bRpsrH23 + 0) + (1 + Band3.WsShortFastG.gaoPFastG + 0))

theorem gpta_cost_G :
    CondCost σ guestCtx Types.guestC (guestHooksR (σ := σ)) (nm "get_pre_tx_account")
      rprSig RprPre bGptaG := by
  have hH := guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hA⟩ := lookupCode_one code_get_pre_tx_account hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, ADDR, hvs, hBs, hkey⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs
  have main : Inv.CostP σ guestCtx (PGt Types.guestC (guestHooksR (σ := σ)) (AK ADDR))
      gpBody bGptaG := by
    unfold gpBody gpTail bGptaG
    refine costP_decCall_SG (Aux' := AK ADDR) (sa_of_cs InitECandidate.Solver.Band5.cs_get) (by decide_cbv)
      (PreC := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cHtabGetH23)
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ _ vs hvs callee => ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v _ hG hA hvs _ hcore hq hgw =>
        ak_step hA (stp_of_core_s hH hG hcore) hgw (lk_sv (by decide) v st s.locals)) ?_
    have htail : Inv.CostP σ guestCtx (PGt Types.guestC (guestHooksR (σ := σ)) (AK ADDR))
        (.seq (.call (some (none, none)) (nm "record_pre_state_read") [lv (nm "addr")])
          (.decCall (nm "a") .one (nm "ws_get_account_optional") [lv (nm "addr")] (.return (lv (nm "a")))))
        ((1 + bRpsrH23 + 0) + (1 + Band3.WsShortFastG.gaoPFastG + 0)) := by
      refine costP_seq_callD_SG (Aux' := AK ADDR) (sumSpec_record_pre_state_read_k (σ := σ)) (by decide_cbv)
        (PreC := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cRpsrH23)
        (fun _ _ _ _ _ _ => trivial)
        (fun s _ Γ p _ _ hA vs hvs callee => by
          obtain rfl := evs_lv1 hA.2.2 hvs
          exact ⟨hargs_any (by simp [rprSig]) rfl hvs, ADDR, rfl, hA.1, hA.2.1⟩)
        (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq hgw =>
          ak_step hA (stp_of_core_s hH hG hcore) hgw rfl) ?_
      refine Band.costP_decCall (Band3.WsShortFastG.gao_cost_G (σ := σ)) ?_ (funSpec_true _) ?_
      · intro s _ ⟨Γ, p, hG, hp, _⟩ _ _ cal
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp⟩
      · intro _ _ _ _ _ _ _ _ _ _ _
        exact Inv.costP_of_cost (cost_return _)
    exact costP_guard htail
  exact main s hs ⟨Γ, p, hG, hp, hBs, hkey, by rw [hloc]; exact hA⟩ hg

/-! ## 2. `idx_start_account` under `G ∧ IaPre` (`bIsaG ≈ 572B`) -/

def bIaRecBody : Nat :=
  (1 + bCopyH23 + 0) + ((1 + bCopyH23 + 0) + (max (1 + bCopyH23 + 0) 0 +
    ((1 + 2 + 0) + ((1 + bCopyH23 + 0) + ((1 + bHtabSetH23 + 0) + 0)))))

private theorem iaRecBody_cost : Cost σ guestCtx iaRecBody bIaRecBody := by
  unfold iaRecBody iaFill iaSt iaMc bIaRecBody
  exact (cost_seq (cost_call (Bh := 0) cMemzeroH23 (fun _ _ _ _ h => by cases h)) <|
    cost_seq (cost_call (Bh := 0) cMemcpyH23 (fun _ _ _ _ h => by cases h)) <|
    cost_seq (cost_ite
      (cost_seq (cost_store _ _) <| cost_seq (cost_store _ _) <| cost_seq (cost_store _ _) <|
        cost_call (Bh := 0) cMemcpyH23 (fun _ _ _ _ h => by cases h))
      cost_skip) <|
    cost_seq (cost_call (Bh := 0) cStleH23 (fun _ _ _ _ h => by cases h)) <|
    cost_seq (cost_call (Bh := 0) cMemcpyH23 (fun _ _ _ _ h => by cases h)) <|
    cost_seq (cost_call (Bh := 0) cHtabSetH23 (fun _ _ _ _ h => by cases h)) <|
    cost_return _).mono (by omega)

def bIsaG : Nat :=
  (1 + 2 + 0) + ((1 + bCopyH23 + 0) + (1 + bHtabGetH23 + (1 + bGptaG + (1 + 2 + bIaRecBody))))

theorem isa_cost_G :
    CondCost σ guestCtx Types.guestC (guestHooksR (σ := σ)) (nm "idx_start_account")
      rprSig IaPre bIsaG := by
  have hH := guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hA⟩ := lookupCode_one code_idx_start_account hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, ADDR, hvs, hBs, hkey, ⟨KB, hKBg, oK, hoK, hKb, hKt⟩, _⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs
  let AKi (s : State σ) (Γ : Gam) (_p : Ptrs) : Prop :=
    AK ADDR s Γ _p ∧ s.locals.lookup (nm "kb") = some (.val (.word KB)) ∧
    ∃ oK ∈ Γ, oK.base = KB ∧ oK.ty = tB64
  have hAKi_step : ∀ {s s' : State σ} {Γ Γ' : Gam} {p p' : Ptrs}, AKi s Γ p → Stp Γ Γ' p p' →
      (∀ g ∈ bal4, s'.globals.lookup g = s.globals.lookup g) →
      s'.locals.lookup (nm "addr") = s.locals.lookup (nm "addr") →
      s'.locals.lookup (nm "kb") = s.locals.lookup (nm "kb") → AKi s' Γ' p' := by
    intro s s' Γ Γ' p p' ⟨hA, hkb, oK, hoK, hKb, hKt⟩ hstp hgw hla hlkb
    obtain ⟨oK', hoK', hKb', hKt', -⟩ := hstp.2.2.2.1 oK hoK
    exact ⟨ak_step hA hstp hgw hla, by rw [hlkb]; exact hkb, oK', hoK', hKb'.trans hKb, hKt'.trans hKt⟩
  have hBody : Inv.CostP σ guestCtx (PGt Types.guestC (guestHooksR (σ := σ)) AKi)
      (.seq iaSt (.seq iaMc iaLook)) bIsaG := by
    unfold iaSt iaMc iaLook iaMiss bIsaG
    refine costP_seq_callD_SG (Aux' := AKi) (sa_of_cs InitECandidate.Solver.Band5.cs_stle) (by decide_cbv)
      (PreC := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cStleH23)
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG hp ⟨_, hkb, oK, hoK, hKb, hKt⟩ vs hvs _ =>
        ⟨InitECandidate.Solver.Band5.argsOK_st
          (InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩) hkb hvs, reqOK_nil⟩)
      (fun s st _ Γ p Γ' p' _ _ hG hA _ _ hcore _ hgw =>
        hAKi_step hA (stp_of_core_s hH hG hcore) hgw rfl rfl) ?_
    refine costP_seq_callD_SG (Aux' := AKi) (sa_of_cs InitECandidate.Solver.Band5.cs_mc) (by decide_cbv)
      (PreC := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cMemcpyH23)
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG hp ⟨_, hkb, oK, hoK, hKb, hKt⟩ vs hvs _ =>
        have hbuf := InitECandidate.Solver.Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩
        ⟨InitECandidate.Solver.Band5.argsOK_mc hbuf (InitECandidate.Solver.Band5.buf64_noOvf hG hp hbuf)
          (by omega) hkb hvs, reqOK_nil⟩)
      (fun s st _ Γ p Γ' p' _ _ hG hA _ _ hcore _ hgw =>
        hAKi_step hA (stp_of_core_s hH hG hcore) hgw rfl rfl) ?_
    refine costP_decCall_SG (Aux' := AKi) (sa_of_cs InitECandidate.Solver.Band5.cs_get) (by decide_cbv)
      (PreC := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cHtabGetH23)
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st _ Γ p Γ' p' _ v _ hG hA _ _ hcore _ hgw =>
        hAKi_step hA (stp_of_core_s hH hG hcore) hgw
          (lk_sv (by decide) v st s.locals) (lk_sv (by decide) v st s.locals)) ?_
    have htail : Inv.CostP σ guestCtx (PGt Types.guestC (guestHooksR (σ := σ)) AKi)
        (.decCall (nm "pre") .one (nm "get_pre_tx_account") [lv (nm "addr")]
          (.decCall (nm "rec") .one (nm "alloc") [cw 80] iaRecBody))
        (1 + bGptaG + (1 + 2 + bIaRecBody)) := by
      refine Band.costP_decCall (gpta_cost_G (σ := σ)) ?_ (funSpec_true _) ?_
      · intro s _ ⟨Γ, p, hG, hp, hAK, _⟩ vs hvs cal
        obtain rfl := evs_lv1 hAK.2.2 hvs
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
          hargs_any (by simp [rprSig]) rfl hvs, ADDR, rfl, hAK.1, hAK.2.1⟩
      · intro _ _ _ _ _ _ _ _ _ _ _
        exact Inv.costP_of_cost (cost_decCall cAllocH23 iaRecBody_cost)
    exact costP_guard htail
  unfold iaBody
  refine (Inv.costP_dec fun s1 _ hs1 v hv _ => ?_) s hs rfl hg
  subst hs1
  have hkb_ev : ev s (gvE "bal_key_buf") = some (.val (.word KB)) := by
    unfold gvE; rw [Spec.ev_gv]; exact AllocImpl.lookup_of_gword hKBg
  rw [hkb_ev] at hv; cases hv
  refine hBody.pre (fun t _ ht => ?_)
  subst ht
  exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
    ⟨hBs, hkey, (lk_set_ne _ _ (by decide)).trans (by rw [hloc]; exact hA)⟩,
    lk_set_self _ _ _, oK, hoK, hKb, hKt⟩

end InitECandidate.Solver.M6.IdxAcctG

#print axioms InitECandidate.Solver.M6.IdxAcctG.gpta_cost_G
#print axioms InitECandidate.Solver.M6.IdxAcctG.isa_cost_G
