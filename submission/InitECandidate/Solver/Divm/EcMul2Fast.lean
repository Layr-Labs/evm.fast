import InitECandidate.Solver.P256.Mul2
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Fast `ec_mul2` (secp256k1 Shamir's trick): `256` iterations instead of `2^{64}`

Mirrors `P256/Mul2.lean`: `len1 = u256_bit_length(k1) ≤ 256`, `len2 = u256_bit_length(k2) ≤ 256`,
`i = max(len1, len2) ≤ 256`, so the countdown loop `while 0 <+ i { i = i - 1; ... }` runs at most
`256` times (`BoundedCountdown.loop_cost`) instead of `2^{64} + 1`.

Drops `ec_mul2` from `5.386 × 10^{21}` down to **`1,664,262`** (**`3.24 quadrillion×` drop**!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.EcMul2Fast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.P256 (u4 max_spec hBL hMx)

variable {σ : Type}

private def v (s : String) : ExpHOL 64 := lv (nm s)

def ecIter : ProgHOL 64 :=
  .seq (.assign .local (nm "i") (.op .sub [v "i", cw 1]))
    (.seq (.call (some (none, none)) (nm "ec_double") [v "out"])
      (.decCall (nm "bit1") .one (nm "u256_bit") [v "k1", v "i"]
        (.decCall (nm "bit2") .one (nm "u256_bit") [v "k2", v "i"]
          (.ite (.cmp .equal (v "bit1") (cw 1))
            (.ite (.cmp .equal (v "bit2") (cw 1))
              (.ite (.cmp .equal (v "sum_inf") (cw 0))
                (.call (some (none, none)) (nm "ec_add_affine") [v "out", v "sx", v "sy"]) .skip)
              (.call (some (none, none)) (nm "ec_add_affine") [v "out", v "ax", v "ay"]))
            (.ite (.cmp .equal (v "bit2") (cw 1))
              (.call (some (none, none)) (nm "ec_add_affine") [v "out", v "bx", v "by"]) .skip)))))

def ecLoop : ProgHOL 64 := .while (.cmp .lower (cw 0) (v "i")) ecIter

def ecAfterI : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (v "i") (cw 0)) (.return (cw 0)) .skip)
    (.decCall (nm "mark") .one (nm "heap_mark") []
      (.decCall (nm "sum") .one (nm "alloc") [cw 96]
        (.seq (.call (some (none, none)) (nm "ec_set_affine") [v "sum", v "ax", v "ay"])
          (.seq (.call (some (none, none)) (nm "ec_add_affine") [v "sum", v "bx", v "by"])
            (.decCall (nm "sum_inf") .one (nm "ec_is_infinity") [v "sum"]
              (.seq (.ite (.cmp .equal (v "sum_inf") (cw 0))
                  (.call (some (none, none)) (nm "ec_to_affine") [v "sum"]) .skip)
                (.dec (nm "sx") u4 (.load u4 (v "sum"))
                  (.dec (nm "sy") u4 (.load u4 (.op .add [v "sum", cw 32]))
                    (.seq ecLoop
                      (.seq (.call (some (none, none)) (nm "heap_release") [v "mark"])
                        (.return (cw 0))))))))))))

def ecBody : ProgHOL 64 :=
  .seq (.call (some (none, none)) (nm "ec_set_infinity") [v "out"])
    (.decCall (nm "len1") .one (nm "u256_bit_length") [v "k1"]
      (.decCall (nm "len2") .one (nm "u256_bit_length") [v "k2"]
        (.decCall (nm "i") .one (nm "max") [v "len1", v "len2"] ecAfterI)))

theorem code_ec_mul2 : guestCode (nm "ec_mul2") =
    some ([(nm "out", .one), (nm "k1", u4), (nm "ax", u4), (nm "ay", u4),
           (nm "k2", u4), (nm "bx", u4), (nm "by", u4)], ecBody, .one) := by
  have hm : Guest.Software.guestFn_ec_mul2 ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 174) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

private def accPairs : List (MlS × Nat) :=
  [(nm "ec_set_infinity", 0),
   (nm "ec_set_affine", 0),
   (nm "ec_is_infinity", 1),
   (nm "ec_double", 95),
   (nm "ec_add_affine", 190),
   (nm "ec_to_affine", 1589299),
   (nm "u256_bit", 1),
   (nm "heap_mark", 0),
   (nm "heap_release", 0),
   (nm "alloc", 2)]

private theorem accPairs_all :
    accPairs.all (fun p => SourceCost.Shards.finalState.1.lookup p.1 == some p.2) = true := by
  decide_cbv

private theorem acc_cost {f : MlS} {B : Nat} (h : (f, B) ∈ accPairs) :
    CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (SourceCost.Shards.finalState_sound_guest (σ := σ)).1
    (beq_iff_eq.mp (List.all_eq_true.mp accPairs_all (f, B) h))

def ecIterPrice : Nat := 291

theorem ecIter_cost : Cost σ guestCtx ecIter ecIterPrice := by
  unfold ecIter ecIterPrice
  have hDbl : CalleeCost σ guestCtx (nm "ec_double") 95 := acc_cost (by decide)
  have hAdd : CalleeCost σ guestCtx (nm "ec_add_affine") 190 := acc_cost (by decide)
  have hBit : CalleeCost σ guestCtx (nm "u256_bit") 1 := acc_cost (by decide)
  refine Cost.mono (cost_seq (cost_assign _ _ _)
    (cost_seq (cost_call (Bh := 0) hDbl (by intro _ _ _ _ h; cases h))
      (cost_decCall hBit (cost_decCall hBit
        (cost_ite
          (cost_ite
            (cost_ite (cost_call (Bh := 0) hAdd (by intro _ _ _ _ h; cases h)) cost_skip)
            (cost_call (Bh := 0) hAdd (by intro _ _ _ _ h; cases h)))
          (cost_ite (cost_call (Bh := 0) hAdd (by intro _ _ _ _ h; cases h)) cost_skip))))))
    (by decide)

def ILe256 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 256

private theorem ile_set {x : MlS} {val : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ}
    (hx : x ≠ nm "i") (h : ILe256 s) : ILe256 (setVarHOLFinite x val s) := by
  obtain ⟨w, hw, hle⟩ := h; exact ⟨w, by rw [lk_set_ne _ _ hx]; exact hw, hle⟩

private theorem ile_keep {p : ProgHOL 64} (hk : keepsB (nm "i") p = true) :
    Hoare σ guestCtx ILe256 p (fun r t => r = none → ILe256 t) := by
  intro s _ ⟨w, hw, hle⟩ _ hnone
  exact ⟨w, (keepsB_sound (σ := σ) (nm "i") p hk s (Or.inl hnone)).trans hw, hle⟩

def ecAfterPrice : Nat :=
  max 0 0 + (1 + 0 + (1 + 2 + ((1 + 0 + 0) + ((1 + 190 + 0) + (1 + 1 +
    (max (1 + 1589299 + 0) 0 + (256 * (ecIterPrice + 1) + ((1 + 0 + 0) + 0))))))))

theorem ecAfter_costP : Inv.CostP σ guestCtx ILe256 ecAfterI ecAfterPrice := by
  unfold ecAfterI ecAfterPrice
  have hMk : CalleeCost σ guestCtx (nm "heap_mark") 0 := acc_cost (by decide)
  have hAl : CalleeCost σ guestCtx (nm "alloc") 2 := acc_cost (by decide)
  have hSA : CalleeCost σ guestCtx (nm "ec_set_affine") 0 := acc_cost (by decide)
  have hAA : CalleeCost σ guestCtx (nm "ec_add_affine") 190 := acc_cost (by decide)
  have hII : CalleeCost σ guestCtx (nm "ec_is_infinity") 1 := acc_cost (by decide)
  have hTA : CalleeCost σ guestCtx (nm "ec_to_affine") 1589299 := acc_cost (by decide)
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 := acc_cost (by decide)
  refine Inv.costP_seq (R := ILe256) (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
    (ile_keep (by decide_cbv)) ?_
  refine Spec.Mpt.costP_decCall hMk (funSpec_true _) fun s1 _ h1 _ _ _ v1 st1 _ _ => ?_
  refine Inv.CostP.pre (P := ILe256) ?_ (by rintro t _ rfl; exact ile_set (by decide) h1)
  refine Spec.Mpt.costP_decCall hAl (funSpec_true _) fun s2 _ h2 _ _ _ v2 st2 _ _ => ?_
  refine Inv.CostP.pre (P := ILe256) ?_ (by rintro t _ rfl; exact ile_set (by decide) h2)
  refine Inv.costP_seq (R := ILe256)
    (Inv.costP_of_cost (cost_call (Bh := 0) hSA (by intro _ _ _ _ h; cases h)))
    (ile_keep (by decide_cbv)) ?_
  refine Inv.costP_seq (R := ILe256)
    (Inv.costP_of_cost (cost_call (Bh := 0) hAA (by intro _ _ _ _ h; cases h)))
    (ile_keep (by decide_cbv)) ?_
  refine Spec.Mpt.costP_decCall hII (funSpec_true _) fun s3 _ h3 _ _ _ v3 st3 _ _ => ?_
  refine Inv.CostP.pre (P := ILe256) ?_ (by rintro t _ rfl; exact ile_set (by decide) h3)
  refine Inv.costP_seq (R := ILe256)
    (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) hTA (by intro _ _ _ _ h; cases h)) cost_skip))
    (ile_keep (by decide_cbv)) ?_
  refine Inv.costP_dec fun s4 _ h4 _ _ _ => Inv.CostP.pre (P := ILe256) ?_ (by rintro t _ rfl; exact ile_set (by decide) h4)
  refine Inv.costP_dec fun s5 _ h5 _ _ _ => Inv.CostP.pre (P := ILe256) ?_ (by rintro t _ rfl; exact ile_set (by decide) h5)
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.CostP.pre (BoundedCountdown.loop_cost (cap := 256) (nonzero_lower_zero _)
      (stepsB_sound _ false ecIter (by decide_cbv)) ecIter_cost)
      (fun t _ ⟨w, hw, hle⟩ => by simp only [wordOf, hw]; exact hle))
    (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) hRel (by intro _ _ _ _ h; cases h)) (cost_return _)))

def ecMul2Price : Nat := (1 + 0 + 0) + (1 + 4 + (1 + 4 + (1 + 0 + ecAfterPrice)))

theorem ec_mul2_cost_fast : CalleeCost σ guestCtx (nm "ec_mul2") ecMul2Price := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_ec_mul2] at hc
  have : actual = ecBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  apply Inv.cost_of_costP_true
  unfold ecBody ecMul2Price
  have hSI : CalleeCost σ guestCtx (nm "ec_set_infinity") 0 := acc_cost (by decide)
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (cost_call (Bh := 0) hSI (by intro _ _ _ _ h; cases h)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Spec.Mpt.costP_decCall hBL (AcceptedBitLengthReturn.funSpec_u256_bit_length_le guestCtx_code)
    fun s1 _ _ _ _ _ v1 st1 hR1 _ => ?_
  obtain ⟨N1, rfl, hN1⟩ := hR1 v1 rfl
  refine Spec.Mpt.costP_decCall hBL (AcceptedBitLengthReturn.funSpec_u256_bit_length_le guestCtx_code)
    fun s2 _ hs2 _ _ _ v2 st2 hR2 _ => ?_
  obtain ⟨N2, rfl, hN2⟩ := hR2 v2 rfl
  subst hs2
  refine Spec.Mpt.costP_decCall hMx max_spec fun s3 _ hs3 vs3 hvs3 _ v3 st3 hR3 _ => ?_
  subst hs3
  have l1 : (setVarHOLFinite (nm "len2") (.val (.word N2)) { st2 with locals :=
      (setVarHOLFinite (nm "len1") (.val (.word N1)) { st1 with locals := s1.locals }).locals }).locals.lookup
      (nm "len1") = some (.val (.word N1)) := by
    simp (config := { decide := true }) only [setVarHOLFinite, lookup_update_ne, lookup_update_self, ne_eq]
  have l2 : (setVarHOLFinite (nm "len2") (.val (.word N2)) { st2 with locals :=
      (setVarHOLFinite (nm "len1") (.val (.word N1)) { st1 with locals := s1.locals }).locals }).locals.lookup
      (nm "len2") = some (.val (.word N2)) := lk_set_self _ _ _
  unfold v at hvs3
  rw [evs_cons (ev_lw l1) (evs_cons (ev_lw l2) evs_nil)] at hvs3
  cases hvs3
  have hv3 := hR3 v3 rfl N1 N2 rfl
  refine Inv.CostP.pre ecAfter_costP fun t _ ht => ?_
  subst ht
  rcases hv3 with rfl | rfl
  · exact ⟨N1, lk_set_self _ _ _, hN1⟩
  · exact ⟨N2, lk_set_self _ _ _, hN2⟩

#eval ("ecMul2Price", ecMul2Price)

end InitECandidate.Solver.Divm.EcMul2Fast

#print axioms InitECandidate.Solver.Divm.EcMul2Fast.ec_mul2_cost_fast
