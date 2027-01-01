import InitECandidate.Solver.MemSafe.BalEnc.Bbl7
import InitECandidate.Solver.MemSafe.Rec.SplitVar
import InitECandidate.Solver.Improvements.FourthCapturedSignedLoop
import InitECandidate.Solver.Spec.Mpt.Fill.Cost
import InitECandidate.Solver.Walk.HFind23

/-! The first little-endian offset is a 32-bit quantity. Shifting it right
by two bounds the signed loop count independently of the caller's inputs. -/
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2.SplitFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Rec

variable {σ : Type}

theorem split_ret : FunRet σ guestCtx (nm "ssz_split_var_list")
    (fun _ v => ∃ a : ValueHOL 64, ∃ c : BitVec 64,
      v = .rStruct [a, .val (.word c)] ∧ c.toNat ≤ 1073741823) := by
  intro vs body callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_ssz_split_var_list] at hc
  cases hc
  have hfr := funRet_ssz_fail (σ := σ) guestCtx_code
  unfold svBody
  refine hoare_seq (R := fun r _ => ∀ v, r = some (.returned v) →
      ∃ a : ValueHOL 64, ∃ c : BitVec 64, v = .rStruct [a, .val (.word c)] ∧ c.toNat ≤ 1073741823)
    (hoare_ite (hoare_return ?_) (hoare_skip (fun _ _ _ _ h => by cases h)))
    (fun _ _ _ _ _ h => h) ?_
  · intro s _ _ v hv w hw
    cases hw
    rw [ev_rstruct (evs_cons (ev_cw s 0) (evs_cons (ev_cw s 0) evs_nil))] at hv
    cases hv
    exact ⟨_, 0, rfl, by decide⟩
  refine hoare_guard_seq hfr (hoare_dec fun s _ _ v hv _ => ?_)
  obtain ⟨F, rfl, hf⟩ := ev_le32 hv
  refine hoare_guard_seq hfr (hoare_dec fun s' _ hs v' hv' _ => ?_)
  have hF : s'.locals.lookup (nm "first") = some (.val (.word F)) := by
    rw [hs.1, lk_set_self]
  rw [ev_shift (ev_lw hF) (ev_cw _ 2)] at hv'
  have h2 : (BitVec.ofNat 64 2).toNat = 2 := rfl
  rw [h2] at hv'
  simp only [Flapjack.wordShiftHOL] at hv'
  rw [if_neg (by omega)] at hv'
  cases hv'
  set C := F >>> (2 : Nat)
  have hC : C.toNat ≤ 1073741823 := by unfold C; rw [lsr2_toNat]; omega
  refine hoare_guard_seq hfr (hoare_decCall (funRet_true _) fun u _ hu _ _ a _ _ => ?_)
  refine hoare_dec fun t _ ht z _ _ => ?_
  refine hoare_dec fun t' _ ht' y _ _ => ?_
  have hct : t.locals.lookup (nm "count") = some (.val (.word C)) := by
    rw [ht, lookup_update_ne _ _ (by decide), hu.1, lk_set_self]
  refine hoare_seq (R := fun r t =>
    (r = none → t.locals.lookup (nm "count") = some (.val (.word C))) ∧
    (∀ v, r ≠ some (.returned v))) ?_ (fun r _ _ _ _ h v hv => absurd hv (h.2 v)) ?_
  · intro q hctx hq _
    constructor
    · intro hr
      rw [keepsB_sound (nm "count") (.while svCond svLoopBody) (by decide_cbv) q (Or.inl hr)]
      rw [hq, lk_set_ne _ _ (by decide), ht', lk_set_ne _ _ (by decide), hct]
    · intro x hx
      exact MemSafe.BalEnc.noret_sound (.while svCond svLoopBody) (by decide_cbv) q hctx trivial
        (by rw [hx]; simp [Good]) x hx
  refine hoare_seq (R := fun r t => r = none ∧ t.locals.lookup (nm "count") = some (.val (.word C)))
    (hoare_store (fun _ _ h _ _ _ _ _ _ => ⟨rfl, h.1 rfl⟩)) (fun _ _ _ hn _ h => absurd h.1 hn)
    (hoare_return ?_)
  intro q _ hp v hv w hw
  cases hw
  obtain ⟨ws, rfl, hs⟩ := ev_rstruct_inv hv
  obtain ⟨a, tail, rfl, _, htail⟩ := evs_cons_inv hs
  rw [evs_cons (ev_lw hp.2) evs_nil] at htail
  cases htail
  exact ⟨a, C, rfl, hC⟩
end InitECandidate.Solver.Tight2.SplitFast
#print axioms InitECandidate.Solver.Tight2.SplitFast.split_ret
