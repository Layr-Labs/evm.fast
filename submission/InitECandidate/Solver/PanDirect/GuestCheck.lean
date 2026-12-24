import InitECandidate.Solver.PanDirect.GuestCheck0
import InitECandidate.Solver.PanDirect.GuestCheck1
import InitECandidate.Solver.PanDirect.GuestCheck2
import InitECandidate.Solver.PanDirect.GuestCheck3
import InitECandidate.Solver.PanDirect.GuestCheck4
import InitECandidate.Solver.PanDirect.GuestCheck5
import InitECandidate.Solver.PanDirect.GuestCheck6
import InitECandidate.Solver.PanDirect.GuestCheck7
import InitECandidate.Solver.PanDirect.GuestCheck8
import InitECandidate.Solver.PanDirect.GuestCheck9
import InitECandidate.Solver.PanDirect.GuestCheck10
import InitECandidate.Solver.PanDirect.GuestCheck11
import InitECandidate.Solver.PanDirect.GuestCheck12
import InitECandidate.Solver.PanDirect.GuestCheck13
import InitECandidate.Solver.PanDirect.GuestCheck14
import InitECandidate.Solver.PanDirect.GuestCheck15
import InitECandidate.Solver.PanDirect.GuestCheck16
import InitECandidate.Solver.PanDirect.GuestCheck17
import InitECandidate.Solver.PanDirect.GuestCheck18
import InitECandidate.Solver.PanDirect.GuestCheck19
import InitECandidate.Solver.PanDirect.GuestCheck20
import InitECandidate.Solver.PanDirect.GuestCheck21
import InitECandidate.Solver.PanDirect.GuestCheck22
import InitECandidate.Solver.PanDirect.GuestCheck23
import InitECandidate.Solver.PanDirect.GuestCheck24
import InitECandidate.Solver.PanDirect.GuestCheck25
import InitECandidate.Solver.PanDirect.GuestCheck26
import InitECandidate.Solver.PanDirect.GuestCheck27
import InitECandidate.Solver.PanDirect.GuestCheck28
import InitECandidate.Solver.PanDirect.GuestCheck29
import InitECandidate.Solver.PanDirect.GuestCheck30
import InitECandidate.Solver.PanDirect.GuestCheck31
import InitECandidate.Solver.PanDirect.GuestCheck32
import InitECandidate.Solver.PanDirect.GuestCheck33
import InitECandidate.Solver.PanDirect.GuestCheck34

/-!
# Full Guest `programCheck` Proof (`PanDirect/GuestCheck.lean`)
Stitches all weight-balanced shards to prove `programCheck guestDecls guestBudget guestM = true`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.MetadataComputation InitE.NameComputation

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestGlobals_eq : extractGlobals guestDecls = guestGlobalsLit := by
  decide_cbv

theorem guestExns_eq : extractExns guestDecls = guestExnsLit := by
  decide_cbv

theorem guestLayoutL0_eq : buildLayoutL0Public guestDecls = guestLayoutL0 := by
  unfold buildLayoutL0Public guestLayoutL0
  change ProgLayout.mk bootstrapAnchorPc (extractGlobals guestDecls)
    (extractExns guestDecls) (extractDummyMetas guestDecls) = _
  rw [guestGlobals_eq, guestExns_eq]
  apply congrArg (ProgLayout.mk bootstrapAnchorPc guestGlobalsLit guestExnsLit)
  simp only [guestDecls, guestAst_eq_shards, List.map_append, extractDummyMetas_append,
    guestShard0_dummyMetas, guestShard1_dummyMetas, guestShard2_dummyMetas, guestShard3_dummyMetas, guestShard4_dummyMetas, guestShard5_dummyMetas, guestShard6_dummyMetas, guestShard7_dummyMetas, guestShard8_dummyMetas, guestShard9_dummyMetas, guestShard10_dummyMetas, guestShard11_dummyMetas, guestShard12_dummyMetas, guestShard13_dummyMetas, guestShard14_dummyMetas, guestShard15_dummyMetas, guestShard16_dummyMetas, guestShard17_dummyMetas, guestShard18_dummyMetas, guestShard19_dummyMetas, guestShard20_dummyMetas, guestShard21_dummyMetas, guestShard22_dummyMetas, guestShard23_dummyMetas, guestShard24_dummyMetas, guestShard25_dummyMetas, guestShard26_dummyMetas, guestShard27_dummyMetas, guestShard28_dummyMetas, guestShard29_dummyMetas, guestShard30_dummyMetas, guestShard31_dummyMetas, guestShard32_dummyMetas, guestShard33_dummyMetas, guestShard34_dummyMetas, List.append_assoc]

theorem guestLayout_eq : buildLayout guestDecls = guestLayout := by
  rw [buildLayout_eq_assignPcsPublic, guestLayoutL0_eq]
  change ProgLayout.mk bootstrapAnchorPc guestGlobalsLit guestExnsLit
    (assignPcsPublic guestLayoutL0 guestLayoutL0.codeStartPc (extractFunctions guestDecls)) =
    ProgLayout.mk bootstrapAnchorPc guestGlobalsLit guestExnsLit _
  apply congrArg (ProgLayout.mk bootstrapAnchorPc guestGlobalsLit guestExnsLit)
  have hstart : guestLayoutL0.codeStartPc = 2147484184 := by decide_cbv
  rw [hstart]
  have hnext0 : nextPcAfter guestLayoutL0 2147484184 (extractFunctions (guestShardAst0.map declToHOL)) = 2147494008 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard0_assignPcs).trans (by decide)
  have hnext1 : nextPcAfter guestLayoutL0 2147494008 (extractFunctions (guestShardAst1.map declToHOL)) = 2147511268 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard1_assignPcs).trans (by decide)
  have hnext2 : nextPcAfter guestLayoutL0 2147511268 (extractFunctions (guestShardAst2.map declToHOL)) = 2147524344 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard2_assignPcs).trans (by decide)
  have hnext3 : nextPcAfter guestLayoutL0 2147524344 (extractFunctions (guestShardAst3.map declToHOL)) = 2147551692 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard3_assignPcs).trans (by decide)
  have hnext4 : nextPcAfter guestLayoutL0 2147551692 (extractFunctions (guestShardAst4.map declToHOL)) = 2147601424 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard4_assignPcs).trans (by decide)
  have hnext5 : nextPcAfter guestLayoutL0 2147601424 (extractFunctions (guestShardAst5.map declToHOL)) = 2147613948 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard5_assignPcs).trans (by decide)
  have hnext6 : nextPcAfter guestLayoutL0 2147613948 (extractFunctions (guestShardAst6.map declToHOL)) = 2147638780 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard6_assignPcs).trans (by decide)
  have hnext7 : nextPcAfter guestLayoutL0 2147638780 (extractFunctions (guestShardAst7.map declToHOL)) = 2147664432 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard7_assignPcs).trans (by decide)
  have hnext8 : nextPcAfter guestLayoutL0 2147664432 (extractFunctions (guestShardAst8.map declToHOL)) = 2147687388 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard8_assignPcs).trans (by decide)
  have hnext9 : nextPcAfter guestLayoutL0 2147687388 (extractFunctions (guestShardAst9.map declToHOL)) = 2147707564 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard9_assignPcs).trans (by decide)
  have hnext10 : nextPcAfter guestLayoutL0 2147707564 (extractFunctions (guestShardAst10.map declToHOL)) = 2147722616 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard10_assignPcs).trans (by decide)
  have hnext11 : nextPcAfter guestLayoutL0 2147722616 (extractFunctions (guestShardAst11.map declToHOL)) = 2147739272 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard11_assignPcs).trans (by decide)
  have hnext12 : nextPcAfter guestLayoutL0 2147739272 (extractFunctions (guestShardAst12.map declToHOL)) = 2147753724 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard12_assignPcs).trans (by decide)
  have hnext13 : nextPcAfter guestLayoutL0 2147753724 (extractFunctions (guestShardAst13.map declToHOL)) = 2147768216 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard13_assignPcs).trans (by decide)
  have hnext14 : nextPcAfter guestLayoutL0 2147768216 (extractFunctions (guestShardAst14.map declToHOL)) = 2147780248 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard14_assignPcs).trans (by decide)
  have hnext15 : nextPcAfter guestLayoutL0 2147780248 (extractFunctions (guestShardAst15.map declToHOL)) = 2147800092 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard15_assignPcs).trans (by decide)
  have hnext16 : nextPcAfter guestLayoutL0 2147800092 (extractFunctions (guestShardAst16.map declToHOL)) = 2147809960 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard16_assignPcs).trans (by decide)
  have hnext17 : nextPcAfter guestLayoutL0 2147809960 (extractFunctions (guestShardAst17.map declToHOL)) = 2147822244 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard17_assignPcs).trans (by decide)
  have hnext18 : nextPcAfter guestLayoutL0 2147822244 (extractFunctions (guestShardAst18.map declToHOL)) = 2147836780 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard18_assignPcs).trans (by decide)
  have hnext19 : nextPcAfter guestLayoutL0 2147836780 (extractFunctions (guestShardAst19.map declToHOL)) = 2147850364 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard19_assignPcs).trans (by decide)
  have hnext20 : nextPcAfter guestLayoutL0 2147850364 (extractFunctions (guestShardAst20.map declToHOL)) = 2147873684 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard20_assignPcs).trans (by decide)
  have hnext21 : nextPcAfter guestLayoutL0 2147873684 (extractFunctions (guestShardAst21.map declToHOL)) = 2147899288 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard21_assignPcs).trans (by decide)
  have hnext22 : nextPcAfter guestLayoutL0 2147899288 (extractFunctions (guestShardAst22.map declToHOL)) = 2147932532 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard22_assignPcs).trans (by decide)
  have hnext23 : nextPcAfter guestLayoutL0 2147932532 (extractFunctions (guestShardAst23.map declToHOL)) = 2147964808 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard23_assignPcs).trans (by decide)
  have hnext24 : nextPcAfter guestLayoutL0 2147964808 (extractFunctions (guestShardAst24.map declToHOL)) = 2147989104 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard24_assignPcs).trans (by decide)
  have hnext25 : nextPcAfter guestLayoutL0 2147989104 (extractFunctions (guestShardAst25.map declToHOL)) = 2148001704 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard25_assignPcs).trans (by decide)
  have hnext26 : nextPcAfter guestLayoutL0 2148001704 (extractFunctions (guestShardAst26.map declToHOL)) = 2148042384 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard26_assignPcs).trans (by decide)
  have hnext27 : nextPcAfter guestLayoutL0 2148042384 (extractFunctions (guestShardAst27.map declToHOL)) = 2148074076 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard27_assignPcs).trans (by decide)
  have hnext28 : nextPcAfter guestLayoutL0 2148074076 (extractFunctions (guestShardAst28.map declToHOL)) = 2148095356 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard28_assignPcs).trans (by decide)
  have hnext29 : nextPcAfter guestLayoutL0 2148095356 (extractFunctions (guestShardAst29.map declToHOL)) = 2148119936 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard29_assignPcs).trans (by decide)
  have hnext30 : nextPcAfter guestLayoutL0 2148119936 (extractFunctions (guestShardAst30.map declToHOL)) = 2148150192 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard30_assignPcs).trans (by decide)
  have hnext31 : nextPcAfter guestLayoutL0 2148150192 (extractFunctions (guestShardAst31.map declToHOL)) = 2148174440 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard31_assignPcs).trans (by decide)
  have hnext32 : nextPcAfter guestLayoutL0 2148174440 (extractFunctions (guestShardAst32.map declToHOL)) = 2148196260 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard32_assignPcs).trans (by decide)
  have hnext33 : nextPcAfter guestLayoutL0 2148196260 (extractFunctions (guestShardAst33.map declToHOL)) = 2148224372 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard33_assignPcs).trans (by decide)
  rw [guestDecls, guestAst_eq_shards]
  simp only [List.map_append, extractFunctions_append, List.append_assoc]
  rw [assignPcsPublic_append, guestShard0_assignPcs, hnext0]
  rw [assignPcsPublic_append, guestShard1_assignPcs, hnext1]
  rw [assignPcsPublic_append, guestShard2_assignPcs, hnext2]
  rw [assignPcsPublic_append, guestShard3_assignPcs, hnext3]
  rw [assignPcsPublic_append, guestShard4_assignPcs, hnext4]
  rw [assignPcsPublic_append, guestShard5_assignPcs, hnext5]
  rw [assignPcsPublic_append, guestShard6_assignPcs, hnext6]
  rw [assignPcsPublic_append, guestShard7_assignPcs, hnext7]
  rw [assignPcsPublic_append, guestShard8_assignPcs, hnext8]
  rw [assignPcsPublic_append, guestShard9_assignPcs, hnext9]
  rw [assignPcsPublic_append, guestShard10_assignPcs, hnext10]
  rw [assignPcsPublic_append, guestShard11_assignPcs, hnext11]
  rw [assignPcsPublic_append, guestShard12_assignPcs, hnext12]
  rw [assignPcsPublic_append, guestShard13_assignPcs, hnext13]
  rw [assignPcsPublic_append, guestShard14_assignPcs, hnext14]
  rw [assignPcsPublic_append, guestShard15_assignPcs, hnext15]
  rw [assignPcsPublic_append, guestShard16_assignPcs, hnext16]
  rw [assignPcsPublic_append, guestShard17_assignPcs, hnext17]
  rw [assignPcsPublic_append, guestShard18_assignPcs, hnext18]
  rw [assignPcsPublic_append, guestShard19_assignPcs, hnext19]
  rw [assignPcsPublic_append, guestShard20_assignPcs, hnext20]
  rw [assignPcsPublic_append, guestShard21_assignPcs, hnext21]
  rw [assignPcsPublic_append, guestShard22_assignPcs, hnext22]
  rw [assignPcsPublic_append, guestShard23_assignPcs, hnext23]
  rw [assignPcsPublic_append, guestShard24_assignPcs, hnext24]
  rw [assignPcsPublic_append, guestShard25_assignPcs, hnext25]
  rw [assignPcsPublic_append, guestShard26_assignPcs, hnext26]
  rw [assignPcsPublic_append, guestShard27_assignPcs, hnext27]
  rw [assignPcsPublic_append, guestShard28_assignPcs, hnext28]
  rw [assignPcsPublic_append, guestShard29_assignPcs, hnext29]
  rw [assignPcsPublic_append, guestShard30_assignPcs, hnext30]
  rw [assignPcsPublic_append, guestShard31_assignPcs, hnext31]
  rw [assignPcsPublic_append, guestShard32_assignPcs, hnext32]
  rw [assignPcsPublic_append, guestShard33_assignPcs, hnext33, guestShard34_assignPcs]

theorem guest_all_kind : guestDecls.all declKindOk = true := by
  simp only [guestDecls, guestAst_eq_shards, List.map_append, List.all_append, guestShard0_kind, guestShard1_kind, guestShard2_kind, guestShard3_kind, guestShard4_kind, guestShard5_kind, guestShard6_kind, guestShard7_kind, guestShard8_kind, guestShard9_kind, guestShard10_kind, guestShard11_kind, guestShard12_kind, guestShard13_kind, guestShard14_kind, guestShard15_kind, guestShard16_kind, guestShard17_kind, guestShard18_kind, guestShard19_kind, guestShard20_kind, guestShard21_kind, guestShard22_kind, guestShard23_kind, guestShard24_kind, guestShard25_kind, guestShard26_kind, guestShard27_kind, guestShard28_kind, guestShard29_kind, guestShard30_kind, guestShard31_kind, guestShard32_kind, guestShard33_kind, guestShard34_kind, Bool.and_self]

private theorem all_congr_eq {α : Type} {xs : List α} {f g : α → Bool}
    (hfg : ∀ x, f x = g x) (h : xs.all f = true) : xs.all g = true := by
  rw [List.all_eq_true] at h ⊢
  intro x hx; rw [← hfg x]; exact h x hx

theorem guest_all_fnCheck :
    guestDecls.all (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  simp only [guestDecls, guestAst_eq_shards, List.map_append, List.all_append, Bool.and_eq_true]
  exact ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨all_congr_eq (fun d => by cases d <;> rfl) guestShard0_fnCheck, all_congr_eq (fun d => by cases d <;> rfl) guestShard1_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard2_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard3_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard4_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard5_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard6_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard7_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard8_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard9_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard10_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard11_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard12_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard13_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard14_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard15_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard16_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard17_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard18_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard19_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard20_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard21_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard22_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard23_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard24_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard25_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard26_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard27_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard28_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard29_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard30_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard31_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard32_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard33_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard34_fnCheck⟩

theorem guest_globs_nodup : noDupBool guestLayout.globals = true := by decide
theorem guest_globs_len : decide (guestLayout.globals.length ≤ globalsWords) = true := by decide
theorem guest_exns_nodup : noDupBool guestLayout.exns = true := by decide
theorem guest_exns_len : decide (guestLayout.exns.length ≤ 2047) = true := by decide
theorem guest_fns_nodup : noDupBool (guestLayout.fns.map FnMeta.name) = true := by
  rw [noDupBool_iff_nodup]
  apply InitE.MetadataComputation.nodup_of_sorted_fingerprints
  decide_cbv
theorem guest_main_ok :
    (match guestLayout.lookupFn (ofString "main") with
     | some m => m.params.isEmpty && decide (guestBudget (ofString "main") ≤ stackSize / 8)
     | none => false) = true := by
  rw [cbv_guestLayout_lookupFn]; decide_cbv
theorem guest_totalFn_pos : decide (0 < totalFnBytes guestLayout) = true := by decide
private theorem totalCodeBytes_eq (decls : List (DeclHOL 64)) :
    totalCodeBytes decls = (bootstrapAnchorPc - initialPc) + 24 + totalFnBytes (buildLayout decls) := rfl
theorem guest_totalCode_le : decide (totalCodeBytes guestDecls ≤ codeSizeLimit) = true := by
  rw [totalCodeBytes_eq, guestLayout_eq]; decide

private theorem programCheck_of_parts {decls : List (DeclHOL 64)} {budget : MlS → Nat} {M : Nat}
    {L : ProgLayout} (hL : buildLayout decls = L)
    (h1 : decls.all declKindOk = true)
    (h2 : noDupBool L.globals = true)
    (h3 : decide (L.globals.length ≤ globalsWords) = true)
    (h4 : noDupBool L.exns = true)
    (h5 : decide (L.exns.length ≤ 2047) = true)
    (h6 : noDupBool (L.fns.map FnMeta.name) = true)
    (h7 : (match L.lookupFn (ofString "main") with
      | some m => m.params.isEmpty && decide (budget (ofString "main") ≤ stackSize / 8)
      | none => false) = true)
    (h8 : decls.all (fun d => match d with | .function fi => fnCheck L budget M fi | _ => true) = true)
    (h9 : decide (0 < totalFnBytes L) = true)
    (h10 : decide (totalCodeBytes decls ≤ codeSizeLimit) = true) :
    programCheck decls budget M = true := by
  unfold programCheck; dsimp only; rw [hL]
  simp only [Bool.and_eq_true]
  refine ⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, ?_⟩, ?_⟩, h9⟩, h10⟩
  · cases hlu : L.lookupFn (ofString "main") with
    | none => rw [hlu] at h7; exact h7
    | some m => rw [hlu] at h7; exact h7
  · exact all_congr_eq (fun d => by cases d <;> rfl) h8

theorem guest_programCheck : programCheck guestDecls guestBudget guestM = true :=
  programCheck_of_parts guestLayout_eq guest_all_kind guest_globs_nodup guest_globs_len
    guest_exns_nodup guest_exns_len guest_fns_nodup guest_main_ok
    guest_all_fnCheck guest_totalFn_pos guest_totalCode_le

end InitECandidate.Solver.PanDirect

#print axioms InitECandidate.Solver.PanDirect.guest_programCheck
