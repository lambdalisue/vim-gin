local h = dofile("test/host/helper.lua")

local function repository()
  local dir = h.repository()
  h.write(dir .. "/a b", { "one", "two", "three" })
  h.commit(dir, "first")
  h.write(dir .. "/a b", { "one", "TWO", "three" })
  h.git(dir, "add", "a b")
  h.write(dir .. "/a b", { "one", "TWO", "THREE" })
  h.ex("silent! only")
  return dir
end

local function diff(args)
  h.ex("GinDiff " .. (args or ""))
  return h.view("diff")
end

---The line of the cursor, once the view `name` or a file is shown.
local function landed(name)
  if name then
    h.view(name)
    return vim.fn.getline(".")
  end
  h.eq("", vim.fn.eval("&buftype"))
  return vim.fn.getline(".")
end

return {
  {
    "<CR> on an added line opens the file there",
    function()
      local dir = repository()
      diff()
      h.press("^+THREE", "<CR>")
      h.eq("THREE", landed())
      h.eq(dir .. "/a b", vim.fn.resolve(vim.fn.expand("%:p")))
    end,
  },
  {
    "<CR> on a removed line opens what is staged",
    function()
      repository()
      diff()
      h.press("^-three", "<CR>")
      h.eq("three", landed("edit"))
    end,
  },
  {
    "<CR> leads to the commit and the index of --cached",
    function()
      repository()
      diff("--cached")
      h.press("^-two", "<CR>")
      h.eq("two", landed("file"))
      diff("--cached")
      h.press("^+TWO", "<CR>")
      h.eq("TWO", landed("edit"))
    end,
  },
  {
    "<CR> leads to the two commits compared, told apart from paths",
    function()
      local dir = repository()
      h.commit(dir, "second")
      diff("HEAD~ HEAD 'a b'")
      h.press("^-two", "<CR>")
      h.eq("two", landed("file"))
      diff("HEAD~...HEAD")
      h.press("^+TWO", "<CR>")
      h.eq("TWO", landed("file"))
      diff("HEAD~...HEAD")
      h.press("^-two", "<CR>")
      h.eq("two", landed("file"))
    end,
  },
  {
    "reads the diff whatever prefixes and programs git is set to use",
    function()
      local dir = repository()
      h.git(dir, "config", "diff.noprefix", "true")
      h.git(dir, "config", "diff.external", "false")
      diff()
      h.press("^+THREE", "<CR>")
      h.eq("THREE", landed())
    end,
  },
  {
    "folds each file, and moves between them with ]]",
    function()
      local dir = repository()
      h.write(dir .. "/z", { "z" })
      h.git(dir, "add", "--intent-to-add", "z")
      diff()
      h.eq(1, vim.fn.foldlevel(1))
      h.eq(-1, vim.fn.foldclosed(1))
      h.press("^diff.*a b", "]]")
      h.truthy(tostring(vim.fn.getline(".")):find("b/z$"))
    end,
  },
  {
    "says so when nothing changed",
    function()
      local dir = repository()
      h.commit(dir, "second")
      diff()
      h.eq({ "" }, h.lines())
    end,
  },
  {
    "shows what the ++processor makes of it",
    function()
      repository()
      diff("++processor=cat")
      h.truthy(vim.fn.search("^+THREE", "cw") > 0)
    end,
  },
  {
    "leads to the file whatever prefixes git is set to print",
    function()
      local dir = h.repository()
      h.write(dir .. "/f", { "one" })
      h.commit(dir, "first")
      h.git(dir, "config", "diff.srcPrefix", "old/")
      h.git(dir, "config", "diff.dstPrefix", "new/")
      h.write(dir .. "/f", { "two" })
      h.ex("silent! only")
      h.ex("GinDiff")
      h.view("diff")
      h.press("^+two", "<CR>")
      h.eq(dir .. "/f", vim.fn.resolve(vim.fn.expand("%:p")))
    end,
  },
}
