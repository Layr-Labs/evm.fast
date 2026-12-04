import InitECandidate.Solver.BalR.Remove

/-!
# `bal_list_remove_idx` with a stride-aware iteration count

`blr_calleeK m`: for an element size `esz ∈ [m, 4096]` the scan loop's load address moves up by
`esz ≥ m` per completed iteration inside the `2^35`-byte memory domain, so it runs at most
`(2^35 + 8 + m - 1) / m + 1` times (`BalR.blr_callee` is the case `m = 1`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.BalR
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem costP_while_addrIK {I : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K m : Nat) (hm : 1 ≤ m) (hLK : L + K ≤ 2 ^ 64)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hb : Inv.CostP σ X (fun s => I s ∧ CondTrue s c) body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → I t → CondTrue t c → Completes t body →
      I (evaluateHOLFiniteState t body).2 ∧
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, m ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Inv.CostP σ X I (.while c body) (((L + (m - 1)) / m + 1) * (B + 1)) := by
  have hmp : 0 < m := by omega
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s => match addr s with
    | some w => (L - (w - lo).toNat + (m - 1)) / m
    | none => 0
  refine Inv.costP_while μ ((L + (m - 1)) / m) hclk (fun s => by simp only [μ, hdecA]) hb ?_ ?_ ?_
  · intro s hs ⟨hI, hc⟩ _ hr
    exact (hacc s hs hI hc hr).1
  · intro s _ _ _
    simp only [μ]
    split
    · exact Nat.div_le_div_right (by omega)
    · exact Nat.zero_le _
  · intro k s hs ⟨hI, hc, hk⟩ _ hr
    obtain ⟨-, w, hw, hwL, d, hd1, hdK, hw'⟩ := hacc s hs hI hc hr
    subst hk
    simp only [μ, hw, hw']
    have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
      rw [add_sub_comm', BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    rw [hsum]
    generalize (w - lo).toNat = o at hwL ⊢
    generalize d.toNat = e at hd1 hdK ⊢
    by_cases hle : o + e ≤ L
    · have h1 : (L - (o + e) + (m - 1) + m) / m = (L - (o + e) + (m - 1)) / m + 1 :=
        Nat.add_div_right _ hmp
      have h2 : (L - (o + e) + (m - 1) + m) / m ≤ (L - o + (m - 1)) / m :=
        Nat.div_le_div_right (by omega)
      omega
    · have h1 : (L - (o + e) + (m - 1)) / m = 0 := by
        rw [show L - (o + e) = 0 by omega]
        exact Nat.div_eq_of_lt (by omega)
      have h2 : 1 ≤ (L - o + (m - 1)) / m := by
        rw [Nat.le_div_iff_mul_le hmp]; omega
      omega

abbrev blrPK (m : Nat) : Nat := ((2 ^ 35 + 8 + (m - 1)) / m + 1) * (blrB + 1) + 0

def BlrPreK (m : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ E : BitVec 64, vs[1]? = some (.val (.word E)) ∧ m ≤ E.toNat ∧ E.toNat ≤ 4096

theorem blr_calleeK (m : Nat) (hm : 1 ≤ m) :
    Inv.CalleeCostP σ guestCtx (nm "bal_list_remove_idx") (BlrPreK m) (blrPK m) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, -⟩ :=
    lookupCode_three code_blr (by decide) (by decide) (by decide) hl
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  intro s hs ⟨hloc, E, hE, hE1, hE2⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hE
  subst hE
  have hEs : s.locals.lookup (nm "esz") = some (.val (.word E)) := by rw [hloc]; exact hB
  revert hg
  apply Inv.CostP.mono (P := fun t => t.locals.lookup (nm "esz") = some (.val (.word E))) (B := ((L + 8 + (m - 1)) / m + 1) * (blrB + 1) + 0) ?_
    (Nat.add_le_add_right (Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))) 0) s hs hEs
  rw [e_blr]
  refine Inv.costP_dec fun s _ hE v _ _ => Inv.CostP.pre (P := fun t => t.locals.lookup (nm "esz") =
    some (.val (.word E))) ?_ (fun t _ ht => by subst ht; rw [lk_set_ne _ _ (by decide)]; exact hE)
  refine Inv.costP_dec fun s _ hE v _ hsh => ?_
  obtain ⟨P, rfl⟩ := val_of_shapeEq_one hsh
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "esz") = some (.val (.word E)) ∧
    t.locals.lookup (nm "p") = some (.val (.word P))) ?_ (fun t _ ht => by
      subst ht; exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hE, lk_set_self _ _ _⟩)
  refine Inv.costP_dec fun s _ ⟨hE, hP⟩ v hv _ => Inv.CostP.pre (P := BI E P) ?_ (fun t _ ht => by
    subst ht; rw [ev_cw] at hv; cases hv
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hE, by rw [lk_set_ne _ _ (by decide)]; exact hP, _,
      lk_set_self _ _ _⟩)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine costP_while_addrIK (baddr E) lo (L + 8) 4096 m hm (by unfold addrStepMax at hL; omega) (fun s h => h)
    (blr_lb_cost hE2) (fun s => rfl) ?_
  intro t ht hI _ hc
  obtain ⟨hI', w, hw, hm, hw'⟩ := blr_step ht hI hc
  refine ⟨hI', w, hw, ?_, E, by omega, hE2, hw'⟩
  have := hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm))
  rw [hsl] at this
  exact this

#print axioms blr_calleeK

end InitECandidate.Solver.BalR
