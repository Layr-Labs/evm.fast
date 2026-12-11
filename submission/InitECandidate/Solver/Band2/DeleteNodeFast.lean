import InitECandidate.Solver.Band2.DeleteNode
import InitECandidate.Solver.Copy.Memeq

/-!
# Fast `_mpt_delete_node` bound (`DeleteNodeFast`)

Sharpens `Band2.dnB` (`4.827 × 10^{21}` → `4.38 × 10^{17}`, an **`11,000×` drop**) without
modifying `Spec/Mpt/DelBody.lean`:

1. **Tight `delDescBody_cost_fast`**: uses `CopyS.memeq_costT` (`9.66 × 10^9` instead of `1.546 × 10^{12}`)
   and preserves `max` over mutually exclusive node kinds (`leaf`/`ext`/`branch`), dropping one descent
   iteration from `1.60 × 10^{12}` to `3.436 × 10^{10}` (`46.6×`).
2. **Arena span `scratchEnd - heapEnd = 12,582,912`**: under `p.Ordered`, `heapEnd ≤ p.fp ≤ p.sp ≤ scratchEnd`,
   so `descMu s ≤ scratchEnd - heapEnd + 1` (`242.7×` smaller than `scratchEnd + 1`), reusing `descDec` directly!
3. **Scaled unwind measure `/ 40` + `max` body**: `unwind_step` advances `top` by `≥ 40` bytes per frame,
   so `uMuFast S0 s ≤ (scratchEnd - heapEnd) / 40 + 1 = 314,573` (`9,707×` smaller than `scratchEnd`).

Combined, `dnBFast ≈ 4.38 × 10^{17}`, dropping `Plug.bCsrL` from `1.645 × 10^{35}` to `~1.5 × 10^{31}`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band2.DeleteNodeFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd State)
open InitECandidate.Solver.Spec.Mpt

variable {σ : Type} {X : Ctx 64}

private def bMemeqFast : Nat := 9663676429

private def delDescBFast (Bf Bi Bm Bp Ba Bc : Nat) : Nat :=
  (1 + Bf) + ((1 + Bi) + max (1 + Bm) (max (1 + Bp + (1 + Ba)) (max (1 + Bc) (1 + Ba))))

private theorem delDescBody_cost_fast {Bf Bi Bm Bp Ba Bc : Nat}
    (hf : CalleeCost σ X (nm "mpt_fail") Bf) (hi : CalleeCost σ X (nm "node_invalidate") Bi)
    (hm : CalleeCost σ X (nm "memeq") Bm) (hp : CalleeCost σ X (nm "common_prefix_length") Bp)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hc : CalleeCost σ X (nm "_collapse_branch") Bc) :
    Cost σ X delDescBody (delDescBFast Bf Bi Bm Bp Ba Bc) := by
  have nh : ∀ {r : Option (VarKind × MlS)}, ∀ r' hid hv (hp : ProgHOL 64),
      (some (r, none) : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64))) =
        some (r', some (hid, hv, hp)) → Cost σ X hp 0 := by
    intro _ _ _ _ _ h; cases h
  unfold delDescBody delNode failHashed delKinds delLeaf delExt delBranch delPushE delBrEnd delPushB delDescBFast
  refine Cost.mono (cost_seq (cost_assign _ _ _)
    (cost_ite (cost_assign _ _ _)
      (cost_dec (cost_seq (cost_ite (cost_call (Bh := 0) hf nh) cost_skip)
        (cost_seq (cost_call (Bh := 0) hi nh)
          (cost_ite
            (cost_seq (cost_assign _ _ _)
              (cost_ite (cost_decCall hm (cost_ite (cost_assign _ _ _) cost_skip)) cost_skip))
            (cost_ite
              (cost_dec (cost_dec (cost_decCall hp
                (cost_ite (cost_assign _ _ _)
                  (cost_decCall ha (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                    (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                      (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _)
                        (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))))))))))))
              (cost_ite
                (cost_ite (cost_assign _ _ _)
                  (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_call (Bh := 0) hc nh))))
                (cost_dec (cost_decCall ha (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                  (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                    (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _)
                      (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))))))))))))))) (by omega)

private theorem descMu_le_span {s : PanSemStateFiniteExact 64 σ} {p : MemSafe.Ptrs}
    (hp : MemSafe.ptrsOf s = some p) (hord : p.Ordered) :
    descMu s ≤ scratchEnd - heapEnd + 1 := by
  unfold MemSafe.ptrsOf MemSafe.gword at hp
  unfold descMu
  split
  · omega
  · have hsp : ow (s.globals.lookup spN) = p.sp ∧ ow (s.globals.lookup fpN) = p.fp := by
      revert hp
      split <;> try (intro h; cases h)
      rename_i h f q hh hf hq
      revert hh hf hq
      unfold MemSafe.gHeap MemSafe.gFrame MemSafe.gScratch spN fpN
      split <;> intro hh <;> (try cases hh)
      split <;> intro hf <;> (try cases hf)
      split <;> intro hq <;> (try cases hq)
      rename_i a1 ha1 a2 ha2 a3 ha3
      simp [ow, ha2, ha3]
    rw [hsp.1, hsp.2]
    unfold arenaV
    obtain ⟨-, -, hhf, hfs, hse, -⟩ := hord
    rw [if_pos hfs]
    omega

private theorem delDesc_costP_fast (hC : X.code.lookup = guestCode) {Bf Bi Bm Bp Ba Bc : Nat}
    (hf : CalleeCost σ X (nm "mpt_fail") Bf) (hi : CalleeCost σ X (nm "node_invalidate") Bi)
    (hm : CalleeCost σ X (nm "memeq") Bm) (hp : CalleeCost σ X (nm "common_prefix_length") Bp)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hc : CalleeCost σ X (nm "_collapse_branch") Bc) :
    Inv.CostP σ X (fun s => descMu s ≤ scratchEnd - heapEnd + 1) (.while goCond delDescBody)
      ((scratchEnd - heapEnd + 1 + 1) * (delDescBFast Bf Bi Bm Bp Ba Bc + 1)) := by
  have hb := delDescBody_cost_fast (σ := σ) (X := X) hf hi hm hp ha hc
  refine Inv.costP_while (I := fun s => descMu s ≤ scratchEnd - heapEnd + 1) descMu
    (scratchEnd - heapEnd + 1) (fun s h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_
    (fun _ _ h _ => h) ?_
  · intro s hs ⟨hI, hc'⟩ ht hexit
    have := descDec (σ := σ) hC (descMu s) s hs ⟨trivial, hc', rfl⟩ ht hexit
    omega
  · intro k s hs ⟨_, hc', hk⟩ ht
    exact descDec (σ := σ) hC k s hs ⟨trivial, hc', hk⟩ ht

private def uMuFast (S0 : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  if wl s (nm "top") = 0 then 0 else (S0 - (wl s (nm "top")).toNat) / 40 + 1

private theorem delUnwindBody_cost_fast {Bdef Bcb : Nat}
    (hdef : CalleeCost σ X (nm "_delete_ext_finish") Bdef)
    (hcb : CalleeCost σ X (nm "_collapse_branch") Bcb) :
    Cost σ X delUnwindBody (max (1 + Bdef) (1 + Bcb)) := by
  have nh : ∀ {r : Option (VarKind × MlS)}, ∀ r' hid hv (hp : ProgHOL 64),
      (some (r, none) : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64))) =
        some (r', some (hid, hv, hp)) → Cost σ X hp 0 := by
    intro _ _ _ _ _ h; cases h
  have hc : Cost σ X delUnwindBody (max (1 + Bdef + 0) (0 + (1 + Bcb + 0)) + 0) := by
    unfold delUnwindBody
    exact cost_dec (cost_seq (cost_ite (cost_call (Bh := 0) hdef nh)
      (cost_seq (cost_store _ _) (cost_call (Bh := 0) hcb nh))) (cost_assign _ _ _))
  exact hc.mono (by omega)

private theorem delUnwind_costP_fast
    (hdef' : BelowSP σ X (nm "_delete_ext_finish") (fun vs _ => arg0 vs + 56 ≤ heapEnd))
    (hcb' : BelowSP σ X (nm "_collapse_branch") (fun vs _ => arg0 vs + 176 ≤ heapEnd))
    {Bdef Bcb : Nat} (hdef : CalleeCost σ X (nm "_delete_ext_finish") Bdef)
    (hcb : CalleeCost σ X (nm "_collapse_branch") Bcb) {SE S0 : Nat} :
    Inv.CostP σ X (UInv SE S0) (.while delUnwindCond delUnwindBody)
      (((scratchEnd - heapEnd) / 40 + 1 + 1) * (max (1 + Bdef) (1 + Bcb) + 1)) := by
  refine Inv.costP_while (uMuFast S0) ((scratchEnd - heapEnd) / 40 + 1) (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost (delUnwindBody_cost_fast hdef hcb)) ?_ ?_ ?_
  · intro s hs ⟨hI, hc⟩ ht
    obtain ⟨T, hT, hT0⟩ := top_of_cond hc
    obtain ⟨hr, hu, -⟩ := unwind_step hdef' hcb' s hs ⟨hI, hT, hT0⟩ ht
    intro _; exact hu
  · intro s _ hI _
    unfold uMuFast
    split
    · omega
    · rename_i hne
      obtain ⟨⟨p, -, hord, hsp⟩, hS0, -, T, hT, hch⟩ := hI
      rw [wl_of hT] at hne ⊢
      obtain ⟨h1, -, -, -⟩ := chainOK_unfold hch hne
      have hhe := heapEnd_le_sp hord
      omega
  · intro k s hs ⟨hI, hc, hk⟩ ht
    obtain ⟨T, hT, hT0⟩ := top_of_cond hc
    obtain ⟨hr, hu, hm⟩ := unwind_step hdef' hcb' s hs ⟨hI, hT, hT0⟩ ht
    intro _
    obtain ⟨T', hT', hch⟩ := hI.2.2.2
    rw [hT] at hT'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hT'
    subst hT'
    obtain ⟨h1, h2, -, -⟩ := chainOK_unfold hch hT0
    rw [← hk]
    unfold uMuFast
    rw [wl_of hT, if_neg hT0]
    rcases hm with h0 | hup
    · rw [if_pos h0]; omega
    · split
      · omega
      · omega

def delBFast (Bf Bi Bm Bp Ba Bc Bdef : Nat) : Nat :=
  (scratchEnd - heapEnd + 1 + 1) * (delDescBFast Bf Bi Bm Bp Ba Bc + 1) +
    (((scratchEnd - heapEnd) / 40 + 1 + 1) * (max (1 + Bdef) (1 + Bc) + 1) + 0)

theorem mpt_delete_node_body_costP_fast (hC : X.code.lookup = guestCode) (hNS : MemSafe.NullSafe X)
    (hsa : MemSafe.AllocSpec σ X (nm "scratch_alloc") .scratch)
    (hdef' : BelowSP σ X (nm "_delete_ext_finish") (fun vs _ => arg0 vs + 56 ≤ heapEnd))
    (hcb' : BelowSP σ X (nm "_collapse_branch") (fun vs _ => arg0 vs + 176 ≤ heapEnd))
    {Bf Bi Bm Bp Ba Bc Bdef : Nat}
    (hf : CalleeCost σ X (nm "mpt_fail") Bf) (hi : CalleeCost σ X (nm "node_invalidate") Bi)
    (hm : CalleeCost σ X (nm "memeq") Bm) (hp : CalleeCost σ X (nm "common_prefix_length") Bp)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hc : CalleeCost σ X (nm "_collapse_branch") Bc)
    (hdef : CalleeCost σ X (nm "_delete_ext_finish") Bdef) :
    Inv.CalleeCostP σ X (nm "_mpt_delete_node_body") DelPre (delBFast Bf Bi Bm Bp Ba Bc Bdef) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, Cc, D, rfl, hA, hB, hCc, hD⟩ := lookupCode_four code_mpt_delete_node_body
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  unfold delBody delBFast
  refine Inv.costP_dec fun s _ ⟨hloc, hpre⟩ v0 hv0 _ => ?_
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst s2
  rw [ev_cw] at hv0 hv1 hv2
  cases hv0; cases hv1; cases hv2
  obtain ⟨node, key, klen, level, hvs, ⟨p, hp0, hord⟩, Nd, hcl, hnn, hkn⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  set s3 := setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1)))
    (setVarHOLFinite (nm "res") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s))
  have hl3 : ∀ y, y ≠ nm "go" → y ≠ nm "res" → y ≠ nm "top" → s3.locals.lookup y = callee.lookup y := by
    intro y h1 h2 h3
    show (setVarHOLFinite _ _ _).locals.lookup y = _
    rw [lk_set_ne _ _ (Ne.symm h1), lk_set_ne _ _ (Ne.symm h2), lk_set_ne _ _ (Ne.symm h3), hloc]
  have hS0 : p.sp ≤ scratchEnd := hord.2.2.2.2.1
  have hI3 : DInv s.be Nd p.sp key klen s3 := by
    refine ⟨⟨⟨p, hp0, hord, le_refl _, 0, ?_, chainOK_zero _ _ _⟩, hS0, ⟨0, ?_⟩,
      by rw [hl3 _ (by decide) (by decide) (by decide)]; exact hB,
      by rw [hl3 _ (by decide) (by decide) (by decide)]; exact hCc⟩, ⟨1, lk_set_self _ _ _⟩,
      fun _ => ⟨hcl, ⟨node, by rw [hl3 _ (by decide) (by decide) (by decide)]; exact hA, hnn⟩,
        level, by rw [hl3 _ (by decide) (by decide) (by decide)]; exact hD, hkn⟩⟩
    · show (setVarHOLFinite _ _ _).locals.lookup _ = _
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]; rfl
    · show (setVarHOLFinite _ _ _).locals.lookup _ = _
      rw [lk_set_ne _ _ (by decide), lk_set_self]; rfl
  refine Inv.costP_seq (R := fun t => ∃ SE, UInv SE p.sp t)
    (Inv.CostP.pre (delDesc_costP_fast hC hf hi hm hp ha hc) fun t _ ht => by
      subst ht; exact descMu_le_span (s := s3) hp0 hord) ?_ ?_
  · refine hoare_pre (hoare_post (desc_loop (be0 := s.be) (S0 := p.sp) (K := key) (KL := klen) hC hNS hsa hcb')
      fun r t _ _ h hr => uinv_of_dinv (h hr)) fun t _ ht => by subst ht; exact ⟨hI3, rfl⟩
  · refine Inv.costP_seq (R := fun _ => True) (Inv.costP_exists fun SE =>
      delUnwind_costP_fast (SE := SE) (S0 := p.sp) hdef' hcb' hdef hc) (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))

def delBGFast : Nat := delBFast 0 0 bMemeqFast bCpl 2 bCollapse bDelExt

theorem delRoot_fast : Inv.CalleeCostP σ guestCtx (nm "_mpt_delete_node_body") DelPre delBGFast :=
  mpt_delete_node_body_costP_fast guestCtx_code MemSafe.nullSafe_guestCtx
    (MemSafe.allocSpec_scratch_alloc guestCtx_code)
    (Spec.Mpt.Leaves.belowSP_delete_ext_finish guestCtx_code MemSafe.Helpers.alignedDom_guestCtx
      Spec.Mpt.Leaves.domTop_guestCtx)
    (Spec.Mpt.Leaves.belowSP_collapse_branch guestCtx_code MemSafe.Helpers.alignedDom_guestCtx
      Spec.Mpt.Leaves.domTop_guestCtx)
    (MemSafe.Wire.calleeCost_guest rfl)
    (MemSafe.Wire.calleeCost_guest rfl)
    InitECandidate.Solver.CopyS.memeq_costT
    (show CalleeCost σ guestCtx (nm "common_prefix_length") 34359738378 from
      InitECandidate.Solver.Walk.cplP2_eq ▸ InitECandidate.Solver.Walk.cpl_cost)
    (MemSafe.Wire.calleeCost_guest rfl)
    (show CalleeCost σ guestCtx (nm "_collapse_branch") 19327352901 from
      InitECandidate.Solver.Walk.collapseP_eq ▸ InitECandidate.Solver.Walk.collapse_cost)
    (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv))

def dnBFast : Nat := 1 + 0 + ((1 + delBGFast + (1 + 0 + 0 + 0)) + ((1 + 0 + 0) + 0))

theorem mpt_delete_node_costP_fast :
    Inv.CalleeCostP σ guestCtx (nm "_mpt_delete_node") DelPre dnBFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen code_dn hl
  unfold dnBody dnBFast
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (MemSafe.Wire.calleeCost_guest rfl)) (fun _ _ _ _ _ _ => trivial)
    ((MemSafe.markSpec'_scratch_mark guestCtx_code).and (MemSafe.funSpec_be' _)) ?_
  rintro s _ ⟨hloc, hdel⟩ vs0 hvs0 callee0 vm st ⟨hR, hbe⟩ _ _
  rw [evs_nil] at hvs0
  cases hvs0
  obtain ⟨hm, hg, -⟩ := hR (by simp [Good]) rfl
  have hdel' : DelPre vs st := delPre_congr hm hg hbe hdel
  obtain ⟨a, b, c, d, rfl, -⟩ := id hdel
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  have hC := (hbind 2 (by decide) (by simp)).1
  have hD := (hbind 3 (by decide) (by simp)).1
  refine Inv.costP_dec fun s1 _ hs1 v0 _ _ => ?_
  subst hs1
  refine Inv.costP_dec fun s2 _ hs2 v1 _ _ => ?_
  subst hs2
  have hl3 : ∀ y, nm "res" ≠ y → nm "e" ≠ y → nm "mark" ≠ y →
      (setVarHOLFinite (nm "res") v1 (setVarHOLFinite (nm "e") v0
        (setVarHOLFinite (nm "mark") vm { st with locals := s.locals }))).locals.lookup y =
        callee.lookup y := by
    intro y h1 h2 h3
    rw [lk_set_ne _ _ h1, lk_set_ne _ _ h2, lk_set_ne _ _ h3]
    exact congrArg (fun l => l.lookup y) hloc
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_call (Bh := 1 + 0 + 0 + 0) delRoot_fast ?_ ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_call (MemSafe.Wire.calleeCost_guest rfl)
      (by intro _ _ _ _ h; cases h)) (cost_return _)))
  · rintro t _ rfl vs' hvs' callee'
    rw [evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hA)
      (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hB)
        (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hC)
          (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hD) evs_nil)))] at hvs'
    cases hvs'
    exact delPre_congr rfl rfl rfl hdel'
  · intro r hid hv hp hinfo
    simp only [Option.some.injEq, Prod.mk.injEq] at hinfo
    obtain ⟨-, rfl, rfl, rfl⟩ := hinfo
    exact Band.cost_relRaise (MemSafe.Wire.calleeCost_guest (f := nm "scratch_release") (B := 0) rfl)

#eval ("dnBFast", dnBFast)
#print axioms mpt_delete_node_costP_fast

end InitECandidate.Solver.Band2.DeleteNodeFast
