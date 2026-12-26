local h = dofile("test/host/helper.lua")

local ROOT = vim.fn.getcwd()

---What another editor like this one, reading every plugin and running
---`before` first, prints for the Vim expression `expr`.
local function fresh(before, expr)
  local out = vim.fn.tempname()
  local quiet = vim.api and { "--headless" } or { "-N", "-es" }
  local argv = { vim.fn.eval("v:progpath") }
  for _, list in ipairs({
    quiet,
    { "-u", "NONE", "-i", "NONE", "-n" },
    { "--cmd", "set rtp^=" .. vim.fn.fnameescape(ROOT) },
    { "--cmd", before },
    { "-c", "runtime! plugin/gin*.vim" },
    { "-c", ("call writefile([string(%s)], '%s')"):format(expr, out) },
    { "-c", "qall!" },
  }) do
    for _, word in ipairs(list) do
      argv[#argv + 1] = word
    end
  end
  local host = require("gin.host")
  local done
  host.run(argv, {}, function()
    done = true
  end)
  h.eventually(function()
    return done
  end, "the editor did not finish")
  return host.read_file(out)
end

local DEFINED =
  "[exists(':Gin'), exists(':GinBuffer'), exists(':GinStatus'), exists('g:loaded_gin_lua')]"

return {
  {
    "defines the commands of the denops implementation alone unless g:gin_lua is set",
    function()
      h.eq("[2, 2, 2, 0]\n", fresh("let g:gin_test = 1", DEFINED))
    end,
  },
  {
    "defines the commands of the Lua implementation alone with g:gin_lua",
    function()
      h.eq("[2, 2, 0, 1]\n", fresh("let g:gin_lua = 1", DEFINED))
    end,
  },
}
