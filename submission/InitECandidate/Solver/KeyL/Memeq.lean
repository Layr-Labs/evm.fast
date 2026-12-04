import InitECandidate.Solver.Copy.Small
import InitECandidate.Solver.Spec.CodeMemeq
import InitECandidate.Solver.Spec.Memeq
import InitECandidate.Solver.Fe.Nf

/-!
# `memeq` with a short length

`memeq(a, b, n)`: three fast paths (`n ∈ {20, 32, 52}`, each ending in `return`), then four counter loops
(`while i + 32 <=+ n`, `while i + 8 <=+ n` twice, `while i <+ n`) whose bodies are comparisons that may
`return 0` followed by `i = i + K`. With `n ≤ 4096` the counter stays `≤ n` (`Copy.J`), so each loop runs at most
`4097` times (`Copy.cnt_loop`). `memeq_small : CalleeCostP … "memeq" (n ≤ 4096) eqP`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyL
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Copy

variable {σ : Type} {X : Ctx 64}

def isIncK (K : Nat) : ProgHOL 64 → Bool
  | .assign .local j (.op .add [.var .local k, .const c]) =>
      decide (j = iN) && decide (k = iN) && decide (c = BitVec.ofNat 64 K)
  | _ => false

theorem isIncK_eq {K : Nat} {p : ProgHOL 64} (h : isIncK K p = true) :
    p = .assign .local iN (.op .add [.var .local iN, .const (BitVec.ofNat 64 K)]) := by
  unfold isIncK at h
  split at h
  · simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    obtain ⟨⟨rfl, rfl⟩, rfl⟩ := h
    rfl
  · cases h

/-- `seq` chains of statements that keep `i`, ending in `i = i + K`. -/
def skB (K : Nat) : ProgHOL 64 → Bool
  | .seq a b => keepsB iN a && noContB a && skB K b
  | p => isIncK K p

theorem skB_sound (K : Nat) : ∀ p : ProgHOL 64, skB K p = true → Steps σ iN (· + BitVec.ofNat 64 K) p
  | p, h => by
      cases p with
      | seq a b =>
          simp only [skB, Bool.and_eq_true] at h
          exact steps_seq_right (keepsB_sound iN a h.1.1) (noContB_sound a h.1.2) (skB_sound K b h.2)
      | _ =>
          rw [isIncK_eq h]
          exact steps_add_k iN K

theorem nb_ite_ret (c e : ExpHOL 64) : NoBrk (σ := σ) (.ite c (.return e) .skip) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · split
    · rw [evaluateHOLFiniteState_skip]; simp
    · rw [evaluateHOLFiniteState_eq_evaluate_def]
      dsimp only
      split <;> (try split) <;> simp
  · simp


def nbB : ProgHOL 64 → Bool
  | .seq a b => nbB a && nbB b
  | .ite _ (.return _) .skip => true
  | .assign .local _ _ => true
  | _ => false

theorem nbB_sound : ∀ p : ProgHOL 64, nbB p = true → NoBrk (σ := σ) p
  | p, h => by
      cases p with
      | seq a b =>
          simp only [nbB, Bool.and_eq_true] at h
          exact nb_seq (nbB_sound a h.1) (nbB_sound b h.2)
      | ite c a b =>
          cases a <;> cases b <;> (try simp [nbB] at h)
          all_goals exact nb_ite_ret _ _
      | assign k x e =>
          cases k <;> simp [nbB] at h
          exact nb_assign _ _
      | _ => simp [nbB] at h

theorem free {p : ProgHOL 64} (h : CompactCostReplay.price ([],[],[]) p = some 0) :
    Cost σ guestCtx p 0 := CompactCostReplay.program_cost stateSound_empty h

abbrev QJ (N : BitVec 64) : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop :=
  fun r t => r = none → J N t

theorem seqP {N : BitVec 64} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : Inv.CostP σ guestCtx (J N) a Ba ∧ Hoare σ guestCtx (J N) a (QJ N))
    (hb : Inv.CostP σ guestCtx (J N) b Bb ∧ Hoare σ guestCtx (J N) b (QJ N)) :
    Inv.CostP σ guestCtx (J N) (.seq a b) (Ba + Bb) ∧ Hoare σ guestCtx (J N) (.seq a b) (QJ N) :=
  ⟨seqJ ha hb.1, hseqJ ha.2 hb.2⟩

/-- A fast path `if c { …; return }`: free, and it keeps `J` when it completes. -/
theorem fastP {N : BitVec 64} {c : ExpHOL 64} {A : ProgHOL 64} (hnf : Fe.nf A = true)
    (hz : CompactCostReplay.price ([],[],[]) (.ite c A .skip) = some 0) :
    Inv.CostP σ guestCtx (J N) (.ite c A .skip) 0 ∧ Hoare σ guestCtx (J N) (.ite c A .skip) (QJ N) :=
  ⟨Inv.costP_of_cost (free hz),
    hoare_ite (fun s _ _ _ hr => absurd hr (Fe.nf_sound A hnf s)) (hoare_skip fun _ _ h _ => h.1)⟩

theorem loopP {N : BitVec 64} (hN : N.toNat ≤ 4096) {K : Nat} (hK : 1 ≤ K) (hK2 : K ≤ 32) {body : ProgHOL 64}
    (hz : CompactCostReplay.price ([],[],[]) body = some 0) (hsk : skB K body = true)
    (hkn : keepsB nN body = true) (hnc : noContB body = true) (hnb : nbB body = true) :
    Inv.CostP σ guestCtx (J N) (.while (geK nN iN K) body) W ∧ Hoare σ guestCtx (J N) (.while (geK nN iN K) body) (QJ N) :=
  cnt_loop hN hK hK2 (geK_cond hN hK2) (free hz) (skB_sound K body hsk) (keepsB_sound _ _ hkn)
    (noContB_sound _ hnc) (nbB_sound body hnb)

theorem loop1P {N : BitVec 64} (hN : N.toNat ≤ 4096) {body : ProgHOL 64}
    (hz : CompactCostReplay.price ([],[],[]) body = some 0) (hsk : skB 1 body = true)
    (hkn : keepsB nN body = true) (hnc : noContB body = true) (hnb : nbB body = true) :
    Inv.CostP σ guestCtx (J N) (.while (ltN iN nN) body) W ∧ Hoare σ guestCtx (J N) (.while (ltN iN nN) body) (QJ N) :=
  cnt_loop hN (by decide) (by decide) ltN_cond (free hz) (skB_sound 1 body hsk) (keepsB_sound _ _ hkn)
    (noContB_sound _ hnc) (nbB_sound body hnb)

abbrev eqP : Nat := max (0 + (0 + (0 + (W + W)))) 0 + (W + (W + 0))

theorem eq_small {N : BitVec 64} (hN : N.toNat ≤ 4096) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup nN = some (.val (.word N))) memeqBody eqP := by
  unfold memeqBody
  refine Inv.costP_dec fun s _ hn v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := J N) ?_ ?_
  · refine Inv.costP_seq (R := J N) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
    · exact Inv.CostP.pre (seqP (fastP (by decide) (by decide_cbv)) (seqP (fastP (by decide) (by decide_cbv))
        (seqP (fastP (by decide) (by decide_cbv)) (seqP (loopP hN (K := 32) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
          (loopP hN (K := 8) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv)))))).1 (fun t _ h => h.1)
    · exact hoare_ite (hoare_pre (seqP (fastP (by decide) (by decide_cbv)) (seqP (fastP (by decide) (by decide_cbv))
        (seqP (fastP (by decide) (by decide_cbv)) (seqP (loopP hN (K := 32) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
          (loopP hN (K := 8) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv)))))).2 (fun t _ h => h.1))
        (hoare_skip fun t _ h _ => h.1)
    · exact seqJ (loopP hN (K := 8) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
        (seqJ (loop1P hN (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
          (Inv.costP_of_cost (cost_return _)))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

def EqPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ 4096

theorem memeq_small :
    Inv.CalleeCostP σ guestCtx (nm "memeq") EqPre eqP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_memeq (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact eq_small hle s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hC) hg

end InitECandidate.Solver.KeyL
