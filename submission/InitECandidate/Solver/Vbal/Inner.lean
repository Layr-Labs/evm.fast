import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Vbal.Item
import InitECandidate.Solver.Tight.Prim
import InitECandidate.Solver.Improvements.AcceptedLoopRules
import InitECandidate.Solver.SourceCost.CounterLoops

/-!
# The storage-read loop of `validate_block_access_list_gas_limit`

`var rcap = lds 1 (sr + 24); var j = 0; while j < rcap { e = htab_item(sr, j); ...; j = j + 1 }`.
The body writes no memory (`Vbal.ht_mwClosed`), so `rcap` stays the count word of `sr` and the order
array pointer `M(sr + 48)` stays fixed; every completed iteration has `j < count`, so its `htab_item`
call loaded `M(sr + 48) + 8 j` (`Vbal.item_spec`), a mapped address moving by 8. The measure
`Lh - offset(M(sr + 48) + 8 j)` bounds the loop by `2 ^ 35 + 9` iterations.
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

def ibBody : ProgHOL 64 :=
  (ProgHOL.decCall (nm "e") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "htab_item") [ExpHOL.var .local (nm "sr"), ExpHOL.var .local (nm "j")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.rfield 0 (ExpHOL.var .local (nm "e"))) ((cw 0))) (ProgHOL.decCall (nm "hasw") .one (nm "htab_has") [ExpHOL.var .local (nm "sc"), ExpHOL.rfield 1 (ExpHOL.var .local (nm "e"))] (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "hasw")) ((cw 0))) (ProgHOL.assign .local (nm "items") (ExpHOL.op .add [ExpHOL.var .local (nm "items"), (cw 1)])) (ProgHOL.skip))) (ProgHOL.skip)) (ProgHOL.assign .local (nm "j") (ExpHOL.op .add [ExpHOL.var .local (nm "j"), (cw 1)]))))

def innerS : ProgHOL 64 :=
  (ProgHOL.dec (nm "rcap") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "sr"), (cw 24)])) (ProgHOL.dec (nm "j") .one ((cw 0)) (ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "j")) (ExpHOL.var .local (nm "rcap"))) (ProgHOL.decCall (nm "e") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "htab_item") [ExpHOL.var .local (nm "sr"), ExpHOL.var .local (nm "j")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.rfield 0 (ExpHOL.var .local (nm "e"))) ((cw 0))) (ProgHOL.decCall (nm "hasw") .one (nm "htab_has") [ExpHOL.var .local (nm "sc"), ExpHOL.rfield 1 (ExpHOL.var .local (nm "e"))] (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "hasw")) ((cw 0))) (ProgHOL.assign .local (nm "items") (ExpHOL.op .add [ExpHOL.var .local (nm "items"), (cw 1)])) (ProgHOL.skip))) (ProgHOL.skip)) (ProgHOL.assign .local (nm "j") (ExpHOL.op .add [ExpHOL.var .local (nm "j"), (cw 1)])))))))

theorem innerS_shape : innerS = .dec (nm "rcap") .one (.load .one (.op .add [.var .local (nm "sr"), cw 24]))
    (.dec (nm "j") .one (cw 0) (.while (.cmp .less (.var .local (nm "j")) (.var .local (nm "rcap"))) ibBody)) := rfl

abbrev ibPrice : Nat := 1236950581833

theorem ib_cost : Cost σ guestCtx ibBody ibPrice := InitECandidate.Solver.Walk.cost_guest_costAH (by decide_cbv)

theorem ib_mw : mwFreeB htNames ibBody = true := by decide_cbv
theorem ib_steps : stepsB (nm "j") true ibBody = true := by decide_cbv
theorem ib_keeps_sr : keepsB (nm "sr") ibBody = true := by decide_cbv
theorem ib_keeps_rcap : keepsB (nm "rcap") ibBody = true := by decide_cbv

def jw (t : PanSemStateFiniteExact 64 σ) : BitVec 64 :=
  match t.locals.lookup (nm "j") with
  | some (.val (.word J)) => J
  | _ => 0

/-- The loop invariant, for the entry memory `M0`, the table `SR` and its loaded count value `v`. -/
def LI (M0 : BitVec 64 → HolWordLab 64) (SR : BitVec 64) (v : ValueHOL 64)
    (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.memory = M0 ∧ t.locals.lookup (nm "sr") = some (.val (.word SR)) ∧
    t.locals.lookup (nm "rcap") = some v ∧ v = .val (M0 (SR + BitVec.ofNat 64 24)) ∧
    ∃ J : BitVec 64, t.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat < 2 ^ 63

/-- A true guard: `rcap` is the count word `RC`, and `j < RC < 2 ^ 63`. -/
theorem guard_facts {M0 : BitVec 64 → HolWordLab 64} {SR : BitVec 64} {v : ValueHOL 64}
    {t : PanSemStateFiniteExact 64 σ} (hI : LI M0 SR v t)
    (hc : CondTrue t (.cmp .less (.var .local (nm "j")) (.var .local (nm "rcap")))) :
    ∃ RC J : BitVec 64, M0 (SR + BitVec.ofNat 64 24) = .word RC ∧
      t.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat < RC.toNat ∧ RC.toNat < 2 ^ 63 := by
  obtain ⟨-, -, hrc, hv, J, hJ, hJn⟩ := hI
  obtain ⟨w, hw, hne⟩ := hc
  change ev t (.cmp .less (.var .local (nm "j")) (.var .local (nm "rcap"))) = some (.val (.word w)) at hw
  obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
  change t.locals.lookup (nm "j") = _ at hx
  change t.locals.lookup (nm "rcap") = _ at hy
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

theorem ib_hit {M0 : BitVec 64 → HolWordLab 64} {SR : BitVec 64} {v : ValueHOL 64} {J : BitVec 64} :
    Hoare σ guestCtx (fun t => LI M0 SR v t ∧
        CondTrue t (.cmp .less (.var .local (nm "j")) (.var .local (nm "rcap"))) ∧
        t.locals.lookup (nm "j") = some (.val (.word J))) ibBody
      (fun _ _ => ∃ B, M0 (SR + BitVec.ofNat 64 48) = .word B ∧
        guestCtx.memaddrs (B + J * BitVec.ofNat 64 8)) := by
  unfold ibBody
  refine hoare_decCallS (item_spec guestCtx_code) ?_
  intro t ht ⟨hI, hc, hJ⟩ vs hvs callee v' st hR _ _
  obtain ⟨RC, J', hRC, hJ', hlt, -⟩ := guard_facts hI hc
  rw [hJ] at hJ'
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hJ'
  subst hJ'
  obtain ⟨hm, hsr, -⟩ := hI
  obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Inv.evs_two_inv hvs
  change t.locals.lookup (nm "sr") = _ at ha
  change t.locals.lookup (nm "j") = _ at hb
  rw [hsr] at ha; rw [hJ] at hb
  cases ha; cases hb
  have hmem : (callEntryStateHOLFinite t callee).memory = M0 := by
    rw [← hm]; rfl
  obtain ⟨B, hB, hmB⟩ := hR v' rfl SR J RC rfl (by rw [hmem]; exact hRC) hlt
  rw [hmem] at hB
  exact fun _ _ _ _ => ⟨B, hB, hmB⟩

theorem loop_costP (M0 : BitVec 64 → HolWordLab 64) (SR : BitVec 64) (v : ValueHOL 64) :
    AcceptedLoopRules.CostP σ guestCtx (LI M0 SR v)
      (.while (.cmp .less (.var .local (nm "j")) (.var .local (nm "rcap"))) ibBody)
      ((2 ^ 35 + 8 + 1) * (ibPrice + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun t =>
    match M0 (SR + BitVec.ofNat 64 48) with
    | .word B => (2 ^ 35 + 8) - ((B + jw t * BitVec.ofNat 64 8) - lo).toNat
  have step : ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → LI M0 SR v t →
      CondTrue t (.cmp .less (.var .local (nm "j")) (.var .local (nm "rcap"))) →
      ((evaluateHOLFiniteState t ibBody).1 = none ∨
        (evaluateHOLFiniteState t ibBody).1 = some .continue) →
      ∃ J : BitVec 64, t.locals.lookup (nm "j") = some (.val (.word J)) ∧
        (evaluateHOLFiniteState t ibBody).2.locals.lookup (nm "j") = some (.val (.word (J + 1))) ∧
        (J + 1).toNat = J.toNat + 1 ∧ (J + 1).toNat < 2 ^ 63 ∧
        (evaluateHOLFiniteState t ibBody).2.memory = M0 := by
    intro t ht hI hc exit
    obtain ⟨RC, J, hRC, hJ, hlt, h63⟩ := guard_facts hI hc
    have hmem := mw_preserved ht_mwClosed ibBody t ib_mw (by rw [ht.1]; exact guestCtx_code)
    have hJ' := stepsB_sound (σ := σ) (nm "j") true ibBody ib_steps t J hJ exit
    simp only [stepFun, if_true] at hJ'
    have inc : (J + 1).toNat = J.toNat + 1 := by
      apply BitVec.toNat_add_of_lt
      have one : (1 : BitVec 64).toNat = 1 := by decide
      omega
    exact ⟨J, hJ, hJ', inc, by omega, by rw [hmem]; exact hI.1⟩
  refine AcceptedLoopRules.costP_while μ (2 ^ 35 + 8) ?_ (fun _ => rfl)
    (AcceptedLoopRules.costP_of_cost ib_cost) ?_ ?_ ?_
  · rintro t ⟨h1, h2, h3, h4, J, h5, h6⟩
    exact ⟨h1, h2, h3, h4, J, h5, h6⟩
  · rintro t ht ⟨hI, hc⟩ tracked exit
    obtain ⟨J, hJ, hJ', -, h63, hmem⟩ := step t ht hI hc exit
    obtain ⟨-, hsr, hrc, hv, -⟩ := hI
    have ex : LoopExit (evaluateHOLFiniteState t ibBody).1 := by
      rcases exit with h | h <;> simp [LoopExit, h]
    have hsr' := keepsB_sound (σ := σ) (nm "sr") ibBody ib_keeps_sr t ex
    have hrc' := keepsB_sound (σ := σ) (nm "rcap") ibBody ib_keeps_rcap t ex
    exact ⟨hmem, by rw [hsr']; exact hsr, by rw [hrc']; exact hrc, hv, J + 1, hJ', h63⟩
  · intro t _ _ _
    show μ t ≤ 2 ^ 35 + 8
    exact Nat.sub_le _ _
  · rintro k t ht ⟨hI, hc, hk⟩ tracked exit
    obtain ⟨J, hJ, hJ', inc, h63, hmem⟩ := step t ht hI hc exit
    obtain ⟨B, hB, hmB⟩ := ib_hit (M0 := M0) (SR := SR) (v := v) (J := J) t ht ⟨hI, hc, hJ⟩ tracked
    have hoff := hit_offset hdom hLs (Or.inl hmB)
    have e : (B + (J + 1) * BitVec.ofNat 64 8 - lo) = (B + J * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8 := by
      simp only [BitVec.add_mul, BitVec.one_mul, BitVec.sub_eq_add_neg]
      ac_rfl
    have e2 : ((B + J * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8).toNat =
        (B + J * BitVec.ofNat 64 8 - lo).toNat + 8 := by
      have h8 : (BitVec.ofNat 64 8).toNat = 8 := by decide
      rw [BitVec.toNat_add, h8, Nat.mod_eq_of_lt (by rw [hsl] at hoff; omega)]
    show μ (evaluateHOLFiniteState t ibBody).2 < k
    rw [← hk]
    simp only [μ, hB, jw, hJ, hJ']
    rw [e, e2]
    rw [hsl] at hoff
    omega

#print axioms loop_costP

theorem inner_cost : Cost σ guestCtx innerS ((2 ^ 35 + 8 + 1) * (ibPrice + 1)) := by
  apply AcceptedLoopRules.cost_of_costP_true
  rw [innerS_shape]
  refine AcceptedLoopRules.costP_dec fun s _ _ v hv _ => ?_
  refine AcceptedLoopRules.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst hs1
  obtain ⟨w, hw, -, hvw⟩ := ev_load_one hv
  obtain ⟨SRv, c, hsr, hc, hsum⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw
  change s.locals.lookup (nm "sr") = _ at hsr
  rw [ev_cw] at hc
  cases hc
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hsum
  subst hsum
  rw [ev_cw] at hv1
  cases hv1
  refine (loop_costP s.memory SRv v).pre fun t _ ht => ?_
  subst ht
  refine ⟨rfl, ?_, ?_, hvw, BitVec.ofNat 64 0, ?_, by decide⟩
  · simp only [setVarHOLFinite, FUPDATE]
    rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide)]
    exact hsr
  · simp only [setVarHOLFinite, FUPDATE]
    rw [lookup_update_ne _ _ (by decide)]
    exact lookup_update_self _ _ _
  · simp only [setVarHOLFinite, FUPDATE]
    exact lookup_update_self _ _ _

#print axioms inner_cost

end InitECandidate.Solver.Vbal
