import InitECandidate.Solver.Band6.KeepStCntBase
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.Copy.Tiny

/-!
# `isRecBody` under `G` with the typed `htab_set` price (`Band6/IsRecG.lean`)

The suffix of `idx_start_storage` after `rec := alloc(32)`:
`st rec, v; st_le64(kb, bal_index); memcpy(kb+8, addr, 20); memcpy(kb+28, key, 32);
htab_set(bal_idx_stor, kb, rec); return v`.
The walk of `KeepStCnt.isRec_keep_stCnt`, keeping only `G` and the `tHTh60` object at `bal_idx_stor`,
shows the insertion runs from a `G` state on a table object, so it costs `Htab.bSetFast` (instead of
`Walk.hsP3 = 180,388,626,654`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band6.KeepStCnt
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries

variable {σ : Type}

abbrev bIsRecG : Nat :=
  0 + ((1 + 2 + 0) + ((1 + Copy.Tiny.tinyCopy 20 + 0) + ((1 + Copy.Tiny.tinyCopy 32 + 0) +
    ((1 + Htab.bSetFast + 0) + 0))))

theorem isRec_costG {Γ : Gam} {p0 p1 : Ptrs} {s0 : State σ} {REC KB : BitVec 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0) (hp1 : ptrsOf s0 = some p1)
    (hREC_loc : s0.locals.lookup (nm "rec") = some (.val (.word REC)))
    (hKB_loc : s0.locals.lookup (nm "kb") = some (.val (.word KB)))
    (hV_loc : ∃ a b c d : BitVec 64, s0.locals.lookup (nm "v") = some (wv [a, b, c, d]))
    (hBlk : MemSafe.Bal.Blk p0 REC 32 Γ s0)
    (hKB_obj : ∃ oK ∈ Γ, oK.base = KB ∧ oK.ty = tB64)
    (hIS_obj : ∃ oI ∈ Γ, gword s0 (nm "bal_idx_stor") = some oI.base ∧ oI.ty = tHTh60) :
    Spec.Inv.CostP σ guestCtx (fun u => u = s0) MemSafe.Bal.isRecBody bIsRecG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  obtain ⟨p1', hp1', hord1, hL1, -, -, -, -⟩ := id hG
  rw [hp1] at hp1'; cases hp1'
  obtain ⟨oK, hoK, hbK, htyK⟩ := hKB_obj
  obtain ⟨oI, hoI, hI_gw, htyI⟩ := hIS_obj
  obtain ⟨va, vb, vc, vd, hV⟩ := hV_loc
  have hKsz : 64 ≤ oK.size := by have := (hL1.1 oK hoK).2.2.2.1; rw [htyK] at this; exact le_trans (by decide) this
  have hKlive := (hL1.1 oK hoK).2.2.2.2
  have hKreg : (guestC.ty oK.ty).region = .heap := by rw [htyK]; decide
  rw [hKreg] at hKlive; simp only [Region.Live, Obj.lo] at hKlive
  have hE62 : MemSafe.heapEnd < 2 ^ 62 := by decide
  have hSE : MemSafe.heapEnd ≤ MemSafe.scratchEnd := by decide
  have hKse : KB.toNat + 64 ≤ MemSafe.scratchEnd := by have := hord1.2.1; rw [hbK] at hKlive; omega
  have hgw_st_is : FunSpec σ guestCtx (nm "st_le64") (fun _ s _ t =>
      t.globals.lookup (nm "bal_idx_stor") = s.globals.lookup (nm "bal_idx_stor")) :=
    MemSafe.Bal.funSpec_bal_gw guestCtx_code (g := nm "bal_idx_stor") (by simp) (by decide_cbv)
  have hgw_mc_is : FunSpec σ guestCtx (nm "memcpy") (fun _ s _ t =>
      t.globals.lookup (nm "bal_idx_stor") = s.globals.lookup (nm "bal_idx_stor")) :=
    MemSafe.Bal.funSpec_bal_gw guestCtx_code (g := nm "bal_idx_stor") (by simp) (by decide_cbv)
  set Inv : State σ → Prop := fun u =>
    ∃ Γu pu, G guestC (guestHooksR (σ := σ)) Γu u ∧ ptrsOf u = some pu ∧ Ext Γ Γu ∧
    u.locals = s0.locals ∧ gword u (nm "bal_idx_stor") = some oI.base
  have hBuf_ext : ∀ {Γu : Gam} {pu : Ptrs} {u : State σ},
      G guestC (guestHooksR (σ := σ)) Γu u → ptrsOf u = some pu → Ext Γ Γu →
      ∀ o n : Nat, o + n ≤ 64 → BufOK guestC Γu pu (KB + BitVec.ofNat 64 o).toNat n := by
    intro Γu pu u hGu hpu hext o n hon a ⟨ha8, ha1, ha2⟩
    obtain ⟨pu', hpu', hordu, hLu, -⟩ := id hGu
    rw [hpu] at hpu'; cases hpu'
    obtain ⟨oK', hoK', hbK', htyK', hszK'⟩ := hext oK hoK
    have hKBo : (KB + BitVec.ofNat 64 o).toNat = KB.toNat + o := by
      have := hord1.2.1; rw [hbK] at hKlive
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    rw [hKBo] at ha1 ha2
    have hKB8 : KB.toNat % 8 = 0 := by have := (hL1.1 oK hoK).1; unfold Obj.lo at this; rw [hbK] at this; exact this
    refine Or.inl ⟨oK', hoK', (a.toNat - KB.toNat) / 8, ?_, ?_, ?_⟩
    · unfold Obj.HasSlot; omega
    · rw [htyK', htyK]
      have hfix : (guestC.ty tB64).fixed = [] := by decide
      have hrest : (guestC.ty tB64).rest = .scalar := by decide
      simp [TyD.slot, hfix, hrest]
    · apply BitVec.eq_of_toNat_eq; unfold Obj.cell; rw [hbK', hbK]
      have := hord1.2.1; rw [hbK] at hKlive
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      omega
  have hStep_mc : ∀ (o n : Nat) (e : ExpHOL 64), o + n ≤ 64 → n < 2 ^ 64 →
      Hoare σ guestCtx Inv (callD (nm "memcpy") [.op .add [lv (nm "kb"), cw o], e, cw n])
        (fun r' t' => r' = none → Inv t') := by
    intro o n e hon hn
    have hmc_fs : FunSpec σ guestCtx (nm "memcpy") (fun vs s r t => Good (some r) → ¬ Abortive r → ∀ Γ, G guestC (guestHooksR (σ := σ)) Γ s →
        (∃ p, ptrsOf s = some p ∧ ArgsOK guestC Γ p MemSafe.Bal.mcSg.params vs) → ReqOK [] s Γ →
        ∃ Γ' p p', SumCore guestC (guestHooksR (σ := σ)) MemSafe.Bal.mcSg (fun a => ProtCell guestC Γ a ∧ CapPW [] s Γ a) Γ s vs r t Γ' p p' ∧ True) :=
      MemSafe.Bal.mc_cs
    refine hoare_callD (hmc_fs.and hgw_mc_is)
      fun u _ ⟨Γu, pu, hGu, hpu, hext, hlu, hIu⟩ vs1 hvs1 callee1 v1 st1 ⟨hcs, hgi1⟩ _ => ?_
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_add2 (ev_lw (hlu ▸ hKB_loc)) (ev_cw _ o)] at ha1; cases ha1
    rw [ev_cw] at ha3; cases ha3
    have hnn : (BitVec.ofNat 64 n).toNat = n := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hn]
    have hGce : G guestC (guestHooksR (σ := σ)) Γu (u.callEntryStateHOLFinite callee1) :=
      Frames.G_congr hH rfl rfl rfl rfl hGu
    have hArgs : ArgsOK guestC Γu pu MemSafe.Bal.mcSg.params
        [.val (.word (KB + BitVec.ofNat 64 o)), a2, .val (.word (BitVec.ofNat 64 n))] :=
      MemSafe.HtabEntries.argsOK3 ⟨KB + BitVec.ofNat 64 o, BitVec.ofNat 64 n, rfl, by simp [argW, MemSafe.wordOf],
        by rw [hnn]; simpa using hBuf_ext hGu hpu hext o n hon⟩ trivial trivial
    obtain ⟨Γ', p1a, p2a, hcore, -⟩ := hcs (by simp [Good]) (by simp [Abortive]) Γu hGce ⟨pu, hpu, hArgs⟩ (fun _ h => by cases h)
    obtain ⟨hp1a, hp2a, -, hext', -, hG', -⟩ := hcore
    exact fun _ => ⟨Γ', p2a, Frames.G_congr hH rfl rfl rfl rfl hG', hp2a, Frames.ext_trans hext hext',
      hlu, by unfold gword at hIu ⊢; dsimp only; rw [hgi1]; exact hIu⟩
  unfold MemSafe.Bal.isRecBody bIsRecG
  -- Step 1: `.store (lv (nm "rec")) (lv (nm "v"))`
  refine Spec.Inv.costP_seq (R := Inv) (Spec.Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · refine hoare_store fun u _ hu w v mem hw hv hmem => ?_
    rcases hu.symm with rfl
    rw [ev_lw hREC_loc] at hw; cases hw
    rw [ev_lv, hV] at hv; cases hv
    have hfl : flattenHOL (wv [va, vb, vc, vd]) = [.word va, .word vb, .word vc, .word vd] := by simp [wv, flattenHOL]
    rw [hfl] at hmem
    obtain ⟨hmod, -⟩ := Helpers.stores_mod hmem
    obtain ⟨q, hq, h8, hlt, hc⟩ := hBlk
    have hb : ∀ a, (∃ j, j < 4 ∧ a = REC + BitVec.ofNat 64 (8 * j)) → ¬ InObj Γ a.toNat ∧ ¬ p0.Allocated a.toNat := by
      rintro a ⟨j, hj, rfl⟩
      have hto : (REC + BitVec.ofNat 64 (8 * j)).toNat = REC.toNat + 8 * j := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      have hca := hc (REC + BitVec.ofNat 64 (8 * j)).toNat (by omega) (by omega)
      exact ⟨hca.1, hca.2.1⟩
    have hGu : G guestC (guestHooksR (σ := σ)) Γ { s0 with memory := mem } :=
      G_frame hH hG rfl (fun _ _ _ => rfl) (fun _ _ => rfl) rfl rfl (fun a ha => hmod a fun ha' => (hb a ha').1 ha)
    exact fun _ => ⟨Γ, p1, hGu, hp1, Frames.ext_refl _, rfl, hI_gw⟩
  -- Step 2: `iaSt` (`st_le64(kb, bal_index)`)
  refine Spec.Inv.costP_seq (R := Inv) ?_ ?_ ?_
  · unfold MemSafe.Bal.iaSt
    have hStle : CalleeCost σ guestCtx (nm "st_le64") 2 :=
      Wire.calleeCost_guest (f := nm "st_le64") (B := 2) rfl
    exact Spec.Inv.costP_of_cost (cost_call (Bh := 0) hStle (by intro _ _ _ _ h; cases h))
  · unfold MemSafe.Bal.iaSt
    have hst_fs : FunSpec σ guestCtx (nm "st_le64") (fun vs s r t => Good (some r) → ¬ Abortive r → ∀ Γ, G guestC (guestHooksR (σ := σ)) Γ s →
        (∃ p, ptrsOf s = some p ∧ ArgsOK guestC Γ p MemSafe.Bal.stSg.params vs) → ReqOK [] s Γ →
        ∃ Γ' p p', SumCore guestC (guestHooksR (σ := σ)) MemSafe.Bal.stSg (fun a => ProtCell guestC Γ a ∧ CapPW [] s Γ a) Γ s vs r t Γ' p p' ∧ True) :=
      MemSafe.Bal.st_cs
    refine hoare_callD (hst_fs.and hgw_st_is)
      fun u _ ⟨Γu, pu, hGu, hpu, hext, hlu, hIu⟩ vs1 hvs1 callee1 v1 st1 ⟨hcs, hgi1⟩ _ => ?_
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw (hlu ▸ hKB_loc)] at ha1; cases ha1
    have hGce : G guestC (guestHooksR (σ := σ)) Γu (u.callEntryStateHOLFinite callee1) :=
      Frames.G_congr hH rfl rfl rfl rfl hGu
    have hArgs : ArgsOK guestC Γu pu MemSafe.Bal.stSg.params [.val (.word KB), a2] :=
      MemSafe.HtabEntries.argsOK2 ⟨KB, rfl, by simpa using hBuf_ext hGu hpu hext 0 8 (by omega)⟩ trivial
    obtain ⟨Γ', p1a, p2a, hcore, -⟩ := hcs (by simp [Good]) (by simp [Abortive]) Γu hGce ⟨pu, hpu, hArgs⟩ (fun _ h => by cases h)
    obtain ⟨hp1a, hp2a, -, hext', -, hG', -⟩ := hcore
    exact fun _ => ⟨Γ', p2a, Frames.G_congr hH rfl rfl rfl rfl hG', hp2a, Frames.ext_trans hext hext',
      hlu, by unfold gword at hIu ⊢; dsimp only; rw [hgi1]; exact hIu⟩
  -- Step 3: `iaMc` (`memcpy(kb+8, addr, 20)`)
  refine Spec.Inv.costP_seq (R := Inv) ?_ (by unfold MemSafe.Bal.iaMc; exact hStep_mc 8 20 _ (by omega) (by decide)) ?_
  · unfold MemSafe.Bal.iaMc
    refine Spec.Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 20) (by decide) guestCtx_code) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩
  -- Step 4: `isMc28` (`memcpy(kb+28, key, 32)`)
  refine Spec.Inv.costP_seq (R := Inv) ?_ (by unfold MemSafe.Bal.isMc28; exact hStep_mc 28 32 _ (by omega) (by decide)) ?_
  · unfold MemSafe.Bal.isMc28
    refine Spec.Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 32) (by decide) guestCtx_code) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  -- Step 5: `htab_set(bal_idx_stor, kb, rec); return v` (typed)
  refine Spec.Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Spec.Inv.costP_of_cost (cost_return _))
  refine Spec.Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
  intro u _ ⟨Γu, pu, hGu, hpu, hext, hlu, hIu⟩ vs1 hvs1 callee1
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hgv : ev u (MemSafe.Bal.gvE "bal_idx_stor") = some (.val (.word oI.base)) := by
    unfold MemSafe.Bal.gvE; rw [Spec.ev_gv]; exact AllocImpl.lookup_of_gword hIu
  rw [hgv] at ha1; cases ha1
  rw [ev_lw (hlu ▸ hKB_loc)] at ha2; cases ha2
  rw [ev_lw (hlu ▸ hREC_loc)] at ha3; cases ha3
  obtain ⟨oI', hoI', hbI', htyI', -⟩ := hext oI hoI
  exact Htab.newLeafPre_of_G htabHooks_guestR (Frames.G_congr hH rfl rfl rfl rfl hGu) hoI' hbI'
    (by rw [htyI', htyI]; exact hkOf_of_tab (by decide))

end InitECandidate.Solver.Band6.KeepStCnt

#print axioms InitECandidate.Solver.Band6.KeepStCnt.isRec_costG
