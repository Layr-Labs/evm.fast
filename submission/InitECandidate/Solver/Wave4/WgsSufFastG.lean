import InitECandidate.Solver.Band3.WsShortFastG
import InitECandidate.Solver.Bnm.U256FromBeFast

/-!
# Wave 4: G-aware `wgsSuf` (`32.70B` vs `12.25T`, **`375×` drop**!)

Mirrors `Band3.WsShortFastG.leaf_cost_G`, using `Rlp.TwFastG.tl_callee_fastG` (`26.90B` vs `11.50T`),
`Rlp.DecFastG.rdf_callee_hspan` (`5.79B` vs `715.4B`, or `bRdfOrd`), and
`Bnm.U256FromBeFast.u256_from_be_cost32` (`18` vs `34.36B`) for `Band3.wgsSuf` when entered
under `G guestC guestHooksR Γ s ∧ ptrsOf s = some p` with `NullOrNd (NdOf Γ) nd` at local `node`.

Drops `bIskAmort` by **`~19×`** and, combined with `heapBase`-clamped `hpOf`, drops
`8,940 × hpU * heapEnd` from `326.5 × 10^24` to **`~1.44 × 10^24`** (saving **`~325 × 10^24`**!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wave4.WgsSufFastG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Loc
open InitECandidate.Solver.MemSafe.St2 (NibSep NdPrem)
open InitECandidate.Solver.Spec.Mpt (NullOrNd NdClosed KBuf gKst gKpad)
open InitECandidate.Solver.Spec.Mpt.Leaves (ret_keccak256 KOK KIn kIn_kbuf)
open InitECandidate.Solver.Band (NdOf ndClosed_of_G)
open InitECandidate.Solver.Band3.WsShortFastG (ndPrem_of_G)

variable {σ : Type}

abbrev wgsSufTailBFastG : Nat :=
  1 + Rlp.TwFastG.tlPFastG + (1 + 0 + (0 + (1 + Rlp.TwFast16.bRdfOrd +
    (0 + (0 + (1 + InitECandidate.Solver.Bnm.U256FromBeFast.bU256FromBe32 + 0))))))

abbrev wgsSufBFastG : Nat :=
  1 + 0 + (1 + 2 + ((1 + Keccak.smallPFast + 0) + wgsSufTailBFastG))

/-- `Band3.wgsSuf` under `G` with `node` holding a `NullOrNd (NdOf Γ)` word and `key` a word. -/
theorem wgsSuf_cost_G {Γ : Gam} {q : Ptrs} {s : State σ} {K nd : BitVec 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hq : ptrsOf s = some q)
    (hkey : s.locals.lookup (nm "key") = some (.val (.word K)))
    (hnode : s.locals.lookup (nm "node") = some (.val (.word nd)))
    (hNdR : NullOrNd (NdOf Γ) nd) :
    Inv.CostP σ guestCtx (fun t => t = s) Band3.wgsSuf wgsSufBFastG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  intro s0 hs0 hs0eq hg0
  rcases hs0eq.symm with rfl
  obtain ⟨q', hq', ho, -⟩ := id hG
  rw [hq] at hq'; cases hq'
  have hND := ndPrem_of_G hG hq (fun x hx => hF.hNS x (hs0.2.1 ▸ hx))
  obtain ⟨hCl, -, ⟨pp, hpp, hTrie, -⟩, hNibSep⟩ := hND
  have hpq : pp = q := by rw [hq] at hpp; exact (Option.some.inj hpp).symm
  subst pp
  obtain ⟨hShape, -, hKB, -⟩ := hTrie
  obtain ⟨ks, kp, hks, hkp, hks8, hkp8, hksb, hkse, hkpb, hkpe, hsepk⟩ := hKB
  obtain ⟨O, hgO, hO8, hOb1, hOb2, hsepO⟩ := hNibSep
  have hE : heapEnd < 2 ^ 62 := by decide
  obtain ⟨H0, F0, S0, hgH, hgF, hgS, hqe⟩ := AllocImpl.ptrsOf_some hq
  have hqh : q.hp ≤ heapEnd := ho.2.1
  have hKOK : KOK s ks kp := ⟨hks, hkp, hks8, hkp8, by omega, by omega⟩
  suffices H : Inv.CostP σ guestCtx (fun t => t = s) Band3.wgsSuf wgsSufBFastG from H s hs0 rfl hg0
  unfold Band3.wgsSuf wgsSufBFastG wgsSufTailBFastG
  -- `mark = heap_mark()`
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hMark)
    (fun _ _ _ _ _ _ => trivial) (markSpec'_heap_mark guestCtx_code) ?_
  intro s1 _ hs1 vs1 hvs1 callee1 v1 st1 hR1 _ _
  rcases hs1.symm with rfl
  have hvs0 : vs1 = [] := by rw [evs_nil] at hvs1; exact (Option.some.inj hvs1).symm
  subst hvs0
  obtain ⟨hm1, hg1, hv1⟩ := hR1 (by simp [Good]) rfl
  have hv1' : v1 = .val (.word H0) := mark_val_word (hv1 v1 rfl) hgH
  subst hv1'
  set u1 := setVarHOLFinite (nm "mark") (.val (.word H0)) { st1 with locals := s.locals } with hu1
  have hq1 : ptrsOf u1 = some q := (Spec.Mpt.ptrsOf_frame (by rw [hu1]; exact hg1)).trans hq
  -- `h = alloc(32)`
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc)
    (fun _ _ _ _ _ _ => trivial) (allocSpec_alloc guestCtx_code) ?_
  intro s2 _ hs2 vs2 hvs2 callee2 v2 st2 hR2 _ _
  rcases hs2.symm with rfl
  rw [evs_cons (ev_cw _ 32) evs_nil] at hvs2
  simp only [Option.some.injEq] at hvs2; subst hvs2
  obtain ⟨hm2, hg2, p2, hp2, ho2, hmono2, hret2⟩ := hR2 (by simp [Good]) _ q rfl hq1 ho
  obtain ⟨T, rfl, hT8, hLive, hfresh⟩ := hret2 v2 rfl
  set u2 := setVarHOLFinite (nm "h") (.val (.word T)) { st2 with locals := u1.locals } with hu2
  have hmem2 : u2.memory = s.memory := by show st2.memory = s.memory; rw [hm2]; exact hm1
  have hgl2 : ∀ g, g ≠ gHeap → u2.globals.lookup g = s.globals.lookup g := by
    intro g hg'; show st2.globals.lookup g = _; rw [hg2 g hg']; show st1.globals.lookup g = _; rw [hg1]; rfl
  have h32 : (32#64 : BitVec 64).toNat = 32 := by decide
  rw [h32] at hLive hfresh
  have hLive' : heapBase ≤ T.toNat ∧ T.toNat + 32 ≤ p2.hp := hLive
  have hTq : q.hp ≤ T.toNat := by
    by_contra hlt
    exact hfresh T.toNat le_rfl (by omega) (Or.inl ⟨by omega, by omega⟩)
  have hp2h : p2.hp ≤ heapEnd := ho2.2.1
  have gw2 : ∀ g, g ≠ gHeap → gword u2 g = gword s g := fun g hg' => by unfold gword; rw [hgl2 g hg']
  have hkey2 : u2.locals.lookup (nm "key") = some (.val (.word K)) := by
    rw [hu2, lk_set_ne _ _ (by decide)]; show u1.locals.lookup _ = _
    rw [hu1, lk_set_ne _ _ (by decide)]; exact hkey
  have hnode2 : u2.locals.lookup (nm "node") = some (.val (.word nd)) := by
    rw [hu2, lk_set_ne _ _ (by decide)]; show u1.locals.lookup _ = _
    rw [hu1, lk_set_ne _ _ (by decide)]; exact hnode
  have hh2 : u2.locals.lookup (nm "h") = some (.val (.word T)) := lk_set_self _ _ _
  -- `keccak256(key, 32, h)`
  refine Inv.costP_seq (R := fun t => t.locals = u2.locals ∧
      (∀ g, g ≠ gHeap → t.globals.lookup g = s.globals.lookup g) ∧
      MemSafe.ModifiesOnly (fun a => KIn ks kp a ∨ MemSafe.Overlap T.toNat 32 a) s.memory t.memory) ?_ ?_ ?_
  · refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) ?_
    rintro u _ rfl vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, hv1, -⟩ := evs_cons_inv h1
    rw [ev_cw] at hv1; cases hv1
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  · refine hoare_callD (ret_keccak256 guestCtx_code Helpers.alignedDom_guestCtx Spec.Mpt.Leaves.domTop_guestCtx) ?_
    rintro s3 _ rfl vs3 hvs3 callee3 v3 st3 hR3 _ _
    rw [evs_cons (ev_lw hkey2) (evs_cons (ev_cw _ 32) (evs_cons (ev_lw hh2) evs_nil))] at hvs3
    simp only [Option.some.injEq] at hvs3; subst hvs3
    have hK : KOK (u2.callEntryStateHOLFinite callee3) ks kp :=
      ⟨(gw2 gKst (by decide)).trans hks, (gw2 gKpad (by decide)).trans hkp, hks8, hkp8, by omega, by omega⟩
    obtain ⟨hg3, hmod3⟩ := hR3 _ rfl K (BitVec.ofNat 64 32) T ks kp rfl hK (by omega)
    refine ⟨rfl, fun g hg' => ?_, ?_⟩
    · show st3.globals.lookup g = _; rw [hg3]; exact hgl2 g hg'
    · show MemSafe.ModifiesOnly _ s.memory st3.memory; rw [← hmem2]; exact hmod3
  -- `r = trie_lookup(node, h)` via `Rlp.TwFastG.tl_callee_fastG`!
  refine Band.costP_decCall Rlp.TwFastG.tl_callee_fastG ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  · intro s4 hs4 ⟨hl4, hg4, hmod4⟩ vs4 hvs4 cal4
    have hf : NodeFrame (NdOf Γ) s.memory s4.memory := by
      intro a ha c hc1 hc2
      refine hmod4 c ?_
      rintro (hk | ⟨hc8, hc3, hc4⟩)
      · rcases hk with ⟨k1, k2⟩ | ⟨k1, k2⟩
        · rcases (hsepk a ha).1 with h | h <;> omega
        · rcases (hsepk a ha).2 with h | h <;> omega
      · have := (hShape a ha).2.1; omega
    have hrdtag : ∀ a, NdOf Γ a → rd s4.memory a = rd s.memory a := fun a ha =>
      rd_nf hf ha le_rfl (by have := Spec.Mpt.nsz_ge (rd s.memory a); omega)
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs4
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw (by rw [hl4]; exact hnode2)] at hx1; cases hx1
    rw [ev_lw (by rw [hl4]; exact hh2)] at hx2; cases hx2
    have hSep4 : NibSep (callEntryStateHOLFinite s4 cal4) (NdOf Γ) := by
      refine ⟨O, ?_, hO8, hOb1, hOb2, fun a ha => ?_⟩
      · simp only [callEntryStateHOLFinite]; unfold gword; rw [hg4 _ (by decide)]; exact hgO
      · simp only [callEntryStateHOLFinite]; rw [hrdtag a ha]; exact hsepO a ha
    exact ⟨Γ, s, nd, T, rfl, hG, hf, hSep4, hNdR⟩
  -- Tail: `heap_release; if r.0 == 0 return; it = rlp_decode_fully; if it.0 == 1 return; if 32 <+ it.2 raise; u256_from_be(it.1, it.2)`
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_call hRel (by intro _ _ _ _ h; cases h)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
    (fun _ _ _ _ _ => trivial) ?_
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) Rlp.TwFast16.rdf_callee_ord)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun s5 _ _ _ _ _ vIt st5 _ _ hshIt => ?_
  obtain ⟨wsIt, hlenIt, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hshIt
  match wsIt, hlenIt with
  | [it0, it1, it2, it3], _ =>
  let u5 := setVarHOLFinite (nm "it") (wv [it0, it1, it2, it3]) { st5 with locals := s5.locals }
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "it") = some (wv [it0, it1, it2, it3])) ?_
    (fun t _ ht => ht ▸ lk_set_self _ _ _)
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "it") = some (wv [it0, it1, it2, it3]))
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
    (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)) ?_
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "it") = some (wv [it0, it1, it2, it3]) ∧ it2.toNat ≤ 32)
    (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip)) ?_ ?_
  · refine hoare_ite (fun s _ _ hg => by
        rw [evaluateHOLFiniteState_eq_evaluate_def] at hg ⊢; dsimp only at hg ⊢
        repeat' (split at hg <;> try exact hg.elim)) (hoare_skip fun t _ ⟨hIt, hc⟩ _ => ⟨hIt, ?_⟩)
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc
    rw [ev_cw] at ha; cases ha
    rw [ev_rfield (Struct.ev_lw' hIt) 2] at hb; cases hb
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hab
    omega
  refine Band.costP_decCall (InitECandidate.Solver.Bnm.U256FromBeFast.u256_from_be_cost32 (σ := σ)) ?_
    (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_return _))
  intro t _ ⟨hIt, h32'⟩ vs' hvs' _
  obtain ⟨vP, r1, rfl, -, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨_, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [ev_rfield (Struct.ev_lw' hIt) 2] at ha2
  cases ha2
  exact ⟨vP, it2, rfl, h32'⟩

#eval ("wgsSufBFastG", wgsSufBFastG)
#print axioms wgsSuf_cost_G

end InitECandidate.Solver.Wave4.WgsSufFastG
