import InitECandidate.Solver.Spec.Fq12.CH
import InitECandidate.Solver.Spec.Fq12.ArgLe

/-!
# Call rules with a literal-argument precondition

`ArgLe i b`: argument `i` is a word `≤ b`. When that argument is a literal `≤ b` the precondition holds in every state,
so callee costs conditional on it serve in the cost-and-Hoare rules (`ch_decCallSL`, `ch_callDL`) and in plain costs
(`cost_callL`, `cost_decCallL`).
-/

namespace InitECandidate.Solver.Spec.Fq12
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem costP_decCallSP {P : PanSemStateFiniteExact 64 σ → Prop} {rn f : MlS} {sh : ShapeHOL}
    {args : List (ExpHOL 64)} {k : ProgHOL 64} {Bf Bk : Nat}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 →
      PanSemStateFiniteExact 64 σ → Prop}
    {Pre : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → Prop}
    (hf : Inv.CalleeCostP σ X f Pre Bf)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs → ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hR : FunSpec σ X f R)
    (hk : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st → InCtx st X →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      Inv.CostP σ X (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Bk) :
    Inv.CostP σ X P (.decCall rn sh f args k) (1 + Bf + Bk) := by
  intro s hs hp hto
  revert hto
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k)]
  dsimp only
  split
  · intro _; (try dsimp only); omega
  · rename_i values hvals
    rw [hs.1]
    split
    · intro _; (try dsimp only); omega
    · rename_i body callee rs hlook
      split
      · intro h; exact absurd rfl h.1
      · rename_i hclock
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + Bf ∧ InCtx st X := by
          intro r st heq hr
          have := hf values body callee rs hlook (callEntryStateHOLFinite s callee)
            (by exact hs) ⟨rfl, hpre s hs hp values hvals callee⟩ (by rw [heq]; exact hr)
          have hctx := inCtx_eval (X := X) (s := callEntryStateHOLFinite s callee) (entry_inCtx hs callee) body
          rw [heq] at this hctx
          simp only [callEntryStateHOLFinite] at this
          exact ⟨by omega, hctx⟩
        have hspec := hR values body callee rs hlook _ (entry_inCtx hs callee) rfl
        cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          rw [ho] at hspec
          dsimp only at hspec ⊢
          cases r with
          | none =>
            intro _
            obtain ⟨h1, h2⟩ := hb _ _ ho (by simp [Good])
            (try dsimp only); omega
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                simp only [Bool.and_eq_true] at hsh
                intro hto
                obtain ⟨h1, h2⟩ := hb _ _ ho (by simp [Good])
                have g1 := hk s hs hp values hvals callee v st (hspec _ rfl) h2 hsh.1
                  (setVarHOLFinite rn v { st with locals := s.locals }) h2 rfl hto
                simp only [setVarHOLFinite] at g1 ⊢
                omega
              · intro _
                obtain ⟨h1, h2⟩ := hb _ _ ho (by simp [Good])
                (try dsimp only); omega
            | _ =>
              dsimp only
              intro hto
              obtain ⟨h1, h2⟩ := hb _ _ ho (by simp_all [Good])
              (try simp only [emptyLocalsHOLFinite]); omega


theorem cost_decCallL {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {i b Bf Bk : Nat} {kk : BitVec 64}
    (hf : Inv.CalleeCostP σ X f (ArgLe i b) Bf) (hi : args[i]? = some (.const kk)) (hk : kk.toNat ≤ b)
    (hc : Cost σ X k Bk) : Cost σ X (.decCall rn sh f args k) (1 + Bf + Bk) :=
  Inv.cost_of_costP_true (costP_decCallSP hf (fun _ _ _ _ hvs _ => argLe_of hvs hi hk) (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost hc))

theorem ch_decCallSL {P : PanSemStateFiniteExact 64 σ → Prop} {rn f : MlS} {sh : ShapeHOL}
    {args : List (ExpHOL 64)} {k : ProgHOL 64} {i b Bf Bk : Nat} {kk : BitVec 64}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 →
      PanSemStateFiniteExact 64 σ → Prop}
    (hf : Inv.CalleeCostP σ X f (ArgLe i b) Bf) (hi : args[i]? = some (.const kk)) (hk : kk.toNat ≤ b)
    (hR : FunSpec σ X f R)
    (h : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st → InCtx st X →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      CH σ X (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Bk
        (fun r t => Q r { t with locals := t.locals.resVarEq (rn, s.locals.lookup rn) })) :
    CH σ X P (.decCall rn sh f args k) (1 + Bf + Bk) Q :=
  ⟨costP_decCallSP hf (fun _ _ _ _ hvs _ => argLe_of hvs hi hk) hR
      fun s hs hp vs hvs callee v st hr hst hsh => (h s hs hp vs hvs callee v st hr hst hsh).1,
    hoare_decCallS hR fun s hs hp vs hvs callee v st hr hst hsh =>
      (h s hs hp vs hvs callee v st hr hst hsh).2⟩

theorem ch_callDL {P : PanSemStateFiniteExact 64 σ → Prop} {f : MlS} {args : List (ExpHOL 64)}
    {i b Bf : Nat} {kk : BitVec 64} {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 →
      PanSemStateFiniteExact 64 σ → Prop}
    (hf : Inv.CalleeCostP σ X f (ArgLe i b) Bf) (hi : args[i]? = some (.const kk)) (hk : kk.toNat ≤ b)
    (hR : FunSpec σ X f R)
    (h : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st → InCtx st X →
      Q none { st with locals := s.locals }) :
    CH σ X P (.call (some (none, none)) f args) (1 + Bf + 0) Q :=
  ⟨Inv.costP_callD hf (fun _ _ _ _ hvs _ => argLe_of hvs hi hk), hoare_callD hR h⟩

end InitECandidate.Solver.Spec.Fq12
