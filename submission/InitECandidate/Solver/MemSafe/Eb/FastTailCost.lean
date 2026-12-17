import InitECandidate.Solver.Improvements.BuilderHeapCountFast
import InitECandidate.Solver.Vbal.Fast
import InitECandidate.Solver.AddrDec.LogsFast
import InitECandidate.Solver.MemSafe.Aw.Bloom
import InitECandidate.Solver.MemSafe.CsrCost.Span
import InitECandidate.Solver.MemSafe.Frames.SrCostG
import InitECandidate.Solver.MemSafe.Rec.WireR
import InitECandidate.Solver.MemSafe.Hooks.Rec
import InitECandidate.Solver.MemSafe.Eb.PlKeep
import InitECandidate.Solver.MemSafe.Eb.TabInst
import InitECandidate.Solver.MemSafe.Annot.DrvCfg
import InitECandidate.Solver.MemSafe.Helpers.GuestTypes

/-!
# Conditional costs of `validate_block_access_list_gas_limit` and `logs_bloom` under `G` (`FastTailCost`)

The access-list validator reads the account count from a heap table. Reuse
the packed table limit at entry. The bloom uses the branch-specific Keccak
copy bound for each address and topic and keeps the original loop limits.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Eb.FastTailCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks

variable {σ : Type}

/-! ## Shared bounded `<` counter loop combinator (`0 ≤ i ≤ N ≤ M < 2^63`) -/

private def cntMu (N : BitVec 64) (i : MlS) (u : State σ) : Nat :=
  match u.locals.lookup i with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

private theorem while_less_bounded {i n : MlS} {body : ProgHOL 64} {N : BitVec 64} {M B : Nat}
    (hN : N.toNat ≤ M) (hM : M < 2 ^ 63)
    (hBody : Cost σ guestCtx body B)
    (hStep : Steps σ i (· + BitVec.ofNat 64 1) body)
    (hKeep : Keeps σ n body) :
    Inv.CostP σ guestCtx
      (fun u => u.locals.lookup n = some (.val (.word N)) ∧
        ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
      (.while (.cmp .less (lv i) (lv n)) body) ((M + 1) * (B + 1)) := by
  refine Inv.costP_while
    (I := fun u => u.locals.lookup n = some (.val (.word N)) ∧
      ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
    (cntMu N i) M (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hBody) ?_ ?_ ?_
  · intro u _ ⟨⟨hn, I, hi, hIle⟩, w, hw, hw0⟩ _ hexit
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx1; cases hx1
    rw [ev_lv, hn] at hy1; cases hy1
    have hlt : I.toNat < N.toNat := by
      have hne : I ≠ N := by
        rintro rfl
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
      omega
    have hi1 := hStep u I hi (by rcases hexit with h | h <;> simp [h])
    have hn1 := hKeep u (by rcases hexit with h | h <;> simp [LoopExit, h])
    refine ⟨hn1.trans hn, I + BitVec.ofNat 64 1, hi1, ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  · intro u _ ⟨_, I, hi, _⟩ _
    simp only [cntMu, hi]; omega
  · intro k u _ ⟨⟨hn, I, hi, hIle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx1; cases hx1
    rw [ev_lv, hn] at hy1; cases hy1
    have hlt : I.toNat < N.toNat := by
      have hne : I ≠ N := by
        rintro rfl
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
      omega
    have hi1 := hStep u I hi (by rcases hexit with h | h <;> simp [h])
    simp only [cntMu, hi] at hk
    simp only [cntMu, hi1]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega

/-! ## 1. `validate_block_access_list_gas_limit` under `G` (`bal_accounts : tHTd20`) -/

def VbalPreG (_ : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ, G guestC (guestHooksR (σ := σ)) Γ s ∧
    ∃ o ∈ Γ, o.ty = tHTd20 ∧ gword s (nm "bal_accounts") = some o.base

abbrev cVbalG : Nat :=
  (BuilderHeapCountFast.cap20 + 1) * (InitECandidate.Solver.Vbal.Fast.obPriceFast + 1) +
    18446744073709551620

theorem vbal_condCostG :
    Inv.CalleeCostP σ guestCtx (nm "validate_block_access_list_gas_limit") VbalPreG cVbalG := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_one InitECandidate.Solver.Vbal.code_vb hl
  unfold InitECandidate.Solver.Vbal.vbBody
  intro s hs ⟨_, Γ, hG, o, ho, hot, hgb⟩ hg
  have hCapLe : (rd s.memory (o.base + BitVec.ofNat 64 24)).toNat ≤ BuilderHeapCountFast.cap20 :=
    BuilderHeapCountFast.g_table_count_heap20 Hooks.htabHooks_guestR hG ho
      (by rw [hot]; decide) (by rw [hot]; rfl) (by rw [hot]; decide)
  have hKeepCap : Keeps σ (nm "cap") InitECandidate.Solver.Vbal.obBody :=
    keepsB_sound (nm "cap") InitECandidate.Solver.Vbal.obBody (by decide_cbv)
  have hP : Inv.CostP σ guestCtx
      (fun t => gword t (nm "bal_accounts") = some o.base ∧ t.memory = s.memory)
      (.dec (nm "items") .one (cw 0)
        (.dec (nm "cap") .one (.load .one (.op .add [.var .global (nm "bal_accounts"), cw 24]))
          (.dec (nm "i") .one (cw 0)
            (.seq InitECandidate.Solver.Vbal.outerW InitECandidate.Solver.Vbal.tailS)))) cVbalG := by
    refine Inv.costP_dec fun s0 _ h0 v0 _ _ => ?_
    refine Inv.costP_dec fun s1 _ h1 v1 hv1 _ => ?_
    subst h1
    have hgb1 : s0.globals.lookup (nm "bal_accounts") = some (.val (.word o.base)) :=
      Frames.gword_some h0.1
    have hld1 : v1 = .val (.word (rd s.memory (o.base + BitVec.ofNat 64 24))) := by
      have hgv : ev (setVarHOLFinite (nm "items") v0 s0) (.var .global (nm "bal_accounts")) =
          some (.val (.word o.base)) := hgb1
      have h' := HtabEntries.ld_w (ev_add2 hgv (ev_cw _ 24)) hv1
      rw [h']
      change ValueHOL.val (.word (rd s0.memory _)) = _
      rw [h0.2]
    subst hld1
    refine Inv.costP_dec fun s2 _ h2 v2 hv2 _ => ?_
    subst h2
    rw [ev_cw] at hv2; cases hv2
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost InitECandidate.Solver.Vbal.tail_cost)
    refine (while_less_bounded (i := nm "i") (n := nm "cap") hCapLe (by decide)
      InitECandidate.Solver.Vbal.Fast.ob_cost_fast InitECandidate.Solver.Vbal.ob_steps hKeepCap).pre ?_
    rintro t _ rfl
    refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
  exact hP s hs ⟨hgb, rfl⟩ hg

/-! ## 2. `logs_bloom` under `G`, `logs : tLSTh`, `Aw.Below Γ O.toNat`, and `LogsRecsBelow` -/

def LogsBloomPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p lg O, vs = [.val (.word lg.base), .val (.word O)] ∧
    G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    lg ∈ Γ ∧ lg.ty = tLSTh ∧
    Aw.Below Γ O.toNat ∧ O.toNat % 8 = 0 ∧ heapBase ≤ O.toNat ∧ O.toNat ≤ p.hp ∧
    Eb.LogsRecsBelow Γ s.memory p.hp lg.base

abbrev lbMaxN : Nat := (heapEnd - heapBase) / 8

abbrev lbInnerB : Nat := (1 + InitECandidate.Solver.AddrDec.LogsFast.bloomPSplit) + 0
abbrev lbOuterB : Nat :=
  (1 + InitECandidate.Solver.AddrDec.LogsFast.bloomPSplit) + ((2 ^ 20 + 1) * (lbInnerB + 1) + 0)
abbrev cLogsBloomG : Nat :=
  (1 + InitECandidate.Solver.Copy.Tiny.tinyCopy 256 + 0) + ((lbMaxN + 1) * (lbOuterB + 1) + 0)

private theorem invoke_short_tiny' (entry : ExpHOL 64) (n : Nat) (hn : n ≤ 32) :
    Cost σ guestCtx (callD (nm "add_to_bloom") [lv (nm "out"), entry, cw n])
      (1 + InitECandidate.Solver.AddrDec.LogsFast.bloomPSplit) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD InitECandidate.Solver.AddrDec.LogsFast.bloom_callee_split ?_
  intro s _ _ vs he _
  obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv he
  obtain ⟨b, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
  rw [evs_nil] at h3; cases h3
  rw [ev_cw] at hc; cases hc
  refine ⟨BitVec.ofNat 64 n, rfl, ?_⟩
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  exact hn

private theorem lbInner_cost : Cost σ guestCtx Aw.lbInner lbInnerB :=
  cost_seq (invoke_short_tiny' _ 32 (by decide)) (cost_assign _ _ _)

/-- Memory/heap invariant preserved across `memzero(out, 256)` and every `add_to_bloom(out, _, _)` call. -/
private def LbMem (Γ : Gam) (s : State σ) (O : BitVec 64) (u : State σ) : Prop :=
  ∃ Γ' p', G guestC (guestHooksR (σ := σ)) Γ' u ∧ ptrsOf u = some p' ∧
    Ext Γ Γ' ∧ Aw.Below Γ' O.toNat ∧ O.toNat ≤ p'.hp ∧
    ∀ a : BitVec 64, ProtCell guestC Γ a → u.memory a = s.memory a

private theorem lbMem_congr {Γ : Gam} {s u v : State σ} {O : BitVec 64}
    (hm : v.memory = u.memory) (hg : v.globals = u.globals) (hd : v.memaddrs = u.memaddrs) (hbe : v.be = u.be)
    (h : LbMem Γ s O u) : LbMem Γ s O v := by
  obtain ⟨Γ', p', hG', hp', hext, hBel, hOle, hmem⟩ := h
  exact ⟨Γ', p', Struct.G_congr (s := u) (t := v) Hooks.guestHooksR_lawful hm hg hd hbe hG',
    (AllocImpl.ptrsOf_congr hg).trans hp', hext, hBel, hOle, fun a ha => by rw [hm]; exact hmem a ha⟩

private theorem protCell_ext {Γ Γ' : Gam} (hext : Ext Γ Γ') {a : BitVec 64} (h : ProtCell guestC Γ a) :
    ProtCell guestC Γ' a := by
  obtain ⟨o, ho, k, hk, hp, rfl⟩ := h
  obtain ⟨o', ho', hb, ht, hs⟩ := hext o ho
  exact ⟨o', ho', k, by unfold Obj.HasSlot at *; omega, by rw [ht]; exact hp, by unfold Obj.cell; rw [hb]⟩

private theorem hoare_add_to_bloom {Γ : Gam} {s : State σ} {O : BitVec 64} (hO8 : O.toNat % 8 = 0)
    (hO1 : heapBase ≤ O.toNat) (entry : ExpHOL 64) (n : Nat) :
    Hoare σ guestCtx
      (fun u => LbMem Γ s O u ∧ u.locals.lookup Aw.outN = some (.val (.word O)))
      (callD (nm "add_to_bloom") [lv Aw.outN, entry, cw n])
      (fun r t => r = none ∧ LbMem Γ s O t ∧ t.locals.lookup Aw.outN = some (.val (.word O))) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hAdd := Aw.awSpec_add_to_bloom hF.hX hF.hH Helpers.tagSlots_guestC Annot.drv_allocG Eb.tab_keccak
  refine hoare_callD hAdd ?_
  intro u _ ⟨⟨Γ', p', hG', hp', hext, hBel, hOle, hmem⟩, houtL⟩ vs' hvs' callee v st hR _
  obtain ⟨v1, r1, rfl, e1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨v2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨v3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  rw [ev_lw houtL] at e1; cases e1
  have hord' := Eb.ordered_of_G hG' hp'
  have hO60 : O.toNat ≤ 2 ^ 60 := by
    have := hord'.2.1; unfold heapEnd at this; omega
  have hGe : G guestC (guestHooksR (σ := σ)) Γ' (callEntryStateHOLFinite u callee) :=
    Struct.G_congr (s := u) Hooks.guestHooksR_lawful rfl rfl rfl rfl hG'
  have hpe : ptrsOf (callEntryStateHOLFinite u callee) = some p' :=
    (AllocImpl.ptrsOf_congr rfl).trans hp'
  obtain ⟨Γ'', p'', hG'', hp'', hext', -, hBel'', hm', hmod', -, -⟩ :=
    hR v rfl Γ' O.toNat p' hGe hpe hBel hO8 hO1 hOle ⟨O, rfl, le_refl _, hO60⟩
  obtain ⟨q', hq', -, hL', -⟩ := id hG'
  cases hq'.symm.trans hp'
  refine ⟨rfl, ⟨Γ'', p'', Struct.G_congr (s := st) Hooks.guestHooksR_lawful rfl rfl rfl rfl hG'',
    (AllocImpl.ptrsOf_congr rfl).trans hp'', ext_trans hext hext', hBel'', le_trans hOle hm'.1, ?_⟩, houtL⟩
  intro a ha
  have ha' : ProtCell guestC Γ' a := protCell_ext hext ha
  have hlt : a.toNat < O.toNat := by
    obtain ⟨o, ho, k, hk, -, rfl⟩ := ha'
    obtain ⟨o', ho', hlo, hhi⟩ := cell_in hord' hL' ho hk
    have := hBel o' ho'; omega
  have hnw : ¬ WCell guestC Γ' a := by
    obtain ⟨o, ho, k, hk, hpk, rfl⟩ := ha'
    rintro ⟨o', ho', k', hk', hne, he⟩
    obtain ⟨rfl, rfl⟩ := cell_inj hord' hL' ho ho' hk hk' he
    exact hne hpk
  have hal : p'.Allocated a.toNat := Frames.prot_alloc hord' hL' ha'
  have hm := hmod' a (by
    rintro (h | h | h)
    · omega
    · exact hnw h
    · exact h hal)
  exact hm.trans (hmem a ha)

private theorem hoare_lbOuter_mem {Γ : Gam} {s : State σ} {O : BitVec 64} (hO8 : O.toNat % 8 = 0)
    (hO1 : heapBase ≤ O.toNat) :
    Hoare σ guestCtx
      (fun u => LbMem Γ s O u ∧ u.locals.lookup Aw.outN = some (.val (.word O)))
      Aw.lbOuter
      (fun r t => (r = none ∨ r = some .continue) → LbMem Γ s O t) := by
  let InvL : State σ → Prop := fun u => LbMem Γ s O u ∧ u.locals.lookup Aw.outN = some (.val (.word O))
  have hAddPres : ∀ (entry : ExpHOL 64) (n : Nat),
      Hoare σ guestCtx InvL (callD (nm "add_to_bloom") [lv Aw.outN, entry, cw n])
        (fun r t => r = none ∧ InvL t) :=
    fun entry n => hoare_add_to_bloom (Γ := Γ) (s := s) (O := O) hO8 hO1 entry n
  have hInnerPres : Hoare σ guestCtx InvL Aw.lbInner (fun r t => r = none ∧ InvL t) := by
    unfold Aw.lbInner
    refine Spec.hoare_seq (hAddPres _ 32) (fun r _ _ hne _ h => absurd h.1 hne) ?_
    refine hoare_assign fun u _ ⟨_, hM, hO⟩ _ _ _ => ?_
    exact ⟨rfl, lbMem_congr rfl rfl rfl rfl hM, by rw [lk_set_ne _ _ (by decide)]; exact hO⟩
  have hWhilePres : Hoare σ guestCtx InvL (.while (.cmp .less (lv Aw.jN) (lv Aw.ntN)) Aw.lbInner)
      (fun r t => r = none ∧ InvL t) := by
    refine hoare_while (I := InvL) (fun u ⟨hM, hO⟩ => ⟨lbMem_congr rfl rfl rfl rfl hM, hO⟩) ?_
      (fun u _ hI _ => ⟨rfl, hI⟩)
    refine hoare_conseq hInnerPres (fun _ _ h => h.1) fun r t _ _ ⟨hr, hI⟩ =>
      ⟨fun _ => hI, fun h => (by rw [hr] at h; cases h), fun h => (by rw [hr] at h; cases h),
       fun _ h => (by rw [hr] at h; cases h)⟩
  unfold Aw.lbOuter
  refine hoare_dec fun u _ ⟨hM, hO⟩ v _ _ => ?_
  refine hoare_conseq (P := InvL) (Q := fun r t => r = none ∧ InvL t) ?_
    (fun t _ ht => by subst ht; exact ⟨lbMem_congr rfl rfl rfl rfl hM, by rw [lk_set_ne _ _ (by decide)]; exact hO⟩)
    (fun _ t _ _ ⟨_, hM', _⟩ _ => lbMem_congr rfl rfl rfl rfl hM')
  refine Spec.hoare_seq (hAddPres _ 20) (fun r _ _ hne _ h => absurd h.1 hne) ?_
  refine hoare_dec fun u1 _ ⟨_, hM1, hO1'⟩ _ _ _ => ?_
  refine hoare_conseq (P := InvL) (Q := fun r t => r = none ∧ InvL t) ?_
    (fun t _ ht => by subst ht; exact ⟨lbMem_congr rfl rfl rfl rfl hM1, by rw [lk_set_ne _ _ (by decide)]; exact hO1'⟩)
    (fun r t _ _ ⟨hr, hM', hO'⟩ => ⟨hr, lbMem_congr rfl rfl rfl rfl hM', by
      show (t.locals.resVarEq _).lookup Aw.outN = _
      rw [lookup_resVarEq_ne _ _ (by decide)]; exact hO'⟩)
  refine hoare_dec fun u2 _ ⟨hM2, hO2'⟩ _ _ _ => ?_
  refine hoare_conseq (P := InvL) (Q := fun r t => r = none ∧ InvL t) ?_
    (fun t _ ht => by subst ht; exact ⟨lbMem_congr rfl rfl rfl rfl hM2, by rw [lk_set_ne _ _ (by decide)]; exact hO2'⟩)
    (fun r t _ _ ⟨hr, hM', hO'⟩ => ⟨hr, lbMem_congr rfl rfl rfl rfl hM', by
      show (t.locals.resVarEq _).lookup Aw.outN = _
      rw [lookup_resVarEq_ne _ _ (by decide)]; exact hO'⟩)
  refine Spec.hoare_seq hWhilePres (fun r _ _ hne _ h => absurd h.1 hne) ?_
  refine hoare_assign fun u3 _ ⟨_, hM3, hO3'⟩ _ _ _ => ?_
  exact ⟨rfl, lbMem_congr rfl rfl rfl rfl hM3, by rw [lk_set_ne _ _ (by decide)]; exact hO3'⟩

theorem logs_bloom_condCostG :
    Inv.CalleeCostP σ guestCtx (nm "logs_bloom") LogsBloomPreG cLogsBloomG := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, Bo, rfl, hA', hB', hla, hlb⟩ :=
    lookupCode_two Aw.code_logs_bloom (by decide) hl
  intro s hs ⟨hloc, Γ, p, lg, O, hvs, hG, hp, hlg, hlgt, hBel, hO8, hO1, hO2, hRecs⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  -- From `G` and `lg ∈ Γ`, `lg.ty = tLSTh`, get array `x ∈ Γ` and bound `n = rd s.memory (lg.base + 8) ≤ lbMaxN`
  have hG0 := hG
  obtain ⟨q, hq, hord, hL, -, -, -, hW⟩ := hG0
  rw [hp] at hq; cases hq
  have hLst : lstW Γ s lg := Hooks.lstHooks_guestR.get Γ s lg (by rw [hlgt]; decide) (hW lg hlg)
  obtain ⟨-, -, hlo24, hnc, -, x, hx, hxb, hxt, hxs⟩ := hLst
  have hxAh : x.ty = tLSTAh := by
    rcases hxt with h | ⟨hs', -⟩
    · rw [h, hlgt]; rfl
    · rw [hlgt] at hs'; exact absurd hs' (by decide)
  have hszX : x.size ≤ heapEnd - heapBase := Frames.obj_size_le_heap hord hL hx
  have he8 : lstE lg.ty = 8 := by rw [hlgt]; decide
  rw [he8] at hxs
  set N : BitVec 64 := rd s.memory (lg.base + BitVec.ofNat 64 8) with hNdef
  set P : BitVec 64 := rd s.memory lg.base with hPdef
  have hNle : N.toNat ≤ lbMaxN := by
    have hN : lN s.memory lg = N := rfl
    rw [← hN]
    unfold lbMaxN heapEnd heapBase at hszX ⊢
    omega
  have hPeq : x.base = P := by
    have hP0 : lP s.memory lg = P := by unfold lP Obj.cell; simp [hPdef]
    rw [← hP0]; exact hxb
  have hLgSz : 24 ≤ lg.size := Hooks.lst_size (gamOK_of_layout hL) hlg (by rw [hlgt]; decide)
  have hLg0Prot : ProtCell guestC Γ lg.base :=
    ⟨lg, hlg, 0, by unfold Obj.HasSlot; omega, by rw [hlgt]; exact Hooks.lst_prot tLSTh (by decide) 0,
      by unfold Obj.cell; simp⟩
  have hLg8Prot : ProtCell guestC Γ (lg.base + BitVec.ofNat 64 8) :=
    ⟨lg, hlg, 1, by unfold Obj.HasSlot; omega, by rw [hlgt]; exact Hooks.lst_prot tLSTh (by decide) 1,
      by unfold Obj.cell; rfl⟩
  have hKeepN : Keeps σ (nm "n") Aw.lbOuter := keepsB_sound (nm "n") Aw.lbOuter (by decide_cbv)
  have hKeepP : Keeps σ (nm "p") Aw.lbOuter := keepsB_sound (nm "p") Aw.lbOuter (by decide_cbv)
  have hKeepO : Keeps σ (nm "out") Aw.lbOuter := keepsB_sound (nm "out") Aw.lbOuter (by decide_cbv)
  have hStepI : Steps σ (nm "i") (· + BitVec.ofNat 64 1) Aw.lbOuter := by
    have h := stepsB_sound (σ := σ) (nm "i") true Aw.lbOuter (by decide_cbv)
    simpa [stepFun] using h
  have hStepJ : Steps σ Aw.jN (· + BitVec.ofNat 64 1) Aw.lbInner := by
    have h := stepsB_sound (σ := σ) Aw.jN true Aw.lbInner (by decide_cbv)
    simpa [stepFun] using h
  have hKeepNt : Keeps σ Aw.ntN Aw.lbInner := keepsB_sound Aw.ntN Aw.lbInner (by decide_cbv)
  -- `memzero(out, 256)` costs `1 + tinyCopy 256 + 0` and preserves `LbMem Γ s O`
  have hMzCost : Inv.CostP σ guestCtx (fun _ => True) (callD (nm "memzero") [lv Aw.outN, cw 256])
      (1 + InitECandidate.Solver.Copy.Tiny.tinyCopy 256 + 0) := by
    refine Inv.costP_callD (InitECandidate.Solver.Copy.Tiny.memzero_tiny (M := 256) (by decide) guestCtx_code) ?_
    intro u _ _ vs' hvs' _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨v2, r2, rfl, e2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_cw] at e2; cases e2
    exact ⟨BitVec.ofNat 64 256, rfl, by decide⟩
  have hF := Rec.foldOK_guestR (σ := σ)
  have hO62 : O.toNat ≤ 2 ^ 62 := by
    have hhp : p.hp ≤ heapEnd := hord.2.1
    have h62 : heapEnd ≤ 2 ^ 62 := by decide
    omega
  have hMzPres : Hoare σ guestCtx
      (fun u => u.locals.lookup Aw.logsN = some (.val (.word lg.base)) ∧
        u.locals.lookup Aw.outN = some (.val (.word O)) ∧
        u.memory = s.memory ∧ u.globals = s.globals ∧ u.memaddrs = s.memaddrs ∧ u.be = s.be)
      (callD (nm "memzero") [lv Aw.outN, cw 256])
      (fun r t => r = none →
        t.locals.lookup Aw.logsN = some (.val (.word lg.base)) ∧
        t.locals.lookup Aw.outN = some (.val (.word O)) ∧
        LbMem Γ s O t) := by
    refine hoare_callD (FunSpec.and (Aw.funSpec_memzeroA hF.hX hF.hal Aw.domBelow_guestCtx) (Frames.funSpec_dom _)) ?_
    intro u _ ⟨hlgL, houtL, hmeq, hgeq, hdeq, hbeq⟩ vs' hvs' callee' v st ⟨hR, hdom, hbe⟩ _
    obtain ⟨v1, r1, rfl, e1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨v2, r2, rfl, e2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw houtL] at e1; cases e1
    rw [ev_cw] at e2; cases e2
    obtain ⟨hgl, hmod, -⟩ := hR (by simp [Good]) O (BitVec.ofNat 64 256) rfl rfl hO62
    have hInObj : ∀ y : BitVec 64, InObj Γ y.toNat → st.memory y = s.memory y := by
      intro y ⟨o, ho, h1, h2⟩
      have hbel := hBel o ho
      rw [← hmeq]
      exact hmod y (fun ⟨ha8, hlt⟩ => by omega)
    have hgl' : st.globals = s.globals := hgl.trans hgeq
    have hG' : G guestC (guestHooksR (σ := σ)) Γ { st with locals := u.locals } :=
      G_frame Hooks.guestHooksR_lawful hG (AllocImpl.ptrsOf_congr (s := s) (t := { st with locals := u.locals }) hgl')
        (fun g _ _ => by unfold gword; dsimp only; rw [hgl'])
        (fun g _ => by dsimp only; rw [hgl'])
        (hdom.trans hdeq) (hbe.trans hbeq) hInObj
    have hp' : ptrsOf { st with locals := u.locals } = some p :=
      (AllocImpl.ptrsOf_congr (s := s) (t := { st with locals := u.locals }) hgl').trans hp
    intro _
    refine ⟨hlgL, houtL, Γ, p, hG', hp', fun o ho => ⟨o, ho, rfl, rfl, le_refl _⟩, hBel, hO2, fun a ha => ?_⟩
    obtain ⟨o, ho, k, hk, -, rfl⟩ := ha
    exact hInObj _ (cell_in hord hL ho hk)
  -- Per-iteration cost of `lbOuter`: inner loop bounded by `2^20` using `LogsRecsBelow` + `LbMem`!
  let LoopI : State σ → Prop := fun u =>
    LbMem Γ s O u ∧
    u.locals.lookup Aw.outN = some (.val (.word O)) ∧
    u.locals.lookup (nm "n") = some (.val (.word N)) ∧
    u.locals.lookup Aw.pN = some (.val (.word P)) ∧
    ∃ I : BitVec 64, u.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ N.toNat
  have hOuterCost : Inv.CostP σ guestCtx (fun u => LoopI u ∧ CondTrue u (.cmp .less (lv (nm "i")) (lv (nm "n"))))
      Aw.lbOuter lbOuterB := by
    unfold Aw.lbOuter lbOuterB
    refine Inv.costP_dec fun u _ ⟨⟨hM, houtL, hnL, hpL, I, hiL, hIle⟩, w, hw, hw0⟩ vlog hvlog _ => ?_
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hiL] at hx1; cases hx1
    rw [ev_lv, hnL] at hy1; cases hy1
    have hIlt : I.toNat < N.toNat := by
      have hne : I ≠ N := by
        rintro rfl
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
      omega
    have hI8 : I * BitVec.ofNat 64 8 = BitVec.ofNat 64 (8 * I.toNat) := by
      apply BitVec.eq_of_toNat_eq
      have h8 : (BitVec.ofNat 64 8).toNat = 8 := rfl
      have : lbMaxN < 2 ^ 60 := by unfold lbMaxN heapEnd heapBase; decide
      rw [BitVec.toNat_mul, h8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      omega
    have hcell : P + I * BitVec.ofNat 64 8 = x.cell I.toNat := by
      unfold Obj.cell; rw [hPeq, hI8]
    have hSlot : x.HasSlot I.toNat := by
      unfold Obj.HasSlot
      have hN0 : (lN s.memory lg).toNat = N.toNat := rfl
      omega
    have hCellProt : ProtCell guestC Γ (P + I * BitVec.ofNat 64 8) :=
      ⟨x, hx, I.toNat, hSlot, by rw [hxAh]; exact Hooks.lstA_prot (Or.inl rfl) I.toNat, hcell⟩
    have hvlog' : vlog = .val (.word (rd s.memory (P + BitVec.ofNat 64 (8 * I.toNat)))) := by
      have h1 := HtabEntries.ld_w (ev_add2 (ev_lw hpL) (ev_mul2 (ev_lw hiL) (ev_cw _ 8))) hvlog
      rw [h1]
      show ValueHOL.val (.word (rd u.memory (P + I * BitVec.ofNat 64 8))) = _
      obtain ⟨-, -, -, -, -, -, -, hmemU⟩ := hM
      unfold rd
      rw [hmemU _ hCellProt, hI8]
    subst hvlog'
    set logW : BitVec 64 := rd s.memory (P + BitVec.ofNat 64 (8 * I.toNat))
    have hRec : Eb.LogRecOK Γ s.memory p.hp logW := hRecs I.toNat hIlt
    obtain ⟨⟨-, -, oLog, hoLog, hoLogB, hoLogT, hoLogSz⟩, hNtLe, -⟩ := hRec
    have hNtProt : ProtCell guestC Γ (logW + BitVec.ofNat 64 16) :=
      ⟨oLog, hoLog, 2, by unfold Obj.HasSlot; omega, by rw [hoLogT]; rfl, by unfold Obj.cell; rw [hoLogB]⟩
    have hAdd1Pres : Hoare σ guestCtx
        (fun t => t = setVarHOLFinite Aw.logN (.val (.word logW)) u)
        (callD (nm "add_to_bloom") [lv Aw.outN, Aw.ldk Aw.logN 0, cw 20])
        (fun r t => r = none → LbMem Γ s O t ∧ t.locals.lookup Aw.logN = some (.val (.word logW))) := by
      have h1 := hoare_add_to_bloom (Γ := Γ) (s := s) (O := O) hO8 hO1 (Aw.ldk Aw.logN 0) 20
      intro t ht htt ht' hr0
      subst htt
      have hout1 : (setVarHOLFinite Aw.logN (.val (.word logW)) u).locals.lookup Aw.outN = some (.val (.word O)) := by
        rw [lk_set_ne _ _ (by decide)]; exact houtL
      have hr := h1 _ ht ⟨lbMem_congr rfl rfl rfl rfl hM, hout1⟩ ht'
      refine ⟨hr.2.1, ?_⟩
      have hkl := keepsB_sound (σ := σ) Aw.logN (callD (nm "add_to_bloom") [lv Aw.outN, Aw.ldk Aw.logN 0, cw 20])
        (by decide_cbv) (setVarHOLFinite Aw.logN (.val (.word logW)) u) (by simp [LoopExit, hr0])
      exact hkl.trans (lk_set_self _ _ _)
    refine Inv.costP_seq (Inv.costP_of_cost (invoke_short_tiny' _ 20 (by decide))) hAdd1Pres ?_
    refine Inv.costP_dec fun u1 _ ⟨hM1, hlogL1⟩ vnt hvnt _ => ?_
    have hvnt' : vnt = .val (.word (rd s.memory (logW + BitVec.ofNat 64 16))) := by
      have h1 := HtabEntries.ld_w (ev_add2 (ev_lw hlogL1) (ev_cw _ 16)) hvnt
      rw [h1]
      show ValueHOL.val (.word (rd u1.memory (logW + BitVec.ofNat 64 16))) = _
      obtain ⟨-, -, -, -, -, -, -, hmem1⟩ := hM1
      unfold rd; rw [hmem1 _ hNtProt]
    subst hvnt'
    refine Inv.costP_dec fun u2 _ hu2 vj hvj _ => ?_
    subst hu2
    rw [ev_cw] at hvj; cases hvj
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_assign _ _ _))
    refine (while_less_bounded (i := Aw.jN) (n := Aw.ntN) (M := 2 ^ 20) hNtLe (by decide)
      lbInner_cost hStepJ hKeepNt).pre ?_
    rintro t _ rfl
    refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
  -- Outer loop + body
  unfold Aw.lbBody cLogsBloomG
  have hMain : Inv.CostP σ guestCtx
      (fun u => u.locals.lookup Aw.logsN = some (.val (.word lg.base)) ∧
        u.locals.lookup Aw.outN = some (.val (.word O)) ∧
        u.memory = s.memory ∧ u.globals = s.globals ∧ u.memaddrs = s.memaddrs ∧ u.be = s.be)
      Aw.lbBody cLogsBloomG := by
    unfold Aw.lbBody cLogsBloomG
    refine Inv.costP_seq (hMzCost.pre fun _ _ _ => trivial) hMzPres ?_
    refine Inv.costP_dec fun s1 _ ⟨hlgL1, houtL1, hM1⟩ vn hvn _ => ?_
    have hvn' : vn = .val (.word N) := by
      have h1 := HtabEntries.ld_w (ev_add2 (ev_lw hlgL1) (ev_cw _ 8)) hvn
      rw [h1]
      obtain ⟨-, -, -, -, -, -, -, hmem1⟩ := hM1
      show ValueHOL.val (.word (rd s1.memory (lg.base + BitVec.ofNat 64 8))) = _
      unfold rd; rw [hmem1 _ hLg8Prot]; rfl
    subst hvn'
    refine Inv.costP_dec fun s2 _ hs2 vp hvp _ => ?_
    subst hs2
    have hvp' : vp = .val (.word P) := by
      have hlgL2 : (setVarHOLFinite (nm "n") (.val (.word N)) s1).locals.lookup Aw.logsN = some (.val (.word lg.base)) := by
        rw [lk_set_ne _ _ (by decide)]; exact hlgL1
      have h1 := HtabEntries.ld_w (ev_add2 (ev_lw hlgL2) (ev_cw _ 0)) hvp
      rw [h1]
      obtain ⟨-, -, -, -, -, -, -, hmem1⟩ := hM1
      show ValueHOL.val (.word (rd s1.memory (lg.base + BitVec.ofNat 64 0))) = _
      have hz0 : lg.base + BitVec.ofNat 64 0 = lg.base := by simp
      rw [hz0]; unfold rd; rw [hmem1 _ hLg0Prot]; rfl
    subst hvp'
    refine Inv.costP_dec fun s3 _ hs3 vi hvi _ => ?_
    subst hs3
    rw [ev_cw] at hvi; cases hvi
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine (Inv.costP_while (I := LoopI) (cntMu N (nm "i")) lbMaxN
        (fun u ⟨hM, hO, hn, hp, I, hi, hle⟩ => ⟨lbMem_congr rfl rfl rfl rfl hM, hO, hn, hp, I, hi, hle⟩)
        (fun _ => rfl) hOuterCost ?_ ?_ ?_).pre ?_
    rotate_right 1
    · rintro t _ rfl
      refine ⟨lbMem_congr rfl rfl rfl rfl hM1,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact houtL1,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
    · intro u hu ⟨⟨hM, houtL, hnL, hpL, I, hiL, hIle⟩, w, hw, hw0⟩ ht hexit
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hiL] at hx1; cases hx1
      rw [ev_lv, hnL] at hy1; cases hy1
      have hlt : I.toNat < N.toNat := by
        have hne : I ≠ N := by
          rintro rfl
          simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
        have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
        omega
      have hM' := hoare_lbOuter_mem hO8 hO1 u hu ⟨hM, houtL⟩ ht hexit
      have hi1 := hStepI u I hiL (by rcases hexit with h | h <;> simp [h])
      have hn1 := hKeepN u (by rcases hexit with h | h <;> simp [LoopExit, h])
      have hp1 := hKeepP u (by rcases hexit with h | h <;> simp [LoopExit, h])
      have ho1 := hKeepO u (by rcases hexit with h | h <;> simp [LoopExit, h])
      have hNlt63 : N.toNat < 2 ^ 63 := by
        have : lbMaxN < 2 ^ 63 := by unfold lbMaxN heapEnd heapBase; decide
        omega
      refine ⟨hM', ho1.trans houtL, hn1.trans hnL, hp1.trans hpL, I + BitVec.ofNat 64 1, hi1, ?_⟩
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
    · intro u _ ⟨_, _, _, _, I, hiL, _⟩ _
      simp only [cntMu, hiL]; omega
    · intro k u _ ⟨⟨_, _, hnL, _, I, hiL, hIle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hiL] at hx1; cases hx1
      rw [ev_lv, hnL] at hy1; cases hy1
      have hlt : I.toNat < N.toNat := by
        have hne : I ≠ N := by
          rintro rfl
          simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
        have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
        omega
      have hi1 := hStepI u I hiL (by rcases hexit with h | h <;> simp [h])
      have hNlt63 : N.toNat < 2 ^ 63 := by
        have : lbMaxN < 2 ^ 63 := by unfold lbMaxN heapEnd heapBase; decide
        omega
      simp only [cntMu, hiL] at hk
      simp only [cntMu, hi1]
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  exact hMain s hs ⟨by rw [hloc]; exact hla, by rw [hloc]; exact hlb, rfl, rfl, rfl, rfl⟩ hg

#eval ("cVbalG", cVbalG)
#eval ("cLogsBloomG", cLogsBloomG)

end InitECandidate.Solver.MemSafe.Eb.FastTailCost

#print axioms InitECandidate.Solver.MemSafe.Eb.FastTailCost.vbal_condCostG
#print axioms InitECandidate.Solver.MemSafe.Eb.FastTailCost.logs_bloom_condCostG
