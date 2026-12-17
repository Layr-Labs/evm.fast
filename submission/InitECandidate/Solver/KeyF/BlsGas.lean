import InitECandidate.Solver.KeyF.Bls
import InitECandidate.Solver.Pair.GasPp
import InitECandidate.Solver.Improvements.BmiUnsignedCap

/-!
# Gas-bounded `pre_bls_g1_msm`, `pre_bls_g2_msm`, and `pre_bls_pairing` under `Pair.GasPp.PG`

Under `Pair.GasPp.PG` (`MSG_DATA_N < 2^32` and `EV_GAS_LEFT ≤ MCap = 30,000,002`):
1. `pre_bls_g1_msm` charges `((k * 12000) * discount) / 1000` gas (`discount = 519` for `k > 128`),
   forcing `k ≤ max 128 (MCap / 6228) = 4816` (`~8.86 × 10^10` vs `3.948 × 10^15`).
2. `pre_bls_g2_msm` charges `((k * 22500) * discount) / 1000` gas (`discount = 524` for `k > 128`),
   forcing `k ≤ max 128 (MCap / 11790) = 2544` (`~2.68 × 10^11` vs `1.258 × 10^16`).
3. `pre_bls_pairing` charges `32600 * k + 37700` gas,
   forcing `k ≤ MCap / 32600 = 920` (`~8.41 × 10^10` vs `8.168 × 10^15`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyF.BlsGas
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Pair.GasPp
open InitECandidate.Solver.MemSafe (gword hoareG_raise)
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. Bounded-`k` costs of `bls_g1_msm_exec`, `bls_g2_msm_exec`, `bls_pairing_exec` -/

/-- The `k` parameter (index 1) is a word at most `K`. -/
def KPre (K : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (A C : ValueHOL 64) (kv : BitVec 64), vs = [A, .val (.word kv), C] ∧ kv.toNat ≤ K

private def LK (K : Nat) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ kv : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word kv)) ∧ kv.toNat ≤ K

private theorem lk_set {K : Nat} {s : PanSemStateFiniteExact 64 σ} {x : MlS} (v : ValueHOL 64)
    (hx : x ≠ nm "k") (h : LK K s) : LK K (setVarHOLFinite x v s) := by
  obtain ⟨kv, hkv, hle⟩ := h
  exact ⟨kv, by rw [Spec.lk_set_ne _ _ hx]; exact hkv, hle⟩

private theorem dcK {K : Nat} {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {p : ProgHOL 64}
    {Bf Bk : Nat} (hne : rn ≠ nm "k") (hf : CalleeCost σ guestCtx f Bf)
    (hk : Inv.CostP σ guestCtx (LK K) p Bk) :
    Inv.CostP σ guestCtx (LK K) (.decCall rn sh f args p) (1 + Bf + Bk) :=
  Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hf)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _)
    (fun s _ hP _ _ _ v st _ _ _ => hk.pre fun t _ ht => by
      subst ht; exact lk_set v hne hP)

private theorem decK {K : Nat} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {p : ProgHOL 64} {B : Nat}
    (hne : x ≠ nm "k") (hk : Inv.CostP σ guestCtx (LK K) p B) :
    Inv.CostP σ guestCtx (LK K) (.dec x sh e p) B :=
  Inv.costP_dec fun s _ hP v _ _ => hk.pre fun t _ ht => by
    subst ht; exact lk_set v hne hP

private def LKI (K : Nat) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ kv iv : BitVec 64,
    s.locals.lookup (nm "k") = some (.val (.word kv)) ∧ kv.toNat ≤ K ∧
    s.locals.lookup (nm "i") = some (.val (.word iv)) ∧ iv.toNat ≤ K

private theorem decI0 {K B : Nat} {p : ProgHOL 64}
    (hk : Inv.CostP σ guestCtx (LKI K) p B) :
    Inv.CostP σ guestCtx (LK K) (.dec (nm "i") .one (cw 0) p) B :=
  Inv.costP_dec fun s _ ⟨kv, hkv, hle⟩ v hv _ => by
    rw [ev_cw] at hv; cases hv
    exact hk.pre fun t _ ht => by
      subst ht
      exact ⟨kv, 0, by rw [Spec.lk_set_ne _ _ (by decide)]; exact hkv, hle,
        Spec.lk_set_self _ _ _, by simp⟩

private theorem while_k_signed_cost {K B : Nat} (hK : K < 2 ^ 63) {body : ProgHOL 64}
    (hb : Cost σ guestCtx body B)
    (hstep : stepsB (nm "i") true body = true)
    (hkeep : keepsB (nm "k") body = true) :
    Inv.CostP σ guestCtx (LKI K) (.while (.cmp .less (.var .local (nm "i")) (.var .local (nm "k"))) body)
      ((K + 1) * (B + 1)) := by
  let mu : PanSemStateFiniteExact 64 σ → Nat := fun s => K - wordOf s (nm "i")
  have hst : Steps σ (nm "i") (· + 1) body := by
    have h := stepsB_sound (σ := σ) (nm "i") true body hstep
    simpa [stepFun] using h
  have hkp : Keeps σ (nm "k") body := keepsB_sound (σ := σ) (nm "k") body hkeep
  have hOne : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
      LKI K s → (∃ w, ev s (.cmp .less (.var .local (nm "i")) (.var .local (nm "k"))) = some (.val (.word w)) ∧ w ≠ 0) →
      (evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue →
      LKI K (evaluateHOLFiniteState s body).2 ∧ mu (evaluateHOLFiniteState s body).2 < mu s := by
    intro s _ ⟨kv, iv, hkv, hkle, hiv, hile⟩ ⟨w, hw, hne⟩ htr
    obtain ⟨a, b, ha, hb', hab⟩ := ev_cmp_inv hw
    have hi' : ev s (.var .local (nm "i")) = some (.val (.word iv)) := hiv
    have hk' : ev s (.var .local (nm "k")) = some (.val (.word kv)) := hkv
    rw [hi'] at ha; cases ha; rw [hk'] at hb'; cases hb'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
    have hlt : iv.toNat < kv.toNat := by
      have hcmp : wordCmpHOL .less iv kv = true := by
        by_contra hf
        simp only [Bool.not_eq_true] at hf
        rw [hf] at hab; exact hne hab
      simp only [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess,
        show iv.toNat < 2 ^ (64 - 1) by omega, show kv.toNat < 2 ^ (64 - 1) by omega,
        ↓reduceIte, decide_eq_true_eq] at hcmp
      exact hcmp
    have hlex : LoopExit (evaluateHOLFiniteState s body).1 := by
      rcases htr with h | h <;> simp [LoopExit, h]
    have hi1 : (evaluateHOLFiniteState s body).2.locals.lookup (nm "i") = some (.val (.word (iv + 1))) :=
      hst s iv hiv htr
    have hk1 : (evaluateHOLFiniteState s body).2.locals.lookup (nm "k") = some (.val (.word kv)) :=
      (hkp s hlex).trans hkv
    have hip1 : (iv + 1).toNat = iv.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; omega
    refine ⟨⟨kv, iv + 1, hk1, hkle, hi1, by omega⟩, ?_⟩
    simp only [mu, wordOf, hiv, hi1, hip1]; omega
  exact Inv.costP_while (I := LKI K) mu K (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hb)
    (fun s hs ⟨hI, hc⟩ _ hr => (hOne s hs hI hc hr).1)
    (fun _ _ _ _ => Nat.sub_le _ _)
    (fun k s hs ⟨hI, hc, hmu⟩ _ hr => by rw [← hmu]; exact (hOne s hs hI hc hr).2)

private theorem exec_entry_LK {f : MlS} {body0 : ProgHOL 64} {rs0 : ShapeHOL} {K B : Nat}
    (hcode : guestCode f = some ([(nm "data", .one), (nm "k", .one), (nm "out", .one)], body0, rs0))
    (hbody : Inv.CostP σ guestCtx (LK K) body0 B) :
    Inv.CalleeCostP σ guestCtx f (KPre K) B := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, Bv, C, rfl, -, -, -, -, hB, -⟩ :=
    Spec.lookupCode_three hcode (by decide) (by decide) (by decide) hl
  refine hbody.pre ?_
  rintro s _ ⟨hloc, A', C', kv, hvs, hle⟩
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  exact ⟨kv, by rw [hloc]; exact hB, hle⟩

private theorem code_exec_of_decl {d : Flapjack.Decl (BitVec 64)} {idx : Nat}
    (hidx : idx < Guest.Software.guestAst.length) (heq : Guest.Software.guestAst[idx] = d)
    (hfn : ∃ f, d = .function f)
    (name : MlS) (ps : List (MlS × ShapeHOL)) (rs : ShapeHOL)
    (h1 : (fnEntry d).1 = name) (h2 : (fnEntry d).2.1 = ps) (h4 : (fnEntry d).2.2.2 = rs) :
    guestCode name = some (ps, (fnEntry d).2.2.1, rs) := by
  have h : fnEntry d = (name, ps, (fnEntry d).2.2.1, rs) := by
    cases hfe : fnEntry d with
    | mk a b => cases b with | mk c d' => cases d' with | mk e f =>
      simp only [hfe] at h1 h2 h4; subst h1 h2 h4; rfl
  exact code_of_entry (heq ▸ List.getElem_mem hidx) hfn h

private theorem code_g1_exec : guestCode (nm "bls_g1_msm_exec") =
    some ([(nm "data", .one), (nm "k", .one), (nm "out", .one)],
      (fnEntry Guest.Software.guestFn_bls_g1_msm_exec).2.2.1, .one) :=
  code_exec_of_decl (idx := 803) (by decide) rfl ⟨_, rfl⟩ _ _ _
    (by (conv => lhs; cbv); (conv => rhs; cbv))
    (by (conv => lhs; cbv); (conv => rhs; cbv))
    (by conv => lhs; cbv)

private theorem code_g2_exec : guestCode (nm "bls_g2_msm_exec") =
    some ([(nm "data", .one), (nm "k", .one), (nm "out", .one)],
      (fnEntry Guest.Software.guestFn_bls_g2_msm_exec).2.2.1, .one) :=
  code_exec_of_decl (idx := 805) (by decide) rfl ⟨_, rfl⟩ _ _ _
    (by (conv => lhs; cbv); (conv => rhs; cbv))
    (by (conv => lhs; cbv); (conv => rhs; cbv))
    (by conv => lhs; cbv)

private theorem code_px_exec : guestCode (nm "bls_pairing_exec") =
    some ([(nm "data", .one), (nm "k", .one), (nm "out", .one)],
      (fnEntry Guest.Software.guestFn_bls_pairing_exec).2.2.1, .one) :=
  code_exec_of_decl (idx := 806) (by decide) rfl ⟨_, rfl⟩ _ _ _
    (by (conv => lhs; cbv); (conv => rhs; cbv))
    (by (conv => lhs; cbv); (conv => rhs; cbv))
    (by conv => lhs; cbv)

abbrev g1msmPK (K : Nat) : Nat :=
  1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + ((K + 1) * (18385797 + 1) + 5963742))))

abbrev g2msmPK (K : Nat) : Nat :=
  1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + ((K + 1) * (105472497 + 1) + 6013751))))

abbrev pxPK (K : Nat) : Nat :=
  1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + (49173 + ((K + 1) * (91281714 + 1) + 43538793)))))

theorem g1msm_costK (K : Nat) (hK : K < 2 ^ 63) :
    Inv.CalleeCostP σ guestCtx (nm "bls_g1_msm_exec") (KPre K) (g1msmPK K) := by
  refine exec_entry_LK code_g1_exec ?_
  conv => arg 4; cbv
  exact dcK (by decide) (tblF (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (decI0
    (Inv.costP_seq (R := fun _ => True)
      (while_k_signed_cost hK (costT (B := 18385797) (by decide_cbv)) (by decide_cbv) (by decide_cbv))
      (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (costT (B := 5963742) (by decide_cbv))))))))

theorem g2msm_costK (K : Nat) (hK : K < 2 ^ 63) :
    Inv.CalleeCostP σ guestCtx (nm "bls_g2_msm_exec") (KPre K) (g2msmPK K) := by
  refine exec_entry_LK code_g2_exec ?_
  conv => arg 4; cbv
  exact dcK (by decide) (tblF (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (decI0
    (Inv.costP_seq (R := fun _ => True)
      (while_k_signed_cost hK (costT (B := 105472497) (by decide_cbv)) (by decide_cbv) (by decide_cbv))
      (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (costT (B := 6013751) (by decide_cbv))))))))

theorem px_costK (K : Nat) (hK : K < 2 ^ 63) :
    Inv.CalleeCostP σ guestCtx (nm "bls_pairing_exec") (KPre K) (pxPK K) := by
  refine exec_entry_LK code_px_exec ?_
  conv => arg 4; cbv
  exact dcK (by decide) (tblF (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (dcK (by decide) (tblF (f := nm "alloc") (B := 2) (by decide_cbv))
    (Inv.costP_seq (R := LK K) (Inv.costP_of_cost (costT (B := 49173) (by decide_cbv)))
      (fun s _ ⟨kv, hkv, hle⟩ _ hr => ⟨kv, (keepsB_sound (σ := σ) (nm "k") _ (by decide_cbv) s (Or.inl hr)).trans hkv, hle⟩)
      (decI0
      (Inv.costP_seq (R := fun _ => True)
        (while_k_signed_cost hK (costT (B := 91281714) (by decide_cbv)) (by decide_cbv) (by decide_cbv))
        (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (costT (B := 43538793) (by decide_cbv)))))))))

/-! ## 2. Discount function specs (`bls_g1_msm_discount` and `bls_g2_msm_discount`) -/

private def discSpec (dVal : Nat) (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ)
    (r : PanSemResultExact 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.memory = s.memory ∧ t.globals.lookup nmEv = s.globals.lookup nmEv ∧
  ∀ kv : BitVec 64, vs = [.val (.word kv)] → 128 < kv.toNat →
    ∀ v, r = .returned v → v = .val (.word (BitVec.ofNat 64 dVal))

private theorem disc_spec_gen {f : MlS} {dVal : Nat} {tail : ProgHOL 64}
    (hcode : guestCode f = some ([(nm "k", .one)],
      .seq (.ite (.cmp .lower (cw 128) (.var .local (nm "k"))) (.return (cw dVal)) .skip) tail, .one))
    (hmw : mwFreeB [] (.seq (.ite (.cmp .lower (cw 128) (.var .local (nm "k"))) (.return (cw dVal)) .skip) tail) = true)
    (hgw : gwFreeB nmEv [] (.seq (.ite (.cmp .lower (cw 128) (.var .local (nm "k"))) (.return (cw dVal)) .skip) tail) = true) :
    FunSpec σ guestCtx f (discSpec dVal) := by
  intro vs body callee rs hl s hs hloc r hr
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, Kv, rfl, -, hK⟩ := Spec.lookupCode_one hcode hl
  have h1 : MwClosed [] guestCtx.code.lookup := fun _ h => by simp at h
  have h2 : GwClosed nmEv [] guestCtx.code.lookup := fun _ h => by simp at h
  refine ⟨mw_preserved h1 _ s hmw (by rw [hs.1]), gw_preserved h2 _ s hgw (by rw [hs.1]), ?_⟩
  intro kv hvs hgt v hret
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs hret
  have hk : s.locals.lookup (nm "k") = some (.val (.word kv)) := by rw [hloc]; exact hK
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)] at hr
  dsimp only at hr
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite _ _ _)] at hr
  dsimp only at hr
  have hcmp : ev s (.cmp .lower (cw 128) (.var .local (nm "k"))) = some (.val (.word 1)) := by
    rw [ev_cmp (ev_cw s 128) (show ev s (.var .local (nm "k")) = some (.val (.word kv)) from hk)]
    have hlt : wordCmpHOL .lower (BitVec.ofNat 64 128) kv = true := by
      simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat]
      rw [Nat.mod_eq_of_lt (by decide : 128 < 2 ^ 64)]
      exact decide_eq_true hgt
    rw [hlt]; rfl
  simp only [ev] at hcmp
  rw [hcmp] at hr
  dsimp only at hr
  simp only [show (1 : BitVec 64) ≠ 0 by decide, ↓reduceIte] at hr
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.return (cw dVal))] at hr
  simp only [evalHOLExact, cw, shapeOfHOLExact, sizeOfShapeWithContextHOL,
    show (1 : Nat) ≤ 32 by decide, ↓reduceIte, Option.some.injEq, PanSemResultExact.returned.injEq] at hr
  exact hr.symm

private theorem g1_disc_spec : FunSpec σ guestCtx (nm "bls_g1_msm_discount") (discSpec 519) := by
  have hcode : guestCode (nm "bls_g1_msm_discount") =
      some ([(nm "k", .one)],
        .seq (.ite (.cmp .lower (cw 128) (.var .local (nm "k"))) (.return (cw 519)) .skip)
          (.return (.load .one (.op .add [.var .global (nm "bls_discount"),
            .panop .mul [.op .sub [.var .local (nm "k"), cw 1], cw 8]]))), .one) := by
    have h : fnEntry Guest.Software.guestFn_bls_g1_msm_discount =
        (nm "bls_g1_msm_discount", [(nm "k", .one)],
          .seq (.ite (.cmp .lower (cw 128) (.var .local (nm "k"))) (.return (cw 519)) .skip)
            (.return (.load .one (.op .add [.var .global (nm "bls_discount"),
              .panop .mul [.op .sub [.var .local (nm "k"), cw 1], cw 8]]))), .one) := by
      (conv => lhs; cbv); (conv => rhs; cbv)
    exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 812) (by decide)) ⟨_, rfl⟩ h
  exact disc_spec_gen hcode (by decide_cbv) (by decide_cbv)

private theorem g2_disc_spec : FunSpec σ guestCtx (nm "bls_g2_msm_discount") (discSpec 524) := by
  have hcode : guestCode (nm "bls_g2_msm_discount") =
      some ([(nm "k", .one)],
        .seq (.ite (.cmp .lower (cw 128) (.var .local (nm "k"))) (.return (cw 524)) .skip)
          (.return (.load .one (.op .add [.var .global (nm "bls_discount"),
            .panop .mul [.op .sub [.op .add [cw 128, .var .local (nm "k")], cw 1], cw 8]]))), .one) := by
    have h : fnEntry Guest.Software.guestFn_bls_g2_msm_discount =
        (nm "bls_g2_msm_discount", [(nm "k", .one)],
          .seq (.ite (.cmp .lower (cw 128) (.var .local (nm "k"))) (.return (cw 524)) .skip)
            (.return (.load .one (.op .add [.var .global (nm "bls_discount"),
              .panop .mul [.op .sub [.op .add [cw 128, .var .local (nm "k")], cw 1], cw 8]]))), .one) := by
      (conv => lhs; cbv); (conv => rhs; cbv)
    exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 813) (by decide)) ⟨_, rfl⟩ h
  exact disc_spec_gen hcode (by decide_cbv) (by decide_cbv)

/-! ## 3. Gas-bounded `pre_bls_pairing`, `pre_bls_g1_msm`, `pre_bls_g2_msm` under `PG` -/

abbrev kPxMax : Nat := MCap / 32600
abbrev kG1Max : Nat := MCap / 6228
abbrev kG2Max : Nat := MCap / 11790

abbrev prePxBG : Nat :=
  1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
    (0 + ((1 + 0 + 0) + (1 + 2 + (1 + pxPK kPxMax + 0))))

abbrev preG1MsmBG : Nat :=
  1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
    (0 + (1 + 0 + (1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
      ((1 + 0 + 0) + (1 + 2 + (1 + g1msmPK kG1Max + 0))))))

abbrev preG2MsmBG : Nat :=
  1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
    (0 + (1 + 0 + (1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
      ((1 + 0 + 0) + (1 + 2 + (1 + g2msmPK kG2Max + 0))))))

private theorem guard_cost_hoare {P : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {e : ExpHOL 64} {eid : MlS} :
    Inv.CostP σ guestCtx P (.ite c (.raise eid e) .skip) 0 ∧
    Hoare σ guestCtx P (.ite c (.raise eid e) .skip) (fun r t => r = none → P t) :=
  ⟨Inv.costP_of_cost (Cost.mono (cost_ite (cost_raise _ _) cost_skip) (by decide)),
   hoare_ite hoare_raise (hoare_skip fun _ _ h _ => h.1)⟩

private theorem bls_tail_cost (outLen : Nat) :
    Cost σ guestCtx
      (.seq (.ite (.cmp .notEqual (.var .local (nm "err")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
        (.seq (.store (.op .add [.var .global (nm "ev"), cw 120]) (.var .local (nm "out")))
          (.seq (.store (.op .add [.var .global (nm "ev"), cw 128]) (cw outLen))
            (.return (cw 0))))) 0 :=
  Cost.mono (cost_seq (cost_ite (cost_raise _ _) cost_skip)
    (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))) (by decide)

/-- **`pre_bls_pairing` under `PG` (`k ≤ 920`).** -/
theorem pre_bls_pairing_costG :
    Inv.CalleeCostP σ guestCtx (nm "pre_bls_pairing") (fun _ s => PG s) prePxBG := by
  have hcode : guestCode (nm "pre_bls_pairing") = some ([],
      .dec (nm "msg") .one (.load .one (.op .add [.var .global (nm "ev"), cw 112]))
      (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "msg"), cw 96]))
      (.seq (.ite (.cmp .equal (.var .local (nm "n")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
      (.decCall (nm "qr") (.comb [.one, .one]) (nm "udivmod") [.var .local (nm "n"), cw 384]
      (.seq (.ite (.cmp .notEqual (.rfield 1 (.var .local (nm "qr"))) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
      (.dec (nm "k") .one (.rfield 0 (.var .local (nm "qr")))
      (.seq (callD (nm "charge_gas") [.op .add [.panop .mul [cw 32600, .var .local (nm "k")], cw 37700]])
      (.decCall (nm "out") .one (nm "alloc") [cw 32]
      (.decCall (nm "err") .one (nm "bls_pairing_exec")
        [.load .one (.op .add [.var .local (nm "msg"), cw 88]), .var .local (nm "k"), .var .local (nm "out")]
        (.seq (.ite (.cmp .notEqual (.var .local (nm "err")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
          (.seq (.store (.op .add [.var .global (nm "ev"), cw 120]) (.var .local (nm "out")))
            (.seq (.store (.op .add [.var .global (nm "ev"), cw 128]) (cw 32))
              (.return (cw 0))))))))))))), .one) := by
    have h : fnEntry Guest.Software.guestFn_pre_bls_pairing = (nm "pre_bls_pairing", [],
        .dec (nm "msg") .one (.load .one (.op .add [.var .global (nm "ev"), cw 112]))
        (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "msg"), cw 96]))
        (.seq (.ite (.cmp .equal (.var .local (nm "n")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
        (.decCall (nm "qr") (.comb [.one, .one]) (nm "udivmod") [.var .local (nm "n"), cw 384]
        (.seq (.ite (.cmp .notEqual (.rfield 1 (.var .local (nm "qr"))) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
        (.dec (nm "k") .one (.rfield 0 (.var .local (nm "qr")))
        (.seq (callD (nm "charge_gas") [.op .add [.panop .mul [cw 32600, .var .local (nm "k")], cw 37700]])
        (.decCall (nm "out") .one (nm "alloc") [cw 32]
        (.decCall (nm "err") .one (nm "bls_pairing_exec")
          [.load .one (.op .add [.var .local (nm "msg"), cw 88]), .var .local (nm "k"), .var .local (nm "out")]
          (.seq (.ite (.cmp .notEqual (.var .local (nm "err")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
            (.seq (.store (.op .add [.var .global (nm "ev"), cw 120]) (.var .local (nm "out")))
              (.seq (.store (.op .add [.var .global (nm "ev"), cw 128]) (cw 32))
                (.return (cw 0))))))))))))), .one) := by
      (conv => lhs; cbv); (conv => rhs; cbv)
    exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 818) (by decide)) ⟨_, rfl⟩ h
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := MemSafe.Struct.lookupCode_zero hcode hl
  refine Inv.CostP.pre (P := fun s => PG s) ?_ (fun _ _ h => h.2)
  unfold prePxBG
  refine Inv.costP_dec fun s _ ⟨E, he, hn32, hgasM⟩ vm hvm _ => ?_
  obtain ⟨rfl, -⟩ := ev_gLoad_eq (g := "ev") he hvm
  refine Inv.costP_dec fun s1 _ hs1 vn hvn _ => ?_
  subst hs1
  set s1 := setVarHOLFinite (nm "msg") (.val (.word (fld s.memory E 112))) s
  have hmsg : s1.locals.lookup (nm "msg") = some (.val (.word (fld s.memory E 112))) := Spec.lk_set_self _ _ _
  have hv' := ev_lLoad_eq (x := "msg") (k := 96) hmsg hvn
  subst hv'
  set N : BitVec 64 := fld s1.memory (fld s1.memory E 112) 96
  replace hn32 : N.toNat < 2 ^ 32 := hn32
  set s2 := setVarHOLFinite (nm "n") (.val (.word N)) s1
  have hn2 : s2.locals.lookup (nm "n") = some (.val (.word N)) := Spec.lk_set_self _ _ _
  refine Inv.CostP.mono (B := 0 + (1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
      (0 + ((1 + 0 + 0) + (1 + 2 + (1 + pxPK kPxMax + 0))))))
    (Inv.costP_seq guard_cost_hoare.1 guard_cost_hoare.2 ?_) (by omega)
  refine Band.costP_decCall
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      InitECandidate.Solver.Improvements.FastPrimitives.udivmod_cost_fast)
    (fun _ _ _ _ _ _ => trivial)
    ((MemSafe.Rec.funSpec_udivmod_val guestCtx_code).and udivmod_mg) ?_
  intro t _ ht vs2 hvs2 _ _ st2 ⟨hval, hmg⟩ _ _
  subst ht
  have he2 : evs s2 [ExpHOL.var .local (nm "n"), cw 384] =
      some [.val (.word N), .val (.word (BitVec.ofNat 64 384))] :=
    evs_cons (ev_lw hn2) (evs_cons (ev_cw _ 384) evs_nil)
  change evs s2 [ExpHOL.var .local (nm "n"), cw 384] = some vs2 at hvs2
  rw [he2] at hvs2; cases hvs2
  obtain ⟨Q, R, rfl, hQR⟩ := hval _ rfl N (BitVec.ofNat 64 384) rfl (by decide) (by decide)
  obtain ⟨hmw, hgw⟩ := hmg _ rfl
  have h384 : (BitVec.ofNat 64 384).toNat = 384 := by decide
  rw [h384] at hQR
  have hQ32 : Q.toNat ≤ 11184810 := by omega
  set s3 := setVarHOLFinite (nm "qr") (.rStruct [.val (.word Q), .val (.word R)]) { st2 with locals := s2.locals }
  have hq3 : s3.locals.lookup (nm "qr") = some (.rStruct [.val (.word Q), .val (.word R)]) := Spec.lk_set_self _ _ _
  have he3 : gword s3 nmEv = some E := by
    unfold gword at he ⊢
    change (match st2.globals.lookup nmEv with | some (.val (.word w)) => some w | _ => none) = some E
    rw [hgw]; exact he
  have hgas3 : (fld s3.memory E 64).toNat ≤ MCap := by
    show (fld st2.memory E 64).toNat ≤ MCap; rw [hmw]; exact hgasM
  refine Inv.costP_seq guard_cost_hoare.1 guard_cost_hoare.2 ?_
  refine Inv.costP_dec fun u _ hu vk hvk _ => ?_
  subst hu
  have hqr0 : ev s3 (.rfield 0 (.var .local (nm "qr"))) = some (.val (.word Q)) := by
    rw [ev_rfield_wv (ws := [Q, R]) (show ev s3 (.var .local (nm "qr")) = some (wv [Q, R]) from hq3) (i := 0) (by simp)]; rfl
  change ev s3 (.rfield 0 (.var .local (nm "qr"))) = some vk at hvk
  rw [hqr0] at hvk; cases hvk
  set s4 := setVarHOLFinite (nm "k") (.val (.word Q)) s3
  have hk4 : s4.locals.lookup (nm "k") = some (.val (.word Q)) := Spec.lk_set_self _ _ _
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tblF (f := nm "charge_gas") (B := 0) (by decide_cbv)
  have hal : CalleeCost σ guestCtx (nm "alloc") 2 := tblF (f := nm "alloc") (B := 2) (by decide_cbv)
  refine Inv.costP_seq (R := fun u => u.locals = s4.locals ∧ Q.toNat ≤ kPxMax)
    (Inv.costP_callD (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcg)
      (fun _ _ _ _ _ _ => trivial)) ?_ ?_
  · refine hoare_callD (charge_spec guestCtx_code) ?_
    intro u _ hu vs3 hvs3 _ _ _ hcgS _ _
    subst hu
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hvs3
    rw [evs_nil] at hr3; cases hr3
    change ev s4 _ = some a3 at ha3
    rw [ev_add2 (ev_mul2 (ev_cw _ 32600) (show ev s4 (.var .local (nm "k")) = some (.val (.word Q)) from hk4)) (ev_cw _ 37700)] at ha3
    cases ha3
    obtain ⟨e3, a3', hvsEq, he3', -, hres⟩ := hcgS (by simp [Good])
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvsEq
    subst hvsEq
    have heEq : e3 = E := Option.some.inj (he3'.symm.trans he3)
    subst heEq
    rcases hres with ⟨hbad, -⟩ | ⟨-, hle, -⟩
    · cases hbad
    · have haVal : (BitVec.ofNat 64 32600 * Q + BitVec.ofNat 64 37700).toNat = 32600 * Q.toNat + 37700 := by
        rw [BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
        rw [Nat.mod_eq_of_lt (by decide : 32600 < 2 ^ 64), Nat.mod_eq_of_lt (by decide : 37700 < 2 ^ 64)]
        rw [Nat.mod_eq_of_lt (by omega : 32600 * Q.toNat < 2 ^ 64),
            Nat.mod_eq_of_lt (by omega : 32600 * Q.toNat + 37700 < 2 ^ 64)]
      have hle' : (BitVec.ofNat 64 32600 * Q + BitVec.ofNat 64 37700).toNat ≤ (fld s4.memory e3 64).toNat :=
        BitVec.le_def.mp hle
      have hgas4 : (fld s4.memory e3 64).toNat ≤ MCap := hgas3
      rw [haVal] at hle'
      exact ⟨rfl, by unfold kPxMax MCap at *; omega⟩
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hal)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro u _ ⟨hul, hQK⟩ _ _ _ vout st4 _ _ _
  refine Band.costP_decCall (px_costK (σ := σ) kPxMax (by decide)) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (bls_tail_cost 32))
  intro u5 _ hu5 vs5 hvs5 _
  subst hu5
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs5
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hk5 : ev (setVarHOLFinite (nm "out") vout { st4 with locals := u.locals }) (.var .local (nm "k")) =
      some (.val (.word Q)) := by
    show (setVarHOLFinite (nm "out") vout { st4 with locals := u.locals }).locals.lookup (nm "k") = _
    rw [Spec.lk_set_ne _ _ (by decide)]; show u.locals.lookup (nm "k") = _; rw [hul]; exact hk4
  rw [hk5] at ha2; cases ha2
  exact ⟨a1, a3, Q, rfl, hQK⟩

/-- `udivmod` specification including the remainder bound `R < B`. -/
private theorem funSpec_udivmod_val_lt :
    FunSpec σ guestCtx (nm "udivmod") (fun vs _ r _ => ∀ v, r = .returned v → ∀ A B : BitVec 64,
      vs = [.val (.word A), .val (.word B)] → 0 < B.toNat → B.toNat ≤ 2 ^ 32 →
      ∃ Q R : BitVec 64, v = .rStruct [.val (.word Q), .val (.word R)] ∧
        Q.toNat * B.toNat + R.toNat = A.toNat ∧ R.toNat < B.toNat) := by
  refine funSpec_of_hoare (R := fun vs _ v _ => ∀ A B : BitVec 64,
      vs = [.val (.word A), .val (.word B)] → 0 < B.toNat → B.toNat ≤ 2 ^ 32 →
      ∃ Q R : BitVec 64, v = .rStruct [.val (.word Q), .val (.word R)] ∧
        Q.toNat * B.toNat + R.toNat = A.toNat ∧ R.toNat < B.toNat) ?_
  intro vs body callee rs hl s0 _ hloc
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ :=
    Spec.lookupCode_two MemSafe.Rec.code_udivmod (by decide) hl
  obtain ⟨A, rfl⟩ := Spec.val_of_shapeEq_one hsA
  obtain ⟨B, rfl⟩ := Spec.val_of_shapeEq_one hsB
  by_cases hN : 0 < B.toNat ∧ B.toNat ≤ 2 ^ 32
  swap
  · intro s _ _ _ v _ A' B' hvs h1 h2
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
    obtain ⟨-, rfl⟩ := hvs
    exact absurd ⟨h1, h2⟩ hN
  obtain ⟨hB0, hB32⟩ := hN
  have hla : s0.locals.lookup (nm "a") = some (.val (.word A)) := by rw [hloc]; exact hlA
  have hlb : s0.locals.lookup (nm "b") = some (.val (.word B)) := by rw [hloc]; exact hlB
  have hpost : ∀ (Q R : BitVec 64), Q.toNat * B.toNat + R.toNat = A.toNat → R.toNat < B.toNat →
      ∀ A' B' : BitVec 64,
      [ValueHOL.val (.word A), ValueHOL.val (.word B)] = [.val (.word A'), .val (.word B')] →
      0 < B'.toNat → B'.toNat ≤ 2 ^ 32 →
      ∃ Q' R' : BitVec 64, ValueHOL.rStruct [.val (.word Q), .val (.word R)] =
        .rStruct [.val (.word Q'), .val (.word R')] ∧
        Q'.toNat * B'.toNat + R'.toNat = A'.toNat ∧ R'.toNat < B'.toNat := by
    intro Q R h hlt A' B' hvs _ _
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    exact ⟨Q, R, rfl, h, hlt⟩
  refine hoare_pre (P := fun s => s = s0) ?_ (fun s _ h => h)
  unfold MemSafe.Rec.udmBody
  refine hoare_seq (R := fun r t => r = none ∧ t = s0) ?_ (fun r t _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_ite ?_ ?_
    · refine MemSafe.Rec.hoare_of_eq fun s' _ ⟨hs', w, hw, hw0⟩ => ?_
      subst hs'
      exfalso
      have e := Spec.Mpt.Dec.eq_of_then (ev_lw hlb) ⟨w, hw, hw0⟩
      rw [e] at hB0
      simp at hB0
    · exact hoare_skip fun t _ ⟨ht, _⟩ => ⟨rfl, ht⟩
  refine hoare_pre (P := fun t => t = s0) ?_ (fun t _ h => h.2)
  refine hoare_seq (R := fun r t => (r = none → t = s0 ∧ B.toNat ≤ A.toNat) ∧
      ∀ v, r = some (.returned v) → ∀ A' B' : BitVec 64,
        [ValueHOL.val (.word A), ValueHOL.val (.word B)] = [.val (.word A'), .val (.word B')] →
        0 < B'.toNat → B'.toNat ≤ 2 ^ 32 →
        ∃ Q' R' : BitVec 64, v = .rStruct [.val (.word Q'), .val (.word R')] ∧
          Q'.toNat * B'.toNat + R'.toNat = A'.toNat ∧ R'.toNat < B'.toNat) ?_
    (fun r t _ hr _ h => h.2) ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_return fun t _ ⟨ht, w, hw, hw0⟩ v hv => ⟨fun h => by simp at h, fun u hu => ?_⟩
      subst ht
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hu
      subst hu
      rw [Spec.ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_lw hla) evs_nil))] at hv
      cases hv
      have hAlt : A.toNat < B.toNat := by
        have := Spec.cmp_val_true hw hw0 (ev_lw hla) (ev_lw hlb)
        simpa [wordCmpHOL, BitVec.lt_def] using this
      exact hpost (BitVec.ofNat 64 0) A (by simp) hAlt
    · refine hoare_skip fun t _ ⟨ht, hc⟩ => ⟨fun _ => ⟨ht, ?_⟩, fun u hu => by simp at hu⟩
      subst ht
      have := Spec.cmp_val_false hc (ev_lw hla) (ev_lw hlb)
      simpa [wordCmpHOL, BitVec.lt_def] using this
  refine hoare_pre (P := fun t => t = s0) ?_ (fun t _ h => (h.1 rfl).1)
  refine hoare_dec fun s1 _ hs1 v hv _ => ?_
  subst s1
  rw [ev_cw] at hv; cases hv
  refine hoare_dec fun s1 _ hs1 v hv _ => ?_
  subst s1
  rw [ev_cw] at hv; cases hv
  refine hoare_dec fun s1 _ hs1 v hv _ => ?_
  subst s1
  rw [ev_cw] at hv; cases hv
  refine hoare_seq (R := fun r t => r = none ∧ MemSafe.Rec.UdI A B t ∧
      ∃ Q R : BitVec 64, t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
        t.locals.lookup (nm "r") = some (.val (.word R)) ∧ Q.toNat * B.toNat + R.toNat = A.toNat) ?_
    (fun r t _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_pre (MemSafe.Rec.ud_loop hB32) ?_
    intro t _ ht
    subst ht
    refine ⟨?_, ?_, BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 64, ?_, ?_, ?_, by decide, ?_⟩
    · rw [Spec.lk_set_ne _ _ (by decide), Spec.lk_set_ne _ _ (by decide), Spec.lk_set_ne _ _ (by decide)]; exact hla
    · rw [Spec.lk_set_ne _ _ (by decide), Spec.lk_set_ne _ _ (by decide), Spec.lk_set_ne _ _ (by decide)]; exact hlb
    · rw [Spec.lk_set_ne _ _ (by decide), Spec.lk_set_ne _ _ (by decide)]; exact Spec.lk_set_self _ _ _
    · rw [Spec.lk_set_ne _ _ (by decide)]; exact Spec.lk_set_self _ _ _
    · exact Spec.lk_set_self _ _ _
    · simpa using MemSafe.Rec.udN_start hB0 A.isLt
  · refine hoare_return fun t _ ⟨_, hUdI, Q, R, hq, hr, hN⟩ v hv u hu => ?_
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hu
    subst hu
    rw [Spec.ev_rstruct (evs_cons (ev_lw hq) (evs_cons (ev_lw hr) evs_nil))] at hv
    cases hv
    obtain ⟨_, _, Q', R', I', _, hr', _, _, hUdN⟩ := hUdI
    have hReq : R' = R := by
      have := hr'.symm.trans hr
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at this
      exact this
    subst hReq
    exact hpost Q R' hN hUdN.1

/-- Generic gas-bounded MSM precompile proof (`pre_bls_g1_msm` and `pre_bls_g2_msm`). -/
private theorem pre_bls_msm_gen
    {preName discName execName : MlS}
    {pairLen baseGas discVal outLen KMax BExec : Nat}
    (hPairPos : 0 < pairLen) (hPair32 : pairLen ≤ 2 ^ 32)
    (hBasePos : 0 < baseGas) (hDiscPos : 0 < discVal)
    (hNoWrap : (2 ^ 32 / pairLen) * baseGas * discVal < 2 ^ 64)
    (hK128 : 128 ≤ KMax)
    (hKGas : ∀ q : Nat, 128 < q → (q * baseGas * discVal) / 1000 ≤ MCap → q ≤ KMax)
    (hcode : guestCode preName = some ([],
      .dec (nm "msg") .one (.load .one (.op .add [.var .global (nm "ev"), cw 112]))
      (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "msg"), cw 96]))
      (.seq (.ite (.cmp .equal (.var .local (nm "n")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
      (.decCall (nm "qr") (.comb [.one, .one]) (nm "udivmod") [.var .local (nm "n"), cw pairLen]
      (.seq (.ite (.cmp .notEqual (.rfield 1 (.var .local (nm "qr"))) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
      (.dec (nm "k") .one (.rfield 0 (.var .local (nm "qr")))
      (.decCall (nm "discount") .one discName [.var .local (nm "k")]
      (.decCall (nm "gasq") (.comb [.one, .one]) (nm "udivmod")
        [.panop .mul [.panop .mul [.var .local (nm "k"), cw baseGas], .var .local (nm "discount")], cw 1000]
      (.seq (callD (nm "charge_gas") [.rfield 0 (.var .local (nm "gasq"))])
      (.decCall (nm "out") .one (nm "alloc") [cw outLen]
      (.decCall (nm "err") .one execName
        [.load .one (.op .add [.var .local (nm "msg"), cw 88]), .var .local (nm "k"), .var .local (nm "out")]
        (.seq (.ite (.cmp .notEqual (.var .local (nm "err")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
          (.seq (.store (.op .add [.var .global (nm "ev"), cw 120]) (.var .local (nm "out")))
            (.seq (.store (.op .add [.var .global (nm "ev"), cw 128]) (cw outLen))
              (.return (cw 0))))))))))))))), .one))
    (hDiscC : CalleeCost σ guestCtx discName 0)
    (hDiscS : FunSpec σ guestCtx discName (discSpec discVal))
    (hExecC : Inv.CalleeCostP σ guestCtx execName (KPre KMax) BExec) :
    Inv.CalleeCostP σ guestCtx preName (fun _ s => PG s)
      (1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
        (0 + (1 + 0 + (1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
          ((1 + 0 + 0) + (1 + 2 + (1 + BExec + 0))))))) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := MemSafe.Struct.lookupCode_zero hcode hl
  refine Inv.CostP.pre (P := fun s => PG s) ?_ (fun _ _ h => h.2)
  refine Inv.costP_dec fun s _ ⟨E, he, hn32, hgasM⟩ vm hvm _ => ?_
  obtain ⟨rfl, -⟩ := ev_gLoad_eq (g := "ev") he hvm
  refine Inv.costP_dec fun s1 _ hs1 vn hvn _ => ?_
  subst hs1
  set s1 := setVarHOLFinite (nm "msg") (.val (.word (fld s.memory E 112))) s
  have hmsg : s1.locals.lookup (nm "msg") = some (.val (.word (fld s.memory E 112))) := Spec.lk_set_self _ _ _
  have hv' := ev_lLoad_eq (x := "msg") (k := 96) hmsg hvn
  subst hv'
  set N : BitVec 64 := fld s1.memory (fld s1.memory E 112) 96
  replace hn32 : N.toNat < 2 ^ 32 := hn32
  set s2 := setVarHOLFinite (nm "n") (.val (.word N)) s1
  have hn2 : s2.locals.lookup (nm "n") = some (.val (.word N)) := Spec.lk_set_self _ _ _
  refine Inv.CostP.mono (B := 0 + (1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
      (0 + (1 + 0 + (1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
        ((1 + 0 + 0) + (1 + 2 + (1 + BExec + 0))))))))
    (Inv.costP_seq guard_cost_hoare.1 guard_cost_hoare.2 ?_) (by omega)
  refine Band.costP_decCall
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      InitECandidate.Solver.Improvements.FastPrimitives.udivmod_cost_fast)
    (fun _ _ _ _ _ _ => trivial)
    ((MemSafe.Rec.funSpec_udivmod_val guestCtx_code).and udivmod_mg) ?_
  intro t _ ht vs2 hvs2 _ _ st2 ⟨hval, hmg⟩ _ _
  subst ht
  have he2 : evs s2 [ExpHOL.var .local (nm "n"), cw pairLen] =
      some [.val (.word N), .val (.word (BitVec.ofNat 64 pairLen))] :=
    evs_cons (ev_lw hn2) (evs_cons (ev_cw _ pairLen) evs_nil)
  change evs s2 [ExpHOL.var .local (nm "n"), cw pairLen] = some vs2 at hvs2
  rw [he2] at hvs2; cases hvs2
  have hplNat : (BitVec.ofNat 64 pairLen).toNat = pairLen := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  obtain ⟨Q, R, rfl, hQR⟩ := hval _ rfl N (BitVec.ofNat 64 pairLen) rfl (by rw [hplNat]; exact hPairPos) (by rw [hplNat]; exact hPair32)
  obtain ⟨hmw, hgw⟩ := hmg _ rfl
  rw [hplNat] at hQR
  have hQ32 : Q.toNat ≤ 2 ^ 32 / pairLen := by
    have : Q.toNat * pairLen ≤ 2 ^ 32 := by omega
    exact Nat.le_div_iff_mul_le hPairPos |>.mpr this
  set s3 := setVarHOLFinite (nm "qr") (.rStruct [.val (.word Q), .val (.word R)]) { st2 with locals := s2.locals }
  have hq3 : s3.locals.lookup (nm "qr") = some (.rStruct [.val (.word Q), .val (.word R)]) := Spec.lk_set_self _ _ _
  have he3 : gword s3 nmEv = some E := by
    unfold gword at he ⊢
    change (match st2.globals.lookup nmEv with | some (.val (.word w)) => some w | _ => none) = some E
    rw [hgw]; exact he
  have hgas3 : (fld s3.memory E 64).toNat ≤ MCap := by
    show (fld st2.memory E 64).toNat ≤ MCap; rw [hmw]; exact hgasM
  refine Inv.costP_seq guard_cost_hoare.1 guard_cost_hoare.2 ?_
  refine Inv.costP_dec fun u _ hu vk hvk _ => ?_
  subst hu
  have hqr0 : ev s3 (.rfield 0 (.var .local (nm "qr"))) = some (.val (.word Q)) := by
    rw [ev_rfield_wv (ws := [Q, R]) (show ev s3 (.var .local (nm "qr")) = some (wv [Q, R]) from hq3) (i := 0) (by simp)]; rfl
  change ev s3 (.rfield 0 (.var .local (nm "qr"))) = some vk at hvk
  rw [hqr0] at hvk; cases hvk
  set s4 := setVarHOLFinite (nm "k") (.val (.word Q)) s3
  have hk4 : s4.locals.lookup (nm "k") = some (.val (.word Q)) := Spec.lk_set_self _ _ _
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hDiscC)
    (fun _ _ _ _ _ _ => trivial) hDiscS ?_
  intro u4 _ hu4 vsD hvsD _ vD stD ⟨hmD, hgD, hDval⟩ _ hshD
  subst hu4
  change evs s4 [.var .local (nm "k")] = some vsD at hvsD
  rw [evs_cons (show ev s4 (.var .local (nm "k")) = some (.val (.word Q)) from hk4) evs_nil] at hvsD; cases hvsD
  obtain ⟨D, rfl⟩ := Spec.val_of_shapeEq_one (by
    have := (shapeEqHOL_eq_true _ _).mp hshD; exact (shapeEqHOL_eq_true _ _).mpr this.symm)
  set s5 := setVarHOLFinite (nm "discount") (.val (.word D)) { stD with locals := s4.locals }
  have hk5 : s5.locals.lookup (nm "k") = some (.val (.word Q)) := by
    rw [Spec.lk_set_ne _ _ (by decide)]; exact hk4
  have hd5 : s5.locals.lookup (nm "discount") = some (.val (.word D)) := Spec.lk_set_self _ _ _
  have he5 : gword s5 nmEv = some E := by
    unfold gword at he3 ⊢
    change (match stD.globals.lookup nmEv with | some (.val (.word w)) => some w | _ => none) = some E
    rw [hgD]; exact he3
  have hgas5 : (fld s5.memory E 64).toNat ≤ MCap := by
    show (fld stD.memory E 64).toNat ≤ MCap; rw [hmD]; exact hgas3
  refine Band.costP_decCall
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      InitECandidate.Solver.Improvements.FastPrimitives.udivmod_cost_fast)
    (fun _ _ _ _ _ _ => trivial)
    (funSpec_udivmod_val_lt.and udivmod_mg) ?_
  intro u5 _ hu5 vsG hvsG _ vG stG ⟨hvalG, hmgG⟩ _ _
  subst hu5
  have heG : evs s5 [.panop .mul [.panop .mul [.var .local (nm "k"), cw baseGas], .var .local (nm "discount")], cw 1000] =
      some [.val (.word ((Q * BitVec.ofNat 64 baseGas) * D)), .val (.word (BitVec.ofNat 64 1000))] :=
    evs_cons (ev_mul2 (ev_mul2 (show ev s5 (.var .local (nm "k")) = some (.val (.word Q)) from hk5) (ev_cw s5 baseGas))
      (show ev s5 (.var .local (nm "discount")) = some (.val (.word D)) from hd5)) (evs_cons (ev_cw s5 1000) evs_nil)
  change evs s5 _ = some vsG at hvsG
  rw [heG] at hvsG; cases hvsG
  obtain ⟨GQ, GR, rfl, hGQR, hGRlt⟩ := hvalG _ rfl ((Q * BitVec.ofNat 64 baseGas) * D) (BitVec.ofNat 64 1000) rfl (by decide) (by decide)
  obtain ⟨hmwG, hgwG⟩ := hmgG _ rfl
  have h1000 : (BitVec.ofNat 64 1000).toNat = 1000 := by decide
  rw [h1000] at hGQR hGRlt
  set s6 := setVarHOLFinite (nm "gasq") (.rStruct [.val (.word GQ), .val (.word GR)]) { stG with locals := s5.locals }
  have hgq6 : s6.locals.lookup (nm "gasq") = some (.rStruct [.val (.word GQ), .val (.word GR)]) := Spec.lk_set_self _ _ _
  have hk6 : s6.locals.lookup (nm "k") = some (.val (.word Q)) := by
    rw [Spec.lk_set_ne _ _ (by decide)]; exact hk5
  have he6 : gword s6 nmEv = some E := by
    unfold gword at he5 ⊢
    change (match stG.globals.lookup nmEv with | some (.val (.word w)) => some w | _ => none) = some E
    rw [hgwG]; exact he5
  have hgas6 : (fld s6.memory E 64).toNat ≤ MCap := by
    show (fld stG.memory E 64).toNat ≤ MCap; rw [hmwG]; exact hgas5
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tblF (f := nm "charge_gas") (B := 0) (by decide_cbv)
  have hal : CalleeCost σ guestCtx (nm "alloc") 2 := tblF (f := nm "alloc") (B := 2) (by decide_cbv)
  refine Inv.costP_seq (R := fun u => u.locals = s6.locals ∧ Q.toNat ≤ KMax)
    (Inv.costP_callD (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcg)
      (fun _ _ _ _ _ _ => trivial)) ?_ ?_
  · refine hoare_callD (charge_spec guestCtx_code) ?_
    intro u6 _ hu6 vsC hvsC _ _ _ hcgS _ _
    subst hu6
    obtain ⟨aC, rC, rfl, haC, hrC⟩ := evs_cons_inv hvsC
    rw [evs_nil] at hrC; cases hrC
    have hgq0 : ev s6 (.rfield 0 (.var .local (nm "gasq"))) = some (.val (.word GQ)) := by
      rw [ev_rfield_wv (ws := [GQ, GR]) (show ev s6 (.var .local (nm "gasq")) = some (wv [GQ, GR]) from hgq6) (i := 0) (by simp)]; rfl
    change ev s6 (.rfield 0 (.var .local (nm "gasq"))) = some aC at haC
    rw [hgq0] at haC; cases haC
    obtain ⟨e6, a6', hvsEq, he6', -, hres⟩ := hcgS (by simp [Good])
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvsEq
    subst hvsEq
    have heEq : e6 = E := Option.some.inj (he6'.symm.trans he6)
    subst heEq
    rcases hres with ⟨hbad, -⟩ | ⟨-, hle, -⟩
    · cases hbad
    · refine ⟨rfl, ?_⟩
      by_cases hgt : 128 < Q.toNat
      · have hDeq : ValueHOL.val (.word D) = ValueHOL.val (.word (BitVec.ofNat 64 discVal)) :=
          hDval Q rfl hgt _ rfl
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hDeq
        subst hDeq
        have hmul1 : Q.toNat * baseGas ≤ (2 ^ 32 / pairLen) * baseGas :=
          Nat.mul_le_mul_right baseGas hQ32
        have hmul2 : Q.toNat * baseGas * discVal ≤ (2 ^ 32 / pairLen) * baseGas * discVal :=
          Nat.mul_le_mul_right discVal hmul1
        have hdvPos : 0 < discVal := hDiscPos
        have hbgLt : baseGas < 2 ^ 64 := by
          have : 1 ≤ 2 ^ 32 / pairLen := Nat.div_pos (by omega) hPairPos
          have : baseGas ≤ (2 ^ 32 / pairLen) * baseGas * discVal :=
            le_trans (Nat.le_mul_of_pos_left baseGas this) (Nat.le_mul_of_pos_right _ hdvPos)
          omega
        have hdvLt : discVal < 2 ^ 64 := by
          have : 1 ≤ (2 ^ 32 / pairLen) * baseGas := Nat.mul_pos (Nat.div_pos (by omega) hPairPos) hBasePos
          have : discVal ≤ (2 ^ 32 / pairLen) * baseGas * discVal := Nat.le_mul_of_pos_left discVal this
          omega
        have hprod : ((Q * BitVec.ofNat 64 baseGas) * BitVec.ofNat 64 discVal).toNat =
            Q.toNat * baseGas * discVal := by
          rw [BitVec.toNat_mul, BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
          rw [Nat.mod_eq_of_lt hbgLt, Nat.mod_eq_of_lt hdvLt]
          have h1lt : Q.toNat * baseGas < 2 ^ 64 := by
            have := Nat.le_mul_of_pos_right (Q.toNat * baseGas) hdvPos; omega
          rw [Nat.mod_eq_of_lt h1lt, Nat.mod_eq_of_lt (by omega : Q.toNat * baseGas * discVal < 2 ^ 64)]
        rw [hprod] at hGQR
        have hGQle : GQ.toNat ≤ MCap := le_trans (BitVec.le_def.mp hle) hgas6
        have hdiv : (Q.toNat * baseGas * discVal) / 1000 ≤ GQ.toNat := by
          have : Q.toNat * baseGas * discVal < (GQ.toNat + 1) * 1000 := by omega
          exact Nat.le_of_lt_succ ((Nat.div_lt_iff_lt_mul (by decide : 0 < 1000)).mpr this)
        exact hKGas Q.toNat hgt (le_trans hdiv hGQle)
      · omega
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hal)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro u7 _ ⟨hul, hQK⟩ _ _ _ vout st7 _ _ _
  refine Band.costP_decCall hExecC ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (bls_tail_cost outLen))
  intro u8 _ hu8 vs8 hvs8 _
  subst hu8
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs8
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hk8 : ev (setVarHOLFinite (nm "out") vout { st7 with locals := u7.locals }) (.var .local (nm "k")) =
      some (.val (.word Q)) := by
    show (setVarHOLFinite (nm "out") vout { st7 with locals := u7.locals }).locals.lookup (nm "k") = _
    rw [Spec.lk_set_ne _ _ (by decide)]; show u7.locals.lookup (nm "k") = _; rw [hul]; exact hk6
  rw [hk8] at ha2; cases ha2
  exact ⟨a1, a3, Q, rfl, hQK⟩

/-- **`pre_bls_g1_msm` under `PG` (`k ≤ 4816`).** -/
theorem pre_bls_g1_msm_costG :
    Inv.CalleeCostP σ guestCtx (nm "pre_bls_g1_msm") (fun _ s => PG s) preG1MsmBG := by
  have hcode : guestCode (nm "pre_bls_g1_msm") = some ([],
      .dec (nm "msg") .one (.load .one (.op .add [.var .global (nm "ev"), cw 112]))
      (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "msg"), cw 96]))
      (.seq (.ite (.cmp .equal (.var .local (nm "n")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
      (.decCall (nm "qr") (.comb [.one, .one]) (nm "udivmod") [.var .local (nm "n"), cw 160]
      (.seq (.ite (.cmp .notEqual (.rfield 1 (.var .local (nm "qr"))) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
      (.dec (nm "k") .one (.rfield 0 (.var .local (nm "qr")))
      (.decCall (nm "discount") .one (nm "bls_g1_msm_discount") [.var .local (nm "k")]
      (.decCall (nm "gasq") (.comb [.one, .one]) (nm "udivmod")
        [.panop .mul [.panop .mul [.var .local (nm "k"), cw 12000], .var .local (nm "discount")], cw 1000]
      (.seq (callD (nm "charge_gas") [.rfield 0 (.var .local (nm "gasq"))])
      (.decCall (nm "out") .one (nm "alloc") [cw 128]
      (.decCall (nm "err") .one (nm "bls_g1_msm_exec")
        [.load .one (.op .add [.var .local (nm "msg"), cw 88]), .var .local (nm "k"), .var .local (nm "out")]
        (.seq (.ite (.cmp .notEqual (.var .local (nm "err")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
          (.seq (.store (.op .add [.var .global (nm "ev"), cw 120]) (.var .local (nm "out")))
            (.seq (.store (.op .add [.var .global (nm "ev"), cw 128]) (cw 128))
              (.return (cw 0))))))))))))))), .one) := by
    have h : fnEntry Guest.Software.guestFn_pre_bls_g1_msm = (nm "pre_bls_g1_msm", [],
        .dec (nm "msg") .one (.load .one (.op .add [.var .global (nm "ev"), cw 112]))
        (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "msg"), cw 96]))
        (.seq (.ite (.cmp .equal (.var .local (nm "n")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
        (.decCall (nm "qr") (.comb [.one, .one]) (nm "udivmod") [.var .local (nm "n"), cw 160]
        (.seq (.ite (.cmp .notEqual (.rfield 1 (.var .local (nm "qr"))) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
        (.dec (nm "k") .one (.rfield 0 (.var .local (nm "qr")))
        (.decCall (nm "discount") .one (nm "bls_g1_msm_discount") [.var .local (nm "k")]
        (.decCall (nm "gasq") (.comb [.one, .one]) (nm "udivmod")
          [.panop .mul [.panop .mul [.var .local (nm "k"), cw 12000], .var .local (nm "discount")], cw 1000]
        (.seq (callD (nm "charge_gas") [.rfield 0 (.var .local (nm "gasq"))])
        (.decCall (nm "out") .one (nm "alloc") [cw 128]
        (.decCall (nm "err") .one (nm "bls_g1_msm_exec")
          [.load .one (.op .add [.var .local (nm "msg"), cw 88]), .var .local (nm "k"), .var .local (nm "out")]
          (.seq (.ite (.cmp .notEqual (.var .local (nm "err")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
            (.seq (.store (.op .add [.var .global (nm "ev"), cw 120]) (.var .local (nm "out")))
              (.seq (.store (.op .add [.var .global (nm "ev"), cw 128]) (cw 128))
                (.return (cw 0))))))))))))))), .one) := by
      (conv => lhs; cbv); (conv => rhs; cbv)
    exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 815) (by decide)) ⟨_, rfl⟩ h
  exact pre_bls_msm_gen (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (fun q _ h => by unfold kG1Max MCap at *; omega)
    hcode (tblF (f := nm "bls_g1_msm_discount") (B := 0) (by decide_cbv))
    g1_disc_spec (g1msm_costK kG1Max (by decide))

/-- **`pre_bls_g2_msm` under `PG` (`k ≤ 2544`).** -/
theorem pre_bls_g2_msm_costG :
    Inv.CalleeCostP σ guestCtx (nm "pre_bls_g2_msm") (fun _ s => PG s) preG2MsmBG := by
  have hcode : guestCode (nm "pre_bls_g2_msm") = some ([],
      .dec (nm "msg") .one (.load .one (.op .add [.var .global (nm "ev"), cw 112]))
      (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "msg"), cw 96]))
      (.seq (.ite (.cmp .equal (.var .local (nm "n")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
      (.decCall (nm "qr") (.comb [.one, .one]) (nm "udivmod") [.var .local (nm "n"), cw 288]
      (.seq (.ite (.cmp .notEqual (.rfield 1 (.var .local (nm "qr"))) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
      (.dec (nm "k") .one (.rfield 0 (.var .local (nm "qr")))
      (.decCall (nm "discount") .one (nm "bls_g2_msm_discount") [.var .local (nm "k")]
      (.decCall (nm "gasq") (.comb [.one, .one]) (nm "udivmod")
        [.panop .mul [.panop .mul [.var .local (nm "k"), cw 22500], .var .local (nm "discount")], cw 1000]
      (.seq (callD (nm "charge_gas") [.rfield 0 (.var .local (nm "gasq"))])
      (.decCall (nm "out") .one (nm "alloc") [cw 256]
      (.decCall (nm "err") .one (nm "bls_g2_msm_exec")
        [.load .one (.op .add [.var .local (nm "msg"), cw 88]), .var .local (nm "k"), .var .local (nm "out")]
        (.seq (.ite (.cmp .notEqual (.var .local (nm "err")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
          (.seq (.store (.op .add [.var .global (nm "ev"), cw 120]) (.var .local (nm "out")))
            (.seq (.store (.op .add [.var .global (nm "ev"), cw 128]) (cw 256))
              (.return (cw 0))))))))))))))), .one) := by
    have h : fnEntry Guest.Software.guestFn_pre_bls_g2_msm = (nm "pre_bls_g2_msm", [],
        .dec (nm "msg") .one (.load .one (.op .add [.var .global (nm "ev"), cw 112]))
        (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "msg"), cw 96]))
        (.seq (.ite (.cmp .equal (.var .local (nm "n")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
        (.decCall (nm "qr") (.comb [.one, .one]) (nm "udivmod") [.var .local (nm "n"), cw 288]
        (.seq (.ite (.cmp .notEqual (.rfield 1 (.var .local (nm "qr"))) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
        (.dec (nm "k") .one (.rfield 0 (.var .local (nm "qr")))
        (.decCall (nm "discount") .one (nm "bls_g2_msm_discount") [.var .local (nm "k")]
        (.decCall (nm "gasq") (.comb [.one, .one]) (nm "udivmod")
          [.panop .mul [.panop .mul [.var .local (nm "k"), cw 22500], .var .local (nm "discount")], cw 1000]
        (.seq (callD (nm "charge_gas") [.rfield 0 (.var .local (nm "gasq"))])
        (.decCall (nm "out") .one (nm "alloc") [cw 256]
        (.decCall (nm "err") .one (nm "bls_g2_msm_exec")
          [.load .one (.op .add [.var .local (nm "msg"), cw 88]), .var .local (nm "k"), .var .local (nm "out")]
          (.seq (.ite (.cmp .notEqual (.var .local (nm "err")) (cw 0)) (.raise (nm "EvmErr") (cw 10)) .skip)
            (.seq (.store (.op .add [.var .global (nm "ev"), cw 120]) (.var .local (nm "out")))
              (.seq (.store (.op .add [.var .global (nm "ev"), cw 128]) (cw 256))
                (.return (cw 0))))))))))))))), .one) := by
      (conv => lhs; cbv); (conv => rhs; cbv)
    exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 817) (by decide)) ⟨_, rfl⟩ h
  exact pre_bls_msm_gen (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (fun q _ h => by unfold kG2Max MCap at *; omega)
    hcode (tblF (f := nm "bls_g2_msm_discount") (B := 0) (by decide_cbv))
    g2_disc_spec (g2msm_costK kG2Max (by decide))

#eval ("preG1MsmBG", preG1MsmBG)
#eval ("preG2MsmBG", preG2MsmBG)
#eval ("prePxBG", prePxBG)
#print axioms pre_bls_g1_msm_costG
#print axioms pre_bls_g2_msm_costG
#print axioms pre_bls_pairing_costG

end InitECandidate.Solver.KeyF.BlsGas
