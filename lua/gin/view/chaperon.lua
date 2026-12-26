-- A file in conflict between the two sides it came from, to choose by
-- conflict or by hunk what it is to hold.

local action = require("gin.action")
local conflict = require("gin.conflict")
local chaperon = require("gin.command.chaperon")
local panes = require("gin.view.panes")
local support = require("gin.view.support")
local texts = require("gin.text")

local actions = {}
panes.actions(actions, "OURS", "THEIRS")

---The base of the conflict `one`, which git leaves out of the file unless
---merge.conflictStyle asks for it.
---@param ctx gin.ActionContext
---@param one gin.Conflict
---@param conflicts gin.Conflict[] every one of the buffer
---@return string[]
local function base_of(ctx, one, conflicts)
  conflict.refuse_unsure(one)
  if one.base then
    return one.base
  end
  local path = ctx.meta.parsed.argv[1]
  if support.query(ctx, { "cat-file", "-e", ":1:" .. path }).code ~= 0 then
    return {}
  end
  local argv = { "merge-file", "-p", "--diff3", "--object-id" }
  for _, stage in ipairs({ 2, 1, 3 }) do
    argv[#argv + 1] = support.ask(ctx, { "rev-parse", (":%d:%s"):format(stage, path) })
  end
  local told = support.query(ctx, argv).stdout
  local lines = texts.read(ctx.host, told, { enc = ctx.meta.parsed.params.enc, ff = "unix" })
  for i, line in ipairs(lines) do
    lines[i] = ctx.meta.data.eol and line:gsub("\r$", "") or line
  end
  return conflict.base_among(one, conflicts, conflict.parse(lines))
    or error("gin: git does not tell the base; set merge.conflictStyle to diff3 for it", 0)
end

actions["diffget-base"] = {
  desc = "take what both sides of the conflict of the line started from",
  fn = function(ctx)
    local conflicts = conflict.parse(ctx.host.lines(ctx.bufnr))
    local one = conflict.at(conflicts, ctx.first)
    if not one then
      action.nothing(ctx, "gin: no conflict on this line")
      return
    end
    ctx.host.replace_lines(ctx.bufnr, one.first, one.last, base_of(ctx, one, conflicts))
  end,
}

local keys = { { "dob", "diffget-base" } }
for _, key in ipairs(panes.KEYS) do
  keys[#keys + 1] = key
end

---@type gin.View
return {
  title = { "chaperon" },
  filetype = "gin-chaperon",
  editable = true,
  content = true,
  fetch = function(gin, parsed, _, on_exit, host)
    local ok, text = pcall(chaperon.read, gin, host, parsed.root, parsed.argv[1])
    if ok then
      on_exit({ code = 0, stdout = text, stderr = "" }, { read = text })
    else
      on_exit({ code = 1, stdout = "", stderr = text .. "\n" })
    end
  end,
  detect = function(meta)
    return meta.parsed.argv[1]
  end,
  write = function(gin, host, bufnr, parsed)
    local meta = require("gin.view").meta(host, bufnr)
    if not meta then
      error("gin: the buffer is still being read", 0)
    end
    local file = parsed.root .. "/" .. parsed.argv[1]
    if chaperon.read(gin, host, parsed.root, parsed.argv[1]) ~= meta.data.read then
      error(("gin: %s changed since it was read; :e! reads it again"):format(parsed.argv[1]), 0)
    end
    local text = texts.write(host.lines(bufnr), meta.data)
    host.write_file(file, text)
    meta.data.read = text
    host.mark_saved(bufnr)
    host.doautocmd("GinCommandPost")
    panes.leave(host, bufnr, panes.status_of(host, parsed.root))
  end,
  actions = actions,
  keys = keys,
}
