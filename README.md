# Filloma

A PDF viewer for Linux that also puts pages in order and merges documents,
built on [Genoma](https://github.com/AkusenArcade/Genoma) and part of the
[Bioma](https://github.com/AkusenArcade/Bioma) ecosystem.

A phyllome (*filloma* in Italian) is any organ of a plant that is a leaf or
comes from one: a plant's pages.

On Arch, from the AUR:

```
paru -S filloma     # or yay
```

Or for this user, from a clone:

```
./install.sh --here   # ~/.local: filloma and its desktop entry, running from this checkout
filloma <file.pdf …>
```

Needs `genoma` 0.1.54 (`g.pdf`) and `qpdf`, which writes the new documents.

## Reading

One window, a tab for each document. Documents open where they were left.

| | |
|---|---|
| Wheel, two fingers, a finger | move through the pages |
| Ctrl+wheel, pinch, + and - | closer and further |
| W, P, Ctrl+0 | the page's width, a whole page, its own size |
| Space held, and a drag | the hand: the pages follow it |
| Space, Page Up and Down, arrows, Home, End | by screens, lines, pages |
| Drag, two clicks, three clicks | choose text, a word, a line; Shift+click goes on to there |
| Ctrl+C, Ctrl+A | copy it, choose all of it |
| Ctrl+F, Enter, Shift+Enter | find words, the next place, the one before |
| Click on a link, Backspace | follow it, come back |
| F9 | the pages small, and the outline |
| Ctrl+O, Ctrl+W, Ctrl+Tab | open, close, the next tab |
| F11 | the whole screen |

A link opens only web and mail addresses; a document cannot start a program.

## Arranging pages

G, or the button with the four pages: all of them side by side.

| | |
|---|---|
| Click, Ctrl+click, Shift+click | choose pages |
| Drag, Alt+Left and Right | put them elsewhere |
| R, Shift+R | turn them right, left |
| Delete | take them out |
| Drop a PDF, or + | its pages, joined to these |
| Ctrl+Z, Ctrl+Shift+Z | undo, redo |
| Extract | the chosen pages as a new document |
| Save as, Ctrl+S | all of them as a new document |

The documents the pages come from are never written to.
