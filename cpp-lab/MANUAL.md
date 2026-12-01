# cpp-lab: C++ debugging and live assembly for LazyVim

cpp-lab is one plugin file plus a few LazyVim extras. It turns Neovim into a C++ workbench where you can:

- **Edit** with clangd (completion, diagnostics, go-to-definition)
- **Build** single files or CMake projects, with errors going to the quickfix list
- **Debug** by stepping line by line or **instruction by instruction**
- **Watch the assembly live** while you debug, in a disassembly pane that follows the program counter
- **Explore codegen** with Compiler Explorer (godbolt.org), or offline with your own compiler

---

## 1. Install

```bash
cd cpp-lab
./install.sh               # or: ./install.sh --with-cmake
```

The installer:

1. Backs up `~/.config/nvim/lazyvim.json`.
2. Turns on the LazyVim extras `dap.core` and `lang.clangd` (plus `lang.cmake` with `--with-cmake`).
3. Copies `cpp-lab.lua` to `~/.config/nvim/lua/plugins/`.
4. Checks your toolchain and prints anything that's missing.

Next, start `nvim`. lazy.nvim installs the plugins, and Mason installs **clangd** and **codelldb**. Wait for the installs to finish, then restart once.

**Requirements:** Neovim ≥ 0.11.2 (LazyVim's minimum), `g++` or `clang++`, and `curl` for Godbolt. These are optional: `gdb` ≥ 14 (an alternative debugger), `c++filt` (from binutils) and `cmake`.

**Uninstall:** `./install.sh --uninstall` removes the plugin file. It also turns off the extras cpp-lab enabled, but leaves alone any you already had. Afterwards, run `:Lazy clean` in Neovim.

---

## 2. Quick start (2 minutes)

```bash
nvim examples/demo.cpp
```

1. Press `<Space>Cd` (Build & Debug). The file is compiled with `-g -O0` into `build/demo`, and the debugger starts and **stops at `main`**.
2. The debug UI opens:

```
┌ scopes / registers ┬────────── your source ──────────┬─ disassembly ─┐
│ stack              │  ▶ int result = sum_of_squares… │ ▶ mov rax,... │
│ watches            │                                 │   mov [rbp-8] │
│ breakpoints        │                                 │   xor eax,eax │
├────────────────────┴──── REPL  │  program console ───┴───────────────┤
```

3. Press `F10` to step over a line. Notice that the disassembly pane jumps several instructions.
4. Press `F7` to step into **one instruction**. The `▶` marker in the disassembly moves by one.
5. Expand **Registers** in the Scopes pane to see `rax`, `rip` and the rest change as you step.
6. Press `Shift-F5` (or `<Space>dt`) to stop.

---

## 3. Keymaps

### Debugging (F-keys, available anywhere)

| Key | Action |
|---|---|
| `F5` | Start or continue (pick a launch configuration if nothing is running) |
| `Shift-F5` | Stop the debug session |
| `F9` | Toggle a breakpoint |
| `F10` | Step over (one **source line**) |
| `F11` | Step into (one **source line**) |
| `Shift-F11` | Step out of the current function |
| `F6` | Step over one **machine instruction** (`call`s run to completion) |
| `F7` | Step into one **machine instruction** (follows `call`s) |
| `F8` | Run to cursor |

> Some terminals send odd codes for Shift+F-keys. If `Shift-F5` or `Shift-F11` don't work, use LazyVim's `<Space>dt` (terminate) and `<Space>do` (step out).

### C++ lab (`<Space>C`)

| Key | Action |
|---|---|
| `<Space>Cb` | **Build**: the current file, or `cmake --build build` in a CMake project |
| `<Space>Cd` | **Build & Debug**: build, then launch and stop at `main` |
| `<Space>Cu` | Toggle the debug UI |
| `<Space>Ca` | Open the live disassembly in its own vertical split |
| `<Space>Cr` | Pop up Scopes/Registers in a floating window |
| `<Space>Cs` | **Show asm** with your local compiler, in a side split (offline) |
| `<Space>Cg` | **Godbolt**: compile the buffer (or a visual selection) on godbolt.org |
| `<Space>CG` | Godbolt live mode: recompile on every save |
| `<Space>Cf` | Set the flags used to build for debugging |
| `<Space>CF` | Set the flags used for `<Space>Cs` |

### LazyVim's own debug maps (`<Space>d`, still available)

| Key | Action |
|---|---|
| `<Space>db` / `<Space>dB` | Breakpoint / conditional breakpoint |
| `<Space>dc` / `<Space>da` | Continue / run with arguments |
| `<Space>dC` | Run to cursor |
| `<Space>di` `<Space>dO` `<Space>do` | Step into / over / out |
| `<Space>dj` / `<Space>dk` | Move down / up the call stack |
| `<Space>dr` | Toggle the REPL |
| `<Space>de` | Evaluate the expression under the cursor or the selection |
| `<Space>dw` | Hover widget |
| `<Space>dt` | Terminate |

---

## 4. Workflows

### 4.1 Single-file experiments
Open `foo.cpp` and press `<Space>Cd`. The binary goes to `build/foo` (relative to Neovim's working directory). Build errors open in the quickfix list (`]q` / `[q` to jump between them).

### 4.2 CMake projects
Start Neovim **at the project root** (where `CMakeLists.txt` is).

- `<Space>Cb` runs `cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug -DCMAKE_EXPORT_COMPILE_COMMANDS=ON` the first time, then `cmake --build build`.
- `<Space>Cd` builds, then asks for the executable path (e.g. `build/myapp`). The prompt remembers what you typed.
- If you installed with `--with-cmake`, you also get cmake-tools.nvim's `:CMakeSelectLaunchTarget`, `:CMakeDebug` and related commands.

The `compile_commands.json` exported in `build/` is what clangd needs to understand your include paths. If clangd still shows bogus errors, symlink it to the project root: `ln -s build/compile_commands.json .`

### 4.3 Stepping through assembly
- The **disassembly pane** shows about 20 instructions before and 30 after the current one, re-centered at every stop. `▶` marks the next instruction to execute.
- `F6` and `F7` step by instruction. Its winbar also has clickable **Over** and **Into** buttons.
- Breakpoints are set from the *source* buffer (`F9`). To break at an address, use the REPL (`<Space>dr`):
  - codelldb: `breakpoint set --address 0x401136`
  - gdb: `break *0x401136`
- Look at an arbitrary address: `:DapDisasmSetMemref 0x401136`. Go back to following the program counter with `:DapDisasmSetMemref -1`.

### 4.4 Registers and memory
- **Registers** appear as a group in the Scopes pane, with both codelldb and gdb.
- To read memory, open the REPL (`<Space>dr`). Prefix commands with a backtick in codelldb:
  - codelldb: `` `memory read --size 4 --format x --count 8 &values ``, `` `register read rax rip ``
  - gdb: `x/8xw &values`, `info registers rax rip`
- Watches pane: move into it, enter insert mode (`i`), type an expression such as `values[2]` and press Enter. Press `e` to edit a watch and `d` to delete one.

### 4.5 "What does this compile to?"
**Offline: `<Space>Cs`.** Compiles the current file with `-S` using **your** compiler, removes assembler noise, demangles the names and shows the result in a side split. Use `<Space>CF` to compare `-O0`, `-O2`, `-O3 -march=native` and so on. Press it again to refresh.

**Godbolt: `<Space>Cg`.** Sends the buffer (or a visual selection) to godbolt.org. Source and assembly lines are color-linked. Useful commands:

```vim
:CECompile                                         " no args: choose a compiler from a list
:CECompile compiler=g141 flags=-O2\ -std=c++20     " or give a compiler id and flags directly
:CECompile binary=true                             " show opcodes and addresses
:CECompile!                                        " open a second asm window, to compare compilers
:CEShowTooltip                                     " (in the asm buffer) explain the instruction under the cursor
:CEGotoLabel                                       " (in the asm buffer) jump to the label under the cursor
:CEOpenWebsite                                     " open the same session in your browser
```

> ⚠️ `<Space>Cg` **uploads your source to godbolt.org**. Use `<Space>Cs` for code you can't share.

### 4.6 Edit → rebuild → re-debug loop
There is no Edit and Continue. When you change code: `Shift-F5` to stop, then `<Space>Cd`. Breakpoints are kept between sessions.

---

## 5. Choosing a debugger backend

| | codelldb (default) | gdb ≥ 14 |
|---|---|---|
| Installed by | Mason, automatically | your OS package manager |
| Best on | Linux, macOS, Windows | Linux |
| Stop at `main` | ✓ (one-shot breakpoint) | ✓ (built in) |
| Instruction stepping and disassembly | ✓ | ✓ |
| REPL dialect | LLDB commands, prefixed with a backtick | GDB commands |

Switch the backend for `<Space>Cd` with `:CppLabAdapter gdb` or `:CppLabAdapter codelldb`. With `F5` you can pick **Launch file** (codelldb), **Attach to process** (codelldb) or **Launch (GDB)** directly.

---

## 6. Settings

Put these in `~/.config/nvim/lua/config/options.lua`, or set them at runtime with `:let g:...`.

| Variable | Default | Meaning |
|---|---|---|
| `vim.g.cpplab_cxx` | `g++`, otherwise `clang++` | Compiler for single-file builds and `<Space>Cs` |
| `vim.g.cpplab_debug_flags` | `-std=c++20 -g -O0 -fno-omit-frame-pointer -Wall -Wextra` | Flags for single-file debug builds |
| `vim.g.cpplab_asm_flags` | `-std=c++20 -O1` | Flags for `<Space>Cs` |
| `vim.g.cpplab_build_dir` | `build` | Output directory |
| `vim.g.cpplab_adapter` | `codelldb` | `codelldb` or `gdb`, for `<Space>Cd` |
| `vim.g.cpplab_stop_at_main` | `true` | Stop at `main` after `<Space>Cd` |
| `vim.g.cpplab_intel` | `true` | Intel syntax on x86 (set `false` for AT&T) |

To change the panel layout, sizes or disassembly columns (for example, adding raw opcode bytes with `"instructionBytes"`), edit the `nvim-dap-ui` section of `cpp-lab.lua`.

---

## 7. Troubleshooting

| Symptom | Fix |
|---|---|
| Disassembly pane is empty | It only fills in while the program is **stopped**. Press `F9` on a line or use `<Space>Cd` (stops at `main`). |
| "Element disassembly already exists" | You set up nvim-dap-disasm somewhere else as well. Remove the duplicate. |
| Breakpoint shows as rejected, or the debugger never stops | The binary was built without `-g`, or is stale. Rebuild with `<Space>Cb`. Optimized code (`-O2`) may skip lines, so debug at `-O0`. |
| `codelldb` not found | Run `:Mason` and check that codelldb is installed. `:checkhealth` can help. |
| clangd marks every `#include` as an error | Generate `compile_commands.json` (CMake does it automatically; see 4.2). For Makefiles, use `bear -- make`. |
| Godbolt commands fail | Run `:checkhealth compiler-explorer` and check that `curl` is installed and you're online. |
| F-keys do nothing in tmux | Add `set -g xterm-keys on` to `~/.tmux.conf`, or use the `<Space>d…` equivalents. |
| macOS: codelldb won't start | Allow it under System Settings → Privacy & Security, then try again. |

---

## 8. What's inside

| Piece | Role |
|---|---|
| LazyVim `dap.core` extra | nvim-dap, nvim-dap-ui, inline variable values, Mason integration |
| LazyVim `lang.clangd` extra | clangd LSP, the codelldb adapter and its launch configs |
| `nvim-dap-disasm` | Live disassembly pane and instruction stepping |
| `compiler-explorer.nvim` | Godbolt integration |
| `cpp-lab.lua` | Glue: layout, GDB adapter, build helpers, local asm view, keymaps |
