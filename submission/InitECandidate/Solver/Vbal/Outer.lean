import InitECandidate.Solver.Vbal.Cost

/-!
# The account loop of `validate_block_access_list_gas_limit`, bounded by the memory domain

`var cap = lds 1 (bal_accounts + 24); var i = 0; while i < cap { s = htab_item(bal_accounts, i); … ; i = i + 1 }`.
The body writes no memory (`Vbal.ht_mwClosed`) and not the global `bal_accounts` (`ht_gwClosed_ba`), so `cap`
stays the count word of the table and the order pointer `M(bal_accounts + 48)` stays fixed; every completed
iteration has `i < count`, so its `htab_item` call loaded `M(bal_accounts + 48) + 8 i` (`Vbal.item_spec`), a mapped
address moving by 8. As for the inner loop (`Vbal.loop_costP`), the loop runs at most `2 ^ 35 + 9` iterations
instead of the generic `2 ^ 64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Vbal
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def baN : MlS := nm "bal_accounts"

theorem htFns_gw_ba : htFns.all (fun e => gwFreeB baN htNames e.2.2.1) = true := by decide_cbv

theorem ht_gwClosed_ba : GwClosed baN htNames guestCode :=
  closed_of_entries (chk := gwFreeB baN) htFns_valid htFns_gw_ba

theorem ob_mw : mwFreeB htNames obBody = true := by decide_cbv
theorem ob_gw : gwFreeB baN htNames obBody = true := by decide_cbv
theorem ob_stepsB : stepsB (nm "i") true obBody = true := by decide_cbv
theorem ob_keeps_cap : keepsB (nm "cap") obBody = true := by decide_cbv

def iw (t : PanSemStateFiniteExact 64 σ) : BitVec 64 :=
  match t.locals.lookup (nm "i") with
  | some (.val (.word J)) => J
  | _ => 0

/-- The loop invariant, for the entry memory `M0`, the table `BA` and its loaded count value `v`. -/
def LO (M0 : BitVec 64 → HolWordLab 64) (BA : BitVec 64) (v : ValueHOL 64)
    (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.memory = M0 ∧ t.globals.lookup baN = some (.val (.word BA)) ∧
    t.locals.lookup (nm "cap") = some v ∧ v = .val (M0 (BA + BitVec.ofNat 64 24)) ∧
    ∃ J : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word J)) ∧ J.toNat < 2 ^ 63

theorem guard_factsO {M0 : BitVec 64 → HolWordLab 64} {BA : BitVec 64} {v : ValueHOL 64}
    {t : PanSemStateFiniteExact 64 σ} (hI : LO M0 BA v t)
    (hc : CondTrue t (.cmp .less (.var .local (nm "i")) (.var .local (nm "cap")))) :
    ∃ RC J : BitVec 64, M0 (BA + BitVec.ofNat 64 24) = .word RC ∧
      t.locals.lookup (nm "i") = some (.val (.word J)) ∧ J.toNat < RC.toNat ∧ RC.toNat < 2 ^ 63 := by
  obtain ⟨-, -, hrc, hv, J, hJ, hJn⟩ := hI
  obtain ⟨w, hw, hne⟩ := hc
  change ev t (.cmp .less (.var .local (nm "i")) (.var .local (nm "cap"))) = some (.val (.word w)) at hw
  obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
  change t.locals.lookup (nm "i") = _ at hx
  change t.locals.lookup (nm "cap") = _ at hy
  rw [hJ] at hx; rw [hrc, hv] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy hxy
  subst hx
  refine ⟨y, J, hy, hJ, ?_⟩
  have hcmp : wordCmpHOL .less J y = true := by
    cases h : wordCmpHOL .less J y with
    | true => rfl
    | false => rw [h] at hxy; exact absurd (by simpa using hxy) hne
  change holAsmSignedLess J y = true at hcmp
  unfold holAsmSignedLess at hcmp
  simp only [show (64 : Nat) - 1 = 63 from rfl, hJn, if_true] at hcmp
  split at hcmp
  · rename_i hy63
    exact ⟨of_decide_eq_true hcmp, hy63⟩
  · simp at hcmp

theorem ob_hit {M0 : BitVec 64 → HolWordLab 64} {BA : BitVec 64} {v : ValueHOL 64} {J : BitVec 64} :
    Hoare σ guestCtx (fun t => LO M0 BA v t ∧
        CondTrue t (.cmp .less (.var .local (nm "i")) (.var .local (nm "cap"))) ∧
        t.locals.lookup (nm "i") = some (.val (.word J))) obBody
      (fun _ _ => ∃ B, M0 (BA + BitVec.ofNat 64 48) = .word B ∧
        guestCtx.memaddrs (B + J * BitVec.ofNat 64 8)) := by
  unfold obBody
  refine hoare_decCallS (item_spec guestCtx_code) ?_
  intro t ht ⟨hI, hc, hJ⟩ vs hvs callee v' st hR _ _
  obtain ⟨RC, J', hRC, hJ', hlt, -⟩ := guard_factsO hI hc
  rw [hJ] at hJ'
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hJ'
  subst hJ'
  obtain ⟨hm, hba, -⟩ := hI
  obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Inv.evs_two_inv hvs
  change t.globals.lookup baN = _ at ha
  change t.locals.lookup (nm "i") = _ at hb
  rw [hba] at ha; rw [hJ] at hb
  cases ha; cases hb
  have hmem : (callEntryStateHOLFinite t callee).memory = M0 := by
    rw [← hm]; rfl
  obtain ⟨B, hB, hmB⟩ := hR v' rfl BA J RC rfl (by rw [hmem]; exact hRC) hlt
  rw [hmem] at hB
  exact fun _ _ _ _ => ⟨B, hB, hmB⟩

theorem outer_costP (M0 : BitVec 64 → HolWordLab 64) (BA : BitVec 64) (v : ValueHOL 64) :
    AcceptedLoopRules.CostP σ guestCtx (LO M0 BA v) outerW ((2 ^ 35 + 8 + 1) * (obPrice + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun t =>
    match M0 (BA + BitVec.ofNat 64 48) with
    | .word B => (2 ^ 35 + 8) - ((B + iw t * BitVec.ofNat 64 8) - lo).toNat
  have step : ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → LO M0 BA v t →
      CondTrue t (.cmp .less (.var .local (nm "i")) (.var .local (nm "cap"))) →
      ((evaluateHOLFiniteState t obBody).1 = none ∨
        (evaluateHOLFiniteState t obBody).1 = some .continue) →
      ∃ J : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word J)) ∧
        (evaluateHOLFiniteState t obBody).2.locals.lookup (nm "i") = some (.val (.word (J + 1))) ∧
        (J + 1).toNat = J.toNat + 1 ∧ (J + 1).toNat < 2 ^ 63 ∧
        (evaluateHOLFiniteState t obBody).2.memory = M0 ∧
        (evaluateHOLFiniteState t obBody).2.globals.lookup baN = t.globals.lookup baN := by
    intro t ht hI hc exit
    obtain ⟨RC, J, hRC, hJ, hlt, h63⟩ := guard_factsO hI hc
    have hmem := mw_preserved ht_mwClosed obBody t ob_mw (by rw [ht.1]; exact guestCtx_code)
    have hglb := gw_preserved ht_gwClosed_ba obBody t ob_gw (by rw [ht.1]; exact guestCtx_code)
    have hJ' := stepsB_sound (σ := σ) (nm "i") true obBody ob_stepsB t J hJ exit
    simp only [stepFun, if_true] at hJ'
    have inc : (J + 1).toNat = J.toNat + 1 := by
      apply BitVec.toNat_add_of_lt
      have one : (1 : BitVec 64).toNat = 1 := by decide
      omega
    exact ⟨J, hJ, hJ', inc, by omega, by rw [hmem]; exact hI.1, hglb⟩
  refine AcceptedLoopRules.costP_while μ (2 ^ 35 + 8) ?_ (fun _ => rfl)
    (AcceptedLoopRules.costP_of_cost ob_cost) ?_ ?_ ?_
  · rintro t ⟨h1, h2, h3, h4, J, h5, h6⟩
    exact ⟨h1, h2, h3, h4, J, h5, h6⟩
  · rintro t ht ⟨hI, hc⟩ tracked exit
    obtain ⟨J, hJ, hJ', -, h63, hmem, hglb⟩ := step t ht hI hc exit
    obtain ⟨-, hba, hrc, hv, -⟩ := hI
    have ex : LoopExit (evaluateHOLFiniteState t obBody).1 := by
      rcases exit with h | h <;> simp [LoopExit, h]
    have hrc' := keepsB_sound (σ := σ) (nm "cap") obBody ob_keeps_cap t ex
    exact ⟨hmem, by rw [hglb]; exact hba, by rw [hrc']; exact hrc, hv, J + 1, hJ', h63⟩
  · intro t _ _ _
    show μ t ≤ 2 ^ 35 + 8
    exact Nat.sub_le _ _
  · rintro k t ht ⟨hI, hc, hk⟩ tracked exit
    obtain ⟨J, hJ, hJ', inc, h63, hmem, -⟩ := step t ht hI hc exit
    obtain ⟨B, hB, hmB⟩ := ob_hit (M0 := M0) (BA := BA) (v := v) (J := J) t ht ⟨hI, hc, hJ⟩ tracked
    have hoff := hit_offset hdom hLs (Or.inl hmB)
    have e : (B + (J + 1) * BitVec.ofNat 64 8 - lo) = (B + J * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8 := by
      simp only [BitVec.add_mul, BitVec.sub_eq_add_neg]
      ac_rfl
    have e2 : ((B + J * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8).toNat =
        (B + J * BitVec.ofNat 64 8 - lo).toNat + 8 := by
      have h8 : (BitVec.ofNat 64 8).toNat = 8 := by decide
      rw [BitVec.toNat_add, h8, Nat.mod_eq_of_lt (by rw [hsl] at hoff; omega)]
    show μ (evaluateHOLFiniteState t obBody).2 < k
    rw [← hk]
    simp only [μ, hB, iw, hJ, hJ']
    rw [e, e2]
    rw [hsl] at hoff
    omega

abbrev vbPrice2 : Nat := (2 ^ 35 + 8 + 1) * (obPrice + 1) + 18446744073709551620

theorem vb_body2 : Cost σ guestCtx vbBody vbPrice2 := by
  apply AcceptedLoopRules.cost_of_costP_true
  unfold vbBody
  refine AcceptedLoopRules.costP_dec fun s _ _ v0 hv0 _ => ?_
  refine AcceptedLoopRules.costP_dec fun s1 _ hs1 v hv _ => ?_
  subst hs1
  refine AcceptedLoopRules.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst hs2
  obtain ⟨w, hw, -, hvw⟩ := ev_load_one hv
  obtain ⟨BAv, c, hba, hc, hsum⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw
  change (setVarHOLFinite (nm "items") v0 s).globals.lookup baN = _ at hba
  rw [ev_cw] at hc
  cases hc
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hsum
  subst hsum
  rw [ev_cw] at hv2
  cases hv2
  refine AcceptedLoopRules.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (AcceptedLoopRules.costP_of_cost tail_cost)
  refine (outer_costP (setVarHOLFinite (nm "items") v0 s).memory BAv v).pre fun t _ ht => ?_
  subst ht
  refine ⟨rfl, hba, ?_, hvw, BitVec.ofNat 64 0, ?_, by decide⟩
  · simp only [setVarHOLFinite, FUPDATE]
    rw [lookup_update_ne _ _ (by decide)]
    exact lookup_update_self _ _ _
  · simp only [setVarHOLFinite, FUPDATE]
    exact lookup_update_self _ _ _

theorem vb_cost2 : CalleeCost σ guestCtx (nm "validate_block_access_list_gas_limit") vbPrice2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_vb] at h
  have : actual = vbBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact vb_body2

#print axioms vb_cost2

end InitECandidate.Solver.Vbal
