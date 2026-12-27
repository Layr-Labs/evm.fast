import InitECandidate.Solver.Divm.Divm16
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.BmiUnsignedCap
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.M6.GetAcctG

/-!
# M6: Fast div/mod and `u256_from_be(·, ≤ 32)` EVM opcodes (`M6/OpsDivBeFast.lean`)

Crushes **16 EVM opcodes** from `44.02B–313.5B` down to **`≤ 28.99B` (`< 38.65B`)**:
1. **6 div/mod opcodes** (`op_div`, `op_sdiv`, `op_mod`, `op_smod`, `op_addmod`, `op_mulmod`):
   priced over `Divm.T6.udm_cost6` (`929`), `Divm.D16.{u256_mod_cost_fast, u256_mulmod_cost_fast, u256_addmod_cost_fast}`
   (`931–3,250`) and `Walk.hFind23` (`stack_push = 9.66B`) → **all 6 drop to `~9.66B`**!
2. **`u256_from_be_cost_32`**: for `n.toNat ≤ 32`, the `while i <+ n` loop runs at most `33` times
   (`BmiUnsignedCap.costP_while_inc_bounded`), giving **`37` ticks** (vs `34.36B`, **928M× drop**)!
3. **10 `u256_from_be` opcodes**:
   - `address_to_u256` (`38` ticks) → `op_address`, `op_origin`, `op_caller`, `op_coinbase` (**`~9.66B`**)
   - `op_prevrandao`, `op_blobhash` (**`~9.66B`**)
   - `op_blockhash` (**`~19.33B`**)
   - `op_mload`, `op_calldataload` (**`~28.99B`**)
   - `op_push(nbytes)` for `nbytes.toNat ≤ 32` (**`~28.99B`**)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6.OpsDivBeFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. Base unconditional callee table (`Walk.hFind23` + `Divm.T6`/`D16`) -/

private def basePairs : List (MlS × Nat) :=
  [(nm "u256_abs", 1),
   (nm "u256_neg", 0),
   (nm "bswap64", 0),
   (nm "charge_with_memory", 19327352887),
   (nm "block_env", 0),
   (nm "track_ancestor_access", 0),
   (nm "buffer_read", 19327352860),
   (nm "stack_push", 9663676433),
   (nm "stack_pop", 0),
   (nm "sat_word", 0),
   (nm "heap_mark", 0),
   (nm "alloc", 2),
   (nm "heap_release", 0),
   (nm "pc_add", 0),
   (nm "charge_gas", 0)]

private theorem basePairs_all :
    basePairs.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem lookup_mem {α β : Type} [BEq α] [LawfulBEq α] :
    ∀ {l : List (α × β)} {a : α} {b : β}, l.lookup a = some b → (a, b) ∈ l
  | [], _, _, h => by simp [List.lookup] at h
  | (k, v) :: t, a, b, h => by
    simp only [List.lookup] at h
    by_cases hk : a == k
    · simp only [hk, Option.some.injEq] at h
      have := eq_of_beq hk; subst this; subst h; exact List.mem_cons_self
    · simp only [hk] at h; exact List.mem_cons_of_mem _ (lookup_mem h)

private theorem basePairs_cost {f : MlS} {B : Nat} (h : (f, B) ∈ basePairs) :
    CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp basePairs_all _ h))

private def divSeed : TblState :=
  ((nm "u256_divmod", 1000) ::
   (nm "u256_mod", 1000) ::
   (nm "u256_mulmod", 5000) ::
   (nm "u256_addmod", 5000) :: basePairs, [], [])

private theorem udm6_le : InitECandidate.Solver.Divm.T6.udmPrice6 ≤ 1000 := by decide +kernel
private theorem mod_le : InitECandidate.Solver.Divm.D16.modPFast ≤ 1000 := by decide +kernel
private theorem mm_le : InitECandidate.Solver.Divm.D16.mmPFast ≤ 5000 := by decide +kernel
private theorem am_le : InitECandidate.Solver.Divm.D16.amPFast ≤ 5000 := by decide +kernel

private theorem divSeed_sound : StateSound σ guestCtx divSeed := by
  refine ⟨fun f B hf => ?_, fun _ h => by simp [divSeed] at h, fun _ h => by simp [divSeed] at h⟩
  have hm := lookup_mem hf
  rcases List.mem_cons.mp hm with h | hm
  · obtain ⟨rfl, rfl⟩ := Prod.mk.inj h; exact InitECandidate.Solver.Divm.T6.udm_cost6.mono' udm6_le
  · rcases List.mem_cons.mp hm with h | hm
    · obtain ⟨rfl, rfl⟩ := Prod.mk.inj h; exact InitECandidate.Solver.Divm.D16.u256_mod_cost_fast.mono' mod_le
    · rcases List.mem_cons.mp hm with h | hm
      · obtain ⟨rfl, rfl⟩ := Prod.mk.inj h; exact InitECandidate.Solver.Divm.D16.u256_mulmod_cost_fast.mono' mm_le
      · rcases List.mem_cons.mp hm with h | hm
        · obtain ⟨rfl, rfl⟩ := Prod.mk.inj h; exact InitECandidate.Solver.Divm.D16.u256_addmod_cost_fast.mono' am_le
        · exact basePairs_cost hm

/-! ## 2. `u256_from_be(p, n)` for `n.toNat ≤ 32` (`37` ticks vs `34.36B`) -/

private def PreBE32 (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (P : ValueHOL 64) (N : BitVec 64), vs = [P, .val (.word N)] ∧ N.toNat ≤ 32

private def LN32 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 32

private theorem ln32_set {x : MlS} (v : ValueHOL 64) (hx : x ≠ nm "n") {s : PanSemStateFiniteExact 64 σ}
    (h : LN32 s) : LN32 (setVarHOLFinite x v s) := by
  obtain ⟨N, hN, hle⟩ := h
  exact ⟨N, by rw [Spec.lk_set_ne _ _ hx]; exact hN, hle⟩

private theorem dec_ln32 {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64} {B : Nat}
    (hx : x ≠ nm "n") (hk : Inv.CostP σ guestCtx LN32 k B) :
    Inv.CostP σ guestCtx LN32 (.dec x sh e k) B :=
  Inv.costP_dec fun s _ h v _ _ => hk.pre fun t _ ht => by subst ht; exact ln32_set v hx h

private def fbBody : ProgHOL 64 := (declPair Guest.Software.guestFn_u256_from_be).2.2

private def seqL : ProgHOL 64 → ProgHOL 64 | .seq a _ => a | p => p
private def seqR : ProgHOL 64 → ProgHOL 64 | .seq _ b => b | p => p
private def decBody : ProgHOL 64 → ProgHOL 64 | .dec _ _ _ k => k | p => p
private def whileBody : ProgHOL 64 → ProgHOL 64 | .while _ b => b | p => p

private def fbIte : ProgHOL 64 := seqL fbBody
private def fbDecs : ProgHOL 64 := seqR fbBody
private def fbAfterDecs : ProgHOL 64 := decBody (decBody (decBody (decBody (decBody fbDecs))))
private def fbLoop : ProgHOL 64 := seqL fbAfterDecs
private def fbLoopBody : ProgHOL 64 := whileBody fbLoop
private def fbRet : ProgHOL 64 := seqR fbAfterDecs

private theorem fbBody_eq :
    fbBody = .seq fbIte (.dec (nm "l0") .one (cw 0)
      (.dec (nm "l1") .one (cw 0)
        (.dec (nm "l2") .one (cw 0)
          (.dec (nm "l3") .one (cw 0)
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) fbLoopBody) fbRet)))))) := by
  conv => lhs; cbv
  conv => rhs; cbv

private theorem fbIte_cost : Cost σ guestCtx fbIte 4 :=
  CompactCostReplay.program_cost divSeed_sound (by decide_cbv)

private theorem fbIte_keeps_n : keepsB (nm "n") fbIte = true := by decide_cbv
private theorem fbLoopBody_cost : Cost σ guestCtx fbLoopBody 0 :=
  CompactCostReplay.program_cost divSeed_sound (by decide_cbv)
private theorem fbLoopBody_keeps_n : keepsB (nm "n") fbLoopBody = true := by decide_cbv
private theorem fbLoopBody_noCont : noContB fbLoopBody = true := by decide_cbv
private theorem fbLoopBody_steps_i : stepsB (nm "i") true fbLoopBody = true := by decide_cbv
private theorem fbRet_cost : Cost σ guestCtx fbRet 0 :=
  CompactCostReplay.program_cost divSeed_sound (by decide_cbv)

def bU256FromBe32 : Nat := 4 + ((32 + 1) * (0 + 1) + 0)

theorem u256_from_be_cost_32 :
    Inv.CalleeCostP σ guestCtx (nm "u256_from_be") PreBE32 bU256FromBe32 := by
  intro vs body callee rs hl
  obtain ⟨ret, hcode⟩ := declPair_valid (d := Guest.Software.guestFn_u256_from_be)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩
  have hparams : (declPair Guest.Software.guestFn_u256_from_be).2.1 = [(nm "p", .one), (nm "n", .one)] := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hparams] at hcode
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two hcode (by decide) hl
  change Inv.CostP σ guestCtx _ fbBody bU256FromBe32
  refine Inv.CostP.pre (P := LN32) ?_ ?_
  · rw [fbBody_eq]
    unfold bU256FromBe32
    refine Inv.costP_seq (R := LN32) (Inv.costP_of_cost fbIte_cost) ?_ ?_
    · intro s _ ⟨N, hN, hle⟩ _ hnone
      exact ⟨N, (keepsB_sound (σ := σ) (nm "n") fbIte fbIte_keeps_n s (Or.inl hnone)).trans hN, hle⟩
    refine dec_ln32 (by decide) (dec_ln32 (by decide) (dec_ln32 (by decide) (dec_ln32 (by decide)
      (dec_ln32 (by decide) ?_))))
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost fbRet_cost)
    refine BmiUnsignedCap.costP_while_inc_bounded (I := LN32) (i := nm "i")
      (E := .var .local (nm "n")) (body := fbLoopBody) (B := 0) (C := 32)
      (fun _ h => h) (fun _ h => h) (Inv.costP_of_cost fbLoopBody_cost) ?_
      (noContB_sound _ fbLoopBody_noCont) (stepsB_sound (σ := σ) (nm "i") true _ fbLoopBody_steps_i)
    intro s _ ⟨⟨N, hN, hle⟩, _⟩ _ hnone
    exact ⟨N, (keepsB_sound (σ := σ) (nm "n") fbLoopBody fbLoopBody_keeps_n s (Or.inl hnone)).trans hN, hle⟩
  · rintro s _ ⟨hloc, P, N, hvs, hle⟩
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨-, rfl⟩ := hvs
    exact ⟨N, by rw [hloc]; exact hB, hle⟩

/-! ## 3. Tiny structural pricer recognizing `u256_from_be(·, cw k)` (`k ≤ 32`) & `u256_from_be(·, lv "nbytes")` -/

private def isConstLe32 : ExpHOL 64 → Bool
  | .const w => Nat.ble w.toNat 32
  | _ => false

private def isVarNbytes : ExpHOL 64 → Bool
  | .var .local x => x == nm "nbytes"
  | _ => false

private def priceBE (allowVar : Bool) (tbl : List (MlS × Nat)) : ProgHOL 64 → Option Nat
  | .skip | .assign _ _ _ | .store _ _ | .store32 _ _ | .storeByte _ _ | .return _ | .raise _ _ => some 0
  | .dec x _ _ k =>
      if allowVar && x == nm "nbytes" then none else priceBE allowVar tbl k
  | .seq p q => do
      if allowVar && !(keepsB (nm "nbytes") p) then none
      let bp ← priceBE allowVar tbl p
      let bq ← priceBE allowVar tbl q
      pure (bp + bq)
  | .ite _ p q => do
      let bp ← priceBE allowVar tbl p
      let bq ← priceBE allowVar tbl q
      pure (max bp bq)
  | .call none f _ => do
      let bf ← tbl.lookup f
      pure (1 + bf + 0)
  | .call (some (none, none)) f _ => do
      let bf ← tbl.lookup f
      pure (1 + bf + 0)
  | .call (some (some (.local, x), none)) f _ => do
      if allowVar && x == nm "nbytes" then none
      let bf ← tbl.lookup f
      pure (1 + bf + 0)
  | .decCall x _ f args k => do
      if allowVar && x == nm "nbytes" then none
      let bk ← priceBE allowVar tbl k
      if f == nm "u256_from_be" && args.length == 2 &&
          (isConstLe32 (args.getD 1 (.const 99)) ||
           (allowVar && isVarNbytes (args.getD 1 (.const 99)))) then
        pure (1 + bU256FromBe32 + bk)
      else
        let bf ← tbl.lookup f
        pure (1 + bf + bk)
  | _ => none

private def NbPre (allowVar : Bool) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  allowVar = true → ∃ N : BitVec 64, s.locals.lookup (nm "nbytes") = some (.val (.word N)) ∧ N.toNat ≤ 32

private theorem nbPre_set {allowVar : Bool} {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ}
    (hx : (allowVar && x == nm "nbytes") = false) (h : NbPre allowVar s) :
    NbPre allowVar (setVarHOLFinite x v s) := by
  intro ha
  obtain ⟨N, hN, hle⟩ := h ha
  have hne : x ≠ nm "nbytes" := by
    intro heq; subst heq; simp [ha] at hx
  exact ⟨N, by rw [Spec.lk_set_ne _ _ hne]; exact hN, hle⟩

private theorem priceBE_sound {allowVar : Bool} {tbl : List (MlS × Nat)}
    (htbl : ∀ f B, tbl.lookup f = some B → CalleeCost σ guestCtx f B) :
    ∀ p B, priceBE allowVar tbl p = some B → Inv.CostP σ guestCtx (NbPre allowVar) p B
  | .skip, B, h => by simp [priceBE] at h; subst h; exact Inv.costP_of_cost cost_skip
  | .assign _ _ _, B, h => by simp [priceBE] at h; subst h; exact Inv.costP_of_cost (cost_assign _ _ _)
  | .store _ _, B, h => by simp [priceBE] at h; subst h; exact Inv.costP_of_cost (cost_store _ _)
  | .store32 _ _, B, h => by simp [priceBE] at h; subst h; exact Inv.costP_of_cost (cost_store32 _ _)
  | .storeByte _ _, B, h => by simp [priceBE] at h; subst h; exact Inv.costP_of_cost (cost_storeByte _ _)
  | .return _, B, h => by simp [priceBE] at h; subst h; exact Inv.costP_of_cost (cost_return _)
  | .raise _ _, B, h => by simp [priceBE] at h; subst h; exact Inv.costP_of_cost (cost_raise _ _)
  | .dec x sh e k, B, h => by
      simp only [priceBE] at h
      split at h
      · cases h
      · rename_i hne
        have hfalse : (allowVar && x == nm "nbytes") = false := Bool.eq_false_iff.mpr hne
        exact Inv.costP_dec fun s _ hP v _ _ =>
          (priceBE_sound htbl k B h).pre fun t _ ht => by subst ht; exact nbPre_set hfalse hP
  | .seq p q, B, h => by
      simp only [priceBE] at h
      split at h
      · cases h
      · rename_i hkeep
        simp only [Bind.bind, Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at h
        obtain ⟨bp, hbp, bq, hbq, rfl⟩ := h
        refine Inv.costP_seq (R := NbPre allowVar) (priceBE_sound htbl p bp hbp) ?_
          (priceBE_sound htbl q bq hbq)
        intro s _ hP _ hnone ha
        have hk : keepsB (nm "nbytes") p = true := by
          cases hk' : keepsB (nm "nbytes") p
          · exfalso; apply hkeep; simp [ha, hk']
          · rfl
        obtain ⟨N, hN, hle⟩ := hP ha
        exact ⟨N, (keepsB_sound (σ := σ) (nm "nbytes") p hk s (Or.inl hnone)).trans hN, hle⟩
  | .ite c p q, B, h => by
      simp only [priceBE, Bind.bind, Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at h
      obtain ⟨bp, hbp, bq, hbq, rfl⟩ := h
      exact Inv.costP_ite
        ((priceBE_sound htbl p bp hbp).pre fun _ _ h => h.1)
        ((priceBE_sound htbl q bq hbq).pre fun _ _ h => h.1)
  | .call none f args, B, h => by
      simp only [priceBE, Bind.bind, Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at h
      obtain ⟨bf, hbf, rfl⟩ := h
      exact Inv.costP_of_cost (cost_call (htbl f bf hbf) (fun _ _ _ _ h => by cases h))
  | .call (some (none, none)) f args, B, h => by
      simp only [priceBE, Bind.bind, Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at h
      obtain ⟨bf, hbf, rfl⟩ := h
      exact Inv.costP_of_cost (cost_call (htbl f bf hbf) (fun _ _ _ _ h => by cases h))
  | .call (some (some (.local, x), none)) f args, B, h => by
      simp only [priceBE] at h
      split at h
      · cases h
      · simp only [Bind.bind, Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at h
        obtain ⟨bf, hbf, rfl⟩ := h
        exact Inv.costP_of_cost (cost_call (htbl f bf hbf) (fun _ _ _ _ h => by cases h))
  | .decCall x sh f args k, B, h => by
      simp only [priceBE] at h
      split at h
      · cases h
      · rename_i hne
        have hfalse : (allowVar && x == nm "nbytes") = false := Bool.eq_false_iff.mpr hne
        simp only [Bind.bind, Option.bind_eq_some_iff] at h
        obtain ⟨bk, hbk, hrest⟩ := h
        have hkk := priceBE_sound htbl k bk hbk
        split at hrest
        · rename_i hbe
          simp only [Pure.pure, Option.some.injEq] at hrest
          subst hrest
          simp only [Bool.and_eq_true, beq_iff_eq, Bool.or_eq_true] at hbe
          obtain ⟨⟨rfl, hlen⟩, harg⟩ := hbe
          refine Band.costP_decCall u256_from_be_cost_32 ?_ (funSpec_true _)
            (fun s _ hP _ _ _ v st _ _ _ => hkk.pre fun t _ ht => by
              subst ht; exact nbPre_set hfalse (fun ha => hP ha))
          intro s _ hP vs hvs _
          match args, hlen with
          | [e0, e1], _ =>
            obtain ⟨v0, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
            obtain ⟨v1, r2, rfl, h1, hr2⟩ := evs_cons_inv hr1
            rw [evs_nil] at hr2; cases hr2
            simp only [List.getD, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.getD_some] at harg
            rcases harg with hc | ⟨ha, hv⟩
            · cases e1 with
              | const w =>
                have hw : ev s (.const w) = some (.val (.word w)) := rfl
                rw [hw] at h1; cases h1
                exact ⟨v0, w, rfl, Nat.le_of_ble_eq_true hc⟩
              | _ => simp [isConstLe32] at hc
            · cases e1 with
              | var vk y =>
                cases vk with
                | «local» =>
                  simp only [isVarNbytes, beq_iff_eq] at hv; subst hv
                  obtain ⟨N, hN, hle⟩ := hP ha
                  have hlv : ev s (.var .local (nm "nbytes")) = s.locals.lookup (nm "nbytes") := rfl
                  rw [hlv, hN] at h1; cases h1
                  exact ⟨v0, N, rfl, hle⟩
                | global => simp [isVarNbytes] at hv
              | _ => simp [isVarNbytes] at hv
        · simp only [Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at hrest
          obtain ⟨bf, hbf, rfl⟩ := hrest
          exact Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) (htbl f bf hbf))
            (fun _ _ _ _ _ _ => trivial) (funSpec_true _)
            (fun s _ hP _ _ _ v st _ _ _ => hkk.pre fun t _ ht => by
              subst ht; exact nbPre_set hfalse (fun ha => hP ha))
  | .call (some (some (.global, _), _)) _ _, _, h
  | .call (some (_, some _)) _ _, _, h
  | .while _ _, _, h | .extCall _ _ _ _ _, _, h | .primitive _ _ _, _, h
  | .break, _, h | .continue, _, h | .tick, _, h | .annot _ _, _, h
  | .shMemLoad _ _ _ _, _, h | .shMemStore _ _ _, _, h => by simp [priceBE] at h

private theorem opBE_cost {tbl : List (MlS × Nat)}
    (htbl : ∀ f B, tbl.lookup f = some B → CalleeCost σ guestCtx f B)
    {p : ShardPair} (hv : PairValid p)
    {B : Nat} (hp : priceBE false tbl p.2.2 = some B) :
    CalleeCost σ guestCtx p.1 B := by
  intro vs body callee rs hl
  obtain ⟨ret, hcode⟩ := hv
  rw [guestCtx_code] at hl
  obtain rfl := InitECandidate.Solver.Band.lookupCode_body hcode hl
  have h := priceBE_sound (σ := σ) (allowVar := false) htbl _ B hp
  exact Inv.cost_of_costP_true (h.pre fun _ _ _ ha => by cases ha)

/-! ## 4. Fast `u256_div`/`sdiv`/`smod`, `address_to_u256`, and all 15 zero-arg opcodes (`≤ 28.99B`) -/

private theorem divSeed_lookup_sound :
    ∀ f B, divSeed.1.lookup f = some B → CalleeCost σ guestCtx f B :=
  fun f B h => calleeCost_of_tbl (divSeed_sound (σ := σ)).1 h

local macro "chk_be_eq" : tactic =>
  `(tactic| (
    conv => lhs; arg 3; cbv
    decide +kernel))

local macro "chk_be_le" : tactic =>
  `(tactic| (
    conv => lhs; arg 3; cbv
    decide +kernel))

def bU256Div : Nat := 1001
def bU256Sdiv : Nat := 1007
def bU256Smod : Nat := 1006
def bAddrToU256 : Nat := 38

theorem u256_div_cost_fast : CalleeCost σ guestCtx (nm "u256_div") bU256Div :=
  opBE_cost divSeed_lookup_sound
    (declPair_valid (d := Guest.Software.guestFn_u256_div) (List.getElem_mem (l := Guest.Software.guestAst) (n := 70)
      (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩)
    (by chk_be_eq)

private def divTbl1 : List (MlS × Nat) := (nm "u256_div", bU256Div) :: divSeed.1

private theorem divTbl1_sound : ∀ f B, divTbl1.lookup f = some B → CalleeCost σ guestCtx f B := by
  intro f B h
  unfold divTbl1 at h
  simp only [List.lookup] at h
  by_cases hk : f == nm "u256_div"
  · simp only [hk, Option.some.injEq] at h; rw [eq_of_beq hk, ← h]; exact u256_div_cost_fast
  · simp only [hk] at h; exact divSeed_lookup_sound f B h

theorem u256_sdiv_cost_fast : CalleeCost σ guestCtx (nm "u256_sdiv") bU256Sdiv :=
  opBE_cost divTbl1_sound
    (declPair_valid (d := Guest.Software.guestFn_u256_sdiv) (List.getElem_mem (l := Guest.Software.guestAst) (n := 73)
      (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩)
    (by chk_be_eq)

theorem u256_smod_cost_fast : CalleeCost σ guestCtx (nm "u256_smod") bU256Smod :=
  opBE_cost divSeed_lookup_sound
    (declPair_valid (d := Guest.Software.guestFn_u256_smod) (List.getElem_mem (l := Guest.Software.guestAst) (n := 74)
      (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩)
    (by chk_be_eq)

theorem address_to_u256_cost_fast : CalleeCost σ guestCtx (nm "address_to_u256") bAddrToU256 :=
  opBE_cost divSeed_lookup_sound
    (declPair_valid (d := Guest.Software.guestFn_address_to_u256) (List.getElem_mem (l := Guest.Software.guestAst) (n := 445)
      (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩)
    (by chk_be_eq)

private def opTbl : List (MlS × Nat) :=
  (nm "u256_div", bU256Div) ::
  (nm "u256_sdiv", bU256Sdiv) ::
  (nm "u256_smod", bU256Smod) ::
  (nm "address_to_u256", bAddrToU256) :: divSeed.1

private theorem opTbl_sound : ∀ f B, opTbl.lookup f = some B → CalleeCost σ guestCtx f B := by
  intro f B h
  unfold opTbl at h
  simp only [List.lookup] at h
  by_cases h1 : f == nm "u256_div"
  · simp only [h1, Option.some.injEq] at h; rw [eq_of_beq h1, ← h]; exact u256_div_cost_fast
  · simp only [h1] at h
    by_cases h2 : f == nm "u256_sdiv"
    · simp only [h2, Option.some.injEq] at h; rw [eq_of_beq h2, ← h]; exact u256_sdiv_cost_fast
    · simp only [h2] at h
      by_cases h3 : f == nm "u256_smod"
      · simp only [h3, Option.some.injEq] at h; rw [eq_of_beq h3, ← h]; exact u256_smod_cost_fast
      · simp only [h3] at h
        by_cases h4 : f == nm "address_to_u256"
        · simp only [h4, Option.some.injEq] at h; rw [eq_of_beq h4, ← h]; exact address_to_u256_cost_fast
        · simp only [h4] at h; exact divSeed_lookup_sound f B h

private def priceLe (allowVar : Bool) (tbl : List (MlS × Nat)) (p : ProgHOL 64) (cap : Nat) : Bool :=
  match priceBE allowVar tbl p with
  | some b => Nat.ble b cap
  | none => false

private theorem opBE_le {p : ShardPair} (hv : PairValid p) (cap : Nat)
    (h : priceLe false opTbl p.2.2 cap = true) :
    CalleeCost σ guestCtx p.1 cap := by
  unfold priceLe at h
  cases hp : priceBE false opTbl p.2.2 with
  | none => rw [hp] at h; cases h
  | some b =>
    rw [hp] at h
    exact (opBE_cost opTbl_sound hv hp).mono' (Nat.le_of_ble_eq_true h)

def bOpBeCap : Nat := 28991029400

theorem op_div_cost_fast : CalleeCost σ guestCtx (nm "op_div") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_div) (List.getElem_mem (l := Guest.Software.guestAst) (n := 478)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_sdiv_cost_fast : CalleeCost σ guestCtx (nm "op_sdiv") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_sdiv) (List.getElem_mem (l := Guest.Software.guestAst) (n := 479)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_mod_cost_fast : CalleeCost σ guestCtx (nm "op_mod") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_mod) (List.getElem_mem (l := Guest.Software.guestAst) (n := 480)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_smod_cost_fast : CalleeCost σ guestCtx (nm "op_smod") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_smod) (List.getElem_mem (l := Guest.Software.guestAst) (n := 481)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_addmod_cost_fast : CalleeCost σ guestCtx (nm "op_addmod") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_addmod) (List.getElem_mem (l := Guest.Software.guestAst) (n := 482)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_mulmod_cost_fast : CalleeCost σ guestCtx (nm "op_mulmod") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_mulmod) (List.getElem_mem (l := Guest.Software.guestAst) (n := 483)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_address_cost_fast : CalleeCost σ guestCtx (nm "op_address") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_address) (List.getElem_mem (l := Guest.Software.guestAst) (n := 531)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_origin_cost_fast : CalleeCost σ guestCtx (nm "op_origin") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_origin) (List.getElem_mem (l := Guest.Software.guestAst) (n := 533)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_caller_cost_fast : CalleeCost σ guestCtx (nm "op_caller") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_caller) (List.getElem_mem (l := Guest.Software.guestAst) (n := 534)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_coinbase_cost_fast : CalleeCost σ guestCtx (nm "op_coinbase") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_coinbase) (List.getElem_mem (l := Guest.Software.guestAst) (n := 555)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_prevrandao_cost_fast : CalleeCost σ guestCtx (nm "op_prevrandao") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_prevrandao) (List.getElem_mem (l := Guest.Software.guestAst) (n := 560)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_blobhash_cost_fast : CalleeCost σ guestCtx (nm "op_blobhash") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_blobhash) (List.getElem_mem (l := Guest.Software.guestAst) (n := 552)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_blockhash_cost_fast : CalleeCost σ guestCtx (nm "op_blockhash") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_blockhash) (List.getElem_mem (l := Guest.Software.guestAst) (n := 554)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_mload_cost_fast : CalleeCost σ guestCtx (nm "op_mload") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_mload) (List.getElem_mem (l := Guest.Software.guestAst) (n := 510)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)
theorem op_calldataload_cost_fast : CalleeCost σ guestCtx (nm "op_calldataload") bOpBeCap :=
  opBE_le (declPair_valid (d := Guest.Software.guestFn_op_calldataload) (List.getElem_mem (l := Guest.Software.guestAst) (n := 536)
    (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩) bOpBeCap (by chk_be_le)

/-- Combined unconditional fast bound (`≤ 28.99B`) for all 15 zero-arg div/mod & `u256_from_be` opcodes! -/
def fast15Names : List MlS :=
  [nm "op_div", nm "op_sdiv", nm "op_mod", nm "op_smod", nm "op_addmod", nm "op_mulmod",
   nm "op_address", nm "op_origin", nm "op_caller", nm "op_coinbase", nm "op_prevrandao",
   nm "op_blobhash", nm "op_blockhash", nm "op_mload", nm "op_calldataload"]

theorem fast15_cost {f : MlS} (hf : f ∈ fast15Names) :
    CalleeCost σ guestCtx f bOpBeCap := by
  simp only [fast15Names, List.mem_cons, List.not_mem_nil, or_false] at hf
  rcases hf with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact op_div_cost_fast
  · exact op_sdiv_cost_fast
  · exact op_mod_cost_fast
  · exact op_smod_cost_fast
  · exact op_addmod_cost_fast
  · exact op_mulmod_cost_fast
  · exact op_address_cost_fast
  · exact op_origin_cost_fast
  · exact op_caller_cost_fast
  · exact op_coinbase_cost_fast
  · exact op_prevrandao_cost_fast
  · exact op_blobhash_cost_fast
  · exact op_blockhash_cost_fast
  · exact op_mload_cost_fast
  · exact op_calldataload_cost_fast

/-! ## 5. `op_push(nbytes)` for `nbytes.toNat ≤ 32` (`≤ 28.99B`) -/

def PushPre32 (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs = [.val (.word N)] ∧ N.toNat ≤ 32

theorem op_push_cost_32 :
    Inv.CalleeCostP σ guestCtx (nm "op_push") PushPre32 bOpBeCap := by
  intro vs body callee rs hl
  obtain ⟨ret, hcode⟩ := declPair_valid (d := Guest.Software.guestFn_op_push)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 514) (by have := GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩
  have hparams : (declPair Guest.Software.guestFn_op_push).2.1 = [(nm "nbytes", .one)] := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hparams] at hcode
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hA⟩ := lookupCode_one hcode hl
  have hp : priceLe true opTbl (declPair Guest.Software.guestFn_op_push).2.2 bOpBeCap = true := by
    chk_be_le
  unfold priceLe at hp
  cases hpe : priceBE true opTbl (declPair Guest.Software.guestFn_op_push).2.2 with
  | none => rw [hpe] at hp; cases hp
  | some b =>
    rw [hpe] at hp
    have h := priceBE_sound (σ := σ) (allowVar := true) opTbl_sound _ b hpe
    refine (h.mono (Nat.le_of_ble_eq_true hp)).pre ?_
    rintro s _ ⟨hloc, N, hvs, hle⟩ _
    simp only [List.cons.injEq, and_true] at hvs
    subst hvs
    exact ⟨N, by rw [hloc]; exact hA, hle⟩

#eval ("bU256FromBe32", bU256FromBe32)
#eval ("bOpBeCap", bOpBeCap)

end InitECandidate.Solver.M6.OpsDivBeFast

#print axioms InitECandidate.Solver.M6.OpsDivBeFast.u256_from_be_cost_32
#print axioms InitECandidate.Solver.M6.OpsDivBeFast.fast15_cost
#print axioms InitECandidate.Solver.M6.OpsDivBeFast.op_push_cost_32
