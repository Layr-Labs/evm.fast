import InitECandidate.Solver.MemSafe.PtC.Eq3

/-!
# PtC: literal `cbd` evaluation shard 4
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedSimpArgs false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx InitECandidate.Solver.MemSafe.Hooks

theorem cbk_177 : cbd ptS177 = 165521127142660280 := by
  rw [ptS177, cbd, cbk_178]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_176 : cbd ptS176 = 165521127142660280 := by
  rw [ptS176, cbd, cbk_177]

theorem cbk_175 : cbd ptS175 = 2 := by
  rw [ptS175]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_frame_mem_release, tblVal_scratch_release] <;> omega

theorem cbk_174 : cbd ptS174 = 2 := by
  rw [ptS174, cbd, cbk_175]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_173 : cbd ptS173 = 2 := by
  rw [ptS173, cbd, cbk_174]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_172 : cbd ptS172 = 2 := by
  rw [ptS172, cbd, cbk_173]

theorem cbk_171 : cbd ptS171 = 165521127142660280 := by
  rw [ptS171, cbd, cbk_176]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_170 : cbd ptS170 = 22974855648741367084 := by
  rw [ptS170, cbd, callD, cbd, tblVal_incorporate_tx_into_block, cbk_172] <;> omega

theorem cbk_169 : cbd ptS169 = 23140376775884027364 := by
  rw [ptS169, cbd, cbk_171, cbk_170] <;> omega

theorem cbk_168 : cbd ptS168 = 23140376775884027364 := by
  rw [ptS168, cbd, cbk_169]

theorem cbk_167 : cbd ptS167 = 23140376775884027364 := by
  rw [ptS167, cbd, cbk_168]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_166 : cbd ptS166 = 33554432 := by
  rw [cbdLogCopyLoop]; unfold logCopyLoopPrice; norm_num

end InitECandidate.Solver.MemSafe.PtC
