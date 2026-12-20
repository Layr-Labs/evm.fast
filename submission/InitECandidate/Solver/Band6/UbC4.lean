import InitECandidate.Solver.HpAm.Isk
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Improvements.BuilderHeapCountFast

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.warning false

/-!
# The cost walk: amortized slot loop body, slot loop, transaction-storage entry (Band6)

Amortizes `ws_storage_trie` cache misses across the entire `ubLoop2` double loop using
`Wit.WstAmort.wstPot`, then converts back to `Inv.CostP` at `c_loop2` via `amort_to_costP`.
Drops `bL2` by `~104×` from `2.154 × 10^29` to `~2.06 × 10^27`!
-/

namespace InitECandidate.Solver.Band6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Bal InitECandidate.Solver.Band3
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Stor
open InitECandidate.Solver.Wit.WstAmort
open InitECandidate.Solver.Band6.KeepStCnt
open InitECandidate.Solver.Band6.WgsAmort
open InitECandidate.Solver.HpAm

variable {σ : Type}

/-! ## Amortized declaration and `htab_item` combinators -/

section helpers
variable {cs : List Cap} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

private theorem cdecE_amort (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {E : Env} {F : Gam → Prop} (G : ValueHOL 64 → Prop) {Bn Ba : Nat}
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v)
    (hbody : ∀ v, G v → AmortH σ guestCtx (PE cs Γ0 s0 p0 (E.set n v) F) body Bn Ba) :
    AmortH σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) Bn Ba := by
  refine amh_dec fun s _ hp v hv _ => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  refine (hbody v (hfact Γ s v ⟨hIV, hLL, hFF⟩ hv)).pre fun t _ ht => ?_
  rcases ht.symm with rfl
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, le_set ⟨hLL, hFF⟩ n v, hFF⟩

private theorem cdec_cap_amort (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n : MlS} {e : ExpHOL 64} {body : ProgHOL 64} {E : Env} {F : Gam → Prop}
    {Bn Ba C : Nat} (hn : E n = none)
    (hload : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v →
      ∃ cw : BitVec 64, v = .val (.word cw) ∧ cw.toNat ≤ C)
    (hbody : AmortH σ guestCtx
      (fun s => PE cs Γ0 s0 p0 E F s ∧ BoundedInitializedLoop.LocalCap n C s) body Bn Ba) :
    AmortH σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n .one e body) Bn Ba := by
  refine amh_dec fun s _ hp v hv _ => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  obtain ⟨cw, rfl, hcw⟩ := hload Γ s v ⟨hIV, hLL, hFF⟩ hv
  refine hbody.pre fun t _ ht => ?_
  rcases ht.symm with rfl
  refine ⟨⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, ?_, hFF⟩,
    cw, lk_set_self _ _ _, hcw⟩
  intro y w hy
  have hne : n ≠ y := fun he => by rw [← he, hn] at hy; cases hy
  exact (lk_set_ne _ _ hne).trans (hLL y w hy)

private theorem cdecE_keep_cap_amort (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n cap : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {E : Env} {F : Gam → Prop} {Bn Ba C : Nat} (G : ValueHOL 64 → Prop)
    (hne : n ≠ cap)
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v)
    (hbody : ∀ v, G v → AmortH σ guestCtx
      (fun s => PE cs Γ0 s0 p0 (E.set n v) F s ∧ BoundedInitializedLoop.LocalCap cap C s) body Bn Ba) :
    AmortH σ guestCtx
      (fun s => PE cs Γ0 s0 p0 E F s ∧ BoundedInitializedLoop.LocalCap cap C s) (.dec n sh e body) Bn Ba := by
  refine amh_dec fun s _ hp v hv _ => ?_
  obtain ⟨⟨Γ, hIV, hLL, hFF⟩, cw, hc, hcw⟩ := hp
  refine (hbody v (hfact Γ s v ⟨hIV, hLL, hFF⟩ hv)).pre fun t _ ht => ?_
  rcases ht.symm with rfl
  exact ⟨⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩,
    le_set ⟨hLL, hFF⟩ n v, hFF⟩, cw, (lk_set_ne _ _ hne).trans hc, hcw⟩

private theorem citemE_amort (hH : HooksLawful guestC (guestHooksR (σ := σ))) {rn : MlS} {k : ProgHOL 64}
    {tabv iv : MlS} {E : Env} {F : Gam → Prop} {th0 : Nat} {TW IW : BitVec 64} {Bkn Bka : Nat}
    (hth : hkOf th0 = .tab) (hhp : (guestC.ty th0).region = .heap)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0)
    (hF : MonoF F) (ht : E tabv = some (.val (.word TW))) (hi : E iv = some (.val (.word IW)))
    (hTab : ∀ Γ, F Γ → ∃ S ∈ Γ, S.base = TW ∧ S.ty = th0)
    (hk : ∀ v, AmortH σ guestCtx (PE cs Γ0 s0 p0 (E.set rn v) (fun Γ => F Γ ∧ ItemG th0 v Γ)) k Bkn Bka) :
    AmortH σ guestCtx (PE cs Γ0 s0 p0 E F)
      (.decCall rn (.comb [.one, .one, .one]) (nm "htab_item") [lv tabv, lv iv] k)
      (1 + 0 + Bkn) (max (1 + 0) (1 + 0 + Bka)) := by
  have hF' := Rec.foldOK_guestR (σ := σ)
  have hItemAm : AmortCalleeH σ guestCtx (nm "htab_item")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p itemSg.params vs ∧ ItemPre vs s Γ) 0 0 :=
    amhCallee_of_amort (amortCallee_of_cost_keepStCnt
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "htab_item") (B := 0) rfl))
      (fun _ _ _ => trivial)
      (FunSpec.mono (pure_keep_stCnt (by decide_cbv)) fun _ _ _ _ h _ _ _ => h))
      (FunSpec.mono (hpMono_sumSpecA (sumSpec_htab_item_src (σ := σ))) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  refine amh_decCall hItemAm (fun s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee => by
      have hP : PI cs Γ0 s0 p0 (LE E F) Γ s := ⟨hIV, hLL, hFF⟩
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [le_ev hP.2 ht] at ha1
      rw [le_ev hP.2 hi] at ha2
      cases ha1; cases ha2
      obtain ⟨pT, hpT, -⟩ := id hP.1.1
      obtain ⟨S, hS0, hSb, hSt⟩ := hTab Γ hP.2.2
      exact ⟨Γ, pT, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
        (Frames.ptrsOf_congr rfl).trans hpT, argsOK_allAny (by simp [itemSg]) rfl,
        ⟨S, hS0, by rw [hSt]; exact hth, by rw [hSt]; exact hhp, IW, by rw [hSb]⟩⟩)
    (FunSpec.and (sumRel_fun (sumSpec_htab_item_src (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw4 hF'.hX (f := nm "htab_item") (by decide_cbv)))) ?_
  intro s hs ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ hsh
  have hP : PI cs Γ0 s0 p0 (LE E F) Γ s := ⟨hIV, hLL, hFF⟩
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [le_ev hP.2 ht] at ha1
  rw [le_ev hP.2 hi] at ha2
  cases ha1; cases ha2
  obtain ⟨pT, hpT, -⟩ := id hP.1.1
  obtain ⟨S, hS0, hSb, hSt⟩ := hTab Γ hP.2.2
  obtain ⟨Γ1, pp, pp', hc, hq, hT2⟩ := call_cs hH hP.1.1 hord0 hL0 (sg := itemSg) (Pre := ItemPre)
    (PW' := fun _ _ _ _ => False) (Q := ItemPost) (vs := [.val (.word TW), .val (.word IW)])
    (r := .returned v) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
    ⟨pT, hpT, argsOK_allAny (by simp [itemSg]) rfl⟩
    ⟨S, hS0, by rw [hSt]; exact hth, by rw [hSt]; exact hhp, IW, by rw [hSb]⟩
    (fun g _ => by simp [itemSg]) (fun a h => absurd h (argCells_noBuf (by simp [itemSg])))
    (fun y _ h => absurd h id) hd hbe
  refine (hk v).pre fun t _ ht' => ?_
  rcases ht'.symm with rfl
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh
    exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b, c], _ =>
  have hx : Ext Γ Γ1 := hc.2.2.2.1
  obtain ⟨S', hS', hS'b, hS't, -⟩ := hx S hS0
  refine ⟨Γ1, ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hIV.2 g hg)⟩,
    ?_, hF Γ Γ1 hx hFF, a, b, c, rfl, fun ha => ?_⟩
  · intro y w hy
    by_cases hyx : y = rn
    · subst hyx
      rw [env_set_self] at hy; cases hy
      exact lk_set_self _ _ _
    · rw [env_set_ne E _ hyx] at hy
      exact (lk_set_ne _ _ (Ne.symm hyx)).trans (hLL y w hy)
  · have hq' := hq (wv [a, b, c]) rfl a b c rfl ha S' hS' (by simp [hS'b, hSb])
      (by rw [hS't, hSt]; exact hth) (by rw [hS't, hSt]; exact hhp)
    rw [hS't, hSt] at hq'
    exact hq'

end helpers

private theorem noBrk_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    (hk : Copy.NoBrk (σ := σ) k) : Copy.NoBrk (σ := σ) (.dec x sh e k) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]; dsimp only
  split
  · simp
  · split
    · exact hk _
    · simp

private theorem noBrk_callD {f : MlS} {args : List (ExpHOL 64)} :
    Copy.NoBrk (σ := σ) (callD f args) := by
  intro s
  unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, none)) f args)]; dsimp only
  split
  · simp
  · split
    · simp
    · rename_i body callee rs _
      split
      · simp
      · cases h : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none => simp
          | some rv =>
            cases rv with
            | returned v => dsimp only; split <;> simp
            | _ => simp

private theorem noBrk_decCall {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} (hk : Copy.NoBrk (σ := σ) k) : Copy.NoBrk (σ := σ) (.decCall x sh f args k) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]; dsimp only
  split
  · simp
  · split
    · simp
    · rename_i body callee rs _
      split
      · simp
      · cases h : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none => simp
          | some rv =>
            cases rv with
            | returned v => dsimp only; split <;> [exact hk _; simp]
            | _ => simp

private theorem noBrk_while {c : ExpHOL 64} {body : ProgHOL 64} :
    Copy.NoBrk (σ := σ) (.while c body) := by
  intro s
  induction hclk : s.clock using Nat.strong_induction_on generalizing s with
  | h n ih =>
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]; dsimp only
    split
    · split
      · split
        · simp
        · cases hb : evaluateHOLFiniteState (decClockHOLFinite s) body with
          | mk r1 t1 =>
            cases r1 with
            | none =>
              have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body
              rw [hb] at hle
              exact ih t1.clock (by simp [decClockHOLFinite] at hle; omega) t1 rfl
            | some rv =>
              cases rv with
              | «break» => simp
              | «continue» =>
                have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body
                rw [hb] at hle
                exact ih t1.clock (by simp [decClockHOLFinite] at hle; omega) t1 rfl
              | _ => simp
      · simp
    · simp

private theorem noBrk_ubL2Inner : Copy.NoBrk (σ := σ) ubL2Inner := by
  unfold ubL2Inner ubInner
  exact noBrk_decCall (CopyS.noBrk_seq
    (CopyS.noBrk_ite
      (noBrk_decCall (noBrk_dec (noBrk_decCall
        (CopyS.noBrk_ite noBrk_callD noBrk_callD))))
      CopyS.noBrk_skip)
    (CopyS.noBrk_assign _ _))

private theorem noBrk_ubL2Body : Copy.NoBrk (σ := σ) ubL2Body := by
  unfold ubL2Body ubThen2
  exact noBrk_decCall (CopyS.noBrk_seq
    (CopyS.noBrk_ite (noBrk_dec (noBrk_dec (noBrk_dec noBrk_while))) CopyS.noBrk_skip)
    (CopyS.noBrk_assign _ _))

/-! ## Amortized slot body, slot loop, and `ubLoop2` -/

def bInnerN : Nat := 1 + HpAm.bIskH + HpAm.bIRT
def bInnerA : Nat := max (1 + Band5.isB) bInnerN

def bL2IN : Nat := 1 + 0 + bInnerN
def bL2IA : Nat := max (1 + 0) (1 + 0 + bInnerA)

def bILN : Nat := (BuilderHeapCountFast.cap32) * (bL2IN + 1)
def bILA : Nat := bILN + bL2IA

def bL2BN : Nat := 1 + 0 + bILN
def bL2BA : Nat := max (1 + 0) (1 + 0 + bILA)

def bL2 : Nat :=
  HpAm.hPotMaxBase +
    max ((BuilderHeapCountFast.cap20) * (bL2BN + 1)) ((BuilderHeapCountFast.cap20) * (bL2BN + 1) + bL2BA)

private theorem bInnerN_le_A : bInnerN ≤ bInnerA := Nat.le_max_right _ _
private theorem bL2IN_le_A : bL2IN ≤ bL2IA := by unfold bL2IN bL2IA; have := bInnerN_le_A; omega
private theorem bILN_le_A : bILN ≤ bILA := by unfold bILA; omega
private theorem bL2BN_le_A : bL2BN ≤ bL2BA := by unfold bL2BN bL2BA; have := bILN_le_A; omega

section c5
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

/-- Amortized storage-slot body (`ubInner`). -/
theorem c_inner_amort (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop}
    {a2 b2 c2 a3 b3 c3 IDX : BitVec 64}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2]))
    (he : E (nm "e") = some (wv [a3, b3, c3]))
    (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20 ∧ SrcKey Γ b3 32 tHTl32) :
    AmortH σ guestCtx (PE ubc Γ0 s0 p0 E F) ubInner bInnerN bInnerA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  rw [ubInner_eq]
  refine AmortH.mono (Bn := 1 + HpAm.bIskH + HpAm.bIRT)
    (Ba := max (1 + Band5.isB) (1 + HpAm.bIskH + HpAm.bIRT)) ?_
    (by unfold bInnerN; omega) (by unfold bInnerA bInnerN; omega)
  refine amh_decCall (HpAm.isk_amh (σ := σ)) ?_ (Bal.sumSpec_idx_start_storage hgs) ?_
  · intro s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee
    obtain rfl := evs_det hvs (evs_cons_mk (le_rf (i := 1) (ws := [a2, b2, c2]) ⟨hLL, hFF⟩ hs2 (by simp))
      (evs_cons_mk (le_rf (i := 1) (ws := [a3, b3, c3]) ⟨hLL, hFF⟩ he (by simp)) evs_nil))
    obtain ⟨pT, hpT, -⟩ := id hIV.1
    exact ⟨Γ, pT, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (Frames.ptrsOf_congr rfl).trans hpT, isPre_of (ub_facts Ent hIV) (hk Γ hFF).1⟩
  · intro s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee v st hSum _
    obtain rfl := evs_det hvs (evs_cons_mk (le_rf (i := 1) (ws := [a2, b2, c2]) ⟨hLL, hFF⟩ hs2 (by simp))
      (evs_cons_mk (le_rf (i := 1) (ws := [a3, b3, c3]) ⟨hLL, hFF⟩ he (by simp)) evs_nil))
    obtain ⟨pT, hpT, -⟩ := id hIV.1
    have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1)
    have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some pT := (Frames.ptrsOf_congr rfl).trans hpT
    have hfacts := ub_facts Ent hIV
    obtain ⟨Γ1, q1, p1, hc1, hpost1⟩ := hSum (by simp [Good]) (by simp [Abortive]) Γ hGe
      ⟨pT, hpe, argsOK_allAny (by simp [storWgsSig]) rfl⟩ (isPre_of hfacts (hk Γ hFF).1)
    have hgw1 := hpost1 v rfl
    have hBal1 : BalNN st Γ1 := by
      obtain ⟨wB, hbal, T0, hT0, hT0b, hT0t⟩ := hfacts.ba
      obtain ⟨T1, hT1, hT1b, hT1t, -⟩ := hc1.2.2.2.1 T0 hT0
      exact ⟨T1, hT1, hT1t.trans hT0t, by
        unfold gword at hbal ⊢
        rw [hgw1 _ (by decide), hT1b, hT0b]; exact hbal⟩
    refine (HpAm.ir_amh (a2 := a2) (b2 := b2) (c2 := c2) (a3 := a3) (b3 := b3) (c3 := c3)
      (IDX := IDX)).pre fun t _ ht => ?_
    rcases ht.symm with rfl
    refine ⟨(lk_set_ne _ _ (by decide)).trans (hLL _ _ hs2),
      (lk_set_ne _ _ (by decide)).trans (hLL _ _ he),
      (lk_set_ne _ _ (by decide)).trans (hLL _ _ hidx),
      Γ1, p1, Struct.G_congr (s := st) hH rfl rfl rfl rfl hc1.2.2.2.2.2.1,
      (Frames.ptrsOf_congr rfl).trans hc1.2.1, hBal1,
      srcKey_ext hc1.2.2.2.1 (hk Γ hFF).2.1, srcKey_ext hc1.2.2.2.1 (hk Γ hFF).2.2⟩

theorem c_l2_inner_body_amort (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (_hfe : E (nm "e") = none) {a2 b2 c2 IDX : BitVec 64}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    {CIN : BitVec 64}
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ ∃ S ∈ Γ, S.base = CIN ∧ S.ty = tHTh32)
    (JW : BitVec 64) :
    AmortH σ guestCtx (PE ubc Γ0 s0 p0 (EJ E CIN JW) F) ubL2Inner bL2IN bL2IA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubL2Inner
  refine AmortH.mono (Bn := 1 + 0 + (bInnerN + 0)) (Ba := max (1 + 0) (1 + 0 + max bInnerA (bInnerN + 0))) ?_
    (by unfold bL2IN; omega) (by unfold bL2IA; have := bInnerN_le_A; omega)
  refine citemE_amort hH (rn := nm "e") (tabv := nm "inner") (iv := nm "j") (th0 := tHTh32) (TW := CIN) (IW := JW)
    (by decide) (by decide) Ent.hord Ent.hL hF ?_ ?_ (fun Γ h => (hk Γ h).2) ?_
  · simp (config := {decide := true}) [EJ, Env.set]
  · simp (config := {decide := true}) [EJ, Env.set]
  intro v
  refine AmortH.mono (Bn := max bInnerN 0 + 0) (Ba := max (max bInnerA 0) (max bInnerN 0 + 0)) ?_
    (by omega) (by have := bInnerN_le_A; omega)
  refine amh_seq (R := fun _ => True) (amh_ite ?_ ?_) (fun _ _ _ _ _ => trivial)
    amh_assign_local
  · intro s' hs' ⟨⟨Γ, hIV, hLL, hFF⟩, hc⟩ hg
    obtain ⟨a3, b3, c3, hv, hItem⟩ := hFF.2
    subst hv
    have heE : ((EJ E CIN JW).set (nm "e") (wv [a3, b3, c3])) (nm "e") = some (wv [a3, b3, c3]) :=
      env_set_self _ _ _
    have ha : a3 ≠ 0 := rf0_ne (hLL _ _ heE) hc
    have hI := hItem ha
    have k3 := hI.2 32 tHTl32 (by decide) (by decide)
    have T := c_inner_amort Ent hgs (E := (EJ E CIN JW).set (nm "e") (wv [a3, b3, c3]))
      (F := fun Γ => (F Γ ∧ ItemG tHTh32 (wv [a3, b3, c3]) Γ) ∧ SrcKey Γ b3 32 tHTl32)
      (a2 := a2) (b2 := b2) (c2 := c2) (a3 := a3) (b3 := b3) (c3 := c3) (IDX := IDX)
      (by simp (config := {decide := true}) [EJ, Env.set, hs2]) heE
      (by simp (config := {decide := true}) [EJ, Env.set, hidx])
      (fun Γ' h => ⟨(hk Γ' h.1.1).1.1, (hk Γ' h.1.1).1.2, h.2⟩)
    exact T s' hs' ⟨Γ, hIV, hLL, ⟨hFF, k3⟩⟩ hg
  · exact amh_skip

/-- Amortized slot loop. -/
theorem c_inner_loop_amort (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (hfr : ∀ x ∈ ubNames3, E x = none) {a2 b2 c2 IDX CIN : BitVec 64}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ ∃ S ∈ Γ, S.base = CIN ∧ S.ty = tHTh32) :
    AmortH σ guestCtx (fun s => PE ubc Γ0 s0 p0 (EJ E CIN (BitVec.ofNat 64 0)) F s ∧
      BoundedInitializedLoop.LocalCap (nm "icap") (BuilderHeapCountFast.cap32) s)
      (.while (.cmp .less (lvv "j") (lvv "icap")) ubL2Inner) bILN bILA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hfe : E (nm "e") = none := hfr _ (by simp [ubNames3])
  refine (amh_while_local_cap (I := fun s => ∃ JW, PE ubc Γ0 s0 p0 (EJ E CIN JW) F s)
    (i := nm "j") (cap := nm "icap") (C := BuilderHeapCountFast.cap32) (body := ubL2Inner)
    (by decide)
    (fun s ⟨JW, h⟩ => ⟨JW, pe_clk hH h⟩)
    (fun s hs ⟨⟨JW, hpe⟩, hc⟩ hg => c_l2_inner_body_amort Ent hgs hF hfe hs2 hidx hk JW s hs hpe hg) ?_
    (noContB_sound _ (by decide_cbv)) noBrk_ubL2Inner
    (stepsB_sound (nm "j") true _ (by decide_cbv))
    (keepsB_sound (nm "icap") _ (by decide_cbv))).pre ?_
  · intro s hs ⟨⟨JW, hpe⟩, hc⟩ ht hr
    rcases hr with hr | hr
    · exact ⟨_, inv_of_hoareG (ub_l2_inner_body Ent hgs hF hfr hs2 hidx hk JW) s hs hpe ht hr⟩
    · exact absurd hr (noContB_sound _ (by decide_cbv) s)
  · intro s _ h
    refine ⟨⟨_, h.1⟩, ⟨0, ?_, by decide⟩, h.2⟩
    obtain ⟨Γ, hIV, hLL, hFF⟩ := h.1
    exact hLL (nm "j") _ (by simp [EJ, Env.set])

/-- Amortized slot loop for a found account. -/
theorem c_then2_amort (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (hfr : ∀ x ∈ ubNames3, E x = none) {a2 b2 c2 IDX : BitVec 64}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ Fits Γ (.ptr tHTh32) c2) :
    AmortH σ guestCtx (PE ubc Γ0 s0 p0 E F) ubThen2 bILN bILA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubThen2
  refine cdecE_amort hH (G := fun v => v = .val (.word c2)) ?_ ?_
  · intro Γ s' v hP hv
    have h1 : ev s' (.rfield 2 (lvv "s2")) = some (.val (.word c2)) :=
      ev_rfield_wv (ws := [a2, b2, c2]) (le_ev' hP.2 hs2) (i := 2) (by simp)
    rw [h1] at hv
    exact (Option.some.inj hv).symm
  intro v hv
  subst hv
  refine cdec_cap_amort hH (C := BuilderHeapCountFast.cap32)
    (by simp (config := {decide := true}) [Env.set]; exact hfr _ (by simp [ubNames3])) ?_ ?_
  · intro Γ s' v hP hv
    obtain ⟨S, hS, hSb, hSt⟩ := (hk Γ hP.2.2).2
    apply BuilderHeapCountFast.count_load_32 (Struct.trk_G hP.1.1) hS
      (by rw [hSt]; decide) (by rw [hSt]; decide) (by rw [hSt]; decide) ?_ hv
    rw [hSb]
    exact le_ev hP.2 (env_set_self _ _ _)
  · refine cdecE_keep_cap_amort hH
      (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) (by decide) ?_ ?_
    · intro Γ s' v hP hv
      rw [ev_cw] at hv
      exact (Option.some.inj hv).symm
    · intro v hv
      subst hv
      exact c_inner_loop_amort Ent hgs hF (E := E) hfr hs2 hidx (CIN := c2)
        (fun Γ h => ⟨(hk Γ h).1, (hk Γ h).2⟩)

end c5

section c6
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

theorem c_l2_body_amort (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} (hfr : ∀ x ∈ ubNames4, E x = none)
    {IDX : BitVec 64} (hidx : E (nm "idx") = some (.val (.word IDX))) (OW IW : BitVec 64) :
    AmortH σ guestCtx (PE ubc Γ0 s0 p0 (EL2 E OW IW) (FL2 OW)) ubL2Body bL2BN bL2BA := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubL2Body
  refine AmortH.mono (Bn := 1 + 0 + (bILN + 0)) (Ba := max (1 + 0) (1 + 0 + max bILA (bILN + 0))) ?_
    (by unfold bL2BN; omega) (by unfold bL2BA; have := bILN_le_A; omega)
  refine citemE_amort hH (rn := nm "s2") (tabv := nm "outer") (iv := nm "i") (th0 := tHTt20) (TW := OW) (IW := IW)
    (by decide) (by decide) Ent.hord Ent.hL (fl2_mono OW) ?_ ?_ (fun Γ h => h) ?_
  · simp (config := {decide := true}) [EL2, Env.set]
  · simp (config := {decide := true}) [EL2, Env.set]
  intro v
  refine AmortH.mono (Bn := max bILN 0 + 0) (Ba := max (max bILA 0) (max bILN 0 + 0)) ?_
    (by omega) (by have := bILN_le_A; omega)
  refine amh_seq (R := fun _ => True) (amh_ite ?_ ?_) (fun _ _ _ _ _ => trivial)
    amh_assign_local
  · intro s' hs' ⟨⟨Γ, hIV, hLL, hFF⟩, hc⟩ hg
    obtain ⟨a2, b2, c2, hv, hItem⟩ := hFF.2
    subst hv
    have hsE : ((EL2 E OW IW).set (nm "s2") (wv [a2, b2, c2])) (nm "s2") = some (wv [a2, b2, c2]) :=
      env_set_self _ _ _
    have ha : a2 ≠ 0 := rf0_ne (hLL _ _ hsE) hc
    have hI := hItem ha
    have k1 := hI.2 20 tHTb20 (by decide) (by decide)
    have k2 := hI.2 20 tHTd20 (by decide) (by decide)
    have hfit : Fits Γ (.ptr tHTh32) c2 := by
      have hv : valK tHTt20 = .ptr tHTh32 := by decide
      have := hI.1
      rw [hv] at this
      exact this
    have hF' : MonoF (fun Γ => (FL2 OW Γ ∧ ItemG tHTt20 (wv [a2, b2, c2]) Γ) ∧
        (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ Fits Γ (.ptr tHTh32) c2) :=
      fun Γ Γ1 hx ⟨h1, h2, h3⟩ => ⟨⟨fl2_mono OW Γ Γ1 hx h1.1, itemG_mono _ _ Γ Γ1 hx h1.2⟩,
        ⟨srcKey_ext hx h2.1, srcKey_ext hx h2.2⟩, fits_ext hx h3⟩
    have T := c_then2_amort Ent hgs hF' (E := (EL2 E OW IW).set (nm "s2") (wv [a2, b2, c2])) ?_ (a2 := a2)
      (b2 := b2) (c2 := c2) (IDX := IDX) hsE ?_ (fun Γ h => h.2)
    · exact T s' hs' ⟨Γ, hIV, hLL, ⟨hFF, ⟨k1, k2⟩, hfit⟩⟩ hg
    · intro x hx
      simp only [ubNames3, List.mem_cons, List.not_mem_nil, or_false] at hx
      rcases hx with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
        simp (config := {decide := true}) [EL2, Env.set] <;> exact hfr _ (by simp [ubNames4, ubNames3])
    · simp (config := {decide := true}) [EL2, Env.set, hidx]
  · exact amh_skip

theorem c_loop2 (_hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR))
    (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} (hfr : ∀ x ∈ ubNames4, E x = none)
    {IDX : BitVec 64} (hidx : E (nm "idx") = some (.val (.word IDX))) (OW : BitVec 64) :
    Inv.CostP σ guestCtx (fun s => PE ubc Γ0 s0 p0 (EL2 E OW (BitVec.ofNat 64 0)) (FL2 OW) s ∧
      BoundedInitializedLoop.LocalCap (nm "cap") (BuilderHeapCountFast.cap20) s) ubLoop2 bL2 := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubLoop2 bL2
  refine amh_to_costP_base ?_ fun s h => ?_
  · refine (amh_while_local_cap (I := fun s => ∃ IW, PE ubc Γ0 s0 p0 (EL2 E OW IW) (FL2 OW) s)
      (i := nm "i") (cap := nm "cap") (C := BuilderHeapCountFast.cap20) (body := ubL2Body)
      (by decide)
      (fun s ⟨IW, h⟩ => ⟨IW, pe_clk hH h⟩)
      (fun s hs ⟨⟨IW, hpe⟩, hc⟩ hg => c_l2_body_amort Ent hgs hfr hidx OW IW s hs hpe hg) ?_
      (noContB_sound _ (by decide_cbv)) noBrk_ubL2Body
      (stepsB_sound (nm "i") true _ (by decide_cbv))
      (keepsB_sound (nm "cap") _ (by decide_cbv))).pre ?_
    · intro s hs ⟨⟨IW, hpe⟩, hc⟩ ht hr
      rcases hr with hr | hr
      · exact ⟨_, inv_of_hoareG (ub_l2_body Ent hgs hfr hidx OW IW) s hs hpe ht hr⟩
      · exact absurd hr (noContB_sound _ (by decide_cbv) s)
    · intro s _ h
      refine ⟨⟨_, h.1⟩, ⟨0, ?_, by decide⟩, h.2⟩
      obtain ⟨Γ, hIV, hLL, hFF⟩ := h.1
      exact hLL (nm "i") _ (by simp [EL2, Env.set])
  · obtain ⟨Γ, hIV, _, _⟩ := h.1
    obtain ⟨p, hp, hord, _, _⟩ := Struct.trk_G hIV.1
    rw [hpOf_of hp]; exact hord.1

end c6

end InitECandidate.Solver.Band6

#print axioms InitECandidate.Solver.Band6.c_loop2
