-- The glyphs the statusline of a view and the detail panel draw with, from a
-- preset g:gin_glyph_preset chooses, each overridden by g:gin_glyphs.
-- They are read on every draw, so a change to either shows on the next.

local M = {}

---`code` as UTF-8: Lua 5.1 has no "\u{...}" escape.
---@param code integer
---@return string
function M.utf8(code)
  if code < 0x80 then
    return string.char(code)
  elseif code < 0x800 then
    return string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40)
  elseif code < 0x10000 then
    return string.char(
      0xE0 + math.floor(code / 0x1000),
      0x80 + math.floor(code / 0x40) % 0x40,
      0x80 + code % 0x40
    )
  end
  return string.char(
    0xF0 + math.floor(code / 0x40000),
    0x80 + math.floor(code / 0x1000) % 0x40,
    0x80 + math.floor(code / 0x40) % 0x40,
    0x80 + code % 0x40
  )
end

local u = M.utf8

-- The glyphs by name, in the order the help lists them.
M.NAMES = {
  "view",
  "edit",
  "selected",
  "ellipsis",
  "worktree",
  "line",
  "separator",
  "commit",
  "author",
  "date",
  "file",
  "added",
  "removed",
  "dot",
  "branch",
  "traffic",
  "alert",
  "checked",
  "partial",
  "graph_commit",
  "graph_merge",
  "border_top_left",
  "border_top",
  "border_top_right",
  "border_right",
  "border_bottom_right",
  "border_bottom",
  "border_bottom_left",
  "border_left",
}

---@alias gin.Glyphs table<string, string>

---@type table<string, gin.Glyphs>
M.PRESETS = {
  nerdfont = {
    view = u(0xF441), -- nf-oct-eye
    edit = u(0xF448), -- nf-oct-pencil
    selected = u(0xF435), -- nf-oct-pin
    ellipsis = "…",
    worktree = u(0xF401), -- nf-oct-repo
    line = u(0xE0A1), -- nf-pl-line_number
    separator = u(0xE0B3), -- nf-pl-right_soft_divider
    commit = u(0xF417), -- nf-oct-git_commit
    author = u(0xF007), -- nf-fa-user
    date = u(0xF017), -- nf-fa-clock_o
    file = u(0xF4A5), -- nf-oct-file
    added = "+",
    removed = "-",
    dot = "",
    branch = u(0xF418), -- nf-oct-git_branch
    traffic = u(0xF46A), -- nf-oct-sync
    alert = u(0xF421), -- nf-oct-alert
    -- One family, as ◐ is drawn larger than ● by many fonts.
    checked = u(0xF111), -- nf-fa-circle
    partial = u(0xF042), -- nf-fa-adjust
    graph_commit = "●",
    graph_merge = "○",
    border_top_left = "╭",
    border_top = "─",
    border_top_right = "╮",
    border_right = "│",
    border_bottom_right = "╯",
    border_bottom = "─",
    border_bottom_left = "╰",
    border_left = "│",
  },
  unicode = {
    view = "",
    edit = "✎",
    selected = "●",
    ellipsis = "…",
    worktree = "⌂",
    line = "",
    separator = "│",
    commit = "◉",
    author = "",
    date = "",
    file = "",
    added = "+",
    removed = "-",
    dot = "·",
    branch = "⚑",
    traffic = "",
    alert = "⚠",
    checked = "●",
    -- Not ◐, which many fonts draw larger than ●.
    partial = "•",
    graph_commit = "●",
    graph_merge = "○",
    border_top_left = "╭",
    border_top = "─",
    border_top_right = "╮",
    border_right = "│",
    border_bottom_right = "╯",
    border_bottom = "─",
    border_bottom_left = "╰",
    border_left = "│",
  },
  ascii = {
    view = "",
    edit = "",
    selected = "*",
    ellipsis = "...",
    worktree = "",
    line = "",
    separator = "|",
    commit = "",
    author = "",
    date = "",
    file = "",
    added = "+",
    removed = "-",
    dot = "-",
    branch = "",
    traffic = "",
    alert = "!",
    checked = "x",
    partial = "-",
    -- The graph is that of git.
    graph_commit = "",
    graph_merge = "",
    border_top_left = "+",
    border_top = "-",
    border_top_right = "+",
    border_right = "|",
    border_bottom_right = "+",
    border_bottom = "-",
    border_bottom_left = "+",
    border_left = "|",
  },
}

-- The preset used when none is chosen.
M.DEFAULT_PRESET = "nerdfont"

---The glyphs to draw with now: those of g:gin_glyph_preset, or of the
---default preset when it names none there is, with what g:gin_glyphs sets
---in place of each. A border glyph is taken only a cell wide, as the detail
---panel is laid out for.
---@param host gin.Host
---@return gin.Glyphs
function M.resolve(host)
  local preset = M.PRESETS[host.setting("glyph_preset") or ""] or M.PRESETS[M.DEFAULT_PRESET]
  local glyphs = {}
  for name, value in pairs(preset) do
    -- With 'ambiwidth' the lines of a box may take two.
    local wide = name:find("^border_") and host.width(value) ~= 1
    glyphs[name] = wide and M.PRESETS.ascii[name] or value
  end
  for name, value in pairs(host.setting_dict("glyphs") or {}) do
    if
      preset[name]
      and type(value) == "string"
      and (not name:find("^border_") or host.width(value) == 1)
    then
      glyphs[name] = value
    end
  end
  return glyphs
end

---What the graph of a log is drawn with; nil to leave it to git, which draws
---one in ASCII.
---@param host gin.Host
---@return { commit: string, merge: string }?
function M.graph(host)
  local glyphs = M.resolve(host)
  if glyphs.graph_commit == "" or glyphs.graph_merge == "" then
    return nil
  end
  return { commit = glyphs.graph_commit, merge = glyphs.graph_merge }
end

---The border of a detail panel in `glyphs`, clockwise from its top-left corner.
---@param glyphs gin.Glyphs
---@return string[]
function M.border(glyphs)
  return {
    glyphs.border_top_left,
    glyphs.border_top,
    glyphs.border_top_right,
    glyphs.border_right,
    glyphs.border_bottom_right,
    glyphs.border_bottom,
    glyphs.border_bottom_left,
    glyphs.border_left,
  }
end

---`value` followed by a space to set it off from what follows, or nothing
---when it is empty.
---@param value string
---@return string
function M.lead(value)
  return value ~= "" and (value .. " ") or ""
end

return M
