-- A file git waits for to be edited, such as the message of a commit. The
-- `edit` parameter of its name is the ID gin.bridge knows the edit by.

local bridge = require("gin.bridge")

---@param parsed gin.Bufname
---@return string
local function id_of(parsed)
  return tostring(parsed.params.edit)
end

---@type gin.View
return {
  title = { "edit" },
  filetype = "gin-editor",
  editable = true,
  source = function(host, parsed)
    return bridge.content(host, id_of(parsed))
  end,
  detect = function(meta)
    return meta.parsed.argv[1]
  end,
  write = function(_, host, bufnr, parsed)
    local lines = host.lines(bufnr)
    bridge.accept(host, id_of(parsed), #lines > 0 and table.concat(lines, "\n") .. "\n" or "")
    host.mark_saved(bufnr)
    -- Later, as the command writing the buffer may go on to close it.
    host.defer(0, function()
      host.leave(bufnr)
    end)
  end,
  forget = function(host, parsed, bufnr)
    -- Later, as :edit! unloads the buffer only to read it again.
    host.defer(0, function()
      if not require("gin.view").meta(host, bufnr) then
        bridge.abort(host, id_of(parsed))
      end
    end)
  end,
}
