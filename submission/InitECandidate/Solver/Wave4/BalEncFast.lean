import InitECandidate.Solver.Wave4.HtabKeysTyped
import InitECandidate.Solver.Wave4.SortN
import InitECandidate.Solver.Wave4.VbalFastG
import InitECandidate.Solver.Wave4.TxPutUltraFast
import InitECandidate.Solver.MemSafe.BalEnc.Main
import InitECandidate.Solver.MemSafe.CsrCost.TypedKeys
import InitECandidate.Solver.Improvements.FourthEncoderEntry
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.Bnm.BalEFast

/-!
# Wave 4: Typed ultra-fast `bal_encode_account` (`Eb.cBbl`: `666.8e24 → ~0.18e24`, **`~3,800×` drop**!)

Drop-in replacement for `FourthBalEncodeCallee.callee_cost` (`encoderCost = 339.16e18 → ~8.9e16`):
1. `sorted_keys32(sc, tmp)` and `htab_keys(sr)`: typed heap tables (`Wave4.HtabKeysTyped`).
2. `htab_get(sc, slot)` in `slotBody` and `htab_has(sc, key)` in `filterLoop`: typed `tHTl32`
   (`509` ticks vs `44.02B`, **86.5M× drop**).
3. `filterLoop` and `keysLoop`: bounded by `cap32 = 1,747,626` (vs `2^32 + 2`).
4. `sort_elems` in `slotBody`, `keysSec`, `balSec`, `nonceSec`, `codeSec`: count-bounded via
   `Wave4.SortN.sortCall_costN` using heap list caps (`tLSTc ≤ 6.29M`, `tLSTn ≤ 15.7M`,
   `tLSTk ≤ 10.49M`, `kept ≤ 1.75M`).
5. `rlp_put_u256` in `slotBody` and `balSec`: `Wave4.TxPutUltraFast.rlp_put_u256_cost_tiny`
   (`117` ticks vs `16,490`).
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option synthInstance.maxSize 100000
set_option maxHeartbeats 8000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedTactic false

namespace InitECandidate.Solver.Wave4.BalEncFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv hiding bP
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Helpers hiding bN
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Aw
open InitECandidate.Solver.MemSafe.BalEnc
open InitECandidate.Solver.Bnm
open InitECandidate.Solver.Wave4.HtabKeysTyped
open InitECandidate.Solver.Wave4.SortN
open InitECandidate.Solver.Wave4.VbalFastG
open InitECandidate.Solver.Wave4.TxPutUltraFast

variable {σ : Type}

/-! ## 1. Heap list-length bounds & `Htab.FindPre` from `AwInv` -/

abbrev capLstC : Nat := (MemSafe.heapEnd - heapBase) / 40  -- 6,291,456
abbrev capLstN : Nat := (MemSafe.heapEnd - heapBase) / 16  -- 15,728,640
abbrev capLstK : Nat := (MemSafe.heapEnd - heapBase) / 24  -- 10,485,760

/-- Any BAL list header (`tLSTc`, `tLSTn`, `tLSTk`) of `a.Γ0` has its array `x : tLSTAb`
inside `[heapBase, heapEnd)`, so `n * lstE T ≤ heapEnd - heapBase`. -/
theorem list_len_heap {a : AwE σ} (hc : CsE a) {t : State σ} (hinv : AwInv a t)
    {l : BitVec 64} {T : Nat} (hT : T ∈ Bal.balLstTys) (hfit : Fits a.Γ0 (.ptr T) l) :
    (rd t.memory (l + BitVec.ofNat 64 8)).toNat * lstE T ≤ MemSafe.heapEnd - heapBase := by
  obtain ⟨Γ', p', hG, hp, hE, -, -⟩ := hinv
  have hGc := csE_g hc hG
  obtain ⟨o, ho, hb, ht⟩ := hfit
  obtain ⟨o', ho', hb', ht', -⟩ := hE o ho
  have hTb : o'.ty ∈ Bal.balLstTys := by rw [ht', ht]; exact hT
  have hko : o'.ty ∈ lstTys := by
    simp only [Bal.balLstTys, List.mem_cons, List.not_mem_nil, or_false] at hTb
    rcases hTb with h | h | h <;> rw [h] <;> decide
  obtain ⟨pp, hpp, hord, hL, -, -, -, hW⟩ := hGc
  obtain ⟨-, -, -, hNC, -, x, hx, -, hxt, hxs⟩ := lstHooks_guestR.get Γ' t o' hko (hW o' ho')
  have hlbT : o'.base = l := hb'.trans hb
  have hN : Hooks.lN t.memory o' = rd t.memory (l + BitVec.ofNat 64 8) := by
    unfold Hooks.lN Obj.cell; rw [hlbT]; rfl
  rw [hN] at hNC
  have hxA : x.ty = tLSTAb := by
    simp only [Bal.balLstTys, List.mem_cons, List.not_mem_nil, or_false] at hTb
    rcases hxt with h | ⟨h1, _⟩
    · rw [h]; rcases hTb with ht1 | ht1 | ht1 <;> rw [ht1] <;> decide
    · exfalso; rcases hTb with ht1 | ht1 | ht1 <;> rw [ht1] at h1 <;> exact absurd h1 (by decide)
  have hlive := (hL.1 x hx).2.2.2.2
  rw [hxA] at hlive
  have hreg : (guestC.ty tLSTAb).region = .heap := by decide
  rw [hreg] at hlive
  change heapBase ≤ x.lo ∧ x.lo + x.size ≤ pp.hp at hlive
  have hhp : pp.hp ≤ MemSafe.heapEnd := hord.2.1
  have hET : lstE o'.ty = lstE T := by rw [ht', ht]
  rw [hET] at hxs
  have hNE : (rd t.memory (l + BitVec.ofNat 64 8)).toNat * lstE T ≤ x.size := by
    have := Nat.mul_le_mul_right (lstE T) hNC
    rw [Nat.mul_comm (lstE T)] at hxs
    omega
  omega

/-- Derive `Htab.FindPre` (`TableWF ∧ klen ≤ 60`) from `AwInv a s` and `Fits a.Γ0 (.ptr th) T`. -/
theorem findPre_of_aw {a : AwE σ} (hc : CsE a) {s : State σ} (hinv : AwInv a s)
    {th : Nat} (hth : th ∈ hdrTys) (hkl : htKL th = 32) {T K : BitVec 64}
    (hfit : Fits a.Γ0 (.ptr th) T) :
    Htab.FindPre [.val (.word T), .val (.word K)] s := by
  obtain ⟨Γ', p', hG, hp, hE, -, -⟩ := hinv
  have hGc := csE_g hc hG
  obtain ⟨o, ho, hb, ht⟩ := hfit
  obtain ⟨o', ho', hb', ht', -⟩ := hE o ho
  have hbT : o'.base = T := hb'.trans hb
  have htT : o'.ty = th := ht'.trans ht
  have hko : hkOf o'.ty = .tab := by rw [htT]; exact hkOf_of_tab hth
  obtain ⟨-, -, -, -, -, -, -, hW⟩ := hGc
  have htabW := (htabHooks_guestR (σ := σ)).get Γ' s o' hko (hW o' ho')
  have hwf := htabW.2.2.1
  have hklEq := htabW.2.2.2.2.2
  have hk32 : (Spec.Inv.hdr s.memory o'.base 0).toNat = 32 := by
    rw [hklEq, htT, hkl]; decide
  rw [hbT] at hwf hk32
  exact ⟨T, K, rfl, hwf, by omega⟩

private theorem signed_less_true_lt {x y : BitVec 64}
    (hx : x.toNat < 2 ^ 63) (hy : y.toNat < 2 ^ 63)
    (h : wordCmpHOL .less x y = true) : x.toNat < y.toNat := by
  simp only [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess,
    show (64 : Nat) - 1 = 63 by decide, hx, hy, ↓reduceIte, decide_eq_true_eq] at h
  exact h

/-! ## 2. Ultra-fast `entryBody` (`245` ticks), `while_cap_cost`, and `costP_wrapS` -/

abbrev entryCostUltra : Nat :=
  5 + 20 + bPutU256Tiny + AcceptedBalEncodeCore.cL + Copy.Tiny.tinyCopy 50 + 21

theorem entryBody_slot_cost_ultra (hc : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {i b lp e c hl : MlS} {E : Nat}
    (hcb : c ≠ b) (hwb : bW ≠ b) (hwc : bW ≠ c) (hhb : hl ≠ b) (hhc : hl ≠ c) :
    Cost σ guestCtx (entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8]) entryCostUltra := by
  apply Inv.cost_of_costP_true
  unfold entryBody stepW wrapS
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.costP_dec fun s _ _ vc hvc _ => ?_
  obtain ⟨B, c9, hB, h9, rfl⟩ := Spec.Inv.ev_add2_inv hvc
  change ev s (cw 9) = some (.val (.word c9)) at h9
  rw [ev_cw] at h9; cases h9
  have hB' : s.locals.lookup b = some (.val (.word B)) := hB
  let Q0 (d : BitVec 64) (t : State σ) : Prop :=
    t.locals.lookup b = some (.val (.word B)) ∧
    t.locals.lookup c = some (.val (.word (B + BitVec.ofNat 64 9 + d)))
  have hcp : Inv.CostP σ guestCtx (Q0 0)
      (.seq (callW (nm "rlp_encode_word") [lv c, .load .one (lv e)])
        (.seq (.assign .local c (.op .add [lv c, lv bW]))
          (.seq (callW (nm "rlp_put_u256") [lv c, ld4 e 8])
            (.seq (.assign .local c (.op .add [lv c, lv bW]))
              (.decCall hl .one (nm "rlp_list_header_len") [subE c b]
                (.seq (callD (nm "memcpy") [.op .add [lv b, lv hl], .op .add [lv b, cw 9], subE c b])
                  (.seq (callD (nm "rlp_encode_list_header") [lv b, subE c b])
                    (.seq (.assign .local b (.op .add [lv b, lv hl, subE c b]))
                      (.assign .local i (.op .add [lv i, cw 1]))))))))))
      ((1 + 20 + 0) + (0 + ((1 + bPutU256Tiny + 0) + (0 +
        (1 + AcceptedBalEncodeCore.cL + ((1 + Copy.Tiny.tinyCopy 50 + 0) + ((1 + 21 + 0) + (0 + 0)))))))) := by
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
      rw [ev_add2 (show ev u (lv c) = _ from huC) (show ev u (lv bW) = _ from huW)] at hv
      cases hv
      refine ⟨w1, hw1, by rw [TxAl.lk_setVar_ne hcb]; exact huB, ?_⟩
      have h1 := lk_set_self u c (.val (.word (B + BitVec.ofNat 64 9 + 0 + w1)))
      simpa [BitVec.add_zero] using h1
    refine Inv.costP_seq (R := fun u => ∃ w1 w2 : BitVec 64, w1.toNat ≤ 9 ∧ w2.toNat ≤ 41 ∧ Q0 w1 u ∧ u.locals.lookup bW = some (.val (.word w2)))
      (Inv.costP_of_cost (cost_call (Bh := 0) rlp_put_u256_cost_tiny (by intro _ _ _ _ h; cases h))) ?_ ?_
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
      rw [ev_add2 (show ev u (lv c) = _ from huC) (show ev u (lv bW) = _ from huW)] at hv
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
      have h1 : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals }) (lv c) =
          some (.val (.word (B + BitVec.ofNat 64 9 + d))) := htC
      have h2 : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals }) (.op .add [lv b, cw 9]) =
          some (.val (.word (B + BitVec.ofNat 64 9))) :=
        ev_add2 (show ev _ (lv b) = _ from htB) (show ev _ (cw 9) = _ from ev_cw _ 9)
      exact (ev_sub2 h1 h2).trans (by congr 3; rw [BitVec.add_comm (B + 9#64) d, BitVec.add_sub_cancel])
    rw [hsub] at h3; cases h3
    exact ⟨d, rfl, by omega⟩
  refine Inv.CostP.mono (Inv.CostP.pre hcp ?_) (by unfold entryCostUltra; omega)
  rintro t _ rfl
  refine ⟨by rw [TxAl.lk_setVar_ne hcb]; exact hB', ?_⟩
  simpa [BitVec.add_zero] using lk_set_self _ _ _

theorem while_cap_cost {i n : MlS} {body : ProgHOL 64} {Nmax B : Nat}
    (hNmax : Nmax < 2 ^ 63)
    (hbody : Cost σ guestCtx body B)
    (hstep : Steps σ i (· + BitVec.ofNat 64 1) body)
    (hkeep : Keeps σ n body) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup i = some (.val (.word 0)) ∧
        ∃ N : BitVec 64, s.locals.lookup n = some (.val (.word N)) ∧ N.toNat ≤ Nmax)
      (.while (.cmp .less (lv i) (lv n)) body)
      (Nmax * (B + 1)) := by
  let I : State σ → Prop := fun s =>
    ∃ I0 N : BitVec 64, s.locals.lookup i = some (.val (.word I0)) ∧
      s.locals.lookup n = some (.val (.word N)) ∧ I0.toNat ≤ N.toNat ∧ N.toNat ≤ Nmax
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup i, s.locals.lookup n with
    | some (.val (.word I0)), some (.val (.word N)) => N.toNat - I0.toNat
    | _, _ => 0
  have hlt : ∀ (s : State σ) (I0 N : BitVec 64),
      s.locals.lookup i = some (.val (.word I0)) →
      s.locals.lookup n = some (.val (.word N)) →
      I0.toNat ≤ N.toNat → N.toNat ≤ Nmax →
      CondTrue s (.cmp .less (lv i) (lv n)) → I0.toNat < N.toNat := by
    intro s I0 N hI hN hle hNm ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hI] at hx; cases hx
    rw [ev_lv, hN] at hy; cases hy
    exact signed_less_true_lt (by omega) (by omega) hxy
  refine Inv.CostP.pre (P := I) ?_ (fun s _ ⟨hI, N, hN, hNm⟩ => ⟨0, N, hI, hN, Nat.zero_le _, hNm⟩)
  refine AcceptedExactWhileCost.costP_while_exact (I := I) μ Nmax (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hbody) ?_ ?_ ?_ ?_
  · intro s _ ⟨⟨I0, N, hI, hN, hle, hNm⟩, hc⟩ _ hr
    have hl := hlt s I0 N hI hN hle hNm hc
    have hI1 := hstep s I0 hI hr
    have hN1 := (hkeep s (by rcases hr with h | h <;> simp [LoopExit, h])).trans hN
    have hadd : (I0 + 1).toNat = I0.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
    exact ⟨I0 + 1, N, hI1, hN1, by omega, hNm⟩
  · intro s _ ⟨I0, N, hI, hN, _, hNm⟩ _; simp only [μ, hI, hN]; omega
  · intro s _ ⟨I0, N, hI, hN, hle, hNm⟩ hc
    have hl := hlt s I0 N hI hN hle hNm hc
    simp only [μ, hI, hN]; omega
  · intro k s _ ⟨⟨I0, N, hI, hN, hle, hNm⟩, hc, hk⟩ _ hr
    have hl := hlt s I0 N hI hN hle hNm hc
    have hI1 := hstep s I0 hI hr
    have hN1 := (hkeep s (by rcases hr with h | h <;> simp [LoopExit, h])).trans hN
    have hadd : (I0 + BitVec.ofNat 64 1).toNat = I0.toNat + 1 := by
      rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
    simp only [μ, hI, hN] at hk
    simp only [μ, hI1, hN1, hadd]; omega

/-- Cost + `AwInv` transfer through `wrapS hl b c k` (mirrors `hoareG_wrap`). -/
theorem costP_wrapS {a : AwE σ} (hK : AwOK a)
    (hcb : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {hl b c : MlS} {k : ProgHOL 64} {fs fk : List Fct} {UB Bk : Nat} (hUB : UB ≤ 2 ^ 59)
    (hhb : hl ≠ b) (hhc : hl ≠ c) (hxf : ∀ f ∈ fs, hl ∉ f.vars)
    (hbc : ∀ m, Hs fs m → ∃ B C : BitVec 64, m.lookup b = some (.val (.word B)) ∧
      m.lookup c = some (.val (.word C)) ∧ a.h0 ≤ B.toNat ∧ B.toNat + 9 ≤ C.toNat ∧ C.toNat ≤ UB)
    (hnew : ∀ (m : Locals) (B C B' : BitVec 64), Hs fs m → m.lookup b = some (.val (.word B)) →
      m.lookup c = some (.val (.word C)) → B.toNat + 1 ≤ B'.toNat → B'.toNat ≤ C.toNat →
      B'.toNat ≤ B0 → Hs fk (m.update (b, .val (.word B'))))
    (hk : Inv.CostP σ guestCtx (APre a (Hs fk)) k Bk) :
    Inv.CostP σ guestCtx (APre a (Hs fs)) (wrapS hl b c k) (wrapCostFast + Bk) := by
  have hC := hX_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  let R3 : BitVec 64 → BitVec 64 → BitVec 64 → Prop := fun HL B C =>
    C.toNat - (B.toNat + 9) = 0 ∨ B.toNat + HL.toNat + (C.toNat - (B.toNat + 9)) ≤ domTop + 64
  have hfs' : ∀ m, Hs (Fct.bd hl 1 9 :: fs) m → Hs fs m :=
    fun m h => hs_mono h (fun f hf => List.mem_cons_of_mem _ hf)
  have hhl : ∀ m, Hs (Fct.bd hl 1 9 :: fs) m → Bd m hl 1 9 :=
    fun m h => h _ (List.mem_cons_self ..)
  unfold wrapS wrapCostFast
  refine Inv.CostP.mono (B := 1 + AcceptedBalEncodeCore.cL + ((1 + CopyS.copyPriceT + 0) + ((1 + 21 + 0) + (0 + Bk)))) ?_ (by omega)
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcb.rlp_list_header_len)
    (fun _ _ _ _ _ _ => trivial)
    (asp_of_footRet hK (footRet_list_header_len hC) (fun vs x hx => hx.elim)) ?_
  intro s _ hP vs hvs cal v st hR _ _
  have hret := hR (awInv_same hK hP.1 rfl rfl rfl rfl) trivial v rfl
  obtain ⟨B, C, hB, hCc, -, -, hCb⟩ := hbc _ hP.2
  obtain ⟨v0, vs', rfl, hv0, -⟩ := evs_cons_inv hvs
  rw [ev_subE (s := ({ s with locals := s.locals } : State σ)) hB hCc] at hv0
  cases hv0
  have hv := hret.2 _ rfl; subst hv
  have hH := hdrLen_le (n := (C - (B + BitVec.ofNat 64 9)).toNat) (BitVec.isLt _)
  have hHH : (BitVec.ofNat 64 (hdrLen (C - (B + BitVec.ofNat 64 9)).toNat)).toNat =
      hdrLen (C - (B + BitVec.ofNat 64 9)).toNat := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  have hP1 : APre a (Hs (Fct.bd hl 1 9 :: fs)) (setVarHOLFinite hl (.val (.word (BitVec.ofNat 64 (hdrLen (C - (B + BitVec.ofNat 64 9)).toNat)))) { st with locals := s.locals }) :=
    ⟨awInv_same hK hret.1 rfl rfl rfl rfl, hs_cons (bd_new _ _ _ (by omega) (by omega)) (hs_upd hxf hP.2)⟩
  refine Inv.CostP.pre (P := APre a (Hs (Fct.bd hl 1 9 :: fs))) ?_ (fun t _ ht => ht ▸ hP1)
  refine Inv.costP_seq (R := APre a (Hs (Fct.rel3 hl b c R3 :: Fct.bd hl 1 9 :: fs)))
    (Inv.costP_of_cost (cost_call (Bh := 0) CopyS.memcpy_costT (by intro _ _ _ _ h; cases h))) ?_ ?_
  · refine Frames.hoare_of_hoareG (hoareG_callAs hK (asp_memcpy hK hC hA hT)
        (L := Hs (Fct.bd hl 1 9 :: fs)) (L' := Hs (Fct.rel3 hl b c R3 :: Fct.bd hl 1 9 :: fs))
        (Ret' := fun _ => False) ?_ ?_) |> fun hh =>
        fun s2 hs2 hp2 ht2 hr => (hh s2 hs2 hp2 ht2).2.1 hr
    · intro s2 _ hP2 vs2 hvs2 _
      obtain ⟨B2, C2, hB2, hCc2, h1, h2, h3⟩ := hbc _ (hfs' _ hP2.2)
      obtain ⟨HL, hHL, g1, g2⟩ := hhl _ hP2.2
      obtain ⟨v1, v2, v3, rfl, e1, e2, e3⟩ := evs_three hvs2
      rw [ev_add2 (ev_lw hB2) (ev_lw hHL)] at e1
      rw [ev_add2 (ev_lw hB2) (ev_cw _ 9)] at e2
      rw [ev_subE hB2 hCc2] at e3
      cases e1; cases e2; cases e3
      exact ⟨B2 + HL, C2 - (B2 + BitVec.ofNat 64 9), rfl, rfl, by bv_omega, by bv_omega⟩
    · intro s2 vs2 _ _ hL hvs2 hRet
      obtain ⟨B2, C2, hB2, hCc2, h1, h2, h3⟩ := hbc _ (hfs' _ hL)
      obtain ⟨HL, hHL, g1, g2⟩ := hhl _ hL
      obtain ⟨v1, v2, v3, rfl, e1, e2, e3⟩ := evs_three hvs2
      rw [ev_add2 (ev_lw hB2) (ev_lw hHL)] at e1
      rw [ev_add2 (ev_lw hB2) (ev_cw _ 9)] at e2
      rw [ev_subE hB2 hCc2] at e3
      cases e1; cases e2; cases e3
      have hr := hRet (B2 + HL) (C2 - (B2 + BitVec.ofNat 64 9)) rfl rfl
      refine hs_cons ⟨HL, B2, C2, hHL, hB2, hCc2, ?_⟩ hL
      show C2.toNat - (B2.toNat + 9) = 0 ∨ B2.toNat + HL.toNat + (C2.toNat - (B2.toNat + 9)) ≤ domTop + 64
      rcases hr with hr | hr
      · left; bv_omega
      · right; bv_omega
  refine Inv.costP_seq (R := APre a (Hs (Fct.bd b 0 (domTop + 7) :: Fct.rel3 hl b c R3 :: Fct.bd hl 1 9 :: fs)))
    (Inv.costP_of_cost (cost_call (Bh := 0) RlpSmall.rlp_encode_list_header_cost (by intro _ _ _ _ h; cases h))) ?_ ?_
  · refine Frames.hoare_of_hoareG (hoareG_callAs hK (asp_writer hK (footRet_encode_list_headerA hC hA hT))
        (L := Hs (Fct.rel3 hl b c R3 :: Fct.bd hl 1 9 :: fs))
        (L' := Hs (Fct.bd b 0 (domTop + 7) :: Fct.rel3 hl b c R3 :: Fct.bd hl 1 9 :: fs))
        (Ret' := fun _ => False) ?_ ?_) |> fun hh =>
        fun s2 hs2 hp2 ht2 hr => (hh s2 hs2 hp2 ht2).2.1 hr
    · intro s2 _ hP2 vs2 hvs2 _
      obtain ⟨B2, C2, hB2, hCc2, h1, h2, h3⟩ := hbc _ (hfs' _ (hs_mono hP2.2 (fun f hf => List.mem_cons_of_mem _ hf)))
      obtain ⟨v1, vs', rfl, e1, -⟩ := evs_cons_inv hvs2
      rw [ev_lw hB2] at e1; cases e1
      exact ⟨B2, rfl, h1, by bv_omega⟩
    · intro s2 vs2 _ _ hL hvs2 hRet
      obtain ⟨B2, C2, hB2, hCc2, h1, h2, h3⟩ := hbc _ (hfs' _ (hs_mono hL (fun f hf => List.mem_cons_of_mem _ hf)))
      obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs2
      rw [ev_lw hB2] at e1; cases e1
      have hY : ∃ Y : BitVec 64, v2 = .val (.word Y) := by
        rw [ev_subE hB2 hCc2] at e2; cases e2; exact ⟨_, rfl⟩
      obtain ⟨Y2, rfl⟩ := hY
      have hr := (hRet B2 Y2 rfl rfl).1
      unfold InD at hr
      exact hs_cons ⟨B2, hB2, Nat.zero_le _, by omega⟩ hL
  refine Inv.costP_seq (R := APre a (Hs fk)) (Inv.costP_of_cost (cost_assign _ _ _)) ?_ hk
  refine Frames.hoare_of_hoareG (hoareG_assignA hK
      (L := Hs (Fct.bd b 0 (domTop + 7) :: Fct.rel3 hl b c R3 :: Fct.bd hl 1 9 :: fs))
      (L' := Hs fk) (Ret := fun _ => False) ?_) |> fun hh => fun s2 hs2 hp2 ht2 hr => (hh s2 hs2 hp2 ht2).2.1 hr
  intro s2 _ hL v hv
  have hfsL := hfs' _ (hs_mono hL (fun f hf => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hf)))
  obtain ⟨B2, C2, hB2, hCc2, h1, h2, h3⟩ := hbc _ hfsL
  obtain ⟨HL, hHL, g1, g2⟩ := hhl _ (hs_mono hL (fun f hf => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hf)))
  obtain ⟨HL', B', C', hHL', hB', hC', hR3⟩ := hL (Fct.rel3 hl b c R3) (by simp)
  obtain ⟨B'', hB'', -, hBd⟩ := hL (Fct.bd b 0 (domTop + 7)) (by simp)
  rw [hHL] at hHL'; cases hHL'
  rw [hB2] at hB' hB''; cases hB'; cases hB''
  rw [hCc2] at hC'; cases hC'
  have hadd3 : ev s2 (.op .add [lv b, lv hl, subE c b]) =
      some (.val (.word (B2 + HL + (C2 - (B2 + BitVec.ofNat 64 9))))) := by
    have eB : ev s2 (lv b) = some (.val (.word B2)) := ev_lw hB2
    have eHL : ev s2 (lv hl) = some (.val (.word HL)) := ev_lw hHL
    have eS := ev_subE hB2 hCc2
    have h3 := ev_add3 eB eHL eS
    simpa [BitVec.add_assoc] using h3
  rw [hadd3] at hv; cases hv
  refine hnew _ B2 C2 _ hfsL hB2 hCc2 ?_ ?_ ?_
  · bv_omega
  · bv_omega
  · rcases hR3 with hR3 | hR3 <;> (unfold B0 domTop at *; bv_omega)

/-- Convenience wrapper for calling `sort_elems(a, b, E, 0, tmp)` with `b ≤ Nmax`. -/
private theorem sortCall_costN {Nmax Emin M mode : Nat} {a b tmp : ExpHOL 64}
    (hNmax : Nmax < 2 ^ 60) (hEmin : 1 ≤ Emin) (hM : M ≤ 4096)
    (hE1 : Emin ≤ M) (hE2 : M ≤ Emin) :
    Inv.CostP σ guestCtx
      (fun s => ∃ N : BitVec 64, ev s b = some (.val (.word N)) ∧ N.toNat ≤ Nmax)
      (callD (nm "sort_elems") [a, b, cw M, cw mode, tmp])
      (1 + sortPriceN Nmax M) := by
  refine (Inv.costP_callD (sort_costP_N_guest hNmax hM) fun s _ ⟨N, hNb, hNle⟩ vs hvs _ => ?_).mono (by omega)
  obtain ⟨v1, v2, v3, v4, v5, rfl, _, e2, e3, e4, _⟩ := evs_five hvs
  rw [hNb] at e2; rw [ev_cw] at e3 e4; cases e2; cases e3; cases e4
  exact ⟨N, BitVec.ofNat 64 M, rfl, rfl, hNle,
    by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega,
    by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]⟩

/-! ## 3. Ultra-fast `slotBody` (`~38.1B` vs `55.6T`, **1,460× drop**) -/

abbrev slotBodyUltra : Nat :=
  1 + Htab.bGetFast +
    ((1 + sortPriceN capLstC 40) +
      (1 + U256FromBeFast.bU256FromBe32 +
        ((1 + bPutU256Tiny) +
          (0 + (capLstC * (entryCostUltra + 1) + (wrapCostFast + (wrapCostFast + 0)))))))

theorem slotBody_cost_ultra {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcb : AcceptedBalEncodeCore.CalleeCosts σ guestCtx) :
    Inv.CostP σ guestCtx
      (fun s => AwInv a s ∧ ∃ SC : BitVec 64, s.locals.lookup bSc = some (.val (.word SC)) ∧
        Fits a.Γ0 (.ptr tHTl32) SC)
      slotBody slotBodyUltra := by
  have hEntry : Cost σ guestCtx
      (entryBody bJ bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8]) entryCostUltra :=
    entryBody_slot_cost_ultra hcb (by decide) (by decide) (by decide) (by decide) (by decide)
  unfold slotBody slotBodyUltra
  -- slot = ...
  refine Inv.costP_dec fun s0 hs0 ⟨hinv0, SC, hSc0, hfitSc⟩ vSlot _ hshSlot => ?_
  obtain ⟨SLOT, rfl⟩ := val_of_shapeEq_one hshSlot
  -- m = htab_get(sc, slot)
  refine Inv.CostP.pre (P := fun s => AwInv a s ∧
      s.locals.lookup bSc = some (.val (.word SC)) ∧ s.locals.lookup bSlot = some (.val (.word SLOT))) ?_
    (fun t _ ht => by
      subst ht
      exact ⟨awInv_same hK hinv0 rfl rfl rfl rfl, (lk_set_ne _ _ (by decide)).trans hSc0, lk_set_self _ _ _⟩)
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (asp_htab_get hK hc) ?_
  · intro s _ ⟨hinv, hSc, hSl⟩ vs hvs _
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
    rw [ev_lw hSc] at e1; rw [ev_lw hSl] at e2; cases e1; cases e2
    exact findPre_of_aw hc hinv (by decide) (by decide) hfitSc
  intro s1 hs1 ⟨hinv1, hSc1, hSl1⟩ vs1 hvs1 cal1 vM st1 hRM _ hshM
  obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs1
  rw [ev_lw hSc1] at e1; rw [ev_lw hSl1] at e2; cases e1; cases e2
  have hretM := hRM (awInv_same hK hinv1 rfl rfl rfl rfl) ⟨SC, SLOT, rfl, hfitSc⟩ vM rfl
  obtain ⟨A, B, rfl⟩ := rstruct_of_shape' hshM
  have hAB := hretM.2 A B rfl
  -- l = m.1
  refine Inv.costP_dec fun s2 hs2 hs2eq vL hvL _ => ?_
  subst hs2eq
  have hm2 : (setVarHOLFinite bM (.rStruct [.val (.word A), .val (.word B)]) { st1 with locals := s1.locals }).locals.lookup bM =
      some (.rStruct [.val (.word A), .val (.word B)]) := lk_set_self _ _ _
  rw [ev_rfield (Struct.ev_lw' hm2) 1] at hvL
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero] at hvL
  cases hvL
  -- n = lds (l + 8)
  refine Inv.costP_dec fun s3 hs3 hs3eq vN hvN _ => ?_
  subst hs3eq
  obtain ⟨wN, hwN, hdN, rfl⟩ := Struct.ev_load1_inv hvN
  have hL3 : (setVarHOLFinite bL (.val (.word B))
      (setVarHOLFinite bM (.rStruct [.val (.word A), .val (.word B)]) { st1 with locals := s1.locals })).locals.lookup bL =
      some (.val (.word B)) := lk_set_self _ _ _
  rw [ev_add2 (ev_lw hL3) (ev_cw _ 8)] at hwN; cases hwN
  have hFitL : Fits a.Γ0 (.ptr tLSTc) B := by
    by_cases hA0 : A = 0
    · exfalso
      have hB0 : B = 0 := hAB.2 hA0
      subst hB0
      have := nullSafe_guestCtx _ (hs3.2.1 ▸ hdN)
      revert this; simp [heapBase]
    · exact hAB.1 hA0
  have hinv3 : AwInv a (setVarHOLFinite bL (.val (.word B))
      (setVarHOLFinite bM (.rStruct [.val (.word A), .val (.word B)]) { st1 with locals := s1.locals })) :=
    awInv_same hK hretM.1 rfl rfl rfl rfl
  have hNcap : (rd st1.memory (B + BitVec.ofNat 64 8)).toNat ≤ capLstC := by
    have h40 := list_len_heap hc hinv3 (T := tLSTc) (by decide) hFitL
    have hE40 : lstE tLSTc = 40 := by decide
    rw [hE40] at h40
    change (rd st1.memory (B + BitVec.ofNat 64 8)).toNat * 40 ≤ MemSafe.heapEnd - heapBase at h40
    have hhe : MemSafe.heapEnd - heapBase = 251658240 := by decide
    unfold capLstC; omega
  set N0 : BitVec 64 := rd st1.memory (B + BitVec.ofNat 64 8)
  -- lp = lds (l + 0)
  refine Inv.costP_dec fun s4 _ hs4eq vLp _ _ => ?_
  subst hs4eq
  have hN_after_lp : (setVarHOLFinite bLp vLp
      (setVarHOLFinite bN (.val (.word N0))
        (setVarHOLFinite bL (.val (.word B))
          (setVarHOLFinite bM (.rStruct [.val (.word A), .val (.word B)]) { st1 with locals := s1.locals })))).locals.lookup bN =
      some (.val (.word N0)) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  -- sort_elems(lp, n, 40, 0, tmp)
  refine Inv.CostP.pre (P := fun s => s.locals.lookup bN = some (.val (.word N0))) ?_
    (fun t _ ht => ht ▸ hN_after_lp)
  refine Inv.costP_seq (R := fun s => s.locals.lookup bN = some (.val (.word N0))) ?_ ?_ ?_
  · refine Inv.CostP.pre (sortCall_costN (Nmax := capLstC) (Emin := 40) (M := 40)
        (by decide) (by decide) (by decide) le_rfl le_rfl (b := lv bN))
      (fun s _ hN => ⟨N0, by rw [ev_lv]; exact hN, hNcap⟩)
  · exact hoare_callD (funSpec_true _) fun s _ hN _ _ _ _ _ _ _ => fun _ => hN
  -- r = q + 9
  refine Inv.costP_dec fun s5 _ hN5 _ _ _ => ?_
  refine Inv.CostP.pre (P := fun s => s.locals.lookup bN = some (.val (.word N0))) ?_
    (fun t _ ht => ht ▸ (lk_set_ne _ _ (by decide)).trans hN5)
  -- sv = u256_from_be(slot, 32)
  refine Band.costP_decCall (U256FromBeFast.u256_from_be_cost32 (σ := σ))
    (fun s _ _ vs' hvs' _ => by
      obtain ⟨v1, v2, rfl, _, e2⟩ := evs_two hvs'
      rw [ev_cw] at e2; cases e2
      exact ⟨v1, BitVec.ofNat 64 32, rfl, by decide⟩) (funSpec_true _) ?_
  intro s6 _ hN6 _ _ _ vSv st6 _ _ _
  refine Inv.CostP.pre (P := fun s => s.locals.lookup bN = some (.val (.word N0))) ?_
    (fun t _ ht => ht ▸ (lk_set_ne _ _ (by decide)).trans hN6)
  -- w = rlp_put_u256(r, sv); r = r + w
  refine Inv.costP_seq (R := fun s => s.locals.lookup bN = some (.val (.word N0)))
    (Inv.costP_of_cost (cost_call (Bh := 0) rlp_put_u256_cost_tiny (by intro _ _ _ _ h; cases h)))
    (hoare_callA (funSpec_true _) fun s _ hN _ _ _ _ _ _ _ _ _ =>
      (lk_set_ne _ _ (by decide)).trans hN) ?_
  refine Inv.costP_seq (R := fun s => s.locals.lookup bN = some (.val (.word N0)))
    (Inv.costP_of_cost (cost_assign _ _ _))
    (hoare_assign fun s _ hN _ _ _ _ => (lk_set_ne _ _ (by decide)).trans hN) ?_
  -- cs = r + 9; j = 0
  refine Inv.costP_dec fun s7 _ hN7 _ _ _ => ?_
  refine Inv.CostP.pre (P := fun s => s.locals.lookup bN = some (.val (.word N0))) ?_
    (fun t _ ht => ht ▸ (lk_set_ne _ _ (by decide)).trans hN7)
  refine Inv.costP_dec fun s8 _ hN8 vJ hvJ _ => ?_
  rw [ev_cw] at hvJ; cases hvJ
  refine Inv.CostP.pre (P := fun s => s.locals.lookup bJ = some (.val (.word 0)) ∧
      ∃ N : BitVec 64, s.locals.lookup bN = some (.val (.word N)) ∧ N.toNat ≤ capLstC) ?_
    (fun t _ ht => ht ▸ ⟨lk_set_self _ _ _, N0, (lk_set_ne _ _ (by decide)).trans hN8, hNcap⟩)
  -- entryLoop; wrapS; wrapS; i = i + 1
  refine Inv.costP_seq (R := fun _ => True)
    (while_cap_cost (by decide) hEntry (stepsB_sound bJ true _ (by rfl)) (keepsB_sound bN _ (by rfl)))
    (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (wrapS_cost_fast hcb (wrapS_cost_fast hcb (cost_assign _ _ _))))

/-! ## 4. Ultra-fast `listSec` (`balSec`, `nonceSec`, `codeSec`) -/

abbrev listSecUltra (Nmax E EB : Nat) : Nat :=
  (1 + sortPriceN Nmax E) + (0 + (0 + (Nmax * (EB + 1) + wrapCostFast)))

theorem listSec_cost_ultra {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcb : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {off E Nmax EB Bk : Nat} {l n lp e c hlE hlP f2 : MlS} {args2 : List (ExpHOL 64)}
    {k : ProgHOL 64} (hnm : SecNm l n lp e c hlE hlP)
    {Tt : Nat} (hTt : Tt ∈ Bal.balLstTys) (hE : lstE Tt = E)
    (hE1 : 1 ≤ E) (hE2 : E ≤ 4096) (hNmax : (MemSafe.heapEnd - heapBase) / E = Nmax) (hNmax60 : Nmax < 2 ^ 60)
    {A : Obj} (hAm : A ∈ a.Γ0) (hAty : A.ty = tAD)
    (hslot : (guestC.ty tAD).slot (off / 8) = .ptr Tt) (hoff : off % 8 = 0)
    (hmin : 8 * (off / 8) + 8 ≤ (guestC.ty tAD).minSz)
    {ex : List Fct} (hAd : Fct.eqv bAd A.base ∈ ex) (hTmp : wd bTmp ∈ ex)
    (hex : ∀ f ∈ ex, ∀ x ∈ [bP, bQ, bI, bW, l, n, lp, e, c, hlE, hlP], x ∉ f.vars)
    (hw2 : WriterOK a guestCtx f2)
    (hb : Cost σ guestCtx (entryBody bI bQ lp e c hlE E f2 args2) EB)
    (hstep : Steps σ bI (· + BitVec.ofNat 64 1) (entryBody bI bQ lp e c hlE E f2 args2))
    (hkeep : Keeps σ n (entryBody bI bQ lp e c hlE E f2 args2))
    (hk : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex))) k Bk) :
    Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex)))
      (listSec off E l n lp e c hlE hlP f2 args2 k) (listSecUltra Nmax E EB + Bk) := by
  have hC := hX_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hwW : WriterOK a guestCtx (nm "rlp_encode_word") := writerOK_word hK hC hA hT
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  obtain ⟨l_bP, l_bQ, l_bI, l_bDst, l_bTmp, l_bW, l_bAd, n_bP, n_bQ, n_bI, n_bDst, n_bTmp, n_bW, n_bAd, lp_bP, lp_bQ, lp_bI, lp_bDst, lp_bTmp, lp_bW, lp_bAd, e_bP, e_bQ, e_bI, e_bDst, e_bTmp, e_bW, e_bAd, c_bP, c_bQ, c_bI, c_bDst, c_bTmp, c_bW, c_bAd, hlE_bP, hlE_bQ, hlE_bI, hlE_bDst, hlE_bTmp, hlE_bW, hlE_bAd, hlP_bP, hlP_bQ, hlP_bI, hlP_bDst, hlP_bTmp, hlP_bW, hlP_bAd, l_n, l_lp, l_e, l_c, l_hlE, l_hlP, n_lp, n_e, n_c, n_hlE, n_hlP, lp_e, lp_c, lp_hlE, lp_hlP, e_c, e_hlE, e_hlP, c_hlE, c_hlP, hlE_hlP⟩ := hnm
  obtain ⟨⟨fx_bP_bQ, fx_bP_bI, fx_bP_bDst, fx_bP_bTmp, fx_bP_bW, fx_bP_bAd, fx_bQ_bI, fx_bQ_bDst, fx_bQ_bTmp, fx_bQ_bW, fx_bQ_bAd, fx_bI_bDst, fx_bI_bTmp, fx_bI_bW, fx_bI_bAd, fx_bDst_bTmp, fx_bDst_bW, fx_bDst_bAd, fx_bTmp_bW, fx_bTmp_bAd, fx_bW_bAd⟩, ⟨fx_bQ_bP, fx_bI_bP, fx_bDst_bP, fx_bTmp_bP, fx_bW_bP, fx_bAd_bP, fx_bI_bQ, fx_bDst_bQ, fx_bTmp_bQ, fx_bW_bQ, fx_bAd_bQ, fx_bDst_bI, fx_bTmp_bI, fx_bW_bI, fx_bAd_bI, fx_bTmp_bDst, fx_bW_bDst, fx_bAd_bDst, fx_bW_bTmp, fx_bAd_bTmp, fx_bAd_bW⟩⟩ := fixNe
  have exAv : ∀ x ∈ [bP, bQ, bI, bW, l, n, lp, e, c, hlE, hlP], Av ex x :=
    fun x hx f hf => hex f hf x hx
  have hlAv : Av (pf a.h0 B0 ++ ex) l := by
    intro f hf; simp only [pf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with (rfl | rfl) | hf
    · simp [Fct.vars, l_bP]
    · simp [Fct.vars, l_bDst, l_bP]
    · exact exAv l (by simp) f hf
  have hnAv : Av (pf a.h0 B0 ++ ex) n := by
    intro f hf; simp only [pf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with (rfl | rfl) | hf
    · simp [Fct.vars, n_bP]
    · simp [Fct.vars, n_bDst, n_bP]
    · exact exAv n (by simp) f hf
  have hlpAv : Av (pf a.h0 B0 ++ ex) lp := by
    intro f hf; simp only [pf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with (rfl | rfl) | hf
    · simp [Fct.vars, lp_bP]
    · simp [Fct.vars, lp_bDst, lp_bP]
    · exact exAv lp (by simp) f hf
  unfold listSec listSecUltra
  refine Inv.CostP.mono (B := (1 + sortPriceN Nmax E) + (0 + (0 + (Nmax * (EB + 1) + (wrapCostFast + Bk))))) ?_ (by omega)
  -- l = lds (ad + off)
  refine Inv.costP_dec fun s0 hs0 hP0 vL hvL _ => ?_
  obtain ⟨wL, hwL, hdL, rfl⟩ := Struct.ev_load1_inv hvL
  have hAd0 : s0.locals.lookup bAd = some (.val (.word A.base)) := hP0.2 _ (List.mem_append_right _ hAd)
  rw [ev_add2 (ev_lw hAd0) (ev_cw _ off)] at hwL; cases hwL
  have hFitL : Fits a.Γ0 (.ptr Tt) (rd s0.memory (A.base + BitVec.ofNat 64 off)) := by
    have h1 := obj_field hc hP0.1 hAm (k := off / 8) (by rw [hAty]; exact hmin)
    rw [hAty, hslot] at h1
    have e1 : A.cell (off / 8) = A.base + BitVec.ofNat 64 off := by
      unfold Obj.cell; congr 2; omega
    rw [e1] at h1; exact h1
  set L0 := rd s0.memory (A.base + BitVec.ofNat 64 off)
  -- n = lds (l + 8)
  refine Inv.costP_dec fun s1 hs1 hs1eq vN hvN _ => ?_
  subst hs1eq
  obtain ⟨wN, hwN, hdN, rfl⟩ := Struct.ev_load1_inv hvN
  have hL1 : (setVarHOLFinite l (.val (.word L0)) s0).locals.lookup l = some (.val (.word L0)) := lk_set_self _ _ _
  change ev (setVarHOLFinite l (.val (.word L0)) s0) (.op .add [lv l, cw 8]) = _ at hwN
  rw [ev_add2 (ev_lw hL1) (ev_cw _ 8)] at hwN; cases hwN
  have hNcap : (rd s0.memory (L0 + BitVec.ofNat 64 8)).toNat ≤ Nmax := by
    have hmul := list_len_heap hc hP0.1 hTt hFitL
    rw [hE] at hmul
    rw [← hNmax]; exact (Nat.le_div_iff_mul_le (by omega)).mpr hmul
  set N0 := rd s0.memory (L0 + BitVec.ofNat 64 8)
  -- lp = lds (l + 0)
  refine Inv.costP_dec fun s2 hs2 hs2eq vLp hvLp _ => ?_
  subst hs2eq
  obtain ⟨wLp, hwLp, hdLp, rfl⟩ := Struct.ev_load1_inv hvLp
  have hL2 : (setVarHOLFinite n (.val (.word N0)) (setVarHOLFinite l (.val (.word L0)) s0)).locals.lookup l = some (.val (.word L0)) :=
    (lk_set_ne _ _ l_n.symm).trans hL1
  change ev (setVarHOLFinite n (.val (.word N0)) (setVarHOLFinite l (.val (.word L0)) s0)) (.op .add [lv l, cw 0]) = _ at hwLp
  rw [ev_add2 (ev_lw hL2) (ev_cw _ 0)] at hwLp; cases hwLp
  set LP0 := rd s0.memory (L0 + BitVec.ofNat 64 0)
  let s2set := setVarHOLFinite lp (.val (.word LP0)) (setVarHOLFinite n (.val (.word N0)) (setVarHOLFinite l (.val (.word L0)) s0))
  let fs2 : List Fct := wd lp :: Fct.eqv n N0 :: (pf a.h0 B0 ++ ex)
  have hP2 : APre a (Hs fs2) s2set :=
    ⟨awInv_same hK hP0.1 rfl rfl rfl rfl,
      hs_cons (bd_wd _ _ _)
        (hs_cons ((lk_set_ne _ _ n_lp.symm).trans (lk_set_self _ _ _))
          (hs_upd hlpAv (hs_upd hnAv (hs_upd hlAv hP0.2))))⟩
  -- sort_elems(lp, n, E, 0, tmp)
  have hNmax63 : Nmax < 2 ^ 63 := by omega
  refine Inv.CostP.pre (P := fun t => t = s2set) ?_ (fun t _ ht => ht)
  refine Inv.costP_seq (R := APre a (Hs fs2)) ?_ ?_ ?_
  · refine Inv.CostP.pre (sortCall_costN hNmax60 hE1 hE2 le_rfl le_rfl (b := lv n)) fun s _ hsEq => ?_
    subst hsEq
    exact ⟨N0, by rw [ev_lv]; exact (lk_set_ne _ _ n_lp.symm).trans (lk_set_self _ _ _), hNcap⟩
  · intro s hs hp ht hr
    have hh : Hoare σ guestCtx (fun t => t = s2set)
        (callD (nm "sort_elems") [lv lp, lv n, cw E, cw 0, lv bTmp]) (AQ a (Hs fs2) (fun _ => False)) :=
      Frames.hoare_of_hoareG (hoareG_callAsP hK (asp_sort_list hK hc) (L := Hs fs2) (L' := Hs fs2)
        (fun t _ (h : t = s2set) => by subst h; exact hP2) ?_ (fun _ _ _ _ hL _ _ => hL))
    exact (hh s hs hp ht).2.1 hr
    intro t _ ht vs hvs _
    subst ht
    obtain ⟨v1', v2', v3', v4', v5', rfl, f1, f2, f3, f4, f5⟩ := evs_five hvs
    obtain ⟨Tm, hTm, -⟩ := hP0.2 _ (List.mem_append_right _ hTmp)
    rw [ev_lw (lk_set_self _ _ _)] at f1
    rw [ev_lw ((lk_set_ne _ _ n_lp.symm).trans (lk_set_self _ _ _))] at f2
    rw [ev_cw] at f3 f4
    rw [ev_lw ((lk_set_ne _ _ lp_bTmp).trans ((lk_set_ne _ _ n_bTmp).trans ((lk_set_ne _ _ l_bTmp).trans hTm)))] at f5
    cases f1; cases f2; cases f3; cases f4; cases f5
    exact ⟨L0, Tt, Tm, hTt, hFitL, by simp only [LP0, N0, s2set, callEntryStateHOLFinite, setVarHOLFinite, hE]; rfl⟩
  -- q = p + 9
  have hqAv : Av fs2 bQ := by
    intro f hf; simp only [fs2, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl | (rfl | rfl) | hf
    · simp [Fct.vars, wd, lp_bQ.symm]
    · simp [Fct.vars, n_bQ.symm]
    · simp [Fct.vars, fx_bQ_bP]
    · simp [Fct.vars, fx_bQ_bDst, fx_bQ_bP]
    · exact exAv bQ (by simp) f hf
  have hiAv : Av (cf bP bQ a.h0 (B0 + 9) ++ fs2) bI := by
    intro f hf; simp only [fs2, cf, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
    rcases hf with (rfl | rfl) | rfl | rfl | (rfl | rfl) | hf
    · simp [Fct.vars, fx_bI_bQ]
    · simp [Fct.vars, fx_bI_bP, fx_bI_bQ]
    · simp [Fct.vars, wd, lp_bI.symm]
    · simp [Fct.vars, n_bI.symm]
    · simp [Fct.vars, fx_bI_bP]
    · simp [Fct.vars, fx_bI_bDst, fx_bI_bP]
    · exact exAv bI (by simp) f hf
  refine Inv.costP_seq (R := APre a (Hs (cf bP bQ a.h0 (B0 + 9) ++ fs2)))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine Frames.hoare_of_hoareG (hoareG_assignA hK (Ret := fun _ => False) ?_) |> fun hh => fun s hs hp ht hr => (hh s hs hp ht).2.1 hr
    intro s _ hL v hv
    obtain ⟨Pv, hPv, h1, h2⟩ := hL (Fct.bd bP a.h0 B0) (by simp [fs2, pf])
    rw [ev_add2 (ev_lw hPv) (ev_cw _ 9)] at hv; cases hv
    exact hs_append (hs_cf_new fx_bP_bQ hPv (by omega) (by omega) (by omega)) (hs_upd hqAv hL)
  -- i = 0
  let fs3 : List Fct := wd bI :: (cf bP bQ a.h0 (B0 + 9) ++ fs2)
  refine Inv.costP_seq (R := fun s => APre a (Hs fs3) s ∧ s.locals.lookup bI = some (.val (.word 0)))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ hP v hv _ _ => by
      rw [ev_cw] at hv; cases hv
      exact ⟨⟨awInv_same hK hP.1 rfl rfl rfl rfl, hs_cons (bd_wd _ _ _) (hs_upd hiAv hP.2)⟩, lk_set_self _ _ _⟩
  -- entryLoop
  have heAv : Av fs3 e := by
    intro f hf; simp only [fs3, fs2, cf, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | (rfl | rfl) | rfl | rfl | (rfl | rfl) | hf
    · simp [Fct.vars, wd, e_bI]
    · simp [Fct.vars, e_bQ]
    · simp [Fct.vars, e_bP, e_bQ]
    · simp [Fct.vars, wd, lp_e.symm]
    · simp [Fct.vars, n_e.symm]
    · simp [Fct.vars, e_bP]
    · simp [Fct.vars, e_bDst, e_bP]
    · exact exAv e (by simp) f hf
  have hcAv : Av fs3 c := by
    intro f hf; simp only [fs3, fs2, cf, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | (rfl | rfl) | rfl | rfl | (rfl | rfl) | hf
    · simp [Fct.vars, wd, c_bI]
    · simp [Fct.vars, c_bQ]
    · simp [Fct.vars, c_bP, c_bQ]
    · simp [Fct.vars, wd, lp_c.symm]
    · simp [Fct.vars, n_c.symm]
    · simp [Fct.vars, c_bP]
    · simp [Fct.vars, c_bDst, c_bP]
    · exact exAv c (by simp) f hf
  have hwAv : Av fs3 bW := by
    intro f hf; simp only [fs3, fs2, cf, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | (rfl | rfl) | rfl | rfl | (rfl | rfl) | hf
    · simp [Fct.vars, wd, fx_bW_bI]
    · simp [Fct.vars, fx_bW_bQ]
    · simp [Fct.vars, fx_bW_bP, fx_bW_bQ]
    · simp [Fct.vars, wd, lp_bW.symm]
    · simp [Fct.vars, n_bW.symm]
    · simp [Fct.vars, fx_bW_bP]
    · simp [Fct.vars, fx_bW_bDst, fx_bW_bP]
    · exact exAv bW (by simp) f hf
  have hhlEAv : Av fs3 hlE := by
    intro f hf; simp only [fs3, fs2, cf, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | (rfl | rfl) | rfl | rfl | (rfl | rfl) | hf
    · simp [Fct.vars, wd, hlE_bI]
    · simp [Fct.vars, hlE_bQ]
    · simp [Fct.vars, hlE_bP, hlE_bQ]
    · simp [Fct.vars, wd, lp_hlE.symm]
    · simp [Fct.vars, n_hlE.symm]
    · simp [Fct.vars, hlE_bP]
    · simp [Fct.vars, hlE_bDst, hlE_bP]
    · exact exAv hlE (by simp) f hf
  have hhlPAv : Av fs3 hlP := by
    intro f hf; simp only [fs3, fs2, cf, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | (rfl | rfl) | rfl | rfl | (rfl | rfl) | hf
    · simp [Fct.vars, wd, hlP_bI]
    · simp [Fct.vars, hlP_bQ]
    · simp [Fct.vars, hlP_bP, hlP_bQ]
    · simp [Fct.vars, wd, lp_hlP.symm]
    · simp [Fct.vars, n_hlP.symm]
    · simp [Fct.vars, hlP_bP]
    · simp [Fct.vars, hlP_bDst, hlP_bP]
    · exact exAv hlP (by simp) f hf
  refine Inv.costP_seq (R := APre a (Hs fs3)) ?_ ?_ ?_
  · refine Inv.CostP.pre (while_cap_cost hNmax63 hb hstep hkeep) fun s _ ⟨hP, hI0⟩ =>
      ⟨hI0, N0, hP.2 (Fct.eqv n N0) (by simp [fs3, fs2]), hNcap⟩
  · intro s hs hp ht hr
    have hh := Frames.hoare_of_hoareG (hoareG_entryLoop hK hC hA hT (i := bI) (n := n) (b := bQ)
        (lp := lp) (e := e) (c := c) (hl := hlE) (E := E) (f2 := f2) (args2 := args2)
        (fs := fs3) (PB := B0 + 9) (Ret := fun _ => False) c_bQ c_bW.symm fx_bW_bQ hlE_bQ c_hlE.symm
        hw2 hwW heAv hcAv hhlEAv hwAv (by simp [fs3, cf]) (by omega) (by omega) ?_ (by simp [fs3]) ?_)
    exact (hh s hs hp.1 ht).2.1 hr
    · intro f hf hv W hW
      have hAv : Av (wd bI :: fs2) bQ := by
        intro f' hf'; rcases List.mem_cons.mp hf' with rfl | hf'
        · simp [Fct.vars, wd, fx_bQ_bI]
        · exact hqAv f' hf'
      simp only [fs3, List.mem_cons, List.mem_append] at hf
      rcases hf with rfl | (h | h)
      · exact absurd hv (hAv _ (by simp))
      · simp only [cf, List.mem_cons, List.not_mem_nil, or_false] at h
        rcases h with rfl | rfl
        · exact ⟨rfl, hW⟩
        · exact ⟨rfl, fx_bP_bQ⟩
      · exact absurd hv (hAv _ (List.mem_cons_of_mem _ h))
    · intro f hf hv
      simp only [fs3, List.mem_cons] at hf
      rcases hf with rfl | hf
      · rfl
      · exact absurd hv (hiAv f hf)
  -- wrapS hlP bP bQ k
  refine costP_wrapS hK hcb (UB := B0 + 9) (by omega) hlP_bP hlP_bQ hhlPAv ?_ ?_ hk
  · intro m hm
    obtain ⟨B, hB, hB1, hB2⟩ := hm (Fct.bd bP a.h0 B0) (by simp [fs3, fs2, pf])
    obtain ⟨C, hCc, hC1, hC2⟩ := hm (Fct.bd bQ a.h0 (B0 + 9)) (by simp [fs3, cf])
    obtain ⟨B', C', hB', hC'', hrel⟩ := hm (Fct.rel bP bQ) (by simp [fs3, cf])
    rw [hB] at hB'; cases hB'; rw [hCc] at hC''; cases hC''
    exact ⟨B, C, hB, hCc, hB1, hrel, hC2⟩
  · intro m B C B' hm hB hCc h1 h2 h3
    obtain ⟨B1, hB1', hB1, _⟩ := hm (Fct.bd bP a.h0 B0) (by simp [fs3, fs2, pf])
    rw [hB] at hB1'; cases hB1'
    obtain ⟨D, B2, hD, hB2', hrel⟩ := hm (Fct.rel bDst bP) (by simp [fs3, fs2, pf])
    rw [hB] at hB2'; cases hB2'
    refine hs_append (hs_cons ⟨B', lookup_update_self _ _ _, by omega, by omega⟩
      (hs_cons ⟨D, B', by rw [lookup_update_ne _ _ fx_bP_bDst]; exact hD,
        lookup_update_self _ _ _, by omega⟩ (hs_nil _))) ?_
    exact hs_upd (exAv bP (by simp)) (hs_mono hm (fun f hf => by simp [fs3, fs2, hf]))

/-! ## 5. Ultra-fast `tailS`, `balSec`, `nonceSec`, `codeSec`, `keysSec`, `storSec`, `balBody` -/

abbrev tailCostUltra : Nat := 1 + AcceptedBalEncodeCore.wrapCost

private theorem entryBody_cost_fast' (hc : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {i b lp e c hl : MlS} {E F : Nat}
    {f2 : MlS} {args2 : List (ExpHOL 64)} (hf : AcceptedIvvhCalleeCore.CalleeBound σ guestCtx f2 F) :
    Cost σ guestCtx (entryBody i b lp e c hl E f2 args2) (Bnm.entryCostFast F) := by
  unfold entryBody stepW wrapS Bnm.entryCostFast
  refine (cost_dec (cost_dec (cost_seq (cost_call (Bh := 0) RlpPutFast.rlp_encode_word_cost (by intro _ _ _ _ h; cases h))
    (cost_seq (cost_assign _ _ _)
      (cost_seq (cost_call (Bh := 0) hf (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_assign _ _ _)
          (cost_decCall hc.rlp_list_header_len
            (cost_seq (cost_call (Bh := 0) CopyS.memcpy_costT (by intro _ _ _ _ h; cases h))
              (cost_seq (cost_call (Bh := 0) RlpSmall.rlp_encode_list_header_cost (by intro _ _ _ _ h; cases h))
                (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))))))))).mono (by omega)

abbrev balTailCostUltra : Nat :=
  listSecUltra capLstC 40 entryCostUltra +
  listSecUltra capLstN 16 (Bnm.entryCostFast 20) +
  listSecUltra capLstK 24 (Bnm.entryCostFast Bnm.cRebT) +
  tailCostUltra

theorem balSec_cost_ultra {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcb : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {A : Obj} (hAm : A ∈ a.Γ0) (hAty : A.ty = tAD) {dst : BitVec 64} :
    Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)))
      balSec balTailCostUltra := by
  have hC := hX_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := by
    rcases a with ⟨C, H, gw, s0, Γ0, p0, h0⟩
    obtain ⟨rfl, rfl⟩ := hc
    exact writerOK_put hK BalEnc.put_cs
  have hwW : WriterOK a guestCtx (nm "rlp_encode_word") := writerOK_word hK hC hA hT
  have hwB : WriterOK a guestCtx (nm "rlp_encode_bytes") := writerOK_bytes hK hC hA hT
  have hAdM : Fct.eqv bAd A.base ∈ ex3 a.Γ0 a.p0.hp a.h0 A dst := by simp [ex3]
  have hTmpM : wd bTmp ∈ ex3 a.Γ0 a.p0.hp a.h0 A dst := by simp [ex3]
  have hTail : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)))
      tailS tailCostUltra := Inv.costP_of_cost (AcceptedBalEncodeCore.tailS_cost hcb)
  have hCode : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)))
      codeSec (listSecUltra capLstK 24 (Bnm.entryCostFast Bnm.cRebT) + tailCostUltra) := by
    unfold codeSec
    exact listSec_cost_ultra hK hc hcb (SecNm.mk' (by decide)) (Tt := tLSTk) (by decide) (by decide)
      (by decide) (by decide) rfl (by decide) hAm hAty (by decide) (by decide) (by decide) hAdM hTmpM
      (fun f hf x hx => ex3_avoid _ _ _ _ _ ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bL4, bN4, bLp4, bE4, bC4, bHl10, bHl11], y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf)
      hwB (entryBody_cost_fast' hcb Bnm.rlp_encode_bytes_costT)
      (stepsB_sound bI true _ (by rfl)) (keepsB_sound bN4 _ (by rfl)) hTail
  have hNonce : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)))
      nonceSec (listSecUltra capLstN 16 (Bnm.entryCostFast 20) +
        (listSecUltra capLstK 24 (Bnm.entryCostFast Bnm.cRebT) + tailCostUltra)) := by
    unfold nonceSec
    exact listSec_cost_ultra hK hc hcb (SecNm.mk' (by decide)) (Tt := tLSTn) (by decide) (by decide)
      (by decide) (by decide) rfl (by decide) hAm hAty (by decide) (by decide) (by decide) hAdM hTmpM
      (fun f hf x hx => ex3_avoid _ _ _ _ _ ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bL3, bN3, bLp3, bE3, bC3, bHl8, bHl9], y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf)
      hwW (entryBody_cost_fast' hcb RlpPutFast.rlp_encode_word_cost)
      (stepsB_sound bI true _ (by rfl)) (keepsB_sound bN3 _ (by rfl)) hCode
  have hBal : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)))
      balSec (listSecUltra capLstC 40 entryCostUltra +
        (listSecUltra capLstN 16 (Bnm.entryCostFast 20) +
          (listSecUltra capLstK 24 (Bnm.entryCostFast Bnm.cRebT) + tailCostUltra))) := by
    unfold balSec
    exact listSec_cost_ultra hK hc hcb (SecNm.mk' (by decide)) (Tt := tLSTc) (by decide) (by decide)
      (by decide) (by decide) rfl (by decide) hAm hAty (by decide) (by decide) (by decide) hAdM hTmpM
      (fun f hf x hx => ex3_avoid _ _ _ _ _ ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bL2, bN2, bLp2, bE2, bC2, bHl6, bHl7], y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf)
      hwP (entryBody_slot_cost_ultra hcb (by decide) (by decide) (by decide) (by decide) (by decide))
      (stepsB_sound bI true _ (by rfl)) (keepsB_sound bN2 _ (by rfl)) hNonce
  exact hBal.mono (by unfold balTailCostUltra; omega)

/-! ### `filterLoop`, `keysLoop`, and `keysSec` -/

abbrev filterBodyUltra : Nat := 1 + bHasFast + (max (0 + 0) 0 + 0)
abbrev keysBodyUltra : Nat := 1 + U256FromBeFast.bU256FromBe32 + ((1 + bPutU256Tiny) + (0 + 0))

abbrev keysSecUltra : Nat :=
  1 + hkBudget BuilderHeapCountFast.cap32 +
    (0 + (BuilderHeapCountFast.cap32 * (filterBodyUltra + 1) +
      ((1 + sortPriceN BuilderHeapCountFast.cap32 32) +
        (0 + (0 + (BuilderHeapCountFast.cap32 * (keysBodyUltra + 1) +
          (wrapCostFast + balTailCostUltra)))))))

theorem keysSec_cost_ultra {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcb : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {A : Obj} (hAm : A ∈ a.Γ0) (hAty : A.ty = tAD) {dst : BitVec 64} :
    Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)))
      keysSec keysSecUltra := by
  have hC := hX_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := by
    rcases a with ⟨C, H, gw, s0, Γ0, p0, h0⟩
    obtain ⟨rfl, rfl⟩ := hc
    exact writerOK_put hK BalEnc.put_cs
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  let ex := ex3 a.Γ0 a.p0.hp a.h0 A dst
  let base : List Fct := Fct.prop bSr (fun T => Fits a.Γ0 (.ptr tHTh32) T) :: (pf a.h0 B0 ++ ex)
  have hBaseAv : ∀ x ∈ [bRk, bI, bKept, bHasw, bQ, bW, bSv2, bHl5], Av base x := by
    intro x hx f hf
    simp only [base, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | (rfl | rfl) | hf
    · simp only [Fct.vars, List.mem_singleton]; intro h; subst h; revert hx; decide
    · simp only [Fct.vars, List.mem_singleton]; intro h; subst h; revert hx; decide
    · simp only [Fct.vars, List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false]
      rintro (rfl | rfl) <;> revert hx <;> decide
    · exact ex3_avoid _ _ _ _ _ ((by decide : ∀ y ∈ [bRk, bI, bKept, bHasw, bQ, bW, bSv2, bHl5], y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf
  have hSrAv : Av (pf a.h0 B0 ++ ex) bSr := by
    intro f hf; simp only [pf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with (rfl | rfl) | hf
    · simp [Fct.vars]; decide
    · simp [Fct.vars]; decide
    · exact ex3_avoid _ _ _ _ _ (by decide) f hf
  have hKeysBody : Cost σ guestCtx
      (.decCall bSv2 (.comb [.one, .one, .one, .one]) (nm "u256_from_be")
        [.op .add [.rfield 0 (lv bRk), .panop .mul [lv bI, cw 32]], cw 32]
        (.seq (callW (nm "rlp_put_u256") [lv bQ, lv bSv2])
          (.seq (.assign .local bQ (.op .add [lv bQ, lv bW]))
            (.assign .local bI (.op .add [lv bI, cw 1]))))) keysBodyUltra := by
    unfold keysBodyUltra
    exact U256FromBeFast.cost_decCall_u256_32 (by decide)
      (cost_seq (cost_call (Bh := 0) rlp_put_u256_cost_tiny (by intro _ _ _ _ h; cases h)) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))
  rw [keysSec_eq]; unfold keysSecG keysSecUltra
  -- sr = lds (ad + 8)
  refine Inv.costP_dec fun s0 hs0 hP0 vSr hvSr _ => ?_
  obtain ⟨wSr, hwSr, _, rfl⟩ := Struct.ev_load1_inv hvSr
  have hAd0 : s0.locals.lookup bAd = some (.val (.word A.base)) :=
    hP0.2 (Fct.eqv bAd A.base) (List.mem_append_right _ (by simp [ex3]))
  rw [ev_add2 (ev_lw hAd0) (ev_cw _ 8)] at hwSr; cases hwSr
  have hFitSr : Fits a.Γ0 (.ptr tHTh32) (rd s0.memory (A.base + BitVec.ofNat 64 8)) := by
    have h1 := obj_field hc hP0.1 hAm (k := 1) (by rw [hAty]; decide)
    rw [hAty, show (guestC.ty tAD).slot 1 = .ptr tHTh32 from rfl] at h1
    have e1 : A.cell 1 = A.base + BitVec.ofNat 64 8 := by unfold Obj.cell; congr 2
    rw [e1] at h1; exact h1
  set SR0 := rd s0.memory (A.base + BitVec.ofNat 64 8)
  have hP1 : APre a (Hs base) (setVarHOLFinite bSr (.val (.word SR0)) s0) :=
    ⟨awInv_same hK hP0.1 rfl rfl rfl rfl, hs_cons ⟨SR0, lk_set_self _ _ _, hFitSr⟩ (hs_upd hSrAv hP0.2)⟩
  refine Inv.CostP.pre (P := APre a (Hs base)) ?_ (fun t _ ht => ht ▸ hP1)
  -- rk = htab_keys(sr)
  have hAspHk : ASp a guestCtx (nm "htab_keys")
      (fun vs s => ∃ T : BitVec 64, vs = [.val (.word T)] ∧
        Fits a.Γ0 (.ptr tHTh32) T ∧ s.memaddrs = guestCtx.memaddrs)
      (fun vs v st => (∃ O N : BitVec 64, v = .rStruct [.val (.word O), .val (.word N)] ∧
          a.p0.hp ≤ O.toNat ∧ O.toNat ≤ MemSafe.heapEnd ∧
          (N.toNat < 2 ^ 63 → N.toNat * 32 ≤ domTop + 64 ∧ O.toNat + N.toNat * 32 + 8 ≤ MemSafe.heapEnd)) ∧
        PackedKeys.BoundedCount v BuilderHeapCountFast.cap32) := by
    intro vs body callee rs hl s hs hloc r hr hi hpre v hv
    obtain ⟨hpost, hret⟩ := asp_htab_keys2 hK hc (th := tHTh32) (by decide) (by decide)
      vs body callee rs hl s hs hloc r hr hi hpre v hv
    obtain ⟨T, he, hf, _⟩ := hpre
    refine ⟨hpost, hret, ?_⟩
    intro O0 N0 hv0
    obtain ⟨out, hcr⟩ := htab_count_result vs body callee rs hl s hs hloc r hr T v he hv
    rw [hv0] at hcr; cases hcr
    obtain ⟨Γ, _, hG, _, hE, _⟩ := hi
    obtain ⟨o, ho, hb, ht⟩ := hf
    obtain ⟨o', ho', hb', ht', _⟩ := hE o ho
    have htype : o'.ty = tHTh32 := ht'.trans ht
    rw [← hb, ← hb']
    exact BuilderHeapCountFast.g_table_count_heap32 htabHooks_guestR (csE_g hc hG) ho'
      (by rw [htype]; decide) (by rw [htype]; rfl) (by rw [htype]; decide)
  refine Band.costP_decCall (htab_keys_cost_heap (cap := BuilderHeapCountFast.cap32) (by decide)) ?_ hAspHk ?_
  · intro s _ hP vs hvs _
    obtain ⟨SR, hSR, hfit⟩ := hP.2 _ List.mem_cons_self
    have := evs_one (ev_lw hSR) hvs; subst this
    exact hkHeapPre32_of_aw hc hP.1 (by decide) (by decide) (by decide) hfit
  intro s1 hs1 hP1' vs1 hvs1 cal1 vRk st1 hRk _ _
  obtain ⟨SR1, hSR1, hfit1⟩ := hP1'.2 _ List.mem_cons_self
  have hvs1' := evs_one (ev_lw hSR1) hvs1; subst hvs1'
  have hret := hRk (awInv_same hK hP1'.1 rfl rfl rfl rfl) ⟨SR1, rfl, hfit1, hs1.2.1⟩ vRk rfl
  obtain ⟨⟨O, N, rfl, hO1, hO2, hO3⟩, hBnd⟩ := hret.2
  have hNcap : N.toNat ≤ BuilderHeapCountFast.cap32 := hBnd O N rfl
  -- kept = 0
  refine Inv.costP_dec fun s2 _ hs2eq vKept hvKept _ => ?_
  subst hs2eq; rw [ev_cw] at hvKept; cases hvKept
  -- i = 0
  let s2_set := setVarHOLFinite bKept (.val (.word 0)) (setVarHOLFinite bRk (.rStruct [.val (.word O), .val (.word N)]) { st1 with locals := s1.locals })
  have hP2 : APre a (Hs (Fct.eqv bKept 0 :: Fct.str2 bRk (rkG a.p0.hp) :: base)) s2_set :=
    ⟨awInv_same hK hret.1 rfl rfl rfl rfl,
      hs_cons (lk_set_self _ _ _)
        (hs_cons ⟨O, N, (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _), hO1, hO2, hO3⟩
          (hs_upd (hBaseAv bKept (by simp)) (hs_upd (hBaseAv bRk (by simp)) hP1'.2)))⟩
  let FI : State σ → Prop := fun s =>
    APre a (Hs (rkf P3 a.p0.hp :: base)) s ∧
    ∃ I K : BitVec 64,
      s.locals.lookup bRk = some (.rStruct [.val (.word O), .val (.word N)]) ∧
      s.locals.lookup bI = some (.val (.word I)) ∧
      s.locals.lookup bKept = some (.val (.word K)) ∧
      K.toNat ≤ I.toNat ∧ I.toNat ≤ N.toNat
  refine Inv.CostP.pre (P := fun t => t = s2_set) ?_ (fun t _ ht => ht)
  refine Inv.costP_seq (R := FI) (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ hsEq v hv _ _ => by
      subst hsEq; rw [ev_cw] at hv; cases hv
      have hrk0 : s2_set.locals.lookup bRk = some (.rStruct [.val (.word O), .val (.word N)]) :=
        (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
      have hkp0 : s2_set.locals.lookup bKept = some (.val (.word 0)) := lk_set_self _ _ _
      refine ⟨⟨awInv_same hK hP2.1 rfl rfl rfl rfl,
        hs_cons ⟨O, N, 0, 0, (lk_set_ne _ _ (by decide)).trans hrk0, lk_set_self _ _ _,
          (lk_set_ne _ _ (by decide)).trans hkp0, hO1, hO2, by simp, by simp,
          fun hN => ⟨(hO3 hN).1, (hO3 hN).2, by simp⟩, fun _ => ⟨rfl, rfl⟩⟩
          (hs_upd (hBaseAv bI (by simp)) (hs_mono hP2.2 (fun f hf => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hf))))⟩,
        0, 0, (lk_set_ne _ _ (by decide)).trans hrk0, lk_set_self _ _ _,
        (lk_set_ne _ _ (by decide)).trans hkp0, le_rfl, Nat.zero_le _⟩
  -- filterLoop: cost + Hoare (keeping `AwInv`, `rkf P5`, and `K.toNat ≤ cap32`)
  let fBody : ProgHOL 64 := match filterLoop with | .while _ b => b | p => p
  have hfBody_cost : Inv.CostP σ guestCtx (fun s => FI s ∧ CondTrue s (.cmp .less (lv bI) (.rfield 1 (lv bRk))))
      fBody filterBodyUltra := by
    unfold fBody filterLoop filterBodyUltra
    refine Band.costP_decCall (htab_has_cost_fast (σ := σ)) ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_ite (cost_seq (cost_store _ _) (cost_assign _ _ _)) cost_skip) (cost_assign _ _ _)))
    intro s _ ⟨⟨hP, _⟩, _⟩ vs hvs _
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
    obtain ⟨SC, hSC, hfitSc⟩ := hP.2 (scf a.Γ0) (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_append_right _ (by simp [ex, ex3]))))
    rw [ev_lw hSC] at e1; cases e1
    obtain ⟨w2, rfl⟩ : ∃ w2 : BitVec 64, v2 = .val (.word w2) := by
      obtain ⟨_, _, _, _, rfl⟩ := Inv.ev_add2_inv e2; exact ⟨_, rfl⟩
    exact findPre_of_aw hc hP.1 (by decide) (by decide) hfitSc
  have hN63 : N.toNat < 2 ^ 63 := Nat.lt_of_le_of_lt hNcap (by decide)
  have hfStep_hoare : Hoare σ guestCtx
      (fun s => FI s ∧ CondTrue s (.cmp .less (lv bI) (.rfield 1 (lv bRk))))
      fBody (fun r t => r = none → FI t) := by
    have hBase4 : ∀ f ∈ base, ∀ x ∈ [bRk, bI, bKept, bHasw], x ∉ f.vars :=
      fun f hf x hx => hBaseAv x (by simp at hx ⊢; tauto) f hf
    intro s hs ⟨⟨hP, I0, K0, hrk0, hI0, hK0, hKI, hIN⟩, hcnd⟩ hgood hnone
    obtain ⟨w, hw, hw0⟩ := hcnd
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lw hI0] at hx; cases hx
    rw [ev_rfield (Struct.ev_lw' hrk0) 1] at hy
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
    have hlt : I0.toNat < N.toNat := signed_less_true_lt (by omega) hN63 hxy
    have hIp1 : (I0 + 1).toNat = I0.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
    have hOne : HoareG σ guestCtx (APre a (Hs (rkf P4 a.p0.hp :: base))) fBody
        (AQ a (Hs (rkf P3 a.p0.hp :: base)) (fun _ => False)) := by
      unfold fBody filterLoop
      refine hoareG_decCallH hK (asp_htab_has hK hc) (rn := bHasw) (fx := [])
        (fo := rkf P3 a.p0.hp :: base) (fb := rkf P3 a.p0.hp :: base)
        (fun f hf => by rcases List.mem_cons.mp hf with rfl | hf; simp [rkf, Fct.vars]; exact ⟨by decide, by decide, by decide⟩; exact hBase4 f hf bHasw (by simp))
        (fun f hf => by rcases List.mem_cons.mp hf with rfl | hf; simp [rkf, Fct.vars]; exact ⟨by decide, by decide, by decide⟩; exact hBase4 f hf bHasw (by simp))
        (fun _ _ _ vs hvs _ => by obtain ⟨v1, v2, rfl, -, -⟩ := evs_two hvs; exact ⟨v1, v2, rfl⟩)
        (fun _ _ _ _ _ _ _ _ => hs_nil _) ?_ (fun f hf => hf)
      refine hoareG_seqA (L2 := Hs (rkf Pm a.p0.hp :: base)) ?_ ?_
      · refine hoareG_iteA ?_ ?_
        · refine hoareG_seqA (L2 := Hs (rkf P4 a.p0.hp :: base))
            (hoareG_storeAD hK hT fun u _ hL w' hw' => by
              obtain ⟨O', N', I', K', hrk', _, hKk', ⟨⟨hpO, _, hKI', hI63, hb1, _⟩, hIN', hN63'⟩⟩ := hL (rkf P4 a.p0.hp) (by simp)
              have e0 : ev u (.rfield 0 (lv bRk)) = some (.val (.word O')) := by rw [ev_rfield (Struct.ev_lw' hrk') 0]; rfl
              rw [ev_add2 e0 (ev_mul2 (ev_lw hKk') (ev_cw _ 32))] at hw'; cases hw'
              have := hb1 hN63'
              have h0hp := hK.hle
              have hhe : MemSafe.heapEnd < 2 ^ 32 := by decide
              bv_omega)
            (hoareG_assignA hK fun u _ hL v hv => by
              obtain ⟨O', N', I', K', hrk', hI', hKk', ⟨⟨hpO, _, hKI', hI63, hb1, _⟩, hIN', hN63'⟩⟩ := hL (rkf P4 a.p0.hp) (by simp)
              rw [ev_add2 (ev_lw hKk') (ev_cw _ 1)] at hv; cases hv
              have := hb1 hN63'
              exact hs_cons ⟨O', N', I', K' + 1, (lk_set_ne _ _ (by decide)).trans hrk',
                (lk_set_ne _ _ (by decide)).trans hI', lk_set_self _ _ _, hpO, by bv_omega, hIN', hN63', this.1, this.2.1⟩
                (hs_upd (fun f hf => hBase4 f hf bKept (by simp)) (hs_mono hL (fun f hf => List.mem_cons_of_mem _ hf))))
        · refine hoareG_skipA fun m hm => by
            obtain ⟨O', N', I', K', hrk', hI', hKk', ⟨⟨hpO, _, hKI', hI63, hb1, _⟩, hIN', hN63'⟩⟩ := hm (rkf P4 a.p0.hp) (by simp)
            have := hb1 hN63'
            exact hs_cons ⟨O', N', I', K', hrk', hI', hKk', hpO, by omega, hIN', hN63', this.1, this.2.1⟩
              (hs_mono hm (fun f hf => List.mem_cons_of_mem _ hf))
      · refine hoareG_assignA hK fun u _ hL v hv => by
          obtain ⟨O', N', I', K', hrk', hI', hKk', hpO, hKI', hIN', hN63', hb3, hb4⟩ := hL (rkf Pm a.p0.hp) (by simp)
          rw [ev_add2 (ev_lw hI') (ev_cw _ 1)] at hv; cases hv
          exact hs_cons ⟨O', N', I' + 1, K', (lk_set_ne _ _ (by decide)).trans hrk', lk_set_self _ _ _,
            (lk_set_ne _ _ (by decide)).trans hKk', hpO, by omega, by bv_omega, by bv_omega,
            fun _ => ⟨hb3, hb4, by bv_omega⟩, fun h => by omega⟩
            (hs_upd (fun f hf => hBase4 f hf bI (by simp)) (hs_mono hL (fun f hf => List.mem_cons_of_mem _ hf)))
    have hP4 : APre a (Hs (rkf P4 a.p0.hp :: base)) s := by
      obtain ⟨O', N', I', K', hrk', hI', hK', hp3⟩ := hP.2 (rkf P3 a.p0.hp) (by simp)
      rw [hrk0] at hrk'; cases hrk'; rw [hI0] at hI'; cases hI'; rw [hK0] at hK'; cases hK'
      exact ⟨hP.1, hs_cons ⟨O, N, I0, K0, hrk0, hI0, hK0, hp3, hlt, hN63⟩
        (hs_mono hP.2 (fun f hf => List.mem_cons_of_mem _ hf))⟩
    have hres := Frames.hoare_of_hoareG hOne s hs hP4 hgood
    refine ⟨hres.2.1 hnone, ?_⟩
    have hP3' := (hres.2.1 hnone).2 (rkf P3 a.p0.hp) (by simp)
    obtain ⟨O', N', I', K', hrk', hI', hK', hp3'⟩ := hP3'
    have hrk_keep : (evaluateHOLFiniteState s fBody).2.locals.lookup bRk =
        some (.rStruct [.val (.word O), .val (.word N)]) :=
      (keepsB_sound bRk fBody (by decide_cbv) s (Or.inl hnone)).trans hrk0
    have hI_step : (evaluateHOLFiniteState s fBody).2.locals.lookup bI =
        some (.val (.word (I0 + 1))) := stepsB_sound bI true fBody (by decide_cbv) s I0 hI0 (Or.inl hnone)
    rw [hrk_keep] at hrk'; cases hrk'
    rw [hI_step] at hI'; cases hI'
    exact ⟨I0 + 1, K', hrk_keep, hI_step, hK', hp3'.2.2.1, by omega⟩
  -- Apply `costP_while_exact` to `filterLoop`
  let fMu : State σ → Nat := fun s =>
    match s.locals.lookup bI with
    | some (.val (.word I0)) => N.toNat - I0.toNat
    | _ => 0
  have hFI_dec : ∀ s, FI s → FI (decClockHOLFinite s) := fun s h =>
    ⟨⟨awInv_same hK h.1.1 rfl rfl rfl rfl, h.1.2⟩, h.2⟩
  have hFilterCost : Inv.CostP σ guestCtx FI filterLoop (BuilderHeapCountFast.cap32 * (filterBodyUltra + 1)) := by
    unfold filterLoop
    refine Inv.CostP.mono (B := N.toNat * (filterBodyUltra + 1)) ?_ (Nat.mul_le_mul_right _ hNcap)
    refine AcceptedExactWhileCost.costP_while_exact (I := FI) fMu N.toNat hFI_dec (fun _ => rfl)
      hfBody_cost ?_ ?_ ?_ ?_
    · intro s hs hP hgood hr
      rcases hr with hr | hr
      · exact hfStep_hoare s hs hP hgood hr
      · exact absurd hr (noContB_sound fBody (by decide_cbv) s)
    · intro s _ ⟨_, I0, _, _, hI0, _, _, _⟩ _; simp only [fMu, hI0]; omega
    · intro s _ ⟨_, I0, _, hrk0, hI0, _, _, hIN⟩ ⟨w, hw, hw0⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lw hI0] at hx; cases hx
      rw [ev_rfield (Struct.ev_lw' hrk0) 1] at hy
      simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
      have hlt := signed_less_true_lt (by omega) hN63 hxy
      simp only [fMu, hI0]; omega
    · intro k s hs ⟨hFI, hcnd, hk⟩ hgood hr
      obtain ⟨_, I0, _, hrk0, hI0, _, _, hIN⟩ := hFI
      obtain ⟨w, hw, hw0⟩ := hcnd
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lw hI0] at hx; cases hx
      rw [ev_rfield (Struct.ev_lw' hrk0) 1] at hy
      simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
      have hlt := signed_less_true_lt (by omega) hN63 hxy
      have hI1 := stepsB_sound bI true fBody (by decide_cbv) s I0 hI0 hr
      simp only [fBody, filterLoop, stepFun, ite_true] at hI1
      have hadd : (I0 + 1).toNat = I0.toNat + 1 := by
        rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
      simp only [fMu, hI0, hI1, hadd] at hk ⊢; omega
  have hFilterHoare : Hoare σ guestCtx FI filterLoop
      (fun r t => r = none → APre a (Hs (rkf P5 a.p0.hp :: base)) t ∧
        ∃ K : BitVec 64, t.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ BuilderHeapCountFast.cap32) := by
    have hBase4 : ∀ f ∈ base, ∀ x ∈ [bRk, bI, bKept, bHasw], x ∉ f.vars :=
      fun f hf x hx => hBaseAv x (by simp at hx ⊢; tauto) f hf
    have hFl := Frames.hoare_of_hoareG (hoareG_filterLoop hK hc (base := base) hBase4 (Ret := fun _ => False))
    have hfNoBrk : ∀ s : State σ, (evaluateHOLFiniteState s fBody).1 ≠ some .break := by
      intro s
      unfold fBody filterLoop
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; · simp
      split; · simp
      split; · simp
      cases evaluateHOLFiniteState (callEntryStateHOLFinite s _) _ with
      | mk rb st =>
        dsimp only
        cases rb with
        | none => simp
        | some rv =>
          cases rv with
          | returned w =>
            dsimp only; split
            · exact CopyS.noBrkB_sound _ (by decide_cbv) _
            · simp
          | _ => simp
    have hfNoRet : ∀ (s : State σ) (v : ValueHOL 64), (evaluateHOLFiniteState s fBody).1 ≠ some (.returned v) := by
      intro s v
      unfold fBody filterLoop
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; · simp
      split; · simp
      split; · simp
      cases evaluateHOLFiniteState (callEntryStateHOLFinite s _) _ with
      | mk rb st =>
        dsimp only
        cases rb with
        | none => simp
        | some rv =>
          cases rv with
          | returned w =>
            dsimp only; split
            · set s_ite : State σ := setVarHOLFinite bHasw w { st with locals := s.locals }
              rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
              cases h1 : evaluateHOLFiniteState s_ite (.ite _ _ _) with
              | mk r1 t1 =>
                dsimp only
                have hite : r1 ≠ some (.returned v) := by
                  change (r1, t1).1 ≠ some (.returned v)
                  rw [← h1]
                  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                  split
                  · split
                    · rw [evaluateHOLFiniteState_skip]; simp
                    · rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                      cases h2 : evaluateHOLFiniteState s_ite (.store _ _) with
                      | mk r2 t2 =>
                        dsimp only
                        have hst : r2 ≠ some (.returned v) := by
                          change (r2, t2).1 ≠ some (.returned v)
                          rw [← h2]
                          rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                          repeat' (split <;> try simp)
                        cases r2 with
                        | none =>
                          rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                          repeat' (split <;> try simp)
                        | some _ => exact hst
                  · simp
                cases r1 with
                | none =>
                  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                  repeat' (split <;> try simp)
                | some _ => exact hite
            · simp
          | _ => simp
    have hK_le : Hoare σ guestCtx FI filterLoop (fun r t => r = none → FI t) :=
      hoare_while (I := FI) hFI_dec
        (fun s hs hP hgood =>
          ⟨fun h => hfStep_hoare s hs hP hgood h,
           fun h => absurd h (noContB_sound fBody (by decide_cbv) s),
           fun h => absurd h (hfNoBrk s),
           fun v h => absurd h (hfNoRet s v)⟩)
        (fun _ _ hI _ _ => hI)
    intro s hs hFI hgood hr
    have h1 := (hFl s hs hFI.1 hgood).2.1 hr
    have h2 := hK_le s hs hFI hgood hr
    obtain ⟨_, I0, K0, _, _, hK0, hKI, hIN⟩ := h2
    exact ⟨h1, K0, hK0, by omega⟩
  refine Inv.costP_seq hFilterCost hFilterHoare ?_
  -- sort_elems(rk.0, kept, 32, 2, tmp)
  refine Inv.costP_seq (R := fun t => APre a (Hs base) t ∧
      ∃ K : BitVec 64, t.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ BuilderHeapCountFast.cap32) ?_ ?_ ?_
  · refine Inv.CostP.pre (sortCall_costN (σ := σ) (Nmax := BuilderHeapCountFast.cap32) (Emin := 32) (M := 32)
        (by decide) (by decide) (by decide) le_rfl le_rfl (b := lv bKept))
      (fun s _ h => ⟨h.2.choose, by rw [ev_lv]; exact h.2.choose_spec.1, h.2.choose_spec.2⟩)
  · intro s hs ⟨hP, K, hKept, hKle⟩ hgood hr
    have h0hp := hK.hle
    have hsort := Frames.hoare_of_hoareG (BalEnc.hoareG_callH hK (asp_sort_keys hK hc) (Ret' := fun _ => False) (fun u _ hPu vs hvs _ => by
      obtain ⟨v1, v2, v3, v4, v5, rfl, f1, f2, f3, f4, f5⟩ := evs_five hvs
      obtain ⟨O', N', I', K', hrk', _, hKk', hpO, hb⟩ := hPu.2 (rkf P5 a.p0.hp) (by simp)
      obtain ⟨Tm, hTm, -⟩ := hPu.2 (wd bTmp) (by simp [base, ex, ex3])
      rw [ev_rfield (Struct.ev_lw' hrk') 0] at f1; simp only [List.getElem?_cons_zero] at f1
      rw [ev_lw hKk'] at f2; rw [ev_cw] at f3 f4; rw [ev_lw hTm] at f5
      cases f1; cases f2; cases f3; cases f4; cases f5
      exact ⟨O', K', Tm, rfl, by omega, hb⟩)) s hs hP hgood
    have hP' := hsort.2.1 hr
    have hK' : (evaluateHOLFiniteState s _).2.locals.lookup bKept = some (.val (.word K)) :=
      (keepsB_sound bKept _ (by decide_cbv) s (Or.inl hr)).trans hKept
    exact ⟨⟨hP'.1, hs_mono hP'.2 (fun f hf => List.mem_cons_of_mem _ hf)⟩, K, hK', hKle⟩
  -- q = p + 9
  refine Inv.costP_seq (R := fun t => APre a (Hs (cf bP bQ a.h0 (B0 + 9) ++ base)) t ∧
      ∃ K : BitVec 64, t.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ BuilderHeapCountFast.cap32)
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ ⟨hP, K, hKept, hKle⟩ v hv _ _ => by
      obtain ⟨Pv, hPv, h1, h2⟩ := hP.2 (Fct.bd bP a.h0 B0) (by simp [base, pf])
      rw [ev_add2 (ev_lw hPv) (ev_cw _ 9)] at hv; cases hv
      exact ⟨⟨awInv_same hK hP.1 rfl rfl rfl rfl,
        hs_append (hs_cf_new (by decide) hPv (by omega) (by omega) (by omega)) (hs_upd (hBaseAv bQ (by simp)) hP.2)⟩,
        K, (lk_set_ne _ _ (by decide)).trans hKept, hKle⟩
  -- i = 0
  refine Inv.costP_seq (R := fun t => APre a (Hs (kJ a.h0 B0 base)) t ∧
      t.locals.lookup bI = some (.val (.word 0)) ∧
      ∃ K : BitVec 64, t.locals.lookup bKept = some (.val (.word K)) ∧ K.toNat ≤ BuilderHeapCountFast.cap32)
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ ⟨hP, K, hKept, hKle⟩ v hv _ _ => by
      rw [ev_cw] at hv; cases hv
      exact ⟨⟨awInv_same hK hP.1 rfl rfl rfl rfl,
        hs_append (hs_upd (by intro f hf; simp only [cf, List.mem_cons, List.not_mem_nil, or_false] at hf; rcases hf with rfl | rfl <;> simp [Fct.vars] <;> decide)
          (hs_mono hP.2 (fun f hf => List.mem_append_left _ hf)))
          (hs_cons (bd_wd _ _ _) (hs_upd (hBaseAv bI (by simp)) (hs_mono hP.2 (fun f hf => List.mem_append_right _ hf))))⟩,
        lk_set_self _ _ _, K, (lk_set_ne _ _ (by decide)).trans hKept, hKle⟩
  -- keysLoop
  refine Inv.costP_seq (R := APre a (Hs (kJ a.h0 B0 base))) ?_ ?_ ?_
  · unfold keysLoop
    refine Inv.CostP.pre (while_cap_cost (Nmax := BuilderHeapCountFast.cap32) (by decide) hKeysBody
        (stepsB_sound bI true _ (by rfl)) (keepsB_sound bKept _ (by rfl)))
      (fun s _ ⟨_, hI0, hKept⟩ => ⟨hI0, hKept⟩)
  · intro s hs hp ht hr
    have hh := Frames.hoare_of_hoareG (hoareG_keysLoop hK hc le_rfl (by omega) (base := base)
        (fun f hf x hx => hBaseAv x (by simp at hx ⊢; tauto) f hf) hwP (Ret := fun _ => False))
    exact (hh s hs hp.1 ht).2.1 hr
  -- wrapS bHl5 bP bQ balSec
  refine costP_wrapS hK hcb (UB := B0 + 9) (by omega) (by decide) (by decide)
    (fun f hf => by
      simp only [kJ, cf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf
      rcases hf with (rfl | rfl) | rfl | hf
      · simp [Fct.vars]; decide
      · simp [Fct.vars]; decide
      · simp [Fct.vars, wd]; decide
      · exact hBaseAv bHl5 (by simp) f hf)
    (fun m hm => by
      obtain ⟨B, hB, hB1, hB2⟩ := hm (Fct.bd bP a.h0 B0) (by simp [kJ, base, pf])
      obtain ⟨C, hCc, hC1, hC2⟩ := hm (Fct.bd bQ a.h0 (B0 + 9)) (by simp [kJ, cf])
      obtain ⟨B', C', hB', hC'', hrel⟩ := hm (Fct.rel bP bQ) (by simp [kJ, cf])
      rw [hB] at hB'; cases hB'; rw [hCc] at hC''; cases hC''
      exact ⟨B, C, hB, hCc, hB1, hrel, hC2⟩)
    (fun m B C B' hm hB hCc h1 h2 h3 => by
      obtain ⟨B1, hB1', hB1, _⟩ := hm (Fct.bd bP a.h0 B0) (by simp [kJ, base, pf])
      rw [hB] at hB1'; cases hB1'
      obtain ⟨D, B2, hD, hB2', hrel⟩ := hm (Fct.rel bDst bP) (by simp [kJ, base, pf])
      rw [hB] at hB2'; cases hB2'
      refine hs_append (hs_cons ⟨B', lookup_update_self _ _ _, by omega, by omega⟩
        (hs_cons ⟨D, B', by rw [lookup_update_ne _ _ (by decide)]; exact hD,
          lookup_update_self _ _ _, by omega⟩ (hs_nil _))) ?_
      exact hs_upd (x := bP) (v := .val (.word B')) (ex3_avoid _ _ _ _ _ (by decide)) (hs_mono hm (fun f hf => by simp [kJ, base, ex, hf])))
    (balSec_cost_ultra hK hc hcb hAm hAty (dst := dst))

/-! ## 6. Ultra-fast `storSec` and `bal_encode_account` (`callee_cost_ultra`) -/

abbrev storSecUltra : Nat :=
  BuilderHeapCountFast.cap32 * (slotBodyUltra + 1) + (wrapCostFast + keysSecUltra)

theorem storSec_cost_ultra {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcb : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {A : Obj} (hAm : A ∈ a.Γ0) (hAty : A.ty = tAD) {dst O N : BitVec 64}
    (hNcap : N.toNat ≤ BuilderHeapCountFast.cap32) :
    Inv.CostP σ guestCtx
      (fun s => APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)) s ∧
        s.locals.lookup bSlots = some (.rStruct [.val (.word O), .val (.word N)]))
      storSec storSecUltra := by
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := by
    rcases a with ⟨C, H, gw, s0, Γ0, p0, h0⟩
    obtain ⟨rfl, rfl⟩ := hc
    exact writerOK_put hK BalEnc.put_cs
  let ex := ex3 a.Γ0 a.p0.hp a.h0 A dst
  have hExAv : ∀ x ∈ [bP, bQ, bI, bW, bSlot, bM, bL, bN, bLp, bR, bSv, bCs, bJ, bE, bC, bHl, bHl2, bHl3, bHl4], Av ex x :=
    fun x hx f hf => ex3_avoid _ _ _ _ _ ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bSlot, bM, bL, bN, bLp, bR, bSv, bCs, bJ, bE, bC, bHl, bHl2, bHl3, bHl4], y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf
  unfold storSec storSecUltra
  -- q = p + 9
  refine Inv.costP_dec fun s0 _ ⟨hP0, hSl0⟩ vQ hvQ _ => ?_
  obtain ⟨Pv, hPv, h1, h2⟩ := hP0.2 (Fct.bd bP a.h0 B0) (by simp [pf])
  rw [ev_add2 (ev_lw hPv) (ev_cw _ 9)] at hvQ; cases hvQ
  have hQ0 : APre a (Hs (cf bP bQ a.h0 (B0 + 16) ++ (pf a.h0 B0 ++ ex))) (setVarHOLFinite bQ _ s0) :=
    ⟨awInv_same hK hP0.1 rfl rfl rfl rfl,
      hs_append (hs_cf_new (by decide) hPv (by omega) (by omega) (by omega))
        (hs_upd (fun f hf => by simp only [pf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf; rcases hf with (rfl | rfl) | hf; simp [Fct.vars]; decide; simp [Fct.vars]; decide; exact hExAv bQ (by simp) f hf) hP0.2)⟩
  -- i = 0
  refine Inv.costP_dec fun s1 _ hs1eq vI hvI _ => ?_
  subst hs1eq; rw [ev_cw] at hvI; cases hvI
  let SI : State σ → Prop := fun s =>
    APre a (Hs (sJ a.h0 B0 ex)) s ∧
    s.locals.lookup bSlots = some (.rStruct [.val (.word O), .val (.word N)]) ∧
    ∃ I0 : BitVec 64, s.locals.lookup bI = some (.val (.word I0)) ∧ I0.toNat ≤ N.toNat
  have hSI0 : SI (setVarHOLFinite bI (.val (.word 0)) (setVarHOLFinite bQ _ s0)) :=
    ⟨⟨awInv_same hK hQ0.1 rfl rfl rfl rfl,
      hs_cons (bd_wd _ _ _) (hs_upd (fun f hf => by
        simp only [cf, pf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf
        rcases hf with (rfl | rfl) | (rfl | rfl) | hf
        · simp [Fct.vars]; decide
        · simp [Fct.vars]; decide
        · simp [Fct.vars]; decide
        · simp [Fct.vars]; decide
        · exact hExAv bI (by simp) f hf) hQ0.2)⟩,
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hSl0),
      0, lk_set_self _ _ _, Nat.zero_le _⟩
  refine Inv.CostP.pre (P := SI) ?_ (fun t _ ht => ht ▸ hSI0)
  have hN63 : N.toNat < 2 ^ 63 := Nat.lt_of_le_of_lt hNcap (by decide)
  let sMu : State σ → Nat := fun s =>
    match s.locals.lookup bI with
    | some (.val (.word I0)) => N.toNat - I0.toNat
    | _ => 0
  have hSI_dec : ∀ s, SI s → SI (decClockHOLFinite s) := fun s h =>
    ⟨⟨awInv_same hK h.1.1 rfl rfl rfl rfl, h.1.2⟩, h.2⟩
  have hBodyH := Frames.hoare_of_hoareG (hoareG_slotBody hK hc le_rfl (by omega)
    (ex := ex) (by simp [ex, ex3, scf]) (by simp [ex, ex3])
    (fun f hf x hx => hExAv x (by simp at hx ⊢; tauto) f hf) hwP (Ret := fun _ => False))
  have hLoopC : Inv.CostP σ guestCtx SI
      (.while (.cmp .less (lv bI) (.rfield 1 (lv bSlots))) slotBody)
      (BuilderHeapCountFast.cap32 * (slotBodyUltra + 1)) := by
    refine Inv.CostP.mono (B := N.toNat * (slotBodyUltra + 1)) ?_ (Nat.mul_le_mul_right _ hNcap)
    refine AcceptedExactWhileCost.costP_while_exact (I := SI) sMu N.toNat hSI_dec (fun _ => rfl) ?_ ?_ ?_ ?_ ?_
    · refine Inv.CostP.pre (slotBody_cost_ultra hK hc hcb) fun s _ ⟨⟨hP, _⟩, _⟩ => by
        obtain ⟨SC, hSC, hfitSc⟩ := hP.2 (scf a.Γ0) (by simp [sJ, cf, pf, ex, ex3])
        exact ⟨hP.1, SC, hSC, hfitSc⟩
    · intro s hs ⟨⟨hP, hSl, I0, hI0, hIN⟩, hcnd⟩ hgood hr
      obtain ⟨w, hw, hw0⟩ := hcnd
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lw hI0] at hx; cases hx
      rw [ev_rfield (Struct.ev_lw' hSl) 1] at hy
      simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
      have hlt := signed_less_true_lt (by omega) hN63 hxy
      have hnone : (evaluateHOLFiniteState s slotBody).1 = none := by
        rcases hr with hr | hr
        · exact hr
        · exact absurd hr (noContB_sound slotBody (by decide_cbv) s)
      have hP' := (hBodyH s hs hP hgood).2.1 hnone
      have hSl' := (keepsB_sound bSlots slotBody (by decide_cbv) s (Or.inl hnone)).trans hSl
      have hI1 := stepsB_sound bI true slotBody (by decide_cbv) s I0 hI0 (Or.inl hnone)
      have hadd : (I0 + 1).toNat = I0.toNat + 1 := by
        rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
      exact ⟨hP', hSl', I0 + 1, hI1, by omega⟩
    · intro s _ ⟨_, _, I0, hI0, _⟩ _; simp only [sMu, hI0]; omega
    · intro s _ ⟨_, hSl, I0, hI0, hIN⟩ ⟨w, hw, hw0⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lw hI0] at hx; cases hx
      rw [ev_rfield (Struct.ev_lw' hSl) 1] at hy
      simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
      have hlt := signed_less_true_lt (by omega) hN63 hxy
      simp only [sMu, hI0]; omega
    · intro k s hs ⟨⟨hP, hSl, I0, hI0, hIN⟩, hcnd, hk⟩ _ hr
      obtain ⟨w, hw, hw0⟩ := hcnd
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lw hI0] at hx; cases hx
      rw [ev_rfield (Struct.ev_lw' hSl) 1] at hy
      simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
      have hlt := signed_less_true_lt (by omega) hN63 hxy
      have hI1 := stepsB_sound bI true slotBody (by decide_cbv) s I0 hI0 hr
      simp only [stepFun, ite_true] at hI1
      have hadd : (I0 + 1).toNat = I0.toNat + 1 := by
        rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
      simp only [sMu, hI0, hI1, hadd] at hk ⊢; omega
  have hLoopH : Hoare σ guestCtx SI (.while (.cmp .less (lv bI) (.rfield 1 (lv bSlots))) slotBody)
      (fun r t => r = none → APre a (Hs (sJ a.h0 B0 ex)) t) := by
    have hW := Frames.hoare_of_hoareG (hoareG_whileA hK
      (c := .cmp .less (lv bI) (.rfield 1 (lv bSlots)))
      (J := Hs (sJ a.h0 B0 ex)) (J' := Hs (sJ a.h0 B0 ex))
      (hoareG_pre (hoareG_slotBody hK hc le_rfl (by omega) (ex := ex) (by simp [ex, ex3, scf]) (by simp [ex, ex3])
        (fun f hf x hx => hExAv x (by simp at hx ⊢; tauto) f hf) hwP (Ret := fun _ => False))
        (fun _ _ h => h.1))
      (fun _ _ h _ => h))
    exact fun s hs hSI hgood hr => (hW s hs hSI.1 hgood).2.1 hr
  refine Inv.costP_seq hLoopC hLoopH ?_
  refine costP_wrapS hK hcb (UB := B0 + 16) (by omega) (by decide) (by decide)
    (fun f hf => by
      simp only [sJ, cf, pf, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf
      rcases hf with rfl | (rfl | rfl) | (rfl | rfl) | hf
      · simp [Fct.vars, wd]; decide
      · simp [Fct.vars]; decide
      · simp [Fct.vars]; decide
      · simp [Fct.vars]; decide
      · simp [Fct.vars]; decide
      · exact hExAv bHl4 (by simp) f hf)
    (fun m hm => by
      obtain ⟨B, hB, hB1, hB2⟩ := hm (Fct.bd bP a.h0 B0) (by simp [sJ, pf])
      obtain ⟨C, hCc, hC1, hC2⟩ := hm (Fct.bd bQ a.h0 (B0 + 16)) (by simp [sJ, cf])
      obtain ⟨B', C', hB', hC'', hrel⟩ := hm (Fct.rel bP bQ) (by simp [sJ, cf])
      rw [hB] at hB'; cases hB'; rw [hCc] at hC''; cases hC''
      exact ⟨B, C, hB, hCc, hB1, hrel, hC2⟩)
    (fun m B C B' hm hB hCc h1 h2 h3 => by
      obtain ⟨B1, hB1', hB1, _⟩ := hm (Fct.bd bP a.h0 B0) (by simp [sJ, pf])
      rw [hB] at hB1'; cases hB1'
      obtain ⟨D, B2, hD, hB2', hrel⟩ := hm (Fct.rel bDst bP) (by simp [sJ, pf])
      rw [hB] at hB2'; cases hB2'
      refine hs_append (hs_cons ⟨B', lookup_update_self _ _ _, by omega, by omega⟩
        (hs_cons ⟨D, B', by rw [lookup_update_ne _ _ (by decide)]; exact hD,
          lookup_update_self _ _ _, by omega⟩ (hs_nil _))) ?_
      exact hs_upd (hExAv bP (by simp)) (hs_mono hm (fun f hf => by simp [sJ, ex, hf])))
    (keysSec_cost_ultra hK hc hcb hAm hAty (dst := dst))

abbrev encoderCostUltra : Nat :=
  1 + Bnm.cRebT + (0 + (1 + 0 + (1 + skBudget32 + storSecUltra)))

/-- **Drop-in replacement for `FourthBalEncodeCallee.callee_cost` (`~3,800×` smaller!)** -/
theorem callee_cost_ultra {a : AwE σ} (hK : AwOK a) (hc : CsE a) :
    Inv.CalleeCostP σ guestCtx (nm "bal_encode_account")
      (fun vs s => AwInv a s ∧ FourthEncoderEntry.EncoderArgs a vs s) encoderCostUltra := by
  have hC := hX_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hcb : AcceptedBalEncodeCore.CalleeCosts σ guestCtx := AcceptedBalEncodeCallee.accepted_callees
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  have hdt : domTop = 2 ^ 40 := rfl
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨hbody, -, A1, B1, C1, D1, hvs, l1, l2, l3, l4⟩ := Mpt.lookupCode_four
    code_bal_encode_account (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  subst hbody
  intro s0 hs0 ⟨hloc, hinv0, dst, addr, ad, tmp, hvs', hFit, hd1, hd2⟩ hg0
  rw [hvs'] at hvs; simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  let initL : List Fct := [Fct.bd bDst a.h0 (2 ^ 60 - 16), Fct.eqv bDst dst, wd bAddr, Fct.eqv bAd ad, wd bTmp]
  have hInit : APre a (Hs initL) s0 := by
    refine ⟨hinv0, fun f hf => ?_⟩
    simp only [initL, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl | rfl | rfl | rfl
    · exact ⟨dst, by rw [hloc]; exact l1, hd1, by omega⟩
    · show _ = _; rw [hloc]; exact l1
    · exact bd_wide (by rw [hloc]; exact l2)
    · show _ = _; rw [hloc]; exact l3
    · exact bd_wide (by rw [hloc]; exact l4)
  suffices H : Inv.CostP σ guestCtx (APre a (Hs initL)) balBody encoderCostUltra from H s0 hs0 hInit hg0
  unfold balBody encoderCostUltra
  -- p = dst + 9
  refine Inv.costP_dec fun s1 _ hP1 vP hvP _ => ?_
  obtain ⟨D, hD, h1, h2⟩ := hP1.2 (Fct.bd bDst a.h0 (2 ^ 60 - 16)) (by simp [initL])
  rw [ev_add2 (ev_lw hD) (ev_cw _ 9)] at hvP; cases hvP
  have hP2 : APre a (Hs (Fct.bd bP a.h0 (2 ^ 60 - 7) :: Fct.rel bDst bP :: initL)) (setVarHOLFinite bP _ s1) :=
    ⟨awInv_same hK hP1.1 rfl rfl rfl rfl,
      hs_cons ⟨D + 9#64, lk_set_self _ _ _, by bv_omega, by bv_omega⟩
        (hs_cons ⟨D, D + 9#64, (lk_set_ne _ _ (by decide)).trans hD, lk_set_self _ _ _, by bv_omega⟩
          (hs_upd (by intro f hf; simp only [initL, List.mem_cons, List.not_mem_nil, or_false] at hf; rcases hf with rfl | rfl | rfl | rfl | rfl <;> simp [Fct.vars, wd] <;> decide) hP1.2))⟩
  refine Inv.CostP.pre (P := APre a (Hs (Fct.bd bP a.h0 (2 ^ 60 - 7) :: Fct.rel bDst bP :: initL))) ?_ (fun t _ ht => ht ▸ hP2)
  -- w = rlp_encode_bytes(p, addr, 20)
  obtain ⟨RetF, hfB, hRetK⟩ := writerOK_bytes hK hC hA hT
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) Bnm.rlp_encode_bytes_costT)
    (fun _ _ _ _ _ _ => trivial) hfB ?_
  intro s2 _ hP2' vs2 hvs2 _ vW st2 hRW _ _
  obtain ⟨v1, v2, v3, rfl, e1, e2, e3⟩ := evs_three hvs2
  obtain ⟨P0, hP0, hp1, hp2⟩ := hP2'.2 (Fct.bd bP a.h0 (2 ^ 60 - 7)) (by simp)
  rw [ev_lw hP0] at e1; cases e1
  have hretB := hRW (awInv_same hK hP2'.1 rfl rfl rfl rfl) ⟨P0, rfl, hp1, by omega⟩ vW rfl
  obtain ⟨k, hk, hk1, hk2, hk3⟩ := hRetK _ vW hretB.2 P0 rfl; subst hk
  have hP3 : APre a (Hs (Fct.rel2 bP bW Rw :: Fct.bd bP a.h0 (2 ^ 60 - 7) :: Fct.rel bDst bP :: initL))
      (setVarHOLFinite bW (.val (.word (BitVec.ofNat 64 k))) { st2 with locals := s2.locals }) :=
    ⟨awInv_same hK hretB.1 rfl rfl rfl rfl,
      hs_cons ⟨P0, BitVec.ofNat 64 k, (lk_set_ne _ _ (by decide)).trans hP0, lk_set_self _ _ _, k, rfl, hk1, hk2, hk3⟩
        (hs_upd (by intro f hf; simp only [initL, List.mem_cons, List.not_mem_nil, or_false] at hf; rcases hf with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> simp [Fct.vars, wd] <;> decide) hP2'.2)⟩
  refine Inv.CostP.pre (P := APre a (Hs (Fct.rel2 bP bW Rw :: Fct.bd bP a.h0 (2 ^ 60 - 7) :: Fct.rel bDst bP :: initL))) ?_ (fun t _ ht => ht ▸ hP3)
  -- p = p + w
  refine Inv.costP_seq (R := APre a (Hs (pf a.h0 B0 ++ initL))) (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine Frames.hoare_of_hoareG (hoareG_assignA hK
      (L := Hs (Fct.rel2 bP bW Rw :: Fct.bd bP a.h0 (2 ^ 60 - 7) :: Fct.rel bDst bP :: initL))
      (L' := Hs (pf a.h0 B0 ++ initL)) (Ret := fun _ => False) fun s _ hL v hv => by
      obtain ⟨P0', W', hP0', hW', k', hWk', hk1', hk2', hk3'⟩ := hL (Fct.rel2 bP bW Rw) (by simp)
      obtain ⟨D', B1', hD', hB1', hrel⟩ := hL (Fct.rel bDst bP) (by simp)
      obtain ⟨D1', hD1', h1', h2'⟩ := hL (Fct.bd bDst a.h0 (2 ^ 60 - 16)) (by simp [initL])
      rw [hP0'] at hB1'; cases hB1'; rw [hD'] at hD1'; cases hD1'
      rw [ev_add2 (ev_lw hP0') (ev_lw hW')] at hv; cases hv; subst hWk'
      have hk64 : k' < 2 ^ 64 := by omega
      refine hs_append (hs_cons ⟨P0' + BitVec.ofNat 64 k', lk_set_self _ _ _, by bv_omega, by bv_omega⟩
        (hs_cons ⟨D', P0' + BitVec.ofNat 64 k', (lk_set_ne _ _ (by decide)).trans hD', lk_set_self _ _ _, by bv_omega⟩ (hs_nil _))) ?_
      exact hs_upd (by intro f hf; simp only [initL, List.mem_cons, List.not_mem_nil, or_false] at hf; rcases hf with rfl | rfl | rfl | rfl | rfl <;> simp [Fct.vars, wd] <;> decide)
        (hs_mono hL (fun f hf => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hf))))) |>
      fun hh => fun s hs hp ht hr => (hh s hs hp ht).2.1 hr
  -- mark = heap_mark()
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcb.heap_mark)
    (fun _ _ _ _ _ _ => trivial) (asp_mark hK hC) ?_
  intro s3 _ hP3' vs3 hvs3 _ vMk st3 hRMk _ _
  have hvs3' : vs3 = [] := Option.some.inj (hvs3.symm.trans evs_nil)
  have hretMk := hRMk (awInv_same hK hP3'.1 rfl rfl rfl rfl) hvs3' vMk rfl
  obtain ⟨wMk, _, rfl, -, -, hm1, hm2, hm3⟩ := hretMk.2
  have hP4 : APre a (Hs (markf a.p0.hp :: (pf a.h0 B0 ++ initL)))
      (setVarHOLFinite bMark (.val (.word wMk)) { st3 with locals := s3.locals }) :=
    ⟨awInv_same hK hretMk.1 rfl rfl rfl rfl,
      hs_cons ⟨wMk, lk_set_self _ _ _, hm1, hm2, hm3⟩
        (hs_upd (by intro f hf; simp only [pf, initL, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf; rcases hf with (rfl | rfl) | (rfl | rfl | rfl | rfl | rfl) <;> simp [Fct.vars, wd] <;> decide) hP3'.2)⟩
  refine Inv.CostP.pre (P := APre a (Hs (markf a.p0.hp :: (pf a.h0 B0 ++ initL)))) ?_ (fun t _ ht => ht ▸ hP4)
  -- sc = lds (ad + 0)
  refine Inv.costP_dec fun s4 hs4 hP4' vSc hvSc _ => ?_
  obtain ⟨wSc, hwSc, hdSc, rfl⟩ := Struct.ev_load1_inv hvSc
  have hAd4 : s4.locals.lookup bAd = some (.val (.word ad)) := hP4'.2 (Fct.eqv bAd ad) (by simp [initL])
  rw [ev_add2 (ev_lw hAd4) (ev_cw _ 0)] at hwSc; cases hwSc
  rcases hFit with hnull | ⟨A, hAm, hAb, hAty⟩
  · exfalso
    have := nullSafe_guestCtx _ (hs4.2.1 ▸ hdSc)
    have h2' : (ad + 0#64).toNat = ad.toNat := by simp
    unfold nullMax heapBase at *; omega
  subst hAb
  have hFitSc : Fits a.Γ0 (.ptr tHTl32) (rd s4.memory (A.base + 0#64)) := by
    have h1 := obj_field hc hP4'.1 hAm (k := 0) (by rw [hAty]; decide)
    rw [hAty, show (guestC.ty tAD).slot 0 = .ptr tHTl32 from rfl] at h1
    exact h1
  have hP5 : APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)) (setVarHOLFinite bSc (.val (.word (rd s4.memory (A.base + 0#64)))) s4) := by
    refine ⟨awInv_same hK hP4'.1 rfl rfl rfl rfl, ?_⟩
    have hup := hs_upd (x := bSc) (v := .val (.word (rd s4.memory (A.base + 0#64)))) (by
        intro f hf
        simp only [markf, pf, initL, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf
        rcases hf with rfl | (rfl | rfl) | (rfl | rfl | rfl | rfl | rfl) <;>
          simp [Fct.vars, wd, bSc, bMark, bP, bDst, bAd, bTmp, bAddr, bSlots] <;> decide) hP4'.2
    intro f hf
    simp only [ex3, pf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with (rfl | rfl) | (rfl | rfl | rfl | rfl | rfl | rfl | rfl)
    · exact hup _ (by simp [pf])
    · exact hup _ (by simp [pf])
    · exact ⟨_, lk_set_self _ _ _, hFitSc⟩
    · exact hup _ (by simp [markf])
    · exact hup _ (by simp [initL])
    · exact hup _ (by simp [initL])
    · exact hup _ (by simp [initL])
    · exact hup _ (by simp [initL])
    · exact hup _ (by simp [initL])
  refine Inv.CostP.pre (P := APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst))) ?_ (fun t _ ht => ht ▸ hP5)
  -- slots = sorted_keys32(sc, tmp)
  have hAspSk := PackedKeys.slot_keys htabHooks_guestR (a := a) (fun h => csE_g hc h) (asp_sorted_keys32 hK hc)
  refine Band.costP_decCall (sorted_keys32_cost_heap32 (σ := σ)) ?_ hAspSk ?_
  · intro s _ hP vs hvs _
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
    obtain ⟨SC, hSC, hfit⟩ := hP.2 (scf a.Γ0) (by simp [ex3])
    obtain ⟨Tm, hTm, -⟩ := hP.2 (wd bTmp) (by simp [ex3])
    rw [ev_lw hSC] at e1; rw [ev_lw hTm] at e2; cases e1; cases e2
    exact ⟨SC, Tm, rfl, hkHeapPre32_of_aw hc hP.1 (by decide) (by decide) (by decide) hfit⟩
  intro s5 hs5 hP5' vs5 hvs5 _ vSl st5 hRSl _ _
  obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs5
  obtain ⟨SC, hSC, hfit⟩ := hP5'.2 (scf a.Γ0) (by simp [ex3])
  obtain ⟨Tm, hTm, -⟩ := hP5'.2 (wd bTmp) (by simp [ex3])
  rw [ev_lw hSC] at e1; rw [ev_lw hTm] at e2; cases e1; cases e2
  have hretSl := hRSl (awInv_same hK hP5'.1 rfl rfl rfl rfl) ⟨SC, Tm, rfl, hfit, hs5.2.1⟩ vSl rfl
  obtain ⟨⟨O, N, rfl, -, -⟩, hBnd⟩ := hretSl.2
  refine Inv.CostP.pre (storSec_cost_ultra hK hc hcb hAm hAty (dst := dst) (O := O) (N := N) (hBnd O N rfl)) ?_
  rintro t _ rfl
  exact ⟨⟨awInv_same hK hretSl.1 rfl rfl rfl rfl,
    hs_upd (by intro f hf; simp only [pf, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at hf; rcases hf with (rfl | rfl) | hf; simp [Fct.vars]; decide; simp [Fct.vars]; decide; exact ex3_avoid _ _ _ _ _ (by decide) f hf) hP5'.2⟩,
    lk_set_self _ _ _⟩

#eval ("entryCostUltra", entryCostUltra)
#eval ("slotBodyUltra", slotBodyUltra)
#eval ("balTailCostUltra", balTailCostUltra)
#eval ("keysSecUltra", keysSecUltra)
#eval ("storSecUltra", storSecUltra)
#eval ("encoderCostUltra", encoderCostUltra)
#print axioms callee_cost_ultra

end InitECandidate.Solver.Wave4.BalEncFast

