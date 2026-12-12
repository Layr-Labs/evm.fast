import InitECandidate.Solver.Vbal.Fast
import InitECandidate.Solver.AddrDec.LogsFast
import InitECandidate.Solver.MemSafe.Aw.Bloom
import InitECandidate.Solver.MemSafe.CsrCost.Span
import InitECandidate.Solver.MemSafe.Frames.SrCostG
import InitECandidate.Solver.MemSafe.Rec.WireR
import InitECandidate.Solver.MemSafe.Hooks.Rec

/-!
# Conditional costs of `validate_block_access_list_gas_limit` and `logs_bloom` under `G` (`FastTailCost`)

1. `vbal_condCostG`: under `G` and `bal_accounts : tHTd20`, `cap = lds 1 (bal_accounts + 24) ≤ 4,127,616`
   (`CsrCost.Span.g_table_count_live_span`), replacing `Vbal.Fast`'s `2^32 + 2` outer-loop bound
   (`1,040×` drop: `812.1 × 10^{27}` → `0.781 × 10^{27}`).
2. `logs_bloom_condCostG`: under `G`, `logs ∈ Γ` (`tLSTh`), and `Aw.Below Γ O.toNat` (`BlmR O`),
   `memzero(O, 256)` preserves `logs + 8` and `Hooks.lstHooks_guestR` bounds `n = lds 1 (logs + 8) ≤ 31,457,280`,
   replacing `AddrDec.LogsFast`'s `2^32 + 2` outer-loop bound
   (`136.5×` drop: `7,090.9 × 10^{27}` → `52.5 × 10^{27}`).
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
  (4127616 + 1) * (InitECandidate.Solver.Vbal.Fast.obPriceFast + 1) +
    18446744073709551620

theorem vbal_condCostG :
    Inv.CalleeCostP σ guestCtx (nm "validate_block_access_list_gas_limit") VbalPreG cVbalG := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_one InitECandidate.Solver.Vbal.code_vb hl
  unfold InitECandidate.Solver.Vbal.vbBody
  intro s hs ⟨_, Γ, hG, o, ho, hot, hgb⟩ hg
  have hCapLe : (rd s.memory (o.base + BitVec.ofNat 64 24)).toNat ≤ 4127616 :=
    InitECandidate.Solver.MemSafe.CsrCost.Span.g_table_count_live_span Hooks.htabHooks_guestR hG ho
      (by rw [hot]; decide)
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

/-! ## 2. `logs_bloom` under `G`, `logs : tLSTh`, and `Aw.Below Γ O.toNat` -/

def LogsBloomPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p lg O, vs = [.val (.word lg.base), .val (.word O)] ∧
    G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    lg ∈ Γ ∧ lg.ty = tLSTh ∧
    Aw.Below Γ O.toNat ∧ heapBase ≤ O.toNat ∧ O.toNat ≤ p.hp

abbrev lbMaxN : Nat := (heapEnd - heapBase) / 8

abbrev lbInnerB : Nat := (1 + InitECandidate.Solver.AddrDec.LogsFast.bloomPTiny) + 0
abbrev lbOuterB : Nat := (1 + InitECandidate.Solver.AddrDec.LogsFast.bloomPTiny) + (2 ^ 63 * (lbInnerB + 1) + 0)
abbrev cLogsBloomG : Nat :=
  (1 + InitECandidate.Solver.Copy.Tiny.tinyCopy 256 + 0) + ((lbMaxN + 1) * (lbOuterB + 1) + 0)

private theorem invoke_short_tiny' (entry : ExpHOL 64) (n : Nat) (hn : n ≤ 32) :
    Cost σ guestCtx (callD (nm "add_to_bloom") [lv (nm "out"), entry, cw n])
      (1 + InitECandidate.Solver.AddrDec.LogsFast.bloomPTiny) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD InitECandidate.Solver.AddrDec.LogsFast.bloom_callee_tiny ?_
  intro s _ _ vs he _
  obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv he
  obtain ⟨b, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
  rw [evs_nil] at h3; cases h3
  rw [ev_cw] at hc; cases hc
  refine ⟨BitVec.ofNat 64 n, rfl, ?_⟩
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  exact hn

private theorem lbOuter_cost :
    Cost σ guestCtx Aw.lbOuter lbOuterB := by
  have hi : Cost σ guestCtx Aw.lbInner lbInnerB :=
    cost_seq (invoke_short_tiny' _ 32 (by decide)) (cost_assign _ _ _)
  unfold Aw.lbOuter lbOuterB
  exact cost_dec (cost_seq (invoke_short_tiny' _ 20 (by decide)) (cost_dec
    (AcceptedInitializedLoopCost.cost_initialized_seq hi
      (by
        have h := stepsB_sound (σ := σ) Aw.jN true Aw.lbInner (by decide_cbv)
        simpa [stepFun] using h)
      (cost_assign _ _ _))))

theorem logs_bloom_condCostG :
    Inv.CalleeCostP σ guestCtx (nm "logs_bloom") LogsBloomPreG cLogsBloomG := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, Bo, rfl, hA', hB', hla, hlb⟩ :=
    lookupCode_two Aw.code_logs_bloom (by decide) hl
  intro s hs ⟨hloc, Γ, p, lg, O, hvs, hG, hp, hlg, hlgt, hBel, hO1, hO2⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  -- From `G` and `lg ∈ Γ`, `lg.ty = tLSTh`, bound `n = rd s.memory (lg.base + 8) ≤ lbMaxN`
  have hG0 := hG
  obtain ⟨q, hq, hord, hL, -, -, -, hW⟩ := hG0
  rw [hp] at hq; cases hq
  have hLst : lstW Γ s lg := Hooks.lstHooks_guestR.get Γ s lg (by rw [hlgt]; decide) (hW lg hlg)
  obtain ⟨-, -, hlo24, hnc, -, x, hx, -, -, hxs⟩ := hLst
  have hszX : x.size ≤ heapEnd - heapBase := Frames.obj_size_le_heap hord hL hx
  have he8 : lstE lg.ty = 8 := by rw [hlgt]; decide
  rw [he8] at hxs
  have hNle : (rd s.memory (lg.base + BitVec.ofNat 64 8)).toNat ≤ lbMaxN := by
    have hN : lN s.memory lg = rd s.memory (lg.base + BitVec.ofNat 64 8) := rfl
    rw [← hN]
    unfold lbMaxN heapEnd heapBase at hszX ⊢
    omega
  -- `lg.base + 8 < O.toNat`, so `memzero(O, 256)` preserves `s.memory (lg.base + 8)`!
  have hLgLt : (lg.base + BitVec.ofNat 64 8).toNat + 8 ≤ O.toNat := by
    have hbel := hBel lg hlg
    have hmin := (hL.1 lg hlg).2.2.2.1
    have h24 : (guestC.ty lg.ty).minSz = 24 := by rw [hlgt]; decide
    have hsc : scratchEnd < 2 ^ 64 := by decide
    have h8 : (BitVec.ofNat 64 8).toNat = 8 := by decide
    unfold Obj.hi at hbel
    unfold Obj.lo at hlo24
    rw [BitVec.toNat_add, h8, Nat.mod_eq_of_lt (by omega)]
    omega
  have hKeepN : Keeps σ (nm "n") Aw.lbOuter :=
    keepsB_sound (nm "n") Aw.lbOuter (by decide_cbv)
  have hStepI : Steps σ (nm "i") (· + BitVec.ofNat 64 1) Aw.lbOuter := by
    have h := stepsB_sound (σ := σ) (nm "i") true Aw.lbOuter (by decide_cbv)
    simpa [stepFun] using h
  -- `memzero(out, 256)` costs `1 + tinyCopy 256 + 0` and preserves every word at `< O.toNat`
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
        rd u.memory (lg.base + BitVec.ofNat 64 8) = rd s.memory (lg.base + BitVec.ofNat 64 8))
      (callD (nm "memzero") [lv Aw.outN, cw 256])
      (fun r t => r = none →
        t.locals.lookup Aw.logsN = some (.val (.word lg.base)) ∧
        rd t.memory (lg.base + BitVec.ofNat 64 8) = rd s.memory (lg.base + BitVec.ofNat 64 8)) := by
    refine hoare_callD (Aw.funSpec_memzeroA hF.hX hF.hal Aw.domBelow_guestCtx) ?_
    intro u _ ⟨hlgL, houtL, hmemEq⟩ vs' hvs' callee' v st hR _
    obtain ⟨v1, r1, rfl, e1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨v2, r2, rfl, e2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw houtL] at e1; cases e1
    rw [ev_cw] at e2; cases e2
    obtain ⟨-, hmod, -⟩ := hR (by simp [Good]) O (BitVec.ofNat 64 256) rfl rfl hO62
    refine fun _ => ⟨hlgL, ?_⟩
    show rd st.memory (lg.base + BitVec.ofNat 64 8) = _
    rw [← hmemEq]
    unfold rd
    rw [hmod (lg.base + BitVec.ofNat 64 8) (fun hle => by have := hle.2; omega)]; rfl
  unfold Aw.lbBody
  have hMain : Inv.CostP σ guestCtx
      (fun u => u.locals.lookup Aw.logsN = some (.val (.word lg.base)) ∧
        u.locals.lookup Aw.outN = some (.val (.word O)) ∧
        rd u.memory (lg.base + BitVec.ofNat 64 8) = rd s.memory (lg.base + BitVec.ofNat 64 8))
      Aw.lbBody cLogsBloomG := by
    unfold Aw.lbBody cLogsBloomG
    refine Inv.costP_seq (hMzCost.pre fun _ _ _ => trivial) hMzPres ?_
    refine Inv.costP_dec fun s1 _ ⟨hlgL1, hmem1⟩ vn hvn _ => ?_
    have hvn' : vn = .val (.word (rd s.memory (lg.base + BitVec.ofNat 64 8))) := by
      have h1 := HtabEntries.ld_w (ev_add2 (ev_lw hlgL1) (ev_cw _ 8)) hvn
      rw [h1, hmem1]
    subst hvn'
    refine Inv.costP_dec fun s2 _ hs2 vp _ _ => ?_
    subst hs2
    refine Inv.costP_dec fun s3 _ hs3 vi hvi _ => ?_
    subst hs3
    rw [ev_cw] at hvi; cases hvi
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine (while_less_bounded (i := nm "i") (n := nm "n") hNle (by decide)
      lbOuter_cost hStepI hKeepN).pre ?_
    rintro t _ rfl
    refine ⟨by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
  exact hMain s hs ⟨by rw [hloc]; exact hla, by rw [hloc]; exact hlb, rfl⟩ hg

#eval ("cVbalG", cVbalG)
#eval ("cLogsBloomG", cLogsBloomG)

end InitECandidate.Solver.MemSafe.Eb.FastTailCost

#print axioms InitECandidate.Solver.MemSafe.Eb.FastTailCost.vbal_condCostG
#print axioms InitECandidate.Solver.MemSafe.Eb.FastTailCost.logs_bloom_condCostG
