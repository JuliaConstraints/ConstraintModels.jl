# Changelog

## 1.0.0

Use the 1.0 modeling and local search interfaces. Render Sudoku solutions
with display_sudoku.

## 0.4.0

**Breaking change.** Use `display_sudoku` to render Sudoku solutions. This
keeps rendering local to Sudoku and removes ambiguous methods on `Base.display`.
Update model implementations for the native penalty API.

## 0.3.2

Correct the magic square sum constraints and the chemical equilibrium
model. Check known solutions and reuse storage for timetable scoring.
