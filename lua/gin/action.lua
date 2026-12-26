-- Actions: what can be done on the lines of a vim-gin buffer. Each is mapped
-- as <Plug>(gin-action-{name}) on the buffer; key mappings are left to the
-- ftplugin and the user.

local view = require("gin.view")

local M = {}

---@class gin.Action
---@field desc string
---@field fn fun(ctx: gin.ActionContext)
---@field when? fun(meta: gin.ViewMeta): boolean whether it is there for what was read, always when nil
---@field changes? boolean it changes the repository, and so has the key of the Vim command that edits text the way closest to it

---@class gin.ActionContext
---@field gin gin.Api
---@field host gin.Host
---@field bufnr integer
---@field meta gin.ViewMeta
---@field first integer the first line acted on
---@field last integer the last line acted on
---@field entries string[][] the entries of those lines, once each, in order
---@field key? boolean whether a key asked for the action, rather than its name

---The openers an action that opens a view comes with.
local OPENERS = {
  { suffix = "", opener = "edit" },
  { suffix = ":split", opener = "split" },
  { suffix = ":vsplit", opener = "vsplit" },
  { suffix = ":tab", opener = "tabedit" },
}

---Make `name` and its `:split`, `:vsplit` and `:tab` variants, each calling
---`fn` with the opener to use.
---@param actions table<string, gin.Action>
---@param name string
---@param desc string
---@param fn fun(ctx: gin.ActionContext, opener: string)
function M.openers(actions, name, desc, fn)
  for _, o in ipairs(OPENERS) do
    actions[name .. o.suffix] = {
      desc = o.suffix == "" and desc or desc .. " (" .. o.opener .. ")",
      fn = function(ctx)
        fn(ctx, o.opener)
      end,
    }
  end
end

---Add `select` to `actions`, selecting the commit of every entry acted on, or
---leaving it out when selected, and `select:clear`. For a view whose entries
---are commits.
---@param actions table<string, gin.Action>
function M.select(actions)
  local selection = require("gin.selection")
  actions.select = {
    desc = "select the commits as the other side of an action, or leave them out",
    fn = function(ctx)
      if #ctx.entries == 0 then
        M.nothing(ctx, "gin: nothing to act on in this line")
      end
      -- Once each: lines that each name a commit, as those of an annotation
      -- do, would toggle it as many times.
      local ids, seen = {}, {}
      for _, entry in ipairs(ctx.entries) do
        if not seen[entry[1]] then
          seen[entry[1]] = true
          ids[#ids + 1] = entry[1]
        end
      end
      selection.toggle(ctx.host, ctx.meta.parsed.root, ids)
      view.show_selected_of(ctx.host, ctx.meta.parsed.root)
    end,
  }
  actions["select:clear"] = {
    desc = "clear the selection of the worktree",
    fn = function(ctx)
      selection.clear(ctx.host, ctx.meta.parsed.root)
      view.show_selected_of(ctx.host, ctx.meta.parsed.root)
    end,
  }
end

-- What an action raises, asked for by a key, on a line that names nothing.
local NOTHING = setmetatable({}, {
  __tostring = function()
    return "gin: nothing here"
  end,
})

---Raise `message`, telling why the lines acted on name nothing to act on;
---nothing at all when a key asked for the action.
---@param ctx gin.ActionContext
---@param message string
function M.nothing(ctx, message)
  if ctx.key then
    error(NOTHING, 0)
  end
  error(message, 0)
end

---Per host, per buffer: the action last chosen by name, for `repeat`.
---@type table<gin.Host, table<integer, string>>
local chosen = setmetatable({}, { __mode = "k" })

---The actions of `view_def`, or those there for what was read as `meta`.
---@param view_def gin.View
---@param meta? gin.ViewMeta
---@return table<string, gin.Action>
local function actions_of(view_def, meta)
  local all = {}
  for name, action in pairs(view_def.actions or {}) do
    if not (meta and action.when) or action.when(meta) then
      all[name] = action
    end
  end
  all.choice = {
    desc = "choose an action by name",
    fn = function(ctx)
      local name = ctx.host.input("action: ", "customlist,gin#action#complete")
      if not name or name == "" then
        return
      end
      -- Remembering choice or repeat would make repeat call itself.
      if name ~= "choice" and name ~= "repeat" then
        chosen[ctx.host] = chosen[ctx.host] or {}
        chosen[ctx.host][ctx.bufnr] = name
      end
      M.run(ctx.gin, ctx.host, ctx.bufnr, name, ctx.first, ctx.last)
    end,
  }
  all["repeat"] = {
    desc = "repeat the action last chosen by name",
    fn = function(ctx)
      local name = (chosen[ctx.host] or {})[ctx.bufnr]
      if not name then
        ctx.host.echo("gin: no action to repeat", "WarningMsg")
        return
      end
      M.run(ctx.gin, ctx.host, ctx.bufnr, name, ctx.first, ctx.last)
    end,
  }
  all.help = {
    desc = "list the actions and the keys mapped to them",
    fn = function(ctx)
      ctx.host.echo(M.help(ctx.host, all))
    end,
  }
  if view_def.detail then
    all.detail = {
      desc = "show or hide the detail panel in this window",
      fn = function(ctx)
        -- Required here: the views require this module.
        if not require("gin.view.detail").toggle(ctx.gin, ctx.host, ctx.bufnr) then
          M.nothing(ctx, "gin: nothing to tell of the lines here")
        end
      end,
    }
  end
  return all
end

---@param all table<string, gin.Action>
---@return string[]
local function sorted_names(all)
  local names = {}
  for name in pairs(all) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

---The action names of `view_def`, sorted; with `meta`, of those there for what
---was read as it.
---@param view_def gin.View
---@param meta? gin.ViewMeta
---@return string[]
function M.names(view_def, meta)
  return sorted_names(actions_of(view_def, meta))
end

---The key going to what each action opens, by the action, as gf goes to a
---file.
local GOES = {
  file = "gf",
  diff = "gd",
  parent = "gp",
  child = "gc",
}

---The keys of the actions changing the repository: the key of the Vim command
---closest to each, which a buffer not to be edited has no other use for, and
---the key in visual mode of an action on several lines. An action without one
---is reached by name.
local CHANGES = {
  amend = { "J" },
  add = { "o" },
  ["branch:new"] = { "o" },
  ["branch:set"] = { "gB" },
  ["cherry-pick"] = { "p" },
  apply = { "p" },
  pop = { "P" },
  commit = { "cc" },
  delete = { "dd", "d" },
  discard = { "dd", "d" },
  drop = { "dd", "d" },
  fixup = { "J", "J" },
  patch = { "gS" },
  remove = { "dd", "d" },
  rename = { "cw" },
  reword = { "cw" },
  split = { "gS" },
  switch = { "i" },
  toggle = { "x", "x" },
}

---The default keys of `view_def` as { lhs, action, mode }, in normal mode
---unless `mode` says otherwise. A key that opens a view in a new window
---splits it vertically when `vertical`.
---@param view_def gin.View
---@param vertical boolean
---@return { [1]: string, [2]: string, [3]?: string }[]
function M.keys(view_def, vertical)
  local all = actions_of(view_def)
  local keys = { { "a", "choice" }, { ".", "repeat" }, { "?", "help" } }
  if view_def.primary then
    keys[#keys + 1] = { "<CR>", view_def.primary }
  end
  if view_def.secondary then
    -- Both, as terminals tell apart one or the other, or neither.
    keys[#keys + 1] = { "<S-CR>", view_def.secondary }
    keys[#keys + 1] = { "<C-CR>", view_def.secondary }
  end
  if view_def.primary and all[view_def.primary .. ":split"] then
    local split = vertical and ":vsplit" or ":split"
    keys[#keys + 1] = { "<C-w><CR>", view_def.primary .. split }
  end
  if all.select then
    keys[#keys + 1] = { "x", "select" }
    keys[#keys + 1] = { "x", "select", "x" }
    keys[#keys + 1] = { "X", "select:clear" }
  end
  if all.detail then
    keys[#keys + 1] = { "K", "detail" }
  end
  if view_def.yank then
    keys[#keys + 1] = { "yy", view_def.yank }
    keys[#keys + 1] = { "y", view_def.yank, "x" }
  end
  for _, name in ipairs(sorted_names(all)) do
    if name == "yank:commit" and view_def.yank ~= name then
      keys[#keys + 1] = { "YY", name }
      keys[#keys + 1] = { "Y", name, "x" }
    end
    local change = all[name].changes and CHANGES[name]
    if change then
      keys[#keys + 1] = { change[1], name }
      if change[2] then
        keys[#keys + 1] = { change[2], name, "x" }
      end
    end
    if GOES[name] then
      keys[#keys + 1] = { GOES[name], name }
    end
  end
  return keys
end

---The help text: one line per action with the keys mapped to it.
---@param host gin.Host
---@param actions table<string, gin.Action>
---@return string
function M.help(host, actions)
  local keys = {}
  for _, map in ipairs(host.keymaps()) do
    local name = map.rhs:match("^<Plug>%(gin%-action%-(.+)%)$")
    if name and not map.lhs:match("^<Plug>") then
      keys[name] = keys[name] and (keys[name] .. " " .. map.lhs) or map.lhs
    end
  end
  -- The window variants of an action share its line, and their keys join its
  -- own: they differ in nothing but where the view opens.
  local names, variants = {}, {}
  for name in pairs(actions) do
    local base
    for _, o in ipairs(OPENERS) do
      if o.suffix ~= "" and name:sub(-#o.suffix) == o.suffix then
        base = name:sub(1, -#o.suffix - 1)
      end
    end
    if base and actions[base] then
      variants[base] = true
      if keys[name] then
        keys[base] = keys[base] and (keys[base] .. " " .. keys[name]) or keys[name]
      end
    else
      names[#names + 1] = name
    end
  end
  table.sort(names)
  local key_width, name_width = 0, 0
  for _, name in ipairs(names) do
    key_width = math.max(key_width, #(keys[name] or ""))
    name_width = math.max(name_width, #name)
  end
  local lines = {}
  for _, name in ipairs(names) do
    local key = keys[name] or ""
    lines[#lines + 1] = key
      .. (" "):rep(key_width - #key + 2)
      .. name
      .. (" "):rep(name_width - #name + 2)
      .. actions[name].desc
      .. (variants[name] and " (also :split, :vsplit, :tab)" or "")
  end
  return table.concat(lines, "\n")
end

---Run the action `name` of the buffer `bufnr` on its lines `first`..`last`.
---@param gin gin.Api
---@param host gin.Host
---@param bufnr integer
---@param name string
---@param first integer
---@param last integer
---@param opts? { key?: boolean } `key` when a key asked for it: a line that
---names nothing then makes it do nothing, quietly, as a key pressed in the
---wrong place should, while an action chosen by name says why.
function M.run(gin, host, bufnr, name, first, last, opts)
  local meta = view.meta(host, bufnr)
  if not meta then
    error("gin: the buffer is still being read", 0)
  end
  local action = actions_of(view.get(meta.view), meta)[name]
  if not action then
    error("gin: no action named " .. name .. " here", 0)
  end
  if first > last then
    first, last = last, first
  end
  local entries, seen = {}, {}
  for lnum = first, last do
    local entry = meta.entries[lnum]
    if entry and not seen[entry] then
      seen[entry] = true
      entries[#entries + 1] = entry
    end
  end
  local key = opts and opts.key or false
  local ok, err = pcall(action.fn, {
    gin = gin,
    host = host,
    bufnr = bufnr,
    meta = meta,
    first = first,
    last = last,
    entries = entries,
    key = key,
  })
  if not ok and err ~= NOTHING then
    error(err, 0)
  end
end

---The single entry acted on, or an error telling why there is none.
---@param ctx gin.ActionContext
---@return string[]
function M.entry(ctx)
  if #ctx.entries == 0 then
    M.nothing(ctx, "gin: nothing to act on in this line")
  end
  return ctx.entries[1]
end

return M
