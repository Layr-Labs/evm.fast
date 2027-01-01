import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Tight2.SplitFast
import InitECandidate.Solver.Tight2.SplitRet
import InitECandidate.Solver.Tight2.MiscFast
import InitECandidate.Solver.Improvements.FourthCapturedSignedLoop
import InitECandidate.Solver.Spec.Mpt.Callees
import InitECandidate.Solver.Walk.HFind23

/-! Cost of the host decoder. Its eight offset checks have literal arities of at most
five. Bound each initialized scan at its call site, then use the 64-round division
proof when pricing the fixed-length lists. The two inline scans have literal
lengths three and five. Check the counter, guard and increment before using them. -/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2.HostDecode
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open Guest.Software
variable {σ : Type}

abbrev Table := List (MlS × Nat)
def single (name : String) (b : Nat) (tbl : Table) : Table :=
  (nm name, b) :: tbl

def leaf : Table := single "ssz_fail" 0 []

abbrev Sound (σ : Type) (t : Table) := TblSound σ guestCtx (fun g => t.lookup g)

private theorem extend {t : Table} (ht : Sound σ t) {f : MlS} {B : Nat}
    (hf : CalleeCost σ guestCtx f B) : Sound σ ((f, B) :: t) := by
  intro g Bg hg
  by_cases hgf : g = f
  · subst hgf
    simp only [List.lookup, beq_self_eq_true, Option.some.injEq] at hg
    subst Bg
    exact hf
  · have : (g == f) = false := by simpa using hgf
    simp only [List.lookup, this] at hg
    exact ht g Bg hg

private def checkEntries (t : List (MlS × Nat)) (ps : List (MlS × Nat)) : Bool :=
  ps.all (fun p => t.lookup p.1 == some p.2)

private theorem entries : checkEntries Walk.HChunk.hd23I.1
    [(nm "ssz_fail", 0), (nm "input_blob", 34359738381), (nm "alloc", 2),
     (nm "host_input_le32", 4), (nm "host_input_byte", 0)] = true := by decide_cbv

theorem leaf_sound : Sound σ leaf := by
  have empty : Sound σ [] := by intro f b h; cases h
  exact extend empty (Walk.hFind23_cost (f := nm "ssz_fail") (B := 0)
    (beq_iff_eq.mp (List.all_eq_true.mp entries (nm "ssz_fail", 0) (by decide))))

def basic (t : Table) := costA (width := 64) (fun f => t.lookup f) (fun _ => false) (fun _ => false)
theorem basic_sound {t : Table} (ht : Sound σ t)
    {p : ProgHOL 64} {b : Nat} (h : basic t p = some b) : Cost σ guestCtx p b :=
  costA_sound ht (ef := fun _ => false) (efz := fun _ => false)
    (by intro f he; cases he) (by intro f he; cases he)
    guestCtx_bounded (Arith.guestArithTbls guestCtx_code) (p256Rule guestCtx_code) p b h

private def pieces : ProgHOL 64 → ProgHOL 64 × ProgHOL 64 × ProgHOL 64
  | .seq g (.dec _ _ _ (.seq (.while _ p) t)) => (g, p, t)
  | _ => (.skip, .skip, .skip)
private def off := pieces (fnEntry guestFn_ssz_check_offsets).2.2.1

private theorem installed : guestCode (nm "ssz_check_offsets") =
    some ([(nm "offs", .one), (nm "n", .one), (nm "fixed", .one), (nm "len", .one)],
      .seq off.1 (.dec (nm "i") .one (.const 0)
        (.seq (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) off.2.1) off.2.2)), .one) :=
  code_of_entry (d := guestFn_ssz_check_offsets)
    (List.getElem_mem (l := guestAst) (n := 201) (by decide)) ⟨_, rfl⟩ (by cbv)

private theorem check_offsets (w : BitVec 64) (hw : w.toNat ≤ 5) :
    Inv.CalleeCostP σ guestCtx (nm "ssz_check_offsets")
      (fun vs _ => vs[1]? = some (.val (.word w))) (0 + (5 * (2 + 1) + 1)) := by
  intro vs actual callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, a, b, c, d, rfl, _, hn, _, _⟩ := Mpt.lookupCode_four installed
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  have hg : Cost σ guestCtx off.1 0 := basic_sound leaf_sound (by decide_cbv)
  have hb : Cost σ guestCtx off.2.1 2 := basic_sound leaf_sound (by decide_cbv)
  have ht : Cost σ guestCtx off.2.2 1 := basic_sound leaf_sound (by decide_cbv)
  refine Inv.costP_seq (R := FourthCapturedSignedLoop.CountEq (lv (nm "n")) w)
    (Inv.costP_of_cost hg) ?_ ?_
  · intro s _ ⟨hloc, hv⟩ _ hr
    change some b = some (.val (.word w)) at hv
    change (evaluateHOLFiniteState s off.1).2.locals.lookup (nm "n") = _
    rw [keepsB_sound (nm "n") off.1 (by decide_cbv) s (Or.inl hr), hloc, hn, hv]
  · exact FourthCapturedSignedLoop.cost_initialized_seq (by decide) (fun _ => hw) hb
      (stepsB_sound (nm "i") true _ (by decide_cbv))
      (fun _ => rfl) (keepsB_sound (nm "n") _ (by decide_cbv))
      (fun s => lookup_update_ne s.locals (.val (.word 0)) (by decide : nm "i" ≠ nm "n")) ht

theorem offsets {w : BitVec 64} (hw : w.toNat ≤ 5) (x : ExpHOL 64) (xs : List (ExpHOL 64)) :
    Cost σ guestCtx (.call (some (none, none)) (nm "ssz_check_offsets") (x :: .const w :: xs)) 17 := by
  refine Inv.cost_of_costP_true (Inv.costP_callD (check_offsets w hw) ?_)
  intro s _ _ vs hv cal
  obtain ⟨a, tail, rfl, _, htail⟩ := evs_cons_inv hv
  obtain ⟨b, rest, rfl, he, _⟩ := evs_cons_inv htail
  exact he.symm

/-- Recognize only calls with the literal second argument justified above. -/
def small : ProgHOL 64 → Bool
  | .call (some (none, none)) f (_ :: .const w :: _) =>
      decide (f = nm "ssz_check_offsets" ∧ w.toNat ≤ 5)
  | _ => false

private theorem small_sound (p : ProgHOL 64) (h : small p = true) : Cost σ guestCtx p 17 := by
  unfold small at h
  split at h
  · simp only [decide_eq_true_eq] at h
    obtain ⟨rfl, hw⟩ := h
    exact offsets hw _ _
  · contradiction

/-- Keep a short list of charges. The kernel adds the literal costs after the
structural traversal, so evaluation never recurses through a large price. -/
private def combine {α : Type} (f : α → List Nat → List Nat) :
    Option α → Option (List Nat) → Option (List Nat)
  | some a, some b => some (f a b)
  | _, _ => none

private def atom (t : Table) : ProgHOL 64 → Option (List Nat)
  | .call none f _ => (t.lookup f).map (fun v => [1, v])
  | p => (basic t p).map (fun v => if v = 0 then [] else [v])

def price (t : Table) : ProgHOL 64 → Option (List Nat)
  | .seq a b => combine (· ++ ·) (price t a) (price t b)
  | .dec i .one (.const w) (.seq (.while (.cmp .less (.var .local j) (.const n)) body) tail) =>
      if w = 0 ∧ i = j ∧ n.toNat < 2^63 ∧ stepsB i true body = true then
        combine (fun b k => n.toNat * (b + 1) :: k) (basic t body) (price t tail)
      else none
  | .dec _ _ _ k => price t k
  | .decCall _ _ f _ k => combine (fun b r => 1 :: b :: r) (t.lookup f) (price t k)
  | p => if small p then some [17] else atom t p

private theorem atom_sound {t : Table} (ht : Sound σ t) (p : ProgHOL 64)
    (b : List Nat) (h : atom t p = some b) : Cost σ guestCtx p b.sum := by
  unfold atom at h
  split at h
  · rename_i f args
    cases hf : t.lookup f <;> simp [hf] at h
    subst b
    simp only [List.sum_cons, List.sum_nil, Nat.add_zero]
    exact cost_call (Bh := 0) (calleeCost_of_tbl ht hf) (by intro _ _ _ _ he; cases he)
  · cases hb : basic t p <;> simp [hb] at h
    subst b
    split
    · rename_i he
      rw [he] at hb
      exact basic_sound ht hb
    · simp only [List.sum_cons, List.sum_nil, Nat.add_zero]
      exact basic_sound ht hb

theorem price_sound {t : Table} (ht : Sound σ t)
    (p : ProgHOL 64) (b : List Nat) (h : price t p = some b) : Cost σ guestCtx p b.sum := by
  revert b
  fun_induction price t p with
  | case1 a c ha' hc' =>
    intro b h
    cases ha : price t a <;> cases hc : price t c <;> simp [ha, hc, combine] at h
    subst b
    rw [List.sum_append]
    exact cost_seq (ha' _ ha) (hc' _ hc)
  | case2 i w j n body tail hv ih =>
    intro b h
    obtain ⟨rfl, rfl, hn, hs⟩ := hv
    cases hb : basic t body <;> cases hk : price t tail <;> simp [hb, hk, combine] at h
    subst b
    rw [List.sum_cons]
    have hc := FourthCapturedSignedLoop.cost_initialized_seq (i := i)
      (E := .const n) (C := n) (M := n.toNat) hn (fun _ => Nat.le_refl _)
      (basic_sound ht hb) (stepsB_sound i true body hs)
      (fun _ => rfl) (fun _ _ => rfl) (fun _ => rfl) (ih _ hk)
    exact Inv.cost_of_costP_true (fun s hctx _ => hc s hctx rfl)
  | case3 =>
    intro b h
    contradiction
  | case4 _ _ _ _ _ ih =>
    intro b h
    exact cost_dec (ih _ h)
  | case5 _ _ f _ k ih =>
    intro b h
    cases hf : t.lookup f <;> cases hk : price t k <;> simp [hf, hk, combine] at h
    subst b
    rw [List.sum_cons, List.sum_cons, ← Nat.add_assoc]
    exact cost_decCall (calleeCost_of_tbl ht hf) (ih _ hk)
  | case6 =>
    intro b h
    cases h
    exact small_sound _ (by assumption)
  | case7 =>
    intro b h
    exact atom_sound ht _ b h

theorem checked {t : Table} (ht : Sound σ t)
    (d : Flapjack.Decl (BitVec 64)) (hd : d ∈ guestAst) (hf : ∃ fd, d = .function fd)
    {f : MlS} (hn : (declPair d).1 = f) {b : Nat}
    (charges : List Nat) (h : price t (declPair d).2.2 = some charges) (heq : charges.sum = b) :
    CalleeCost σ guestCtx f b := by
  intro vs body callee rs hl
  obtain ⟨_, hh⟩ := declPair_valid hd hf
  obtain ⟨_, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, ← hn, hh] at hc
  have he : body = (declPair d).2.2 :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [he, ← heq]
  exact price_sound ht _ _ h

def t0 := single "host_input_byte" 0 <| single "host_input_le32" 4 <|
  single "alloc" 2 <| single "input_blob" 34359738381 <| single "udivmod" 66 leaf

private theorem t0_sound : Sound σ t0 := by
  have h := extend (leaf_sound (σ := σ)) udivmod_cost_fast
  have h1 := extend h (Walk.hFind23_cost (f := nm "input_blob") (B := 34359738381)
    (beq_iff_eq.mp (List.all_eq_true.mp entries (nm "input_blob", 34359738381) (by decide))))
  have h2 := extend h1 (Walk.hFind23_cost (f := nm "alloc") (B := 2)
    (beq_iff_eq.mp (List.all_eq_true.mp entries (nm "alloc", 2) (by decide))))
  have h3 := extend h2 (Walk.hFind23_cost (f := nm "host_input_le32") (B := 4)
    (beq_iff_eq.mp (List.all_eq_true.mp entries (nm "host_input_le32", 4) (by decide))))
  exact extend h3 (Walk.hFind23_cost (f := nm "host_input_byte") (B := 0)
    (beq_iff_eq.mp (List.all_eq_true.mp entries (nm "host_input_byte", 0) (by decide))))

def t1 := single "ssz_fixed_list_count" 69 t0

private theorem t1_sound : Sound σ t1 := by
  have h := t0_sound (σ := σ)
  exact extend h (checked h guestFn_ssz_fixed_list_count
    (List.getElem_mem (l := guestAst) (n := 203) (by decide)) ⟨_, rfl⟩
    (f := nm "ssz_fixed_list_count") (by decide_cbv) (b := 69)
    [1, 66, 1, 1] (by cbv) (by decide +kernel))


private def byteLoop : ProgHOL 64 → ProgHOL 64
  | .decCall _ _ _ _ (.dec _ _ _ (.seq (.while _ p) _)) => p
  | _ => .skip
private def bp := byteLoop (declPair guestFn_decode_bytes_list).2.2

/-- Reuse the returned length as the invariant of the validation loop. -/
theorem bytes_cost
    (hcost : CalleeCost σ guestCtx (nm "ssz_split_var_list") 2147483652)
    (hret : FunSpec σ guestCtx (nm "ssz_split_var_list")
      (fun _ _ r _ => ∀ v, r = .returned v → ∃ a : ValueHOL 64, ∃ n : BitVec 64,
        v = .rStruct [a, .val (.word n)] ∧ n.toNat ≤ 1073741823)) :
    CalleeCost σ guestCtx (nm "decode_bytes_list") 4294967299 := by
  intro vs body callee rs hl
  obtain ⟨_, hh⟩ := declPair_valid (d := guestFn_decode_bytes_list)
    (List.getElem_mem (l := guestAst) (n := 206) (by decide)) ⟨_, rfl⟩
  obtain ⟨_, hc⟩ := lookupCode_some hl
  have hn : (declPair guestFn_decode_bytes_list).1 = nm "decode_bytes_list" := by decide_cbv
  rw [guestCtx_code, ← hn, hh] at hc
  have he : body = (declPair guestFn_decode_bytes_list).2.2 :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  have hbody : (declPair guestFn_decode_bytes_list).2.2 =
      .decCall (nm "r") (shK 2) (nm "ssz_split_var_list") [lv (nm "p"), lv (nm "len"), lv (nm "lim")]
        (.dec (nm "i") .one (.const 0)
          (.seq (.while (.cmp .less (lv (nm "i")) (.rfield 1 (lv (nm "r")))) bp)
            (.return (lv (nm "r"))))) := by cbv
  rw [he, hbody]
  refine Inv.cost_of_costP_true (Band.costP_decCall (Pre := fun _ _ => True) (Bf := 2147483652) (Bk := 2147483646)
    (Inv.calleeCostP_of_calleeCost hcost) (fun _ _ _ _ _ _ => trivial) hret ?_)
  intro s hs _ args hargs cal v st hr _ _
  obtain ⟨a,n,rfl,hle⟩ := hr v rfl
  have hb : Cost σ guestCtx bp 1 := basic_sound leaf_sound (by decide_cbv)
  have hi := FourthCapturedSignedLoop.cost_initialized_seq (i := nm "i")
    (E := .rfield 1 (lv (nm "r"))) (C := n) (M := 1073741823) (by decide) (fun _ => hle) hb
    (stepsB_sound (nm "i") true _ (by decide_cbv))
    (fun _ => rfl) (fun t hex => by
      have hk := keepsB_sound (nm "r") bp (by decide_cbv) t hex
      simp only [ev, lv, evalHOLExact, hk])
    (fun t => by
      simp only [ev, lv, evalHOLExact, setVarHOLFinite, lookup_update_ne _ (.val (.word 0)) (by decide : nm "i" ≠ nm "r")])
    (cost_return (lv (nm "r")))
  intro u hu h
  refine hi u hu ?_
  subst u
  have hv : ev (setVarHOLFinite (nm "r") (.rStruct [a, .val (.word n)]) {st with locals := s.locals})
      (lv (nm "r")) = some (.rStruct [a, .val (.word n)]) := by simp [ev, lv, evalHOLExact, setVarHOLFinite, FUPDATE]
  exact ev_rfield hv 1

def t2 := single "ssz_split_var_list" 2147483652 t1

private theorem split : CalleeCost σ guestCtx (nm "ssz_split_var_list") 2147483652 :=
  SplitFast.split_cost (Walk.hFind23_cost
    (beq_iff_eq.mp (List.all_eq_true.mp entries (nm "alloc", 2) (by decide))))

private theorem t2_sound : Sound σ t2 := extend t1_sound split

def t3 := single "decode_bytes_list" 4294967299 t2

private theorem t3_sound : Sound σ t3 :=
  extend t2_sound (bytes_cost split (funSpec_of_funRet SplitFast.split_ret))

def t4 := single "decode_payload" 2147483745 t3

private theorem t4_sound : Sound σ t4 := by
  have h := t3_sound (σ := σ)
  exact extend h (checked h guestFn_decode_payload
    (List.getElem_mem (l := guestAst) (n := 204) (by decide)) ⟨_, rfl⟩
    (f := nm "decode_payload") (by decide_cbv) (b := 2147483745)
    [1, 1, 2, 17, 1, 1, 2147483652, 1, 69] (by cbv) (by decide +kernel))

def t5 := single "decode_requests" 376 t4

private theorem t5_sound : Sound σ t5 := by
  have h := t4_sound (σ := σ)
  exact extend h (checked h guestFn_decode_requests
    (List.getElem_mem (l := guestAst) (n := 205) (by decide)) ⟨_, rfl⟩
    (f := nm "decode_requests") (by decide_cbv) (b := 376)
    [1, 5, 17, 1, 2, 1, 69, 1, 69, 1, 69, 1, 69, 1, 69] (by cbv) (by decide +kernel))

def t6 := single "precheck_host_ssz_header" 103 t5

private theorem t6_sound : Sound σ t6 := by
  have h := t5_sound (σ := σ)
  exact extend h (checked h guestFn_precheck_host_ssz_header
    (List.getElem_mem (l := guestAst) (n := 199) (by decide)) ⟨_, rfl⟩
    (f := nm "precheck_host_ssz_header") (by decide_cbv) (b := 103)
    [1, 1, 0, 1, 0, 1, 1, 1, 4, 1, 4, 17, 1, 1, 4, 1, 4, 1, 4, 17, 1, 1, 4, 1, 4, 1, 4, 1, 4, 17] (by cbv) (by decide +kernel))

def t7 := single "decode_stateless_input" 15032386155 t6

private theorem t7_sound : Sound σ t7 := by
  have h := t6_sound (σ := σ)
  exact extend h (checked h guestFn_decode_stateless_input
    (List.getElem_mem (l := guestAst) (n := 207) (by decide)) ⟨_, rfl⟩
    (f := nm "decode_stateless_input") (by decide_cbv) (b := 15032386155)
    [1, 1, 1, 17, 1, 2, 1, 17, 1, 2147483745, 1, 69, 1, 376, 1, 3, 17, 1, 4294967299, 1, 4294967299, 1, 4294967299] (by cbv) (by decide +kernel))

abbrev hostPrice : Nat := 49392124642

theorem host_cost : CalleeCost σ guestCtx (nm "decode_host_input") hostPrice :=
  checked t7_sound guestFn_decode_host_input
    (List.getElem_mem (l := guestAst) (n := 200) (by decide)) ⟨_, rfl⟩
    (by decide_cbv)
    [104, 1, 34359738381, 1, 15032386155] (by cbv) (by decide +kernel)

end InitECandidate.Solver.Tight2.HostDecode
