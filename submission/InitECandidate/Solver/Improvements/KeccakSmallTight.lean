import InitECandidate.Solver.Improvements.ShortZeroCost
import InitECandidate.Solver.Improvements.ShortCopyCost
import InitECandidate.Solver.AuthorizationWork.KeccakBlock
import InitECandidate.Solver.Spec.Mpt.Leaves.FinCode

/-! With at most 32 input bytes Keccak skips its full-block loop. Price the
two literal buffer fills, the remainder copy and the one final absorption. -/

set_option autoImplicit false
set_option maxRecDepth 1024
set_option maxHeartbeats 200000

namespace KeccakSmallTight
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves

variable {σ : Type}

abbrev State := PanSemStateFiniteExact 64 σ

private def HasWord (name : MlS) (n : BitVec 64) (s : State (σ := σ)) : Prop :=
  s.locals.lookup name = some (.val (.word n))

private theorem word_kept {n : BitVec 64} {name : MlS} {p : ProgHOL 64}
    (hp : Keeps σ name p) :
    Hoare σ guestCtx (HasWord name n) p (fun r t => r = none → HasWord name n t) :=
  fun s _ hl _ h => (hp s (Or.inl h)).trans hl

private theorem keep_set {n : BitVec 64} {name x : MlS} (hne : x ≠ name)
    {s : State (σ := σ)} (h : HasWord name n s) (v : ValueHOL 64) :
    HasWord name n (setVarHOLFinite x v s) :=
  (lk_set_ne _ _ hne).trans h

private theorem fill_cost {d : ExpHOL 64} {k : Nat} (hk : k ≤ 256) :
    Cost σ guestCtx (callD (nm "memzero") [d,cw k]) 1025 := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD ShortZeroCost.calleeCost ?_
  intro s _ _ vs hv _
  obtain ⟨v,_,rfl,_,h⟩ := evs_cons_inv hv
  rw [evs_cons (ev_cw s k) evs_nil] at h
  cases h
  refine ⟨v,BitVec.ofNat 64 k,rfl,?_⟩
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  exact hk

private theorem copy_cost {P : State (σ := σ) → Prop} {d src len : ExpHOL 64}
    (hLength : ∀ s, P s → ∃ n : BitVec 64, ev s len = some (.val (.word n)) ∧ n.toNat ≤ 32) :
    Inv.CostP σ guestCtx P (callD (nm "memcpy") [d,src,len]) 129 := by
  refine Inv.costP_callD ShortCopyCost.calleeCost ?_
  intro s _ hp vs hv _
  obtain ⟨n,hlen,hcap⟩ := hLength s hp
  obtain ⟨v,_,rfl,_,h1⟩ := evs_cons_inv hv
  obtain ⟨w,_,rfl,_,h2⟩ := evs_cons_inv h1
  rw [evs_cons hlen evs_nil] at h2
  cases h2
  exact ⟨v,w,n,rfl,hcap⟩

private theorem output_cost : Cost σ guestCtx kOutIte 129 := by
  unfold kOutIte
  have hCopy : Cost σ guestCtx (callD (nm "memcpy") [lv (nm "out"), lv (nm "stp"), cw 32]) 129 :=
    Inv.cost_of_costP_true (copy_cost (fun s _ => ⟨32, ev_cw s 32, by decide⟩))
  exact cost_ite (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_store _ _)))) hCopy

private theorem absorb_cost :
    Cost σ guestCtx (callD (nm "keccak_absorb_block") [lv (nm "stp"), gv (nm "keccak_pad")]) 162 :=
  cost_call (Bh := 0) KeccakBlock.calleeCost (by intro _ _ _ _ h; cases h)

private theorem tail_cost {n : BitVec 64} (hn : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (HasWord (nm "rem") n) kTail 1445 := by
  unfold kTail
  have hFill : Cost σ guestCtx (callD (nm "memzero") [gv (nm "keccak_pad"), cw 136]) 1025 :=
    fill_cost (k := 136) (by decide)
  have hKeep : Keeps σ (nm "rem") (callD (nm "memzero") [gv (nm "keccak_pad"), cw 136]) :=
    keepsB_sound _ _ (by decide)
  refine Inv.costP_seq (Ba := 1025) (Bb := 420) (Inv.costP_of_cost hFill) (word_kept hKeep) ?_
  refine Inv.costP_seq (Ba := 129) (Bb := 291) (R := fun _ => True) (copy_cost (fun s h => ⟨n, ev_lw h, hn⟩))
    (fun _ _ _ _ _ => trivial) ?_
  exact Inv.costP_of_cost (cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _)
    (cost_seq absorb_cost (cost_seq output_cost (cost_return _)))))

private def AtStart (n : BitVec 64) (s : State (σ := σ)) : Prop :=
  HasWord (nm "n") n s ∧ HasWord (nm "i") 0 s

private theorem guard_false {s : State (σ := σ)} {n : BitVec 64} (hn : n.toNat ≤ 32)
    (hs : AtStart n s) : ev s kCond = some (.val (.word 0)) := by
  have hc : wordCmpHOL .notLower n (BitVec.ofNat 64 136) = false := by
    simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def]
    change n.toNat < 136
    omega
  unfold kCond
  rw [ev_cmp (ev_lw hs.1) (ev_add2 (ev_lw hs.2) (ev_cw s 136))]
  rw [show (0 : BitVec 64) + BitVec.ofNat 64 136 = BitVec.ofNat 64 136 from rfl, hc]
  all_goals rfl

private theorem skip_blocks {s : State (σ := σ)} {n : BitVec 64}
    (hn : n.toNat ≤ 32) (hs : AtStart n s) :
    evaluateHOLFiniteState s (.while kCond kLoopBody) = (none, s) := by
  have h := guard_false hn hs
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp only [ev] at h
  simp [h]

private theorem padding_cost {n : BitVec 64} (hn : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (AtStart n)
      (.dec (nm "rem") .one (.op .sub [lv (nm "n"), lv (nm "i")]) kTail) 1445 := by
  refine Inv.costP_dec fun s _ hs v hv _ => ?_
  have h : ev s (.op .sub [lv (nm "n"), lv (nm "i")]) = some (.val (.word n)) := by
    have he := ev_sub2 (ev_lw hs.1) (ev_lw hs.2)
    exact (BitVec.sub_zero n) ▸ he
  rw [h] at hv
  cases hv
  exact (tail_cost hn).pre fun t _ ht => ht ▸ lk_set_self _ _ _

private theorem small_body {n : BitVec 64} (hn : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (HasWord (nm "n") n) kBody 2470 := by
  unfold kBody
  refine Inv.costP_dec fun s _ hs v _ _ => ?_
  have hFill : Cost σ guestCtx (callD (nm "memzero") [lv (nm "stp"), cw 200]) 1025 :=
    fill_cost (k := 200) (by decide)
  have hKeep : Keeps σ (nm "n") (callD (nm "memzero") [lv (nm "stp"), cw 200]) :=
    keepsB_sound _ _ (by decide)
  refine Inv.CostP.pre (P := HasWord (nm "n") n)
    (Inv.costP_seq (Ba := 1025) (Bb := 1445) (Inv.costP_of_cost hFill) (word_kept hKeep) ?_) ?_
  · refine Inv.costP_dec fun t _ hl w hw _ => ?_
    rw [ev_cw] at hw
    cases hw
    refine Inv.CostP.pre (P := AtStart n)
      (Inv.costP_seq (Ba := 0) ?_ ?_ (padding_cost hn)) ?_
    · intro q _ hq _
      rw [skip_blocks hn hq]
      simp
    · intro q _ hq _ _
      rw [skip_blocks hn hq]
      exact hq
    · intro q _ hq
      subst q
      exact ⟨keep_set (by decide) hl _, lk_set_self _ _ _⟩
  · intro t _ ht
    subst t
    exact keep_set (by decide) hs v

def ShortInputs (inputs : List (ValueHOL 64)) (_ : State (σ := σ)) : Prop :=
  ∃ p out : ValueHOL 64, ∃ n : BitVec 64, inputs = [p,.val (.word n),out] ∧ n.toNat ≤ 32

theorem callee_cost :
    Inv.CalleeCostP σ guestCtx (nm "keccak256") ShortInputs 2470 := by
  intro vs body callee rs lookup s hs ⟨hLoc, p, out, n, hArgs, hn⟩ hg
  subst vs
  rw [guestCtx_code] at lookup
  obtain ⟨rfl,_,_,bind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_keccak256 lookup
  exact small_body hn s hs (by rw [HasWord, hLoc]; exact (bind 1 (by decide) (by simp)).1) hg

/-- A call with a literal length at most 32 satisfies the short-input precondition. -/
theorem call_cost {src dst : ExpHOL 64} {n : Nat} (hn : n ≤ 32) :
    Cost σ guestCtx (callD (nm "keccak256") [src, cw n, dst]) 2471 := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD callee_cost ?_
  intro s _ _ vs hvs _
  obtain ⟨a, b, c, rfl, _, hb, _⟩ := evs_three_inv' hvs
  rw [ev_cw] at hb
  cases hb
  refine ⟨a, c, BitVec.ofNat 64 n, rfl, ?_⟩
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  exact hn

#print axioms callee_cost
#print axioms call_cost
end KeccakSmallTight
