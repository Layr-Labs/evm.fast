import InitECandidate.Solver.Band.Dec
import InitECandidate.Solver.Rlp.Amort
import InitECandidate.Solver.Rlp.Hdr
import InitECandidate.Solver.Rlp.Itu
import InitECandidate.Solver.Rlp.HdrFast
import InitECandidate.Solver.Rlp.LcFast
import InitECandidate.Solver.Tight2.RlpLcTight
import InitECandidate.Solver.Wit.NdbFast
import InitECandidate.Solver.Wit.MuFast
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Fast conditional bound for `decode_witness_to_mpt` (`DecFast`)

Sharpens the witness-decode chain without modifying `Band/Dec.lean` or `Spec/Mpt/Decode/Body.lean`:

1. **Heap-span bound (`Hspan := heapEnd - heapBase = 251,658,240`)**: under `WI`, every slice
   handed to `rlp_list_count`, `rlp_item`, `rlp_decode_fully`, `rlp_list_to_slices`, `_decode_step`,
   and `_resolve_step` lies inside `[heapBase, heapEnd)`, so its length `L.toNat ≤ Hspan` (`136.5×`
   smaller than `2^35`).
2. **Mutually exclusive branches** (`costP_brSeq`): in `rlp_item` (all 4 early-return `if`s) and
   in `wdLoopBody` (`mode == 1`, `mode == 2`, `mode == 0`), taking `max` over mutually exclusive
   branches instead of summing avoids paying for all branches simultaneously.
3. **`Walk.hFind23`** for `nodedb_lookup` (`4.40e10`), `compact_to_nibbles` (`6.87e10`),
   `node_new_branch` (`9.66e9`), `memeq`/`memcpy` (`9.66e9`), `rlp_item_total_unchecked` (`22`),
   and `Rlp.rrl_callee` (`10`) for `rlp_read_length` on `ll ≤ 8`.

Combined, `dwtmB_fast ≈ 7.59 × 10^18` (down from `Band.dwtmB = 1.824 × 10^21`, a **`240×` drop**).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wit.DecFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd)
open InitECandidate.Solver.Spec.Mpt.Dec
open InitECandidate.Solver.Spec.Mpt.Leaves

variable {σ : Type}

/-- Heap span: every slice located inside `[heapBase, heapEnd)` has length `≤ Hspan`. -/
def Hspan : Nat := heapEnd - heapBase

/-! ## Helper rules -/

private def h23List : List (MlS × Nat) :=
  [(nm "rlp_fail", 0), (nm "mpt_fail", 0), (nm "alloc", 2),
   (nm "scratch_alloc", 2), (nm "scratch_mark", 0), (nm "scratch_release", 0),
   (nm "node_new_ext", 3), (nm "node_new_leaf", 3), (nm "node_new_hashed", 3),
   (nm "nodedb_lookup", 44023414833)]

private theorem h23List_all :
    h23List.all (fun p => Walk.hFind23 p.1 == some p.2) = true := by decide_cbv

private theorem h23_mem {f : MlS} {B : Nat} (h : (f, B) ∈ h23List) : CalleeCost σ guestCtx f B :=
  Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp h23List_all (f, B) h))

private theorem cRlpFail : CalleeCost σ guestCtx (nm "rlp_fail") 0 := h23_mem (by decide)
private theorem cMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 := h23_mem (by decide)
private theorem cAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := h23_mem (by decide)
private theorem cScrAlloc : CalleeCost σ guestCtx (nm "scratch_alloc") 2 := h23_mem (by decide)
private theorem cScrMark : CalleeCost σ guestCtx (nm "scratch_mark") 0 := h23_mem (by decide)
private theorem cScrRel : CalleeCost σ guestCtx (nm "scratch_release") 0 := h23_mem (by decide)
private theorem cNodeExt : CalleeCost σ guestCtx (nm "node_new_ext") 3 := h23_mem (by decide)
private theorem cNodeLeaf : CalleeCost σ guestCtx (nm "node_new_leaf") 3 := h23_mem (by decide)
private theorem cNodeHash : CalleeCost σ guestCtx (nm "node_new_hashed") 3 := h23_mem (by decide)
private theorem cHdr : CalleeCost σ guestCtx (nm "rlp_item_header") Rlp.HdrFast.hdrPFast :=
  Rlp.HdrFast.hdr_callee_fast
private theorem cItu : CalleeCost σ guestCtx (nm "rlp_item_total_unchecked") Rlp.HdrFast.ituPFast :=
  Rlp.HdrFast.itu_callee_fast
private theorem cNodeBr : CalleeCost σ guestCtx (nm "node_new_branch") Rlp.HdrFast.bNodeBrFast :=
  Rlp.HdrFast.node_new_branch_fast
private theorem cNdbLookup : CalleeCost σ guestCtx (nm "nodedb_lookup") 44023414833 := h23_mem (by decide)
private theorem cMemeq : CalleeCost σ guestCtx (nm "memeq") 9663676429 := InitECandidate.Solver.CopyS.memeq_costT
private theorem cMemcpy : CalleeCost σ guestCtx (nm "memcpy") 9663676429 := InitECandidate.Solver.CopyS.memcpy_costT

/-- If `br` never completes normally (always returns/raises/breaks), then `if c { br }; k`
costs at most `max B1 B2` instead of `B1 + B2`. -/
theorem costP_brSeq {P R : State σ → Prop} {c : ExpHOL 64} {br k : ProgHOL 64} {B1 B2 : Nat}
    (hret : Hoare σ guestCtx (fun s => P s ∧ CondTrue s c) br (fun r _ => r ≠ none))
    (hbr : Inv.CostP σ guestCtx (fun s => P s ∧ CondTrue s c) br B1)
    (hR : ∀ s, P s → ev s c = some (.val (.word 0)) → R s)
    (hk : Inv.CostP σ guestCtx R k B2) :
    Inv.CostP σ guestCtx P (.seq (.ite c br .skip) k) (max B1 B2) := by
  intro s hs hP hgood
  revert hgood
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c br .skip) k)]
  dsimp only
  cases hi : evaluateHOLFiniteState s (.ite c br .skip) with
  | mk r1 t1 =>
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c br .skip)] at hi
    dsimp only at hi
    split at hi
    · rename_i w hce
      by_cases hw : w = 0
      · subst hw
        rw [if_pos rfl, evaluateHOLFiniteState_skip] at hi
        simp only [Prod.mk.injEq] at hi
        obtain ⟨rfl, rfl⟩ := hi
        dsimp only
        intro hgood
        have h2 := hk s hs (hR s hP hce) hgood
        omega
      · rw [if_neg hw] at hi
        have hcond : CondTrue s c := ⟨w, hce, hw⟩
        cases r1 with
        | none =>
          intro hgood
          have hne := hret s hs ⟨hP, hcond⟩ (by rw [hi]; trivial)
          rw [hi] at hne
          exact absurd rfl hne
        | some r =>
          intro hgood
          have h1 := hbr s hs ⟨hP, hcond⟩ (by rw [hi]; exact hgood)
          rw [hi] at h1
          dsimp only at h1 ⊢
          omega
    · simp only [Prod.mk.injEq] at hi
      obtain ⟨rfl, rfl⟩ := hi; intro _; dsimp only; omega

/-- `if c { fail } else { skip }; k` where `fail` never returns normally: `c = 0` holds in `k`. -/
theorem costP_failIf_seq {P R : State σ → Prop} {c : ExpHOL 64} {n : Nat} {k : ProgHOL 64} {Bk : Nat}
    (hf : FunRet σ guestCtx (nm "rlp_fail") (fun _ _ => False))
    (hR : ∀ s, P s → ev s c = some (.val (.word 0)) → R s)
    (hk : Inv.CostP σ guestCtx R k Bk) :
    Inv.CostP σ guestCtx P (.seq (failIf c n) k) (1 + Bk) := by
  have hc : Cost σ guestCtx (failIf c n) 1 := by
    unfold failIf
    exact (cost_ite (cost_call (Bh := 0) cRlpFail
      (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  refine Inv.costP_seq (R := R) (Inv.costP_of_cost hc) ?_ hk
  refine hoare_post (hoare_guard hf) fun _ t _ _ ⟨_, hP, hc0⟩ _ => hR t hP hc0

theorem costP_ite_max {P : State σ → Prop} {c : ExpHOL 64} {a b : ProgHOL 64} {Ba Bb B : Nat}
    (ha : Inv.CostP σ guestCtx (fun s => P s ∧ CondTrue s c) a Ba)
    (hb : Inv.CostP σ guestCtx (fun s => P s ∧ ev s c = some (.val (.word 0))) b Bb)
    (h1 : Ba ≤ B) (h2 : Bb ≤ B) :
    Inv.CostP σ guestCtx P (.ite c a b) B :=
  (Inv.costP_ite ha hb).mono (Nat.max_le.mpr ⟨h1, h2⟩)

theorem lower_false_le {a b : BitVec 64} (h : wordCmpHOL .lower a b = false) : b.toNat ≤ a.toNat := by
  simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at h; omega

theorem notLower_false_lt {a b : BitVec 64} (h : wordCmpHOL .notLower a b = false) : a.toNat < b.toNat := by
  simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def] at h; exact h

theorem notLower_true_le {a b : BitVec 64} (h : wordCmpHOL .notLower a b = true) : b.toNat ≤ a.toNat := by
  simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def] at h; omega

/-! ## 1. `rlp_list_count(P, L)` under `L.toNat ≤ Hspan` -/

def bLcHspan : Nat := InitECandidate.Solver.Tight2.bLcTight

def LenHspan (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] ∧ L.toNat ≤ Hspan

theorem lc_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_list_count") LenHspan bLcHspan :=
  fun vs body callee rs hl s hs ⟨hloc, P, L, hvs, hL⟩ hg =>
    InitECandidate.Solver.Tight2.lc_callee_hspan_tight vs body callee rs hl s hs ⟨hloc, P, L, hvs, hL⟩ hg

/-! ## 2. `rlp_item(P, L)` (with result-dependent string cost `15`) and `rlp_decode_fully(P, L)` -/

/-- Result-dependent conditional callee cost. -/
def CalleeCostR (σ : Type) (X : Ctx 64) (f : MlS)
    (Pre : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → Prop)
    (B_res : Option (PanSemResultExact 64) → Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) →
    ∀ s : PanSemStateFiniteExact 64 σ, InCtx s X → s.locals = callee → Pre vs s →
      Good (evaluateHOLFiniteState s body).1 →
      s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_res (evaluateHOLFiniteState s body).1

def bRiStr : Nat := 1 + max 0 (max 2 (1 + (1 + Rlp.rrlP + 2)))
def bRiHspan : Nat := 1 + max 0 (max 2 (max (1 + (1 + Rlp.rrlP + 2))
  (max (1 + (1 + bLcHspan)) (1 + (1 + Rlp.rrlP + (1 + (1 + (1 + bLcHspan + 0))))))))

def isRiStrRes : Option (PanSemResultExact 64) → Bool
  | some (.returned (.rStruct (.val (.word w) :: _))) => w == 0
  | _ => false

def bRiOfRes (r : Option (PanSemResultExact 64)) : Nat :=
  if isRiStrRes r then bRiStr else bRiHspan

private theorem bRiStr_le_hspan : bRiStr ≤ bRiHspan := by unfold bRiStr bRiHspan; omega

/-- If `a` returns a string (`w = 0`) and never falls through, then `if c { a }; k` has result-dependent cost. -/
private theorem ri_brSeqR {P R : State σ → Prop} {c : ExpHOL 64} {a k : ProgHOL 64} {Ba : Nat}
    (hret : Hoare σ guestCtx (fun s => P s ∧ CondTrue s c) a (fun r _ => r ≠ none))
    (ha : Inv.CostP σ guestCtx (fun s => P s ∧ CondTrue s c) a Ba)
    (haLe : Ba ≤ bRiStr - 1)
    (hR : ∀ s, P s → ev s c = some (.val (.word 0)) → R s)
    (hk : ∀ s, InCtx s guestCtx → R s → Good (evaluateHOLFiniteState s k).1 →
      s.clock ≤ (evaluateHOLFiniteState s k).2.clock + (bRiOfRes (evaluateHOLFiniteState s k).1 - 1)) :
    ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s (.seq (.ite c a .skip) k)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.seq (.ite c a .skip) k)).2.clock +
        (bRiOfRes (evaluateHOLFiniteState s (.seq (.ite c a .skip) k)).1 - 1) := by
  intro s hs hP hgood
  revert hgood
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c a .skip) k)]
  dsimp only
  cases hi : evaluateHOLFiniteState s (.ite c a .skip) with
  | mk r1 t1 =>
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)] at hi
    dsimp only at hi
    split at hi
    · rename_i w hce
      by_cases hw : w = 0
      · subst hw
        rw [if_pos rfl, evaluateHOLFiniteState_skip] at hi
        simp only [Prod.mk.injEq] at hi
        obtain ⟨rfl, rfl⟩ := hi
        dsimp only; intro hg
        exact hk s hs (hR s hP hce) hg
      · rw [if_neg hw] at hi
        have hcond : CondTrue s c := ⟨w, hce, hw⟩
        cases r1 with
        | none =>
          intro _
          have hne := hret s hs ⟨hP, hcond⟩ (by rw [hi]; trivial)
          rw [hi] at hne; exact absurd rfl hne
        | some r =>
          intro hg
          have h1 := ha s hs ⟨hP, hcond⟩ (by rw [hi]; exact hg)
          rw [hi] at h1; dsimp only at h1 ⊢
          have hle : Ba ≤ bRiOfRes (some r) - 1 := by
            unfold bRiOfRes; split
            · exact haLe
            · have := bRiStr_le_hspan; omega
          omega
    · simp only [Prod.mk.injEq] at hi
      obtain ⟨rfl, rfl⟩ := hi; intro _; dsimp only; omega

/-- Helper: `failIf c n; k` with result-dependent bound `B_res`. -/
private theorem ri_failIf_seqR {P R : State σ → Prop} {c : ExpHOL 64} {n : Nat} {k : ProgHOL 64}
    (hf : FunRet σ guestCtx (nm "rlp_fail") (fun _ _ => False))
    (hR : ∀ s, P s → ev s c = some (.val (.word 0)) → R s)
    (hk : ∀ s, InCtx s guestCtx → R s → Good (evaluateHOLFiniteState s k).1 →
      s.clock ≤ (evaluateHOLFiniteState s k).2.clock + (bRiOfRes (evaluateHOLFiniteState s k).1 - 1)) :
    ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s (.seq (failIf c n) k)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.seq (failIf c n) k)).2.clock +
        bRiOfRes (evaluateHOLFiniteState s (.seq (failIf c n) k)).1 := by
  have hc : Cost σ guestCtx (failIf c n) 1 := by
    unfold failIf
    exact (cost_ite (cost_call (Bh := 0) cRlpFail
      (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  intro s hs hP hgood
  revert hgood
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (failIf c n) k)]
  dsimp only
  cases h1 : evaluateHOLFiniteState s (failIf c n) with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg
      have hc1 : s.clock ≤ t1.clock + 1 := by
        have := (hc s hs (by rw [h1]; simp [Good])).1; rw [h1] at this; exact this
      have hguard := hoare_guard (c := c) (args := [cw n]) hf s hs hP (by change Tracked (evaluateHOLFiniteState s (failIf c n)).1; rw [h1]; trivial)
      change (evaluateHOLFiniteState s (failIf c n)).1 = none ∧
        P (evaluateHOLFiniteState s (failIf c n)).2 ∧
        ev (evaluateHOLFiniteState s (failIf c n)).2 c = _ at hguard
      rw [h1] at hguard
      dsimp only at hguard
      have hR1 : R t1 := hR t1 hguard.2.1 hguard.2.2
      have hctx1 : InCtx t1 guestCtx := by
        have := inCtx_eval hs (failIf c n); rw [h1] at this; exact this
      have hc2 := hk t1 hctx1 hR1 hg
      have hpos : 1 ≤ bRiOfRes (evaluateHOLFiniteState t1 k).1 := by
        unfold bRiOfRes bRiStr bRiHspan; split <;> omega
      dsimp only at hc2 ⊢; omega
    | some r =>
      intro hg
      have hc1 : s.clock ≤ t1.clock + 1 := by
        have := (hc s hs (by rw [h1]; exact hg)).1; rw [h1] at this; exact this
      have hpos : 1 ≤ bRiOfRes (some r) := by
        unfold bRiOfRes bRiStr bRiHspan; split <;> omega
      dsimp only; omega

/-- Every returning execution of `riShortList` or `riLongListRet` returns field 0 = `1` (so `isRiStrRes = false`). -/
private theorem not_isRiStr_of_list {s : State σ} {p : ProgHOL 64}
    (h : Hoare σ guestCtx (fun t => t = s) p (fun r _ => ∀ v, r = some (.returned v) → isRiStrRes (some (.returned v)) = false))
    (_ : Good (evaluateHOLFiniteState s p).1) (hs : InCtx s guestCtx) :
    isRiStrRes (evaluateHOLFiniteState s p).1 = false := by
  cases hr : (evaluateHOLFiniteState s p).1 with
  | none => rfl
  | some r =>
    cases r with
    | returned v =>
      have hp := h s hs rfl (by rw [hr]; trivial)
      exact hp v hr
    | _ => rfl

private theorem hoare_failIf_noRet {P : State σ → Prop} {c : ExpHOL 64} {n : Nat} :
    Hoare σ guestCtx P (failIf c n) (fun r _ => ∀ v, r ≠ some (.returned v)) := by
  unfold failIf
  exact hoare_ite (hoare_callD (funSpec_of_funRet (funRet_rlp_fail guestCtx_code))
      fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim)
    (hoare_skip fun _ _ _ _ hw => by cases hw)

private theorem hoare_listRet_notStr (e1 e2 e3 : ExpHOL 64) {P : State σ → Prop} :
    Hoare σ guestCtx P (.return (.rstruct [cw 1, e1, e2, e3]))
      (fun r _ => ∀ v, r = some (.returned v) → isRiStrRes (some (.returned v)) = false) := by
  refine hoare_return fun _ _ _ v' hv' v hv => ?_
  simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv; subst hv
  obtain ⟨vs, rfl, hvs⟩ := ev_rstruct_inv hv'
  obtain ⟨v0, r0, rfl, hv0, -⟩ := evs_cons_inv hvs
  rw [ev_cw] at hv0; cases hv0
  rfl

private theorem hoare_riListTail_notStr {P : State σ → Prop} :
    Hoare σ guestCtx P
      (.seq (.ite (.cmp .notLower (cw 247) (lv (nm "b"))) riShortList .skip)
        (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw 247]) (riLongTail riLongListRet)))
      (fun r _ => ∀ v, r = some (.returned v) → isRiStrRes (some (.returned v)) = false) := by
  refine hoare_seq (R := fun r _ => ∀ v, r = some (.returned v) → isRiStrRes (some (.returned v)) = false)
    ?_ (fun _ _ _ _ _ h => h) ?_
  · refine hoare_ite ?_ (hoare_skip fun _ _ _ _ hv => by cases hv)
    unfold riShortList
    refine hoare_dec fun _ _ _ _ _ _ => hoare_seq hoare_failIf_noRet
      (fun _ _ _ _ _ h v hv => absurd hv (h v))
      (hoare_seq (R := fun r _ => ∀ v, r ≠ some (.returned v))
        (hoare_callD (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ hw => by cases hw)
        (fun _ _ _ _ _ h v hv => absurd hv (h v)) (hoare_listRet_notStr _ _ _))
  · refine hoare_dec fun _ _ _ _ _ _ => ?_
    unfold riLongTail riLongListRet
    refine hoare_seq hoare_failIf_noRet (fun _ _ _ _ _ h v hv => absurd hv (h v)) ?_
    refine hoare_decCall (funRet_true _) fun _ _ _ _ _ _ _ _ => ?_
    refine hoare_seq hoare_failIf_noRet (fun _ _ _ _ _ h v hv => absurd hv (h v)) ?_
    refine hoare_seq hoare_failIf_noRet (fun _ _ _ _ _ h v hv => absurd hv (h v)) ?_
    refine hoare_seq (R := fun r _ => ∀ v, r ≠ some (.returned v))
      (hoare_callD (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ hw => by cases hw)
      (fun _ _ _ _ _ h v hv => absurd hv (h v)) (hoare_listRet_notStr _ _ _)

private theorem riLongTail_str_cost {k : Nat} {B : BitVec 64} (hB : (B - BitVec.ofNat 64 k).toNat ≤ 8) :
    Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "b") = some (.val (.word B)))
      (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw k]) (riLongTail riLongStrRet))
      (1 + (1 + Rlp.rrlP + 2)) := by
  refine Inv.costP_dec fun s _ hb v hv _ => ?_
  rw [ev_sub2 (ev_lw hb) (ev_cw s k)] at hv; cases hv
  unfold riLongTail
  have hf1 : Cost σ guestCtx (failIf (lenM1Lt (lv (nm "ll"))) 3) 1 := by
    unfold failIf
    exact (cost_ite (cost_call (Bh := 0) cRlpFail
      (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "ll") = some (.val (.word (B - BitVec.ofNat 64 k))))
    (Inv.costP_of_cost hf1) ?_ ?_
  · refine hoare_post (hoare_guard (funRet_rlp_fail guestCtx_code)) fun _ t _ _ ⟨_, ht, _⟩ _ => ?_
    rw [ht]; exact lk_set_self _ _ _
  · refine Band.costP_decCall (Pre := Rlp.RrlPre) Rlp.rrl_callee ?_ (funSpec_true _) ?_
    · intro t _ hll vs hvs _
      obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, h2, -⟩ := evs_cons_inv h1
      rw [ev_lw hll] at h2; cases h2
      exact ⟨_, rfl, hB⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      have hfail : ∀ c m, Cost σ guestCtx (failIf c m) 1 := fun c m =>
        (cost_ite (cost_call (Bh := 0) cRlpFail
          (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
      exact (Inv.costP_of_cost (cost_seq (hfail _ _) (cost_seq (hfail _ _) (cost_return _)))).mono (by omega)

theorem ri_callee_hspanR : CalleeCostR σ guestCtx (nm "rlp_item") LenHspan bRiOfRes := by
  intro vs body callee rs hl s0 hs0 hloc ⟨P, L, hvs, hL⟩ hgood
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_item (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  unfold riBody at hgood ⊢
  refine ri_failIf_seqR (P := fun s => s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      s.locals.lookup (nm "len") = some (.val (.word L)) ∧ L.toNat ≤ Hspan)
    (R := fun s => s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      s.locals.lookup (nm "len") = some (.val (.word L)) ∧ 1 ≤ L.toNat ∧ L.toNat ≤ Hspan)
    (funRet_rlp_fail guestCtx_code) ?_ ?_ s0 hs0
    ⟨by rw [hloc]; exact hA, by rw [hloc]; exact hB, hL⟩ hgood
  · intro s ⟨hp, hl', hL'⟩ hc0
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
    rw [ev_lw hl'] at ha; rw [ev_cw] at hb; cases ha; cases hb
    have hL0 := equal_false hab
    have : L.toNat ≠ 0 := fun h => hL0 (BitVec.eq_of_toNat_eq (by simpa using h))
    exact ⟨hp, hl', by omega, hL'⟩
  · intro s hs ⟨hp, hl', hL1, hL'⟩ hg
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "b") .one (.loadByte (lv (nm "p"))) _)]
    dsimp only
    split
    · intro _; dsimp only; omega
    · rename_i v hv
      split
      · rename_i hsh
        intro hg
        obtain ⟨_, -, byte, -, rfl⟩ := Inv.ev_loadByte_inv (show ev s (.loadByte (lv (nm "p"))) = some v from hv)
        have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
          have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
        generalize BitVec.ofNat 64 byte.toNat = Bb at h256 hg
        let S0 : State σ → Prop := fun t => t.locals.lookup (nm "b") = some (.val (.word Bb)) ∧
          t.locals.lookup (nm "len") = some (.val (.word L)) ∧ t.locals.lookup (nm "p") = some (.val (.word P))
        have hS0 : S0 (setVarHOLFinite (nm "b") (.val (.word Bb)) s) :=
          ⟨lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hl',
            by rw [lk_set_ne _ _ (by decide)]; exact hp⟩
        have hctx : InCtx (setVarHOLFinite (nm "b") (.val (.word Bb)) s) guestCtx := hs
        have hShort : Cost σ guestCtx riShort 2 := by
          unfold riShort failIf
          have hf : ∀ c m, Cost σ guestCtx (.ite c (callD (nm "rlp_fail") [cw m]) .skip) 1 := fun c m =>
            (cost_ite (cost_call (Bh := 0) cRlpFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
          exact (cost_dec (cost_seq (hf _ _) (cost_seq (cost_ite (hf _ _) cost_skip) (cost_return _)))).mono (by omega)
        refine ri_brSeqR (P := S0) (R := S0)
          (Rlp.endsRet_sound _ _ (by decide_cbv))
          (Inv.costP_of_cost (cost_return _)) (by unfold bRiStr; omega) (fun t ht _ => ht) ?_
          (setVarHOLFinite (nm "b") (.val (.word Bb)) s) hctx hS0 hg
        refine ri_brSeqR (R := fun t => S0 t ∧ 183 < Bb.toNat)
          (Rlp.endsRet_sound _ _ (by decide_cbv))
          (Inv.costP_of_cost hShort) (by unfold bRiStr; omega) ?_ ?_
        · intro t ht hc0
          obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
          rw [ev_cw] at ha; rw [ev_lw ht.1] at hb; cases ha; cases hb
          exact ⟨ht, by have := notLower_false_lt hab; simpa using this⟩
        refine ri_brSeqR (R := fun t => S0 t ∧ 191 < Bb.toNat) (Ba := 1 + (1 + Rlp.rrlP + 2))
          (Rlp.endsRet_sound _ _ (by decide_cbv)) ?_ (by unfold bRiStr; omega) ?_ ?_
        · intro t ht ⟨⟨hS, h183⟩, w, hw, hw0⟩
          obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
          rw [ev_cw] at ha; rw [ev_lw hS.1] at hb; cases ha; cases hb
          have h191 : Bb.toNat ≤ 191 := by have := notLower_true_le hab; simpa using this
          exact riLongTail_str_cost (k := 183) (B := Bb)
            (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hS.1
        · intro t ⟨hS, _⟩ hc0
          obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
          rw [ev_cw] at ha; rw [ev_lw hS.1] at hb; cases ha; cases hb
          exact ⟨hS, by have := notLower_false_lt hab; simpa using this⟩
        · -- Branches 4 & 5 (`b > 191`): NEVER return string (`isRiStrRes = false`), so `bRiOfRes = bRiHspan`!
          intro t ht ⟨hS, h191⟩ hg'
          have hns := not_isRiStr_of_list (hoare_pre hoare_riListTail_notStr (fun _ _ _ => trivial)) hg' ht
          unfold bRiOfRes
          rw [hns]
          simp only [Bool.false_eq_true, ↓reduceIte]
          have h45 : Inv.CostP σ guestCtx (fun u => S0 u ∧ 191 < Bb.toNat)
              (.seq (.ite (.cmp .notLower (cw 247) (lv (nm "b"))) riShortList .skip)
                (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw 247]) (riLongTail riLongListRet)))
              (max (1 + (1 + bLcHspan)) (1 + (1 + Rlp.rrlP + (1 + (1 + (1 + bLcHspan + 0)))))) := by
            refine costP_brSeq (R := fun u => S0 u ∧ 247 < Bb.toNat)
              (Rlp.endsRet_sound _ _ (by decide_cbv)) ?_ ?_ ?_
            · unfold riShortList
              refine Inv.costP_dec fun u _ ⟨⟨hSu, _⟩, _⟩ vn hvn _ => ?_
              rw [ev_sub2 (ev_lw hSu.1) (ev_cw u 192)] at hvn; cases hvn
              set N := Bb - BitVec.ofNat 64 192
              refine costP_failIf_seq (funRet_rlp_fail guestCtx_code)
                (R := fun w => w.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ Hspan) ?_ ?_
              · intro w hw hc0
                subst hw
                obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
                have hl1 : (setVarHOLFinite (nm "n") (.val (.word N)) u).locals.lookup (nm "len") = some (.val (.word L)) := by
                  rw [lk_set_ne _ _ (by decide)]; exact hSu.2.1
                rw [ev_sub2 (ev_lw hl1) (ev_cw _ 1)] at ha; rw [ev_lw (lk_set_self _ _ _)] at hb
                cases ha; cases hb
                have hle := lower_false_le hab
                have hLm1 : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
                  rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
                exact ⟨lk_set_self _ _ _, by omega⟩
              · refine (Inv.costP_seq (R := fun _ => True)
                  (Inv.costP_callD lc_callee_hspan ?_) (fun _ _ _ _ _ => trivial)
                  (Inv.costP_of_cost (cost_return _))).mono (by omega)
                intro w _ ⟨hn, hN⟩ vs' hvs' _
                obtain ⟨a1, r1, rfl, ha1, h1⟩ := evs_cons_inv hvs'
                obtain ⟨a2, r2, rfl, ha2, h2⟩ := evs_cons_inv h1
                rw [evs_nil] at h2; cases h2
                obtain ⟨x1, y1, -, -, rfl⟩ := Inv.ev_add2_inv ha1
                rw [ev_lw hn] at ha2; cases ha2
                exact ⟨x1 + y1, N, rfl, hN⟩
            · intro u ⟨hSu, _⟩ hc0
              obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
              rw [ev_cw] at ha; rw [ev_lw hSu.1] at hb; cases ha; cases hb
              exact ⟨hSu, by have := notLower_false_lt hab; simpa using this⟩
            · refine Inv.costP_dec fun u _ ⟨hSu, h247⟩ vll hvll _ => ?_
              rw [ev_sub2 (ev_lw hSu.1) (ev_cw u 247)] at hvll; cases hvll
              set Ll := Bb - BitVec.ofNat 64 247
              have hLl8 : Ll.toNat ≤ 8 := by
                rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
              unfold riLongTail
              refine costP_failIf_seq (funRet_rlp_fail guestCtx_code)
                (R := fun w => w.locals.lookup (nm "ll") = some (.val (.word Ll)) ∧
                  w.locals.lookup (nm "len") = some (.val (.word L)) ∧ Ll.toNat ≤ L.toNat - 1) ?_ ?_
              · intro w hw hc0
                subst hw
                have hl1 : (setVarHOLFinite (nm "ll") (.val (.word Ll)) u).locals.lookup (nm "len") = some (.val (.word L)) := by
                  rw [lk_set_ne _ _ (by decide)]; exact hSu.2.1
                obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
                rw [ev_sub2 (ev_lw hl1) (ev_cw _ 1)] at ha; rw [ev_lw (lk_set_self _ _ _)] at hb
                cases ha; cases hb
                have hle := lower_false_le hab
                have hLm1 : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
                  rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
                exact ⟨lk_set_self _ _ _, hl1, by omega⟩
              · refine Band.costP_decCall (Pre := Rlp.RrlPre) Rlp.rrl_callee ?_ (funSpec_true _) ?_
                · rintro w _ ⟨hll, -, -⟩ vs' hvs' _
                  obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
                  obtain ⟨a2, r2, rfl, h2, -⟩ := evs_cons_inv h1
                  rw [ev_lw hll] at h2; cases h2
                  exact ⟨_, rfl, hLl8⟩
                · intro w _ ⟨hll, hlen, hLlL⟩ _ _ _ vn st _ _ _
                  let u1 := setVarHOLFinite (nm "n") vn { st with locals := w.locals }
                  have hn1 : u1.locals.lookup (nm "n") = some vn := lk_set_self _ _ _
                  have hll1 : u1.locals.lookup (nm "ll") = some (.val (.word Ll)) := by
                    rw [lk_set_ne _ _ (by decide)]; exact hll
                  have hlen1 : u1.locals.lookup (nm "len") = some (.val (.word L)) := by
                    rw [lk_set_ne _ _ (by decide)]; exact hlen
                  refine costP_failIf_seq (funRet_rlp_fail guestCtx_code) (R := fun z => z = u1)
                    (fun z hz _ => hz) ?_
                  refine costP_failIf_seq (funRet_rlp_fail guestCtx_code)
                    (R := fun z => ∃ N : BitVec 64, z.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ Hspan) ?_ ?_
                  · intro z hz hc0
                    subst hz
                    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
                    rw [ev_sub2 (ev_sub2 (ev_lw hlen1) (ev_cw _ 1)) (ev_lw hll1)] at ha
                    rw [ev_lv, hn1] at hb; cases ha; cases hb
                    have hle := lower_false_le hab
                    have hLm1 : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
                      rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
                    have hsub : (L - BitVec.ofNat 64 1 - Ll).toNat = L.toNat - 1 - Ll.toNat := by
                      rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; omega), hLm1]
                    exact ⟨b, hn1, by omega⟩
                  · unfold riLongListRet
                    refine Inv.costP_seq (R := fun _ => True)
                      (Inv.costP_callD lc_callee_hspan ?_) (fun _ _ _ _ _ => trivial)
                      (Inv.costP_of_cost (cost_return _))
                    intro z _ ⟨N, hn, hN⟩ vs' hvs' _
                    obtain ⟨a1, r1, rfl, ha1, h1⟩ := evs_cons_inv hvs'
                    obtain ⟨a2, r2, rfl, ha2, h2⟩ := evs_cons_inv h1
                    rw [evs_nil] at h2; cases h2
                    obtain ⟨x1, y1, z1, -, -, -, rfl⟩ := Inv.ev_add3_inv ha1
                    rw [ev_lw hn] at ha2; cases ha2
                    exact ⟨x1 + (y1 + z1), N, rfl, hN⟩
          have hc45 := h45 t ht ⟨hS, h191⟩ hg'
          have hle : max (1 + (1 + bLcHspan)) (1 + (1 + Rlp.rrlP + (1 + (1 + (1 + bLcHspan + 0))))) ≤ bRiHspan - 1 := by
            unfold bRiHspan; omega
          omega
      · intro _; dsimp only; omega

/-- Result-dependent `decCall` rule: caller supplies continuation bound `Bk v` per return value `v`. -/
theorem costP_decCallR {P : State σ → Prop} {rn : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf : Option (PanSemResultExact 64) → Nat}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bk : ValueHOL 64 → Nat} {B : Nat}
    (hf : CalleeCostR σ guestCtx f Pre Bf)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hspec : FunSpec σ guestCtx f R)
    (hk : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st → InCtx st guestCtx →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k (Bk v))
    (hRet : ∀ v, 1 + Bf (some (.returned v)) + Bk v ≤ B)
    (hOther : ∀ r, (∀ v, r ≠ some (.returned v)) → 1 + Bf r ≤ B) :
    Inv.CostP σ guestCtx P (.decCall rn sh f args k) B := by
  intro s hs hP hgood
  revert hgood
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k)]
  dsimp only
  split
  · intro _; dsimp only; omega
  · rename_i vs hevs
    rw [hs.1]
    split
    · intro _; dsimp only; omega
    · rename_i body callee rs hlkX
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        set st0 := callEntryStateHOLFinite s callee with hst0
        have hst0_ctx : InCtx st0 guestCtx := hs
        have hst0_clk : st0.clock + 1 = s.clock := by
          simp only [hst0, callEntryStateHOLFinite]; omega
        have hpre0 : Pre vs st0 := hpre s hs hP vs hevs callee
        cases hr : evaluateHOLFiniteState st0 body with
        | mk res st1 =>
          dsimp only
          cases res with
          | none =>
            dsimp only; intro hg
            have hc1 := hf vs body callee rs hlkX st0 hst0_ctx rfl hpre0 (by rw [hr]; simp [Good])
            rw [hr] at hc1; have ho := hOther none (fun _ h => by cases h); dsimp only at hc1 ⊢; omega
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hg
                have hc1 := hf vs body callee rs hlkX st0 hst0_ctx rfl hpre0 (by rw [hr]; simp [Good])
                rw [hr] at hc1
                have hst1_ctx : InCtx st1 guestCtx := by
                  have := inCtx_eval hst0_ctx body; rw [hr] at this; exact this
                have hR : R vs st0 (.returned v) st1 := by
                  have := hspec vs body callee rs hlkX st0 hst0_ctx rfl (.returned v) (by rw [hr])
                  rw [hr] at this; exact this
                have hsh' : shapeEqHOL (shapeOfHOLExact v) sh = true :=
                  ((Bool.and_eq_true _ _).mp hsh).1
                have hc2 := hk s hs hP vs hevs callee v st1 hR hst1_ctx hsh'
                  (setVarHOLFinite rn v { st1 with locals := s.locals }) hst1_ctx rfl hg
                have hle := hRet v
                simp only [setVarHOLFinite] at hc2 ⊢
                dsimp only at hc1 hc2 ⊢; omega
              · intro hg
                have hc1 := hf vs body callee rs hlkX st0 hst0_ctx rfl hpre0 (by rw [hr]; simp [Good])
                rw [hr] at hc1; have hle := hRet v; dsimp only at hc1 ⊢; omega
            | «break» | «continue» | error =>
              dsimp only; intro hg; exact absurd rfl hg.2
            | timeOut =>
              dsimp only; intro hg; exact absurd rfl hg.1
            | exception e ev' =>
              dsimp only; intro hg
              have hc1 := hf vs body callee rs hlkX st0 hst0_ctx rfl hpre0 (by rw [hr]; exact hg)
              rw [hr] at hc1; have ho := hOther (some (.exception e ev')) (fun _ h => by cases h)
              simp only [emptyLocalsHOLFinite] at ⊢; dsimp only at hc1 ⊢; omega
            | finalFfi e =>
              dsimp only; intro hg
              have hc1 := hf vs body callee rs hlkX st0 hst0_ctx rfl hpre0 (by rw [hr]; exact hg)
              rw [hr] at hc1; have ho := hOther (some (.finalFfi e)) (fun _ h => by cases h)
              simp only [emptyLocalsHOLFinite] at ⊢; dsimp only at hc1 ⊢; omega

theorem ri_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_item") LenHspan bRiHspan := by
  intro vs body callee rs hl s hs ⟨hloc, hpre⟩ hg
  have h1 := ri_callee_hspanR vs body callee rs hl s hs hloc hpre hg
  have hle : bRiOfRes (evaluateHOLFiniteState s body).1 ≤ bRiHspan := by
    unfold bRiOfRes; split; exact bRiStr_le_hspan; exact le_rfl
  omega

def bRdfHspan : Nat := 1 + bRiHspan + (1 + 0)

theorem rdf_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_decode_fully") LenHspan bRdfHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_decode_fully (by decide) hl
  unfold rdfBody bRdfHspan
  refine Band.costP_decCall ri_callee_hspan ?_ (funSpec_true _) ?_
  · rintro s _ ⟨hloc, P, L, hvs, hL⟩ vs' hvs' _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    rw [evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (by rw [ev_lv, hloc]; exact hB) evs_nil)] at hvs'
    cases hvs'
    exact ⟨P, L, rfl, hL⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    have hf : Cost σ guestCtx (failIf (.cmp .notEqual (.rfield 3 (lv (nm "it"))) (lv (nm "len"))) 6) 1 := by
      unfold failIf
      exact (cost_ite (cost_call (Bh := 0) cRlpFail
        (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
    exact Inv.costP_of_cost (cost_seq hf (cost_return _))

/-! ## 3. `rlp_list_to_slices(P, L)` under `SlPreOrd` -/

def SlPreOrd (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ P N : BitVec 64, vs = [.val (.word P), .val (.word N)] ∧ heapBase ≤ P.toNat ∧
    ∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered ∧ P.toNat + N.toNat ≤ p.hp

def bSlHspan : Nat := 1 + bLcHspan + (1 + 2 + ((Hspan / 16 + 1) * ((1 + Rlp.HdrFast.ituPFast + 0) + 1) + 0))

theorem sl_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_list_to_slices") SlPreOrd bSlHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_list_to_slices (by decide) hl
  unfold slBody bSlHspan
  refine Band.costP_decCall lc_callee_hspan ?_
    ((freshFoot_rlp_list_count guestCtx_code).and (funSpec_rlp_list_count_parsed guestCtx_code)) ?_
  · rintro s _ ⟨hloc, P, N, hvs, hP, p, hp, hord, hPN⟩ vs' hvs' _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    rw [evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (by rw [ev_lv, hloc]; exact hB) evs_nil)] at hvs'
    cases hvs'
    have hhp := hord.2.1
    exact ⟨P, N, rfl, by unfold Hspan; omega⟩
  · rintro s _ ⟨hloc, P, N, hvs, hP, p, hp, hord, hPN⟩ vs' hvs' callee' v st ⟨hR1, hR2⟩ _ _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    rw [evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (by rw [ev_lv, hloc]; exact hB) evs_nil)] at hvs'
    cases hvs'
    obtain ⟨C, rfl, hpar⟩ := hR2 _ rfl p ((Band.ptrsOf_glob rfl).trans hp) hord P N rfl hP hPN
    obtain ⟨q, hq, hordq, -, -, -⟩ := hR1 _ rfl p ((Band.ptrsOf_glob rfl).trans hp) hord trivial
    have hCN : C.toNat ≤ Hspan := by
      have := parsed_le hpar
      have := hord.2.1
      unfold Hspan; omega
    have hqhp : ∃ P0 : BitVec 64, st.globals.lookup Inv.hpN = some (.val (.word P0)) ∧
        heapBase ≤ P0.toNat ∧ P0.toNat ≤ heapEnd := by
      unfold ptrsOf at hq
      cases hgh : MemSafe.gword st MemSafe.gHeap with
      | none => simp [hgh] at hq
      | some wh =>
        cases hgf : MemSafe.gword st MemSafe.gFrame with
        | none => simp [hgh, hgf] at hq
        | some wf =>
          cases hgs : MemSafe.gword st MemSafe.gScratch with
          | none => simp [hgh, hgf, hgs] at hq
          | some ws =>
            simp [hgh, hgf, hgs] at hq
            have hwp : wh.toNat = q.hp := by rw [← hq]
            refine ⟨wh, ?_, by rw [hwp]; exact hordq.1, by rw [hwp]; exact hordq.2.1⟩
            unfold MemSafe.gword at hgh
            cases hlk : st.globals.lookup Inv.hpN with
            | none => simp [Inv.hpN, MemSafe.gHeap] at hgh hlk; rw [hlk] at hgh; simp at hgh
            | some vv =>
              cases vv with
              | val wl =>
                cases wl with
                | word wv =>
                  have : st.globals.lookup MemSafe.gHeap = some (.val (.word wv)) := hlk
                  rw [this] at hgh; simp only [Option.some.injEq] at hgh; rw [← hgh]
              | rStruct _ =>
                have : st.globals.lookup MemSafe.gHeap = _ := hlk
                rw [this] at hgh; simp at hgh
              | nStruct _ =>
                have : st.globals.lookup MemSafe.gHeap = _ := hlk
                rw [this] at hgh; simp at hgh
    obtain ⟨P0, hP0, hP0lo, hP0hi⟩ := hqhp
    refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cAlloc)
      (fun _ _ _ _ _ _ => trivial) (Inv.funSpec_alloc guestCtx_code) ?_
    rintro s1 _ rfl vs1 hvs1 callee1 va st2 hAlloc _ _
    have hmul : ev (setVarHOLFinite (nm "count") (.val (.word C)) { st with locals := s.locals })
        (.panop .mul [lv (nm "count"), cw 16]) = some (.val (.word (C * BitVec.ofNat 64 16))) :=
      ev_mul2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 16)
    rw [evs_cons hmul evs_nil] at hvs1; cases hvs1
    obtain ⟨N1, P0', _, hN1eq, hP0', _, _, _, _, hN1le, _, _⟩ := hAlloc va rfl
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hN1eq
    subst hN1eq
    change st.globals.lookup Inv.hpN = some (.val (.word P0')) at hP0'
    rw [hP0] at hP0'; cases hP0'
    have hC16 : C.toNat ≤ Hspan / 16 := by
      have hhe : (BitVec.ofNat 64 Inv.heapEnd - P0).toNat = heapEnd - P0.toNat := by
        rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def, BitVec.toNat_ofNat]; unfold Inv.heapEnd heapEnd at *; omega)]
        rw [BitVec.toNat_ofNat]; unfold Inv.heapEnd heapEnd at *; omega
      have hmuln : (C * BitVec.ofNat 64 16).toNat = C.toNat * 16 := by
        rw [BitVec.toNat_mul, BitVec.toNat_ofNat]; unfold Hspan heapEnd heapBase at hCN; omega
      unfold Hspan at *; omega
    refine Inv.costP_dec fun s2 _ hs2 vi hvi _ => ?_
    subst hs2; rw [ev_cw] at hvi; cases hvi
    refine Inv.costP_dec fun s3 _ hs3 vo hvo _ => ?_
    subst hs3; rw [ev_cw] at hvo; cases hvo
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    let LoopI : State σ → Prop := fun t =>
      t.locals.lookup (nm "count") = some (.val (.word C)) ∧
      ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ C.toNat
    let mu : State σ → Nat := fun t => C.toNat - (wl t (nm "i")).toNat
    have hBodyCost : Cost σ guestCtx slLoopBody (1 + Rlp.HdrFast.ituPFast + 0) := by
      unfold slLoopBody
      exact (cost_decCall cItu
        (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _)
          (cost_assign _ _ _))))).mono (by omega)
    have hStep : ∀ k, Hoare σ guestCtx (fun t => LoopI t ∧ CondTrue t slCond ∧ mu t = k) slLoopBody
        (fun r t => r = none ∨ r = some .continue → LoopI t ∧ mu t < k) := by
      intro k t _ ⟨⟨hcC, I, hiI, hIC⟩, hc, hk⟩
      have hIlt := cond_lt (ev_lw hiI) (ev_lw hcC) hc
      refine (?_ : Hoare σ guestCtx (fun u => u = t) slLoopBody
        (fun r u => r = none ∨ r = some .continue → LoopI u ∧ mu u < k)) t ‹_› rfl
      unfold slLoopBody
      refine hoare_decCallS (funSpec_true _) fun u _ hu _ _ _ v' st' _ _ _ => ?_
      subst u
      let u1 := setVarHOLFinite (nm "total") v' { st' with locals := t.locals }
      have hC1 : u1.locals.lookup (nm "count") = some (.val (.word C)) := by
        rw [lk_set_ne _ _ (by decide)]; exact hcC
      have hI1 : u1.locals.lookup (nm "i") = some (.val (.word I)) := by
        rw [lk_set_ne _ _ (by decide)]; exact hiI
      refine hoare_conseq (P := fun w => w.locals = u1.locals)
        (Q := fun r w => r = none ∨ r = some .continue → LoopI w ∧ mu w < k) ?_
        (fun _ _ h => by subst h; rfl) (fun r w _ _ h hr => ?_)
      · refine hoare_seq_none (R' := fun w => w.locals = u1.locals) (hoare_store fun w _ hw _ _ _ _ _ _ => ⟨rfl, hw⟩) ?_
        refine hoare_seq_none (R' := fun w => w.locals = u1.locals) (hoare_store fun w _ hw _ _ _ _ _ _ => ⟨rfl, hw⟩) ?_
        refine hoare_seq_none (R' := fun w => w.locals.lookup (nm "count") = some (.val (.word C)) ∧
            w.locals.lookup (nm "i") = some (.val (.word I)))
          (hoare_assign fun w _ hw v'' _ _ => ⟨rfl, ?_, ?_⟩) ?_
        · rw [lk_set_ne _ _ (by decide), hw]; exact hC1
        · rw [lk_set_ne _ _ (by decide), hw]; exact hI1
        · refine hoare_assign fun w _ ⟨hcw, hiw⟩ v'' hv'' _ _ => ?_
          rw [ev_add2 (ev_lw hiw) (ev_cw _ 1)] at hv''; cases hv''
          have hI1n : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
            rw [BitVec.toNat_add, BitVec.toNat_ofNat]; have := C.isLt; omega
          refine ⟨⟨by rw [lk_set_ne _ _ (by decide)]; exact hcw,
            I + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩, ?_⟩
          unfold mu at hk ⊢
          rw [wl_of (lk_set_self _ _ _), hI1n]
          rw [wl_of hiI] at hk
          omega
      · obtain ⟨⟨hcw, I', hiw, hIC'⟩, hmu⟩ := h hr
        refine ⟨⟨by rw [lookup_resVarEq_ne _ _ (by decide)]; exact hcw,
          I', by rw [lookup_resVarEq_ne _ _ (by decide)]; exact hiw, hIC'⟩, ?_⟩
        unfold mu at hmu ⊢
        have hiw' : ({ w with locals := w.locals.resVarEq (nm "total", t.locals.lookup (nm "total")) }).locals.lookup (nm "i") =
            some (.val (.word I')) := by
          rw [lookup_resVarEq_ne _ _ (by decide)]; exact hiw
        rw [wl_of hiw']
        rwa [wl_of hiw] at hmu
    refine Inv.CostP.pre (Inv.costP_while mu (Hspan / 16) (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost hBodyCost)
      (fun t ht ⟨hI, hc⟩ hg hr => (hStep (mu t) t ht ⟨hI, hc, rfl⟩ hg hr).1)
      (fun t _ ⟨_, _, _, _⟩ _ => by unfold mu; omega)
      (fun k t ht h hg hr => (hStep k t ht h hg hr).2)) ?_
    rintro u _ rfl
    refine ⟨?_, BitVec.ofNat 64 0, ?_, Nat.zero_le _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]
      exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _

/-! ## 4. `_decode_step` under `DecPreSOrd H` -/

def DecPreSOrd (H : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  DecPreS H vs s ∧ MemSafe.AllocOK s

def bCompact : Nat := Rlp.HdrFast.bCompactHspan
def bNodeBr : Nat := Rlp.HdrFast.bNodeBrFast
def bDsExtCont : Nat := 1 + (1 + bCompact + (max (1 + bRiHspan + (1 + (1 + 3 + 0))) 0 + (1 + (1 + 2 + 0))))
def bDsExt : Nat := max (1 + bRiHspan + 1) (1 + bRiStr + bDsExtCont)
def bDsBr : Nat := 1 + (1 + bNodeBr + (1 + 2 + 0))
def bDsHspan : Nat := (1 + bRdfHspan + 1) + (1 + (1 + bSlHspan + max bDsExt bDsBr))

private theorem endsRet_dsExt : Rlp.endsRet dsExt = true := by decide_cbv

private theorem cost_dsBr : Cost σ guestCtx dsBr bDsBr := by
  have hGuard : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  unfold dsBr dsBrRec stk bDsBr
  refine Cost.mono (cost_seq (hGuard _ _)
    (cost_decCall cNodeBr
      (cost_decCall cScrAlloc
        (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
          (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
            (cost_seq (cost_store _ _) (cost_return _))))))))))) ?_
  change 1 + (1 + bNodeBr + (1 + 2 + (0 + (0 + (0 + (0 + (0 + (0 + (0 + 0))))))))) ≤ 1 + (1 + bNodeBr + (1 + 2 + 0))
  omega

private theorem cost_dsExtTail : Cost σ guestCtx
    (.seq (.ite (.cmp .equal (.rfield 1 (lv (nm "cn"))) (cw 0)) (callD (nm "mpt_fail") [cw 7]) .skip)
      (.decCall (nm "rec") .one (nm "scratch_alloc") [cw 88] dsExtRec)) (1 + (1 + 2 + 0)) := by
  have hGuard : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  unfold dsExtRec stk
  refine Cost.mono (cost_seq (hGuard _ _)
    (cost_decCall cScrAlloc
      (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
        (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
          (cost_return _))))))))) ?_
  omega

private theorem cost_dsLeaf : Cost σ guestCtx dsLeaf (1 + (1 + 3 + 0)) := by
  have hGuard : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  unfold dsLeaf stk
  refine Cost.mono (cost_seq (hGuard _ _)
    (cost_decCall cNodeLeaf
      (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _))))) ?_
  omega

theorem ds_callee_hspan (H : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "_decode_step") (DecPreSOrd H) bDsHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, Cc, rfl, hsA, hsB, hsC, hA, hB, hCc⟩ :=
    lookupCode_three code_decode_step (by decide) (by decide) (by decide) hl
  unfold dsBody bDsHspan
  have hMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 := cMptFail
  have hGuard : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  refine Inv.costP_dec fun s _ ⟨hloc, ⟨_, P, N, hvs, hPb, hPN, p0, hp0, hHp⟩, ⟨p1, hp1, hord⟩⟩ vit hvit _ => ?_
  rw [hp0] at hp1; cases hp1
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨-, rfl, rfl⟩ := hvs
  rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0)
    (evs_cons (ev_cw _ 0) evs_nil))))] at hvit
  cases hvit
  refine Inv.costP_dec fun s1 _ hs1 ve hve _ => ?_
  subst hs1; rw [ev_cw] at hve; cases hve
  set s2 := setVarHOLFinite (nm "e") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "it") (.rStruct [.val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)),
      .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0))]) s)
  have hit2 : s2.locals.lookup (nm "it") = some (.rStruct [.val (.word (BitVec.ofNat 64 0)),
      .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)),
      .val (.word (BitVec.ofNat 64 0))]) := by
    rw [lk_set_ne _ _ (by decide), lk_set_self]
  have hpl2 : s2.locals.lookup (nm "p") = some (.val (.word P)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hB
  have hnl2 : s2.locals.lookup (nm "n") = some (.val (.word N)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hCc
  have hp2 : ptrsOf s2 = some p0 := (Band.ptrsOf_glob rfl).trans hp0
  have hphe : p0.hp ≤ heapEnd := hord.2.1
  let J1 : State σ → Prop := fun t =>
    ∃ (q : Ptrs) (i0 i1 i2 i3 : BitVec 64), ptrsOf t = some q ∧ q.Ordered ∧ p0.Mono q ∧
      t.locals.lookup (nm "it") = some (wv [i0, i1, i2, i3]) ∧
      P.toNat ≤ i1.toNat ∧ i1.toNat + i2.toNat ≤ P.toNat + N.toNat
  -- 1. `dsCall`: `rlp_decode_fully(p, n)`
  refine Inv.costP_seq (R := J1) ?_ ?_ ?_
  · unfold dsCall
    refine Inv.costP_call (Bh := 1) rdf_callee_hspan ?_ ?_
    · rintro t _ rfl vs' hvs' _
      rw [evs_cons (ev_lw hpl2) (evs_cons (ev_lw hnl2) evs_nil)] at hvs'; cases hvs'
      exact ⟨P, N, rfl, by unfold Hspan; omega⟩
    · intro r hid hv hp hinfo
      simp only [Option.some.injEq, Prod.mk.injEq] at hinfo
      obtain ⟨-, -, -, rfl⟩ := hinfo
      exact (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)).mono (by omega)
  · unfold dsCall
    refine hoare_callH (freshFoot_rlp_decode_fully guestCtx_code) ?_ ?_
    · intro t _ ht vs' hvs' callee' v' st hR _
      subst ht
      refine ⟨fun h => absurd h (by simp), fun k x hkx hval => ?_⟩
      simp only [Option.some.injEq, Prod.mk.injEq] at hkx
      obtain ⟨rfl, rfl⟩ := hkx
      intro _
      rw [evs_cons (ev_lw hpl2) (evs_cons (ev_lw hnl2) evs_nil)] at hvs'; cases hvs'
      obtain ⟨q', hq', hord', hm', -, hQ⟩ := hR _ rfl p0 hp2 hord trivial
      have hsh := shape_valid hit2 hval
      simp only [shapeOf_rStruct, List.map, shapeOf_val] at hsh
      obtain ⟨ws, hwl, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh
      match ws, hwl with
      | [i0, i1, i2, i3], _ =>
        have hloc' := hQ P N i0 i1 i2 i3 rfl rfl (by unfold heapEnd at hphe; omega)
        exact ⟨q', i0, i1, i2, i3, (Band.ptrsOf_glob rfl).trans hq', hord', hm', lk_set_self _ _ _,
          hloc'.1, hloc'.2⟩
    · intro _ _ _ _ _ _ _ _ _ _
      exact hoare_callD (funSpec_of_funRet (funRet_mpt_fail guestCtx_code))
        fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim
  -- 2. `dsHead`
  have hDsHeadCost : Cost σ guestCtx dsHead 1 := by
    unfold dsHead
    exact (cost_ite (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h))) cost_skip).mono (by omega)
  refine Inv.costP_seq (R := J1) (Inv.costP_of_cost hDsHeadCost) ?_ ?_
  · unfold dsHead
    refine hoare_ite ?_ (hoare_skip fun _ _ ⟨hJ, _⟩ _ => hJ)
    refine hoare_seq (R := fun r _ => r = none → True) ?_ (fun _ _ _ hr _ _ hn => absurd hn hr) ?_
    · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h)
        (hoare_skip fun _ _ _ _ => trivial)
    · exact hoare_callD (funSpec_of_funRet (funRet_mpt_fail guestCtx_code))
        fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim
  -- 3. `sl = rlp_list_to_slices(it.1, it.2)`
  refine Band.costP_decCall sl_callee_hspan ?_ (freshFoot_rlp_list_to_slices guestCtx_code) ?_
  · rintro t _ ⟨q, i0, i1, i2, i3, hq, hordq, hmq, hit, hi1, hi2⟩ vs' hvs' _
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_rfield_w hit rfl] at hx1; cases hx1
    rw [ev_rfield_w hit rfl] at hx2; cases hx2
    have := hmq.1
    exact ⟨i1, i2, rfl, by omega, q, (Band.ptrsOf_glob rfl).trans hq, hordq, by omega⟩
  · rintro t _ ⟨q, i0, i1, i2, i3, hq, hordq, hmq, hit, hi1, hi2⟩ vs' hvs' _ vsl st hR _ hsh
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_rfield_w hit rfl] at hx1; cases hx1
    rw [ev_rfield_w hit rfl] at hx2; cases hx2
    have hmq1 := hmq.1
    obtain ⟨ps, hps, hordps, hmps, -, hSl⟩ := hR _ rfl q hq hordq
      ⟨i1, i2, rfl, by omega, q, hq, by omega⟩
    obtain ⟨ws, hwl, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
    match ws, hwl with
    | [Ar, K], _ =>
    obtain ⟨hAr1, hAr2, hslen⟩ := hSl Ar K rfl
    have hslen : SLen st.memory Ar K.toNat H := slen_of_sIn (hslen i1 i2 rfl) (by omega) (by omega)
    unfold dsSl
    refine Inv.costP_dec fun u _ hu va hva _ => ?_
    subst hu
    have hsl0 : (setVarHOLFinite (nm "sl") (wv [Ar, K]) { st with locals := t.locals }).locals.lookup (nm "sl") =
        some (wv [Ar, K]) := lk_set_self _ _ _
    rw [ev_rfield_w hsl0 rfl] at hva; cases hva
    set s1 := setVarHOLFinite (nm "arr") (.val (.word Ar))
      (setVarHOLFinite (nm "sl") (wv [Ar, K]) { st with locals := t.locals })
    have harr1 : s1.locals.lookup (nm "arr") = some (.val (.word Ar)) := lk_set_self _ _ _
    have hsl1 : s1.locals.lookup (nm "sl") = some (wv [Ar, K]) := by
      rw [lk_set_ne _ _ (by decide), lk_set_self]
    have hps1 : ptrsOf s1 = some ps := (Band.ptrsOf_glob rfl).trans hps
    refine costP_brSeq (R := fun _ => True)
      (Rlp.endsRet_sound _ _ endsRet_dsExt) ?_ (fun _ _ _ => trivial)
      (Inv.costP_of_cost cost_dsBr)
    -- `if sl.1 == 2 { dsExt }`
    intro u hu ⟨hu1, hc⟩
    subst hu1
    have hK : K = BitVec.ofNat 64 2 := eq_of_then (ev_rfield_w hsl1 rfl) hc
    have hK2 : K.toNat = 2 := by rw [hK]; rfl
    rw [hK2] at hAr2 hslen
    have hAb : heapBase ≤ Ar.toNat := by
      have := hord.1; have := hAr1 (by omega); omega
    have hpsh : ps.hp ≤ heapEnd := hordps.2.1
    have hHle : H ≤ heapEnd := by have := hmps.1; omega
    -- Now bound `dsExt` at `s1` using `ri_callee_hspanR` (`pi.0 == 0` → `bRiStr = 15`, else raises via `mpt_fail(4)`)!
    refine (?_ : Inv.CostP σ guestCtx (fun w => w = s1) dsExt bDsExt) s1 hu rfl
    unfold dsExt
    refine costP_decCallR ri_callee_hspanR (Bk := fun v => if isRiStrRes (some (.returned v)) then bDsExtCont else 1)
      ?_ (freshFoot_rlp_item guestCtx_code) ?_ ?_ ?_
    · rintro w _ rfl vs1 hvs1 _
      obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs1
      obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      obtain ⟨w1, -, -, rfl⟩ := ev_load_one hx1
      rw [ev_ldArr8 harr1 0 (by decide) _ hx2]
      obtain ⟨h0a, h0b⟩ := hslen 0 (by decide)
      exact ⟨rd s1.memory w1, rd s1.memory (Ar + BitVec.ofNat 64 (16 * 0 + 8)), rfl,
        by show (rd st.memory _).toNat ≤ Hspan; unfold Hspan; omega⟩
    · rintro w _ rfl vs1 hvs1 _ vpi st1 hR1 _ hsh1
      obtain ⟨x1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs1
      obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [ev_ldArr8 harr1 0 (by decide) _ hx2] at hR1
      obtain ⟨p1, hp1, hord1, hm1, hf1, hRi⟩ := hR1 _ rfl ps hps1 hordps trivial
      obtain ⟨ws1, hwl1, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh1
      match ws1, hwl1 with
      | [π0, π1, π2, π3], _ =>
      have hπ : π2.toNat ≤ (rd st.memory (Ar + BitVec.ofNat 64 (16 * 0 + 8))).toNat :=
        hRi x1 _ π0 π1 π2 π3 rfl rfl
      have hπH : π2.toNat ≤ Hspan := by
        obtain ⟨h0a, h0b⟩ := hslen 0 (by decide)
        unfold Hspan; omega
      have hπ60 : π2.toNat < 2 ^ 60 := by
        obtain ⟨h0a, h0b⟩ := hslen 0 (by decide)
        unfold heapEnd at hHle; omega
      set t1 := setVarHOLFinite (nm "pi") (wv [π0, π1, π2, π3]) { st1 with locals := s1.locals }
      have hpi1 : t1.locals.lookup (nm "pi") = some (wv [π0, π1, π2, π3]) := lk_set_self _ _ _
      have harr_t1 : t1.locals.lookup (nm "arr") = some (.val (.word Ar)) := by
        rw [lk_set_ne _ _ (by decide)]; exact harr1
      have hp1' : ptrsOf t1 = some p1 := (Band.ptrsOf_glob rfl).trans hp1
      unfold dsPi
      by_cases hπ0 : π0 = 0
      · subst hπ0
        have his : isRiStrRes (some (.returned (wv [0, π1, π2, π3]))) = true := rfl
        rw [if_pos his]
        unfold bDsExtCont
        refine Inv.costP_seq (R := fun w => w = t1) (Inv.costP_of_cost (hGuard _ _))
          (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
        -- `cn = compact_to_nibbles(pi.1, pi.2)` with `π2.toNat ≤ Hspan`!
        refine Band.costP_decCall Rlp.HdrFast.compact_callee_hspan ?_
          (freshFoot_compact_to_nibbles guestCtx_code) ?_
        · rintro w _ rfl vs2 hvs2 _
          obtain ⟨y1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
          obtain ⟨y2, r2, rfl, hy2, hr2⟩ := evs_cons_inv hr1
          rw [evs_nil] at hr2; cases hr2
          rw [ev_rfield_w hpi1 rfl] at hy2; cases hy2
          exact ⟨π2, rfl, hπH⟩
        rintro w _ rfl vs2 hvs2 _ vcn st2 hR2 _ _
        obtain ⟨y1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
        obtain ⟨y2, r2, rfl, hy2, hr2⟩ := evs_cons_inv hr1
        rw [evs_nil] at hr2; cases hr2
        rw [ev_rfield_w hpi1 rfl] at hy2; cases hy2
        obtain ⟨p2, hp2, hord2, hm2, hf2, -⟩ := hR2 _ rfl p1 hp1' hord1 ⟨y1, π2, rfl, hπ60⟩
        -- `arr[1].n` is still unchanged because `Ar + 24 ∈ [heapBase, ps.hp)` is allocated in `ps`!
        have hAr24_eq : st2.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)) = st.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)) := by
          have ha_alloc_ps : ps.Allocated (Ar + BitVec.ofNat 64 (16 * 1 + 8)).toNat := by
            left
            have e : (Ar + BitVec.ofNat 64 (16 * 1 + 8)).toNat = Ar.toNat + 24 :=
              toNat_add_lt (by unfold heapEnd at hpsh; omega)
            rw [e]; omega
          have ha_alloc_p1 : p1.Allocated (Ar + BitVec.ofNat 64 (16 * 1 + 8)).toNat := by
            obtain ⟨m1, m2, m3⟩ := hm1
            rcases ha_alloc_ps with ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩
            · exact Or.inl ⟨h1, by omega⟩
            · exact Or.inr (Or.inl ⟨h1, by omega⟩)
            · exact Or.inr (Or.inr ⟨by omega, h2⟩)
          have e2 : st2.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)) = st1.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)) := by
            by_contra hne; exact hf2 _ hne ha_alloc_p1
          have e1 : st1.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)) = st.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)) := by
            by_contra hne; exact hf1 _ hne ha_alloc_ps
          exact e2.trans e1
        set t2 := setVarHOLFinite (nm "cn") vcn { st2 with locals := t1.locals }
        have harr_t2 : t2.locals.lookup (nm "arr") = some (.val (.word Ar)) := by
          rw [lk_set_ne _ _ (by decide)]; exact harr_t1
        unfold dsCn
        refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
          (Inv.costP_of_cost cost_dsExtTail)
        refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
        refine Band.costP_decCall ri_callee_hspan ?_ (funSpec_true _) ?_
        · rintro w _ ⟨rfl, -⟩ vs3 hvs3 _
          obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs3
          obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
          rw [evs_nil] at hr2; cases hr2
          obtain ⟨w1, -, -, rfl⟩ := ev_load_one hx1
          rw [ev_ldArr8 harr_t2 1 (by decide) _ hx2]
          obtain ⟨h1a, h1b⟩ := hslen 1 (by decide)
          have hrd : rd t2.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)) = rd st.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)) :=
            rd_eq_of hAr24_eq
          rw [hrd]
          exact ⟨rd t2.memory w1, rd st.memory (Ar + BitVec.ofNat 64 (16 * 1 + 8)), rfl,
            by unfold Hspan; omega⟩
        · intro _ _ _ _ _ _ _ _ _ _ _
          exact Inv.costP_of_cost cost_dsLeaf
      · -- `π0 ≠ 0`: `if pi.0 != 0 { mpt_fail(4) }` IMMEDIATELY RAISES (cost `1`), skipping `compact_to_nibbles`!
        have his : isRiStrRes (some (.returned (wv [π0, π1, π2, π3]))) = false := by
          change (π0 == 0) = false; exact beq_false_of_ne hπ0
        rw [if_neg (by simp [his])]
        refine (costP_brSeq (R := fun _ => False) (B1 := 1) (B2 := 0)
          (hoare_callD (funSpec_of_funRet (funRet_mpt_fail guestCtx_code))
            fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim)
          (Inv.costP_of_cost ((cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)).mono (by omega)))
          ?_ (fun _ _ h => False.elim h)).mono (by omega)
        rintro w rfl hc0
        obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
        rw [ev_rfield_w hpi1 rfl] at ha; rw [ev_cw] at hb; cases ha; cases hb
        simp only [wordCmpHOL, Bool.not_eq_false', beq_iff_eq] at hab
        exact hπ0 hab
    · intro v
      unfold bRiOfRes bDsExt
      split <;> omega
    · intro r hr
      unfold bRiOfRes bDsExt
      have hne : isRiStrRes r = false := by
        cases r with
        | none => rfl
        | some r' =>
          cases r' with
          | returned v => exact absurd rfl (hr v)
          | _ => rfl
      rw [hne]; simp only [Bool.false_eq_true, ↓reduceIte]; omega

/-! ## 5. `_resolve_step` under `ResPreOrd` -/

def ResPreOrd (W : BitVec 64 → Nat → MemSafe.Mem → Prop) (H : Nat) (vs : List (ValueHOL 64))
    (s : State σ) : Prop :=
  ResPre W H vs s ∧ MemSafe.AllocOK s

def bNdbLookup23 : Nat := Wit.NdbFast.bNdbLookupFast
def bRsTailStr : Nat := max (max 0 0 + (max 1 0 + (1 + bNdbLookup23 + (max (1 + 3 + 0) 0 + 0)))) 0 + 0
def bRsHspan : Nat := max (1 + bRiHspan + 1) (1 + bRiStr + bRsTailStr)

/-- Generic result-dependent rule for `rn = f(args) catch eid(ev) { hprog }; tail`,
where `hprog` never returns normally (`r ≠ none`), also threading a `FunSpec` postcondition to `tail`. -/
private theorem costP_callCatchR {P : State σ → Prop} {rn eid ev : MlS} {f : MlS}
    {args : List (ExpHOL 64)} {hprog tail : ProgHOL 64}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf : Option (PanSemResultExact 64) → Nat}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bk : ValueHOL 64 → Nat} {Bh B : Nat}
    (hf : CalleeCostR σ guestCtx f Pre Bf)
    (hspec : FunSpec σ guestCtx f R)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hTail : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st →
      isValidValueHOLFinite s .local rn v = true →
      Inv.CostP σ guestCtx (fun u => u = setVarHOLFinite rn v { st with locals := s.locals }) tail (Bk v))
    (hHandler : Cost σ guestCtx hprog Bh)
    (hHandlerNoNorm : Hoare σ guestCtx (fun _ => True) hprog (fun r _ => r ≠ none))
    (hRet : ∀ v, 1 + Bf (some (.returned v)) + Bk v ≤ B)
    (hExc : ∀ id val, 1 + Bf (some (.exception id val)) + Bh ≤ B)
    (hOther : ∀ r, (∀ v, r ≠ some (.returned v)) → 1 + Bf r ≤ B) :
    Inv.CostP σ guestCtx P (.seq (.call (some (some (.local, rn), some (eid, ev, hprog))) f args) tail) B := by
  intro s hs hP hgood
  revert hgood
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.call _ f args) tail)]
  dsimp only
  cases hcall : evaluateHOLFiniteState s (.call (some (some (.local, rn), some (eid, ev, hprog))) f args) with
  | mk r1 t1 =>
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)] at hcall
    dsimp only at hcall
    split at hcall
    · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
      intro _; dsimp only; omega
    · rename_i vs hevs
      rw [hs.1] at hcall
      split at hcall
      · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
        intro _; dsimp only; omega
      · rename_i bdy cl rs' hlkX
        split at hcall
        · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
          intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          set st0 := callEntryStateHOLFinite s cl with hst0
          have hst0_ctx : InCtx st0 guestCtx := hs
          have hst0_clk : st0.clock + 1 = s.clock := by
            simp only [hst0, callEntryStateHOLFinite]; omega
          have hpre0 : Pre vs st0 := hpre s hs hP vs hevs cl
          cases hb : evaluateHOLFiniteState st0 bdy with
          | mk rb st1 =>
            rw [hb] at hcall
            cases rb with
            | none =>
              simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
              dsimp only; intro hg; exact absurd rfl hg.2
            | some r =>
              cases r with
              | returned v =>
                dsimp only at hcall
                split at hcall
                · split at hcall
                  · rename_i hval
                    simp only [setKvarHOLFinite, Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                    dsimp only; intro hg
                    have hc1 := hf vs bdy cl rs' hlkX st0 hst0_ctx rfl hpre0 (by rw [hb]; simp [Good])
                    rw [hb] at hc1
                    have hR : R vs st0 (.returned v) st1 := by
                      have := hspec vs bdy cl rs' hlkX st0 hst0_ctx rfl (.returned v) (by rw [hb])
                      rw [hb] at this; exact this
                    have hst1_ctx : InCtx st1 guestCtx := by
                      have := inCtx_eval hst0_ctx bdy; rw [hb] at this; exact this
                    have ht1_ctx : InCtx (setVarHOLFinite rn v { st1 with locals := s.locals }) guestCtx := hst1_ctx
                    have hc2 := hTail s hs hP vs hevs cl v st1 hR hval _ ht1_ctx rfl hg
                    have hle := hRet v
                    simp only [setVarHOLFinite] at hc2 ⊢
                    dsimp only at hc1 hc2 ⊢; omega
                  · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                    dsimp only; intro hg; exact absurd rfl hg.2
                · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                  dsimp only; intro hg; exact absurd rfl hg.2
              | exception eid' ev' =>
                dsimp only at hcall
                split at hcall
                · split at hcall
                  · split at hcall
                    · have hc1 := hf vs bdy cl rs' hlkX st0 hst0_ctx rfl hpre0 (by rw [hb]; simp [Good])
                      rw [hb] at hc1
                      have hst1_ctx : InCtx st1 guestCtx := by
                        have := inCtx_eval hst0_ctx bdy; rw [hb] at this; exact this
                      set u1 := setVarHOLFinite ev ev' { st1 with locals := s.locals }
                      cases hh : evaluateHOLFiniteState u1 hprog with
                      | mk rh th =>
                        rw [hh] at hcall; simp only [Prod.mk.injEq] at hcall
                        obtain ⟨rfl, rfl⟩ := hcall
                        cases rh with
                        | none =>
                          intro _
                          have hne := hHandlerNoNorm u1 hst1_ctx trivial (by rw [hh]; trivial)
                          rw [hh] at hne; exact absurd rfl hne
                        | some r' =>
                          dsimp only; intro hg
                          have hc2 := (hHandler u1 hst1_ctx (by rw [hh]; exact hg)).1
                          rw [hh] at hc2
                          have hle := hExc eid' ev'
                          simp only [u1, setVarHOLFinite] at hc2 ⊢
                          dsimp only at hc1 hc2 ⊢; omega
                    · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                      dsimp only; intro hg; exact absurd rfl hg.2
                  · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                    dsimp only; intro hg; exact absurd rfl hg.2
                · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                  dsimp only; intro hg
                  have hc1 := hf vs bdy cl rs' hlkX st0 hst0_ctx rfl hpre0 (by rw [hb]; exact hg)
                  rw [hb] at hc1
                  have hle := hExc eid' ev'
                  simp only [emptyLocalsHOLFinite] at ⊢; dsimp only at hc1 ⊢; omega
              | «break» | «continue» | error =>
                simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                dsimp only; intro hg; exact absurd rfl hg.2
              | timeOut =>
                simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                dsimp only; intro hg; exact absurd rfl hg.1
              | finalFfi e =>
                simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                dsimp only; intro hg
                have hc1 := hf vs bdy cl rs' hlkX st0 hst0_ctx rfl hpre0 (by rw [hb]; exact hg)
                rw [hb] at hc1
                have ho := hOther (some (.finalFfi e)) (fun _ h => by cases h)
                simp only [emptyLocalsHOLFinite] at ⊢; dsimp only at hc1 ⊢; omega

theorem rs_callee_hspan (H : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "_resolve_step") (ResPreOrd NdbW H) bRsHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, Cc, rfl, -, -, -, hA, hB, hCc⟩ :=
    lookupCode_three code_resolve_step (by decide) (by decide) (by decide) hl
  unfold rsBody
  have hMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 := cMptFail
  refine Inv.costP_dec fun s _ ⟨hloc, ⟨db, P, N, hvs, hPb, hPN, p0, hp0, hHp, hWm⟩, ⟨p1, hp1, hord⟩⟩ vit hvit _ => ?_
  rw [hp0] at hp1; cases hp1
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0)
    (evs_cons (ev_cw _ 0) evs_nil))))] at hvit
  cases hvit
  refine Inv.costP_dec fun s1 _ hs1 ve _ _ => ?_
  subst hs1
  have hphe : p0.hp ≤ heapEnd := hord.2.1
  have hHle : H ≤ heapEnd := Nat.le_trans hHp hphe
  have hdb2 : (setVarHOLFinite (nm "e") ve (setVarHOLFinite (nm "it") (.rStruct [.val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0))]) s)).locals.lookup (nm "db") = some (.val (.word db)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hA
  have hit2 : (setVarHOLFinite (nm "e") ve (setVarHOLFinite (nm "it") (.rStruct [.val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0))]) s)).locals.lookup (nm "it") =
      some (.rStruct [.val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0))]) := by
    rw [lk_set_ne _ _ (by decide), lk_set_self]
  have hp2 : ptrsOf (setVarHOLFinite (nm "e") ve (setVarHOLFinite (nm "it") (.rStruct [.val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0))]) s)) = some p0 :=
    (Band.ptrsOf_glob rfl).trans hp0
  have hHandlerCost : Cost σ guestCtx (callD (nm "mpt_fail") [cw 3]) 1 :=
    (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)).mono (by omega)
  have hHandlerNoNorm : Hoare σ guestCtx (fun _ => True) (callD (nm "mpt_fail") [cw 3]) (fun r _ => r ≠ none) :=
    hoare_callD (funSpec_of_funRet (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim
  unfold rsCall
  refine costP_callCatchR ri_callee_hspanR (freshFoot_rlp_item guestCtx_code)
    (Bk := fun v => if isRiStrRes (some (.returned v)) then bRsTailStr else 0)
    ?_ ?_ hHandlerCost hHandlerNoNorm ?_ ?_ ?_
  · rintro t _ rfl vs' hvs' _
    have hp2' : (setVarHOLFinite (nm "e") ve (setVarHOLFinite (nm "it") (.rStruct [.val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0))]) s)).locals.lookup (nm "p") = some (.val (.word P)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hB
    have hn2' : (setVarHOLFinite (nm "e") ve (setVarHOLFinite (nm "it") (.rStruct [.val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0))]) s)).locals.lookup (nm "n") = some (.val (.word N)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hCc
    rw [evs_cons (ev_lw hp2') (evs_cons (ev_lw hn2') evs_nil)] at hvs'; cases hvs'
    exact ⟨P, N, rfl, by unfold Hspan; omega⟩
  · rintro t _ rfl vs' hvs' callee' v st hR hval
    obtain ⟨-, -, -, -, hfresh, -⟩ := hR _ rfl p0 ((Band.ptrsOf_glob rfl).trans hp2) hord trivial
    have hWm_st : NdbW db H st.memory := by
      refine wFrame_ndbW db H s.memory st.memory hWm fun a ha1 ha2 => ?_
      by_contra hne
      exact hfresh a hne (Or.inl ⟨ha1, by omega⟩)
    have hsh := shape_valid hit2 hval
    simp only [shapeOf_rStruct, List.map, shapeOf_val] at hsh
    obtain ⟨ws, hwl, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh
    match ws, hwl with
    | [i0, i1, i2, i3], _ =>
    set u0 := setVarHOLFinite (nm "it") (wv [i0, i1, i2, i3]) { st with locals := (setVarHOLFinite (nm "e") ve (setVarHOLFinite (nm "it") (.rStruct [.val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0)), .val (.word (BitVec.ofNat 64 0))]) s)).locals }
    have hu0_db : u0.locals.lookup (nm "db") = some (.val (.word db)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hdb2
    have hu0_mem : u0.memory = st.memory := rfl
    have hu0_it : u0.locals.lookup (nm "it") = some (wv [i0, i1, i2, i3]) := lk_set_self _ _ _
    by_cases his : isRiStrRes (some (.returned (wv [i0, i1, i2, i3]))) = true
    · rw [if_pos his]
      have hG : Cost σ guestCtx (.ite (.cmp .notEqual (.rfield 2 (lv (nm "it"))) (cw 32))
          (callD (nm "mpt_fail") [cw 10]) .skip) (max 1 0) :=
        (cost_ite (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
      refine (Inv.costP_seq (Ba := bRsTailStr) (Bb := 0) (R := fun _ => True)
        (Inv.costP_ite (Ba := bRsTailStr) (Bb := 0) ?_ (Inv.costP_of_cost cost_skip))
        (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))).mono (by unfold bRsTailStr; omega)
      unfold rsStr rsNode bRsTailStr
      refine (Inv.costP_seq (Ba := max 0 0) (Bb := max 1 0 + (1 + bNdbLookup23 + (max (1 + 3 + 0) 0 + 0))) (R := fun u => u = u0)
        (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_).mono (by omega)
      · exact hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ ⟨⟨h, _⟩, _⟩ _ => h)
      refine (Inv.costP_seq (Ba := max 1 0) (Bb := 1 + bNdbLookup23 + (max (1 + 3 + 0) 0 + 0)) (R := fun u => u = u0)
        (Inv.costP_of_cost hG) ?_ ?_).mono (by omega)
      · exact hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ ⟨_, h, _⟩ _ => h
      refine (Band.costP_decCall (Bk := max (1 + 3 + 0) 0 + 0) (Wit.NdbFast.nodedb_lookup_callee_ndbW hHle) ?_ (funSpec_true _) ?_).mono (by unfold bNdbLookup23; omega)
      · rintro u _ rfl vs2 hvs2 _
        obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs2
        obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
        rw [evs_nil] at hr2; cases hr2
        rw [ev_lv, hu0_db] at hx1; cases hx1
        rw [ev_rfield_w hu0_it rfl] at hx2; cases hx2
        exact ⟨db, i1, rfl, by change NdbW db H u0.memory; rw [hu0_mem]; exact hWm_st⟩
      · intro _ _ _ _ _ _ _ _ _ _ _
        exact (Inv.costP_of_cost (cost_seq (cost_ite (cost_decCall cNodeHash (cost_return _)) cost_skip) (cost_return _))).mono (by omega)
    · rw [if_neg his]
      refine (Inv.costP_seq (R := fun _ => True)
        (Inv.costP_ite (Ba := 0) ?_ (Inv.costP_of_cost cost_skip))
        (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))).mono (by omega)
      intro u _ ⟨hu, w, hw, hw0⟩
      subst hu
      exfalso
      obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw hw0
      rw [ev_cw] at hb'; cases hb'
      have ha0 : a = 0 := by simp only [wordCmpHOL, beq_iff_eq] at hab; exact hab
      subst ha0
      rw [ev_rfield_w hu0_it rfl] at ha; cases ha
      exact his rfl
  · intro v; unfold bRiOfRes bRsHspan; split <;> omega
  · intro _ _; unfold bRiOfRes bRsHspan; simp only [isRiStrRes, Bool.false_eq_true, ↓reduceIte]; omega
  · intro r hr; unfold bRiOfRes bRsHspan
    have hne : isRiStrRes r = false := by
      cases r with
      | none => rfl
      | some r' =>
        cases r' with
        | returned v => exact absurd rfl (hr v)
        | _ => rfl
    rw [hne]; simp only [Bool.false_eq_true, ↓reduceIte]; omega

/-! ## 6. Per-mode bounds `wdM1`, `wdM2`, `wdM0` for `MuFast.wd_loop_costP_weighted` -/

def wdC1 : Nat := 1 + bDsHspan
def wdC2 : Nat := 1 + bRsHspan
def wdC0 : Nat := 1 + bRiHspan + 3
def wdBbFast : Nat := max wdC1 (max wdC2 wdC0)

theorem wdM1_costP_fast {DB : BitVec 64} {H sp0 : Nat} :
    Inv.CostP σ guestCtx (fun s => WI NdbW DB H sp0 s ∧ wl s (nm "mode") = 1) wdM1 wdC1 := by
  unfold wdM1 wdM1K wdC1
  refine (Band.costP_decCall (Bk := 0) (ds_callee_hspan H) ?_ (funSpec_true _) ?_).mono (by omega)
  · rintro s _ ⟨⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩, hMo_wl⟩ vs' hvs' _
    have hMo : Mo = 1 := by rw [wl_of hloc.2.2.2.1] at hMo_wl; exact hMo_wl
    subst hMo
    obtain ⟨hcn, hcp⟩ := hloc.2.2.2.2.2.1 rfl
    rw [evs_cons (ev_lw hloc.1) (evs_cons (ev_lw hcp) (evs_cons (ev_lw hcn) evs_nil))] at hvs'
    cases hvs'
    obtain ⟨-, -, -, hord, -, hHU, hUhp, -, -, hm1, -⟩ := hcore
    obtain ⟨hSb, hSN⟩ := hm1 rfl
    exact ⟨⟨_, S, N, rfl, hSb, hSN, p, (Band.ptrsOf_glob rfl).trans hp, by omega⟩,
      ⟨p, (Band.ptrsOf_glob rfl).trans hp, hord⟩⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact (Inv.costP_of_cost (cost_ite (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))
      (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _) (cost_seq (cost_ite (cost_assign _ _ _)
        (cost_assign _ _ _)) (cost_assign _ _ _)))))).mono (by omega)

theorem wdM2_costP_fast {DB : BitVec 64} {H sp0 : Nat} :
    Inv.CostP σ guestCtx (fun s => WI NdbW DB H sp0 s ∧ wl s (nm "mode") = 2) wdM2 wdC2 := by
  unfold wdM2 wdM2K wdC2
  refine Inv.costP_dec fun s _ ⟨⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩, hMo_wl⟩ va hva _ => ?_
  have hMo : Mo = 2 := by rw [wl_of hloc.2.2.2.1] at hMo_wl; exact hMo_wl
  subst hMo
  have hS := hloc.2.2.2.2.1 rfl
  obtain ⟨-, -, hWm, hord, -, hHU, hUhp, hch, -, -, hm2⟩ := hcore
  obtain ⟨hT0, hS1, hS2⟩ := hm2 rfl
  obtain ⟨-, -, hrec, -⟩ := wChain_unfold hch hT0
  rw [ev_ld hloc.2.1 24 _ hva]
  set A := rd s.memory (T + BitVec.ofNat 64 24) with hA
  have hslen : heapBase ≤ (rd s.memory (A + S * BitVec.ofNat 64 16)).toNat ∧
      (rd s.memory (A + S * BitVec.ofNat 64 16)).toNat +
        (rd s.memory (A + (S * BitVec.ofNat 64 16 + BitVec.ofNat 64 8))).toNat ≤ H := by
    have hA' : rd s.memory (T + 24) = A := by rw [hA]; rfl
    by_cases hk1 : rd s.memory (T + 8) = 1
    · have hS' := hS1 hk1; subst hS'
      have e := (hrec.2.1 hk1).2 1 (by decide)
      rw [hA'] at e
      rw [slot_addr (by decide), slot_addr0 (by decide)]; simpa using e
    · have hS' := hS2 hk1
      obtain ⟨-, -, hi16, hsl17⟩ := hrec.2.2 hk1
      rw [hA'] at hsl17; rw [← hS'] at hi16
      rw [slot_addr (by omega), slot_addr0 (by omega)]
      exact hsl17 _ (by omega)
  refine (Band.costP_decCall (Bk := 0) (rs_callee_hspan H) ?_ (funSpec_true _) ?_).mono (by omega)
  · rintro t _ rfl vs' hvs' _
    obtain ⟨vdb, r1, rfl, hv1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨vb, r2, rfl, hv2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨vn, r3, rfl, hv3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_lv, lk_set_ne _ _ (by decide), hloc.1] at hv1; cases hv1
    have harr : (setVarHOLFinite (nm "arr") (.val (.word A)) s).locals.lookup (nm "arr") = some (.val (.word A)) :=
      lk_set_self _ _ _
    have hslv : (setVarHOLFinite (nm "arr") (.val (.word A)) s).locals.lookup (nm "slot") = some (.val (.word S)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hS
    obtain ⟨wa, hwa, -, rfl⟩ := ev_load_one hv3
    rw [ev_add3 (ev_lw harr) (ev_mul2 (ev_lw hslv) (ev_cw _ 16)) (ev_cw _ 8)] at hwa; cases hwa
    obtain ⟨wb, hwb, -, rfl⟩ := ev_load_one hv2
    rw [ev_add2 (ev_lw harr) (ev_mul2 (ev_lw hslv) (ev_cw _ 16))] at hwb; cases hwb
    change ResPreOrd NdbW H [.val (.word DB), .val (s.memory _), .val (s.memory _)] _
    rw [Spec.Mpt.mem_word s.memory, Spec.Mpt.mem_word s.memory]
    exact ⟨⟨DB, _, _, rfl, hslen.1, hslen.2, p, (Band.ptrsOf_glob rfl).trans hp, by omega, hWm⟩,
      ⟨p, (Band.ptrsOf_glob rfl).trans hp, hord⟩⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact (Inv.costP_of_cost (cost_ite (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _)
      (cost_assign _ _ _))) (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _)
        (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))).mono (by omega)

theorem wdM0_costP_fast {DB : BitVec 64} {H sp0 : Nat} :
    ∀ s : State σ, InCtx s guestCtx → WI NdbW DB H sp0 s →
      wl s (nm "mode") ≠ 1 → wl s (nm "mode") ≠ 2 →
      Inv.CostP σ guestCtx (fun t => t = s) wdM0 (MuFast.m0StepB wdC0 s) := by
  have hMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 := cMptFail
  have hExtNode : CalleeCost σ guestCtx (nm "node_new_ext") 3 := cNodeExt
  have hGuard : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  intro s hs ⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩ hMo1_wl hMo2_wl
  have hMo1 : Mo ≠ 1 := by rw [wl_of hloc.2.2.2.1] at hMo1_wl; exact hMo1_wl
  have hMo2 : Mo ≠ 2 := by rw [wl_of hloc.2.2.2.1] at hMo2_wl; exact hMo2_wl
  unfold MuFast.m0StepB
  rw [wl_of hloc.2.1]
  by_cases hT0 : T = 0
  · -- `top == 0`: `wdM0` executes `go = 0` (0 ticks!)
    rw [if_pos hT0]
    unfold wdM0
    refine costP_ite_max (Inv.costP_of_cost (cost_assign _ _ _)) ?_ le_rfl le_rfl
    intro u _ ⟨hu, hc⟩; subst hu
    exfalso; exact (ne_of_else (ev_lw hloc.2.1) hc) (by simpa using hT0)
  · rw [if_neg hT0]
    unfold wdM0
    refine costP_ite_max (Inv.costP_of_cost (cost_assign _ _ _)) ?_ (Nat.zero_le _) le_rfl
    intro u hu ⟨hu_eq, _⟩; subst u
    obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, hres0, -, -⟩ := hcore
    obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
    obtain ⟨h1, h2, hrec, -⟩ := wChain_unfold hch hT0
    have hT88 : T.toNat + 88 < 2 ^ 64 := by simp only [scratchEnd] at hsp0; omega
    refine (?_ : Inv.CostP σ guestCtx (fun u => u = s) _ _) s hu rfl
    refine Inv.costP_dec fun u _ hu vh hvh _ => ?_
    subst u
    rw [ev_ld hloc.2.1 80 _ hvh]
    set HS := rd s.memory (T + BitVec.ofNat 64 80)
    let F : State σ → Prop := fun t => Agree s t ∧ t.globals = s.globals ∧
      t.locals.lookup (nm "hash") = some (.val (.word HS))
    have hF : MemFreeP F := fun _ _ h => h
    unfold wdPopK
    refine Inv.CostP.pre (P := fun t => F t ∧ PopInv s.memory T sp0 U t.memory) ?_
      (fun t _ ht => by subst ht; exact ⟨⟨agree_set (by decide) _ (fun _ _ => rfl), rfl,
        lk_set_self _ _ _⟩, popInv_refl _ _ _ _⟩)
    refine (Inv.costP_seq (Ba := 0)
      (Bb := if rd s.memory (T + 8) = 1 then wdC0 else if (rd s.memory (T + 32)).toNat < 15 then 0 else wdC0)
      (R := fun t => F t ∧ PopInv s.memory T sp0 U t.memory)
      (Inv.costP_of_cost (cost_ite (cost_store _ _) cost_skip)) ?_ ?_).mono (by omega)
    · refine hoare_post (hoare_ite (hoare_pre (hoare_store_low hF hT88 (fun t ht A hA => ?_)
        (fun t ht => wordE_lw ht.2.2)) fun _ _ h => h.1)
        (hoare_skip fun _ _ h => ⟨rfl, h.1⟩)) (fun _ _ _ _ h _ => h.2)
      rw [ev_add_cw ((ht.1 _ (by decide)).trans hloc.2.2.1)] at hA; cases hA
      rcases hres0 hMo1 hMo2 with e | ⟨e1, e2⟩
      · subst e
        have : (0 + BitVec.ofNat 64 24 : BitVec 64).toNat = 24 := rfl
        rw [this]
        have hE24 : (24 : Nat) < heapEnd := by decide
        have hB24 : (24 : Nat) < heapBase := by decide
        exact ⟨by omega, Or.inl hB24⟩
      · rw [toNat_add_lt (by omega)]; exact ⟨by omega, Or.inr (by omega)⟩
    · by_cases hk1 : rd s.memory (T + 8) = 1
      · -- Extension frame: `wdExt` costs `6 ≤ wdC0`!
        rw [if_pos hk1]
        have hExtCost : Cost σ guestCtx wdExt (1 + (1 + (1 + 3 + 0))) := by
          unfold wdExt wdExtCk wdExtK
          exact (cost_seq (hGuard _ _) (cost_dec (cost_seq (hGuard _ _)
            (cost_decCall hExtNode (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
              (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))))).mono (by omega)
        refine costP_ite_max (Inv.costP_of_cost hExtCost) ?_ (by unfold wdC0 bRiHspan; omega) le_rfl
        intro t _ ⟨⟨⟨hA, _, _⟩, hP⟩, hck⟩
        exfalso
        have hk1' := ld_else ((hA _ (by decide)).trans hloc.2.1) hck
        rw [rd_eq_of (hP.2 (BitVec.ofNat 64 8) (by decide))] at hk1'
        exact hk1' (by simpa using hk1)
      · -- Branch frame (`rd s.memory (T + 8) ≠ 1`): `wdExt` branch is unreachable!
        rw [if_neg hk1]
        refine costP_ite_max ?_ ?_ le_rfl le_rfl
        · intro t _ ⟨⟨⟨hA, _, _⟩, hP⟩, hck⟩
          exfalso
          have hk1' := ld_then ((hA _ (by decide)).trans hloc.2.1) hck
          rw [rd_eq_of (hP.2 (BitVec.ofNat 64 8) (by decide))] at hk1'
          exact hk1 (by simpa using hk1')
        · intro t ht ⟨⟨⟨hA, hg, _⟩, hP⟩, _⟩
          obtain ⟨b1, b2, hI16, hsl17⟩ := hrec.2.2 hk1
          set BR := rd s.memory (T + 16)
          set ARR := rd s.memory (T + 24)
          set I := rd s.memory (T + 32)
          set V := ARR.toNat + 272
          have hVT : V ≤ T.toNat := by omega
          refine (?_ : Inv.CostP σ guestCtx (fun u => u = t) wdBranch
            (if I.toNat < 15 then 0 else wdC0)) t ht rfl
          unfold wdBranch
          refine Inv.costP_dec fun u _ hu vbr hvbr _ => ?_
          subst hu
          have hbr : vbr = .val (.word BR) := by
            rw [ev_ld ((hA _ (by decide)).trans hloc.2.1) 16 _ hvbr,
              rd_eq_of (hP.2 (BitVec.ofNat 64 16) (by decide))]; rfl
          subst hbr
          refine Inv.costP_dec fun u1 _ hu1 vi hvi _ => ?_
          subst hu1
          have hi : vi = .val (.word I) := by
            have := ev_ld (s := setVarHOLFinite (nm "br") (.val (.word BR)) u)
              (by rw [lk_set_ne _ _ (by decide)]; exact (hA _ (by decide)).trans hloc.2.1) 32 _ hvi
            rw [this, show (setVarHOLFinite (nm "br") (.val (.word BR)) u).memory = u.memory from rfl,
              rd_eq_of (hP.2 (BitVec.ofNat 64 32) (by decide))]; rfl
          subst hi
          set u2 := setVarHOLFinite (nm "i") (.val (.word I)) (setVarHOLFinite (nm "br") (.val (.word BR)) u)
          let F1 : State σ → Prop := fun w => Agree s w ∧ w.globals = s.globals ∧
            w.locals.lookup (nm "br") = some (.val (.word BR)) ∧ w.locals.lookup (nm "i") = some (.val (.word I))
          have hF1 : MemFreeP F1 := fun _ _ h => h
          have htopF1 : ∀ w, F1 w → w.locals.lookup (nm "top") = some (.val (.word T)) :=
            fun w hw => (hw.1 _ (by decide)).trans hloc.2.1
          unfold wdBrI
          refine Inv.CostP.pre (P := fun w => F1 w ∧ PopInv s.memory T sp0 V w.memory) ?_
            (fun w _ hw => by
              subst hw
              exact ⟨⟨agree_set (by decide) _ (agree_set (by decide) _ hA), hg,
                by rw [lk_set_ne _ _ (by decide), lk_set_self], lk_set_self _ _ _⟩,
                popInv_monoV hP (by omega)⟩)
          -- 1. child slot store (0 ticks)
          refine (Inv.costP_seq (Ba := 0) (Bb := if I.toNat < 15 then 0 else wdC0)
            (R := fun w => F1 w ∧ PopInv s.memory T sp0 V w.memory)
            (Inv.costP_of_cost (cost_store _ _)) ?_ ?_).mono (by omega)
          · refine hoare_post (hoare_store_low hF1 hT88 (fun w hw A' hA' => ?_)
              (fun w hw => wordE_lw ((hw.1 _ (by decide)).trans hloc.2.2.1))) (fun _ _ _ _ h _ => h.2)
            rw [ev_add3 (ev_lw hw.2.2.1) (ev_cw _ 32) (ev_mul2 (ev_lw hw.2.2.2) (ev_cw _ 8))] at hA'
            cases hA'
            have e : (BR + (BitVec.ofNat 64 32 + I * BitVec.ofNat 64 8)).toNat = BR.toNat + 32 + 8 * I.toNat := by
              rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_mul]; simp only [BitVec.toNat_ofNat]; omega
            rw [e]; exact ⟨by omega, Or.inr (by omega)⟩
          -- 2. occupancy count store (0 ticks)
          refine (Inv.costP_seq (Ba := 0) (Bb := if I.toNat < 15 then 0 else wdC0)
            (R := fun w => F1 w ∧ PopInv s.memory T sp0 V w.memory)
            (Inv.costP_of_cost (cost_ite (cost_store _ _) cost_skip)) ?_ ?_).mono (by omega)
          · refine hoare_post (hoare_ite (hoare_pre (hoare_store_rec hF1 hT88 (by decide) (by decide) hVT
              htopF1 (fun w _ => wordE_op w _ _)) fun _ _ h => h.1)
              (hoare_skip fun _ _ h => ⟨rfl, h.1⟩)) (fun _ _ _ _ h _ => h.2)
          -- 3. `i = i + 1` (0 ticks, preserves `top = T`, `PopInv`, and sets `i = I + 1`)
          refine (Inv.costP_seq (Ba := 0) (Bb := if I.toNat < 15 then 0 else wdC0)
            (R := fun w => w.locals.lookup (nm "top") = some (.val (.word T)) ∧
              w.locals.lookup (nm "i") = some (.val (.word (I + BitVec.ofNat 64 1))) ∧
              PopInv s.memory T sp0 V w.memory)
            (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_).mono (by omega)
          · refine hoare_assign fun w _ ⟨hw1, hPw⟩ v' hv' _ _ => ?_
            rw [ev_add2 (ev_lw hw1.2.2.2) (ev_cw _ 1)] at hv'; cases hv'
            exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact htopF1 w hw1, lk_set_self _ _ _, hPw⟩
          -- 4. `if i < 16 { wdAdv } else { wdBrPop }`
          by_cases hI15 : I.toNat < 15
          · -- `I.toNat < 15` → `(I + 1).toNat < 16` → `wdBrPop` is unreachable, total cost = 0!
            rw [if_pos hI15]
            refine costP_ite_max (Inv.costP_of_cost (cost_seq (cost_store _ _)
              (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))) ?_ le_rfl le_rfl
            intro w _ ⟨⟨_, hiw, _⟩, hc0⟩
            exfalso
            obtain ⟨a, b, ha, hb', hab⟩ := cmp_false hc0
            rw [ev_lw hiw] at ha; rw [ev_cw] at hb'; cases ha; cases hb'
            have hIeq : I = BitVec.ofNat 64 I.toNat := by simp
            rw [hIeq] at hab
            have key : ∀ n, n < 15 → wordCmpHOL .less (BitVec.ofNat 64 n + BitVec.ofNat 64 1)
                (BitVec.ofNat 64 16) = true := by decide
            rw [key I.toNat hI15] at hab; cases hab
          · -- `I.toNat ≥ 15`: `wdBrPop` costs `≤ wdC0 = 1 + bRiHspan + 3`
            rw [if_neg hI15]
            refine costP_ite_max (Inv.costP_of_cost (cost_seq (cost_store _ _)
              (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))) ?_ (by omega) le_rfl
            unfold wdBrPop wdOccK wdBrFin wdC0
            refine Inv.costP_dec fun w _ ⟨⟨htopw, _, hPw⟩, _⟩ va hva _ => ?_
            have hva' : va = .val (.word ARR) := by
              rw [ev_ld htopw 24 _ hva, rd_eq_of (hPw.2 (BitVec.ofNat 64 24) (by decide))]; rfl
            subst hva'
            refine (Band.costP_decCall (Bk := 1) ri_callee_hspan ?_ (funSpec_true _) ?_).mono (by omega)
            · rintro w1 _ rfl vs' hvs' _
              obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs'
              obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
              rw [evs_nil] at hr2; cases hr2
              obtain ⟨w0, -, -, rfl⟩ := ev_load_one hx1
              obtain ⟨w8, hw8, -, rfl⟩ := ev_load_one hx2
              rw [ev_add3 (ev_lw (lk_set_self _ _ _)) (ev_mul2 (ev_cw _ 16) (ev_cw _ 16)) (ev_cw _ 8)] at hw8; cases hw8
              have h264_addr : ARR + (BitVec.ofNat 64 16 * BitVec.ofNat 64 16 + BitVec.ofNat 64 8) =
                  ARR + BitVec.ofNat 64 264 := by congr 1
              change LenHspan [.val (w.memory w0), .val (w.memory _)] _
              rw [h264_addr, Spec.Mpt.mem_word w.memory, Spec.Mpt.mem_word w.memory]
              have h264_eq : w.memory (ARR + BitVec.ofNat 64 264) = s.memory (ARR + BitVec.ofNat 64 264) := by
                have hAb : heapBase ≤ ARR.toNat := Nat.le_trans hHb hrec.1
                have hV64 : ARR.toNat + 272 < 2 ^ 64 := by unfold heapEnd at hhp; omega
                have e : (ARR + BitVec.ofNat 64 264).toNat = ARR.toNat + 264 := toNat_add_lt (by omega)
                exact benign_eq hPw.1 (Or.inr ⟨by omega, by omega⟩)
              rw [rd_eq_of h264_eq]
              obtain ⟨h16a, h16b⟩ := hsl17 16 (by decide)
              have hHle : H ≤ heapEnd := by omega
              exact ⟨rd w.memory w0, rd s.memory (ARR + BitVec.ofNat 64 264), rfl,
                by unfold Hspan; change heapBase ≤ _ at h16a; change _ + (rd s.memory (ARR + BitVec.ofNat 64 264)).toNat ≤ H at h16b; omega⟩
            · intro _ _ _ _ _ _ _ _ _ _ _
              exact (Inv.costP_of_cost (cost_dec (cost_seq
                (cost_ite (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                  (cost_ite (cost_assign _ _ _) cost_skip))) cost_skip)
                (cost_seq (hGuard _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                  (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))))).mono (by omega)

/-! ## 7. The loop, `_decode_witness_node_body`, `_decode_witness_node_mpt`, `_decode_witness_node`, `decode_witness_to_mpt` -/

def decBGFast : Nat :=
  ((scratchEnd - heapEnd) / 88) * MuFast.wdRecW wdC1 wdC2 wdC0 +
    (wdC1 + 1) + 1 + max wdC1 (max wdC2 wdC0) + 1 + 0

theorem decRoot_fast :
    Inv.CalleeCostP σ guestCtx (nm "_decode_witness_node_body") (DecPre NdbW) decBGFast := by
  have hdsF : ∀ H, FreshFoot σ guestCtx (nm "_decode_step") (DecPreS H) (DecQ H) := fun H =>
    freshFoot_decode_step guestCtx_code
      (freshFoot_rlp_decode_fully guestCtx_code)
      (freshFoot_rlp_list_to_slices guestCtx_code)
      (freshFoot_rlp_item guestCtx_code)
      (freshFoot_compact_to_nibbles guestCtx_code)
      (freshFoot_node_new_branch guestCtx_code MemSafe.Helpers.alignedDom_guestCtx) H
  have hriF : FreshFoot σ guestCtx (nm "rlp_item") (fun _ _ => True) (fun _ _ _ _ _ => True) :=
    freshFoot_weaken (freshFoot_rlp_item guestCtx_code) (fun _ _ _ _ _ _ => trivial)
  have hrsF : ∀ H, FreshFoot σ guestCtx (nm "_resolve_step") (ResPre NdbW H) (ResQ H) := fun H =>
    freshFoot_resolve_step guestCtx_code wFrame_ndbW hriF
      (freshFoot_nodedb_lookup guestCtx_code H)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, Cc, rfl, -, -, -, hA, hB, hCc⟩ :=
    lookupCode_three code_decode_witness_node_body (by decide) (by decide) (by decide) hl
  unfold wdBody decBGFast
  refine Inv.costP_dec fun s _ ⟨hloc, hpre⟩ v0 hv0 _ => ?_
  obtain ⟨db, q, n, hvs, ⟨p, hp, hord⟩, H, p', hp', hqb, hqn, hHp, hWm⟩ := hpre
  have hHb : heapBase ≤ H := by omega
  rw [hp] at hp'; cases hp'
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  rw [ev_cw] at hv0; cases hv0
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst hs1; rw [ev_cw] at hv1; cases hv1
  refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst hs2
  rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc, hB] at hv2; cases hv2
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst hs3
  rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc,
    hCc] at hv3; cases hv3
  refine Inv.costP_dec fun s4 _ hs4 v4 hv4 _ => ?_
  subst hs4; rw [ev_cw] at hv4; cases hv4
  refine Inv.costP_dec fun s5 _ hs5 v5 hv5 _ => ?_
  subst hs5; rw [ev_cw] at hv5; cases hv5
  refine Inv.costP_dec fun s6 _ hs6 v6 hv6 _ => ?_
  subst hs6; rw [ev_cw] at hv6; cases hv6
  refine Inv.costP_seq (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  intro t ht hteq hgood
  subst hteq
  have hsp0 := hord.2.2.2.2.1
  have hloc0 : WLoc db 0 0 1 q n 1
      (setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1)))
        (setVarHOLFinite (nm "slot") (.val (.word (BitVec.ofNat 64 0)))
          (setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 1)))
            (setVarHOLFinite (nm "cur_n") (.val (.word n))
              (setVarHOLFinite (nm "cur_p") (.val (.word q))
                (setVarHOLFinite (nm "result") (.val (.word (BitVec.ofNat 64 0)))
                  (setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s))))))).locals := by
    refine ⟨?_, ?_, ?_, ?_, fun h => absurd h (by decide), fun _ => ⟨?_, ?_⟩, ?_⟩
    all_goals simp (disch := decide) only [lk_set_ne, lk_set_self]
    all_goals first | rfl | (rw [hloc]; exact hA)
  have hp0' : ptrsOf
      (setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1)))
        (setVarHOLFinite (nm "slot") (.val (.word (BitVec.ofNat 64 0)))
          (setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 1)))
            (setVarHOLFinite (nm "cur_n") (.val (.word n))
              (setVarHOLFinite (nm "cur_p") (.val (.word q))
                (setVarHOLFinite (nm "result") (.val (.word (BitVec.ofNat 64 0)))
                  (setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s))))))) = some p :=
    (Band.ptrsOf_glob rfl).trans hp
  have hWI0 : WI NdbW db H p.sp
      (setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1)))
        (setVarHOLFinite (nm "slot") (.val (.word (BitVec.ofNat 64 0)))
          (setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 1)))
            (setVarHOLFinite (nm "cur_n") (.val (.word n))
              (setVarHOLFinite (nm "cur_p") (.val (.word q))
                (setVarHOLFinite (nm "result") (.val (.word (BitVec.ofNat 64 0)))
                  (setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s))))))) :=
    ⟨p, 0, 0, 1, q, n, 1, H, hp0', hloc0, hsp0, hHb, hWm, hord, le_rfl,
      le_rfl, hHp, wChain_zero _ _ _ _ _, fun h => absurd rfl h, fun _ => ⟨hqb, hqn⟩,
      fun h => absurd h (by decide)⟩
  have hloop := MuFast.wd_loop_costP_weighted wFrame_ndbW (hdsF H) (hrsF H) hriF
    (C1 := wdC1) (C2 := wdC2) (C0 := wdC0)
    wdM1_costP_fast wdM2_costP_fast wdM0_costP_fast _ ht hWI0 hgood
  have hphi0 : MuFast.wdPhi wdC1 wdC2 wdC0 p.sp
      (setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1)))
        (setVarHOLFinite (nm "slot") (.val (.word (BitVec.ofNat 64 0)))
          (setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 1)))
            (setVarHOLFinite (nm "cur_n") (.val (.word n))
              (setVarHOLFinite (nm "cur_p") (.val (.word q))
                (setVarHOLFinite (nm "result") (.val (.word (BitVec.ofNat 64 0)))
                  (setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s))))))) ≤
      ((scratchEnd - heapEnd) / 88) * MuFast.wdRecW wdC1 wdC2 wdC0 + (wdC1 + 1) + 1 := by
    rw [MuFast.wdPhi_of hp0' hloc0 (by decide), MuFast.wdModeW_1']
    have hw0 : wPot s.memory p.sp p.sp 0 = 0 := by unfold wPot; simp
    change ((p.sp - heapEnd) / 88) * MuFast.wdRecW wdC1 wdC2 wdC0 +
      wPot s.memory p.sp p.sp 0 * MuFast.wdUnit wdC1 wdC2 wdC0 + (wdC1 + 1) + 1 ≤ _
    rw [hw0, Nat.zero_mul, Nat.add_zero]
    have hdiv : (p.sp - heapEnd) / 88 ≤ (scratchEnd - heapEnd) / 88 :=
      Nat.div_le_div_right (by omega)
    have hmul := Nat.mul_le_mul_right (MuFast.wdRecW wdC1 wdC2 wdC0) hdiv
    omega
  omega

def dwnmBFast : Nat := 1 + decBGFast + (1 + 0 + 0 + 0) + 0

theorem dwnm_costP_fast :
    Inv.CalleeCostP σ guestCtx (nm "_decode_witness_node_mpt") Band.DwnmPre dwnmBFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwnm hl
  refine Inv.costP_dec fun s _ ⟨hloc, hpre⟩ v0 _ _ => ?_
  refine Inv.costP_dec fun s1 _ hs1 v1 _ _ => ?_
  subst s1
  obtain ⟨a, b, c, d, rfl, hdec⟩ := hpre
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  have hC := (hbind 2 (by decide) (by simp)).1
  have hl2 : ∀ y, nm "nd" ≠ y → nm "e" ≠ y →
      (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0 s)).locals.lookup y =
        callee.lookup y := by
    intro y h1 h2; rw [lk_set_ne _ _ h1, lk_set_ne _ _ h2, hloc]
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_call (Bh := 1 + 0 + 0 + 0) decRoot_fast ?_ ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  · rintro t _ rfl vs' hvs' callee'
    rw [evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hA)
      (evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hB)
        (evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hC) evs_nil))] at hvs'
    cases hvs'
    exact Band.decPre_congr rfl rfl hdec
  · intro r hid hv hp hinfo
    simp only [Option.some.injEq, Prod.mk.injEq] at hinfo
    obtain ⟨-, rfl, rfl, rfl⟩ := hinfo
    exact Band.cost_relRaise cScrRel

def dwnBFast : Nat := 1 + 0 + ((1 + dwnmBFast + (1 + 0 + 0 + 0)) + ((1 + 0 + 0) + 0))

theorem dwn_costP_fast :
    Inv.CalleeCostP σ guestCtx (nm "_decode_witness_node") (DecPre NdbW) dwnBFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwn hl
  unfold Band.dwnBody dwnBFast
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost cScrMark)
    (fun _ _ _ _ _ _ => trivial) (MemSafe.markSpec'_scratch_mark guestCtx_code) ?_
  rintro s _ ⟨hloc, hdec⟩ vs0 hvs0 callee0 vm st hR _ _
  rw [evs_nil] at hvs0; cases hvs0
  obtain ⟨hm, hg, -⟩ := hR (by simp [Good]) rfl
  have hdec' : DecPre NdbW vs st := Band.decPre_congr hm hg hdec
  obtain ⟨a, b, c, rfl, -⟩ := id hdec
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  have hC := (hbind 2 (by decide) (by simp)).1
  refine Inv.costP_dec fun s1 _ hs1 v0 _ _ => ?_
  subst hs1
  refine Inv.costP_dec fun s2 _ hs2 v1 _ _ => ?_
  subst hs2
  have hl3 : ∀ y, nm "nd" ≠ y → nm "e" ≠ y → nm "mark" ≠ y →
      (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0
        (setVarHOLFinite (nm "mark") vm { st with locals := s.locals }))).locals.lookup y =
        callee.lookup y := by
    intro y h1 h2 h3
    rw [lk_set_ne _ _ h1, lk_set_ne _ _ h2, lk_set_ne _ _ h3]
    exact congrArg (fun l => l.lookup y) hloc
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_call (Bh := 1 + 0 + 0 + 0) dwnm_costP_fast ?_ ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_call cScrRel
      (by intro _ _ _ _ h; cases h)) (cost_return _)))
  · rintro t _ rfl vs' hvs' callee'
    rw [evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hA)
      (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hB)
        (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hC)
          (evs_cons (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
            lk_set_self]) evs_nil)))] at hvs'
    cases hvs'
    exact ⟨.val (.word a), .val (.word b), .val (.word c), vm, rfl, Band.decPre_congr rfl rfl hdec'⟩
  · intro r hid hv hp hinfo
    simp only [Option.some.injEq, Prod.mk.injEq] at hinfo
    obtain ⟨-, rfl, rfl, rfl⟩ := hinfo
    exact Band.cost_relRaise cScrRel

def bMemeq23 : Nat := 9663676429
def dwtmBFast : Nat :=
  1 + bMemeq23 + (max 0 0 + (1 + 44023414833 + (max (1 + 0 + 0) 0 +
    (1 + dwnBFast + (max (1 + 2 + ((1 + bMemeq23 + 0) + 0)) 0 + 0)))))

theorem dwtm_costP_fast :
    Inv.CalleeCostP σ guestCtx (nm "decode_witness_to_mpt") Band.DwPre dwtmBFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwtm hl
  unfold Band.dwtmBody dwtmBFast
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost cMemeq)
    (fun _ _ _ _ _ _ => trivial)
    ((ndb_mw guestCtx_code memeq_mem').and (ndb_ptrs guestCtx_code memeq_mem')) ?_
  rintro s _ ⟨hloc, db, rh, rfl, p0, hp0, hord, hW⟩ _ _ callee1 v1 st1 ⟨hm1, hpt1⟩ _ _
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  let J : State σ → Prop := fun t => t.memory = s.memory ∧
    ptrsOf t = some p0 ∧ t.locals.lookup (nm "db") = some (.val (.word db)) ∧
    t.locals.lookup (nm "root_hash") = some rh
  have j1 : J (setVarHOLFinite (nm "is_empty") v1 { st1 with locals := s.locals }) := by
    refine ⟨hm1, ?_, ?_, ?_⟩
    · exact (Band.ptrsOf_glob (t := setVarHOLFinite (nm "is_empty") v1 { st1 with locals := s.locals })
        (s := st1) rfl).trans (hpt1.trans ((Band.ptrsOf_glob (t := callEntryStateHOLFinite s callee1)
          (s := s) rfl).trans hp0))
    · rw [lk_set_ne _ _ (by decide)]; show s.locals.lookup _ = _; rw [hloc]; exact hA
    · rw [lk_set_ne _ _ (by decide)]; show s.locals.lookup _ = _; rw [hloc]; exact hB
  refine Inv.costP_seq (R := J) (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · exact hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h)
      (hoare_skip fun t _ ht _ => by rw [ht.1]; exact j1)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost cNdbLookup)
    (fun _ _ _ _ _ _ => trivial)
    ((ndb_mw guestCtx_code nodedb_lookup_mem).and
      ((ndb_ptrs guestCtx_code nodedb_lookup_mem).and (funSpec_nodedb_lookup_ret guestCtx_code))) ?_
  rintro t _ ⟨jm, jp, jdb, jrh⟩ vs2 hvs2 callee2 v2 st2 ⟨hm2, hpt2, hret⟩ _ hsh2
  rw [evs_cons (by rw [ev_lv]; exact jdb) (evs_cons (by rw [ev_lv]; exact jrh) evs_nil)] at hvs2
  cases hvs2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh2
  match ws, hws with
  | [x, y, z], _ =>
  have hnl : NlRet p0.hp (wv [x, y, z]) :=
    hret _ rfl db rh p0.hp rfl (by show NdbW db p0.hp t.memory; rw [jm]; exact hW)
  let t2 := setVarHOLFinite (nm "r") (wv [x, y, z]) { st2 with locals := t.locals }
  have hr2 : ev t2 (lv (nm "r")) = some (wv [x, y, z]) := by rw [ev_lv]; exact lk_set_self _ _ _
  have hm2' : t2.memory = s.memory := hm2.trans jm
  have hp2' : ptrsOf t2 = some p0 :=
    (Band.ptrsOf_glob (t := t2) (s := st2) rfl).trans (hpt2.trans
      ((Band.ptrsOf_glob (t := callEntryStateHOLFinite t callee2) (s := t) rfl).trans jp))
  have hdb2 : t2.locals.lookup (nm "db") = some (.val (.word db)) := by
    show (setVarHOLFinite _ _ _).locals.lookup _ = _
    rw [lk_set_ne _ _ (by decide)]; exact jdb
  refine Inv.CostP.pre (P := fun u => u = t2) ?_ (fun u _ hu => hu)
  refine Inv.costP_seq
    (R := fun u => u = t2 ∧ ev u (.cmp .equal (.rfield 0 (lv (nm "r"))) (cw 0)) = some (.val (.word 0)))
    (Inv.costP_of_cost (cost_ite (cost_call cMptFail
      (by intro _ _ _ _ h; cases h)) cost_skip))
    (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ h _ => ⟨h.2.1, h.2.2⟩) ?_
  refine Band.costP_decCall dwn_costP_fast ?_ (funSpec_true _) ?_
  · rintro u _ ⟨rfl, hc⟩ vs3 hvs3 callee3
    obtain ⟨x', y', hx', hy', hxy⟩ := cmp_false hc
    rw [ev_rfield_wv hr2 (by simp)] at hx'
    rw [ev_cw] at hy'
    cases hx'; cases hy'
    have hx0 : x ≠ 0 := equal_false hxy
    obtain ⟨hy1, hy2⟩ := hnl x y z rfl hx0
    rw [evs_cons (by rw [ev_lv]; exact hdb2) (evs_cons (ev_rfield_wv hr2 (by simp))
      (evs_cons (ev_rfield_wv hr2 (by simp)) evs_nil))] at hvs3
    cases hvs3
    refine ⟨db, y, z, rfl, ⟨p0, ?_, hord⟩, p0.hp, p0, ?_, hy1, hy2, le_rfl, ?_⟩
    · exact (Band.ptrsOf_glob (t := callEntryStateHOLFinite t2 callee3) (s := t2) rfl).trans hp2'
    · exact (Band.ptrsOf_glob (t := callEntryStateHOLFinite t2 callee3) (s := t2) rfl).trans hp2'
    · show NdbW db p0.hp t2.memory; rw [hm2']; exact hW
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_seq (cost_ite
      (cost_decCall cAlloc
        (cost_seq (cost_call cMemcpy
          (by intro _ _ _ _ h; cases h)) (cost_store _ _))) cost_skip) (cost_return _))

#eval ("bLcHspan", bLcHspan)
#eval ("bRiHspan", bRiHspan)
#eval ("bSlHspan", bSlHspan)
#eval ("bDsHspan", bDsHspan)
#eval ("bRsHspan", bRsHspan)
#eval ("wdBbFast", wdBbFast)
#eval ("decBGFast", decBGFast)
#eval ("dwtmBFast", dwtmBFast)

end InitECandidate.Solver.Wit.DecFast

#print axioms InitECandidate.Solver.Wit.DecFast.dwtm_costP_fast
