# Filloma

Accepted by Akusen on 2026-12-23. A PDF viewer that reorders and merges.

- **Engine**: Genoma's `g.pdf` (hayro, safe Rust) draws and reads; `qpdf`
  writes. A document comes from anybody, so nothing of it is read by C++ in
  the app's own process, and nothing it holds is started.
- **Reading**: one column, zoom kept under the pointer, text to choose, copy
  and find, links, outline, passwords, back to where it was left.
- **Pages**: order, turn, take out, extract, merge. Always a new file.
- **Look**: the suite's. No title bar, Floema's tabs, settings from the logo's
  button bottom right, figures only while something moves.
- **Not in the first version**: forms, annotations, signatures, printing.

Known gap: a document that names an East Asian font without carrying it is
drawn without those letters.
