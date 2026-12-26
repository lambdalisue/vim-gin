local h = dofile("test/host/helper.lua")
local host = require("gin.host")
local view = require("gin.view")
dofile("test/support/probe.lua")

---Wait until the current buffer has been read.
local function settle()
  local bufnr = vim.fn.bufnr()
  h.eventually(function()
    return view.meta(host, bufnr) ~= nil
  end, "the buffer was never read")
end

---The line of the cursor after typing `keys` on line `from`.
local function after(from, keys)
  vim.fn.cursor(from, 1)
  h.ex('execute "normal ' .. keys .. '"')
  return vim.fn.line(".")
end

---The commits "third", "second" and "first", starting on lines 1, 3 and 5.
local function log()
  local dir = h.repository()
  for _, message in ipairs({ "first", "second", "third" }) do
    h.commit(dir, message)
  end
  require("gin").view("probe", {})
  settle()
  h.eq({ "third", "by Alice", "second" }, { h.lines()[1], h.lines()[2], h.lines()[3] })
end

return {
  {
    "]] and [[ go to the first line of the next and previous entry",
    function()
      log()
      h.eq(3, after(1, "]]"))
      h.eq(3, after(4, "[["))
      h.eq(1, after(3, "[["))
    end,
  },
  {
    "a count goes as many entries, and stops at the last one there is",
    function()
      log()
      h.eq(5, after(1, "2]]"))
      h.eq(5, after(1, "9]]"))
      h.eq(1, after(5, "9[["))
    end,
  },
  {
    "the cursor stays where no entry lies that way",
    function()
      log()
      h.eq(5, after(5, "]]"))
      h.eq(1, after(1, "[["))
    end,
  },
  {
    "]] leaves where it came from in the jumplist",
    function()
      log()
      after(1, "2]]")
      h.ex('execute "normal! \\<C-o>"')
      h.eq(1, vim.fn.line("."))
    end,
  },
  {
    "]] extends the selection in visual mode",
    function()
      log()
      vim.fn.cursor(1, 1)
      h.ex("normal V]]y")
      h.eq({ 1, 3 }, { vim.fn.line("'<"), vim.fn.line("'>") })
    end,
  },
  {
    "an operator takes the lines up to the next entry, as with Vim's own ]]",
    function()
      log()
      vim.fn.cursor(1, 1)
      h.ex("normal y]]")
      h.eq({ 1, 2 }, { vim.fn.line("'["), vim.fn.line("']") })
    end,
  },
  {
    "]] and [[ keep Vim's meaning in a view of no blocks",
    function()
      h.repository()
      h.ex("GinBuffer version")
      settle()
      h.eq("", vim.fn.maparg("]]", "n"))
      h.eq("", vim.fn.maparg("<Plug>(gin-next-block)", "n"))
    end,
  },
  {
    "a mapping of ]] the buffer has of its own is left alone",
    function()
      h.repository()
      h.ex("autocmd FileType gin-probe ++once nnoremap <buffer> ]] <Cmd>let g:gin_test_own = 1<CR>")
      require("gin").view("probe", {})
      settle()
      h.eq("<Cmd>let g:gin_test_own = 1<CR>", vim.fn.maparg("]]", "n"))
      h.eq("<Plug>(gin-next-block)", vim.fn.maparg("]]", "x"))
    end,
  },
  {
    "g:gin_probe_disable_default_mappings keeps ]] unmapped, its <Plug> still there",
    function()
      h.commit(h.repository(), "first")
      h.commit(host.cwd(), "second")
      vim.fn.execute("let g:gin_probe_disable_default_mappings = 1")
      require("gin").view("probe", {})
      settle()
      vim.fn.execute("unlet g:gin_probe_disable_default_mappings")
      h.eq("", vim.fn.maparg("]]", "n"))
      for _, mode in ipairs({ "n", "x", "o" }) do
        h.truthy(vim.fn.maparg("<Plug>(gin-prev-block)", mode) ~= "", "not mapped in " .. mode)
      end
      vim.fn.cursor(1, 1)
      h.ex([[execute "normal \<Plug>(gin-next-block)"]])
      h.eq(3, vim.fn.line("."))
    end,
  },
}
