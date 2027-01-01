import InitECandidate.Solver.M6.FrameRollback
import InitECandidate.Solver.M6.FrameSuccess
import InitECandidate.Solver.M6.CopyPath
import InitECandidate.Solver.M6.CfFast65536
import InitECandidate.Solver.M6.CfNoEvmErr
import InitECandidate.Solver.M6.OpDispM6
import InitECandidate.Solver.M6.OpsDivBeFast
import InitECandidate.Solver.MemSafe.Frames.FinCost
import InitECandidate.Solver.MemSafe.Frames.FinOk
import InitECandidate.Solver.MemSafe.Frames.FinSpec
import InitECandidate.Solver.MemSafe.Frames.Epi
import InitECandidate.Solver.MemSafe.Frames.RetData
import InitECandidate.Solver.MemSafe.Struct.StackCode
import InitECandidate.Solver.MemSafe.HtabEntries.StateRestoreG
import InitECandidate.Solver.MemSafe.Wire.FinCostsR
import InitECandidate.Solver.MemSafe.Frames.IcsWire

/-!
# Gas-weighted frame completion

Use separate copy-path bounds for set_retdata and the final copy.
For both rollback and incorporation, include header, node, order and
key storage in the table count bound across heap and scratch.
For creation, CfFast65536 uses the heap-resident storage-table bound
on the deletion branch of modify_state_commit.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false

namespace InitECandidate.Solver.M6.FinFastM6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.Tight2 (hpPotPure hpPotPure_anti AmortHp AmortCalleeHp)
open InitECandidate.Solver.HpAm (hpOf hpOf_of)
open InitECandidate.Solver.Wit.WstAmort (IsNorm)
open InitECandidate.Solver.Stage4 (OpAmortHpCost RFHpMono rfHpMono_of_bundleX amhp_while_weighted)

variable {σ : Type}

/-! ## 1. `set_retdata(p, 0)` and `stack_push` under `sp < cap` (`0` ticks each) -/

theorem set_retdata_zero_cost :
    Inv.CalleeCostP σ guestCtx (nm "set_retdata")
      (fun vs _ => ∃ v1, vs = [v1, .val (.word 0)]) 0 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hBl⟩ := lookupCode_two code_rd (by decide) hl
  rintro s hs ⟨hloc, v1, hvs⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hln : s.locals.lookup (nm "n") = some (.val (.word 0)) := by rw [hloc]; exact hBl
  have H : Inv.CostP σ guestCtx (fun u => u.locals.lookup (nm "n") = some (.val (.word 0))) rdBody 0 := by
    unfold rdBody
    refine (Inv.costP_seq (Ba := 0) (Bb := 0) (R := fun _ => False) ?_ ?_
      (costP_false' fun _ h => h)).mono (by omega)
    · refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := 0) ?_ (costP_false' fun u h => ?_)) (by omega)
      · unfold rdZero
        exact Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
          (cost_seq (cost_store _ _) (cost_return _))))
      · obtain ⟨hn, hc⟩ := h
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
        rw [ev_lv, hn] at hx; rw [ev_cw] at hy; cases hx; cases hy
        simp [wordCmpHOL] at hxy
    · refine hoare_ite ?_ (hoare_false' fun u ⟨hn, hc⟩ => ?_)
      · unfold rdZero
        refine hoare_seq (R := fun r _ => r = none) (hoare_store fun _ _ _ _ _ _ _ _ _ => rfl) (fun _ _ _ hr _ h => absurd h hr) ?_
        refine hoare_seq (R := fun r _ => r = none) (hoare_store fun _ _ _ _ _ _ _ _ _ => rfl) (fun _ _ _ hr _ h => absurd h hr) ?_
        refine hoare_seq (R := fun r _ => r = none) (hoare_store fun _ _ _ _ _ _ _ _ _ => rfl) (fun _ _ _ hr _ h => absurd h hr) ?_
        exact hoare_return fun _ _ _ _ _ h => by cases h
      · obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
        rw [ev_lv, hn] at hx; rw [ev_cw] at hy; cases hx; cases hy
        simp [wordCmpHOL] at hxy
  exact H s hs hln hg

theorem stack_push_nocap_cost :
    Inv.CalleeCostP σ guestCtx (nm "stack_push")
      (fun _ s => ∃ e, gword s nmEv = some e ∧ (fld s.memory e 16).toNat < (fld s.memory e 232).toNat) 0 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, rfl, -, -⟩ := lookupCode_one Struct.code_stack_push hl
  unfold Struct.pushBody
  refine Inv.costP_dec fun s _ ⟨_, e, hev, hlt⟩ vsp hvsp _ => ?_
  have hvsp' : vsp = .val (.word (fld s.memory e 16)) := by
    have h1 : ev s (Struct.evL 16) = some vsp := hvsp
    unfold Struct.evL Struct.evA at h1
    obtain ⟨a, ha, -, hld⟩ := ev_load_one h1
    rw [ev_add2 (ev_gv (gword_some hev)) (ev_cw _ 16)] at ha
    cases ha
    rw [hld]
    exact congrArg ValueHOL.val (Spec.Mpt.mem_word s.memory _)
  subst hvsp'
  refine Inv.costP_dec fun s1 _ hs1 vcap hvcap _ => ?_
  subst hs1
  have hvcap' : vcap = .val (.word (fld s.memory e 232)) := by
    have h1 : ev (setVarHOLFinite (nm "sp") (.val (.word (fld s.memory e 16))) s) (Struct.evL 232) = some vcap := hvcap
    unfold Struct.evL Struct.evA at h1
    obtain ⟨a, ha, -, hld⟩ := ev_load_one h1
    change ev (setVarHOLFinite _ _ s) (.op .add [gv nmEv, cw 232]) = _ at ha
    rw [ev_add2 (HtabEntries.ev_gv (u := setVarHOLFinite _ _ s) (gword_some hev)) (ev_cw _ 232)] at ha
    cases ha
    rw [hld]
    exact congrArg ValueHOL.val (Spec.Mpt.mem_word s.memory _)
  subst hvcap'
  refine (Inv.costP_seq (Ba := 0) (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost ?_)).mono (by omega)
  · refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := 0) (costP_false' fun u h => ?_) (Inv.costP_of_cost cost_skip)) (by omega)
    obtain ⟨hu, hc⟩ := h
    subst hu
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    have hsp : (setVarHOLFinite (nm "cap") (.val (.word (fld s.memory e 232)))
        (setVarHOLFinite (nm "sp") (.val (.word (fld s.memory e 16))) s)).locals.lookup (nm "sp") =
        some (.val (.word (fld s.memory e 16))) := (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    have hcap : (setVarHOLFinite (nm "cap") (.val (.word (fld s.memory e 232)))
        (setVarHOLFinite (nm "sp") (.val (.word (fld s.memory e 16))) s)).locals.lookup (nm "cap") =
        some (.val (.word (fld s.memory e 232))) := lk_set_self _ _ _
    rw [ev_lv, hsp] at hx; rw [ev_lv, hcap] at hy; cases hx; cases hy
    simp [wordCmpHOL, BitVec.lt_def] at hxy
    omega
  · unfold Struct.pushTail Struct.rz
    exact (cost_seq (cost_ite (cost_raise _ _) cost_skip)
      (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))).mono (by omega)

/-! ## 2. `frame_epilogue` split: `0` ticks when `ev[160] = 0`, preserves `ev[160] ≠ 0` otherwise -/

theorem epi_zero_cost :
    Inv.CalleeCostP σ guestCtx (nm "frame_epilogue")
      (fun _ s => ∃ e, gword s nmEv = some e ∧ fld s.memory e 160 = 0) 0 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_epi hl
  rintro s hs ⟨_, e, hev, hz⟩ hg
  have H : Inv.CostP σ guestCtx (fun u => gword u nmEv = some e ∧ fld u.memory e 160 = 0) epiBody 0 := by
    unfold epiBody
    refine (Inv.costP_seq (Ba := 0) (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))).mono (by omega)
    refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := 0) (costP_false' fun u h => ?_) (Inv.costP_of_cost cost_skip)) (by omega)
    obtain ⟨⟨hu, h0⟩, hc⟩ := h
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    have hld : x = fld u.memory e 160 := by
      obtain ⟨a, ha, -, h1⟩ := ev_load_one hx
      rw [ev_add2 (ev_gv (gword_some hu)) (ev_cw _ 160)] at ha
      cases ha
      rw [Spec.Mpt.mem_word u.memory _] at h1
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at h1
      exact h1
    rw [ev_cw] at hy; cases hy
    rw [hld, h0] at hxy
    simp [wordCmpHOL] at hxy
  exact H s hs ⟨hev, hz⟩ hg

private theorem ev_not_tabTy : ¬ IsTabTy tEV := by
  unfold IsTabTy IsArrTy
  rintro (h | h | h) <;> revert h <;> decide

private theorem htab_set_keeps_ev {th : Nat} (hth : th ∈ hdrTys) :
    FunSpec σ guestCtx (nm "htab_set") (fun vs s r t =>
      ∀ v, r = .returned v →
      ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
      ArgsOK guestC Γ p (setSig th).params vs →
      ∀ oe ∈ Γ, oe.ty = tEV → ∀ a : BitVec 64, oe.lo ≤ a.toNat → a.toNat < oe.hi →
        t.memory a = s.memory a) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hT := Hooks.htabHooks_guestR (σ := σ)
  have hk : hkOf th = .tab := hkOf_of_tab hth
  have he : Spec.Inv.heapEnd = MemSafe.heapEnd := rfl
  intro vs body callee rs hl s hs hloc r hr v hv Γ p hG hps hA oe hoe hoet a ha1 ha2
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨-, -, A, B, C, rfl, sa, sb, sc, -, -, -⟩ :=
    Spec.Inv.lookupCode_three_full Spec.Inv.code_htab_set (by decide) (by decide) (by decide) hl'
  obtain ⟨T, rfl⟩ := val_of_shapeEq_one sa
  obtain ⟨key, rfl⟩ := val_of_shapeEq_one sb
  obtain ⟨val, rfl⟩ := val_of_shapeEq_one sc
  obtain ⟨⟨o, ho, hoT, hot⟩, hbuf, -⟩ := setArgs hA
  subst hoT
  obtain ⟨pG, hpG, hord, hL, -, -, -, hW⟩ := id hG
  have hpp : pG = p := Option.some.inj (hpG.symm.trans hps)
  subst hpp
  have hko : hkOf o.ty = .tab := by rw [hot]; exact hk
  have hw : tabW Γ s o := hT.get Γ s o hko (hW o ho)
  obtain ⟨-, -, hwf, -, -, hkl⟩ := id hw
  have hph_ex : ∃ H0 : BitVec 64, gword s gHeap = some H0 ∧ pG.hp = H0.toNat := by
    unfold ptrsOf at hpG
    cases hH0 : gword s gHeap with
    | none => simp [hH0] at hpG
    | some H0 =>
      cases hF0 : gword s gFrame with
      | none => simp [hH0, hF0] at hpG
      | some F0 =>
        cases hS0 : gword s gScratch with
        | none => simp [hH0, hF0, hS0] at hpG
        | some S0 =>
          simp only [hH0, hF0, hS0, Option.some.injEq] at hpG
          exact ⟨H0, rfl, by rw [← hpG]⟩
  obtain ⟨H0, hH0, hph⟩ := hph_ex
  obtain ⟨hkw, hkout⟩ := buf_out hord hL hw hko key.isLt hbuf
  have hKL : (Spec.Inv.hdr s.memory o.base 0).toNat = htKL th := by
    unfold KLOK at hkl
    rw [hkl, hot, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := htKL_le th; omega)]
  have hpost := Spec.Inv.setSpecK hF.hX _ body callee rs hl s hs hloc r hr o.base key val H0 rfl
    hwf (AllocImpl.lookup_of_gword hH0) (by rw [← hph, he]; exact hord.2.1) (by rw [← hph]; exact hord.2.2.2.2.2.1)
    (fun c hc => by rw [← hph, he]; exact reg_out_free hord hL hw hko c hc)
    (by rw [hKL]; exact hkw)
    (fun c h1 h2 => by rw [hKL] at h2; rw [← hph, he]; exact hkout c h1 h2) v hv
  obtain ⟨⟨_, _, _, H1, _, h01, h1e, _, hmod, _, _⟩, _⟩ := hpost
  refine hmod a ?_
  rintro (hreg | ⟨hf1, hf2⟩)
  · have := reg_tabTy hw hko hreg hoe ha1 ha2
    rw [hoet] at this; exact ev_not_tabTy this
  · exact alloc_not_free hord (by rw [hph]; exact hf1) (by rw [← he]; omega)
      (alloc_of_in hord hL ⟨oe, hoe, ha1, ha2⟩)

private theorem htab_del_keeps_ev {th : Nat} (hth : th ∈ hdrTys) :
    FunSpec σ guestCtx (nm "htab_del") (fun vs s r t =>
      ∀ v, r = .returned v →
      ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
      ArgsOK guestC Γ p (delSig th).params vs →
      ∀ oe ∈ Γ, oe.ty = tEV → ∀ a : BitVec 64, oe.lo ≤ a.toNat → a.toNat < oe.hi →
        t.memory a = s.memory a) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hT := Hooks.htabHooks_guestR (σ := σ)
  have hk : hkOf th = .tab := hkOf_of_tab hth
  intro vs body callee rs hl s hs hloc r hr v hv Γ p hG hps hA oe hoe hoet a ha1 ha2
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨-, -, A, B, rfl, sa, sb, -, -⟩ := lookupCode_two Spec.Inv.code_htab_del (by decide) hl'
  obtain ⟨T, rfl⟩ := val_of_shapeEq_one sa
  obtain ⟨key, rfl⟩ := val_of_shapeEq_one sb
  obtain ⟨-, hA'⟩ := hA
  obtain ⟨w0, e0, o, ho, hoT, hot⟩ := hA' 0 _ _ rfl rfl
  unfold MemSafe.wordOf at e0
  simp only [Option.some.injEq] at e0
  subst e0 hoT
  obtain ⟨pG, hpG, hord, hL, -, -, -, hW⟩ := id hG
  have hpp : pG = p := Option.some.inj (hpG.symm.trans hps)
  subst hpp
  have hko : hkOf o.ty = .tab := by rw [hot]; exact hk
  have hw : tabW Γ s o := hT.get Γ s o hko (hW o ho)
  obtain ⟨-, -, hwf, -, -, -⟩ := id hw
  obtain ⟨-, -, -, hmod, -, -⟩ :=
    Spec.Inv.delSpecGen hF.hX _ body callee rs hl s hs hloc r hr o.base key rfl hwf v hv
  refine hmod a ?_
  intro hreg
  have := reg_tabTy hw hko hreg hoe ha1 ha2
  rw [hoet] at this; exact ev_not_tabTy this

/-- `state_restore` preserves every cell of any `tEV` object in `Γ0`. -/
private theorem state_restore_keeps_ev_cell :
    FunSpec σ guestCtx (nm "state_restore") (fun vs s r t =>
      Good (some r) → ∀ v, r = .returned v →
      ∀ Γ0, G guestC (Hooks.guestHooksR (σ := σ)) Γ0 s → JrNZ s →
      ∀ oe ∈ Γ0, oe.ty = tEV → ∀ a : BitVec 64, oe.lo ≤ a.toNat → a.toNat < oe.hi →
        t.memory a = s.memory a) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hJH := Hooks.jHooks_guestR (σ := σ)
  intro vs body callee rs hl s0 hs0 hloc r hr hg v hv Γ0 hG0 hJ0 oe hoe hoet a0 ha1 ha2
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨rfl, -, A, rfl, hsA, hA⟩ := lookupCode_one code_state_restore hl'
  obtain ⟨sv, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨p0, hp0, hord0, hL0, -⟩ := id hG0
  have hreq : ReqOK srCaps s0 Γ0 := Frames.reqOK_jrs (by decide) hG0 hJ0
  obtain ⟨e0, he0, het, hej⟩ := hreq capJr List.mem_cons_self (by decide)
  have hsnap : s0.locals.lookup (nm "snap") = some (.val (.word sv)) := by rw [hloc]; exact hA
  let I : State σ → Prop := fun u => SrIG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 sv u ∧ u.memory a0 = s0.memory a0
  have hStep : Hoare σ guestCtx (fun u => I u ∧ CondTrue u restoreCond) restoreLoopBody
      (fun ro u => (ro = none → I u) ∧ (ro = some .continue → I u) ∧
        (ro = some .break → (none : Option (PanSemResultExact 64)) = none ∧ I u) ∧
        (∀ v, ro = some (.returned v) → ro = none ∧ I u)) := by
    refine hoare_post (Q := fun ro u => ro = none ∧ I u) ?_ fun r t _ _ ⟨h0, hI⟩ =>
      ⟨fun _ => hI, (fun h => by rw [h0] at h; cases h), (fun h => by rw [h0] at h; cases h),
        (fun _ h => by rw [h0] at h; cases h)⟩
    unfold restoreLoopBody
    refine hoare_seq (R := fun ro u => ro = none ∧ SrAG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 sv u ∧ u.memory a0 = s0.memory a0)
      ?_ (fun _ _ _ hne _ h => absurd h.1 hne) ?_
    · intro u hu ⟨⟨hI, hmem⟩, hc⟩ htr
      have h1 := sr_assignG hJH he0 het hej sv u hu ⟨hI, hc⟩ htr
      refine ⟨h1.1, h1.2, ?_⟩
      have hmeq : (evaluateHOLFiniteState u (.assign .global (nm "journal_n") (.op .sub [gv (nm "journal_n"), cw 1]))).2.memory = u.memory := by
        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · rfl
        split <;> rfl
      rw [hmeq]; exact hmem
    · refine hoare_pre (P := fun u => SrAG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 sv u ∧ u.memory a0 = s0.memory a0) ?_
        (fun u _ h => h.2)
      refine hoare_dec fun u _ ⟨⟨hsnapu, Γ, oj, n, htrk, hoj, hojt, hgj, hjn, hent, hb⟩, hmem⟩ vr hvr _ => ?_
      have hgj' : u.globals.lookup (nm "journal") = some (.val (.word oj.base)) := hgj
      have hjn' : u.globals.lookup (nm "journal_n") = some (.val (.word n)) := hjn
      rw [ev_add2 (HtabEntries.ev_gv hgj') (ev_mul2 (HtabEntries.ev_gv hjn') (ev_cw _ 32)), jc_rec hb] at hvr; cases hvr
      obtain ⟨x, hxΓ, hxb, hxk, hxs, ⟨y, hyΓ, hyb, hyt, hys⟩, hval⟩ := hent
      have hth := hkOf_tab hxk
      have hG := trkJ_G htrk
      obtain ⟨q, hq, hordq, hLq, -⟩ := id hG
      obtain ⟨-, -, -, hx0, -⟩ := id htrk
      obtain ⟨oe', hoe', hoeb', hoet', hoes'⟩ := hx0 oe hoe
      have hoet'' : oe'.ty = tEV := hoet'.trans hoet
      have ha1' : oe'.lo ≤ a0.toNat := by unfold Obj.lo at *; rw [hoeb']; exact ha1
      have ha2' : a0.toNat < oe'.hi := by
        have : oe.hi = oe.lo + oe.size := rfl
        have : oe'.hi = oe'.lo + oe'.size := rfl
        have : oe'.lo = oe.lo := by unfold Obj.lo; rw [hoeb']
        omega
      refine hoare_dec fun u1 _ hu1 vt hvt _ => ?_
      have hu1' : u1 = setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u := hu1; subst hu1'
      have hr1 : (setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u).locals.lookup (nm "r") =
          some (.val (.word (jc oj.base (4 * n.toNat)))) := lk_set_self _ _ _
      have evt := ev_ld (Spec.Inv.ev_lv_w hr1) hvt; subst evt
      refine hoare_dec fun u2 _ hu2 vk hvk _ => ?_
      have hu2' : u2 = setVarHOLFinite (nm "t") (.val (.word (MemSafe.rd u.memory (jc oj.base (4 * n.toNat)))))
          (setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u) := hu2; subst hu2'
      have hr2 : (setVarHOLFinite (nm "t") (.val (.word (MemSafe.rd u.memory (jc oj.base (4 * n.toNat)))))
          (setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u)).locals.lookup (nm "r") =
          some (.val (.word (jc oj.base (4 * n.toNat)))) := by rw [lk_set_ne _ _ (by decide)]; exact hr1
      have evk := ev_ld (w := jc oj.base (4 * n.toNat + 1))
        (by rw [ev_add2 (Spec.Inv.ev_lv_w hr2) (ev_cw _ 8), jc_add1]) hvk; subst evk
      set u3 := setVarHOLFinite (nm "key") (.val (.word (MemSafe.rd u.memory (jc oj.base (4 * n.toNat + 1)))))
          (setVarHOLFinite (nm "t") (.val (.word (MemSafe.rd u.memory (jc oj.base (4 * n.toNat)))))
            (setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u)) with hu3
      have hr3 : u3.locals.lookup (nm "r") = some (.val (.word (jc oj.base (4 * n.toNat)))) := by
        simp (config := { decide := true }) only [hu3, Spec.Inv.lk_set, if_true, if_false]
      have ht3 : u3.locals.lookup (nm "t") = some (.val (.word x.base)) := by
        simp (config := { decide := true }) only [hu3, Spec.Inv.lk_set, if_true, if_false]; rw [hxb]
      have hk3 : u3.locals.lookup (nm "key") = some (.val (.word y.base)) := by
        simp (config := { decide := true }) only [hu3, Spec.Inv.lk_set, if_true, if_false]; rw [hyb]
      have htrk3 : TrkJ (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 (PWsr Γ0 s0) Γ u3 :=
        trkJ_congr hJH.lawful htrk rfl rfl rfl rfl
      have hG3 : ∀ cal, G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u3 cal) :=
        fun cal => (G_locFree hJH.lawful u3 _ _).mpr hG
      have hq3 : ∀ cal, ptrsOf (callEntryStateHOLFinite u3 cal) = some q :=
        fun cal => (ptrsOf_congr rfl).trans hq
      have harg0 : ∀ vs', ArgOK guestC Γ q vs' (.fits (.ptr x.ty)) (.val (.word x.base)) :=
        fun _ => ⟨_, rfl, x, hxΓ, rfl, rfl⟩
      have hsc : ∀ k, (guestC.ty y.ty).slot k = .scalar := fun k => by rw [hyt]; exact HtabEntries.b8_scalar k
      have hyhi : y.lo + htKL x.ty ≤ y.hi := by
        unfold Obj.hi Obj.lo; omega
      have hbuf : BufOK guestC Γ q y.base.toNat (htKL x.ty) :=
        Struct.bufOK_obj hordq hLq hyΓ hsc (le_refl _) hyhi
      refine hoare_pre (P := fun t => t = u3) ?_ (fun _ _ h => h.trans hu3.symm)
      refine hoare_ite ?_ ?_
      · refine hoare_callD (FunSpec.and (csumm_fs (csumm_htab_set hF hJH.mono hJH.htab hth))
          (FunSpec.and (Spec.Inv.funSpec_be _) (htab_set_keeps_ev hth))) ?_
        rintro u4 hs4 ⟨rfl, hc4⟩ vs4 hvs4 cal4 v4 st4 ⟨hR4, hbe4, hk4⟩ hst4
        obtain ⟨z1, r1, rfl, h1, hr1'⟩ := evs_cons_inv hvs4
        obtain ⟨z2, r2, rfl, h2, hr2'⟩ := evs_cons_inv hr1'
        obtain ⟨z3, r3, rfl, h3, hr3'⟩ := evs_cons_inv hr2'
        rw [evs_nil] at hr3'; cases hr3'
        rw [Spec.Inv.ev_lv_w ht3] at h1; cases h1
        rw [Spec.Inv.ev_lv_w hk3] at h2; cases h2
        have hz3 := ev_ld (w := jc oj.base (4 * n.toNat + 3))
          (by rw [ev_add2 (Spec.Inv.ev_lv_w hr3) (ev_cw _ 24), jc_add3]) h3; subst hz3
        have hflag : MemSafe.rd u3.memory (jc oj.base (4 * n.toNat + 2)) ≠ 0 := by
          obtain ⟨w, hw, hw0⟩ := hc4
          obtain ⟨xx, yy, hxx, hyy, hxy⟩ := cmp_true hw hw0
          have hxx' := ev_ld (w := jc oj.base (4 * n.toNat + 2))
            (by rw [ev_add2 (Spec.Inv.ev_lv_w hr3) (ev_cw _ 16), jc_add2]) hxx
          rw [ev_cw] at hyy; cases hyy
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxx'
          subst hxx'
          intro h0; rw [h0] at hxy; simp [wordCmpHOL] at hxy
        have hArgs : ArgsOK guestC Γ q (setSig x.ty).params
            [.val (.word x.base), .val (.word y.base), .val (.word (MemSafe.rd u3.memory (jc oj.base (4 * n.toNat + 3))))] :=
          argsOK3 (harg0 _) ⟨y.base, rfl, hbuf⟩ (by
            unfold valPT
            split
            · trivial
            · exact ⟨_, rfl, hval hflag⟩)
        obtain ⟨Γ', p1, p1', hc, -⟩ := hR4 (good_ret v4) (nab_ret v4) Γ (hG3 cal4) ⟨q, hq3 cal4, hArgs⟩ reqOK_tab
        have hmem' : st4.memory a0 = s0.memory a0 :=
          (hk4 v4 rfl Γ q (hG3 cal4) (hq3 cal4) hArgs oe' hoe' hoet'' a0 ha1' ha2').trans hmem
        have htk' := sr_callG hJH hth hord0 hL0 htrk3 hc rfl (fun aa haa => by
          obtain ⟨o', ho', k', hk', hsc', ha'⟩ :=
            Struct.overlap_scell hordq hLq hyΓ hsc (le_refl _) hyhi (argCells_set haa)
          exact ⟨o', ho', k', hk', by rw [hsc']; decide, ha'⟩)
          (hst4.2.1.trans hs4.2.1.symm) hbe4
        refine ⟨rfl, ⟨?_, Γ', trkJ_localsG hJH htk' _⟩, hmem'⟩
        dsimp only
        rw [Spec.Inv.lookup_restore (by decide), Spec.Inv.lookup_restore (by decide),
          Spec.Inv.lookup_restore (by decide), hu3, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
          lk_set_ne _ _ (by decide)]
        exact hsnapu
      · refine hoare_callD (FunSpec.and (csumm_fs (csumm_htab_del hF hJH.htab hth))
          (FunSpec.and (Spec.Inv.funSpec_be _) (htab_del_keeps_ev hth))) ?_
        rintro u4 hs4 ⟨rfl, -⟩ vs4 hvs4 cal4 v4 st4 ⟨hR4, hbe4, hk4⟩ hst4
        obtain ⟨z1, r1, rfl, h1, hr1'⟩ := evs_cons_inv hvs4
        obtain ⟨z2, r2, rfl, h2, hr2'⟩ := evs_cons_inv hr1'
        rw [evs_nil] at hr2'; cases hr2'
        rw [Spec.Inv.ev_lv_w ht3] at h1; cases h1
        rw [Spec.Inv.ev_lv_w hk3] at h2; cases h2
        have hArgs : ArgsOK guestC Γ q (delSig x.ty).params [.val (.word x.base), .val (.word y.base)] :=
          argsOK2 (harg0 _) trivial
        obtain ⟨Γ', p1, p1', hc, -⟩ := hR4 (good_ret v4) (nab_ret v4) Γ (hG3 cal4) ⟨q, hq3 cal4, hArgs⟩ reqOK_tab
        have hmem' : st4.memory a0 = s0.memory a0 :=
          (hk4 v4 rfl Γ q (hG3 cal4) (hq3 cal4) hArgs oe' hoe' hoet'' a0 ha1' ha2').trans hmem
        have htk' := sr_callG hJH hth hord0 hL0 htrk3 hc rfl
          (fun aa haa => absurd haa argCells_del) (hst4.2.1.trans hs4.2.1.symm) hbe4
        refine ⟨rfl, ⟨?_, Γ', trkJ_localsG hJH htk' _⟩, hmem'⟩
        dsimp only
        rw [Spec.Inv.lookup_restore (by decide), Spec.Inv.lookup_restore (by decide),
          Spec.Inv.lookup_restore (by decide), hu3, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
          lk_set_ne _ _ (by decide)]
        exact hsnapu
  have H : Hoare σ guestCtx (fun u => u = s0) restoreBody (fun ro t => ∀ v, ro = some (.returned v) → t.memory a0 = s0.memory a0) := by
    unfold restoreBody
    refine hoare_seq (R := fun ro t => ro = none ∧ I t) ?_ (fun _ _ _ hne _ h => absurd h.1 hne) ?_
    · refine hoare_pre (P := I) ?_ (fun u _ hu => by subst hu; exact ⟨⟨hsnap, Γ0, trkJ_refl hG0 hp0⟩, rfl⟩)
      exact hoare_while
        (fun u ⟨⟨h1, Γ', h2⟩, h3⟩ => ⟨⟨h1, Γ', trkJ_congr hJH.lawful h2 rfl rfl rfl rfl⟩, h3⟩)
        hStep (fun u _ hI _ => ⟨rfl, hI⟩)
    · exact hoare_return fun u _ hu _ _ _ _ => hu.2.2
  have hres := H s0 hs0 rfl (by rw [hr, hv]; simp [Tracked])
  rw [hr, hv] at hres
  exact hres v rfl

/-- `frame_epilogue` preserves `ev` and `ev[160]` (its error word) under `RFJX`. -/
theorem epi_keeps_ev_err :
    FunSpec σ guestCtx (nm "frame_epilogue") (fun vs s r t =>
      Good (some r) → vs = [] → ∀ v, r = .returned v →
      ∀ Γ0, G guestC (Hooks.guestHooksR (σ := σ)) Γ0 s → JrNZ s →
      ∀ oe ∈ Γ0, oe.ty = tEV → gword s nmEv = some oe.base →
        gword t nmEv = some oe.base ∧ fld t.memory oe.base 160 = fld s.memory oe.base 160) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl s0 hs0 hloc r hr hg hvs v hv Γ0 hG0 hJ0 oe hoe hoet hev
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_epi hl
  obtain ⟨p0, hp0, hord0, hL0, -⟩ := id hG0
  have hsz : 280 ≤ oe.size := by have := (hL0.1 oe hoe).2.2.2.1; rw [hoet] at this; exact this
  have ha_lo : oe.lo ≤ (oe.base + BitVec.ofNat 64 160).toNat := by
    have := (hL0.1 oe hoe).2.1
    have hse : scratchEnd + 280 < 2 ^ 64 := by decide
    have hhi : oe.hi ≤ scratchEnd := by
      have := (hL0.1 oe hoe).2.2.2.2
      rw [hoet] at this; exact this.2
    unfold Obj.lo Obj.hi at *
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 160 < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega)]; omega
  have ha_hi : (oe.base + BitVec.ofNat 64 160).toNat < oe.hi := by
    have hse : scratchEnd + 280 < 2 ^ 64 := by decide
    have hhi : oe.hi ≤ scratchEnd := by
      have := (hL0.1 oe hoe).2.2.2.2
      rw [hoet] at this; exact this.2
    unfold Obj.lo Obj.hi at *
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 160 < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega)]; omega
  have hsr_gw : FunSpec σ guestCtx (nm "state_restore") (fun _ s r t =>
      Good (some r) → ∀ v, r = .returned v →
      ∀ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s → JrNZ s →
        gword t nmEv = gword s nmEv) := by
    have hcs := csumm_state_restoreG (Hooks.jHooks_guestR (σ := σ)) hF
    intro vs1 b1 c1 r1 hl1 s1 hs1 hlo1 r1' hr1' hg1 v1 hv1 Γ1 hG1 hJ1
    obtain ⟨p1, hp1, -⟩ := id hG1
    obtain ⟨Γ', p1', p2', hc, -⟩ := hcs vs1 b1 c1 r1 hl1 s1 hs1 hlo1 r1' hr1' hg1 (hv1 ▸ not_abortive_ret v1)
      Γ1 hG1 ⟨p1, hp1, argsOK_any (by intro pt hpt; simp [srSig] at hpt; exact hpt) (by
        rw [hF.hX] at hl1; obtain ⟨-, -, -, rfl, -, -⟩ := lookupCode_one code_state_restore hl1; rfl)⟩
      (Frames.reqOK_jrs (by decide) hG1 hJ1)
    unfold gword
    rw [hc.2.2.2.2.2.2.2.1 nmEv (by decide) (by decide)]
  have H : Hoare σ guestCtx (fun u => u = s0) epiBody (fun ro t => ∀ v, ro = some (.returned v) →
      gword t nmEv = some oe.base ∧ fld t.memory oe.base 160 = fld s0.memory oe.base 160) := by
    unfold epiBody
    refine hoare_seq (R := fun ro t => ro = none ∧ gword t nmEv = some oe.base ∧
        fld t.memory oe.base 160 = fld s0.memory oe.base 160) ?_
      (fun _ _ _ hne _ h => absurd h.1 hne) ?_
    · refine hoare_ite ?_ (hoare_skip fun u _ ⟨hu, _⟩ => by subst hu; exact ⟨rfl, hev, rfl⟩)
      refine hoare_callD (FunSpec.and state_restore_keeps_ev_cell hsr_gw) ?_
      rintro u _ ⟨hu, _⟩ vs1 hvs1 cal1 v1 st1 ⟨hmem, hgw⟩ _
      subst hu
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite u cal1) :=
        (G_locFree hH u _ _).mpr hG0
      have hJe : JrNZ (callEntryStateHOLFinite u cal1) := jrNZ_congr rfl hJ0
      have hm1 := hmem (by simp [Good]) v1 rfl Γ0 hGe hJe oe hoe hoet (oe.base + BitVec.ofNat 64 160) ha_lo ha_hi
      have hg1 := hgw (by simp [Good]) v1 rfl Γ0 hGe hJe
      refine ⟨rfl, ?_, ?_⟩
      · exact hg1.trans hev
      · unfold fld MemSafe.rd
        change (match st1.memory (oe.base + BitVec.ofNat 64 160) with | .word w => w) =
          (match u.memory (oe.base + BitVec.ofNat 64 160) with | .word w => w)
        rw [hm1]; rfl
    · exact hoare_return fun u _ ⟨_, hg1, hm1⟩ _ _ _ _ => ⟨hg1, hm1⟩
  have hres := H s0 hs0 rfl (by rw [hr, hv]; simp [Tracked])
  rw [hr, hv] at hres
  exact hres v rfl

/-! ## 3. Tight `finish_child` costs (splitting `kind == 2` and `ev[160] == 0`, with `sp = 0`, `sdZero = 0`, `au = 38`, `cf = 27.10B`) -/

open InitECandidate.Solver.M6.CopyPath

private theorem set_retdata_paths :
    CalleeCost σ guestCtx (nm "set_retdata") (copyPathPrice + 4) := by
  have alloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  intro vs actual callee rs lookup
  obtain ⟨_, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_rd] at hc
  cases hc
  unfold rdBody rdZero rdAlloc rdTail
  exact (cost_seq (cost_ite (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_return _)))) cost_skip)
    (cost_dec (cost_dec (cost_seq
      (cost_ite (cost_seq (cost_call (Bh := 0) alloc (fun _ _ _ _ h => by cases h))
        (cost_seq (cost_store _ _) (cost_store _ _))) cost_skip)
      (cost_seq (cost_call (Bh := 0) memcpy_paths (fun _ _ _ _ h => by cases h))
        (cost_seq (cost_store _ _) (cost_return _))))))).mono (by decide)

def bSrM6 : Nat := Wire.finBsGuest.sr
def bRbM6 : Nat := FrameRollback.rollbackPrice
def bIosM6 : Nat := FrameSuccess.successPrice

private def childBs : FinBs := { Wire.finBsGuest with rb := bRbM6, ios := bIosM6 }

private theorem childCosts :
    FinCosts σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) tEV Inc.IcsX [Hooks.gJn] [] childBs :=
  { Wire.finCosts_guestR with
    rb := FrameRollback.rollback_cost Rec.foldOK_guestR Hooks.htabHooks_guestR
    ios := FrameSuccess.success_cost Rec.foldOK_guestR Hooks.guestHooksR_mono
      Hooks.lstHooks_guestR Hooks.htabHooks_guestR Hooks.guestHooksR_hookEV }

def bSdM6 : Nat := copyPathPrice + 4
def bMcM6 : Nat := copyPathPrice

def bHM6 : Nat := 3 + bSrM6
def bErrNoCap : Nat := 5 + bRbM6 + 0 + 1 + bSdM6 + 0
def bOk2ZeroNoCap : Nat := 4 + bIosM6 + 0 + OpsDivBeFast.bAddrToU256 + 0
def bOk1NoCap : Nat := 3 + bIosM6 + bSdM6 + 0
def bCopyM6 : Nat := 2 + 0 + bMcM6
def bFinBKind2 : Nat := max bErrNoCap bOk2ZeroNoCap
def bFinBOther : Nat := max bErrNoCap bOk1NoCap + bCopyM6
def bRM6 : Nat := 3

/-- Tight bound of `finish_child` when `ev[160] = 0` at entry (`≈ 36.65B`):
`create_finish` either returns normally (`≤ 27.10B`, skipping `finH`), or raises `EvmErr`
in `≤ 6` ticks (`CfNoEvmErr.cf_evmErr_cost`) before running `finH` (`13.90B`). -/
def bFinOkM6 : Nat := max (1 + CfFast65536.bCf65536 + bFinBKind2) bFinBOther + bRM6

/-- Tight bound of `finish_child` when `ev[160] ≠ 0` at entry (`≈ 23.46B`). -/
def bFinErrM6 : Nat := max (1 + bSrM6 + bFinBKind2) bFinBOther + bRM6

private theorem finH_costP_m6 :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ JrNZ s)
      finH bHM6 :=
  finH_costP (Wire.finCosts_guestR (σ := σ)) (Hooks.guestHooksR_lawful (σ := σ))

private theorem prb_of_bs {sw : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L : Locs}
    {Gs : State σ → Prop} {spk : Bool} {s : State σ}
    (hLc : L.lookup (nm "child") = some (.val (.word e)))
    (hbs : BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L Gs spk s) :
    PRb guestC (Hooks.guestHooksR (σ := σ)) tEV e s := by
  obtain ⟨hfl, Γu, hB, -⟩ := id hbs
  exact ⟨by rw [hfl _ (by simp [finNames]), hLc], Γu, hB.G, (hB.objs (e, c) (by simp)).1⟩

private theorem prbI_of_bs {sw : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L : Locs}
    {Gs : State σ → Prop} {spk : Bool} {s : State σ}
    (hLc : L.lookup (nm "child") = some (.val (.word e)))
    (hbs : BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L Gs spk s) :
    PRbI guestC (Hooks.guestHooksR (σ := σ)) tEV Inc.IcsX e s := by
  have Hy := finHyps_guestR_ic (σ := σ)
  obtain ⟨hfl, Γu, hB, -⟩ := id hbs
  refine ⟨prb_of_bs hLc hbs, ?_⟩
  obtain ⟨o, ho, hob, hot⟩ := (hB.objs (e', c') (by simp)).1
  have hnd := hB.nodupE
  simp only [List.map_cons, List.nodup_cons, List.mem_cons, not_or] at hnd
  obtain ⟨p, hp, -⟩ := hB.G
  have hIc := Hy.icX Γu s.memory p (e, c) (e', c') (hB.x.1 p hp (e', c') (by simp))
    (hB.x.1 p hp (e, c) (by simp)) (hB.x.2 (e, c) (e', c') ⟨[], rest, rfl⟩)
  have hob' : o.base = e' := hob
  refine ⟨Γu, p, hB.G, hp, o, e, ⟨ho, hot, by rw [hob]; exact hB.ev⟩, rfl,
    (hB.objs (e, c) (by simp)).1, by rw [hob]; exact hnd.1.1, fun p' hp' => ?_⟩
  have hpp : p' = p := Option.some.inj (hp'.symm.trans hp)
  rw [hpp, hob']; exact hIc

private theorem bs_sp_lt {sw : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L : Locs}
    {Gs : State σ → Prop} {s : State σ}
    (hsp0 : (fld sw.memory e' 16).toNat < (fld sw.memory e' 232).toNat)
    (hbs : BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L Gs true s) :
    ∃ e0, gword s nmEv = some e0 ∧ (fld s.memory e0 16).toNat < (fld s.memory e0 232).toNat := by
  obtain ⟨-, Γu, hB, -, hsp, -⟩ := hbs
  refine ⟨e', hB.ev, ?_⟩
  rw [hsp rfl, show (232 : Nat) = 8 * 29 from rfl, hB.evp 29 (by simp [parKeep])]
  exact hsp0

private theorem hoare_of_bsStep {P Q : State σ → Prop} {p : ProgHOL 64}
    (h : HoareG σ guestCtx P p (fun ro u => (ro = none ∧ Q u) ∨ (ro ≠ none ∧ PAb guestC (Hooks.guestHooksR (σ := σ)) ro u))) :
    Hoare σ guestCtx P p (fun r t => r = none → Q t) :=
  fun s hs hp ht hr =>
    (hoare_of_hoareG h s hs hp ht).elim (fun h1 => h1.2) (fun h2 => absurd hr h2.1)

private theorem finErr_costP_m6 {sw : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L : Locs}
    (hLc : L.lookup (nm "child") = some (.val (.word e)))
    (hsp0 : (fld sw.memory e' 16).toNat < (fld sw.memory e' 232).toNat) :
    Inv.CostP σ guestCtx (BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L (Gas0 sw e') true)
      finErr bErrNoCap := by
  have Hy := finHyps_guestR_ic (σ := σ)
  have K := childCosts (σ := σ)
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hGs0 : ∀ s st : State σ, Gas0 sw e' s → fld st.memory e' 64 = fld s.memory e' 64 →
      fld st.memory e' 192 = fld s.memory e' 192 → Gas0 sw e' { st with locals := s.locals } :=
    fun s st ⟨h1, h2⟩ k1 k2 => ⟨k1.trans h1, k2.trans h2⟩
  have hGsB : ∀ s st : State σ, GasB sw e e' s → fld st.memory e' 64 = fld s.memory e' 64 →
      fld st.memory e' 192 = fld s.memory e' 192 → GasB sw e e' { st with locals := s.locals } := by
    intro s st h k1 k2; unfold GasB at h ⊢; show (fld st.memory e' 64).toNat + (fld st.memory e' 192).toNat ≤ _; rw [k1, k2]; exact h
  have hrb : Inv.CostP σ guestCtx (BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L (Gas0 sw e') true)
      (callD (nm "rollback_child_access") [lv (nm "child")]) (1 + bRbM6 + 0) := by
    refine Inv.costP_callD K.rb fun s _ hbs vs hvs callee => ?_
    obtain ⟨hc, Γ, hG, o, ho, hob, hot⟩ := prb_of_bs hLc hbs
    obtain ⟨v, vs', rfl, hv, hvs'⟩ := evs_cons_inv hvs
    rw [evs_nil] at hvs'; cases hvs'
    rw [ev_lv, hc] at hv; cases hv
    obtain ⟨p, hp, -⟩ := id hG
    refine ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp, ⟨rfl, fun i pt v' hpt hv' => ?_⟩, trivial⟩
    rcases i with _ | i
    · simp only [sgRb, List.getElem?_cons_zero, Option.some.injEq] at hpt hv'; subst hpt hv'
      exact ⟨e, rfl, o, ho, hob, hot⟩
    · simp [sgRb] at hpt
  unfold finErr bErrNoCap
  refine Inv.CostP.mono (Inv.costP_seq hrb (hoare_of_bsStep (bs_rollback Hy hLc hGs0))
    (Inv.costP_seq (Inv.costP_of_cost (noH K K.ie)) (hoare_of_bsStep (bs_icoe Hy hLc))
      (Inv.costP_seq (Inv.costP_of_cost (cost_ite (noH K K.cr) cost_skip))
        (hoare_of_bsStep (hoareG_ite (hoareG_pre (bs_credit Hy) fun u _ h => h.1)
          (hoareG_skip fun u _ h => Or.inl ⟨rfl, h.1⟩)))
        (Inv.costP_seq (Inv.costP_of_cost (noH K set_retdata_paths)) (hoare_of_bsStep (bs_setret Hy hGsB))
          (Inv.costP_callD stack_push_nocap_cost fun s _ hbs _ _ _ => bs_sp_lt (s := s) hsp0 hbs)))))
    (by unfold bRbM6 bSdM6; dsimp only [childBs, Wire.finBsGuest, bRbM6, bIosM6]; omega)

private theorem finOk2_costP_m6 {sw : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L : Locs}
    (hLc : L.lookup (nm "child") = some (.val (.word e)))
    (hsp0 : (fld sw.memory e' 16).toNat < (fld sw.memory e' 232).toNat) :
    Inv.CostP σ guestCtx (BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L (Gas0 sw e') true)
      finOk2 bOk2ZeroNoCap := by
  have Hy := finHyps_guestR_ic (σ := σ)
  have K := childCosts (σ := σ)
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hF := fin_hF Hy
  have hGsB : ∀ s st : State σ, GasB sw e e' s → fld st.memory e' 64 = fld s.memory e' 64 →
      fld st.memory e' 192 = fld s.memory e' 192 → ∀ l, GasB sw e e' { st with locals := l } := by
    intro s st h k1 k2 _; unfold GasB at h ⊢; show (fld st.memory e' 64).toNat + (fld st.memory e' 192).toNat ≤ _; rw [k1, k2]; exact h
  unfold finOk2 bOk2ZeroNoCap
  refine Inv.CostP.mono (Inv.costP_seq (Inv.CostP.pre (iosCall_costP K hH (e := e)) fun s _ hbs => prbI_of_bs hLc hbs)
    (hoare_of_bsStep (bs_icos Hy hLc))
    (Inv.costP_seq (Ba := 1 + 0 + 0) (Bb := 1 + OpsDivBeFast.bAddrToU256 + (1 + 0 + 0)) ?_
      (hoare_of_bsStep (bs_setret Hy fun s st h k1 k2 => hGsB s st h k1 k2 _)) ?_))
    (by unfold bIosM6; dsimp only [childBs, Wire.finBsGuest, bRbM6, bIosM6]; omega)
  · refine Inv.costP_callD set_retdata_zero_cost fun s _ _ vs hvs _ => ?_
    obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_cw] at h2; cases h2
    exact ⟨v1, rfl⟩
  · -- `decCall "av" "address_to_u256" [lv "contract_address"] (callD "stack_push" [lv "av"])`
    refine Band.costP_decCall (Pre := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost OpsDivBeFast.address_to_u256_cost_fast)
      (fun _ _ _ _ _ _ => trivial) (sumSpecA_rel Hy.au) ?_
    intro s _ hbs vs hvs cal v st hR _ _
    obtain ⟨-, Γu, hB, -, hsp, -⟩ := hbs
    have hBe := finB_entry hH hB cal
    have hks : ∀ k ∈ ([] : List Nat), 8 * k + 8 ≤ 280 := by simp
    obtain ⟨Γ', hB', -, hpk, -⟩ := finB_call hF Hy.xcfg Hy.evX hBe hR (by simp [Good]) (not_abortive_ret v)
      (fun p _ => argsOK_any (sgA_any 1 _) (by rw [evs_one_len hvs]; rfl)) trivial hks (by simp)
      Hy.gwauE Hy.pgJ Hy.jau (fun a ha => absurd ha (argCells_any (sgA_any 1 _)))
      (fun _ hq => hq.1) (fun _ _ hk => fin_par_keep hF hBe hk hks (by simp))
    have keep2 : fld st.memory e' 16 = fld s.memory e' 16 :=
      fin_slot_keep hF hBe hpk hks (Or.inl rfl) (j := 2) (by simp [evProtSlots]) fun _ => by simp
    refine Inv.costP_callD stack_push_nocap_cost fun t _ ht _ _ _ => ?_
    subst ht
    refine ⟨e', hB'.ev, ?_⟩
    show (fld st.memory e' 16).toNat < (fld st.memory e' 232).toNat
    rw [keep2, hsp rfl, show (232 : Nat) = 8 * 29 from rfl, hB'.evp 29 (by simp [parKeep])]
    exact hsp0

private theorem finOk1_costP_m6 {sw : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L : Locs}
    (hLc : L.lookup (nm "child") = some (.val (.word e)))
    (hsp0 : (fld sw.memory e' 16).toNat < (fld sw.memory e' 232).toNat) :
    Inv.CostP σ guestCtx (BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L (Gas0 sw e') true)
      finOk1 bOk1NoCap := by
  have Hy := finHyps_guestR_ic (σ := σ)
  have K := childCosts (σ := σ)
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hGsB : ∀ s st : State σ, GasB sw e e' s → fld st.memory e' 64 = fld s.memory e' 64 →
      fld st.memory e' 192 = fld s.memory e' 192 → GasB sw e e' { st with locals := s.locals } := by
    intro s st h k1 k2; unfold GasB at h ⊢; show (fld st.memory e' 64).toNat + (fld st.memory e' 192).toNat ≤ _; rw [k1, k2]; exact h
  unfold finOk1 bOk1NoCap
  refine Inv.CostP.mono (Inv.costP_seq (Inv.CostP.pre (iosCall_costP K hH (e := e)) fun s _ hbs => prbI_of_bs hLc hbs)
    (hoare_of_bsStep (bs_icos Hy hLc))
    (Inv.costP_seq (Inv.costP_of_cost (noH K set_retdata_paths)) (hoare_of_bsStep (bs_setret Hy hGsB))
      (Inv.costP_callD stack_push_nocap_cost fun s _ hbs _ _ _ => bs_sp_lt (s := s) hsp0 hbs)))
    (by unfold bIosM6 bSdM6; dsimp only [childBs, Wire.finBsGuest, bRbM6, bIosM6]; omega)

/-- `finB` split by `kind == 2` vs `kind ≠ 2`! -/
private theorem finB_costP_kind2 {sw : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L : Locs}
    (hLc : L.lookup (nm "child") = some (.val (.word e)))
    (hLk : L.lookup (nm "kind") = some (.val (.word 2)))
    (hsp0 : (fld sw.memory e' 16).toNat < (fld sw.memory e' 232).toNat) :
    Inv.CostP σ guestCtx (BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L (Gas0 sw e') true)
      finB bFinBKind2 := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold finB bFinBKind2
  refine Inv.CostP.mono (Inv.costP_ite (Ba := max bErrNoCap bOk2ZeroNoCap) (Bb := 0) ?_ (costP_false' fun u h => ?_)) (by omega)
  · refine Inv.costP_dec fun s _ ⟨hbs, _⟩ v _ _ => ?_
    have hbs' : BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L (Gas0 sw e') true
        (setVarHOLFinite (nm "empty") v s) := by
      obtain ⟨hfl, Γu, hB, hrd, hsp, hgs⟩ := hbs
      refine ⟨fun y hy => ?_, Γu, finB_locals hH hB _, hrd, hsp, hgs⟩
      have hne : nm "empty" ≠ y := fun h => by
        subst h; revert hy; decide
      rw [lk_set_ne _ _ hne]; exact hfl y hy
    refine (Inv.costP_ite (Inv.CostP.pre (finErr_costP_m6 (c := c) (c' := c') (rest := rest) hLc hsp0) fun t _ ⟨ht, _⟩ => ht ▸ hbs')
      (Inv.CostP.pre (finOk2_costP_m6 (c := c) (c' := c') (rest := rest) hLc hsp0) fun t _ ⟨ht, _⟩ => ht ▸ hbs')).mono (by omega)
  · obtain ⟨hbs, hc⟩ := h
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_lv, hbs.1 _ (by simp [finNames]), hLk] at hx; rw [ev_cw] at hy; cases hx; cases hy
    simp [wordCmpHOL] at hxy

private theorem finB_costP_other {sw : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L : Locs}
    {kd : BitVec 64} (hLc : L.lookup (nm "child") = some (.val (.word e)))
    (hLk : L.lookup (nm "kind") = some (.val (.word kd))) (hkd : kd ≠ 2)
    (hsp0 : (fld sw.memory e' 16).toNat < (fld sw.memory e' 232).toNat) :
    Inv.CostP σ guestCtx (BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR sw e c e' c' rest L (Gas0 sw e') true)
      finB bFinBOther := by
  have K := Wire.finCosts_guestR (σ := σ)
  have hcopy : Cost σ guestCtx finCopy bCopyM6 :=
    Cost.mono (cost_decCall K.mn (cost_ite (noH K memcpy_paths) cost_skip)) (by decide)
  unfold finB bFinBOther
  refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := max bErrNoCap bOk1NoCap + bCopyM6) (costP_false' fun u h => ?_) ?_) (by omega)
  · obtain ⟨hbs, hc⟩ := h
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hbs.1 _ (by simp [finNames]), hLk] at hx; rw [ev_cw] at hy; cases hx; cases hy
    simp [wordCmpHOL] at hxy; exact hkd hxy
  · refine Inv.CostP.mono (Inv.costP_seq (R := fun _ => True)
      (Inv.costP_ite (Inv.CostP.pre (finErr_costP_m6 (c := c) (c' := c') (rest := rest) hLc hsp0) fun t _ h => h.1.1)
        (Inv.CostP.pre (finOk1_costP_m6 (c := c) (c' := c') (rest := rest) hLc hsp0) fun t _ h => h.1.1))
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hcopy))
      (by omega)

/-- Call with exception handler where raising `hid` takes at most `BfEx` ticks while all other exits
take at most `Bf` ticks, yielding `max (1 + Bf) (1 + BfEx + Bh)` instead of `1 + Bf + Bh`. -/
private theorem costP_call_handlerP_split {P Q : State σ → Prop} {hid hv : MlS} {hp : ProgHOL 64}
    {f : MlS} {args : List (ExpHOL 64)}
    {Pre : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop} {Bf BfEx Bh : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hfEx : ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      ∀ (s : State σ), InCtx s guestCtx → s.locals = callee →
        Good (evaluateHOLFiniteState s body).1 →
        ∀ v, (evaluateHOLFiniteState s body).1 = some (.exception hid v) →
          s.clock ≤ (evaluateHOLFiniteState s body).2.clock + BfEx)
    (hspec : FunSpec σ guestCtx f R)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hex : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee v st, R vs (callEntryStateHOLFinite s callee) (.exception hid v) st →
        Q (setVarHOLFinite hv v { st with locals := s.locals }))
    (hh : Inv.CostP σ guestCtx Q hp Bh) :
    Inv.CostP σ guestCtx P (.call (some (none, some (hid, hv, hp))) f args)
      (max (1 + Bf) (1 + BfEx + Bh)) := by
  intro s hs hpP
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, some (hid, hv, hp))) f args)]
  dsimp only
  split
  · intro _; dsimp only; omega
  · rename_i values hvals
    rw [hs.1]
    split
    · intro _; dsimp only; omega
    · rename_i body callee rs hlook
      split
      · intro h; exact absurd rfl h.1
      · rename_i hclock
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + Bf ∧ InCtx st guestCtx := by
          intro r st heq hr
          have h1 := hf values body callee rs hlook (callEntryStateHOLFinite s callee)
            hs ⟨rfl, hpre s hs hpP values hvals callee⟩ (by rw [heq]; exact hr)
          have h2 := inCtx_eval (X := guestCtx) (s := callEntryStateHOLFinite s callee) hs body
          rw [heq] at h1 h2
          simp only [callEntryStateHOLFinite] at h1
          exact ⟨by omega, h2⟩
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none =>
            intro _
            obtain ⟨h1, _⟩ := hb _ _ hres (by simp [Good])
            dsimp only; omega
          | some res =>
            cases res with
            | returned v =>
              intro _
              obtain ⟨h1, _⟩ := hb _ _ hres (by simp [Good])
              dsimp only; split <;> (dsimp only; omega)
            | exception eid v =>
              by_cases heid : eid = hid
              · subst heid
                intro hg
                have h1ex : s.clock ≤ st.clock + 1 + BfEx := by
                  have h := hfEx values body callee rs hlook (callEntryStateHOLFinite s callee)
                    hs rfl (by rw [hres]; simp [Good]) v (by rw [hres])
                  rw [hres] at h; simp only [callEntryStateHOLFinite] at h; omega
                have h2 : InCtx st guestCtx := by
                  have := inCtx_eval (X := guestCtx) (s := callEntryStateHOLFinite s callee) hs body
                  rwa [hres] at this
                have hR : R values (callEntryStateHOLFinite s callee) (.exception eid v) st := by
                  have h := hspec values body callee rs hlook (callEntryStateHOLFinite s callee) hs rfl
                    (.exception eid v) (by rw [hres])
                  rwa [show (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).2 = st from
                    congrArg Prod.snd hres] at h
                have hQ := hex s hs hpP values hvals callee v st hR
                have hctx : InCtx (setVarHOLFinite hv v { st with locals := s.locals }) guestCtx := h2
                dsimp only at hg ⊢
                simp only [↓reduceIte] at hg ⊢
                revert hg
                split
                · split
                  · intro hg
                    have hhc := hh (setVarHOLFinite hv v { st with locals := s.locals }) hctx hQ hg
                    simp only [setVarHOLFinite] at hhc ⊢
                    omega
                  · intro _; dsimp only; omega
                · intro _; dsimp only; omega
              · intro hg
                obtain ⟨h1, _⟩ := hb _ _ hres (by simp [Good])
                dsimp only
                simp only [heid, ↓reduceIte, emptyLocalsHOLFinite]
                omega
            | _ =>
              intro hg
              obtain ⟨h1, _⟩ := hb _ _ hres (by simp_all [Good])
              dsimp only; (try simp only [emptyLocalsHOLFinite])
              omega

private theorem finA_costP_m6_ok {s0 : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L0 : Locs}
    (hLm : L0.lookup (nm "msg") = some (.val (.word (fld s0.memory c 40))))
    (hLk : L0.lookup (nm "kind") = some (.val (.word 2))) :
    Inv.CostP σ guestCtx (PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0)
      finA (1 + CfFast65536.bCf65536) := by
  have Hy := finHyps_guestR_ic (σ := σ)
  have K := Wire.finCosts_guestR (σ := σ)
  have hF := fin_hF Hy
  have hH := hF.hooks
  have hcall : Inv.CostP σ guestCtx
      (PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0)
      (.call (some (none, some (nmEvmErr, nm "err", finH))) (nm "create_finish")
        [lv (nm "msg"), lv (nm "child")])
      (max (1 + CfFast65536.bCf65536) (1 + 6 + bHM6)) := by
    refine costP_call_handlerP_split CfFast65536.cf_condCost_65536 CfNoEvmErr.cf_evmErr_cost
      (sumSpecO_rel Hy.cf) ?_ ?_ finH_costP_m6
    · intro s _ hpa vs hvs callee
      have hev0 : gword s nmEv = some e := pa_ev hpa
      obtain ⟨hfl, hJ, Γa, hG, hch, hΦ, hck, hx⟩ := hpa
      have hG0 := hG
      obtain ⟨p, hp, -⟩ := hG0
      obtain ⟨oe, hoe, hoeb, hoet⟩ := (hch.objs (e, c) (by simp)).1
      have hoeb' : oe.base = e := hoeb
      refine ⟨Γa, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp,
        (argsA Hy (evs_two hvs)).1, ⟨⟨oe, hoe, hoet, by rw [hoeb']; exact hev0⟩, jrNZ_congr rfl hJ, ?_⟩⟩
      intro msg hmsg q hq
      obtain ⟨v1, vs1, rfl, hv1, -⟩ := evs_cons_inv hvs
      rw [ev_lv, hfl _ (by simp [finNames]), hLm] at hv1
      simp only [List.head?_cons, Option.some.injEq] at hmsg
      rw [← Option.some.inj hv1] at hmsg
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hmsg
      subst hmsg
      have hq' : ptrsOf s = some q := (ptrsOf_congr rfl).symm.trans hq
      have h40 : fld s.memory c 40 = fld s0.memory c 40 := hck 5 (by omega)
      have h1 : CfOK guestC Γa s.memory q (fld s.memory c 40) :=
        Hy.cfX Γa s.memory q (e, c) (e', c') (hx.1 q hq' (e, c) (by simp))
          (hx.2 (e, c) (e', c') ⟨[], rest, rfl⟩)
      rw [h40] at h1
      exact h1
    · intro s _ hpa vs hvs callee v st hR
      have hev0 : gword s nmEv = some e := pa_ev hpa
      obtain ⟨hfl, hJ, Γa, hG, hch, hΦ, hck, hx⟩ := hpa
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γa (callEntryStateHOLFinite s callee) :=
        (G_locFree hH s _ _).mpr hG
      have hG0 := hG
      obtain ⟨p, hp, -⟩ := hG0
      obtain ⟨oe, hoe, hoeb, hoet⟩ := (hch.objs (e, c) (by simp)).1
      have hoeb' : oe.base = e := hoeb
      have hcf : ∀ msg, vs.head? = some (.val (.word msg)) → ∀ q,
          ptrsOf (callEntryStateHOLFinite s callee) = some q →
          CfOK guestC Γa (callEntryStateHOLFinite s callee).memory q msg := by
        intro msg hmsg q hq
        obtain ⟨v1, vs1, rfl, hv1, -⟩ := evs_cons_inv hvs
        rw [ev_lv, hfl _ (by simp [finNames]), hLm] at hv1
        simp only [List.head?_cons, Option.some.injEq] at hmsg
        rw [← Option.some.inj hv1] at hmsg
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hmsg
        subst hmsg
        have hq' : ptrsOf s = some q := (ptrsOf_congr rfl).symm.trans hq
        have h40 : fld s.memory c 40 = fld s0.memory c 40 := hck 5 (by omega)
        have h1 : CfOK guestC Γa s.memory q (fld s.memory c 40) :=
          Hy.cfX Γa s.memory q (e, c) (e', c') (hx.1 q hq' (e, c) (by simp))
            (hx.2 (e, c) (e', c') ⟨[], rest, rfl⟩)
        rw [h40] at h1
        exact h1
      obtain ⟨Γ', p1, p2, hc, hfq, hgas⟩ := hR (by simp [Good]) (not_abortive_evm v) Γa hGe
        ⟨p, (ptrsOf_congr rfl).trans hp, (argsA Hy (evs_two hvs)).1⟩
        ⟨⟨oe, hoe, hoet, by rw [hoeb']; exact hev0⟩, jrNZ_congr rfl hJ, hcf⟩
      have hfp : p2.fp = p1.fp := hfq p1 p2 hc.1 hc.2.1
      have hpa' := pa_sumW Hy (fun k hk => hk) Hy.gwcfE Hy.jcf
        ⟨hfl, hJ, Γa, hG, hch, hΦ, hck, hx⟩ hG hch hΦ hck hx hc
        (fun a hpa h => h.elim (fun h => h.2) (fun h => absurd (inObj_of_prot hGe hpa) h))
        (argsA Hy (p := p) (evs_two hvs)).2 hfp (hgas e hev0) _ hfl
      obtain ⟨_, hJ', Γ', hG', -⟩ := hpa'
      exact ⟨Γ', (G_locFree hH _ _ _).mpr hG', jrNZ_locals hJ' _⟩
  unfold finA
  have hin : Inv.CostP σ guestCtx
      (PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0)
      (.ite (.cmp .equal (lLoad "child" 160) (cw 0))
        (.dec (nm "err") .one (cw 0)
          (.call (some (none, some (nmEvmErr, nm "err", finH))) (nm "create_finish")
            [lv (nm "msg"), lv (nm "child")]))
        (callD (nm "state_restore") [lv (nm "csnap")]))
      (max (max (1 + CfFast65536.bCf65536) (1 + 6 + bHM6)) (1 + bSrM6 + 0)) :=
    Inv.costP_ite (Inv.costP_dec fun s' _ hs' v' _ _ => Inv.CostP.pre hcall (by
      intro t _ ht
      subst ht
      exact pa_locals hH hs'.1 _ fun y hy => lk_set_ne _ _ fun h => absurd (h ▸ hy) (by decide)))
      (Inv.CostP.pre (srCall_costP K hH) fun t _ h => by
        obtain ⟨_, hJ, Γa, hG, -⟩ := h.1; exact ⟨Γa, hG, hJ⟩)
  refine Inv.CostP.mono (Inv.costP_ite
    (Ba := max (max (1 + CfFast65536.bCf65536) (1 + 6 + bHM6)) (1 + bSrM6 + 0)) (Bb := 0)
    (Inv.costP_dec fun s _ hs v _ _ => ?_)
    (Inv.costP_of_cost cost_skip)) ?_
  · refine Inv.CostP.pre hin (fun t _ ht => ?_)
    subst ht
    exact pa_locals hH hs.1 _ fun y hy => lk_set_ne _ _ fun h => absurd (h ▸ hy) (by decide)
  · unfold bHM6 bSrM6 CfFast65536.bCf65536 Wire.finBsGuest
    decide +kernel

private theorem finA_costP_m6_err {s0 : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L0 : Locs}
    (hLc : L0.lookup (nm "child") = some (.val (.word e)))
    (herr : fld s0.memory e 160 ≠ 0) :
    Inv.CostP σ guestCtx (fun u => PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0 u ∧
        fld u.memory e 160 ≠ 0)
      finA (1 + bSrM6) := by
  have K := Wire.finCosts_guestR (σ := σ)
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold finA
  refine Inv.CostP.mono (Inv.costP_ite (Ba := 1 + bSrM6) (Bb := 0) ?_ (Inv.costP_of_cost cost_skip)) (by omega)
  refine Inv.costP_dec fun s _ ⟨⟨hpa, he160⟩, _⟩ v _ _ => ?_
  refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := 1 + bSrM6 + 0) (costP_false' fun u h => ?_) ?_) (by omega)
  · obtain ⟨hu, hc⟩ := h
    subst hu
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    have hlch : (setVarHOLFinite (nm "csnap") v s).locals.lookup (nm "child") = some (.val (.word e)) := by
      rw [lk_set_ne _ _ (by decide), hpa.1 _ (by simp [finNames]), hLc]
    have hx' := ev_lLoad_eq hlch hx
    rw [ev_cw] at hy; cases hy
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hx'
    rw [hx'] at hxy
    simp [wordCmpHOL] at hxy
    exact he160 hxy
  · refine Inv.CostP.pre (srCall_costP K hH) fun u _ ⟨hu, _⟩ => ?_
    subst hu
    obtain ⟨-, hJ, Γa, hG, -⟩ := hpa
    exact ⟨Γa, (G_locFree hH s _ _).mpr hG, jrNZ_locals hJ _⟩

private theorem finA_costP_m6_other {s0 : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L0 : Locs}
    {kd : BitVec 64} (hLk : L0.lookup (nm "kind") = some (.val (.word kd))) (hkd : kd ≠ 2) :
    Inv.CostP σ guestCtx (PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0)
      finA 0 := by
  unfold finA
  refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := 0) (costP_false' fun u h => ?_) (Inv.costP_of_cost cost_skip)) (by omega)
  obtain ⟨hpa, hc⟩ := h
  obtain ⟨w, hw, hw0⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  rw [ev_lv, hpa.1 _ (by simp [finNames]), hLk] at hx; rw [ev_cw] at hy; cases hx; cases hy
  simp [wordCmpHOL] at hxy; exact hkd hxy

private theorem finTail_costP_m6 {s0 : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L0 : Locs}
    {BA : Nat}
    (hLc : L0.lookup (nm "child") = some (.val (.word e)))
    (hLp : L0.lookup (nm "parent") = some (.val (.word (fld s0.memory c 0))))
    (hLr : L0.lookup (nm "rec") = some (.val (.word c)))
    (hLk : L0.lookup (nm "kind") = some (.val (.word (fld s0.memory c 16))))
    (hLmsg : L0.lookup (nm "msg") = some (.val (.word (fld s0.memory c 40))))
    (hFinA : fld s0.memory c 16 = 2 →
      Inv.CostP σ guestCtx (fun u => u = { s0 with locals := L0 } ∧
        PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0 u)
        finA BA) :
    Inv.CostP σ guestCtx (fun u => u = { s0 with locals := L0 } ∧
        PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0 u)
      finTail (max (BA + bFinBKind2) bFinBOther + bRM6) := by
  have Hy := finHyps_guestR_ic (σ := σ)
  have K := Wire.finCosts_guestR (σ := σ)
  have hF := fin_hF Hy
  have hH := hF.hooks
  have hD := Hy.drv
  have hA : Hoare σ guestCtx (fun u => u = { s0 with locals := L0 } ∧
      PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0 u) finA
      (fun r t => r = none → PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0 t) :=
    hoare_of_hoareG (hoareG_conseq (finA_hoare Hy hLmsg) (fun _ _ h => h.2)
      (fun r t _ _ h hr => h.elim (fun h => h.2) (fun h => absurd hr h.1)))
  have hRest : ∀ (B : Nat),
      (∀ u, PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0 u →
        ∀ u2, BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR u e c e' c' rest L0 (Gas0 u e') true u2 →
        (fld u.memory e' 16).toNat < (fld u.memory e' 232).toNat →
        Inv.CostP σ guestCtx (fun w => w = u2) finB B) →
      Inv.CostP σ guestCtx (PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) L0)
        (.seq (.assign .global nmEv (lv (nm "parent")))
          (.seq (.assign .global nmCC (lLoad "rec" 8)) (.seq finB finR))) (B + bRM6) := by
    intro B hFinB u hu hpa
    obtain ⟨hfl, hJ, Γa, hG, hch, -, hck, hx⟩ := id hpa
    have hck0 := hck 0 (by omega)
    simp only [show (8 * 0 : Nat) = 0 from rfl] at hck0
    have hic : fld u.memory c 0 = e' ∧ fld u.memory c 8 = c' := by
      obtain ⟨e1, c1, rest1, hfs1, -, -, hic⟩ := hch.chain
      simp only [List.cons.injEq, Prod.mk.injEq] at hfs1
      obtain ⟨⟨rfl, rfl⟩, rfl⟩ := hfs1
      cases hic with
      | step _ hp _ =>
          simp only [List.head?_cons, Option.some.injEq, Prod.mk.injEq] at hp
          exact ⟨hp.1.symm, hp.2.symm⟩
    have hpv : ev u (lv (nm "parent")) = some (.val (.word e')) := by
      rw [ev_lv, hfl _ (by simp [finNames]), hLp, ← hck0, hic.1]
    let u1 := setGlobalHOLFinite nmEv (.val (.word e')) u
    have hrv : ∀ v, ev u1 (lLoad "rec" 8) = some v → v = .val (.word c') := by
      intro v hv
      have hl : u1.locals.lookup (nm "rec") = some (.val (.word c)) := by
        show u.locals.lookup _ = _; rw [hfl _ (by simp [finNames]), hLr]
      rw [ev_lLoad_eq hl hv]
      show ValueHOL.val (.word (fld u.memory c 8)) = _
      rw [hic.2]
    let u2 := setGlobalHOLFinite nmCC (.val (.word c')) u1
    have hge : u2.globals.lookup nmEv = some (.val (.word e')) := by
      show ((u.globals.update (nmEv, _)).update (nmCC, _)).lookup nmEv = _
      rw [lookup_update_ne _ _ (by decide), lookup_update_self]
    have hgc : u2.globals.lookup nmCC = some (.val (.word c')) := by
      show ((u.globals.update (nmEv, _)).update (nmCC, _)).lookup nmCC = _
      rw [lookup_update_self]
    have hgo : ∀ g, g ≠ nmEv → g ≠ nmCC → u2.globals.lookup g = u.globals.lookup g := by
      intro g h1 h2
      show ((u.globals.update (nmEv, _)).update (nmCC, _)).lookup g = _
      rw [lookup_update_ne _ _ (Ne.symm h2), lookup_update_ne _ _ (Ne.symm h1)]
    obtain ⟨hB, hrd⟩ := finB_switch hD hG hch (t := u2) rfl rfl rfl hge hgc hgo hJ hx
    have hbs : BS guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR u e c e' c' rest L0 (Gas0 u e') true u2 :=
      ⟨fun x hx => hfl x hx, Γa, hB, hrd, fun _ => rfl, rfl, rfl⟩
    have hsp0 : (fld u.memory e' 16).toNat < (fld u.memory e' 232).toNat := by
      have := hch.stack (e, c) (e', c') ⟨[], rest, rfl⟩
      simpa only [evSp, evStackCap] using this
    suffices H0 : Inv.CostP σ guestCtx (fun w => w = u) (.seq (.assign .global nmEv (lv (nm "parent")))
        (.seq (.assign .global nmCC (lLoad "rec" 8)) (.seq finB finR))) (B + bRM6) from H0 u hu rfl
    have h1 : Hoare σ guestCtx (fun w => w = u) (.assign .global nmEv (lv (nm "parent")))
        (fun r w => r = none → w = u1) := by
      refine hoare_of_hoareG (hoareG_assignK fun w _ hw v hv _ => ?_)
      subst hw; rw [hpv] at hv; cases hv; exact fun _ => rfl
    have h2 : Hoare σ guestCtx (fun w => w = u1) (.assign .global nmCC (lLoad "rec" 8))
        (fun r w => r = none → w = u2) := by
      refine hoare_of_hoareG (hoareG_assignK fun w _ hw v hv _ => ?_)
      subst hw; rw [hrv v hv]; exact fun _ => rfl
    have hRcost : Cost σ guestCtx finR bRM6 :=
      Cost.mono (finR_cost K) (by unfold bR bRM6 Wire.finBsGuest; decide)
    refine Inv.CostP.mono (Inv.costP_seq (Inv.costP_of_cost (cost_assign _ _ _)) h1
      (Inv.costP_seq (Inv.costP_of_cost (cost_assign _ _ _)) h2
        (Inv.costP_seq (R := fun _ => True) (hFinB u hpa u2 hbs hsp0)
          (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hRcost)))) (by omega)
  unfold finTail
  by_cases hkd : fld s0.memory c 16 = 2
  · rw [hkd] at hLk
    refine Inv.CostP.mono (Inv.costP_seq (hFinA hkd) hA
      (hRest bFinBKind2 fun u _ u2 hbs hsp0 =>
        Inv.CostP.pre (finB_costP_kind2 hLc hLk hsp0) fun w _ hw => hw ▸ hbs)) (by omega)
  · refine Inv.CostP.mono (Inv.costP_seq (Inv.CostP.pre (finA_costP_m6_other hLk hkd) fun u _ h => h.2) hA
      (hRest bFinBOther fun u _ u2 hbs hsp0 =>
        Inv.CostP.pre (finB_costP_other hLc hLk hkd hsp0) fun w _ hw => hw ▸ hbs)) (by omega)

/-- **`finish_child` tight cost (any `ev[160]`)**: `bFinOkM6 ≈ 36.65B`. -/
theorem fin_condCost_m6_ok (M : Nat) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "finish_child") (sg0 [])
      (PreFinX guestC tEV tCK GP GR M) bFinOkM6 := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, rfl⟩ := lookupCode_zero code_fin hl
  rintro s0 hs0 ⟨_, Γ, p, hG, -, -, ⟨⟨fs, hch, hx⟩, -, hk⟩, hJ0⟩ hg
  obtain ⟨e, c, rest0, rfl, hev, hcc, hic⟩ := hch.chain
  obtain ⟨c1, hc1, hk1⟩ := hk
  rw [hcc, Option.some.injEq] at hc1; subst hc1
  obtain ⟨e', c', rest, rfl⟩ : ∃ e' c' rest, rest0 = (e', c') :: rest := by
    cases hic with
    | base h0 => exact absurd h0.1 hk1
    | step _ hp _ => cases rest0 with | nil => simp at hp | cons f rest => exact ⟨f.1, f.2, rest, rfl⟩
  have hgv : ∀ (lw : List (MlS × BitVec 64)) (g : MlS) (w : BitVec 64), gword s0 g = some w →
      ∀ u, DL s0 lw u → ∀ v, ev u (gv g) = some v → v = .val (.word w) := by
    intro lw g w hw u ⟨⟨l, hu⟩, _⟩ v hv; subst hu
    have : s0.globals.lookup g = some v := hv
    rw [gword_some hw] at this; exact (Option.some.inj this).symm
  have H0 : Inv.CostP σ guestCtx (DL s0 []) finBody bFinOkM6 := by
    refine dl_costDec (by simp only [List.map_nil]; decide) (hgv _ _ _ hcc) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (hgv _ _ _ hev) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 0) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 16) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 40) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 64) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 48) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 56) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 72) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 80) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 88) ?_
    rintro u hu ⟨⟨l, rfl⟩, hlw⟩ hg'
    have hlk : ∀ x w, (x, w) ∈ [(nm "contract_address", fld s0.memory c 88),
        (nm "out_size", fld s0.memory c 80), (nm "out_start", fld s0.memory c 72),
        (nm "child_mem_mark", fld s0.memory c 56), (nm "child_mark", fld s0.memory c 48),
        (nm "new_account_charged", fld s0.memory c 64), (nm "msg", fld s0.memory c 40),
        (nm "kind", fld s0.memory c 16), (nm "parent", fld s0.memory c 0), (nm "child", e),
        (nm "rec", c)] → l.lookup x = some (.val (.word w)) := fun x w h => hlw (x, w) h
    have hpa : PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) l { s0 with locals := l } :=
      ⟨fun x _ => rfl, jrNZ_locals hJ0 l, Γ, (G_locFree hH s0 l s0.clock).mpr hG,
        chainL_congr (s := s0) (s' := { s0 with locals := l }) rfl rfl hch,
        by have : Phi { s0 with locals := l } = Phi s0 := phi_locFree s0 _ _; rw [this], fun j _ => rfl,
        chainE_congr (s := s0) (s' := { s0 with locals := l }) rfl rfl hx⟩
    exact finTail_costP_m6 (BA := 1 + CfFast65536.bCf65536)
      (hlk _ _ (by simp)) (hlk _ _ (by simp)) (hlk _ _ (by simp)) (hlk _ _ (by simp)) (hlk _ _ (by simp))
      (fun hkd => Inv.CostP.pre (finA_costP_m6_ok (hlk _ _ (by simp)) (by rw [← hkd]; exact hlk _ _ (by simp)))
        fun _ _ h => h.2)
      _ hu ⟨rfl, hpa⟩ hg'
  exact H0 s0 hs0 ⟨⟨s0.locals, rfl⟩, fun _ h => by simp at h⟩ hg

/-- **`finish_child` tight cost when `ev[160] ≠ 0`**: `bFinErrM6 ≈ 23.46B` (skips `create_finish`!). -/
theorem fin_condCost_m6_err (M : Nat) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "finish_child") (sg0 [])
      (fun vs s Γ => PreFinX guestC tEV tCK GP GR M vs s Γ ∧
        ∃ e, gword s nmEv = some e ∧ fld s.memory e 160 ≠ 0) bFinErrM6 := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, rfl⟩ := lookupCode_zero code_fin hl
  rintro s0 hs0 ⟨_, Γ, p, hG, -, -, ⟨⟨⟨fs, hch, hx⟩, -, hk⟩, hJ0⟩, e1, hev1, herr1⟩ hg
  obtain ⟨e, c, rest0, rfl, hev, hcc, hic⟩ := hch.chain
  have heq : e1 = e := Option.some.inj (hev1.symm.trans hev)
  subst e1
  obtain ⟨c1, hc1, hk1⟩ := hk
  rw [hcc, Option.some.injEq] at hc1; subst hc1
  obtain ⟨e', c', rest, rfl⟩ : ∃ e' c' rest, rest0 = (e', c') :: rest := by
    cases hic with
    | base h0 => exact absurd h0.1 hk1
    | step _ hp _ => cases rest0 with | nil => simp at hp | cons f rest => exact ⟨f.1, f.2, rest, rfl⟩
  have hgv : ∀ (lw : List (MlS × BitVec 64)) (g : MlS) (w : BitVec 64), gword s0 g = some w →
      ∀ u, DL s0 lw u → ∀ v, ev u (gv g) = some v → v = .val (.word w) := by
    intro lw g w hw u ⟨⟨l, hu⟩, _⟩ v hv; subst hu
    have : s0.globals.lookup g = some v := hv
    rw [gword_some hw] at this; exact (Option.some.inj this).symm
  have H0 : Inv.CostP σ guestCtx (DL s0 []) finBody bFinErrM6 := by
    refine dl_costDec (by simp only [List.map_nil]; decide) (hgv _ _ _ hcc) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (hgv _ _ _ hev) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 0) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 16) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 40) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 64) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 48) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 56) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 72) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 80) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 88) ?_
    rintro u hu ⟨⟨l, rfl⟩, hlw⟩ hg'
    have hlk : ∀ x w, (x, w) ∈ [(nm "contract_address", fld s0.memory c 88),
        (nm "out_size", fld s0.memory c 80), (nm "out_start", fld s0.memory c 72),
        (nm "child_mem_mark", fld s0.memory c 56), (nm "child_mark", fld s0.memory c 48),
        (nm "new_account_charged", fld s0.memory c 64), (nm "msg", fld s0.memory c 40),
        (nm "kind", fld s0.memory c 16), (nm "parent", fld s0.memory c 0), (nm "child", e),
        (nm "rec", c)] → l.lookup x = some (.val (.word w)) := fun x w h => hlw (x, w) h
    have hpa : PA guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR s0 e c ((e', c') :: rest) l { s0 with locals := l } :=
      ⟨fun x _ => rfl, jrNZ_locals hJ0 l, Γ, (G_locFree hH s0 l s0.clock).mpr hG,
        chainL_congr (s := s0) (s' := { s0 with locals := l }) rfl rfl hch,
        by have : Phi { s0 with locals := l } = Phi s0 := phi_locFree s0 _ _; rw [this], fun j _ => rfl,
        chainE_congr (s := s0) (s' := { s0 with locals := l }) rfl rfl hx⟩
    exact finTail_costP_m6 (BA := 1 + bSrM6)
      (hlk _ _ (by simp)) (hlk _ _ (by simp)) (hlk _ _ (by simp)) (hlk _ _ (by simp)) (hlk _ _ (by simp))
      (fun _ => Inv.CostP.pre (finA_costP_m6_err (hlk _ _ (by simp)) herr1) fun w _ ⟨hw, hpa'⟩ => ⟨hpa', by rw [hw]; exact herr1⟩)
      _ hu ⟨rfl, hpa⟩ hg'
  exact H0 s0 hs0 ⟨⟨s0.locals, rfl⟩, fun _ h => by simp at h⟩ hg

/-! ## 4. Combined `rfFin_cost_m6` and `run_frames_amhp_m6_fast` -/

/-- Combined `rfFin` cost, splitting on `ev[160] = 0` vs `ev[160] ≠ 0`. -/
def bRfFinM6 : Nat := max (bFinOkM6 + 5) (1 + bSrM6 + bFinErrM6 + 6)

/-- Per-gas weight of `run_frames_amhp_m6_fast`. -/
def rfStepWHpM6Fast : Nat := max (R_step_m6 + 2 + 3) (bRfFinM6 + 1)

def bRFHpM6FastN (M : Nat) : Nat := (M + 1) * rfStepWHpM6Fast

def bRFHpM6FastA (M : Nat) : Nat := (M + 1) * rfStepWHpM6Fast + (Bab_step_m6 + 2)

private theorem rfFin_cost_m6 {M Bop Bfin : Nat}
    (H : RFHyps σ guestCtx (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi M Bop 2
      (max (1 + Wire.srBGuest + 0) 0 + 0) Bfin)
    {K : Nat} {G0 : BitVec 64} (hK : K ≤ M) :
    Inv.CostP σ guestCtx (StepPost (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi K G0 none)
      rfFin bRfFinM6 := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro s hs hsp hg
  obtain ⟨-, hgo, hJs, hdone⟩ := hsp
  by_cases hdo : s.locals.lookup nmDone = some (.val (.word 0))
  · -- `done = 0`: `rfFin` takes `.skip` (`0` ticks)!
    have Hskip : Inv.CostP σ guestCtx (fun u => u.locals.lookup nmDone = some (.val (.word 0))) rfFin 0 := by
      unfold rfFin
      refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := 0) (costP_false' fun u h => ?_) (Inv.costP_of_cost cost_skip)) (by omega)
      obtain ⟨hd, hc⟩ := h
      obtain ⟨w, hw, hw0⟩ := hc
      have := ev_cmp0 (ev_lv_eq hd) hw; rw [this] at hw0; exact absurd (by decide) hw0
    have h0 := Hskip s hs hdo hg; omega
  · have hΦs : Phi s ≤ M := by
      rcases hdone with ⟨hd, -⟩ | ⟨-, h⟩
      · exact absurd hd hdo
      · omega
    obtain ⟨⟨Γ0, hG0, fs0, hch0, hx0⟩, hJ0⟩ := id hJs
    obtain ⟨e0, c0, rest0, hfs0, hev0, -, -⟩ := hch0.chain
    subst hfs0
    obtain ⟨oe0, hoe0, hoeb0, hoet0⟩ := (hch0.objs (e0, c0) (by simp)).1
    have hoeb0' : oe0.base = e0 := hoeb0
    have hfinCallOk : Inv.CostP σ guestCtx (fun u => RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR u ∧ Phi u ≤ M)
        (.ite condKind0 rfExit (.dec nmErr2 .one (cw 0) finCall)) (1 + bFinOkM6 + (1 + 2 + 0)) := by
      refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := 1 + bFinOkM6 + (1 + 2 + 0))
        (Inv.costP_of_cost (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))) ?_) (by omega)
      refine Inv.costP_dec fun u _ ⟨⟨hJu, hΦu⟩, hku⟩ v _ _ => ?_
      refine Inv.costP_call (fin_condCost_m6_ok (σ := σ) M) ?_ (fun r hid hv hp h => by
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨-, rfl, rfl, rfl⟩ := h; exact excH_cost H _)
      intro w _ hw vs hvs cal
      subst hw
      obtain ⟨⟨Γw, hGw, hchw⟩, hJw⟩ := hJu
      obtain ⟨pw, hpw, -⟩ := id hGw
      exact ⟨Γw, pw, (G_locFree hH u _ _).mpr hGw, (ptrsOf_congr rfl).trans hpw,
        argsOK_any (sgA_any 0 []) (by simp [sgA, evs_zero hvs]),
        ⟨⟨(chainX_locFree u _ _).mpr hchw, by
          show Phi { u with locals := cal, clock := (setVarHOLFinite nmErr2 v u).clock - 1 } ≤ M
          rw [phi_locFree u]; exact hΦu, kindNZ_of hku⟩, jrNZ_locals hJw cal⟩⟩
    have hfinCallErr : Inv.CostP σ guestCtx (fun u => RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR u ∧
        Phi u ≤ M ∧ gword u nmEv = some e0 ∧ fld u.memory e0 160 ≠ 0)
        (.ite condKind0 rfExit (.dec nmErr2 .one (cw 0) finCall)) (1 + bFinErrM6 + (1 + 2 + 0)) := by
      refine Inv.CostP.mono (Inv.costP_ite (Ba := 0) (Bb := 1 + bFinErrM6 + (1 + 2 + 0))
        (Inv.costP_of_cost (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))) ?_) (by omega)
      refine Inv.costP_dec fun u _ ⟨⟨hJu, hΦu, heu, herru⟩, hku⟩ v _ _ => ?_
      refine Inv.costP_call (fin_condCost_m6_err (σ := σ) M) ?_ (fun r hid hv hp h => by
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨-, rfl, rfl, rfl⟩ := h; exact excH_cost H _)
      intro w _ hw vs hvs cal
      subst hw
      obtain ⟨⟨Γw, hGw, hchw⟩, hJw⟩ := hJu
      obtain ⟨pw, hpw, -⟩ := id hGw
      exact ⟨Γw, pw, (G_locFree hH u _ _).mpr hGw, (ptrsOf_congr rfl).trans hpw,
        argsOK_any (sgA_any 0 []) (by simp [sgA, evs_zero hvs]),
        ⟨⟨⟨(chainX_locFree u _ _).mpr hchw, by
          show Phi { u with locals := cal, clock := (setVarHOLFinite nmErr2 v u).clock - 1 } ≤ M
          rw [phi_locFree u]; exact hΦu, kindNZ_of hku⟩, jrNZ_locals hJw cal⟩,
          e0, heu, herru⟩⟩
    by_cases herr : fld s.memory e0 160 = 0
    · -- Case 1: `ev[160] = 0` → `frame_epilogue` takes `0` ticks, `finish_child` takes `≤ bFinOkM6`!
      have Hcase : Inv.CostP σ guestCtx (fun u => u = s) rfFin bRfFinM6 := by
        unfold rfFin
        refine Inv.CostP.mono (Inv.costP_ite (Ba := 0 + ((1 + 0 + 0) + (1 + bFinOkM6 + (1 + 2 + 0)))) (Bb := 0)
          ?_ (Inv.costP_of_cost cost_skip)) (by unfold bRfFinM6; omega)
        refine Inv.costP_seq (R := fun u => u = s) (Inv.costP_of_cost cost_skip)
          (hoare_skip fun u _ h _ => h.1) ?_
        refine Inv.costP_seq (R := fun u => RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR u ∧ Phi u ≤ M) ?_ ?_ hfinCallOk
        · refine Inv.costP_callD epi_zero_cost fun u _ hu _ _ _ => ?_
          subst hu; exact ⟨e0, hev0, herr⟩
        · refine hoare_callD H.epiS fun u _ hu vs hvs cal v st hR _ _ => ?_
          subst hu
          have hR' := hR (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJs) (by rw [H.hΦ.entry]; exact hΦs) v rfl
          rw [H.hΦ.entry] at hR'
          exact ⟨(H.hJ.loc _ _).mpr hR'.1, by rw [H.hΦ.loc]; omega⟩
      exact Hcase s hs rfl hg
    · -- Case 2: `ev[160] ≠ 0` → `frame_epilogue` takes `1 + bSrM6` and keeps `ev[160] ≠ 0`, `finish_child` takes `≤ bFinErrM6`!
      have Hcase : Inv.CostP σ guestCtx (fun u => u = s) rfFin bRfFinM6 := by
        unfold rfFin
        refine Inv.CostP.mono (Inv.costP_ite
          (Ba := 0 + ((1 + (max (1 + Wire.srBGuest + 0) 0 + 0) + 0) + (1 + bFinErrM6 + (1 + 2 + 0)))) (Bb := 0)
          ?_ (Inv.costP_of_cost cost_skip))
          (by unfold bRfFinM6 bSrM6 Wire.srBGuest; dsimp only [Wire.finBsGuest]; omega)
        refine Inv.costP_seq (R := fun u => u = s) (Inv.costP_of_cost cost_skip)
          (hoare_skip fun u _ h _ => h.1) ?_
        refine Inv.costP_seq (R := fun u => RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR u ∧
            Phi u ≤ M ∧ gword u nmEv = some e0 ∧ fld u.memory e0 160 ≠ 0) ?_ ?_ hfinCallErr
        · refine Inv.costP_callD H.epiC fun u _ hu vs hvs cal => ?_
          subst hu; exact ⟨evs_zero hvs, (H.hJ.entry _ _).mpr hJs, by rw [H.hΦ.entry]; exact hΦs⟩
        · refine hoare_callD (FunSpec.and H.epiS epi_keeps_ev_err) fun u _ hu vs hvs cal v st ⟨hR, hk⟩ _ _ => ?_
          subst hu
          have hR' := hR (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJs) (by rw [H.hΦ.entry]; exact hΦs) v rfl
          rw [H.hΦ.entry] at hR'
          have hk' := hk (by simp [Good]) (evs_zero hvs) v rfl Γ0 ((G_locFree hH u _ _).mpr hG0)
            (jrNZ_congr rfl hJ0) oe0 hoe0 hoet0 (by rw [hoeb0']; exact hev0)
          rw [hoeb0'] at hk'
          refine ⟨(H.hJ.loc _ _).mpr hR'.1, by rw [H.hΦ.loc]; omega, hk'.1, ?_⟩
          show fld st.memory e0 160 ≠ 0
          rw [hk'.2]; exact herr
      exact Hcase s hs rfl hg

/-! ### Instantiating amortized gas-weighted `run_frames` with `rfFin_cost_m6` -/

private theorem opCall_amhp_m6 {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bepi Bfin : Nat}
    (H : RFHyps σ guestCtx J Φ M Bop 2 Bepi Bfin) (HM : RFHpMono σ guestCtx J Φ M)
    (hW : OpAmortHpCost σ guestCtx J Φ M R_step_m6 Bab_step_m6) (hBab : Bop + 2 + 1 ≤ Bab_step_m6) :
    ∀ s, InCtx s guestCtx → J s → Φ s ≤ M → Ready s →
      Good (evaluateHOLFiniteState s opCall).1 →
      let res := evaluateHOLFiniteState s opCall
      (res.1 = none →
        Φ res.2 < Φ s ∧
        s.clock + 1 + hpPotPure res.2 + Φ res.2 * rfStepWHpM6Fast ≤
          res.2.clock + hpPotPure s + Φ s * rfStepWHpM6Fast) ∧
      (res.1 ≠ none →
        s.clock + 1 ≤ res.2.clock + hpPotPure s + (Bab_step_m6 + 2)) := by
  intro s hs hJs hΦs hrdy hg
  set W := rfStepWHpM6Fast with hWdef
  have hWR : R_step_m6 + 2 + 3 ≤ W := le_max_left _ _
  have hg' := hg
  revert hg'
  unfold opCall
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ (nm "op_dispatch") [opByte])]
  dsimp only
  split
  · intro hg'; exact absurd rfl hg'.2
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro hg'; exact absurd rfl hg'.2
    · rename_i body callee rs hlook
      split
      · intro hg'; exact absurd rfl hg'.1
      · rename_i hclk
        have heCtx : InCtx (callEntryStateHOLFinite s callee) guestCtx := hs
        have hceClk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp [callEntryStateHOLFinite]; omega
        have hcePot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        have hJe : J (callEntryStateHOLFinite s callee) := (H.hJ.entry s callee).mpr hJs
        have hΦe : Φ (callEntryStateHOLFinite s callee) = Φ s := H.hΦ.entry s callee
        have hre : Ready (callEntryStateHOLFinite s callee) := hrdy
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          try dsimp only
          cases r with
          | none => intro hg'; exact absurd rfl hg'.2
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · intro _
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                  rw [hres]; simp [Good]
                have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                  (by rw [hΦe]; exact hΦs) hre hGoodB).1 v (by rw [hres])
                rw [hres] at hOpW; dsimp only at hOpW
                have hOpS := (H.opS vs body callee rs hlook _ heCtx rfl (.returned v) (by rw [hres])
                  (by simp [Good]) (evs_one hvs) hJe (by rw [hΦe]; exact hΦs) hre).1 v rfl
                rw [hres] at hOpS; dsimp only at hOpS
                rw [hΦe] at hOpW hOpS; rw [hcePot] at hOpW
                have hΦloc : Φ { st with locals := s.locals } = Φ st := H.hΦ.loc st s.locals
                have hPotloc : hpPotPure { st with locals := s.locals } = hpPotPure st := rfl
                refine ⟨fun _ => ?_, fun h => absurd rfl h⟩
                dsimp only; rw [hΦloc, hPotloc]
                have hΔ : 1 ≤ Φ s - Φ st := by omega
                have hmul : R_step_m6 * (Φ s - Φ st) + 2 ≤ W * (Φ s - Φ st) := by
                  have h1 : (R_step_m6 + 2) * (Φ s - Φ st) ≤ W * (Φ s - Φ st) := Nat.mul_le_mul_right _ (by omega)
                  have h2 : R_step_m6 * (Φ s - Φ st) + 2 ≤ (R_step_m6 + 2) * (Φ s - Φ st) := by rw [Nat.add_mul]; omega
                  omega
                have hsub : Φ s * W = Φ st * W + (Φ s - Φ st) * W := by rw [← Nat.add_mul, Nat.add_sub_of_le (by omega)]
                rw [Nat.mul_comm W (Φ s - Φ st)] at hmul
                have hst_clk : ({ st with locals := s.locals } : State σ).clock = st.clock := rfl
                exact ⟨hOpS.2, by omega⟩
              · intro hg'; exact absurd rfl hg'.2
            | exception eid v =>
              dsimp only
              split
              · rename_i heq; subst heq
                split
                · split
                  · intro hg'
                    have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                      rw [hres]; simp [Good]
                    have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                      (by rw [hΦe]; exact hΦs) hre hGoodB).2.1 v (by rw [hres])
                    rw [hres] at hOpW; dsimp only at hOpW
                    have hOpS := (H.opS vs body callee rs hlook _ heCtx rfl (.exception nmEvmErr v) (by rw [hres])
                      (by simp [Good]) (evs_one hvs) hJe (by rw [hΦe]; exact hΦs) hre).2 v rfl
                    rw [hres] at hOpS; dsimp only at hOpS
                    rw [hΦe] at hOpW hOpS; rw [hcePot] at hOpW
                    set u := setVarHOLFinite nmErr v { st with locals := s.locals } with hudef
                    have huCtx : InCtx u guestCtx := inCtx_eval heCtx body |> fun hst => by rw [hres] at hst; exact hst
                    have hExcC : u.clock ≤ (evaluateHOLFiniteState u (excH nmErr)).2.clock + (1 + 2 + 0) :=
                      (cost_call (Bh := 0) H.excC (fun _ _ _ _ h => by cases h) u huCtx hg').1
                    have hresclk : ({ (evaluateHOLFiniteState u (excH nmErr)).2 with
                        locals := (evaluateHOLFiniteState u (excH nmErr)).2.locals.resVarEq (nmErr, s.locals.lookup nmErr) } : State σ).clock =
                        (evaluateHOLFiniteState u (excH nmErr)).2.clock := rfl
                    have hrespot : hpPotPure { (evaluateHOLFiniteState u (excH nmErr)).2 with
                        locals := (evaluateHOLFiniteState u (excH nmErr)).2.locals.resVarEq (nmErr, s.locals.lookup nmErr) } =
                        hpPotPure (evaluateHOLFiniteState u (excH nmErr)).2 := rfl
                    have huclk : u.clock = st.clock := rfl
                    refine ⟨fun hnone => ?_, fun _ => ?_⟩
                    · have hExcH := excH_hoare H (x := nmErr) (ls := s.locals) (v := v)
                        hOpS.1 hOpS.2 hΦs u huCtx rfl (by rw [hnone]; trivial)
                      rw [hnone] at hExcH
                      have hΦf : Φ { (evaluateHOLFiniteState u (excH nmErr)).2 with
                          locals := (evaluateHOLFiniteState u (excH nmErr)).2.locals.resVarEq (nmErr, s.locals.lookup nmErr) } =
                          Φ (evaluateHOLFiniteState u (excH nmErr)).2 := H.hΦ.res _ _ _
                      have hExcBoth : Φ (evaluateHOLFiniteState u (excH nmErr)).2 + act st ≤ Φ st ∧
                          hpOf st ≤ hpOf (evaluateHOLFiniteState u (excH nmErr)).2 := by
                        have hstep : Hoare σ guestCtx (fun t => t = u) (excH nmErr)
                            (fun r t => r = none ∧ Φ t + act st ≤ Φ st ∧ hpOf st ≤ hpOf t) := by
                          refine hoare_callD (FunSpec.and H.excS HM.excHp) ?_
                          intro s1 _ hs1 vs1 hvs1 cal1 v1 st1 ⟨hR1, hHp1⟩ _
                          subst hs1
                          have hJ1 : J (callEntryStateHOLFinite u cal1) :=
                            (H.hJ.entry _ _).mpr ((H.hJ.setVar _ _ _).mpr ((H.hJ.loc _ _).mpr hOpS.1))
                          have hΦ1 : Φ (callEntryStateHOLFinite u cal1) = Φ st := by rw [H.hΦ.entry, H.hΦ.setVar, H.hΦ.loc]
                          have hle1 := act_le st
                          obtain ⟨-, hΦ'⟩ := hR1 (by simp [Good]) (evs_one hvs1) hJ1 (by rw [hΦ1]; omega) v1 rfl
                          have hhp' := hHp1 (by simp [Good]) (evs_one hvs1) hJ1 (by rw [hΦ1]; omega) v1 rfl
                          rw [hΦ1] at hΦ'
                          have hhp_eq : hpOf (callEntryStateHOLFinite u cal1) = hpOf st := rfl
                          have hhp_loc : hpOf { st1 with locals := u.locals } = hpOf st1 := rfl
                          rw [hhp_eq] at hhp'
                          exact ⟨rfl, by rw [H.hΦ.loc]; exact hΦ', by rw [hhp_loc]; exact hhp'⟩
                        have h2 := hstep u huCtx rfl (by rw [hnone]; trivial)
                        rw [hnone] at h2; exact h2.2
                      have hΦdrop := hExcBoth.1
                      have hPotDrop : hpPotPure (evaluateHOLFiniteState u (excH nmErr)).2 ≤ hpPotPure st :=
                        hpPotPure_anti hExcBoth.2
                      have hΔ : 1 ≤ Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2 := by omega
                      have hact_le : Φ s + act st - Φ st ≤ Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2 := by omega
                      have hRle : R_step_m6 * (Φ s + act st - Φ st) ≤ R_step_m6 * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) :=
                        Nat.mul_le_mul_left R_step_m6 hact_le
                      have hmul : R_step_m6 * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) + (2 + 3) ≤
                          (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) * W := by
                        have h1 : (R_step_m6 + 2 + 3) * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) ≤
                            W * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) := Nat.mul_le_mul_right _ hWR
                        have h2 : R_step_m6 * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) + (2 + 3) ≤
                            (R_step_m6 + 2 + 3) * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) := by
                          rw [Nat.add_mul, Nat.add_mul]; omega
                        rw [Nat.mul_comm W _] at h1; omega
                      have hsub : Φ s * W = Φ (evaluateHOLFiniteState u (excH nmErr)).2 * W +
                          (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) * W := by
                        rw [← Nat.add_mul, Nat.add_sub_of_le (by omega)]
                      exact ⟨hExcH.2.2.2, by omega⟩
                    · have hOpC := H.opC vs body callee rs hlook _ heCtx ⟨rfl, evs_one hvs, hJe, by rw [hΦe]; exact hΦs, hre⟩ hGoodB
                      rw [hres] at hOpC; dsimp only at hOpC; omega
                  · intro hg'; exact absurd rfl hg'.2
                · intro hg'; exact absurd rfl hg'.2
              · rename_i hne; intro hg'
                have heid : eid ≠ nmEvmErr := fun h => by rw [h] at hne; simp at hne
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by rw [hres]; exact hg'
                have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                  (by rw [hΦe]; exact hΦs) hre hGoodB).2.2 (.exception eid v) (by rw [hres])
                  (fun _ h => by cases h) (fun _ h => by cases h; exact heid rfl)
                rw [hres] at hOpW; dsimp only at hOpW; rw [hcePot] at hOpW
                exact ⟨(fun h => by cases h), (fun _ => by change s.clock + 1 ≤ st.clock + hpPotPure s + (Bab_step_m6 + 2); omega)⟩
            | finalFfi _ =>
              dsimp only; intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by rw [hres]; exact hg'
              have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                (by rw [hΦe]; exact hΦs) hre hGoodB).2.2 _ (by rw [hres]) (fun _ h => by cases h) (fun _ h => by cases h)
              rw [hres] at hOpW; dsimp only at hOpW; rw [hcePot] at hOpW
              exact ⟨(fun h => by cases h), (fun _ => by change s.clock + 1 ≤ st.clock + hpPotPure s + (Bab_step_m6 + 2); omega)⟩
            | timeOut => dsimp only; intro hg'; exact absurd rfl hg'.1
            | error | «break» | «continue» => dsimp only; intro hg'; exact absurd rfl hg'.2

private theorem step_amhp_disp_m6 {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bepi Bfin : Nat}
    (H : RFHyps σ guestCtx J Φ M Bop 2 Bepi Bfin) (HM : RFHpMono σ guestCtx J Φ M)
    (hW : OpAmortHpCost σ guestCtx J Φ M R_step_m6 Bab_step_m6) (hBab : Bop + 2 + 1 ≤ Bab_step_m6)
    {t0 : State σ} (ht0 : InCtx t0 guestCtx) (hD : DispP t0) (hJs : J t0) (hΦs : Φ t0 ≤ M)
    (hg : Good (evaluateHOLFiniteState t0 rfStep).1) :
    let res := evaluateHOLFiniteState t0 rfStep
    (res.1 = none →
      Φ res.2 < Φ t0 ∧
      t0.clock + 1 + hpPotPure res.2 + Φ res.2 * rfStepWHpM6Fast ≤
        res.2.clock + hpPotPure t0 + Φ t0 * rfStepWHpM6Fast) ∧
    (res.1 ≠ none →
      t0.clock + 1 ≤ res.2.clock + hpPotPure t0 + (Bab_step_m6 + 2)) := by
  obtain ⟨hd0, hs0, v0, hv0, he0⟩ := hD
  set u1 := setVarHOLFinite nmPc v0 t0
  set u2 := setVarHOLFinite nmErr (.val (.word (BitVec.ofNat 64 0))) u1
  have hstep : evaluateHOLFiniteState t0 rfStep =
      let r := evaluateHOLFiniteState u2 opCall
      (r.1, { r.2 with locals := ((r.2.locals.resVarEq (nmErr, u1.locals.lookup nmErr)).resVarEq
          (nmPc, t0.locals.lookup nmPc)) }) := by
    unfold rfStep
    rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.ite condDone _ _)]
    dsimp only; split
    · rename_i w hw; change ev t0 condDone = some (.val (.word w)) at hw
      rw [hd0] at hw; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
      subst hw; rw [if_pos rfl]
      rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.ite condStop _ _)]
      dsimp only; split
      · rename_i w2 hw2; change ev t0 condStop = some (.val (.word w2)) at hw2
        rw [hs0] at hw2; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw2
        subst hw2; rw [if_pos rfl]
        rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.dec nmPc .one _ _)]
        dsimp only; split
        · rename_i hn; exact absurd hv0 (by change ev t0 (gLoad "ev" 0) = none at hn; rw [hn]; simp)
        · rename_i v hv; change ev t0 (gLoad "ev" 0) = some v at hv; rw [hv0] at hv; cases hv
          have hsh0 : shapeEqHOL .one (shapeOfHOLExact v0) = true := by
            obtain ⟨_, _, hv1⟩ := ev_gLoad hv0; rw [hv1]; simp [shapeEqHOL, shapeOfHOLExact]
          rw [if_pos hsh0]
          rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.ite condEnd _ _)]
          dsimp only; split
          · rename_i w3 hw3; change ev u1 condEnd = some (.val (.word w3)) at hw3
            rw [he0] at hw3; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw3
            subst hw3; rw [if_pos rfl]
            rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.dec nmErr .one (cw 0) opCall)]
            dsimp only; split
            · rename_i hn; exact absurd (ev_cw u1 0) (by change ev u1 (cw 0) = none at hn; rw [hn]; simp)
            · rename_i v2 hv2; change ev u1 (cw 0) = some v2 at hv2; rw [ev_cw u1 0] at hv2; cases hv2
              rw [if_pos (by simp [shapeEqHOL, shapeOfHOLExact])]
          · rename_i hne; exact absurd he0 (hne 0)
      · rename_i hne; exact absurd hs0 (hne 0)
    · rename_i hne; exact absurd hd0 (hne 0)
  have hg2 : Good (evaluateHOLFiniteState u2 opCall).1 := by rw [hstep] at hg; exact hg
  have hJu2 : J u2 := (H.hJ.setVar _ _ _).mpr ((H.hJ.setVar _ _ _).mpr hJs)
  have hΦu2 : Φ u2 = Φ t0 := by rw [H.hΦ.setVar, H.hΦ.setVar]
  have hru2 : Ready u2 := ⟨doneZ_of hd0, runNZ_of hs0⟩
  have hop := opCall_amhp_m6 H HM hW hBab u2 ht0 hJu2 (by rw [hΦu2]; exact hΦs) hru2 hg2
  rw [hstep]; dsimp only
  have hΦres : Φ { (evaluateHOLFiniteState u2 opCall).2 with
      locals := ((evaluateHOLFiniteState u2 opCall).2.locals.resVarEq (nmErr, u1.locals.lookup nmErr)).resVarEq
        (nmPc, t0.locals.lookup nmPc) } = Φ (evaluateHOLFiniteState u2 opCall).2 := by rw [H.hΦ.loc]
  have hPotRes : hpPotPure { (evaluateHOLFiniteState u2 opCall).2 with
      locals := ((evaluateHOLFiniteState u2 opCall).2.locals.resVarEq (nmErr, u1.locals.lookup nmErr)).resVarEq
        (nmPc, t0.locals.lookup nmPc) } = hpPotPure (evaluateHOLFiniteState u2 opCall).2 := rfl
  have hPotu2 : hpPotPure u2 = hpPotPure t0 := rfl
  rw [hΦres, hPotRes]; rw [hΦu2, hPotu2] at hop; exact hop

private theorem step_hp_nd_m6 (t0 : State σ) (hD : ¬ DispP t0) :
    Hoare σ guestCtx (fun t => t = t0) rfStep (fun r t => r = none ∧ hpOf t0 ≤ hpOf t) := by
  have hsd : ∀ {P : State σ → Prop}, (∀ s, P s → hpOf t0 ≤ hpOf s) →
      Hoare σ guestCtx P setDone (fun r t => r = none ∧ hpOf t0 ≤ hpOf t) := fun h =>
    hoare_assign fun s _ hP _ _ _ => ⟨rfl, h s hP⟩
  refine hoare_ite (hsd fun s h => by rw [h.1]) ?_
  refine hoare_ite (hsd fun s h => by rw [h.1.1]) ?_
  refine hoare_dec fun s _ ⟨⟨hs, hd0⟩, hs0⟩ v hv _ => ?_
  refine hoare_post (Q := fun r t => r = none ∧ hpOf t0 ≤ hpOf t) ?_ (fun _ _ _ _ h => h)
  refine hoare_ite (hsd fun u hu => by rw [hu.1, hs]; exact le_rfl) ?_
  exact hoare_false' fun u ⟨hu, he0⟩ => by subst hu; subst hs; exact hD ⟨hd0, hs0, v, hv, he0⟩

private theorem rfExit_hp_m6 (h0 : Nat) :
    Hoare σ guestCtx (fun s => h0 ≤ hpOf s) rfExit (fun r t => r = none ∧ h0 ≤ hpOf t) := by
  have hgl : ∀ (g : MlS) (e : ExpHOL 64), g ≠ gHeap → g ≠ gFrame → g ≠ gScratch →
      Hoare σ guestCtx (fun s => h0 ≤ hpOf s) (.assign .global g e) (fun r t => r = none ∧ h0 ≤ hpOf t) := by
    intro g e h1 h2 h3
    refine hoare_assignK fun s _ hP v _ _ => ⟨rfl, ?_⟩
    have hpt : ptrsOf (setGlobalHOLFinite g v s) = ptrsOf s := by
      unfold ptrsOf gword setGlobalHOLFinite; dsimp only
      rw [lookup_update_ne _ _ h1, lookup_update_ne _ _ h2, lookup_update_ne _ _ h3]
    show h0 ≤ hpOf (setGlobalHOLFinite g v s); unfold hpOf; rw [hpt]; exact hP
  refine hoare_seq (hgl nmEv _ (by decide) (by decide) (by decide)) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_seq (hoare_pre (hgl nmCC _ (by decide) (by decide) (by decide)) fun _ _ h => h.2)
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  exact hoare_assign fun s _ hP _ _ _ => ⟨rfl, hP.2⟩

private theorem fin_hp_m6 {J : State σ → Prop} {Φ : State σ → Nat} {M Bop Bepi Bfin : Nat}
    (H : RFHyps σ guestCtx J Φ M Bop 2 Bepi Bfin) (HM : RFHpMono σ guestCtx J Φ M)
    {K : Nat} {G0 : BitVec 64} (hK : K ≤ M) (h0 : Nat) :
    Hoare σ guestCtx (fun s => StepPost J Φ K G0 none s ∧ h0 ≤ hpOf s) rfFin
      (fun r t => r = none ∧ h0 ≤ hpOf t) := by
  refine hoare_ite ?_ (hoare_skip fun _ _ h => ⟨rfl, h.1.2⟩)
  refine hoare_pre (P := fun s => J s ∧ Φ s ≤ M ∧ h0 ≤ hpOf s) ?_ ?_
  · refine hoare_seq (R := fun r t => r = none ∧ J t ∧ Φ t ≤ M ∧ h0 ≤ hpOf t)
      (hoare_skip fun _ _ h => ⟨rfl, h⟩) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_seq (R := fun r t => r = none ∧ J t ∧ Φ t ≤ M ∧ h0 ≤ hpOf t)
      (hoare_callD (FunSpec.and H.epiS HM.epiHp) fun s _ ⟨_, hJs, hΦs, hh0⟩ vs hvs callee v st ⟨hR, hHp⟩ _ => by
        have hR' := hR (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJs) (by rw [H.hΦ.entry]; exact hΦs) v rfl
        have hHp' := hHp (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJs) (by rw [H.hΦ.entry]; exact hΦs) v rfl
        rw [H.hΦ.entry] at hR'
        have hhp_in : hpOf (callEntryStateHOLFinite s callee) = hpOf s := rfl
        have hhp_out : hpOf { st with locals := s.locals } = hpOf st := rfl
        rw [hhp_in] at hHp'
        exact ⟨rfl, (H.hJ.loc _ _).mpr hR'.1, by rw [H.hΦ.loc]; omega, by rw [hhp_out]; omega⟩)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_ite (hoare_pre (rfExit_hp_m6 h0) fun _ _ h => h.1.2.2.2) ?_
    refine hoare_dec fun s _ ⟨⟨_, hJs, hΦs, hh0⟩, hk⟩ _ _ _ => ?_
    refine hoare_post (Q := fun r t => r = none ∧ h0 ≤ hpOf t) ?_ (fun _ _ _ _ h => h)
    refine hoare_pre (P := fun u => J u ∧ Φ u ≤ M ∧ KindNZ u ∧ h0 ≤ hpOf u) ?_ fun u _ hu => by
      subst hu; exact ⟨(H.hJ.setVar _ _ _).mpr hJs, by rw [H.hΦ.setVar]; exact hΦs, kindNZ_of hk, hh0⟩
    refine hoare_callH (FunSpec.and H.finS HM.finHp) ?_ ?_
    · rintro s1 - ⟨hJ1, hΦ1, hkd1, hh1⟩ vs hvs callee v st ⟨hR, hHp⟩ _
      have hHp' := (hHp (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJ1) (by rw [H.hΦ.entry]; exact hΦ1) hkd1).1 v rfl
      have hhp_in : hpOf (callEntryStateHOLFinite s1 callee) = hpOf s1 := rfl
      have hhp_out : hpOf { st with locals := s1.locals } = hpOf st := rfl
      rw [hhp_in] at hHp'
      exact ⟨fun _ => ⟨rfl, by rw [hhp_out]; omega⟩, fun _ _ h => by cases h⟩
    · rintro s1 - ⟨hJ1, hΦ1, hkd1, hh1⟩ vs hvs callee v st ⟨hR, hHp⟩ _
      have hR' := (hR (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJ1) (by rw [H.hΦ.entry]; exact hΦ1) hkd1).2 v rfl
      have hHp' := (hHp (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJ1) (by rw [H.hΦ.entry]; exact hΦ1) hkd1).2 v rfl
      rw [H.hΦ.entry] at hR'
      have hhp_in : hpOf (callEntryStateHOLFinite s1 callee) = hpOf s1 := rfl; rw [hhp_in] at hHp'
      have hle := act_le st
      refine hoare_callD HM.excHp fun s2 _ hs2 vs2 hvs2 cal2 v2 st2 hHp2 _ => ?_
      subst hs2
      have hJ2 : J (callEntryStateHOLFinite (setVarHOLFinite nmErr2 v { st with locals := s1.locals }) cal2) :=
        (H.hJ.entry _ _).mpr ((H.hJ.setVar _ _ _).mpr ((H.hJ.loc _ _).mpr hR'.1))
      have hΦ2 : Φ (callEntryStateHOLFinite (setVarHOLFinite nmErr2 v { st with locals := s1.locals }) cal2) = Φ st := by
        rw [H.hΦ.entry, H.hΦ.setVar, H.hΦ.loc]
      have hHp2' := hHp2 (by simp [Good]) (evs_one hvs2) hJ2 (by rw [hΦ2]; omega) v2 rfl
      have hhp2_in : hpOf (callEntryStateHOLFinite (setVarHOLFinite nmErr2 v { st with locals := s1.locals }) cal2) = hpOf st := rfl
      have hhp2_out : hpOf { st2 with locals := (setVarHOLFinite nmErr2 v { st with locals := s1.locals }).locals } = hpOf st2 := rfl
      rw [hhp2_in] at hHp2'
      exact ⟨rfl, by rw [hhp2_out]; omega⟩
  · rintro s - ⟨⟨⟨-, -, hJs, hdone⟩, hh0⟩, w, hw, hw0⟩
    refine ⟨hJs, ?_, hh0⟩
    rcases hdone with ⟨hd, -⟩ | ⟨-, h⟩
    · have := ev_cmp0 (ev_lv_eq hd) hw; rw [this] at hw0; exact absurd (by decide) hw0
    · omega

private theorem loopBody_amhp_m6_fast {M Bop Bfin : Nat}
    (H : RFHyps σ guestCtx (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi M Bop 2
      (max (1 + Wire.srBGuest + 0) 0 + 0) Bfin)
    (HM : RFHpMono σ guestCtx (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi M)
    (hW : OpAmortHpCost σ guestCtx (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi M R_step_m6 Bab_step_m6)
    (hBab : Bop + 2 + 1 ≤ Bab_step_m6) :
    ∀ s, InCtx s guestCtx → rfI (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi M s →
      CondTrue s rfCond → Good (evaluateHOLFiniteState s rfLoopBody).1 →
      let res := evaluateHOLFiniteState s rfLoopBody
      ((res.1 = none ∨ res.1 = some .continue) →
        rfμ Phi res.2 < rfμ Phi s ∧
        s.clock + 1 + hpPotPure res.2 + rfμ Phi res.2 * rfStepWHpM6Fast ≤
          res.2.clock + hpPotPure s + rfμ Phi s * rfStepWHpM6Fast) ∧
      (res.1 ≠ some .break) ∧
      ((res.1 ≠ none ∧ res.1 ≠ some .continue) →
        (∀ v, res.1 ≠ some (.returned v)) ∧
        s.clock + 1 ≤ res.2.clock + hpPotPure s + rfμ Phi s * rfStepWHpM6Fast + (Bab_step_m6 + 2)) := by
  intro s hs hi hc hg
  have hiter_all := iter_hoare H (rfμ Phi s) s hs ⟨hi, hc, rfl⟩
  have hnoBrk : (evaluateHOLFiniteState s rfLoopBody).1 ≠ some .break := fun h => by
    have := (hiter_all (by rw [h]; trivial)).1; rw [h] at this; cases this
  have hnoRet : ∀ v, (evaluateHOLFiniteState s rfLoopBody).1 ≠ some (.returned v) := fun v h => by
    have := (hiter_all (by rw [h]; trivial)).1; rw [h] at this; cases this
  obtain ⟨G0, hgo, hJG⟩ := hi
  have hG0 : G0 ≠ 0 := condTrue_go hgo hc
  obtain ⟨hJs, hΦs⟩ := hJG hG0
  have hμs : rfμ Phi s = Phi s + 1 := rfμ_of_ne hgo hG0
  set W := rfStepWHpM6Fast with hWdef
  set t0 := setVarHOLFinite nmDone (.val (.word (BitVec.ofNat 64 0))) s with ht0def
  have hbody_eq : evaluateHOLFiniteState s rfLoopBody =
      let r := evaluateHOLFiniteState t0 (.seq rfStep rfFin)
      (r.1, { r.2 with locals := r.2.locals.resVarEq (nmDone, s.locals.lookup nmDone) }) := by
    unfold rfLoopBody
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec nmDone .one (cw 0) (.seq rfStep rfFin))]
    dsimp only; split
    · rename_i hn; exact absurd (ev_cw s 0) (by change ev s (cw 0) = none at hn; rw [hn]; simp)
    · rename_i v hv; change ev s (cw 0) = some v at hv; rw [ev_cw s 0] at hv; cases hv
      rw [if_pos (by simp [shapeEqHOL, shapeOfHOLExact])]
  have hgt0 : Good (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).1 := by rw [hbody_eq] at hg; exact hg
  have hJt0 : RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR t0 := (H.hJ.setVar _ _ _).mpr hJs
  have hΦt0 : Phi t0 = Phi s := H.hΦ.setVar _ _ _
  have hgot0 : t0.locals.lookup nmGo = some (.val (.word G0)) := by rw [ht0def, lk_set_ne _ _ (by decide)]; exact hgo
  have hdot0 : t0.locals.lookup nmDone = some (.val (.word 0)) := lk_set_self _ _ _
  have ht0ctx : InCtx t0 guestCtx := hs
  refine ⟨?_, hnoBrk, ?_⟩
  · intro hnc
    by_cases hD : DispP t0
    · rw [hbody_eq] at hnc ⊢; dsimp only at hnc ⊢
      rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.seq rfStep rfFin)] at hnc ⊢; dsimp only at hnc ⊢
      cases h1 : evaluateHOLFiniteState t0 rfStep with
      | mk r1 t1 =>
        rw [h1] at hnc; dsimp only at hnc ⊢
        cases r1 with
        | none =>
          have hg1 : Good (evaluateHOLFiniteState t0 rfStep).1 := by rw [h1]; simp [Good]
          have hstepW := (step_amhp_disp_m6 H HM hW hBab ht0ctx hD hJt0 (by rw [hΦt0]; exact hΦs) hg1).1 (by rw [h1])
          rw [h1] at hstepW; dsimp only at hstepW
          have hdone1 : Done0 none t1 := by
            have := step_done0 H (K := Phi s) hΦs t0 hD t0 hs ⟨rfl, hJt0, hΦt0, hdot0⟩ (by rw [h1]; trivial)
            rw [h1] at this; exact this
          have hsp1 : StepPost (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi (Phi s) G0 none t1 := by
            have := step_hoare H (K := Phi s) (G := G0) hΦs t0 hs ⟨hJt0, hΦt0, hgot0, hdot0⟩ (by rw [h1]; trivial)
            rw [h1] at this; exact this
          have hfin_eq : evaluateHOLFiniteState t1 rfFin = (none, t1) := by
            unfold rfFin; rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.ite _ _ .skip)]; dsimp only
            have hev : ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word 0)) := by
              rw [ev_cmp (ev_lv_eq hdone1.2) (ev_cw t1 0)]; rfl
            split
            · rename_i w hw; change ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word w)) at hw
              rw [hev] at hw; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
              subst hw; rw [if_pos rfl, evaluateHOLFiniteState_skip]
            · rename_i hne; exact absurd hev (hne 0)
          rw [hfin_eq]; dsimp only
          have hgo_res : (t1.locals.resVarEq (nmDone, s.locals.lookup nmDone)).lookup nmGo = some (.val (.word G0)) := by
            rw [lookup_resVarEq_ne _ _ (by decide)]; exact hsp1.2.1
          have hμ1 : rfμ Phi { t1 with locals := t1.locals.resVarEq (nmDone, s.locals.lookup nmDone) } = Phi t1 + 1 := by
            rw [rfμ_of_ne hgo_res hG0, H.hΦ.res]
          rw [hμ1, hμs]; rw [hΦt0, ← hWdef] at hstepW
          have ht0clk : t0.clock = s.clock := rfl
          have ht0pot : hpPotPure t0 = hpPotPure s := rfl
          have ht1clk : ({ t1 with locals := t1.locals.resVarEq (nmDone, s.locals.lookup nmDone) } : State σ).clock = t1.clock := rfl
          have ht1pot : hpPotPure { t1 with locals := t1.locals.resVarEq (nmDone, s.locals.lookup nmDone) } = hpPotPure t1 := rfl
          have h1W : (Phi t1 + 1) * W = Phi t1 * W + W := by rw [Nat.add_mul, Nat.one_mul]
          have h2W : (Phi s + 1) * W = Phi s * W + W := by rw [Nat.add_mul, Nat.one_mul]
          rw [ht1clk, ht1pot]; rw [ht0clk, ht0pot] at hstepW
          exact ⟨by omega, by omega⟩
        | some rv =>
          have hne_cont : rv ≠ .continue := fun hc' => by
            subst hc'
            have hStep := step_hoare H (K := Phi s) (G := G0) hΦs t0 hs ⟨hJt0, hΦt0, hgot0, hdot0⟩ (by rw [h1]; trivial)
            rw [h1] at hStep; exact absurd hStep.1 (by simp)
          rcases hnc with h | h
          · cases h
          · cases h; exact absurd rfl hne_cont
    · have hcost_nd : t0.clock ≤ (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock + bRfFinM6 := by
        have hc0 : Inv.CostP σ guestCtx (fun u => u = t0) (.seq rfStep rfFin) (0 + bRfFinM6) :=
          Inv.costP_seq (R := StepPost (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi (Phi s) G0 none)
            (step_cost_nd t0 hD)
            (hoare_conseq (step_hoare H (K := Phi s) (G := G0) hΦs)
              (fun u _ hu => by subst hu; exact ⟨hJt0, hΦt0, hgot0, hdot0⟩)
              (fun r u _ _ h hr => by subst hr; exact h))
            (rfFin_cost_m6 H hΦs)
        have h1 := hc0 t0 hs rfl hgt0; omega
      have htr : Tracked (evaluateHOLFiniteState s rfLoopBody).1 := by rcases hnc with h | h <;> rw [h] <;> trivial
      have hlt : rfμ Phi (evaluateHOLFiniteState s rfLoopBody).2 < rfμ Phi s := (hiter_all htr).2.2
      have hhp_nd : hpOf t0 ≤ hpOf (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2 := by
        have hseq : Hoare σ guestCtx (fun u => u = t0) (.seq rfStep rfFin) (fun r t => r = none ∧ hpOf t0 ≤ hpOf t) := by
          refine hoare_seq (R := fun r u => r = none ∧ StepPost (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi (Phi s) G0 none u ∧ hpOf t0 ≤ hpOf u)
            ?_ (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre (fin_hp_m6 H HM hΦs (hpOf t0)) fun _ _ h => h.2)
          intro u hu hueq htu; subst hueq
          have h1 := step_hoare H (K := Phi s) (G := G0) hΦs t0 hu ⟨hJt0, hΦt0, hgot0, hdot0⟩ htu
          have h2 := step_hp_nd_m6 t0 hD t0 hu rfl htu
          exact ⟨h1.1, by rw [← h1.1]; exact h1, h2.2⟩
        have htr0 : Tracked (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).1 := by rw [hbody_eq] at htr; exact htr
        exact (hseq t0 hs rfl htr0).2
      have hPot_nd : hpPotPure (evaluateHOLFiniteState s rfLoopBody).2 ≤ hpPotPure s := by
        have hp1 : hpPotPure (evaluateHOLFiniteState s rfLoopBody).2 =
            hpPotPure (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2 := by rw [hbody_eq]; rfl
        have hp0 : hpPotPure t0 = hpPotPure s := rfl
        rw [hp1, ← hp0]; exact hpPotPure_anti hhp_nd
      have hWfin : bRfFinM6 + 1 ≤ W := le_max_right _ _
      have hsub : rfμ Phi (evaluateHOLFiniteState s rfLoopBody).2 * W + W ≤ rfμ Phi s * W := by
        calc rfμ Phi (evaluateHOLFiniteState s rfLoopBody).2 * W + W
            = (rfμ Phi (evaluateHOLFiniteState s rfLoopBody).2 + 1) * W := by rw [Nat.add_mul, Nat.one_mul]
          _ ≤ rfμ Phi s * W := Nat.mul_le_mul_right W hlt
      have hclk_eq : (evaluateHOLFiniteState s rfLoopBody).2.clock =
          (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock := by rw [hbody_eq]
      have ht0clk : t0.clock = s.clock := rfl
      exact ⟨hlt, by omega⟩
  · intro hne; refine ⟨hnoRet, ?_⟩
    by_cases hD : DispP t0
    · rw [hbody_eq] at hne ⊢; dsimp only at hne ⊢
      rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.seq rfStep rfFin)] at hne ⊢; dsimp only at hne ⊢
      cases h1 : evaluateHOLFiniteState t0 rfStep with
      | mk r1 t1 =>
        rw [h1] at hne; dsimp only at hne ⊢
        cases r1 with
        | none =>
          have hdone1 : Done0 none t1 := by
            have := step_done0 H (K := Phi s) hΦs t0 hD t0 hs ⟨rfl, hJt0, hΦt0, hdot0⟩ (by rw [h1]; trivial)
            rw [h1] at this; exact this
          have hfin_eq : evaluateHOLFiniteState t1 rfFin = (none, t1) := by
            unfold rfFin; rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.ite _ _ .skip)]; dsimp only
            have hev : ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word 0)) := by
              rw [ev_cmp (ev_lv_eq hdone1.2) (ev_cw t1 0)]; rfl
            split
            · rename_i w hw; change ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word w)) at hw
              rw [hev] at hw; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
              subst hw; rw [if_pos rfl, evaluateHOLFiniteState_skip]
            · rename_i hne'; exact absurd hev (hne' 0)
          rw [hfin_eq] at hne; exact absurd rfl hne.1
        | some rv =>
          have hg1 : Good (evaluateHOLFiniteState t0 rfStep).1 := by
            rw [h1]; have hgt1 := hgt0
            rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.seq rfStep rfFin)] at hgt1
            dsimp only at hgt1; rw [h1] at hgt1; exact hgt1
          have hstepW := (step_amhp_disp_m6 H HM hW hBab ht0ctx hD hJt0 (by rw [hΦt0]; exact hΦs) hg1).2 (by rw [h1]; simp)
          rw [h1] at hstepW; dsimp only at hstepW
          have ht0clk : t0.clock = s.clock := rfl
          have ht0pot : hpPotPure t0 = hpPotPure s := rfl
          change s.clock + 1 ≤ t1.clock + hpPotPure s + rfμ Phi s * W + (Bab_step_m6 + 2)
          rw [ht0clk, ht0pot] at hstepW; omega
    · have hcost_nd : t0.clock ≤ (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock + bRfFinM6 := by
        have hc0 : Inv.CostP σ guestCtx (fun u => u = t0) (.seq rfStep rfFin) (0 + bRfFinM6) :=
          Inv.costP_seq (R := StepPost (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi (Phi s) G0 none)
            (step_cost_nd t0 hD)
            (hoare_conseq (step_hoare H (K := Phi s) (G := G0) hΦs)
              (fun u _ hu => by subst hu; exact ⟨hJt0, hΦt0, hgot0, hdot0⟩)
              (fun r u _ _ h hr => by subst hr; exact h))
            (rfFin_cost_m6 H hΦs)
        have h1 := hc0 t0 hs rfl hgt0; omega
      have hWfin : bRfFinM6 + 1 ≤ W := le_max_right _ _
      have hclk_eq : (evaluateHOLFiniteState s rfLoopBody).2.clock =
          (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock := by rw [hbody_eq]
      have ht0clk : t0.clock = s.clock := rfl
      have h1W : W ≤ rfμ Phi s * W := by rw [hμs, Nat.add_mul, Nat.one_mul]; omega
      omega

/-- **`run_frames` M6B fast pure-heap amortized gas-weighted bound**. -/
theorem run_frames_amhp_m6_fast {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "run_frames")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg0 []).params vs ∧ PreInvX guestC tEV tCK GP GR M vs s Γ)
      (bRFHpM6FastN M) (bRFHpM6FastA M) := by
  have hF := fhypsB_of_stage (σ := σ)
  have hB := bundle_ofX_R (op_dispatch_jSpecB hF M (by omega)) (Improvements.DispG.dispatch_costG hM)
    (fin_jSpec_guestR M) (fin_condCost_guestR M)
  have hRF := rfHyps_of_bundleX hB
  have hHM := rfHpMono_of_bundleX hB
  have hLoop : AmortHp σ guestCtx (rfI (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR) Phi M)
      (.while rfCond rfLoopBody) (bRFHpM6FastN M) (bRFHpM6FastA M) := by
    refine amhp_while_weighted (rfμ Phi) (M + 1) rfStepWHpM6Fast (Bab_step_m6 + 2) ?_ ?_
      (loopBody_amhp_m6_fast hRF hHM (op_dispatch_amhpE_m6 hM) (by unfold Bab_step_m6; omega)) ?_ ?_
    · intro s ⟨g, hg, h⟩
      exact ⟨g, hg, fun h0 => ⟨(hRF.hJ.dec s).mpr (h h0).1, by rw [hRF.hΦ.dec]; exact (h h0).2⟩⟩
    · intro s; unfold rfμ; rw [hRF.hΦ.dec]; rfl
    · intro s hs hp ht hr
      exact (iter_hoare hRF (rfμ Phi s) s hs ⟨hp.1, hp.2, rfl⟩ ht).2.1
    · intro s _ ⟨g, hg, h⟩ hc
      have hg0 := condTrue_go hg hc
      rw [rfμ_of_ne hg hg0]
      have := (h hg0).2; omega
  intro vs body callee rs hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero hRF.code hl
  unfold rfBody
  refine Tight2.amhp_dec fun s _ ⟨_, ⟨Γ, p, hG, _, _, ⟨hch, hΦ⟩, hJ⟩, _⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine (Tight2.amhp_seq (R := fun _ => True)
    (hLoop.pre fun t _ ht => ?_) (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono
    (by omega) (by unfold bRFHpM6FastN bRFHpM6FastA; omega)
  subst ht
  exact ⟨1, lk_set_self _ _ _, fun _ => ⟨(hRF.hJ.setVar _ _ _).mpr ⟨⟨Γ, hG, hch⟩, hJ⟩,
    by rw [hRF.hΦ.setVar]; exact hΦ⟩⟩

#eval ("bFinOkM6", bFinOkM6)
#eval ("bFinErrM6", bFinErrM6)
#eval ("bRfFinM6", bRfFinM6)
#eval ("rfStepWHpM6Fast", rfStepWHpM6Fast)
#eval ("bRFHpM6FastN (2^24+2)", bRFHpM6FastN (2 ^ 24 + 2))
#eval ("bRFHpM6FastA (2^24+2)", bRFHpM6FastA (2 ^ 24 + 2))

end InitECandidate.Solver.M6.FinFastM6

#print axioms InitECandidate.Solver.M6.FinFastM6.fin_condCost_m6_ok
#print axioms InitECandidate.Solver.M6.FinFastM6.fin_condCost_m6_err
#print axioms InitECandidate.Solver.M6.FinFastM6.run_frames_amhp_m6_fast

