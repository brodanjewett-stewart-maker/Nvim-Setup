-- cpp-lab.lua — C++ step-debugging + live assembly, bolted onto LazyVim.
--
-- Drop this file in ~/.config/nvim/lua/plugins/ and enable these LazyVim extras
-- (install.sh does both for you):
--   lazyvim.plugins.extras.dap.core
--   lazyvim.plugins.extras.lang.clangd
--
-- Everything here lives under <leader>C ("C++ lab") plus F-keys, so it does not
-- clash with LazyVim's own <leader>d debug maps (which still work).

-- ---------------------------------------------------------------------------
-- Settings (override in options.lua or at runtime with :let / :CppLabFlags)
-- ---------------------------------------------------------------------------
local function cxx()
  if vim.g.cpplab_cxx then
    return vim.g.cpplab_cxx
  end
  return vim.fn.executable("g++") == 1 and "g++" or "clang++"
end

local function debug_flags()
  return vim.g.cpplab_debug_flags or "-std=c++20 -g -O0 -fno-omit-frame-pointer -Wall -Wextra"
end

local function asm_flags()
  return vim.g.cpplab_asm_flags or "-std=c++20 -O1"
end

local function build_dir()
  return vim.g.cpplab_build_dir or "build"
end

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
local M = {}

local function is_x86()
  return (vim.uv or vim.loop).os_uname().machine:match("x86") ~= nil
end

local function is_cmake_project()
  return vim.fn.filereadable(vim.fn.getcwd() .. "/CMakeLists.txt") == 1
end

--- Path of the binary built from the current single file.
local function single_file_binary()
  local stem = vim.fn.expand("%:t:r")
  return vim.fn.getcwd() .. "/" .. build_dir() .. "/" .. stem
end

--- Build. Errors go to the quickfix list. Returns true on success.
function M.build()
  vim.cmd("silent! wall")
  local cmd
  if is_cmake_project() then
    local bd = build_dir()
    if vim.fn.isdirectory(bd) == 0 then
      cmd = ("cmake -S . -B %s -DCMAKE_BUILD_TYPE=Debug -DCMAKE_EXPORT_COMPILE_COMMANDS=ON && cmake --build %s"):format(bd, bd)
    else
      cmd = ("cmake --build %s"):format(bd)
    end
  else
    local file = vim.fn.expand("%:p")
    if file == "" or (vim.bo.filetype ~= "cpp" and vim.bo.filetype ~= "c") then
      vim.notify("cpp-lab: open a .cpp file first (or run from a CMake project root)", vim.log.levels.WARN)
      return false
    end
    vim.fn.mkdir(build_dir(), "p")
    cmd = ("%s %s %s -o %s"):format(
      cxx(),
      debug_flags(),
      vim.fn.shellescape(file),
      vim.fn.shellescape(single_file_binary())
    )
  end

  vim.notify("cpp-lab: " .. cmd)
  local out = vim.fn.systemlist(cmd .. " 2>&1")
  local ok = vim.v.shell_error == 0
  vim.fn.setqflist({}, "r", {
    title = "cpp-lab build",
    lines = out,
    efm = "%f:%l:%c: %trror: %m,%f:%l:%c: %tarning: %m,%f:%l:%c: note: %m,%-G%.%#",
  })
  if ok then
    vim.notify("cpp-lab: build OK", vim.log.levels.INFO)
    vim.cmd("cclose")
  else
    vim.notify("cpp-lab: build FAILED (see quickfix)", vim.log.levels.ERROR)
    vim.cmd("copen")
  end
  return ok
end

--- Build, then start debugging.
--- Single file: launches the binary it just built, stopping at main.
--- CMake: falls back to the normal launch prompt (path to executable).
function M.build_and_debug()
  if not M.build() then
    return
  end
  local dap = require("dap")
  if is_cmake_project() then
    dap.continue()
    return
  end
  local stop_at_main = vim.g.cpplab_stop_at_main ~= false
  local use_gdb = vim.g.cpplab_adapter == "gdb"
  local config = {
    type = use_gdb and "gdb" or "codelldb",
    request = "launch",
    name = "cpp-lab: " .. vim.fn.expand("%:t"),
    program = single_file_binary(),
    cwd = vim.fn.getcwd(),
  }
  if use_gdb then
    config.stopAtBeginningOfMainSubprogram = stop_at_main
  else
    if is_x86() and vim.g.cpplab_intel ~= false then
      config.initCommands = { "settings set target.x86-disassembly-flavor intel" }
    end
    if stop_at_main then
      -- LLDB command run after the target is created, before it starts
      config.preRunCommands = { "breakpoint set --name main --one-shot true" }
    end
  end
  dap.run(config)
end

--- Offline "Compiler Explorer": compile the current file to assembly locally
--- and show it in a vertical split (demangled, Intel syntax on x86).
function M.local_asm()
  vim.cmd("silent! write")
  local file = vim.fn.expand("%:p")
  local intel = (is_x86() and vim.g.cpplab_intel ~= false) and " -masm=intel" or ""
  local cmd = ("%s %s%s -S -fno-asynchronous-unwind-tables -fno-exceptions -o - %s 2>&1"):format(
    cxx(), asm_flags(), intel, vim.fn.shellescape(file))
  if vim.fn.executable("c++filt") == 1 then
    cmd = "(" .. cmd .. ") | c++filt"
  end
  local lines = vim.fn.systemlist(cmd)
  -- drop assembler noise (.cfi/.file/.ident etc.), keep labels and instructions
  local filtered = {}
  for _, l in ipairs(lines) do
    if not l:match("^%s*%.cfi") and not l:match("^%s*%.file") and not l:match("^%s*%.ident")
      and not l:match("^%s*%.section%s+%.note") and not l:match("^%s*%.loc")
    then
      table.insert(filtered, l)
    end
  end

  local name = "cpp-lab://asm/" .. vim.fn.expand("%:t")
  local buf = vim.fn.bufnr(name)
  if buf == -1 then
    buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf, name)
    vim.bo[buf].buftype = "nofile"
    vim.bo[buf].filetype = "asm"
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, filtered)
  vim.bo[buf].modifiable = false
  if vim.fn.bufwinid(buf) == -1 then
    vim.cmd("vsplit")
    vim.api.nvim_win_set_buf(0, buf)
    vim.cmd("wincmd p")
  end
  vim.notify("cpp-lab: " .. asm_flags() .. "  (change with :CppLabFlags asm)")
end

function M.set_flags(kind)
  if kind == "asm" then
    vim.g.cpplab_asm_flags = vim.fn.input("Assembly flags: ", asm_flags())
  else
    vim.g.cpplab_debug_flags = vim.fn.input("Debug build flags: ", debug_flags())
  end
end

_G.CppLab = M

-- ---------------------------------------------------------------------------
-- Plugin specs
-- ---------------------------------------------------------------------------
return {
  -- Extra treesitter parsers for nicer assembly highlighting
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "c", "cpp", "asm", "disassembly" } },
  },

  -- nvim-dap: add a GDB adapter (GDB >= 14 speaks DAP natively) next to codelldb
  {
    "mfussenegger/nvim-dap",
    opts = function()
      local dap = require("dap")
      if vim.fn.executable("gdb") == 1 and not dap.adapters.gdb then
        local args = { "--interpreter=dap", "--eval-command", "set print pretty on" }
        if is_x86() and vim.g.cpplab_intel ~= false then
          vim.list_extend(args, { "--eval-command", "set disassembly-flavor intel" })
        end
        dap.adapters.gdb = { type = "executable", command = "gdb", args = args }
        for _, lang in ipairs({ "c", "cpp" }) do
          dap.configurations[lang] = dap.configurations[lang] or {}
          table.insert(dap.configurations[lang], {
            name = "Launch (GDB)",
            type = "gdb",
            request = "launch",
            program = function()
              return vim.fn.input("Path to executable: ", vim.fn.getcwd() .. "/", "file")
            end,
            cwd = "${workspaceFolder}",
            stopAtBeginningOfMainSubprogram = false,
          })
        end
      end
    end,
    -- stylua: ignore
    keys = {
      { "<F5>",    function() require("dap").continue() end,  desc = "Debug: Continue / Start" },
      { "<S-F5>",  function() require("dap").terminate() end, desc = "Debug: Stop" },
      { "<F9>",    function() require("dap").toggle_breakpoint() end, desc = "Debug: Toggle Breakpoint" },
      { "<F10>",   function() require("dap").step_over() end, desc = "Debug: Step Over (line)" },
      { "<F11>",   function() require("dap").step_into() end, desc = "Debug: Step Into (line)" },
      { "<S-F11>", function() require("dap").step_out() end,  desc = "Debug: Step Out" },
      { "<F6>",    function() require("dap").step_over({ granularity = "instruction" }) end, desc = "Debug: Step Over (instruction)" },
      { "<F7>",    function() require("dap").step_into({ granularity = "instruction" }) end, desc = "Debug: Step Into (instruction)" },
      { "<F8>",    function() require("dap").run_to_cursor() end, desc = "Debug: Run to Cursor" },
    },
  },

  -- nvim-dap-ui: layout with a dedicated disassembly column on the right
  {
    "rcarriga/nvim-dap-ui",
    dependencies = {
      { url = "https://codeberg.org/Jorenar/nvim-dap-disasm", name = "nvim-dap-disasm", lazy = true },
    },
    opts = {
      layouts = {
        {
          position = "left",
          size = 45,
          elements = {
            { id = "scopes", size = 0.45 }, -- locals, and with codelldb/gdb a "Registers" group
            { id = "stacks", size = 0.25 },
            { id = "watches", size = 0.15 },
            { id = "breakpoints", size = 0.15 },
          },
        },
        {
          position = "right",
          size = 60,
          elements = { { id = "disassembly", size = 1.0 } },
        },
        {
          position = "bottom",
          size = 10,
          elements = { { id = "repl", size = 0.5 }, { id = "console", size = 0.5 } },
        },
      },
    },
    -- Replaces LazyVim's config for this plugin (same behaviour + disassembly registration)
    config = function(_, opts)
      local dap = require("dap")
      local dapui = require("dapui")
      dapui.setup(opts)
      -- must run after dapui.setup so the "disassembly" element can register
      require("dap-disasm").setup({
        dapui_register = true,
        dapview_register = false,
        winbar = {
          enabled = true,
          labels = { step_into = "Into [F7]", step_over = "Over [F6]", step_back = "Back" },
          order = { "step_over", "step_into" },
        },
        ins_before_memref = 20,
        ins_after_memref = 30,
        columns = { "address", "instruction" }, -- add "instructionBytes" for raw opcodes
      })
      dap.listeners.after.event_initialized["dapui_config"] = function() dapui.open({}) end
      dap.listeners.before.event_terminated["dapui_config"] = function() dapui.close({}) end
      dap.listeners.before.event_exited["dapui_config"] = function() dapui.close({}) end
    end,
  },

  -- Compiler Explorer (godbolt.org) inside Neovim
  {
    "krady21/compiler-explorer.nvim",
    cmd = { "CECompile", "CECompileLive", "CEFormat", "CEAddLibrary", "CELoadExample",
            "CEOpenWebsite", "CEDeleteCache", "CEShowTooltip", "CEGotoLabel" },
    opts = {
      line_match = { highlight = true, jump = false },
      split = "vsplit",
      open_qflist = true,
    },
  },

  -- which-key group + the <leader>C maps
  {
    "folke/which-key.nvim",
    opts = { spec = { { "<leader>C", group = "C++ lab", icon = "" } } },
  },
  {
    "LazyVim/LazyVim",
    -- stylua: ignore
    keys = {
      { "<leader>Cb", function() CppLab.build() end,           desc = "Build (file or CMake)" },
      { "<leader>Cd", function() CppLab.build_and_debug() end, desc = "Build & Debug" },
      { "<leader>Cu", function() require("dapui").toggle({}) end, desc = "Toggle debug UI" },
      { "<leader>Ca", "<cmd>vertical DapDisasm<cr>",          desc = "Disassembly split (live)" },
      { "<leader>Cr", function() require("dapui").float_element("scopes", { enter = true }) end, desc = "Scopes/Registers float" },
      { "<leader>Cs", function() CppLab.local_asm() end,       desc = "Show asm (local compiler)" },
      { "<leader>Cg", "<cmd>CECompile<cr>",                    desc = "Godbolt: compile", mode = { "n", "x" } },
      { "<leader>CG", "<cmd>CECompileLive<cr>",                desc = "Godbolt: live on save" },
      { "<leader>Cf", function() CppLab.set_flags("debug") end, desc = "Set debug build flags" },
      { "<leader>CF", function() CppLab.set_flags("asm") end,   desc = "Set asm flags" },
    },
    init = function()
      vim.api.nvim_create_user_command("CppLabFlags", function(o)
        CppLab.set_flags(o.args == "asm" and "asm" or "debug")
      end, { nargs = "?", complete = function() return { "debug", "asm" } end })
      vim.api.nvim_create_user_command("CppLabAdapter", function(o)
        vim.g.cpplab_adapter = o.args
        vim.notify("cpp-lab: Build & Debug now uses " .. o.args)
      end, { nargs = 1, complete = function() return { "codelldb", "gdb" } end })
    end,
  },
}
