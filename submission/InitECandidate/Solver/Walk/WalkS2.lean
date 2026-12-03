import InitECandidate.Solver.SourceCost.LoopExtra.WalkLoop
import InitECandidate.Solver.AddrDec.Rule
import InitECandidate.Solver.Walk.WalkS

/-!
# Pointer walks bounded by the memory domain

`cost_while_walkS` is `SourceCost.cost_while_walk` (`htab_find_leaf`-style walks `while n != 0 { … n = ld(nodes +
n·32 + …) }`) with the pigeonhole over all `2^64` counter values replaced by one over the *mapped* node addresses.
A completed iteration at counter `V` loaded `nodes + V·32 + off` (`hhit`), a mapped address, so its offset from
the domain start is below `Lw = L + 8 ≤ 2^35 + 8`. The key `f V = offset · 32 + V / 2^59` is injective on such
values (`V·32` determines `V mod 2^59`), so among `32 · Lw + 1` orbit points with the loop condition holding two
coincide, and the walk then cycles forever: a good run makes at most `walkK + 1 = 32 · Lw + 1` iterations.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.SourceCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)

variable {σ : Type}

/-- `2^35 + 32 ≥ 32 · (⌊Lw / 32⌋ + 1)`: node offsets share their residue mod 32, so at most `⌊Lw/32⌋ + 1` of them fit. -/
def walkK2 : Nat := 2 ^ 35 + 32

theorem walk_off_mod (N a off lo : BitVec 64) :
    (N + a * 32 + off - lo).toNat % 32 = (N + off - lo).toNat % 32 := by
  have e : N + a * 32 + off - lo = (N + off - lo) + a * 32 := by
    bv_omega
  rw [e, BitVec.toNat_add, BitVec.toNat_mul]
  have : (32 : BitVec 64).toNat = 32 := rfl
  rw [this]
  omega

theorem walk_key_inj2 {a b lo N off : BitVec 64}
    (ha : (N + a * 32 + off - lo).toNat < 2 ^ 35 + 17) (hb : (N + b * 32 + off - lo).toNat < 2 ^ 35 + 17)
    (h : (N + a * 32 + off - lo).toNat / 32 * 32 + a.toNat / 2 ^ 59 =
      (N + b * 32 + off - lo).toNat / 32 * 32 + b.toNat / 2 ^ 59) : a = b := by
  have h1 : a.toNat / 2 ^ 59 < 32 := by have := a.isLt; omega
  have h2 : b.toNat / 2 ^ 59 < 32 := by have := b.isLt; omega
  have hm := (walk_off_mod N a off lo).trans (walk_off_mod N b off lo).symm
  have e1 : (N + a * 32 + off - lo).toNat = (N + b * 32 + off - lo).toNat := by omega
  have e2 : a.toNat / 2 ^ 59 = b.toNat / 2 ^ 59 := by omega
  exact walk_key_inj ha hb (by omega)

/-- The pigeonhole closure: if `P` holds on the first `walkK2 + 1` orbit points and `P u` forces a mapped node
address for `u`, it holds on the next one. -/
theorem walk_closure2 (P : BitVec 64 → Prop) (G : BitVec 64 → BitVec 64) (v : BitVec 64) (N off : BitVec 64)
    (hP : ∀ u, P u → guestCtx.memaddrs (N + u * 32 + off)) (h : ∀ k ≤ walkK2, P (iterG G k v)) :
    P (iterG G (walkK2 + 1) v) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hoff : ∀ u, P u → (N + u * 32 + off - lo).toNat < 2 ^ 35 + 17 := by
    intro u hu
    have := hit_offset hdom hLs (Or.inl (hP u hu))
    rw [hsl] at this
    omega
  let f : BitVec 64 → Nat := fun u => (N + u * 32 + off - lo).toNat / 32 * 32 + u.toNat / 2 ^ 59
  have hf : ∀ u, P u → f u < walkK2 := by
    intro u hu
    have h1 := hoff u hu
    have h2 : u.toNat / 2 ^ 59 < 32 := by have := u.isLt; omega
    simp only [f, walkK2]
    omega
  obtain ⟨a, b, hab, hb, he⟩ := pigeon_nat walkK2
    (fun k => if k ≤ walkK2 then f (iterG G k v) else 0)
    (fun k => by
      by_cases hk : k ≤ walkK2
      · simp only [hk, if_true]; exact hf _ (h k hk)
      · simp only [hk, if_false]; simp [walkK2])
  simp only [show a ≤ walkK2 by omega, hb, if_true] at he
  have he' : iterG G a v = iterG G b v :=
    walk_key_inj2 (hoff _ (h a (by omega))) (hoff _ (h b hb)) he
  have hK : walkK2 + 1 = (walkK2 + 1 - b) + b := by omega
  have e1 : iterG G ((walkK2 + 1 - b) + b) v = iterG G ((walkK2 + 1 - b) + a) v := by
    rw [iterG_add, iterG_add, he']
  rw [hK, e1]
  exact h _ (by omega)

theorem runLenG_full_stepC2 (Q : BitVec 64 → Bool) (G : BitVec 64 → BitVec 64) (v : BitVec 64)
    (hcl : (∀ k ≤ walkK2, Q (iterG G k v) = true) → Q (iterG G (walkK2 + 1) v) = true)
    (h : runLenG Q G (walkK2 + 1) v = walkK2 + 1) :
    runLenG Q G (walkK2 + 1) (G v) = walkK2 + 1 := by
  have hall := (runLenG_eq_iff Q G _ v).mp h
  rw [runLenG_eq_iff]
  intro k hk
  rw [iterG_succ']
  by_cases hlast : k + 1 < walkK2 + 1
  · exact hall (k + 1) hlast
  · have : k + 1 = walkK2 + 1 := by omega
    rw [this]
    exact hcl (fun k hk => hall k (by omega))

theorem cost_while_walkS2 {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat} {n : MlS}
    {ok : MlS → Bool} (hb : Cost σ guestCtx body B) (hni : NI σ ok body)
    (hfr : Frame σ (fun y => y == n || !ok y) body) (hnc : NoCont σ body)
    (hokn : ok n = true) (hcr : rdOk ok c = true)
    (hcn : ∀ s : PanSemStateFiniteExact 64 σ,
      (∃ r, @evalHOLFinite 64 σ _ s (fun a => Classical.propDecidable (s.memaddrs a)) c =
        some r) → ∃ v, s.locals.lookup n = some (.val (.word v)))
    (m : MlS) (hmn : m ≠ n) (off : BitVec 64)
    (hhit : ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → (evaluateHOLFiniteState t body).1 = none →
      ∃ Nn V : BitVec 64, t.locals.lookup m = some (.val (.word Nn)) ∧
        t.locals.lookup n = some (.val (.word V)) ∧ t.memaddrs (Nn + V * 32 + off)) :
    Cost σ guestCtx (.while c body) ((walkK2 + 1) * (B + 1)) := by
  classical
  -- the n-output of a normal body run from counter value `u`
  let R : PanSemStateFiniteExact 64 σ → BitVec 64 → PanSemStateFiniteExact 64 σ :=
    fun s u => setVarHOLFinite n (.val (.word u)) s
  let Out : PanSemStateFiniteExact 64 σ → BitVec 64 → Option (BitVec 64) := fun s u =>
    if (evaluateHOLFiniteState (R s u) body).1 = none then
      wordLocal (evaluateHOLFiniteState (R s u) body).2 n else none
  let Q : PanSemStateFiniteExact 64 σ → BitVec 64 → Bool := fun s u =>
    @decide (CondTrue (R s u) c) (Classical.propDecidable _) && (Out s u).isSome
  let G : PanSemStateFiniteExact 64 σ → BitVec 64 → BitVec 64 := fun s u =>
    (Out s u).getD 0
  have hQG : ∀ s t : PanSemStateFiniteExact 64 σ, (∀ u, Agree ok (R s u) (R t u)) →
      Q t = Q s ∧ G t = G s := by
    intro s t h
    have hOut : Out t = Out s := by
      funext u
      obtain ⟨h1, h2⟩ := hni _ _ (h u)
      simp only [Out]
      rw [← h1]
      split
      · rename_i hnone
        unfold wordLocal
        rw [agree_lookup (h2 hnone) hokn]
      · rfl
    refine ⟨?_, ?_⟩
    · funext u
      simp only [Q]
      rw [hOut]
      congr 1
      exact decide_eq_decide.mpr (condTrue_agree hcr (h u))
    · funext u
      simp only [G]
      rw [hOut]
  -- one body run from `decClock s`
  have hrun : ∀ s : PanSemStateFiniteExact 64 σ, ∀ v,
      s.locals.lookup n = some (.val (.word v)) →
      (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none →
      ∀ u, wordLocal (evaluateHOLFiniteState (decClockHOLFinite s) body).2 n = some u →
      Q s v = (@decide (CondTrue s c) (Classical.propDecidable _)) ∧ Out s v = some u ∧
        Q (evaluateHOLFiniteState (decClockHOLFinite s) body).2 = Q s ∧
        G (evaluateHOLFiniteState (decClockHOLFinite s) body).2 = G s := by
    intro s v hv hnone u hu
    have hR : R s v = s := setVar_idem hv
    obtain ⟨h1, h2⟩ := hni _ _ (agree_refl ok s (s.clock - 1))
    have hnone' : (evaluateHOLFiniteState s body).1 = none := h1.trans hnone
    have hout : Out s v = some u := by
      simp only [Out, hR, hnone', if_true]
      unfold wordLocal
      rw [← agree_lookup (h2 hnone') hokn]
      exact hu
    have hctx := hQG s _ (fun u' => ctx_of_frame (hfr _ hnone) _)
    refine ⟨?_, hout, hctx.1, hctx.2⟩
    simp only [Q, hout, Option.isSome_some, Bool.and_true, hR]
  -- pigeonhole on the hit addresses: `Q s` holds only at counter values whose node address is mapped
  have closure : ∀ (s : PanSemStateFiniteExact 64 σ) (v : BitVec 64), InCtx s guestCtx →
      (∀ k ≤ walkK2, Q s (iterG (G s) k v) = true) → Q s (iterG (G s) (walkK2 + 1) v) = true := by
    intro s v hs hall
    -- the node base, read off the first orbit point
    have hN0 : ∃ N : BitVec 64, s.locals.lookup m = some (.val (.word N)) := by
      have hq := hall 0 (Nat.zero_le _)
      simp only [Q, Bool.and_eq_true, decide_eq_true_eq] at hq
      obtain ⟨_, hsome⟩ := hq
      obtain ⟨w, hw⟩ := Option.isSome_iff_exists.mp hsome
      have hnone : (evaluateHOLFiniteState (R s (iterG (G s) 0 v)) body).1 = none := by
        have := hw; simp only [Out] at this; split at this
        · assumption
        · cases this
      obtain ⟨Nn, V, hNn, -, -⟩ := hhit (R s (iterG (G s) 0 v)) hs hnone
      refine ⟨Nn, ?_⟩
      have : (R s (iterG (G s) 0 v)).locals.lookup m = s.locals.lookup m := by
        simp [R, setVarHOLFinite, FUPDATE, Ne.symm hmn]
      rw [← this]; exact hNn
    obtain ⟨N0, hN0⟩ := hN0
    exact walk_closure2 (fun u => Q s u = true) (G s) v N0 off
      (fun u hu => by
        have hq := hu
        simp only [Q, Bool.and_eq_true, decide_eq_true_eq] at hq
        obtain ⟨_, hsome⟩ := hq
        obtain ⟨w, hw⟩ := Option.isSome_iff_exists.mp hsome
        have hnone : (evaluateHOLFiniteState (R s u) body).1 = none := by
          have := hw; simp only [Out] at this; split at this
          · assumption
          · cases this
        obtain ⟨Nn, V, hNn, hV, hm⟩ := hhit (R s u) hs hnone
        have hV' : V = u := by
          have : (R s u).locals.lookup n = some (.val (.word u)) := by simp [R, setVarHOLFinite, FUPDATE]
          rw [this] at hV; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hV
          exact hV.symm
        subst hV'
        have hNn' : Nn = N0 := by
          have : (R s V).locals.lookup m = s.locals.lookup m := by
            simp [R, setVarHOLFinite, FUPDATE, Ne.symm hmn]
          rw [this, hN0] at hNn
          simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hNn
          exact hNn.symm
        subst hNn'
        have hctx : (R s V).memaddrs = guestCtx.memaddrs := hs.2.1
        rw [← hctx]; exact hm)
      hall

  -- doomed states
  let Doomed : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    InCtx s guestCtx ∧ ∃ v, s.locals.lookup n = some (.val (.word v)) ∧
      runLenG (Q s) (G s) (walkK2 + 1) v = walkK2 + 1
  have never : ∀ k (s : PanSemStateFiniteExact 64 σ), s.clock = k → Doomed s →
      ¬ Good (evaluateHOLFiniteState s (.while c body)).1 := by
    intro k
    induction k using Nat.strongRecOn with
    | _ k ih =>
    intro s hk hd
    obtain ⟨hsc, v, hv, hfull⟩ := hd
    have hall := (runLenG_eq_iff (Q s) (G s) _ v).mp hfull
    have hq0 : Q s v = true := hall 0 (Nat.succ_pos _)
    have hR : R s v = s := setVar_idem hv
    simp only [Q, Bool.and_eq_true, decide_eq_true_eq] at hq0
    obtain ⟨hct, hsome⟩ := hq0
    rw [hR] at hct
    obtain ⟨w, hw, hne⟩ := hct
    obtain ⟨u, hu⟩ := Option.isSome_iff_exists.mp hsome
    have hnone_s : (evaluateHOLFiniteState s body).1 = none := by
      have := hu
      simp only [Out, hR] at this
      split at this
      · assumption
      · cases this
    obtain ⟨h1, h2⟩ := hni _ _ (agree_refl ok s (s.clock - 1))
    have hnone : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none :=
      h1.symm.trans hnone_s
    have hut : wordLocal (evaluateHOLFiniteState (decClockHOLFinite s) body).2 n = some u := by
      have hpost := agree_lookup (h2 hnone_s) hokn
      have := hu
      simp only [Out, hR, hnone_s, if_true] at this
      unfold wordLocal at this ⊢
      rw [show decClockHOLFinite s = { s with clock := s.clock - 1 } from rfl, hpost]; exact this
    obtain ⟨-, hout, hQ', hG'⟩ := hrun s v hv hnone u hut
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    rw [hw]
    simp only [ne_eq, hne, not_false_eq_true, if_true]
    split
    · simp [Good]
    · rw [hnone]
      dsimp only
      have hlt : (evaluateHOLFiniteState (decClockHOLFinite s) body).2.clock < k := by
        have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body
        simp only [decClockHOLFinite] at this ⊢
        omega
      refine ih _ hlt _ rfl ⟨inCtx_eval (s := decClockHOLFinite s) hsc body, u, wordLocal_eq_some hut, ?_⟩
      rw [hQ', hG']
      have hGv : G s v = u := by simp only [G, hout, Option.getD_some]
      rw [← hGv]
      exact runLenG_full_stepC2 _ _ v (closure s v hsc) hfull
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup n with
    | some (.val (.word v)) => runLenG (Q s) (G s) (walkK2 + 1) v
    | _ => 0
  have hM : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → CondTrue s c →
      Good (evaluateHOLFiniteState s (.while c body)).1 → μ s ≤ walkK2 := by
    intro s hs hct hg
    obtain ⟨v, hv⟩ := hcn s (by obtain ⟨w, hw, _⟩ := hct; exact ⟨_, hw⟩)
    simp only [μ, hv]
    have hle := runLenG_le (Q s) (G s) (walkK2 + 1) v
    have hne : runLenG (Q s) (G s) (walkK2 + 1) v ≠ walkK2 + 1 :=
      fun h => never _ s rfl ⟨hs, v, hv, h⟩ hg
    omega
  refine cost_while_good μ (walkK2) hb hM ?_
  intro s hs hct _ hg hexit hgt
  have hnone : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none := by
    rcases hexit with h | h
    · exact h
    · exact absurd h (hnc _)
  obtain ⟨v, hv⟩ := hcn s (by obtain ⟨w, hw, _⟩ := hct; exact ⟨_, hw⟩)
  obtain ⟨u, hu⟩ := hcn _ (good_while_eval hgt)
  obtain ⟨hq, hout, hQ', hG'⟩ := hrun s v hv hnone u (wordLocal_of_lookup hu)
  have hqv : Q s v = true := by rw [hq]; exact decide_eq_true hct
  have hMs := hM s hs hct hg
  simp only [μ, hv] at hMs ⊢
  simp only [hu, hQ', hG']
  have hGv : G s v = u := by simp only [G, hout, Option.getD_some]
  have h1 : runLenG (Q s) (G s) (walkK2 + 1) v =
      runLenG (Q s) (G s) (walkK2) (G s v) + 1 := by
    simp [runLenG, hqv]
  rw [h1] at hMs ⊢
  rw [hGv] at hMs ⊢
  rw [runLenG_succ_of_lt _ _ _ _ (by omega)]
  omega

/-! ## Recognizer -/


end InitECandidate.Solver.SourceCost
