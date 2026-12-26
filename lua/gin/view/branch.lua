-- The branches, local and remote, as git branch prints them.

local ref_actions = require("gin.view.ref_actions")
local refs = require("gin.refs")
local support = require("gin.view.support")

local actions = {}
ref_actions.add(actions, "branch")

---The name of a local branch, nil for any other ref.
---@param ref gin.RefEntry
---@return string?
local function local_name(ref)
  return ref[2]:match("^refs/heads/(.+)$")
end

---The branch a line stands for: origin/HEAD for the one it points to.
---@param ref gin.RefEntry
---@return string
local function target(ref)
  return ref[4] or ref[2]
end

---The remote a remote-tracking branch is of, and its name there; nil for
---any other ref.
---@param ctx gin.ActionContext
---@param ref gin.RefEntry
---@return string? remote
---@return string? name
local function remote_branch(ctx, ref)
  local rest = target(ref):match("^refs/remotes/(.+)$")
  if not rest then
    return nil
  end
  local found
  -- The name of a remote may hold a slash as well.
  for remote in support.ask(ctx, { "remote" }):gmatch("[^\n]+") do
    if rest:sub(1, #remote + 1) == remote .. "/" and #remote > #(found or "") then
      found = remote
    end
  end
  return found, found and rest:sub(#found + 2)
end

---The local branch of the line, or an error.
---@param ctx gin.ActionContext
---@return string
local function local_branch(ctx)
  local ref = ref_actions.refs(ctx)[1]
  return local_name(ref) or error(("gin: %s is no local branch"):format(ref[3]), 0)
end

---@param ctx gin.ActionContext
---@param argv string[]
---@return boolean
local function succeeds(ctx, argv)
  return support.query(ctx, argv).code == 0
end

actions.switch = {
  desc = "switch to the branch, or to a local one tracking the remote one",
  changes = true,
  fn = function(ctx)
    local ref = ref_actions.refs(ctx)[1]
    local name = local_name(ref)
    if not name then
      local remote, there = remote_branch(ctx, ref)
      if not remote then
        error(("gin: %s is no branch"):format(ref[3]), 0)
      elseif not succeeds(ctx, { "show-ref", "--quiet", "--verify", "refs/heads/" .. there }) then
        support.change(ctx, { { "switch", "--create", there, "--track", target(ref) } })
        return
      end
      name = there
    end
    support.change(ctx, { { "switch", name } })
  end,
}

for name, flag in pairs({ rename = "--move", ["rename:force"] = "--force" }) do
  actions[name] = {
    desc = name == "rename" and "rename the branch"
      or "rename the branch, over another of the name, once confirmed",
    changes = true,
    fn = function(ctx)
      local old = local_branch(ctx)
      local new = ctx.host.input(("Rename %s to: "):format(old), "", old)
      if not new or new == old then
        return
      end
      local taken = flag == "--force"
        and succeeds(ctx, { "show-ref", "--quiet", "--verify", "refs/heads/" .. new })
      if taken and not ctx.host.confirm(("gin: replace the branch %s?"):format(new)) then
        return
      end
      local argv = { "branch", "--move", old, new }
      if taken then
        table.insert(argv, 3, "--force")
      end
      support.change(ctx, { argv })
    end,
  }
end

---Whether git would delete the local branch `name` unasked: what it holds is
---in its upstream, or in HEAD without one.
---@param ctx gin.ActionContext
---@param name string
---@return boolean
local function merged(ctx, name)
  local upstream = name .. "@{upstream}"
  local base = succeeds(ctx, { "rev-parse", "--verify", "--quiet", upstream }) and upstream
    or "HEAD"
  return succeeds(ctx, { "merge-base", "--is-ancestor", "refs/heads/" .. name, base })
end

actions.delete = {
  desc = "delete the branches, once confirmed for those not merged and those on a remote",
  changes = true,
  fn = function(ctx)
    local names, unmerged, there = {}, {}, {}
    for _, ref in ipairs(ref_actions.refs(ctx)) do
      local name = local_name(ref)
      if name then
        names[#names + 1] = name
        if not merged(ctx, name) then
          unmerged[#unmerged + 1] = name
        end
      elseif not ref[4] then
        local remote, branch = remote_branch(ctx, ref)
        if remote then
          there[#there + 1] = { remote, branch }
        end
      end
    end
    if #names == 0 and #there == 0 then
      error("gin: no branch to delete here", 0)
    end
    if #unmerged > 0 then
      local question = "gin: %s %s not merged; delete %s?"
      local one = #unmerged == 1
      local what = table.concat(unmerged, ", ")
      if
        not ctx.host.confirm(question:format(what, one and "is" or "are", one and "it" or "them"))
      then
        return
      end
    end
    for _, found in ipairs(there) do
      if
        not ctx.host.confirm(("gin: delete %s on %s, for everyone?"):format(found[2], found[1]))
      then
        return
      end
    end
    local commands = {}
    if #names > 0 then
      local flags = #unmerged > 0 and { "branch", "--delete", "--force" }
        or { "branch", "--delete" }
      commands[1] = support.join(flags, names)
    end
    for _, found in ipairs(there) do
      commands[#commands + 1] = { "push", "--delete", found[1], "refs/heads/" .. found[2] }
    end
    local function step(i)
      ref_actions.report(ctx, commands[i], function(result)
        if result.code == 0 and commands[i + 1] then
          step(i + 1)
        end
      end)
    end
    step(1)
  end,
}

actions.upstream = {
  desc = "choose the remote branch the branch follows",
  changes = true,
  fn = function(ctx)
    local name = local_branch(ctx)
    local names = {}
    local argv = { "for-each-ref", "--format=%(refname:lstrip=2) %(symref)", "refs/remotes" }
    for found in support.ask(ctx, argv):gmatch("([^\n ]+) %f[\n%z]") do
      names[#names + 1] = found
    end
    local upstream = ctx.host.input(("Upstream of %s: "):format(name), names)
    if upstream then
      support.change(ctx, { { "branch", "--set-upstream-to=" .. upstream, name } })
    end
  end,
}

---The remote the local branch `name` is pushed to, and whether it has an
---upstream already; nil when the user, asked for one, names none.
---@param ctx gin.ActionContext
---@param name string
---@return string?
---@return boolean
local function push_remote(ctx, name)
  local remote, upstream = support
    .ask(ctx, {
      "for-each-ref",
      "--format=%(push:remotename) %(upstream:remotename)",
      "refs/heads/" .. name,
    })
    :match("^(%S*) (%S*)$")
  -- A branch that follows a local one has the repository itself for remote.
  if remote ~= "" and remote ~= "." then
    return remote, upstream ~= ""
  end
  local names = {}
  for found in support.ask(ctx, { "remote" }):gmatch("[^\n]+") do
    names[#names + 1] = found
  end
  if not names[1] then
    error("gin: no remote to push to", 0)
  end
  return names[2] and ctx.host.input("Push to: ", names) or names[1], upstream ~= ""
end

---The ref of `remote` a push of the branch `name` updates, as git is set to
---choose it. Told to git in full, for the question asked and the push made to
---be about the same one.
---@param ctx gin.ActionContext
---@param name string
---@param remote string
---@return string
local function push_destination(ctx, name, remote)
  local setting = "branch." .. name .. ".pushRemote"
  -- git tells the ref for the remote it would choose alone. -c takes no name
  -- with a "=", and --config-env, which does, is not in every git.
  local chosen = name:find("=", 1, true) and { "--config-env=" .. setting .. "=GIN_PUSH_REMOTE" }
    or { "-c", setting .. "=" .. remote }
  local result = ctx.gin.git(
    support.join(chosen, {
      "for-each-ref",
      "--format=%(push:remoteref) %(upstream:remotename) %(upstream:remoteref)",
      "refs/heads/" .. name,
    }),
    { cwd = ctx.meta.parsed.root, env = { GIN_PUSH_REMOTE = remote } }
  ) --[[@as gin.RunResult]]
  if result.code ~= 0 then
    error("gin: " .. result.stderr:gsub("\n+$", ""), 0)
  end
  local set, from, followed = result.stdout:match("^(%S*) (%S*) (%S*)\n")
  if set ~= "" then
    return set
  end
  local default = support.query(ctx, { "config", "push.default" }).stdout
  if (default == "upstream\n" or default == "tracking\n") and from == remote then
    return followed
  end
  return "refs/heads/" .. name
end

for name, def in pairs({
  push = { "push the branch, making the one pushed to its upstream unless it has one" },
  ["push:force"] = {
    "push the branch over what it was on the remote, once confirmed",
    "--force-with-lease",
  },
}) do
  actions[name] = {
    desc = def[1],
    changes = true,
    fn = function(ctx)
      local branch = local_branch(ctx)
      local remote, followed = push_remote(ctx, branch)
      if not remote then
        return
      end
      local ref = push_destination(ctx, branch, remote)
      local replaced = ref:gsub("^refs/heads/", "")
      local question = ("gin: replace %s on %s%s, for everyone?"):format(
        replaced,
        remote,
        replaced ~= branch and " with " .. branch or ""
      )
      if def[2] and not ctx.host.confirm(question) then
        return
      end
      ctx.gin.command(
        support.join(
          { "push" },
          { def[2] },
          followed and {} or { "--set-upstream" },
          { remote, ("refs/heads/%s:%s"):format(branch, ref) }
        ),
        { cwd = ctx.meta.parsed.root }
      )
    end,
  }
end

actions.pull = {
  desc = "bring the branch up to its upstream, fast-forward unless it is the current one",
  changes = true,
  fn = function(ctx)
    local name = local_branch(ctx)
    local options = { cwd = ctx.meta.parsed.root }
    if
      support.query(ctx, { "symbolic-ref", "--quiet", "HEAD" }).stdout
      == "refs/heads/" .. name .. "\n"
    then
      ctx.gin.command({ "pull" }, options)
      return
    end
    local remote, ref = support
      .ask(ctx, {
        "for-each-ref",
        "--format=%(upstream:remotename) %(upstream:remoteref)",
        "refs/heads/" .. name,
      })
      :match("^(%S+) (%S+)$")
    if not remote then
      error(("gin: %s has no upstream"):format(name), 0)
    end
    ctx.gin.command({ "fetch", remote, ref .. ":refs/heads/" .. name }, options)
  end,
}

actions.fetch = {
  desc = "fetch from every remote, dropping the branches no longer there",
  changes = true,
  fn = function(ctx)
    ctx.gin.command({ "fetch", "--all", "--prune" }, { cwd = ctx.meta.parsed.root })
  end,
}

---@type gin.View
return {
  title = { "branch" },
  filetype = "gin-branch",
  -- With --list, an argument is a pattern, never a branch to make: reading
  -- a view again must change nothing.
  fetch = refs.reader({ "branch", "--list" }),
  decorate = function(meta)
    meta.entries = meta.data.entries or {}
  end,
  commits = true,
  line_items = true,
  detail = require("gin.view.ref_detail").detail,
  actions = actions,
  primary = "log",
  secondary = "show",
  yank = "yank:branch",
}
