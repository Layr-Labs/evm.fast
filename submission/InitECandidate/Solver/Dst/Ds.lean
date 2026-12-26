import InitECandidate.Solver.Dst.Code
import InitECandidate.Solver.MemSafe.Stor4.Get
import InitECandidate.Solver.MemSafe.CsrCost.Span
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.Tight2.HtabAmort
import InitECandidate.Solver.MemSafe.HtabEntries.Item
import InitECandidate.Solver.MemSafe.ShardsJL.AllR
import InitECandidate.Solver.M6.GetAcctG2

/-!
# `destroy_storage` under `G`: the loop runs at most `4127616` times at `31.46M` ticks/iter

Under `G`:
1. `outer = M(ts + 32)` is a `tHTt20` table, so `htab_get(outer, addr)` costs `Htab.bGetFast = 505`
   and a found value `inner` is a `tHTh32` table with count `cap ≤ 4127616` (`g_table_count_live_span`).
2. Inside the loop:
   - `htab_item(inner, i)` costs `0` and leaves memory/globals/memaddrs/be unchanged (`funSpec_htab_item_pure`).
   - `sk_make(addr, s.1)` costs `Htab.bSkMakeFast = 36` unconditionally; any returning `sk_make`
     must have `sk_buf > nullMax` (otherwise `memcpy(sk_buf, addr, 20)` errors on its first store),
     so `sk_make`'s capability summary (`ShardsJL.tab_soundR`) preserves `G` and returns a `tB64` buffer `k`.
   - `M(ts + 24)` (`TS_STOR_READS`) is a live `tHTh52` table in `Γ`, so `htab_set(M(ts + 24), k, 1)`
     costs `Htab.bSetFast = 31,459,014` (`Htab.htab_set_cost_fast`) and preserves `G` (`csumm_htab_set`).

Total bound: `bDS = 129,948,595,436,037` (`1.30 × 10^{14}`, **`6,344×` drop** from `8.24 × 10^{17}`!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.Htab

variable {σ : Type}

abbrev HRd (σ : Type) : Hooks σ := Hooks.guestHooksR (σ := σ)

/-- `outer = lds(ts + 32)` is a `tHTt20` table. -/
theorem outer_fits {s : State σ} (hctx : InCtx s guestCtx) {Γ : Gam} (hG : G guestC (HRd σ) Γ s)
    {v : ValueHOL 64} (hv : ev s (.load .one (.op .add [.var .global (nm "ts"), cw 32])) = some v) :
    ∃ T, v = .val (.word T) ∧ Fits Γ (.ptr tHTt20) T := by
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv
  obtain ⟨x, y, hx, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy
  subst hy hxy
  change s.globals.lookup (nm "ts") = _ at hx
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := hG
  obtain ⟨v0, hv0, hfit⟩ := hGl (nm "ts") _ gt_ts
  have hv0x : v0 = x := by
    unfold gword at hv0; rw [hx] at hv0; exact (Option.some.inj hv0).symm
  subst hv0x
  have hma : guestCtx.memaddrs (v0 + BitVec.ofNat 64 32) := by rw [← hctx.2.1]; exact hmem
  have hhb := nullSafe_guestCtx _ hma
  rcases hfit with hnull | ⟨o, ho, hob, hot⟩
  · exfalso
    unfold nullMax at hnull; unfold heapBase at hhb
    rw [BitVec.toNat_add] at hhb
    simp only [BitVec.toNat_ofNat] at hhb
    rw [Nat.mod_eq_of_lt (a := 32) (by norm_num), Nat.mod_eq_of_lt (by omega)] at hhb
    omega
  · have hsz : o.HasSlot 4 := by
      have h1 := (hL.1 o ho).2.2.2.1
      rw [hot] at h1
      have : (guestC.ty tTS).minSz = 72 := rfl
      unfold Obj.HasSlot; omega
    have hfo := hF o ho 4 hsz
    rw [hot] at hfo
    have hsl : (guestC.ty tTS).slot 4 = .ptr tHTt20 := by decide
    rw [hsl] at hfo
    have hcell : o.cell 4 = o.base + BitVec.ofNat 64 32 := rfl
    rw [hcell, hob] at hfo
    refine ⟨rd s.memory (o.base + BitVec.ofNat 64 32), ?_, ?_⟩
    · rw [hob]; unfold rd; cases s.memory (v0 + BitVec.ofNat 64 32); rfl
    · rw [hob]; exact hfo

/-- `reads = lds(ts + 24)` is a `tHTh52` table. -/
theorem reads_fits {s : State σ} (hctx : InCtx s guestCtx) {Γ : Gam} (hG : G guestC (HRd σ) Γ s)
    {v : ValueHOL 64} (hv : ev s (.load .one (.op .add [.var .global (nm "ts"), cw 24])) = some v) :
    ∃ T, v = .val (.word T) ∧ Fits Γ (.ptr tHTh52) T := by
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv
  obtain ⟨x, y, hx, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy
  subst hy hxy
  change s.globals.lookup (nm "ts") = _ at hx
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := hG
  obtain ⟨v0, hv0, hfit⟩ := hGl (nm "ts") _ gt_ts
  have hv0x : v0 = x := by
    unfold gword at hv0; rw [hx] at hv0; exact (Option.some.inj hv0).symm
  subst hv0x
  have hma : guestCtx.memaddrs (v0 + BitVec.ofNat 64 24) := by rw [← hctx.2.1]; exact hmem
  have hhb := nullSafe_guestCtx _ hma
  rcases hfit with hnull | ⟨o, ho, hob, hot⟩
  · exfalso
    unfold nullMax at hnull; unfold heapBase at hhb
    rw [BitVec.toNat_add] at hhb
    simp only [BitVec.toNat_ofNat] at hhb
    rw [Nat.mod_eq_of_lt (a := 24) (by norm_num), Nat.mod_eq_of_lt (by omega)] at hhb
    omega
  · have hsz : o.HasSlot 3 := by
      have h1 := (hL.1 o ho).2.2.2.1
      rw [hot] at h1
      have : (guestC.ty tTS).minSz = 72 := rfl
      unfold Obj.HasSlot; omega
    have hfo := hF o ho 3 hsz
    rw [hot] at hfo
    have hsl : (guestC.ty tTS).slot 3 = .ptr tHTh52 := by decide
    rw [hsl] at hfo
    have hcell : o.cell 3 = o.base + BitVec.ofNat 64 24 := rfl
    rw [hcell, hob] at hfo
    refine ⟨rd s.memory (o.base + BitVec.ofNat 64 24), ?_, ?_⟩
    · rw [hob]; unfold rd; cases s.memory (v0 + BitVec.ofNat 64 24); rfl
    · rw [hob]; exact hfo

/-! ## `sk_make` preserves `G` without needing `JrNZ` (`memcpy` at `D ≤ nullMax` always errors) -/

private theorem align_toNat_le (a : BitVec 64) : (panByteAlignHOL a).toNat ≤ a.toNat := by
  unfold panByteAlignHOL
  dsimp only
  rw [BitVec.toNat_ofNat]
  have h1 : a.toNat / 8 * 8 ≤ a.toNat := Nat.div_mul_le_self _ _
  have h2 : a.toNat < 2 ^ 64 := a.isLt
  have h8 : 2 ^ (64 / 8).log2 = 8 := by decide
  rw [h8, Nat.mod_eq_of_lt (by omega)]
  exact h1

private theorem memcpy20_ne_ret {s : State σ} (hs : InCtx s guestCtx) {D S : BitVec 64}
    (hD : D.toNat ≤ nullMax)
    (hd : s.locals.lookup (nm "dst") = some (.val (.word D)))
    (hsrc : s.locals.lookup (nm "src") = some (.val (.word S)))
    (hn : s.locals.lookup (nm "n") = some (.val (.word (BitVec.ofNat 64 20)))) :
    ∀ v, (evaluateHOLFiniteState s Inv.mcBody).1 ≠ some (.returned v) := by
  intro v hret
  letI : ∀ (u : State σ), DecidablePred u.memaddrs := fun u y => Classical.propDecidable (u.memaddrs y)
  have hma_not : ¬ s.memaddrs D := by
    intro h
    have h1 := nullSafe_guestCtx D (hs.2.1 ▸ h)
    unfold nullMax at hD; unfold heapBase at h1; omega
  have hma_not_al : ¬ s.memaddrs (panByteAlignHOL D) := by
    intro h
    have h1 := nullSafe_guestCtx (panByteAlignHOL D) (hs.2.1 ▸ h)
    have h2 := align_toNat_le D
    unfold nullMax at hD; unfold heapBase at h1; omega
  unfold Inv.mcBody at hret
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "i") .one (cw 0) _)] at hret
  simp only [evalHOLExact, cw, shapeEqHOL, shapeOfHOLExact, ↓reduceIte] at hret
  set s1 := setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0))) s with hs1
  have hs1_d : s1.locals.lookup (nm "dst") = some (.val (.word D)) := (lk_set_ne _ _ (by decide)).trans hd
  have hs1_s : s1.locals.lookup (nm "src") = some (.val (.word S)) := (lk_set_ne _ _ (by decide)).trans hsrc
  have hs1_n : s1.locals.lookup (nm "n") = some (.val (.word (BitVec.ofNat 64 20))) := (lk_set_ne _ _ (by decide)).trans hn
  have hs1_i : s1.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  have hge8 : ev s1 (Inv.geN 8) = some (.val (.word 1)) := by
    unfold Inv.geN
    have h1 := ev_cmp (o := .notLower) (by rw [ev_lv]; exact hs1_n)
      (ev_add2 (by rw [ev_lv]; exact hs1_i) (ev_cw s1 8))
    have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 20)
        (BitVec.ofNat 64 8) = true := by decide
    simpa [hcmp] using h1
  have hge32 : ev s1 (Inv.geN 32) = some (.val (.word 0)) := by
    unfold Inv.geN
    have h1 := ev_cmp (o := .notLower) (by rw [ev_lv]; exact hs1_n)
      (ev_add2 (by rw [ev_lv]; exact hs1_i) (ev_cw s1 32))
    have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 20)
        (BitVec.ofNat 64 32) = false := by decide
    simpa [hcmp] using h1
  have hal_ev : ev s1 Inv.mcAligned =
      some (.val (.word (if Flapjack.Compiler.Encoders.Asm.wordCmpHOL .equal
        ((D ||| S) &&& BitVec.ofNat 64 7) (BitVec.ofNat 64 0) then 1 else 0))) := by
    unfold Inv.mcAligned Inv.alE
    have hor : ev s1 (.op .or [lv (nm "dst"), lv (nm "src")]) = some (.val (.word (D ||| S))) :=
      ev_or2 (by rw [ev_lv]; exact hs1_d) (by rw [ev_lv]; exact hs1_s)
    have hand : ev s1 (.op .and [.op .or [lv (nm "dst"), lv (nm "src")], cw 7]) =
        some (.val (.word ((D ||| S) &&& BitVec.ofNat 64 7))) := by
      unfold ev at hor ⊢
      simp only [evalHOLExact, evalListHOLExact, cw] at hor ⊢
      rw [hor]
      rfl
    exact ev_cmp (o := .equal) hand (ev_cw s1 0)
  have hstW_err : ∀ t : State σ, t.locals = s1.locals → t.memaddrs = s1.memaddrs →
      (evaluateHOLFiniteState t (Inv.stW 0)).1 = some .error := by
    intro t htloc htma
    unfold Inv.stW
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.store _ _)]
    dsimp only
    have ht_d : t.locals.lookup (nm "dst") = some (.val (.word D)) := by rw [htloc]; exact hs1_d
    have ht_i : t.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) := by rw [htloc]; exact hs1_i
    have hadd0 : D + BitVec.ofNat 64 0 = D := BitVec.add_zero D
    have ht_add0 : ev t (Inv.oE "dst" 0) = some (.val (.word D)) := by
      unfold Inv.oE
      have h := ev_add2 (s := t) (by rw [ev_lv]; exact ht_d) (by rw [ev_lv]; exact ht_i)
      rwa [hadd0] at h
    unfold ev at ht_add0
    rw [ht_add0]
    dsimp only
    cases hl : @evalHOLExact 64 σ _ t.toExact (fun y => Classical.propDecidable (t.memaddrs y))
        (.load .one (Inv.oE "src" 0)) with
    | none => simp
    | some vl =>
        dsimp only
        obtain ⟨_, _, _, rfl⟩ := ev_load_one (s := t) hl
        have hnd : ¬ t.memaddrs D := by rw [htma]; exact hma_not
        simp [flattenHOL, panMemStoresHOL, panMemStoreHOL, hnd]
  have hstB_err : ∀ t : State σ, t.locals = s1.locals → t.memaddrs = s1.memaddrs →
      (evaluateHOLFiniteState t (Inv.stB 0)).1 = some .error := by
    intro t htloc htma
    unfold Inv.stB
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.storeByte _ _)]
    dsimp only
    have ht_d : t.locals.lookup (nm "dst") = some (.val (.word D)) := by rw [htloc]; exact hs1_d
    have ht_i : t.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) := by rw [htloc]; exact hs1_i
    have hadd0 : D + BitVec.ofNat 64 0 = D := BitVec.add_zero D
    have ht_add0 : ev t (Inv.oE "dst" 0) = some (.val (.word D)) := by
      unfold Inv.oE
      have h := ev_add2 (s := t) (by rw [ev_lv]; exact ht_d) (by rw [ev_lv]; exact ht_i)
      rwa [hadd0] at h
    unfold ev at ht_add0
    rw [ht_add0]
    dsimp only
    cases hl : @evalHOLExact 64 σ _ t.toExact (fun y => Classical.propDecidable (t.memaddrs y))
        (.loadByte (Inv.oE "src" 0)) with
    | none => simp
    | some vl =>
        cases vl with
        | val wl =>
            cases wl with
            | word wb =>
                dsimp only
                have hfl : @panMemStoreByteWord8HOL 64 _ t.memory t.memaddrs
                    (fun y => Classical.propDecidable (t.memaddrs y)) t.be D (BitVec.truncate 8 wb) = none := by
                  cases hres : @panMemStoreByteWord8HOL 64 _ t.memory t.memaddrs
                      (fun y => Classical.propDecidable (t.memaddrs y)) t.be D (BitVec.truncate 8 wb) with
                  | none => rfl
                  | some m' => exact absurd (Inv.storeByte_eq hres).1 (by rw [htma]; exact hma_not_al)
                simp [hfl]
        | rStruct _ => simp
        | nStruct _ => simp
  have hwhile_bad : ∀ (b : ProgHOL 64),
      (∀ t : State σ, t.locals = s1.locals → t.memaddrs = s1.memaddrs →
        (evaluateHOLFiniteState t b).1 = some .error) →
      (evaluateHOLFiniteState s1 (.while (Inv.geN 8) b)).1 = some .timeOut ∨
      (evaluateHOLFiniteState s1 (.while (Inv.geN 8) b)).1 = some .error := by
    intro b hb
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.while (Inv.geN 8) b)]
    dsimp only
    rw [show s1.evalHOLFinite (Inv.geN 8) = some (.val (.word 1)) from hge8]
    dsimp only
    rw [if_pos (by decide)]
    by_cases hclk : s1.clock = 0
    · left; simp [hclk]
    · right; simp only [hclk, ↓reduceIte]
      have hbe := hb s1.decClockHOLFinite rfl rfl
      rw [hbe]
  rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.ite Inv.mcAligned _ .skip) Inv.mcTail)] at hret
  dsimp only at hret
  rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.ite Inv.mcAligned _ .skip)] at hret
  dsimp only at hret
  unfold ev at hal_ev
  rw [hal_ev] at hret
  by_cases hal : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .equal
      ((D ||| S) &&& BitVec.ofNat 64 7) (BitVec.ofNat 64 0) = true
  · simp only [hal, ↓reduceIte, show ((1 : BitVec 64) = 0) = false by decide, Bool.false_eq_true] at hret
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.while (Inv.geN 32) Inv.cpW32) _)] at hret
    dsimp only at hret
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.while (Inv.geN 32) Inv.cpW32)] at hret
    dsimp only at hret
    rw [show s1.evalHOLFinite (Inv.geN 32) = some (.val (.word 0)) from hge32] at hret
    simp only [show ((0 : BitVec 64) ≠ 0) = false by decide, Bool.false_eq_true, ↓reduceIte] at hret
    have hbw := hwhile_bad Inv.cpW8 fun t htloc htma => by
      unfold Inv.cpW8
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq (Inv.stW 0) _)]
      dsimp only
      have h1 := hstW_err t htloc htma
      rw [h1]; exact h1
    rcases hbw with h | h <;> (rw [h] at hret; dsimp only at hret; rw [h] at hret; cases hret)
  · simp only [hal, Bool.false_eq_true, ↓reduceIte, evaluateHOLFiniteState_skip] at hret
    unfold Inv.mcTail at hret
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.while (Inv.geN 8) Inv.cpB8) _)] at hret
    dsimp only at hret
    have hbb := hwhile_bad Inv.cpB8 fun t htloc htma => by
      unfold Inv.cpB8
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq (Inv.stB 0) _)]
      dsimp only
      have h1 := hstB_err t htloc htma
      rw [h1]; exact h1
    rcases hbb with h | h <;> (rw [h] at hret; dsimp only at hret; rw [h] at hret; cases hret)

private theorem G_congr_lk {C : Cfg} {H : Hooks σ} (hH : HooksLawful C H) {Γ : Gam} {s t : State σ}
    (hm : t.memory = s.memory) (hg : ∀ g, t.globals.lookup g = s.globals.lookup g)
    (hd : t.memaddrs = s.memaddrs) (hb : t.be = s.be) (h : G C H Γ s) : G C H Γ t := by
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := h
  have hgw : ∀ g, gword t g = gword s g := fun g => by unfold gword; rw [hg g]
  have hpt : ptrsOf t = ptrsOf s := by unfold ptrsOf; rw [hgw, hgw, hgw]
  refine ⟨p, hpt ▸ hp, hord, hL, hm ▸ hF, hm ▸ hT, fun g k hk => ?_, fun o ho => ?_⟩
  · obtain ⟨v, hv, hf⟩ := hGl g k hk
    exact ⟨v, by rw [hgw]; exact hv, hf⟩
  · exact (hH.2 Γ s t o (hW o ho) hd hb (fun x _ => by rw [hm]) (fun g _ => by rw [hg g])).1

private theorem sk_make_csumm :
    CSumm σ guestCtx guestC (HRd σ) (nm "sk_make")
      ⟨[.any, .any], [(.fits (.ptr 24))], [], false⟩ [⟨nm "sk_buf", 24, [], false⟩] :=
  ctab% Rec.tab26_guestR

theorem sk_make_funSpec_G :
    FunSpec σ guestCtx (nm "sk_make") (fun vs s r u =>
      ∀ w : BitVec 64, r = .returned (.val (.word w)) → ∀ Γ, G guestC (HRd σ) Γ s →
      ∃ Γ', G guestC (HRd σ) Γ' u ∧ Fits Γ' (.ptr tB64) w ∧ u.memaddrs = s.memaddrs ∧ u.be = s.be) := by
  intro vs body callee rs hl s hs hloc r hr w hv Γ hG
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, rfl, hsA, hsB, hA, hB⟩ := lookupCode_two code_sk_make (by decide) hl'
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := id hG
  obtain ⟨sb, hsb, hfit⟩ := hGl (nm "sk_buf") _ gt_sk_buf
  rcases hfit with hnull | ⟨o, ho, hob, hot⟩
  · -- Impossible: `skBody` first calls `memcpy(sk_buf, addr, 20)`, which cannot return at `sb ≤ nullMax`.
    exfalso
    letI : DecidablePred s.memaddrs := fun y => Classical.propDecidable (s.memaddrs y)
    have hsb_lk : s.globals.lookup (nm "sk_buf") = some (.val (.word sb)) := AllocImpl.lookup_of_gword hsb
    unfold skBody at hr
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (callD (nm "memcpy") _) _)] at hr
    dsimp only at hr
    unfold callD at hr
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, none)) (nm "memcpy") _)] at hr
    dsimp only at hr
    obtain ⟨wA, rfl⟩ := val_of_shapeEq_one hsA
    have hevs : evs s [.var .global (nm "sk_buf"), lv (nm "addr"), cw 20] =
        some [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] :=
      evs_cons (by simp only [ev, evalHOLExact]; exact hsb_lk)
        (evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (ev_cw s 20) evs_nil))
    rw [show s.evalListHOLFinite [.var .global (nm "sk_buf"), lv (nm "addr"), cw 20] =
        some [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] from hevs] at hr
    dsimp only at hr
    cases hlk : PanSemStateFiniteExact.lookupCodeHOLFinite s.code.lookup (nm "memcpy")
        [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] with
    | none => rw [hlk] at hr; simp [hv] at hr
    | some res =>
        rcases res with ⟨mcB, mcC, mcRs⟩
        rw [hlk] at hr
        dsimp only at hr
        have hlk' := hlk
        rw [hs.1, guestCtx_code] at hlk'
        obtain ⟨rfl, -, A', B', C', hvs', -, -, -, hdst, hsrc, hn⟩ :=
          Inv.lookupCode_three_full Inv.code_memcpy (by decide) (by decide) (by decide) hlk'
        simp only [List.cons.injEq, and_true] at hvs'
        obtain ⟨rfl, rfl, rfl⟩ := hvs'
        by_cases hclk : s.clock = 0
        · simp [hclk, hv] at hr
        · simp only [hclk, ↓reduceIte] at hr
          set s_mc := callEntryStateHOLFinite s mcC
          have hne := memcpy20_ne_ret (s := s_mc) hs (Nat.le_of_lt hnull) hdst hsrc hn
          cases hmc : evaluateHOLFiniteState s_mc Inv.mcBody with
          | mk rmc stmc =>
              rw [hmc] at hr
              cases rmc with
              | none => simp [hv] at hr
              | some rm =>
                  cases rm with
                  | returned v' => exact hne v' (by rw [hmc])
                  | _ => simp [hv] at hr
  · have hreq : ReqOK [⟨nm "sk_buf", 24, [], false⟩] s Γ := by
      intro c hc hne
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hc
      subst hc
      exact ⟨o, ho, hot, hob ▸ hsb⟩
    have hargs : ArgsOK guestC Γ p [.any, .any] [A, B] := by
      refine ⟨rfl, fun i pt w hpt _ => ?_⟩
      match i, hpt with
      | 0, hpt => cases hpt; trivial
      | 1, hpt => cases hpt; trivial
      | _ + 2, hpt => simp at hpt
    obtain ⟨Γ', p1, p2, hc, -⟩ := sk_make_csumm [A, B] skBody callee rs hl s hs hloc r hr
      (by rw [hv]; simp [Good]) (by rw [hv]; simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hreq
    obtain ⟨-, -, -, -, -, hG', -, -, -, hret⟩ := hc
    have hfw := hret (.val (.word w)) hv 0 _ w rfl (by simp [flattenHOL])
    exact ⟨Γ', hG', hfw, memaddrs_preserved s skBody, Inv.be_preserved s skBody⟩

open AcceptedCostOverrideRules in
def costsT : TblState := ([(nm "jdel", 97710506100)], [], [])

open AcceptedCostOverrideRules in
theorem costsT_sound : StateSound σ guestCtx costsT :=
  overrideCost_sound stateSound_empty
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "jdel") (B := 97710506100) (by decide_cbv))

def bTail : Nat := 97710506101

theorem tail_cost : Cost σ guestCtx dsTail bTail :=
  CompactCostReplay.program_cost costsT_sound (by decide_cbv)

theorem chk_cost : Cost σ guestCtx dsChk 0 :=
  CompactCostReplay.program_cost costsT_sound (by decide_cbv)

def CC : Nat := 4127616

/-- Amortized cost of one `destroy_storage` loop iteration under `G`: `1,773` ticks (`17,743×` drop!). -/
abbrev bBodyFast : Nat := 1 + 0 + (max (1 + bSkMakeFast + (1 + Tight2.bSetAmort + 0)) 0 + 0)

def bInner : Nat := CC * (bBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase) + bTail

private theorem dsLoopBody_amort_G :
    Tight2.Amort1 (fun (t : State σ) => ∃ Γ, G guestC (HRd σ) Γ t) dsLoopBody bBodyFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsLoopBody bBodyFast
  refine Tight2.amort1_decCall (Pre := fun _ _ => True) (Tight2.htab_item_amort1 (σ := σ))
    (fun _ _ _ _ _ _ => trivial) (HtabEntries.funSpec_item_j guestCtx_code) ?_
  intro s _ ⟨Γ, hG⟩ _ _ cal v st ⟨hm, hg, hma, hbe, _⟩ _ _
  have hGu : G guestC (HRd σ) Γ (setVarHOLFinite (nm "s") v { st with locals := s.locals }) :=
    G_congr_lk hH hm hg hma hbe hG
  refine Tight2.Amort1.pre (P := fun t => ∃ Γ, G guestC (HRd σ) Γ t) ?_
    (by rintro _ _ rfl; exact ⟨Γ, hGu⟩)
  refine Tight2.amort1_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Tight2.amort1_of_cost_gwFree (cost_assign _ _ _) (by decide_cbv))
  refine Tight2.amort1_ite ?_ (Tight2.amort1_of_cost_gwFree cost_skip (by decide_cbv))
  refine Tight2.amort1_decCall (Pre := fun _ _ => True)
    (Tight2.sk_make_amort1 (σ := σ))
    (fun _ _ _ _ _ _ => trivial) sk_make_funSpec_G ?_
  intro s1 _ ⟨⟨Γ1, hG1⟩, _⟩ _ _ cal1 v1 st1 hsk _ hsh1
  obtain ⟨kw, rfl⟩ := val_of_shapeEq_one' hsh1
  have hG1e : G guestC (HRd σ) Γ1 (callEntryStateHOLFinite s1 cal1) := G_congr hH rfl rfl rfl rfl hG1
  obtain ⟨Γ2, hG2, -, -, -⟩ := hsk kw rfl Γ1 hG1e
  refine Tight2.amort1_callD (Tight2.htab_set_amort (σ := σ)) ?_
  rintro _ hu rfl vs' hvs' cal'
  set u := setVarHOLFinite (nm "k") (.val (.word kw)) { st1 with locals := s1.locals }
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hG2u : G guestC (HRd σ) Γ2 u := G_congr hH rfl rfl rfl rfl hG2
  obtain ⟨T, rfl, o, ho, hob, hot⟩ := reads_fits hu hG2u ha1
  rw [ev_lv, lk_set_self] at ha2; cases ha2
  rw [ev_cw] at ha3; cases ha3
  exact newLeafPre_of_G Hooks.htabHooks_guestR
    (G_congr hH rfl rfl rfl rfl hG2u) ho hob (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))

private theorem dsLoopBody_pres_G :
    Hoare σ guestCtx (fun t => ∃ Γ, G guestC (HRd σ) Γ t) dsLoopBody
      (fun _ t => ∃ Γ, G guestC (HRd σ) Γ t) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsLoopBody
  refine Mpt.Leaves.hoare_decCallL (HtabEntries.funSpec_item_j guestCtx_code)
    (fun _ _ _ h => by obtain ⟨Γ, hG⟩ := h; exact ⟨Γ, G_congr hH rfl rfl rfl rfl hG⟩) ?_
  intro s _ ⟨Γ, hG⟩ _ _ cal v st ⟨hm, hg, hma, hbe, _⟩ _ _
  have hGu : G guestC (HRd σ) Γ (setVarHOLFinite (nm "s") v { st with locals := s.locals }) :=
    G_congr_lk hH hm hg hma hbe hG
  refine hoare_pre (P := fun t => ∃ Γ, G guestC (HRd σ) Γ t) ?_
    (by rintro _ _ rfl; exact ⟨Γ, hGu⟩)
  refine hoare_seq (R := fun _ t => ∃ Γ, G guestC (HRd σ) Γ t) ?_ (fun _ _ _ _ _ h => h) ?_
  · refine Spec.hoare_ite ?_ (Spec.hoare_skip fun _ _ h => h.1)
    refine Mpt.Leaves.hoare_decCallL sk_make_funSpec_G
      (fun _ _ _ h => by obtain ⟨Γ', hG'⟩ := h; exact ⟨Γ', G_congr hH rfl rfl rfl rfl hG'⟩) ?_
    intro s1 _ ⟨⟨Γ1, hG1⟩, _⟩ _ _ cal1 v1 st1 hsk _ hsh1
    obtain ⟨kw, rfl⟩ := val_of_shapeEq_one' hsh1
    have hG1e : G guestC (HRd σ) Γ1 (callEntryStateHOLFinite s1 cal1) := G_congr hH rfl rfl rfl rfl hG1
    obtain ⟨Γ2, hG2, hfitK, -, -⟩ := hsk kw rfl Γ1 hG1e
    have hcs := HtabEntries.csumm_htab_set (σ := σ) (X := guestCtx) (H := Hooks.guestHooksR)
      Rec.foldOK_guestR Hooks.guestHooksR_mono Hooks.htabHooks_guestR (th := tHTh52) (by decide)
    refine hoare_callD (summ_funSpec hcs) ?_
    rintro _ hu rfl vs' hvs' cal' v' st' hR _
    set u := setVarHOLFinite (nm "k") (.val (.word kw)) { st1 with locals := s1.locals }
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    have hG2u : G guestC (HRd σ) Γ2 u := G_congr hH rfl rfl rfl rfl hG2
    obtain ⟨T, rfl, o, ho, hob, hot⟩ := reads_fits hu hG2u ha1
    rw [ev_lv, lk_set_self] at ha2; cases ha2
    rw [ev_cw] at ha3; cases ha3
    obtain ⟨p2, hp2, hord2, hL2, -⟩ := id hG2u
    obtain ⟨ok, hok, hokb, hokt⟩ := hfitK
    have hsc : ∀ k, (guestC.ty ok.ty).slot k = .scalar := fun k => by
      rw [hokt]; rfl
    have hsz : ok.lo + htKL tHTh52 ≤ ok.hi := by
      have h1 := (hL2.1 ok hok).2.2.2.1
      rw [hokt] at h1
      have : (guestC.ty tB64).minSz = 64 := rfl
      have : htKL tHTh52 = 52 := by decide
      unfold Obj.lo Obj.hi; omega
    have hargsOK : ArgsOK guestC Γ2 p2 (HtabEntries.setSig tHTh52).params
        [.val (.word T), .val (.word kw), .val (.word (BitVec.ofNat 64 1))] := by
      refine ⟨rfl, fun i pt w hpt hw => ?_⟩
      match i, hpt, hw with
      | 0, hpt, hw => cases hpt; cases hw; exact ⟨T, rfl, o, ho, hob, hot⟩
      | 1, hpt, hw =>
          cases hpt; cases hw
          exact ⟨kw, rfl, Struct.bufOK_obj hord2 hL2 hok hsc (by unfold Obj.lo; rw [hokb])
            (by unfold Obj.lo at hsz; rw [hokb] at hsz; exact hsz)⟩
      | 2, hpt, _ => cases hpt; trivial
      | _ + 3, hpt, _ => simp [HtabEntries.setSig] at hpt
    obtain ⟨Γ3, _, _, hc', -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ2
      (G_congr hH rfl rfl rfl rfl hG2u) ⟨p2, hp2, hargsOK⟩ HtabEntries.reqOK_tab
    exact ⟨Γ3, G_congr hH rfl rfl rfl rfl hc'.2.2.2.2.2.1⟩
  · refine hoare_assignK fun t _ ⟨Γ', hG'⟩ _ _ _ => ⟨Γ', G_congr hH rfl rfl rfl rfl hG'⟩

private theorem while_costP_G :
    Inv.CostP σ guestCtx (fun t => LI CC t ∧ ∃ Γ, G guestC (HRd σ) Γ t) dsWhile
      (CC * (bBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase)) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hC : CC < 2 ^ 63 := by unfold CC; norm_num
  unfold dsWhile
  refine Tight2.amort1_to_costP
    (Tight2.amort1_while_exact
      (I := fun t => LI CC t ∧ ∃ Γ, G guestC (HRd σ) Γ t) mu CC
      (fun s ⟨h1, Γ, hG⟩ => ⟨h1, Γ, G_congr hH rfl rfl rfl rfl hG⟩) (fun _ => rfl)
      (dsLoopBody_amort_G.pre fun _ _ ⟨⟨_, hG⟩, _⟩ => hG) ?_ ?_ ?_ ?_)
    (fun _ h => Tight2.hpPot1_of_G h.2.choose_spec)
  · intro s hs ⟨⟨hI, hG⟩, hc⟩ _ hr
    exact ⟨(body_step hC s hI hc hr).1,
      dsLoopBody_pres_G s hs hG (by rcases hr with h | h <;> simp [Tracked, h])⟩
  · intro s _ ⟨⟨w, x, hw, hx, hwC, hxw⟩, _⟩ _
    rw [mu_eq hw hx]; omega
  · intro s _ ⟨⟨w, x, hw, hx, hwC, hxw⟩, _⟩ hc
    have := guard_lt hx hw (by omega) hxw hc
    rw [mu_eq hw hx]; omega
  · intro k s _ ⟨⟨hI, _⟩, hc, hk⟩ _ hr
    have := (body_step hC s hI hc hr).2
    omega

/-- From `m = <a, b>` with `M(b + 24) ≤ 4127616` and `G`: `inner = b; cap = M(b + 24); i = 0; loop; tail`. -/
theorem inner_costP :
    Inv.CostP σ guestCtx (fun t => (∃ a b : BitVec 64, t.locals.lookup (nm "m") = some (wv [a, b]) ∧
      Inv.CNT t.memory b ≤ CC) ∧ ∃ Γ, G guestC (HRd σ) Γ t) dsInner bInner := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsInner bInner
  refine Inv.costP_dec ?_
  rintro s hctx ⟨⟨a, b, hm, hc⟩, Γ, hG⟩ v hv -
  have hx : ev s (lv (nm "m")) = some (wv [a, b]) := hm
  have e : ev s (.rfield 1 (lv (nm "m"))) = some (.val (.word b)) :=
    ev_rfield_wv (ws := [a, b]) hx (i := 1) (by simp)
  rw [e] at hv
  cases hv
  unfold dsCap
  refine Inv.costP_dec ?_
  rintro s1 hctx1 rfl v1 hv1 -
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv1
  obtain ⟨x, y, hx1, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  have hx1' : ev (setVarHOLFinite (nm "inner") (.val (.word b)) s) (lv (nm "inner")) =
      some (.val (.word b)) := by
    rw [ev_lv]; exact lk_set_self _ _ _
  rw [hx1'] at hx1
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy hx1
  subst hy hxy hx1
  unfold dsAfterCap
  refine Inv.costP_dec ?_
  rintro s2 hctx2 rfl v2 hv2 -
  rw [ev_cw] at hv2
  cases hv2
  refine Inv.costP_seq (R := fun _ => True) (while_costP_G.pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost tail_cost)
  rintro t - rfl
  refine ⟨⟨rd s.memory (b + BitVec.ofNat 64 24), BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, ?_, by simp⟩,
    Γ, G_congr hH rfl rfl rfl rfl hG⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_self]
    show some (ValueHOL.val (s.memory (b + BitVec.ofNat 64 24))) = _
    unfold rd; cases s.memory (b + BitVec.ofNat 64 24); rfl
  · exact hc

/-- The signature used for the conditional cost (one unconstrained parameter). -/
def sgDS : Sig := ⟨[.any], [], [], true⟩

def bDS : Nat := 1 + bGetFast + (0 + bInner)

theorem ds_cost (sg : Sig) (Pre : List (ValueHOL 64) → State σ → Gam → Prop) :
    CondCost σ guestCtx guestC (HRd σ) (nm "destroy_storage") sg Pre bDS := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hshA, hcA⟩ := lookupCode_one code_ds hl
  obtain ⟨K, rfl⟩ : ∃ K, A = .val (.word K) := by
    cases A with
    | val w => cases w with | word K => exact ⟨K, rfl⟩
    | _ => simp [shapeOfHOLExact, shapeEqHOL] at hshA
  unfold dsBody
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, Γ, p, hG, -, -, -⟩ v hv -
  obtain ⟨T, rfl, hT⟩ := outer_fits hctx hG hv
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsM bDS
  refine Band.costP_decCall (htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (HtabEntries.funSpec_get_j guestCtx_code) Stor4.funSpec_get_fits) ?_
  · rintro t _ rfl vs1 hvs1 callee1
    obtain ⟨u1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs1
    obtain ⟨u2, vs'', rfl, h2', h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    have e1 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "outer")) =
        some (.val (.word T)) := by rw [ev_lv]; exact lk_set_self _ _ _
    have e2 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "addr")) =
        some (.val (.word K)) := by
      show (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals.lookup (nm "addr") = _
      rw [lk_set_ne _ _ (by decide), hloc]; exact hcA
    rw [e1] at h1; rw [e2] at h2'; cases h1; cases h2'
    obtain ⟨o, ho, hob, hot⟩ := hT
    exact findPre_of_G Hooks.htabHooks_guestR (G_congr hH rfl rfl rfl rfl hG) ho hob
      (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))
  · rintro s1 hctx1 rfl vs1 hvs1 callee1 v1 st ⟨⟨hmem, hg, hma, hbe, -⟩, hfits⟩ hst hsh
    obtain ⟨u1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs1
    obtain ⟨u2, vs'', rfl, h2', h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3
    cases h3
    have e1 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "outer")) =
        some (.val (.word T)) := by
      rw [ev_lv]; exact lk_set_self _ _ _
    have e2 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "addr")) =
        some (.val (.word K)) := by
      show (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals.lookup (nm "addr") = _
      rw [lk_set_ne _ _ (by decide), hloc]; exact hcA
    rw [e1] at h1; rw [e2] at h2'
    cases h1; cases h2'
    obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
    obtain ⟨a, b, rfl⟩ : ∃ a b, ws = [a, b] := by
      match ws, hlen with
      | [a, b], _ => exact ⟨a, b, rfl⟩
    have hGe : G guestC (HRd σ) Γ (callEntryStateHOLFinite (setVarHOLFinite (nm "outer") (.val (.word T)) s) callee1) :=
      InitECandidate.Solver.MemSafe.G_congr hH rfl rfl rfl rfl hG
    have hfb := hfits Γ hGe T K rfl hT _ rfl a b rfl
    have hGst : G guestC (HRd σ) Γ
        (setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals }) :=
      G_congr_lk hH hmem hg hma hbe hG
    refine Inv.costP_seq (R := fun t => (∃ a b : BitVec 64, t.locals.lookup (nm "m") = some (wv [a, b]) ∧
        Inv.CNT t.memory b ≤ CC) ∧ ∃ Γ, G guestC (HRd σ) Γ t) (Inv.costP_of_cost chk_cost) ?_ inner_costP
    -- the check: a normal exit means `a ≠ 0`
    unfold dsChk
    refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) (hoare_skip ?_)
    rintro t - ⟨rfl, hc⟩ -
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    have hm : ev (setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := (setVarHOLFinite (nm "outer")
        (.val (.word T)) s).locals }) (lv (nm "m")) = some (wv [a, b]) := by
      rw [ev_lv]; exact lk_set_self _ _ _
    have e0 : ev (setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := (setVarHOLFinite (nm "outer")
        (.val (.word T)) s).locals }) (.rfield 0 (lv (nm "m"))) = some (.val (.word a)) :=
      ev_rfield_wv (ws := [a, b]) hm (i := 0) (by simp)
    rw [e0] at hx; rw [ev_cw] at hy
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy
    subst hx hy
    have ha : a ≠ 0 := equal_false hxy
    obtain ⟨o, ho, hob, hot⟩ := hfb ha
    refine ⟨⟨a, b, lk_set_self _ _ _, ?_⟩, Γ, hGst⟩
    have hcnt := CsrCost.Span.g_table_count_live_span Hooks.htabHooks_guestR hG ho
      (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))
    rw [hob] at hcnt
    show Inv.CNT st.memory b ≤ CC
    rw [hmem]; exact hcnt

#eval ("bDS", bDS)

/-! ## `destroy_storage` under `G` + `JrNZ` (`bDSJ ≈ 7.57B`, using `M6.GetAcctG2.jdel_cost_G`) -/

private theorem sk_make_funSpec_G_ext :
    FunSpec σ guestCtx (nm "sk_make") (fun vs s r u =>
      ∀ w : BitVec 64, r = .returned (.val (.word w)) → ∀ Γ, G guestC (HRd σ) Γ s →
      ∃ Γ', G guestC (HRd σ) Γ' u ∧ Ext Γ Γ' ∧ u.globals.lookup (nm "journal") = s.globals.lookup (nm "journal") ∧
        Fits Γ' (.ptr tB64) w ∧ u.memaddrs = s.memaddrs ∧ u.be = s.be) := by
  intro vs body callee rs hl s hs hloc r hr w hv Γ hG
  have hl' := hl; rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, rfl, hsA, hsB, hA, hB⟩ := lookupCode_two code_sk_make (by decide) hl'
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := id hG
  obtain ⟨sb, hsb, hfit⟩ := hGl (nm "sk_buf") _ gt_sk_buf
  rcases hfit with hnull | ⟨o, ho, hob, hot⟩
  · exfalso
    let : DecidablePred s.memaddrs := fun y => Classical.propDecidable (s.memaddrs y)
    have hsb_lk : s.globals.lookup (nm "sk_buf") = some (.val (.word sb)) := AllocImpl.lookup_of_gword hsb
    unfold skBody at hr
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (callD (nm "memcpy") _) _)] at hr; dsimp only at hr
    unfold callD at hr
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, none)) (nm "memcpy") _)] at hr; dsimp only at hr
    obtain ⟨wA, rfl⟩ := val_of_shapeEq_one hsA
    have hevs : evs s [.var .global (nm "sk_buf"), lv (nm "addr"), cw 20] =
        some [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] :=
      evs_cons (by simp only [ev, evalHOLExact]; exact hsb_lk)
        (evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (ev_cw s 20) evs_nil))
    rw [show s.evalListHOLFinite [.var .global (nm "sk_buf"), lv (nm "addr"), cw 20] =
        some [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] from hevs] at hr
    dsimp only at hr
    cases hlk : PanSemStateFiniteExact.lookupCodeHOLFinite s.code.lookup (nm "memcpy")
        [.val (.word sb), .val (.word wA), .val (.word (BitVec.ofNat 64 20))] with
    | none => rw [hlk] at hr; simp [hv] at hr
    | some res =>
      rcases res with ⟨mcB, mcC, mcRs⟩
      rw [hlk] at hr; dsimp only at hr
      have hlk' := hlk; rw [hs.1, guestCtx_code] at hlk'
      obtain ⟨rfl, -, A', B', C', hvs', -, -, -, hdst, hsrc, hn⟩ :=
        Inv.lookupCode_three_full Inv.code_memcpy (by decide) (by decide) (by decide) hlk'
      simp only [List.cons.injEq, and_true] at hvs'; obtain ⟨rfl, rfl, rfl⟩ := hvs'
      by_cases hclk : s.clock = 0
      · simp [hclk, hv] at hr
      · simp only [hclk, ↓reduceIte] at hr
        set s_mc := callEntryStateHOLFinite s mcC
        have hne := memcpy20_ne_ret (s := s_mc) hs (Nat.le_of_lt hnull) hdst hsrc hn
        cases hmc : evaluateHOLFiniteState s_mc Inv.mcBody with
        | mk rmc stmc =>
          rw [hmc] at hr
          cases rmc with
          | none => simp [hv] at hr
          | some rm => cases rm with
            | returned v' => exact hne v' (by rw [hmc])
            | _ => simp [hv] at hr
  · have hreq : ReqOK [⟨nm "sk_buf", 24, [], false⟩] s Γ := by
      intro c hc _; simp only [List.mem_cons, List.not_mem_nil, or_false] at hc; subst hc
      exact ⟨o, ho, hot, hob ▸ hsb⟩
    have hargs : ArgsOK guestC Γ p [.any, .any] [A, B] := by
      refine ⟨rfl, fun i pt _ hpt _ => ?_⟩
      match i, hpt with
      | 0, hpt => cases hpt; trivial
      | 1, hpt => cases hpt; trivial
      | _ + 2, hpt => simp at hpt
    obtain ⟨Γ', p1, p2, hc, -⟩ := sk_make_csumm [A, B] skBody callee rs hl s hs hloc r hr
      (by rw [hv]; simp [Good]) (by rw [hv]; simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hreq
    obtain ⟨-, -, -, hext, -, hG', -, hgl, -, hret⟩ := hc
    have hfw := hret (.val (.word w)) hv 0 _ w rfl (by simp [flattenHOL])
    exact ⟨Γ', hG', hext, hgl (nm "journal") (by decide) (by decide),
      hfw, memaddrs_preserved s skBody, Inv.be_preserved s skBody⟩

private theorem dsLoopBody_pres_G_ext {Γ0 : Gam} {wJr : Option (ValueHOL 64)} :
    Hoare σ guestCtx (fun t => ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = wJr)
      dsLoopBody
      (fun _ t => ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = wJr) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsLoopBody
  refine Mpt.Leaves.hoare_decCallL (HtabEntries.funSpec_item_j guestCtx_code)
    (fun _ _ _ h => by obtain ⟨Γ', hG', he', hj'⟩ := h; exact ⟨Γ', G_congr hH rfl rfl rfl rfl hG', he', hj'⟩) ?_
  intro s _ ⟨Γ, hG, he0, hj0⟩ _ _ cal v st ⟨hm, hg, hma, hbe, _⟩ _ _
  have hGu : G guestC (HRd σ) Γ (setVarHOLFinite (nm "s") v { st with locals := s.locals }) :=
    G_congr_lk hH hm hg hma hbe hG
  have hju : (setVarHOLFinite (nm "s") v { st with locals := s.locals }).globals.lookup (nm "journal") = wJr :=
    (hg (nm "journal")).trans hj0
  refine hoare_pre (P := fun t => ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = wJr) ?_
    (by rintro _ _ rfl; exact ⟨Γ, hGu, he0, hju⟩)
  refine hoare_seq (R := fun _ t => ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = wJr)
    ?_ (fun _ _ _ _ _ h => h) ?_
  · refine Spec.hoare_ite ?_ (Spec.hoare_skip fun _ _ h => h.1)
    refine Mpt.Leaves.hoare_decCallL sk_make_funSpec_G_ext
      (fun _ _ _ h => by obtain ⟨Γ', hG', he', hj'⟩ := h; exact ⟨Γ', G_congr hH rfl rfl rfl rfl hG', he', hj'⟩) ?_
    intro s1 _ ⟨⟨Γ1, hG1, he1, hj1⟩, _⟩ _ _ cal1 v1 st1 hsk _ hsh1
    obtain ⟨kw, rfl⟩ := val_of_shapeEq_one' hsh1
    have hG1e : G guestC (HRd σ) Γ1 (callEntryStateHOLFinite s1 cal1) := G_congr hH rfl rfl rfl rfl hG1
    obtain ⟨Γ2, hG2, he2, hj2, hfitK, -, -⟩ := hsk kw rfl Γ1 hG1e
    have hcs := HtabEntries.csumm_htab_set (σ := σ) (X := guestCtx) (H := Hooks.guestHooksR)
      Rec.foldOK_guestR Hooks.guestHooksR_mono Hooks.htabHooks_guestR (th := tHTh52) (by decide)
    refine hoare_callD (summ_funSpec hcs) ?_
    rintro _ hu rfl vs' hvs' cal' v' st' hR _
    set u := setVarHOLFinite (nm "k") (.val (.word kw)) { st1 with locals := s1.locals }
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    have hG2u : G guestC (HRd σ) Γ2 u := G_congr hH rfl rfl rfl rfl hG2
    obtain ⟨T, rfl, o, ho, hob, hot⟩ := reads_fits hu hG2u ha1
    rw [ev_lv, lk_set_self] at ha2; cases ha2
    rw [ev_cw] at ha3; cases ha3
    obtain ⟨p2, hp2, hord2, hL2, -⟩ := id hG2u
    obtain ⟨ok, hok, hokb, hokt⟩ := hfitK
    have hsc : ∀ k, (guestC.ty ok.ty).slot k = .scalar := fun k => by rw [hokt]; rfl
    have hsz : ok.lo + htKL tHTh52 ≤ ok.hi := by
      have h1 := (hL2.1 ok hok).2.2.2.1; rw [hokt] at h1
      have : (guestC.ty tB64).minSz = 64 := rfl
      have : htKL tHTh52 = 52 := by decide
      unfold Obj.lo Obj.hi; omega
    have hargsOK : ArgsOK guestC Γ2 p2 (HtabEntries.setSig tHTh52).params
        [.val (.word T), .val (.word kw), .val (.word (BitVec.ofNat 64 1))] := by
      refine ⟨rfl, fun i pt w hpt hw => ?_⟩
      match i, hpt, hw with
      | 0, hpt, hw => cases hpt; cases hw; exact ⟨T, rfl, o, ho, hob, hot⟩
      | 1, hpt, hw =>
        cases hpt; cases hw
        exact ⟨kw, rfl, Struct.bufOK_obj hord2 hL2 hok hsc (by unfold Obj.lo; rw [hokb])
          (by unfold Obj.lo at hsz; rw [hokb] at hsz; exact hsz)⟩
      | 2, hpt, _ => cases hpt; trivial
      | _ + 3, hpt, _ => simp [HtabEntries.setSig] at hpt
    obtain ⟨Γ3, _, _, hc', -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ2
      (G_congr hH rfl rfl rfl rfl hG2u) ⟨p2, hp2, hargsOK⟩ HtabEntries.reqOK_tab
    have hj3 : st'.globals.lookup (nm "journal") = wJr :=
      (hc'.2.2.2.2.2.2.2.1 (nm "journal") (by decide) (by simp [HtabEntries.setSig])).trans
        (hj2.trans hj1)
    exact ⟨Γ3, G_congr hH rfl rfl rfl rfl hc'.2.2.2.2.2.1,
      Struct.ext_trans (Struct.ext_trans he1 he2) hc'.2.2.2.1, hj3⟩
  · refine hoare_assignK fun t _ ⟨Γ', hG', he', hj'⟩ _ _ _ => ⟨Γ', G_congr hH rfl rfl rfl rfl hG', he', hj'⟩

def bTailJ : Nat := (1 + M6.GetAcctG2.bJdelG + 0) + 0
def bInnerJ : Nat := CC * (bBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase) + bTailJ
def bDSJ : Nat := 1 + bGetFast + (0 + bInnerJ)

private theorem ds_tail_costP_J {Γ0 : Gam} {T K : BitVec 64} {e0 : Obj}
    (hoT : ∃ o ∈ Γ0, o.base = T ∧ o.ty = tHTt20)
    (he0 : e0 ∈ Γ0 ∧ e0.ty = tJOURNAL) :
    Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "outer") = some (.val (.word T)) ∧
      t.locals.lookup (nm "addr") = some (.val (.word K)) ∧
      ∃ Γ, G guestC (HRd σ) Γ t ∧ Ext Γ0 Γ ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base)))
      dsTail bTailJ := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsTail bTailJ
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD (M6.GetAcctG2.jdel_cost_G (th := tHTt20) (by decide) (by decide)) ?_
  intro u _ ⟨hlT, hlK, Γ, hG, hext, hgj⟩ vs hvs cal
  rw [evs_cons (by rw [ev_lv]; exact hlT) (evs_cons (by rw [ev_lv]; exact hlK) evs_nil)] at hvs
  cases hvs
  obtain ⟨p, hp, -⟩ := id hG
  obtain ⟨o, ho, hob, hot⟩ := hoT
  obtain ⟨o', ho', hob', hot', -⟩ := hext o ho
  obtain ⟨e', he', heb', het', -⟩ := hext e0 he0.1
  have hGe := G_congr (s := u) (t := callEntryStateHOLFinite u cal) hH rfl rfl rfl rfl hG
  have hargs : ArgsOK guestC Γ p (HtabEntries.jdelSig tHTt20).params [.val (.word T), .val (.word K)] := by
    refine ⟨rfl, fun i pt w hpt hw => ?_⟩
    match i, hpt, hw with
    | 0, hpt, hw =>
      simp only [HtabEntries.jdelSig, HtabEntries.delSig, List.getElem?_cons_zero, Option.some.injEq] at hpt hw
      subst hpt hw; exact ⟨T, rfl, o', ho', hob'.trans hob, hot'.trans hot⟩
    | 1, hpt, _ =>
      simp only [HtabEntries.jdelSig, HtabEntries.delSig, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
      subst hpt; trivial
    | _ + 2, hpt, _ => simp [HtabEntries.jdelSig, HtabEntries.delSig] at hpt
  have hreq : ReqOK (HtabEntries.jCaps tHTt20) (callEntryStateHOLFinite u cal) Γ := by
    intro c hc hne
    simp only [HtabEntries.jCaps, HtabEntries.capsHT, List.mem_cons, List.not_mem_nil, or_false] at hc
    rcases hc with rfl | rfl | rfl
    · refine ⟨e', he', het'.trans he0.2, ?_⟩
      unfold gword
      rw [show (u.callEntryStateHOLFinite cal).globals.lookup HtabEntries.capJw.g = u.globals.lookup (nm "journal") from rfl, hgj, heb']
    · exact absurd rfl hne
    · exact absurd rfl hne
  exact ⟨Γ, p, hGe, (Frames.ptrsOf_congr rfl).trans hp, hargs, hreq⟩

theorem ds_cost_J (sg : Sig) (Pre : List (ValueHOL 64) → State σ → Gam → Prop)
    (hJr : ∀ vs s Γ, Pre vs s Γ → ReqOK (HtabEntries.jCaps tHTt20) s Γ) :
    CondCost σ guestCtx guestC (HRd σ) (nm "destroy_storage") sg Pre bDSJ := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hshA, hcA⟩ := lookupCode_one code_ds hl
  obtain ⟨K, rfl⟩ : ∃ K, A = .val (.word K) := by
    cases A with
    | val w => cases w with | word K => exact ⟨K, rfl⟩
    | _ => simp [shapeOfHOLExact, shapeEqHOL] at hshA
  unfold dsBody
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, Γ, p, hG, -, -, hpre⟩ v hv -
  obtain ⟨T, rfl, hT⟩ := outer_fits hctx hG hv
  obtain ⟨e0, he0, het0, hgj0⟩ := hJr _ s Γ hpre HtabEntries.capJw List.mem_cons_self (by decide)
  have hgj0' : s.globals.lookup (nm "journal") = some (.val (.word e0.base)) := AllocImpl.lookup_of_gword hgj0
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsM bDSJ
  refine Band.costP_decCall (htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (HtabEntries.funSpec_get_j guestCtx_code) Stor4.funSpec_get_fits) ?_
  · rintro t _ rfl vs1 hvs1 callee1
    obtain ⟨u1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs1
    obtain ⟨u2, vs'', rfl, h2', h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    have e1 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "outer")) =
        some (.val (.word T)) := by rw [ev_lv]; exact lk_set_self _ _ _
    have e2 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "addr")) =
        some (.val (.word K)) := by
      show (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals.lookup (nm "addr") = _
      rw [lk_set_ne _ _ (by decide), hloc]; exact hcA
    rw [e1] at h1; rw [e2] at h2'; cases h1; cases h2'
    obtain ⟨o, ho, hob, hot⟩ := hT
    exact findPre_of_G Hooks.htabHooks_guestR (G_congr hH rfl rfl rfl rfl hG) ho hob
      (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))
  · rintro s1 hctx1 rfl vs1 hvs1 callee1 v1 st ⟨⟨hmem, hg, hma, hbe, -⟩, hfits⟩ hst hsh
    obtain ⟨u1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs1
    obtain ⟨u2, vs'', rfl, h2', h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    have e1 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "outer")) =
        some (.val (.word T)) := by rw [ev_lv]; exact lk_set_self _ _ _
    have e2 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "addr")) =
        some (.val (.word K)) := by
      show (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals.lookup (nm "addr") = _
      rw [lk_set_ne _ _ (by decide), hloc]; exact hcA
    rw [e1] at h1; rw [e2] at h2'; cases h1; cases h2'
    obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
    obtain ⟨a, b, rfl⟩ : ∃ a b, ws = [a, b] := by
      match ws, hlen with | [a, b], _ => exact ⟨a, b, rfl⟩
    have hGe : G guestC (HRd σ) Γ (callEntryStateHOLFinite (setVarHOLFinite (nm "outer") (.val (.word T)) s) callee1) :=
      InitECandidate.Solver.MemSafe.G_congr hH rfl rfl rfl rfl hG
    have hfb := hfits Γ hGe T K rfl hT _ rfl a b rfl
    set sm := setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals }
    have hGst : G guestC (HRd σ) Γ sm := G_congr_lk hH hmem hg hma hbe hG
    have hgj_sm : sm.globals.lookup (nm "journal") = some (.val (.word e0.base)) := (hg (nm "journal")).trans hgj0'
    have houter_sm : sm.locals.lookup (nm "outer") = some (.val (.word T)) :=
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    have haddr_sm : sm.locals.lookup (nm "addr") = some (.val (.word K)) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (by rw [hloc]; exact hcA))
    refine Inv.costP_seq (R := fun t => t = sm ∧ Inv.CNT t.memory b ≤ CC)
      (Inv.costP_of_cost chk_cost) ?_ ?_
    · unfold dsChk
      refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) (hoare_skip ?_)
      rintro t - ⟨rfl, hc⟩ -
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      have hm : ev sm (lv (nm "m")) = some (wv [a, b]) := by rw [ev_lv]; exact lk_set_self _ _ _
      have e0' : ev sm (.rfield 0 (lv (nm "m"))) = some (.val (.word a)) :=
        ev_rfield_wv (ws := [a, b]) hm (i := 0) (by simp)
      rw [e0'] at hx; rw [ev_cw] at hy
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy
      subst hx hy
      have ha : a ≠ 0 := equal_false hxy
      obtain ⟨o, ho, hob, hot⟩ := hfb ha
      have hcnt := CsrCost.Span.g_table_count_live_span Hooks.htabHooks_guestR hG ho
        (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))
      rw [hob] at hcnt
      refine ⟨rfl, ?_⟩
      show Inv.CNT st.memory b ≤ CC; rw [hmem]; exact hcnt
    -- Now `dsInner` with `ds_tail_costP_J`
    unfold dsInner bInnerJ
    refine Inv.costP_dec fun s2 _ ⟨hs2, hcnt⟩ v_in hv_in _ => ?_
    subst hs2
    have e_b : ev sm (.rfield 1 (lv (nm "m"))) = some (.val (.word b)) :=
      ev_rfield_wv (ws := [a, b]) (by rw [ev_lv]; exact lk_set_self _ _ _) (i := 1) (by simp)
    rw [e_b] at hv_in; cases hv_in
    unfold dsCap
    refine Inv.costP_dec fun s3 _ hs3 v_cap hv_cap _ => ?_
    subst hs3
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv_cap
    obtain ⟨x, y, hx1, hy, hxy⟩ := Inv.ev_add2_inv hw
    rw [ev_cw] at hy
    have hx1' : ev (setVarHOLFinite (nm "inner") (.val (.word b)) sm) (lv (nm "inner")) = some (.val (.word b)) := by
      rw [ev_lv]; exact lk_set_self _ _ _
    rw [hx1'] at hx1
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy hx1
    subst hy hxy hx1
    unfold dsAfterCap
    refine Inv.costP_dec fun s4 _ hs4 v_i hv_i _ => ?_
    subst hs4; rw [ev_cw] at hv_i; cases hv_i
    have hKOut : Keeps σ (nm "outer") dsWhile := keepsB_sound (σ := σ) (nm "outer") dsWhile (by decide_cbv)
    have hKAddr : Keeps σ (nm "addr") dsWhile := keepsB_sound (σ := σ) (nm "addr") dsWhile (by decide_cbv)
    have hWhileH : Hoare σ guestCtx
        (fun t => t.locals.lookup (nm "outer") = some (.val (.word T)) ∧
          t.locals.lookup (nm "addr") = some (.val (.word K)) ∧
          ∃ Γ', G guestC (HRd σ) Γ' t ∧ Ext Γ Γ' ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base)))
        dsWhile
        (fun ro t => ro = none → t.locals.lookup (nm "outer") = some (.val (.word T)) ∧
          t.locals.lookup (nm "addr") = some (.val (.word K)) ∧
          ∃ Γ', G guestC (HRd σ) Γ' t ∧ Ext Γ Γ' ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base))) := by
      intro w hw ⟨hlo, hla, hG0⟩ ht hr
      have hGend := hoare_while (I := fun t => ∃ Γ', G guestC (HRd σ) Γ' t ∧ Ext Γ Γ' ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base)))
        (Q := fun ro t => ro = none → ∃ Γ', G guestC (HRd σ) Γ' t ∧ Ext Γ Γ' ∧ t.globals.lookup (nm "journal") = some (.val (.word e0.base)))
        (fun t ⟨Γ', hG', he', hj'⟩ => ⟨Γ', G_congr hH rfl rfl rfl rfl hG', he', hj'⟩)
        (hoare_pre (hoare_post (dsLoopBody_pres_G_ext (Γ0 := Γ) (wJr := some (.val (.word e0.base))))
          fun r t _ _ h => ⟨fun _ => h, fun _ => h, fun _ _ => h, fun _ hv h0 => by rw [hv] at h0; cases h0⟩)
          fun _ _ h => h.1)
        (fun _ _ h _ _ => h) w hw hG0 ht hr
      exact ⟨(hKOut w (Or.inl hr)).trans hlo, (hKAddr w (Or.inl hr)).trans hla, hGend⟩
    refine Inv.costP_seq (while_costP_G.pre ?_) (hoare_pre hWhileH ?_) (ds_tail_costP_J hT ⟨he0, het0⟩)
    · rintro t - rfl
      refine ⟨⟨rd sm.memory (b + BitVec.ofNat 64 24), BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, ?_, by simp⟩,
        Γ, G_congr hH rfl rfl rfl rfl hGst⟩
      · rw [lk_set_ne _ _ (by decide), lk_set_self]
        show some (ValueHOL.val (sm.memory (b + BitVec.ofNat 64 24))) = _
        unfold rd; cases sm.memory (b + BitVec.ofNat 64 24); rfl
      · exact hcnt
    · rintro t - rfl
      refine ⟨(lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans houter_sm)),
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans haddr_sm)),
        Γ, G_congr hH rfl rfl rfl rfl hGst, Struct.ext_refl Γ, hgj_sm⟩

#eval ("bDSJ", bDSJ)

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.outer_fits
#print axioms InitECandidate.Solver.Dst.inner_costP
#print axioms InitECandidate.Solver.Dst.ds_cost
