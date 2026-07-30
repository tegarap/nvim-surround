-- surround.lua - Surroundings for Neovim
-- Ported from Tim Pope's surround.vim (v2.2)
-- https://github.com/tpope/vim-surround

if vim.g.loaded_surround then
  return
end
vim.g.loaded_surround = 1

local M = {}

-- State
M._last_del = ""

-- {{{ Close match helper (must be before wrap)

local function closematch(str)
  local tail = str:match("[^%[%](){}<>]*.$") or ""
  if tail:match("^%[") then
    return "]"
  elseif tail:match("^%(") then
    return ")"
  elseif tail:match("^{") then
    return "}"
  elseif tail:match("^<") then
    return ">"
  else
    return ""
  end
end

-- }}}

-- {{{ Input functions

local function getchar()
  local c = vim.fn.getchar()
  if type(c) == "number" then
    c = vim.fn.nr2char(c)
  end
  return c
end

local function inputtarget()
  local c = getchar()
  while c:match("^%d+$") do
    c = c .. getchar()
  end
  if c == " " then
    c = c .. getchar()
  end
  if c == "\27" or c == "\3" or c == "" then
    return ""
  end
  return c
end

local function inputreplacement()
  local c = getchar()
  if c == " " then
    c = c .. getchar()
  end
  if c == "\27" or c == "\3" then
    return ""
  end
  return c
end

local function beep()
  vim.cmd("norm! \27")  -- Escape key (byte 27)
  return ""
end

local function redraw()
  vim.cmd("redraw")
  return ""
end

-- }}}

-- {{{ Wrapping functions

local function extractbefore(str)
  if str:find("\r") then
    return str:match(".*\r") or ""
  else
    return str:match(".*\n") or ""
  end
end

local function extractafter(str)
  if str:find("\r") then
    return str:match("\r(.*)") or ""
  else
    return str:match("\n(.*)") or ""
  end
end

local function fixindent(str, spc)
  local sw = vim.bo.shiftwidth
  local et = vim.bo.expandtab
  local ts = vim.bo.tabstop

  str = str:gsub("\t", string.rep(" ", sw))
  spc = spc:gsub("\t", string.rep(" ", sw))
  -- Insert spc after each newline and at start of string
  -- Matches position before each char, captures preceding newline if present
  local result = ""
  local pos = 1
  while pos <= #str do
    local char = str:sub(pos, pos)
    if pos == 1 or str:sub(pos - 1, pos - 1) == "\n" then
      result = result .. spc
    end
    result = result .. char
    pos = pos + 1
  end
  str = result

  if not et then
    str = str:gsub(string.rep(" ", ts), "\t")
  end
  return str
end

local function process(string)
  local repl = {}
  for i = 0, 7 do
    repl[i] = ""
    local char = vim.fn.nr2char(i)
    local m = string:match(char .. ".-\0" .. char)
    if m and m ~= "" then
      m = m:sub(2):gsub("\r.*", "")
      local prompt = m:match("%w+$") and (m .. ": ") or m
      repl[i] = vim.fn.input(prompt)
    end
  end

  local s = ""
  local i = 1
  while i <= #string do
    local char = string:sub(i, i)
    local charcode = string.byte(char)
    if charcode < 8 then
      local next_pos = string:find(char, i + 1, true)
      if not next_pos then
        s = s .. char
      else
        local insertion = repl[charcode]
        local subs = string:sub(i + 1, next_pos - 1)
        subs = subs:match("\r.*") or ""
        while subs:match("^\r.*\r") do
          local sub = subs:match("^\r([^\r]*\r[^\r]*)")
          subs = subs:sub(#sub + 2)
          local r = sub:find("\r")
          local before = sub:sub(1, r - 1)
          local after = sub:sub(r + 1)
          insertion = insertion:gsub(before, after)
        end
        s = s .. insertion
        i = next_pos
      end
    else
      s = s .. char
    end
    i = i + 1
  end
  return s
end

local function wrap(str, char, type, removed, special)
  local keeper = str
  local newchar = char
  local linemode = type == "V"
  local before = ""
  local after = ""
  local initspaces = ""

  if type == "V" then
    initspaces = keeper:match("^%s*") or ""
  else
    local line = vim.fn.getline(".")
    initspaces = line:match("^%s*") or ""
  end

  local pairs_str = "b()B{}r[]a<>"
  local extraspace = ""

  if newchar:match("^ ") then
    newchar = newchar:sub(2)
    extraspace = " "
  end

  local idx = pairs_str:find(newchar, 1, true)

  if newchar == " " then
    before = ""
    after = ""
  elseif vim.b["surround_" .. string.byte(newchar)] then
    local all = process(vim.b["surround_" .. string.byte(newchar)])
    before = extractbefore(all)
    after = extractafter(all)
  elseif vim.g["surround_" .. string.byte(newchar)] then
    local all = process(vim.g["surround_" .. string.byte(newchar)])
    before = extractbefore(all)
    after = extractafter(all)
  elseif newchar == "p" then
    before = "\n"
    after = "\n\n"
  elseif newchar == "s" then
    before = " "
    after = ""
  elseif newchar == ":" then
    before = ":"
    after = ""
  elseif newchar:match("[tT\20<]") then -- t, T, <C-T> (byte 20), <
    local dounmapb = false
    if vim.fn.maparg(">", "c") == "" then
      dounmapb = true
      vim.cmd('cnoremap > ><CR>')
    end

    local default = ""
    if newchar == "T" then
      default = M._last_del:match("<(.-)>") or ""
    end

    local tag = vim.fn.input("<", default)
    if dounmapb then
      vim.cmd("silent! cunmap >")
    end

    if tag ~= "" then
      local keepAttributes = not tag:match(">$")
      tag = tag:gsub(">*$", "")

      local attributes = ""
      if keepAttributes then
        attributes = removed:match("<[^ \t\n]+%s*(.-)>") or ""
      end

      if tag:match("/$") then
        tag = tag:gsub("/$", "")
        before = "<" .. tag .. attributes .. " />"
        after = ""
      else
        before = "<" .. tag .. attributes .. ">"
        after = "</" .. tag:match("^%S+") .. ">"
      end

      if newchar == "\20" then -- <C-T>
        if type == "v" or type == "V" then
          before = before .. "\n\t"
        end
        if type == "v" then
          after = "\n" .. after
        end
      end
    end
  elseif newchar == "l" or newchar == "\\" then
    local env = vim.fn.input("\\begin{")
    if env ~= "" then
      local fullenv = "{" .. env .. closematch("{" .. env)
      before = "\\begin" .. fullenv
      after = "\\end" .. fullenv:match("^(.-)%}") .. "}"
    end
  elseif newchar == "f" or newchar == "F" then
    local fnc = vim.fn.input("function: ")
    if fnc ~= "" then
      before = fnc:gsub("%($", "") .. "("
      after = ")"
      if newchar == "F" then
        before = before .. " "
        after = " " .. after
      end
    end
  elseif newchar == "\6" then -- <C-F> (byte 6)
    local fnc = vim.fn.input("function: ")
    before = "(" .. fnc .. " "
    after = ")"
  elseif idx then
    local spc = (idx % 3) == 1 and " " or ""
    local base = math.floor(idx / 3) * 3
    before = pairs_str:sub(base + 1, base + 1) .. spc
    after = spc .. pairs_str:sub(base + 3, base + 3)
  elseif newchar == "\27" or newchar == "\29" then -- <C-[> or <C-]>
    before = "{\n\t"
    after = "\n}"
  elseif not newchar:match("%a") then
    before = newchar
    after = newchar
  else
    before = ""
    after = ""
  end

  after = after:gsub("\n", "\n" .. initspaces)

  if type == "V" or (special and type == "v") then
    before = before:gsub(" +$", "")
    after = after:gsub("^ +", "")
    if not after:match("^\n") then
      after = initspaces .. after
    end
    if not keeper:match("\n$") and not after:match("^\n") then
      keeper = keeper .. "\n"
    elseif keeper:match("\n$") and after:match("^\n") then
      after = after:sub(2)
    end
    if not keeper:match("^\n") and not before:match("\n%s*$") then
      before = before .. "\n"
      if special then
        before = before .. "\t"
      end
    elseif keeper:match("^\n") and before:match("\n%s*$") then
      keeper = keeper:sub(2)
    end
    if type == "V" and keeper:match("\n%s*\n$") then
      keeper = keeper:sub(1, -2)
    end
  end

  if type == "V" then
    before = initspaces .. before
  end

  if before:match("\n%s*$") then
    if type == "v" then
      keeper = initspaces .. keeper
    end
    local padding = before:match("\n(%s*)$") or ""
    before = before:gsub("\n%s*$", "\n")
    keeper = fixindent(keeper, padding)
  end

  if type == "V" then
    keeper = before .. keeper .. after
  elseif type:match("^\22") then -- <C-V> (byte 22)
    local repl = before:gsub("[\\~]", "\\%0") .. "\\1" .. after:gsub("[\\~]", "\\%0")
    repl = repl:gsub("\n", " ")
    keeper = (keeper .. "\n"):gsub("(.-)(\n)", repl .. "\n")
    keeper = keeper:gsub("\n$", "")
  else
    keeper = before .. extraspace .. keeper .. extraspace .. after
  end

  return keeper
end

local function wrapreg(reg, char, removed, special)
  local orig = vim.fn.getreg(reg)
  local regtype = vim.fn.getregtype(reg)
  local type = regtype:gsub("%d+$", "")
  local new = wrap(orig, char, type, removed, special)
  vim.fn.setreg(reg, new, type)
end

-- }}}

-- {{{ Insert mode surround

function M.insert(linemode)
  linemode = linemode or 0
  local char = inputreplacement()
  while char == "\13" or char == "\19" do -- <CR> or <C-S>
    linemode = linemode + 1
    char = inputreplacement()
  end
  if char == "" then
    return ""
  end

  local cb_save = vim.o.clipboard
  vim.o.clipboard = vim.o.clipboard:gsub("unnamedplus", ""):gsub("unnamed", "")
  local reg_save = vim.fn.getreg('"')
  local reg_type = vim.fn.getregtype('"')

  vim.fn.setreg('"', "\26", "v") -- <C-Z> as placeholder
  wrapreg('"', char, "", linemode > 0)

  if linemode and vim.fn.getreg('"'):match("^%s*\n(.+)") then
    local content = vim.fn.getreg('"'):match("^%s*\n(.+)") or ""
    vim.fn.setreg('"', content, vim.fn.getregtype('"'))
  end

  if vim.g.surround_insert_tail then
    vim.fn.setreg('"', vim.g.surround_insert_tail, "a" .. vim.fn.getregtype('"'))
  end

  if vim.o.virtualedit ~= "all" and vim.fn.col(".") >= vim.fn.col("$") then
    if vim.o.virtualedit == "insert" then
      local extra_cols = vim.fn.virtcol(".") - vim.fn.virtcol("$")
      if extra_cols > 0 then
        local spaces = string.rep(" ", extra_cols)
        vim.fn.setreg('"', spaces, "v")
        vim.cmd('norm! ""p')
      end
    end
    vim.cmd('norm! ""p')
  else
    vim.cmd('norm! ""P')
  end

  if linemode then
    M.reindent()
  end

  vim.cmd("norm! `]")
  vim.fn.search("\26", "bW")
  vim.fn.setreg('"', reg_save, reg_type)
  vim.o.clipboard = cb_save

  return "\127" -- <Del>
end

-- }}}

-- {{{ Reindent

function M.reindent()
  local indent_opt = vim.b.surround_indent
  if indent_opt == nil then
    indent_opt = vim.g.surround_indent
  end
  if indent_opt == nil then
    indent_opt = 1
  end

  if indent_opt == 1 and (vim.bo.equalprg ~= "" or vim.bo.indentexpr ~= "" or vim.bo.cindent or vim.bo.smartindent or vim.bo.lisp) then
    vim.cmd("silent norm! '[=']")
  end
end

-- }}}

-- {{{ Do surround

function M.dosurround(...)
  local args = {...}
  local scount = vim.v.count1
  local char = args[1] or inputtarget()
  local spc = ""

  if char:match("^%d+") then
    scount = scount * tonumber(char:match("^%d+"))
    char = char:gsub("^%d+", "")
  end

  if char:match("^ ") then
    char = char:sub(2)
    spc = 1
  end

  if char == "a" then
    char = ">"
  end
  if char == "r" then
    char = "]"
  end

  local newchar = ""
  if #args > 1 then
    newchar = args[2]
    if newchar == "\27" or newchar == "\3" or newchar == "" then
      return beep()
    end
  end

  local cb_save = vim.o.clipboard
  vim.o.clipboard = vim.o.clipboard:gsub("unnamedplus", ""):gsub("unnamed", "")
  local original = vim.fn.getreg('"')
  local otype = vim.fn.getregtype('"')
  vim.fn.setreg('"', "")

  local strcount = scount == 1 and "" or tostring(scount)

  if char == "/" then
    vim.cmd("norm! " .. strcount .. "[/d" .. strcount .. "]/")
  elseif char:match("[%p%s]") and not char:match("[%[%](){}<>%'\"`]") then
    vim.cmd("norm! T" .. char)
    if vim.fn.getline("."):sub(vim.fn.col(".")) == char then
      vim.cmd("norm! l")
    end
    vim.cmd("norm! dt" .. char)
  else
    vim.cmd("norm! d" .. strcount .. "i" .. char)
  end

  local keeper = vim.fn.getreg('"')
  local okeeper = keeper

  if keeper == "" then
    vim.fn.setreg('"', original, otype)
    vim.o.clipboard = cb_save
    return ""
  end

  local oldline = vim.fn.getline(".")
  local oldlnum = vim.fn.line(".")

  if char == "p" then
    vim.fn.setreg('"', "", "V")
  elseif char == "s" or char == "w" or char == "W" then
    vim.fn.setreg('"', "")
  elseif char:match("[\"'`]") then
    vim.cmd("norm! i \\[Esc\\]d2i" .. char)
    vim.fn.setreg('"', vim.fn.getreg('"'):gsub(" ", ""))
  elseif char == "/" then
    vim.cmd('norm! "_x')
    vim.fn.setreg('"', "/**/", "c")
    keeper = keeper:gsub("^/%*%s=?", ""):gsub("%s?%*$", "")
  elseif char:match("[%p%s]") and not char:match("[%[%](){}<>]") then
    vim.cmd("norm! F" .. char)
    vim.cmd("norm! df" .. char)
  else
    vim.fn.search("\\m.", "bW")
    vim.cmd("norm! da" .. char)
  end

  local removed = vim.fn.getreg('"')
  local rem2 = removed:match("[^\n]*") or ""
  local oldhead = oldline:sub(1, #oldline - #rem2)
  local oldtail = oldline:sub(#oldline - #rem2 + 1)
  local regtype = vim.fn.getregtype('"')

  if char:match("[(%[{<T]") or spc then
    keeper = keeper:gsub("^%s+", ""):gsub("%s+$", "")
  end

  local pcmd = "p"
  if vim.fn.col("']") == vim.fn.col("$") and vim.fn.virtcol(".") + 1 == vim.fn.virtcol("$") then
    if oldhead:match("^%s*$") and #args < 2 then
      local pattern = "^%s*\n" .. oldhead:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0") .. "\n%s*$"
      keeper = keeper:gsub(pattern, "")
    end
  else
    pcmd = "P"
  end

  if vim.fn.line(".") + 1 < oldlnum and regtype == "V" then
    pcmd = "p"
  end

  vim.fn.setreg('"', keeper, regtype)

  if newchar ~= "" then
    local special = #args > 2 and args[3] or 0
    wrapreg('"', newchar, removed, special)
  end

  vim.cmd('silent norm! ""' .. pcmd .. '`[')

  if removed:find("\n") or okeeper:find("\n") or vim.fn.getreg('"'):find("\n") then
    M.reindent()
  end

  if vim.fn.getline("."):match("^%s+$") and keeper:match("^%s*\n") then
    vim.cmd("silent norm! cc")
  end

  vim.fn.setreg('"', original, otype)
  M._last_del = removed
  vim.o.clipboard = cb_save

  if newchar == "" then
    vim.fn["repeat#set"]("\14Dsurround" .. char, scount)
  else
    local special_flag = #args > 2 and args[3] or 0
    local prefix = special_flag and "S" or "s"
    vim.fn["repeat#set"]("\14C" .. prefix .. "urround" .. char .. newchar, scount)
  end
end

-- }}}

-- {{{ Change surround

function M.changesurround(special)
  local a = inputtarget()
  if a == "" then
    return beep()
  end
  local b = inputreplacement()
  if b == "" then
    return beep()
  end
  M.dosurround(a, b, special)
end

-- }}}

-- {{{ Operator func

function M.opfunc(type, ...)
  local args = {...}
  if type == "setup" then
    vim.o.opfunc = "v:lua.require'surround'.opfunc"
    return "g@"
  end

  local char = inputreplacement()
  if char == "" then
    return beep()
  end

  local reg = '"'
  local sel_save = vim.o.selection
  vim.o.selection = "inclusive"
  local cb_save = vim.o.clipboard
  vim.o.clipboard = vim.o.clipboard:gsub("unnamedplus", ""):gsub("unnamed", "")
  local reg_save = vim.fn.getreg(reg)
  local reg_type = vim.fn.getregtype(reg)

  local seltype = type
  local is_special = #args > 0 and args[1]
  local append = ""

  if type == "char" then
    vim.cmd('silent norm! v`[o`]"' .. reg .. 'y')
    seltype = "v"
  elseif type == "line" then
    vim.cmd('silent norm! `[V`]"' .. reg .. 'y')
    seltype = "V"
  elseif type == "v" or type == "V" or type == "\22" then -- <C-V> (byte 22)
    vim.o.selection = sel_save
    local ve = vim.o.virtualedit
    if not is_special then
      vim.o.virtualedit = ""
    end
    vim.cmd('silent norm! gv"' .. reg .. 'y')
    vim.o.virtualedit = ve
  elseif type:match("^%d+$") then
    seltype = "v"
    vim.cmd('silent norm! ^v' .. type .. '$h"' .. reg .. 'y')
    if vim.fn.mode() == "v" then
      vim.cmd("norm! v")
      return beep()
    end
  else
    vim.o.selection = sel_save
    vim.o.clipboard = cb_save
    return beep()
  end

  local keeper = vim.fn.getreg(reg)

  if seltype == "v" and type ~= "v" then
    append = keeper:match("[^\n] *$") or ""
    keeper = keeper:gsub("[^\n] *$", "")
    vim.fn.setreg(reg, keeper, seltype)
  end

  wrapreg(reg, char, "", is_special)

  if seltype == "v" and type ~= "v" and append ~= "" then
    vim.fn.setreg(reg, append, "ac")
  end

  local reg_cmd = reg == '"' and '' or ('"' .. reg)
  vim.cmd('silent norm! gv' .. reg_cmd .. 'p`[')

  if seltype == "V" or (vim.fn.getreg(reg):find("\n") and seltype == "v") then
    M.reindent()
  end

  vim.fn.setreg(reg, reg_save, reg_type)
  vim.o.selection = sel_save
  vim.o.clipboard = cb_save

  local prefix = is_special and "S" or "s"
  if type:match("^%d+$") then
    vim.fn["repeat#set"]("\14Y" .. prefix .. "surround" .. char, type)
  else
    vim.fn["repeat#set"]("\14SurroundRepeat" .. char)
  end
end

function M.opfunc2(...)
  local args = {...}
  if #args == 0 or args[1] == "setup" then
    vim.o.opfunc = "v:lua.require'surround'.opfunc2"
    return "g@"
  end
  M.opfunc(args[1], true)
end

-- }}}

-- {{{ Setup keymaps

function M.setup(opts)
  opts = opts or {}
  local no_mappings = opts.no_mappings or vim.g.surround_no_mappings or false
  local no_insert_mappings = opts.no_insert_mappings or vim.g.surround_no_insert_mappings or false

  -- Plug mappings
  vim.keymap.set("n", "<Plug>SurroundRepeat", ".", { silent = true })
  vim.keymap.set("n", "<Plug>Dsurround", function() M.dosurround(inputtarget()) end, { silent = true })
  vim.keymap.set("n", "<Plug>Csurround", function() M.changesurround() end, { silent = true })
  vim.keymap.set("n", "<Plug>CSurround", function() M.changesurround(1) end, { silent = true })

  vim.keymap.set("n", "<Plug>Yssurround", "^" .. vim.v.count1 .. M.opfunc("setup") .. "g_", { expr = true, silent = true })
  vim.keymap.set("n", "<Plug>YSsurround", M.opfunc2("setup") .. "_", { expr = true, silent = true })
  vim.keymap.set("n", "<Plug>Ysurround", M.opfunc("setup"), { expr = true, silent = true })
  vim.keymap.set("n", "<Plug>YSurround", M.opfunc2("setup"), { expr = true, silent = true })

  vim.keymap.set("x", "<Plug>VSurround", function() M.opfunc(vim.fn.visualmode(), vim.fn.visualmode() == "V") end, { silent = true })
  vim.keymap.set("x", "<Plug>VgSurround", function() M.opfunc(vim.fn.visualmode(), vim.fn.visualmode() ~= "V") end, { silent = true })

  vim.keymap.set("i", "<Plug>Isurround", M.insert, { silent = true, expr = true })
  vim.keymap.set("i", "<Plug>ISurround", function() M.insert(1) end, { silent = true, expr = true })

  if not no_mappings then
    vim.keymap.set("n", "ds", "<Plug>Dsurround", { silent = true })
    vim.keymap.set("n", "cs", "<Plug>Csurround", { silent = true })
    vim.keymap.set("n", "cS", "<Plug>CSurround", { silent = true })
    vim.keymap.set("n", "ys", "<Plug>Ysurround", { silent = true })
    vim.keymap.set("n", "yS", "<Plug>YSurround", { silent = true })
    vim.keymap.set("n", "yss", "<Plug>Yssurround", { silent = true })
    vim.keymap.set("n", "ySs", "<Plug>YSsurround", { silent = true })
    vim.keymap.set("n", "ySS", "<Plug>YSsurround", { silent = true })
    vim.keymap.set("x", "S", "<Plug>VSurround", { silent = true })
    vim.keymap.set("x", "gS", "<Plug>VgSurround", { silent = true })

    if not no_insert_mappings then
      if vim.fn.hasmapto("<Plug>Isurround", "i") == 0 and vim.fn.mapcheck("<C-S>", "i") == "" then
        vim.keymap.set("i", "<C-S>", "<Plug>Isurround", { silent = true })
      end
      vim.keymap.set("i", "<C-G>s", "<Plug>Isurround", { silent = true })
      vim.keymap.set("i", "<C-G>S", "<Plug>ISurround", { silent = true })
    end
  end
end

-- }}}

-- Auto-setup with defaults
M.setup()

return M
