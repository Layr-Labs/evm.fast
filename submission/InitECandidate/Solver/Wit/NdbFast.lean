import InitECandidate.Solver.Walk.WalkS2
import InitECandidate.Solver.Spec.Mpt.Leaves.Nodedb
import InitECandidate.Solver.Copy.MemeqTiny
import InitECandidate.Solver.Band.Dec

/-!
# Fast `nodedb_lookup` under `NdbW db H M` (`279` ticks!)

Under `NdbW db H s.memory`, the header has `KEYLEN = 32` (`KB = 256`), every reachable nonzero node
`n ∈ S` satisfies `KIND(n) ≤ 256`, and every internal node (`KIND ≠ KB`) strictly increases `KIND`
on both children (`KIND(n) < KIND(LEFT(n))`, `KIND(n) < KIND(RIGHT(n))`).

Therefore:
- `htab_find_leaf` under `NdbW` decreases `μ = 256 - KIND(n)` on every iteration: **`257` ticks**
  (down from `251,658,241`, a **`979,215×` drop**!).
- `htab_get` under `NdbW` passes `klen = 32` to `memeq`, which costs `Copy.Tiny.tinyCopy 32 = 19`
  ticks (`Copy.Tiny.memeq_tiny`): `1 + 257 + (1 + 19 + 0) = 278` ticks!
- `nodedb_lookup` under `NdbW`: `1 + 278 = 279` ticks (down from `9,915,334,673`, a
  **`35,538,834×` drop**!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wit.NdbFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (heapBase heapEnd)
open InitECandidate.Solver.Spec.Mpt.Leaves (NdbW InH nodeA code_htab_get hgBody hgTail code_nodedb_lookup nlBody)

variable {σ : Type}

def walkK_hspan : Nat := heapEnd - heapBase

/-- Pigeonhole closure on `[heapBase, heapEnd)` for stride-32 node addresses. -/
theorem walk_closure_hspan (P : BitVec 64 → Prop) (G : BitVec 64 → BitVec 64)
    (v N : BitVec 64)
    (hP : ∀ u, P u → InH heapEnd (N + u * BitVec.ofNat 64 32 + BitVec.ofNat 64 24))
    (h : ∀ k ≤ walkK_hspan, P (iterG G k v)) :
    P (iterG G (walkK_hspan + 1) v) := by
  let lo : BitVec 64 := BitVec.ofNat 64 heapBase
  have hoff : ∀ u, P u → (N + u * BitVec.ofNat 64 32 + BitVec.ofNat 64 24 - lo).toNat < walkK_hspan := by
    intro u hu
    obtain ⟨h1, h2⟩ := hP u hu
    have hlo_eq : lo.toNat = heapBase := by decide
    have hle : lo ≤ N + u * BitVec.ofNat 64 32 + BitVec.ofNat 64 24 := by
      rw [BitVec.le_def, hlo_eq]; exact h1
    rw [BitVec.toNat_sub_of_le hle, hlo_eq]
    unfold walkK_hspan; omega
  let f : BitVec 64 → Nat := fun u =>
    (N + u * BitVec.ofNat 64 32 + BitVec.ofNat 64 24 - lo).toNat / 32 * 32 + u.toNat / 2 ^ 59
  have hf : ∀ u, P u → f u < walkK_hspan := by
    intro u hu
    have h1 := hoff u hu
    have h2 : u.toNat / 2 ^ 59 < 32 := by have := u.isLt; omega
    have hdiv : walkK_hspan % 32 = 0 := by unfold walkK_hspan; decide
    simp only [f]
    omega
  obtain ⟨a, b, hab, hb, he⟩ := pigeon_nat walkK_hspan
    (fun k => if k ≤ walkK_hspan then f (iterG G k v) else 0)
    (fun k => by
      by_cases hk : k ≤ walkK_hspan
      · simp only [hk, if_true]; exact hf _ (h k hk)
      · simp only [hk, if_false]; unfold walkK_hspan; decide)
  simp only [show a ≤ walkK_hspan by omega, hb, if_true] at he
  have hlt35 : walkK_hspan < 2 ^ 35 + 17 := by unfold walkK_hspan; decide
  have he' : iterG G a v = iterG G b v :=
    walk_key_inj2 (lo := lo) (N := N) (off := BitVec.ofNat 64 24)
      (by have h1 := hoff _ (h a (by omega)); exact Nat.lt_trans h1 hlt35)
      (by have h1 := hoff _ (h b hb); exact Nat.lt_trans h1 hlt35) he
  have hK : walkK_hspan + 1 = (walkK_hspan + 1 - b) + b := by omega
  have e1 : iterG G ((walkK_hspan + 1 - b) + b) v = iterG G ((walkK_hspan + 1 - b) + a) v := by
    rw [iterG_add, iterG_add, he']
  rw [hK, e1]
  exact h _ (by omega)

/-- Pure one-step transition of `htab_find_leaf`. -/
noncomputable def flStep (M : MemSafe.Mem) (d : BitVec 64 → Prop) (be : Bool) (T key u : BitVec 64) :
    Option (BitVec 64) :=
  if u = 0 then none
  else if Inv.KIND M T u = Inv.KB M T then none
  else match Inv.kbit M d be key (Inv.KIND M T u) with
  | some true => some (Inv.LEFT M T u)
  | some false => some (Inv.RIGHT M T u)
  | none => none

/-- Loop invariant for `htab_find_leaf` under `NdbW`. -/
def NdbLoopInv (M : MemSafe.Mem) (d : BitVec 64 → Prop) (be : Bool) (T key : BitVec 64)
    (S : BitVec 64 → Prop) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.memory = M ∧ s.memaddrs = d ∧ s.be = be ∧
  s.locals.lookup (nm "keybits") = some (.val (.word (Inv.KB M T))) ∧
  s.locals.lookup (nm "nodes") = some (.val (.word (Inv.hdr M T 40))) ∧
  s.locals.lookup (nm "key") = some (.val (.word key)) ∧
  ∃ nv, s.locals.lookup (nm "n") = some (.val (.word nv)) ∧ S nv

/-- `findLoopBody` has cost `0` (no calls). -/
private theorem findLoopBody_cost0 : Cost σ guestCtx Inv.findLoopBody 0 := by
  unfold Inv.findLoopBody
  exact (cost_dec (cost_seq (cost_ite cost_break cost_skip)
    (cost_ite (cost_assign _ _ _) (cost_assign _ _ _)))).mono (by omega)

/-- One body execution of `findLoopBody` from `NdbLoopInv`:
- never returns `continue` or `returned`;
- if it returns `none`, then `flStep = some u'`, `t` has `NdbLoopInv` with `n = u'`, and `S u'` holds;
- if it returns `break`, then `KIND = KB`, so `flStep = none`. -/
private theorem findLoopBody_step {M : MemSafe.Mem} {d : BitVec 64 → Prop} {be : Bool}
    {T key : BitVec 64} {S : BitVec 64 → Prop}
    (hcl : ∀ n, S n → n ≠ 0 → Inv.KIND M T n ≠ Inv.KB M T → S (Inv.LEFT M T n) ∧ S (Inv.RIGHT M T n))
    {s : PanSemStateFiniteExact 64 σ} {nv : BitVec 64}
    (hI : NdbLoopInv M d be T key S s) (hn : s.locals.lookup (nm "n") = some (.val (.word nv)))
    (hn0 : nv ≠ 0) :
    let res := evaluateHOLFiniteState s Inv.findLoopBody
    (res.1 = none → ∃ u', flStep M d be T key nv = some u' ∧
      NdbLoopInv M d be T key S res.2 ∧ res.2.locals.lookup (nm "n") = some (.val (.word u'))) ∧
    (res.1 = some .break → flStep M d be T key nv = none) ∧
    (res.1 ≠ some .continue) ∧
    (∀ v, res.1 ≠ some (.returned v)) ∧
    (∀ e ev', res.1 ≠ some (.exception e ev')) ∧
    (∀ ef, res.1 ≠ some (.finalFfi ef)) := by
  obtain ⟨hm, hd, hbe, hkb, hN, hk, nv', hn', hSnv⟩ := hI
  rw [hn] at hn'; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hn'; subst hn'
  have hload : ∀ (u : PanSemStateFiniteExact 64 σ) (off : Nat) (v : ValueHOL 64),
      u.memory = M → u.locals.lookup (nm "nodes") = some (.val (.word (Inv.hdr M T 40))) →
      u.locals.lookup (nm "n") = some (.val (.word nv)) →
      ev u (.load .one (Inv.nodeAddr off)) = some v →
      v = .val (.word (Inv.nodeF M T nv off)) := by
    intro u off v hum huN hun hv
    obtain ⟨w, hw, -, rfl⟩ := ev_load_one hv
    rw [Inv.ev_nodeAddr off huN hun] at hw; cases hw
    rw [hum, Inv.mem_word M]; rfl
  dsimp only
  unfold Inv.findLoopBody
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "b") _ _ _)]
  dsimp only [evalHOLFinite]
  cases hvb : @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) (.load .one (Inv.nodeAddr 24)) with
  | none => simp
  | some vb =>
    have hvb' : vb = .val (.word (Inv.KIND M T nv)) := hload s 24 vb hm hN hn hvb
    subst hvb'
    simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte]
    set u1 := setVarHOLFinite (nm "b") (.val (.word (Inv.KIND M T nv))) s
    have hu1_n : u1.locals.lookup (nm "n") = some (.val (.word nv)) := by rw [lk_set_ne _ _ (by decide)]; exact hn
    have hu1_b : u1.locals.lookup (nm "b") = some (.val (.word (Inv.KIND M T nv))) := lk_set_self _ _ _
    have hu1_k : u1.locals.lookup (nm "key") = some (.val (.word key)) := by rw [lk_set_ne _ _ (by decide)]; exact hk
    have hu1_kb : u1.locals.lookup (nm "keybits") = some (.val (.word (Inv.KB M T))) := by rw [lk_set_ne _ _ (by decide)]; exact hkb
    have hu1_N : u1.locals.lookup (nm "nodes") = some (.val (.word (Inv.hdr M T 40))) := by rw [lk_set_ne _ _ (by decide)]; exact hN
    rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.seq (.ite _ .break .skip) _)]
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.ite (.cmp .equal (lv (nm "b")) (lv (nm "keybits"))) .break .skip)]
    dsimp only [evalHOLFinite]
    have hcmp : @evalHOLExact 64 σ _ u1.toExact (fun a => Classical.propDecidable (u1.memaddrs a))
        (.cmp .equal (lv (nm "b")) (lv (nm "keybits"))) =
        some (.val (.word (if wordCmpHOL .equal (Inv.KIND M T nv) (Inv.KB M T) then 1 else 0))) :=
      ev_cmp (ev_lw hu1_b) (ev_lw hu1_kb)
    rw [hcmp]
    by_cases hkind : Inv.KIND M T nv = Inv.KB M T
    · have ht : wordCmpHOL .equal (Inv.KIND M T nv) (Inv.KB M T) = true := by simp [wordCmpHOL, hkind]
      rw [ht]; simp only [↓reduceIte, show (1 : BitVec 64) ≠ 0 by decide]
      rw [evaluateHOLFiniteState_eq_evaluate_def u1 .break]
      dsimp only
      exact ⟨(fun h => by cases h), (fun _ => by unfold flStep; rw [if_neg hn0, if_pos hkind]),
        (fun h => by cases h), (fun _ h => by cases h), (fun _ _ h => by cases h), (fun _ h => by cases h)⟩
    · have hf : wordCmpHOL .equal (Inv.KIND M T nv) (Inv.KB M T) = false := by
        simp [wordCmpHOL, beq_false_of_ne hkind]
      rw [hf]; simp only [Bool.false_eq_true, ↓reduceIte, evaluateHOLFiniteState_skip]
      rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.ite Inv.bitZero _ _)]
      dsimp only [evalHOLFinite]
      cases hbz : @evalHOLExact 64 σ _ u1.toExact (fun a => Classical.propDecidable (u1.memaddrs a)) Inv.bitZero with
      | none => simp
      | some vbz =>
        cases vbz with
        | rStruct _ | nStruct _ _ => simp
        | val vlab =>
          cases vlab with
          | word w =>
            dsimp only
            by_cases hw : w = 0
            · subst hw
              simp only [↓reduceIte]
              have hkb_f := (Inv.bitZero_inv hu1_k hu1_b hbz).2 rfl
              have hkb_f' : Inv.kbit M d be key (Inv.KIND M T nv) = some false := by
                have e1 : u1.memory = M := hm
                have e2 : u1.memaddrs = d := hd
                have e3 : u1.be = be := hbe
                rw [e1, e2, e3] at hkb_f; exact hkb_f
              rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.assign .local (nm "n") (.load .one (Inv.nodeAddr 16)))]
              dsimp only [evalHOLFinite]
              cases hvl : @evalHOLExact 64 σ _ u1.toExact (fun a => Classical.propDecidable (u1.memaddrs a)) (.load .one (Inv.nodeAddr 16)) with
              | none => simp
              | some vl =>
                have hvl' : vl = .val (.word (Inv.RIGHT M T nv)) := hload u1 16 vl hm hu1_N hu1_n hvl
                subst hvl'
                dsimp only
                by_cases hvis : u1.isValidValueHOLFinite .local (nm "n") (.val (.word (Inv.RIGHT M T nv))) = true
                · rw [if_pos hvis]; dsimp only [setKvarHOLFinite]
                  refine ⟨(fun _ => ⟨Inv.RIGHT M T nv, ?_, ?_, ?_⟩), (fun h => by cases h),
                    (by simp), (fun _ => by simp), (fun _ _ => by simp), (fun _ => by simp)⟩
                  · unfold flStep; rw [if_neg hn0, if_neg hkind, hkb_f']
                  · refine ⟨hm, hd, hbe, ?_, ?_, ?_, Inv.RIGHT M T nv, ?_, (hcl nv hSnv hn0 hkind).2⟩
                    · rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu1_kb
                    · rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu1_N
                    · rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu1_k
                    · rw [lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _
                  · rw [lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _
                · rw [if_neg hvis]; dsimp only
                  exact ⟨(fun h => by cases h), (fun h => by cases h), (fun h => by cases h),
                    (fun _ h => by cases h), (fun _ _ h => by cases h), (fun _ h => by cases h)⟩
            · simp only [hw, ↓reduceIte]
              have hkb_t := (Inv.bitZero_inv hu1_k hu1_b hbz).1 hw
              have hkb_t' : Inv.kbit M d be key (Inv.KIND M T nv) = some true := by
                have e1 : u1.memory = M := hm
                have e2 : u1.memaddrs = d := hd
                have e3 : u1.be = be := hbe
                rw [e1, e2, e3] at hkb_t; exact hkb_t
              rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.assign .local (nm "n") (.load .one (Inv.nodeAddr 8)))]
              dsimp only [evalHOLFinite]
              cases hvl : @evalHOLExact 64 σ _ u1.toExact (fun a => Classical.propDecidable (u1.memaddrs a)) (.load .one (Inv.nodeAddr 8)) with
              | none => simp
              | some vl =>
                have hvl' : vl = .val (.word (Inv.LEFT M T nv)) := hload u1 8 vl hm hu1_N hu1_n hvl
                subst hvl'
                dsimp only
                by_cases hvis : u1.isValidValueHOLFinite .local (nm "n") (.val (.word (Inv.LEFT M T nv))) = true
                · rw [if_pos hvis]; dsimp only [setKvarHOLFinite]
                  refine ⟨(fun _ => ⟨Inv.LEFT M T nv, ?_, ?_, ?_⟩), (fun h => by cases h),
                    (by simp), (fun _ => by simp), (fun _ _ => by simp), (fun _ => by simp)⟩
                  · unfold flStep; rw [if_neg hn0, if_neg hkind, hkb_t']
                  · refine ⟨hm, hd, hbe, ?_, ?_, ?_, Inv.LEFT M T nv, ?_, (hcl nv hSnv hn0 hkind).1⟩
                    · rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu1_kb
                    · rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu1_N
                    · rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu1_k
                    · rw [lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _
                  · rw [lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _
                · rw [if_neg hvis]; dsimp only
                  exact ⟨(fun h => by cases h), (fun h => by cases h), (fun h => by cases h),
                    (fun _ h => by cases h), (fun _ _ h => by cases h), (fun _ h => by cases h)⟩

/-- `htab_find_leaf` loop bound under `NdbW`: strictly increasing `KIND ≤ 256`, so at most `257` ticks! -/
theorem findLoop_ndbW {M : MemSafe.Mem} {d : BitVec 64 → Prop} {be : Bool} {T key : BitVec 64}
    (hkl : Inv.hdr M T 0 = BitVec.ofNat 64 32) {S : BitVec 64 → Prop}
    (hS : ∀ n, S n → n ≠ 0 →
      (Inv.KIND M T n).toNat ≤ (Inv.KB M T).toNat ∧
      (Inv.KIND M T n ≠ Inv.KB M T → S (Inv.LEFT M T n) ∧ S (Inv.RIGHT M T n) ∧
        Inv.LEFT M T n ≠ 0 ∧ Inv.RIGHT M T n ≠ 0 ∧
        (Inv.KIND M T n).toNat < (Inv.KIND M T (Inv.LEFT M T n)).toNat ∧
        (Inv.KIND M T n).toNat < (Inv.KIND M T (Inv.RIGHT M T n)).toNat)) :
    Inv.CostP σ guestCtx (NdbLoopInv M d be T key S) (.while Inv.findCond Inv.findLoopBody)
      ((256 + 1) * (0 + 1)) := by
  have hKB256 : (Inv.KB M T).toNat = 256 := by unfold Inv.KB; rw [hkl]; decide
  have hcl : ∀ n, S n → n ≠ 0 → Inv.KIND M T n ≠ Inv.KB M T → S (Inv.LEFT M T n) ∧ S (Inv.RIGHT M T n) :=
    fun n hn hn0 hk => let h := (hS n hn hn0).2 hk; ⟨h.1, h.2.1⟩
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup (nm "n") with
    | some (.val (.word nv)) => 256 - (Inv.KIND M T nv).toNat
    | _ => 0
  have hstep : ∀ s : PanSemStateFiniteExact 64 σ,
      NdbLoopInv M d be T key S s → CondTrue s Inv.findCond → Completes s Inv.findLoopBody →
      NdbLoopInv M d be T key S (evaluateHOLFiniteState s Inv.findLoopBody).2 ∧
      μ (evaluateHOLFiniteState s Inv.findLoopBody).2 < μ s := by
    intro s hI hc hexit
    have hIcopy := hI
    obtain ⟨-, -, -, -, -, -, nv, hnv, hSnv⟩ := hIcopy
    have hnv0 : nv ≠ 0 := by
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hnv] at hx; cases hx
      rw [ev_cw] at hy; cases hy
      intro h; subst h; simp [wordCmpHOL] at hxy
    obtain ⟨hnone, -, hnc, -, -, -⟩ := findLoopBody_step hcl hI hnv hnv0
    have hres : (evaluateHOLFiniteState s Inv.findLoopBody).1 = none := by
      rcases hexit with h | h
      · exact h
      · exact absurd h hnc
    obtain ⟨u', hu', hI', hnu'⟩ := hnone hres
    refine ⟨hI', ?_⟩
    simp only [μ, hnv, hnu']
    unfold flStep at hu'
    rw [if_neg hnv0] at hu'
    by_cases hk : Inv.KIND M T nv = Inv.KB M T
    · rw [if_pos hk] at hu'; cases hu'
    rw [if_neg hk] at hu'
    obtain ⟨hSL, hSR, hL0, hR0, hltL, hltR⟩ := (hS nv hSnv hnv0).2 hk
    cases hkb : Inv.kbit M d be key (Inv.KIND M T nv) with
    | none => rw [hkb] at hu'; cases hu'
    | some b =>
      rw [hkb] at hu'
      cases b
      · simp only [Option.some.injEq] at hu'; subst hu'
        have hkle := (hS _ hSR hR0).1; omega
      · simp only [Option.some.injEq] at hu'; subst hu'
        have hkle := (hS _ hSL hL0).1; omega
  refine Inv.costP_while μ 256 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost findLoopBody_cost0) ?_ ?_ ?_
  · intro s _ ⟨hI, hc⟩ _ hexit; exact (hstep s hI hc hexit).1
  · intro s _ _ _; dsimp only [μ]; split <;> omega
  · intro k s _ ⟨hI, hc, hk⟩ _ hexit; subst hk; exact (hstep s hI hc hexit).2

/-- `htab_find_leaf(db, key)` under `NdbW db H s.memory`: `257` ticks! -/
def bFindLeafNdb : Nat := (256 + 1) * (0 + 1)

def NdbPre (H : Nat) (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ db key : BitVec 64, vs = [.val (.word db), .val (.word key)] ∧ NdbW db H s.memory

theorem findLeaf_callee_ndbW {H : Nat} (_hH : H ≤ heapEnd) :
    Inv.CalleeCostP σ guestCtx (nm "htab_find_leaf") (NdbPre H) bFindLeafNdb := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two Inv.code_htab_find_leaf (by decide) hl
  unfold Inv.findBody bFindLeafNdb
  refine Inv.costP_dec fun s _ ⟨hloc, db, key, hvs, hW⟩ v1 hv1 _ => ?_
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hT : s.locals.lookup (nm "t") = some (.val (.word db)) := by rw [hloc]; exact hA
  have hk : s.locals.lookup (nm "key") = some (.val (.word key)) := by rw [hloc]; exact hB
  obtain ⟨x0, e8, hx0, he8, hv1e⟩ := Inv.ev_mul2_inv hv1
  have hm0 : s.memory (db + BitVec.ofNat 64 0) = .word x0 := by
    have := Inv.ev_tLoad_inv hT hx0
    simp only [ValueHOL.val.injEq] at this
    exact this.symm
  rw [ev_cw] at he8; cases he8; subst hv1e
  refine Inv.costP_dec fun u1 _ hu1 v2 hv2 _ => ?_
  subst hu1
  have hT1 : (setVarHOLFinite (nm "keybits") (.val (.word (x0 * BitVec.ofNat 64 8))) s).locals.lookup (nm "t") =
      some (.val (.word db)) := by rw [lk_set_ne _ _ (by decide)]; exact hT
  have hv2' := Inv.ev_tLoad_inv hT1 hv2
  subst hv2'
  refine Inv.costP_dec fun u2 _ hu2 v3 hv3 _ => ?_
  subst hu2
  have hT2 : (setVarHOLFinite (nm "nodes") (.val (s.memory (db + BitVec.ofNat 64 40)))
      (setVarHOLFinite (nm "keybits") (.val (.word (x0 * BitVec.ofNat 64 8))) s)).locals.lookup (nm "t") =
      some (.val (.word db)) := by rw [lk_set_ne _ _ (by decide)]; exact hT1
  have hv3' := Inv.ev_tLoad_inv hT2 hv3
  subst hv3'
  obtain ⟨-, -, -, hkl, S, hroot, hS⟩ := hW
  refine Inv.costP_seq (Bb := 0) (R := fun _ => True)
    (Inv.CostP.pre (findLoop_ndbW hkl (M := s.memory) (d := s.memaddrs) (be := s.be) (T := db) (key := key)
      (S := S) (fun n hn hn0 => let h := hS n hn hn0; ⟨h.2.2.1, fun hk' => (h.2.2.2.2 hk').2⟩)) ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  rintro u _ rfl
  refine ⟨rfl, rfl, rfl, ?_, ?_, ?_, Inv.hdr s.memory db 56, ?_, hroot⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
    unfold Inv.KB Inv.hdr; rw [Inv.rd_of hm0]
  · rw [lk_set_ne _ _ (by decide), lk_set_self]
    exact congrArg (Option.some ∘ ValueHOL.val) (Inv.mem_word s.memory _)
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hk
  · rw [lk_set_self]
    exact congrArg (Option.some ∘ ValueHOL.val) (Inv.mem_word s.memory _)

/-- `htab_get(db, key)` under `NdbW db H s.memory`: `1 + 257 + (1 + 19 + 0) = 278` ticks! -/
def bHtabGetNdb : Nat := 1 + bFindLeafNdb + (1 + Copy.Tiny.tinyCopy 32 + 0)

theorem htabGet_callee_ndbW {H : Nat} (hH : H ≤ heapEnd) :
    Inv.CalleeCostP σ guestCtx (nm "htab_get") (NdbPre H) bHtabGetNdb := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_htab_get (by decide) hl
  unfold hgBody bHtabGetNdb
  refine Band.costP_decCall (findLeaf_callee_ndbW hH) ?_
    (Spec.Mpt.Leaves.ndb_mw guestCtx_code Spec.Mpt.Leaves.find_leaf_mem) ?_
  · rintro s _ ⟨hloc, db, key, hvs, hW⟩ vs' hvs' _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    rw [evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (by rw [ev_lv, hloc]; exact hB) evs_nil)] at hvs'
    cases hvs'
    exact ⟨db, key, rfl, hW⟩
  · rintro s _ ⟨hloc, db, key, hvs, hW⟩ vs' _ _ v st hmem _ _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    have hkl : Inv.hdr s.memory db 0 = BitVec.ofNat 64 32 := hW.2.2.2.1
    have ht0 : s.locals.lookup (nm "t") = some (.val (.word db)) := by rw [hloc]; exact hA
    have hmem1 : (setVarHOLFinite (nm "leaf") v { st with locals := s.locals }).memory = s.memory := hmem
    have ht1 : (setVarHOLFinite (nm "leaf") v { st with locals := s.locals }).locals.lookup (nm "t") =
        some (.val (.word db)) := by
      show (setVarHOLFinite _ _ _).locals.lookup _ = _
      rw [lk_set_ne _ _ (by decide)]; exact ht0
    refine Inv.CostP.pre
      (P := fun t => t.locals.lookup (nm "t") = some (.val (.word db)) ∧ Inv.hdr t.memory db 0 = BitVec.ofNat 64 32)
      ?_ (by rintro t _ rfl; exact ⟨ht1, by rw [hmem1]; exact hkl⟩)
    refine (Inv.costP_seq
      (R := fun t => t.locals.lookup (nm "t") = some (.val (.word db)) ∧ Inv.hdr t.memory db 0 = BitVec.ofNat 64 32)
      (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
      (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)) ?_).mono
      (by show max 0 0 + (1 + Copy.Tiny.tinyCopy 32 + 0) ≤ 1 + Copy.Tiny.tinyCopy 32 + 0; omega)
    refine Inv.costP_dec fun u1 _ ⟨hu1t, hu1kl⟩ vk hvk _ => ?_
    have hvk' := Inv.ev_tLoad_inv hu1t hvk
    have hmw : u1.memory (db + BitVec.ofNat 64 0) = .word (BitVec.ofNat 64 32) := by
      rw [Inv.mem_word u1.memory]; exact congrArg HolWordLab.word hu1kl
    rw [hmw] at hvk'; subst hvk'
    refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "klen") = some (.val (.word (BitVec.ofNat 64 32))))
      ?_ (by rintro t _ rfl; exact lk_set_self _ _ _)
    refine Inv.costP_dec fun u2 _ hu2 _ _ _ =>
      Inv.CostP.pre (P := fun t => t.locals.lookup (nm "klen") = some (.val (.word (BitVec.ofNat 64 32))))
        ?_ (by rintro t _ rfl; rw [lk_set_ne _ _ (by decide)]; exact hu2)
    refine Inv.costP_dec fun u3 _ hu3 _ _ _ =>
      Inv.CostP.pre (P := fun t => t.locals.lookup (nm "klen") = some (.val (.word (BitVec.ofNat 64 32))))
        ?_ (by rintro t _ rfl; rw [lk_set_ne _ _ (by decide)]; exact hu3)
    have hTail : Cost σ guestCtx hgTail 0 := by
      unfold hgTail
      exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_return _)).mono (by omega)
    refine Band.costP_decCall (Copy.Tiny.memeq_tiny (M := 32) (by decide)) ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost hTail)
    intro u _ huklen avs havs _
    obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv havs
    obtain ⟨v1, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨v2, r3, rfl, h3, _⟩ := evs_cons_inv h2
    rw [ev_lv, huklen] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

/-- `nodedb_lookup(db, hash)` under `NdbW db H s.memory`: `279` ticks! -/
def bNdbLookupFast : Nat := 1 + bHtabGetNdb + 0

theorem nodedb_lookup_callee_ndbW {H : Nat} (hH : H ≤ heapEnd) :
    Inv.CalleeCostP σ guestCtx (nm "nodedb_lookup") (NdbPre H) bNdbLookupFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_nodedb_lookup (by decide) hl
  unfold nlBody bNdbLookupFast
  refine Band.costP_decCall (htabGet_callee_ndbW hH) ?_ (funSpec_true _) ?_
  · rintro s _ ⟨hloc, db, key, hvs, hW⟩ vs' hvs' _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    rw [evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (by rw [ev_lv, hloc]; exact hB) evs_nil)] at hvs'
    cases hvs'
    exact ⟨db, key, rfl, hW⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact (Inv.costP_of_cost (cost_seq (cost_ite (cost_return _) cost_skip) (cost_return _))).mono (by omega)

#eval ("bFindLeafNdb", bFindLeafNdb)
#eval ("bHtabGetNdb", bHtabGetNdb)
#eval ("bNdbLookupFast", bNdbLookupFast)

end InitECandidate.Solver.Wit.NdbFast

#print axioms InitECandidate.Solver.Wit.NdbFast.nodedb_lookup_callee_ndbW
