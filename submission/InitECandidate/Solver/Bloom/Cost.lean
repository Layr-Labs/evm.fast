import InitECandidate.Solver.AddrDec.Logs
import InitECandidate.Solver.AddrDec.LogsFast
import InitECandidate.Solver.Bloom.Frame
import InitECandidate.Solver.MemSafe.Rcpt.Env2
import InitECandidate.Solver.Spec.Mpt.Leaves.FinKeccak
import InitECandidate.Solver.Spec.Mpt.Leaves.MemDom
import InitECandidate.Solver.MemSafe.Helpers.GuestCtx
import InitECandidate.Solver.MemSafe.WaveHelpers.Common
import InitECandidate.Solver.Keccak.Bloom

/-!
# `logs_bloom` under a heap precondition: the topic loop is bounded by the topic count

`logs_bloom(logs, out)`: `memzero(out, 256); n = ld (logs + 8); p = ld logs; i = 0;
while i < n { log = ld (p + 8 i); add_to_bloom(out, ld log, 20); nt = ld (log + 16); j = 0;
while j < nt { add_to_bloom(out, ld (log + 8) + 32 j, 32); j++ }; i++ }`.

Under `BPre` (the log list's cells `PCc` lie outside the cells `memzero` / `add_to_bloom` may write, every
record has at most `2^20` topics, at most `2^25` records), the cells `PCc` keep their entry values, so the
inner loop runs at most `2^20` times and the outer one at most `2^25` times (`bloom_costP`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bloom
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd Overlap ModifiesOnly gword Mem)
open InitECandidate.Solver.Spec.Mpt.Leaves (KOK KIn)
open InitECandidate.Solver.MemSafe.Rcpt (lgN lgP lgArr lgRec lgNt PCc Agree)

variable {σ : Type}
abbrev St (σ : Type) := PanSemStateFiniteExact 64 σ

/-! ## The program (as in `AddrDec.Logs`) -/

def lx (s : String) : ExpHOL 64 := lv (nm s)
def rdF (s : String) (i : Nat) : ExpHOL 64 := .load .one (.op .add [lx s, cw i])
def incr (s : String) : ProgHOL 64 := .assign .local (nm s) (.op .add [lx s, cw 1])
def inv (s : String) (args : List (ExpHOL 64)) : ProgHOL 64 := .call (some (none, none)) (nm s) args

def inner : ProgHOL 64 :=
  .seq (inv "add_to_bloom" [lx "out", .op .add [rdF "log" 8, .panop .mul [lx "j", cw 32]], cw 32]) (incr "j")
def innerLoop : ProgHOL 64 := .while (.cmp .less (lx "j") (lx "nt")) inner
def outerRest : ProgHOL 64 :=
  .seq (inv "add_to_bloom" [lx "out", rdF "log" 0, cw 20])
    (.dec (nm "nt") .one (rdF "log" 16)
      (.dec (nm "j") .one (cw 0) (.seq innerLoop (incr "i"))))
def outerBody : ProgHOL 64 := AddrDec.ldBody (nm "log") (nm "p") (nm "i") 8 outerRest
def outerLoop : ProgHOL 64 := .while (.cmp .less (lx "i") (lx "n")) outerBody
def body : ProgHOL 64 :=
  .seq (inv "memzero" [lx "out", cw 256])
    (.dec (nm "n") .one (rdF "logs" 8)
      (.dec (nm "p") .one (rdF "logs" 0)
        (.dec (nm "i") .one (cw 0) (.seq outerLoop (.return (cw 0))))))

theorem installed_bloom : guestCode (nm "logs_bloom") =
    some ([(nm "logs", .one), (nm "out", .one)], body, .one) := by
  have hm : Guest.Software.guestFn_logs_bloom ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 832) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

/-! ## The precondition -/

structure BEnv (s0 : St σ) (M : Mem) (L O ks kp : BitVec 64) (p : Ptrs) : Prop where
  kok : KOK s0 ks kp
  ptrs : ptrsOf s0 = some p
  ord : p.Ordered
  o256 : O.toNat + 256 < 2 ^ 64
  safe : ∀ c, PCc M L c → c.toNat % 8 = 0 →
    ¬ KIn ks kp c ∧ ¬ Overlap O.toNat 256 c ∧ ¬ (p.hp ≤ c.toNat ∧ c.toNat < heapEnd)
  nt : ∀ i, i < lgN M L → lgNt M L i ≤ 2 ^ 20
  nN : lgN M L ≤ 2 ^ 25

/-- The heap part of the invariants: globals (by lookup) as at entry, the log cells as in `M`. -/
def HE (s0 : St σ) (M : Mem) (L : BitVec 64) (t : St σ) : Prop :=
  (∀ g, t.globals.lookup g = s0.globals.lookup g) ∧ Agree M t.memory L

theorem gword_congr {s t : St σ} (h : ∀ g, t.globals.lookup g = s.globals.lookup g) (g : MlS) :
    gword t g = gword s g := by
  unfold gword; rw [h g]

theorem ptrsOf_congr {s t : St σ} (h : ∀ g, t.globals.lookup g = s.globals.lookup g) :
    ptrsOf t = ptrsOf s := by
  unfold ptrsOf; rw [gword_congr h, gword_congr h, gword_congr h]

theorem kok_congr {s t : St σ} {ks kp : BitVec 64} (h : ∀ g, t.globals.lookup g = s.globals.lookup g)
    (hk : KOK s ks kp) : KOK t ks kp := by
  obtain ⟨h1, h2, h3, h4, h5, h6⟩ := hk
  exact ⟨by rw [gword_congr h]; exact h1, by rw [gword_congr h]; exact h2, h3, h4, h5, h6⟩

/-- An `add_to_bloom(out, e, n)` call keeps `HE`. -/
theorem he_call {s0 : St σ} {M : Mem} {L O ks kp : BitVec 64} {p : Ptrs} (hE : BEnv s0 M L O ks kp p)
    {t ce st : St σ} (hH : HE s0 M L t) (hcg : ce.globals = t.globals) (hcm : ce.memory = t.memory)
    {E N : BitVec 64} (hF : ABFrame [.val (.word O), .val (.word E), .val (.word N)] ce st)
    (hal : ∀ R : BitVec 64 → Prop, ModifiesOnly R ce.memory st.memory →
      ModifiesOnly (fun a => R a ∧ a.toNat % 8 = 0) ce.memory st.memory) :
    HE s0 M L st := by
  have hg0 : ∀ g, ce.globals.lookup g = s0.globals.lookup g := fun g => by rw [hcg]; exact hH.1 g
  obtain ⟨hg, hmo⟩ := hF O E N ks kp p rfl (kok_congr hg0 hE.kok) (by rw [ptrsOf_congr hg0]; exact hE.ptrs)
    hE.ord hE.o256
  refine ⟨fun g => (hg g).trans (hg0 g), fun c hc => ?_⟩
  rw [← hH.2 c hc, ← hcm]
  by_cases h8 : c.toNat % 8 = 0
  · obtain ⟨h1, h2, h3⟩ := hE.safe c hc h8
    exact hmo c (by rintro (h | h | h) <;> contradiction)
  · exact hal (fun _ => True) (fun a h => absurd trivial h) c (fun h => h8 h.2)


/-! ## Small facts -/

abbrev Lc := HolFiniteMapExact MlS (ValueHOL 64)

theorem mem_word (m : Mem) (a : BitVec 64) : m a = .word (rd m a) := by
  unfold rd; cases m a; rfl

theorem ev_ld {s : St σ} {a : ExpHOL 64} {A : BitVec 64} {v : ValueHOL 64}
    (ha : ev s a = some (.val (.word A))) (h : ev s (.load .one a) = some v) :
    v = .val (.word (rd s.memory A)) := by
  obtain ⟨w, hw, -, rfl⟩ := ev_load_one h
  rw [ha] at hw
  cases hw
  rw [mem_word s.memory A]

theorem ev_ld_any {s : St σ} {a : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.load .one a) = some v) : ∃ W, v = .val (.word W) := by
  obtain ⟨w, -, -, rfl⟩ := ev_load_one h
  exact ⟨_, by rw [mem_word s.memory w]⟩

theorem ev_add_any {s : St σ} {a b : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.op .add [a, b]) = some v) : ∃ W, v = .val (.word W) := by
  obtain ⟨x, y, hx, hy, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv h
  exact ⟨_, rfl⟩

theorem less_true {s : St σ} {a b : ExpHOL 64} {x y : BitVec 64} (ha : ev s a = some (.val (.word x)))
    (hb : ev s b = some (.val (.word y))) (hx : x.toNat < 2 ^ 63) (hy : y.toNat < 2 ^ 63)
    (hc : CondTrue s (.cmp .less a b)) : x.toNat < y.toNat := by
  obtain ⟨w, hw, hne⟩ := (condTrue_iff).mp hc
  obtain ⟨x', y', hx', hy', hxy⟩ := ev_cmp_inv hw
  rw [ha] at hx'; rw [hb] at hy'
  cases hx'; cases hy'
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
  by_contra hlt
  apply hne
  rw [hxy]
  have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less x y = false := by
    cases h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less x y
    · rfl
    · exact absurd ((MemSafe.Rcpt.cmp_less_nat'' hx hy).mp h) hlt
  rw [this]; rfl

theorem toNat_succ {I : BitVec 64} (h : I.toNat < 2 ^ 63) : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
  rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega

theorem hoare_triv {P : St σ → Prop} {c : ProgHOL 64} :
    Hoare σ guestCtx P c (fun r _ => r = none → True) := fun _ _ _ _ _ => trivial


/-! ## Calls of `add_to_bloom` keep the locals and `HE` -/

section
variable {s0 : St σ} {M : Mem} {L O ks kp : BitVec 64} {p : Ptrs}

theorem hoare_ab (hE : BEnv s0 M L O ks kp p) {Q : Lc → Prop}
    (hQ : ∀ m, Q m → m.lookup (nm "out") = some (.val (.word O))) {e : ExpHOL 64} {n : Nat}
    (he : ∀ (t : St σ) v, ev t e = some v → ∃ W, v = .val (.word W)) :
    Hoare σ guestCtx (fun t => Q t.locals ∧ HE s0 M L t) (inv "add_to_bloom" [lx "out", e, cw n])
      (fun r t => r = none ∧ Q t.locals ∧ HE s0 M L t) := by
  refine hoare_callD (ab_frame.and (MemSafe.WaveHelpers.funSpec_aligned MemSafe.Helpers.alignedDom_guestCtx _))
    fun t _ ⟨hq, hH⟩ vs hvs callee v st ⟨hR, hal⟩ _ => ?_
  obtain ⟨va, vb, vc, rfl, ha, hb, hc⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_three_inv' hvs
  have ha' : va = .val (.word O) := by
    have := hQ _ hq; unfold lx at ha; rw [ev_lv, this] at ha; exact (Option.some.inj ha).symm
  obtain ⟨W, rfl⟩ := he t vb hb
  rw [ev_cw] at hc
  cases hc
  subst ha'
  exact ⟨rfl, hq, he_call hE hH rfl rfl (hR v rfl) hal⟩

theorem ev_ld_word' : ∀ (t : St σ) (v : ValueHOL 64) (a : ExpHOL 64), ev t (.load .one a) = some v →
    ∃ W, v = .val (.word W) := fun _ _ _ h => ev_ld_any h

/-! ## The inner loop -/

/-- Locals agreeing with `Lb` off `j`, and `j` a word. -/
def QIn (Lb : Lc) (m : Lc) : Prop :=
  (∀ x, x ≠ nm "j" → m.lookup x = Lb.lookup x) ∧ ∃ J : BitVec 64, m.lookup (nm "j") = some (.val (.word J))

theorem hoare_inner (hE : BEnv s0 M L O ks kp p) {Lb : Lc}
    (hLb : Lb.lookup (nm "out") = some (.val (.word O))) :
    Hoare σ guestCtx (fun t => QIn Lb t.locals ∧ HE s0 M L t) innerLoop
      (fun r t => r = none ∧ QIn Lb t.locals ∧ HE s0 M L t) := by
  have hQ : ∀ m, QIn Lb m → m.lookup (nm "out") = some (.val (.word O)) :=
    fun m h => (h.1 _ (by decide)).trans hLb
  refine hoare_while (fun s h => h) ?_ (fun s _ h _ => ⟨rfl, h⟩)
  refine hoare_pre (P := fun t => QIn Lb t.locals ∧ HE s0 M L t) ?_ (fun _ _ h => h.1)
  refine hoare_seq (hoare_ab hE hQ (e := .op .add [rdF "log" 8, .panop .mul [lx "j", cw 32]])
    (fun _ _ h => ev_add_any h)) (fun r _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_assign fun t _ ⟨_, hq, hH⟩ v hv _ => ?_
  obtain ⟨W, rfl⟩ := ev_add_any hv
  have hq' : QIn Lb (setVarHOLFinite (nm "j") (.val (.word W)) t).locals :=
    ⟨fun x hx => by rw [lk_set_ne _ _ (Ne.symm hx)]; exact hq.1 x hx, W, lk_set_self _ _ _⟩
  refine ⟨fun _ => ⟨hq', hH⟩, ?_, ?_, ?_⟩
  · intro h; cases h
  · intro h; cases h
  · intro _ h; cases h

/-! ## The outer loop -/

def OLoc (O L Nw Pw : BitVec 64) (m : Lc) : Prop :=
  m.lookup (nm "out") = some (.val (.word O)) ∧ m.lookup (nm "logs") = some (.val (.word L)) ∧
    m.lookup (nm "n") = some (.val (.word Nw)) ∧ m.lookup (nm "p") = some (.val (.word Pw))

theorem oloc_set {O L Nw Pw : BitVec 64} {m : Lc} (h : OLoc O L Nw Pw m) {x : MlS} (v : ValueHOL 64)
    (h1 : x ≠ nm "out") (h2 : x ≠ nm "logs") (h3 : x ≠ nm "n") (h4 : x ≠ nm "p") :
    OLoc O L Nw Pw (m.update (x, v)) := by
  obtain ⟨a, b, c, d⟩ := h
  exact ⟨by rw [lookup_update_ne _ _ h1]; exact a, by rw [lookup_update_ne _ _ h2]; exact b,
    by rw [lookup_update_ne _ _ h3]; exact c, by rw [lookup_update_ne _ _ h4]; exact d⟩

theorem oloc_res {O L Nw Pw : BitVec 64} {m : Lc} (h : OLoc O L Nw Pw m) {x : MlS} (o : Option (ValueHOL 64))
    (h1 : x ≠ nm "out") (h2 : x ≠ nm "logs") (h3 : x ≠ nm "n") (h4 : x ≠ nm "p") :
    OLoc O L Nw Pw (m.resVarEq (x, o)) := by
  obtain ⟨a, b, c, d⟩ := h
  exact ⟨by rw [lookup_resVarEq_ne _ _ h1]; exact a, by rw [lookup_resVarEq_ne _ _ h2]; exact b,
    by rw [lookup_resVarEq_ne _ _ h3]; exact c, by rw [lookup_resVarEq_ne _ _ h4]; exact d⟩

def iMu (Nw : BitVec 64) (t : St σ) : Nat :=
  match t.locals.lookup (nm "i") with
  | some (.val (.word w)) => Nw.toNat - w.toNat
  | _ => 0

def IOut (s0 : St σ) (M : Mem) (O L : BitVec 64) (t : St σ) : Prop :=
  OLoc O L (rd M (L + BitVec.ofNat 64 8)) (rd M (L + BitVec.ofNat 64 0)) t.locals ∧ HE s0 M L t ∧
    ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      I.toNat ≤ (rd M (L + BitVec.ofNat 64 8)).toNat

theorem pcc_hdr8 (M : Mem) (L : BitVec 64) : PCc M L (L + BitVec.ofNat 64 8) := Or.inl ⟨8, Or.inr rfl, rfl⟩
theorem pcc_hdr0 (M : Mem) (L : BitVec 64) : PCc M L (L + BitVec.ofNat 64 0) := Or.inl ⟨0, Or.inl rfl, rfl⟩

theorem rd_ag {M : Mem} {L c : BitVec 64} {m : Mem} (h : Agree M m L) (hc : PCc M L c) : rd m c = rd M c := by
  unfold rd; rw [h c hc]

theorem arr_addr (M : Mem) (L I : BitVec 64) :
    rd M (L + BitVec.ofNat 64 0) + I * BitVec.ofNat 64 8 = lgArr M L I.toNat := by
  unfold lgArr lgP
  have e : L + BitVec.ofNat 64 0 = L := by simp
  rw [e]
  congr 1
  apply BitVec.eq_of_toNat_eq
  rw [BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
  congr 1
  rw [Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64)]
  omega

theorem hoare_outer (hE : BEnv s0 M L O ks kp p) (k : Nat) :
    Hoare σ guestCtx (fun t => IOut s0 M O L t ∧ CondTrue t (.cmp .less (lx "i") (lx "n")) ∧
        iMu (rd M (L + BitVec.ofNat 64 8)) t = k) outerBody
      (fun r t => r = none ∨ r = some .continue → IOut s0 M O L t ∧ iMu (rd M (L + BitVec.ofNat 64 8)) t < k) := by
  have hN : (rd M (L + BitVec.ofNat 64 8)).toNat = lgN M L := rfl
  have hN25 := hE.nN
  unfold outerBody AddrDec.ldBody
  refine hoare_dec fun s _ ⟨⟨hol, hH, I, hI, hIN⟩, hc, hμ⟩ v hv _ => ?_
  have hlt : I.toNat < lgN M L := by
    rw [← hN]
    exact less_true (ev_lw hI) (ev_lw hol.2.2.1) (by omega) (by omega) hc
  -- the record pointer
  have hA := ev_add2 (ev_lw hol.2.2.2) (ev_mul2 (ev_lw hI) (ev_cw s 8))
  have hv' := ev_ld hA hv
  rw [arr_addr, rd_ag hH.2 (Or.inr ⟨I.toNat, hlt, Or.inl rfl⟩)] at hv'
  subst hv'
  have hk : k = lgN M L - I.toNat := by rw [← hμ]; unfold iMu; rw [hI]; rfl
  have hNT : (rd M (lgRec M L I.toNat + BitVec.ofNat 64 16)).toNat ≤ 2 ^ 20 := hE.nt _ hlt
  unfold outerRest
  have hol1 : OLoc O L (rd M (L + BitVec.ofNat 64 8)) (rd M (L + BitVec.ofNat 64 0))
      (setVarHOLFinite (nm "log") (.val (.word (lgRec M L I.toNat))) s).locals :=
    oloc_set hol _ (by decide) (by decide) (by decide) (by decide)
  refine hoare_seq (R := fun r t => r = none ∧
      t.locals = (setVarHOLFinite (nm "log") (.val (.word (lgRec M L I.toNat))) s).locals ∧ HE s0 M L t)
    (hoare_pre (hoare_ab hE (Q := fun m =>
        m = (setVarHOLFinite (nm "log") (.val (.word (lgRec M L I.toNat))) s).locals)
      (fun m hm => by rw [hm]; exact hol1.1) (e := rdF "log" 0) (n := 20) (fun _ _ h => ev_ld_any h))
      (fun t _ ht => by subst ht; exact ⟨rfl, hH⟩))
    (fun r _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_dec fun t2 _ ⟨_, hl2, hH2⟩ v2 hv2 _ => ?_
  have hlog2 : t2.locals.lookup (nm "log") = some (.val (.word (lgRec M L I.toNat))) := by
    rw [hl2]; exact lk_set_self _ _ _
  have hv2' := ev_ld (ev_add2 (ev_lw hlog2) (ev_cw t2 16)) hv2
  rw [rd_ag hH2.2 (Or.inr ⟨I.toNat, hlt, Or.inr ⟨16, by omega, rfl⟩⟩)] at hv2'
  subst hv2'
  refine hoare_dec fun t3 _ ht3 v3 hv3 _ => ?_
  rw [ev_cw] at hv3
  cases hv3
  subst ht3
  have hol4 : OLoc O L (rd M (L + BitVec.ofNat 64 8)) (rd M (L + BitVec.ofNat 64 0))
      (setVarHOLFinite (nm "j") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "nt") (.val (.word (rd M (lgRec M L I.toNat + BitVec.ofNat 64 16)))) t2)).locals := by
    refine oloc_set (oloc_set ?_ _ (by decide) (by decide) (by decide) (by decide)) _
      (by decide) (by decide) (by decide) (by decide)
    rw [hl2]; exact hol1
  have hi4 : (setVarHOLFinite (nm "j") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "nt") (.val (.word (rd M (lgRec M L I.toNat + BitVec.ofNat 64 16)))) t2)).locals.lookup
        (nm "i") = some (.val (.word I)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hl2, lk_set_ne _ _ (by decide)]; exact hI
  refine hoare_seq (hoare_pre (hoare_inner hE hol4.1)
      (fun t _ ht => by subst ht; exact ⟨⟨fun _ _ => rfl, _, lk_set_self _ _ _⟩, hH2⟩))
    (fun r _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_assign fun t5 _ ⟨_, hq5, hH5⟩ v5 hv5 _ => ?_
  have hi5 : t5.locals.lookup (nm "i") = some (.val (.word I)) := (hq5.1 _ (by decide)).trans hi4
  unfold lx at hv5
  rw [ev_add2 (ev_lw hi5) (ev_cw t5 1)] at hv5
  cases hv5
  intro _
  have hol5 : OLoc O L (rd M (L + BitVec.ofNat 64 8)) (rd M (L + BitVec.ofNat 64 0)) t5.locals :=
    ⟨(hq5.1 _ (by decide)).trans hol4.1, (hq5.1 _ (by decide)).trans hol4.2.1,
      (hq5.1 _ (by decide)).trans hol4.2.2.1, (hq5.1 _ (by decide)).trans hol4.2.2.2⟩
  have hsucc : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := toNat_succ (by omega)
  refine ⟨⟨oloc_res (oloc_res (oloc_res (oloc_set hol5 _ (by decide) (by decide) (by decide) (by decide))
      _ (by decide) (by decide) (by decide) (by decide)) _ (by decide) (by decide) (by decide) (by decide))
      _ (by decide) (by decide) (by decide) (by decide), hH5, I + BitVec.ofNat 64 1, ?_, by omega⟩, ?_⟩
  · simp only
    rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide),
      lookup_resVarEq_ne _ _ (by decide)]
    exact lk_set_self _ _ _
  · unfold iMu
    simp only
    rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide),
      lookup_resVarEq_ne _ _ (by decide), lk_set_self]
    simp only
    rw [hsucc, hN]
    omega

/-! ## Costs -/

abbrev addPrice : Nat := InitECandidate.Solver.AddrDec.LogsFast.bloomPTiny
abbrev zeroPrice : Nat := InitECandidate.Solver.Copy.Tiny.tinyCopy 256
abbrev innerPrice : Nat := (1 + addPrice) + 0
abbrev innerLoopPrice : Nat := (2 ^ 20 + 1) * (innerPrice + 1)
abbrev outerPrice3 : Nat := (1 + addPrice) + (innerLoopPrice + 0)
abbrev bloomPrice3 : Nat := (1 + zeroPrice + 0) + ((2 ^ 25 + 1) * (outerPrice3 + 1) + 0)

theorem invoke_short (entry : ExpHOL 64) (n : Nat) (hn : n ≤ 32) :
    Cost σ guestCtx (inv "add_to_bloom" [lx "out", entry, cw n]) (1 + addPrice) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD InitECandidate.Solver.AddrDec.LogsFast.bloom_callee_tiny ?_
  intro s _ _ vs he _
  obtain ⟨a, b, c, rfl, _, _, hc⟩ :=
    InitECandidate.Solver.Spec.Mpt.Leaves.evs_three_inv' he
  rw [ev_cw] at hc
  cases hc
  refine ⟨BitVec.ofNat 64 n, rfl, ?_⟩
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  exact hn

theorem inner_cost : Cost σ guestCtx inner innerPrice :=
  cost_seq (invoke_short _ 32 (by decide)) (cost_assign _ _ _)

/-- Calls keep the caller's locals. -/
theorem hoare_call_loc {P : Lc → Prop} {f : MlS} {args : List (ExpHOL 64)} :
    Hoare σ guestCtx (fun t => P t.locals) (.call (some (none, none)) f args)
      (fun r t => r = none ∧ P t.locals) :=
  hoare_callD (funSpec_true f) fun _ _ h _ _ _ _ _ _ _ => ⟨rfl, h⟩

def jMu (NT : BitVec 64) (t : St σ) : Nat :=
  match t.locals.lookup (nm "j") with
  | some (.val (.word w)) => NT.toNat - w.toNat
  | _ => 0

def IIn (NT : BitVec 64) (t : St σ) : Prop :=
  t.locals.lookup (nm "nt") = some (.val (.word NT)) ∧
    ∃ J : BitVec 64, t.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ NT.toNat

theorem hoare_inner_dec {NT : BitVec 64} (hNT : NT.toNat ≤ 2 ^ 20) (k : Nat) :
    Hoare σ guestCtx (fun t => IIn NT t ∧ CondTrue t (.cmp .less (lx "j") (lx "nt")) ∧ jMu NT t = k) inner
      (fun r t => r = none ∨ r = some .continue → IIn NT t ∧ jMu NT t < k) := by
  refine hoare_pre (P := fun t => ∃ J : BitVec 64, t.locals.lookup (nm "nt") = some (.val (.word NT)) ∧
      t.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat < NT.toNat ∧ k = NT.toNat - J.toNat) ?_
    (fun t _ ⟨⟨hnt, J, hJ, hJN⟩, hc, hμ⟩ => ⟨J, hnt, hJ,
      less_true (ev_lw hJ) (ev_lw hnt) (by omega) (by omega) hc, by rw [← hμ]; unfold jMu; rw [hJ]⟩)
  refine hoare_exists fun J => ?_
  refine hoare_seq (hoare_call_loc (P := fun m => m.lookup (nm "nt") = some (.val (.word NT)) ∧
      m.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat < NT.toNat ∧ k = NT.toNat - J.toNat))
    (fun r _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_assign fun t _ ⟨_, hnt, hJ, hlt, hk⟩ v hv _ => ?_
  unfold lx at hv
  rw [ev_add2 (ev_lw hJ) (ev_cw t 1)] at hv
  cases hv
  intro _
  have hs : (J + BitVec.ofNat 64 1).toNat = J.toNat + 1 := toNat_succ (by omega)
  refine ⟨⟨by rw [lk_set_ne _ _ (by decide)]; exact hnt, _, lk_set_self _ _ _, by omega⟩, ?_⟩
  unfold jMu; rw [lk_set_self]; simp only; omega

theorem innerLoop_costP {NT : BitVec 64} (hNT : NT.toNat ≤ 2 ^ 20) :
    Inv.CostP σ guestCtx (IIn NT) innerLoop innerLoopPrice := by
  refine Inv.costP_while (jMu NT) (2 ^ 20) (fun s h => h) (fun s => rfl) (Inv.costP_of_cost inner_cost)
    (fun s hs hp ht hr => (hoare_inner_dec hNT (jMu NT s) s hs ⟨hp.1, hp.2, rfl⟩ ht hr).1) ?_
    (fun k => hoare_post (hoare_inner_dec hNT k) (fun _ _ _ _ h hr => (h hr).2))
  intro s _ ⟨_, J, hJ, _⟩ _
  unfold jMu; rw [hJ]; simp only; omega

theorem outerBody_costP (hE : BEnv s0 M L O ks kp p) :
    Inv.CostP σ guestCtx (fun t => IOut s0 M O L t ∧ CondTrue t (.cmp .less (lx "i") (lx "n"))) outerBody
      outerPrice3 := by
  have hN : (rd M (L + BitVec.ofNat 64 8)).toNat = lgN M L := rfl
  have hN25 := hE.nN
  unfold outerBody AddrDec.ldBody
  refine Inv.costP_dec fun s _ ⟨⟨hol, hH, I, hI, hIN⟩, hc⟩ v hv _ => ?_
  have hlt : I.toNat < lgN M L := by
    rw [← hN]
    exact less_true (ev_lw hI) (ev_lw hol.2.2.1) (by omega) (by omega) hc
  have hA := ev_add2 (ev_lw hol.2.2.2) (ev_mul2 (ev_lw hI) (ev_cw s 8))
  have hv' := ev_ld hA hv
  rw [arr_addr, rd_ag hH.2 (Or.inr ⟨I.toNat, hlt, Or.inl rfl⟩)] at hv'
  subst hv'
  have hNT : (rd M (lgRec M L I.toNat + BitVec.ofNat 64 16)).toNat ≤ 2 ^ 20 := hE.nt _ hlt
  have hol1 : OLoc O L (rd M (L + BitVec.ofNat 64 8)) (rd M (L + BitVec.ofNat 64 0))
      (setVarHOLFinite (nm "log") (.val (.word (lgRec M L I.toNat))) s).locals :=
    oloc_set hol _ (by decide) (by decide) (by decide) (by decide)
  unfold outerRest
  refine Inv.costP_seq (R := fun t =>
      t.locals = (setVarHOLFinite (nm "log") (.val (.word (lgRec M L I.toNat))) s).locals ∧ HE s0 M L t)
    (Inv.costP_of_cost (invoke_short _ 20 (by decide)))
    (hoare_post (hoare_pre (hoare_ab hE (Q := fun m =>
        m = (setVarHOLFinite (nm "log") (.val (.word (lgRec M L I.toNat))) s).locals)
      (fun m hm => by rw [hm]; exact hol1.1) (e := rdF "log" 0) (n := 20) (fun _ _ h => ev_ld_any h))
      (fun t _ ht => by subst ht; exact ⟨rfl, hH⟩)) (fun _ _ _ _ h _ => h.2)) ?_
  refine Inv.costP_dec fun t2 _ ⟨hl2, hH2⟩ v2 hv2 _ => ?_
  have hlog2 : t2.locals.lookup (nm "log") = some (.val (.word (lgRec M L I.toNat))) := by
    rw [hl2]; exact lk_set_self _ _ _
  have hv2' := ev_ld (ev_add2 (ev_lw hlog2) (ev_cw t2 16)) hv2
  rw [rd_ag hH2.2 (Or.inr ⟨I.toNat, hlt, Or.inr ⟨16, by omega, rfl⟩⟩)] at hv2'
  subst hv2'
  refine Inv.costP_dec fun t3 _ ht3 v3 hv3 _ => ?_
  rw [ev_cw] at hv3
  cases hv3
  subst ht3
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.CostP.pre (innerLoop_costP hNT) (fun t _ ht => by
      subst ht
      exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _, _, lk_set_self _ _ _, by simp⟩))
    hoare_triv (Inv.costP_of_cost (cost_assign _ _ _))

theorem outerLoop_costP (hE : BEnv s0 M L O ks kp p) :
    Inv.CostP σ guestCtx (IOut s0 M O L) outerLoop ((2 ^ 25 + 1) * (outerPrice3 + 1)) := by
  have hN : (rd M (L + BitVec.ofNat 64 8)).toNat = lgN M L := rfl
  have hN25 := hE.nN
  refine Inv.costP_while (iMu (rd M (L + BitVec.ofNat 64 8))) (2 ^ 25) (fun s h => h) (fun s => rfl)
    (outerBody_costP hE)
    (fun s hs hp ht hr => (hoare_outer hE (iMu (rd M (L + BitVec.ofNat 64 8)) s) s hs ⟨hp.1, hp.2, rfl⟩ ht hr).1) ?_
    (fun k => hoare_post (hoare_outer hE k) (fun _ _ _ _ h hr => (h hr).2))
  intro s _ ⟨_, _, I, hI, _⟩ _
  unfold iMu; rw [hI]; simp only; omega

def BPre (vs : List (ValueHOL 64)) (s : St σ) : Prop :=
  ∃ (L O ks kp : BitVec 64) (p : Ptrs), vs = [.val (.word L), .val (.word O)] ∧ BEnv s s.memory L O ks kp p

theorem body_costP {s0 : St σ} {L O ks kp : BitVec 64} {p : Ptrs} (hE : BEnv s0 s0.memory L O ks kp p)
    (hlo : s0.locals.lookup (nm "out") = some (.val (.word O)))
    (hll : s0.locals.lookup (nm "logs") = some (.val (.word L))) :
    Inv.CostP σ guestCtx (fun t => t = s0) body bloomPrice3 := by
  have hz : Inv.CostP σ guestCtx (fun _ => True) (inv "memzero" [lx "out", cw 256]) (1 + zeroPrice + 0) := by
    refine Inv.costP_callD (InitECandidate.Solver.Copy.Tiny.memzero_tiny (M := 256) (by decide) guestCtx_code) ?_
    intro u _ _ vs' hvs' _
    obtain ⟨_, b, rfl, _, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs'
    rw [ev_cw] at hb; cases hb
    exact ⟨BitVec.ofNat 64 256, rfl, by decide⟩
  unfold body
  refine Inv.costP_seq (R := fun t => t.locals = s0.locals ∧ HE s0 s0.memory L t)
    (hz.pre fun _ _ _ => trivial) ?_ ?_
  · refine hoare_callD ((Spec.Mpt.Leaves.footD_memzero guestCtx_code MemSafe.Helpers.alignedDom_guestCtx
      Spec.Mpt.Leaves.domTop_guestCtx).and (MemSafe.WaveHelpers.funSpec_aligned MemSafe.Helpers.alignedDom_guestCtx _))
      fun t _ ht vs hvs callee v st ⟨hR, hal⟩ _ => ?_
    subst ht
    obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs
    unfold lx at ha
    rw [ev_lv, hlo] at ha
    rw [ev_cw] at hb
    cases ha; cases hb
    obtain ⟨-, hg, hmo, -⟩ := hR (by simp [Good]) O (BitVec.ofNat 64 256) rfl
    intro _
    refine ⟨rfl, fun g => by simp only; rw [hg]; rfl, fun c hc => ?_⟩
    have h256 : (BitVec.ofNat 64 256).toNat = 256 := by decide
    rw [h256] at hmo
    by_cases h8 : c.toNat % 8 = 0
    · exact hmo c (hE.safe c hc h8).2.1
    · exact hal (fun _ => True) (fun a h => absurd trivial h) c (fun h => h8 h.2)
  refine Inv.costP_dec fun t1 _ ⟨hl1, hH1⟩ v1 hv1 _ => ?_
  have hlg1 : t1.locals.lookup (nm "logs") = some (.val (.word L)) := by rw [hl1]; exact hll
  have hv1' := ev_ld (ev_add2 (ev_lw hlg1) (ev_cw t1 8)) hv1
  rw [rd_ag hH1.2 (pcc_hdr8 _ _)] at hv1'
  subst hv1'
  refine Inv.costP_dec fun t2 _ ht2 v2 hv2 _ => ?_
  subst ht2
  have hv2' := ev_ld (ev_add2 (ev_lw (by rw [lk_set_ne _ _ (by decide)]; exact hlg1)) (ev_cw _ 0)) hv2
  change v2 = .val (.word (rd t1.memory _)) at hv2'
  rw [rd_ag hH1.2 (pcc_hdr0 _ _)] at hv2'
  subst hv2'
  refine Inv.costP_dec fun t3 _ ht3 v3 hv3 _ => ?_
  subst ht3
  rw [ev_cw] at hv3
  cases hv3
  refine Inv.costP_seq (R := fun _ => True) (Inv.CostP.pre (outerLoop_costP hE) (fun t _ ht => ?_))
    hoare_triv (Inv.costP_of_cost (cost_return _))
  subst ht
  refine ⟨⟨?_, ?_, ?_, ?_⟩, hH1, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
  · simp only [setVarHOLFinite]
    rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), hl1]
    exact hlo
  · simp only [setVarHOLFinite]
    rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide)]
    exact hlg1
  · simp only [setVarHOLFinite]
    rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), lookup_update_self]
  · simp only [setVarHOLFinite]
    rw [lookup_update_ne _ _ (by decide), lookup_update_self]

end

theorem bloom_costP {σ : Type} : Inv.CalleeCostP σ guestCtx (nm "logs_bloom") BPre bloomPrice3 := by
  intro vs bd callee rs hl s hs ⟨hloc, L, O, ks, kp, p, hvs, hE⟩
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, h1, h2⟩ := lookupCode_two installed_bloom (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  exact body_costP hE (by rw [hloc]; exact h2) (by rw [hloc]; exact h1) s hs rfl

#print axioms bloom_costP

end InitECandidate.Solver.Bloom
