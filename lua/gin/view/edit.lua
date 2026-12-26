-- A file as the index has it, to edit: :w stages what the buffer holds,
-- leaving the file of the worktree alone.

local index = require("gin.index")

---@type gin.View
return {
  title = { "edit" },
  filetype = "gin-edit",
  editable = true,
  content = true,
  fetch = function(gin, parsed, _, on_exit)
    index.read(gin, parsed.root, parsed.argv[1], on_exit)
  end,
  detect = function(meta)
    return meta.parsed.argv[1]
  end,
  write = function(gin, host, bufnr, parsed)
    local meta = require("gin.view").meta(host, bufnr)
    if not meta then
      error("gin: the buffer is still being read", 0)
    end
    index.write(gin, host, parsed.root, parsed.argv[1], host.lines(bufnr), meta.data)
    host.mark_saved(bufnr)
  end,
}
