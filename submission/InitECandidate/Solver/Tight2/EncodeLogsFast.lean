import InitECandidate.Solver.M6.PtCFast
import InitECandidate.Solver.Bloom.Rcpt
import InitECandidate.Solver.Bnm.El3
import InitECandidate.Solver.Bnm.RlpSmall
import InitECandidate.Solver.MemSafe.Rcpt.EncLogs
import InitECandidate.Solver.MemSafe.Rcpt.Main4
import InitECandidate.Solver.MemSafe.BalEnc.Bbl7
import InitECandidate.Solver.Band.Rules

/-!
# Tight `encode_logs` and `encode_receipt` under `Bloom.RPre` (`Tight2/EncodeLogsFast.lean`)

At the `encode_logs(p, logs)` call inside `encode_receipt`, `Bloom.RPre` + `REnv` + `MI` give:
- `MemSafe.Rcpt.Env u.memory P Lg` (output `[P, P + 9 + S)` lies in `[p0.hp, heapEnd)` and is disjoint
  from every log cell `PCc`),
- `MemSafe.heapBase ≤ P.toNat`, so `64 * lgN ≤ Sk ≤ heapEnd - heapBase` ⇒ `lgN ≤ 3,932,160`,
- `MemSafe.Rcpt.BndB u.memory Lg` ⇒ `lgNt ≤ 2^20`.

Using `MemSafe.Rcpt.outer_body` for the outer loop Hoare step and `Bnm.RlpSmall.rlp_encode_bytes_small_cost`
for the 20-byte address and 256-byte bloom:
- `encode_logs` under `ElPre`: **`5.87 × 10^17`** (down from `7.415 × 10^22`, **126,000× drop**!)
- `encode_receipt` under `Bloom.RPre`: **`1.903 × 10^19`** (down from `7.417 × 10^22`, **3,897× drop**,
  saving **`-6.63 × 10^26`** across the 8,940-tx block loop!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.MemSafe.Aw
open InitECandidate.Solver.MemSafe.Rcpt
open InitECandidate.Solver.Bloom

variable {σ : Type}

/-! ## 1. Bounded `<` counter loop for `encode_logs`'s inner topic loop -/

private def cntMuEl (N : BitVec 64) (i : MlS) (u : State σ) : Nat :=
  match u.locals.lookup i with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

private theorem while_less_bounded_el {i n : MlS} {body : ProgHOL 64} {N : BitVec 64} {M B : Nat}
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
    (cntMuEl N i) M (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hBody) ?_ ?_ ?_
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
    simp only [cntMuEl, hi]; omega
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
    simp only [cntMuEl, hi] at hk
    simp only [cntMuEl, hi1]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega

/-! ## 2. `encode_logs` under `ElPre` (`5.87 × 10^17`) -/

abbrev elMaxN : Nat := (MemSafe.heapEnd - MemSafe.heapBase) / 64
abbrev elMaxNt : Nat := 2 ^ 20
abbrev elInnerB : Nat := (elMaxNt + 1) * (16411 + 1) + 132070244769
abbrev elOuterB : Nat := 1 + Bnm.RlpSmall.rebSmallPrice + (0 + elInnerB)
abbrev elPriceFast : Nat := (elMaxN + 1) * (elOuterB + 1) + (1 + 44023414945 + 0)

def ElPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ D Lg : BitVec 64, vs = [.val (.word D), .val (.word Lg)] ∧
    MemSafe.Rcpt.Env s.memory D Lg ∧ MemSafe.heapBase ≤ D.toNat ∧ BndB s.memory Lg

private theorem innerBody_eq_elS11 : Aw.innerBody = Bnm.elS11 := rfl
private theorem afterTopics_eq_elS16 : Aw.afterTopics = Bnm.elS16 := rfl

private theorem innerBody_cost : Cost σ guestCtx Aw.innerBody 16411 := by
  rw [innerBody_eq_elS11]; exact Bnm.elS11_costw

private theorem afterTopics_cost : Cost σ guestCtx Aw.afterTopics 132070244769 := by
  rw [afterTopics_eq_elS16]
  exact CallLd.costS_sound Walk.tblH23_sound Bnm.elS16 _ Bnm.elS16_cw

private theorem topicsPart_costP {M : MemSafe.Mem} {D Lg : BitVec 64} {s0 : State σ}
    (hEnv : MemSafe.Rcpt.Env M D Lg) (hBnd : BndB M Lg) (hM : s0.memory = M) (i Q : Nat) :
    Inv.CostP σ guestCtx
      (LPre (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) s0 (J3 D Lg M i Q))
      Aw.topicsPart elInnerB := by
  unfold Aw.topicsPart elInnerB
  refine Inv.costP_dec fun s1 _ h1 vts _ _ => ?_
  refine Inv.costP_dec fun s2 _ h2 vt _ _ => ?_
  refine Inv.costP_dec fun s3 _ h3 vnt hvnt _ => ?_
  subst h2; subst h3
  have hmo : ModifiesOnly (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) M s1.memory := hM ▸ h1.2.2
  have hi : i < lgN M Lg := h1.1.2.2.2
  have hlog3 : (setVarHOLFinite tN vt (setVarHOLFinite tsN vts s1)).locals.lookup logN =
      some (.val (.word (lgRec M Lg i))) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact h1.1.2.1
  have hvnt' : vnt = .val (.word (BitVec.ofNat 64 (lgNt M Lg i))) := by
    have h' := ev_ldk (s := setVarHOLFinite tN vt (setVarHOLFinite tsN vts s1))
      hmo hlog3 (env_rec hEnv hi (Or.inr (Or.inr (Or.inl rfl)))) hvnt
    rw [rec_nt] at h'; exact h'
  subst hvnt'
  refine Inv.costP_dec fun s4 _ h4 vj hvj _ => ?_
  subst h4
  rw [ev_cw] at hvj; cases hvj
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost afterTopics_cost)
  have hntLe : (BitVec.ofNat 64 (lgNt M Lg i)).toNat ≤ elMaxNt := by
    have hle := (hBnd.1 i hi).1
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    exact hle
  have hStepJ : Steps σ jN (· + BitVec.ofNat 64 1) Aw.innerBody := by
    have h := stepsB_sound (σ := σ) jN true Aw.innerBody (by decide_cbv)
    simpa [stepFun] using h
  have hKeepNt : Keeps σ ntN Aw.innerBody := keepsB_sound ntN Aw.innerBody (by decide_cbv)
  refine (while_less_bounded_el hntLe (by decide) innerBody_cost hStepJ hKeepNt).pre ?_
  rintro t _ rfl
  exact ⟨(lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _),
    BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

private theorem outerBody_costP {M : MemSafe.Mem} {D Lg : BitVec 64} {s0 : State σ}
    (hEnv : MemSafe.Rcpt.Env M D Lg) (hBnd : BndB M Lg) (hM : s0.memory = M) (i Q : Nat) :
    Inv.CostP σ guestCtx
      (LPre (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) s0 (fun m => JO D Lg M i Q m ∧ i < lgN M Lg))
      Aw.outerBody elOuterB := by
  have hE := hEnv.hE
  have hhe : MemSafe.heapEnd + 1000 < MemSafe.scratchEnd := heapEnd_lt
  have hhe2 : MemSafe.heapEnd < 2 ^ 40 := by decide
  unfold Aw.outerBody elOuterB
  refine Inv.costP_dec fun s1 _ h1 vlog hvlog _ => ?_
  have hmo : ModifiesOnly (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) M s1.memory := hM ▸ h1.2.2
  have hvlog' := ev_arr hEnv hmo h1.1.1.2.2.2.1 h1.1.1.2.2.2.2.2.1 h1.1.2 hvlog
  subst hvlog'
  refine Inv.costP_dec fun s2 _ h2 vr hvr _ => ?_
  subst h2
  have hq2 : (setVarHOLFinite logN (.val (.word (lgRec M Lg i))) s1).locals.lookup qN =
      some (.val (.word (BitVec.ofNat 64 Q))) :=
    (lk_set_ne _ _ (by decide)).trans h1.1.1.2.2.2.2.1
  rw [ev_add2 (by rw [ev_lv]; exact hq2) (ev_cw _ 9), ofNat_add_ofNat'] at hvr
  cases hvr
  refine Band.costP_decCall (Bnm.RlpSmall.rlp_encode_bytes_small_cost (σ := σ)) ?_
    (Helpers.footRet_rlp_encode_bytes guestCtx_code Helpers.alignedDom_guestCtx) ?_
  · rintro u _ rfl vs hvs _
    obtain ⟨v1, v2, v3, rfl, -, -, h3⟩ := Mpt.Leaves.evs_three_inv' hvs
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 20, by simp, by decide⟩
  · rintro u _ rfl vs hvs cal v2 st hRet _ _
    obtain ⟨v1, v3, v4, rfl, h1v, _, h3v⟩ := Mpt.Leaves.evs_three_inv' hvs
    rw [ev_lv, lk_set_self] at h1v; cases h1v
    rw [ev_cw] at h3v; cases h3v
    obtain ⟨⟨_, _, _, _, _, _, hiN, hD, hQ⟩, hi⟩ := h1.1
    have hb := iter_bound hi hQ
    have hnd := nd_le hEnv hi
    have h20 : (BitVec.ofNat 64 20).toNat = 20 := MemSafe.toNat_ofNat_lt (by omega)
    obtain ⟨hg2, hmo2, hret2⟩ := hRet (by simp [Good])
      ⟨BitVec.ofNat 64 (Q + 9), BitVec.ofNat 64 20, by simp [argW, MemSafe.wordOf], by simp [argW, MemSafe.wordOf], by
        rw [MemSafe.toNat_ofNat_lt (by omega), h20, MemSafe.Rcpt.hdr20]; omega⟩
    obtain ⟨k, hk, k1, k2, k3⟩ := hret2 v2 rfl (BitVec.ofNat 64 20) (by simp [argW, MemSafe.wordOf])
    rw [h20] at k3
    have hk21 : k = 21 := by have := k3 (by omega); rw [MemSafe.Rcpt.hdr20] at this; omega
    subst hk21; subst hk
    have hmo_st : ModifiesOnly (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) s0.memory st.memory := by
      refine h1.2.2.trans (hmo2.mono fun a ha => ?_)
      obtain ⟨D2, N2, hD2, hN2, ha'⟩ := ha
      simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ, Option.some.injEq] at hD2 hN2
      subst hD2; subst hN2
      rw [MemSafe.toNat_ofNat_lt (by omega), h20, MemSafe.Rcpt.hdr20] at ha'
      exact ovl_sub ha' (by omega) (by omega)
    refine Inv.costP_seq
      (R := LPre (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) s0 (J3 D Lg M i Q))
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ (topicsPart_costP hEnv hBnd hM i Q)
    refine hoare_assign fun t _ ht v' hv' _ _ => ?_
    subst ht
    have hr' : (setVarHOLFinite wN (.val (.word (BitVec.ofNat 64 21)))
        { st with locals := (setVarHOLFinite rN (.val (.word (BitVec.ofNat 64 (Q + 9))))
            (setVarHOLFinite logN (.val (.word (lgRec M Lg i))) s1)).locals }).locals.lookup rN =
        some (.val (.word (BitVec.ofNat 64 (Q + 9)))) := by
      simp (disch := decide) only [setVarHOLFinite, lookup_update_ne, lookup_update_self]
    have hw' : (setVarHOLFinite wN (.val (.word (BitVec.ofNat 64 21)))
        { st with locals := (setVarHOLFinite rN (.val (.word (BitVec.ofNat 64 (Q + 9))))
            (setVarHOLFinite logN (.val (.word (lgRec M Lg i))) s1)).locals }).locals.lookup wN =
        some (.val (.word (BitVec.ofNat 64 21))) :=
      lk_set_self _ _ _
    rw [ev_add2 (by rw [ev_lv]; exact hr') (by rw [ev_lv]; exact hw'), ofNat_add_ofNat'] at hv'
    cases hv'
    have hJ0 := h1.1.1
    refine ⟨⟨?_, ?_, ?_, hi⟩, hg2.trans h1.2.1, hmo_st⟩
    · simp (disch := decide) only [Rcpt.JO, LB, LW, setVarHOLFinite, lookup_update_ne] at hJ0 ⊢
      exact hJ0
    · simp (disch := decide) only [LB, setVarHOLFinite, lookup_update_ne, lookup_update_self]
    · simp only [LW, setVarHOLFinite, lookup_update_self, show Q + 9 + 21 = Q + 30 by omega]

private def elOuterMu (M : MemSafe.Mem) (Lg : BitVec 64) (u : State σ) : Nat :=
  match u.locals.lookup iN with
  | some (.val (.word I)) => lgN M Lg - I.toNat
  | _ => 0

theorem encode_logs_costP_fast :
    Inv.CalleeCostP σ guestCtx (nm "encode_logs") ElPre elPriceFast := by
  intro vs body callee rs hl s0 hs0 ⟨hloc, D, Lg, hvs, hEnv, hDbase, hBnd⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, Bb, hAB, hA', hB', hla, hlb⟩ := lookupCode_two code_encode_logs (by decide) hl
  rw [hvs] at hAB
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  set M := s0.memory with hMdef
  have hM : s0.memory = M := rfl
  have hE := hEnv.hE
  have hhe2 : MemSafe.heapEnd < 2 ^ 40 := by decide
  have hN64 : 64 * lgN M Lg ≤ Sk M Lg (lgN M Lg) := sk_ge M Lg _
  have hNle : lgN M Lg ≤ elMaxN := by unfold elMaxN; omega
  let Rf : BitVec 64 → Prop := Overlap D.toNat (9 + Sk M Lg (lgN M Lg))
  let L0 : Helpers.Locals → Prop := fun m => LB m Helpers.dN D ∧ LB m logsN Lg
  suffices H : Inv.CostP σ guestCtx (LPre Rf s0 L0) encodeLogsBody elPriceFast from
    H s0 hs0 (lpre_init ⟨by rw [hloc]; exact hla, by rw [hloc]; exact hlb⟩) hg0
  unfold encodeLogsBody elPriceFast
  -- n
  refine Inv.costP_dec fun s1 _ h1 vn hvn _ => ?_
  have hvn' := ev_ldk (hM ▸ h1.2.2) h1.1.2 (env_hdr hEnv (k := 8) (Or.inr rfl)) hvn
  rw [rd_n] at hvn'; subst hvn'
  -- p
  refine Inv.costP_dec fun s2 _ h2 vp hvp _ => ?_
  subst h2
  have hlg2 : (setVarHOLFinite nN (.val (.word (BitVec.ofNat 64 (lgN M Lg)))) s1).locals.lookup logsN =
      some (.val (.word Lg)) :=
    (lk_set_ne _ _ (by decide)).trans h1.1.2
  have hvp' := ev_ldk (hM ▸ h1.2.2) hlg2 (env_hdr hEnv (k := 0) (Or.inl rfl)) hvp
  rw [rd_p] at hvp'; subst hvp'
  -- q
  refine Inv.costP_dec fun s3 _ h3 vq hvq _ => ?_
  subst h3
  have hd3 : (setVarHOLFinite Aw.pN (.val (.word (lgP M Lg)))
      (setVarHOLFinite nN (.val (.word (BitVec.ofNat 64 (lgN M Lg)))) s1)).locals.lookup Helpers.dN =
      some (.val (.word D)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans h1.1.1)
  rw [ev_add2 (by rw [ev_lv]; exact hd3) (ev_cw _ 9), D_add9] at hvq; cases hvq
  -- i
  refine Inv.costP_dec fun s4 _ h4 vi hvi _ => ?_
  subst h4
  rw [ev_cw] at hvi; cases hvi
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_decCall
      (Walk.tblH23_sound (nm "rlp_finish_list") 44023414945 (by decide_cbv)) (cost_return _)))
  have hLoop : Inv.CostP σ guestCtx (LPre Rf s0 (fun m => ∃ i Q, JO D Lg M i Q m))
      (.while (.cmp .less (lv iN) (lv nN)) Aw.outerBody) ((elMaxN + 1) * (elOuterB + 1)) := by
    refine Inv.costP_while
      (I := LPre Rf s0 (fun m => ∃ i Q, JO D Lg M i Q m))
      (elOuterMu M Lg) elMaxN (fun _ h => h) (fun _ => rfl) ?_ ?_ ?_ ?_
    · intro u hu ⟨⟨⟨i, Q, hj⟩, hb⟩, hc⟩ hg
      have hi : i < lgN M Lg := lt_of_cond hj.2.2.2.2.2.1 hj.2.2.1
        (by have := hj.2.2.2.2.2.2.1; omega) (by omega) hc
      exact outerBody_costP hEnv hBnd hM i Q u hu ⟨⟨hj, hi⟩, hb⟩ hg
    · intro u hu ⟨⟨⟨i, Q, hj⟩, hb⟩, hc⟩ _ hexit
      have hi : i < lgN M Lg := lt_of_cond hj.2.2.2.2.2.1 hj.2.2.1
        (by have := hj.2.2.2.2.2.2.1; omega) (by omega) hc
      rcases hexit with h | h
      · have hOB := Rcpt.outer_body guestCtx_code Helpers.alignedDom_guestCtx hEnv hM i Q (Ret := fun _ => True)
          u hu ⟨⟨hj, hi⟩, hb⟩ (by rw [h]; simp [Good])
        have hL' := hOB.1.2.1 h
        obtain ⟨Q', hQ'⟩ := hL'
        exact ⟨⟨i + 1, Q', hQ'⟩, hOB.1.1⟩
      · exact absurd h (noContB_sound Aw.outerBody (by decide_cbv) u)
    · intro u _ ⟨⟨i, Q, hj⟩, _⟩ _
      have hiL := hj.2.2.2.2.2.1
      unfold elOuterMu LW at *
      rw [hiL]; dsimp only
      have : (BitVec.ofNat 64 i).toNat = i := MemSafe.toNat_ofNat_lt (by have := hj.2.2.2.2.2.2.1; omega)
      rw [this]; omega
    · intro k u hu ⟨⟨⟨i, Q, hj⟩, hb⟩, hc, hk⟩ _ hexit
      have hi : i < lgN M Lg := lt_of_cond hj.2.2.2.2.2.1 hj.2.2.1
        (by have := hj.2.2.2.2.2.2.1; omega) (by omega) hc
      rcases hexit with h | h
      · have hOB := Rcpt.outer_body guestCtx_code Helpers.alignedDom_guestCtx hEnv hM i Q (Ret := fun _ => True)
          u hu ⟨⟨hj, hi⟩, hb⟩ (by rw [h]; simp [Good])
        obtain ⟨Q', hQ'⟩ := hOB.1.2.1 h
        have hi0 := hj.2.2.2.2.2.1
        have hi1 := hQ'.2.2.2.2.2.1
        unfold elOuterMu at hk ⊢
        unfold LW at hi0 hi1
        rw [hi0] at hk; rw [hi1]; dsimp only at hk ⊢
        have e0 : (BitVec.ofNat 64 i).toNat = i := MemSafe.toNat_ofNat_lt (by omega)
        have e1 : (BitVec.ofNat 64 (i + 1)).toNat = i + 1 := MemSafe.toNat_ofNat_lt (by omega)
        rw [e0] at hk; rw [e1]; omega
      · exact absurd h (noContB_sound Aw.outerBody (by decide_cbv) u)
  refine hLoop.pre fun t _ ht => ?_
  subst ht
  refine ⟨⟨0, D.toNat + 9, ?_⟩, h1.2⟩
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, Nat.zero_le _, Nat.le_refl _, by simp [Sk]⟩
  · simp (disch := decide) only [LB, setVarHOLFinite, lookup_update_ne]; exact h1.1.1
  · simp (disch := decide) only [LB, setVarHOLFinite, lookup_update_ne]; exact h1.1.2
  · simp (disch := decide) only [LW, setVarHOLFinite, lookup_update_ne, lookup_update_self]
  · simp (disch := decide) only [LB, setVarHOLFinite, lookup_update_ne, lookup_update_self]
  · simp (disch := decide) only [LW, setVarHOLFinite, lookup_update_ne, lookup_update_self]
  · simp only [LW, setVarHOLFinite, lookup_update_self]

/-! ## 3. `encode_receipt` under `Bloom.RPre` (`1.903 × 10^19`, down `3,897×`!) -/

abbrev erEndPrice : Nat := 44023414946
abbrev rcptTailFast : Nat :=
  (1 + Bnm.RlpSmall.rebSmallPrice + 0) + (0 + ((1 + elPriceFast + 0) + (0 + erEndPrice)))
abbrev rcptPriceFast : Nat :=
  1 + M6.PtCFast.bLebFast + (1 + 2 + (0 + (0 + (34359738446 + (0 + (1 + 2 + ((1 + bloomPrice3 + 0) +
    rcptTailFast)))))))

private theorem erEnd_cost : Cost σ guestCtx Aw.erEnd erEndPrice :=
  CallLd.costG_sound Bloom.tbR_sound (B := erEndPrice) (by decide_cbv)

/-- `logs_bloom` keeps `Agree` on `Lg` on any returning call. -/
private theorem funSpec_logs_bloom_agree :
    FunSpec σ guestCtx (nm "logs_bloom") (fun vs s r t =>
      ∀ v, r = .returned v →
      ∀ L O ks kp p, vs = [.val (.word L), .val (.word O)] → BEnv s s.memory L O ks kp p →
        Agree s.memory t.memory L) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hrv L O ks kp p hvs hE
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, h1, h2⟩ := lookupCode_two Bloom.installed_bloom (by decide) hl
  rw [hvs] at hAB
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hlo : s0.locals.lookup (nm "out") = some (.val (.word O)) := by rw [hloc]; exact h2
  have hll : s0.locals.lookup (nm "logs") = some (.val (.word L)) := by rw [hloc]; exact h1
  have hH : Hoare σ guestCtx (fun t => t = s0) Bloom.body
      (fun r' t => ∀ v', r' = some (.returned v') → HE s0 s0.memory L t) := by
    unfold Bloom.body
    refine hoare_seq (R := fun r' t => r' = none ∧ t.locals = s0.locals ∧ HE s0 s0.memory L t)
      ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_callD ((Spec.Mpt.Leaves.footD_memzero guestCtx_code Helpers.alignedDom_guestCtx
          Spec.Mpt.Leaves.domTop_guestCtx).and (MemSafe.WaveHelpers.funSpec_aligned Helpers.alignedDom_guestCtx _))
        fun t _ ht vs' hvs' _ _ st ⟨hR, hal⟩ _ => ?_
      subst ht
      obtain ⟨va, vb, rfl, ha, hb⟩ := Mpt.Leaves.evs_two_inv' hvs'
      unfold Bloom.lx at ha; rw [ev_lv, hlo] at ha; rw [ev_cw] at hb; cases ha; cases hb
      obtain ⟨-, hg, hmo, -⟩ := hR (by simp [Good]) O (BitVec.ofNat 64 256) rfl
      refine ⟨rfl, rfl, fun g => by simp only; rw [hg]; rfl, fun c hc => ?_⟩
      have h256 : (BitVec.ofNat 64 256).toNat = 256 := by decide
      rw [h256] at hmo
      by_cases h8 : c.toNat % 8 = 0
      · exact hmo c (hE.safe c hc h8).2.1
      · exact hal (fun _ => True) (fun a h => absurd trivial h) c (fun h => h8 h.2)
    · refine hoare_dec fun t1 _ ⟨_, hl1, hH1⟩ v1 hv1 _ => ?_
      have hlg1 : t1.locals.lookup (nm "logs") = some (.val (.word L)) := by rw [hl1]; exact hll
      have hv1' := Bloom.ev_ld (ev_add2 (ev_lw hlg1) (ev_cw t1 8)) hv1
      rw [Bloom.rd_ag hH1.2 (Bloom.pcc_hdr8 _ _)] at hv1'; subst hv1'
      refine hoare_dec fun t2 _ ht2 v2 hv2 _ => ?_
      subst ht2
      have hv2' := Bloom.ev_ld (ev_add2 (ev_lw (by rw [lk_set_ne _ _ (by decide)]; exact hlg1)) (ev_cw _ 0)) hv2
      change v2 = .val (.word (MemSafe.rd t1.memory _)) at hv2'
      rw [Bloom.rd_ag hH1.2 (Bloom.pcc_hdr0 _ _)] at hv2'; subst hv2'
      refine hoare_dec fun t3 _ ht3 v3 hv3 _ => ?_
      subst ht3; rw [ev_cw] at hv3; cases hv3
      refine hoare_seq (R := fun r' t => (r' = none → HE s0 s0.memory L t) ∧ ∀ v', r' ≠ some (.returned v'))
        ?_ (fun r' _ _ _ _ h v' hv' => absurd hv' (h.2 v'))
        (hoare_return fun _ _ h _ _ _ _ => h.1 rfl)
      refine hoare_pre (P := Bloom.IOut s0 s0.memory O L) ?_ ?_
      · refine hoare_while (I := Bloom.IOut s0 s0.memory O L) (fun _ h => h) ?_
          (fun _ _ h _ => ⟨fun _ => h.2.1, fun _ hne => by cases hne⟩)
        intro u hu ⟨hI, hc⟩ hg
        have hO := Bloom.hoare_outer hE (Bloom.iMu (MemSafe.rd s0.memory (L + BitVec.ofNat 64 8)) u)
          u hu ⟨hI, hc, rfl⟩ hg
        have hNoRet : ∀ v', (evaluateHOLFiniteState u Bloom.outerBody).1 ≠ some (.returned v') := by
          intro v' hv'
          exact BalEnc.noret_sound (σ := σ) (X := guestCtx) Bloom.outerBody (by decide_cbv) u hu trivial
            (by rw [hv']; simp [Good]) v' hv'
        have hNoBrk : (evaluateHOLFiniteState u Bloom.outerBody).1 ≠ some .break := by
          have hdec : ∀ {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {b : ProgHOL 64},
              Copy.NoBrk (σ := σ) b → Copy.NoBrk (σ := σ) (.dec n sh e b) := by
            intro n sh e b hb t
            rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
            split
            · simp
            · split
              · exact hb _
              · simp
          have hcall : ∀ {f : MlS} {args : List (ExpHOL 64)},
              Copy.NoBrk (σ := σ) (.call (some (none, none)) f args) := by
            intro f args t
            rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
            split
            · simp
            · rename_i vs hvs
              split
              · simp
              · rename_i bd cal rs hlk
                split
                · simp
                · cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite t cal) bd with
                  | mk r1 st1 =>
                    cases r1 with
                    | none => simp
                    | some rv =>
                      cases rv with
                      | returned v => dsimp only; split <;> simp
                      | «break» => simp
                      | «continue» => simp
                      | _ => simp
          have hwh : ∀ {c : ExpHOL 64} {b : ProgHOL 64}, Copy.NoBrk (σ := σ) (.while c b) := by
            intro c b t
            have main : ∀ k (s : State σ), s.clock = k → (evaluateHOLFiniteState s (.while c b)).1 ≠ some .break := by
              intro k; induction k using Nat.strongRecOn with
              | ind k ih =>
                intro s hclk
                rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                split
                · split
                  · split
                    · simp
                    · rename_i hclk0
                      have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b
                      cases hb : evaluateHOLFiniteState (decClockHOLFinite s) b with
                      | mk r1 t1 =>
                        rw [hb] at hle; dsimp only at hle ⊢
                        cases r1 with
                        | none => exact ih t1.clock (by simp [decClockHOLFinite] at hle; omega) t1 rfl
                        | some rv =>
                          cases rv with
                          | «continue» => exact ih t1.clock (by simp [decClockHOLFinite] at hle; omega) t1 rfl
                          | «break» => simp
                          | _ => simp
                  · simp
                · simp
            exact main t.clock t rfl
          have hnb : Copy.NoBrk (σ := σ) Bloom.outerBody := by
            unfold Bloom.outerBody AddrDec.ldBody Bloom.outerRest Bloom.innerLoop Bloom.inv
            exact hdec (CopyS.noBrk_seq hcall (hdec (hdec (CopyS.noBrk_seq hwh (CopyS.noBrk_assign _ _)))))
          exact hnb u
        refine ⟨fun hr => (hO (Or.inl hr)).1, fun hr => (hO (Or.inr hr)).1,
          fun hr => absurd hr hNoBrk,
          fun r' hr => ⟨(fun hne => by rw [hr] at hne; cases hne), (fun v' hv' => hNoRet v' hv')⟩⟩
      · rintro t _ rfl
        refine ⟨⟨?_, ?_, ?_, ?_⟩, hH1, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
        · simp only [setVarHOLFinite]
          rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), hl1]
          exact hlo
        · simp only [setVarHOLFinite]
          rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide)]
          exact hlg1
        · simp only [setVarHOLFinite]
          rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), lookup_update_self]
        · simp only [setVarHOLFinite]
          rw [lookup_update_ne _ _ (by decide), lookup_update_self]
  exact (hH s0 hs0 rfl (by rw [hr, hrv]; simp [Tracked]) v (by rw [hr, hrv])).2

private theorem env_of_agree {s u : St σ} {Lg ks kp D : BitVec 64} {p0 : Ptrs}
    (hR : REnv s Lg ks kp p0) (hag : Agree s.memory u.memory Lg)
    (hD0 : p0.hp ≤ D.toNat) (hDE : D.toNat + 9 + Sk s.memory Lg (lgN s.memory Lg) ≤ MemSafe.heapEnd) :
    MemSafe.Rcpt.Env u.memory D Lg ∧ BndB u.memory Lg := by
  have hN : lgN u.memory Lg = lgN s.memory Lg := MemSafe.Rcpt.lgN_congr hag
  have hSk : Sk u.memory Lg (lgN u.memory Lg) = Sk s.memory Lg (lgN s.memory Lg) := by
    rw [hN]; exact MemSafe.Rcpt.sk_congr hag (lgN s.memory Lg) (Nat.le_refl _)
  refine ⟨⟨by rw [hSk]; exact hDE, fun c hc => ?_⟩, ⟨fun i hi => ?_, by rw [hN]; exact hR.bnd.2⟩⟩
  · have hc' := MemSafe.Rcpt.pcc_back hag hc
    have hb := (hR.pcc c hc').1
    unfold Prot
    rw [hSk]
    rcases hb with h | h <;> omega
  · rw [hN] at hi
    rw [MemSafe.Rcpt.lgNt_congr hag hi, MemSafe.Rcpt.lgDn_congr hag hi]
    exact hR.bnd.1 i hi

private theorem erBloom_costP_fast {s : St σ} {Lg ks kp : BitVec 64} {p0 : Ptrs} (hR : REnv s Lg ks kp p0)
    {L0 : Lc} {P1 : BitVec 64} {B : Nat}
    (hlg : L0.lookup Aw.logsN = some (.val (.word Lg)))
    (hp1 : L0.lookup Aw.pN = some (.val (.word P1)))
    (hP1lo : p0.hp ≤ P1.toNat) (hP1hi : P1.toNat ≤ B + 20)
    (hB0 : p0.hp ≤ B) (hBE : B + 416 + Sk s.memory Lg (lgN s.memory Lg) ≤ MemSafe.heapEnd) :
    Inv.CostP σ guestCtx (fun t => MI s p0 t ∧ t.locals = L0) Aw.erBloom
      (1 + 2 + ((1 + bloomPrice3 + 0) + rcptTailFast)) := by
  have hhe : MemSafe.heapEnd < 2 ^ 40 := by decide
  have hhe_scr : MemSafe.heapEnd + 1000 < MemSafe.scratchEnd := heapEnd_lt
  have hbase : MemSafe.heapBase ≤ p0.hp := hR.ord.1
  unfold Aw.erBloom rcptTailFast
  refine Spec.Mpt.costP_decCall Bloom.hcA (MemSafe.allocSpec_alloc guestCtx_code)
    fun t _ ⟨hMI, hl⟩ vs hvs c v st hR2 _ => ?_
  rw [evs_cons (ev_cw _ 256) evs_nil] at hvs; cases hvs
  obtain ⟨hMI', q, p', rfl, hq8, hq0, hp', hord', hp0', hq2⟩ :=
    Bloom.mi_alloc (Bloom.mi_eq hMI rfl rfl) (by decide) (Bloom.allocPost hR2)
  have h256 : (BitVec.ofNat 64 256).toNat = 256 := by decide
  rw [h256] at hq2
  have hag1 : Agree s.memory st.memory Lg := fun c hc => hMI'.2.1 c (by
    rintro ⟨h1, h2⟩; rcases (hR.pcc c hc).1 with h | h <;> omega)
  -- Step 1: logs_bloom(logs, bloom)
  refine Inv.costP_seq
    (R := fun u => Agree s.memory u.memory Lg ∧
      u.locals = (setVarHOLFinite Aw.bloomN (.val (.word q)) { st with locals := t.locals }).locals)
    (Inv.costP_callD bloom_costP ?_) ?_ ?_
  · rintro u _ rfl vs' hvs' _
    obtain ⟨va, vb, rfl, ha, hb⟩ := Mpt.Leaves.evs_two_inv' hvs'
    have hlg' : (setVarHOLFinite Aw.bloomN (.val (.word q)) { st with locals := t.locals }).locals.lookup
        Aw.logsN = some (.val (.word Lg)) := by rw [lk_set_ne _ _ (by decide)]; simp only; rw [hl]; exact hlg
    rw [ev_lw hlg'] at ha; rw [ev_lw (lk_set_self _ _ _)] at hb; cases ha; cases hb
    exact ⟨Lg, q, ks, kp, p', rfl,
      Bloom.benv_of hR (Bloom.mi_eq hMI' rfl rfl) hq0 (by have := hord'.2.1; omega) hp' hord' hp0'⟩
  · refine hoare_callD funSpec_logs_bloom_agree fun u _ hu vs' hvs' cal' v' st' hAg _ => ?_
    subst hu
    obtain ⟨va, vb, rfl, ha, hb⟩ := Mpt.Leaves.evs_two_inv' hvs'
    have hlg' : (setVarHOLFinite Aw.bloomN (.val (.word q)) { st with locals := t.locals }).locals.lookup
        Aw.logsN = some (.val (.word Lg)) := by rw [lk_set_ne _ _ (by decide)]; simp only; rw [hl]; exact hlg
    rw [ev_lw hlg'] at ha; rw [ev_lw (lk_set_self _ _ _)] at hb; cases ha; cases hb
    have hBE1 := Bloom.benv_of hR (u := callEntryStateHOLFinite (setVarHOLFinite Aw.bloomN (.val (.word q))
      { st with locals := t.locals }) cal') (Bloom.mi_eq hMI' rfl rfl) hq0 (by have := hord'.2.1; omega) hp' hord' hp0'
    have hag2 := hAg v' rfl Lg q ks kp p' rfl hBE1
    intro _
    have hag1_sym : Agree st.memory s.memory Lg :=
      fun a ha => (hag1 a (MemSafe.Rcpt.pcc_back hag1 ha)).symm
    exact ⟨fun c hc => (hag2 c (MemSafe.Rcpt.pcc_back hag1_sym hc)).trans (hag1 c hc), rfl⟩
  -- Step 2: w = rlp_encode_bytes(p, bloom, 256)
  refine Inv.costP_seq
    (R := fun u => Agree s.memory u.memory Lg ∧
      u.locals.lookup Aw.logsN = some (.val (.word Lg)) ∧
      u.locals.lookup Aw.pN = some (.val (.word P1)) ∧
      u.locals.lookup wN = some (.val (.word (BitVec.ofNat 64 259))))
    ?_ ?_ ?_
  · refine Inv.costP_call (Bnm.RlpSmall.rlp_encode_bytes_small_cost (σ := σ)) (Bh := 0) ?_
      (fun _ _ _ _ h => by cases h)
    intro u _ _ vs' hvs' _
    obtain ⟨_, _, c, rfl, -, -, hc⟩ := Mpt.Leaves.evs_three_inv' hvs'
    rw [ev_cw] at hc; cases hc
    exact ⟨BitVec.ofNat 64 256, by simp, by decide⟩
  · refine hoare_callA (Helpers.footRet_rlp_encode_bytes guestCtx_code Helpers.alignedDom_guestCtx)
      fun u _ ⟨hagU, hlU⟩ vs' hvs' _ v' st' hRet _ _ => ?_
    obtain ⟨va, vb, vc, rfl, ha, hb, hc⟩ := Mpt.Leaves.evs_three_inv' hvs'
    have hpU : u.locals.lookup Aw.pN = some (.val (.word P1)) := by
      rw [hlU, lk_set_ne _ _ (by decide)]; simp only; rw [hl]; exact hp1
    have hlgU : u.locals.lookup Aw.logsN = some (.val (.word Lg)) := by
      rw [hlU, lk_set_ne _ _ (by decide)]; simp only; rw [hl]; exact hlg
    rw [ev_lw hpU] at ha; rw [ev_cw] at hc; cases ha; cases hc
    obtain ⟨_, hmoB, hretB⟩ := hRet (by simp [Good])
      ⟨P1, BitVec.ofNat 64 256, by simp [argW, MemSafe.wordOf], by simp [argW, MemSafe.wordOf], by
        rw [h256, MemSafe.Rcpt.hdr256]; omega⟩
    obtain ⟨k, hk, _, _, k3⟩ := hretB v' rfl (BitVec.ofNat 64 256) (by simp [argW, MemSafe.wordOf])
    rw [h256, MemSafe.Rcpt.hdr256] at k3
    have hk259 : k = 259 := k3 (by omega)
    subst hk259; subst hk
    intro _
    refine ⟨fun c hc => (hmoB c (by
      rintro ⟨D2, N2, hD2, hN2, ha'⟩
      simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ, Option.some.injEq] at hD2 hN2
      subst hD2; subst hN2
      rw [h256, MemSafe.Rcpt.hdr256] at ha'
      unfold Overlap at ha'
      rcases (hR.pcc c hc).1 with h | h <;> omega)).trans (hagU c hc), ?_, ?_, ?_⟩
    · simp only [setKvarHOLFinite, setVarHOLFinite]
      rw [lookup_update_ne _ _ (by decide)]; exact hlgU
    · simp only [setKvarHOLFinite, setVarHOLFinite]
      rw [lookup_update_ne _ _ (by decide)]; exact hpU
    · simp only [setKvarHOLFinite, setVarHOLFinite]
      exact lookup_update_self _ _ _
  -- Step 3: p = p + w
  refine Inv.costP_seq
    (R := fun u => Agree s.memory u.memory Lg ∧
      u.locals.lookup Aw.logsN = some (.val (.word Lg)) ∧
      u.locals.lookup Aw.pN = some (.val (.word (P1 + BitVec.ofNat 64 259))))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun u _ ⟨hagU, hlgU, hpU, hwU⟩ v' hv' _ _ => ?_
    rw [ev_add2 (ev_lw hpU) (ev_lw hwU)] at hv'; cases hv'
    exact ⟨hagU, (lk_set_ne _ _ (by decide)).trans hlgU, lk_set_self _ _ _⟩
  -- Step 4: w = encode_logs(p, logs)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_assign _ _ _) erEnd_cost))
  refine Inv.costP_call encode_logs_costP_fast (Bh := 0) ?_ (fun _ _ _ _ h => by cases h)
  intro u _ ⟨hagU, hlgU, hpU⟩ vs' hvs' _
  obtain ⟨va, vb, rfl, ha, hb⟩ := Mpt.Leaves.evs_two_inv' hvs'
  rw [ev_lw hpU] at ha; rw [ev_lw hlgU] at hb; cases ha; cases hb
  have hP2tn : (P1 + BitVec.ofNat 64 259).toNat = P1.toNat + 259 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  obtain ⟨hEnvU, hBndU⟩ := env_of_agree hR hagU (D := P1 + BitVec.ofNat 64 259)
    (by rw [hP2tn]; omega) (by rw [hP2tn]; omega)
  exact ⟨P1 + BitVec.ofNat 64 259, Lg, rfl, hEnvU, by rw [hP2tn]; omega, hBndU⟩

private theorem mid_costP_fast {s t5 : St σ} {Lg CG ks kp : BitVec 64} {p0 : Ptrs} (hR : REnv s Lg ks kp p0)
    {P : BitVec 64} {B : Nat} (hMI : MI s p0 t5)
    (hp : t5.locals.lookup Aw.pN = some (.val (.word P))) (hP : P.toNat = B + 10) (hB8 : B % 8 = 0)
    (hB0 : p0.hp ≤ B) (hBE : B + 416 + Sk s.memory Lg (lgN s.memory Lg) ≤ MemSafe.heapEnd)
    (hlg : t5.locals.lookup Aw.logsN = some (.val (.word Lg)))
    (hcg : t5.locals.lookup Aw.cgN = some (.val (.word CG))) :
    Inv.CostP σ guestCtx (fun t => t = t5) Bloom.erMid
      (0 + (0 + (34359738446 + (0 + (1 + 2 + ((1 + bloomPrice3 + 0) + rcptTailFast)))))) := by
  have hhe : MemSafe.heapEnd < 2 ^ 40 := by decide
  have hse : MemSafe.heapEnd + 64 ≤ MemSafe.scratchEnd := by decide
  unfold Bloom.erMid
  -- status byte
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ t.locals = t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1))))
    (Inv.costP_of_cost (CallLd.costG_sound Bloom.tbR_sound (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_ite ?_ ?_ <;>
    · refine hoare_seq (Bloom.hoare_stb hp hP hB8 hB0 (by omega) (fun t h => h.1) hMI)
        (fun r _ _ hr _ h => absurd h.1 hr) ?_
      refine hoare_assign fun t _ ⟨_, hMI', hl'⟩ v hv _ => ?_
      rw [ev_cw] at hv; cases hv; intro _
      exact ⟨Bloom.mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  -- p = p + w
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ t.locals = (t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
      (Aw.pN, .val (.word (P + BitVec.ofNat 64 1))))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun t _ ⟨hMI', hl'⟩ v hv _ => ?_
    have h1 : t.locals.lookup Aw.pN = some (.val (.word P)) := by rw [hl', Bloom.lk_upd_ne (by decide)]; exact hp
    have h2 : t.locals.lookup (nm "w") = some (.val (.word (BitVec.ofNat 64 1))) := by rw [hl']; exact lookup_update_self _ _ _
    rw [ev_add2 (ev_lw h1) (ev_lw h2)] at hv; cases hv; intro _
    exact ⟨Bloom.mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  -- w = rlp_encode_word(p, cumulative_gas)
  have hP1 : (P + BitVec.ofNat 64 1).toNat = B + 11 := by rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ ∃ w : BitVec 64, 1 ≤ w.toNat ∧ w.toNat ≤ 9 ∧ t.locals =
      ((t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
        (Aw.pN, .val (.word (P + BitVec.ofNat 64 1)))).update (nm "w", .val (.word w)))
    (Inv.costP_of_cost (CallLd.costG_sound Bloom.tbR_sound (B := 34359738446) (by decide_cbv))) ?_ ?_
  · refine hoare_callA (Helpers.footRet_rlp_encode_word guestCtx_code Helpers.alignedDom_guestCtx)
      fun t _ ⟨hMI', hl'⟩ vs hvs _ v st hR' _ _ => ?_
    intro _
    have h1 : t.locals.lookup Aw.pN = some (.val (.word (P + BitVec.ofNat 64 1))) := by rw [hl']; exact lookup_update_self _ _ _
    have h2 : t.locals.lookup Aw.cgN = some (.val (.word CG)) := by
      rw [hl', Bloom.lk_upd_ne (by decide), Bloom.lk_upd_ne (by decide)]; exact hcg
    obtain ⟨va, vb, rfl, ha, hb⟩ := Mpt.Leaves.evs_two_inv' hvs
    rw [ev_lw h1] at ha; rw [ev_lw h2] at hb; cases ha; cases hb
    have hwl := Helpers.wordLen_le CG.isLt
    obtain ⟨hg, hmo, hret⟩ := hR' (by simp [Good])
      ⟨P + BitVec.ofNat 64 1, by simp [argW, MemSafe.wordOf], fun W hW => by simp [argW, MemSafe.wordOf] at hW; subst hW; omega⟩
    obtain ⟨w, rfl, hw1, hw9⟩ : ∃ w : BitVec 64, v = .val (.word w) ∧ 1 ≤ w.toNat ∧ w.toNat ≤ 9 := by
      have hrw := hret v rfl CG (by simp [argW, MemSafe.wordOf])
      refine ⟨BitVec.ofNat 64 (Helpers.wordLen CG.toNat), hrw, ?_, ?_⟩
      · rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hwl.1
      · rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hwl.2
    refine ⟨Bloom.mi_frame hMI' (fun g => by simp only [setKvarHOLFinite, setVarHOLFinite]; rw [hg]; rfl)
      (fun a ha => ?_), w, hw1, hw9, by simp only [setKvarHOLFinite, setVarHOLFinite]; rw [hl']; rfl⟩
    apply hmo
    rintro ⟨D, W, hD, hW, h8, h1', h2'⟩
    simp [argW, MemSafe.wordOf] at hD hW; subst hD hW
    exact ha ⟨by omega, by omega⟩
  -- p = p + w
  refine Inv.costP_seq (R := fun t => ∃ w : BitVec 64, 1 ≤ w.toNat ∧ w.toNat ≤ 9 ∧ MI s p0 t ∧ t.locals =
      (((t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
        (Aw.pN, .val (.word (P + BitVec.ofNat 64 1)))).update (nm "w", .val (.word w))).update
          (Aw.pN, .val (.word (P + BitVec.ofNat 64 1 + w))))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun t _ ⟨hMI', w, hw1, hw9, hl'⟩ v' hv' _ _ => ?_
    have hp' : t.locals.lookup Aw.pN = some (.val (.word (P + BitVec.ofNat 64 1))) := by
      rw [hl', Bloom.lk_upd_ne (by decide)]; exact lookup_update_self _ _ _
    have hw' : t.locals.lookup (nm "w") = some (.val (.word w)) := by rw [hl']; exact lookup_update_self _ _ _
    rw [ev_add2 (ev_lw hp') (ev_lw hw')] at hv'; cases hv'
    exact ⟨w, hw1, hw9, Bloom.mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  intro t ht ⟨w, hw1, hw9, hMI', hl'⟩ hg2
  have hP2tn : (P + BitVec.ofNat 64 1 + w).toNat = B + 11 + w.toNat := by
    rw [BitVec.toNat_add, hP1]; omega
  refine erBloom_costP_fast hR (P1 := P + BitVec.ofNat 64 1 + w) (B := B) ?_ (lookup_update_self _ _ _)
    (by omega) (by omega) hB0 hBE t ht ⟨hMI', hl'⟩ hg2
  rw [Bloom.lk_upd_ne (by decide), Bloom.lk_upd_ne (by decide), Bloom.lk_upd_ne (by decide), Bloom.lk_upd_ne (by decide)]
  exact hlg

theorem rcpt_body_costP_fast {s : St σ} {Lg CG ks kp : BitVec 64} {p0 : Ptrs} (hR : REnv s Lg ks kp p0)
    (hlg : s.locals.lookup Aw.logsN = some (.val (.word Lg)))
    (hcg : s.locals.lookup Aw.cgN = some (.val (.word CG))) :
    Inv.CostP σ guestCtx (fun t => t = s) Aw.erBody rcptPriceFast := by
  have hcL : CalleeCost σ guestCtx (nm "logs_encoded_bound") M6.PtCFast.bLebFast :=
    M6.PtCFast.logs_encoded_bound_cost_fast
  have hMI0 : MI s p0 s := ⟨fun _ _ => rfl, fun _ _ => rfl, p0, hR.ptrs, hR.ord, Nat.le_refl _⟩
  have hS : Sk s.memory Lg (lgN s.memory Lg) ≤ 2 ^ 56 :=
    sk_small hR.bnd.2 (fun i hi => lgWb_le _ _ _ (hR.bnd.1 i hi).1 (hR.bnd.1 i hi).2) (Nat.le_refl _)
  have hhe : MemSafe.heapEnd < 2 ^ 40 := by decide
  unfold Aw.erBody rcptPriceFast
  refine Spec.Mpt.costP_decCall hcL (funSpec_bound guestCtx_code)
    fun s1 _ hs1 vs1 hvs1 c1 v1 st1 hR1 _ => ?_
  subst s1
  rw [evs_cons (ev_lw hlg) evs_nil] at hvs1; cases hvs1
  obtain ⟨hg1, hm1, hv1⟩ := hR1 (by simp [Good]) Lg (by simp [argW, MemSafe.wordOf]) hR.bnd
  have hv1' := hv1 v1 rfl
  have e1 : (callEntryStateHOLFinite s c1).memory = s.memory := rfl
  rw [e1] at hv1'; subst hv1'
  have hMI1 : MI s p0 st1 := Bloom.mi_eq hMI0 hg1 hm1
  refine Spec.Mpt.costP_decCall Bloom.hcA (MemSafe.allocSpec_alloc guestCtx_code)
    fun s2 _ hs2 vs2 hvs2 c2 v2 st2 hR2 _ => ?_
  subst s2
  rw [evs_cons (ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 400)) evs_nil] at hvs2; cases hvs2
  have hn : (BitVec.ofNat 64 (16 + Sk s.memory Lg (lgN s.memory Lg)) + BitVec.ofNat 64 400).toNat =
      416 + Sk s.memory Lg (lgN s.memory Lg) := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat]; omega
  obtain ⟨hMI2, B, p1, rfl, hB8, hB0, hp1, hord1, hp10, hB1⟩ :=
    Bloom.mi_alloc (Bloom.mi_eq hMI1 rfl rfl) (by omega) (Bloom.allocPost hR2)
  rw [hn] at hB1
  have hpe := hord1.2.1
  refine Inv.costP_dec fun t3 _ ht3 v3 hv3 _ => ?_
  subst t3; rw [ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 1)] at hv3; cases hv3
  refine Inv.costP_dec fun t4 _ ht4 v4 hv4 _ => ?_
  subst t4; rw [ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 9)] at hv4; cases hv4
  refine Inv.costP_dec fun t5 _ ht5 v5 hv5 _ => ?_
  subst t5; rw [ev_cw] at hv5; cases hv5
  have hP : (B + BitVec.ofNat 64 1 + BitVec.ofNat 64 9).toNat = B.toNat + 10 := by
    rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat]; omega
  exact mid_costP_fast hR (Bloom.mi_eq hMI2 rfl rfl)
    (by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _) hP hB8 hB0 (by omega)
    (by simp (config := { decide := true }) only [setVarHOLFinite, lookup_update_ne, ne_eq, not_false_eq_true]
        exact hlg)
    (by simp (config := { decide := true }) only [setVarHOLFinite, lookup_update_ne, ne_eq, not_false_eq_true]
        exact hcg)

theorem rcpt_costP_fast : Inv.CalleeCostP σ guestCtx (nm "encode_receipt") Bloom.RPre rcptPriceFast := by
  intro vs bd callee rs hl s hs ⟨hloc, Γ, h0, p, Lg, hG, hp, hh0, harg, hLK⟩
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, B0, C0, D0, rfl, hA', hB', hC', hD', hla, hlb, hlc, hld⟩ :=
    MemSafe.Bn.lookupCode_four code_encode_receipt (by decide) hl
  obtain ⟨CG, rfl⟩ := val_of_shapeEq_one hC'
  obtain ⟨Lg', rfl⟩ := val_of_shapeEq_one hD'
  simp only [argW, MemSafe.wordOf, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at harg
  subst harg
  obtain ⟨ks, kp, hRE⟩ := Bloom.renv_of hG hp hh0 hLK
  exact rcpt_body_costP_fast hRE (by rw [hloc]; exact hld) (by rw [hloc]; exact hlc) s hs rfl

#eval ("elPriceFast", elPriceFast)
#eval ("rcptPriceFast", rcptPriceFast)
#print axioms encode_logs_costP_fast
#print axioms rcpt_costP_fast

end InitECandidate.Solver.Tight2
