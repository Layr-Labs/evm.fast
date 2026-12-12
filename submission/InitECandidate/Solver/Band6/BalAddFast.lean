import InitECandidate.Solver.Band6.UpsertFast
import InitECandidate.Solver.MemSafe.Bal.Balance
import InitECandidate.Solver.MemSafe.Bal.NonceCode
import InitECandidate.Solver.MemSafe.Bal.CodeChange

/-!
# Fast bounds for `add_balance_change`, `add_nonce_change`, `add_code_change` (`Band6/BalAddFast.lean`)

Drops `bL1` in `Band6/UbC1.lean` from `5.54 × 10^19` (`3 × 2^64`) down to `~1.06 × 10^{12}`
(**`52 million ×`** drop!), eliminating the `0.229 × 10^{27}` account-loop term from `Band6.bUB`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.TxAl
open InitECandidate.Solver.Bnm

variable {σ : Type}

/-! ## Generic `lst_upsert_idx(l, k, idx)` for `1 ≤ k ≤ 4096` -/

abbrev bUpsertK (k : Nat) : Nat := ((2 ^ 35 + 8) / k + 2) * (0 + 1) + (1 + bLstPush + 0)

def UpsertPreK (k : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  vs[1]? = some (.val (.word (BitVec.ofNat 64 k)))

theorem upsertK_callee {k : Nat} (hk1 : 1 ≤ k) (hk2 : k ≤ 4096) :
    Inv.CalleeCostP σ guestCtx (nm "lst_upsert_idx") (UpsertPreK k) (bUpsertK k) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, -⟩ :=
    lookupCode_three code_upsert (by decide) (by decide) (by decide) hl
  unfold upsertBody bUpsertK
  have cPush : CalleeCost σ guestCtx (nm "lst_push") bLstPush :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  refine Inv.costP_dec fun s _ ⟨hloc, hpre⟩ _ _ _ => ?_
  simp only [UpsertPreK, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpre
  subst hpre
  refine Inv.costP_dec fun s1 _ hs1 _ _ _ => ?_
  subst hs1
  refine Inv.costP_dec fun s2 _ hs2 _ _ _ => ?_
  subst hs2
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_decCall cPush (cost_seq (cost_store _ _) (cost_return _))))
  refine Inv.CostP.pre (upsert_while_cost (k := k) hk1 hk2) ?_
  rintro t _ rfl
  rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]
  exact hB

/-! ## `add_balance_change` (`esz = 40`) -/

abbrev bAbcFast : Nat := 1 + bBalEnsure + (1 + bUpsert40 + 0)

theorem abc_cost_fast : CalleeCost σ guestCtx (nm "add_balance_change") bAbcFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen MemSafe.Bal.code_add_balance_change hl
  refine Inv.cost_of_costP_true ?_
  unfold MemSafe.Bal.bcBody bAbcFast
  have cEnsure : CalleeCost σ guestCtx (nm "bal_ensure_account") bBalEnsure :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  refine Band.costP_decCallT cEnsure fun _ _ _ _ _ => ?_
  refine Band.costP_decCall upsert40_callee ?_ (funSpec_true _) ?_
  · intro s _ _ vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv h1
    rw [ev_cw] at h2; cases h2
    rfl
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _))

/-! ## `add_code_change` (`esz = 24`) -/

abbrev bAccFast : Nat := 1 + bBalEnsure + (1 + bUpsertK 24 + 0)

theorem acc_cost_fast : CalleeCost σ guestCtx (nm "add_code_change") bAccFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen MemSafe.Bal.code_add_code_change hl
  refine Inv.cost_of_costP_true ?_
  unfold MemSafe.Bal.ccBody bAccFast
  have cEnsure : CalleeCost σ guestCtx (nm "bal_ensure_account") bBalEnsure :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  refine Band.costP_decCallT cEnsure fun _ _ _ _ _ => ?_
  refine Band.costP_decCall (upsertK_callee (k := 24) (by decide) (by decide)) ?_ (funSpec_true _) ?_
  · intro s _ _ vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv h1
    rw [ev_cw] at h2; cases h2
    rfl
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))

/-! ## `add_nonce_change` (inline stride-16 loop + `lst_push`) -/

private def ncLoopBody : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (.load .one MemSafe.Bal.ncEl) (lv (nm "idx")))
    (.seq (.ite (.cmp .lower (.load .one MemSafe.Bal.ncEl8) (lv (nm "new_nonce")))
      (.store MemSafe.Bal.ncEl8 (lv (nm "new_nonce"))) .skip) (.return (cw 0))) .skip)
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

private theorem nc_loop_hit {t : PanSemStateFiniteExact 64 σ} (ht : InCtx t guestCtx)
    (hc : Completes t ncLoopBody) :
    ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 16) := by
  unfold ncLoopBody at hc
  have hnc : NoCont σ (.ite (.cmp .equal (.load .one MemSafe.Bal.ncEl) (lv (nm "idx")))
      (.seq (.ite (.cmp .lower (.load .one MemSafe.Bal.ncEl8) (lv (nm "new_nonce")))
        (.store MemSafe.Bal.ncEl8 (lv (nm "new_nonce"))) .skip) (.return (cw 0))) .skip) :=
    noCont_ite (noCont_seq (noCont_ite (noCont_store _ _) noCont_skip) (noCont_return _)) noCont_skip
  have h1 := seq_completes hnc hc
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h1
  dsimp only at h1
  split at h1
  · rename_i w hce
    obtain ⟨w1, -, hw1, -, -⟩ := ev_cmp_inv hce
    obtain ⟨w0, hw, hm, -⟩ := ev_load_one hw1
    unfold MemSafe.Bal.ncEl at hw
    obtain ⟨R, y, hR, hy, hRy⟩ := Spec.Inv.ev_add2_inv hw
    cases hRy
    obtain ⟨I, E, hI, hE, hIE⟩ := Spec.Inv.ev_mul2_inv hy
    cases hIE
    rw [ev_cw] at hE; cases hE
    exact ⟨R, I, hR, hI, Or.inl (ht.2.1 ▸ hm)⟩
  · simp at h1

private theorem nc_while_cost :
    Cost σ guestCtx MemSafe.Bal.ncLoop (((2 ^ 35 + 8) / 16 + 2) * (0 + 1)) := by
  have hBody : Cost σ guestCtx ncLoopBody 0 := by
    unfold ncLoopBody
    exact (cost_seq (cost_ite (cost_seq (cost_ite (cost_store _ _) cost_skip) (cost_return _)) cost_skip)
      (cost_assign _ _ _)).mono (by omega)
  have hKeepP : keepsB (nm "p") ncLoopBody = true := by decide_cbv
  have hStepI : stepsB (nm "i") true ncLoopBody = true := by decide_cbv
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  let Lw := L + alignSlack 64
  let addr := AddrDec.strideAddr (σ := σ) (nm "p") (nm "i") 16
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < Lw then (Lw - 1 - (w - lo).toNat) / 16 + 1 else 0
    | none => 0
  have hLw : Lw ≤ 2 ^ 35 + 8 := by simp only [Lw]; rw [hsl]; omega
  apply Inv.cost_of_costP_true
  change Inv.CostP σ guestCtx (fun _ => True) (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) ncLoopBody) _
  refine Inv.CostP.mono (Inv.costP_while μ ((2 ^ 35 + 8) / 16 + 1) (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hBody) (fun _ _ _ _ _ => trivial) ?_ ?_) (le_refl _)
  · intro s _ _ _
    simp only [μ]; split
    · rename_i w _; split
      · rename_i hlt
        have : (Lw - 1 - (w - lo).toNat) / 16 ≤ (2 ^ 35 + 8) / 16 := Nat.div_le_div_right (by omega)
        omega
      · exact Nat.zero_le _
    · exact Nat.zero_le _
  · intro m s hs ⟨_, _, hm⟩ _ hcomp
    obtain ⟨R, I, hR, hI, hhit⟩ := nc_loop_hit hs hcomp
    have hw0 : addr s = some (R + I * BitVec.ofNat 64 16) := by
      unfold addr AddrDec.strideAddr wordLocal; rw [hR, hI]
    have hoff := hit_offset hdom hLs hhit
    have hI' := stepsB_sound (σ := σ) (nm "i") true ncLoopBody hStepI s I hI hcomp
    have hR' := keepsB_sound (σ := σ) (nm "p") ncLoopBody hKeepP s
      (by rcases hcomp with h | h <;> simp [LoopExit, h])
    have hw1 : addr (evaluateHOLFiniteState s ncLoopBody).2 =
        some ((R + I * BitVec.ofNat 64 16) + BitVec.ofNat 64 16) := by
      unfold addr AddrDec.strideAddr wordLocal
      rw [hR', hR, hI']; simp only [stepFun, if_true]
      congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; congr 2
    rw [← hm]; simp only [μ, hw0, hw1]; rw [if_pos hoff]
    set w := R + I * BitVec.ofNat 64 16
    have e : w + BitVec.ofNat 64 16 - lo = (w - lo) + BitVec.ofNat 64 16 := by bv_omega
    have hadd_lt : (w - lo).toNat + 16 < 2 ^ 64 := by unfold addrStepMax at hL; omega
    have htoNat : (w + BitVec.ofNat 64 16 - lo).toNat = (w - lo).toNat + 16 := by
      rw [e, BitVec.toNat_add]; simp only [BitVec.toNat_ofNat]; omega
    split
    · rename_i hlt
      rw [htoNat] at hlt ⊢
      have hge : 16 ≤ Lw - 1 - (w - lo).toNat := by omega
      have hsub : Lw - 1 - ((w - lo).toNat + 16) = (Lw - 1 - (w - lo).toNat) - 16 := by omega
      rw [hsub]
      have h1 : ((Lw - 1 - (w - lo).toNat) - 16 + 16) / 16 =
          ((Lw - 1 - (w - lo).toNat) - 16) / 16 + 1 := Nat.add_div_right _ (by omega)
      rw [Nat.sub_add_cancel hge] at h1
      omega
    · exact Nat.succ_pos _

abbrev bAncFast : Nat := 1 + bBalEnsure + (((2 ^ 35 + 8) / 16 + 2) * (0 + 1) + (1 + bLstPush + 0))

theorem anc_cost_fast : CalleeCost σ guestCtx (nm "add_nonce_change") bAncFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen MemSafe.Bal.code_add_nonce_change hl
  have cEnsure : CalleeCost σ guestCtx (nm "bal_ensure_account") bBalEnsure :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  have cPush : CalleeCost σ guestCtx (nm "lst_push") bLstPush :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  unfold MemSafe.Bal.ncBody MemSafe.Bal.ncRest MemSafe.Bal.ncTail bAncFast
  exact cost_decCall cEnsure
    (cost_dec (cost_dec (cost_dec (cost_dec (cost_seq nc_while_cost
      (cost_decCall cPush (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))))))))

#eval ("bAbcFast", bAbcFast)
#eval ("bAncFast", bAncFast)
#eval ("bAccFast", bAccFast)

end InitECandidate.Solver.Band6

#print axioms InitECandidate.Solver.Band6.abc_cost_fast
#print axioms InitECandidate.Solver.Band6.anc_cost_fast
#print axioms InitECandidate.Solver.Band6.acc_cost_fast
