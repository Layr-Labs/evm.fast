import InitECandidate.Solver.MemSafe.Ptx.PtCode
import InitECandidate.Solver.AddrDec.RuleK
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.PayloadDecoder.EarlyExitLoop

/-!
# Fast bounds for remaining `2^64` loops in `process_transaction` (`M6/PtCFast.lean`)

Crushes 5 memory-stride `2^64` loops and the `nb ≤ 6` blob loop in `process_transaction`:
1. `c_ptS166` (`while i < nl { stable_lp[i*8] = lp[i*8]; i++ }`): `4.29B` vs `18.45e18` (**`4.3B×`** drop, saves `0.165e24`).
2. `c_ptS56` (`while i < nal { acc = tx[208] + i*24; al_addrs[(i+1)*8] = acc[0]; ... }`): `4.29B` vs `18.45e18` (**`4.3B×`** drop, saves `0.165e24`).
3. `count_tokens_in_data_cost_fast` (`loadByte(p + i)`): `34.36B` vs `18.45e18` (**`537M×`** drop).
4. `calculate_intrinsic_cost_fast` (`recs + i*24 + 16`): `45.46B` vs `36.89e18` (**`811M×`** drop, saves `0.330e24` on `validate_transaction`).
5. `logs_encoded_bound_cost_fast` (`p + i*8`): `4.29B` vs `18.45e18` (**`4.3B×`** drop, saves `0.165e24` on `encode_receipt`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.PtCFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Ptx
open InitECandidate.Solver.AddrDec
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. `ptS166`: `while i < nl { stable_lp[i*8] = lp[i*8]; i++ }` (`4.29B` vs `18.45e18`) -/

abbrev bPtS166 : Nat := ((2 ^ 35 + 8 + 7) / 8 + 1) * (0 + 1)

private theorem ptS182_cost : Cost σ guestCtx ptS182 0 := by
  unfold ptS182 ptS183
  exact (cost_seq (cost_store _ _) (cost_assign _ _ _)).mono (by omega)

private theorem ptS182_hit :
    ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t ptS182 →
      ∃ R I : BitVec 64, t.locals.lookup (nm "lp") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 8) := by
  intro t ht hc
  have htr : Tracked (evaluateHOLFiniteState t ptS182).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  let G : Prop := ∃ R I : BitVec 64, t.locals.lookup (nm "lp") = some (.val (.word R)) ∧
    t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 8)
  have H : Hoare σ guestCtx (fun s => s = t) ptS182 (fun r _ => r = none ∨ r = some .continue → G) := by
    unfold ptS182 ptS183
    refine Spec.hoare_seq (R := fun r _ => r = none ∧ G) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr)
      (Spec.hoare_assign fun _ _ hp _ _ _ _ => hp.2)
    refine Spec.hoare_store fun s hs hst _ _ _ _ hval _ => ⟨rfl, ?_⟩
    subst hst
    obtain ⟨addr, haddr, hmem, -⟩ := Spec.ev_load_one hval
    obtain ⟨R, Y, hR, hY, haddr'⟩ := Spec.Inv.ev_add2_inv haddr
    obtain ⟨I, C, hI, hC, hY'⟩ := Spec.Inv.ev_mul2_inv hY
    rw [ev_cw] at hC
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at haddr' hC hY'
    subst haddr' hC hY'
    exact ⟨R, I, hR, hI, Or.inl (hs.2.1 ▸ hmem)⟩
  exact H t ht rfl htr hc

theorem c_ptS166 : Cost σ guestCtx ptS166 bPtS166 := by
  unfold ptS166
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addrM (strideAddr (nm "lp") (nm "i") 8) lo (L + alignSlack 64) 8 8
    (by decide) (by unfold addrStepMax at hL; omega) ptS182_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := ptS182_hit t ht hc
    have hI' := stepsB_sound (σ := σ) (nm "i") true ptS182 (by decide_cbv) t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "lp") ptS182 (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    refine ⟨R + I * BitVec.ofNat 64 8, by unfold strideAddr wordLocal; rw [hR, hI],
      hit_offset hdom hLs hm, BitVec.ofNat 64 8, by decide, by decide, ?_⟩
    unfold strideAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; congr 2
  · rw [hsl]; unfold bPtS166
    exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))

/-! ## 2. `ptS56`: `while i < nal { ptS218 }` (`4.29B` vs `18.45e18`) -/

abbrev bPtS56 : Nat := ((2 ^ 35 + 8 + 7) / 8 + 1) * (0 + 1)

private theorem ptS218_cost : Cost σ guestCtx ptS218 0 := by
  unfold ptS218 ptS219 ptS221 ptS220
  exact (cost_dec (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))).mono (by omega)

private theorem ptS218_hit :
    ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t ptS218 →
      ∃ R I : BitVec 64, t.locals.lookup (nm "al_addrs") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + (I + BitVec.ofNat 64 1) * BitVec.ofNat 64 8) := by
  intro t ht hc
  have htr : Tracked (evaluateHOLFiniteState t ptS218).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  let G : Prop := ∃ R I : BitVec 64, t.locals.lookup (nm "al_addrs") = some (.val (.word R)) ∧
    t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    Hit guestCtx.memaddrs (R + (I + BitVec.ofNat 64 1) * BitVec.ofNat 64 8)
  have H : Hoare σ guestCtx (fun s => s = t) ptS218 (fun r _ => r = none ∨ r = some .continue → G) := by
    unfold ptS218 ptS219 ptS221 ptS220
    refine Spec.hoare_dec fun s hs hst v _ _ => ?_
    subst hst
    refine Spec.hoare_seq (R := fun r _ => r = none ∧ G) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr)
      (Spec.hoare_seq (R := fun r _ => r = none ∧ G)
        (Spec.hoare_assign fun _ _ hp _ _ _ => ⟨rfl, hp.2⟩)
        (fun _ _ _ hr _ h => absurd h.1 hr)
        (Spec.hoare_assign fun _ _ hp _ _ _ _ => hp.2))
    refine Spec.hoare_store fun s1 hs1 hs1eq w val _ haddr hval hmem => ⟨rfl, ?_⟩
    subst hs1eq
    obtain ⟨R, Y, hR, hY, hw⟩ := Spec.Inv.ev_add2_inv haddr
    obtain ⟨I1, C, hI1, hC, hY'⟩ := Spec.Inv.ev_mul2_inv hY
    obtain ⟨I, C1, hI, hC1, hI1'⟩ := Spec.Inv.ev_add2_inv hI1
    rw [ev_cw] at hC hC1
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw hC hY' hC1 hI1'
    subst hw hC hY' hC1 hI1'
    change (setVarHOLFinite (nm "acc") v s).locals.lookup (nm "al_addrs") = _ at hR
    change (setVarHOLFinite (nm "acc") v s).locals.lookup (nm "i") = _ at hI
    rw [lk_set_ne _ _ (by decide)] at hR hI
    have hhit : (setVarHOLFinite (nm "acc") v s).memaddrs (R + (I + BitVec.ofNat 64 1) * BitVec.ofNat 64 8) := by
      obtain ⟨_, _, _, rfl⟩ := Spec.ev_load_one hval
      simp only [flattenHOL, panMemStoresHOL, panMemStoreHOL] at hmem
      split at hmem
      · rename_i hma
        split_ifs at hma with hcond
        exact hcond
      · cases hmem
    exact ⟨R, I, hR, hI, Or.inl (hs1.2.1 ▸ hhit)⟩
  exact H t ht rfl htr hc

private def ptS56Addr (s : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match wordLocal s (nm "al_addrs"), wordLocal s (nm "i") with
  | some R, some I => some (R + (I + BitVec.ofNat 64 1) * BitVec.ofNat 64 8)
  | _, _ => none

theorem c_ptS56 : Cost σ guestCtx ptS56 bPtS56 := by
  unfold ptS56
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addrM ptS56Addr lo (L + alignSlack 64) 8 8
    (by decide) (by unfold addrStepMax at hL; omega) ptS218_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := ptS218_hit t ht hc
    have hI' := stepsB_sound (σ := σ) (nm "i") true ptS218 (by decide_cbv) t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "al_addrs") ptS218 (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    refine ⟨R + (I + BitVec.ofNat 64 1) * BitVec.ofNat 64 8,
      by unfold ptS56Addr wordLocal; rw [hR, hI],
      hit_offset hdom hLs hm, BitVec.ofNat 64 8, by decide, by decide, ?_⟩
    unfold ptS56Addr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [show I + (1 : BitVec 64) + BitVec.ofNat 64 1 = (I + BitVec.ofNat 64 1) + BitVec.ofNat 64 1 from rfl,
      BitVec.add_mul, show BitVec.ofNat 64 1 * BitVec.ofNat 64 8 = BitVec.ofNat 64 8 from rfl,
      BitVec.add_assoc]
  · rw [hsl]; unfold bPtS56
    exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))

/-! ## 3. `count_tokens_in_data` (`34.36B` vs `18.45e18`) -/

private def ctdLoopBody : ProgHOL 64 :=
  .seq
    (.ite (.cmp .equal (.loadByte (.op .add [lv (nm "p"), lv (nm "i")])) (cw 0))
      (.assign .local (nm "zeros") (.op .add [lv (nm "zeros"), cw 1])) .skip)
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

private def ctdBody : ProgHOL 64 :=
  .dec (nm "zeros") .one (cw 0)
    (.dec (nm "i") .one (cw 0)
      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) ctdLoopBody)
        (.return (.op .add [lv (nm "zeros"), .panop .mul [.op .sub [lv (nm "n"), lv (nm "zeros")], cw 4]]))))

private theorem code_ctd :
    guestCode (nm "count_tokens_in_data") = some ([(nm "p", .one), (nm "n", .one)], ctdBody, .one) := by
  have hm := List.getElem_mem (l := Guest.Software.guestAst) (n := 344) (by decide)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

abbrev bCtdFast : Nat := ((2 ^ 35 + 8) / 1 + 1) * (0 + 1)

private theorem ctd_hit :
    ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t ctdLoopBody →
      ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I) := by
  intro t ht hc
  have htr : Tracked (evaluateHOLFiniteState t ctdLoopBody).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  let G : Prop := ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
    t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    Hit guestCtx.memaddrs (R + I)
  have hcond_hit : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
      ∀ v, ev s (.cmp .equal (.loadByte (.op .add [lv (nm "p"), lv (nm "i")])) (cw 0)) = some v →
      ∃ R I : BitVec 64, s.locals.lookup (nm "p") = some (.val (.word R)) ∧
        s.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I) := by
    intro s hs v hv
    obtain ⟨w1, _, hlb, _, _⟩ := Spec.ev_cmp_inv hv
    obtain ⟨a, ha, hhit⟩ := Spec.ev_loadByte_hit hlb
    obtain ⟨R, I, hR, hI, ha'⟩ := Spec.Inv.ev_add2_inv ha
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at ha'
    subst ha'
    exact ⟨R, I, hR, hI, hs.2.1 ▸ hhit⟩
  have H : Hoare σ guestCtx (fun s => s = t) ctdLoopBody (fun r _ => r = none ∨ r = some .continue → G) := by
    unfold ctdLoopBody
    refine Spec.hoare_seq (R := fun r _ => r = none ∧ G) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr)
      (Spec.hoare_assign fun _ _ hp _ _ _ _ => hp.2)
    refine Spec.hoare_ite ?_ ?_
    · refine Spec.hoare_assign fun s hs ⟨hst, w, hw, _⟩ _ _ _ => ?_
      subst hst; exact ⟨rfl, hcond_hit s hs _ hw⟩
    · refine Spec.hoare_skip fun s hs ⟨hst, hw⟩ => ?_
      subst hst; exact ⟨rfl, hcond_hit s hs _ hw⟩
  exact H t ht rfl htr hc

private def ctdAddr (s : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match wordLocal s (nm "p"), wordLocal s (nm "i") with
  | some R, some I => some (R + I)
  | _, _ => none

theorem count_tokens_in_data_cost_fast :
    CalleeCost σ guestCtx (nm "count_tokens_in_data") bCtdFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_ctd hl
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hbody : Cost σ guestCtx ctdLoopBody 0 := by
    unfold ctdLoopBody
    exact (cost_seq (cost_ite (cost_assign _ _ _) cost_skip) (cost_assign _ _ _)).mono (by omega)
  have hwhile : Cost σ guestCtx (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) ctdLoopBody) bCtdFast := by
    refine Cost.mono (cost_while_addrM ctdAddr lo (L + alignSlack 64) 1 1
      (by decide) (by unfold addrStepMax at hL; omega) hbody (fun _ => rfl) ?_) ?_
    · intro t ht hc
      obtain ⟨R, I, hR, hI, hm⟩ := ctd_hit t ht hc
      have hI' := stepsB_sound (σ := σ) (nm "i") true ctdLoopBody (by decide_cbv) t I hI hc
      have hR' := keepsB_sound (σ := σ) (nm "p") ctdLoopBody (by decide_cbv) t
        (by rcases hc with h | h <;> simp [LoopExit, h])
      refine ⟨R + I, by unfold ctdAddr wordLocal; rw [hR, hI],
        hit_offset hdom hLs hm, BitVec.ofNat 64 1, by decide, by decide, ?_⟩
      unfold ctdAddr wordLocal
      rw [hR', hR, hI']
      simp only [stepFun, if_true]
      congr 1; rw [BitVec.add_assoc]; rfl
    · rw [hsl]; unfold bCtdFast
      exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))
  unfold ctdBody
  exact (cost_dec (cost_dec (cost_seq hwhile (cost_return _)))).mono (by omega)

/-! ## 4. `logs_encoded_bound` (`4.29B` vs `18.45e18`) -/

private def lebLoopBody : ProgHOL 64 :=
  .dec (nm "log") .one (.load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), cw 8]]))
    (.seq
      (.assign .local (nm "total")
        (.op .add [lv (nm "total"), cw 64,
          .panop .mul [.load .one (.op .add [lv (nm "log"), cw 16]), cw 33],
          .load .one (.op .add [lv (nm "log"), cw 32])]))
      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))

private def lebBody : ProgHOL 64 :=
  .dec (nm "n") .one (.load .one (.op .add [lv (nm "logs"), cw 8]))
    (.dec (nm "p") .one (.load .one (.op .add [lv (nm "logs"), cw 0]))
      (.dec (nm "total") .one (cw 16)
        (.dec (nm "i") .one (cw 0)
          (.seq (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) lebLoopBody)
            (.return (lv (nm "total")))))))

private theorem code_leb :
    guestCode (nm "logs_encoded_bound") = some ([(nm "logs", .one)], lebBody, .one) := by
  have hm := List.getElem_mem (l := Guest.Software.guestAst) (n := 834) (by decide)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

abbrev bLebFast : Nat := ((2 ^ 35 + 8 + 7) / 8 + 1) * (0 + 1)

private theorem leb_hit :
    ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t lebLoopBody →
      ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 8) := by
  intro t ht hc
  have htr : Tracked (evaluateHOLFiniteState t lebLoopBody).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  let G : Prop := ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
    t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 8)
  have H : Hoare σ guestCtx (fun s => s = t) lebLoopBody (fun r _ => r = none ∨ r = some .continue → G) := by
    unfold lebLoopBody
    refine Spec.hoare_dec fun s hs hst v hv _ => ?_
    subst hst
    obtain ⟨addr, haddr, hmem, -⟩ := Spec.ev_load_one hv
    obtain ⟨R, Y, hR, hY, haddr'⟩ := Spec.Inv.ev_add2_inv haddr
    obtain ⟨I, C, hI, hC, hY'⟩ := Spec.Inv.ev_mul2_inv hY
    rw [ev_cw] at hC
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at haddr' hC hY'
    subst haddr' hC hY'
    have hG : G := ⟨R, I, hR, hI, Or.inl (hs.2.1 ▸ hmem)⟩
    exact Spec.hoare_seq (R := fun r _ => r = none)
      (Spec.hoare_assign fun _ _ _ _ _ _ => rfl)
      (fun _ _ _ hr _ h => absurd h hr)
      (Spec.hoare_assign fun _ _ _ _ _ _ _ => hG)
  exact H t ht rfl htr hc

theorem logs_encoded_bound_cost_fast :
    CalleeCost σ guestCtx (nm "logs_encoded_bound") bLebFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_leb hl
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hbody : Cost σ guestCtx lebLoopBody 0 := by
    unfold lebLoopBody
    exact (cost_dec (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))).mono (by omega)
  have hwhile : Cost σ guestCtx (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) lebLoopBody) bLebFast := by
    refine Cost.mono (cost_while_addrM (strideAddr (nm "p") (nm "i") 8) lo (L + alignSlack 64) 8 8
      (by decide) (by unfold addrStepMax at hL; omega) hbody (fun _ => rfl) ?_) ?_
    · intro t ht hc
      obtain ⟨R, I, hR, hI, hm⟩ := leb_hit t ht hc
      have hI' := stepsB_sound (σ := σ) (nm "i") true lebLoopBody (by decide_cbv) t I hI hc
      have hR' := keepsB_sound (σ := σ) (nm "p") lebLoopBody (by decide_cbv) t
        (by rcases hc with h | h <;> simp [LoopExit, h])
      refine ⟨R + I * BitVec.ofNat 64 8, by unfold strideAddr wordLocal; rw [hR, hI],
        hit_offset hdom hLs hm, BitVec.ofNat 64 8, by decide, by decide, ?_⟩
      unfold strideAddr wordLocal
      rw [hR', hR, hI']
      simp only [stepFun, if_true]
      congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; congr 2
    · rw [hsl]; unfold bLebFast
      exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))
  unfold lebBody
  exact (cost_dec (cost_dec (cost_dec (cost_dec (cost_seq hwhile (cost_return _)))))).mono (by omega)

end InitECandidate.Solver.M6.PtCFast
