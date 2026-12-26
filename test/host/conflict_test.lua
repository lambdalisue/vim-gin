local h = dofile("test/host/helper.lua")

---A repository whose rebase of topic onto main stopped at conflicts in the
---first and the last line of a.
local function stopped()
  local dir = h.repository()
  h.write(dir .. "/a", { "1", "2", "3", "4", "5", "6", "7" })
  h.commit(dir, "first")
  h.git(dir, "switch", "-qc", "topic")
  h.write(dir .. "/a", { "t1", "2", "3", "4", "5", "6", "t7" })
  h.commit(dir, "topic")
  h.git(dir, "switch", "-q", "main")
  h.write(dir .. "/a", { "m1", "2", "3", "4", "5", "6", "m7" })
  h.commit(dir, "main")
  h.git(dir, "switch", "-q", "topic")
  require("gin").git({ "rebase", "main" }, { cwd = dir })
  h.ex("silent! only")
  h.ex("GinStatus")
  h.view("status")
  return dir
end

---The lines shown above the first.
local function banner()
  local found = {}
  if vim.api then
    local ns = vim.api.nvim_create_namespace("gin")
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })) do
      for _, chunks in ipairs(mark[4].virt_lines or {}) do
        local text = ""
        for _, chunk in ipairs(chunks) do
          text = text .. chunk[1]
        end
        found[#found + 1] = text
      end
    end
  else
    -- Vim lists the lowest of them first.
    for prop in vim.fn.prop_list(1)() do
      if prop.text_align == "above" then
        table.insert(found, 1, prop.text)
      end
    end
  end
  return found
end

local function offered(name)
  return vim.fn.eval("index(b:gin_actions, '" .. name .. "')") >= 0
end

local function act(name)
  require("gin.action").run(require("gin"), require("gin.host"), vim.fn.bufnr(), name, 1, 1)
end

local function going_on(dir)
  return require("gin.operation").read(require("gin.host"), dir)
end

---What vim-gin says while `fn` runs.
local function said(fn)
  local host, text = require("gin.host"), ""
  local before = host.echo
  ---@diagnostic disable-next-line: duplicate-set-field
  host.echo = function(message)
    text = text .. message
  end
  local ok, err = pcall(fn)
  host.echo = before
  return text .. (ok and "" or tostring(err))
end

---A repository whose merge of side into main stopped at a conflict in a, of
---the lines `base`, `ours` and `theirs`.
local function merging(base, ours, theirs)
  local dir = h.repository()
  h.write(dir .. "/a", base)
  h.commit(dir, "first")
  h.git(dir, "switch", "-qc", "side")
  h.write(dir .. "/a", theirs)
  h.commit(dir, "side")
  h.git(dir, "switch", "-q", "main")
  h.write(dir .. "/a", ours)
  h.commit(dir, "main")
  require("gin").git({ "merge", "side" }, { cwd = dir })
  h.ex("silent! only")
  return dir
end

---Open the panes of a from the status, and wait until they are filled.
local function chaperon()
  h.press("a$", "gS")
  h.view("chaperon")
  h.eventually(function()
    local host = require("gin.host")
    return #host.lines(vim.fn.winbufnr(1)) == 7 and #host.lines(vim.fn.winbufnr(3)) == 7
  end, "the sides are not filled")
end

return {
  {
    "the status tells what is stopped, and offers to take it on or give it up",
    function()
      h.ex("let g:gin_glyph_preset = 'ascii'")
      local dir = stopped()
      h.eq({
        "! REBASE 1/1  topic onto main  1 conflict left",
        "  a: continue / skip / abort",
      }, banner())
      h.truthy(offered("continue") and offered("abort") and not offered("good"))
      local asked = h.answers(false, true)
      act("abort")
      h.truthy(going_on(dir))
      act("abort")
      h.eventually(function()
        return not offered("abort")
      end, h.messages)
      h.eq(2, #asked())
      h.eq(nil, going_on(dir))
      h.eq({}, banner())
      h.ex("unlet g:gin_glyph_preset")
    end,
  },
  {
    "gS on a conflict chooses per conflict, and :w leads back to go on",
    function()
      local dir = stopped()
      chaperon()
      h.press("^<<<<<<<", "dol")
      h.eq("m1", h.lines()[1])
      h.press("^t7", "doa")
      h.eq({ "m1", "2", "3", "4", "5", "6", "m7", "t7" }, h.lines())
      h.ex("silent w")
      h.view("status")
      h.eq("m1\n2\n3\n4\n5\n6\nm7\nt7\n", require("gin.host").read_file(dir .. "/a"))
      h.press("a$", "x")
      h.eventually_lines({ "## HEAD (no branch)", "M  a" })
      act("continue")
      h.view("editor")
      h.ex("silent wq")
      h.eventually(function()
        return not going_on(dir)
      end, h.messages)
      h.eq("topic\n", h.git(dir, "log", "-1", "--format=%s"))
    end,
  },
  {
    "dor takes the other side, dob what both started from, dp puts from a side",
    function()
      stopped()
      chaperon()
      h.press("^t1", "dor")
      h.eq("t1", h.lines()[1])
      h.press("^<<<<<<<", "dob")
      h.eq({ "t1", "2", "3", "4", "5", "6", "7" }, h.lines())
      h.ex("silent undo")
      h.ex("1wincmd w")
      h.press("m7", "dp")
      h.ex("2wincmd w")
      h.eq({ "t1", "2", "3", "4", "5", "6", "m7" }, h.lines())
      h.ex("silent! tabclose!")
    end,
  },
  {
    ":GinChaperon names a file, and refuses one in no conflict",
    function()
      local dir = stopped()
      h.write(dir .. "/b", { "b" })
      h.ex("GinChaperon a")
      h.view("chaperon")
      h.ex("silent! tabclose!")
      local host, echo = require("gin.host"), nil
      local before = host.echo
      ---@diagnostic disable-next-line: duplicate-set-field
      host.echo = function(message)
        echo = message
      end
      h.ex("GinChaperon b")
      host.echo = before
      h.eq("gin: b is in no conflict", echo)
    end,
  },
  {
    ":w refuses to write over what became of the file since it was read",
    function()
      local dir = stopped()
      chaperon()
      h.press("^<<<<<<<", "dol")
      h.write(dir .. "/a", { "resolved", "elsewhere" })
      h.truthy(said(function()
        h.ex("silent w")
      end):find("changed", 1, true))
      h.eq("resolved\nelsewhere\n", require("gin.host").read_file(dir .. "/a"))
      h.git(dir, "rebase", "--abort")
      h.ex("silent! tabclose!")
      h.ex("enew")
      dir = stopped()
      chaperon()
      h.press("^<<<<<<<", "dol")
      h.git(dir, "update-index", "a")
      h.truthy(said(function()
        h.ex("silent w")
      end):find("no conflict", 1, true))
      h.ex("silent! tabclose!")
    end,
  },
  {
    ":GinChaperon refuses a symbolic link and a binary file",
    function()
      local dir = stopped()
      h.write(dir .. "/target", { "target" })
      vim.fn.delete(dir .. "/a")
      vim.fn.system("ln -s target " .. vim.fn.shellescape(dir .. "/a"))
      h.truthy(said(function()
        h.ex("GinChaperon a")
      end):find("symbolic link", 1, true))
      vim.fn.delete(dir .. "/a")
      require("gin.host").write_file(dir .. "/a", "a\0b\n")
      h.truthy(said(function()
        h.ex("GinChaperon a")
      end):find("binary", 1, true))
    end,
  },
  {
    "a side holding a line like a marker is not cut there",
    function()
      merging({ "x" }, { "Title", "=======", "ours" }, { "theirs" })
      h.ex("GinChaperon a")
      h.view("chaperon")
      h.eventually(function()
        return #require("gin.host").lines(vim.fn.winbufnr(1)) == 3
      end)
      local before = h.lines()
      h.truthy(said(function()
        h.press("^<<<<<<<", "dol")
      end):find("marker", 1, true))
      h.eq(before, h.lines())
      h.ex("silent! tabclose!")
    end,
  },
  {
    "dp anywhere in a side of a conflict puts that side",
    function()
      merging(
        { "0", "x", "9" },
        { "0", "o1", "o2", "o3", "o4", "9" },
        { "0", "t1", "t2", "t3", "9" }
      )
      h.ex("GinChaperon a")
      h.view("chaperon")
      h.eventually(function()
        return #require("gin.host").lines(vim.fn.winbufnr(1)) == 6
          and #require("gin.host").lines(vim.fn.winbufnr(3)) == 5
      end)
      h.ex("1wincmd w")
      h.press("^o2", "dp")
      h.ex("2wincmd w")
      h.eq({ "0", "o1", "o2", "o3", "o4", "9" }, h.lines())
      h.ex("silent undo")
      h.ex("3wincmd w")
      h.press("^t2", "dp")
      h.ex("2wincmd w")
      h.eq({ "0", "t1", "t2", "t3", "9" }, h.lines())
      h.ex("silent! tabclose!")
    end,
  },
  {
    "a bisection told other words for good and bad is told those",
    function()
      local dir = h.repository()
      for _, name in ipairs({ "one", "two", "three" }) do
        h.commit(dir, name)
      end
      h.git(dir, "bisect", "start", "--term-old=fast", "--term-new=slow", "HEAD", "HEAD~2")
      h.ex("silent! only")
      h.ex("GinStatus")
      h.view("status")
      act("good")
      h.eventually(function()
        return h.git(dir, "bisect", "log"):find("git bisect fast", 1, true)
      end, h.messages)
      h.git(dir, "bisect", "reset")
    end,
  },
  {
    "taking on a rebase tells when what was set aside conflicts",
    function()
      local dir = h.repository()
      h.write(dir .. "/a", { "1" })
      h.write(dir .. "/b", { "1" })
      h.commit(dir, "first")
      h.git(dir, "switch", "-qc", "topic")
      h.write(dir .. "/a", { "t" })
      h.commit(dir, "topic")
      h.git(dir, "switch", "-q", "main")
      h.write(dir .. "/a", { "m" })
      h.write(dir .. "/b", { "m" })
      h.commit(dir, "main")
      h.git(dir, "switch", "-q", "topic")
      h.write(dir .. "/b", { "mine" })
      require("gin").git({ "rebase", "--autostash", "main" }, { cwd = dir })
      h.write(dir .. "/a", { "both" })
      h.git(dir, "add", "a")
      h.ex("silent! only")
      h.ex("GinStatus")
      h.view("status")
      local host, text = require("gin.host"), ""
      local before = host.echo
      ---@diagnostic disable-next-line: duplicate-set-field
      host.echo = function(message)
        text = text .. message
      end
      act("continue")
      h.view("editor")
      h.ex("silent wq")
      h.eventually(function()
        return text:find(":GinStash", 1, true) ~= nil
      end, function()
        return "said: " .. text
      end)
      host.echo = before
    end,
  },
}
