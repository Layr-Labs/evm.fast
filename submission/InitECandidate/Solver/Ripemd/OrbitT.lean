import InitECandidate.Solver.SourceCost.OrbitShapes

/-!
# Orbit loops with a shorter period

`cost_while_orbitT` is `SourceCost.cost_while_orbit` with the orbit period `2 ^ width` replaced by any `T` with
`orbit k v T = v` for all `v`: a counter stepping by `k = 2^a` revisits its start after `2^(width - a)` steps, so a
good run of the loop makes at most that many iterations. `cost_while_orbitA_T` is the shape-A form
(`while n op i + k`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.SourceCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)

variable {width : Nat} [NeZero width] {σ : Type} {X : Ctx width}

theorem cost_while_orbitT (T : Nat) (hT0 : 0 < T) {c : ExpHOL width} {body : ProgHOL width} {B : Nat} {i : MlS}
    {k : BitVec width} (P : PanSemStateFiniteExact width σ → BitVec width → Bool)
    (hcond : ∀ s : PanSemStateFiniteExact width σ,
      CondTrue s c ↔ ∃ v, s.locals.lookup i = some (.val (.word v)) ∧ P s v = true)
    (hctx : ∀ s : PanSemStateFiniteExact width σ,
      ((evaluateHOLFiniteState s body).1 = none ∨
        (evaluateHOLFiniteState s body).1 = some .continue) →
      P (evaluateHOLFiniteState s body).2 = P s)
    (hdecP : ∀ s : PanSemStateFiniteExact width σ, P (decClockHOLFinite s) = P s)
    (hb : Cost σ X body B) (hs : Steps σ i (· + k) body)
    (hx : ∀ s : PanSemStateFiniteExact width σ, InCtx s X →
      Good (evaluateHOLFiniteState s body).1 →
      (evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue)
    (hT : ∀ v : BitVec width, orbit k v T = v) :
    Cost σ X (.while c body) ((T + 1) * (B + 1)) := by
  have hN : 0 < T := hT0
  obtain ⟨N', hN'⟩ : ∃ N', T = N' + 1 := ⟨T - 1, by omega⟩
  let μ : PanSemStateFiniteExact width σ → Nat := fun s =>
    match s.locals.lookup i with
    | some (.val (.word v)) => runLen (P s) k (T) v
    | _ => 0
  let Doomed : PanSemStateFiniteExact width σ → Prop := fun s =>
    InCtx s X ∧
      ∃ v, s.locals.lookup i = some (.val (.word v)) ∧ runLen (P s) k (T) v = T
  -- facts about one completed iteration from a state where the counter is `v`
  have step : ∀ s : PanSemStateFiniteExact width σ, ∀ v,
      s.locals.lookup i = some (.val (.word v)) →
      ((evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none ∨
        (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = some .continue) →
      (evaluateHOLFiniteState (decClockHOLFinite s) body).2.locals.lookup i =
          some (.val (.word (v + k))) ∧
        P (evaluateHOLFiniteState (decClockHOLFinite s) body).2 = P s := by
    intro s v hv hexit
    exact ⟨hs _ v hv hexit, (hctx _ hexit).trans (hdecP s)⟩
  refine cost_while_doomed μ (T) Doomed hb ?_ ?_ ?_
  · intro s _ _ _
    simp only [μ]
    split
    · exact runLen_le _ _ _ _
    · exact Nat.zero_le _
  · intro s hsc hct _ hnd hexit
    obtain ⟨v, hv, hpv⟩ := (hcond s).mp hct
    obtain ⟨hv', hP'⟩ := step s v hv hexit
    have hlt : runLen (P s) k (T) v < T := by
      have := runLen_le (P s) k (T) v
      have hne : runLen (P s) k (T) v ≠ T := fun h => hnd ⟨hsc, v, hv, h⟩
      omega
    simp only [μ, hv', hv, hP']
    rw [hN'] at hlt ⊢
    have h1 : runLen (P s) k (N' + 1) v = runLen (P s) k N' (v + k) + 1 := by
      simp [runLen, hpv]
    have h2 : runLen (P s) k (N' + 1) (v + k) = runLen (P s) k N' (v + k) :=
      runLen_succ_of_lt _ _ _ _ (by omega)
    rw [h1, h2]
    omega
  · intro s hd
    obtain ⟨hsc, v, hv, hfull⟩ := hd
    have hall := (runLen_eq_iff (P s) k _ v).mp hfull
    have hpv : P s v = true := by simpa [orbit_zero] using hall 0 hN
    refine ⟨(hcond s).mpr ⟨v, hv, hpv⟩, ?_⟩
    intro hg
    have hexit := hx (decClockHOLFinite s) hsc hg
    obtain ⟨hv', hP'⟩ := step s v hv hexit
    refine ⟨hexit, inCtx_eval (s := decClockHOLFinite s) hsc body, v + k, hv', ?_⟩
    rw [hP', runLen_eq_iff]
    intro m hm
    rw [orbit_succ]
    by_cases hlast : m + 1 < T
    · exact hall (m + 1) hlast
    · have : m + 1 = T := by omega
      rw [this, hT]
      exact hpv


theorem cost_while_orbitA_T (T : Nat) (hT0 : 0 < T) {op : Flapjack.Cmp} {n i : MlS} {k : BitVec width}
    (hT : ∀ v : BitVec width, orbit k v T = v)
    {body : ProgHOL width} {B : Nat} (hb : Cost σ X body B)
    {ef : MlS → Bool} (hef : EfSound σ X.code ef)
    (hs : stepsWithB i (isAddK i k) body = true) (hk : keepsB n body = true)
    (hx : onlyExitsCB ef false body = true) :
    Cost σ X (.while (.cmp op (.var .local n) (.op .add [.var .local i, .const k])) body)
      ((T + 1) * (B + 1)) := by
  refine cost_while_orbitT T hT0 (i := i) (k := k)
    (fun s v => match wordLocal s n with
      | some nv => wordCmpHOL op nv (v + k)
      | none => false)
    (fun s => condA_iff s op n i k) ?_ (fun _ => rfl) hb
    (stepsWithB_sound isAddK_sound body hs) (exitPremise hef hx) hT
  intro s hexit
  have hkeep := keepsB_sound (σ := σ) n body hk s (by rcases hexit with h | h <;> simp [LoopExit, h])
  funext v
  rw [wordLocal_keep hkeep]

/-- Stride `64` on 64-bit words has period `2 ^ 58`. -/
theorem orbit64 (v : BitVec 64) : orbit (64 : BitVec 64) v (2 ^ 58) = v := by
  apply BitVec.eq_of_toNat_eq
  rw [orbit_toNat]
  have : (64 : BitVec 64).toNat = 64 := rfl
  rw [this, show 2 ^ 58 * 64 = 2 ^ 64 by decide, Nat.add_mod_right, Nat.mod_eq_of_lt v.isLt]

end InitECandidate.Solver.SourceCost
