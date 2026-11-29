import InitECandidate.Solver.AddrDec.Rule
import InitECandidate.Solver.Spec.Inv.HtabFind

/-!
# Loops whose completed iterations hit a strided address

`cost_while_hit`: if every completed iteration of the body (from a state where `base` and `i` hold
words `R`, `I`) accessed the mapped address `R + I·k`, the body steps `i` by one and keeps `base`, and
`1 ≤ k ≤ 4096`, then the loop runs at most `2 ^ 35 + 9` iterations in the guest context (the
bounded memory domain, `cost_while_addr`). `AddrDec.cost_while_ld` is the case of a leading load.

`st_hit`: a statement `store a v` that completed (with `v` a word) stored at a mapped address.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.TxAl
open InitECandidate.Solver.AddrDec

variable {σ : Type}

/-- A completed iteration from `t` hit `R + I·k`, with `R`, `I` the words of `base`, `i` in `t`. -/
def HitsAt (base i : MlS) (k : Nat) (body : ProgHOL 64) : Prop :=
  ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t body →
    ∃ R I : BitVec 64, t.locals.lookup base = some (.val (.word R)) ∧
      t.locals.lookup i = some (.val (.word I)) ∧ Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 k)

theorem cost_while_hit {c : ExpHOL 64} {base i : MlS} {k : Nat} {body : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hhit : HitsAt (σ := σ) base i k body)
    (hsteps : stepsB i true body = true)
    (hkeeps : keepsB base body = true) :
    Cost σ guestCtx (.while c body) ((2 ^ 35 + 9) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  refine Cost.mono (cost_while_addr (strideAddr base i k) lo (L + alignSlack 64) k
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := hhit t ht hc
    have hw : strideAddr base i k t = some (R + I * BitVec.ofNat 64 k) := by
      unfold strideAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * BitVec.ofNat 64 k, hw, hit_offset hdom hLs hm,
      BitVec.ofNat 64 k, by omega, by omega, ?_⟩
    have hI' := stepsB_sound (σ := σ) i true _ hsteps t I hI hc
    have hR' := keepsB_sound (σ := σ) base _ hkeeps t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold strideAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
    simp
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (by omega)

theorem st_hit {a v : ExpHOL 64} {t : PanSemStateFiniteExact 64 σ}
    (hv : ∀ x, ev t v = some x → ∃ w, x = .val w)
    (h : (evaluateHOLFiniteState t (.store a v)).1 = none) :
    ∃ w, ev t a = some (.val (.word w)) ∧ t.memaddrs w := by
  revert h
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · rename_i w hw
    split
    · rename_i x hx
      obtain ⟨y, rfl⟩ := hv x hx
      simp only [flattenHOL, panMemStoresHOL]
      split
      · rename_i m hm
        intro _
        refine ⟨w, hw, ?_⟩
        by_contra hn
        simp [panMemStoreHOL, hn] at hm
      · intro h; cases h
    · intro h; cases h
  · intro h; cases h

/-- `store (base + i·k) v; rest` with `v` a word expression. -/
def stBody (base i : MlS) (k : Nat) (v : ExpHOL 64) (rest : ProgHOL 64) : ProgHOL 64 :=
  .seq (.store (.op .add [.var .local base, .panop .mul [.var .local i, cw k]]) v) rest

theorem stride_inv {t : PanSemStateFiniteExact 64 σ} {base i : MlS} {k : Nat} {w : BitVec 64}
    (h : ev t (.op .add [.var .local base, .panop .mul [.var .local i, cw k]]) = some (.val (.word w))) :
    ∃ R I : BitVec 64, t.locals.lookup base = some (.val (.word R)) ∧
      t.locals.lookup i = some (.val (.word I)) ∧ w = R + I * BitVec.ofNat 64 k := by
  obtain ⟨x0, y0, hx, hy, hxy⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv h
  obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
  rw [ev_cw] at hb
  cases hb
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab hxy
  subst hab
  exact ⟨x0, a, hx, ha, hxy⟩

theorem stBody_hits {base i : MlS} {k : Nat} {v : ExpHOL 64} {rest : ProgHOL 64}
    (hv : ∀ (t : PanSemStateFiniteExact 64 σ) x, ev t v = some x → ∃ w, x = .val w) :
    HitsAt (σ := σ) base i k (stBody base i k v rest) := by
  intro t ht hc
  have h1 := seq_completes (noCont_store _ _) hc
  obtain ⟨w, hw, hm⟩ := st_hit (hv t) h1
  obtain ⟨R, I, hR, hI, rfl⟩ := stride_inv hw
  exact ⟨R, I, hR, hI, Or.inl (ht.2.1 ▸ hm)⟩

/-- `var x = e; store (base + i·k) v; rest` with `x ∉ {base, i}`. -/
theorem decSt_hits {x base i : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : Nat} {v : ExpHOL 64}
    {rest : ProgHOL 64} (hxb : x ≠ base) (hxi : x ≠ i)
    (hv : ∀ (t : PanSemStateFiniteExact 64 σ) x, ev t v = some x → ∃ w, x = .val w) :
    HitsAt (σ := σ) base i k (.dec x sh e (stBody base i k v rest)) := by
  intro t ht hc
  obtain ⟨u, -, hc'⟩ := dec_completes hc
  obtain ⟨R, I, hR, hI, hm⟩ := stBody_hits (σ := σ) (base := base) (i := i) (k := k) (rest := rest) hv
    (setVarHOLFinite x u t) ht hc'
  rw [lk_setVar_ne hxb] at hR
  rw [lk_setVar_ne hxi] at hI
  exact ⟨R, I, hR, hI, hm⟩

theorem val_cw (t : PanSemStateFiniteExact 64 σ) (n : Nat) (x : ValueHOL 64) (h : ev t (cw n) = some x) :
    ∃ w, x = .val w := by
  rw [ev_cw] at h; cases h; exact ⟨_, rfl⟩

theorem val_and (t : PanSemStateFiniteExact 64 σ) (a b : ExpHOL 64) (x : ValueHOL 64)
    (h : ev t (.op .and [a, b]) = some x) : ∃ w, x = .val w := by
  obtain ⟨_, _, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_and2_inv h
  exact ⟨_, rfl⟩

#print axioms cost_while_hit
#print axioms decSt_hits

end InitECandidate.Solver.Bnm
