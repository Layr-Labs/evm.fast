import InitECandidate.Solver.Spec.WalkGuest
import InitECandidate.Solver.Spec.Mpt.Measure
import InitECandidate.Solver.Rlp.Hdr

/-!
# `trie_walk` with a short key; `trie_lookup`

`Spec.trie_walk_cost` bounds the walk by the measure `twA · (R + 1) + runLen` with `twA = cnt(nibs + pos, nlen - pos)`
(domain hits among the key nibbles still to be consumed) and `R = L + 1`, and bounds `twA ≤ L + 8` by the size of
the memory domain. Every completed iteration either lowers `twA` or keeps it (a zero-length extension step,
`Spec.TwPost`), so `twA ≤ 64` is a loop invariant, and it holds at entry when `nlen ≤ 64` (`cnt ≤ n`). Under it the
walk makes at most `64 (L + 2) + L + 2` iterations instead of `(L + 9)(L + 2)` (`tw_while_costN`, through the
invariant form `Mpt.costP_while_doomed` of the doomed-state loop rule).

`trie_lookup(root, h)` = `key_to_nibbles(h, 32, scratch); return trie_walk(root, scratch, 64)` passes `nlen = 64`,
so it gets the unconditional bound `tlP` (`tl_callee`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

/-- The walk loop under `twA ≤ 64`. -/
theorem tw_while_costN (hC : X.code.lookup = guestCode) {lo : BitVec 64} {L : Nat}
    (hD : DomIn X.memaddrs lo L) (hL : L + 8 ≤ 2 ^ 64) {Bb : Nat}
    (hb : Cost σ X twLoopBody Bb) :
    Spec.CostP σ X (fun s => twA X.memaddrs s ≤ 64) (.while twCond twLoopBody)
      ((64 * (L + 1 + 1) + (L + 1) + 1) * (Bb + 1)) := by
  have hQdom : ∀ (M : BitVec 64 → HolWordLab 64) v, zQ X.memaddrs M v = true →
      (v - lo).toNat < L := fun M v h => hD v (zQ_dom h).2
  refine Mpt.costP_while_doomed (fun s => twA X.memaddrs s ≤ 64) (twMu X.memaddrs (L + 1))
    (64 * (L + 1 + 1) + (L + 1))
    (fun s => InCtx s X ∧ ∃ V, s.locals.lookup (nm "node") = some (.val (.word V)) ∧
      runLenG (zQ X.memaddrs s.memory) (zG s.memory) (L + 1) V = L + 1)
    hb (fun s h => h) ?_ ?_ ?_
  · -- the measure is bounded under the invariant
    intro s _ hI _ _
    have h2 : twR X.memaddrs (L + 1) s ≤ L + 1 := runLenG_le _ _ _ _
    have := Nat.mul_le_mul_right (L + 1 + 1) hI
    unfold twMu
    omega
  · -- completed iterations from non-doomed states keep the invariant and decrease the measure
    intro s hs hI hc _ hnd hexit
    have hstep := tw_step hC (decClockHOLFinite s) (decClockHOLFinite s) hs
      ⟨rfl, Spec.condTrue_decClock.mpr hc⟩ (by rcases hexit with h | h <;> rw [h] <;> simp) hexit
    have hA0 : twA X.memaddrs (decClockHOLFinite s) = twA X.memaddrs s := rfl
    generalize evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody = E at hstep ⊢
    obtain ⟨r, t⟩ := E
    dsimp only at hstep ⊢
    rcases hstep with hlt | ⟨V, hV, hQ, hn, hm, hA⟩
    · rw [hA0] at hlt
      have h2 : twR X.memaddrs (L + 1) t ≤ L + 1 := runLenG_le _ _ _ _
      have := Nat.mul_le_mul_right (L + 1 + 1) (Nat.succ_le_of_lt hlt)
      rw [Nat.succ_mul] at this
      refine ⟨by omega, ?_⟩
      unfold twMu
      omega
    · rw [hA0] at hA
      have hV' : s.locals.lookup (nm "node") = some (.val (.word V)) := hV
      have hQ' : zQ X.memaddrs s.memory V = true := hQ
      have hn' : t.locals.lookup (nm "node") = some (.val (.word (zG s.memory V))) := hn
      have hm' : t.memory = s.memory := hm
      have hnotfull : runLenG (zQ X.memaddrs s.memory) (zG s.memory) (L + 1) V ≠ L + 1 :=
        fun h => hnd ⟨hs, V, hV', h⟩
      have hR0 : runLenG (zQ X.memaddrs s.memory) (zG s.memory) (L + 1) V =
          runLenG (zQ X.memaddrs s.memory) (zG s.memory) L (zG s.memory V) + 1 := by
        simp only [runLenG, hQ', if_true]
      have hle := runLenG_le (zQ X.memaddrs s.memory) (zG s.memory) L (zG s.memory V)
      have hR1 := runLenG_succ_of_lt (zQ X.memaddrs s.memory) (zG s.memory) L (zG s.memory V)
        (by omega)
      have ht : twR X.memaddrs (L + 1) t =
          runLenG (zQ X.memaddrs s.memory) (zG s.memory) L (zG s.memory V) := by
        unfold twR
        rw [hm', wl_of hn', hR1]
      have hs' : twR X.memaddrs (L + 1) s =
          runLenG (zQ X.memaddrs s.memory) (zG s.memory) (L + 1) V := by
        unfold twR
        rw [wl_of hV']
      refine ⟨by rw [hA]; exact hI, ?_⟩
      unfold twMu
      rw [hA, ht, hs', hR0]
      omega
  · -- doomed states loop forever
    intro s ⟨hs, V, hV, hfull⟩
    have hQV : zQ X.memaddrs s.memory V = true :=
      (runLenG_eq_iff _ _ (L + 1) V).mp hfull 0 (by omega)
    have hV0 := (zQ_dom hQV).1
    refine ⟨⟨1, ?_, by decide⟩, fun hg => ?_⟩
    · have : ev s twCond = some (.val (.word (if wordCmpHOL .notEqual V (BitVec.ofNat 64 0)
          then 1 else 0))) := ev_cmp (ev_lw hV) (ev_cw _ 0)
      rw [show wordCmpHOL .notEqual V (BitVec.ofNat 64 0) = true by
        simp [wordCmpHOL]; exact hV0] at this
      exact this
    · have hd := tw_doom hC s.memory V hQV (decClockHOLFinite s) hs ⟨rfl, hV⟩ hg
      obtain ⟨hr, hm, hn⟩ := hd
      refine ⟨Or.inl hr, inCtx_eval (s := decClockHOLFinite s) hs twLoopBody, zG s.memory V, hn, ?_⟩
      rw [hm]
      exact runLen_full_dom (hQdom s.memory) V hfull

/-! ## The guest: `trie_walk` with `nlen ≤ 64` -/

abbrev bFail : Nat := 0
abbrev bMeq : Nat := 137438953508
abbrev twLB : Nat := bFail + 2 * bMeq + 3
abbrev twP : Nat := (64 * (2 ^ 35 + 1 + 1) + (2 ^ 35 + 1) + 1) * (twLB + 1) + 0

def TwPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ 64

theorem tw_callee : Inv.CalleeCostP σ guestCtx (nm "trie_walk") TwPre twP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hCl⟩ :=
    lookupCode_three code_trie_walk (by decide) (by decide) (by decide) hl
  have hlb : Cost σ guestCtx twLoopBody twLB :=
    twLoopBody_cost (InitECandidate.Solver.Walk.W6.hFind_cost (f := nm "mpt_fail") (B := bFail) (by decide_cbv))
      (InitECandidate.Solver.Walk.W6.hFind_cost (f := nm "memeq") (B := bMeq) (by decide_cbv))
  have hw := tw_while_costN (σ := σ) (X := guestCtx) guestCtx_code (guest_domIn' rfl) (by decide) hlb
  unfold twBody
  refine Inv.costP_dec fun s _ ⟨hloc, N, hN, hle⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  refine Inv.CostP.pre (P := fun t => twA guestCtx.memaddrs t ≤ 64)
    (Inv.costP_seq (R := fun _ => True) (fun t ht hI hg => (hw t ht hI hg).1)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))) ?_
  rintro t _ rfl
  have hnl : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "nlen") =
      some (.val (.word N)) := by
    rw [TxAl.lk_setVar_ne (by decide), hloc]; exact hCl
  have hpos : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "pos") =
      some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  unfold twA
  rw [wl_of hnl, wl_of hpos]
  refine (cnt_le_n _ _ _).trans ?_
  simpa using hle

/-! ## `trie_lookup` -/

def tlBody : ProgHOL 64 :=
  .seq (.call (some (none, none)) (nm "key_to_nibbles")
      [.var .local (nm "key_hash32"), cw 32, .var .global (nm "mpt_nib_scratch")])
    (.call none (nm "trie_walk") [.var .local (nm "root"), .var .global (nm "mpt_nib_scratch"), cw 64])

set_option maxHeartbeats 0 in
theorem entry_tl : fnEntry Guest.Software.guestFn_trie_lookup =
    (nm "trie_lookup", [(nm "root", .one), (nm "key_hash32", .one)], tlBody, shape3) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_tl : guestCode (nm "trie_lookup") =
    some ([(nm "root", .one), (nm "key_hash32", .one)], tlBody, shape3) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 267) (by decide)) ⟨_, rfl⟩
    entry_tl

def tlK : ProgHOL 64 := match tlBody with | .seq a _ => a | p => p

abbrev tlP : Nat := 36893488147419103235 + (1 + twP + 0)

theorem tl_callee : CalleeCost σ guestCtx (nm "trie_lookup") tlP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_tl (by decide) hl
  refine Inv.cost_of_costP_true ?_
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (p := tlK) (by decide_cbv)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_call (Pre := TwPre) tw_callee ?_ (fun _ _ _ _ h => by cases h)
  intro s _ _ vs hvs _
  obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨a3, r3, rfl, h3, -⟩ := evs_cons_inv h2
  rw [ev_cw] at h3; cases h3
  exact ⟨_, rfl, by decide⟩

theorem tlP_eq : tlP = 613944536466672532334236 := rfl

end InitECandidate.Solver.Rlp
