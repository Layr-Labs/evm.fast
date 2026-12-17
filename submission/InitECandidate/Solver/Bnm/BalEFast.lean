import InitECandidate.Solver.Bnm.BalE
import InitECandidate.Solver.Bnm.HtabKeysFast
import InitECandidate.Solver.Bnm.RlpPutFast
import InitECandidate.Solver.Bnm.U256FromBeFast
import InitECandidate.Solver.SortAddr.FastE
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Walk.HP23B
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Improvements.FourthCapturedSignedLoop

/-!
# Fast `bal_encode_account` (`Eb.cBbl`: `5.53 × 10^38 → 3.17 × 10^34`, `17,400×` drop!)

1. `htab_keys_ret_bound`: any returning call to `htab_keys(t)` returning `{out, n}` satisfies
   `n.toNat < 2^63 → n.toNat ≤ 2^32 + 2`, because every iteration `0 ≤ i < n` loads `order + i * 8`
   inside `guestCtx.memaddrs` (`DomBounded guestCtx`, width `2^35`, stride `8`).
2. `entryLoop_cost_div`: replaces `2^35 + 9` with `(2^35 + 8) / E + 2` via `cost_while_hitX_div`
   on `slotBody` (`E = 40`), `balSec` (`E = 40`), `nonceSec` (`E = 16`), and `codeSec` (`E = 24`).
3. `keysSec_cost_fast`: uses `htab_keys_cost_fast` (`4.15 × 10^19`), `htab_keys_ret_bound` on
   `filterLoop` (`≤ 2^32 + 2` iterations × `htab_has = 44,023,414,832` from `hd23B`) and on
   `keysLoop` (`kept ≤ rk.1 ≤ 2^32 + 2`), plus `entryLoop_cost_div` on `balSec`/`nonceSec`/`codeSec`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Compiler.Encoders.Asm
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedBalEncodeCore

variable {σ : Type}

/-! ## 1. Tight `rlp_encode_bytes` + small-RLP `entryBody` (`slot`/`bal` ≤ 50B, `nonce` ≤ 18B) -/

abbrev cRebT : Nat := 1 + 20 + (1 + CopyS.copyPriceT + 0)

theorem rlp_encode_bytes_costT : CalleeCost σ guestCtx (nm "rlp_encode_bytes") cRebT := by
  intro vs body callee rs hl
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some hl
  rw [guestCtx_code, code_reb] at hc
  have hb : body = rebBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hb]; unfold rebBody cRebT
  exact (cost_seq
    (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip)
    (cost_decCall RlpSmall.rlp_write_header_cost
      (cost_seq (callD_cost CopyS.memcpy_costT) (cost_return _)))).mono (by omega)

def cHHFast : Nat := 44023414832

theorem htab_has_fast : CalleeCost σ guestCtx (nm "htab_has") cHHFast :=
  calleeCost_of_tbl (InitECandidate.Solver.Walk.HChunk.hd23B_sound (σ := σ)).1 rfl

theorem htab_get_fast : CalleeCost σ guestCtx (nm "htab_get") cHHFast :=
  calleeCost_of_tbl (InitECandidate.Solver.Walk.HChunk.hd23B_sound (σ := σ)).1 rfl

def wrapCostFast : Nat := 3 + cL + CopyS.copyPriceT + 21

theorem wrapS_cost_fast (hc : CalleeCosts σ guestCtx) {hl b c : MlS} {k : ProgHOL 64} {Bk : Nat}
    (hk : Cost σ guestCtx k Bk) :
    Cost σ guestCtx (wrapS hl b c k) (wrapCostFast + Bk) := by
  unfold wrapS wrapCostFast
  exact (cost_decCall hc.rlp_list_header_len
    (cost_seq (callD_cost CopyS.memcpy_costT)
      (cost_seq (callD_cost RlpSmall.rlp_encode_list_header_cost)
        (cost_seq (cost_assign _ _ _) hk)))).mono (by omega)

def entryCostSmall : Nat := 5 + 20 + RlpPutFast.bRlpPutU256Fast + cL + Copy.Tiny.tinyCopy 50 + 21
def entryCostNonce : Nat := 5 + 20 + 20 + cL + Copy.Tiny.tinyCopy 18 + 21

private theorem entryBody_slot_cost_small (hc : CalleeCosts σ guestCtx)
    {i b lp e c hl : MlS} {E : Nat}
    (hcb : c ≠ b) (hwb : bW ≠ b) (hwc : bW ≠ c) (hhb : hl ≠ b) (hhc : hl ≠ c) :
    Cost σ guestCtx (entryBody i b lp e c hl E (AcceptedIvvhCalleeCore.nm "rlp_put_u256") [ld4 e 8])
      entryCostSmall := by
  apply Inv.cost_of_costP_true
  unfold entryBody stepW wrapS
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.costP_dec fun s _ _ vc hvc _ => ?_
  obtain ⟨B, c9, hB, h9, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hvc
  change ev s (cw 9) = some (.val (.word c9)) at h9
  rw [ev_cw] at h9; cases h9
  have hB' : s.locals.lookup b = some (.val (.word B)) := hB
  let Q0 (d : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
    t.locals.lookup b = some (.val (.word B)) ∧
    t.locals.lookup c = some (.val (.word (B + BitVec.ofNat 64 9 + d)))
  have hcp : Inv.CostP σ guestCtx (Q0 0)
      (.seq (callW (AcceptedIvvhCalleeCore.nm "rlp_encode_word") [AcceptedIvvhCalleeCore.lv c, .load .one (AcceptedIvvhCalleeCore.lv e)])
        (.seq (.assign .local c (.op .add [AcceptedIvvhCalleeCore.lv c, AcceptedIvvhCalleeCore.lv bW]))
          (.seq (callW (AcceptedIvvhCalleeCore.nm "rlp_put_u256") [AcceptedIvvhCalleeCore.lv c, ld4 e 8])
            (.seq (.assign .local c (.op .add [AcceptedIvvhCalleeCore.lv c, AcceptedIvvhCalleeCore.lv bW]))
              (.decCall hl .one (AcceptedIvvhCalleeCore.nm "rlp_list_header_len") [subE c b]
                (.seq (AcceptedBalEncodeCore.callD (AcceptedIvvhCalleeCore.nm "memcpy")
                    [.op .add [AcceptedIvvhCalleeCore.lv b, AcceptedIvvhCalleeCore.lv hl],
                     .op .add [AcceptedIvvhCalleeCore.lv b, AcceptedIvvhCalleeCore.cw 9], subE c b])
                  (.seq (AcceptedBalEncodeCore.callD (AcceptedIvvhCalleeCore.nm "rlp_encode_list_header")
                      [AcceptedIvvhCalleeCore.lv b, subE c b])
                    (.seq (.assign .local b (.op .add [AcceptedIvvhCalleeCore.lv b, AcceptedIvvhCalleeCore.lv hl, subE c b]))
                      (.assign .local i (.op .add [AcceptedIvvhCalleeCore.lv i, AcceptedIvvhCalleeCore.cw 1]))))))))))
      ((1 + 20 + 0) + (0 + ((1 + RlpPutFast.bRlpPutU256Fast + 0) + (0 +
        (1 + cL + ((1 + Copy.Tiny.tinyCopy 50 + 0) + ((1 + 21 + 0) + (0 + 0)))))))) := by
    refine Inv.costP_seq (R := fun u => ∃ w1 : BitVec 64, w1.toNat ≤ 9 ∧ Q0 0 u ∧ u.locals.lookup bW = some (.val (.word w1)))
      (Inv.costP_of_cost (cost_call (Bh := 0) RlpPutFast.rlp_encode_word_cost (by intro _ _ _ _ h; cases h))) ?_ ?_
    · refine hoare_callA RlpPutFast.rlp_encode_word_spec
        fun u _ ⟨huB, huC⟩ _ _ _ v _ hR _ _ _ => ?_
      obtain ⟨w1, rfl, hw1⟩ := hR v rfl
      refine ⟨w1, hw1, ⟨?_, ?_⟩, ?_⟩
      · show (setVarHOLFinite bW _ _).locals.lookup b = _; rw [TxAl.lk_setVar_ne hwb]; exact huB
      · show (setVarHOLFinite bW _ _).locals.lookup c = _; rw [TxAl.lk_setVar_ne hwc]; exact huC
      · show (setVarHOLFinite bW _ _).locals.lookup bW = _; exact lk_set_self _ _ _
    refine Inv.costP_seq (R := fun u => ∃ w1 : BitVec 64, w1.toNat ≤ 9 ∧ Q0 w1 u)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
    · refine hoare_assign fun u _ ⟨w1, hw1, ⟨huB, huC⟩, huW⟩ v hv _ _ => ?_
      rw [ev_add2 (show ev u (AcceptedIvvhCalleeCore.lv c) = _ from huC)
        (show ev u (AcceptedIvvhCalleeCore.lv bW) = _ from huW)] at hv
      cases hv
      refine ⟨w1, hw1, by rw [TxAl.lk_setVar_ne hcb]; exact huB, ?_⟩
      have h1 := lk_set_self u c (.val (.word (B + BitVec.ofNat 64 9 + 0 + w1)))
      simpa [BitVec.add_zero] using h1
    refine Inv.costP_seq (R := fun u => ∃ w1 w2 : BitVec 64, w1.toNat ≤ 9 ∧ w2.toNat ≤ 41 ∧ Q0 w1 u ∧ u.locals.lookup bW = some (.val (.word w2)))
      (Inv.costP_of_cost (cost_call (Bh := 0) RlpPutFast.rlp_put_u256_cost (by intro _ _ _ _ h; cases h))) ?_ ?_
    · refine hoare_callA RlpPutFast.rlp_put_u256_spec
        fun u _ ⟨w1, hw1, huB, huC⟩ _ _ _ v _ hR _ _ _ => ?_
      obtain ⟨w2, rfl, hw2⟩ := hR v rfl
      refine ⟨w1, w2, hw1, hw2, ⟨?_, ?_⟩, ?_⟩
      · show (setVarHOLFinite bW _ _).locals.lookup b = _; rw [TxAl.lk_setVar_ne hwb]; exact huB
      · show (setVarHOLFinite bW _ _).locals.lookup c = _; rw [TxAl.lk_setVar_ne hwc]; exact huC
      · show (setVarHOLFinite bW _ _).locals.lookup bW = _; exact lk_set_self _ _ _
    refine Inv.costP_seq (R := fun u => ∃ d : BitVec 64, d.toNat ≤ 50 ∧ Q0 d u)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
    · refine hoare_assign fun u _ ⟨w1, w2, hw1, hw2, ⟨huB, huC⟩, huW⟩ v hv _ _ => ?_
      rw [ev_add2 (show ev u (AcceptedIvvhCalleeCore.lv c) = _ from huC)
        (show ev u (AcceptedIvvhCalleeCore.lv bW) = _ from huW)] at hv
      cases hv
      refine ⟨w1 + w2, ?_, by rw [TxAl.lk_setVar_ne hcb]; exact huB, ?_⟩
      · rw [BitVec.toNat_add_of_lt (by omega)]; omega
      · rw [← BitVec.add_assoc]; exact lk_set_self _ _ _
    refine Spec.Mpt.costP_decCall hc.rlp_list_header_len (funSpec_true _) fun u _ ⟨d, hd, huB, huC⟩ _ _ _ v1 st1 _ _ => ?_
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) RlpSmall.rlp_encode_list_header_cost (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))
    refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (σ := σ) (M := 50) (by decide) guestCtx_code) ?_
    rintro t _ rfl vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨v3, r3, rfl, h3, h4⟩ := evs_cons_inv h2
    rw [evs_nil] at h4; cases h4
    have htB : (setVarHOLFinite hl v1 { st1 with locals := u.locals }).locals.lookup b = some (.val (.word B)) := by
      rw [TxAl.lk_setVar_ne hhb]; exact huB
    have htC : (setVarHOLFinite hl v1 { st1 with locals := u.locals }).locals.lookup c =
        some (.val (.word (B + BitVec.ofNat 64 9 + d))) := by
      rw [TxAl.lk_setVar_ne hhc]; exact huC
    have hsub : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals }) (subE c b) =
        some (.val (.word d)) := by
      unfold subE
      have h1 : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals }) (AcceptedIvvhCalleeCore.lv c) =
          some (.val (.word (B + BitVec.ofNat 64 9 + d))) := htC
      have h2 : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals })
          (.op .add [AcceptedIvvhCalleeCore.lv b, AcceptedIvvhCalleeCore.cw 9]) =
          some (.val (.word (B + BitVec.ofNat 64 9))) :=
        ev_add2 (show ev _ (AcceptedIvvhCalleeCore.lv b) = _ from htB)
          (show ev _ (AcceptedIvvhCalleeCore.cw 9) = _ from ev_cw _ 9)
      exact (ev_sub2 h1 h2).trans (by
        congr 3; rw [BitVec.add_comm (B + 9#64) d, BitVec.add_sub_cancel])
    rw [hsub] at h3; cases h3
    exact ⟨d, rfl, by omega⟩
  refine Inv.CostP.mono (Inv.CostP.pre hcp ?_) (by unfold entryCostSmall; omega)
  rintro t _ rfl
  refine ⟨by rw [TxAl.lk_setVar_ne hcb]; exact hB', ?_⟩
  simpa [BitVec.add_zero] using lk_set_self _ _ _

private theorem entryBody_nonce_cost_small (hc : CalleeCosts σ guestCtx)
    {i b lp e c hl : MlS} {E : Nat}
    (hcb : c ≠ b) (hwb : bW ≠ b) (hwc : bW ≠ c) (hhb : hl ≠ b) (hhc : hl ≠ c) :
    Cost σ guestCtx (entryBody i b lp e c hl E (AcceptedIvvhCalleeCore.nm "rlp_encode_word") [ld1 e 8])
      entryCostNonce := by
  apply Inv.cost_of_costP_true
  unfold entryBody stepW wrapS
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.costP_dec fun s _ _ vc hvc _ => ?_
  obtain ⟨B, c9, hB, h9, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hvc
  change ev s (cw 9) = some (.val (.word c9)) at h9
  rw [ev_cw] at h9; cases h9
  have hB' : s.locals.lookup b = some (.val (.word B)) := hB
  let Q0 (d : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
    t.locals.lookup b = some (.val (.word B)) ∧
    t.locals.lookup c = some (.val (.word (B + BitVec.ofNat 64 9 + d)))
  have hcp : Inv.CostP σ guestCtx (Q0 0)
      (.seq (callW (AcceptedIvvhCalleeCore.nm "rlp_encode_word") [AcceptedIvvhCalleeCore.lv c, .load .one (AcceptedIvvhCalleeCore.lv e)])
        (.seq (.assign .local c (.op .add [AcceptedIvvhCalleeCore.lv c, AcceptedIvvhCalleeCore.lv bW]))
          (.seq (callW (AcceptedIvvhCalleeCore.nm "rlp_encode_word") [AcceptedIvvhCalleeCore.lv c, ld1 e 8])
            (.seq (.assign .local c (.op .add [AcceptedIvvhCalleeCore.lv c, AcceptedIvvhCalleeCore.lv bW]))
              (.decCall hl .one (AcceptedIvvhCalleeCore.nm "rlp_list_header_len") [subE c b]
                (.seq (AcceptedBalEncodeCore.callD (AcceptedIvvhCalleeCore.nm "memcpy")
                    [.op .add [AcceptedIvvhCalleeCore.lv b, AcceptedIvvhCalleeCore.lv hl],
                     .op .add [AcceptedIvvhCalleeCore.lv b, AcceptedIvvhCalleeCore.cw 9], subE c b])
                  (.seq (AcceptedBalEncodeCore.callD (AcceptedIvvhCalleeCore.nm "rlp_encode_list_header")
                      [AcceptedIvvhCalleeCore.lv b, subE c b])
                    (.seq (.assign .local b (.op .add [AcceptedIvvhCalleeCore.lv b, AcceptedIvvhCalleeCore.lv hl, subE c b]))
                      (.assign .local i (.op .add [AcceptedIvvhCalleeCore.lv i, AcceptedIvvhCalleeCore.cw 1]))))))))))
      ((1 + 20 + 0) + (0 + ((1 + 20 + 0) + (0 +
        (1 + cL + ((1 + Copy.Tiny.tinyCopy 18 + 0) + ((1 + 21 + 0) + (0 + 0)))))))) := by
    refine Inv.costP_seq (R := fun u => ∃ w1 : BitVec 64, w1.toNat ≤ 9 ∧ Q0 0 u ∧ u.locals.lookup bW = some (.val (.word w1)))
      (Inv.costP_of_cost (cost_call (Bh := 0) RlpPutFast.rlp_encode_word_cost (by intro _ _ _ _ h; cases h))) ?_ ?_
    · refine hoare_callA RlpPutFast.rlp_encode_word_spec
        fun u _ ⟨huB, huC⟩ _ _ _ v _ hR _ _ _ => ?_
      obtain ⟨w1, rfl, hw1⟩ := hR v rfl
      refine ⟨w1, hw1, ⟨?_, ?_⟩, ?_⟩
      · show (setVarHOLFinite bW _ _).locals.lookup b = _; rw [TxAl.lk_setVar_ne hwb]; exact huB
      · show (setVarHOLFinite bW _ _).locals.lookup c = _; rw [TxAl.lk_setVar_ne hwc]; exact huC
      · show (setVarHOLFinite bW _ _).locals.lookup bW = _; exact lk_set_self _ _ _
    refine Inv.costP_seq (R := fun u => ∃ w1 : BitVec 64, w1.toNat ≤ 9 ∧ Q0 w1 u)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
    · refine hoare_assign fun u _ ⟨w1, hw1, ⟨huB, huC⟩, huW⟩ v hv _ _ => ?_
      rw [ev_add2 (show ev u (AcceptedIvvhCalleeCore.lv c) = _ from huC)
        (show ev u (AcceptedIvvhCalleeCore.lv bW) = _ from huW)] at hv
      cases hv
      refine ⟨w1, hw1, by rw [TxAl.lk_setVar_ne hcb]; exact huB, ?_⟩
      have h1 := lk_set_self u c (.val (.word (B + BitVec.ofNat 64 9 + 0 + w1)))
      simpa [BitVec.add_zero] using h1
    refine Inv.costP_seq (R := fun u => ∃ w1 w2 : BitVec 64, w1.toNat ≤ 9 ∧ w2.toNat ≤ 9 ∧ Q0 w1 u ∧ u.locals.lookup bW = some (.val (.word w2)))
      (Inv.costP_of_cost (cost_call (Bh := 0) RlpPutFast.rlp_encode_word_cost (by intro _ _ _ _ h; cases h))) ?_ ?_
    · refine hoare_callA RlpPutFast.rlp_encode_word_spec
        fun u _ ⟨w1, hw1, huB, huC⟩ _ _ _ v _ hR _ _ _ => ?_
      obtain ⟨w2, rfl, hw2⟩ := hR v rfl
      refine ⟨w1, w2, hw1, hw2, ⟨?_, ?_⟩, ?_⟩
      · show (setVarHOLFinite bW _ _).locals.lookup b = _; rw [TxAl.lk_setVar_ne hwb]; exact huB
      · show (setVarHOLFinite bW _ _).locals.lookup c = _; rw [TxAl.lk_setVar_ne hwc]; exact huC
      · show (setVarHOLFinite bW _ _).locals.lookup bW = _; exact lk_set_self _ _ _
    refine Inv.costP_seq (R := fun u => ∃ d : BitVec 64, d.toNat ≤ 18 ∧ Q0 d u)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
    · refine hoare_assign fun u _ ⟨w1, w2, hw1, hw2, ⟨huB, huC⟩, huW⟩ v hv _ _ => ?_
      rw [ev_add2 (show ev u (AcceptedIvvhCalleeCore.lv c) = _ from huC)
        (show ev u (AcceptedIvvhCalleeCore.lv bW) = _ from huW)] at hv
      cases hv
      refine ⟨w1 + w2, ?_, by rw [TxAl.lk_setVar_ne hcb]; exact huB, ?_⟩
      · rw [BitVec.toNat_add_of_lt (by omega)]; omega
      · rw [← BitVec.add_assoc]; exact lk_set_self _ _ _
    refine Spec.Mpt.costP_decCall hc.rlp_list_header_len (funSpec_true _) fun u _ ⟨d, hd, huB, huC⟩ _ _ _ v1 st1 _ _ => ?_
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) RlpSmall.rlp_encode_list_header_cost (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))
    refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (σ := σ) (M := 18) (by decide) guestCtx_code) ?_
    rintro t _ rfl vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨v3, r3, rfl, h3, h4⟩ := evs_cons_inv h2
    rw [evs_nil] at h4; cases h4
    have htB : (setVarHOLFinite hl v1 { st1 with locals := u.locals }).locals.lookup b = some (.val (.word B)) := by
      rw [TxAl.lk_setVar_ne hhb]; exact huB
    have htC : (setVarHOLFinite hl v1 { st1 with locals := u.locals }).locals.lookup c =
        some (.val (.word (B + BitVec.ofNat 64 9 + d))) := by
      rw [TxAl.lk_setVar_ne hhc]; exact huC
    have hsub : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals }) (subE c b) =
        some (.val (.word d)) := by
      unfold subE
      have h1 : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals }) (AcceptedIvvhCalleeCore.lv c) =
          some (.val (.word (B + BitVec.ofNat 64 9 + d))) := htC
      have h2 : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals })
          (.op .add [AcceptedIvvhCalleeCore.lv b, AcceptedIvvhCalleeCore.cw 9]) =
          some (.val (.word (B + BitVec.ofNat 64 9))) :=
        ev_add2 (show ev _ (AcceptedIvvhCalleeCore.lv b) = _ from htB)
          (show ev _ (AcceptedIvvhCalleeCore.cw 9) = _ from ev_cw _ 9)
      exact (ev_sub2 h1 h2).trans (by
        congr 3; rw [BitVec.add_comm (B + 9#64) d, BitVec.add_sub_cancel])
    rw [hsub] at h3; cases h3
    exact ⟨d, rfl, by omega⟩
  refine Inv.CostP.mono (Inv.CostP.pre hcp ?_) (by unfold entryCostNonce; omega)
  rintro t _ rfl
  refine ⟨by rw [TxAl.lk_setVar_ne hcb]; exact hB', ?_⟩
  simpa [BitVec.add_zero] using lk_set_self _ _ _

theorem entryLoop_cost_div {X : Ctx 64} (hX : DomBounded X) (hc : CalleeCosts σ X) {i n b lp e c hl : MlS}
    {E F : Nat} {f2 : MlS} {args2 : List (ExpHOL 64)} (hf : AcceptedIvvhCalleeCore.CalleeBound σ X f2 F)
    (hs : stepsB i true (entryBody i b lp e c hl E f2 args2) = true)
    (hk : keepsB lp (entryBody i b lp e c hl E f2 args2) = true)
    (hE1 : 1 ≤ E) (hE2 : E ≤ 4096)
    (hel : e ≠ lp) (hei : e ≠ i) (hcl : c ≠ lp) (hci : c ≠ i) (hce : c ≠ e) :
    Cost σ X (entryLoop i n b lp e c hl E f2 args2) (((2 ^ 35 + 8) / E + 2) * (entryCost F + 1)) := by
  unfold entryLoop
  exact cost_while_hitX_div hX hE1 hE2 (entryBody_cost hc hf) (entry_hits hel hei hcl hci hce) hs hk

def outerB3 : Nat :=
  4 + cHHFast + SortAddr.FastE.sortPriceE 40 40 + U256FromBeFast.bU256FromBe32 + RlpPutFast.bRlpPutU256Fast +
    ((2 ^ 35 + 8) / 40 + 2) * (entryCostSmall + 1) + 2 * wrapCostFast

theorem slotBody_cost3 (hX : DomBounded guestCtx) (hc : CalleeCosts σ guestCtx) :
    Cost σ guestCtx slotBody outerB3 := by
  have hi : Cost σ guestCtx
      (entryLoop bJ bN bCs bLp bE bC bHl 40 (AcceptedIvvhCalleeCore.nm "rlp_put_u256") [ld4 bE 8])
      (((2 ^ 35 + 8) / 40 + 2) * (entryCostSmall + 1)) := by
    unfold entryLoop
    exact cost_while_hitX_div hX (by decide) (by decide)
      (entryBody_slot_cost_small hc (by decide) (by decide) (by decide) (by decide) (by decide))
      (entry_hits (by decide) (by decide) (by decide) (by decide) (by decide)) (by rfl) (by rfl)
  have hp : Cost σ guestCtx slotBody
      (1 + cHHFast + ((1 + SortAddr.FastE.sortPriceE 40 40) + (1 + U256FromBeFast.bU256FromBe32 + ((1 + RlpPutFast.bRlpPutU256Fast) +
        (0 + (((2 ^ 35 + 8) / 40 + 2) * (entryCostSmall + 1) + (wrapCostFast + (wrapCostFast + 0)))))))) := by
    unfold slotBody
    exact cost_dec (cost_decCall htab_get_fast (cost_dec (cost_dec (cost_dec
      (cost_seq (SortAddr.FastE.sortCall_costE (Emin := 40) (M := 40) (by decide) (by decide) le_rfl le_rfl)
        (cost_dec (U256FromBeFast.cost_decCall_u256_32 (by decide)
          (cost_seq (callW_cost RlpPutFast.rlp_put_u256_cost)
            (cost_seq (cost_assign _ _ _)
              (cost_dec (cost_dec (cost_seq hi
                (wrapS_cost_fast hc (wrapS_cost_fast hc (cost_assign _ _ _)))))))))))))))
  have heq : 1 + cHHFast + ((1 + SortAddr.FastE.sortPriceE 40 40) + (1 + U256FromBeFast.bU256FromBe32 + ((1 + RlpPutFast.bRlpPutU256Fast) +
      (0 + (((2 ^ 35 + 8) / 40 + 2) * (entryCostSmall + 1) + (wrapCostFast + (wrapCostFast + 0))))))) = outerB3 := by
    unfold outerB3; omega
  rw [heq] at hp
  exact hp

/-! ## 2. Unconditional `FunRet` bound for `htab_keys`: `n.toNat < 2^63 → n.toNat ≤ 2^32 + 2` -/

abbrev hkCap : Nat := 2 ^ 32 + 2

private theorem hit_chain_le {A : BitVec 64 → Prop} {lo : BitVec 64} {L : Nat}
    (hdom : DomIn A lo L) (hL : L ≤ 2 ^ 35)
    {O : BitVec 64} {m : Nat}
    (hall : ∀ j, j ≤ m → Hit A (O + BitVec.ofNat 64 j * BitVec.ofNat 64 8)) :
    (O + BitVec.ofNat 64 m * BitVec.ofNat 64 8 - lo).toNat = (O - lo).toNat + 8 * m ∧
    (O - lo).toNat + 8 * m ≤ L + 8 := by
  have hsl : alignSlack 64 = 8 := by decide
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by rw [hsl]; omega
  induction m with
  | zero =>
    have h0 := hit_offset hdom hLs (hall 0 le_rfl)
    rw [hsl] at h0
    simp only [BitVec.zero_mul, BitVec.add_zero] at h0
    simp only [BitVec.zero_mul, BitVec.add_zero, Nat.mul_zero, Nat.add_zero]
    exact ⟨trivial, by omega⟩
  | succ k ih =>
    have ⟨heq, hle⟩ := ih (fun j hj => hall j (by omega))
    have hs := hit_offset hdom hLs (hall (k + 1) le_rfl)
    rw [hsl] at hs
    have hstep : O + BitVec.ofNat 64 (k + 1) * BitVec.ofNat 64 8 - lo =
        (O + BitVec.ofNat 64 k * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8 := by
      bv_omega
    have h8 : (BitVec.ofNat 64 8).toNat = 8 := by decide
    have hsum : (O + BitVec.ofNat 64 (k + 1) * BitVec.ofNat 64 8 - lo).toNat = (O - lo).toNat + 8 * k + 8 := by
      rw [hstep, BitVec.toNat_add, heq, h8, Nat.mod_eq_of_lt (by omega)]
    exact ⟨by omega, by omega⟩

private theorem signed_less_false_le {a b : BitVec 64}
    (ha : a.toNat < 2 ^ 63) (hb : b.toNat < 2 ^ 63)
    (h : wordCmpHOL .less a b = false) : b.toNat ≤ a.toNat := by
  simp only [wordCmpHOL, holAsmSignedLess] at h
  have h1 : a.toNat < 9223372036854775808 := by omega
  have h2 : b.toNat < 9223372036854775808 := by omega
  have h3 : (if a.toNat < 9223372036854775808 then
      if b.toNat < 9223372036854775808 then decide (a.toNat < b.toNat) else false
    else if b.toNat < 9223372036854775808 then true else decide (a.toNat < b.toNat)) = false := h
  rw [if_pos h1, if_pos h2] at h3
  have : ¬ a.toNat < b.toNat := by simpa using h3
  omega

private def HkRetI (vN vO : ValueHOL 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.locals.lookup (nm "n") = some vN ∧
  s.locals.lookup (nm "order") = some vO ∧
  ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧
    I.toNat ≤ hkCap ∧
    (I = 0 ∨ ∃ O : BitVec 64, vO = .val (.word O) ∧
      ∀ j, j < I.toNat → Hit guestCtx.memaddrs (O + BitVec.ofNat 64 j * BitVec.ofNat 64 8))

theorem htab_keys_ret_bound :
    FunRet σ guestCtx (nm "htab_keys")
      (fun _ v => ∃ Out vN : ValueHOL 64, v = .rStruct [Out, vN] ∧
        ∀ N : BitVec 64, vN = .val (.word N) → N.toNat < 2 ^ 63 → N.toNat ≤ hkCap) := by
  intro vs body callee shape hl s hs hloc htr v hrv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_htab_keys hl
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hH : Hoare σ guestCtx (fun _ => True) hkBody
      (fun r' _ => ∀ v', r' = some (.returned v') →
        ∃ Out vN : ValueHOL 64, v' = .rStruct [Out, vN] ∧
          ∀ N : BitVec 64, vN = .val (.word N) → N.toNat < 2 ^ 63 → N.toNat ≤ hkCap) := by
    unfold hkBody
    refine hoare_dec fun s0 _ _ _ _ _ => ?_
    refine hoare_dec fun s1 _ _ vN _ _ => ?_
    refine hoare_decCall (fun _ _ _ _ _ _ _ _ _ _ _ => trivial : FunRet σ guestCtx (nm "alloc") (fun _ _ => True)) ?_
    intro s2 _ hs2 _ _ vOut _ _ t2 ht2 hloc2
    subst hs2
    have hn2 : t2.locals.lookup (nm "n") = some vN := by
      rw [hloc2]; exact (lookup_update_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    have hrest : Hoare σ guestCtx (fun u => u = t2)
        (.dec (nm "keys") .one (.load .one (.op .add [lv (nm "t"), cw 32]))
          (.dec (nm "order") .one (.load .one (.op .add [lv (nm "t"), cw 48]))
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) hkLoopBody)
                (.return (.rstruct [lv (nm "out"), lv (nm "n")]))))))
        (fun r' _ => ∀ v', r' = some (.returned v') →
          ∃ Out vN : ValueHOL 64, v' = .rStruct [Out, vN] ∧
            ∀ N : BitVec 64, vN = .val (.word N) → N.toNat < 2 ^ 63 → N.toNat ≤ hkCap) := by
      refine hoare_dec fun s3 _ hs3 vK _ _ => ?_
      subst hs3
      refine hoare_dec fun s4 _ hs4 vO _ _ => ?_
      subst hs4
      refine hoare_dec fun s5 _ hs5 v0 hv0 _ => ?_
      subst hs5
      rw [ev_cw] at hv0; cases hv0
      have hbody : Hoare σ guestCtx
          (fun u => HkRetI vN vO u ∧ CondTrue u (.cmp .less (lv (nm "i")) (lv (nm "n"))))
          hkLoopBody
          (fun r' u => (r' = none → HkRetI vN vO u) ∧ (r' = some .continue → HkRetI vN vO u) ∧
            (r' = some .break → False) ∧ (∀ v', r' = some (.returned v') → False)) := by
        unfold hkLoopBody
        refine hoare_dec fun u hu ⟨⟨hn, ho, I, hi, hIcap, hIhit⟩, _⟩ vL hvL _ => ?_
        obtain ⟨w, hw, hm, -⟩ := ev_load_one hvL
        obtain ⟨O, I', hO', hI', hW⟩ := stride_inv hw
        rw [ho] at hO'; cases hO'
        rw [hi] at hI'; cases hI'
        have hhitI : Hit guestCtx.memaddrs (O + I * BitVec.ofNat 64 8) := by
          rw [← hW]; exact Or.inl (hu.2.1 ▸ hm)
        have hall : ∀ j, j ≤ I.toNat → Hit guestCtx.memaddrs (O + BitVec.ofNat 64 j * BitVec.ofNat 64 8) := by
          intro j hj
          by_cases hjeq : j = I.toNat
          · subst hjeq
            have hof : BitVec.ofNat 64 I.toNat = I := by simp [BitVec.ofNat_toNat]
            rw [hof]; exact hhitI
          · rcases hIhit with rfl | ⟨O', hOeq, hprev⟩
            · simp at hj hjeq; omega
            · cases hOeq; exact hprev j (by omega)
        have hIbound : I.toNat ≤ 2 ^ 32 + 1 := by
          have hch := (hit_chain_le hdom hL35 hall).2
          omega
        have hIp1 : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
          rw [BitVec.toNat_add]; simp; omega
        have hsub : ∀ u1, u1 = setVarHOLFinite (nm "leaf") vL u →
            u1.locals.lookup (nm "n") = some vN ∧ u1.locals.lookup (nm "order") = some (.val (.word O)) ∧
            u1.locals.lookup (nm "i") = some (.val (.word I)) := by
          intro u1 hu1; subst hu1
          refine ⟨?_, ?_, ?_⟩
          · rw [TxAl.lk_setVar_ne (by decide)]; exact hn
          · rw [TxAl.lk_setVar_ne (by decide)]; exact ho
          · rw [TxAl.lk_setVar_ne (by decide)]; exact hi
        refine hoare_pre (hoare_seq
          (R := fun r' u1 => r' = none ∧ u1.locals.lookup (nm "n") = some vN ∧
            u1.locals.lookup (nm "order") = some (.val (.word O)) ∧
            u1.locals.lookup (nm "i") = some (.val (.word I)))
          (hoare_callD (funSpec_true _) fun u1 _ h1 _ _ _ _ _ _ _ => ⟨rfl, h1⟩)
          (fun r' _ _ hr' _ hR => absurd hR.1 hr')
          (hoare_assign fun u1 _ ⟨_, hn1, ho1, hi1⟩ vi hvi _ => by
            have hi' : ev u1 (lv (nm "i")) = some (.val (.word I)) := hi1
            rw [ev_add2 hi' (ev_cw u1 1)] at hvi; cases hvi
            refine ⟨fun _ => ?_, (fun h => by cases h), (fun h => by cases h), (fun _ h => by cases h)⟩
            refine ⟨(lookup_resVarEq_ne _ _ (by decide)).trans ?_,
              (lookup_resVarEq_ne _ _ (by decide)).trans ?_,
              I + BitVec.ofNat 64 1,
              (lookup_resVarEq_ne _ _ (by decide)).trans (lk_set_self _ _ _),
              by unfold hkCap; omega, Or.inr ⟨O, rfl, fun j hj => hall j (by omega)⟩⟩
            · rw [TxAl.lk_setVar_ne (by decide)]; exact hn1
            · rw [TxAl.lk_setVar_ne (by decide)]; exact ho1)) (fun u1 _ hu1 => hsub u1 hu1)
      have hinit : HkRetI vN vO (setVarHOLFinite (nm "i") (.val (.word 0))
          (setVarHOLFinite (nm "order") vO (setVarHOLFinite (nm "keys") vK s3))) := by
        refine ⟨?_, ?_, 0, lk_set_self _ _ _, by decide, Or.inl rfl⟩
        · rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact hn2
        · rw [TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
      refine hoare_pre (hoare_seq
        (R := fun r' u => r' = none ∧ HkRetI vN vO u ∧ ev u (.cmp .less (lv (nm "i")) (lv (nm "n"))) = some (.val (.word 0)))
        (hoare_while (I := HkRetI vN vO) (fun _ h => h)
          (fun u hu hP htr' =>
            let ⟨h1, h2, h3, h4⟩ := hbody u hu hP htr'
            ⟨h1, h2, fun h => (h3 h).elim, fun v' h => (h4 v' h).elim⟩)
          (fun u _ hI hcf => ⟨rfl, hI, hcf⟩))
        (fun _ _ _ hr' _ hR => absurd hR.1 hr')
        (hoare_return fun u _ ⟨_, ⟨hn, _, I, hi, hIcap, _⟩, hcf⟩ v' hv' _ hret => by
          cases hret
          obtain ⟨vs', hvs', rfl⟩ : ∃ vs', evs u [lv (nm "out"), lv (nm "n")] = some vs' ∧ v' = .rStruct vs' := by
            simp only [ev, evalHOLExact] at hv'
            obtain ⟨vs', hvs', hvEq⟩ := Option.map_eq_some_iff.mp hv'
            exact ⟨vs', hvs', hvEq.symm⟩
          obtain ⟨vo, r1, rfl, -, hr1⟩ := evs_cons_inv hvs'
          obtain ⟨vn', r2, rfl, hvn', hr2⟩ := evs_cons_inv hr1
          rw [evs_nil] at hr2; cases hr2
          refine ⟨vo, vn', rfl, fun N hEq hN63 => ?_⟩
          subst hEq
          have hvN : ev u (lv (nm "n")) = some vN := hn
          rw [hvN] at hvn'; cases hvn'
          obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hcf
          have hi' : ev u (lv (nm "i")) = some (.val (.word I)) := hi
          rw [hi'] at ha; cases ha
          rw [hvN] at hb; cases hb
          have hle := signed_less_false_le (by unfold hkCap at hIcap; omega) hN63 hab
          omega))
        (fun u _ hu => hu ▸ hinit)
    exact hrest t2 ht2 rfl
  exact hH s hs trivial htr v hrv

/-! ## 3. Fast `keysSec` (`balSec`, `nonceSec`, `codeSec`, `keysLoop`, `filterLoop`) -/

def entryCostFast (F : Nat) : Nat := 5 + 20 + F + cL + CopyS.copyPriceT + 21

private theorem entryBody_cost_fast (hc : CalleeCosts σ guestCtx) {i b lp e c hl : MlS} {E F : Nat}
    {f2 : MlS} {args2 : List (ExpHOL 64)} (hf : AcceptedIvvhCalleeCore.CalleeBound σ guestCtx f2 F) :
    Cost σ guestCtx (entryBody i b lp e c hl E f2 args2) (entryCostFast F) := by
  unfold entryBody stepW wrapS entryCostFast
  refine (cost_dec (cost_dec (cost_seq (callW_cost RlpPutFast.rlp_encode_word_cost)
    (cost_seq (cost_assign _ _ _)
      (cost_seq (callW_cost hf)
        (cost_seq (cost_assign _ _ _)
          (cost_decCall hc.rlp_list_header_len
            (cost_seq (callD_cost CopyS.memcpy_costT)
              (cost_seq (callD_cost RlpSmall.rlp_encode_list_header_cost)
                (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))))))))).mono (by omega)

def listSecCostDivE (E EB : Nat) : Nat :=
  1 + SortAddr.FastE.sortPriceE E E + ((2 ^ 35 + 8) / E + 2) * (EB + 1) + wrapCost

theorem listSec_cost_divE (hc : CalleeCosts σ guestCtx) {off E EB : Nat}
    {l n lp e c hl1 hl2 f2 : MlS} {args2 : List (ExpHOL 64)} {k : ProgHOL 64} {Bk : Nat}
    (hs : stepsB bI true (entryBody bI bQ lp e c hl1 E f2 args2) = true)
    (hk : keepsB lp (entryBody bI bQ lp e c hl1 E f2 args2) = true)
    (hE1 : 1 ≤ E) (hE2 : E ≤ 40)
    (hel : e ≠ lp) (hei : e ≠ bI) (hcl : c ≠ lp) (hci : c ≠ bI) (hce : c ≠ e)
    (hb : Cost σ guestCtx (entryBody bI bQ lp e c hl1 E f2 args2) EB)
    (hkt : Cost σ guestCtx k Bk) :
    Cost σ guestCtx (listSec off E l n lp e c hl1 hl2 f2 args2 k) (listSecCostDivE E EB + Bk) := by
  have hi : Cost σ guestCtx (entryLoop bI n bQ lp e c hl1 E f2 args2)
      (((2 ^ 35 + 8) / E + 2) * (EB + 1)) := by
    unfold entryLoop
    exact cost_while_hitX_div guestCtx_bounded hE1 (by omega) hb
      (entry_hits hel hei hcl hci hce) hs hk
  have hp : Cost σ guestCtx (listSec off E l n lp e c hl1 hl2 f2 args2 k)
      ((1 + SortAddr.FastE.sortPriceE E E) + (0 + (0 + (((2 ^ 35 + 8) / E + 2) * (EB + 1) + (wrapCost + Bk))))) := by
    unfold listSec
    exact cost_dec (cost_dec (cost_dec
      (cost_seq (SortAddr.FastE.sortCall_costE (Emin := E) (M := E) hE1 (by omega) le_rfl le_rfl)
        (cost_seq (cost_assign _ _ _)
          (cost_seq (cost_assign _ _ _)
            (cost_seq hi (wrapS_cost hc hkt)))))))
  exact hp.mono (by unfold listSecCostDivE; omega)

def balTailCostFast : Nat :=
  listSecCostDivE 40 entryCostSmall + listSecCostDivE 16 entryCostNonce +
    listSecCostDivE 24 (entryCostFast cRebT) + (1 + wrapCost)

theorem balSec_cost_fast (hc : CalleeCosts σ guestCtx) :
    Cost σ guestCtx balSec balTailCostFast := by
  have ht : Cost σ guestCtx tailS (1 + wrapCost) := by
    unfold tailS
    exact (cost_seq (cost_call (Bh := 0) hc.heap_release (by intro _ _ _ _ h; cases h))
      (cost_dec (cost_decCall hc.rlp_list_header_len
        (cost_seq (cost_call (Bh := 0) hc.memcpy (by intro _ _ _ _ h; cases h))
          (cost_seq (cost_call (Bh := 0) hc.rlp_encode_list_header (by intro _ _ _ _ h; cases h))
            (cost_return _)))))).mono (by unfold wrapCost; omega)
  have hcode : Cost σ guestCtx codeSec (listSecCostDivE 24 (entryCostFast cRebT) + (1 + wrapCost)) :=
    listSec_cost_divE hc (by rfl) (by rfl) (by decide) (by decide)
      (by decide) (by decide) (by decide) (by decide) (by decide)
      (entryBody_cost_fast hc rlp_encode_bytes_costT) ht
  have hnonce : Cost σ guestCtx nonceSec (listSecCostDivE 16 entryCostNonce + (listSecCostDivE 24 (entryCostFast cRebT) + (1 + wrapCost))) :=
    listSec_cost_divE hc (by rfl) (by rfl) (by decide) (by decide)
      (by decide) (by decide) (by decide) (by decide) (by decide)
      (entryBody_nonce_cost_small hc (by decide) (by decide) (by decide) (by decide) (by decide)) hcode
  have hbal : Cost σ guestCtx balSec (listSecCostDivE 40 entryCostSmall + (listSecCostDivE 16 entryCostNonce + (listSecCostDivE 24 (entryCostFast cRebT) + (1 + wrapCost)))) :=
    listSec_cost_divE hc (by rfl) (by rfl) (by decide) (by decide)
      (by decide) (by decide) (by decide) (by decide) (by decide)
      (entryBody_slot_cost_small hc (by decide) (by decide) (by decide) (by decide) (by decide)) hnonce
  exact hbal.mono (by unfold balTailCostFast; omega)

private def filterBody : ProgHOL 64 :=
  match filterLoop with | .while _ b => b | p => p

private def keysBody' : ProgHOL 64 :=
  match keysLoop with | .while _ b => b | p => p

def filterBodyCostFast : Nat := 1 + cHHFast + (max (0 + 0) 0 + 0)
def keysBodyCostFast : Nat := 1 + U256FromBeFast.bU256FromBe32 + ((1 + RlpPutFast.bRlpPutU256Fast) + (0 + 0))

private theorem filterBody_cost_fast : Cost σ guestCtx filterBody filterBodyCostFast := by
  unfold filterBody filterLoop filterBodyCostFast
  exact cost_decCall htab_has_fast
    (cost_seq (cost_ite (cost_seq (cost_store _ _) (cost_assign _ _ _)) cost_skip) (cost_assign _ _ _))

private theorem keysBody_cost_fast :
    Cost σ guestCtx keysBody' keysBodyCostFast := by
  unfold keysBody' keysLoop keysBodyCostFast
  exact U256FromBeFast.cost_decCall_u256_32 (by decide)
    (cost_seq (callW_cost RlpPutFast.rlp_put_u256_cost) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))

/-- `filterLoop` keeps `bRk` and increases `bKept` by at most 1 per iteration (so `kept ≤ i ≤ hkCap`). -/
private def FilterI (Out : ValueHOL 64) (N : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.locals.lookup bRk = some (.rStruct [Out, .val (.word N)]) ∧
  ∃ I K : BitVec 64,
    s.locals.lookup bI = some (.val (.word I)) ∧
    s.locals.lookup bKept = some (.val (.word K)) ∧
    K.toNat ≤ I.toNat ∧ I.toNat ≤ hkCap

def keysSecCostFast : Nat :=
  1 + hkPriceFast +
    ((hkCap + 1) * (filterBodyCostFast + 1) +
      ((1 + SortAddr.FastE.sortPriceE 32 32) + (0 + (0 + ((hkCap + 1) * (keysBodyCostFast + 1) + (wrapCost + balTailCostFast))))))

theorem keysSec_cost_fast (hc : CalleeCosts σ guestCtx) :
    Cost σ guestCtx keysSec keysSecCostFast := by
  refine Inv.cost_of_costP_true ?_
  unfold keysSec keysSecCostFast
  refine Inv.costP_dec fun s0 _ _ _ _ _ => ?_
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) htab_keys_cost_fast)
    (fun _ _ _ _ _ _ => trivial) (funSpec_of_funRet htab_keys_ret_bound) ?_
  intro s1 _ _ _ _ _ vRk st1 hRet _ _
  refine Inv.costP_dec fun s2 _ hs2 vK hvK _ => ?_
  subst hs2
  change ev _ (cw 0) = some vK at hvK; rw [ev_cw] at hvK; cases hvK
  obtain ⟨Out, vN, rfl, hRet'⟩ := hRet _ rfl
  -- Check `filterLoop` + rest using `FilterI` when `vN = .val (.word N)`
  have hAfterFilter : Inv.CostP σ guestCtx
      (fun u => ∃ K : BitVec 64, u.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ hkCap)
      (.seq (AcceptedBalEncodeCore.callD (nm "sort_elems") [.rfield 0 (lv bRk), lv bKept, cw 32, cw 2, lv bTmp])
        (.seq (.assign .local bQ (.op .add [lv bP, cw 9]))
          (.seq (.assign .local bI (cw 0))
            (.seq keysLoop (wrapS bHl5 bP bQ balSec)))))
      ((1 + SortAddr.FastE.sortPriceE 32 32) + (0 + (0 + ((hkCap + 1) * (keysBodyCostFast + 1) + (wrapCost + balTailCostFast))))) := by
    refine Inv.costP_seq (R := fun u => ∃ K : BitVec 64, u.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ hkCap)
      (Inv.costP_of_cost (SortAddr.FastE.sortCall_costE (Emin := 32) (M := 32) (by decide) (by decide) le_rfl le_rfl))
      (hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ => fun _ => h) ?_
    refine Inv.costP_seq (R := fun u => ∃ K : BitVec 64, u.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ hkCap)
      (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun u _ ⟨K, hK, hKle⟩ _ _ _ => fun _ => ⟨K, by rw [TxAl.lk_setVar_ne (by decide)]; exact hK, hKle⟩) ?_
    refine Inv.costP_seq (R := fun u => ∃ K : BitVec 64, u.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ hkCap ∧
        u.locals.lookup bI = some (.val (.word 0)))
      (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun u _ ⟨K, hK, hKle⟩ v hv _ => fun _ => by
        rw [ev_cw] at hv; cases hv
        exact ⟨K, by rw [TxAl.lk_setVar_ne (by decide)]; exact hK, hKle, lk_set_self _ _ _⟩) ?_
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (wrapS_cost hc (balSec_cost_fast hc)))
    -- `keysLoop`: `while i < kept`, `kept ≤ hkCap`, `i` starts at 0 and steps by 1
    let KI : PanSemStateFiniteExact 64 σ → Prop := fun u =>
      ∃ K I : BitVec 64, u.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ hkCap ∧
        u.locals.lookup bI = some (.val (.word I)) ∧ I.toNat ≤ hkCap
    let kMu : PanSemStateFiniteExact 64 σ → Nat := fun u => hkCap - wordOf u bI
    have hstepK : ∀ u : PanSemStateFiniteExact 64 σ, InCtx u guestCtx → KI u →
        CondTrue u (.cmp .less (lv bI) (lv bKept)) →
        (evaluateHOLFiniteState u keysBody').1 = none ∨ (evaluateHOLFiniteState u keysBody').1 = some .continue →
        KI (evaluateHOLFiniteState u keysBody').2 ∧ kMu (evaluateHOLFiniteState u keysBody').2 < kMu u := by
      intro u _ ⟨K, I, hK, hKle, hI, hIle⟩ ⟨w, hw, hne⟩ htr
      obtain ⟨a, b, ha, hb, hab⟩ := ev_cmp_inv hw
      have hI' : ev u (lv bI) = some (.val (.word I)) := hI
      have hK' : ev u (lv bKept) = some (.val (.word K)) := hK
      rw [hI'] at ha; cases ha; rw [hK'] at hb; cases hb
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
      have hlt : I.toNat < K.toNat := by
        by_contra hge
        have hfalse : wordCmpHOL .less I K = false := by
          simp only [wordCmpHOL, holAsmSignedLess, Bool.eq_false_iff, ne_eq]
          rw [if_pos (by unfold hkCap at hIle; omega), if_pos (by unfold hkCap at hKle; omega)]
          simp [hge]
        rw [hfalse] at hab; exact hne hab
      have hI1 : (evaluateHOLFiniteState u keysBody').2.locals.lookup bI = some (.val (.word (I + 1))) := by
        have hs := stepsB_sound (σ := σ) bI true keysBody' (by decide_cbv)
        exact hs u I hI htr
      have hK1 : (evaluateHOLFiniteState u keysBody').2.locals.lookup bKept = some (.val (.word K)) :=
        (keepsB_sound (σ := σ) bKept keysBody' (by decide_cbv) u
          (by rcases htr with h | h <;> simp [LoopExit, h])).trans hK
      have hIp1 : (I + 1).toNat = I.toNat + 1 := by
        rw [BitVec.toNat_add]; simp; unfold hkCap at hIle; omega
      refine ⟨⟨K, I + 1, hK1, hKle, hI1, by omega⟩, ?_⟩
      simp only [kMu, wordOf, hI, hI1, hIp1]; omega
    unfold keysLoop
    refine Inv.CostP.pre (Inv.costP_while (I := KI) kMu hkCap (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost keysBody_cost_fast)
      (fun u hu ⟨hI, hc'⟩ _ hr => (hstepK u hu hI hc' hr).1)
      (fun _ _ _ _ => Nat.sub_le _ _)
      (fun k u hu ⟨hI, hc', hmu⟩ _ hr => by rw [← hmu]; exact (hstepK u hu hI hc' hr).2)) ?_
    rintro u _ ⟨K, hK, hKle, hI⟩
    exact ⟨K, 0, hK, hKle, hI, by decide⟩
  -- Now prove `i = 0; filterLoop; afterFilter`
  by_cases hNw : ∃ N : BitVec 64, vN = .val (.word N)
  · obtain ⟨N, rfl⟩ := hNw
    have hNbound : N.toNat < 2 ^ 63 → N.toNat ≤ hkCap := hRet' N rfl
    rw [← Nat.zero_add ((hkCap + 1) * (filterBodyCostFast + 1) +
      (1 + SortAddr.FastE.sortPriceE 32 32 + (0 + (0 + ((hkCap + 1) * (keysBodyCostFast + 1) + (wrapCost + balTailCostFast))))))]
    refine Inv.costP_seq (R := FilterI Out N) (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun u _ hu vi hvi _ => fun _ => by
        subst hu; change ev _ (cw 0) = some vi at hvi; rw [ev_cw] at hvi; cases hvi
        refine ⟨?_, 0, 0, lk_set_self _ _ _, ?_, le_rfl, by decide⟩
        · rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
        · rw [TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _) ?_
    -- Prove `filterLoop` step preserves `FilterI Out N` and decreases `hkCap - I`
    let fMu : PanSemStateFiniteExact 64 σ → Nat := fun u => hkCap - wordOf u bI
    have hFstep : Hoare σ guestCtx
        (fun u => FilterI Out N u ∧ CondTrue u (.cmp .less (lv bI) (.rfield 1 (lv bRk))))
        filterBody (fun r' u' => r' = none ∧ FilterI Out N u') := by
      unfold filterBody filterLoop
      refine hoare_decCall (fun _ _ _ _ _ _ _ _ _ _ _ => trivial : FunRet σ guestCtx (nm "htab_has") (fun _ _ => True)) ?_
      intro u _ ⟨⟨hrk, I, K, hI, hK, hKI, hIcap⟩, w, hw, hne⟩ _ _ vH _ _ t ht hloc
      obtain ⟨a, b, ha, hb, hab⟩ := ev_cmp_inv hw
      have hI' : ev u (lv bI) = some (.val (.word I)) := hI
      rw [hI'] at ha; cases ha
      have hrf := ev_rfield (show ev u (lv bRk) = some (.rStruct [Out, .val (.word N)]) from hrk) 1
      rw [hrf] at hb; cases hb
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
      have hIltN : I.toNat < N.toNat ∧ N.toNat < 2 ^ 63 := by
        have htrue : wordCmpHOL .less I N = true := by
          by_contra hf; simp at hf; rw [hf] at hab; exact hne hab
        simp only [wordCmpHOL, holAsmSignedLess] at htrue
        rw [if_pos (by unfold hkCap at hIcap; omega)] at htrue
        by_cases hN63 : N.toNat < 2 ^ (64 - 1)
        · rw [if_pos hN63, decide_eq_true_eq] at htrue; exact ⟨htrue, by omega⟩
        · rw [if_neg hN63] at htrue; cases htrue
      have hNle : N.toNat ≤ hkCap := hNbound hIltN.2
      have hIp1 : (I + 1).toNat = I.toNat + 1 := by
        rw [BitVec.toNat_add]; simp; unfold hkCap at hIcap; omega
      have hKp1 : (K + 1).toNat = K.toNat + 1 := by
        rw [BitVec.toNat_add]; simp; unfold hkCap at hIcap; omega
      have hrk_t : t.locals.lookup bRk = some (.rStruct [Out, .val (.word N)]) := by
        rw [hloc]; exact (lookup_update_ne _ _ (by decide)).trans hrk
      have hI_t : t.locals.lookup bI = some (.val (.word I)) := by
        rw [hloc]; exact (lookup_update_ne _ _ (by decide)).trans hI
      have hK_t : t.locals.lookup bKept = some (.val (.word K)) := by
        rw [hloc]; exact (lookup_update_ne _ _ (by decide)).trans hK
      have hseq : Hoare σ guestCtx (fun x => x = t)
          (.seq (.ite (.cmp .equal (lv bHasw) (cw 0))
              (.seq (.store (.op .add [.rfield 0 (lv bRk), .panop .mul [lv bKept, cw 32]])
                  (.load (.comb [.one, .one, .one, .one])
                    (.op .add [.rfield 0 (lv bRk), .panop .mul [lv bI, cw 32]])))
                (.assign .local bKept (.op .add [lv bKept, cw 1]))) .skip)
            (.assign .local bI (.op .add [lv bI, cw 1])))
          (fun r' x => r' = none ∧ FilterI Out N { x with locals := x.locals.resVarEq (bHasw, u.locals.lookup bHasw) }) :=
        hoare_seq (R := fun r' x => r' = none ∧ x.locals.lookup bRk = some (.rStruct [Out, .val (.word N)]) ∧
            x.locals.lookup bI = some (.val (.word I)) ∧
            ∃ K' : BitVec 64, x.locals.lookup bKept = some (.val (.word K')) ∧ K'.toNat ≤ I.toNat + 1)
          (hoare_ite
            (hoare_seq (R := fun r' x => r' = none ∧ x.locals.lookup bRk = some (.rStruct [Out, .val (.word N)]) ∧
                x.locals.lookup bI = some (.val (.word I)) ∧ x.locals.lookup bKept = some (.val (.word K)))
              (hoare_store fun x _ ⟨hx, _⟩ _ _ _ _ _ _ => by subst hx; exact ⟨rfl, hrk_t, hI_t, hK_t⟩)
              (fun _ _ _ hr' _ hR => absurd hR.1 hr')
              (hoare_assign fun x _ ⟨_, hrk1, hI1, hK1⟩ vk hvk _ => by
                have hK' : ev x (lv bKept) = some (.val (.word K)) := hK1
                rw [ev_add2 hK' (ev_cw x 1)] at hvk; cases hvk
                refine ⟨rfl, ?_, ?_, K + 1, lk_set_self _ _ _, by omega⟩
                · rw [TxAl.lk_setVar_ne (by decide)]; exact hrk1
                · rw [TxAl.lk_setVar_ne (by decide)]; exact hI1))
            (hoare_skip fun x _ ⟨hx, _⟩ => by subst hx; exact ⟨rfl, hrk_t, hI_t, K, hK_t, by omega⟩))
          (fun _ _ _ hr' _ hR => absurd hR.1 hr')
          (hoare_assign fun x _ ⟨_, hrk1, hI1, K', hK1, hK1le⟩ vi hvi _ => by
            have hI'' : ev x (lv bI) = some (.val (.word I)) := hI1
            rw [ev_add2 hI'' (ev_cw x 1)] at hvi; cases hvi
            have hrk2 : (setVarHOLFinite bI (.val (.word (I + 1))) x).locals.lookup bRk = some (.rStruct [Out, .val (.word N)]) := by
              rw [TxAl.lk_setVar_ne (by decide)]; exact hrk1
            have hI2 : (setVarHOLFinite bI (.val (.word (I + 1))) x).locals.lookup bI = some (.val (.word (I + 1))) :=
              lk_set_self _ _ _
            have hK2 : (setVarHOLFinite bI (.val (.word (I + 1))) x).locals.lookup bKept = some (.val (.word K')) := by
              rw [TxAl.lk_setVar_ne (by decide)]; exact hK1
            refine ⟨rfl, (lookup_resVarEq_ne _ _ (by decide)).trans hrk2,
              I + 1, K', (lookup_resVarEq_ne _ _ (by decide)).trans hI2,
              (lookup_resVarEq_ne _ _ (by decide)).trans hK2, by omega, by omega⟩)
      exact hseq t ht rfl
    refine Inv.costP_seq (R := fun u => ∃ K : BitVec 64, u.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ hkCap)
      ?_ ?_ hAfterFilter
    · change Inv.CostP σ guestCtx (FilterI Out N) (.while (.cmp .less (lv bI) (.rfield 1 (lv bRk))) filterBody) _
      refine Inv.costP_while (I := FilterI Out N) fMu hkCap (fun _ h => h) (fun _ => rfl)
        (Inv.costP_of_cost filterBody_cost_fast)
        (fun u hu ⟨hI, hc'⟩ htr _ => (hFstep u hu ⟨hI, hc'⟩ htr).2)
        (fun _ _ _ _ => Nat.sub_le _ _) ?_
      intro k u hu ⟨hI, hc', hmu⟩ htr htr'
      have hI2 := (hFstep u hu ⟨hI, hc'⟩ htr).2
      obtain ⟨-, I0, _, hI0, _, _, hI0cap⟩ := hI
      have hI1 : (evaluateHOLFiniteState u filterBody).2.locals.lookup bI = some (.val (.word (I0 + 1))) :=
        stepsB_sound (σ := σ) bI true filterBody (by decide_cbv) u I0 hI0 htr'
      have hI0lt : I0.toNat < hkCap := by
        obtain ⟨-, I1, _, hI1', _, _, hI1cap⟩ := hI2
        rw [hI1] at hI1'; cases hI1'
        have hIp1 : (I0 + 1).toNat = I0.toNat + 1 := by
          rw [BitVec.toNat_add]; simp; unfold hkCap at hI0cap; omega
        omega
      have hIp1 : (I0 + 1).toNat = I0.toNat + 1 := by
        rw [BitVec.toNat_add]; simp; unfold hkCap at hI0cap; omega
      rw [← hmu]; simp only [fMu, wordOf, hI0, hI1, hIp1]; omega
    · change Hoare σ guestCtx (FilterI Out N) (.while (.cmp .less (lv bI) (.rfield 1 (lv bRk))) filterBody) _
      refine hoare_while (I := FilterI Out N) (fun _ h => h)
        (fun u hu hP htr =>
          let ⟨h0, hI'⟩ := hFstep u hu hP htr
          ⟨fun _ => hI', (fun h => by rw [h0] at h; cases h),
           (fun h => by rw [h0] at h; cases h), (fun _ h => by rw [h0] at h; cases h)⟩)
        (fun _ _ ⟨_, I, K, _, hK, hKI, hIcap⟩ _ _ => ⟨K, hK, by omega⟩)
  · -- `vN` is not `.val (.word _)`: `.cmp .less (lv bI) (.rfield 1 (lv bRk))` evaluates to `none`
    have hfail : ∀ u : PanSemStateFiniteExact 64 σ,
        u.locals.lookup bRk = some (.rStruct [Out, vN]) →
        ev u (.cmp .less (AcceptedIvvhCalleeCore.lv bI) (.rfield 1 (AcceptedIvvhCalleeCore.lv bRk))) = none := by
      intro u hu
      by_contra hne
      obtain ⟨w, hw⟩ := Option.ne_none_iff_exists'.mp hne
      obtain ⟨_, b, _, hb, _⟩ := ev_cmp_inv hw
      have hrf := ev_rfield (show ev u (AcceptedIvvhCalleeCore.lv bRk) = some (.rStruct [Out, vN]) from hu) 1
      rw [hrf] at hb; cases hb
      exact hNw ⟨b, rfl⟩
    rw [← Nat.zero_add ((hkCap + 1) * (filterBodyCostFast + 1) +
      (1 + SortAddr.FastE.sortPriceE 32 32 + (0 + (0 + ((hkCap + 1) * (keysBodyCostFast + 1) + (wrapCost + balTailCostFast))))))]
    refine Inv.costP_seq (R := fun u => u.locals.lookup bRk = some (.rStruct [Out, vN]))
      (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun u _ hu _ _ _ => fun _ => by
        subst hu
        rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _) ?_
    refine Inv.costP_seq (R := fun _ => False) ?_ ?_ (fun _ _ h => h.elim)
    · intro u _ hbrk hgood
      unfold filterLoop at hgood
      rw [evaluateHOLFiniteState_eq_evaluate_def] at hgood
      dsimp only [PanSemStateFiniteExact.evalHOLFinite] at hgood
      have hf := hfail u hbrk; unfold ev at hf
      rw [hf] at hgood; simp at hgood
    · intro u _ hbrk hgood _
      unfold filterLoop at hgood
      rw [evaluateHOLFiniteState_eq_evaluate_def] at hgood
      dsimp only [PanSemStateFiniteExact.evalHOLFinite] at hgood
      have hf := hfail u hbrk; unfold ev at hf
      rw [hf] at hgood; simp at hgood

#eval ("outerB3", outerB3)
#eval ("balTailCostFast", balTailCostFast)
#eval ("keysSecCostFast", keysSecCostFast)
#print axioms slotBody_cost3
#print axioms htab_keys_ret_bound
#print axioms keysSec_cost_fast

end InitECandidate.Solver.Bnm
