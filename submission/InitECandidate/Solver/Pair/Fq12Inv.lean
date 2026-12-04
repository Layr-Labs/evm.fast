import InitECandidate.Solver.Spec.Fq12.Top

/-!
# `fq12_inv` with the final scaling loop bounded by its constant

`Spec.Fq12.Top` bounds the final loop `while i <+ 12 { … i = i + 1 }` by `cost_while_inc_lower` (`2^64 + 1`
iterations). From any state the unsigned guard `i <+ 12` with `i` stepped by one admits at most `12` iterations
(`cost_while_lower12`, measure `12 - i`). The rest of the proof is `Top`'s, with that loop bound.
-/
set_option linter.unusedSimpArgs false

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Spec.Fq12
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem cost_while_lower12 {i : MlS} {body : ProgHOL 64} {B : Nat}
    (hb : Cost σ X body B) (hs : Steps σ i (· + 1) body) :
    Cost σ X (.while (.cmp .lower (.var .local i) (cw 12)) body) ((12 + 1) * (B + 1)) := by
  refine cost_while (fun s => 12 - wordOf s i) 12 hb (fun s _ _ => Nat.sub_le _ _) ?_
  intro s _ hcond _ hexit
  obtain ⟨w, hw, hw0⟩ := hcond
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  rw [ev_cw] at hy
  cases hy
  have hv : (decClockHOLFinite s).locals.lookup i = some (.val (.word x)) := hx
  have hafter := hs _ x hv hexit
  have hlt : x.toNat < 12 := by
    simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def] at hxy; omega
  show 12 - wordOf _ i < 12 - wordOf s i
  unfold wordOf
  rw [hafter, show s.locals.lookup i = some (.val (.word x)) from hx]
  have hv1 : (x + 1).toNat = x.toNat + 1 := by
    rw [BitVec.toNat_add]; simp; omega
  simp only [hv1]
  omega

def finB2 (Bdeg Bmz Bhr Binv Bmul : Nat) : Nat :=
  1 + Bdeg + (max ((1 + Bmz + 0) + ((1 + Bhr + 0) + 0)) 0 +
    (1 + Binv + ((12 + 1) * ((1 + Bmul + (0 + 0)) + 1) + ((1 + Bhr + 0) + 0))))

theorem finLoop_cost2 {Bmul : Nat} (hmul : CalleeCost σ X (nm "fq_mul") Bmul) :
    Cost σ X finLoop ((12 + 1) * ((1 + Bmul + (0 + 0)) + 1)) := by
  unfold finLoop
  exact cost_while_lower12 (finBody_cost hmul)
    (stepsB_sound (σ := σ) (nm "i") true finBody (by decide))

theorem finTail_cost2 {Bdeg Bmz Bhr Binv Bmul : Nat}
    (hdg : Inv.CalleeCostP σ X (nm "fq_poly_deg") (ArgLe 1 13) Bdeg) (hmz : Inv.CalleeCostP σ X (nm "memzero") (ArgLe 1 416) Bmz)
    (hhr : CalleeCost σ X (nm "heap_release") Bhr) (hiv : CalleeCost σ X (nm "fq_inv") Binv)
    (hmul : CalleeCost σ X (nm "fq_mul") Bmul) :
    Cost σ X finTail (finB2 Bdeg Bmz Bhr Binv Bmul) := by
  unfold finTail finB2 callN
  exact cost_decCallL hdg rfl (by decide) (cost_seq (cost_ite (cost_seq
      (cost_callL hmz rfl (by decide) (by intro _ _ _ _ h; cases h))
      (cost_seq (cost_call (Bh := 0) hhr (by intro _ _ _ _ h; cases h)) (cost_return _))) cost_skip)
    (cost_dec (cost_decCall hiv (cost_dec (cost_seq (finLoop_cost2 hmul)
      (cost_seq (cost_call (Bh := 0) hhr (by intro _ _ _ _ h; cases h)) (cost_return _)))))))

def fq12InvB2 (Bhm Bal Bmz Bmc Bdeg Binv Bmul Bsm Bz Bhr : Nat) : Nat :=
  1 + Bhm + (1 + Bal + (1 + Bal + (1 + Bal + (1 + Bal + (1 + Bal + (1 + Bal +
    setupB Bmz Bmc ((13 + 1) * (outerB Bdeg Bmz Binv Bmc Bmul Bsm Bz + 1) +
      finB2 Bdeg Bmz Bhr Binv Bmul)))))))

theorem fq12Inv_ch2 (hC : X.code.lookup = guestCode)
    {Bhm Bal Bmz Bmc Bdeg Binv Bmul Bsm Bz Bhr : Nat}
    (hhm : CalleeCost σ X (nm "heap_mark") Bhm) (hal : CalleeCost σ X (nm "alloc") Bal)
    (hmz : Inv.CalleeCostP σ X (nm "memzero") (ArgLe 1 416) Bmz) (hmc : Inv.CalleeCostP σ X (nm "memcpy") (ArgLe 2 416) Bmc)
    (hdg : Inv.CalleeCostP σ X (nm "fq_poly_deg") (ArgLe 1 13) Bdeg) (hiv : CalleeCost σ X (nm "fq_inv") Binv)
    (hmul : CalleeCost σ X (nm "fq_mul") Bmul) (hsm : CalleeCost σ X (nm "fq_poly_submul") Bsm)
    (hz : CalleeCost σ X (nm "u256_is_zero") Bz) (hhr : CalleeCost σ X (nm "heap_release") Bhr)
    {ef : MlS → Bool} (hef : EfSound σ X.code ef)
    (he1 : ef (nm "fq_mul") = true) (he2 : ef (nm "fq_poly_submul") = true)
    (he3 : ef (nm "fq_poly_deg") = true) :
    CH σ X (fun _ => True) fq12InvBody (fq12InvB2 Bhm Bal Bmz Bmc Bdeg Binv Bmul Bsm Bz Bhr)
      (fun _ _ => True) := by
  unfold fq12InvBody allocs fq12InvB2
  refine ch_decCallS hhm (funSpec_true _) fun s _ _ _ _ _ _ _ _ _ _ => ?_
  refine CH.post (Q := fun _ _ => True) ?_ (fun _ _ _ _ _ => trivial)
  refine ch_alloc hC hal fun s0 _ _ P0 _ => ?_
  refine ch_alloc hC hal fun s1 _ ⟨hg1, hr0, hl1⟩ P1 hgP1 => ?_
  refine ch_alloc hC hal fun s2 _ ⟨hg2, hr1, hl2⟩ P2 hgP2 => ?_
  refine ch_alloc hC hal fun s3 _ ⟨hg3, hs0, hl3⟩ P3 hgP3 => ?_
  refine ch_alloc hC hal fun s4 _ ⟨hg4, hs1, hl4⟩ P4 hgP4 => ?_
  refine ch_alloc hC hal fun s5 _ ⟨hg5, hq, hl5⟩ P5 hgP5 => ?_
  have hpw : Pw ⟨P0, P1, P2, P3, P4, P5⟩ :=
    six_disj P0 P1 P2 P3 P4 P5 (next_eq hg1 hgP1) (next_eq hg2 hgP2) (next_eq hg3 hgP3)
      (next_eq hg4 hgP4) (next_eq hg5 hgP5)
  refine CH.pre (P := fun t => BufLk ⟨P0, P1, P2, P3, P4, P5⟩ t) ?_ ?_
  rotate_left
  · intro t _ ⟨_, htm, hl6⟩
    refine ⟨?_, ?_, ?_, ?_, ?_, htm⟩
    · rw [hl6 _ (by decide), hl5 _ (by decide), hl4 _ (by decide), hl3 _ (by decide),
        hl2 _ (by decide)]; exact hr0
    · rw [hl6 _ (by decide), hl5 _ (by decide), hl4 _ (by decide), hl3 _ (by decide)]; exact hr1
    · rw [hl6 _ (by decide), hl5 _ (by decide), hl4 _ (by decide)]; exact hs0
    · rw [hl6 _ (by decide), hl5 _ (by decide)]; exact hs1
    · rw [hl6 _ (by decide)]; exact hq
  refine setup_ch hmz hmc ?_
  exact ch_seq (R := fun _ _ => True)
    ⟨(outer_cost hC hdg hmz hiv hmc hmul hsm hz hef he1 he2 he3).pre fun t _ h => ⟨_, h, hpw⟩,
      hoare_triv⟩
    (fun _ _ _ _ _ _ => trivial) (ch_of (finTail_cost2 hdg hmz hhr hiv hmul) hoare_triv)

/-- **The cost of `fq12_inv`.** -/
theorem calleeCost_fq12_inv2 (hC : X.code.lookup = guestCode)
    {Bhm Bal Bmz Bmc Bdeg Binv Bmul Bsm Bz Bhr : Nat}
    (hhm : CalleeCost σ X (nm "heap_mark") Bhm) (hal : CalleeCost σ X (nm "alloc") Bal)
    (hmz : Inv.CalleeCostP σ X (nm "memzero") (ArgLe 1 416) Bmz) (hmc : Inv.CalleeCostP σ X (nm "memcpy") (ArgLe 2 416) Bmc)
    (hdg : Inv.CalleeCostP σ X (nm "fq_poly_deg") (ArgLe 1 13) Bdeg) (hiv : CalleeCost σ X (nm "fq_inv") Binv)
    (hmul : CalleeCost σ X (nm "fq_mul") Bmul) (hsm : CalleeCost σ X (nm "fq_poly_submul") Bsm)
    (hz : CalleeCost σ X (nm "u256_is_zero") Bz) (hhr : CalleeCost σ X (nm "heap_release") Bhr)
    {ef : MlS → Bool} (hef : EfSound σ X.code ef)
    (he1 : ef (nm "fq_mul") = true) (he2 : ef (nm "fq_poly_submul") = true)
    (he3 : ef (nm "fq_poly_deg") = true) :
    CalleeCost σ X (nm "fq12_inv") (fq12InvB2 Bhm Bal Bmz Bmc Bdeg Binv Bmul Bsm Bz Bhr) := by
  refine Inv.calleeCost_of_costP_true fun vs body callee rs hl => ?_
  rw [hC] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_fq12_inv (by decide) hl
  exact (fq12Inv_ch2 hC hhm hal hmz hmc hdg hiv hmul hsm hz hhr hef he1 he2 he3).1

end InitECandidate.Solver.Spec.Fq12
