import InitECandidate.Solver.Copy.Stride
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.Spec.Mpt.Leaves.Common

/-!
# The byte tail of `memcpy` / `memzero`: at most 7 iterations

After `while i + 8 <=+ n { … i = i + 8 }` exits, `i + 8 >+ n` (mod `2^64`), so `n - i ≤ 7`; the tail
`while i <+ n { … i = i + 1 }` then makes at most 7 iterations (`tail_cost`). With the strided word loops of
`Copy/Stride`, `memcpy` and `memzero` cost `⌈L/32⌉ + 2⌈L/8⌉ + 7` ticks (`copyPriceT`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.CopyS
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type}

def NoBrk (σ : Type) (p : ProgHOL 64) : Prop :=
  ∀ s : PanSemStateFiniteExact 64 σ, (evaluateHOLFiniteState s p).1 ≠ some .break

macro "noBrkLeaf" : tactic => `(tactic| (
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  repeat' split
  all_goals simp_all [ofExact]))

theorem noBrk_store (a v : ExpHOL 64) : NoBrk σ (.store a v) := by noBrkLeaf
theorem noBrk_storeByte (a v : ExpHOL 64) : NoBrk σ (.storeByte a v) := by noBrkLeaf
theorem noBrk_assign (n : MlS) (e : ExpHOL 64) : NoBrk σ (.assign .local n e) := by noBrkLeaf

theorem noBrk_seq {a b : ProgHOL 64} (ha : NoBrk σ a) (hb : NoBrk σ b) : NoBrk σ (.seq a b) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  dsimp only
  cases h1 : (evaluateHOLFiniteState s a).1 with
  | none => exact hb _
  | some r => dsimp only; exact ha s

theorem noBrk_blk (K : Nat) : ∀ stores : List (SK × Nat × ExpHOL 64), NoBrk σ (blk dN iN K stores)
  | [] => noBrk_assign _ _
  | (k, c, e) :: rest => by
      refine noBrk_seq ?_ (noBrk_blk K rest)
      cases k
      · exact noBrk_store _ _
      · exact noBrk_storeByte _ _

/-- The exit of the 8-byte loop: the guard is false. -/
theorem l3_exit (stores : List (SK × Nat × ExpHOL 64)) :
    Hoare σ guestCtx (fun _ => True) (.while (geK nN iN 8) (blk dN iN 8 stores))
      (fun r t => r = none → ev t (geK nN iN 8) = some (.val (.word 0))) := by
  refine hoare_while (fun _ _ => trivial) ?_ (fun s _ _ h _ => h)
  intro s _ _ _
  refine ⟨fun _ => trivial, fun _ => trivial, fun h => absurd h (noBrk_blk 8 stores s), fun v h hn => ?_⟩
  rw [h] at hn; cases hn

/-- `n - i ≤ 7` with both locals words. -/
def TI (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ I N : BitVec 64, s.locals.lookup iN = some (.val (.word I)) ∧ s.locals.lookup nN = some (.val (.word N)) ∧
    N.toNat ≤ I.toNat + 7

theorem ti_of_exit {s : PanSemStateFiniteExact 64 σ} (h : ev s (geK nN iN 8) = some (.val (.word 0))) : TI s := by
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h
  rw [ev_lv] at hx
  obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.ev_add2_inv' hy
  rw [ev_lv] at ha
  rw [ev_cw] at hb
  cases hb
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
  subst hab
  refine ⟨a, x, ha, hx, ?_⟩
  have hlt : x.toNat < (a + 8#64).toNat := by simpa [wordCmpHOL, BitVec.lt_def] using hxy
  rw [BitVec.toNat_add, BitVec.toNat_ofNat] at hlt
  have := a.isLt; have := x.isLt
  omega

def tμ (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup iN, s.locals.lookup nN with
  | some (.val (.word I)), some (.val (.word N)) => N.toNat - I.toNat
  | _, _ => 0

theorem keeps_blk_n (K : Nat) : ∀ stores : List (SK × Nat × ExpHOL 64), Keeps σ nN (blk dN iN K stores)
  | [] => keeps_assign _ _ (Or.inr (by decide))
  | (k, c, e) :: rest => by
      refine keeps_seq ?_ (keeps_blk_n K rest)
      cases k
      · exact keeps_store _ _ _
      · exact keeps_storeByte _ _ _

theorem tail_cost (stores : List (SK × Nat × ExpHOL 64)) :
    Inv.CostP σ guestCtx TI (.while (ltN iN nN) (blk dN iN 1 stores)) (7 * (0 + 1)) := by
  have hkn : Keeps σ nN (blk dN iN 1 stores) := keeps_blk_n 1 stores
  refine AcceptedExactWhileCost.costP_while_exact tμ 7 (fun s h => h) (fun s => rfl)
    (Inv.costP_of_cost (block_zero stores)) ?_ ?_ ?_ ?_
  · intro s _ ⟨⟨I, N, hi, hn, hle⟩, hc⟩ _ hexit
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    have hlt := InitECandidate.Solver.Spec.lower_true hxy
    have hstep := blk_steps (σ := σ) 1 stores s I hi (by rcases hexit with h | h <;> simp [h])
    refine ⟨I + BitVec.ofNat 64 1, N, hstep, ?_, ?_⟩
    · rw [hkn s (by rcases hexit with h | h <;> simp [LoopExit, h])]; exact hn
    · rw [BitVec.toNat_add, BitVec.toNat_ofNat]
      have := N.isLt
      omega
  · intro s _ ⟨I, N, hi, hn, hle⟩ _
    simp only [tμ, hi, hn]
    omega
  · intro s _ ⟨I, N, hi, hn, hle⟩ hc
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    have hlt := InitECandidate.Solver.Spec.lower_true hxy
    simp only [tμ, hi, hn]
    omega
  · intro k s _ ⟨⟨I, N, hi, hn, hle⟩, hc, hk⟩ _ hexit
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    have hlt := InitECandidate.Solver.Spec.lower_true hxy
    have hstep := blk_steps (σ := σ) 1 stores s I hi (by rcases hexit with h | h <;> simp [h])
    have hn' := hkn s (by rcases hexit with h | h <;> simp [LoopExit, h])
    simp only [tμ, hi, hn] at hk
    simp only [tμ, hstep, hn', hn]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]
    have := N.isLt
    omega

/-- The byte loop and the tail after the word loops. -/
theorem tail2_cost {Bs : ExpHOL 64} (st8 st1 : List (SK × Nat × ExpHOL 64))
    (hfirst : ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t (blk dN iN 8 st8) →
      ∃ w, addrOf Bs iN t = some w ∧ Hit t.memaddrs w)
    (hKeep : baseKeptB Bs (blk dN iN 8 st8) = true) :
    Cost σ guestCtx (.seq (.while (geK nN iN 8) (blk dN iN 8 st8))
      (.seq (.while (ltN iN nN) (blk dN iN 1 st1)) (.return (cw 0)))) (sK 8 + (7 + 0)) := by
  refine Inv.cost_of_costP_true (Inv.costP_seq (R := TI)
    (Inv.costP_of_cost (loop_costG (by decide) (by decide) hfirst hKeep)) ?_
    (Inv.costP_seq (R := fun _ => True) ((tail_cost st1).mono (by decide))
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))))
  exact hoare_post (hoare_conseq (l3_exit st8) (fun _ _ _ => trivial) (fun _ _ _ _ h => h))
    (fun r t _ _ h hr => ti_of_exit (h hr))

abbrev copyPriceT : Nat := (sK 32 + sK 8) + (sK 8 + (7 + 0))

theorem copyPriceT_eq : copyPriceT = 9663676429 := by decide

theorem copy_bodyT : Cost σ guestCtx memcpyBody copyPriceT := by
  unfold memcpyBody memSkel
  refine cost_dec (cost_seq (Bp := sK 32 + sK 8) (Bq := sK 8 + (7 + 0)) ?_ ?_)
  · refine Cost.mono (cost_ite (Ba := sK 32 + sK 8) (Bb := 0) ?_ cost_skip)
      (by rw [Nat.max_zero])
    exact cost_seq (loop_costG (by decide) (by decide) (fun t _ hc => first_read hc) (by decide))
      (loop_costG (by decide) (by decide) (fun t _ hc => first_read hc) (by decide))
  · exact tail2_cost _ _ (fun t _ hc => first_read hc) (by decide)

theorem memcpy_costT : CalleeCost σ guestCtx (nm "memcpy") copyPriceT := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_memcpy] at hc
  have body : actual = memcpyBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact copy_bodyT

theorem zero_bodyT : Cost σ guestCtx memzeroBody copyPriceT := by
  unfold memzeroBody memSkel
  refine cost_dec (cost_seq (Bp := sK 32 + sK 8) (Bq := sK 8 + (7 + 0)) ?_ ?_)
  · refine Cost.mono (cost_ite (Ba := sK 32 + sK 8) (Bb := 0) ?_ cost_skip)
      (by rw [Nat.max_zero])
    exact cost_seq (loop_costG (by decide) (by decide) (fun t ht hc => first_write ht hc) (by decide))
      (loop_costG (by decide) (by decide) (fun t ht hc => first_write ht hc) (by decide))
  · exact tail2_cost _ _ (fun t ht hc => first_write ht hc) (by decide)

theorem memzero_costT : CalleeCost σ guestCtx (nm "memzero") copyPriceT := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_memzero] at hc
  have body : actual = memzeroBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact zero_bodyT

end InitECandidate.Solver.CopyS

#print axioms InitECandidate.Solver.CopyS.memcpy_costT
#print axioms InitECandidate.Solver.CopyS.memzero_costT
