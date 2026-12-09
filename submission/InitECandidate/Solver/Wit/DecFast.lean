import InitECandidate.Solver.Band.Dec
import InitECandidate.Solver.Rlp.Amort
import InitECandidate.Solver.Rlp.Hdr
import InitECandidate.Solver.Rlp.Itu
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Walk.HP23B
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

private theorem acc_batch :
    let t := Shards.finalState.1
    t.lookup (nm "rlp_fail") = some 0 ∧
    t.lookup (nm "mpt_fail") = some 0 ∧
    t.lookup (nm "alloc") = some 2 ∧
    t.lookup (nm "scratch_alloc") = some 2 ∧
    t.lookup (nm "scratch_mark") = some 0 ∧
    t.lookup (nm "scratch_release") = some 0 ∧
    t.lookup (nm "node_new_ext") = some 3 ∧
    t.lookup (nm "node_new_leaf") = some 3 ∧
    t.lookup (nm "node_new_hashed") = some 3 := by decide_cbv

private theorem cRlpFail : CalleeCost σ guestCtx (nm "rlp_fail") 0 := CompactCostReplay.accepted acc_batch.1
private theorem cMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 := CompactCostReplay.accepted acc_batch.2.1
private theorem cAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := CompactCostReplay.accepted acc_batch.2.2.1
private theorem cScrAlloc : CalleeCost σ guestCtx (nm "scratch_alloc") 2 := CompactCostReplay.accepted acc_batch.2.2.2.1
private theorem cScrMark : CalleeCost σ guestCtx (nm "scratch_mark") 0 := CompactCostReplay.accepted acc_batch.2.2.2.2.1
private theorem cScrRel : CalleeCost σ guestCtx (nm "scratch_release") 0 := CompactCostReplay.accepted acc_batch.2.2.2.2.2.1
private theorem cNodeExt : CalleeCost σ guestCtx (nm "node_new_ext") 3 := CompactCostReplay.accepted acc_batch.2.2.2.2.2.2.1
private theorem cNodeLeaf : CalleeCost σ guestCtx (nm "node_new_leaf") 3 := CompactCostReplay.accepted acc_batch.2.2.2.2.2.2.2.1
private theorem cNodeHash : CalleeCost σ guestCtx (nm "node_new_hashed") 3 := CompactCostReplay.accepted acc_batch.2.2.2.2.2.2.2.2
private theorem cHdr : CalleeCost σ guestCtx (nm "rlp_item_header") 32 := Rlp.hdr_callee
private theorem cItu : CalleeCost σ guestCtx (nm "rlp_item_total_unchecked") 22 := Rlp.itu_callee
private theorem cCompact : CalleeCost σ guestCtx (nm "compact_to_nibbles") 68719476759 :=
  calleeCost_of_tbl (Walk.HChunk.hd18_sound (σ := σ)).1 rfl
private theorem cNodeBr : CalleeCost σ guestCtx (nm "node_new_branch") 9663676433 :=
  calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
private theorem cNdbLookup : CalleeCost σ guestCtx (nm "nodedb_lookup") 44023414833 :=
  calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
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

def bLcHspan : Nat := (2 * lcK 32 2 0 0 + 1) * Hspan + lcK 32 2 0 0 + 1

def LenHspan (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] ∧ L.toNat ≤ Hspan

theorem lc_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_list_count") LenHspan bLcHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_list_count (by decide) hl
  unfold countBody
  refine Inv.costP_dec fun s _ ⟨hloc, P, L, hvs, hL⟩ v hv _ => ?_
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_dec fun s' _ hs' v hv _ => ?_
  subst hs'
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_seq (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  intro t ht hteq hgood
  subst hteq
  have hI : LcI (setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)) := by
    refine ⟨⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩, BitVec.ofNat 64 0, ?_⟩
    rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hPhi : lcPhi guestCtx.memaddrs (setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)) ≤ Hspan := by
    unfold lcPhi
    have hlen : (setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)).locals.lookup (nm "len") =
        some (.val (.word L)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hB
    rw [wl_of hlen, wl_of (lk_set_self _ _ _)]
    have := cnt_le_n guestCtx.memaddrs
      (wl (setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)) (nm "p") + BitVec.ofNat 64 0)
      (L.toNat - (BitVec.ofNat 64 0).toNat)
    have h0 : (BitVec.ofNat 64 0).toNat = 0 := rfl
    omega
  set s0 := setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)
  have haux := costP_while_pot_aux (X := guestCtx) (I := LcI) (c := countCond) (body := countLoopBody)
    (lcPhi guestCtx.memaddrs) (lcK 32 2 0 0) (fun _ h => h) (fun _ => rfl)
    (lc_step guestCtx_code cHdr cScrAlloc cScrMark cScrRel)
    (lcPhi guestCtx.memaddrs s0 + 1) s0 ht hI (Nat.lt_succ_self _) hgood
  have hmul := Nat.mul_le_mul_left (2 * lcK 32 2 0 0 + 1) hPhi
  have hle : (2 * lcK 32 2 0 0 + 1) * lcPhi guestCtx.memaddrs s0 + lcK 32 2 0 0 + 1 ≤ bLcHspan := by
    unfold bLcHspan; exact Nat.add_le_add_right (Nat.add_le_add_right hmul _) _
  exact Nat.le_trans haux (Nat.add_le_add_left hle _)

/-! ## 2. `rlp_item(P, L)` and `rlp_decode_fully(P, L)` under `L.toNat ≤ Hspan` -/

def bRiHspan : Nat := 1 + max 0 (max 2 (max (1 + (1 + Rlp.rrlP + 2))
  (max (1 + (1 + bLcHspan)) (1 + (1 + Rlp.rrlP + (1 + (1 + (1 + bLcHspan + 0))))))))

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

theorem ri_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_item") LenHspan bRiHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_item (by decide) hl
  unfold riBody bRiHspan
  refine Inv.CostP.pre (P := fun s => ∃ P L : BitVec 64,
      s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      s.locals.lookup (nm "len") = some (.val (.word L)) ∧ L.toNat ≤ Hspan) ?_ ?_
  swap
  · rintro s _ ⟨hloc, P, L, hvs, hL⟩
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    exact ⟨P, L, by rw [hloc]; exact hA, by rw [hloc]; exact hB, hL⟩
  refine Inv.costP_exists fun P => Inv.costP_exists fun L => ?_
  -- Guard `if len == 0 { rlp_fail(1) }`
  refine costP_failIf_seq (funRet_rlp_fail guestCtx_code)
    (R := fun s => s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      s.locals.lookup (nm "len") = some (.val (.word L)) ∧ 1 ≤ L.toNat ∧ L.toNat ≤ Hspan) ?_ ?_
  · intro s ⟨hp, hl', hL⟩ hc0
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
    rw [ev_lw hl'] at ha; rw [ev_cw] at hb; cases ha; cases hb
    have hL0 := equal_false hab
    have : L.toNat ≠ 0 := fun h => hL0 (BitVec.eq_of_toNat_eq (by simpa using h))
    exact ⟨hp, hl', by omega, hL⟩
  -- `var b = ldb p`
  refine Inv.costP_dec fun s _ ⟨hp, hl', hL1, hL⟩ v hv _ => ?_
  obtain ⟨_, -, byte, -, rfl⟩ := Inv.ev_loadByte_inv hv
  have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
    have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
  generalize BitVec.ofNat 64 byte.toNat = Bb at h256
  let S0 : State σ → Prop := fun t => t.locals.lookup (nm "b") = some (.val (.word Bb)) ∧
    t.locals.lookup (nm "len") = some (.val (.word L)) ∧ t.locals.lookup (nm "p") = some (.val (.word P))
  refine Inv.CostP.pre (P := S0) ?_ (fun t _ ht => by
    subst ht
    exact ⟨lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hl',
      by rw [lk_set_ne _ _ (by decide)]; exact hp⟩)
  -- Branch 1: `if b <+ 128 { return ... }`
  refine costP_brSeq (R := S0)
    (Rlp.endsRet_sound _ _ (by decide_cbv))
    (Inv.costP_of_cost (cost_return _)) (fun t ht _ => ht) ?_
  -- Branch 2: `if 183 >=+ b { riShort }`
  have hShort : Cost σ guestCtx riShort 2 := by
    unfold riShort failIf
    have hf : ∀ c m, Cost σ guestCtx (.ite c (callD (nm "rlp_fail") [cw m]) .skip) 1 := fun c m =>
      (cost_ite (cost_call (Bh := 0) cRlpFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
    exact (cost_dec (cost_seq (hf _ _) (cost_seq (cost_ite (hf _ _) cost_skip) (cost_return _)))).mono (by omega)
  refine costP_brSeq (R := fun t => S0 t ∧ 183 < Bb.toNat)
    (Rlp.endsRet_sound _ _ (by decide_cbv))
    (Inv.costP_of_cost hShort) ?_ ?_
  · intro t ht hc0
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
    rw [ev_cw] at ha; rw [ev_lw ht.1] at hb; cases ha; cases hb
    exact ⟨ht, by have := notLower_false_lt hab; simpa using this⟩
  -- Branch 3: `if 191 >=+ b { var ll = b - 183; riLongTail riLongStrRet }`
  refine costP_brSeq (R := fun t => S0 t ∧ 191 < Bb.toNat)
    (Rlp.endsRet_sound _ _ (by decide_cbv)) ?_ ?_ ?_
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
  -- Branch 4: `if 247 >=+ b { riShortList }`
  refine costP_brSeq (R := fun t => S0 t ∧ 247 < Bb.toNat)
    (Rlp.endsRet_sound _ _ (by decide_cbv)) ?_ ?_ ?_
  · -- `riShortList`
    unfold riShortList
    refine Inv.costP_dec fun t _ ⟨⟨hS, h191⟩, w, hw, hw0⟩ vn hvn _ => ?_
    rw [ev_sub2 (ev_lw hS.1) (ev_cw t 192)] at hvn; cases hvn
    set N := Bb - BitVec.ofNat 64 192
    refine costP_failIf_seq (funRet_rlp_fail guestCtx_code)
      (R := fun u => u.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ Hspan) ?_ ?_
    · intro u hu hc0
      subst hu
      obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
      have hl1 : (setVarHOLFinite (nm "n") (.val (.word N)) t).locals.lookup (nm "len") = some (.val (.word L)) := by
        rw [lk_set_ne _ _ (by decide)]; exact hS.2.1
      rw [ev_sub2 (ev_lw hl1) (ev_cw _ 1)] at ha; rw [ev_lw (lk_set_self _ _ _)] at hb
      cases ha; cases hb
      have hle := lower_false_le hab
      have hLm1 : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
        rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
      exact ⟨lk_set_self _ _ _, by omega⟩
    · refine (Inv.costP_seq (R := fun _ => True)
        (Inv.costP_callD lc_callee_hspan ?_) (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))).mono (by omega)
      intro u _ ⟨hn, hN⟩ vs' hvs' _
      obtain ⟨a1, r1, rfl, ha1, h1⟩ := evs_cons_inv hvs'
      obtain ⟨a2, r2, rfl, ha2, h2⟩ := evs_cons_inv h1
      rw [evs_nil] at h2; cases h2
      obtain ⟨x1, y1, -, -, rfl⟩ := Inv.ev_add2_inv ha1
      rw [ev_lw hn] at ha2; cases ha2
      exact ⟨x1 + y1, N, rfl, hN⟩
  · intro t ⟨hS, _⟩ hc0
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
    rw [ev_cw] at ha; rw [ev_lw hS.1] at hb; cases ha; cases hb
    exact ⟨hS, by have := notLower_false_lt hab; simpa using this⟩
  -- Branch 5: `var ll = b - 247; riLongTail riLongListRet`
  · refine Inv.costP_dec fun t _ ⟨hS, h247⟩ vll hvll _ => ?_
    rw [ev_sub2 (ev_lw hS.1) (ev_cw t 247)] at hvll; cases hvll
    set Ll := Bb - BitVec.ofNat 64 247
    have hLl8 : Ll.toNat ≤ 8 := by
      rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
    unfold riLongTail
    refine costP_failIf_seq (funRet_rlp_fail guestCtx_code)
      (R := fun u => u.locals.lookup (nm "ll") = some (.val (.word Ll)) ∧
        u.locals.lookup (nm "len") = some (.val (.word L)) ∧ Ll.toNat ≤ L.toNat - 1) ?_ ?_
    · intro u hu hc0
      subst hu
      have hl1 : (setVarHOLFinite (nm "ll") (.val (.word Ll)) t).locals.lookup (nm "len") = some (.val (.word L)) := by
        rw [lk_set_ne _ _ (by decide)]; exact hS.2.1
      obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
      rw [ev_sub2 (ev_lw hl1) (ev_cw _ 1)] at ha; rw [ev_lw (lk_set_self _ _ _)] at hb
      cases ha; cases hb
      have hle := lower_false_le hab
      have hLm1 : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
        rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
      exact ⟨lk_set_self _ _ _, hl1, by omega⟩
    · refine Band.costP_decCall (Pre := Rlp.RrlPre) Rlp.rrl_callee ?_ (funSpec_true _) ?_
      · rintro u _ ⟨hll, -, -⟩ vs' hvs' _
        obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
        obtain ⟨a2, r2, rfl, h2, -⟩ := evs_cons_inv h1
        rw [ev_lw hll] at h2; cases h2
        exact ⟨_, rfl, hLl8⟩
      · intro u _ ⟨hll, hlen, hLlL⟩ _ _ _ vn st _ _ _
        let u1 := setVarHOLFinite (nm "n") vn { st with locals := u.locals }
        have hn1 : u1.locals.lookup (nm "n") = some vn := lk_set_self _ _ _
        have hll1 : u1.locals.lookup (nm "ll") = some (.val (.word Ll)) := by
          rw [lk_set_ne _ _ (by decide)]; exact hll
        have hlen1 : u1.locals.lookup (nm "len") = some (.val (.word L)) := by
          rw [lk_set_ne _ _ (by decide)]; exact hlen
        refine costP_failIf_seq (funRet_rlp_fail guestCtx_code) (R := fun w => w = u1)
          (fun w hw _ => hw) ?_
        refine costP_failIf_seq (funRet_rlp_fail guestCtx_code)
          (R := fun w => ∃ N : BitVec 64, w.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ Hspan) ?_ ?_
        · intro w hw hc0
          subst hw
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
          intro w _ ⟨N, hn, hN⟩ vs' hvs' _
          obtain ⟨a1, r1, rfl, ha1, h1⟩ := evs_cons_inv hvs'
          obtain ⟨a2, r2, rfl, ha2, h2⟩ := evs_cons_inv h1
          rw [evs_nil] at h2; cases h2
          obtain ⟨x1, y1, z1, -, -, -, rfl⟩ := Inv.ev_add3_inv ha1
          rw [ev_lw hn] at ha2; cases ha2
          exact ⟨x1 + (y1 + z1), N, rfl, hN⟩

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

def bSlHspan : Nat := 1 + bLcHspan + (1 + 2 + ((Hspan + 1) * ((1 + 22 + 0) + 1) + 0))

theorem sl_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_list_to_slices") SlPreOrd bSlHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_list_to_slices (by decide) hl
  unfold slBody bSlHspan
  refine Band.costP_decCall lc_callee_hspan ?_ (funSpec_rlp_list_count_parsed guestCtx_code) ?_
  · rintro s _ ⟨hloc, P, N, hvs, hP, p, hp, hord, hPN⟩ vs' hvs' _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    rw [evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (by rw [ev_lv, hloc]; exact hB) evs_nil)] at hvs'
    cases hvs'
    have hhp := hord.2.1
    exact ⟨P, N, rfl, by unfold Hspan; omega⟩
  · rintro s _ ⟨hloc, P, N, hvs, hP, p, hp, hord, hPN⟩ vs' hvs' callee' v st hR _ _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    rw [evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (by rw [ev_lv, hloc]; exact hB) evs_nil)] at hvs'
    cases hvs'
    obtain ⟨C, rfl, hpar⟩ := hR _ rfl p hp hord P N rfl hP hPN
    have hCN : C.toNat ≤ Hspan := by
      have := parsed_le hpar
      have := hord.2.1
      unfold Hspan; omega
    refine Band.costP_decCallT cAlloc fun s1 _ hs1 va st2 => ?_
    subst hs1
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
    have hBodyCost : Cost σ guestCtx slLoopBody (1 + 22 + 0) := by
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
    refine Inv.CostP.pre (Inv.costP_while mu Hspan (fun _ h => h) (fun _ => rfl)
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

def bCompact : Nat := 68719476759
def bNodeBr : Nat := 9663676433
def bDsExt : Nat := 1 + bRiHspan + (1 + (1 + bCompact + (max (1 + bRiHspan + (1 + (1 + 3 + 0))) 0 + (1 + (1 + 2 + 0)))))
def bDsBr : Nat := 1 + (1 + bNodeBr + (1 + 2 + 0))
def bDsHspan : Nat := (1 + bRdfHspan + 1) + (1 + (1 + bSlHspan + (max bDsExt 0 + bDsBr)))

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
    have hDsBrCost : Cost σ guestCtx dsBr bDsBr := by
      unfold dsBr dsBrRec stk bDsBr bNodeBr
      exact (cost_seq (hGuard _ _)
        (cost_decCall cNodeBr
          (cost_decCall cScrAlloc
            (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
              (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                (cost_seq (cost_store _ _) (cost_return _))))))))))).mono (by omega)
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost hDsBrCost)
    refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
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
    -- Now bound `dsExt` at `s1`!
    refine (?_ : Inv.CostP σ guestCtx (fun w => w = s1) dsExt bDsExt) s1 hu rfl
    unfold dsExt bDsExt
    -- `pi = rlp_item(arr[0].p, arr[0].n)`
    refine Band.costP_decCall ri_callee_hspan ?_ (freshFoot_rlp_item guestCtx_code) ?_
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
      have hπ60 : π2.toNat < 2 ^ 60 := by
        obtain ⟨h0a, h0b⟩ := hslen 0 (by decide)
        unfold heapEnd at hHle; omega
      set t1 := setVarHOLFinite (nm "pi") (wv [π0, π1, π2, π3]) { st1 with locals := s1.locals }
      have hpi1 : t1.locals.lookup (nm "pi") = some (wv [π0, π1, π2, π3]) := lk_set_self _ _ _
      have harr_t1 : t1.locals.lookup (nm "arr") = some (.val (.word Ar)) := by
        rw [lk_set_ne _ _ (by decide)]; exact harr1
      have hp1' : ptrsOf t1 = some p1 := (Band.ptrsOf_glob rfl).trans hp1
      unfold dsPi
      refine Inv.costP_seq (R := fun w => w = t1) (Inv.costP_of_cost (hGuard _ _))
        (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
      -- `cn = compact_to_nibbles(pi.1, pi.2)`
      refine Band.costP_decCall (Pre := fun _ _ => True)
        (Inv.calleeCostP_of_calleeCost cCompact)
        (fun _ _ _ _ _ _ => trivial) (freshFoot_compact_to_nibbles guestCtx_code) ?_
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
      have hTail : Cost σ guestCtx (.seq (.ite (.cmp .equal (.rfield 1 (lv (nm "cn"))) (cw 0))
          (callD (nm "mpt_fail") [cw 7]) .skip)
          (.decCall (nm "rec") .one (nm "scratch_alloc") [cw 88] dsExtRec)) (1 + (1 + 2 + 0)) := by
        unfold dsExtRec stk
        exact (cost_seq (hGuard _ _)
          (cost_decCall cScrAlloc
            (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
              (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                (cost_return _))))))))).mono (by omega)
      refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost hTail)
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
        unfold dsLeaf stk
        exact (Inv.costP_of_cost (cost_seq (hGuard _ _)
          (cost_decCall cNodeLeaf
            (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))))).mono (by omega)

/-! ## 5. `_resolve_step` under `ResPreOrd` -/

def ResPreOrd (W : BitVec 64 → Nat → MemSafe.Mem → Prop) (H : Nat) (vs : List (ValueHOL 64))
    (s : State σ) : Prop :=
  ResPre W H vs s ∧ MemSafe.AllocOK s

def bNdbLookup23 : Nat := 44023414833
def bRsHspan : Nat := (1 + bRiHspan + 1) + (max (max 0 0 + (max 1 0 + (1 + bNdbLookup23 + (max (1 + 3 + 0) 0 + 0)))) 0 + 0)

theorem rs_callee_hspan {W : BitVec 64 → Nat → MemSafe.Mem → Prop} (H : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "_resolve_step") (ResPreOrd W H) bRsHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, Cc, rfl, -, -, -, hA, hB, hCc⟩ :=
    lookupCode_three code_resolve_step (by decide) (by decide) (by decide) hl
  unfold rsBody bRsHspan
  have hMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 := cMptFail
  refine Inv.costP_dec fun s _ ⟨hloc, ⟨db, P, N, hvs, hPb, hPN, p0, hp0, hHp, _⟩, ⟨p1, hp1, hord⟩⟩ _ _ _ => ?_
  rw [hp0] at hp1; cases hp1
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨-, rfl, rfl⟩ := hvs
  refine Inv.costP_dec fun s1 _ hs1 _ _ _ => ?_
  subst hs1
  have hphe : p0.hp ≤ heapEnd := hord.2.1
  have hTail : Cost σ guestCtx (.seq (.ite (.cmp .equal (.rfield 0 (lv (nm "it"))) (cw 0)) rsStr .skip)
      (.return (.rstruct [cw 1, lv (nm "p"), lv (nm "n"), cw 0])))
      (max (max 0 0 + (max 1 0 + (1 + bNdbLookup23 + (max (1 + 3 + 0) 0 + 0)))) 0 + 0) := by
    unfold rsStr rsNode
    have hG : Cost σ guestCtx (.ite (.cmp .notEqual (.rfield 2 (lv (nm "it"))) (cw 32))
        (callD (nm "mpt_fail") [cw 10]) .skip) (max 1 0) :=
      (cost_ite (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
    exact (cost_seq (cost_ite (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_seq hG (cost_decCall cNdbLookup
        (cost_seq (cost_ite (cost_decCall cNodeHash
          (cost_return _)) cost_skip) (cost_return _))))) cost_skip) (cost_return _)).mono (by unfold bNdbLookup23; omega)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hTail)
  unfold rsCall
  refine Inv.costP_call (Bh := 1) ri_callee_hspan ?_ ?_
  · rintro t _ ht vs' hvs' _
    have hp2 : t.locals.lookup (nm "p") = some (.val (.word P)) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hB
    have hn2 : t.locals.lookup (nm "n") = some (.val (.word N)) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hCc
    rw [evs_cons (ev_lw hp2) (evs_cons (ev_lw hn2) evs_nil)] at hvs'; cases hvs'
    exact ⟨P, N, rfl, by unfold Hspan; omega⟩
  · intro r hid hv hp hinfo
    simp only [Option.some.injEq, Prod.mk.injEq] at hinfo
    obtain ⟨-, -, -, rfl⟩ := hinfo
    exact (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)).mono (by omega)

/-! ## 6. `wdLoopBody` under `WI`, taking `max` over the 3 modes -/

def wdBbFast : Nat := max (1 + bDsHspan) (max (1 + bRsHspan) (1 + bRiHspan + 3))

theorem wdLoopBody_costP_fast {DB : BitVec 64} {H sp0 : Nat} :
    Inv.CostP σ guestCtx (WI NdbW DB H sp0) wdLoopBody wdBbFast := by
  have hMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 := cMptFail
  have hExtNode : CalleeCost σ guestCtx (nm "node_new_ext") 3 := cNodeExt
  have hGuard : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  unfold wdLoopBody wdBbFast
  refine costP_ite_max ?_ ?_ (Nat.le_max_left _ _) (Nat.le_max_right _ _)
  · -- Mode 1: `wdM1` calls `_decode_step(db, cur_p, cur_n)`
    unfold wdM1 wdM1K
    refine (Band.costP_decCall (Bk := 0) (ds_callee_hspan H) ?_ (funSpec_true _) ?_).mono (by omega)
    · rintro s _ ⟨⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩, hc1⟩ vs' hvs' _
      have hMo : Mo = 1 := by have := eq_of_then (ev_lw hloc.2.2.2.1) hc1; simpa using this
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
  · refine costP_ite_max ?_ ?_ (Nat.le_max_left _ _) (Nat.le_max_right _ _)
    · -- Mode 2: `wdM2` calls `_resolve_step(db, arr[slot].p, arr[slot].n)`
      unfold wdM2 wdM2K
      refine Inv.costP_dec fun s _ ⟨⟨⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩, _⟩, hc2⟩ va hva _ => ?_
      have hMo : Mo = 2 := by have := eq_of_then (ev_lw hloc.2.2.2.1) hc2; simpa using this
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
      refine (Band.costP_decCall (Bk := 0) (rs_callee_hspan (W := NdbW) H) ?_ (funSpec_true _) ?_).mono (by omega)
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
    · -- Mode 0: `wdM0` — only heavy call is `rlp_item(arr2[16])` inside `wdBrPop`!
      unfold wdM0
      refine costP_ite_max (Inv.costP_of_cost (cost_assign _ _ _)) ?_ (by omega) le_rfl
      intro s hs ⟨⟨⟨⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩, hc1⟩, hc2⟩, hcT⟩
      have hMo1 : Mo ≠ 1 := by have := ne_of_else (ev_lw hloc.2.2.2.1) hc1; simpa using this
      have hMo2 : Mo ≠ 2 := by have := ne_of_else (ev_lw hloc.2.2.2.1) hc2; simpa using this
      have hT : T ≠ 0 := by have := ne_of_else (ev_lw hloc.2.1) hcT; simpa using this
      obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, hres0, -, -⟩ := hcore
      obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
      obtain ⟨h1, h2, hrec, -⟩ := wChain_unfold hch hT
      have hT88 : T.toNat + 88 < 2 ^ 64 := by simp only [scratchEnd] at hsp0; omega
      refine (?_ : Inv.CostP σ guestCtx (fun u => u = s) _ _) s hs rfl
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
      refine (Inv.costP_seq (Ba := 0) (Bb := 1 + bRiHspan + 3) (R := fun t => F t ∧ PopInv s.memory T sp0 U t.memory)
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
      · have hExtCost : Cost σ guestCtx wdExt (1 + (1 + (1 + 3 + 0))) := by
          unfold wdExt wdExtCk wdExtK
          exact (cost_seq (hGuard _ _) (cost_dec (cost_seq (hGuard _ _)
            (cost_decCall hExtNode (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
              (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))))).mono (by omega)
        refine costP_ite_max (Inv.costP_of_cost hExtCost) ?_ (by unfold bRiHspan; omega) le_rfl
        -- `wdBranch` with `rd s.memory (T + 8) ≠ 1`
        intro t ht ⟨⟨⟨hA, hg, _⟩, hP⟩, hck⟩
        have hk1 := ld_else ((hA _ (by decide)).trans hloc.2.1) hck
        rw [rd_eq_of (hP.2 (BitVec.ofNat 64 8) (by decide))] at hk1
        have hkind : rd s.memory (T + 8) ≠ 1 := by simpa using hk1
        obtain ⟨b1, b2, hI16, hsl17⟩ := hrec.2.2 hkind
        set BR := rd s.memory (T + 16)
        set ARR := rd s.memory (T + 24)
        set I := rd s.memory (T + 32)
        set V := ARR.toNat + 272
        have hVT : V ≤ T.toNat := by omega
        refine (?_ : Inv.CostP σ guestCtx (fun u => u = t) wdBranch (1 + bRiHspan + 3)) t ht rfl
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
        -- 1. child slot store (0 ticks, preserves `F1 ∧ PopInv`)
        refine (Inv.costP_seq (Ba := 0) (Bb := 1 + bRiHspan + 3) (R := fun w => F1 w ∧ PopInv s.memory T sp0 V w.memory)
          (Inv.costP_of_cost (cost_store _ _)) ?_ ?_).mono (by omega)
        · refine hoare_post (hoare_store_low hF1 hT88 (fun w hw A' hA' => ?_)
            (fun w hw => wordE_lw ((hw.1 _ (by decide)).trans hloc.2.2.1))) (fun _ _ _ _ h _ => h.2)
          rw [ev_add3 (ev_lw hw.2.2.1) (ev_cw _ 32) (ev_mul2 (ev_lw hw.2.2.2) (ev_cw _ 8))] at hA'
          cases hA'
          have e : (BR + (BitVec.ofNat 64 32 + I * BitVec.ofNat 64 8)).toNat = BR.toNat + 32 + 8 * I.toNat := by
            rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_mul]; simp only [BitVec.toNat_ofNat]; omega
          rw [e]; exact ⟨by omega, Or.inr (by omega)⟩
        -- 2. occupancy count store (0 ticks, preserves `F1 ∧ PopInv`)
        refine (Inv.costP_seq (Ba := 0) (Bb := 1 + bRiHspan + 3) (R := fun w => F1 w ∧ PopInv s.memory T sp0 V w.memory)
          (Inv.costP_of_cost (cost_ite (cost_store _ _) cost_skip)) ?_ ?_).mono (by omega)
        · refine hoare_post (hoare_ite (hoare_pre (hoare_store_rec hF1 hT88 (by decide) (by decide) hVT
            htopF1 (fun w _ => wordE_op w _ _)) fun _ _ h => h.1)
            (hoare_skip fun _ _ h => ⟨rfl, h.1⟩)) (fun _ _ _ _ h _ => h.2)
        -- 3. `i = i + 1` (0 ticks, preserves `top = T` and `PopInv`)
        refine (Inv.costP_seq (Ba := 0) (Bb := 1 + bRiHspan + 3) (R := fun w => w.locals.lookup (nm "top") = some (.val (.word T)) ∧
            PopInv s.memory T sp0 V w.memory)
          (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_).mono (by omega)
        · refine hoare_assign fun w _ ⟨hw1, hPw⟩ _ _ _ _ => ⟨?_, hPw⟩
          rw [lk_set_ne _ _ (by decide)]; exact htopF1 w hw1
        -- 4. `if i < 16 { wdAdv } else { wdBrPop }`
        refine costP_ite_max (Inv.costP_of_cost (cost_seq (cost_store _ _)
          (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))) ?_ (by omega) le_rfl
        -- `wdBrPop`: `arr2 = ld (top + 24); bv = rlp_item(arr2[16].p, arr2[16].n); ...`
        unfold wdBrPop wdOccK wdBrFin
        refine Inv.costP_dec fun w _ ⟨⟨htopw, hPw⟩, _⟩ va hva _ => ?_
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

def decBGFast : Nat := (scratchEnd - heapEnd + 3 + 1) * (wdBbFast + 1) + 0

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
  refine Inv.CostP.pre (Inv.costP_while (I := WI NdbW db H p.sp) (wdMu p.sp) (scratchEnd - heapEnd + 3)
    (fun _ h => h) (fun _ => rfl)
    (Inv.CostP.pre wdLoopBody_costP_fast (fun _ _ h => h.1))
    (fun t ht ⟨hI, hc⟩ hg hr => (wd_step guestCtx_code wFrame_ndbW (hdsF H) (hrsF H) hriF
      (k := wdMu p.sp t) t ht ⟨hI, hc, rfl⟩ hg hr).1)
    (fun t _ hI hc => wdMu_le hI hc)
    (fun k t ht h hg hr => (wd_step guestCtx_code wFrame_ndbW (hdsF H) (hrsF H) hriF
      (k := k) t ht h hg hr).2)) fun t _ ht => ?_
  subst ht
  have hsp0 := hord.2.2.2.2.1
  refine ⟨p, 0, 0, 1, q, n, 1, H, (Band.ptrsOf_glob rfl).trans hp, ?_, hsp0, hHb, hWm, hord, le_rfl,
    le_rfl, hHp, wChain_zero _ _ _ _ _, fun h => absurd rfl h, fun _ => ⟨hqb, hqn⟩,
    fun h => absurd h (by decide)⟩
  refine ⟨?_, ?_, ?_, ?_, fun h => absurd h (by decide), fun _ => ⟨?_, ?_⟩, ?_⟩
  all_goals simp (disch := decide) only [lk_set_ne, lk_set_self]
  all_goals first | rfl | (rw [hloc]; exact hA)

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
  1 + bMemeq23 + (max 0 0 + (1 + bNdbLookup23 + (max (1 + 0 + 0) 0 +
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
