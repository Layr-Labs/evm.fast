import InitECandidate.Solver.Tight2.HpAmort
import InitECandidate.Solver.Tight2.HtabAmort
import InitECandidate.Solver.Band2.MptRoot
import InitECandidate.Solver.Copy.Tiny

/-!
# Pure-heap amortized `_node_rlp_begin` / `_node_rlp_finish` / `_node_rlp_fill` / `node_rlp` / `node_hash` / `mpt_root`

Every non-branch `_node_rlp_begin` (`k ≠ 3`) allocates a compact buffer on the heap (`p.hp < p'.hp`),
paying `TrieFinishFast.bRlpBeginFast = 34.36B ≤ hpU_pure` out of `Tight2.hpPotPure` with **0 amortized ticks**;
a branch `_node_rlp_begin` (`k = 3`) skips `nrbInner` and costs **0 ticks**.

Every `_node_rlp_finish` allocates `alloc(hl + payload)` with `(hl + payload).toNat ≥ 1`, raising `hpOf`
by at least `1` byte (`≤ heapEnd`), paying `TrieFinishFast.priceFast = 1.32T ≤ hpU_pure` out of
`Tight2.hpPotPure` with **0 amortized ticks**.

Consequently:
- Each iteration of `_node_rlp_fill` has amortized cost **`39` ticks** (vs `1.35T`, **`34 billion×` drop**!).
- `_node_rlp_fill`, `node_rlp`, `node_hash` (whose `alloc(32)` pays `keccak256` = `50.84B`), and
  `mpt_root` ALL drop from **`7.0 × 10^17`** to **`~20.3 MILLION` ticks** under `Tight2.AmortCalleeHp`!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6.FillAmort
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.Band2
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd gHeap gFrame gScratch gword)
open InitECandidate.Solver.Tight2 (hpU_pure hpPotPure hpPotPure_anti AmortHp AmortCalleeHp)
open InitECandidate.Solver.HpAm (hpOf hpOf_of)
open InitECandidate.Solver.Wit.WstAmort (IsNorm)

variable {σ : Type}

private abbrev State (σ : Type) := PanSemStateFiniteExact 64 σ

private theorem ptrsOf_eq_of_glob {s t : State σ} (h : t.globals = s.globals) :
    ptrsOf t = ptrsOf s := by
  unfold ptrsOf gword; rw [h]

/-! ## 1. 8-byte word-aligned allocation-pays helper -/

/-- An `Inv.CostP` step costing `B ≤ 8 * hpU_pure` that raises `hpOf` by at least `8` bytes (staying
    `≤ heapEnd`) pays its entire normal-return cost out of `hpPotPure`! -/
theorem amhp_of_cost_alloc8 {X : Ctx 64} {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B) (hB : B ≤ 8 * hpU_pure)
    (hm : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      IsNorm (evaluateHOLFiniteState s p).1 →
        hpOf s + 8 ≤ hpOf (evaluateHOLFiniteState s p).2 ∧
        hpOf (evaluateHOLFiniteState s p).2 ≤ heapEnd) :
    AmortHp σ X P p 0 B := by
  intro s hs hP hg
  have h1 := hc s hs hP hg
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  obtain ⟨h3, h3'⟩ := hm s hs hP hg hN
  have h4 : hpPotPure (evaluateHOLFiniteState s p).2 + hpU_pure * 8 ≤ hpPotPure s := by
    unfold hpPotPure
    rw [← Nat.mul_add]
    exact Nat.mul_le_mul_left _ (by omega)
  have hcomm : hpU_pure * 8 = 8 * hpU_pure := Nat.mul_comm _ _
  omega

private theorem bRlpBegin_le_hpU : TrieFinishFast.bRlpBeginFast ≤ 8 * hpU_pure := by
  unfold hpU_pure; decide +kernel

private theorem bRlpFinish_le_hpU : TrieFinishFast.priceFast ≤ 8 * hpU_pure := by
  unfold hpU_pure; decide +kernel

private theorem bNhAlloc_le_hpU : 1 + 2 + (1 + Tight.KeccakFast.bKeccakFast + 0) + 0 ≤ 8 * hpU_pure := by
  unfold hpU_pure; decide +kernel

private theorem amhp_store_pure {P : State σ → Prop} {a e : ExpHOL 64} :
    AmortHp σ guestCtx P (.store a e) 0 0 :=
  Tight2.amhp_of_cost_pure (Inv.costP_of_cost (cost_store a e)) fun s _ _ _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; swap; · rfl
    split; swap; · rfl
    split <;> rfl

private theorem amhp_return_pure {P : State σ → Prop} {e : ExpHOL 64} :
    AmortHp σ guestCtx P (.return e) 0 0 :=
  Tight2.amhp_of_cost_pure (Inv.costP_of_cost (cost_return e)) fun s _ _ _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · rfl
    split <;> rfl

/-! ## 2. Amortized `_node_rlp_begin` (`0` amortized ticks!) -/

def BeginPreAm (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ FR ND : BitVec 64, ∃ p : Ptrs, vs = [.val (.word FR), .val (.word ND)] ∧
    ptrsOf s = some p ∧ p.Ordered ∧ heapEnd ≤ FR.toNat ∧ FR.toNat + 48 ≤ scratchEnd ∧
    ∃ Nd, TrieOK s Nd p.hp ∧ Nd ND ∧ RecKind (rd s.memory ND)

/-- On a branch node (`rd s.memory ND = 3`), `nrbBody` skips `nrbInner` completely (0 ticks, globals kept). -/
private theorem nrbBody_branch_amhp {FR ND : BitVec 64} :
    AmortHp σ guestCtx
      (fun s => s.locals.lookup (nm "fr") = some (.val (.word FR)) ∧
        s.locals.lookup (nm "node") = some (.val (.word ND)) ∧ rd s.memory ND = 3)
      nrbBody 0 0 := by
  unfold nrbBody
  refine Tight2.amhp_dec fun s _ ⟨hfr, hnd, hk3⟩ v1 hv1 _ => ?_
  obtain ⟨w1, hw1, -, rfl⟩ := ev_load1_inv' hv1
  rw [ev_add_cw hnd 0] at hw1; cases hw1
  rw [rd_add0, hk3]
  refine Tight2.amhp_dec fun s1 _ hs1 v2 hv2 _ => ?_
  subst hs1; rw [ev_cw] at hv2; cases hv2
  refine Tight2.amhp_dec fun s2 _ hs2 v3 hv3 _ => ?_
  subst hs2; rw [ev_cw] at hv3; cases hv3
  refine Tight2.amhp_dec fun s3 _ hs3 v4 hv4 _ => ?_
  subst hs3; rw [ev_cw] at hv4; cases hv4
  refine (Tight2.amhp_seq (B1n := 0) (B1a := 0) (B2n := 0) (B2a := 0) (R := fun _ => True) ?_
    (fun _ _ _ _ _ => trivial)
    (Tight2.amhp_seq (R := fun _ => True) amhp_store_pure (fun _ _ _ _ _ => trivial)
      (Tight2.amhp_seq (R := fun _ => True) amhp_store_pure (fun _ _ _ _ _ => trivial)
        (Tight2.amhp_seq (R := fun _ => True) amhp_store_pure (fun _ _ _ _ _ => trivial) amhp_return_pure)))).mono
    (by omega) (by omega)
  refine (Tight2.amhp_ite (B1n := 0) (B1a := 0) ?_ Tight2.amhp_skip).mono (by omega) (by omega)
  intro u _ ⟨hu, hc⟩ _
  subst hu
  have hk_lk : (setVarHOLFinite (nm "clen") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "cbuf") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "payload") (.val (.word (BitVec.ofNat 64 0)))
          (setVarHOLFinite (nm "k") (.val (.word 3)) s)))).locals.lookup (nm "k") = some (.val (.word 3)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  obtain ⟨w, hw, hw0⟩ := hc
  have hne := notEqual_true (cmp_val_true hw hw0 (ev_lw hk_lk) (ev_cw _ 3))
  exact absurd rfl hne

theorem node_rlp_begin_amhp :
    AmortCalleeHp σ guestCtx (nm "_node_rlp_begin") BeginPreAm 0 TrieFinishFast.bRlpBeginFast := by
  have hbeg : BeginSpec σ guestCtx := beginSpec guestCtx_code
  intro vs body callee rs hl
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_node_rlp_begin (by decide) hl'
  intro s hs ⟨hloc, ⟨FR, ND, p, hvs, hp, hord, hFR1, hFR2, Nd, htr, hNd, hrk⟩, hne⟩ hg
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  by_cases hk3 : rd s.memory ND = 3
  · have hbr := nrbBody_branch_amhp (FR := FR) (ND := ND) s hs
      ⟨by rw [hloc]; exact hA, by rw [hloc]; exact hB, hk3⟩ hg
    exact ⟨fun hN => by have := hbr.1 hN; omega, fun hA' => by have := hbr.2 hA'; omega⟩
  · refine amhp_of_cost_alloc8 (P := fun t => t = s)
      (Inv.costP_of_cost (TrieFinishFast.rlpBeginCostFast _ _ _ _ hl)) bRlpBegin_le_hpU ?_ s hs rfl hg
    intro t ht hts hg' hN
    rcases hts with rfl
    rcases hN with h0 | ⟨v, hv⟩
    · exact absurd h0 hne
    · obtain ⟨⟨p', hp', hord', _, _, _, _⟩, hfoot, _, hcb⟩ :=
        hbeg _ _ _ _ hl t ht hloc (.returned v) hv v rfl FR ND p rfl hp hord hFR1 hFR2 ⟨Nd, htr, hNd, hrk⟩
      have hND_eq : (evaluateHOLFiniteState t nrbBody).2.memory ND = t.memory ND := by
        by_contra hne'
        obtain ⟨n1, n2, n3, -⟩ := htr.1 ND hNd
        have hNDh : ND.toNat < p.hp := by have := nsz_ge (rd t.memory ND); omega
        have hFRh : p.hp ≤ FR.toNat := by have := hord.2.1; omega
        rcases hfoot ND hne' with e | e | e | e
        · have := congrArg BitVec.toNat e; rw [show FR + 24 = FR + BitVec.ofNat 64 24 from rfl, toNat_add_k (by have := scratchEnd_lt; omega)] at this; omega
        · have := congrArg BitVec.toNat e; rw [show FR + 32 = FR + BitVec.ofNat 64 32 from rfl, toNat_add_k (by have := scratchEnd_lt; omega)] at this; omega
        · have := congrArg BitVec.toNat e; rw [show FR + 40 = FR + BitVec.ofNat 64 40 from rfl, toNat_add_k (by have := scratchEnd_lt; omega)] at this; omega
        · exact e.1 ⟨n1, hNDh⟩
      obtain ⟨p1, hp1, hc1, hc2⟩ := hcb (by show rd (evaluateHOLFiniteState t nrbBody).2.memory ND ≠ 3; rw [rd_eq hND_eq]; exact hk3)
      rw [hp'] at hp1; cases hp1
      rw [hpOf_of hp, hpOf_of hp']
      have h8p : p.hp % 8 = 0 := hord.2.2.2.2.2.1
      have h8p' : p'.hp % 8 = 0 := hord'.2.2.2.2.2.1
      exact ⟨by omega, hord'.2.1⟩

/-! ## 3. Amortized `_node_rlp_finish` (`0` amortized ticks!) -/

def FinPreAm (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ FR ND : BitVec 64, ∃ p : Ptrs, vs = [.val (.word FR), .val (.word ND)] ∧
    ptrsOf s = some p ∧ p.Ordered ∧
    (∃ Nd, TrieOK s Nd p.hp ∧ Nd ND ∧ RecKind (rd s.memory ND)) ∧
    RC s FR ND ∧
    (rd s.memory ND ≠ 3 → heapBase ≤ (panByteAlignHOL (rd s.memory (FR + 24))).toNat ∧
      (panByteAlignHOL (rd s.memory (FR + 24))).toNat < p.hp)

/-- Every normal return of `rlp_encode_bytes(D, _, _)` returns a word `w` with `1 ≤ w.toNat` and
    `D.toNat + w.toNat < 2^63`. -/
private theorem reb_ret_pos_lt63 :
    FunRet σ guestCtx (nm "rlp_encode_bytes") (fun vs v =>
      ∀ D, vs[0]? = some (.val (.word D)) →
        ∃ k : Nat, v = .val (.word (BitVec.ofNat 64 k)) ∧ 1 ≤ k ∧ D.toNat + k < 2 ^ 63) := by
  have hEnc := footD_rlp_encode_bytes (σ := σ) (X := guestCtx) guestCtx_code
    MemSafe.Helpers.alignedDom_guestCtx domTop_guestCtx
  intro vs body callee rs hl s hs hloc _ v hv D hD
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, Sv, Cc, rfl, hA', hS', hC', -, -, -⟩ :=
    lookupCode_three MemSafe.Helpers.code_rlp_encode_bytes (by decide) (by decide) (by decide) hl'
  obtain ⟨D', rfl⟩ := val_of_shapeEq_one hA'
  obtain ⟨S', rfl⟩ := val_of_shapeEq_one hS'
  obtain ⟨N', rfl⟩ := val_of_shapeEq_one hC'
  simp only [List.getElem?_cons_zero, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hD
  subst hD
  obtain ⟨_, _, hret⟩ := hEnc _ _ _ _ hl s hs hloc (.returned v) hv (by simp [Good]) D' S' N' rfl
  obtain ⟨hveq, hlt⟩ := hret v rfl
  refine ⟨encLenN (ld8W s S') N', hveq, ?_, hlt⟩
  unfold encLenN; have := (MemSafe.Helpers.hdrLen_le N'.isLt).1; split <;> omega

private theorem hoare_storeByte_true {a e : ExpHOL 64} :
    Hoare σ guestCtx (fun _ => True) (.storeByte a e) (fun r _ => r = none) := by
  intro s _ _ ht
  revert ht
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split; swap; · intro ht; simp at ht
  split; swap; · intro ht; simp at ht
  split; · intro _; rfl
  · intro ht; simp at ht

/-- Every normal return of `node_write_ref` returns a word `w` with `w.toNat ≤ 33`. -/
private theorem nwr_ret_le33 :
    FunRet σ guestCtx (nm "node_write_ref") (fun _ v =>
      ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 33) := by
  intro vs body callee rs hl s0 hs hloc _ v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, -⟩ := lookupCode_two code_node_write_ref (by decide) hl
  let Q : Option (PanSemResultExact 64) → State σ → Prop := fun ro _ =>
    ∀ v', ro = some (.returned v') → ∃ w : BitVec 64, v' = .val (.word w) ∧ w.toNat ≤ 33
  have hQ : ∀ ro (t : State σ) L, Q ro t → Q ro { t with locals := L } := fun _ _ _ h => h
  have hRet33 : Hoare σ guestCtx (fun _ => True) (.return (cw 33)) Q :=
    hoare_return fun t _ _ v' hv' => by rw [ev_cw] at hv'; cases hv'; exact fun _ h => by cases h; exact ⟨33, rfl, by decide⟩
  have hRet1 : Hoare σ guestCtx (fun _ => True) (.return (cw 1)) Q :=
    hoare_return fun t _ _ v' hv' => by rw [ev_cw] at hv'; cases hv'; exact fun _ h => by cases h; exact ⟨1, rfl, by decide⟩
  have hH : Hoare σ guestCtx (fun _ => True) nwrBody Q := by
    unfold nwrBody
    refine Spec.hoare_seq (R := fun r' _ => r' = none ∨ Q r' s0)
      (hoare_ite (Spec.hoare_seq (R := fun r' _ => r' = none) (hoare_pre hoare_storeByte_true (fun _ _ _ => trivial))
          (fun _ _ _ hr' _ h => absurd h hr') (hoare_pre (hoare_post hRet1 fun _ _ _ _ h => Or.inr h) (fun _ _ _ => trivial)))
        (hoare_skip fun _ _ _ => Or.inl rfl))
      (fun r' _ _ hr' _ h => h.elim (fun h0 => absurd h0 hr') id) ?_
    refine Spec.hoare_seq (R := fun r' _ => r' = none ∨ Q r' s0)
      (hoare_ite (Spec.hoare_seq (R := fun r' _ => r' = none) (hoare_pre hoare_storeByte_true (fun _ _ _ => trivial))
          (fun _ _ _ hr' _ h => absurd h hr')
          (Spec.hoare_seq (R := fun r' _ => r' = none) (hoare_callD (funSpec_true _) (by intros; rfl))
            (fun _ _ _ hr' _ h => absurd h hr')
            (hoare_pre (hoare_post hRet33 fun _ _ _ _ h => Or.inr h) (fun _ _ _ => trivial))))
        (hoare_skip fun _ _ _ => Or.inl rfl))
      (fun r' _ _ hr' _ h => h.elim (fun h0 => absurd h0 hr') id) ?_
    refine Spec.hoare_seq (R := fun r' _ => r' = none)
      (hoare_ite (hoare_callD (funSpec_true _) (by intros; rfl))
        (hoare_skip fun _ _ _ => rfl))
      (fun _ _ _ hr' _ h => absurd h hr') ?_
    refine hoare_decL hQ fun _ _ _ _ _ _ => ?_
    refine hoare_decL hQ fun t1 _ _ vrl _ hsh_rl => ?_
    obtain ⟨RLw, rfl⟩ := val_of_shapeEq_one' (by
      have := (shapeEqHOL_eq_true _ _).mp hsh_rl; exact (shapeEqHOL_eq_true _ _).mpr this.symm)
    unfold nwrK
    refine Spec.hoare_seq (R := fun r' _ => r' = none ∨ Q r' s0) ?_
      (fun r' _ _ hr' _ h => h.elim (fun h0 => absurd h0 hr') id) ?_
    · refine hoare_ite ?_ (hoare_skip fun _ _ _ => Or.inl rfl)
      refine Spec.hoare_seq (R := fun r' u => r' = none ∧ u.locals.lookup (nm "rl") = some (.val (.word RLw)) ∧ RLw.toNat < 32)
        (hoare_callD (funSpec_true _) fun u _ ⟨hu, hc⟩ _ _ _ _ _ _ _ => by
          subst hu
          obtain ⟨wc, hwc, hwc0⟩ := hc
          have hlt := lower_true (cmp_val_true hwc hwc0 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 32))
          exact ⟨rfl, lk_set_self _ _ _, by simpa using hlt⟩)
        (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      refine hoare_return fun u _ ⟨_, hrl, hlt⟩ v' hv' => Or.inr fun _ h => by
        cases h; rw [ev_lw hrl] at hv'; cases hv'; exact ⟨RLw, rfl, by omega⟩
    · refine hoare_decCallL (funSpec_true _) hQ fun _ _ _ _ _ _ _ _ _ _ _ => ?_
      refine Spec.hoare_seq (R := fun r' _ => r' = none) (hoare_pre hoare_storeByte_true (fun _ _ _ => trivial))
        (fun _ _ _ hr' _ h => absurd h hr') ?_
      refine Spec.hoare_seq (R := fun r' _ => r' = none) (hoare_callD (funSpec_true _) (by intros; rfl))
        (fun _ _ _ hr' _ h => absurd h hr') ?_
      exact hoare_pre hRet33 (fun _ _ _ => trivial)
  have := hH s0 hs trivial (by rw [hv]; trivial)
  exact this v hv

/-- Both `finNon3` and `fin3` leave `off` strictly positive (`1 ≤ off.toNat`) when entered with
    `buf = BUF < 2^40` and `1 ≤ off ≤ 9`. -/
private theorem fin_ite_off_pos {BUF : BitVec 64} (hBUF : BUF.toNat < 2 ^ 40) :
    Hoare σ guestCtx
      (fun u => u.locals.lookup (nm "buf") = some (.val (.word BUF)) ∧
        ∃ o : BitVec 64, u.locals.lookup (nm "off") = some (.val (.word o)) ∧ 1 ≤ o.toNat ∧ o.toNat ≤ 9)
      (.ite (.cmp .notEqual (lv (nm "k")) (cw 3)) finNon3 fin3)
      (fun r u => r = none → ∃ o : BitVec 64, u.locals.lookup (nm "off") = some (.val (.word o)) ∧ 1 ≤ o.toNat) := by
  have hStepEnc : ∀ {rn : MlS} {src len : ExpHOL 64}
      (hrn1 : rn ≠ nm "buf") (hrn2 : rn ≠ nm "off"),
      Hoare σ guestCtx
        (fun u => u.locals.lookup (nm "buf") = some (.val (.word BUF)) ∧
          ∃ o : BitVec 64, u.locals.lookup (nm "off") = some (.val (.word o)) ∧
            1 ≤ o.toNat ∧ o.toNat < 2 ^ 63)
        (.decCall rn .one (nm "rlp_encode_bytes") [bufOff, src, len]
          (.assign .local (nm "off") (.op .add [lv (nm "off"), lv rn])))
        (fun r u => r = none → ∃ o : BitVec 64, u.locals.lookup (nm "off") = some (.val (.word o)) ∧ 1 ≤ o.toNat) := by
    intro rn src len hrn1 hrn2
    refine hoare_decCall reb_ret_pos_lt63 fun u _ ⟨hbu, o, hou, ho1, ho63⟩ vs hvs v hR _ => ?_
    obtain ⟨v1, v2, v3, rfl, hv1, -, -⟩ := evs_three_inv' hvs
    unfold bufOff at hv1
    rw [ev_add2 (ev_lw hbu) (ev_lw hou)] at hv1; cases hv1
    obtain ⟨k, rfl, hk1, hklt⟩ := hR (BUF + o) rfl
    have hBo : (BUF + o).toNat = BUF.toNat + o.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    rw [hBo] at hklt
    refine hoare_assign fun u1 _ hu1 w hw _ => ?_
    have ho1' : u1.locals.lookup (nm "off") = some (.val (.word o)) := by
      rw [hu1, lookup_update_ne _ _ hrn2]; exact hou
    have hrn' : u1.locals.lookup rn = some (.val (.word (BitVec.ofNat 64 k))) := by
      rw [hu1, lookup_update_self]
    rw [ev_add2 (ev_lw ho1') (ev_lw hrn')] at hw; cases hw
    intro _
    refine ⟨o + BitVec.ofNat 64 k, ?_, ?_⟩
    · rw [lookup_resVarEq_ne _ _ hrn2]; exact lk_set_self _ _ _
    · rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; omega
  refine hoare_ite ?_ ?_
  · -- `finNon3`
    unfold finNon3
    refine hoare_pre (P := fun u => u.locals.lookup (nm "buf") = some (.val (.word BUF)) ∧
        ∃ o : BitVec 64, u.locals.lookup (nm "off") = some (.val (.word o)) ∧ 1 ≤ o.toNat ∧ o.toNat < 2 ^ 63)
      ?_ (fun u _ ⟨⟨hbu, o, ho, h1, h9⟩, _⟩ => ⟨hbu, o, ho, h1, by omega⟩)
    refine hoare_decCall reb_ret_pos_lt63 fun u _ ⟨hbu, o, hou, ho1, ho63⟩ vs hvs v hR _ => ?_
    obtain ⟨v1, v2, v3, rfl, hv1, -, -⟩ := evs_three_inv' hvs
    unfold bufOff at hv1
    rw [ev_add2 (ev_lw hbu) (ev_lw hou)] at hv1; cases hv1
    obtain ⟨k, rfl, hk1, hklt⟩ := hR (BUF + o) rfl
    have hBo : (BUF + o).toNat = BUF.toNat + o.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    rw [hBo] at hklt
    refine Spec.hoare_seq (R := fun r t => r = none ∧ t.locals.lookup (nm "buf") = some (.val (.word BUF)) ∧
        ∃ o' : BitVec 64, t.locals.lookup (nm "off") = some (.val (.word o')) ∧ 1 ≤ o'.toNat ∧ o'.toNat < 2 ^ 63)
      ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun u1 _ hu1 w hw _ => ?_
      have ho1' : u1.locals.lookup (nm "off") = some (.val (.word o)) := by
        rw [hu1, lookup_update_ne _ _ (by decide)]; exact hou
      have hw' : u1.locals.lookup (nm "w") = some (.val (.word (BitVec.ofNat 64 k))) := by
        rw [hu1, lookup_update_self]
      have hbu' : u1.locals.lookup (nm "buf") = some (.val (.word BUF)) := by
        rw [hu1, lookup_update_ne _ _ (by decide)]; exact hbu
      rw [ev_add2 (ev_lw ho1') (ev_lw hw')] at hw; cases hw
      refine ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact hbu',
        o + BitVec.ofNat 64 k, lk_set_self _ _ _, ?_, ?_⟩
      · rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; omega
      · rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; omega
    · refine hoare_post (Q := fun r u => r = none → ∃ o : BitVec 64, u.locals.lookup (nm "off") = some (.val (.word o)) ∧ 1 ≤ o.toNat)
        ?_ (fun r t _ _ h hr => by
          obtain ⟨o', ho', h1'⟩ := h hr
          exact ⟨o', by rw [lookup_resVarEq_ne _ _ (by decide)]; exact ho', h1'⟩)
      refine hoare_ite
        (hoare_pre (hStepEnc (by decide) (by decide)) fun _ _ h => h.1.2) ?_
      refine hoare_pre (P := fun t => ∃ o' : BitVec 64, t.locals.lookup (nm "off") = some (.val (.word o')) ∧
          1 ≤ o'.toNat ∧ o'.toNat < 2 ^ 63) ?_ (fun _ _ h => h.1.2.2)
      refine hoare_decCall nwr_ret_le33 fun u2 _ ⟨o2, ho2, ho2_1, ho2_63⟩ _ _ v3 hR3 _ => ?_
      obtain ⟨w3, rfl, hw3⟩ := hR3
      refine hoare_assign fun u3 _ hu3 w hw _ => ?_
      have ho2' : u3.locals.lookup (nm "off") = some (.val (.word o2)) := by
        rw [hu3, lookup_update_ne _ _ (by decide)]; exact ho2
      have hw3' : u3.locals.lookup (nm "w3") = some (.val (.word w3)) := by
        rw [hu3, lookup_update_self]
      rw [ev_add2 (ev_lw ho2') (ev_lw hw3')] at hw; cases hw
      intro _
      refine ⟨o2 + w3, by rw [lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _, ?_⟩
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]; omega
  · -- `fin3`
    unfold fin3
    refine hoare_pre (P := fun u => u.locals.lookup (nm "buf") = some (.val (.word BUF)) ∧
        ∃ o : BitVec 64, u.locals.lookup (nm "off") = some (.val (.word o)) ∧ 1 ≤ o.toNat ∧ o.toNat ≤ 9)
      ?_ (fun _ _ h => h.1)
    refine hoare_dec fun u _ ⟨hbu, o, hou, ho1, ho9⟩ vj hvj _ => ?_
    rw [ev_cw] at hvj; cases hvj
    let InvJ : State σ → Prop := fun t =>
      t.locals.lookup (nm "buf") = some (.val (.word BUF)) ∧
      ∃ jv : BitVec 64, jv.toNat ≤ 16 ∧ t.locals.lookup (nm "j") = some (.val (.word jv)) ∧
      ∃ ov : BitVec 64, t.locals.lookup (nm "off") = some (.val (.word ov)) ∧
        1 ≤ ov.toNat ∧ ov.toNat ≤ 9 + 33 * jv.toNat
    refine Spec.hoare_seq (R := fun r t => r = none ∧ InvJ t) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr)
      (hoare_post (hoare_pre (hStepEnc (by decide) (by decide)) fun t _ ⟨_, hbt, jv, hj16, _, ov, hov, ho1', hoM⟩ =>
        ⟨hbt, ov, hov, ho1', by omega⟩) fun r t _ _ h hr => by
          obtain ⟨o', ho', h1'⟩ := h hr
          exact ⟨o', by rw [lookup_resVarEq_ne _ _ (by decide)]; exact ho', h1'⟩)
    refine hoare_pre (P := InvJ) (hoare_while (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h⟩)) ?_
    · refine hoare_post (Q := fun r t => r = none ∧ InvJ t) ?_ fun r t _ _ ⟨hr, hI⟩ =>
        ⟨fun _ => hI, fun h' => (by subst hr; cases h'), fun h' => (by subst hr; cases h'),
         fun _ h' => (by subst hr; cases h')⟩
      unfold finL2
      refine hoare_decCall nwr_ret_le33 fun u1 _ ⟨⟨hbu1, jv, hj16, hjv, ov, hov, hov1, hovM⟩, hc⟩ _ _ v4 hR4 _ => ?_
      obtain ⟨wc, hwc, hwc0⟩ := hc
      have hjlt : jv.toNat < 16 := less16 hj16 (cmp_val_true hwc hwc0 (ev_lw hjv) (ev_cw _ 16))
      obtain ⟨w4, rfl, hw4⟩ := hR4
      refine Spec.hoare_seq (R := fun r t => r = none ∧
          t.locals.lookup (nm "buf") = some (.val (.word BUF)) ∧
          t.locals.lookup (nm "j") = some (.val (.word jv)) ∧
          ∃ ov' : BitVec 64, t.locals.lookup (nm "off") = some (.val (.word ov')) ∧
            1 ≤ ov'.toNat ∧ ov'.toNat ≤ 9 + 33 * (jv.toNat + 1)) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_assign fun u2 _ hu2 w hw _ => ?_
        have hov' : u2.locals.lookup (nm "off") = some (.val (.word ov)) := by
          rw [hu2, lookup_update_ne _ _ (by decide)]; exact hov
        have hw4' : u2.locals.lookup (nm "w4") = some (.val (.word w4)) := by
          rw [hu2, lookup_update_self]
        have hbu2 : u2.locals.lookup (nm "buf") = some (.val (.word BUF)) := by
          rw [hu2, lookup_update_ne _ _ (by decide)]; exact hbu1
        have hjv2 : u2.locals.lookup (nm "j") = some (.val (.word jv)) := by
          rw [hu2, lookup_update_ne _ _ (by decide)]; exact hjv
        rw [ev_add2 (ev_lw hov') (ev_lw hw4')] at hw; cases hw
        refine ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact hbu2,
          by rw [lk_set_ne _ _ (by decide)]; exact hjv2,
          ov + w4, lk_set_self _ _ _, ?_, ?_⟩
        · rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]; omega
        · rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]; omega
      · refine hoare_assign fun u3 _ ⟨_, hbu3, hjv3, ov', hov', h1', h2'⟩ w hw _ => ?_
        rw [ev_add2 (ev_lw hjv3) (ev_cw _ 1)] at hw; cases hw
        have hj1 : (jv + BitVec.ofNat 64 1).toNat = jv.toNat + 1 := toNat_add_k (by omega)
        refine ⟨rfl, by rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hbu3,
          jv + BitVec.ofNat 64 1, by omega, by rw [lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _,
          ov', by rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hov', h1', by rw [hj1]; exact h2'⟩
    · rintro t _ rfl
      refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact hbu, 0, by decide, lk_set_self _ _ _,
        o, by rw [lk_set_ne _ _ (by decide)]; exact hou, ho1, by simp; omega⟩

/-- `finTail` keeps `globals` unchanged, so any `p1.hp ≤ p'.hp ≤ heapEnd` survives to exit. -/
private theorem finTail_globals {P : State σ → Prop} {p0hp : Nat}
    (hP : ∀ u, P u → ∃ p' : Ptrs, ptrsOf u = some p' ∧ p'.Ordered ∧ p0hp + 8 ≤ p'.hp) :
    Hoare σ guestCtx P finTail (fun r t => ∀ v, r = some (.returned v) → p0hp + 8 ≤ hpOf t ∧ hpOf t ≤ heapEnd) := by
  unfold finTail
  refine hoare_seq (R := fun r t => r = none ∧ ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered ∧ p0hp + 8 ≤ p'.hp)
    (hoare_store fun u _ hu _ _ _ _ _ _ => ⟨rfl, hP u hu⟩)
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_seq (R := fun r t => r = none ∧ ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered ∧ p0hp + 8 ≤ p'.hp)
    (hoare_store fun u _ hu _ _ _ _ _ _ => ⟨rfl, hu.2⟩)
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_return fun u _ ⟨_, p', hp', ho', hle⟩ _ _ _ _ => ?_
  have hpE : ptrsOf (emptyLocalsHOLFinite u) = some p' := hp'
  rw [hpOf_of hpE]
  exact ⟨hle, ho'.2.1⟩

/-- On any returning call of `_node_rlp_finish` under `FinPreAm`, `hpOf` increases by at least `8`
    bytes (staying `≤ heapEnd`). -/
theorem finish_hp_inc :
    FunSpec σ guestCtx (nm "_node_rlp_finish") (fun vs s r t => ∀ v, r = .returned v →
      FinPreAm vs s → hpOf s + 8 ≤ hpOf t ∧ hpOf t ≤ heapEnd) := by
  have hC : guestCtx.code.lookup = guestCode := guestCtx_code
  have hA : MemSafe.Helpers.AlignedDom guestCtx := MemSafe.Helpers.alignedDom_guestCtx
  have hT : DomTop guestCtx := domTop_guestCtx
  have hNS : MemSafe.NullSafe guestCtx := MemSafe.nullSafe_guestCtx
  intro vs body callee rs hl s0 hs hloc r hr v hv ⟨FR, ND, p, hvs, hp, hord, ⟨Nd, htrie, hNd, hrk⟩, hRC, hCB⟩
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA0, hB0⟩ := lookupCode_two code_node_rlp_finish (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hfr0 : s0.locals.lookup (nm "fr") = some (.val (.word FR)) := by rw [hloc]; exact hA0
  have hnd0 : s0.locals.lookup (nm "node") = some (.val (.word ND)) := by rw [hloc]; exact hB0
  have hE := heapEnd_lt'
  have hpE := hord.2.1
  obtain ⟨ks, kp, k1, k2, k3, k4, -, k6, -, k8, -⟩ := htrie.2.2.1
  have hK : KOK s0 ks kp := ⟨k1, k2, k3, k4, by omega, by omega⟩
  obtain ⟨hRC3, hRC2, hRC1⟩ := hRC
  set K := rd s0.memory ND with hK'
  set PL0 := rd s0.memory (FR + BitVec.ofNat 64 40) with hPL0
  set CB := rd s0.memory (FR + BitVec.ofNat 64 24) with hCB0
  set CL := rd s0.memory (FR + BitVec.ofNat 64 32) with hCL0
  set PL := pl1 s0 ND PL0 with hPL
  set hlN := MemSafe.Helpers.hdrLen PL.toNat with hhlN
  have hHL' : hdrLen PL = BitVec.ofNat 64 hlN := hdrLen_eq PL
  have hhl1 : 1 ≤ hlN := (MemSafe.Helpers.hdrLen_le PL.isLt).1
  have hhl9 : hlN ≤ 9 := (MemSafe.Helpers.hdrLen_le PL.isLt).2
  let QF : Option (PanSemResultExact 64) → State σ → Prop := fun ro t => ∀ v', ro = some (.returned v') →
    p.hp + 8 ≤ hpOf t ∧ hpOf t ≤ heapEnd
  have hSec : Hoare σ guestCtx (fun t => FP1 s0 FR ND K PL CB CL t) finSecond QF := by
    unfold finSecond
    refine hoare_decCallS ((ret_rlp_list_header_len hC).and (Spec.Inv.funSpec_be _))
      fun t _ hP vs1 hvs1 cal1 v1 st1 ⟨hR1, hbe1⟩ _ _ => ?_
    obtain ⟨u1, rfl, hu1⟩ := evs_one_inv hvs1
    rw [ev_lw hP.1.payload] at hu1; cases hu1
    obtain ⟨hg1, hm1, rfl⟩ := hR1 v1 rfl PL rfl
    refine hoare_conseq (Q := QF) ?_ (fun _ _ h => h) fun _ _ _ _ h => h
    set t1 := setVarHOLFinite (nm "hl") (.val (.word (hdrLen PL))) { st1 with locals := t.locals }
    have h1m : t1.memory = s0.memory := hm1.trans hP.2.1
    have h1g : t1.globals = s0.globals := hg1.trans hP.2.2.1
    have h1b : t1.be = s0.be := hbe1.trans hP.2.2.2
    have h1L : FL FR ND K PL CB CL t1.locals := fL_upd hP.1 fLN_hl _
    have h1hl : t1.locals.lookup (nm "hl") = some (.val (.word (hdrLen PL))) := lk_set_self _ _ _
    refine hoare_decCallS (((MemSafe.allocSpec_alloc hC).and (alloc_ret_hp hC)).and
      (Spec.Inv.funSpec_be _)) fun t2 _ ht2 vs2 hvs2 cal2 v2 st2 ⟨⟨hR2, hR2'⟩, hbe2⟩ _ _ => ?_
    subst ht2
    obtain ⟨u2, rfl, hu2⟩ := evs_one_inv hvs2
    rw [ev_add2 (ev_lw h1hl) (ev_lw h1L.payload)] at hu2; cases hu2
    have hpt1 : ptrsOf (callEntryStateHOLFinite t1 cal2) = some p := by
      show ptrsOf t1 = _; rw [ptrsOf_frame h1g]; exact hp
    obtain ⟨hm2, hg2, p1, hp1, ho1, hmono, hq⟩ := hR2 (by simp [Good]) _ p rfl hpt1 hord
    obtain ⟨q, rfl, hq8, ⟨hq1, hq2⟩, -⟩ := hq _ rfl
    obtain ⟨q', hq', hqp⟩ := hR2' _ rfl p hpt1
    cases hq'
    have hX : FinCtx s0 p p1 Nd ND ks kp q := ⟨hp, hord, htrie, hNd, hK, hqp, hmono.1⟩
    refine hoare_conseq (Q := QF) ?_ (fun _ _ h => h) fun _ _ _ _ h => h
    set t3 := setVarHOLFinite (nm "buf") (.val (.word q)) { st2 with locals := t1.locals }
    have h3m : t3.memory = s0.memory := hm2.trans h1m
    have h3g : ∀ g, g ≠ gHeap → t3.globals.lookup g = s0.globals.lookup g := fun g hgn => by
      show st2.globals.lookup g = _; rw [hg2 g hgn]; show t1.globals.lookup g = _; rw [h1g]
    have h3p : ptrsOf t3 = some p1 := hp1
    have h3b : t3.be = s0.be := hbe2.trans h1b
    have h3L : FL FR ND K PL CB CL t3.locals := fL_upd h1L fLN_buf _
    have h3hl : t3.locals.lookup (nm "hl") = some (.val (.word (hdrLen PL))) := by
      rw [lk_set_ne _ _ (by decide)]; exact h1hl
    have h3buf : t3.locals.lookup (nm "buf") = some (.val (.word q)) := lk_set_self _ _ _
    refine hoare_seq (R := fun r' u => r' = none ∧ u.locals = t3.locals ∧ u.globals = t3.globals ∧
        u.be = s0.be ∧ q.toNat + hlN < 2 ^ 63 ∧
        ∀ a, u.memory a ≠ s0.memory a → MemSafe.Overlap q.toNat hlN a) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_callD ((ret_rlp_encode_list_header hC hT).and (Spec.Inv.funSpec_be _))
        fun u _ hu vs3 hvs3 cal3 v3 st3 ⟨hR3, hbe3⟩ _ => ?_
      subst hu
      rw [evs_cons (ev_lw h3buf) (evs_cons (ev_lw h3L.payload) evs_nil)] at hvs3; cases hvs3
      obtain ⟨hg3, hm3, -, hb3⟩ := hR3 v3 rfl q PL rfl
      refine ⟨rfl, rfl, hg3, hbe3.trans h3b, hb3, fun a ha => ?_⟩
      by_contra hn; exact ha ((hm3 a hn).trans (congrFun h3m a))
    refine hoare_dec fun u _ ⟨_, hul, hug, hube, hub, hum⟩ v4 hv4 _ => ?_
    rw [ev_lw (by rw [hul]; exact h3hl)] at hv4; cases hv4
    refine hoare_conseq (Q := QF) ?_ (fun _ _ h => h) fun _ _ _ _ h => h
    have hS2 : S2 s0 p1 p.hp FR ND K PL CB CL (hdrLen PL) q (fun _ => False) hlN 0
        (setVarHOLFinite (nm "off") (.val (.word (hdrLen PL))) u) := by
      refine ⟨fL_upd (by rw [hul]; exact h3L) fLN_off _, ?_, ?_, ?_, by omega, ?_, hube⟩
      · rw [lk_set_ne _ _ (by decide), hul]; exact h3hl
      · rw [lk_set_ne _ _ (by decide), hul]; exact h3buf
      · rw [lk_set_self, hHL']
      · refine ⟨fun g hgn => ?_, p1, ?_, ho1, le_rfl, fun a ha => ?_⟩
        · show u.globals.lookup g = _; rw [hug]; exact h3g g hgn
        · show ptrsOf u = _; rw [ptrsOf_frame hug]; exact h3p
        · have := ovl_ge hX.hp8 (by rw [hqp]) (hum a ha)
          rw [hqp] at this
          exact Or.inl ⟨this.1, Or.inr (by rw [hqp]; omega)⟩
    have hIte1 : Hoare σ guestCtx (fun u' => S2 s0 p1 p.hp FR ND K PL CB CL (hdrLen PL) q (fun _ => False) hlN 0 u')
        (.ite (.cmp .notEqual (lv (nm "k")) (cw 3)) finNon3 fin3)
        (fun r' u' => r' = none ∧ ∃ off, S2 s0 p1 p.hp FR ND K PL CB CL (hdrLen PL) q
          (WB s0.memory ND ks kp) off 0 u' ∧ BitVec.ofNat 64 off = hdrLen PL + PL) := by
      refine hoare_ite ?_ ?_
      · refine hoare_pre (P := fun u' => S2 s0 p1 p.hp FR ND K PL CB CL (hdrLen PL) q (fun _ => False) hlN 0 u' ∧ K ≠ 3)
          ?_ fun u' _ ⟨h, w, hw, hw0⟩ => ⟨h, notEqual_true (cmp_val_true hw hw0 (ev_lw h.fl.k) (ev_cw _ 3))⟩
        exact hoare_pure fun hK3 => fin_non3 hC hA hT hNS hX hK3 hrk hRC2 hRC1 (hCB hK3).2
      · refine hoare_pre (P := fun u' => S2 s0 p1 p.hp FR ND K PL CB CL (hdrLen PL) q (fun _ => False) hlN 0 u' ∧ K = 3)
          ?_ fun u' _ ⟨h, hc⟩ => ⟨h, notEqual_false (cmp_val_false hc (ev_lw h.fl.k) (ev_cw _ 3))⟩
        exact hoare_pure fun hK3 => fin_br hC hA hT hNS hX hK3 (hRC3 hK3)
    have hIte2 : Hoare σ guestCtx (fun u' => S2 s0 p1 p.hp FR ND K PL CB CL (hdrLen PL) q (fun _ => False) hlN 0 u')
        (.ite (.cmp .notEqual (lv (nm "k")) (cw 3)) finNon3 fin3)
        (fun r' u' => r' = none → ∃ o : BitVec 64, u'.locals.lookup (nm "off") = some (.val (.word o)) ∧ 1 ≤ o.toNat) :=
      hoare_pre (fin_ite_off_pos (BUF := q) (by
          have hlt : heapEnd < 2 ^ 40 := by unfold heapEnd; decide
          have := hord.2.1; rw [hqp]; omega)) fun u' _ h =>
        ⟨h.bufv, BitVec.ofNat 64 hlN, h.offv,
          by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hhl1,
          by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hhl9⟩
    refine hoare_pre (P := fun u' => S2 s0 p1 p.hp FR ND K PL CB CL (hdrLen PL) q (fun _ => False) hlN 0 u')
      ?_ fun u' _ hu' => by subst hu'; exact hS2
    refine hoare_seq (R := fun r' u' => r' = none ∧ ∃ p' : Ptrs, ptrsOf u' = some p' ∧ p'.Ordered ∧ p.hp + 8 ≤ p'.hp)
      ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') (finTail_globals fun _ h => h.2)
    intro u' hu' hP' ht'
    have h1 := hIte1 u' hu' hP' ht'
    have h2 := hIte2 u' hu' hP' ht'
    obtain ⟨hr', off, hS2', hoff⟩ := h1
    obtain ⟨o, ho, ho1⟩ := h2 hr'
    have heq : BitVec.ofNat 64 off = o := by
      have := hS2'.offv.symm.trans ho
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at this
      exact this
    have hlt63 : off < 2 ^ 63 := by have := hS2'.bnd; omega
    have hoff1 : 1 ≤ off := by
      have := congrArg BitVec.toNat heq
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)] at this
      omega
    have hsum1 : 1 ≤ (hdrLen PL + PL).toNat := by
      rw [← hoff, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hoff1
    obtain ⟨_, p', hp', ho', hle', _⟩ := hS2'.af
    have h8p : p.hp % 8 = 0 := hord.2.2.2.2.2.1
    have h8p' : p'.hp % 8 = 0 := ho'.2.2.2.2.2.1
    exact ⟨hr', p', hp', ho', by omega⟩
  have H : Hoare σ guestCtx (fun t => t = s0) finBody QF := by
    unfold finBody
    refine hoare_decL (fun _ _ _ h => h) fun s1 _ hs1 v1 hv1 _ => ?_
    subst s1; obtain rfl := ev_ldN hnd0 hv1; rw [rd_add0]
    refine hoare_decL (fun _ _ _ h => h) fun s2 _ hs2 v2 hv2 _ => ?_
    subst hs2; obtain ⟨w2, hw2, -, rfl⟩ := ev_load1_inv' hv2
    rw [ev_add_cw (by rw [lk_set_ne _ _ (by decide)]; exact hfr0) 40] at hw2; cases hw2
    refine hoare_decL (fun _ _ _ h => h) fun s3 _ hs3 v3 hv3 _ => ?_
    subst hs3; obtain ⟨w3, hw3, -, rfl⟩ := ev_load1_inv' hv3
    rw [ev_add_cw (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hfr0) 24] at hw3; cases hw3
    refine hoare_decL (fun _ _ _ h => h) fun s4 _ hs4 v4 hv4 _ => ?_
    subst hs4; obtain ⟨w4, hw4, -, rfl⟩ := ev_load1_inv' hv4
    rw [ev_add_cw (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
      lk_set_ne _ _ (by decide)]; exact hfr0) 32] at hw4; cases hw4
    refine hoare_pre (fin_first hC (s0 := s0) (FR := FR) (ND := ND) (PL0 := PL0) (CB := CB) (CL := CL) hSec)
      fun t _ ht => ?_
    subst ht
    refine ⟨⟨?_, ?_, ?_, ?_, ?_, ?_⟩, rfl, rfl, rfl⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
        lk_set_ne _ _ (by decide)]; exact hfr0
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
        lk_set_ne _ _ (by decide)]; exact hnd0
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · exact lk_set_self _ _ _
  have := H s0 hs rfl (by rw [hr, hv]; trivial)
  rw [hr] at this
  rw [hpOf_of hp]
  exact this v (by rw [hv])

theorem node_rlp_finish_amhp :
    AmortCalleeHp σ guestCtx (nm "_node_rlp_finish") FinPreAm 0 TrieFinishFast.priceFast := by
  intro vs body callee rs hl
  intro s hs ⟨hloc, hpre, hne⟩ hg
  refine amhp_of_cost_alloc8 (P := fun t => t = s)
    (Inv.costP_of_cost (TrieFinishFast.calleeFast _ _ _ _ hl)) bRlpFinish_le_hpU ?_ s hs rfl hg
  intro t ht hts hg' hN
  subst hts
  rcases hN with h0 | ⟨v, hv⟩
  · exact absurd h0 hne
  · exact finish_hp_inc _ _ _ _ hl t ht hloc _ hv v rfl hpre

/-! ## 4. Amortized `_node_rlp_fill` (`~20.33M` ticks, **34 billion× drop** from `7.0 × 10^17`!) -/

abbrev bFillBodyAmN : Nat := 17 * 2 + 4
abbrev bFillBodyAmA : Nat := 17 * 2 + (4 + max TrieFinishFast.bRlpBeginFast TrieFinishFast.priceFast)
abbrev bFillAmN : Nat := fillM * (bFillBodyAmN + 1) + 7
abbrev bFillAmA : Nat := bFillAmN + bFillBodyAmA + TrieFinishFast.bRlpBeginFast

private theorem scratch_alloc_amhp :
    AmortCalleeHp σ guestCtx (nm "scratch_alloc")
      (fun vs s => ∃ w : BitVec 64, vs = [.val (.word w)] ∧ ∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered) 2 2 := by
  refine Tight2.amhpCallee_of_cost
    (Inv.calleeCostP_of_calleeCost (MemSafe.Wire.calleeCost_guest (f := nm "scratch_alloc") (B := 2) rfl))
    (fun _ _ _ => trivial) ?_
  have hA := MemSafe.allocSpec_scratch_alloc (σ := σ) guestCtx_code
  intro vs body callee rs hl s hs hloc r hr ⟨w, hvs, p, hp, hord⟩ v hv
  obtain ⟨-, -, p', hp', -, hmono, -⟩ := hA _ _ _ _ hl s hs hloc r hr (by rw [hv]; simp [Good]) w p hvs hp hord
  rw [hpOf_of hp, hpOf_of hp']; exact hmono.1

private theorem scratch_mark_amhp :
    AmortCalleeHp σ guestCtx (nm "scratch_mark") (fun _ _ => True) 0 0 := by
  refine Tight2.amhpCallee_of_cost
    (Inv.calleeCostP_of_calleeCost (MemSafe.Wire.calleeCost_guest (f := nm "scratch_mark") (B := 0) rfl))
    (fun _ _ _ => trivial) ?_
  have hM := MemSafe.markSpec'_scratch_mark (σ := σ) guestCtx_code
  intro vs body callee rs hl s hs hloc r hr _ v hv
  have hl' := hl; rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, rfl⟩ := lookupCode_zero MemSafe.AllocImpl.code_scratch_mark hl'
  obtain ⟨-, hg, -⟩ := hM _ _ _ _ hl s hs hloc r hr (by rw [hv]; simp [Good]) rfl
  unfold hpOf; rw [ptrsOf_eq_of_glob hg]

private theorem scratch_release_amhp :
    AmortCalleeHp σ guestCtx (nm "scratch_release")
      (fun _ s => ∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered) 0 0 := by
  refine Tight2.amhpCallee_of_cost
    (Inv.calleeCostP_of_calleeCost (MemSafe.Wire.calleeCost_guest (f := nm "scratch_release") (B := 0) rfl))
    (fun _ _ _ => trivial) ?_
  have hR := MemSafe.releaseSpec_scratch_release (σ := σ) guestCtx_code
  intro vs body callee rs hl s hs hloc r hr ⟨p, hp, hord⟩ v hv
  have hl' := hl; rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, rfl, hshA, -⟩ := lookupCode_one MemSafe.AllocImpl.code_scratch_release hl'
  obtain ⟨w, rfl⟩ := val_of_shapeEq_one hshA
  obtain ⟨-, hw_sc, hg⟩ := hR _ _ _ _ hl s hs hloc r hr (by rw [hv]; simp [Good]) w rfl
  let t := (evaluateHOLFiniteState s (MemSafe.AllocImpl.releaseBody (nm "scratch_ptr"))).2
  change hpOf s ≤ hpOf t
  unfold ptrsOf at hp
  cases ha : gword s gHeap with
  | none => simp [ha] at hp
  | some a =>
    cases hb : gword s gFrame with
    | none => simp [ha, hb] at hp
    | some b =>
      cases hc : gword s gScratch with
      | none => simp [ha, hb, hc] at hp
      | some c =>
        simp [ha, hb, hc] at hp
        have ha' : gword t gHeap = some a := by
          unfold gword; rw [hg gHeap (by decide)]; exact ha
        have hb' : gword t gFrame = some b := by
          unfold gword; rw [hg gFrame (by decide)]; exact hb
        have hc' : gword t gScratch = some w := by
          unfold gword; rw [hw_sc]
        have hp' : ptrsOf t = some ⟨a.toNat, b.toNat, w.toNat⟩ := by
          unfold ptrsOf; rw [ha', hb', hc']
        have hp0 : ptrsOf s = some ⟨a.toNat, b.toNat, c.toNat⟩ := by unfold ptrsOf; rw [ha, hb, hc]
        rw [hpOf_of hp0, hpOf_of hp']

/-- One iteration of `fillBody` under `FInv ∧ top ≠ 0`: amortized cost `bFillBodyAmN = 38` ticks! -/
private theorem fillBody_amhp {Nd : BitVec 64 → Prop} {HP0 S0 : Nat} :
    AmortHp σ guestCtx (fun s => FInv Nd HP0 S0 s ∧ CondTrue s fillCond) fillBody bFillBodyAmN bFillBodyAmA := by
  have hC : guestCtx.code.lookup = guestCode := guestCtx_code
  have hNS : MemSafe.NullSafe guestCtx := MemSafe.nullSafe_guestCtx
  have hN0 : Cost σ guestCtx callNeeds (1 + 0 + 0) :=
    cost_call (Bh := 0) (MemSafe.Wire.calleeCost_guest (f := nm "_node_needs_rlp") (B := 0) rfl) nohandler
  have hS : Cost σ guestCtx scanBody (0 + (0 + (1 + 0 + 0))) :=
    cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) hN0)
  have hE : Cost σ guestCtx extArm (max (0 + (0 + (1 + 0 + 0))) 0) :=
    cost_ite (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _) hN0)) cost_skip
  -- `scanArm` is global-free (`scan_hoare` gives `t.globals = s4.globals`) and costs `≤ 34` ticks!
  unfold fillBody
  refine Tight2.amhp_dec fun s hs ⟨hI, hc⟩ v1 hv1 _ => ?_
  obtain ⟨p, hp, hord, h0, hb0, hsp, hS0, htr, T, d', hT, hch⟩ := hI
  have hT0 : T ≠ 0 := by
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hT] at hx; rw [ev_cw] at hy; cases hx; cases hy
    exact notEqual_true hxy
  obtain ⟨d, rfl⟩ : ∃ d, d' = d + 1 := by
    cases d' with
    | zero => exact absurd hch hT0
    | succ d => exact ⟨d, rfl⟩
  obtain ⟨w, hw, -, rfl⟩ := ev_load_one hv1
  rw [ev_add_cw hT 8] at hw; cases hw
  rw [mem_word s.memory]
  set N := rd s.memory (T + BitVec.ofNat 64 8)
  refine Tight2.amhp_dec fun s1 _ hs1 v2 hv2 _ => ?_
  subst hs1
  obtain ⟨w2, hw2, -, rfl⟩ := ev_load_one hv2
  rw [ev_add_cw (lk_set_self _ _ _) 0] at hw2; cases hw2
  have hN0' : N + BitVec.ofNat 64 0 = N := by simp
  rw [hN0', mem_word (setVarHOLFinite (nm "nd") (.val (.word N)) s).memory N]
  refine Tight2.amhp_dec fun s2 _ hs2 v3 hv3 _ => ?_
  subst hs2; rw [ev_cw] at hv3; cases hv3
  refine Tight2.amhp_dec fun s3 _ hs3 v4 hv4 _ => ?_
  subst hs3; rw [ev_cw] at hv4; cases hv4
  set s4 := setVarHOLFinite (nm "found") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "child") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "k") (.val (.word (rd (setVarHOLFinite (nm "nd") (.val (.word N)) s).memory N)))
        (setVarHOLFinite (nm "nd") (.val (.word N)) s))) with hs4
  have hl4 : ∀ y, y ≠ nm "found" → y ≠ nm "child" → y ≠ nm "k" → y ≠ nm "nd" →
      s4.locals.lookup y = s.locals.lookup y := fun y h1 h2 h3 h4 => by
    rw [hs4, lk_set_ne _ _ (Ne.symm h1), lk_set_ne _ _ (Ne.symm h2), lk_set_ne _ _ (Ne.symm h3),
      lk_set_ne _ _ (Ne.symm h4)]
  have hT4 : s4.locals.lookup (nm "top") = some (.val (.word T)) := by
    rw [hl4 _ (by decide) (by decide) (by decide) (by decide)]; exact hT
  have hN4 : s4.locals.lookup (nm "nd") = some (.val (.word N)) := by
    rw [hs4, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
  have hk4 : s4.locals.lookup (nm "k") = some (.val (.word (rd s4.memory N))) := by
    rw [hs4, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]; rfl
  have hc4 : s4.locals.lookup (nm "child") = some (.val (.word (BitVec.ofNat 64 0))) := by
    rw [hs4, lk_set_ne _ _ (by decide), lk_set_self]
  have hf4 : s4.locals.lookup (nm "found") = some (.val (.word (BitVec.ofNat 64 0))) := by
    rw [hs4, lk_set_self]
  obtain ⟨hT0', hT1, hT2, ⟨r1, r2, -, r4, -, -⟩, -⟩ := id hch
  have hTh : heapEnd ≤ T.toNat := le_trans (heapEnd_le_sp hord) hT1
  have htr4 : TrieOK s4 Nd HP0 := htr
  have hScanH := scan_hoare hC hNS (HP0 := HP0) htr4.1 (by have := hord.2.1; omega) r1 hT4 hTh (by omega)
    hN4 hk4 hc4 hf4 r4
  have hScanCost : Inv.CostP σ guestCtx (fun t => t = s4) scanArm (17 * 2) := by
    have hBr : Inv.CostP σ guestCtx (fun t => t = s4) brArm (max (17 * ((0 + (0 + (1 + 0 + 0))) + 1) + 0) 0) := by
      unfold brArm
      refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
      refine Inv.costP_dec fun u _ ⟨hu, _⟩ v hv _ => ?_
      subst hu
      obtain ⟨a, ha', -, rfl⟩ := ev_load_one hv
      rw [ev_add2 (by rw [ev_lv]; exact hT4) (ev_cw _ 16)] at ha'; cases ha'
      have hmw : s4.memory (T + BitVec.ofNat 64 16) = .word (rd s4.memory (T + BitVec.ofNat 64 16)) :=
        Inv.mem_word s4.memory _
      refine Inv.costP_seq (R := fun _ => True)
        (Inv.CostP.pre (FillFast.scan_costP16 hS) (by
          rintro t _ rfl
          exact ⟨rd s4.memory (T + BitVec.ofNat 64 16), by rw [lk_set_self, ← hmw], r4⟩))
        (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_store _ _))
    refine (Inv.costP_ite (Inv.costP_of_cost hE) (hBr.pre fun _ _ h => h.1)).mono (by omega)
  have hScanAm : AmortHp σ guestCtx (fun t => t = s4) scanArm (17 * 2) (17 * 2) :=
    Tight2.amhp_of_cost hScanCost fun u hu hu_eq hg hN => by
      subst u
      have hsp := hScanH s4 hu rfl (by rcases hN with h | ⟨_, h⟩ <;> rw [h] <;> trivial)
      unfold hpOf; rw [ptrsOf_eq_of_glob hsp.2.1]
  have harm := fun t (h : ScanPost Nd s4 T N t) =>
    armPre_of_scan (d := d) (p := p) (s := s) (s4 := s4) rfl rfl rfl hp hord h0 hb0 hsp hS0 htr hch hT4 hN4 rfl h
  refine (Tight2.amhp_seq (B2n := max (1 + 2 + 1) 1) (B2a := max (max (1 + 2) (1 + 2 + (1 + TrieFinishFast.bRlpBeginFast))) (1 + TrieFinishFast.priceFast))
    (R := ScanPost Nd s4 T N) hScanAm (hoare_post hScanH fun _ _ _ _ h _ => h.2) ?_).mono
    (by unfold bFillBodyAmN; omega) (by unfold bFillBodyAmA; omega)
  refine Tight2.amhp_ite ?_ ?_
  · -- `pushArm`: `var cf = scratch_alloc(48); st ...; _node_rlp_begin(cf, child); top = cf`
    unfold pushArm
    refine (Tight2.amhp_decCall (Bfn := 2) (Bfa := 2) (Bkn := 1) (Bka := 1 + TrieFinishFast.bRlpBeginFast)
      scratch_alloc_amhp
      (fun t _ ⟨hsp4, _⟩ vs' hvs' _ => by
        rw [evs_cons (ev_cw _ 48) evs_nil] at hvs'; cases hvs'
        exact ⟨48, rfl, p, (harm t hsp4).1.1, (harm t hsp4).1.2.1⟩)
      ((MemSafe.allocSpec_scratch_alloc hC).and (Spec.Inv.funSpec_be _)) ?_).mono (by omega) (by omega)
    intro t _ ⟨hsp4, w, hw, hw0⟩ vs hvs cal v st ⟨hA, hbeA⟩ _
    obtain ⟨harm1, hout⟩ := harm t hsp4
    obtain ⟨hp', hord', h0', hb0', hsp', hS0', htr', hT', hN', hT8', hch'⟩ := harm1
    obtain ⟨-, -, -, -, F, C, hF, hCl, hFC⟩ := hsp4
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hF] at hx; rw [ev_cw] at hy; cases hx; cases hy
    obtain ⟨hNdC, hkC, hkN⟩ := hFC (notEqual_true hxy)
    rw [evs_cons (ev_cw _ 48) evs_nil] at hvs; cases hvs
    obtain ⟨hmA, hgA, p', hpp', hord'', hmono, hq⟩ := hA (by simp [Good]) _ p rfl hp' hord'
    obtain ⟨q, rfl, -, ⟨hl1, hl2⟩, hfree⟩ := hq _ rfl
    simp only [BitVec.toNat_ofNat] at hl2 hfree
    have hCh : C.toNat < heapEnd := by
      have := (htr.1 C hNdC).2.1; have := nsz_ge (rd s.memory C); have := hord.2.1; omega
    have hNh : N.toNat < heapEnd := by
      have := (htr.1 N r1).2.1; have := nsz_ge (rd s.memory N); have := hord.2.1; omega
    have hq48 : q.toNat + 48 ≤ p.sp := by
      by_contra hlt; exact hfree (q.toNat + 47) (by omega) (by omega) (Or.inr (Or.inr ⟨by omega, by omega⟩))
    have hS := scratchEnd_lt
    set t2 := setVarHOLFinite (nm "cf") (.val (.word q)) { st with locals := t.locals }
    have hcf2 : t2.locals.lookup (nm "cf") = some (.val (.word q)) := lk_set_self _ _ _
    have hT2 : t2.locals.lookup (nm "top") = some (.val (.word T)) := by rw [lk_set_ne _ _ (by decide)]; exact hT'
    have hC2 : t2.locals.lookup (nm "child") = some (.val (.word C)) := by rw [lk_set_ne _ _ (by decide)]; exact hCl
    have hk1A : gword st gKst = gword t gKst := gword_glob (hgA _ (by decide))
    have hk2A : gword st gKpad = gword t gKpad := gword_glob (hgA _ (by decide))
    let M3 : MemSafe.Mem := upd (upd (upd t.memory (q + BitVec.ofNat 64 0) (.word T))
      (q + BitVec.ofNat 64 8) (.word C)) (q + BitVec.ofNat 64 16) (.word (BitVec.ofNat 64 0))
    have hM3 : ∀ x : BitVec 64, M3 x ≠ t.memory x → q.toNat ≤ x.toNat ∧ x.toNat < q.toNat + 48 := by
      have hq0 : (q + BitVec.ofNat 64 0).toNat = q.toNat := toNat_add_k (by omega)
      have hq8 : (q + BitVec.ofNat 64 8).toNat = q.toNat + 8 := toNat_add_k (by omega)
      have hq16 : (q + BitVec.ofNat 64 16).toNat = q.toNat + 16 := toNat_add_k (by omega)
      intro x hx; simp only [M3, upd] at hx
      split at hx; · subst_vars; omega
      split at hx; · subst_vars; omega
      split at hx; · subst_vars; omega
      exact absurd rfl hx
    refine (Tight2.amhp_seq (B1n := 0) (B1a := 0) (B2n := 1) (B2a := 1 + TrieFinishFast.bRlpBeginFast)
      amhp_store_pure (R := fun u => u.locals = t2.locals ∧ u.globals = t2.globals ∧
        u.be = t2.be ∧ u.memory = upd t.memory (q + BitVec.ofNat 64 0) (.word T))
      (hoare_pre (hoare_post (st_stepB (V := T) hcf2 (fun u hu => by rw [ev_lv, hu]; exact hT2))
        fun _ _ _ _ h _ => h.2) fun u _ hu => by subst hu; exact ⟨rfl, rfl, rfl, hmA⟩) ?_).mono
      (by omega) (by omega)
    refine (Tight2.amhp_seq (B1n := 0) (B1a := 0) (B2n := 1) (B2a := 1 + TrieFinishFast.bRlpBeginFast)
      amhp_store_pure (R := fun u => u.locals = t2.locals ∧ u.globals = t2.globals ∧
        u.be = t2.be ∧ u.memory = upd (upd t.memory (q + BitVec.ofNat 64 0) (.word T)) (q + BitVec.ofNat 64 8) (.word C))
      (hoare_post (st_stepB (V := C) hcf2 (fun u hu => by rw [ev_lv, hu]; exact hC2))
        fun _ _ _ _ h _ => h.2) ?_).mono (by omega) (by omega)
    refine (Tight2.amhp_seq (B1n := 0) (B1a := 0) (B2n := 1) (B2a := 1 + TrieFinishFast.bRlpBeginFast)
      amhp_store_pure (R := fun u => u.locals = t2.locals ∧ u.globals = t2.globals ∧
        u.be = t2.be ∧ u.memory = M3)
      (hoare_post (st_stepB (V := BitVec.ofNat 64 0) hcf2 (fun u _ => ev_cw u 0))
        fun _ _ _ _ h _ => h.2) ?_).mono (by omega) (by omega)
    refine (Tight2.amhp_seq (R := fun _ => True)
      (Tight2.amhp_callD node_rlp_begin_amhp ?_)
      (fun _ _ _ _ _ => trivial) Tight2.amhp_assign_local).mono (by omega) (by omega)
    intro u _ ⟨hlu, hgu, _, hmu⟩ vs2 hvs2 cal2
    rw [evs_cons (by rw [ev_lv, hlu]; exact hcf2) (evs_cons (by rw [ev_lv, hlu]; exact hC2) evs_nil)] at hvs2
    cases hvs2
    have hpu : ptrsOf (callEntryStateHOLFinite u cal2) = some p' := by
      show ptrsOf u = _; rw [ptrsOf_frame hgu]; exact hpp'
    have hspE := heapEnd_le_sp hord'
    have hspE' : heapEnd ≤ p'.sp := heapEnd_le_sp hord''
    have hwu : ∀ x, u.memory x ≠ t.memory x → SafeW t Nd HP0 p.sp S0 x := fun x hx => by
      rw [hmu] at hx; obtain ⟨a1, a2⟩ := hM3 x hx
      have hp0_he : HP0 ≤ heapEnd := le_trans h0 (le_trans hord.2.1 (le_refl _))
      exact Or.inr (Or.inr (Or.inr (Or.inl ⟨by omega, by omega⟩)))
    obtain ⟨hSSu, -, -⟩ := safe_keeps htr' (le_refl _) (by have := hord'.2.1; omega) hspE (by omega) hwu
    have hk1u : gword (callEntryStateHOLFinite u cal2) gKst = gword t gKst := by
      show gword u gKst = _; rw [gword_of_eq hgu]; exact hk1A
    have hk2u : gword (callEntryStateHOLFinite u cal2) gKpad = gword t gKpad := by
      show gword u gKpad = _; rw [gword_of_eq hgu]; exact hk2A
    have htru : TrieOK (callEntryStateHOLFinite u cal2) Nd HP0 :=
      trieOK_frame (by have := hord'.2.1; omega) htr' hSSu hk1u hk2u
    have hCrk : RecKind (rd (callEntryStateHOLFinite u cal2).memory C) := by
      have hCeq : rd u.memory C = rd t.memory C := by
        have := nsz_ge (rd t.memory C)
        exact rd_eq (hSSu C hNdC C (structCell_base (by have := (htr'.1 C hNdC).2.1; have := hord'.2.1; omega)))
      have hCeq' : rd t.memory C = rd s.memory C := rd_eq (hout C hCh)
      have hC3 : (rd s.memory C).toNat ≤ 3 := (htr.1 C hNdC).2.2.1
      have hne0 : (rd s.memory C).toNat ≠ 0 := fun h => by
        have hs4m : s4.memory = s.memory := rfl
        exact hkC (BitVec.eq_of_toNat_eq (by rw [hs4m]; simpa using h))
      show RecKind (rd u.memory C); rw [hCeq, hCeq']
      unfold RecKind
      rcases (by omega : (rd s.memory C).toNat = 1 ∨ (rd s.memory C).toNat = 2 ∨ (rd s.memory C).toNat = 3) with h | h | h
      · exact Or.inl (BitVec.eq_of_toNat_eq (by simpa using h))
      · exact Or.inr (Or.inl (BitVec.eq_of_toNat_eq (by simpa using h)))
      · exact Or.inr (Or.inr (BitVec.eq_of_toNat_eq (by simpa using h)))
    exact ⟨q, C, p', rfl, hpu, hord'', le_trans (heapEnd_le_sp hord'') hl1, by omega,
      Nd, trieOK_mono (by have := hmono.1; omega) htru, hNdC, hCrk⟩
  · -- `popArm`: `_node_rlp_finish(top, nd); top = lds top`
    unfold popArm
    refine (Tight2.amhp_seq (R := fun _ => True)
      (Tight2.amhp_callD node_rlp_finish_amhp ?_)
      (fun _ _ _ _ _ => trivial) Tight2.amhp_assign_local).mono (by omega) (by omega)
    intro t _ ⟨hsp4, _⟩ vs2 hvs2 cal2
    obtain ⟨hp', hord', h0', hb0', hsp', hS0', htr', hT', hN', hT8', hch'⟩ := (harm t hsp4).1
    rw [evs_cons (ev_lw hT') (evs_cons (ev_lw hN') evs_nil)] at hvs2; cases hvs2
    obtain ⟨_, _, _, ⟨r1', r2', -, -, r5', r6'⟩, _⟩ := hch'
    rw [hT8'] at r1' r2' r5' r6'
    exact ⟨T, N, p, rfl, hp', hord',
      ⟨Nd, trieOK_mono h0' htr', r1', r2'⟩, r5',
      fun hk3 => by obtain ⟨c1, c2⟩ := r6' hk3; exact ⟨le_trans hb0' c1, c2⟩⟩

/-- `fillBody` never produces `.break`. -/
private theorem fillBody_noBrk : Copy.NoBrk (σ := σ) fillBody := by
  have hdec : ∀ {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {b : ProgHOL 64},
      Copy.NoBrk (σ := σ) b → Copy.NoBrk (σ := σ) (.dec n sh e b) := by
    intro n sh e b hb t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · exact hb _
    simp
  have hcallD : ∀ {f : MlS} {args : List (ExpHOL 64)},
      Copy.NoBrk (σ := σ) (.call (some (none, none)) f args) := by
    intro f args t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · simp
    split; · simp
    cases h : evaluateHOLFiniteState (_ : State σ) _ with
    | mk r1 _ => cases r1 with
      | none => simp
      | some rv => cases rv with
        | returned _ => dsimp only; split <;> simp
        | _ => simp
  have hcallL : ∀ {x : MlS} {f : MlS} {args : List (ExpHOL 64)},
      Copy.NoBrk (σ := σ) (.call (some (some (.local, x), none)) f args) := by
    intro x f args t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · simp
    split; · simp
    cases h : evaluateHOLFiniteState (_ : State σ) _ with
    | mk r1 _ => cases r1 with
      | none => simp
      | some rv => cases rv with
        | returned _ => dsimp only; split; · split <;> simp
                        · simp
        | _ => simp
  have hdc : ∀ {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64},
      Copy.NoBrk (σ := σ) k → Copy.NoBrk (σ := σ) (.decCall x sh f args k) := by
    intro x sh f args k hk t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · simp
    split; · simp
    cases h : evaluateHOLFiniteState (_ : State σ) _ with
    | mk r1 _ => cases r1 with
      | none => simp
      | some rv => cases rv with
        | returned _ => dsimp only; split; exact hk _; simp
        | _ => simp
  have hwh : ∀ {c : ExpHOL 64} {b : ProgHOL 64}, Copy.NoBrk (σ := σ) (.while c b) := by
    intro c b t
    have main : ∀ k (s : State σ), s.clock = k → (evaluateHOLFiniteState s (.while c b)).1 ≠ some .break := by
      intro k; induction k using Nat.strongRecOn with
      | ind k ih =>
        intro s hclk; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; swap; · simp
        split; swap; · simp
        split; · simp
        have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b
        cases hb : evaluateHOLFiniteState (decClockHOLFinite s) b with
        | mk r1 t1 =>
          rw [hb] at hle; dsimp only at hle ⊢
          cases r1 with
          | none => exact ih t1.clock (by simp [decClockHOLFinite] at hle; omega) t1 rfl
          | some rv => cases rv with
            | «continue» => exact ih t1.clock (by simp [decClockHOLFinite] at hle; omega) t1 rfl
            | «break» => simp
            | _ => simp
    exact main t.clock t rfl
  have hst : ∀ {a e : ExpHOL 64}, Copy.NoBrk (σ := σ) (.store a e) := by
    intro a e t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; swap; · simp
    split; swap; · simp
    split <;> simp
  unfold fillBody scanArm extArm brArm pushArm popArm callNeeds
  exact hdec (hdec (hdec (hdec (CopyS.noBrk_seq
    (CopyS.noBrk_ite (CopyS.noBrk_ite (CopyS.noBrk_seq hst (CopyS.noBrk_seq (CopyS.noBrk_assign _ _) hcallL)) CopyS.noBrk_skip)
      (CopyS.noBrk_ite (hdec (CopyS.noBrk_seq hwh hst)) CopyS.noBrk_skip))
    (CopyS.noBrk_ite (hdc (CopyS.noBrk_seq hst (CopyS.noBrk_seq hst (CopyS.noBrk_seq hst (CopyS.noBrk_seq hcallD (CopyS.noBrk_assign _ _))))))
      (CopyS.noBrk_seq hcallD (CopyS.noBrk_assign _ _)))))))

/-- Pure-heap amortized `_node_rlp_fill`: `~20.33M` ticks (**34 billion× drop** from `7.0 × 10^17`!). -/
theorem node_rlp_fill_amhp :
    AmortCalleeHp σ guestCtx (nm "_node_rlp_fill") FillPre bFillAmN bFillAmA := by
  have hC : guestCtx.code.lookup = guestCode := guestCtx_code
  have hNS : MemSafe.NullSafe guestCtx := MemSafe.nullSafe_guestCtx
  have hA : MemSafe.Helpers.AlignedDom guestCtx := MemSafe.Helpers.alignedDom_guestCtx
  have hT : DomTop guestCtx := domTop_guestCtx
  have hbeg : BeginSpec σ guestCtx := beginSpec hC
  have hfin : FinishSpec σ guestCtx := finishSpec hC hA hT hNS
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, rfl, -, hA'⟩ := lookupCode_one code_node_rlp_fill hl
  unfold fillMain
  refine (Tight2.amhp_decCall (Bfn := 0) (Bfa := 0)
    (Bkn := 1 + 2 + (1 + 0 + (fillM * (bFillBodyAmN + 1) + (1 + 0 + 0))))
    (Bka := max (1 + 2) (1 + 2 + max (1 + TrieFinishFast.bRlpBeginFast)
      (1 + 0 + max (fillM * (bFillBodyAmN + 1) + bFillBodyAmA) (fillM * (bFillBodyAmN + 1) + (1 + 0 + 0)))))
    scratch_mark_amhp (fun _ _ _ _ _ _ => trivial)
    ((MemSafe.markSpec'_scratch_mark hC).and (Spec.Inv.funSpec_be _)) ?_).mono
    (by unfold bFillAmN; omega) (by unfold bFillAmA bFillAmN; omega)
  intro s _ ⟨hloc, ⟨N0, hvs0, p, hp, hord, Nd, htr, hNd, hrk⟩, _⟩ vs1 hvs1 cal1 v st ⟨hM, hbeM⟩ _
  simp only [List.cons.injEq, and_true] at hvs0; subst hvs0
  have hnode : s.locals.lookup (nm "node") = some (.val (.word N0)) := by rw [hloc]; exact hA'
  rw [evs_nil] at hvs1; cases hvs1
  obtain ⟨hmM, hgM, -⟩ := hM (by simp [Good]) rfl
  set t1 := setVarHOLFinite (nm "mark") v { st with locals := s.locals }
  have hp1 : ptrsOf t1 = some p := by rw [← hp]; exact ptrsOf_frame hgM
  have hm1 : t1.memory = s.memory := hmM
  have hg1 : t1.globals = s.globals := hgM
  refine Tight2.amhp_decCall scratch_alloc_amhp
    (fun t _ ht vs' hvs' _ => by
      subst ht; rw [evs_cons (ev_cw _ 48) evs_nil] at hvs'; cases hvs'
      exact ⟨48, rfl, p, hp1, hord⟩)
    ((MemSafe.allocSpec_scratch_alloc hC).and (Spec.Inv.funSpec_be _)) ?_
  intro t _ ht vs2 hvs2 cal2 v2 st2 ⟨hA2, hbe2⟩ _
  subst ht
  rw [evs_cons (ev_cw _ 48) evs_nil] at hvs2; cases hvs2
  obtain ⟨hmA, hgA, p', hp', hord', hmono, hq⟩ := hA2 (by simp [Good]) _ p rfl hp1 hord
  obtain ⟨q, rfl, -, ⟨hl1, hl2⟩, hfree⟩ := hq _ rfl
  simp only [BitVec.toNat_ofNat] at hl2 hfree
  have hhp := hord.2.1
  have hspE := heapEnd_le_sp hord
  have hspE' := heapEnd_le_sp hord'
  have hm1' := hmono.1
  have hS := scratchEnd_lt
  have hS0 := hord.2.2.2.2.1
  have hq48 : q.toNat + 48 ≤ p.sp := by
    by_contra hlt; exact hfree (q.toNat + 47) (by omega) (by omega) (Or.inr (Or.inr ⟨by omega, by omega⟩))
  have hgk : ∀ g, g ≠ gScratch → st2.globals.lookup g = s.globals.lookup g := fun g hg => by
    rw [hgA g hg]; exact congrArg (fun G => G.lookup g) hg1
  set t2 := setVarHOLFinite (nm "fr") (.val (.word q)) { st2 with locals := t1.locals }
  have hfr : t2.locals.lookup (nm "fr") = some (.val (.word q)) := lk_set_self _ _ _
  have hnode2 : t2.locals.lookup (nm "node") = some (.val (.word N0)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnode
  have hm2 : t2.memory = s.memory := hmA.trans hm1
  have hbe2' : t2.be = s.be := hbe2.trans hbeM
  have hp2 : ptrsOf t2 = some p' := hp'
  have hb0 := hord.1
  obtain ⟨n1, n2, n3, -⟩ := htr.1 N0 hNd
  have hN0h : N0.toNat < heapEnd := by have := nsz_ge (rd s.memory N0); omega
  let M3 : MemSafe.Mem := upd (upd (upd s.memory (q + BitVec.ofNat 64 0) (.word (BitVec.ofNat 64 0)))
    (q + BitVec.ofNat 64 8) (.word N0)) (q + BitVec.ofNat 64 16) (.word (BitVec.ofNat 64 0))
  have hM3 : ∀ x : BitVec 64, M3 x ≠ s.memory x → q.toNat ≤ x.toNat ∧ x.toNat < q.toNat + 48 := by
    have hq0 : (q + BitVec.ofNat 64 0).toNat = q.toNat := toNat_add_k (by omega)
    have hq8 : (q + BitVec.ofNat 64 8).toNat = q.toNat + 8 := toNat_add_k (by omega)
    have hq16 : (q + BitVec.ofNat 64 16).toNat = q.toNat + 16 := toNat_add_k (by omega)
    intro x hx; simp only [M3, upd] at hx
    split at hx; · subst_vars; omega
    split at hx; · subst_vars; omega
    split at hx; · subst_vars; omega
    exact absurd rfl hx
  unfold fillK
  let BfnK := 1 + 0 + (fillM * (bFillBodyAmN + 1) + (1 + 0 + 0))
  let BfaK := max (1 + TrieFinishFast.bRlpBeginFast)
    (1 + 0 + max (fillM * (bFillBodyAmN + 1) + bFillBodyAmA) (fillM * (bFillBodyAmN + 1) + (1 + 0 + 0)))
  refine (Tight2.amhp_seq (B2n := BfnK) (B2a := BfaK) amhp_store_pure (R := fun u => u.locals = t2.locals ∧ u.globals = t2.globals ∧
      u.be = t2.be ∧ u.memory = upd s.memory (q + BitVec.ofNat 64 0) (.word (BitVec.ofNat 64 0)))
    (hoare_pre (hoare_post (st_stepB (V := BitVec.ofNat 64 0) hfr (fun u _ => ev_cw u 0))
      fun _ _ _ _ h _ => h.2) fun u _ hu => by subst hu; exact ⟨rfl, rfl, rfl, hm2⟩) ?_).mono
    (by simp only [BfnK, Nat.zero_add]; omega) (by simp only [BfaK, Nat.zero_add, max_self]; omega)
  refine (Tight2.amhp_seq (B2n := BfnK) (B2a := BfaK) amhp_store_pure (R := fun u => u.locals = t2.locals ∧ u.globals = t2.globals ∧
      u.be = t2.be ∧ u.memory = upd (upd s.memory (q + BitVec.ofNat 64 0) (.word (BitVec.ofNat 64 0)))
        (q + BitVec.ofNat 64 8) (.word N0))
    (hoare_post (st_stepB hfr (fun u hu => by rw [ev_lv, hu]; exact hnode2))
      fun _ _ _ _ h _ => h.2) ?_).mono (by simp only [Nat.zero_add]; omega) (by simp only [Nat.zero_add, max_self]; omega)
  refine (Tight2.amhp_seq (B2n := BfnK) (B2a := BfaK) amhp_store_pure (R := fun u => u.locals = t2.locals ∧ u.globals = t2.globals ∧
      u.be = t2.be ∧ u.memory = M3)
    (hoare_post (st_stepB (V := BitVec.ofNat 64 0) hfr (fun u _ => ev_cw u 0))
      fun _ _ _ _ h _ => h.2) ?_).mono (by simp only [Nat.zero_add]; omega) (by simp only [Nat.zero_add, max_self]; omega)
  have hBegH : Hoare σ guestCtx (fun u => u.locals = t2.locals ∧ u.globals = t2.globals ∧ u.be = t2.be ∧ u.memory = M3)
      (callD (nm "_node_rlp_begin") [lv (nm "fr"), lv (nm "node")])
      (fun r u => r = none → EntryPost Nd p.hp p.sp q u) := by
    refine hoare_callD (hbeg.and (Spec.Inv.funSpec_be _)) fun u _ ⟨hl, hg, hbe, hmu⟩ vs3 hvs3 cal3 v3 st3 ⟨hR, hbe3⟩ _ _ => ?_
    rw [evs_cons (by rw [ev_lv, hl]; exact hfr) (evs_cons (by rw [ev_lv, hl]; exact hnode2) evs_nil)] at hvs3; cases hvs3
    have hpu : ptrsOf u = some p' := by rw [ptrsOf_frame hg]; exact hp2
    have hk1u : gword u gKst = gword s gKst := by rw [gword_of_eq hg]; exact gword_glob (hgk _ (by decide))
    have hk2u : gword u gKpad = gword s gKpad := by rw [gword_of_eq hg]; exact gword_glob (hgk _ (by decide))
    have hwu : ∀ x, u.memory x ≠ s.memory x → SafeW s Nd p.hp p.sp p.sp x := fun x hx => by
      rw [hmu] at hx; obtain ⟨a1, a2⟩ := hM3 x hx; exact safe_high (Or.inr (by omega))
    obtain ⟨hSSu, -, -⟩ := safe_keeps htr (le_refl _) hhp hspE hspE hwu
    have htru : TrieOK u Nd p.hp := trieOK_frame hhp htr hSSu hk1u hk2u
    have hkN : rd u.memory N0 = rd s.memory N0 := rd_eq (by
      rw [hmu]; simp only [M3, upd]
      rw [if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega),
        if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega),
        if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega)])
    obtain ⟨⟨p'', hp'', hord'', hhp'', hsp'', hk1, hk2⟩, hfoot, hrc, hcb⟩ :=
      hR v3 rfl q N0 p' rfl hpu hord' (by omega) (by omega)
        ⟨Nd, trieOK_mono (by omega) htru, hNd, by show RecKind (rd u.memory N0); rw [hkN]; exact hrk⟩
    set w := ({ st3 with locals := u.locals } : State σ)
    have hallq : ∀ k : Nat, k < 48 → p'.sp ≤ (q + BitVec.ofNat 64 k).toNat ∧ (q + BitVec.ofNat 64 k).toNat < scratchEnd :=
      fun k hk => by rw [toNat_add_k (by omega)]; exact ⟨by omega, by omega⟩
    have hkeep : ∀ k : Nat, k < 24 → w.memory (q + BitVec.ofNat 64 k) = u.memory (q + BitVec.ofNat 64 k) := fun k hk => by
      by_contra hne
      have hq' := toNat_add_k (a := q) (k := k) (by omega)
      rcases hfoot _ hne with e | e | e | e
      · have := congrArg BitVec.toNat e; rw [hq', show q + 24 = q + BitVec.ofNat 64 24 from rfl, toNat_add_k (by omega)] at this; omega
      · have := congrArg BitVec.toNat e; rw [hq', show q + 32 = q + BitVec.ofNat 64 32 from rfl, toNat_add_k (by omega)] at this; omega
      · have := congrArg BitVec.toNat e; rw [hq', show q + 40 = q + BitVec.ofNat 64 40 from rfl, toNat_add_k (by omega)] at this; omega
      · exact e.2 (hallq k (by omega))
    have hww : ∀ x, w.memory x ≠ s.memory x → SafeW s Nd p.hp p.sp p.sp x := fun x hx => by
      by_cases h3 : w.memory x = u.memory x
      · exact hwu x (by rw [← h3]; exact hx)
      · rcases hfoot x h3 with e | e | e | e
        · subst e; refine safe_high (Or.inr ?_); rw [show q + 24 = q + BitVec.ofNat 64 24 from rfl, toNat_add_k (by omega)]; omega
        · subst e; refine safe_high (Or.inr ?_); rw [show q + 32 = q + BitVec.ofNat 64 32 from rfl, toNat_add_k (by omega)]; omega
        · subst e; refine safe_high (Or.inr ?_); rw [show q + 40 = q + BitVec.ofNat 64 40 from rfl, toNat_add_k (by omega)]; omega
        · unfold Unlive at e; simp only [not_and, not_lt] at e; refine safe_high ?_
          by_cases hx1 : x.toNat < heapBase
          · exact Or.inl hx1
          · exact Or.inr (by have := e.1 (by omega); omega)
    obtain ⟨hSSw, -, -⟩ := safe_keeps htr (le_refl _) hhp hspE hspE hww
    have hNw : rd w.memory N0 = rd s.memory N0 := by
      have := nsz_ge (rd s.memory N0); exact rd_eq (hSSw N0 hNd N0 (structCell_base (by omega)))
    have h8 : rd w.memory (q + 8) = N0 := by
      rw [show q + 8 = q + BitVec.ofNat 64 8 from rfl, rd_eq (hkeep 8 (by decide)), hmu]; simp [M3, upd, rd]
    refine ⟨p'', hp'', hord'', le_trans hm1' hhp'', hb0, by omega, hq48, hS0, ?_,
      trieOK_frame hhp htr hSSw (hk1.trans hk1u) (hk2.trans hk2u), ?_, ⟨?_, ?_, nofun, ?_, ?_, ?_⟩, ?_⟩
    · intro e; subst e; simp at hl1; have : 0 < heapEnd := by unfold heapEnd; decide
      omega
    · show u.locals.lookup _ = _; rw [hl]; exact hfr
    · rw [h8]; exact hNd
    · rw [h8, hNw]; exact hrk
    · rw [show q + 16 = q + BitVec.ofNat 64 16 from rfl, rd_eq (hkeep 16 (by decide)), hmu]; simp [M3, upd, rd]
    · rw [h8]; exact rc_of_eq rfl rfl hrc
    · rw [h8]; intro hk3; obtain ⟨p3, hp3, c1, c2⟩ := hcb hk3; rw [hp''] at hp3; cases hp3
      unfold cbCell; exact ⟨le_trans hm1' (align_ge hord'.2.2.2.2.2.1 c1), lt_of_le_of_lt (align_le _) c2⟩
    · have := hkeep 0 (by decide); simp only [BitVec.add_zero] at this; rw [rd_eq this, hmu]; simp [M3, upd, rd]
  refine Tight2.amhp_seq (R := EntryPost Nd p.hp p.sp q) (Tight2.amhp_callD node_rlp_begin_amhp ?_) hBegH ?_
  · intro u _ ⟨hl, hg, _, hmu⟩ vs3 hvs3 cal3
    rw [evs_cons (by rw [ev_lv, hl]; exact hfr) (evs_cons (by rw [ev_lv, hl]; exact hnode2) evs_nil)] at hvs3; cases hvs3
    have hpu : ptrsOf (callEntryStateHOLFinite u cal3) = some p' := by show ptrsOf u = _; rw [ptrsOf_frame hg]; exact hp2
    have hk1u : gword (callEntryStateHOLFinite u cal3) gKst = gword s gKst := by show gword u _ = _; rw [gword_of_eq hg]; exact gword_glob (hgk _ (by decide))
    have hk2u : gword (callEntryStateHOLFinite u cal3) gKpad = gword s gKpad := by show gword u _ = _; rw [gword_of_eq hg]; exact gword_glob (hgk _ (by decide))
    have hwu : ∀ x, u.memory x ≠ s.memory x → SafeW s Nd p.hp p.sp p.sp x := fun x hx => by
      rw [hmu] at hx; obtain ⟨a1, a2⟩ := hM3 x hx; exact safe_high (Or.inr (by omega))
    obtain ⟨hSSu, -, -⟩ := safe_keeps htr (le_refl _) hhp hspE hspE hwu
    have htru : TrieOK (callEntryStateHOLFinite u cal3) Nd p.hp := trieOK_frame hhp htr hSSu hk1u hk2u
    have hkN : rd u.memory N0 = rd s.memory N0 := rd_eq (by
      rw [hmu]; simp only [M3, upd]
      rw [if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega),
        if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega),
        if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega)])
    exact ⟨q, N0, p', rfl, hpu, hord', by omega, by omega, Nd, trieOK_mono (by omega) htru, hNd,
      by show RecKind (rd u.memory N0); rw [hkN]; exact hrk⟩
  refine Tight2.amhp_dec fun u _ hu v hv _ => ?_
  obtain ⟨-, -, -, -, -, -, -, -, -, -, hfru, -, -⟩ := id hu
  rw [ev_lv, hfru] at hv; cases hv
  have hLoopAm : AmortHp σ guestCtx (FInv Nd p.hp p.sp) (.while fillCond fillBody)
      (fillM * (bFillBodyAmN + 1)) (fillM * (bFillBodyAmN + 1) + bFillBodyAmA) :=
    Tight2.amhp_while_exact fMu fillM
      (fun u h => (finv_congr (s := u) (t := decClockHOLFinite u) rfl rfl rfl rfl h).1)
      (fun _ => rfl) fillBody_amhp
      (fun u hu' ⟨hI, hc⟩ ht hr => (body_step hC hNS hbeg hfin (fMu u) u hu' ⟨hI, hc, rfl⟩ ht hr).1)
      (fun u _ _ _ => noContB_sound fillBody (by decide_cbv) u)
      (fun u _ _ _ => fillBody_noBrk u)
      (fun u _ hI _ => fMu_le hI)
      (fun u _ hI hc => by
        obtain ⟨pu, hpu, hordu, -, -, -, hS0u, -, Tu, du, hTu, hchu⟩ := hI
        have hTu0 : Tu ≠ 0 := by
          obtain ⟨w, hw, hw0⟩ := hc; obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
          rw [ev_lv, hTu] at hx; rw [ev_cw] at hy; cases hx; cases hy; exact notEqual_true hxy
        cases du with
        | zero => exact absurd hchu hTu0
        | succ d' => rw [fMu_of hpu hTu hS0u hchu]; omega)
      (fun k u hu' ⟨hI, hc, hk⟩ ht hr => (body_step hC hNS hbeg hfin k u hu' ⟨hI, hc, hk⟩ ht hr).2)
  have hLoopH : Hoare σ guestCtx (FInv Nd p.hp p.sp) (.while fillCond fillBody)
      (fun r u => r = none → ∃ pu : Ptrs, ptrsOf u = some pu ∧ pu.Ordered) := by
    refine hoare_while (fun u h => (finv_congr (s := u) (t := decClockHOLFinite u) rfl rfl rfl rfl h).1)
      (fun u hu' ⟨hI, hc⟩ ht =>
        ⟨fun hr => (body_step hC hNS hbeg hfin (fMu u) u hu' ⟨hI, hc, rfl⟩ ht (Or.inl hr)).1,
         fun hr => (body_step hC hNS hbeg hfin (fMu u) u hu' ⟨hI, hc, rfl⟩ ht (Or.inr hr)).1,
         fun hr => absurd hr (fillBody_noBrk u),
         fun r hr h0 => by rw [hr] at h0; cases h0⟩)
      (fun u _ hI _ _ => by obtain ⟨pu, hpu, hordu, -⟩ := hI; exact ⟨pu, hpu, hordu⟩)
  refine Tight2.amhp_seq (R := fun u => ∃ pu : Ptrs, ptrsOf u = some pu ∧ pu.Ordered)
    (hLoopAm.pre fun t _ ht => by subst ht; exact finv_of_entry hu)
    (hoare_pre hLoopH fun t _ ht => by subst ht; exact finv_of_entry hu) ?_
  refine Tight2.amhp_seq (R := fun _ => True)
    (Tight2.amhp_callD scratch_release_amhp fun u _ ⟨pu, hpu, hordu⟩ _ _ _ => ⟨pu, hpu, hordu⟩)
    (fun _ _ _ _ _ => trivial) Tight2.amhp_return

/-! ## 5. Amortized `node_rlp`, `node_hash`, and `mpt_root` (`~20.33M` ticks!) -/

abbrev bNrAmN : Nat := 1 + (1 + bFillAmN)
abbrev bNrAmA : Nat := 1 + (1 + bFillAmA)

theorem node_rlp_amhp : AmortCalleeHp σ guestCtx (nm "node_rlp") NrPre bNrAmN bNrAmA := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen code_nr hl
  unfold nrBody bNrAmN bNrAmA
  refine Tight2.amhp_dec fun s _ ⟨hloc, ⟨nd, hvs, p, hp, hord, Nd, hT, hNd⟩, _⟩ v _ _ => ?_
  subst hvs
  have hA := (hbind 0 (by decide) (by simp)).1
  have hn : (setVarHOLFinite (nm "cached") v s).locals.lookup (nm "node") = some (.val (.word nd)) := by
    rw [lk_set_ne _ _ (by decide), hloc]; exact hA
  refine (Tight2.amhp_seq (B2n := 1 + (1 + bFillAmN)) (B2a := 1 + (1 + bFillAmA)) (R := fun u => u = setVarHOLFinite (nm "cached") v s)
    (Tight2.amhp_ite amhp_return_pure Tight2.amhp_skip)
    (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun u _ hu _ => hu.1)) ?_).mono
    (by omega) (by omega)
  have hFail : AmortCalleeHp σ guestCtx (nm "mpt_fail") (fun _ _ => True) 0 0 :=
    Tight2.amhpCallee_of_cost
      (Inv.calleeCostP_of_calleeCost (MemSafe.Wire.calleeCost_guest (f := nm "mpt_fail") (B := 0) rfl))
      (fun _ _ _ => trivial)
      (fun vs b cal rs' hl' s' hs' hloc' r' hr' _ v' hv' =>
        False.elim (funRet_mpt_fail guestCtx_code vs b cal rs' hl' s' hs' hloc' (by rw [hr', hv']; trivial) v' (by rw [hr', hv'])))
  refine (Tight2.amhp_seq (B2n := 1 + bFillAmN) (B2a := 1 + bFillAmA) (R := fun u => u = setVarHOLFinite (nm "cached") v s ∧
      ev u (.cmp .equal (ld1 "node" 0) (cw 0)) = some (.val (.word 0)))
    (Tight2.amhp_ite (Tight2.amhp_callD hFail (fun _ _ _ _ _ _ => trivial)) Tight2.amhp_skip)
    (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ h _ => ⟨h.2.1, h.2.2⟩) ?_).mono
    (by omega) (by omega)
  refine (Tight2.amhp_seq (B2n := 0) (B2a := 0) (R := fun _ => True) (Tight2.amhp_callD node_rlp_fill_amhp ?_)
    (fun _ _ _ _ _ => trivial) amhp_return_pure).mono (by omega) (by unfold bFillAmA bFillAmN; omega)
  rintro u _ ⟨rfl, hc⟩ vs' hvs' cal'
  obtain ⟨x', y', hx', hy', hxy⟩ := cmp_false hc
  have hx := ev_lds_lv hn hx'; cases hx
  have hx0 := Spec.equal_false hxy
  rw [ev_cw] at hy'; cases hy'
  rw [evs_cons (by rw [ev_lv]; exact hn) evs_nil] at hvs'; cases hvs'
  refine ⟨nd, rfl, p, hp, hord, Nd, hT, hNd, ?_⟩
  have h3 := (hT.1 nd hNd).2.2.1
  have hx0' : rd s.memory nd ≠ 0 := fun h => hx0 (by show rd s.memory (nd + BitVec.ofNat 64 0) = 0; simpa using h)
  have hne : (rd s.memory nd).toNat ≠ 0 := fun h => hx0' (BitVec.eq_of_toNat_eq (by simpa using h))
  unfold RecKind
  rcases (by omega : (rd s.memory nd).toNat = 1 ∨ (rd s.memory nd).toNat = 2 ∨ (rd s.memory nd).toNat = 3) with h | h | h
  · exact Or.inl (BitVec.eq_of_toNat_eq (by change (rd s.memory nd).toNat = 1; exact h))
  · exact Or.inr (Or.inl (BitVec.eq_of_toNat_eq (by change (rd s.memory nd).toNat = 2; exact h)))
  · exact Or.inr (Or.inr (BitVec.eq_of_toNat_eq (by change (rd s.memory nd).toNat = 3; exact h)))

/-- `_node_rlp_fill` keeps `ptrsOf` ordered on return. -/
private theorem funSpec_fill_ord :
    FunSpec σ guestCtx (nm "_node_rlp_fill") (fun vs s r t => ∀ v, r = .returned v →
      FillPre vs s → ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered) := by
  have hC : guestCtx.code.lookup = guestCode := guestCtx_code
  have hNS : MemSafe.NullSafe guestCtx := MemSafe.nullSafe_guestCtx
  have hA : MemSafe.Helpers.AlignedDom guestCtx := MemSafe.Helpers.alignedDom_guestCtx
  have hT : DomTop guestCtx := domTop_guestCtx
  have hbeg : BeginSpec σ guestCtx := beginSpec hC
  have hfin : FinishSpec σ guestCtx := finishSpec hC hA hT hNS
  intro vs body callee rs hl s0 hs hloc r hr v hv ⟨N0, hvs0, p, hp, hord, Nd, htr, hNd, hrk⟩
  rw [hC] at hl
  obtain ⟨rfl, -, A, rfl, -, hA'⟩ := lookupCode_one code_node_rlp_fill hl
  simp only [List.cons.injEq, and_true] at hvs0; subst hvs0
  let Q : Option (PanSemResultExact 64) → State σ → Prop := fun ro t => ∀ v', ro = some (.returned v') →
    ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered
  have hQ : ∀ ro (t : State σ) L, Q ro t → Q ro { t with locals := L } := fun _ _ _ h => h
  have hH : Hoare σ guestCtx (fun t => t = s0) fillMain Q := by
    unfold fillMain
    refine hoare_decCallL ((MemSafe.markSpec'_scratch_mark hC).and (Spec.Inv.funSpec_be _)) hQ ?_
    intro s _ hs_eq vs1 hvs1 cal1 v1 st1 ⟨hM, hbeM⟩ _ _
    subst s
    have hnode : s0.locals.lookup (nm "node") = some (.val (.word N0)) := by rw [hloc]; exact hA'
    rw [evs_nil] at hvs1; cases hvs1
    obtain ⟨hmM, hgM, hretM⟩ := hM (by simp [Good]) rfl
    have hspW : ∃ wSp : BitVec 64, gword s0 gScratch = some wSp ∧ wSp.toNat = p.sp := by
      unfold ptrsOf at hp
      cases hh0 : gword s0 gHeap <;> cases hf0 : gword s0 gFrame <;> cases hs0' : gword s0 gScratch <;>
        simp [hh0, hf0, hs0'] at hp
      rcases hp with rfl; exact ⟨_, rfl, rfl⟩
    obtain ⟨wSp, hwSp, hwSp_eq⟩ := hspW
    have hv1_eq : v1 = .val (.word wSp) := MemSafe.mark_val_word (hretM v1 rfl) hwSp
    subst hv1_eq
    set t1 := setVarHOLFinite (nm "mark") (.val (.word wSp)) { st1 with locals := s0.locals }
    have hp1 : ptrsOf t1 = some p := by rw [← hp]; exact ptrsOf_frame hgM
    have hm1 : t1.memory = s0.memory := hmM
    have hg1 : t1.globals = s0.globals := hgM
    refine hoare_decCallL ((MemSafe.allocSpec_scratch_alloc hC).and (Spec.Inv.funSpec_be _)) hQ ?_
    intro t _ ht vs2 hvs2 cal2 v2 st2 ⟨hA2, hbe2⟩ _ _
    subst ht
    rw [evs_cons (ev_cw _ 48) evs_nil] at hvs2; cases hvs2
    obtain ⟨hmA, hgA, p', hp', hord', hmono, hq⟩ := hA2 (by simp [Good]) _ p rfl hp1 hord
    obtain ⟨q, rfl, -, ⟨hl1, hl2⟩, hfree⟩ := hq _ rfl
    simp only [BitVec.toNat_ofNat] at hl2 hfree
    have hhp := hord.2.1; have hspE := heapEnd_le_sp hord; have hspE' := heapEnd_le_sp hord'
    have hm1' := hmono.1; have hS := scratchEnd_lt; have hS0 := hord.2.2.2.2.1
    have hq48 : q.toNat + 48 ≤ p.sp := by
      by_contra hlt; exact hfree (q.toNat + 47) (by omega) (by omega) (Or.inr (Or.inr ⟨by omega, by omega⟩))
    have hgk : ∀ g, g ≠ gScratch → st2.globals.lookup g = s0.globals.lookup g := fun g hg => by
      rw [hgA g hg]; exact congrArg (fun G => G.lookup g) hg1
    set t2 := setVarHOLFinite (nm "fr") (.val (.word q)) { st2 with locals := t1.locals }
    have hfr : t2.locals.lookup (nm "fr") = some (.val (.word q)) := lk_set_self _ _ _
    have hnode2 : t2.locals.lookup (nm "node") = some (.val (.word N0)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnode
    have hm2 : t2.memory = s0.memory := hmA.trans hm1
    have hp2 : ptrsOf t2 = some p' := hp'
    have hb0 := hord.1
    obtain ⟨n1, n2, n3, -⟩ := htr.1 N0 hNd
    have hN0h : N0.toNat < heapEnd := by have := nsz_ge (rd s0.memory N0); omega
    let M3 : MemSafe.Mem := upd (upd (upd s0.memory (q + BitVec.ofNat 64 0) (.word (BitVec.ofNat 64 0)))
      (q + BitVec.ofNat 64 8) (.word N0)) (q + BitVec.ofNat 64 16) (.word (BitVec.ofNat 64 0))
    have hM3 : ∀ x : BitVec 64, M3 x ≠ s0.memory x → q.toNat ≤ x.toNat ∧ x.toNat < q.toNat + 48 := by
      have hq0 : (q + BitVec.ofNat 64 0).toNat = q.toNat := toNat_add_k (by omega)
      have hq8 : (q + BitVec.ofNat 64 8).toNat = q.toNat + 8 := toNat_add_k (by omega)
      have hq16 : (q + BitVec.ofNat 64 16).toNat = q.toNat + 16 := toNat_add_k (by omega)
      intro x hx; simp only [M3, upd] at hx
      split at hx; · subst_vars; omega
      split at hx; · subst_vars; omega
      split at hx; · subst_vars; omega
      exact absurd rfl hx
    unfold fillK
    refine hoare_seq (R := fun ro u => ro = none ∧ u.locals = t2.locals ∧ u.globals = t2.globals ∧
        u.be = t2.be ∧ u.memory = upd s0.memory (q + BitVec.ofNat 64 0) (.word (BitVec.ofNat 64 0)))
      (hoare_pre (st_stepB (V := BitVec.ofNat 64 0) hfr (fun u _ => ev_cw u 0))
        fun u _ hu => by subst hu; exact ⟨rfl, rfl, rfl, hm2⟩)
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    refine hoare_seq (R := fun ro u => ro = none ∧ u.locals = t2.locals ∧ u.globals = t2.globals ∧
        u.be = t2.be ∧ u.memory = upd (upd s0.memory (q + BitVec.ofNat 64 0) (.word (BitVec.ofNat 64 0)))
          (q + BitVec.ofNat 64 8) (.word N0))
      (hoare_pre (st_stepB hfr (fun u hu => by rw [ev_lv, hu]; exact hnode2)) fun _ _ h => h.2)
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    refine hoare_seq (R := fun ro u => ro = none ∧ u.locals = t2.locals ∧ u.globals = t2.globals ∧
        u.be = t2.be ∧ u.memory = M3)
      (hoare_pre (st_stepB (V := BitVec.ofNat 64 0) hfr (fun u _ => ev_cw u 0)) fun _ _ h => h.2)
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    refine hoare_seq (R := fun ro u => ro = none ∧ u.locals = t2.locals ∧ EntryPost Nd p.hp p.sp q u) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_callD (hbeg.and (Spec.Inv.funSpec_be _)) fun u _ ⟨_, hl, hg, hbe, hmu⟩ vs3 hvs3 cal3 v3 st3 ⟨hR, _⟩ _ => ?_
      rw [evs_cons (by rw [ev_lv, hl]; exact hfr) (evs_cons (by rw [ev_lv, hl]; exact hnode2) evs_nil)] at hvs3; cases hvs3
      have hpu : ptrsOf u = some p' := by rw [ptrsOf_frame hg]; exact hp2
      have hk1u : gword u gKst = gword s0 gKst := by rw [gword_of_eq hg]; exact gword_glob (hgk _ (by decide))
      have hk2u : gword u gKpad = gword s0 gKpad := by rw [gword_of_eq hg]; exact gword_glob (hgk _ (by decide))
      have hwu : ∀ x, u.memory x ≠ s0.memory x → SafeW s0 Nd p.hp p.sp p.sp x := fun x hx => by
        rw [hmu] at hx; obtain ⟨a1, a2⟩ := hM3 x hx; exact safe_high (Or.inr (by omega))
      obtain ⟨hSSu, -, -⟩ := safe_keeps htr (le_refl _) hhp hspE hspE hwu
      have htru : TrieOK u Nd p.hp := trieOK_frame hhp htr hSSu hk1u hk2u
      have hkN : rd u.memory N0 = rd s0.memory N0 := rd_eq (by
        rw [hmu]; simp only [M3, upd]
        rw [if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega),
          if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega),
          if_neg (by rintro rfl; rw [toNat_add_k (by omega)] at hN0h; omega)])
      obtain ⟨⟨p'', hp'', hord'', hhp'', hsp'', hk1, hk2⟩, hfoot, hrc, hcb⟩ :=
        hR v3 rfl q N0 p' rfl hpu hord' (by omega) (by omega)
          ⟨Nd, trieOK_mono (by omega) htru, hNd, by show RecKind (rd u.memory N0); rw [hkN]; exact hrk⟩
      set w := ({ st3 with locals := u.locals } : State σ)
      have hallq : ∀ k : Nat, k < 48 → p'.sp ≤ (q + BitVec.ofNat 64 k).toNat ∧ (q + BitVec.ofNat 64 k).toNat < scratchEnd :=
        fun k hk => by rw [toNat_add_k (by omega)]; exact ⟨by omega, by omega⟩
      have hkeep : ∀ k : Nat, k < 24 → w.memory (q + BitVec.ofNat 64 k) = u.memory (q + BitVec.ofNat 64 k) := fun k hk => by
        by_contra hne
        have hq' := toNat_add_k (a := q) (k := k) (by omega)
        rcases hfoot _ hne with e | e | e | e
        · have := congrArg BitVec.toNat e; rw [hq', show q + 24 = q + BitVec.ofNat 64 24 from rfl, toNat_add_k (by omega)] at this; omega
        · have := congrArg BitVec.toNat e; rw [hq', show q + 32 = q + BitVec.ofNat 64 32 from rfl, toNat_add_k (by omega)] at this; omega
        · have := congrArg BitVec.toNat e; rw [hq', show q + 40 = q + BitVec.ofNat 64 40 from rfl, toNat_add_k (by omega)] at this; omega
        · exact e.2 (hallq k (by omega))
      have hww : ∀ x, w.memory x ≠ s0.memory x → SafeW s0 Nd p.hp p.sp p.sp x := fun x hx => by
        by_cases h3 : w.memory x = u.memory x
        · exact hwu x (by rw [← h3]; exact hx)
        · rcases hfoot x h3 with e | e | e | e
          · subst e; refine safe_high (Or.inr ?_); rw [show q + 24 = q + BitVec.ofNat 64 24 from rfl, toNat_add_k (by omega)]; omega
          · subst e; refine safe_high (Or.inr ?_); rw [show q + 32 = q + BitVec.ofNat 64 32 from rfl, toNat_add_k (by omega)]; omega
          · subst e; refine safe_high (Or.inr ?_); rw [show q + 40 = q + BitVec.ofNat 64 40 from rfl, toNat_add_k (by omega)]; omega
          · unfold Unlive at e; simp only [not_and, not_lt] at e; refine safe_high ?_
            by_cases hx1 : x.toNat < heapBase
            · exact Or.inl hx1
            · exact Or.inr (by have := e.1 (by omega); omega)
      obtain ⟨hSSw, -, -⟩ := safe_keeps htr (le_refl _) hhp hspE hspE hww
      have hNw : rd w.memory N0 = rd s0.memory N0 := by
        have := nsz_ge (rd s0.memory N0); exact rd_eq (hSSw N0 hNd N0 (structCell_base (by omega)))
      have h8 : rd w.memory (q + 8) = N0 := by
        rw [show q + 8 = q + BitVec.ofNat 64 8 from rfl, rd_eq (hkeep 8 (by decide)), hmu]; simp [M3, upd, rd]
      exact ⟨rfl, hl, p'', hp'', hord'', le_trans hm1' hhp'', hb0, by omega, hq48, hS0,
        fun e => by subst e; simp at hl1; have h0e : 0 < heapEnd := by unfold heapEnd; decide
                    omega,
        trieOK_frame hhp htr hSSw (hk1.trans hk1u) (hk2.trans hk2u), by show u.locals.lookup _ = _; rw [hl]; exact hfr,
        ⟨by rw [h8]; exact hNd, by rw [h8, hNw]; exact hrk, nofun,
          by rw [show q + 16 = q + BitVec.ofNat 64 16 from rfl, rd_eq (hkeep 16 (by decide)), hmu]; simp [M3, upd, rd],
          by rw [h8]; exact rc_of_eq rfl rfl hrc,
          by rw [h8]; intro hk3; obtain ⟨p3, hp3, c1, c2⟩ := hcb hk3; rw [hp''] at hp3; cases hp3
             unfold cbCell; exact ⟨le_trans hm1' (align_ge hord'.2.2.2.2.2.1 c1), lt_of_le_of_lt (align_le _) c2⟩⟩,
        by have := hkeep 0 (by decide); simp only [BitVec.add_zero] at this; rw [rd_eq this, hmu]; simp [M3, upd, rd]⟩
    refine hoare_decL hQ fun u _ ⟨_, hlu, hu⟩ vtop hvtop _ => ?_
    obtain ⟨-, -, -, -, -, -, -, -, -, -, hfru, -, -⟩ := id hu
    rw [ev_lv, hfru] at hvtop; cases hvtop
    have hNoRet : ∀ (p : ProgHOL 64) (t : State σ), (∀ q, p = q → True) → True := fun _ _ _ => trivial
    have hFillNoRet : ∀ (w : State σ) (v : ValueHOL 64), (evaluateHOLFiniteState w fillBody).1 ≠ some (.returned v) := by
      have hseqN : ∀ {a b : ProgHOL 64}, (∀ (t : State σ) v, (evaluateHOLFiniteState t a).1 ≠ some (.returned v)) →
          (∀ (t : State σ) v, (evaluateHOLFiniteState t b).1 ≠ some (.returned v)) →
          ∀ (t : State σ) v, (evaluateHOLFiniteState t (.seq a b)).1 ≠ some (.returned v) := by
        intro a b ha hb t v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        cases h1 : evaluateHOLFiniteState t a with
        | mk r1 t1 => cases r1 with | none => exact hb t1 v | some r => intro he; exact ha t v (by rw [h1]; exact he)
      have hiteN : ∀ {c : ExpHOL 64} {a b : ProgHOL 64},
          (∀ (t : State σ) v, (evaluateHOLFiniteState t a).1 ≠ some (.returned v)) →
          (∀ (t : State σ) v, (evaluateHOLFiniteState t b).1 ≠ some (.returned v)) →
          ∀ (t : State σ) v, (evaluateHOLFiniteState t (.ite c a b)).1 ≠ some (.returned v) := by
        intro c a b ha hb t v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · split; exact hb t v; exact ha t v
        · simp
      have hdecN : ∀ {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64},
          (∀ (t : State σ) v, (evaluateHOLFiniteState t k).1 ≠ some (.returned v)) →
          ∀ (t : State σ) v, (evaluateHOLFiniteState t (.dec x sh e k)).1 ≠ some (.returned v) := by
        intro x sh e k hk t v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · simp
        · split; · exact hk _ v
          · simp
      have hdcN : ∀ {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64},
          (∀ (t : State σ) v, (evaluateHOLFiniteState t k).1 ≠ some (.returned v)) →
          ∀ (t : State σ) v, (evaluateHOLFiniteState t (.decCall x sh f args k)).1 ≠ some (.returned v) := by
        intro x sh f args k hk t v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · simp
        · split; · simp
          · split; · simp
            · cases h : evaluateHOLFiniteState (_ : State σ) _ with
              | mk r1 _ => cases r1 with
                | none => simp
                | some rv => cases rv with
                  | returned _ => dsimp only; split; exact hk _ v; simp
                  | _ => simp
      have hcallN : ∀ {dst : Option (VarKind × MlS)} {f : MlS} {args : List (ExpHOL 64)} (t : State σ) (v : ValueHOL 64),
          (evaluateHOLFiniteState t (.call (some (dst, none)) f args)).1 ≠ some (.returned v) := by
        intro dst f args t v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · simp
        · split; · simp
          · split; · simp
            · cases h : evaluateHOLFiniteState (_ : State σ) _ with
              | mk r1 _ => cases r1 with
                | none => simp
                | some rv => cases rv with
                  | returned _ =>
                    dsimp only
                    cases dst with
                    | none => split <;> simp
                    | some kv => dsimp only; split <;> (try split) <;> simp
                  | _ => simp
      have hcallDN : ∀ {f : MlS} {args : List (ExpHOL 64)} (t : State σ) (v : ValueHOL 64),
          (evaluateHOLFiniteState t (callD f args)).1 ≠ some (.returned v) :=
        fun t v => hcallN (dst := none) t v
      have hstN : ∀ {a e : ExpHOL 64} (t : State σ) (v : ValueHOL 64), (evaluateHOLFiniteState t (.store a e)).1 ≠ some (.returned v) := by
        intro a e t v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; swap; · simp
        split; swap; · simp
        split <;> simp
      have hasN : ∀ {k} {x : MlS} {e : ExpHOL 64} (t : State σ) (v : ValueHOL 64), (evaluateHOLFiniteState t (.assign k x e)).1 ≠ some (.returned v) := by
        intro k x e t v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · simp
        split <;> simp
      have hskN : ∀ (t : State σ) (v : ValueHOL 64), (evaluateHOLFiniteState t .skip).1 ≠ some (.returned v) := by simp
      have hwhN : ∀ {c : ExpHOL 64} {b : ProgHOL 64}, (∀ (t : State σ) v, (evaluateHOLFiniteState t b).1 ≠ some (.returned v)) →
          ∀ (t : State σ) v, (evaluateHOLFiniteState t (.while c b)).1 ≠ some (.returned v) := by
        intro c b hb t
        induction hclk : t.clock using Nat.strong_induction_on generalizing t with
        | _ n ih =>
          intro v; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
          split; swap; · simp
          split; swap; · simp
          split; · simp
          rename_i hne _
          cases h1 : evaluateHOLFiniteState (decClockHOLFinite t) b with
          | mk r1 t1 =>
            have hlt : t1.clock < n := by
              have hc := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) b; rw [h1] at hc; simp [decClockHOLFinite] at hc; omega
            cases r1 with
            | none => exact ih t1.clock hlt t1 rfl v
            | some rv => cases rv with
              | «continue» => exact ih t1.clock hlt t1 rfl v
              | «break» => simp
              | returned v0 => exact absurd (by rw [h1]) (hb (decClockHOLFinite t) v0)
              | _ => simp
      unfold fillBody scanArm brArm pushArm popArm
      refine hdecN (hdecN (hdecN (hdecN (hseqN (hiteN ?_ (hiteN (hdecN (hseqN (hwhN ?_) hstN)) hskN))
        (hiteN (hdcN (hseqN hstN (hseqN hstN (hseqN hstN (hseqN hcallDN hasN))))) (hseqN hcallDN hasN))))))
      · unfold extArm callNeeds; exact hiteN (hseqN hstN (hseqN hasN hcallN)) hskN
      · unfold scanBody callNeeds; exact hseqN hasN (hseqN hasN hcallN)
    have hMarkKeep : Keeps σ (nm "mark") (.while fillCond fillBody) :=
      keepsB_sound (σ := σ) (nm "mark") (.while fillCond fillBody) (by decide)
    have hMarkU : (setVarHOLFinite (nm "top") (.val (.word q)) u).locals.lookup (nm "mark") = some (.val (.word wSp)) := by
      rw [lk_set_ne _ _ (by decide), hlu]
      show t2.locals.lookup (nm "mark") = _
      rw [lk_set_ne _ _ (by decide)]
      exact lk_set_self _ _ _
    refine Spec.hoare_seq (R := fun ro t => ro = none ∧
        (∃ pu : Ptrs, ptrsOf t = some pu ∧ pu.Ordered ∧ pu.sp ≤ p.sp) ∧
        t.locals.lookup (nm "mark") = some (.val (.word wSp)))
      (fun w hw hw_eq ht => by
        subst hw_eq
        have hW := hoare_while (I := FInv Nd p.hp p.sp)
          (Q := fun ro t => ro = none ∧ ∃ pu : Ptrs, ptrsOf t = some pu ∧ pu.Ordered ∧ pu.sp ≤ p.sp)
          (fun w h => (finv_congr (s := w) (t := decClockHOLFinite w) rfl rfl rfl rfl h).1)
          (fun w hw' ⟨hI, hc⟩ ht =>
            ⟨fun hr => (body_step hC hNS hbeg hfin (fMu w) w hw' ⟨hI, hc, rfl⟩ ht (Or.inl hr)).1,
             fun hr => (body_step hC hNS hbeg hfin (fMu w) w hw' ⟨hI, hc, rfl⟩ ht (Or.inr hr)).1,
             fun hr => absurd hr (fillBody_noBrk w),
             fun v' hv' => absurd hv' (hFillNoRet w v')⟩)
          (fun w _ hI _ => by obtain ⟨pu, hpu, hordu, -, -, hspu, -⟩ := hI; exact ⟨rfl, pu, hpu, hordu, hspu⟩)
          (setVarHOLFinite (nm "top") (.val (.word q)) u) hw (finv_of_entry hu) ht
        refine ⟨hW.1, hW.2, ?_⟩
        rw [hMarkKeep _ (Or.inl hW.1)]; exact hMarkU)
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    refine hoare_seq (R := fun ro t => ro = none ∧ ∃ p3 : Ptrs, ptrsOf t = some p3 ∧ p3.Ordered)
      (hoare_callD (MemSafe.releaseSpec_scratch_release hC) fun w _ ⟨_, ⟨pu, hpu, hordu, hspu⟩, hmk⟩ vs3 hvs3 cal3 v3 st3 hRel _ => by
        rw [evs_cons (by rw [ev_lv]; exact hmk) evs_nil] at hvs3; cases hvs3
        obtain ⟨-, hgs3, hgo3⟩ := hRel (by simp [Good]) wSp rfl
        have hhp3 : gword st3 gHeap = gword w gHeap := by
          unfold gword; rw [hgo3 gHeap (by decide)]; rfl
        have hfp3 : gword st3 gFrame = gword w gFrame := by
          unfold gword; rw [hgo3 gFrame (by decide)]; rfl
        have hsp3 : gword st3 gScratch = some wSp := by unfold gword; rw [hgs3]
        have hpt3 : ptrsOf st3 = some { pu with sp := p.sp } := by
          unfold ptrsOf at hpu ⊢
          rw [hhp3, hfp3, hsp3]
          cases h1 : gword w gHeap <;> cases h2 : gword w gFrame <;> cases h3 : gword w gScratch <;>
            simp [h1, h2, h3] at hpu ⊢
          rcases hpu with rfl; exact ⟨rfl, rfl, hwSp_eq⟩
        refine ⟨rfl, { pu with sp := p.sp }, hpt3, ?_⟩
        obtain ⟨o1, o2, o3, o4, o5, o6, o7, o8⟩ := hordu
        obtain ⟨-, -, -, -, p5, -, -, p8⟩ := hord
        exact ⟨o1, o2, o3, le_trans o4 hspu, p5, o6, o7, p8⟩)
      (fun _ _ _ hr' _ h => absurd h.1 hr')
      (hoare_return fun w _ ⟨_, p3, hp3, ho3⟩ _ _ _ _ => ⟨p3, hp3, ho3⟩)
  have := hH s0 hs rfl (by rw [hr, hv]; trivial)
  rw [hr] at this
  exact this v (by rw [hv])

/-- `node_rlp` keeps `ptrsOf` ordered. -/
private theorem funSpec_node_rlp_ord :
    FunSpec σ guestCtx (nm "node_rlp") (fun vs s r t => ∀ v, r = .returned v →
      NrPre vs s → ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered) := by
  have hC : guestCtx.code.lookup = guestCode := guestCtx_code
  intro vs body callee rs hl s0 hs hloc r hr v hv ⟨nd, hvs, p, hp, hord, Nd, hTr, hNd⟩
  rw [hC] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen code_nr hl
  subst hvs
  have hA0 := (hbind 0 (by decide) (by simp)).1
  let Q : Option (PanSemResultExact 64) → State σ → Prop := fun ro t => ∀ v', ro = some (.returned v') →
    ∃ p' : Ptrs, ptrsOf t = some p' ∧ p'.Ordered
  have hH : Hoare σ guestCtx (fun t => t = s0) nrBody Q := by
    unfold nrBody
    refine hoare_decL (fun _ _ _ h => h) fun s1 _ hs1 v1 _ _ => ?_
    rcases hs1 with rfl
    have hn : (setVarHOLFinite (nm "cached") v1 s1).locals.lookup (nm "node") = some (.val (.word nd)) := by
      rw [lk_set_ne _ _ (by decide), hloc]; exact hA0
    refine Spec.hoare_seq (R := fun r' u => (r' = none ∧ u = setVarHOLFinite (nm "cached") v1 s1) ∨ (r' ≠ none ∧ Q r' u))
      (hoare_ite (hoare_return fun u _ hu _ _ => Or.inr ⟨by simp, fun _ _ => ⟨p, by rw [hu.1]; exact hp, hord⟩⟩)
        (hoare_skip fun u _ hu => Or.inl ⟨rfl, hu.1⟩))
      (fun r' u _ hr' _ h => h.elim (fun h0 => absurd h0.1 hr') (fun h1 => h1.2)) ?_
    refine Spec.hoare_seq (R := fun r' u => r' = none ∧ u = setVarHOLFinite (nm "cached") v1 s1 ∧
        ev u (.cmp .equal (ld1 "node" 0) (cw 0)) = some (.val (.word 0)))
      (hoare_pre (hoare_post (hoare_guard (funRet_mpt_fail hC)) fun _ _ _ _ h => ⟨h.1, h.2.1, h.2.2⟩)
        fun u _ h => h.elim (fun h0 => h0.2) (fun h1 => absurd rfl h1.1))
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    refine Spec.hoare_seq (R := fun r' u => r' = none ∧ ∃ p' : Ptrs, ptrsOf u = some p' ∧ p'.Ordered)
      (hoare_callD funSpec_fill_ord fun u _ ⟨_, hu, hc⟩ vs' hvs' cal' v' st' hR _ => ?_)
      (fun _ _ _ hr' _ h => absurd h.1 hr')
      (hoare_return fun u _ ⟨_, p', hp', ho'⟩ _ _ _ _ => ⟨p', hp', ho'⟩)
    subst hu
    obtain ⟨x', y', hx', hy', hxy⟩ := cmp_false hc
    have hx := ev_lds_lv hn hx'; cases hx
    have hx0 := Spec.equal_false hxy
    rw [ev_cw] at hy'; cases hy'
    rw [evs_cons (by rw [ev_lv]; exact hn) evs_nil] at hvs'; cases hvs'
    have h3 := (hTr.1 nd hNd).2.2.1
    have hx0' : rd s1.memory nd ≠ 0 := fun h => hx0 (by show rd s1.memory (nd + BitVec.ofNat 64 0) = 0; simpa using h)
    have hne : (rd s1.memory nd).toNat ≠ 0 := fun h => hx0' (BitVec.eq_of_toNat_eq (by simpa using h))
    have hrk : RecKind (rd s1.memory nd) := by
      unfold RecKind
      rcases (by omega : (rd s1.memory nd).toNat = 1 ∨ (rd s1.memory nd).toNat = 2 ∨ (rd s1.memory nd).toNat = 3) with h | h | h
      · exact Or.inl (BitVec.eq_of_toNat_eq (by change (rd s1.memory nd).toNat = 1; exact h))
      · exact Or.inr (Or.inl (BitVec.eq_of_toNat_eq (by change (rd s1.memory nd).toNat = 2; exact h)))
      · exact Or.inr (Or.inr (BitVec.eq_of_toNat_eq (by change (rd s1.memory nd).toNat = 3; exact h)))
    exact ⟨rfl, hR v' rfl ⟨nd, rfl, p, hp, hord, Nd, hTr, hNd, hrk⟩⟩
  have := hH s0 hs rfl (by rw [hr, hv]; trivial)
  rw [hr] at this
  exact this v (by rw [hv])

abbrev bNhAmN : Nat := 1 + bNrAmN
abbrev bNhAmA : Nat := max (1 + bNrAmA) (1 + bNrAmN + (1 + 2 + (1 + Tight.KeccakFast.bKeccakFast)))

private theorem keccak256_hp_pres :
    FunSpec σ guestCtx (nm "keccak256") (fun _ s r st =>
      ∀ v, r = .returned v → st.globals = s.globals) := by
  have hMz : FunSpec σ guestCtx (nm "memzero") (fun _ s r st =>
      ∀ v, r = .returned v → st.globals = s.globals) := by
    intro vs body callee rs hl s0 hs0 _ r hr v hv
    subst hv; rw [guestCtx_code] at hl
    obtain ⟨rfl, -⟩ := lookupCode_two MemSafe.Helpers.code_memzero (by decide) hl
    exact MemSafe.AllocImpl.hfm_ext (funext fun g => Spec.gw_preserved (S := []) (g := g) (fun _ h => by simp at h) _ s0 (by rfl) rfl)
  have hMc : FunSpec σ guestCtx (nm "memcpy") (fun _ s r st =>
      ∀ v, r = .returned v → st.globals = s.globals) := by
    intro vs body callee rs hl s0 hs0 _ r hr v hv
    subst hv; rw [guestCtx_code] at hl
    obtain ⟨rfl, -⟩ := lookupCode_three MemSafe.Helpers.code_memcpy (by decide) (by decide) (by decide) hl
    exact MemSafe.AllocImpl.hfm_ext (funext fun g => Spec.gw_preserved (S := []) (g := g) (fun _ h => by simp at h) _ s0 (by rfl) rfl)
  have hAb : FunSpec σ guestCtx (nm "keccak_absorb_block") (fun _ s r st =>
      ∀ v, r = .returned v → st.globals = s.globals) :=
    FunSpec.mono (Spec.Mpt.Leaves.foot_keccak_absorb_block guestCtx_code) fun _ _ _ _ hR v hv => by
      subst hv; exact (hR (by simp [Good]) trivial).1
  intro vs body callee rs hl s0 hs0 _ r hr v hv
  subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen Spec.Mpt.Leaves.code_keccak256 hl
  let P (t : State σ) := t.globals = s0.globals
  let Q (ro : Option (PanSemResultExact 64)) (t : State σ) := ro = none ∧ P t
  have hCall : ∀ {f : MlS} {args : List (ExpHOL 64)},
      FunSpec σ guestCtx f (fun _ s r st => ∀ v, r = .returned v → st.globals = s.globals) →
      Hoare σ guestCtx P (callD f args) Q := by
    intro f args hf
    refine hoare_callD hf fun t _ ht _ _ _ v' st hR _ => ⟨rfl, (hR v' rfl).trans ht⟩
  have hSt : ∀ {a e : ExpHOL 64}, Hoare σ guestCtx P (.store a e) Q :=
    fun {_ _} => hoare_store fun _ _ ht _ _ _ _ _ _ => ⟨rfl, ht⟩
  have hStB : ∀ {a e : ExpHOL 64}, Hoare σ guestCtx P (.storeByte a e) Q :=
    fun {_ _} => Inv.hoare_storeByte fun _ _ ht _ _ _ _ _ _ => ⟨rfl, ht⟩
  have hSeqQ : ∀ {a b : ProgHOL 64} {R2 : Option (PanSemResultExact 64) → State σ → Prop},
      Hoare σ guestCtx P a Q → Hoare σ guestCtx P b R2 → Hoare σ guestCtx P (.seq a b) R2 :=
    fun ha hb => Spec.hoare_seq ha (fun _ _ _ hr' _ h => absurd h.1 hr') (hoare_pre hb fun _ _ h => h.2)
  have hOut : Hoare σ guestCtx P Spec.Mpt.Leaves.kOutIte Q := by
    unfold Spec.Mpt.Leaves.kOutIte
    exact hoare_ite
      (hoare_pre (hSeqQ hSt (hSeqQ hSt (hSeqQ hSt hSt))) fun _ _ h => h.1)
      (hoare_pre (hCall hMc) fun _ _ h => h.1)
  have hTail : Hoare σ guestCtx P Spec.Mpt.Leaves.kTail (fun _ t => P t) := by
    unfold Spec.Mpt.Leaves.kTail
    exact hSeqQ (hCall hMz)
      (hSeqQ (hCall hMc)
        (hSeqQ hStB (hSeqQ hStB (hSeqQ (hCall hAb) (hSeqQ hOut (hoare_return fun _ _ ht _ _ => ht))))))
  have hLoop : Hoare σ guestCtx P (.while Spec.Mpt.Leaves.kCond Spec.Mpt.Leaves.kLoopBody) Q := by
    refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h⟩)
    have hb : Hoare σ guestCtx P Spec.Mpt.Leaves.kLoopBody Q := by
      unfold Spec.Mpt.Leaves.kLoopBody
      exact hSeqQ (hCall hAb) (hoare_assign fun _ _ ht _ _ _ => ⟨rfl, ht⟩)
    exact hoare_pre (hoare_post hb fun r t _ _ (h : Q r t) => by
      refine ⟨fun _ => h.2, fun _ => h.2, ?_, ?_⟩
      · intro h0; rw [h.1] at h0; cases h0
      · intro _ h0; rw [h.1] at h0; cases h0)
      fun _ _ h => h.1
  have hAll : Hoare σ guestCtx P Spec.Mpt.Leaves.kBody (fun _ t => P t) := by
    unfold Spec.Mpt.Leaves.kBody
    refine hoare_dec fun _ _ ht _ _ _ => hoare_pre (hSeqQ (hCall hMz)
      (hoare_dec fun _ _ ht2 _ _ _ => hoare_pre (hSeqQ hLoop
        (hoare_dec fun _ _ ht3 _ _ _ => hoare_pre hTail fun _ _ he => by subst he; exact ht3))
        fun _ _ he => by subst he; exact ht2))
      fun _ _ he => by subst he; exact ht
  exact hAll s0 hs0 rfl (by rw [hr]; trivial)

theorem node_hash_amhp : AmortCalleeHp σ guestCtx (nm "node_hash") NrPre bNhAmN bNhAmA := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen code_nh hl
  unfold nhBody bNhAmN bNhAmA
  refine Tight2.amhp_dec fun s _ ⟨hloc, ⟨nd, hvs, p, hp, hord, Nd, hT, hNd⟩, _⟩ v _ _ => ?_
  subst hvs
  have hA := (hbind 0 (by decide) (by simp)).1
  have hn : (setVarHOLFinite (nm "cached") v s).locals.lookup (nm "node") = some (.val (.word nd)) := by
    rw [lk_set_ne _ _ (by decide), hloc]; exact hA
  refine (Tight2.amhp_seq (B2n := 1 + bNrAmN) (B2a := max (1 + bNrAmA) (1 + bNrAmN + (1 + 2 + (1 + Tight.KeccakFast.bKeccakFast))))
    (R := fun u => u = setVarHOLFinite (nm "cached") v s)
    (Tight2.amhp_ite amhp_return_pure Tight2.amhp_skip)
    (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun u _ hu _ => hu.1)) ?_).mono
    (by simp only [Nat.zero_add, max_self]; omega) (by simp only [Nat.zero_add, max_self]; omega)
  refine (Tight2.amhp_decCall (Bfn := bNrAmN) (Bfa := bNrAmA) (Bkn := 0)
    (Bka := 1 + 2 + (1 + Tight.KeccakFast.bKeccakFast + 0) + 0)
    node_rlp_amhp
    (fun u _ hu vs' hvs' cal' => by
      subst hu; rw [evs_cons (by rw [ev_lv]; exact hn) evs_nil] at hvs'; cases hvs'
      exact ⟨nd, rfl, p, hp, hord, Nd, hT, hNd⟩)
    funSpec_node_rlp_ord ?_).mono
    (by simp only [Nat.add_zero]; omega)
    (by simp only [Nat.add_zero]; omega)
  intro u _ hu vs' hvs' cal' v' st' hOrd _
  subst hu; rw [evs_cons (by rw [ev_lv]; exact hn) evs_nil] at hvs'; cases hvs'
  obtain ⟨p', hp', hord'⟩ := hOrd v' rfl ⟨nd, rfl, p, hp, hord, Nd, hT, hNd⟩
  -- `var h = alloc(32); keccak256(...); st node + 24, h; return h`:
  -- `alloc(32)` raises `hpOf` by `≥ 32 ≥ 8` bytes, paying `1 + 2 + 1 + bKeccakFast ≤ 8 * hpU_pure` with 0 amortized ticks!
  refine amhp_of_cost_alloc8
    (Inv.costP_of_cost (cost_decCall (MemSafe.Wire.calleeCost_guest (f := nm "alloc") (B := 2) rfl)
      (cost_seq (cost_call (Bh := 0) Tight.KeccakFast.keccak256_cost_fast (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_store _ _) (cost_return _)))))
    bNhAlloc_le_hpU ?_
  intro u1 hu1 hu1_eq hg1 hN1
  subst hu1_eq
  let s1 := setVarHOLFinite (nm "r") v' { st' with locals := (setVarHOLFinite (nm "cached") v s).locals }
  let pNh : ProgHOL 64 := .decCall (nm "h") .one (nm "alloc") [cw 32]
    (.seq (callD (nm "keccak256") [.rfield 0 (lv (nm "r")), .rfield 1 (lv (nm "r")), lv (nm "h")])
      (.seq (.store (.op .add [lv (nm "node"), cw 24]) (lv (nm "h"))) (.return (lv (nm "h")))))
  have hH : Hoare σ guestCtx (fun t => t = s1) pNh
      (fun ro t => IsNorm ro → p'.hp + 8 ≤ hpOf t ∧ hpOf t ≤ heapEnd) := by
    refine hoare_decCallL (MemSafe.allocSpec_alloc guestCtx_code) (fun _ _ _ h => h) ?_
    intro t _ ht vs2 hvs2 cal2 v2 st2 hA2 _ _
    subst ht
    rw [evs_cons (ev_cw _ 32) evs_nil] at hvs2; cases hvs2
    have hpt' : ptrsOf (callEntryStateHOLFinite s1 cal2) = some p' :=
      hp'
    obtain ⟨-, -, p2, hp2, ho2, hmono2, hq2⟩ := hA2 (by simp [Good]) (BitVec.ofNat 64 32) p' rfl hpt' hord'
    obtain ⟨q2, rfl, -, ⟨hq2_lo, hq2_hi⟩, hfree2⟩ := hq2 v2 rfl
    have hp_inc : p'.hp + 8 ≤ p2.hp := by
      have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
      rw [h32] at hq2_hi hfree2
      have hne : ¬ (q2.toNat < p'.hp) := fun hlt => hfree2 q2.toNat (le_refl _) (by omega) (Or.inl ⟨hq2_lo, hlt⟩)
      omega
    have hp2_hp : hpOf (setVarHOLFinite (nm "h") (.val (.word q2)) { st2 with locals := s1.locals }) = p2.hp :=
      hpOf_of hp2
    refine Spec.hoare_seq (R := fun ro t2 => ro = none ∧ hpOf t2 = p2.hp)
      (hoare_callD keccak256_hp_pres fun t1 _ ht1 _ _ _ v3 st3 hg3 _ => by
        subst ht1
        refine ⟨rfl, ?_⟩
        rw [← hp2_hp]
        unfold hpOf
        exact congrArg (fun x => match x with | some p => p.hp | none => heapEnd)
          (ptrsOf_eq_of_glob (hg3 v3 rfl)))
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    refine Spec.hoare_seq (R := fun ro t2 => ro = none ∧ hpOf t2 = p2.hp)
      (hoare_store fun t2 _ ⟨_, hp2'⟩ _ _ _ _ _ _ => ⟨rfl, hp2'⟩)
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    refine hoare_return fun t2 _ ⟨_, hp2'⟩ _ _ _ => ?_
    change p'.hp + 8 ≤ hpOf t2 ∧ hpOf t2 ≤ heapEnd
    rw [hp2']; exact ⟨hp_inc, ho2.2.1⟩
  have htr1 : Tracked (evaluateHOLFiniteState s1 pNh).1 := by
    rcases hN1 with h | ⟨_, h⟩ <;> rw [h] <;> trivial
  have hres := hH s1 hu1 rfl htr1 hN1
  have hp_u1 : hpOf s1 = p'.hp := hpOf_of hp'
  rw [hp_u1]; exact hres

abbrev bMc32Am : Nat := Copy.Tiny.tinyCopy 32
abbrev bMrAmN : Nat := (1 + bMc32Am) + (1 + bNhAmN + (1 + bMc32Am))
abbrev bMrAmA : Nat := (1 + bMc32Am) + max (1 + bNhAmA) (1 + bNhAmN + (1 + bMc32Am))

/-- Pure-heap amortized `mpt_root` (`~20.33M` ticks, **34 billion× drop** from `7.0 × 10^17`!). -/
theorem mpt_root_amhp : AmortCalleeHp σ guestCtx (nm "mpt_root") MrPre bMrAmN bMrAmA := by
  have hMc32 : AmortCalleeHp σ guestCtx (nm "memcpy") (Copy.Tiny.CopyPreM 32) bMc32Am bMc32Am :=
    Tight2.amhpCallee_of_cost (Copy.Tiny.memcpy_tiny (M := 32) (by decide) guestCtx_code) (fun _ _ h => h)
      (fun vs b cal rs hl s _ _ _ _ _ _ _ => by
        have hgl : (evaluateHOLFiniteState s b).2.globals = s.globals := by
          rw [guestCtx_code] at hl
          obtain ⟨rfl, -⟩ := lookupCode_three MemSafe.Helpers.code_memcpy (by decide) (by decide) (by decide) hl
          exact MemSafe.AllocImpl.hfm_ext (funext fun g => Spec.gw_preserved (S := []) (g := g) (fun _ h => by simp at h) _ s (by rfl) rfl)
        unfold hpOf; rw [ptrsOf_eq_of_glob hgl])
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen code_mr hl
  unfold mrBody mrCopy bMrAmN bMrAmA
  refine Tight2.amhp_dec fun s _ ⟨hloc, ⟨m, out, hvs, p, hp, hord, Nd, hT, hroot⟩, _⟩ v hv _ => ?_
  subst hvs
  have hA := (hbind 0 (by decide) (by simp)).1
  have hm : s.locals.lookup (nm "m") = some (.val (.word m)) := by rw [hloc]; exact hA
  have hvv := ev_lds_lv (x := nm "m") (k := 0) hm hv
  subst hvv
  have hr : (setVarHOLFinite (nm "root") (.val (.word (rd s.memory (m + BitVec.ofNat 64 0)))) s).locals.lookup (nm "root") =
      some (.val (.word (rd s.memory (m + BitVec.ofNat 64 0)))) := lk_set_self _ _ _
  refine (Tight2.amhp_seq (B1n := max (1 + bMc32Am) 0) (B1a := max (1 + bMc32Am) 0)
    (B2n := 1 + bNhAmN + (1 + bMc32Am)) (B2a := max (1 + bNhAmA) (1 + bNhAmN + (1 + bMc32Am)))
    (R := fun u => u = setVarHOLFinite (nm "root") (.val (.word (rd s.memory (m + BitVec.ofNat 64 0)))) s ∧
      ev u (.cmp .equal (lv (nm "root")) (cw 0)) = some (.val (.word 0)))
    (Tight2.amhp_ite
      (Tight2.amhp_seq (B2n := 0) (B2a := 0) (R := fun _ => True)
        (Tight2.amhp_callD hMc32 fun u _ _ vs' hvs' _ => by
          obtain ⟨_, _, c, rfl, -, -, hc⟩ := evs_three_inv' hvs'
          rw [ev_cw] at hc; cases hc; exact ⟨32, rfl, by decide⟩)
        (fun _ _ _ _ _ => trivial) amhp_return_pure)
      Tight2.amhp_skip)
    (hoare_ite (Spec.hoare_seq (R := fun _ _ => True)
        (hoare_callD (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => trivial)
        (fun _ _ _ hr' _ _ h => absurd h hr') (hoare_return fun _ _ _ _ _ h => by cases h))
      (hoare_skip fun u _ hu _ => ⟨hu.1, hu.2⟩)) ?_).mono
    (by omega)
    (by omega)
  refine (Tight2.amhp_decCall (Bfn := bNhAmN) (Bfa := bNhAmA) (Bkn := 1 + bMc32Am) (Bka := 1 + bMc32Am) node_hash_amhp
    (fun u _ ⟨hu, hc⟩ vs' hvs' cal' => by
      subst hu
      obtain ⟨x', y', hx', hy', hxy⟩ := cmp_false hc
      rw [ev_lv, hr] at hx'; cases hx'; rw [ev_cw] at hy'; cases hy'
      have hx0 := Spec.equal_false hxy
      rw [evs_cons (by rw [ev_lv]; exact hr) evs_nil] at hvs'; cases hvs'
      refine ⟨_, rfl, p, hp, hord, Nd, hT, ?_⟩
      rcases hroot with h | h
      · exfalso; apply hx0; simpa using h
      · simpa using h)
    (funSpec_true _) ?_).mono (by omega) (by omega)
  intro u _ _ _ _ _ _ _ _ _
  refine (Tight2.amhp_seq (B2n := 0) (B2a := 0) (R := fun _ => True)
    (Tight2.amhp_callD hMc32 fun u1 _ _ vs' hvs' _ => by
      obtain ⟨_, _, c, rfl, -, -, hc⟩ := evs_three_inv' hvs'
      rw [ev_cw] at hc; cases hc; exact ⟨32, rfl, by decide⟩)
    (fun _ _ _ _ _ => trivial) amhp_return_pure).mono (by simp only [Nat.add_zero]; omega) (by simp only [Nat.add_zero]; omega)

end InitECandidate.Solver.M6.FillAmort
