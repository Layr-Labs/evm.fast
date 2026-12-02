import InitECandidate.Solver.SourceCost.LoopExtra.AddrLoop
import InitECandidate.Solver.Spec.Inv.CostI
import InitECandidate.Solver.Copy.Small
import InitECandidate.Solver.Rlp.Hdr

/-!
# Strided-address loops under an invariant

`costP_while_addrI`: `SourceCost.cost_while_addr` (every completed iteration accessed a mapped address `w`, and the
next iteration's address is `w + d` with `1 ≤ d ≤ K`) where the body cost, the address facts and the step are only
needed from states satisfying a loop invariant `I` (for instance a fixed element size held in a local).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.BalR
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem costP_while_addrI {I : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K : Nat) (hLK : L + K ≤ 2 ^ 64)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hb : Inv.CostP σ X (fun s => I s ∧ CondTrue s c) body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → I t → CondTrue t c → Completes t body →
      I (evaluateHOLFiniteState t body).2 ∧
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, 1 ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Inv.CostP σ X I (.while c body) ((L + 1) * (B + 1)) := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s => match addr s with
    | some w => L - (w - lo).toNat
    | none => 0
  refine Inv.costP_while μ L hclk (fun s => by simp only [μ, hdecA]) hb ?_ ?_ ?_
  · intro s hs ⟨hI, hc⟩ _ hr
    exact (hacc s hs hI hc hr).1
  · intro s _ _ _
    simp only [μ]
    split <;> omega
  · intro k s hs ⟨hI, hc, hk⟩ _ hr
    obtain ⟨-, w, hw, hwL, d, hd1, hdK, hw'⟩ := hacc s hs hI hc hr
    subst hk
    simp only [μ, hw, hw']
    have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
      rw [add_sub_comm', BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    rw [hsum]
    omega

theorem load_hit {t : PanSemStateFiniteExact 64 σ} {a : ExpHOL 64} {v : ValueHOL 64}
    (h : ev t (.load .one a) = some v) : ∃ w, ev t a = some (.val (.word w)) ∧ t.memaddrs w := by
  simp only [ev, evalHOLExact] at h
  split at h
  · split at h
    · rename_i w hw
      refine ⟨w, hw, ?_⟩
      rw [memLoadHOLExact] at h
      split at h
      · assumption
      · simp at h
    · simp at h
  · simp at h

/-! ## `bal_list_remove_idx(l, esz, idx)` with `1 ≤ esz ≤ 4096` -/

def blrBody : ProgHOL 64 :=
  ProgHOL.dec (nm "n") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "l"), (cw 8)])) (ProgHOL.dec (nm "p") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "l"), (cw 0)])) (ProgHOL.dec (nm "i") .one ((cw 0)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "n"))) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "esz")]])) (ExpHOL.var .local (nm "idx"))) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.var .local (nm "i")) (ExpHOL.op .sub [ExpHOL.var .local (nm "n"), (cw 1)])) (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "esz")]], ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.panop .mul [ExpHOL.op .sub [ExpHOL.var .local (nm "n"), (cw 1)], ExpHOL.var .local (nm "esz")]], ExpHOL.var .local (nm "esz")]) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "l"), (cw 8)]) (ExpHOL.op .sub [ExpHOL.var .local (nm "n"), (cw 1)])) (ProgHOL.return ((cw 0))))) (ProgHOL.skip)) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])))) (ProgHOL.return ((cw 0))))))

def blrLB : ProgHOL 64 :=
  match blrBody with | .dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b) _))) => b | p => p
def blrIte : ProgHOL 64 := match blrLB with | .seq a _ => a | p => p
def blrThen : ProgHOL 64 := match blrIte with | .ite _ a _ => a | p => p
def blrC : ExpHOL 64 := .cmp .equal (.load .one (.op .add [.var .local (nm "p"),
  .panop .mul [.var .local (nm "i"), .var .local (nm "esz")]])) (.var .local (nm "idx"))
def blrCopy : ProgHOL 64 := match blrThen with | .seq a _ => a | p => p
def blrTail : ProgHOL 64 := match blrThen with | .seq _ b => b | p => p

theorem e_blr : blrBody = .dec (nm "n") .one (.load .one (.op .add [.var .local (nm "l"), cw 8]))
    (.dec (nm "p") .one (.load .one (.op .add [.var .local (nm "l"), cw 0]))
      (.dec (nm "i") .one (cw 0) (.seq (.while (.cmp .less (.var .local (nm "i")) (.var .local (nm "n"))) blrLB)
        (.return (cw 0))))) := rfl
theorem e_lb : blrLB = .seq (.ite blrC blrThen .skip)
    (.assign .local (nm "i") (.op .add [.var .local (nm "i"), cw 1])) := rfl
theorem e_then : blrThen = .seq blrCopy blrTail := rfl
theorem e_copy : blrCopy = .ite (.cmp .notEqual (.var .local (nm "i")) (.op .sub [.var .local (nm "n"), cw 1]))
    (.call (some (none, none)) (nm "memcpy") [.op .add [.var .local (nm "p"),
      .panop .mul [.var .local (nm "i"), .var .local (nm "esz")]], .op .add [.var .local (nm "p"),
      .panop .mul [.op .sub [.var .local (nm "n"), cw 1], .var .local (nm "esz")]], .var .local (nm "esz")])
    .skip := rfl

def BI (E P : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals.lookup (nm "esz") = some (.val (.word E)) ∧ t.locals.lookup (nm "p") = some (.val (.word P)) ∧
    ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I))

def baddr (E : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match t.locals.lookup (nm "p"), t.locals.lookup (nm "i") with
  | some (.val (.word a)), some (.val (.word b)) => some (a + b * E)
  | _, _ => none

abbrev blrB : Nat := max (max (1 + Copy.smallCopy + 0) 0 + (0 + 0)) 0 + 0

theorem blr_lb_cost {E P : BitVec 64} (hE : E.toNat ≤ 4096) :
    Inv.CostP σ guestCtx (fun s => BI E P s ∧ CondTrue s (.cmp .less (.var .local (nm "i")) (.var .local (nm "n"))))
      blrLB blrB := by
  rw [e_lb]
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
  rw [e_then]
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  rw [e_copy]
  refine Inv.costP_ite (Inv.costP_callD (Copy.memcpy_small guestCtx_code) ?_) (Inv.costP_of_cost cost_skip)
  rintro t _ ⟨⟨⟨hE', -⟩, -⟩, -⟩ vs hvs _
  obtain ⟨x1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨x2, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨x3, r3, rfl, e3, -⟩ := evs_cons_inv h2
  have : ev t (.var .local (nm "esz")) = some (.val (.word E)) := hE'.1
  rw [this] at e3; cases e3
  exact ⟨E, rfl, hE⟩

theorem blr_step {E P : BitVec 64} {t : PanSemStateFiniteExact 64 σ} (ht : InCtx t guestCtx) (hI : BI E P t)
    (hc : Completes t blrLB) :
    BI E P (evaluateHOLFiniteState t blrLB).2 ∧
    ∃ w, baddr E t = some w ∧ t.memaddrs w ∧
      baddr E (evaluateHOLFiniteState t blrLB).2 = some (w + E) := by
  obtain ⟨hE, hP, I, hi⟩ := hI
  have hite := seq_completes (noContB_sound _ (by decide_cbv)) (show Completes t (.seq (.ite blrC blrThen .skip)
    (.assign .local (nm "i") (.op .add [.var .local (nm "i"), cw 1]))) from hc)
  -- the condition was evaluated and was false (the then-branch always returns)
  have hcond : ∃ x, ev t blrC = some (.val (.word x)) := by
    revert hite
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    split
    · rename_i x hx; intro _; exact ⟨x, hx⟩
    · intro h; simp at h
  obtain ⟨x, hx⟩ := hcond
  obtain ⟨u, v', hu, hv, -⟩ := ev_cmp_inv hx
  obtain ⟨w, hw, hm⟩ := load_hit hu
  obtain ⟨a, b, ha, hb, hab⟩ := Inv.ev_add2_inv hw
  obtain ⟨c, d, hc', hd, hcd⟩ := Inv.ev_mul2_inv hb
  have ha' : ev t (.var .local (nm "p")) = some (.val (.word P)) := hP
  have hc'' : ev t (.var .local (nm "i")) = some (.val (.word I)) := hi
  have hd' : ev t (.var .local (nm "esz")) = some (.val (.word E)) := hE
  rw [ha'] at ha; rw [hc''] at hc'; rw [hd'] at hd
  cases ha; cases hc'; cases hd
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hcd hab
  subst hcd; subst hab
  have hcomp : (evaluateHOLFiniteState t blrLB).1 = none ∨ (evaluateHOLFiniteState t blrLB).1 = some .continue := hc
  have k1 := keepsB_sound (σ := σ) (nm "esz") blrLB (by decide_cbv) t
    (by rcases hcomp with h | h <;> simp [LoopExit, h])
  have k2 := keepsB_sound (σ := σ) (nm "p") blrLB (by decide_cbv) t
    (by rcases hcomp with h | h <;> simp [LoopExit, h])
  have k3 := stepsB_sound (σ := σ) (nm "i") true blrLB (by decide_cbv) t I hi hcomp
  simp only [stepFun, if_true] at k3
  refine ⟨⟨k1.trans hE, k2.trans hP, I + 1, k3⟩, P + I * E, ?_, hm, ?_⟩
  · unfold baddr; rw [hP, hi]
  · unfold baddr; rw [k2.trans hP, k3]
    simp only [Option.some.injEq]
    rw [BitVec.add_mul]
    simp [BitVec.add_assoc]

set_option maxRecDepth 1000000 in
set_option cbv.maxSteps 4000000000 in
theorem code_blr : guestCode (nm "bal_list_remove_idx") =
    some ([(nm "l", .one), (nm "esz", .one), (nm "idx", .one)], blrBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_bal_list_remove_idx =
      (nm "bal_list_remove_idx", [(nm "l", .one), (nm "esz", .one), (nm "idx", .one)], blrBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 424) (by decide)) ⟨_, rfl⟩ h

abbrev blrP : Nat := (2 ^ 35 + 9) * (blrB + 1) + 0

def BlrPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ E : BitVec 64, vs[1]? = some (.val (.word E)) ∧ 1 ≤ E.toNat ∧ E.toNat ≤ 4096

theorem blr_callee : Inv.CalleeCostP σ guestCtx (nm "bal_list_remove_idx") BlrPre blrP := by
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
  apply Inv.CostP.mono (P := fun t => t.locals.lookup (nm "esz") = some (.val (.word E))) (B := (L + 8 + 1) * (blrB + 1) + 0) ?_
    (Nat.add_le_add_right (Nat.mul_le_mul_right _ (by omega)) 0) s hs hEs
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
  refine costP_while_addrI (baddr E) lo (L + 8) 4096 (by unfold addrStepMax at hL; omega) (fun s h => h)
    (blr_lb_cost hE2) (fun s => rfl) ?_
  intro t ht hI _ hc
  obtain ⟨hI', w, hw, hm, hw'⟩ := blr_step ht hI hc
  refine ⟨hI', w, hw, ?_, E, hE1, hE2, hw'⟩
  have := hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm))
  rw [hsl] at this
  exact this

end InitECandidate.Solver.BalR
