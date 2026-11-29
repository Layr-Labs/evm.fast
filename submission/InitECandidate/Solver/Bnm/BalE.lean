import InitECandidate.Solver.Improvements.AcceptedBalEncodeCore
import InitECandidate.Solver.Bnm.Rule

/-!
# BAL encoder: the per-slot change loop bounded by the memory domain

In `bal_encode_account`'s storage-slot body, `while j < n { var e = lp + 40 j; var c = cs + 9;
w = rlp_encode_word(c, lds 1 e); … }`: a completed iteration's first call evaluated its arguments, so it loaded
the mapped word `lp + 40 j` (`entry_hits`). With `j` stepped by one and `lp` kept, the loop runs at most
`2 ^ 35 + 9` times in any context with a bounded memory domain (`cost_while_hitX`), instead of the accepted
`2 ^ 64 + 1` (`AcceptedBalEncodeCore.entryLoop_cost`): `slotBody_cost2`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

def HitsAtX (X : Ctx 64) (base i : MlS) (k : Nat) (body : ProgHOL 64) : Prop :=
  ∀ t : PanSemStateFiniteExact 64 σ, InCtx t X → Completes t body →
    ∃ R I : BitVec 64, t.locals.lookup base = some (.val (.word R)) ∧
      t.locals.lookup i = some (.val (.word I)) ∧ Hit X.memaddrs (R + I * BitVec.ofNat 64 k)

theorem cost_while_hitX (hX : DomBounded X) {c : ExpHOL 64} {base i : MlS} {k : Nat} {body : ProgHOL 64}
    {B : Nat} (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ X body B)
    (hhit : HitsAtX (σ := σ) X base i k body)
    (hsteps : stepsB i true body = true)
    (hkeeps : keepsB base body = true) :
    Cost σ X (.while c body) ((2 ^ 35 + 9) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := hX
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  refine Cost.mono (cost_while_addr (AddrDec.strideAddr base i k) lo (L + alignSlack 64) k
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := hhit t ht hc
    have hw : AddrDec.strideAddr base i k t = some (R + I * BitVec.ofNat 64 k) := by
      unfold AddrDec.strideAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * BitVec.ofNat 64 k, hw, hit_offset hdom hLs hm,
      BitVec.ofNat 64 k, by omega, by omega, ?_⟩
    have hI' := stepsB_sound (σ := σ) i true _ hsteps t I hI hc
    have hR' := keepsB_sound (σ := σ) base _ hkeeps t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold AddrDec.strideAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
    simp
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (by omega)

theorem callA_args {t : PanSemStateFiniteExact 64 σ} {x f : MlS} {args : List (ExpHOL 64)}
    (h : (evaluateHOLFiniteState t (.call (some (some (.local, x), none)) f args)).1 = none) :
    ∃ vs, evs t args = some vs := by
  revert h
  rw [evaluateHOLFiniteState_eq_evaluate_def t (.call _ f _)]
  dsimp only
  split
  · intro h; simp at h
  · rename_i values hvals
    intro _
    exact ⟨values, hvals⟩

open AcceptedBalEncodeCore in
theorem entry_hits {i b lp e c hl : MlS} {E : Nat} {f2 : MlS} {args2 : List (ExpHOL 64)}
    (hel : e ≠ lp) (hei : e ≠ i) (hcl : c ≠ lp) (hci : c ≠ i) (hce : c ≠ e) :
    HitsAtX (σ := σ) X lp i E (entryBody i b lp e c hl E f2 args2) := by
  intro t ht hc
  unfold entryBody at hc
  obtain ⟨u, hu, hc1⟩ := TxAl.dec_completes hc
  obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hu
  obtain ⟨R, I, hR, hI, hW⟩ := stride_inv hu
  refine ⟨R, I, hR, hI, ?_⟩
  obtain ⟨u2, -, hc2⟩ := TxAl.dec_completes hc1
  unfold stepW at hc2
  have h1 := seq_completes (noCont_call (fun _ _ _ _ h => by cases h)) hc2
  unfold callW at h1
  obtain ⟨vs, hvs⟩ := callA_args h1
  obtain ⟨a, r1, rfl, -, h2⟩ := evs_cons_inv hvs
  obtain ⟨b', r2, rfl, hb, -⟩ := evs_cons_inv h2
  obtain ⟨w, hw, hm, -⟩ := ev_load_one hb
  have he : (setVarHOLFinite c u2 (setVarHOLFinite e (.val (.word (x + y))) t)).locals.lookup e =
      some (.val (.word (x + y))) := by
    rw [TxAl.lk_setVar_ne hce]; exact lk_set_self _ _ _
  have he' : ev (setVarHOLFinite c u2 (setVarHOLFinite e (.val (.word (x + y))) t))
      (AcceptedIvvhCalleeCore.lv e) = some (.val (.word (x + y))) := he
  rw [he'] at hw
  cases hw
  rw [← hW]
  exact Or.inl (ht.2.1 ▸ hm)

open AcceptedBalEncodeCore in
theorem entryLoop_cost2 (hX : DomBounded X) (hc : CalleeCosts σ X) {i n b lp e c hl : MlS} {E F : Nat}
    {f2 : MlS} {args2 : List (ExpHOL 64)} (hf : AcceptedIvvhCalleeCore.CalleeBound σ X f2 F)
    (hs : stepsB i true (entryBody i b lp e c hl E f2 args2) = true)
    (hk : keepsB lp (entryBody i b lp e c hl E f2 args2) = true)
    (hE1 : 1 ≤ E) (hE2 : E ≤ 4096)
    (hel : e ≠ lp) (hei : e ≠ i) (hcl : c ≠ lp) (hci : c ≠ i) (hce : c ≠ e) :
    Cost σ X (entryLoop i n b lp e c hl E f2 args2) ((2 ^ 35 + 9) * (entryCost F + 1)) := by
  unfold entryLoop
  exact cost_while_hitX hX hE1 hE2 (entryBody_cost hc hf) (entry_hits hel hei hcl hci hce) hs hk

open AcceptedBalEncodeCore in
def outerB2 : Nat :=
  10 + cG + cS + cU + cP + (2 ^ 35 + 9) * (entryCost cP + 1) + 2 * (cL + cM + cH)

open AcceptedBalEncodeCore in
theorem slotBody_cost2 (hX : DomBounded X) (hc : CalleeCosts σ X) : Cost σ X slotBody outerB2 := by
  have hi : Cost σ X
      (entryLoop bJ bN bCs bLp bE bC bHl 40 (AcceptedIvvhCalleeCore.nm "rlp_put_u256") [ld4 bE 8])
      ((2 ^ 35 + 9) * (entryCost cP + 1)) :=
    entryLoop_cost2 hX hc hc.rlp_put_u256 (by rfl) (by rfl) (by decide) (by decide)
      (by decide) (by decide) (by decide) (by decide) (by decide)
  have hp : Cost σ X slotBody
      (1 + cG + ((1 + cS) + (1 + cU + ((1 + cP) +
        (0 + ((2 ^ 35 + 9) * (entryCost cP + 1) + (wrapCost + (wrapCost + 0)))))))) := by
    unfold slotBody
    exact cost_dec (cost_decCall hc.htab_get (cost_dec (cost_dec (cost_dec
      (cost_seq (hc.sort_elems _ _ _ _ 40 (by decide) (by decide))
        (cost_dec (cost_decCall hc.u256_from_be
          (cost_seq (callW_cost hc.rlp_put_u256)
            (cost_seq (cost_assign _ _ _)
              (cost_dec (cost_dec (cost_seq hi
                (wrapS_cost hc (wrapS_cost hc (cost_assign _ _ _)))))))))))))))
  have heq : 1 + cG + ((1 + cS) + (1 + cU + ((1 + cP) +
      (0 + ((2 ^ 35 + 9) * (entryCost cP + 1) + (wrapCost + (wrapCost + 0))))))) = outerB2 := by
    unfold outerB2 wrapCost; omega
  rw [heq] at hp
  exact hp

#print axioms slotBody_cost2

end InitECandidate.Solver.Bnm
