local h = dofile("test/host/helper.lua")

---What another editor, reading every plugin and running `before` first,
---prints for the Vim expression `expr`.
local function fresh(before, expr)
  local out = vim.fn.tempname()
  h.editor(before, {
    "runtime! plugin/gin*.vim",
    ("call writefile([string(%s)], '%s')"):format(expr, out),
    "qall!",
  })
  return require("gin.host").read_file(out)
end

local DEFINED =
  "[exists(':Gin'), exists(':GinBuffer'), exists('g:loaded_gin'), exists('g:loaded_gin_lua')]"

return {
  {
    "defines the commands of the denops implementation alone unless g:gin_lua is set",
    function()
      h.eq("[2, 2, 1, 0]\n", fresh("let g:gin_test = 1", DEFINED))
    end,
  },
  {
    "defines the commands of the Lua implementation alone with g:gin_lua",
    function()
      h.eq("[2, 2, 0, 1]\n", fresh("let g:gin_lua = 1", DEFINED))
    end,
  },
}
