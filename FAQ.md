# FAQ

## Fonts

### Why not use slab fonts?

Slab serifs add weight to each glyph, so they need a bigger font size to stay
legible. That eats screen space for no real readability gain over a clean
sans-serif monospace at a smaller size.

### Font history

Fonts this repo has used over time, and where they lived:

- **2015** — **Ubuntu Mono**. The original GVim `guifont`, lasted ~3 months.
- **2015–2018** — **Inconsolata / Inconsolata-g for Powerline**. GVim `guifont`.
- **2018** — **FiraCode**. First real terminal font, in iTerm2, ~9 months. Left it
  because I don't use ligatures.
- **2018–2019** — **Roboto Mono**. iTerm2's non-ASCII/fallback font, never primary.
- **2018–2024** — **Input** (InputMono → InputMonoNarrow, later patched to Nerd
  Font). ~6 years across iTerm2, Hyper, and Alacritty. Longest-serving font by far.
  Dropped when I moved from Alacritty to Kitty: Input wasn't a Homebrew cask and
  needed manual `fontforge` patching for Nerd Font glyphs, whereas cask fonts
  install directly and Kitty added builtin Nerd symbols in v0.36.0.
- **2024** — **Operator Mono**. Never actually used; it was just Kitty's shipped
  example config comment, not a font I chose.
- **2024–2026** — **Iosevka Fixed**. ~2 years across Kitty then Ghostty.
- **2026** — revisited two old favorites and reverted both: **Inconsolata-g for
  Powerline** and **Input** (now a one-line `font-input` cask, so the old patching
  hassle is gone). Both feel outdated now.
- **2026** — **JetBrains Mono NL**.
  - Renders better in small sizes.
  - Feels modern, clean, and legible.
  - The NL variant doesn't have ligatures.
  - It's the default font for the other JetBrains products I use.
  - Started on the Medium weight, then switched to Regular: Medium looked too
    heavy.
- **2026** — tried **SF Mono** (`font-sf-mono` cask) in Ghostty and reverted it
  to JetBrains Mono NL: some symbols, like `@`, look botched.

## Terminal

### Never remap these keys

These are used by the shell.

#### Readline bindings

`ctrl` + `h`

Used to delete back.

`ctrl` + `a`

Used to go to the beginning of the line.

#### Control codes

`ctrl` + a key sends that key's ASCII code with the top bits cleared
(`code & 0x1F`). E.g. `M` is `0x4D`, and `0x4D & 0x1F` is `0x0D` (CR). So these
are indistinguishable from the keys they alias.

`ctrl` + `m`

Sends a Carriage Return (CR, ASCII 13 / `0x0D`), the same as Enter.

`ctrl` + `j`

Sends a Line Feed (LF, ASCII 10 / `0x0A`).

`ctrl` + `i`

Sends a Horizontal Tab (HT, ASCII 9 / `0x09`), the same as Tab. In Neovim,
remapping Tab also remaps `<C-i>` (jump forward).

`ctrl` + `[`

Sends Escape (ESC, ASCII 27 / `0x1B`), the same as Esc. Handy as a home-row Esc
in Neovim.

### Why did my terminal freeze?

`ctrl` + `s` sends XOFF, which pauses terminal output. Press `ctrl` + `q` (XON)
to resume. Disable this flow control with `stty -ixon`.

## Git

### Why not use mergiraf?

[mergiraf](https://mergiraf.org/) is a syntax-aware merge driver: it compares parse trees instead of lines, so it can resolve conflicts that are only conflicts because someone reindented or reformatted. Tried it, dropped it.

- **It forces `merge.conflictStyle = diff3`.** That rules out `zdiff3`, which hoists the lines common to both sides out of the conflict region instead of repeating them inside it. Since most conflicts still land on me (see below), losing `zdiff3` costs more than mergiraf gives back. It also fails silently: under `zdiff3` it simply stops resolving, with no warning.
- **It doesn't help with the common cases.** Conflicting additions to an ordered sequence (statements in a block, items in a list, arguments to a call) are left unresolved by design, because insertion order carries meaning it can't infer. That's most real conflicts. What it does solve is the reindent/reformat class.
- **Where it does merge, the result can break linting.** Two branches each adding an import merges cleanly but in arbitrary order, which fails a sorted-imports rule.
- **It resolves silently.** Same objection as `rerere`, which is disabled here for the same reason: a wrong resolution lands in a commit under my name with nothing marking it. `mergiraf review` can inspect a resolution, but only if you remember to ask.

Worth revisiting if it ever drops the `diff3` requirement.

## Neovim

### Why use `quick-scope` over `flash.nvim`'s char mode?

flash.nvim's char mode requires pressing two keys for change motions (e.g., `cf` then two characters), which makes simple `f/F/t/T` motions slower. quick-scope just highlights the unique characters on the line without changing how the motions work.

### Why not use `scrolloff`?

It adds extra lines above and below the cursor, which can be disorienting. The cursor should stay exactly where you put it without the editor shifting content around. Use `zz` to manually center the cursor when needed.

### Useful commands

#### Open files in diff mode

```sh
nvim -d file1.txt file2.txt
```

#### Use a session file

Write:

`:mks`

Load:

```sh
nvim -S [Session.vim]
```

#### Use an alternate shada file

If you work on multiple projects and want different histories, registers, marks, and command histories for each, you can save and load a project-specific shada file.

Write:

`:wsha custom.shada`

Load:

```sh
nvim -i custom.shada
```

## Claude

### Why disable `autoMemoryEnabled`?

I prefer explicit CLAUDE.md over implicit memory. I don't want some comment I made to become the law.

### Why not use `AGENTS.md`?

I tried it to keep the example configs tool-neutral, then went back to `CLAUDE.md`. Claude Code is the only agent I use, and the neutral layer only covers part of what it can load:

- **`.claude/rules/` has no `AGENTS.md` equivalent.** It splits instructions into one file per topic, and a `paths` frontmatter loads a rule only when Claude works with matching files (e.g. `src/api/**/*.ts`). Personal rules for every project go in `~/.claude/rules/`.
- **`AGENTS.local.md` isn't read by Claude Code.** Private preferences need `CLAUDE.local.md` anyway, even if it's just an import.
- **It doubles the files.** Each `CLAUDE.md` becomes a wrapper around `@AGENTS.md`, so there are two places to look for one set of instructions.

Worth revisiting if I start using a second agent. See the [Claude Code memory docs](https://code.claude.com/docs/en/memory).

## Nix

### Start a temporary Nix shell environment

```sh
nix-shell --command zsh -p go
```
