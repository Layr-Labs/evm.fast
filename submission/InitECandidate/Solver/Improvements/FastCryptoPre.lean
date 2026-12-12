import InitECandidate.Solver.Improvements.FastPrimitives
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Pair.RuleD

/-!
# Fast cryptographic precompiles and helpers (`Improvements/FastCryptoPre.lean`)

1. `costP_while_inc_lessC`: signed count-up loop `while i < c` (`c < 2^63`) starting from `i = 0`.
2. `fp_pow_cost_fast`: `fp_pow` counts down `i = 256` to `0` (`≤ 3,328` ticks, down from `2.40 × 10^20`).
3. `sha256_finish_cost_fast`: `while i < 8` (`≤ 18` ticks, down from `3.69 × 10^19`).
4. `sha256_cost_fast` & `pre_sha256_cost_fast`: stride-64 memory-domain hit bound on `sha256_block`
   (`≤ 2.04 × 10^10` ticks, dropping `pre_sha256` by `10.8 billion×` and `pre_kzg_point_evaluation` by `260 million×`).
5. `blake2b_f_cost_u32` & `pre_blake2f_cost_fast`: `rounds` is assembled from 4 bytes (`< 2^32`),
   bounding `blake2b_f` to `≤ 5.80 × 10^10` ticks (dropping `pre_blake2f` by `7.6 billion×`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Improvements.FastCryptoPre
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.ModB
open InitECandidate.Solver.Divm
open ModexpLocalRules
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. Signed count-up loop `while i < c` (`c < 2^63`) -/

private theorem less_const_toNat {v : BitVec 64} {c : Nat} (hc : c < 2 ^ 63)
    (hv : v.toNat ≤ c)
    (h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less v (BitVec.ofNat 64 c) = true) :
    v.toNat < c := by
  have h2 : (BitVec.ofNat 64 c).toNat = c := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL,
    Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h2, decide_eq_true_eq] at h
  rw [if_pos (by omega), if_pos (by omega)] at h
  exact of_decide_eq_true h

theorem costP_while_inc_lessC {i : MlS} {c B : Nat} {body : ProgHOL 64}
    (hc : c < 2 ^ 63)
    (hbody : Cost σ guestCtx body B)
    (hnc : NoCont σ body)
    (hs : Steps σ i (· + 1) body) :
    Inv.CostP σ guestCtx
      (fun s => ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧ w.toNat ≤ c)
      (.while (.cmp .less (lv i) (cw c)) body) ((c + 1) * (B + 1)) := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup i with
    | some (.val (.word w)) => c - w.toNat
    | _ => 0
  have hsucc : ∀ w : BitVec 64, w.toNat < c → (w + 1).toNat = w.toNat + 1 := by
    intro w hw
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  refine Inv.costP_while
    (I := fun s => ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧ w.toNat ≤ c)
    μ c (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hbody) ?_ ?_ ?_
  · intro s _ ⟨⟨w, hw, hle⟩, hcond⟩ _ hr
    rcases hr with h | h
    · obtain ⟨v, hv, hlt⟩ := cond_var_const hcond
      rw [hw] at hv; cases hv
      have hl := less_const_toNat hc hle hlt
      exact ⟨w + 1, hs s w hw (Or.inl h), by rw [hsucc w hl]; omega⟩
    · exact absurd h (hnc s)
  · intro s _ _ _
    simp only [μ]; split; exact Nat.sub_le _ _; exact Nat.zero_le _
  · intro k s _ ⟨⟨w, hw, hle⟩, hcond, hk⟩ _ hexit
    obtain ⟨v, hv, hlt⟩ := cond_var_const hcond
    rw [hw] at hv; cases hv
    have hl := less_const_toNat hc hle hlt
    have hafter := hs s w hw (by rcases hexit with h | h; exact Or.inl h; exact Or.inr h)
    subst hk
    simp only [μ, hafter, hw, hsucc w hl]
    omega

theorem cost_dec_while_inc_lessC {i : MlS} {c B Br : Nat} {body rest : ProgHOL 64}
    (hc : c < 2 ^ 63)
    (hbody : Cost σ guestCtx body B)
    (hnc : NoCont σ body)
    (hs : Steps σ i (· + 1) body)
    (hrest : Cost σ guestCtx rest Br) :
    Cost σ guestCtx (.dec i .one (cw 0) (.seq (.while (.cmp .less (lv i) (cw c)) body) rest))
      ((c + 1) * (B + 1) + Br) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre
    (Inv.costP_seq (R := fun _ => True) (costP_while_inc_lessC hc hbody hnc hs)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hrest)) ?_
  intro t _ ht; subst ht
  exact ⟨0#64, lk_set_self _ _ _, Nat.zero_le _⟩

theorem cost_assign_while_inc_lessC {i : MlS} {c B Br : Nat} {body rest : ProgHOL 64}
    (hc : c < 2 ^ 63)
    (hbody : Cost σ guestCtx body B)
    (hnc : NoCont σ body)
    (hs : Steps σ i (· + 1) body)
    (hrest : Cost σ guestCtx rest Br) :
    Cost σ guestCtx (.seq (.assign .local i (cw 0)) (.seq (.while (.cmp .less (lv i) (cw c)) body) rest))
      (0 + ((c + 1) * (B + 1) + Br)) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_seq
    (R := fun t => ∃ w : BitVec 64, t.locals.lookup i = some (.val (.word w)) ∧ w.toNat ≤ c)
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_
    (Inv.costP_seq (R := fun _ => True) (costP_while_inc_lessC hc hbody hnc hs)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hrest))
  exact hoare_assign fun s _ _ v hv _ _ => by
    rw [ev_cw] at hv; cases hv
    exact ⟨0#64, lk_set_self _ _ _, Nat.zero_le _⟩

/-! ## 2. `fp_pow` (`≤ 3,328` ticks, down from `2.40 × 10^20`) -/

def fpPowBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_fp_pow).2.2.1

def fpPowLoopBody : ProgHOL 64 :=
  match fpPowBody with
  | .dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b) _))) => b
  | p => p

theorem code_fp_pow :
    guestCode (nm "fp_pow") =
      some ([(nm "a", .comb [.one, .one, .one, .one]), (nm "e", .comb [.one, .one, .one, .one])],
        fpPowBody, .comb [.one, .one, .one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_fp_pow =
      (nm "fp_pow", [(nm "a", .comb [.one, .one, .one, .one]), (nm "e", .comb [.one, .one, .one, .one])],
        fpPowBody, .comb [.one, .one, .one, .one]) := by
    unfold fpPowBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 155) (by decide)) ⟨_, rfl⟩ h

theorem fpPowBody_eq :
    fpPowBody =
      .dec (nm "r") (.comb [.one, .one, .one, .one]) (.rstruct [cw 1, cw 0, cw 0, cw 0])
        (.dec (nm "started") .one (cw 0)
          (.dec (nm "i") .one (cw 256)
            (.seq (.while (.cmp .lower (cw 0) (lv (nm "i"))) fpPowLoopBody)
              (.return (lv (nm "r")))))) := by
  unfold fpPowBody fpPowLoopBody
  conv => lhs; cbv
  conv => rhs; cbv

private theorem fpPowLoopBody_cost : Cost σ guestCtx fpPowLoopBody 12 := by
  unfold fpPowLoopBody fpPowBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

private theorem fpPowLoopBody_steps : Steps σ (nm "i") (· - 1) fpPowLoopBody :=
  stepsB_sound (nm "i") false fpPowLoopBody (by decide_cbv)

abbrev fpPowPFast : Nat := 3328

theorem fp_pow_cost_fast : CalleeCost σ guestCtx (nm "fp_pow") fpPowPFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_fp_pow] at hc
  have hact : actual = fpPowBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact, fpPowBody_eq]
  have hloop : Inv.CostP σ guestCtx (fun s => wordOf s (nm "i") ≤ 256)
      (.while (.cmp .lower (cw 0) (lv (nm "i"))) fpPowLoopBody) (256 * (12 + 1)) := by
    refine (Divm.loop_costP (I := fun _ => True) (cap := 256) (B := 12)
      (nonzero_lower_zero (nm "i")) fpPowLoopBody_steps (fun _ _ => trivial)
      (Inv.costP_of_cost fpPowLoopBody_cost) (fun _ _ _ _ _ => trivial)).pre ?_
    intro s _ h; exact ⟨trivial, h⟩
  have hdec_i : Cost σ guestCtx
      (.dec (nm "i") .one (cw 256)
        (.seq (.while (.cmp .lower (cw 0) (lv (nm "i"))) fpPowLoopBody) (.return (lv (nm "r")))))
      (256 * (12 + 1) + 0) := by
    apply Inv.cost_of_costP_true
    refine Inv.costP_dec fun s _ _ v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine Inv.CostP.pre
      (Inv.costP_seq (R := fun _ => True) hloop (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))) ?_
    intro t _ ht; subst ht
    simp only [wordOf, lk_set_self]
    decide
  exact (cost_dec (cost_dec hdec_i)).mono (by unfold fpPowPFast; omega)

/-! ## 3. `sha256_finish` (`≤ 18` ticks), `sha256` (`≤ 2.04 × 10^10` ticks), and `pre_sha256` -/

def shaFinBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_sha256_finish).2.2.1

def shaFinLoopBody : ProgHOL 64 :=
  match shaFinBody with
  | .dec _ _ _ (.seq (.while _ b) _) => b
  | p => p

theorem code_sha256_finish :
    guestCode (nm "sha256_finish") =
      some ([(nm "stp", .one), (nm "out", .one)], shaFinBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_sha256_finish =
      (nm "sha256_finish", [(nm "stp", .one), (nm "out", .one)], shaFinBody, .one) := by
    unfold shaFinBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 94) (by decide)) ⟨_, rfl⟩ h

theorem shaFinBody_eq :
    shaFinBody =
      .dec (nm "i") .one (cw 0)
        (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) shaFinLoopBody) (.return (cw 0))) := by
  unfold shaFinBody shaFinLoopBody
  conv => lhs; cbv
  conv => rhs; cbv

private theorem shaFinLoopBody_cost : Cost σ guestCtx shaFinLoopBody 1 := by
  unfold shaFinLoopBody shaFinBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

abbrev shaFinPFast : Nat := 18

theorem sha256_finish_cost_fast : CalleeCost σ guestCtx (nm "sha256_finish") shaFinPFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_sha256_finish] at hc
  have hact : actual = shaFinBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact, shaFinBody_eq]
  exact (cost_dec_while_inc_lessC (by decide) shaFinLoopBody_cost
    (noContB_sound shaFinLoopBody (by decide_cbv))
    (stepsB_sound (nm "i") true shaFinLoopBody (by decide_cbv))
    (cost_return _)).mono (by unfold shaFinPFast; omega)

theorem code_sha256_block :
    guestCode (nm "sha256_block") =
      some ([(nm "stp", .one), (nm "blk", .one)], (fnEntry Guest.Software.guestFn_sha256_block).2.2.1, .one) := by
  have h : fnEntry Guest.Software.guestFn_sha256_block =
      (nm "sha256_block", [(nm "stp", .one), (nm "blk", .one)], (fnEntry Guest.Software.guestFn_sha256_block).2.2.1, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 93) (by decide)) ⟨_, rfl⟩ h

private theorem dec_eval_some {s : PanSemStateFiniteExact 64 σ} {x : MlS} {sh : ShapeHOL}
    {e : ExpHOL 64} {k : ProgHOL 64}
    (htr : Tracked (evaluateHOLFiniteState s (.dec x sh e k)).1) :
    ∃ v, ev s e = some v := by
  rw [evaluateHOLFiniteState_eq_evaluate_def] at htr
  dsimp only at htr
  split at htr
  · cases htr
  · rename_i v hv; exact ⟨v, hv⟩

private theorem ev_op_first {s : PanSemStateFiniteExact 64 σ} {o : Flapjack.BinOp}
    {e : ExpHOL 64} {es : List (ExpHOL 64)} {v : ValueHOL 64}
    (h : ev s (.op o (e :: es)) = some v) : ∃ v1, ev s e = some v1 := by
  simp only [ev, evalHOLExact] at h
  split at h
  · rename_i vs hvs
    obtain ⟨v1, _, _, hv1, _⟩ := evs_cons_inv hvs
    exact ⟨v1, hv1⟩
  · simp at h

private theorem ev_shift_first {s : PanSemStateFiniteExact 64 σ} {sh : Flapjack.Shift}
    {e1 e2 : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.shift sh e1 e2) = some v) : ∃ v1, ev s e1 = some v1 := by
  simp only [ev, evalHOLExact] at h
  split at h
  · rename_i w1 w2 hv1 _; exact ⟨.val (.word w1), hv1⟩
  · simp at h

theorem funSpec_sha256_block_hit :
    FunSpec σ guestCtx (nm "sha256_block")
      (fun vs _ r _ => ∀ v, r = .returned v → ∀ stp blk, vs = [stp, .val (.word blk)] → Hit guestCtx.memaddrs blk) := by
  intro vs body callee rs hl s hs hloc r hr v hret stp blk hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_sha256_block hl
  subst hvs hret
  have h2 : ([stp, .val (.word blk)] : List (ValueHOL 64)).length = 2 := rfl
  have hblk : s.locals.lookup (nm "blk") = some (.val (.word blk)) := by
    have l1 := (hall 1 (by decide) (by omega)).1; rw [hloc]; exact l1
  have hshape : ∃ rest_es rest_k, (fnEntry Guest.Software.guestFn_sha256_block).2.2.1 =
      .dec (nm "w0") .one
        (.op .or (.shift .lsl (.loadByte (.op .add [lv (nm "blk"), cw 0])) (cw 24) :: rest_es))
        rest_k := by
    refine ⟨match (fnEntry Guest.Software.guestFn_sha256_block).2.2.1 with
            | .dec _ _ (.op _ (_ :: es)) _ => es | _ => [],
            match (fnEntry Guest.Software.guestFn_sha256_block).2.2.1 with
            | .dec _ _ _ k => k | x => x, ?_⟩
    conv => lhs; cbv
    conv => rhs; cbv
  obtain ⟨rest_es, rest_k, hsh⟩ := hshape
  rw [hsh] at hr
  have htr : Tracked (evaluateHOLFiniteState s (.dec (nm "w0") .one
      (.op .or (.shift .lsl (.loadByte (.op .add [lv (nm "blk"), cw 0])) (cw 24) :: rest_es)) rest_k)).1 := by
    rw [hr]; trivial
  obtain ⟨v0, hv0⟩ := dec_eval_some htr
  obtain ⟨v1, hv1⟩ := ev_op_first hv0
  obtain ⟨v2, hv2⟩ := ev_shift_first hv1
  obtain ⟨w, hw, hhit⟩ := ev_loadByte_hit hv2
  have hadd : ev s (.op .add [lv (nm "blk"), cw 0]) = some (.val (.word (blk + 0))) :=
    ev_add2 (show ev s (lv (nm "blk")) = _ from hblk) (ev_cw s 0)
  rw [hadd] at hw; cases hw
  rw [← hs.2.1]; simpa using hhit

def shaBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_sha256).2.2.1

def shaLoopBody : ProgHOL 64 :=
  .seq (.call (some (none, none)) (nm "sha256_block")
      [.var .global (nm "sha_st"), .op .add [lv (nm "p"), lv (nm "i")]])
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 64]))

def shaLoop : ProgHOL 64 :=
  .while (.cmp .notLower (lv (nm "len")) (.op .add [lv (nm "i"), cw 64])) shaLoopBody

def shaTail : ProgHOL 64 :=
  match shaBody with
  | .seq _ (.dec _ _ _ (.seq _ t)) => t
  | p => p

theorem code_sha256 :
    guestCode (nm "sha256") =
      some ([(nm "p", .one), (nm "len", .one), (nm "out", .one)], shaBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_sha256 =
      (nm "sha256", [(nm "p", .one), (nm "len", .one), (nm "out", .one)], shaBody, .one) := by
    unfold shaBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 95) (by decide)) ⟨_, rfl⟩ h

theorem shaBody_eq :
    shaBody =
      .seq (.call (some (none, none)) (nm "sha256_state_init") [.var .global (nm "sha_st")])
        (.dec (nm "i") .one (cw 0) (.seq shaLoop shaTail)) := by
  unfold shaBody shaLoop shaLoopBody shaTail
  conv => lhs; cbv
  conv => rhs; cbv

private theorem cost_while_addr64 {X : Ctx 64} {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K : Nat) (hLK : L + K ≤ 2 ^ 64) (hb : Cost σ X body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → Completes t body →
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, 64 ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Cost σ X (.while c body) (((L + 63) / 64 + 1) * (B + 1)) := by
  refine cost_while (fun s => match addr s with | some w => (L - (w - lo).toNat + 63) / 64 | none => 0)
    ((L + 63) / 64) hb (fun s _ _ => by split <;> omega) ?_
  intro s hs _ _ hexit
  obtain ⟨w, hw, hwL, d, hd1, hdK, hw'⟩ := hacc (decClockHOLFinite s) hs hexit
  rw [hdecA] at hw
  rw [hw, hw']
  have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
    have e : w + d - lo = (w - lo) + d := by bv_omega
    rw [e, BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
  simp only [hsum]
  omega

private def sAddr (t : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match wordLocal t (nm "p"), wordLocal t (nm "i") with
  | some P, some I => some (P + I)
  | _, _ => none

private theorem shaLoopBody_steps : Steps σ (nm "i") (· + BitVec.ofNat 64 64) shaLoopBody := by
  unfold shaLoopBody
  refine steps_seq_right
    (keepsB_sound (σ := σ) (nm "i") _ (by decide_cbv))
    (noContB_sound (σ := σ) _ (by decide_cbv)) ?_
  intro s v hv _
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [lv, cw, evalHOLExact, evalListHOLExact, hv, wordOpHOL, wordOp, valueIsWord, valueWord,
    isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL,
    setVarHOLFinite, FUPDATE]

private theorem shaLoopBody_hit :
    ∀ (t : PanSemStateFiniteExact 64 σ), InCtx t guestCtx → Completes t shaLoopBody →
      ∃ P I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word P)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (P + I) := by
  intro t ht hc
  let Goal : Prop :=
    ∃ P I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word P)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧ Hit guestCtx.memaddrs (P + I)
  have H : Hoare σ guestCtx (fun s => s = t) shaLoopBody
      (fun r _ => r = none ∨ r = some .continue → Goal) := by
    unfold shaLoopBody
    refine hoare_seq (R := fun r _ => r = none ∧ Goal) ?_ ?_ ?_
    · refine hoare_callD funSpec_sha256_block_hit ?_
      intro s1 _ hs1 vs' hvs' _ v' _ hR _
      subst hs1
      obtain ⟨a0, a1, rfl, -, e1⟩ := Inv.evs_two_inv hvs'
      obtain ⟨P, I, hP, hI, ha1⟩ := Inv.ev_add2_inv e1
      subst ha1
      exact ⟨rfl, P, I, hP, hI, hR v' rfl a0 (P + I) rfl⟩
    · intro r' _ _ hr' _ h _; exact absurd h.1 hr'
    · exact hoare_assign fun _ _ hF _ _ _ _ => hF.2
  have htr : Tracked (evaluateHOLFiniteState t shaLoopBody).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  exact H t ht rfl htr hc

private theorem shaLoopBody_cost : Cost σ guestCtx shaLoopBody (1 + 0 + 0 + 0) := by
  have hblk : CalleeCost σ guestCtx (nm "sha256_block") 0 := Walk.hFind23_cost (by decide_cbv)
  exact cost_seq (cost_call (Bh := 0) hblk (by intro _ _ _ _ h; cases h)) (cost_assign _ _ _)

private theorem shaLoop_cost :
    Cost σ guestCtx shaLoop (((2 ^ 35 + 8 + 63) / 64 + 1) * ((1 + 0 + 0 + 0) + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addr64 sAddr lo (L + alignSlack 64) 64
    (by unfold addrStepMax at hL; omega) shaLoopBody_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨P, I, hP, hI, hm⟩ := shaLoopBody_hit t ht hc
    have hw : sAddr t = some (P + I) := by unfold sAddr wordLocal; rw [hP, hI]
    refine ⟨P + I, hw, hit_offset hdom hLs hm, BitVec.ofNat 64 64, by decide, by decide, ?_⟩
    have hI' := shaLoopBody_steps t I hI hc
    have hP' := keepsB_sound (σ := σ) (nm "p") shaLoopBody (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold sAddr wordLocal
    rw [hP', hP, hI', BitVec.add_assoc]
  · rw [hsl]; exact Nat.mul_le_mul_right _ (by omega)

private def shaTailTbl : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost (overrideCost
    (([], [], []) : TblState)
    (nm "memzero") 9663676429)
    (nm "memcpy") 9663676429)
    (nm "st_be64") 3)
    (nm "sha256_block") 0)
    (nm "sha256_finish") shaFinPFast

private theorem shaTailTbl_sound : StateSound σ guestCtx shaTailTbl := by
  unfold shaTailTbl
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound stateSound_empty
      (Walk.hFind23_cost (by decide_cbv)))
      (Walk.hFind23_cost (by decide_cbv)))
      (Walk.hFind23_cost (by decide_cbv)))
      (Walk.hFind23_cost (by decide_cbv)))
      sha256_finish_cost_fast

private theorem shaTail_cost : Cost σ guestCtx shaTail 19327352885 := by
  unfold shaTail shaBody
  exact CompactCostReplay.program_cost shaTailTbl_sound (by decide_cbv)

abbrev sha256PFast : Nat := 20401094715

theorem sha256_cost_fast : CalleeCost σ guestCtx (nm "sha256") sha256PFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_sha256] at hc
  have hact : actual = shaBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact, shaBody_eq]
  have hinitC : CalleeCost σ guestCtx (nm "sha256_state_init") 0 := Walk.hFind23_cost (by decide_cbv)
  have hinit : Cost σ guestCtx
      (.call (some (none, none)) (nm "sha256_state_init") [.var .global (nm "sha_st")]) (1 + 0 + 0) :=
    cost_call (Bh := 0) hinitC (by intro _ _ _ _ h; cases h)
  exact (cost_seq hinit (cost_dec (cost_seq shaLoop_cost shaTail_cost))).mono
    (by unfold sha256PFast; omega)

private def preShaTbl : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost
    (([], [], []) : TblState)
    (nm "words_of") 2)
    (nm "charge_gas") 0)
    (nm "alloc") 2)
    (nm "sha256") sha256PFast

private theorem preShaTbl_sound : StateSound σ guestCtx preShaTbl := by
  unfold preShaTbl
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound stateSound_empty
      (Walk.hFind23_cost (by decide_cbv)))
      (Walk.hFind23_cost (by decide_cbv)))
      (Walk.hFind23_cost (by decide_cbv)))
      sha256_cost_fast

abbrev preSha256PFast : Nat := sha256PFast + 8

theorem pre_sha256_cost_fast : CalleeCost σ guestCtx (nm "pre_sha256") preSha256PFast :=
  CompactCostReplay.callee_cost (B := preSha256PFast)
    (p := declPair Guest.Software.guestFn_pre_sha256) preShaTbl_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 824) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

/-! ## 4. `blake2b_f` (`rounds < 2^32`) and `pre_blake2f` (`≤ 5.80 × 10^10` ticks) -/

def b2fBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_blake2b_f).2.2.1

def b2fS1 : ProgHOL 64 := match b2fBody with | .seq a _ => a | x => x
def b2fS2 : ProgHOL 64 := match b2fBody with | .seq _ (.seq a _) => a | x => x
def b2fS3 : ProgHOL 64 := match b2fBody with | .seq _ (.seq _ (.seq a _)) => a | x => x
def b2fS4 : ProgHOL 64 := match b2fBody with | .seq _ (.seq _ (.seq _ (.seq a _))) => a | x => x
def b2fS5 : ProgHOL 64 := match b2fBody with | .seq _ (.seq _ (.seq _ (.seq _ (.seq a _)))) => a | x => x

def b2fLoop1Body : ProgHOL 64 :=
  match b2fBody with
  | .seq _ (.seq _ (.seq _ (.seq _ (.seq _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b1) _))))))) => b1
  | p => p

def b2fLoop2Body : ProgHOL 64 :=
  match b2fBody with
  | .seq _ (.seq _ (.seq _ (.seq _ (.seq _ (.dec _ _ _ (.dec _ _ _ (.seq _ (.dec _ _ _ (.seq (.while _ b2) _))))))))) => b2
  | p => p

theorem code_blake2b_f :
    guestCode (nm "blake2b_f") =
      some ([(nm "rounds", .one), (nm "h", .one), (nm "m", .one),
             (nm "t0", .one), (nm "t1", .one), (nm "f", .one)], b2fBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_blake2b_f =
      (nm "blake2b_f",
        [(nm "rounds", .one), (nm "h", .one), (nm "m", .one),
         (nm "t0", .one), (nm "t1", .one), (nm "f", .one)], b2fBody, .one) := by
    unfold b2fBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 623) (by decide)) ⟨_, rfl⟩ h

theorem b2fBody_eq :
    b2fBody = .seq b2fS1 (.seq b2fS2 (.seq b2fS3 (.seq b2fS4 (.seq b2fS5
      (.dec (nm "r") .one (cw 0)
        (.dec (nm "row") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "r")) (lv (nm "rounds"))) b2fLoop1Body)
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) b2fLoop2Body)
                (.return (cw 0))))))))))) := by
  unfold b2fBody b2fS1 b2fS2 b2fS3 b2fS4 b2fS5 b2fLoop1Body b2fLoop2Body
  conv => lhs; cbv
  conv => rhs; cbv

private theorem b2fS1_cost : Cost σ guestCtx b2fS1 9663676430 := by
  unfold b2fS1 b2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)
private theorem b2fS2_cost : Cost σ guestCtx b2fS2 9663676430 := by
  unfold b2fS2 b2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)
private theorem b2fS3_cost : Cost σ guestCtx b2fS3 0 := by
  unfold b2fS3 b2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)
private theorem b2fS4_cost : Cost σ guestCtx b2fS4 0 := by
  unfold b2fS4 b2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)
private theorem b2fS5_cost : Cost σ guestCtx b2fS5 0 := by
  unfold b2fS5 b2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)

private theorem b2fLoop1_cost : Cost σ guestCtx b2fLoop1Body 8 := by
  unfold b2fLoop1Body b2fBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

private theorem b2fLoop2_cost : Cost σ guestCtx b2fLoop2Body 0 := by
  unfold b2fLoop2Body b2fBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

abbrev b2fPFast : Nat := 57982058600

theorem blake2b_f_cost_u32 :
    Inv.CalleeCostP σ guestCtx (nm "blake2b_f")
      (fun vs _ => smallNat (2 ^ 32 - 1) vs[0]?) b2fPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_blake2b_f hl
  have h6 : vs.length = 6 := by rw [← hlen]; rfl
  rw [b2fBody_eq]
  have htail : Cost σ guestCtx
      (.dec (nm "i") .one (cw 0)
        (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) b2fLoop2Body) (.return (cw 0))))
      ((8 + 1) * (0 + 1) + 0) :=
    cost_dec_while_inc_lessC (by decide) b2fLoop2_cost
      (noContB_sound b2fLoop2Body (by decide_cbv))
      (stepsB_sound (nm "i") true b2fLoop2Body (by decide_cbv)) (cost_return _)
  have hloop1 : Inv.CostP σ guestCtx
      (fun t => smallNat (2 ^ 32 - 1) (t.locals.lookup (nm "rounds")) ∧
        ∃ w : BitVec 64, t.locals.lookup (nm "r") = some (.val (.word w)) ∧ w.toNat ≤ 2 ^ 32 - 1)
      (.while (.cmp .lower (lv (nm "r")) (lv (nm "rounds"))) b2fLoop1Body)
      ((2 ^ 32 - 1 + 1) * (8 + 1)) := by
    refine Divm.costP_while_inc_lowerV
      (I := fun t => smallNat (2 ^ 32 - 1) (t.locals.lookup (nm "rounds")))
      (by decide) (fun _ h => h)
      (Inv.costP_of_cost b2fLoop1_cost) ?_
      (noContB_sound b2fLoop1Body (by decide_cbv))
      (stepsB_sound (nm "r") true b2fLoop1Body (by decide_cbv)) ?_
    · intro t _ ⟨hR, _⟩ _ hr
      have hk := keepsB_sound (σ := σ) (nm "rounds") b2fLoop1Body (by decide_cbv) t (by simp [LoopExit, hr])
      rw [hk]; exact hR
    · intro t ⟨w, hw, hle⟩ z hz; rw [hw] at hz; cases hz; exact hle
  have hcore : Inv.CostP σ guestCtx
      (fun t => smallNat (2 ^ 32 - 1) (t.locals.lookup (nm "rounds")))
      (.dec (nm "r") .one (cw 0)
        (.dec (nm "row") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "r")) (lv (nm "rounds"))) b2fLoop1Body)
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) b2fLoop2Body) (.return (cw 0)))))))
      ((2 ^ 32 - 1 + 1) * (8 + 1) + ((8 + 1) * (0 + 1) + 0)) := by
    refine Inv.costP_dec fun s0 _ hR0 v0 hv0 _ => ?_
    rw [ev_cw] at hv0; cases hv0
    refine Inv.costP_dec fun s1' _ hs1' v1 hv1 _ => ?_
    subst hs1'
    refine Inv.CostP.pre
      (Inv.costP_seq (R := fun _ => True) hloop1 (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost htail)) ?_
    intro t _ ht; subst ht
    refine ⟨?_, 0#64, ?_, Nat.zero_le _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hR0
    · rw [lk_set_ne _ _ (by decide), lk_set_self]
  have hseqK : ∀ {p q : ProgHOL 64} {Bp Bq : Nat},
      Cost σ guestCtx p Bp → keepsB (nm "rounds") p = true →
      Inv.CostP σ guestCtx (fun t => smallNat (2 ^ 32 - 1) (t.locals.lookup (nm "rounds"))) q Bq →
      Inv.CostP σ guestCtx (fun t => smallNat (2 ^ 32 - 1) (t.locals.lookup (nm "rounds"))) (.seq p q) (Bp + Bq) := by
    intro p q Bp Bq hp hkp hq
    refine Inv.costP_seq (R := fun t => smallNat (2 ^ 32 - 1) (t.locals.lookup (nm "rounds")))
      (Inv.costP_of_cost hp) ?_ hq
    intro t _ hR _ hr
    have hk := keepsB_sound (σ := σ) (nm "rounds") p hkp t (by simp [LoopExit, hr])
    rw [hk]; exact hR
  have hallP :=
    hseqK b2fS1_cost (by decide_cbv)
      (hseqK b2fS2_cost (by decide_cbv)
        (hseqK b2fS3_cost (by decide_cbv)
          (hseqK b2fS4_cost (by decide_cbv)
            (hseqK b2fS5_cost (by decide_cbv) hcore))))
  refine Inv.CostP.mono (Inv.CostP.pre hallP ?_) (by unfold b2fPFast; omega)
  rintro s _ ⟨hloc, h0⟩
  rw [List.getElem?_eq_getElem (by omega)] at h0
  have l0 := (hall 0 (by decide) (by omega)).1
  rw [hloc]; exact l0 ▸ h0

private theorem ev_loadByte_lt256 {s : PanSemStateFiniteExact 64 σ} {a : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.loadByte a) = some v) :
    ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat < 256 := by
  simp only [ev, evalHOLExact] at h
  split at h
  · obtain ⟨b, -, rfl⟩ := Option.map_eq_some_iff.mp h
    refine ⟨BitVec.ofNat 64 b.toNat, rfl, ?_⟩
    have hb : b.toNat < 256 := b.toNat_lt
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    exact hb
  · simp at h

private theorem ev_shl_lt {s : PanSemStateFiniteExact 64 σ} {e : ExpHOL 64} {k : Nat} {v : ValueHOL 64}
    (hk : k ≤ 24)
    (he : ∀ v1, ev s e = some v1 → ∃ w : BitVec 64, v1 = .val (.word w) ∧ w.toNat < 256)
    (h : ev s (.shift .lsl e (cw k)) = some v) :
    ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat < 2 ^ 32 := by
  simp only [ev, evalHOLExact] at h
  split at h
  · rename_i w1 w2 hv1 hv2
    obtain ⟨w, hwEq, hw⟩ := he (.val (.word w1)) hv1
    cases hwEq
    simp only [cw, evalHOLExact, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hv2
    subst hv2
    simp only [wordShiftHOL] at h
    have hk64 : (BitVec.ofNat 64 k).toNat = k := by
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    have hlt64 : ¬ ((BitVec.ofNat 64 k).toNat ≠ 0 ∧ 64 ≤ (BitVec.ofNat 64 k).toNat) := by
      rw [hk64]; omega
    rw [if_neg hlt64] at h
    simp only [Option.map_some, Option.some.injEq] at h
    subst h
    refine ⟨_, rfl, ?_⟩
    have hpow : 2 ^ k ≤ 2 ^ 24 := Nat.pow_le_pow_right (by decide) hk
    have hmul : w1.toNat * 2 ^ k < 2 ^ 32 := by nlinarith
    rw [BitVec.toNat_shiftLeft, hk64, Nat.shiftLeft_eq, Nat.mod_eq_of_lt (by omega)]
    exact hmul
  · simp at h

private theorem ev_or4_lt_u32 {s : PanSemStateFiniteExact 64 σ} {e0 e1 e2 e3 : ExpHOL 64} {v : ValueHOL 64}
    (h0 : ∀ v', ev s e0 = some v' → ∃ w : BitVec 64, v' = .val (.word w) ∧ w.toNat < 2 ^ 32)
    (h1 : ∀ v', ev s e1 = some v' → ∃ w : BitVec 64, v' = .val (.word w) ∧ w.toNat < 2 ^ 32)
    (h2 : ∀ v', ev s e2 = some v' → ∃ w : BitVec 64, v' = .val (.word w) ∧ w.toNat < 2 ^ 32)
    (h3 : ∀ v', ev s e3 = some v' → ∃ w : BitVec 64, v' = .val (.word w) ∧ w.toNat < 2 ^ 32)
    (h : ev s (.op .or [e0, e1, e2, e3]) = some v) :
    smallNat (2 ^ 32 - 1) (some v) := by
  simp only [ev, evalHOLExact] at h
  split at h
  · rename_i vs hvs
    obtain ⟨v0, r0, rfl, hv0, hvs1⟩ := evs_cons_inv hvs
    obtain ⟨v1, r1, rfl, hv1, hvs2⟩ := evs_cons_inv hvs1
    obtain ⟨v2, r2, rfl, hv2, hvs3⟩ := evs_cons_inv hvs2
    obtain ⟨v3, r3, rfl, hv3, hvs4⟩ := evs_cons_inv hvs3
    rw [evs_nil] at hvs4; cases hvs4
    obtain ⟨w0, rfl, hw0⟩ := h0 v0 hv0
    obtain ⟨w1, rfl, hw1⟩ := h1 v1 hv1
    obtain ⟨w2, rfl, hw2⟩ := h2 v2 hv2
    obtain ⟨w3, rfl, hw3⟩ := h3 v3 hv3
    simp only [List.all_cons, List.all_nil, valueIsWord, Bool.and_true, ite_true,
      List.map_cons, List.map_nil, valueWord, wordOpHOL, wordOp, Option.map_some,
      Option.some.injEq] at h
    subst h
    refine ⟨_, rfl, ?_⟩
    have hfold : ((w0 ||| (w1 ||| (w2 ||| (w3 ||| 0#64))))).toNat < 2 ^ 32 := by
      simp only [BitVec.toNat_or, BitVec.toNat_ofNat, Nat.zero_mod, Nat.or_zero]
      exact Nat.or_lt_two_pow hw0 (Nat.or_lt_two_pow hw1 (Nat.or_lt_two_pow hw2 hw3))
    have hfold' : List.foldr (fun x acc => x ||| acc) 0#64 [w0, w1, w2, w3] =
        (w0 ||| (w1 ||| (w2 ||| (w3 ||| 0#64)))) := rfl
    change (List.foldr (fun x acc => x ||| acc) 0#64 [w0, w1, w2, w3]).toNat ≤ 2 ^ 32 - 1
    rw [hfold']; omega
  · simp at h

def pb2fBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_pre_blake2f).2.2.1

def pb2fL1B : ProgHOL 64 := match pb2fBody with
  | .dec _ _ _ (.dec _ _ _ (.seq _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq _ (.seq _
      (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _
        (.dec _ _ _ (.seq (.while _ b1) _))))))))))))) => b1 | x => x

def pb2fL2B : ProgHOL 64 := match pb2fBody with
  | .dec _ _ _ (.dec _ _ _ (.seq _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq _ (.seq _
      (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _
        (.dec _ _ _ (.seq _ (.seq _ (.seq (.while _ b2) _))))))))))))))) => b2 | x => x

def pb2fCall : ProgHOL 64 := match pb2fBody with
  | .dec _ _ _ (.dec _ _ _ (.seq _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq _ (.seq _
      (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _
        (.dec _ _ _ (.seq _ (.seq _ (.seq _ (.seq c _)))))))))))))))) => c | x => x

def pb2fRestArgs : List (ExpHOL 64) := match pb2fCall with
  | .call _ _ (_ :: rest) => rest | _ => []

def pb2fL3B : ProgHOL 64 := match pb2fBody with
  | .dec _ _ _ (.dec _ _ _ (.seq _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq _ (.seq _
      (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _
        (.dec _ _ _ (.seq _ (.seq _ (.seq _ (.seq _ (.seq _ (.seq (.while _ b3) _)))))))))))))))))) => b3 | x => x

def pb2fEndTail : ProgHOL 64 := match pb2fBody with
  | .dec _ _ _ (.dec _ _ _ (.seq _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq _ (.seq _
      (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _
        (.dec _ _ _ (.seq _ (.seq _ (.seq _ (.seq _ (.seq _ (.seq _ t)))))))))))))))))) => t | x => x

def pb2fRoundsE : ExpHOL 64 :=
  .op .or [.shift .lsl (.loadByte (lv (nm "data"))) (cw 24),
           .shift .lsl (.loadByte (.op .add [lv (nm "data"), cw 1])) (cw 16),
           .shift .lsl (.loadByte (.op .add [lv (nm "data"), cw 2])) (cw 8),
           .loadByte (.op .add [lv (nm "data"), cw 3])]

theorem code_pre_blake2f :
    guestCode (nm "pre_blake2f") = some ([], pb2fBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_pre_blake2f =
      (nm "pre_blake2f", [], pb2fBody, .one) := by
    unfold pb2fBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 827) (by decide)) ⟨_, rfl⟩ h

theorem pb2fBody_eq :
    pb2fBody =
      .dec (nm "msg") .one (.load .one (.op .add [.var .global (nm "ev"), cw 112]))
        (.dec (nm "n") .one (.load .one (.op .add [lv (nm "msg"), cw 96]))
          (.seq (.ite (.cmp .notEqual (lv (nm "n")) (cw 213)) (.raise (nm "EvmErr") (cw 10)) .skip)
            (.dec (nm "data") .one (.load .one (.op .add [lv (nm "msg"), cw 88]))
              (.dec (nm "rounds") .one pb2fRoundsE
                (.dec (nm "f") .one (.loadByte (.op .add [lv (nm "data"), cw 212]))
                  (.seq (.call (some (none, none)) (nm "charge_gas") [lv (nm "rounds")])
                    (.seq (.ite (.cmp .lower (cw 1) (lv (nm "f"))) (.raise (nm "EvmErr") (cw 10)) .skip)
                      (.decCall (nm "out") .one (nm "alloc") [cw 64]
                        (.decCall (nm "mark") .one (nm "heap_mark") []
                          (.decCall (nm "h") .one (nm "alloc") [cw 64]
                            (.decCall (nm "m") .one (nm "alloc") [cw 128]
                              (.dec (nm "i") .one (cw 0)
                                (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL1B)
                                  (.seq (.assign .local (nm "i") (cw 0))
                                    (.seq (.while (.cmp .less (lv (nm "i")) (cw 16)) pb2fL2B)
                                      (.seq (.call (some (none, none)) (nm "blake2b_f") (lv (nm "rounds") :: pb2fRestArgs))
                                        (.seq (.assign .local (nm "i") (cw 0))
                                          (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL3B)
                                            pb2fEndTail)))))))))))))))))) := by
  unfold pb2fBody pb2fL1B pb2fL2B pb2fRestArgs pb2fCall pb2fL3B pb2fEndTail pb2fRoundsE
  conv => lhs; cbv
  conv => rhs; cbv

private theorem pb2fL1B_cost : Cost σ guestCtx pb2fL1B 0 := by
  unfold pb2fL1B pb2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)
private theorem pb2fL2B_cost : Cost σ guestCtx pb2fL2B 0 := by
  unfold pb2fL2B pb2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)
private theorem pb2fL3B_cost : Cost σ guestCtx pb2fL3B 3 := by
  unfold pb2fL3B pb2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)
private theorem pb2fEndTail_cost : Cost σ guestCtx pb2fEndTail 1 := by
  unfold pb2fEndTail pb2fBody; exact Walk.cost_guest_costAH23 (by decide_cbv)

abbrev preBlake2fPFast : Nat := b2fPFast + 100

theorem pre_blake2f_cost_fast : CalleeCost σ guestCtx (nm "pre_blake2f") preBlake2fPFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_pre_blake2f] at hc
  have hact : actual = pb2fBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact, pb2fBody_eq]
  have htail3 : Cost σ guestCtx
      (.seq (.assign .local (nm "i") (cw 0))
        (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL3B) pb2fEndTail))
      (0 + ((8 + 1) * (3 + 1) + 1)) :=
    cost_assign_while_inc_lessC (by decide) pb2fL3B_cost
      (noContB_sound pb2fL3B (by decide_cbv))
      (stepsB_sound (nm "i") true pb2fL3B (by decide_cbv)) pb2fEndTail_cost
  have hcallB2f : Inv.CostP σ guestCtx
      (Hold [(nm "rounds", smallNat (2 ^ 32 - 1))])
      (.call (some (none, none)) (nm "blake2b_f") (lv (nm "rounds") :: pb2fRestArgs))
      (1 + b2fPFast + 0) := by
    refine Inv.costP_callD blake2b_f_cost_u32 ?_
    intro s _ h vs' hvs' _
    obtain ⟨a0, r0, rfl, e0, -⟩ := evs_cons_inv hvs'
    rw [ev_lv] at e0
    have hR := lk_of_hold (L := [(nm "rounds", smallNat (2 ^ 32 - 1))])
      (x := nm "rounds") (F := smallNat (2 ^ 32 - 1)) (by simp) h
    simp only [List.getElem?_cons_zero]
    rw [← e0]; exact hR
  have hseqB2f : Inv.CostP σ guestCtx
      (Hold [(nm "rounds", smallNat (2 ^ 32 - 1))])
      (.seq (.call (some (none, none)) (nm "blake2b_f") (lv (nm "rounds") :: pb2fRestArgs))
        (.seq (.assign .local (nm "i") (cw 0))
          (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL3B) pb2fEndTail)))
      ((1 + b2fPFast + 0) + (0 + ((8 + 1) * (3 + 1) + 1))) :=
    Inv.costP_seq (R := fun _ => True) hcallB2f (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost htail3)
  have hloop2 : Inv.CostP σ guestCtx
      (Hold [(nm "rounds", smallNat (2 ^ 32 - 1))])
      (.seq (.assign .local (nm "i") (cw 0))
        (.seq (.while (.cmp .less (lv (nm "i")) (cw 16)) pb2fL2B)
          (.seq (.call (some (none, none)) (nm "blake2b_f") (lv (nm "rounds") :: pb2fRestArgs))
            (.seq (.assign .local (nm "i") (cw 0))
              (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL3B) pb2fEndTail)))))
      (0 + ((16 + 1) * (0 + 1) + ((1 + b2fPFast + 0) + (0 + ((8 + 1) * (3 + 1) + 1))))) := by
    refine Inv.costP_seq
      (R := fun t => Hold [(nm "rounds", smallNat (2 ^ 32 - 1))] t ∧
        ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 16)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
    · exact hoare_assign fun s _ hR v hv _ _ => by
        rw [ev_cw] at hv; cases hv
        exact ⟨hold_set (by decide_cbv) _ hR, 0#64, lk_set_self _ _ _, Nat.zero_le _⟩
    · refine Inv.costP_seq (R := Hold [(nm "rounds", smallNat (2 ^ 32 - 1))])
        ((costP_while_inc_lessC (by decide) pb2fL2B_cost (noContB_sound pb2fL2B (by decide_cbv))
          (stepsB_sound (nm "i") true pb2fL2B (by decide_cbv))).pre (fun _ _ h => h.2)) ?_ hseqB2f
      intro t _ hR _ hr
      exact hold_keep (by decide_cbv) hr hR.1
  have hloop1 : Inv.CostP σ guestCtx
      (Hold [(nm "rounds", smallNat (2 ^ 32 - 1))])
      (.dec (nm "i") .one (cw 0)
        (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL1B)
          (.seq (.assign .local (nm "i") (cw 0))
            (.seq (.while (.cmp .less (lv (nm "i")) (cw 16)) pb2fL2B)
              (.seq (.call (some (none, none)) (nm "blake2b_f") (lv (nm "rounds") :: pb2fRestArgs))
                (.seq (.assign .local (nm "i") (cw 0))
                  (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL3B) pb2fEndTail)))))))
      ((8 + 1) * (0 + 1) + (0 + ((16 + 1) * (0 + 1) + ((1 + b2fPFast + 0) + (0 + ((8 + 1) * (3 + 1) + 1)))))) := by
    refine Inv.costP_dec fun s _ hR v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    have hwhile1 : Inv.CostP σ guestCtx
        (fun t => Hold [(nm "rounds", smallNat (2 ^ 32 - 1))] t ∧
          ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 8)
        (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL1B) ((8 + 1) * (0 + 1)) :=
      (costP_while_inc_lessC (c := 8) (by decide) pb2fL1B_cost (noContB_sound pb2fL1B (by decide_cbv))
        (stepsB_sound (nm "i") true pb2fL1B (by decide_cbv))).pre (fun _ _ h => h.2)
    refine Inv.CostP.pre
      (Inv.costP_seq (R := Hold [(nm "rounds", smallNat (2 ^ 32 - 1))])
        hwhile1
        (fun t _ hR' _ hr => hold_keep (by decide_cbv) hr hR'.1) hloop2) ?_
    intro t _ ht; subst ht
    exact ⟨hold_set (by decide_cbv) _ hR, 0#64, lk_set_self _ _ _, Nat.zero_le _⟩
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := Walk.hFind23_cost (by decide_cbv)
  have hal : CalleeCost σ guestCtx (nm "alloc") 2 := Walk.hFind23_cost (by decide_cbv)
  have hhm : CalleeCost σ guestCtx (nm "heap_mark") 0 := Walk.hFind23_cost (by decide_cbv)
  have hafterR : Inv.CostP σ guestCtx (Hold [(nm "rounds", smallNat (2 ^ 32 - 1))])
      (.dec (nm "f") .one (.loadByte (.op .add [lv (nm "data"), cw 212]))
        (.seq (.call (some (none, none)) (nm "charge_gas") [lv (nm "rounds")])
          (.seq (.ite (.cmp .lower (cw 1) (lv (nm "f"))) (.raise (nm "EvmErr") (cw 10)) .skip)
            (.decCall (nm "out") .one (nm "alloc") [cw 64]
              (.decCall (nm "mark") .one (nm "heap_mark") []
                (.decCall (nm "h") .one (nm "alloc") [cw 64]
                  (.decCall (nm "m") .one (nm "alloc") [cw 128]
                    (.dec (nm "i") .one (cw 0)
                      (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL1B)
                        (.seq (.assign .local (nm "i") (cw 0))
                          (.seq (.while (.cmp .less (lv (nm "i")) (cw 16)) pb2fL2B)
                            (.seq (.call (some (none, none)) (nm "blake2b_f") (lv (nm "rounds") :: pb2fRestArgs))
                              (.seq (.assign .local (nm "i") (cw 0))
                                (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL3B)
                                  pb2fEndTail)))))))))))))) preBlake2fPFast := by
    refine Inv.CostP.mono
      (decK (by decide_cbv)
      (seqK (cost_call (Bh := 0) hcg (by intro _ _ _ _ h; cases h)) (by decide_cbv)
      (seqK (cost_ite (cost_raise _ _) cost_skip) (by decide_cbv)
      (decCallK (by decide_cbv) hal
      (decCallK (by decide_cbv) hhm
      (decCallK (by decide_cbv) hal
      (decCallK (by decide_cbv) hal hloop1)))))))
      (by unfold preBlake2fPFast b2fPFast; omega)
  have hrounds : Cost σ guestCtx
      (.dec (nm "rounds") .one pb2fRoundsE
        (.dec (nm "f") .one (.loadByte (.op .add [lv (nm "data"), cw 212]))
          (.seq (.call (some (none, none)) (nm "charge_gas") [lv (nm "rounds")])
            (.seq (.ite (.cmp .lower (cw 1) (lv (nm "f"))) (.raise (nm "EvmErr") (cw 10)) .skip)
              (.decCall (nm "out") .one (nm "alloc") [cw 64]
                (.decCall (nm "mark") .one (nm "heap_mark") []
                  (.decCall (nm "h") .one (nm "alloc") [cw 64]
                    (.decCall (nm "m") .one (nm "alloc") [cw 128]
                      (.dec (nm "i") .one (cw 0)
                        (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL1B)
                          (.seq (.assign .local (nm "i") (cw 0))
                            (.seq (.while (.cmp .less (lv (nm "i")) (cw 16)) pb2fL2B)
                              (.seq (.call (some (none, none)) (nm "blake2b_f") (lv (nm "rounds") :: pb2fRestArgs))
                                (.seq (.assign .local (nm "i") (cw 0))
                                  (.seq (.while (.cmp .less (lv (nm "i")) (cw 8)) pb2fL3B)
                                    pb2fEndTail))))))))))))))) preBlake2fPFast := by
    apply Inv.cost_of_costP_true
    refine Inv.costP_dec fun s _ _ vr hvr _ => ?_
    have hru32 : smallNat (2 ^ 32 - 1) (some vr) :=
      ev_or4_lt_u32
        (fun _ h => ev_shl_lt (by decide) (fun _ h' => ev_loadByte_lt256 h') h)
        (fun _ h => ev_shl_lt (by decide) (fun _ h' => ev_loadByte_lt256 h') h)
        (fun _ h => ev_shl_lt (by decide) (fun _ h' => ev_loadByte_lt256 h') h)
        (fun _ h => by obtain ⟨w, rfl, hw⟩ := ev_loadByte_lt256 h; exact ⟨w, rfl, by omega⟩)
        hvr
    refine hafterR.pre ?_
    intro t _ ht; subst ht
    intro p hp; simp only [List.mem_singleton] at hp; subst hp
    rw [lk_set_self]; exact hru32
  exact (cost_dec (cost_dec (cost_seq (cost_ite (cost_raise _ _) cost_skip) (cost_dec hrounds)))).mono
    (by unfold preBlake2fPFast; omega)

#print axioms fp_pow_cost_fast
#print axioms sha256_finish_cost_fast
#print axioms sha256_cost_fast
#print axioms pre_sha256_cost_fast
#print axioms blake2b_f_cost_u32
#print axioms pre_blake2f_cost_fast

end InitECandidate.Solver.Improvements.FastCryptoPre
