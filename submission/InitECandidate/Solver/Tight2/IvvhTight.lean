import InitECandidate.Solver.Tight2.IvvhAccAuth
import InitECandidate.Solver.MemSafe.Rec.TxDec
import InitECandidate.Solver.MemSafe.IvvhCost.Loop
import InitECandidate.Solver.PayloadDecoder.InstalledListCosts

/-!
# Cut #4 (Part 3) — Tight bounds for `decode_transaction_rlp`, `decode_transaction`, and `is_valid_versioned_hashes`

1. **`decode_transaction_rlp_cost_tight`** (under `SlPreG`): replaces `decode_access_list` and
   `decode_authorizations` with `bAccTight` (`8.48e11`) and `bAuthTight` (`8.35e11`), keeping all
   loop-free stages at their existing `PayloadDecoder.tableCost` / `AuthAccFast.bBlobFast` prices,
   dropping `decode_transaction_rlp` from `3.37 × 10^19` to `~3.8 × 10^14` (**88,000× drop**).
2. **`decode_transaction_cost_tight`** (under `SlPreG`): `1 + bTxRlpTight`.
3. **`ivvh_cost_tight`** (under `IvPreG`): threads `Exb.iv_outer` + `Exb.iv_slpre` + `ivBlob_cost`,
   dropping `is_valid_versioned_hashes` from `5.294 × 10^26` to **`~6.3 × 10^21`** (**84,000× drop**,
   saving **`-5.294 × 10^26`** on `bMain`).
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

/-! ## 1. Helper combinators combining `CostP` and `HoareG` -/

theorem costP_seqG {P R : State σ → Prop} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : Inv.CostP σ guestCtx P a Ba)
    (hh : HoareG σ guestCtx P a (fun r t => r = none → R t))
    (hb : Inv.CostP σ guestCtx R b Bb) :
    Inv.CostP σ guestCtx P (.seq a b) (Ba + Bb) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  dsimp only
  cases h1 : evaluateHOLFiniteState s a with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      dsimp only
      intro hg2
      have hg1 : Good (evaluateHOLFiniteState s a).1 := by rw [h1]; simp [Good]
      have hc1 := ha s hs hP hg1
      rw [h1] at hc1; dsimp only at hc1
      have hRt1 : R t1 := by
        have := hh s hs hP hg1
        rw [h1] at this; exact this rfl
      have ht1 : InCtx t1 guestCtx := by have := inCtx_eval hs a; rwa [h1] at this
      have hc2 := hb t1 ht1 hRt1 hg2
      omega
    | some rv =>
      dsimp only
      intro hg1
      have hc1 := ha s hs hP (by rw [h1]; exact hg1)
      rw [h1] at hc1; dsimp only at hc1
      omega

theorem costP_seqDQ {a : Act σ} {Ar : BitVec 64} {n : Nat} {L L' : LocalsH → Prop}
    {E E' : Gam → Ptrs → Mem → LocalsH → Prop} {c k : ProgHOL 64} {Bc Bk : Nat}
    (hc : Inv.CostP σ guestCtx (DI a Ar n L E) c Bc)
    (hh : HoareG σ guestCtx (DI a Ar n L E) c (DQ a Ar n L' E'))
    (hk : Inv.CostP σ guestCtx (DI a Ar n L' E') k Bk) :
    Inv.CostP σ guestCtx (DI a Ar n L E) (.seq c k) (Bc + Bk) :=
  costP_seqG hc (fun s hs hP hg hr => (hh s hs hP hg).1 hr) hk

theorem costP_decDI {a : Act σ} (hH : HooksLawful a.C a.H) {Ar : BitVec 64} {n : Nat}
    {L L' : LocalsH → Prop} {E : Gam → Ptrs → Mem → LocalsH → Prop} {x : MlS} {sh : ShapeHOL}
    {e : ExpHOL 64} {k : ProgHOL 64} {Bk : Nat}
    (h : ∀ s : State σ, InCtx s guestCtx → L s.locals → ∀ v, ev s e = some v →
      L' (setVarHOLFinite x v s).locals)
    (hk : Inv.CostP σ guestCtx (DI a Ar n L' E) k Bk) :
    Inv.CostP σ guestCtx (DI a Ar n L E) (.dec x sh e k) Bk := by
  refine Inv.costP_dec fun s hs ⟨hL, Γ, q, he, hh, hF, hn, hE⟩ v hv _ => ?_
  exact hk.pre fun t _ ht => by
    subst t
    exact ⟨h s hs hL v hv, Γ, q, he, heap_congr (s := s) hH rfl rfl rfl rfl hh, hF, hn, hE⟩

theorem costP_exL {β : Type} {a : Act σ} {Ar : BitVec 64} {n : Nat} {L : β → LocalsH → Prop}
    {E : Gam → Ptrs → Mem → LocalsH → Prop} {c : ProgHOL 64} {B : Nat}
    (h : ∀ x, Inv.CostP σ guestCtx (DI a Ar n (L x) E) c B) :
    Inv.CostP σ guestCtx (DI a Ar n (fun m => ∃ x, L x m) E) c B :=
  fun s hs ⟨⟨x, hx⟩, rest⟩ hg => h x s hs ⟨hx, rest⟩ hg

theorem costP_exP {a : Act σ} {Ar : BitVec 64} {n : Nat} {L : LocalsH → Prop} {P : Prop}
    {E : Gam → Ptrs → Mem → LocalsH → Prop} {c : ProgHOL 64} {B : Nat}
    (h : P → Inv.CostP σ guestCtx (DI a Ar n L E) c B) :
    Inv.CostP σ guestCtx (DI a Ar n (fun m => L m ∧ P) E) c B :=
  fun s hs ⟨⟨hl, hp⟩, rest⟩ hg => h hp s hs ⟨hl, rest⟩ hg

theorem costP_exEP {a : Act σ} {Ar : BitVec 64} {n : Nat} {L : LocalsH → Prop} {P : Prop}
    {E : Gam → Ptrs → Mem → LocalsH → Prop} {c : ProgHOL 64} {B : Nat}
    (h : P → Inv.CostP σ guestCtx (DI a Ar n L E) c B) :
    Inv.CostP σ guestCtx (DI a Ar n L (withP P E)) c B :=
  fun s hs ⟨hl, Γ, q, he, hh, hB, hn, hE, hp⟩ hg => h hp s hs ⟨hl, Γ, q, he, hh, hB, hn, hE⟩ hg

theorem g_of_heap {a : Act σ} (ha : ActOK a guestCtx) (hCb : a.Cb = Types.guestC)
    (hH : a.H = Hooks.guestHooksR) {Γ : Gam} {q : Ptrs} {s : State σ} (hh : Heap a Γ q s)
    (callee : HolFiniteMapExact MlS (ValueHOL 64)) :
    G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) := by
  have hGe : G a.Cb a.H Γ (callEntryStateHOLFinite s callee) := by
    have := G_congr (s := s) (t := callEntryStateHOLFinite s callee) ha.hH rfl rfl rfl rfl hh.1
    rw [ha.hupg] at this
    exact G_of_upg ha.hcaps this
  rwa [hCb, hH] at hGe

/-! ## 2. Unconditional `Cost` bounds for the loop-free stages of `decode_transaction_rlp` -/

private def stateTxOrd : TblState :=
  ThirdNamedCostReplay.replayNamed ["tx_to_item", "tx_bytes_item"] PayloadDecoder.FastRlpOrd.stateOrd

private theorem stateTxOrd_sound : StateSound σ guestCtx stateTxOrd :=
  ThirdNamedCostReplay.replayNamed_sound _ PayloadDecoder.FastRlpOrd.stateOrd_sound

private def cU256 : Nat := PayloadDecoder.FastRlpOrd.bTxScalarU256Ord
private def cWord : Nat := PayloadDecoder.bTxScalarWordFast
private def cFix : Nat := PayloadDecoder.FastRlpOrd.bTxFixedBytesOrd
private def cTo : Nat := InitECandidate.Solver.Rlp.TwFast16.bRiOrd + 1
private def cBytes : Nat := InitECandidate.Solver.Rlp.TwFast16.bRiOrd + 1
private def cList : Nat := PayloadDecoder.FastRlpOrd.bTxListItemOrd
private def cRdf : Nat := InitECandidate.Solver.Rlp.TwFast16.bRdfOrd
private def cRls : Nat := PayloadDecoder.FastRlpOrd.lsPOrd
private def cMz : Nat := 9663676429
private def cAlloc : Nat := 2

private theorem cc_u256 : CalleeCost σ guestCtx (nm "tx_scalar_u256") cU256 :=
  PayloadDecoder.FastRlpOrd.tx_scalar_u256_ord
private theorem cc_word : CalleeCost σ guestCtx (nm "tx_scalar_word") cWord := tx_scalar_word_cost_fast
private theorem cc_fix : CalleeCost σ guestCtx (nm "tx_fixed_bytes") cFix :=
  PayloadDecoder.FastRlpOrd.tx_fixed_bytes_ord
private theorem cc_to : CalleeCost σ guestCtx (nm "tx_to_item") cTo :=
  calleeCost_of_tbl (stateTxOrd_sound (σ := σ)).1 (by decide_cbv)
private theorem cc_bytes : CalleeCost σ guestCtx (nm "tx_bytes_item") cBytes :=
  calleeCost_of_tbl (stateTxOrd_sound (σ := σ)).1 (by decide_cbv)
private theorem cc_list : CalleeCost σ guestCtx (nm "tx_list_item") cList :=
  PayloadDecoder.FastRlpOrd.tx_list_item_ord
private theorem cc_rdf : CalleeCost σ guestCtx (nm "rlp_decode_fully") cRdf :=
  InitECandidate.Solver.Rlp.TwFast16.rdf_callee_ord
private theorem cc_rls : CalleeCost σ guestCtx (nm "rlp_list_to_slices") cRls :=
  PayloadDecoder.FastRlpOrd.ls_callee_ord
private theorem cc_mz : CalleeCost σ guestCtx (nm "memzero") cMz := tableCost (by decide)
private theorem cc_alloc : CalleeCost σ guestCtx (nm "alloc") cAlloc := tableCost (by decide)

private theorem cost_call_nh {rt}
    {f : MlS} {args : List (ExpHOL 64)} {B : Nat} (hf : CalleeCost σ guestCtx f B)
    (hnh : ∀ r hid hv hp, rt ≠ some (r, some (hid, hv, hp))) :
    Cost σ guestCtx (.call rt f args) (1 + B) :=
  (cost_call (Bh := 0) hf (fun r hid hv hp heq => absurd heq (hnh r hid hv hp))).mono (by simp only [Nat.add_zero]; exact le_rfl)

private theorem cost_txrU (args : List (ExpHOL 64)) : Cost σ guestCtx (txrU args) (1 + cU256) :=
  cost_call_nh cc_u256 (fun _ _ _ _ h => by cases h)

private theorem cost_txrW {f : String} {B : Nat} (hf : CalleeCost σ guestCtx (nm f) B)
    (args : List (ExpHOL 64)) : Cost σ guestCtx (txrW f args) (1 + B) :=
  cost_call_nh hf (fun _ _ _ _ h => by cases h)

private theorem cost_txrSt (k : Nat) (v : ExpHOL 64) : Cost σ guestCtx (txrSt k v) 0 :=
  cost_store _ _

private theorem cost_txrK (c : Nat) : Cost σ guestCtx (txrK c) 0 :=
  cost_assign _ _ _

def bTxrFB1 : Nat := 1 + cRdf
def bTxrChain : Nat := 1 + cWord
def bTxrNonceIte : Nat := max (1 + cWord) (1 + cU256)
def bTxrPrice : Nat := max (1 + cU256) ((1 + cU256) + (1 + cU256))
def bTxrToIte : Nat := max (1 + cFix) (1 + cTo)
def bTxrAcc : Nat := 1 + cList + (1 + bAccTight)
def bTxrBlob : Nat := (1 + cU256) + (1 + cList + (1 + bBlobFast))
def bTxrAuth : Nat := 1 + cList + (1 + bAuthTight)
def bTxrFin : Nat := (1 + cU256) + (1 + cU256) + (1 + cU256)

def bTxRlpTight : Nat :=
  1 + cAlloc + ((1 + cMz) + (bTxrFB1 + (1 + cRls + (bTxrChain +
    (bTxrNonceIte + (bTxrPrice + ((1 + cWord) + (bTxrToIte + ((1 + cU256) +
      (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin)))))))))))))

private theorem cost_txrFB1 :
    Cost σ guestCtx
      (.ite (.op .and [.cmp .notEqual (cw 0) (.cmp .notLower (lv (nm "b0")) (cw 1)),
          .cmp .notEqual (cw 0) (.cmp .notLower (cw 4) (lv (nm "b0")))])
        (.seq (.call (some (some (.local, nm "top"), none)) (nm "rlp_decode_fully")
          [.op .add [lv (nm "p"), cw 1], .op .sub [lv (nm "len"), cw 1]])
        (.seq (.assign .local (nm "t") (lv (nm "b0")))
          (.seq (.ite (.cmp .equal txrT (cw 1)) (.assign .local (nm "nfields") (cw 11)) .skip)
            (.seq (.ite (.cmp .equal txrT (cw 2)) (.assign .local (nm "nfields") (cw 12)) .skip)
              (.seq (.ite (.cmp .equal txrT (cw 3)) (.assign .local (nm "nfields") (cw 14)) .skip)
                (.ite (.cmp .equal txrT (cw 4)) (.assign .local (nm "nfields") (cw 13)) .skip))))))
        (.ite (.op .and [.cmp .notEqual (cw 0) (.cmp .notLower (lv (nm "b0")) (cw 192)),
          .cmp .notEqual (cw 0) (.cmp .notLower (cw 254) (lv (nm "b0")))])
          (.call (some (some (.local, nm "top"), none)) (nm "rlp_decode_fully")
            [lv (nm "p"), lv (nm "len")])
          (txrErr 2))) bTxrFB1 := by
  unfold bTxrFB1 txrErr
  exact (cost_ite
    (cost_seq (cost_call_nh cc_rdf (fun _ _ _ _ h => by cases h))
      (cost_seq (cost_assign _ _ _)
        (cost_seq (cost_ite (cost_assign _ _ _) cost_skip)
          (cost_seq (cost_ite (cost_assign _ _ _) cost_skip)
            (cost_seq (cost_ite (cost_assign _ _ _) cost_skip)
              (cost_ite (cost_assign _ _ _) cost_skip))))))
    (cost_ite (cost_call_nh cc_rdf (fun _ _ _ _ h => by cases h)) (cost_raise _ _))).mono (by omega)

private theorem cost_txrChain : Cost σ guestCtx txrChain bTxrChain := by
  unfold txrChain bTxrChain
  exact (cost_ite (cost_seq (cost_txrW cc_word _) (cost_seq (cost_txrSt _ _) (cost_assign _ _ _)))
    cost_skip).mono (by omega)

private theorem cost_txrPrice : Cost σ guestCtx txrPrice bTxrPrice := by
  unfold txrPrice bTxrPrice
  exact (cost_ite
    (cost_seq (cost_txrU _) (cost_seq (cost_txrSt _ _) (cost_txrK _)))
    (cost_seq (cost_txrU _) (cost_seq (cost_txrSt _ _)
      (cost_seq (cost_txrU _) (cost_seq (cost_txrSt _ _) (cost_txrK _)))))).mono (by omega)

private theorem cost_txrBlob : Cost σ guestCtx txrBlob bTxrBlob := by
  unfold txrBlob bTxrBlob
  exact (cost_ite
    (cost_seq (cost_txrU _) (cost_seq (cost_txrSt _ _)
      (cost_decCall cc_list (cost_decCall blobCostFast
        (cost_seq (cost_txrSt _ _) (cost_seq (cost_txrSt _ _) (cost_txrK _)))))))
    cost_skip).mono (by omega)

private theorem cost_txrFin : Cost σ guestCtx txrFin bTxrFin := by
  unfold txrFin bTxrFin
  exact (cost_seq (cost_txrU _) (cost_seq (cost_txrSt _ _)
    (cost_seq (cost_txrU _) (cost_seq (cost_txrSt _ _)
      (cost_seq (cost_txrU _) (cost_seq (cost_txrSt _ _) (cost_return _))))))).mono (by omega)

/-! ## 3. Tight `txrAcc` and `txrAuth` under `DI` -/

private theorem costP_txrAcc {a : Act σ} (ha : ActOK a guestCtx) (hcs : TxCS guestCtx a)
    {Ar A cnt Pt Nt : BitVec 64} (_hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt) :
    Inv.CostP σ guestCtx (DI a Ar 400 (BLs Ar A tt 7) (ET2 a Ar A cnt Pt Nt true true)) txrAcc bTxrAcc := by
  unfold txrAcc bTxrAcc
  refine Inv.CostP.mono (Inv.costP_ite ?_ (Inv.CostP.mono (Inv.costP_of_cost (cost_skip (width := 64))) (Nat.zero_le _)))
    (Nat.max_le.mpr ⟨le_rfl, le_rfl⟩)
  have hps : ∀ pt ∈ rlsSig.params, pt = .any := by simp [rlsSig]
  -- If `t == 0`, condition `t != 0` is false; if `t != 0`, `txrKst 7 tt < cnt`.
  by_cases h0 : tt = 0
  · subst h0
    intro s _ ⟨hD, w, hw, hw0⟩ _
    have hcf := cond_false .notEqual 0 hD.1 (by rw [(txrCmpT 0 htt).1]; decide)
    rw [hcf] at hw; cases hw; exact absurd rfl hw0
  · have hI : txrKst 7 tt < cnt.toNat := by
      rw [hcnt]; interval_cases tt <;> simp [txrKst, txrNfOf] at h0 ⊢
    refine (Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) cc_list)
      (fun _ _ _ _ _ _ => trivial) ((summ_funSpec hcs.litem).and (funSpec_tx_list_item guestCtx_code)) ?_).pre
      (fun _ _ h => h.1)
    intro s hs ⟨hL, Γ, q, he, hh, hB, hn, hE⟩ vs1 hvs1 cal1 v1 st1 ⟨hR1, hLc1⟩ _ hsh1
    obtain ⟨b, c, rfl⟩ := rstruct_of_shape hsh1
    unfold txrArr at hvs1
    rw [evs_cons (ev_lw (bl_arr hL)) (evs_cons (ev_lw (bl_k hL)) evs_nil)] at hvs1; cases hvs1
    obtain ⟨Γ1, q1, he1, hh1, hmo1, -, -, -, -⟩ := heap_callM ha hh hR1
      (by simp [Good]) (by simp [Abortive]) (argsOK_any hps rfl) hps (by simp [rlsSig]) (by simp [rlsSig])
    obtain ⟨hz, hfz, hsin, hP, hN, hA, hdj⟩ := hE
    have hpe : ptrsOf (callEntryStateHOLFinite s cal1) = some q := hh.2.1
    have hso : SlotOut s.memory A (BitVec.ofNat 64 (txrKst 7 tt)) b c :=
      hLc1 _ rfl q hpe (heap_ord hh) trivial A (BitVec.ofNat 64 (txrKst 7 tt)) b c rfl rfl
    have h4 := ha.hord0.2.1
    have hse := heapEnd_lt64
    obtain ⟨hl1, hl2, _⟩ := slot_loc hsin hI (by unfold heapEnd at *; omega) hso
    have hmo0 : a.p0.hp ≤ q.hp := hh.2.2.1.1
    have hq1_ge : q.hp ≤ q1.hp := hmo1.1
    refine (Band.costP_decCall (Bk := 0) (decode_access_list_cost_tight (σ := σ)) ?_ (funSpec_true _) ?_).mono
      (by simp only [Nat.add_zero]; exact le_rfl)
    · intro u _ hu vs2 hvs2 cal2
      subst u
      have hal : (setVarHOLFinite (nm "al") (.rStruct [Wd b, Wd c]) { st1 with locals := s.locals }).locals.lookup
          (nm "al") = some (.rStruct [Wd b, Wd c]) := lk_set_self _ _ _
      change evs (setVarHOLFinite (nm "al") (.rStruct [Wd b, Wd c]) { st1 with locals := s.locals })
        [.rfield 0 (lv (nm "al")), .rfield 1 (lv (nm "al"))] = some vs2 at hvs2
      rw [evs_cons (ev_rfield_w (i := 0) (w := b) hal rfl)
        (evs_cons (ev_rfield_w (i := 1) (w := c) hal rfl) evs_nil)] at hvs2; cases hvs2
      have hh1' : Heap a Γ1 q1 (setVarHOLFinite (nm "al") (.rStruct [Wd b, Wd c]) { st1 with locals := s.locals }) :=
        heap_congr (s := st1) ha.hH rfl rfl rfl rfl hh1
      exact ⟨⟨Γ1, g_of_heap ha hcs.hCb hcs.hH hh1' cal2⟩, b, c, rfl, by omega, q1, hh1'.2.1, by omega⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost ((cost_seq (cost_txrSt _ _) (cost_seq (cost_txrSt _ _) (cost_txrK _))).mono (by omega))

private theorem costP_txrAuth {a : Act σ} (ha : ActOK a guestCtx) (hcs : TxCS guestCtx a)
    {Ar A cnt Pt Nt : BitVec 64} (_hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt) :
    Inv.CostP σ guestCtx (DI a Ar 400 (BLs Ar A tt 9) (ET2 a Ar A cnt Pt Nt false true)) txrAuth bTxrAuth := by
  unfold txrAuth bTxrAuth
  refine Inv.CostP.mono (Inv.costP_ite ?_ (Inv.CostP.mono (Inv.costP_of_cost (cost_skip (width := 64))) (Nat.zero_le _)))
    (Nat.max_le.mpr ⟨le_rfl, le_rfl⟩)
  have hps : ∀ pt ∈ rlsSig.params, pt = .any := by simp [rlsSig]
  by_cases h4t : tt = 4
  · subst h4t
    have hI : txrKst 9 4 < cnt.toNat := by rw [hcnt]; simp [txrKst, txrNfOf]
    refine (Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) cc_list)
      (fun _ _ _ _ _ _ => trivial) ((summ_funSpec hcs.litem).and (funSpec_tx_list_item guestCtx_code)) ?_).pre
      (fun _ _ h => h.1)
    intro s hs ⟨hL, Γ, q, he, hh, hB, hn, hE⟩ vs1 hvs1 cal1 v1 st1 ⟨hR1, hLc1⟩ _ hsh1
    obtain ⟨b, c, rfl⟩ := rstruct_of_shape hsh1
    unfold txrArr at hvs1
    rw [evs_cons (ev_lw (bl_arr hL)) (evs_cons (ev_lw (bl_k hL)) evs_nil)] at hvs1; cases hvs1
    obtain ⟨Γ1, q1, he1, hh1, hmo1, -, -, -, -⟩ := heap_callM ha hh hR1
      (by simp [Good]) (by simp [Abortive]) (argsOK_any hps rfl) hps (by simp [rlsSig]) (by simp [rlsSig])
    obtain ⟨hz, hfz, hsin, hP, hN, hA, hdj⟩ := hE
    have hpe : ptrsOf (callEntryStateHOLFinite s cal1) = some q := hh.2.1
    have hso : SlotOut s.memory A (BitVec.ofNat 64 (txrKst 9 4)) b c :=
      hLc1 _ rfl q hpe (heap_ord hh) trivial A (BitVec.ofNat 64 (txrKst 9 4)) b c rfl rfl
    have h4 := ha.hord0.2.1
    have hse := heapEnd_lt64
    obtain ⟨hl1, hl2, _⟩ := slot_loc hsin hI (by unfold heapEnd at *; omega) hso
    have hmo0 : a.p0.hp ≤ q.hp := hh.2.2.1.1
    have hq1_ge : q.hp ≤ q1.hp := hmo1.1
    refine (Band.costP_decCall (Bk := 0) (decode_authorizations_cost_tight (σ := σ)) ?_ (funSpec_true _) ?_).mono
      (by simp only [Nat.add_zero]; exact le_rfl)
    · intro u _ hu vs2 hvs2 cal2
      subst u
      have haul : (setVarHOLFinite (nm "aul") (.rStruct [Wd b, Wd c]) { st1 with locals := s.locals }).locals.lookup
          (nm "aul") = some (.rStruct [Wd b, Wd c]) := lk_set_self _ _ _
      change evs (setVarHOLFinite (nm "aul") (.rStruct [Wd b, Wd c]) { st1 with locals := s.locals })
        [.rfield 0 (lv (nm "aul")), .rfield 1 (lv (nm "aul"))] = some vs2 at hvs2
      rw [evs_cons (ev_rfield_w (i := 0) (w := b) haul rfl)
        (evs_cons (ev_rfield_w (i := 1) (w := c) haul rfl) evs_nil)] at hvs2; cases hvs2
      have hh1' : Heap a Γ1 q1 (setVarHOLFinite (nm "aul") (.rStruct [Wd b, Wd c]) { st1 with locals := s.locals }) :=
        heap_congr (s := st1) ha.hH rfl rfl rfl rfl hh1
      exact ⟨⟨Γ1, g_of_heap ha hcs.hCb hcs.hH hh1' cal2⟩, b, c, rfl, by omega, q1, hh1'.2.1, by omega⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost ((cost_seq (cost_txrSt _ _) (cost_seq (cost_txrSt _ _) (cost_txrK _))).mono (by omega))
  · intro s _ ⟨hD, w, hw, hw0⟩ _
    have hcf := cond_false .equal 4 hD.1 (by rw [(txrCmpT tt htt).2.1]; simpa using h4t)
    rw [hcf] at hw; cases hw; exact absurd rfl hw0

/-! ## 4. Full `decode_transaction_rlp` and `decode_transaction` under `SlPreG` -/

private theorem costP_txrTail {a : Act σ} (ha : ActOK a guestCtx) (hcs : TxCS guestCtx a)
    (hgr : a.sg.grows = true) {Ar A cnt Pt Nt : BitVec 64}
    (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt) :
    Inv.CostP σ guestCtx (DI a Ar 400 (BLs Ar A tt 7) (ET2 a Ar A cnt Pt Nt true true))
      (.seq txrAcc (.seq txrBlob (.seq txrAuth txrFin)))
      (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin))) :=
  costP_seqDQ (costP_txrAcc ha hcs hAr tt htt hcnt) (txr_acc ha hcs hgr hAr tt htt hcnt)
    (costP_seqDQ (Inv.costP_of_cost cost_txrBlob) (txr_blob ha hcs hgr hAr tt htt hcnt)
      (costP_seqDQ (costP_txrAuth ha hcs hAr tt htt hcnt) (txr_auth ha hcs hgr hAr tt htt hcnt)
        (Inv.costP_of_cost cost_txrFin)))

private theorem costP_txrData {a : Act σ} (ha : ActOK a guestCtx) (hcs : TxCS guestCtx a)
    (hgr : a.sg.grows = true) {Ar A cnt Pt Nt : BitVec 64}
    (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt) :
    Inv.CostP σ guestCtx (DI a Ar 400 (BLs Ar A tt 6) (ET2 a Ar A cnt Pt Nt true true)) txrData
      (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin)))) := by
  have hI : txrKst 6 tt < cnt.toNat := by rw [hcnt]; interval_cases tt <;> simp [txrKst, txrNfOf]
  have hps : ∀ pt ∈ rlsSig.params, pt = .any := by simp [rlsSig]
  unfold txrData
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) cc_bytes)
    (fun _ _ _ _ _ _ => trivial) ((summ_funSpec hcs.bitem).and (funSpec_tx_bytes_item guestCtx_code)) ?_
  intro s hs ⟨hL, Γ, q, he, hh, hB, hn, hE⟩ vs1 hvs1 cal1 v1 st1 ⟨hR1, hLc1⟩ _ hsh1
  obtain ⟨b, c, rfl⟩ := rstruct_of_shape hsh1
  unfold txrArr at hvs1
  rw [evs_cons (ev_lw (bl_arr hL)) (evs_cons (ev_lw (bl_k hL)) evs_nil)] at hvs1; cases hvs1
  obtain ⟨Γ1, q1, he1, hh1, hmo1, hnf1, hnfp1, hmod1, -⟩ := heap_callM ha hh hR1
    (by simp [Good]) (by simp [Abortive]) (argsOK_any hps rfl) hps (by simp [rlsSig]) (by simp [rlsSig])
  obtain ⟨hz, hfz, hsin, hP, hN, hA, hdj⟩ := hE
  have hpe : ptrsOf (callEntryStateHOLFinite s cal1) = some q := hh.2.1
  have hso : SlotOut s.memory A (BitVec.ofNat 64 (txrKst 6 tt)) b c :=
    hLc1 _ rfl q hpe (heap_ord hh) trivial A (BitVec.ofNat 64 (txrKst 6 tt)) b c rfl rfl
  have h4 := ha.hord0.2.1
  have hse := heapEnd_lt64
  obtain ⟨hl1, hl2, hl3⟩ := slot_loc hsin hI (by unfold heapEnd at *; omega) hso
  have hco : COut a rlsSig Γ Γ1 q q1 s st1 := ⟨hh, he1, hh1, hmo1, hnf1, hnfp1, hmod1⟩
  have hE1 : withP (DataFact (.rStruct [Wd b, Wd c])) (ET2 a Ar A cnt Pt Nt true true) Γ1 q1 st1.memory st1.globals := by
    refine ⟨et2_call hcs.hCb true true hAr rlsSig [Wd A, Wd (BitVec.ofNat 64 (txrKst 6 tt))] Γ Γ1 q q1 s st1 s.globals st1.globals
      (coa_of_co hco _) (fun x hx => argCells_any hps hx) hB ⟨hz, hfz, hsin, hP, hN, hA, hdj⟩, ?_⟩
    intro b' c' hv
    obtain ⟨-, h2⟩ := lr2_eq rfl hv; subst h2
    unfold heapBase heapEnd at *; omega
  have hL1 : Lr2 Ar A tt 6 (nm "data") (nm "data") (.rStruct [Wd b, Wd c]) (.rStruct [Wd b, Wd c])
      (setVarHOLFinite (nm "data") (.rStruct [Wd b, Wd c]) { st1 with locals := s.locals }).locals :=
    ⟨⟨bl_set (s := { st1 with locals := s.locals }) (by decide) _ hL, lk_set_self _ _ _⟩, lk_set_self _ _ _, b, c, rfl⟩
  refine Inv.CostP.pre (P := DI a Ar 400 (Lr2 Ar A tt 6 (nm "data") (nm "data") (.rStruct [Wd b, Wd c]) (.rStruct [Wd b, Wd c]))
      (withP (DataFact (.rStruct [Wd b, Wd c])) (ET2 a Ar A cnt Pt Nt true true)))
    (Inv.CostP.mono
    (costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _))
      (txr_stL ha (fun m hm => hm.1.1) hAr (storeKeep_withP _ (et2_store a true true)) 192 1 (by norm_num) (by norm_num) (by decide)
        (fun s' _ hL' v' hv' => by
          obtain ⟨r, c', -, hl⟩ := lr2_shape hL'
          rw [ev_rfield_w hl rfl] at hv'; cases hv'; simp [flattenHOL]))
    (costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _)) (st_cnt_data ha hAr)
    (costP_seqDQ (Inv.costP_of_cost (cost_txrK _)) (kinc_r2 ha (s := 6) (s' := 7) (c := 1) (by simp [txrKst]) (by decide) (by decide))
      ((costP_txrTail ha hcs hgr hAr tt htt hcnt).pre (fun _ _ hD => di_mono (fun _ hm => hm.1.1) (fun _ _ _ _ x => x) hD)))))
    (by simp only [Nat.zero_add]; exact le_rfl)) ?_
  rintro t _ rfl
  exact ⟨hL1, Γ1, q1, ext_trans he he1, heap_congr (s := st1) ha.hH rfl rfl rfl rfl hh1,
    blkF_after (heap_ord hh) (heap_ord hh1) hmo1 hnf1 hB, hn, hE1⟩

private theorem costP_txrNonce {a : Act σ} (ha : ActOK a guestCtx) (hcs : TxCS guestCtx a)
    (hgr : a.sg.grows = true) {Ar A cnt Pt Nt : BitVec 64}
    (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt) :
    Inv.CostP σ guestCtx (DI a Ar 400 (BLs Ar A tt 1) (ET2 a Ar A cnt Pt Nt true true)) txrNonce
      (bTxrNonceIte + (bTxrPrice + ((1 + cWord) + (bTxrToIte + ((1 + cU256) +
        (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin))))))))) := by
  have hS := et2_store a (Ar := Ar) (A := A) (cnt := cnt) (Pt := Pt) (Nt := Nt) true true
  have hC := et2_call (Ar := Ar) (A := A) (cnt := cnt) (Pt := Pt) (Nt := Nt) hcs.hCb true true
  have hCostNonceIte : Cost σ guestCtx
      (.ite (.cmp .equal txrT (cw 4))
        (.seq (txrW "tx_scalar_word" [txrArr, lv (nm "k"), cw 8, cw 12])
          (.assign .local (nm "v") (.rstruct [lv (nm "w"), cw 0, cw 0, cw 0])))
        (txrU [txrArr, lv (nm "k"), cw 32])) bTxrNonceIte := by
    unfold bTxrNonceIte
    exact (cost_ite (cost_seq (cost_txrW cc_word _) (cost_assign _ _ _)) (cost_txrU _)).mono (by omega)
  have hCostToIte : Cost σ guestCtx
      (.ite (.cmp .notLower txrT (cw 3)) (txrW "tx_fixed_bytes" [txrArr, lv (nm "k"), cw 20])
        (txrW "tx_to_item" [txrArr, lv (nm "k")])) bTxrToIte := by
    unfold bTxrToIte
    exact (cost_ite (cost_txrW cc_fix _) (cost_txrW cc_to _)).mono (by omega)
  unfold txrNonce txrMid
  refine Inv.CostP.mono (B := bTxrNonceIte + (0 + (0 + (bTxrPrice + ((1 + cWord) + (0 + (0 + (bTxrToIte + (0 + (0 + ((1 + cU256) + (0 + (0 + (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin))))))))))))))))) ?_
    (by simp only [Nat.zero_add]; exact le_rfl)
  refine costP_seqDQ (Inv.costP_of_cost hCostNonceIte) (txr_nonce_ite ha hcs hAr hS hC tt htt 1) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _)) (txr_stv ha hAr hS 2 (by norm_num) (by decide)) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrK _)) (txr_kinc_s ha tt 1 2 1 (by simp [txrKst])) ?_
  refine costP_seqDQ (Inv.costP_of_cost cost_txrPrice) (txr_price ha hcs hAr hS hC tt htt) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrW cc_word _))
    (txr_cw ha hAr hC hcs.word (by simp [txwSig]) (by simp [txwSig]) (by simp [txwSig]) (by simp [txwSig])) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _)) (txr_stw ha hAr hS 18 (by norm_num) (by decide)) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrK _)) (txr_kinc_s ha tt 3 4 1 (by simp [txrKst])) ?_
  refine costP_seqDQ (Inv.costP_of_cost hCostToIte) (txr_toC ha hcs hAr tt htt hcnt) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _)) (hoareG_dqL (txr_stTO ha hAr) (fun _ hm => hm.1)) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrK _)) (txr_kinc_s ha tt 4 5 1 (by simp [txrKst])) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrU _))
    (txr_cv ha hAr hC hcs.u256 (by simp [txfSig]) (by simp [txfSig]) (by simp [txfSig]) (by simp [txfSig])) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _)) (txr_stv ha hAr hS 20 (by norm_num) (by decide)) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrK _)) (txr_kinc_s ha tt 5 6 1 (by simp [txrKst])) ?_
  exact costP_txrData ha hcs hgr hAr tt htt hcnt

private theorem costP_txrV {a : Act σ} (ha : ActOK a guestCtx) (hcs : TxCS guestCtx a)
    (hgr : a.sg.grows = true) {Ar A cnt Pt Nt : BitVec 64}
    (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (tt : Nat) (htt : tt ≤ 4) (hcnt : cnt.toNat = txrNfOf tt) :
    Inv.CostP σ guestCtx (DI a Ar 400 (txrLB Ar A tt) (ET2 a Ar A cnt Pt Nt true true)) txrV
      (bTxrChain + (bTxrNonceIte + (bTxrPrice + ((1 + cWord) + (bTxrToIte + ((1 + cU256) +
        (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin)))))))))) := by
  unfold txrV
  refine costP_decDI ha.hH (L' := fun m => txrLB Ar A tt m ∧ m.lookup (nm "k") = some (Wd (BitVec.ofNat 64 0))) ?_ ?_
  · intro _ _ hL v hv
    rw [ev_cw] at hv; cases hv
    refine ⟨?_, lk_set_self _ _ _⟩
    intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl | rfl | rfl
    · rw [lk_set_ne _ _ (by decide : nm "k" ≠ nm "tx")]; exact hL (nm "tx", Wd Ar) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "k" ≠ nm "arr")]; exact hL (nm "arr", Wd A) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "k" ≠ nm "t")]; exact hL (nm "t", _) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "k" ≠ nm "nfields")]; exact hL (nm "nfields", _) (by simp)
  refine costP_decDI ha.hH (L' := BLws Ar A tt 0) ?_ ?_
  · intro _ _ ⟨hL, hk⟩ v hv
    rw [ev_cw] at hv; cases hv
    have e : txrKst 0 tt = 0 := by simp [txrKst]
    unfold BLws; rw [e]
    refine ⟨?_, 0#64, lk_set_self _ _ _⟩
    intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl | rfl | rfl | rfl
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "tx")]; exact hL (nm "tx", Wd Ar) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "arr")]; exact hL (nm "arr", Wd A) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "t")]; exact hL (nm "t", _) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "nfields")]; exact hL (nm "nfields", _) (by simp)
    · rw [lk_set_ne _ _ (by decide : nm "w" ≠ nm "k")]; exact hk
  refine costP_seqDQ (Inv.costP_of_cost cost_txrChain)
    (txr_chain_w ha hcs hAr (et2_store a true true) (et2_call hcs.hCb true true) tt htt) ?_
  refine costP_decDI ha.hH (L' := BLs Ar A tt 1) ?_ (costP_txrNonce ha hcs hgr hAr tt htt hcnt)
  intro _ _ ⟨hL, W, hW⟩ v hv
  obtain ⟨vs, rfl, hvs⟩ := ev_rstruct_inv hv
  rw [evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil)))] at hvs
  cases hvs
  exact ⟨lv_set hL (bl_kv_ne ⟨by decide, by decide, by decide, by decide, by decide⟩) _,
    ⟨W, by rw [lk_set_ne _ _ (by decide)]; exact hW⟩,
    ⟨0#64, 0#64, 0#64, 0#64, lk_set_self _ _ _⟩⟩

private theorem costP_txrLst {a : Act σ} (ha : ActOK a guestCtx) (hcs : TxCS guestCtx a)
    (hgr : a.sg.grows = true) {Ar Pt Nt : BitVec 64}
    (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd) (tt : Nat) (htt : tt ≤ 4)
    (hPN : heapBase ≤ Pt.toNat ∧ Pt.toNat + Nt.toNat ≤ a.p0.hp) :
    Inv.CostP σ guestCtx (DI a Ar 400 (txrL1 Ar tt Pt Nt) (EZ Ar)) txrLst
      (1 + cRls + (bTxrChain + (bTxrNonceIte + (bTxrPrice + ((1 + cWord) + (bTxrToIte + ((1 + cU256) +
        (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin))))))))))) := by
  have hse := heapEnd_lt64
  have hps : ∀ pt ∈ rlsSig.params, pt = .any := by simp [rlsSig]
  unfold txrLst
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) cc_rls)
    (fun _ _ _ _ _ _ => trivial)
    ((summ_funSpec hcs.rls).and (freshFoot_rlp_list_to_slices_tile guestCtx_code)) ?_
  intro s hs ⟨hL, Γ, q, he, hh, hB, hn, hE⟩ vs1 hvs1 cal1 v1 st1 ⟨hR1, hFF1⟩ _ hsh1
  obtain ⟨A, c, rfl⟩ := rstruct_of_shape hsh1
  obtain ⟨hl1, a', d', htop⟩ := hL
  rw [evs_cons (ev_rfield_w htop rfl) (evs_cons (ev_rfield_w htop rfl) evs_nil)] at hvs1; cases hvs1
  obtain ⟨Γ1, q1, he1, hh1, hmo1, hnf1, hnfp1, hmod1, -⟩ := heap_callM ha hh hR1
    (by simp [Good]) (by simp [Abortive]) (argsOK_any hps rfl) hps (by simp [rlsSig]) (by simp [rlsSig])
  have hpe : ptrsOf (callEntryStateHOLFinite s cal1) = some q := hh.2.1
  have hmo0 : a.p0.hp ≤ q.hp := hh.2.2.1.1
  obtain ⟨p', hp', _, _, -, hQ⟩ := hFF1 _ rfl q hpe (heap_ord hh) ⟨Pt, Nt, rfl, hPN.1, q, hpe, by omega⟩
  have hp'q : p' = q1 := Option.some.inj (hp'.symm.trans hh1.2.1)
  subst p'
  obtain ⟨h0, h1, hrest⟩ := hQ A c rfl
  obtain ⟨hsin, hcn, -, -⟩ := hrest Pt Nt rfl
  have hqo := (heap_ord hh1).2.1
  have hco : COut a rlsSig Γ Γ1 q q1 s st1 := ⟨hh, he1, hh1, hmo1, hnf1, hnfp1, hmod1⟩
  have hEZ := ez_call hcs.hCb hAr rlsSig [Wd Pt, Wd Nt] Γ Γ1 q q1 s st1 s.globals st1.globals
    (coa_of_co hco _) (fun x hx => argCells_any hps hx) hB hE
  have hEAr : EAr a Ar A c Pt Nt Γ1 q1 st1.memory := by
    refine ⟨fzB_arr hh hh1 (hnfp1 rfl) (fun hpos => h0 (by omega)) h1, hsin, hPN.1, hPN.2,
      by omega, ?_, Or.inl hEZ.2, fun j hj => by rw [hEZ.1.2.1 rfl] at hj; exact absurd hj (by simp)⟩
    intro z hz ⟨hz1, hz2⟩
    have hal := (hB z hz).2
    have hpos : 0 < c.toNat := by omega
    have hq := h0 hpos
    unfold Ptrs.Allocated at hal
    obtain ⟨o1, o2, o3, o4, o5, -, -, -⟩ := heap_ord hh
    obtain ⟨hAr1, hAr2⟩ := hAr
    unfold heapBase heapEnd scratchEnd at *
    omega
  have hnf : txrNfOf tt ≤ 14 := by interval_cases tt <;> simp [txrNfOf]
  have hL1 : txrL1 Ar tt Pt Nt (setVarHOLFinite (nm "lst") (.rStruct [Wd A, Wd c]) { st1 with locals := s.locals }).locals ∧
      (setVarHOLFinite (nm "lst") (.rStruct [Wd A, Wd c]) { st1 with locals := s.locals }).locals.lookup (nm "lst") =
        some (.rStruct [Wd A, Wd c]) :=
    ⟨txrL1_set (s := { st1 with locals := s.locals }) ⟨by decide, by decide, by decide, by decide⟩ _ ⟨hl1, a', d', htop⟩,
      lk_set_self _ _ _⟩
  refine (costP_decDI ha.hH (Ar := Ar) (n := 400)
    (L := fun m => txrL1 Ar tt Pt Nt m ∧ m.lookup (nm "lst") = some (.rStruct [Wd A, Wd c]))
    (L' := fun m => (txrL1 Ar tt Pt Nt m ∧ m.lookup (nm "lst") = some (.rStruct [Wd A, Wd c])) ∧ m.lookup (nm "arr") = some (Wd A))
    (E := ET2 a Ar A c Pt Nt true true) ?_ ?_).pre ?_
  · intro _ _ hL' v' hv'
    rw [ev_rfield_w hL'.2 rfl] at hv'; cases hv'
    refine ⟨⟨txrL1_set ⟨by decide, by decide, by decide, by decide⟩ _ hL'.1, ?_⟩, lk_set_self _ _ _⟩
    rw [lk_set_ne _ _ (by decide : nm "arr" ≠ nm "lst")]; exact hL'.2
  · refine Inv.CostP.mono (costP_seqDQ
      (Bk := bTxrChain + (bTxrNonceIte + (bTxrPrice + ((1 + cWord) + (bTxrToIte + ((1 + cU256) +
        (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin))))))))))
      (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip))
      (hoareG_guardDL ha.hH
        (L' := fun m => ((txrL1 Ar tt Pt Nt m ∧ m.lookup (nm "lst") = some (.rStruct [Wd A, Wd c])) ∧
          m.lookup (nm "arr") = some (Wd A)) ∧ c = BitVec.ofNat 64 (txrNfOf tt)) ?_) ?_)
      (by simp only [Nat.max_self, Nat.zero_add]; exact le_rfl)
    · intro _ _ ⟨⟨⟨h1', a'', d'', htop'⟩, hlst⟩, harr⟩ hc
      have hnfl := h1' (nm "nfields", Wd (BitVec.ofNat 64 (txrNfOf tt))) (by simp)
      rw [ev_cmp (ev_rfield_w hlst rfl) (ev_lw hnfl)] at hc
      have hc' : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notEqual c (BitVec.ofNat 64 (txrNfOf tt)) = false := by
        by_contra hne
        have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notEqual c (BitVec.ofNat 64 (txrNfOf tt)) = true := by simpa using hne
        rw [if_pos this] at hc; simp at hc
      exact ⟨⟨⟨⟨h1', a'', d'', htop'⟩, hlst⟩, harr⟩, ne_false hc'⟩
    · refine costP_exP fun hceq => ?_
      have hcnt : c.toNat = txrNfOf tt := by rw [hceq, BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
      refine (costP_txrV (A := A) (Pt := Pt) (Nt := Nt) ha hcs hgr hAr tt htt hcnt).pre ?_
      intro u _ hD
      refine di_mono (fun m ⟨⟨⟨h1', _⟩, _⟩, harr⟩ => ?_) (fun _ _ _ _ x => x) hD
      intro q hq
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl | rfl | rfl
      · exact h1' (nm "tx", Wd Ar) (by simp)
      · exact harr
      · exact h1' (nm "t", Wd (BitVec.ofNat 64 tt)) (by simp)
      · exact h1' (nm "nfields", Wd (BitVec.ofNat 64 (txrNfOf tt))) (by simp)
  · rintro t _ rfl
    exact ⟨hL1, Γ1, q1, ext_trans he he1, heap_congr (s := st1) ha.hH rfl rfl rfl rfl hh1,
      blkF_after (heap_ord hh) (heap_ord hh1) hmo1 hnf1 hB, hn, hEZ.1, hEAr⟩

private theorem costP_txrFirst {a : Act σ} (ha : ActOK a guestCtx) (hcs : TxCS guestCtx a)
    (hgr : a.sg.grows = true) {Ar P N B0 : BitVec 64}
    (hAr : Ar.toNat % 8 = 0 ∧ Ar.toNat + 400 ≤ heapEnd)
    (hPN : heapBase ≤ P.toNat ∧ P.toNat + N.toNat ≤ a.p0.hp) (hN0 : N.toNat ≠ 0) :
    Inv.CostP σ guestCtx (DI a Ar 400 (txrLp Ar P N B0) (EZ Ar)) txrFirst
      (bTxrFB1 + (1 + cRls + (bTxrChain + (bTxrNonceIte + (bTxrPrice + ((1 + cWord) + (bTxrToIte + ((1 + cU256) +
        (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin)))))))))))) := by
  unfold txrFirst
  refine costP_seqDQ (Inv.costP_of_cost cost_txrFB1) (txr_FB1 ha hcs hAr hPN hN0) ?_
  refine costP_exL fun tt => costP_exL fun Pt => costP_exL fun Nt => ?_
  refine costP_exP fun ⟨htt, hP1, hP2, _, _⟩ => ?_
  refine Inv.CostP.mono
    (costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _))
      (txr_stL2 ha (fun m hm => hm.1 (nm "tx", Wd Ar) (by simp)) hAr (ez_store (Ar := Ar)) 0 1 (by norm_num) (by norm_num) (by decide)
        (fun s _ hL v hv => by unfold txrT at hv; rw [ev_lw (hL.1 (nm "t", Wd (BitVec.ofNat 64 tt)) (by simp))] at hv; cases hv; simp [flattenHOL]))
    (costP_seqDQ (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip)) (hoareG_guardDI ha.hH)
      (costP_txrLst ha hcs hgr hAr tt htt ⟨hP1, hP2⟩)))
    (by simp only [Nat.max_self, Nat.zero_add]; exact le_rfl)

theorem decode_transaction_rlp_cost_tight :
    Inv.CalleeCostP σ guestCtx (nm "decode_transaction_rlp") SlPreG bTxRlpTight := by
  have hF := foldOK_guestR (σ := σ)
  have hX := hF.hX
  have htab := tab26_guestR (σ := σ)
  have hword : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_scalar_word") txwSig [] := ctab% htab
  have hu256 : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_scalar_u256") txfSig [] := ctab% htab
  have hfixed : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_fixed_bytes") txfSig [] := ctab% htab
  have htoit : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_to_item") rlsSig [] := ctab% htab
  have hbitem : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_bytes_item") rlsSig [] := ctab% htab
  have hlitem : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_list_item") rlsSig [] := ctab% htab
  have hrdf : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "rlp_decode_fully") rlsSig [] := ctab% htab
  have hrls : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "rlp_list_to_slices") rlsSig [] := ctab% htab
  have hmz : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "memzero") Helpers.sigMemzero [] := ctab% htab
  have halloc : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "alloc") allocSig [] :=
    csumm_of_summ (builtinTab_sound hX hF.hH hF.hAC _ _ (by simp [builtinTab]))
  have hAS : AllocSpec σ guestCtx (nm "alloc") .heap := allocSpec_alloc hX
  have hacc := sumSpecA_decode_access_list hF htab
  have hbh := sumSpecA_decode_blob_hashes hF htab
  have hau := sumSpecA_decode_authorizations hF htab
  intro vs body callee rs hl s0 hs0 ⟨hloc, ⟨Γ0, hG0⟩, hSl⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ := lookupCode_two code_decode_transaction_rlp (by decide) hl
  obtain ⟨P, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨N, rfl⟩ := val_of_shapeEq_one hsB
  obtain ⟨P', N', hvs, hP, p0, hp0, hPN⟩ := hSl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hArgs0 : ArgsOK Types.guestC Γ0 p0 txSig.params [Wd P, Wd N] := argsOK_any (by simp [txSig]) rfl
  obtain ⟨ha, hh0⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS (WaveHelpers.capsOK_nil Types.guestC txSig)
    hG0 hp0 hArgs0 (fun c hc => by cases hc)
  set a := actOf Types.guestC Hooks.guestHooksR txSig [] [Wd P, Wd N] s0 Γ0 p0
  have hcs : TxCS guestCtx a :=
    ⟨hX, rfl, rfl, rfl, hword, hu256, hfixed, htoit, hbitem, hlitem, hrdf, hrls, hmz, halloc, hAS, hacc, hbh, hau⟩
  have hDI0 : DI a 0 0 (LV [(nm "p", Wd P), (nm "len", Wd N)]) (fun _ _ _ _ => True) s0 := by
    refine ⟨?_, Γ0, p0, ext_refl _, hh0, blkF_zero Γ0 p0, fun x hx => by obtain ⟨-, _, h2⟩ := hx; simp at h2, trivial⟩
    intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl
    · rw [hloc]; exact hlA
    · rw [hloc]; exact hlB
  suffices H : Inv.CostP σ guestCtx (DI a 0 0 (LV [(nm "p", Wd P), (nm "len", Wd N)]) (fun _ _ _ _ => True)) txrBody bTxRlpTight from
    H s0 hs0 hDI0 hg0
  unfold txrBody bTxRlpTight
  refine Inv.CostP.mono
    (costP_seqDQ
      (Bk := 1 + cAlloc + ((1 + cMz) + (bTxrFB1 + (1 + cRls + (bTxrChain +
        (bTxrNonceIte + (bTxrPrice + ((1 + cWord) + (bTxrToIte + ((1 + cU256) +
          (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin))))))))))))))
      (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip))
      (hoareG_guardDL ha.hH (L' := fun m => LV [(nm "p", Wd P), (nm "len", Wd N)] m ∧ N.toNat ≠ 0) ?_) ?_)
    (by simp only [Nat.max_self, Nat.zero_add]; exact le_rfl)
  · intro s _ hL hc
    refine ⟨hL, fun h0 => ?_⟩
    rw [ev_cmp (ev_lw (hL (nm "len", Wd N) (by simp))) (ev_cw _ 0)] at hc
    have hN : N = 0#64 := BitVec.eq_of_toNat_eq (by simpa using h0)
    subst hN; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hc
  refine costP_exP fun hN0 => ?_
  refine costP_decDI ha.hH (L' := fun m => ∃ B0 : BitVec 64, LV [(nm "b0", Wd B0), (nm "p", Wd P), (nm "len", Wd N)] m) ?_ ?_
  · intro _ _ hL v hv
    obtain ⟨w, rfl, -⟩ := ev_loadByte_word hv
    exact ⟨w, lv_cons hL (by txrne) _⟩
  refine costP_exL fun B0 => ?_
  have hSZ : (BitVec.ofNat 64 400).toNat = 400 := by norm_num
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) cc_alloc)
    (fun _ _ _ _ _ _ => trivial) ((summ_funSpec hcs.alloc).and hcs.hAS) ?_
  intro s _ ⟨hL, Γ, q, he, hh, hB, hn, _⟩ vs1 hvs1 cal1 v1 st1 ⟨hR1, hAS1⟩ _ hsh1
  rw [evs_cons (ev_cw _ 400) evs_nil] at hvs1; cases hvs1
  obtain ⟨K, rfl⟩ := val_of_shapeEq_one' hsh1
  obtain ⟨Γ2, q2, he2, hh2, ho⟩ := alloc_out ha hh hR1 hAS1
  have hKF : txrKF K := ⟨ho.stat.2.2, ho.stat.1, by have := ho.stat.2.1; rwa [hSZ] at this⟩
  have hAr : K.toNat % 8 = 0 ∧ K.toNat + 400 ≤ heapEnd := ⟨hKF.1, hKF.2.2⟩
  have hz : HoareG σ guestCtx (DI a K 400 (LV [(nm "tx", Wd K), (nm "b0", Wd B0), (nm "p", Wd P), (nm "len", Wd N)])
      (fun _ _ _ _ => True)) (.call (some (none, none)) (nm "memzero") [lv (nm "tx"), cw 400])
      (DQ a K 400 (LV [(nm "tx", Wd K), (nm "b0", Wd B0), (nm "p", Wd P), (nm "len", Wd N)]) (EZ K)) := by
    refine hoareG_callDIA ha hcs.mz (Node.funSpec_memzeroZ hcs.hC) (by simp [Helpers.sigMemzero])
      (by simp [Helpers.sigMemzero]) ?_ ?_
    · intro s' _ hL' _ _ _ _ hB' hn' _ vs' hvs'
      rw [evs_cons (ev_lw (hL' (nm "tx", Wd K) (by simp))) (evs_cons (ev_cw _ 400) evs_nil)] at hvs'; cases hvs'
      refine ⟨Mod.argsOK_mz (bufOK_blk hB' le_rfl (by simp [hSZ])), fun x hx => ?_⟩
      obtain ⟨o1, o2, o3⟩ := Mod.argCells_mz hx
      exact Or.inr (Or.inr (Or.inl (hn' x ⟨o1, by omega, by simpa [hSZ] using o3⟩)))
    · intro s' st' vs' _ v' _ Γ' _ _ _ hL' hvs' hLc _ _ _
      rw [evs_cons (ev_lw (hL' (nm "tx", Wd K) (by simp))) (evs_cons (ev_cw _ 400) evs_nil)] at hvs'; cases hvs'
      have hm := hLc v' rfl K (BitVec.ofNat 64 400) rfl hKF.1 (by rw [hSZ]) (by rw [hSZ]; norm_num)
      obtain ⟨hT, h27, h35⟩ := tf_zero (mem := st'.memory) (Γ := Γ') hAr
        (fun j hj8 hj => hm j hj8 (by rw [hSZ]; exact hj))
      refine ⟨⟨hT, fun _ => h27, fun _ => h35⟩, ?_⟩
      unfold cl rd; rw [hm (8 * 19) (by norm_num) (by rw [hSZ]; norm_num)]
  have hLt : ∀ m, LV [(nm "tx", Wd K), (nm "b0", Wd B0), (nm "p", Wd P), (nm "len", Wd N)] m →
      m.lookup (nm "tx") = some (Wd K) := fun m hm => hm (nm "tx", Wd K) (by simp)
  refine Inv.CostP.pre
    (P := DI a K 400 (LV [(nm "tx", Wd K), (nm "b0", Wd B0), (nm "p", Wd P), (nm "len", Wd N)]) (fun _ _ _ _ => True))
    ?_ (fun t _ ht => by
      subst t
      exact ⟨lv_cons (s := { st1 with locals := s.locals }) hL (by txrne) _, Γ2, q2, ext_trans he he2,
        heap_congr (s := st1) ha.hH rfl rfl rfl rfl hh2,
        by simpa [hSZ] using ho.blk, by simpa [hSZ] using ho.fresh0, trivial⟩)
  refine Inv.CostP.mono
    (B := (1 + cMz) + (0 + (0 + (bTxrFB1 + (1 + cRls + (bTxrChain + (bTxrNonceIte + (bTxrPrice +
      ((1 + cWord) + (bTxrToIte + ((1 + cU256) + (1 + cBytes + (bTxrAcc + (bTxrBlob + (bTxrAuth + bTxrFin)))))))))))))))
    ?_ (by simp only [Nat.zero_add]; exact le_rfl)
  refine costP_seqDQ (Inv.costP_of_cost (cost_call_nh cc_mz (fun _ _ _ _ h => by cases h))) hz ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _))
    (txr_stL2 ha hLt hAr (ez_store (Ar := K)) 384 1 (by norm_num) (by norm_num) (by decide)
      (fun _ _ hL' v' hv' => by rw [ev_lw (hL' (nm "p", Wd P) (by simp))] at hv'; cases hv'; simp [flattenHOL])) ?_
  refine costP_seqDQ (Inv.costP_of_cost (cost_txrSt _ _))
    (txr_stL2 ha hLt hAr (ez_store (Ar := K)) 392 1 (by norm_num) (by norm_num) (by decide)
      (fun _ _ hL' v' hv' => by rw [ev_lw (hL' (nm "len", Wd N) (by simp))] at hv'; cases hv'; simp [flattenHOL])) ?_
  refine costP_decDI ha.hH (L' := LV [(nm "top", wv [0#64, 0#64, 0#64, 0#64]), (nm "tx", Wd K), (nm "b0", Wd B0), (nm "p", Wd P), (nm "len", Wd N)])
    (fun _ _ hL' v' hv' => by
      obtain ⟨vs', rfl, hvs'⟩ := ev_rstruct_inv hv'
      rw [evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil)))] at hvs'; cases hvs'
      exact lv_cons hL' (by txrne) _) ?_
  refine costP_decDI ha.hH (L' := LV [(nm "t", Wd 0#64), (nm "top", wv [0#64, 0#64, 0#64, 0#64]), (nm "tx", Wd K), (nm "b0", Wd B0), (nm "p", Wd P), (nm "len", Wd N)])
    (fun _ _ hL' v' hv' => by rw [ev_cw] at hv'; cases hv'; exact lv_cons hL' (by txrne) _) ?_
  refine costP_decDI ha.hH (L' := txrLp K P N B0)
    (fun _ _ hL' v' hv' => by rw [ev_cw] at hv'; cases hv'; exact lv_cons hL' (by txrne) _) ?_
  exact costP_txrFirst ha hcs rfl hAr ⟨hP, hPN⟩ hN0

def bTxTight : Nat := 1 + bTxRlpTight + 0 + 0

theorem decode_transaction_cost_tight :
    Inv.CalleeCostP σ guestCtx (nm "decode_transaction") SlPreG bTxTight := by
  have hF := foldOK_guestR (σ := σ)
  intro vs body callee rs hl s0 hs0 ⟨hloc, ⟨Γ0, hG0⟩, hSl⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ := lookupCode_two code_decode_transaction (by decide) hl
  obtain ⟨P, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨N, rfl⟩ := val_of_shapeEq_one hsB
  obtain ⟨P', N', hvs, hP, p0, hp0, hPN⟩ := hSl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hPs0 : s0.locals.lookup (nm "p") = some (Wd P) := by rw [hloc]; exact hlA
  have hNs0 : s0.locals.lookup (nm "len") = some (Wd N) := by rw [hloc]; exact hlB
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) txdBody bTxTight from H s0 hs0 rfl hg0
  unfold txdBody txdTry bTxTight
  refine Inv.costP_dec fun s1 _ hs1 vtx _ _ => ?_
  subst s1
  refine Inv.costP_dec fun s2 _ hs2 vrc _ _ => ?_
  subst s2
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_call (Bh := 0) (decode_transaction_rlp_cost_tight (σ := σ)) ?_
    (fun _ _ _ _ heq => by cases heq; exact cost_raise _ _)
  rintro u _ rfl vs1 hvs1 cal1
  have hPu : (setVarHOLFinite (nm "rc") vrc (setVarHOLFinite (nm "tx") vtx s0)).locals.lookup (nm "p") = some (Wd P) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hPs0
  have hNu : (setVarHOLFinite (nm "rc") vrc (setVarHOLFinite (nm "tx") vtx s0)).locals.lookup (nm "len") = some (Wd N) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hNs0
  rw [evs_cons (ev_lw hPu) (evs_cons (ev_lw hNu) evs_nil)] at hvs1; cases hvs1
  exact ⟨⟨Γ0, G_congr (s := s0) hF.hH rfl rfl rfl rfl hG0⟩, P, N, rfl, hP, p0, hp0, hPN⟩

/-! ## 5. Tight `is_valid_versioned_hashes` (`bIvvhTight ≈ 6.3 × 10^21`) -/

def IvPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ, G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ IvPre vs s Γ

def bIvOuterTight : Nat :=
  1 + bTxTight + (1 + 0 + (max PayloadDecoder.ivBlobPrice 0 + 0))

def bIvvhTight : Nat :=
  (IvvhCost.ntxMax + 1) * (bIvOuterTight + 1) + 0

private def ivMu (N : BitVec 64) (s : State σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

theorem ivvh_cost_tight :
    Inv.CalleeCostP σ guestCtx (nm "is_valid_versioned_hashes") IvPreG bIvvhTight := by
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
  have hNmax : N.toNat ≤ IvvhCost.ntxMax := IvvhCost.sla_count_bound hG0 hE0.1
  suffices H : Inv.CostP σ guestCtx
      (HJ a (Trie.LV [(nm "si", .val (.word SI))]) (fun Γ _ m => m = M0 ∧ IvE A N Γ m)) ivBody bIvvhTight from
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
      (ivMu N) IvvhCost.ntxMax (fun u ⟨hL, Γ, q, he, hh, hE⟩ =>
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
    · -- `ivMu N u ≤ ntxMax`
      intro u _ ⟨⟨I, _, _, hL⟩, _⟩ _
      have hi : u.locals.lookup (nm "i") = some (.val (.word I)) := hL (nm "i", .val (.word I)) (by simp [ivKvI])
      simp only [ivMu, hi]; omega
    · -- `ivMu N` strictly decreases
      intro k u hu ⟨⟨⟨I, hIN, hI63, hL⟩, _⟩, hc, hk⟩ _ hcomp
      have hlt := Aw.less_lt (x := I) (y := N) hI63
        (cmp_true' (Trie.lv_ev hL (x := nm "i") (v := .val (.word I)) (by simp [ivKvI]))
          (Trie.lv_ev hL (x := nm "ntx") (v := .val (.word N)) (by simp [ivKvI, ivKvA])) hc)
      have hi : u.locals.lookup (nm "i") = some (.val (.word I)) := hL (nm "i", .val (.word I)) (by simp [ivKvI])
      have hi' := IvvhCost.outer_steps u I hi hcomp
      have hI1 : (I + 1).toNat = I.toNat + 1 := by
        have h1 : (1 : BitVec 64).toNat = 1 := rfl
        rw [BitVec.toNat_add, h1]; omega
      simp only [ivMu, hi] at hk
      simp only [ivMu, hi', hI1]
      omega
  · rintro t _ rfl
    refine ⟨⟨0#64, Nat.zero_le _, by decide, Trie.lv_mono (Trie.lv_new hL7 (by iv_fresh) _) ?_⟩,
      Γ7, q7, he7, heap_congr (s := s7) ha.hH rfl rfl rfl rfl hh7, hE7⟩
    intro p hp
    simp only [ivKvI, ivKvA, List.mem_cons, List.not_mem_nil, or_false] at hp ⊢
    rcases hp with rfl | rfl | rfl <;> simp

#eval ("bTxRlpTight", bTxRlpTight)
#eval ("bIvvhTight", bIvvhTight)
#print axioms decode_transaction_rlp_cost_tight
#print axioms decode_transaction_cost_tight
#print axioms ivvh_cost_tight

end InitECandidate.Solver.Tight2
