require("support.probe")
local fake_host = require("support.fake_host")
local api = require("gin.api")
local view = require("gin.view")
local action = require("gin.action")
local selection = require("gin.selection")

local function ok(stdout)
  return { code = 0, stdout = stdout or "", stderr = "" }
end

local function setup()
  local host = fake_host.new({
    cwd = "/repo",
    dirs = { "/repo", "/repo/.git", "/lib", "/lib/.git" },
  })
  local gin = api.new(function()
    return host
  end)
  return host, gin
end

-- kkk on lines 1 and 2, zzz on line 3.
local OUTPUT = "kkk\tx\n=\ta\nzzz\ty\n"

local function log(host, gin, name)
  local bufnr = host.load(name)
  view.read(gin, host, bufnr, name)
  host.finish(ok(OUTPUT))
  return bufnr
end

describe("the selection", function()
  it("select the commit of the line in every view of the worktree", function()
    local host, gin = setup()
    local a = log(host, gin, "gin:///repo;view=probe#")
    local b = log(host, gin, "gin:///repo;view=probe#--all")
    local elsewhere = log(host, gin, "gin:///lib;view=probe#")
    action.run(gin, host, a, "select", 1, 1)
    assert.same({ "kkk" }, selection.list(host, "/repo"))
    assert.same({ 1, 2 }, host.selected[a])
    assert.same({ 1, 2 }, host.selected[b])
    assert.same({}, host.selected[elsewhere])
  end)

  it("leave out a selected commit, and select the commits of every line selected", function()
    local host, gin = setup()
    local bufnr = log(host, gin, "gin:///repo;view=probe#")
    action.run(gin, host, bufnr, "select", 1, 3)
    assert.same({ "kkk", "zzz" }, selection.list(host, "/repo"))
    assert.same({ 1, 2, 3 }, host.selected[bufnr])
    action.run(gin, host, bufnr, "select", 2, 2)
    assert.same({ "zzz" }, selection.list(host, "/repo"))
    assert.same({ 3 }, host.selected[bufnr])
  end)

  it(
    "select a commit once when several lines selected name it, as those of an annotation do",
    function()
      local host, gin = setup()
      local name = "gin:///repo;view=probe#"
      local bufnr = host.load(name)
      view.read(gin, host, bufnr, name)
      host.finish(ok("kkk\tx\nkkk\ty\n"))
      action.run(gin, host, bufnr, "select", 1, 2)
      assert.same({ "kkk" }, selection.list(host, "/repo"))
    end
  )

  it("stay shown when a view is read again", function()
    local host, gin = setup()
    local bufnr = log(host, gin, "gin:///repo;view=probe#")
    action.run(gin, host, bufnr, "select", 3, 3)
    host.selected[bufnr] = nil
    view.read(gin, host, bufnr, "gin:///repo;view=probe#")
    host.finish(ok(OUTPUT))
    assert.same({ 3 }, host.selected[bufnr])
  end)

  it("are all cleared with select:clear", function()
    local host, gin = setup()
    local bufnr = log(host, gin, "gin:///repo;view=probe#")
    action.run(gin, host, bufnr, "select", 1, 3)
    action.run(gin, host, bufnr, "select:clear", 1, 1)
    assert.same({}, selection.list(host, "/repo"))
    assert.same({}, host.selected[bufnr])
  end)

  it(
    "start every line of a view that can select with the selection column, though none is selected",
    function()
      local host, gin = setup()
      local bufnr = log(host, gin, "gin:///repo;view=probe#")
      assert.same({}, host.selected[bufnr])
      assert.same(
        { lnums = {}, text = require("gin.glyph").PRESETS.nerdfont.selected },
        host.selected_columns[bufnr]
      )
    end
  )

  it("show the selected glyph before the first line of each selected entry", function()
    local host, gin = setup()
    local bufnr = log(host, gin, "gin:///repo;view=probe#")
    action.run(gin, host, bufnr, "select", 1, 3)
    assert.same(
      { lnums = { 1, 3 }, text = require("gin.glyph").PRESETS.nerdfont.selected },
      host.selected_columns[bufnr]
    )
  end)

  it("show the selected glyph of the preset chosen, or the one g:gin_glyphs sets", function()
    local host, gin = setup()
    host.settings.glyph_preset = "ascii"
    local bufnr = log(host, gin, "gin:///repo;view=probe#")
    action.run(gin, host, bufnr, "select", 3, 3)
    assert.same({ lnums = { 3 }, text = "*" }, host.selected_columns[bufnr])
    host.dict_settings.glyphs = { selected = "M" }
    action.run(gin, host, bufnr, "select", 1, 1)
    assert.same({ lnums = { 1, 3 }, text = "M" }, host.selected_columns[bufnr])
  end)

  it("show no glyph, and no column for it, when g:gin_glyphs makes it empty", function()
    local host, gin = setup()
    host.dict_settings.glyphs = { selected = "" }
    local bufnr = log(host, gin, "gin:///repo;view=probe#")
    action.run(gin, host, bufnr, "select", 1, 1)
    assert.same({ 1, 2 }, host.selected[bufnr])
    assert.is_nil(host.selected_columns[bufnr])
  end)

  it("are toggled with x and cleared with X", function()
    local keys = {}
    for _, key in ipairs(action.keys(view.get("probe"), false)) do
      keys[(key[3] or "n") .. key[1]] = key[2]
    end
    assert.same({ "select", "select", "select:clear" }, { keys.nx, keys.xx, keys.nX })
  end)
end)
