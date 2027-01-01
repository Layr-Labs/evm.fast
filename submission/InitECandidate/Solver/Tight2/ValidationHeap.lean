import InitECandidate.Solver.Tight2.IvvhTight
import InitECandidate.Solver.Improvements.HeapCharge.DecoderHeapCharge

/-!
# Charge versioned-hash validation to live input and fresh records

The input slice array occupies at least 16 bytes per transaction below the
heap pointer. Each completed decode leaves a new 400-byte record live.
The two calls after the decoder do not write the heap pointer.
Consequently free space plus the remaining slice bytes falls by at least
416 per continuing iteration. We still pay for one final exit.

The cost walk below specializes Tight2.ivvh_cost_tight to this measure.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Dec (SlPre FreshFoot SIn ev_rfield_w)
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe
open InitECandidate.Solver.MemSafe.WaveHelpers hiding heap_ord
open InitECandidate.Solver.MemSafe.MptH
open InitECandidate.Solver.MemSafe.Rec
open InitECandidate.Solver.MemSafe.Exb
open PayloadDecoder
open PayloadDecoder.AuthAccFast

variable {σ : Type}


private def liveHp (s : State σ) := ((gword s gHeap).map BitVec.toNat).getD 0

private theorem liveHp_eq {s : State σ} {p : Ptrs} (hp : ptrsOf s = some p) :
    liveHp s = p.hp := by
  unfold ptrsOf at hp
  split at hp
  · rename_i h f p' hh _ _
    cases hp
    simp [liveHp, hh]
  · contradiction

private def tailFns : EntryList := fnEntry Guest.Software.guestFn_tx_is_blob :: memeqFns

private theorem tailClosed : GwClosed gHeap (tailFns.map Prod.fst) guestCtx.code.lookup := by
  rw [guestCtx_code]
  refine closed_of_entries (chk := gwFreeB gHeap) ?_ (by decide_cbv)
  intro e he
  rcases List.mem_cons.mp he with rfl | h
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 865) (by decide)) ⟨_, rfl⟩
  · exact memeqFns_valid _ h

private theorem ivRise {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ))
    {I A N : BitVec 64} {s : State σ} {Γ : Gam} {q : Ptrs}
    (hs : InCtx s guestCtx) (hL : Trie.LV (ivKvI I A N) s.locals)
    (hh : Heap a Γ q s) (hE : IvE A N Γ s.memory) (hlt : I.toNat < N.toNat)
    (hc : (evaluateHOLFiniteState s ivOuter).1 = none ∨
      (evaluateHOLFiniteState s ivOuter).1 = some .continue) :
    liveHp s + 400 ≤ liveHp (evaluateHOLFiniteState s ivOuter).2 ∧
      liveHp (evaluateHOLFiniteState s ivOuter).2 ≤ heapEnd := by
  suffices H : Hoare σ guestCtx (fun u => u = s) ivOuter
      (fun _ t => liveHp s + 400 ≤ liveHp t ∧ liveHp t ≤ heapEnd) from
    H s hs rfl (by rcases hc with h | h <;> rw [h] <;> trivial)
  unfold ivOuter
  refine hoare_decCallL (sumSpecA_decode_transactionGrowing q.hp) (fun _ _ _ h => h) ?_
  intro u hu hu' vs hvs cal v st hR _ hsh
  subst u
  have hp : ptrsOf (callEntryStateHOLFinite s cal) = some q :=
    hh.2.1
  have hp0 : TxEntry q.hp vs (callEntryStateHOLFinite s cal) :=
    ⟨iv_slpre haC hL hh hE hlt hvs cal, q, hp, le_rfl⟩
  obtain ⟨Γ', p, p', hcore, post⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ
    (g_of_heap ha hCb haH hh cal)
    ⟨q, hp, argsOK_any (by simp [txSig]) (by rw [evs_len2 hvs]; rfl)⟩ hp0
  obtain ⟨tx, rfl⟩ := val_of_shapeEq_one' hsh
  obtain ⟨hlo, o, ho, hb, ht, hsz⟩ := (post _ rfl).2 tx rfl
  obtain ⟨q', hp', hord, layout, -⟩ := hcore.2.2.2.2.2.1
  have h := (layout.1 o ho).2.2.2.2
  rw [ht, show (Types.guestC.ty Types.tTX).region = .heap from rfl] at h
  simp only [Region.Live, Obj.lo, hb, hsz] at h
  intro z hz hEq _
  have hg := gw_preserved tailClosed
    (.decCall (nm "isb") .one (nm "tx_is_blob") [lv (nm "tx")]
      (.seq (.ite (.cmp .notEqual (lv (nm "isb")) (cw 0)) ivBlob .skip)
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))) z (by decide_cbv) (by rw [hz.1])
  subst z
  rw [liveHp_eq hh.2.1]
  have heq : q.hp + 400 ≤ liveHp st ∧ liveHp st ≤ heapEnd := by
    rw [liveHp_eq hp']
    exact ⟨by omega, hord.2.1⟩
  unfold liveHp gword
  rw [hg]
  exact heq

private def ivRank (N : BitVec 64) (s : State σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => (heapEnd - liveHp s + 16 * (N.toNat - I.toNat)) / 416
  | _ => 0

def bValidationHeap : Nat := (604947 + 1) * (bIvOuterTight + 1) + 0

theorem validation_cost :
    Inv.CalleeCostP σ guestCtx (nm "is_valid_versioned_hashes") IvPreG bValidationHeap := by
  have hF := foldOK_guestR (σ := σ)
  have hTxBlob : CalleeCost σ guestCtx (nm "tx_is_blob") 0 :=
    CompactCostReplay.accepted (f := nm "tx_is_blob") (B := 0) (by decide_cbv)
  have hTail0 : Cost σ guestCtx ivTail 0 := by
    unfold ivTail; exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_return _)).mono (by omega)
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ0, hG0, SI, hvs, hE0⟩ hg0
  subst hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := MemSafe.lookupCode_gen code_ivvh hl
  have hL0 : Trie.LV [(nm "si", .val (.word SI))] s0.locals := by
    intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    subst q; rw [hloc]; exact (hbind 0 (by decide) (by simp)).1
  obtain ⟨p0, hp0, hord0, -⟩ := id hG0
  have hArgs0 : ArgsOK Types.guestC Γ0 p0 ivSig.params [.val (.word SI)] := argsOK_any (by simp [ivSig]) rfl
  obtain ⟨ha, hh0⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS (WaveHelpers.capsOK_nil Types.guestC ivSig)
    hG0 hp0 hArgs0 (fun c hc => by cases hc)
  set a := actOf Types.guestC Hooks.guestHooksR ivSig [] [.val (.word SI)] s0 Γ0 p0
  set M0 := s0.memory
  set PL := rd M0 (SI + BitVec.ofNat 64 0)
  set A := rd M0 (PL + BitVec.ofNat 64 32)
  set N := rd M0 (PL + BitVec.ofNat 64 40)
  suffices H : Inv.CostP σ guestCtx
      (HJ a (Trie.LV [(nm "si", .val (.word SI))]) (fun Γ _ m => m = M0 ∧ IvE A N Γ m)) ivBody bValidationHeap from
    H s0 hs0 ⟨hL0, Γ0, p0, ext_refl _, hh0, rfl, hE0⟩ hg0
  unfold ivBody
  -- Peel the 7 `.dec` declarations, matching `Exb.iv_all`
  refine Inv.costP_dec fun s1 _ ⟨hL1, Γ1, q1, he1, hh1, hM1, hE1⟩ v1 hv1 _ => ?_
  have hv1' := iv_load hL1 (X := SI) (by simp) hv1; rw [hM1] at hv1'; subst v1
  refine (Inv.costP_dec (P := HJ a (Trie.LV [(nm "pl", .val (.word PL)), (nm "si", .val (.word SI))]) (fun Γ _ m => m = M0 ∧ IvE A N Γ m))
    fun s2 _ ⟨hL2, Γ2, q2, he2, hh2, hM2, hE2⟩ v2 hv2 _ => ?_).pre
    (fun t _ ht => by subst t; exact ⟨Trie.lv_new hL1 (by iv_fresh) _, Γ1, q1, he1,
      heap_congr (s := s1) ha.hH rfl rfl rfl rfl hh1, hM1, hE1⟩)
  have hv2' := iv_load hL2 (X := PL) (by simp) hv2; rw [hM2] at hv2'; subst v2
  refine (Inv.costP_dec (P := HJ a (Trie.LV [(nm "txs", .val (.word A)), (nm "pl", .val (.word PL)), (nm "si", .val (.word SI))]) (fun Γ _ m => m = M0 ∧ IvE A N Γ m))
    fun s3 _ ⟨hL3, Γ3, q3, he3, hh3, hM3, hE3⟩ v3 hv3 _ => ?_).pre
    (fun t _ ht => by subst t; exact ⟨Trie.lv_new hL2 (by iv_fresh) _, Γ2, q2, he2,
      heap_congr (s := s2) ha.hH rfl rfl rfl rfl hh2, hM2, hE2⟩)
  have hv3' := iv_load hL3 (X := PL) (by simp) hv3; rw [hM3] at hv3'; subst v3
  refine (Inv.costP_dec (P := HJ a (Trie.LV [(nm "ntx", .val (.word N)), (nm "txs", .val (.word A)), (nm "pl", .val (.word PL)), (nm "si", .val (.word SI))]) (fun Γ _ m => m = M0 ∧ IvE A N Γ m))
    fun s4 _ ⟨hL4, Γ4, q4, he4, hh4, hM4, hE4⟩ _ _ _ => ?_).pre
    (fun t _ ht => by subst t; exact ⟨Trie.lv_new hL3 (by iv_fresh) _, Γ3, q3, he3,
      heap_congr (s := s3) ha.hH rfl rfl rfl rfl hh3, hM3, hE3⟩)
  refine (Inv.costP_dec (P := HJ a (Trie.LV [(nm "ntx", .val (.word N)), (nm "txs", .val (.word A)), (nm "pl", .val (.word PL)), (nm "si", .val (.word SI))]) (fun Γ _ m => m = M0 ∧ IvE A N Γ m))
    fun s5 _ ⟨hL5, Γ5, q5, he5, hh5, hM5, hE5⟩ _ _ _ => ?_).pre
    (fun t _ ht => by subst t; exact ⟨Trie.lv_set hL4 (by iv_fresh) _, Γ4, q4, he4,
      heap_congr (s := s4) ha.hH rfl rfl rfl rfl hh4, hM4, hE4⟩)
  refine (Inv.costP_dec (P := HJ a (Trie.LV [(nm "ntx", .val (.word N)), (nm "txs", .val (.word A)), (nm "pl", .val (.word PL)), (nm "si", .val (.word SI))]) (fun Γ _ m => m = M0 ∧ IvE A N Γ m))
    fun s6 _ ⟨hL6, Γ6, q6, he6, hh6, hM6, hE6⟩ _ _ _ => ?_).pre
    (fun t _ ht => by subst t; exact ⟨Trie.lv_set hL5 (by iv_fresh) _, Γ5, q5, he5,
      heap_congr (s := s5) ha.hH rfl rfl rfl rfl hh5, hM5, hE5⟩)
  refine (Inv.costP_dec (P := HJ a (Trie.LV [(nm "ntx", .val (.word N)), (nm "txs", .val (.word A)), (nm "pl", .val (.word PL)), (nm "si", .val (.word SI))]) (fun Γ _ m => m = M0 ∧ IvE A N Γ m))
    fun s7 _ ⟨hL7, Γ7, q7, he7, hh7, hM7, hE7⟩ vi hvi _ => ?_).pre
    (fun t _ ht => by subst t; exact ⟨Trie.lv_set hL6 (by iv_fresh) _, Γ6, q6, he6,
      heap_congr (s := s6) ha.hH rfl rfl rfl rfl hh6, hM6, hE6⟩)
  rw [ev_cw] at hvi; cases hvi
  refine Inv.CostP.pre (P := HJ a (ivL A N) (fun Γ _ m => IvE A N Γ m))
    (Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost hTail0)) ?_
  · -- `ivLoop` via `Inv.costP_while` + `Exb.iv_outer`
    unfold ivLoop
    refine Inv.costP_while (I := HJ a (ivL A N) (fun Γ _ m => IvE A N Γ m))
      (ivRank N) 604947 (fun u ⟨hL, Γ, q, he, hh, hE⟩ =>
        ⟨hL, Γ, q, he, heap_congr (s := u) ha.hH rfl rfl rfl rfl hh, hE⟩)
      (fun _ => rfl) ?_ ?_ ?_ ?_
    · -- Body cost under `HJ a (ivL A N) (IvE A N) ∧ CondTrue (i < ntx)`
      unfold ivOuter bIvOuterTight
      refine Band.costP_decCall (decode_transaction_cost_tight (σ := σ)) ?_ (funSpec_true _) ?_
      · intro u _ ⟨⟨⟨I, hIN, hI63, hL⟩, Γ, q, he, hh, hE⟩, hc⟩ vs' hvs' cal'
        have hlt := Aw.less_lt (x := I) (y := N) hI63
          (cmp_true' (Trie.lv_ev hL (x := nm "i") (v := .val (.word I)) (by simp [ivKvI]))
            (Trie.lv_ev hL (x := nm "ntx") (v := .val (.word N)) (by simp [ivKvI, ivKvA])) hc)
        exact ⟨⟨Γ, g_of_heap ha rfl rfl hh cal'⟩, iv_slpre rfl hL hh hE hlt.2 hvs' cal'⟩
      · intro _ _ _ _ _ _ _ _ _ _ _
        exact Inv.costP_of_cost (cost_decCall hTxBlob (cost_seq (cost_ite PayloadDecoder.ivBlob_cost cost_skip) (cost_assign _ _ _)))
    · -- Invariant preservation via `Exb.iv_outer`
      intro u hu ⟨⟨⟨I, hIN, hI63, hL⟩, Γ, q, he, hh, hE⟩, hc⟩ _ hcomp
      have hlt := Aw.less_lt (x := I) (y := N) hI63
        (cmp_true' (Trie.lv_ev hL (x := nm "i") (v := .val (.word I)) (by simp [ivKvI]))
          (Trie.lv_ev hL (x := nm "ntx") (v := .val (.word N)) (by simp [ivKvI, ivKvA])) hc)
      have hq := iv_outer ha rfl rfl rfl rfl hlt.2 hlt.1 u hu
        ⟨hL, Γ, q, he, hh, hE⟩
        (by rcases hcomp with h | h <;> rw [h] <;> simp [Good])
      rcases hcomp with h | h
      · exact hq.1 h
      · exfalso
        have hab := (hq.2 .continue h).1
        rcases hab with ⟨_, heq⟩ | ⟨_, _, heq⟩ | ⟨_, heq⟩ <;> cases heq
    · intro u _ ⟨⟨I, _, _, hL⟩, Γ, q, _, hh, hE⟩ _
      have hi : u.locals.lookup (nm "i") = some (.val (.word I)) := hL (nm "i", .val (.word I)) (by simp [ivKvI])
      have hord := heap_ord hh
      have hlo : heapBase + 16 * N.toNat ≤ q.hp := by
        rcases hE.1 with h0 | ⟨o, ho, hb, ht, hsz, _⟩
        · simpa [h0] using hord.1
        have hlive := ((Ra.layout_heap (a := a) rfl hh).1 o ho).2.2.2.2
        rw [ht, show (Types.guestC.ty Types.tSLA).region = .heap from rfl] at hlive
        simp only [Region.Live] at hlive
        omega
      have hhi := hord.2.1
      simp only [ivRank, hi, liveHp_eq hh.2.1]
      unfold heapBase at hlo
      unfold heapEnd at hhi ⊢
      omega
    · -- `ivRank N` strictly decreases
      intro k u hu ⟨⟨⟨I, hIN, hI63, hL⟩, Γ, q, _, hh, hE⟩, hc, hk⟩ _ hcomp
      have hlt := Aw.less_lt (x := I) (y := N) hI63
        (cmp_true' (Trie.lv_ev hL (x := nm "i") (v := .val (.word I)) (by simp [ivKvI]))
          (Trie.lv_ev hL (x := nm "ntx") (v := .val (.word N)) (by simp [ivKvI, ivKvA])) hc)
      have hi : u.locals.lookup (nm "i") = some (.val (.word I)) := hL (nm "i", .val (.word I)) (by simp [ivKvI])
      have hi' := IvvhCost.outer_steps u I hi hcomp
      have hI1 : (I + 1).toNat = I.toNat + 1 := by
        have h1 : (1 : BitVec 64).toNat = 1 := rfl
        rw [BitVec.toNat_add, h1]; omega
      have hstep := ivRise ha rfl rfl rfl hu hL hh hE hlt.2 hcomp
      have hiN := hlt.2
      simp only [ivRank, hi] at hk
      simp only [ivRank, hi', hI1]
      omega
  · rintro t _ rfl
    refine ⟨⟨0#64, Nat.zero_le _, by decide, Trie.lv_mono (Trie.lv_new hL7 (by iv_fresh) _) ?_⟩,
      Γ7, q7, he7, heap_congr (s := s7) ha.hH rfl rfl rfl rfl hh7, hE7⟩
    intro p hp
    simp only [ivKvI, ivKvA, List.mem_cons, List.not_mem_nil, or_false] at hp ⊢
    rcases hp with rfl | rfl | rfl <;> simp

#eval bValidationHeap
#print axioms validation_cost

end InitECandidate.Solver.Tight2
