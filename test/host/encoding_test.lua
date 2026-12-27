local h = dofile("test/host/helper.lua")

-- 日 and 本 in Shift_JIS and in UTF-8.
local NICHI, HON = "\147\250", "\150\123"
local NICHI8, HON8 = "\230\151\165", "\230\156\172"

-- The byte order mark of UTF-8.
local BOM = "\239\187\191"

local function put(path, text)
  require("gin.host").write_file(path, text)
end

---A repository whose file a holds `text`, committed.
local function holding(text)
  local dir = h.repository()
  put(dir .. "/a", text)
  h.commit(dir, "first")
  h.ex("silent! only")
  return dir
end

---A repository whose file a holds `text`, committed byte for byte.
local function holding_as_is(text)
  -- One of vim-gin left open would decide the worktree.
  h.ex("silent! %bwipeout!")
  local dir = h.repository()
  h.git(dir, "config", "core.autocrlf", "false")
  put(dir .. "/a", text)
  h.commit(dir, "first")
  h.ex("silent! only")
  return dir
end

local function staged(dir)
  return h.git(dir, "cat-file", "blob", ":a")
end

local function refused(command, pattern)
  h.ex("messages clear")
  local ok, err = pcall(h.ex, command)
  local told = (ok and "" or tostring(err)) .. h.messages()
  h.truthy(told:find(pattern), "not refused: " .. told)
end

return {
  {
    ":GinEdit ++enc shows a file in its encoding and stages it in it",
    function()
      local dir = holding(NICHI .. "\r\nx\r\n")
      h.ex("GinEdit ++enc=sjis a")
      h.view("edit")
      h.eq({ NICHI8, "x" }, h.lines())
      vim.fn.setline(2, HON8)
      h.ex("silent w")
      h.eq(NICHI .. "\r\n" .. HON .. "\r\n", staged(dir))
    end,
  },
  {
    "++enc leaves a file already in UTF-8 in it, and writes what was ASCII in the encoding",
    function()
      local dir = holding(NICHI8 .. "\n")
      h.ex("GinEdit ++enc=sjis a")
      h.view("edit")
      h.eq({ NICHI8 }, h.lines())
      vim.fn.setline(1, HON8)
      h.ex("silent w")
      h.eq(HON8 .. "\n", staged(dir))
      put(dir .. "/a", "x\n")
      h.git(dir, "add", "a")
      h.ex("edit!")
      h.eventually_lines({ "x" })
      vim.fn.setline(1, NICHI8)
      h.ex("silent w")
      h.eq(NICHI .. "\n", staged(dir))
    end,
  },
  {
    "a character the encoding lacks is not staged as another",
    function()
      local dir = holding(NICHI .. "\n")
      h.ex("GinEdit ++encoding=sjis a")
      h.view("edit")
      vim.fn.setline(1, "\240\159\152\128")
      refused("w", "does not have")
      h.eq(NICHI .. "\n", staged(dir))
      h.eq(1, vim.fn.eval("&modified"))
      h.ex("silent! bwipeout!")
    end,
  },
  {
    "a file that would not go back as it was is not offered for editing",
    function()
      holding("a\255\253b\n")
      h.ex("GinEdit ++enc=sjis a")
      h.view("edit")
      h.truthy(h.lines()[1]:find("^gin: "), h.lines()[1])
      h.eq(0, vim.fn.eval("&modifiable"))
    end,
  },
  {
    "an encoding or a file format nobody knows is refused",
    function()
      holding("x\n")
      refused("GinEdit ++enc=nosuch a", "unknown encoding")
      refused("GinDiff ++enc=nosuch", "unknown encoding")
      refused("GinEdit ++ff=amiga a", "unknown file format")
    end,
  },
  {
    "++ff tells where the lines of a file end",
    function()
      local dir = holding("one\rtwo\r")
      h.ex("GinEdit ++ff=mac a")
      h.view("edit")
      h.eq({ "one", "two" }, h.lines())
      vim.fn.setline(2, "TWO")
      h.ex("silent w")
      h.eq("one\rTWO\r", staged(dir))
      put(dir .. "/a", "one\r\ntwo\r\n")
      h.commit(dir, "second")
      h.ex("GinEdit ++fileformat=unix a")
      h.view("edit")
      h.eq({ "one\r", "two\r" }, h.lines())
      h.ex("GinBuffer ++ff=mac show HEAD~:a")
      h.view("buffer")
      h.eq({ "one", "two" }, h.lines())
    end,
  },
  {
    "++enc of a diff reads what is not UTF-8 in it, and the files it opens",
    function()
      local dir = holding(NICHI .. "\n")
      put(dir .. "/a", HON .. "\n")
      put(dir .. "/" .. NICHI8, NICHI8 .. "\n")
      h.git(dir, "add", "--intent-to-add", "--all")
      h.ex("GinDiff ++enc=sjis")
      h.view("diff")
      local text = "\n" .. table.concat(h.lines(), "\n") .. "\n"
      h.truthy(text:find("\n-" .. NICHI8 .. "\n+" .. HON8 .. "\n", 1, true), text)
      -- The new file is in UTF-8, name and all.
      h.truthy(text:find("\n+" .. NICHI8 .. "\n", 1, true), text)
      h.press("^-" .. NICHI8, "<CR>")
      h.view("edit")
      h.eq({ NICHI8 }, h.lines())
      h.ex("GinDiff ++enc=sjis")
      h.view("diff")
      h.press("^+" .. HON8, "<CR>")
      h.eventually_lines({ HON8 })
    end,
  },
  {
    ":GinBlame ++enc shows the file in its encoding",
    function()
      local dir = h.repository()
      h.git(dir, "config", "user.name", HON8 .. NICHI8 .. HON8)
      put(dir .. "/a", NICHI .. "\n" .. HON .. "\n")
      h.commit(dir, "first")
      h.ex("GinBlame ++enc=sjis a")
      h.view("blame")
      h.eq({ NICHI8, HON8 }, h.lines())
      local told = require("gin.view").meta(require("gin.host"), vim.fn.bufnr()).data.annotations
      local text = ""
      for _, chunk in ipairs(told[1]) do
        text = text .. chunk.text
      end
      h.truthy(text:find(HON8 .. NICHI8 .. HON8, 1, true), text)
    end,
  },
  {
    ":GinPatch ++enc reads all three panes in the encoding",
    function()
      local dir = holding(NICHI .. "\n")
      put(dir .. "/a", HON .. "\n")
      h.ex("GinPatch ++enc=sjis a")
      h.view("patch")
      local host = require("gin.host")
      h.eventually(function()
        return host.lines(vim.fn.winbufnr(1))[1] == NICHI8
      end, "the left pane is not read in the encoding")
      h.eq({ NICHI8 }, h.lines())
      h.eq({ HON8 }, host.lines(vim.fn.winbufnr(3)))
      h.ex("silent normal dor")
      h.ex("silent w")
      h.eq(HON .. "\n", staged(dir))
      h.ex("silent! tabonly")
      h.ex("silent! only")
    end,
  },
  {
    ":GinChaperon ++enc resolves a conflict in the encoding",
    function()
      local dir = holding("x\n")
      h.git(dir, "checkout", "--quiet", "-b", HON8 .. NICHI8 .. HON8)
      put(dir .. "/a", NICHI .. "\n")
      h.commit(dir, "theirs")
      h.git(dir, "checkout", "--quiet", "-")
      put(dir .. "/a", HON .. "\n")
      h.commit(dir, "ours")
      require("gin").git({ "merge", HON8 .. NICHI8 .. HON8 }, { cwd = dir })
      h.ex("GinChaperon ++enc=sjis a")
      h.view("chaperon")
      h.eq(HON8, h.lines()[2])
      h.eq(">>>>>>> " .. HON8 .. NICHI8 .. HON8, h.lines()[5])
      local before = assert(require("gin.host").read_file(dir .. "/a"), "no file")
      vim.fn.setline(2, HON8 .. HON8)
      local host = require("gin.host")
      local data = require("gin.view").meta(host, vim.fn.bufnr()).data
      h.eq(
        (before:gsub(HON .. "\n=", HON .. HON .. "\n=")),
        require("gin.text").write(h.lines(), data)
      )
      h.ex("silent normal gg")
      h.ex("silent normal dor")
      h.eq({ NICHI8 }, h.lines())
      h.ex("silent w")
      h.eq(NICHI .. "\n", require("gin.host").read_file(dir .. "/a"))
    end,
  },
  {
    ":GinPatch ++enc stages the text of a file in UTF-8 as it is",
    function()
      local dir = holding("x\ny\n")
      put(dir .. "/a", NICHI8 .. "\ny\n" .. HON8 .. "\n")
      h.ex("GinPatch ++enc=sjis a")
      h.view("patch")
      h.press("^x", "dor")
      h.ex("silent w")
      h.eq(NICHI8 .. "\ny\n", staged(dir))
      h.ex("silent! tabonly")
      h.ex("silent! only")
    end,
  },
  {
    ":GinPatch ++enc reads a file open already anew",
    function()
      local dir = holding(NICHI .. "\n")
      put(dir .. "/a", HON .. "\n")
      h.ex("edit ++enc=latin1 a")
      h.ex("GinPatch ++enc=sjis")
      h.view("patch")
      h.eq({ HON8 }, require("gin.host").lines(vim.fn.winbufnr(3)))
      h.ex("silent! tabonly")
      h.ex("silent! only")
    end,
  },
  {
    "a backslash and a tilde are themselves in Shift_JIS",
    function()
      local dir = holding("\\~" .. NICHI .. "\n")
      h.ex("GinEdit ++enc=sjis a")
      h.view("edit")
      h.eq({ "\\~" .. NICHI8 }, h.lines())
      vim.fn.setline(1, "~\\" .. NICHI8)
      h.ex("silent w")
      h.eq("~\\" .. NICHI .. "\n", staged(dir))
    end,
  },
  {
    "++ff takes the ends off lines git colors",
    function()
      local dir = holding("a\r\nb\r\n")
      h.git(dir, "config", "core.autocrlf", "false")
      put(dir .. "/a", "a\r\nc\r\n")
      for _, ff in ipairs({ "dos", "mac" }) do
        h.ex("GinBuffer ++ff=" .. ff .. " diff")
        h.view("buffer")
        local lines = h.lines()
        h.eq({ " a", "-b", "+c" }, { lines[#lines - 2], lines[#lines - 1], lines[#lines] })
      end
    end,
  },
  {
    "++enc hands a processor text it can read",
    function()
      local dir = holding(NICHI .. "\n")
      put(dir .. "/a", HON .. "\n")
      -- As a program that takes nothing but UTF-8 would.
      put(dir .. "/only-utf8", "grep -q " .. HON8 .. " && echo read\n")
      h.ex("GinBuffer ++enc=sjis ++processor=sh\\ only-utf8 diff a")
      h.view("buffer")
      h.eq({ "read" }, h.lines())
    end,
  },
  {
    "++enc leaves the names git tells as they are",
    function()
      local host = require("gin.host")
      local dir = holding("x\n")
      -- Not every file system takes such a name, but every index does.
      local id = h.git(dir, "rev-parse", ":a"):match("%x+")
      h.git(dir, "update-index", "--add", "--cacheinfo", "100644," .. id .. "," .. NICHI)
      h.ex("GinDiff ++enc=sjis --cached")
      h.view("diff")
      local meta = assert(require("gin.view").meta(host, vim.fn.bufnr()), "not read")
      h.truthy(table.concat(h.lines(), "\n"):find("b/" .. NICHI8, 1, true))
      h.eq(NICHI, meta.data.diff.lines[#meta.lines].path)
    end,
  },
  {
    "++enc refuses the panes for a file that holds edits read otherwise",
    function()
      holding(NICHI .. "\n")
      h.ex("edit ++enc=latin1 a")
      vim.fn.setline(1, "edited")
      h.ex("set hidden")
      refused("GinPatch ++enc=sjis", "holds edits")
      h.eq(1, vim.fn.tabpagenr("$"))
      h.ex("silent! bwipeout! a")
      h.ex("set hidden&")
    end,
  },
  {
    ":GinPatch ++enc opens no side the encoding does not fit",
    function()
      local dir = holding("x\n")
      put(dir .. "/a", "a\255\253b\n")
      refused("GinPatch ++enc=sjis a", "does not fit")
      h.git(dir, "add", "a")
      h.commit(dir, "bad")
      put(dir .. "/a", "x\n")
      h.git(dir, "add", "a")
      refused("GinPatch ++enc=sjis a", "does not fit")
      h.eq(1, vim.fn.tabpagenr("$"))
    end,
  },
  {
    "an encoding that writes other text in the bytes of ASCII is refused",
    function()
      holding("x\n")
      for _, enc in ipairs({ "iso-2022-jp", "utf-16" }) do
        refused("GinEdit ++enc=" .. enc .. " a", "is not supported")
      end
    end,
  },
  {
    "the name of a branch does not tell the encoding of a conflict",
    function()
      local dir = holding(NICHI .. "\n")
      h.git(dir, "config", "merge.conflictStyle", "merge")
      h.git(dir, "checkout", "--quiet", "-b", HON8)
      put(dir .. "/a", "t\n")
      h.commit(dir, "theirs")
      h.git(dir, "checkout", "--quiet", "-")
      put(dir .. "/a", "o\n")
      h.commit(dir, "ours")
      require("gin").git({ "merge", HON8 }, { cwd = dir })
      h.ex("GinChaperon ++enc=sjis a")
      h.view("chaperon")
      h.press("^o", "dob")
      h.eq({ NICHI8 }, h.lines())
      h.ex("silent w")
      h.eq(NICHI .. "\n", require("gin.host").read_file(dir .. "/a"))
    end,
  },
  {
    "a line in UTF-8 among others is read, and written, as it is",
    function()
      local dir = holding(NICHI .. "\n" .. NICHI8 .. HON8 .. "\n")
      h.ex("GinEdit ++enc=sjis a")
      h.view("edit")
      h.eq({ NICHI8, NICHI8 .. HON8 }, h.lines())
      vim.fn.setline(1, HON8)
      h.ex("silent w")
      h.eq(HON .. "\n" .. NICHI8 .. HON8 .. "\n", staged(dir))
    end,
  },
  {
    "a character of EUC-JP that could be one of UTF-8 is read as the former",
    function()
      -- 張 in EUC-JP, or a g with a cedilla.
      holding("\196\165\n")
      local expected = vim.fn.iconv("\196\165", "euc-jp", "utf-8")
      h.eq(3, #expected)
      h.ex("GinEdit ++enc=euc-jp a")
      h.view("edit")
      h.eq({ expected }, h.lines())
    end,
  },
  {
    "a file read in the encoding under another name is not read anew",
    function()
      holding("\198\252\n")
      h.ex("set hidden")
      h.ex("edit ++enc=eucjp a")
      vim.fn.setline(1, "edited")
      h.ex("messages clear")
      h.ex("GinPatch ++enc=EUC-JP")
      h.view("patch")
      h.truthy(not h.messages():find("holds edits", 1, true), h.messages())
      h.ex("silent! tabonly")
      h.ex("silent! only")
      h.ex("silent! bwipeout! a")
      h.ex("set hidden&")
    end,
  },
  {
    "gS in a status that carries an encoding hands it on",
    function()
      local dir = holding(NICHI .. "\n")
      put(dir .. "/a", HON .. "\n")
      require("gin.view").open(require("gin"), require("gin.host"), "status", {}, {
        params = { enc = "cp932" },
      })
      h.view("status")
      h.press("a$", "gS")
      h.view("patch")
      h.eq({ NICHI8 }, h.lines())
      h.ex("silent! tabonly")
      h.ex("silent! only")
    end,
  },
  {
    "a file in UTF-8 stays in it, short characters and all",
    function()
      local dir = holding(NICHI8 .. "\n25\194\176C\nx\n")
      h.ex("GinEdit ++enc=euc-jp a")
      h.view("edit")
      h.eq({ NICHI8, "25\194\176C", "x" }, h.lines())
      vim.fn.setline(3, HON8)
      h.ex("silent w")
      h.eq(NICHI8 .. "\n25\194\176C\n" .. HON8 .. "\n", staged(dir))
    end,
  },
  {
    ":GinPatch ++enc refuses a file of the worktree in two encodings",
    function()
      local dir = holding(NICHI .. "\n")
      put(dir .. "/a", NICHI .. "\n\227\129\130\n")
      refused("GinPatch ++enc=sjis a", "does not fit")
    end,
  },
  {
    "another version of the file in UTF-8 tells the encoding of one in ASCII",
    function()
      local dir = holding(NICHI8 .. "\nx\n")
      put(dir .. "/a", "x\n")
      h.git(dir, "add", "a")
      h.ex("GinPatch ++enc=sjis a")
      h.view("patch")
      local host = require("gin.host")
      h.eventually(function()
        return host.lines(vim.fn.winbufnr(1))[1] == NICHI8
      end, "the left pane is empty")
      h.press("^x", "dol")
      h.ex("silent w")
      h.eq(NICHI8 .. "\nx\n", staged(dir))
      h.ex("silent! tabonly")
      h.ex("silent! only")
    end,
  },
  {
    "a file open in an encoding much like the one asked for is read anew",
    function()
      local dir = holding("x\n")
      put(dir .. "/a", "\147\233\148\n")
      h.ex("edit ++enc=latin1 a")
      h.ex("GinPatch ++enc=cp1252")
      h.view("patch")
      h.eq({ "\226\128\156\195\169\226\128\157" }, require("gin.host").lines(vim.fn.winbufnr(3)))
      h.ex("silent! tabonly")
      h.ex("silent! only")
    end,
  },
  {
    "what a processor prints is not read in the encoding again",
    function()
      holding("25\161\235C\n")
      h.ex("GinBuffer ++enc=euc-jp ++processor=cat show HEAD:a")
      h.view("buffer")
      h.eq({ "25\194\176C" }, h.lines())
    end,
  },
  {
    "++enc=utf-8 refuses a side that is not in it",
    function()
      local dir = holding("x\n")
      put(dir .. "/a", "caf\233\n")
      refused("GinPatch ++enc=utf-8 a", "does not fit")
    end,
  },
  {
    "a file in UTF-8 open in another encoding is read anew",
    function()
      local dir = holding("x\n")
      put(dir .. "/a", NICHI8 .. "\n")
      for _, enc in ipairs({ "sjis", "utf-8" }) do
        h.ex("silent edit ++enc=latin1 a")
        h.ex("GinPatch ++enc=" .. enc)
        h.view("patch")
        h.eq({ NICHI8 }, require("gin.host").lines(vim.fn.winbufnr(3)))
        h.ex("silent! tabonly")
        h.ex("silent! only")
        h.ex("silent! edit a")
      end
    end,
  },
  {
    "what was staged in one encoding is not staged in another later",
    function()
      local dir = holding("x\n")
      put(dir .. "/a", NICHI8 .. "\nz\n")
      h.ex("GinEdit ++enc=sjis a")
      h.view("edit")
      vim.fn.setline(1, NICHI8)
      h.ex("silent w")
      h.eq(NICHI8 .. "\n", staged(dir))
      put(dir .. "/a", "zz\n")
      vim.fn.setline(2, "y")
      h.ex("silent w")
      h.eq(NICHI8 .. "\ny\n", staged(dir))
    end,
  },
  {
    "the author and the subject of a commit stay in UTF-8 in its diff",
    function()
      local dir = h.repository()
      h.git(dir, "config", "user.name", "Jos\195\169")
      put(dir .. "/a", "\196\165\n")
      h.commit(dir, "caf\195\169")
      h.ex("GinLog ++enc=euc-jp -p --format=medium")
      h.view("log")
      local text = table.concat(h.lines(), "\n")
      h.truthy(text:find("Jos\195\169", 1, true), text)
      h.truthy(text:find("    caf\195\169", 1, true), text)
      h.truthy(text:find("+" .. vim.fn.iconv("\196\165", "euc-jp", "utf-8"), 1, true), text)
    end,
  },
  {
    "what was staged in the encoding stays in it, however short",
    function()
      local dir = holding("x\n")
      h.ex("GinEdit ++enc=euc-jp a")
      h.view("edit")
      vim.fn.setline(1, vim.fn.iconv("\196\165", "euc-jp", "utf-8"))
      h.ex("silent w")
      vim.fn.setline(2, NICHI8)
      h.ex("silent w")
      h.eq("\196\165\n\198\252\n", staged(dir))
    end,
  },
  {
    "a file the encoding does not fit is not opened in it from a diff",
    function()
      local dir = holding("x\n")
      -- A character with two codes, of which writing knows only the other.
      put(dir .. "/a", "x\n\135\156\n")
      h.ex("messages clear")
      h.ex("GinDiff ++enc=sjis")
      h.view("diff")
      h.press("^ x", "gf")
      h.eventually(function()
        return vim.fn.expand("%:t") == "a"
      end)
      h.truthy(vim.fn.eval("&fileencoding") ~= "cp932")
      h.truthy(h.messages():find("does not fit", 1, true), h.messages())
    end,
  },
  {
    ":GinEdit hides the byte order mark of a file and stages it again",
    function()
      for _, command in ipairs({ "GinEdit a", "GinEdit ++enc=sjis a" }) do
        local text = BOM .. "one\r\n" .. NICHI8 .. "\r\n"
        local dir = holding_as_is(text)
        h.ex(command)
        h.view("edit")
        h.eq({ "one", NICHI8 }, h.lines())
        h.ex("silent w!")
        h.eq(text, staged(dir))
        vim.fn.setline(1, "ONE")
        h.ex("silent w")
        vim.fn.setline(2, "two")
        h.ex("silent w")
        h.eq(BOM .. "ONE\r\ntwo\r\n", staged(dir))
      end
    end,
  },
  {
    ":GinPatch hides the byte order mark in every pane and stages it again",
    function()
      local host = require("gin.host")
      local dir = holding_as_is(BOM .. "one\ntwo\n")
      put(dir .. "/a", BOM .. "ONE\ntwo\n")
      h.ex("GinPatch a")
      h.view("patch")
      h.eventually(function()
        return host.lines(vim.fn.winbufnr(1))[1] == "one"
      end, "the left pane shows something else")
      h.eq({ "one", "two" }, h.lines())
      h.eq({ "ONE", "two" }, host.lines(vim.fn.winbufnr(3)))
      h.press("^one", "dor")
      h.ex("silent w")
      h.eq(BOM .. "ONE\ntwo\n", staged(dir))
    end,
  },
  {
    ":GinEdit stages the byte order mark of a file with no newline or no text",
    function()
      for _, text in ipairs({ BOM .. "one", BOM }) do
        local dir = holding_as_is(text)
        h.ex("GinEdit a")
        h.view("edit")
        h.eq({ text:sub(4) }, h.lines())
        h.ex("silent w!")
        h.eq(text, staged(dir))
      end
    end,
  },
  {
    "a file of a byte order mark alone is taken out of the index only without a line",
    function()
      for text, kept in pairs({ [BOM] = true, [BOM .. "one\n"] = false }) do
        local dir = holding_as_is(text)
        vim.fn.delete(dir .. "/a")
        h.ex("GinEdit a")
        h.view("edit")
        if not kept then
          h.ex("silent %delete _")
        end
        h.ex("silent w!")
        h.eq(kept and "a\n" or "", h.git(dir, "ls-files"))
      end
    end,
  },
  {
    ":GinEdit keeps the byte order mark the file of the worktree has lost",
    function()
      local dir = holding_as_is(BOM .. "one\n")
      put(dir .. "/a", "one\n")
      h.ex("GinEdit a")
      h.view("edit")
      h.ex("silent w!")
      h.eq(BOM .. "one\n", staged(dir))
    end,
  },
  {
    "the byte order mark tells that the first line is in UTF-8 among others that are not",
    function()
      -- The first line of the latter would be another character in EUC-JP, and
      -- that of the former is the second one, which is in it.
      for _, first in ipairs({ NICHI8, "\196\165" }) do
        local text = BOM .. first .. "\n\198\252\n"
        local dir = holding_as_is(text)
        h.ex("GinEdit ++enc=euc-jp a")
        h.view("edit")
        h.eq({ first, NICHI8 }, h.lines())
        h.ex("silent w!")
        h.eq(text, staged(dir))
      end
      local dir = vim.fn.getcwd()
      vim.fn.setline(1, HON8)
      h.ex("silent w")
      h.eq(BOM .. HON8 .. "\n\198\252\n", staged(dir))
    end,
  },
  {
    ":GinEdit of a commit hides the byte order mark",
    function()
      holding_as_is(BOM .. "one\r\n")
      h.ex("GinEdit HEAD a")
      h.view("file")
      h.eq({ "one" }, h.lines())
    end,
  },
  {
    ":GinBlame hides the byte order mark",
    function()
      -- In EUC-JP, the bytes of the e with an acute accent are another one.
      for _, line in ipairs({ "one", "\195\169", "+\195\169" }) do
        holding_as_is(BOM .. line .. "\r\ntwo\r\n")
        for _, args in ipairs({ "a", "-s a", "HEAD a", "++enc=euc-jp a", "++enc=euc-jp -s a" }) do
          h.ex("GinBlame " .. args)
          h.view("blame")
          h.eq({ line, "two" }, h.lines())
        end
      end
    end,
  },
  {
    ":GinChaperon hides the byte order mark and writes it back",
    function()
      local dir = holding_as_is(BOM .. "1\n2\n3\n")
      h.git(dir, "checkout", "--quiet", "-b", "topic")
      put(dir .. "/a", BOM .. "1\n2\nt\n")
      h.commit(dir, "theirs")
      h.git(dir, "checkout", "--quiet", "-")
      put(dir .. "/a", BOM .. "1\n2\no\n")
      h.commit(dir, "ours")
      require("gin").git({ "merge", "topic" }, { cwd = dir })
      h.ex("GinChaperon a")
      h.view("chaperon")
      h.eq("1", h.lines()[1])
      h.press("^o", "dor")
      h.eq({ "1", "2", "t" }, h.lines())
      h.ex("silent w")
      h.eq(BOM .. "1\n2\nt\n", require("gin.host").read_file(dir .. "/a"))
    end,
  },
  {
    ":GinChaperon keeps the byte order mark in a conflict of the first line",
    function()
      local dir = holding_as_is(BOM .. "1\n")
      h.git(dir, "checkout", "--quiet", "-b", "topic")
      put(dir .. "/a", BOM .. "t\n")
      h.commit(dir, "theirs")
      h.git(dir, "checkout", "--quiet", "-")
      put(dir .. "/a", BOM .. "o\n")
      h.commit(dir, "ours")
      require("gin").git({ "merge", "topic" }, { cwd = dir })
      h.ex("GinChaperon a")
      h.view("chaperon")
      local host = require("gin.host")
      h.eventually(function()
        return #host.lines(vim.fn.winbufnr(1)) == 1 and #host.lines(vim.fn.winbufnr(3)) == 1
      end, "a side is empty")
      -- Once on the conflict, and once on what it left.
      h.ex("silent normal gg")
      h.ex("silent normal dor")
      h.ex("silent normal dol")
      h.ex("silent w")
      h.eq(BOM .. "o\n", require("gin.host").read_file(dir .. "/a"))
    end,
  },
  {
    ":GinChaperon writes one byte order mark when the first conflict was resolved elsewhere",
    function()
      local host = require("gin.host")
      -- Conflicts with fewer lines between them would be one.
      local between = "2\n3\n4\n5\n6\n7\n8\n"
      local dir = holding_as_is(BOM .. "1\n" .. between .. "9\n")
      h.git(dir, "checkout", "--quiet", "-b", "topic")
      put(dir .. "/a", BOM .. "t1\n" .. between .. "t9\n")
      h.commit(dir, "theirs")
      h.git(dir, "checkout", "--quiet", "-")
      put(dir .. "/a", BOM .. "o1\n" .. between .. "o9\n")
      h.commit(dir, "ours")
      require("gin").git({ "merge", "topic" }, { cwd = dir })
      h.ex("GinChaperon a")
      h.view("chaperon")
      h.eventually(function()
        return #host.lines(vim.fn.winbufnr(1)) == 9 and #host.lines(vim.fn.winbufnr(3)) == 9
      end, "a side is empty")
      local text = assert(host.read_file(dir .. "/a"), "no file")
      put(dir .. "/a", BOM .. "o1\n" .. text:match("2\n3\n.*"))
      h.ex("edit!")
      h.eventually(function()
        return h.lines()[2] == "2"
      end, "not read again")
      h.ex("silent normal gg")
      h.ex("silent normal dor")
      h.press("^o9", "dor")
      h.ex("silent w")
      h.eq(BOM .. "t1\n" .. between .. "t9\n", host.read_file(dir .. "/a"))
    end,
  },
}
