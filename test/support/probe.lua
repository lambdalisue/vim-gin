-- Two views for the tests of what the engine offers every view: `probe`
-- lists commits, each over several lines, and `lines` tells the commit that
-- wrote each line of a file, more of which its detail panel shows.
--
-- `probe` reads `{id}<Tab>{text}` lines, with `=` in place of the ID on a
-- line that goes on with the commit before it, and `-` on one of no commit.

local view = require("gin.view")
local action = require("gin.action")
local block = require("gin.view.block")

local M = {}

M.FORMAT = "--format=%H%x09%s%n=%x09by %an"

local actions = {}
action.openers(actions, "show", "show the commit", function(ctx, opener)
  local id = action.entry(ctx)[1]
  ctx.gin.buffer({ "show", id }, { cwd = ctx.meta.parsed.root, opener = opener })
end)
action.select(actions)

---@type gin.View
local probe = {
  command = { "log" },
  flags = { M.FORMAT },
  filetype = "gin-probe",
  commits = true,
  entries_span_lines = true,
  blocks = block.entries,
  actions = actions,
  primary = "show",
  decorate = function(meta)
    ---@type string[]|false
    local entry = false
    local lines = {}
    for lnum, line in ipairs(meta.lines) do
      local id, text = line:match("^(%S+)\t(.*)$")
      if id and id ~= "=" then
        entry = id ~= "-" and { id } or false
      end
      lines[lnum] = text or line
      meta.entries[lnum] = entry
    end
    meta.lines = lines
  end,
}

local function chunk(text, group)
  return { { text = text, group = group } }
end

---@type gin.View
local lines = {
  command = { "blame" },
  flags = { "-s", "-l", "--root" },
  filetype = "gin-lines",
  commits = true,
  scattered_commits = true,
  blocks = block.commits,
  decorate = function(meta)
    for lnum, line in ipairs(meta.lines) do
      local id = line:match("^(%S+)%s+%d+%) ")
      meta.entries[lnum] = id and { id } or false
    end
  end,
  detail = {
    available = function(meta)
      return meta.entries[1] ~= false
    end,
    key = function(meta, lnum)
      return meta.entries[lnum] and meta.entries[lnum][1] or nil
    end,
    known = function(meta, lnum)
      return { title = "commit " .. meta.entries[lnum][1], body = { "one", "two", "three" } }
    end,
    fetch = function(gin, meta, _, key, done)
      local argv = { "show", "-s", "--format=%s%n%b", key }
      gin.git(argv, { cwd = meta.parsed.root }, function(result)
        if result.code ~= 0 then
          done()
          return
        end
        local title, rest = result.stdout:match("^([^\n]*)\n(.*)$")
        local body = {}
        for line in rest:gmatch("([^\n]*)\n") do
          body[#body + 1] = line
        end
        done({ title = title, body = body })
      end)
    end,
    lines = function(_, details)
      local out = { chunk(details.title, "GinDetailTitle") }
      for _, line in ipairs(details.body) do
        out[#out + 1] = chunk(line, "GinDetailBody")
      end
      return out
    end,
  },
}

package.preload["gin.view.probe"] = function()
  return probe
end
package.preload["gin.view.lines"] = function()
  return lines
end
view.register("probe")
view.register("lines")

return M
