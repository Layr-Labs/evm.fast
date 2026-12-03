import InitECandidate.Solver.Improvements.BoundedCopyCosts
import InitECandidate.Solver.Improvements.BoundedZero

/-!
# Stride-aware address loops: `memcpy` at `⌈L/32⌉ + 2⌈L/8⌉ + L`

`cost_while_addrD`: if every completed iteration accesses an address `w` at offset `< L` from `lo` and the next
iteration's address is exactly `w + D`, the loop makes at most `⌈L / D⌉ + 1` iterations. `blk_steps`: the copy
block `…; i = i + K` steps `i` by exactly `K`. `memcpy`'s 32- and 8-byte loops are priced with their strides.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.CopyS
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type} {X : Ctx 64}

theorem stride_dec {x D : Nat} (hD : 1 ≤ D) (hx : 1 ≤ x) : (x - D + D - 1) / D < (x + D - 1) / D := by
  by_cases h : D ≤ x
  · have e1 : x - D + D - 1 = x - 1 := by omega
    have e2 : x + D - 1 = (x - 1) + D := by omega
    rw [e1, e2, Nat.add_div_right _ (by omega)]
    omega
  · have e1 : x - D + D - 1 = D - 1 := by omega
    rw [e1, Nat.div_eq_of_lt (by omega)]
    exact Nat.div_pos (by omega) (by omega)

theorem cost_while_addrD {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L D : Nat) (hD : 1 ≤ D) (hLD : L + D ≤ 2 ^ 64) (hb : Cost σ X body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → Completes t body →
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        addr (evaluateHOLFiniteState t body).2 = some (w + BitVec.ofNat 64 D)) :
    Cost σ X (.while c body) (((L + D - 1) / D + 1) * (B + 1)) := by
  refine cost_while (fun s => match addr s with | some w => (L - (w - lo).toNat + D - 1) / D | none => 0)
    ((L + D - 1) / D) hb (fun s _ _ => by
      (try dsimp only); split
      · exact Nat.div_le_div_right (by omega)
      · exact Nat.zero_le _) ?_
  intro s hs _ _ hexit
  obtain ⟨w, hw, hwL, hw'⟩ := hacc (decClockHOLFinite s) hs hexit
  rw [hdecA] at hw
  (try dsimp only)
  rw [hw, hw']
  have hDn : (BitVec.ofNat 64 D).toNat = D := by
    rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
  have hsum : (w + BitVec.ofNat 64 D - lo).toNat = (w - lo).toNat + D := by
    rw [add_sub_comm', BitVec.toNat_add, hDn, Nat.mod_eq_of_lt (by omega)]
  simp only [hsum]
  have := stride_dec (x := L - (w - lo).toNat) hD (by omega)
  have e : L - ((w - lo).toNat + D) = L - (w - lo).toNat - D := by omega
  rw [e]
  exact this

theorem steps_addK (i : MlS) (K : Nat) :
    Steps σ i (· + BitVec.ofNat 64 K) (incI i K) := by
  intro s v hv _
  unfold incI
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [lv, cw, evalHOLExact, evalListHOLExact, hv, wordOpHOL, wordOp, valueIsWord, valueWord,
    isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL,
    setVarHOLFinite, FUPDATE]

theorem block_zero {σ : Type} {d i : MlS} {k : Nat}
    (stores : List (SK × Nat × ExpHOL 64)) : Cost σ guestCtx (blk d i k stores) 0 := by
  induction stores with
  | nil => exact cost_assign _ _ _
  | cons cell rest ih =>
    rcases cell with ⟨kind, off, val⟩
    cases kind with
    | w => exact cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) ih
    | b => exact cost_seq (Bp := 0) (Bq := 0) (cost_storeByte _ _) ih

theorem word_read {σ : Type} {s : PanSemStateFiniteExact 64 σ} {a e : ExpHOL 64}
    (h : (evaluateHOLFiniteState s (.store a (.load .one e))).1 = none) :
    ∃ (inst : DecidablePred s.toExact.memaddrs) (word : BitVec 64),
      @evalHOLExact 64 σ _ s.toExact inst e = some (.val (.word word)) ∧ Hit s.memaddrs word := by
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h
  dsimp only at h
  split at h
  · split at h
    · rename_i v hv
      simp only [evalHOLExact] at hv
      split at hv
      · split at hv
        · rename_i word hw
          simp only [memLoadHOLExact] at hv
          split at hv
          · rename_i hd
            exact ⟨_, word, hw, Or.inl hd⟩
          · simp at hv
        · simp at hv
      · simp at hv
    · simp at h
  · simp at h

theorem byte_read {σ : Type} {s : PanSemStateFiniteExact 64 σ} {a e : ExpHOL 64}
    (h : (evaluateHOLFiniteState s (.storeByte a (.loadByte e))).1 = none) :
    ∃ (inst : DecidablePred s.toExact.memaddrs) (word : BitVec 64),
      @evalHOLExact 64 σ _ s.toExact inst e = some (.val (.word word)) ∧ Hit s.memaddrs word := by
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h
  dsimp only at h
  split at h
  · split at h
    · rename_i v hv
      simp only [evalHOLExact] at hv
      split at hv
      · rename_i word hw
        obtain ⟨b, hb, -⟩ := Option.map_eq_some_iff.mp hv
        unfold panMemLoadByteHOL at hb
        dsimp only at hb
        split at hb
        · rename_i hd
          exact ⟨_, word, hw, Or.inr hd⟩
        · simp at hb
      · simp at hv
    · simp at h
  · simp at h

theorem first_read {σ : Type} {s : PanSemStateFiniteExact 64 σ} {k : Nat}
    {kind : SK} {rest : List Nat} (h : Completes s (blk dN iN k (cpL kind (0 :: rest)))) :
    ∃ w, addrOf (lv sN) iN s = some w ∧ Hit s.memaddrs w := by
  have hb : isBase iN (lv sN : ExpHOL 64) = true := by decide
  cases kind with
  | w =>
    obtain ⟨inst, w, hw, hm⟩ := word_read (seq_completes (noCont_store _ _) h)
    exact ⟨w, eval_addr inst hb hw, hm⟩
  | b =>
    obtain ⟨inst, w, hw, hm⟩ := byte_read (seq_completes (noCont_storeByte _ _) h)
    exact ⟨w, eval_addr inst hb hw, hm⟩


theorem blk_steps (K : Nat) : ∀ (stores : List (SK × Nat × ExpHOL 64)),
    Steps σ iN (· + BitVec.ofNat 64 K) (blk dN iN K stores)
  | [] => steps_addK iN K
  | (k, c, e) :: rest => by
      refine steps_seq_right (keepsB_sound iN _ ?_) ?_ (blk_steps K rest)
      · cases k <;> cases c <;> rfl
      · cases k
        · exact noCont_store _ _
        · exact noCont_storeByte _ _

abbrev Lw : Nat := 2 ^ 35 + alignSlack 64

theorem loop_costD {c : ExpHOL 64} {K : Nat} (hK : 1 ≤ K) (hK2 : K ≤ 4096)
    {kind : SK} {rest : List Nat}
    (hKeep : baseKeptB (lv sN) (blk dN iN K (cpL kind (0 :: rest))) = true) :
    Cost σ guestCtx (.while c (blk dN iN K (cpL kind (0 :: rest)))) ((Lw + K - 1) / K + 1) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hSize⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by omega
  have hbody := block_zero (σ := σ) (d := dN) (i := iN) (k := K) (cpL kind (0 :: rest))
  refine Cost.mono (cost_while_addrD (addrOf (lv sN) iN) lo (L + alignSlack 64) K hK
    (by rw [alignSlack_64] at hLs ⊢; omega) hbody (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨w, hw, hhit⟩ := first_read hc
    refine ⟨w, hw, hit_offset hdom hLs (ht.2.1 ▸ hhit), ?_⟩
    have hv := hw
    unfold addrOf at hv
    cases hidx : wordLocal t iN with
    | none => rw [hidx] at hv; split at hv <;> simp_all
    | some v =>
       have hlocal := wordLocal_some hidx
       have hnext := blk_steps (σ := σ) K (cpL kind (0 :: rest)) t v hlocal hc
       exact addrOf_step hw hlocal hnext (baseKept hKeep hc)
  · have : (L + alignSlack 64 + K - 1) / K ≤ (Lw + K - 1) / K :=
      Nat.div_le_div_right (by unfold Lw; omega)
    rw [Nat.zero_add, Nat.mul_one]
    exact Nat.add_le_add_right this 1

theorem first_write {σ : Type} {s : PanSemStateFiniteExact 64 σ} {k : Nat}
    {kind : SK} {rest : List Nat} (hs : InCtx s guestCtx)
    (h : Completes s (blk dN iN k (zL kind (0 :: rest)))) :
    ∃ w, addrOf (lv dN) iN s = some w ∧ Hit s.memaddrs w := by
  let a : ExpHOL 64 := .op .add [lv dN, lv iN]
  let hit := ∃ w, addrOf (lv dN) iN s = some w ∧ Hit s.memaddrs w
  have hw {w : BitVec 64} (ha : ev s a = some (.val (.word w))) :
      addrOf (lv dN) iN s = some w :=
    eval_addr _ (by decide : isBase iN (lv dN : ExpHOL 64) = true) ha
  cases kind with
  | w =>
    have first := seq_completes (noCont_store _ _) h
    change (evaluateHOLFiniteState s (.store a (cw 0))).1 = none at first
    have H : HoareG σ guestCtx (fun t => t = s) (.store a (cw 0)) (fun _ _ => hit) := by
      apply MemSafe.hoareG_store
      intro t _ he w v m ha hv hm
      subst t
      rw [ev_cw] at hv
      cases hv
      simp only [flattenHOL] at hm
      exact ⟨w, hw ha, Or.inl (store1_mod (m := s.memory) hm).2⟩
    exact H s hs rfl (by rw [first]; simp [Good])
  | b =>
    have first := seq_completes (noCont_storeByte _ _) h
    change (evaluateHOLFiniteState s (.storeByte a (cw 0))).1 = none at first
    have H : HoareG σ guestCtx (fun t => t = s) (.storeByte a (cw 0)) (fun _ _ => hit) := by
      apply MemSafe.hoareG_storeByte
      intro t _ he w x m ha _ hm
      subst t
      exact ⟨w, hw ha, Or.inr (Spec.Inv.storeByte_eq hm).1⟩
    exact H s hs rfl (by rw [first]; simp [Good])


theorem loop_costG {c : ExpHOL 64} {K : Nat} (hK : 1 ≤ K) (hK2 : K ≤ 4096) {Bs : ExpHOL 64}
    {stores : List (SK × Nat × ExpHOL 64)}
    (hfirst : ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t (blk dN iN K stores) →
      ∃ w, addrOf Bs iN t = some w ∧ Hit t.memaddrs w)
    (hKeep : baseKeptB Bs (blk dN iN K stores) = true) :
    Cost σ guestCtx (.while c (blk dN iN K stores)) ((Lw + K - 1) / K + 1) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hSize⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by omega
  have hbody := block_zero (σ := σ) (d := dN) (i := iN) (k := K) stores
  refine Cost.mono (cost_while_addrD (addrOf Bs iN) lo (L + alignSlack 64) K hK
    (by rw [alignSlack_64] at hLs ⊢; omega) hbody (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨w, hw, hhit⟩ := hfirst t ht hc
    refine ⟨w, hw, hit_offset hdom hLs (ht.2.1 ▸ hhit), ?_⟩
    have hv := hw
    unfold addrOf at hv
    cases hidx : wordLocal t iN with
    | none => rw [hidx] at hv; split at hv <;> simp_all
    | some v =>
       have hlocal := wordLocal_some hidx
       have hnext := blk_steps (σ := σ) K stores t v hlocal hc
       exact addrOf_step hw hlocal hnext (baseKept hKeep hc)
  · have : (L + alignSlack 64 + K - 1) / K ≤ (Lw + K - 1) / K :=
      Nat.div_le_div_right (by unfold Lw; omega)
    rw [Nat.zero_add, Nat.mul_one]
    exact Nat.add_le_add_right this 1

abbrev sK (K : Nat) : Nat := (Lw + K - 1) / K + 1

/-- The stride-aware `memcpy` / `memzero` price: `(⌈L/32⌉ + ⌈L/8⌉) + (⌈L/8⌉ + L)` iterations. -/
abbrev copyPriceS : Nat := (sK 32 + sK 8) + (sK 8 + (sK 1 + 0))

theorem copyPriceS_eq : copyPriceS = 44023414799 := by decide

theorem copy_bodyS : Cost σ guestCtx memcpyBody copyPriceS := by
  unfold memcpyBody memSkel
  refine cost_dec (cost_seq (Bp := sK 32 + sK 8) (Bq := sK 8 + (sK 1 + 0)) ?_ ?_)
  · refine Cost.mono (cost_ite (Ba := sK 32 + sK 8) (Bb := 0) ?_ cost_skip)
      (by rw [Nat.max_zero])
    exact cost_seq (loop_costG (by decide) (by decide) (fun t _ hc => first_read hc) (by decide))
      (loop_costG (by decide) (by decide) (fun t _ hc => first_read hc) (by decide))
  · exact cost_seq (loop_costG (by decide) (by decide) (fun t _ hc => first_read hc) (by decide))
      (cost_seq (loop_costG (by decide) (by decide) (fun t _ hc => first_read hc) (by decide)) (cost_return _))

theorem memcpy_costS : CalleeCost σ guestCtx (nm "memcpy") copyPriceS := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_memcpy] at hc
  have body : actual = memcpyBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact copy_bodyS

theorem zero_bodyS : Cost σ guestCtx memzeroBody copyPriceS := by
  unfold memzeroBody memSkel
  refine cost_dec (cost_seq (Bp := sK 32 + sK 8) (Bq := sK 8 + (sK 1 + 0)) ?_ ?_)
  · refine Cost.mono (cost_ite (Ba := sK 32 + sK 8) (Bb := 0) ?_ cost_skip)
      (by rw [Nat.max_zero])
    exact cost_seq (loop_costG (by decide) (by decide) (fun t ht hc => first_write ht hc) (by decide))
      (loop_costG (by decide) (by decide) (fun t ht hc => first_write ht hc) (by decide))
  · exact cost_seq (loop_costG (by decide) (by decide) (fun t ht hc => first_write ht hc) (by decide))
      (cost_seq (loop_costG (by decide) (by decide) (fun t ht hc => first_write ht hc) (by decide)) (cost_return _))

theorem memzero_costS : CalleeCost σ guestCtx (nm "memzero") copyPriceS := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_memzero] at hc
  have body : actual = memzeroBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact zero_bodyS

end InitECandidate.Solver.CopyS

#print axioms InitECandidate.Solver.CopyS.memcpy_costS
#print axioms InitECandidate.Solver.CopyS.memzero_costS
