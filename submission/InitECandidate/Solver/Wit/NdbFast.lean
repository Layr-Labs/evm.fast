import InitECandidate.Solver.Walk.WalkS2
import InitECandidate.Solver.Spec.Mpt.Leaves.Nodedb
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Band.Dec

/-!
# Fast `nodedb_lookup` under `NdbW db H M` (`H ≤ heapEnd`)

Under `NdbW db H s.memory` with `H ≤ heapEnd`, every reachable nonzero node `n ∈ S` satisfies
`InH H (nodeA M db n 24)`, so `nodes + n * 32 + 24 ∈ [heapBase, heapEnd)` (an interval of
length `Hspan = 251,658,240 = 32 * 7,864,320`).

By the same residue-mod-32 pigeonhole key as `Walk/WalkS2.lean` (`walk_key_inj2`), `htab_find_leaf`
cannot visit more than `Hspan` states without entering a cycle and diverging (`¬ Good`).
Therefore:
- `htab_find_leaf` under `NdbW`: `Hspan + 1 = 251,658,241` ticks (down from `34,359,738,401`, **`136.5×` drop**).
- `htab_get` under `NdbW`: `1 + (Hspan + 1) + 1 + 9,663,676,429 = 9,915,334,672` ticks.
- `nodedb_lookup` under `NdbW`: `1 + 9,915,334,672 = 9,915,334,673` ticks (`9.92B`, down from `44.02B`, **`4.44×` drop**).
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

/-- `htab_find_leaf` loop bound under `NdbW`: at most `walkK_hspan + 1 = 251,658,241` ticks! -/
theorem findLoop_ndbW {M : MemSafe.Mem} {d : BitVec 64 → Prop} {be : Bool} {T key : BitVec 64}
    {H : Nat} (hH : H ≤ heapEnd) {S : BitVec 64 → Prop}
    (hS : ∀ n, S n → n ≠ 0 → InH H (nodeA M T n 24) ∧
      (Inv.KIND M T n ≠ Inv.KB M T → S (Inv.LEFT M T n) ∧ S (Inv.RIGHT M T n))) :
    Inv.CostP σ guestCtx (NdbLoopInv M d be T key S) (.while Inv.findCond Inv.findLoopBody)
      ((walkK_hspan + 1) * (0 + 1)) := by
  let Q : BitVec 64 → Bool := fun u => (flStep M d be T key u).isSome
  let G : BitVec 64 → BitVec 64 := fun u => (flStep M d be T key u).getD 0
  have hcl : ∀ n, S n → n ≠ 0 → Inv.KIND M T n ≠ Inv.KB M T → S (Inv.LEFT M T n) ∧ S (Inv.RIGHT M T n) :=
    fun n hn hn0 hk => (hS n hn hn0).2 hk
  have hGS : ∀ u, S u → Q u = true → S (G u) := by
    intro u hSu hQu
    simp only [Q, flStep] at hQu
    by_cases hu0 : u = 0
    · simp [hu0] at hQu
    · by_cases hk : Inv.KIND M T u = Inv.KB M T
      · simp [hu0, hk] at hQu
      · simp only [G, flStep, if_neg hu0, if_neg hk] at hQu ⊢
        cases hkb : Inv.kbit M d be key (Inv.KIND M T u) with
        | none => rw [hkb] at hQu; cases hQu
        | some b =>
          cases b
          · exact (hcl u hSu hu0 hk).2
          · exact (hcl u hSu hu0 hk).1
  have hclosure : ∀ v, S v → (∀ k ≤ walkK_hspan, Q (iterG G k v) = true) →
      Q (iterG G (walkK_hspan + 1) v) = true := by
    intro v hSv hall
    have hiterS : ∀ k ≤ walkK_hspan, S (iterG G k v) := by
      intro k
      induction k with
      | zero => intro _; exact hSv
      | succ k ih =>
        intro hk
        exact hGS _ (ih (by omega)) (hall k (by omega))
    have hP : ∀ u, (S u ∧ Q u = true) → InH heapEnd (Inv.hdr M T 40 + u * BitVec.ofNat 64 32 + BitVec.ofNat 64 24) := by
      intro u ⟨hSu, hQu⟩
      have hu0 : u ≠ 0 := by intro h; subst h; simp [Q, flStep] at hQu
      obtain ⟨h1, h2⟩ := (hS u hSu hu0).1
      exact ⟨h1, by unfold nodeA at h2; omega⟩
    have hres := walk_closure_hspan (fun u => S u ∧ Q u = true) G v (Inv.hdr M T 40) hP
      (fun k hk => ⟨hiterS k hk, hall k hk⟩)
    exact hres.2
  -- Doomed states never terminate with a `Good` result!
  have hnever : ∀ k (s : PanSemStateFiniteExact 64 σ), s.clock = k →
      InCtx s guestCtx → NdbLoopInv M d be T key S s →
      ∀ v, s.locals.lookup (nm "n") = some (.val (.word v)) →
      runLenG Q G (walkK_hspan + 1) v = walkK_hspan + 1 →
      ¬ Good (evaluateHOLFiniteState s (.while Inv.findCond Inv.findLoopBody)).1 := by
    intro k
    induction k using Nat.strongRecOn with
    | _ k ih =>
    intro s hclk hs hI v hv hfull
    have hall := (runLenG_eq_iff Q G _ v).mp hfull
    have hq0 : Q v = true := hall 0 (Nat.succ_pos _)
    have hv0 : v ≠ 0 := by intro h; subst h; simp [Q, flStep] at hq0
    have hSv : S v := by
      obtain ⟨-, -, -, -, -, -, nv', hnv', hS'⟩ := hI
      rw [hv] at hnv'; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hnv'
      subst hnv'; exact hS'
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while Inv.findCond Inv.findLoopBody)]
    dsimp only [evalHOLFinite]
    have hcond : ev s Inv.findCond = some (.val (.word 1)) := by
      rw [Inv.findCond, ev_cmp (ev_lw hv) (ev_cw s 0)]
      have hv0' : v ≠ BitVec.ofNat 64 0 := hv0
      have ht : wordCmpHOL .notEqual v (BitVec.ofNat 64 0) = true := by
        simp [wordCmpHOL, beq_false_of_ne hv0']
      rw [ht]; rfl
    rw [show @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) Inv.findCond = some (.val (.word 1)) from hcond]
    dsimp only
    rw [if_pos (by decide : (1 : BitVec 64) ≠ 0)]
    by_cases hclk0 : s.clock = 0
    · rw [if_pos hclk0]; intro hg; exact hg.1 rfl
    · rw [if_neg hclk0]
      have hIdec : NdbLoopInv M d be T key S (decClockHOLFinite s) := hI
      have hndec : (decClockHOLFinite s).locals.lookup (nm "n") = some (.val (.word v)) := hv
      obtain ⟨hnone, hbrk, hnc, hnr, hne, hnf⟩ := findLoopBody_step hcl hIdec hndec hv0
      cases hbody : evaluateHOLFiniteState (decClockHOLFinite s) Inv.findLoopBody with
      | mk rb tb =>
        have hb1 : (evaluateHOLFiniteState (decClockHOLFinite s) Inv.findLoopBody).1 = rb := congrArg Prod.fst hbody
        have hb2 : (evaluateHOLFiniteState (decClockHOLFinite s) Inv.findLoopBody).2 = tb := congrArg Prod.snd hbody
        dsimp only
        cases rb with
        | none =>
          dsimp only
          obtain ⟨u', hu', hI', hn'⟩ := hnone hb1
          rw [hb2] at hI' hn'
          have hGu : G v = u' := by simp [G, hu']
          have hlt : tb.clock < k := by
            have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) Inv.findLoopBody
            rw [hb2] at this
            have hdec : (decClockHOLFinite s).clock = s.clock - 1 := rfl
            omega
          have hstep_full : runLenG Q G (walkK_hspan + 1) u' = walkK_hspan + 1 := by
            rw [← hGu]
            rw [runLenG_eq_iff]
            intro j hj
            rw [iterG_succ']
            by_cases hlast : j + 1 < walkK_hspan + 1
            · exact hall (j + 1) hlast
            · have hj1 : j + 1 = walkK_hspan + 1 := by omega
              rw [hj1]
              exact hclosure v hSv (fun m hm => hall m (by omega))
          have hctx_tb : InCtx tb guestCtx := by
            have := inCtx_eval (s := decClockHOLFinite s) hs Inv.findLoopBody
            rwa [hb2] at this
          exact ih tb.clock hlt tb rfl hctx_tb hI' u' hn' hstep_full
        | some r =>
          cases r with
          | «break» =>
            have := hbrk hb1; simp [Q, this] at hq0
          | «continue» => exact absurd hb1 hnc
          | returned val => exact absurd hb1 (hnr val)
          | exception e ev' => exact absurd hb1 (hne e ev')
          | finalFfi ef => exact absurd hb1 (hnf ef)
          | error => intro hg; exact hg.2 rfl
          | timeOut => intro hg; exact hg.1 rfl
  -- Now prove the clock bound by induction on `n > runLenG Q G (walkK_hspan + 1) v`!
  have hloop : ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s guestCtx → NdbLoopInv M d be T key S s →
      (match s.locals.lookup (nm "n") with
       | some (.val (.word v)) => runLenG Q G (walkK_hspan + 1) v
       | _ => 0) < n →
      Good (evaluateHOLFiniteState s (.while Inv.findCond Inv.findLoopBody)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while Inv.findCond Inv.findLoopBody)).2.clock +
        ((match s.locals.lookup (nm "n") with
          | some (.val (.word v)) => runLenG Q G (walkK_hspan + 1) v
          | _ => 0) + 1) := by
    intro n
    induction n with
    | zero => intro s _ _ h; omega
    | succ n ih =>
      intro s hs hI hμ hg
      have hI0 := hI
      obtain ⟨-, -, -, -, -, -, v, hv, hSv⟩ := hI0
      simp only [hv] at hμ ⊢
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while Inv.findCond Inv.findLoopBody)]
      dsimp only [evalHOLFinite]
      have hcond : ev s Inv.findCond =
          some (.val (.word (if wordCmpHOL .notEqual v (BitVec.ofNat 64 0) then 1 else 0))) :=
        ev_cmp (ev_lw hv) (ev_cw s 0)
      rw [show @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) Inv.findCond = _ from hcond]
      by_cases hv0 : v = 0
      · subst hv0
        have hf : wordCmpHOL .notEqual (0 : BitVec 64) (BitVec.ofNat 64 0) = false := by decide
        rw [hf]; simp only [Bool.false_eq_true, ↓reduceIte]; rw [if_neg (by decide : ¬((0 : BitVec 64) ≠ 0))]; dsimp only; intro _; omega
      · have hv0' : v ≠ BitVec.ofNat 64 0 := hv0
        have ht : wordCmpHOL .notEqual v (BitVec.ofNat 64 0) = true := by
          simp [wordCmpHOL, beq_false_of_ne hv0']
        rw [ht]; simp only [↓reduceIte]; rw [if_pos (by decide : (1 : BitVec 64) ≠ 0)]
        by_cases hclk0 : s.clock = 0
        · rw [if_pos hclk0]; intro hg; exact absurd rfl hg.1
        · rw [if_neg hclk0]
          have hIdec : NdbLoopInv M d be T key S (decClockHOLFinite s) := hI
          have hndec : (decClockHOLFinite s).locals.lookup (nm "n") = some (.val (.word v)) := hv
          obtain ⟨hnone, hbrk, hnc, hnr, hne, hnf⟩ := findLoopBody_step hcl hIdec hndec hv0
          cases hbody : evaluateHOLFiniteState (decClockHOLFinite s) Inv.findLoopBody with
          | mk rb tb =>
            have hb1 : (evaluateHOLFiniteState (decClockHOLFinite s) Inv.findLoopBody).1 = rb := congrArg Prod.fst hbody
            have hb2 : (evaluateHOLFiniteState (decClockHOLFinite s) Inv.findLoopBody).2 = tb := congrArg Prod.snd hbody
            dsimp only
            cases rb with
            | none =>
              dsimp only; intro hg
              have hc1 := (findLoopBody_cost0 (decClockHOLFinite s) hs (by rw [hb1]; simp [Good])).1
              rw [hb2] at hc1
              obtain ⟨u', hu', hI', hn'⟩ := hnone hb1
              rw [hb2] at hI' hn'
              have hqv : Q v = true := by simp [Q, hu']
              have hGu : G v = u' := by simp [G, hu']
              have hle_max : runLenG Q G (walkK_hspan + 1) v ≤ walkK_hspan := by
                have h1 := runLenG_le Q G (walkK_hspan + 1) v
                have hne_max : runLenG Q G (walkK_hspan + 1) v ≠ walkK_hspan + 1 := by
                  intro hfull
                  apply hnever s.clock s rfl hs hI v hv hfull
                  rw [evaluateHOLFiniteState_eq_evaluate_def s (.while Inv.findCond Inv.findLoopBody)]
                  dsimp only [evalHOLFinite]
                  rw [show @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) Inv.findCond = _ from hcond, ht]
                  simp only [↓reduceIte]; rw [if_pos (by decide : (1 : BitVec 64) ≠ 0), if_neg hclk0, hb1, hb2]
                  exact hg
                omega
              have hdrop : runLenG Q G (walkK_hspan + 1) u' + 1 = runLenG Q G (walkK_hspan + 1) v := by
                have h1 : runLenG Q G (walkK_hspan + 1) v = runLenG Q G walkK_hspan u' + 1 := by
                  simp [runLenG, hqv, hGu]
                rw [h1, runLenG_succ_of_lt _ _ _ _ (by omega)]
              have hctx_tb : InCtx tb guestCtx := by
                have := inCtx_eval (s := decClockHOLFinite s) hs Inv.findLoopBody
                rwa [hb2] at this
              have h2 := ih tb hctx_tb hI' (by simp only [hn']; omega) hg
              simp only [hn'] at h2
              have hdec : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
              omega
            | some r =>
              cases r with
              | «break» =>
                dsimp only; intro _
                have hc1 := (findLoopBody_cost0 (decClockHOLFinite s) hs (by rw [hb1]; simp [Good])).1
                rw [hb2] at hc1
                have hdec : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
                omega
              | «continue» => exact absurd hb1 hnc
              | _ =>
                dsimp only; intro hg
                have hc1 := (findLoopBody_cost0 (decClockHOLFinite s) hs (by rw [hb1]; exact hg)).1
                rw [hb2] at hc1
                have hdec : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
                omega
  intro s hs hI hg
  have hI0 := hI
  obtain ⟨-, -, -, -, -, -, v, hv, -⟩ := hI0
  have hle : runLenG Q G (walkK_hspan + 1) v ≤ walkK_hspan := by
    have h1 := runLenG_le Q G (walkK_hspan + 1) v
    have hne : runLenG Q G (walkK_hspan + 1) v ≠ walkK_hspan + 1 :=
      fun hfull => hnever s.clock s rfl hs hI v hv hfull hg
    omega
  have hres := hloop (walkK_hspan + 1) s hs hI (by simp only [hv]; omega) hg
  simp only [hv] at hres
  omega

/-- `htab_find_leaf(db, key)` under `NdbW db H s.memory` (`H ≤ heapEnd`): `walkK_hspan + 1 = 251,658,241`! -/
def bFindLeafNdb : Nat := (walkK_hspan + 1) * (0 + 1)

def NdbPre (H : Nat) (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ db key : BitVec 64, vs = [.val (.word db), .val (.word key)] ∧ NdbW db H s.memory

theorem findLeaf_callee_ndbW {H : Nat} (hH : H ≤ heapEnd) :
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
  obtain ⟨-, -, -, S, hroot, hS⟩ := hW
  refine Inv.costP_seq (Bb := 0) (R := fun _ => True)
    (Inv.CostP.pre (findLoop_ndbW hH (M := s.memory) (d := s.memaddrs) (be := s.be) (T := db) (key := key)
      (S := S) (fun n hn hn0 => ⟨(hS n hn hn0).1, fun hk' => ((hS n hn hn0).2.2.2 hk').2⟩)) ?_)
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

/-- `htab_get(db, key)` under `NdbW db H s.memory` (`H ≤ heapEnd`): `9,915,334,672`! -/
def bHtabGetNdb : Nat := 1 + bFindLeafNdb + (1 + 9663676429 + 0)

theorem htabGet_callee_ndbW {H : Nat} (hH : H ≤ heapEnd) :
    Inv.CalleeCostP σ guestCtx (nm "htab_get") (NdbPre H) bHtabGetNdb := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_htab_get (by decide) hl
  unfold hgBody bHtabGetNdb
  refine Band.costP_decCall (findLeaf_callee_ndbW hH) ?_ (funSpec_true _) ?_
  · rintro s _ ⟨hloc, db, key, hvs, hW⟩ vs' hvs' _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    rw [evs_cons (by rw [ev_lv, hloc]; exact hA) (evs_cons (by rw [ev_lv, hloc]; exact hB) evs_nil)] at hvs'
    cases hvs'
    exact ⟨db, key, rfl, hW⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    have hTail : Cost σ guestCtx hgTail 0 := by
      unfold hgTail
      exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_return _)).mono (by omega)
    exact (Inv.costP_of_cost (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_dec (cost_dec (cost_dec (cost_decCall InitECandidate.Solver.CopyS.memeq_costT hTail)))))).mono
      (by show max 0 0 + (1 + 9663676429 + 0) ≤ 1 + 9663676429 + 0; omega)

/-- `nodedb_lookup(db, hash)` under `NdbW db H s.memory` (`H ≤ heapEnd`): `9,915,334,673` (`9.92B`)! -/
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
