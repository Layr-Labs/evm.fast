import InitECandidate.Solver.Keccak.F
import InitECandidate.Solver.Improvements.ReceiptBloomCall
import InitECandidate.Solver.Copy.Zero

/-!
# Short `keccak256` and `add_to_bloom` over the constant-bound keccak prices

* `tblK`: the walk table with `keccak_f1600 ≤ kfP` and `keccak_absorb_block ≤ kaP` (`Keccak/F.lean`) in front;
  `costFinK` / `cost_guest_costAK` the analyzer over it.
* `small_callee`: `keccak256(p, n, out)` with `n ≤ 32` (`ShortArg 1`) skips the absorb loop (as in
  `ReceiptSmallHash`) and costs `smallP` (was `3.3 × 10^20`).
* `bloom_callee`: `add_to_bloom(out, e, n)` with `n ≤ 32` costs `bloomP`: the hash and the
  `while idx < 6 { …; idx = idx + 2 }` loop with its constant bound (`loopInitK_cost`, was `2^64 + 2`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Keccak
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe
open ReceiptSmallHash (ShortArg LengthIs length_set length_kept)

variable {σ : Type}

/-! ## The table -/

def kL : List (MlS × Nat) := [(nm "keccak_f1600", kfP), (nm "keccak_absorb_block", kaP)]

def tblK (g : MlS) : Option Nat :=
  match kL.lookup g with
  | some B => some B
  | none => InitECandidate.Solver.Walk.tblH g

theorem lookup_mem' {f : MlS} {B : Nat} : ∀ {l : List (MlS × Nat)}, l.lookup f = some B → (f, B) ∈ l
  | [], h => by simp at h
  | (a, b) :: t, h => by
    simp only [List.lookup] at h
    split at h
    · rename_i he
      cases h
      have := beq_iff_eq.mp he
      subst this
      exact List.mem_cons_self ..
    · exact List.mem_cons_of_mem _ (lookup_mem' h)

theorem tblK_sound : TblSound σ guestCtx tblK := by
  intro g B hg
  unfold tblK at hg
  split at hg
  · rename_i B' hB
    cases hg
    have hm := lookup_mem' hB
    simp only [kL, List.mem_cons, Prod.mk.injEq, List.not_mem_nil, or_false] at hm
    rcases hm with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
    · exact kf_callee
    · exact ka_callee
  · exact InitECandidate.Solver.Walk.tblH_sound g B hg

def costFinK (p : ProgHOL 64) : Option Nat :=
  costA tblK (fun g => Shards.finalState.2.1.contains g)
    (fun g => (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g)) p

theorem cost_guest_costAK {p : ProgHOL 64} {B : Nat} (h : costFinK p = some B) : Cost σ guestCtx p B := by
  obtain ⟨-, hef, hefz⟩ := Shards.finalState_sound_guest (σ := σ)
  have hefz' : ∀ g, (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g) = true →
      EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  exact costA_sound tblK_sound hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
    (InitECandidate.Solver.Spec.p256Rule guestCtx_code) p B h

/-! ## `keccak256` with a short input -/

theorem block_guard_false {s : State σ} {n : BitVec 64}
    (hn : LengthIs n s) (hi : s.locals.lookup (nm "i") = some (.val (.word 0)))
    (hsmall : n.toNat ≤ 32) :
    ev s kCond = some (.val (.word 0)) := by
  have hn' : ev s (lv (nm "n")) = some (.val (.word n)) := ev_lv' hn
  have hi' : ev s (lv (nm "i")) = some (.val (.word 0)) := ev_lv' hi
  have hlt : n.toNat < (136 : BitVec 64).toNat := by
    change n.toNat < 136
    omega
  have hcmp : wordCmpHOL .notLower n (136 : BitVec 64) = false := by
    have hword : n < (136 : BitVec 64) := hlt
    change (!(decide (n < (136 : BitVec 64)))) = false
    rw [decide_eq_true hword]
    rfl
  unfold kCond
  rw [ev_cmp hn' (ev_add2 hi' (ev_cw s 136))]
  rw [show (0 : BitVec 64) + BitVec.ofNat 64 136 = 136 from rfl, hcmp]
  all_goals rfl

abbrev smallA : Nat := 137438953509
abbrev smallT : Nat := 412316860700
abbrev smallP : Nat := smallA + (0 + smallT)

theorem small_body {n : BitVec 64} (hsmall : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (LengthIs n) kBody smallP := by
  unfold kBody
  refine Inv.costP_dec fun s _ hn v _ _ => ?_
  refine Inv.CostP.pre (P := LengthIs n) ?_ ?_
  · refine Inv.costP_seq (Ba := smallA) (Bb := 0 + smallT)
      (Inv.costP_of_cost (cost_guest_costAK (by decide_cbv)))
      (length_kept (keepsB_sound _ _ (by rfl))) ?_
    refine Inv.costP_dec fun s _ hn v hv _ => ?_
    rw [ev_cw] at hv
    cases hv
    have htail : Cost σ guestCtx
        (.dec (nm "rem") .one (.op .sub [lv (nm "n"), lv (nm "i")]) kTail) smallT :=
      cost_guest_costAK (by decide_cbv)
    refine Inv.costP_seq (Ba := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost htail)
    intro t _ ht _
    subst t
    have hguard : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) kCond =
        some (.val (.word 0#64)) :=
      block_guard_false (length_set (by decide) hn _) (lk_set_self _ _ _) hsmall
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    simp only [ev] at hguard
    simp [hguard]
  · intro t _ ht
    subst t
    exact length_set (by decide) hn _

theorem small_callee : Inv.CalleeCostP σ guestCtx (nm "keccak256") (fun vs _ => ShortArg 1 vs) smallP := by
  intro vs body callee rs hlookup s hctx ⟨hloc, n, hn, hsmall⟩ hgood
  rw [guestCtx_code] at hlookup
  obtain ⟨rfl, _, A, B, C, rfl, _, hshape, _, _, hb, _⟩ :=
    Inv.lookupCode_three_full code_keccak256 (by decide) (by decide) (by decide) hlookup
  obtain ⟨n', rfl⟩ := val_of_shapeEq_one hshape
  simp only [argW, InitECandidate.Solver.MemSafe.wordOf,
    List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hn
  subst n'
  have hnloc : LengthIs n s := by
    unfold LengthIs
    rw [hloc]
    exact hb
  exact small_body hsmall s hctx hnloc hgood

/-! ## `add_to_bloom` -/

theorem ab_steps : Steps σ Aw.idxN (· + BitVec.ofNat 64 2) Aw.abLoop := by
  unfold Aw.abLoop
  refine steps_dec (by decide) (steps_dec (by decide) (steps_dec (by decide) (steps_dec (by decide) ?_)))
  exact steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv)) (steps_add_k _ 2)

abbrev abLP : Nat := 0
abbrev abRP : Nat := 1
abbrev abTail : Nat := (6 + 2 + 1) * (abLP + 1) + abRP
abbrev bloomP : Nat := 1 + 0 + (1 + 2 + ((1 + smallP + 0) + abTail))

theorem bind_keeps_length {x f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {n : BitVec 64} {Bf Bk : Nat}
    (hne : x ≠ nm "n") (hf : CalleeCost σ guestCtx f Bf)
    (hk : Inv.CostP σ guestCtx (LengthIs n) k Bk) :
    Inv.CostP σ guestCtx (LengthIs n) (.decCall x .one f args k) (1 + Bf + Bk) := by
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hf)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true f) ?_
  intro s _ hn _ _ _ v st _ _ _
  exact hk.pre fun t _ ht => by
    subst t
    exact length_set hne (s := { st with locals := s.locals }) hn v

theorem ab_body {n : BitVec 64} (hsmall : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (LengthIs n) Aw.abBody bloomP := by
  unfold Aw.abBody bloomP
  refine bind_keeps_length (x := Aw.markN) (by decide)
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "heap_mark") (B := 0) (by rfl)) ?_
  refine bind_keeps_length (x := Helpers.hN) (by decide)
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "alloc") (B := 2) (by rfl)) ?_
  have hhash : Inv.CostP σ guestCtx (LengthIs n)
      (callD (nm "keccak256") [lv Aw.entryN, lv Helpers.nN, lv Helpers.hN]) (1 + smallP + 0) := by
    refine Inv.costP_callD small_callee ?_
    intro s _ hn vs hvs callee
    obtain ⟨a, b, c, rfl, _, hb, _⟩ := evs_three_inv' hvs
    have he : ev s (lv Helpers.nN) = some (.val (.word n)) := ev_lv' hn
    rw [he] at hb
    cases hb
    exact ⟨n, rfl, hsmall⟩
  have htail : Cost σ guestCtx
      (.dec Aw.idxN .one (cw 0) (.seq (.while (.cmp .less (lv Aw.idxN) (cw 6)) Aw.abLoop)
        (.seq (callD (nm "heap_release") [lv Aw.markN]) (.return (cw 0))))) abTail :=
    loopInitK_cost (c := BitVec.ofNat 64 6) (k := 2) (by decide) (by decide)
      (cost_guest_costAK (p := Aw.abLoop) (by decide_cbv)) (noContB_sound _ (by decide_cbv)) ab_steps
      (cost_guest_costAK (by decide_cbv))
  exact Inv.costP_seq (R := fun _ => True) hhash (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost htail)

theorem bloom_callee : Inv.CalleeCostP σ guestCtx (nm "add_to_bloom") (fun vs _ => ShortArg 2 vs) bloomP := by
  intro vs body callee rs hlookup s hctx ⟨hloc, n, hn, hsmall⟩ hgood
  rw [guestCtx_code] at hlookup
  obtain ⟨rfl, _, A, B, C, rfl, _, _, hshape, _, _, hc⟩ :=
    Inv.lookupCode_three_full Aw.code_add_to_bloom (by decide) (by decide) (by decide) hlookup
  obtain ⟨n', rfl⟩ := val_of_shapeEq_one hshape
  simp only [argW, InitECandidate.Solver.MemSafe.wordOf, List.getElem?_cons_succ, List.getElem?_cons_zero,
    Option.some.injEq] at hn
  subst n'
  have hnloc : LengthIs n s := by
    unfold LengthIs
    rw [hloc]
    exact hc
  exact ab_body hsmall s hctx hnloc hgood

/-! ## Fast `keccak256` and `add_to_bloom` using `Copy.memzero_small` and `Copy.memcpy_small` -/

private theorem call_memzero_const (a : ExpHOL 64) (k : Nat) (hk : k ≤ 4096) :
    Cost σ guestCtx (callD (nm "memzero") [a, cw k]) (1 + Copy.smallCopy + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (Copy.memzero_small (X := guestCtx) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, rfl, _, h1⟩ := evs_two_inv' hvs
  rw [ev_cw] at h1
  cases h1
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hk⟩

private theorem call_memcpy_const (a b : ExpHOL 64) (k : Nat) (hk : k ≤ 4096) :
    Cost σ guestCtx (callD (nm "memcpy") [a, b, cw k]) (1 + Copy.smallCopy + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (Copy.memcpy_small (X := guestCtx) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, v2, rfl, _, _, h2⟩ := evs_three_inv' hvs
  rw [ev_cw] at h2
  cases h2
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hk⟩

abbrev smallOutFast : Nat := max 0 (1 + Copy.smallCopy + 0)
abbrev smallTailFast : Nat :=
  (1 + Copy.smallCopy + 0) + ((1 + Copy.smallCopy + 0) + (0 + (0 + ((1 + kaP + 0) + (smallOutFast + 0)))))
abbrev smallPFast : Nat := (1 + Copy.smallCopy + 0) + (0 + smallTailFast)
abbrev bloomPFast : Nat := 1 + 0 + (1 + 2 + ((1 + smallPFast + 0) + abTail))

private theorem kOutIte_fast : Cost σ guestCtx kOutIte smallOutFast := by
  unfold kOutIte smallOutFast
  refine cost_ite ?_ (call_memcpy_const _ _ 32 (by decide))
  exact cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_store _ _)))

private theorem kTail_fast {n : BitVec 64} (hsmall : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "rem") = some (.val (.word n))) kTail smallTailFast := by
  unfold kTail smallTailFast
  refine Inv.costP_seq (R := fun s => s.locals.lookup (nm "rem") = some (.val (.word n)))
    (Inv.costP_of_cost (call_memzero_const _ 136 (by decide)))
    (fun s _ hrem _ hr => by
      have hk := keepsB_sound (σ := σ) (nm "rem") (callD (nm "memzero") [gv (nm "keccak_pad"), cw 136]) (by rfl) s (Or.inl hr)
      rwa [hk]) ?_
  have hmc : Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "rem") = some (.val (.word n)))
      (callD (nm "memcpy") [gv (nm "keccak_pad"), .op .add [lv (nm "p"), lv (nm "i")], lv (nm "rem")])
      (1 + Copy.smallCopy + 0) := by
    refine Inv.costP_callD (Copy.memcpy_small (X := guestCtx) guestCtx_code) ?_
    intro s _ hrem vs hvs _
    obtain ⟨v0, v1, v2, rfl, _, _, h2⟩ := evs_three_inv' hvs
    rw [ev_lv' hrem] at h2
    cases h2
    exact ⟨n, rfl, by omega⟩
  have hrest : Cost σ guestCtx
      (.seq (.storeByte (.op .add [gv (nm "keccak_pad"), lv (nm "rem")]) (cw 1))
        (.seq (.storeByte (.op .add [gv (nm "keccak_pad"), cw 135])
            (.op .or [.loadByte (.op .add [gv (nm "keccak_pad"), cw 135]), cw 128]))
          (.seq (callD (nm "keccak_absorb_block") [lv (nm "stp"), gv (nm "keccak_pad")])
            (.seq kOutIte (.return (cw 0))))))
      (0 + (0 + ((1 + kaP + 0) + (smallOutFast + 0)))) :=
    cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _)
      (cost_seq (cost_call ka_callee (by intro _ _ _ _ h; cases h))
        (cost_seq kOutIte_fast (cost_return _))))
  exact Inv.costP_seq (R := fun _ => True) hmc (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hrest)

theorem small_body_fast {n : BitVec 64} (hsmall : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (LengthIs n) kBody smallPFast := by
  unfold kBody smallPFast
  refine Inv.costP_dec fun s _ hn v _ _ => ?_
  refine Inv.CostP.pre (P := LengthIs n) ?_ ?_
  · refine Inv.costP_seq (Ba := 1 + Copy.smallCopy + 0) (Bb := 0 + smallTailFast)
      (Inv.costP_of_cost (call_memzero_const _ 200 (by decide)))
      (length_kept (keepsB_sound _ _ (by rfl))) ?_
    refine Inv.costP_dec fun s _ hn v hv _ => ?_
    rw [ev_cw] at hv
    cases hv
    have hrem : Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite (nm "i") (.val (.word 0#64)) s)
        (.dec (nm "rem") .one (.op .sub [lv (nm "n"), lv (nm "i")]) kTail) smallTailFast := by
      refine Inv.costP_dec fun t _ ht w hw _ => ?_
      subst ht
      have hn' : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) (lv (nm "n")) = some (.val (.word n)) :=
        ev_lv' (length_set (by decide) hn _)
      have hi' : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) (lv (nm "i")) = some (.val (.word 0#64)) :=
        ev_lv' (lk_set_self _ _ _)
      have hsub : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) (.op .sub [lv (nm "n"), lv (nm "i")]) =
          some (.val (.word (n - 0#64))) := ev_sub2 hn' hi'
      rw [hsub] at hw
      cases hw
      refine (kTail_fast (n := n) hsmall).pre ?_
      intro u _ hu
      subst hu
      simpa using lk_set_self (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) (nm "rem") (.val (.word (n - 0#64)))
    refine Inv.costP_seq (Ba := 0) (R := fun t => t = setVarHOLFinite (nm "i") (.val (.word 0#64)) s) ?_ ?_ hrem
    · intro t _ ht _
      subst t
      have hguard : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) kCond =
          some (.val (.word 0#64)) :=
        block_guard_false (length_set (by decide) hn _) (lk_set_self _ _ _) hsmall
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      simp only [ev] at hguard
      simp [hguard]
    · intro t _ ht _ _
      subst t
      have hguard : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) kCond =
          some (.val (.word 0#64)) :=
        block_guard_false (length_set (by decide) hn _) (lk_set_self _ _ _) hsmall
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      simp only [ev] at hguard
      simp [hguard]
  · intro t _ ht
    subst t
    exact length_set (by decide) hn _

theorem small_callee_fast : Inv.CalleeCostP σ guestCtx (nm "keccak256") (fun vs _ => ShortArg 1 vs) smallPFast := by
  intro vs body callee rs hlookup s hctx ⟨hloc, n, hn, hsmall⟩ hgood
  rw [guestCtx_code] at hlookup
  obtain ⟨rfl, _, A, B, C, rfl, _, hshape, _, _, hb, _⟩ :=
    Inv.lookupCode_three_full code_keccak256 (by decide) (by decide) (by decide) hlookup
  obtain ⟨n', rfl⟩ := val_of_shapeEq_one hshape
  simp only [argW, InitECandidate.Solver.MemSafe.wordOf,
    List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hn
  subst n'
  exact small_body_fast hsmall s hctx (by unfold LengthIs; rw [hloc]; exact hb) hgood

theorem ab_body_fast {n : BitVec 64} (hsmall : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (LengthIs n) Aw.abBody bloomPFast := by
  unfold Aw.abBody bloomPFast
  refine bind_keeps_length (x := Aw.markN) (by decide)
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "heap_mark") (B := 0) (by rfl)) ?_
  refine bind_keeps_length (x := Helpers.hN) (by decide)
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "alloc") (B := 2) (by rfl)) ?_
  have hhash : Inv.CostP σ guestCtx (LengthIs n)
      (callD (nm "keccak256") [lv Aw.entryN, lv Helpers.nN, lv Helpers.hN]) (1 + smallPFast + 0) := by
    refine Inv.costP_callD small_callee_fast ?_
    intro s _ hn vs hvs callee
    obtain ⟨a, b, c, rfl, _, hb, _⟩ := evs_three_inv' hvs
    have he : ev s (lv Helpers.nN) = some (.val (.word n)) := ev_lv' hn
    rw [he] at hb
    cases hb
    exact ⟨n, rfl, hsmall⟩
  have htail : Cost σ guestCtx
      (.dec Aw.idxN .one (cw 0) (.seq (.while (.cmp .less (lv Aw.idxN) (cw 6)) Aw.abLoop)
        (.seq (callD (nm "heap_release") [lv Aw.markN]) (.return (cw 0))))) abTail :=
    loopInitK_cost (c := BitVec.ofNat 64 6) (k := 2) (by decide) (by decide)
      (cost_guest_costAK (p := Aw.abLoop) (by decide_cbv)) (noContB_sound _ (by decide_cbv)) ab_steps
      (cost_guest_costAK (by decide_cbv))
  exact Inv.costP_seq (R := fun _ => True) hhash (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost htail)

theorem bloom_callee_fast : Inv.CalleeCostP σ guestCtx (nm "add_to_bloom") (fun vs _ => ShortArg 2 vs) bloomPFast := by
  intro vs body callee rs hlookup s hctx ⟨hloc, n, hn, hsmall⟩ hgood
  rw [guestCtx_code] at hlookup
  obtain ⟨rfl, _, A, B, C, rfl, _, _, hshape, _, _, hc⟩ :=
    Inv.lookupCode_three_full Aw.code_add_to_bloom (by decide) (by decide) (by decide) hlookup
  obtain ⟨n', rfl⟩ := val_of_shapeEq_one hshape
  simp only [argW, InitECandidate.Solver.MemSafe.wordOf, List.getElem?_cons_succ, List.getElem?_cons_zero,
    Option.some.injEq] at hn
  subst n'
  exact ab_body_fast hsmall s hctx (by unfold LengthIs; rw [hloc]; exact hc) hgood

end InitECandidate.Solver.Keccak
