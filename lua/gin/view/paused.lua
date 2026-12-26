-- What git is stopped in the middle of, told above the status, and the
-- actions that take it on or give it up.

local action = require("gin.action")
local glyph = require("gin.glyph")
local operation = require("gin.operation")
local support = require("gin.view.support")

local M = {}

-- The words of git for each action, by what is stopped. An action git has no
-- words for is not there.
local WORDS = {
  bisect = {
    good = { "bisect", "good" },
    bad = { "bisect", "bad" },
    skip = { "bisect", "skip" },
    abort = { "bisect", "reset" },
  },
  merge = { continue = { "merge", "--continue" }, abort = { "merge", "--abort" } },
}
for _, kind in ipairs({ "rebase", "am", "cherry-pick", "revert" }) do
  WORDS[kind] = {
    continue = { kind, "--continue" },
    skip = { kind, "--skip" },
    abort = { kind, "--abort" },
  }
end

local ORDER = { "good", "bad", "continue", "skip", "abort" }

-- Where git keeps the commit it applies or merges.
local APPLIED =
  { merge = "MERGE_HEAD", ["cherry-pick"] = "CHERRY_PICK_HEAD", revert = "REVERT_HEAD" }

---What `stopped` is about, in a few words.
---@param gin gin.Api
---@param stopped gin.Operation
---@param opts gin.GitOptions
---@param on_done fun(about?: string)
local function about(gin, stopped, opts, on_done)
  local head = APPLIED[stopped.kind]
  if head then
    gin.git({ "log", "-1", "--format=%h %s", head }, opts, function(result)
      on_done(result.code == 0 and result.stdout:match("^[^\n]+") or nil)
    end)
  elseif stopped.onto then
    local argv = { "for-each-ref", "--count=1", "--format=%(refname:short)" }
    argv = support.join(argv, { "--points-at=" .. stopped.onto, "refs/heads", "refs/remotes" })
    gin.git(argv, opts, function(result)
      local onto = result.stdout:match("^[^\n]+") or stopped.onto:sub(1, 7)
      on_done((stopped.branch and stopped.branch .. " " or "") .. "onto " .. onto)
    end)
  else
    on_done(nil)
  end
end

---Find out what git is stopped in the middle of in the worktree at `root`.
---@param gin gin.Api
---@param host gin.Host
---@param root string
---@param on_done fun(stopped?: gin.Operation, about?: string)
function M.fetch(gin, host, root, on_done)
  local stopped = operation.read(host, root)
  if not stopped then
    on_done(nil)
    return
  end
  about(gin, stopped, { cwd = root }, function(text)
    on_done(stopped, text)
  end)
end

---The lines telling of `stopped` above the status, with `conflicts` files
---left to resolve.
---@param host gin.Host
---@param stopped gin.Operation
---@param text? string
---@param conflicts integer
---@return { text: string, style?: gin.AnsiStyle }[][]
function M.banner(host, stopped, text, conflicts)
  local label = glyph.lead(glyph.resolve(host).alert) .. operation.label(stopped)
  local first = { { text = label, style = { fg = 3, bold = true } } }
  if text then
    first[#first + 1] = { text = "  " .. text }
  end
  if conflicts > 0 then
    first[#first + 1] = {
      text = ("  %d %s left"):format(conflicts, conflicts == 1 and "conflict" or "conflicts"),
      style = { fg = 1 },
    }
  end
  local names = {}
  for _, name in ipairs(ORDER) do
    if WORDS[stopped.kind][name] then
      names[#names + 1] = name
    end
  end
  return { first, { { text = "  a: " .. table.concat(names, " / "), style = { fg = 8 } } } }
end

---Whether tracked files have changes that git would throw away.
---@param ctx gin.ActionContext
---@return boolean
local function dirty(ctx)
  return support.ask(ctx, { "status", "--porcelain", "--untracked-files=no" }) ~= ""
end

---Add to `actions` those on what is stopped, there only while it is.
---@param actions table<string, gin.Action>
function M.add(actions)
  for name, desc in pairs({
    good = "tell the bisection that the commit is good",
    bad = "tell the bisection that the commit is bad",
    continue = "go on with what git stopped in the middle of",
    skip = "go on without the commit git stopped at",
    abort = "give up what git stopped in the middle of, and go back to before it",
  }) do
    actions[name] = {
      desc = desc,
      changes = true,
      when = function(meta)
        local stopped = meta.data.stopped
        return stopped ~= nil and WORDS[stopped.kind][name] ~= nil
      end,
      fn = function(ctx)
        -- As it is now: another program may have taken it on since the read.
        local stopped = operation.read(ctx.host, ctx.meta.parsed.root)
        local words = stopped and WORDS[stopped.kind][name]
        if not stopped or not words then
          action.nothing(ctx, "gin: nothing is stopped here any more")
          return
        end
        local loses = (name == "skip" or name == "abort") and stopped.kind ~= "bisect"
        if
          loses
          and dirty(ctx)
          and not ctx.host.confirm(
            ("gin: %s %s, and lose the changes in the worktree?"):format(
              name,
              operation.label(stopped)
            )
          )
        then
          return
        end
        support.change(ctx, { words })
      end,
    }
  end
end

return M
