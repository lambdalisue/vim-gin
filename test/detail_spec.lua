require("support.probe")
local fake_host = require("support.fake_host")
local api = require("gin.api")
local view = require("gin.view")
local action = require("gin.action")
local detail = require("gin.view.detail")

local function ok(stdout)
  return { code = 0, stdout = stdout, stderr = "" }
end

local function setup()
  local host = fake_host.new({ cwd = "/repo", dirs = { "/repo", "/repo/.git" } })
  -- The layout is pinned in the ascii preset, whose labels are the words
  -- alone; the glyphs of the others are pinned on their own below.
  host.settings.glyph_preset = "ascii"
  local gin = api.new(function()
    return host
  end)
  return host, gin
end

local NAME = "gin:///repo;view=lines#a.lua"

---git's annotation of a file whose lines the commits `commits` wrote, in
---order.
---@param commits string[]
local function annotation(commits)
  local out = {}
  for i, id in ipairs(commits) do
    out[#out + 1] = ("%s %d) line %d\n"):format(id, i, i)
  end
  return table.concat(out)
end

---Read `NAME` annotated by `commits`, and return its buffer.
local function read(host, gin, commits)
  local bufnr = host.load(NAME)
  view.read(gin, host, bufnr, NAME)
  host.finish(ok(annotation(commits)))
  return bufnr
end

---What git tells of a commit, as the panel asks for it.
local function details(title)
  return (title or "add the answer") .. "\nIt is 42.\n"
end

---The texts of the lines of `shown`.
local function texts(shown)
  local out = {}
  for i, line in ipairs(shown.lines) do
    local parts = {}
    for j, chunk in ipairs(line) do
      parts[j] = chunk.text
    end
    out[i] = table.concat(parts)
  end
  return out
end

---The timers running, not cancelled.
local function running(host)
  local out = {}
  for _, timer in ipairs(host.timers) do
    if not timer.cancelled then
      out[#out + 1] = timer
    end
  end
  return out
end

---Move the cursor of `bufnr` to `lnum`, as the editor tells the core.
local function move(gin, host, bufnr, lnum)
  host.cursors[bufnr] = lnum
  detail.cursor_moved(gin, host, bufnr)
end

local COMMITS = { "kkk", "kkk", "zzz", "kkk" }

---Read with a panel tall enough for every line the commit tells, and
---return the buffer once git told of the commit under the cursor.
local function told(host, gin)
  host.settings.detail_height = "12"
  local bufnr = read(host, gin, COMMITS)
  host.fire_timers()
  host.finish(ok(details()))
  return bufnr
end

describe("the detail panel", function()
  it("tells what the line does when git fails", function()
    local host, gin = setup()
    local bufnr = read(host, gin, COMMITS)
    host.fire_timers()
    host.finish({ code = 1, stdout = "", stderr = "fatal: bad object" })
    assert.same(
      { "commit kkk", "one" },
      { texts(host.details[bufnr])[1], texts(host.details[bufnr])[2] }
    )
  end)

  it("asks no more of an entry git told nothing of, when the cursor comes back to it", function()
    local def = assert(view.get("lines").detail)
    local fetch = def.fetch
    local asked = 0
    -- An answer with nothing in it, as a fetch gives where the line tells
    -- nothing either.
    def.fetch = function(_, _, _, _, done)
      asked = asked + 1
      done()
    end
    local ok_, err = pcall(function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      host.fire_timers()
      move(gin, host, bufnr, 3)
      host.fire_timers()
      move(gin, host, bufnr, 1)
      host.fire_timers()
      assert.equal(2, asked)
      assert.same("commit kkk", texts(host.details[bufnr])[1])
    end)
    def.fetch = fetch
    assert(ok_, err)
  end)

  describe("swaps its content as the cursor moves", function()
    it("showing at once what the line tells of its commit, before git is asked", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      assert.equal(1, #host.runs)
      assert.equal("commit kkk", texts(host.details[bufnr])[1])
      move(gin, host, bufnr, 3)
      assert.equal("commit zzz", texts(host.details[bufnr])[1])
      assert.equal(1, #host.runs)
    end)

    it("asking git once the cursor stayed on the commit for a moment", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      assert.same({ detail.DEBOUNCE }, { running(host)[1].ms, running(host)[2] })
      assert.is_true(detail.DEBOUNCE > 0 and detail.DEBOUNCE <= 200)
      host.fire_timers()
      assert.equal(2, #host.runs)
      host.finish(ok(details()))
      assert.equal("add the answer", texts(host.details[bufnr])[1])
    end)

    it("asking git nothing of a commit the cursor only passed over", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      move(gin, host, bufnr, 3)
      move(gin, host, bufnr, 4)
      assert.equal(1, #running(host))
      host.fire_timers()
      assert.equal(2, #host.runs)
      assert.equal("kkk", host.runs[2].argv[#host.runs[2].argv])
    end)

    it("showing what git told at once when the cursor comes back to a commit", function()
      local host, gin = setup()
      local bufnr = told(host, gin)
      move(gin, host, bufnr, 3)
      move(gin, host, bufnr, 1)
      assert.equal("add the answer", texts(host.details[bufnr])[1])
      assert.same({}, running(host))
    end)

    it("running git once per commit and read", function()
      local host, gin = setup()
      local bufnr = told(host, gin)
      move(gin, host, bufnr, 3)
      host.fire_timers()
      host.finish(ok(details("ask the question")))
      move(gin, host, bufnr, 4)
      host.fire_timers()
      assert.equal(3, #host.runs)
      assert.equal("add the answer", texts(host.details[bufnr])[1])
      view.read(gin, host, bufnr, NAME)
      host.finish(ok(annotation(COMMITS)))
      host.fire_timers()
      assert.equal(5, #host.runs)
    end)

    it("ignoring what git tells once the cursor moved to another commit", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      host.fire_timers()
      move(gin, host, bufnr, 3)
      host.finish(ok(details()))
      assert.equal("commit zzz", texts(host.details[bufnr])[1])
    end)

    it("ignoring what git tells once the panel was hidden", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      host.fire_timers()
      detail.toggle(gin, host, bufnr)
      host.finish(ok(details()))
      assert.is_nil(host.details[bufnr])
    end)

    it("staying open all the while, drawn again only when its content changed", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      local draws = host.detail_draws
      move(gin, host, bufnr, 2)
      assert.equal(draws, host.detail_draws)
      move(gin, host, bufnr, 3)
      assert.equal(draws + 1, host.detail_draws)
      assert.equal(0, host.detail_closes)
    end)

    it("left blank on a line of no commit, without asking git", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      move(gin, host, bufnr, 9)
      host.fire_timers()
      assert.equal(1, #host.runs)
      for _, text in ipairs(texts(host.details[bufnr])) do
        assert.equal("", text)
      end
    end)
  end)

  describe("keeps one size from line to line", function()
    ---The panel with the g:gin_* `settings` set, in a
    ---window `win`.
    local function sized(settings, win)
      local host, gin = setup()
      for name, value in pairs(settings) do
        host.settings[name] = value
      end
      local bufnr = host.load(NAME)
      host.windows[bufnr] = win or {}
      view.read(gin, host, bufnr, NAME)
      host.finish(ok(annotation(COMMITS)))
      return host.details[bufnr]
    end

    it("a third of the window high with its border by default, as wide as the window", function()
      local shown = sized({})
      assert.same({ 8, 80 }, { shown.height, shown.width })
      assert.equal(6, #shown.lines)
      assert.equal(10, sized({}, { height = 30 }).height)
      assert.equal(10, sized({}, { height = 32 }).height)
    end)

    it("as many rows high as g:gin_detail_height says", function()
      assert.equal(5, sized({ detail_height = "5" }).height)
    end)

    it("as high as the fraction of the window g:gin_detail_height says below 1", function()
      assert.equal(10, sized({ detail_height = "0.25" }, { height = 40 }).height)
      assert.equal(6, sized({ detail_height = "0.25" }, { height = 24 }).height)
    end)

    it("as g:gin_{view}_detail_height says for its view before g:gin_detail_height", function()
      local settings = { detail_height = "5", lines_detail_height = "7" }
      assert.equal(7, sized(settings).height)
      settings.lines_detail_height = "0.5"
      assert.equal(12, sized(settings).height)
    end)

    it("leaving the height of other views to g:gin_{view}_detail_height of theirs", function()
      assert.equal(5, sized({ detail_height = "5", log_detail_height = "7" }).height)
    end)

    it("passing over a height that is neither rows nor a fraction", function()
      local settings = { detail_height = "5" }
      for _, value in ipairs({ "0", "-2", "2.5", "x" }) do
        settings.lines_detail_height = value
        assert.equal(5, sized(settings).height)
      end
      assert.equal(8, sized({ detail_height = "0" }).height)
      assert.equal(8, sized({ detail_height = "1.5" }).height)
    end)

    it("no more than half the window high", function()
      local host, gin = setup()
      host.settings.detail_height = "8"
      local bufnr = read(host, gin, COMMITS)
      host.windows[bufnr] = { height = 11 }
      detail.cursor_moved(gin, host, bufnr)
      assert.equal(5, host.details[bufnr].height)
      assert.equal(12, sized({ detail_height = "20" }).height)
      assert.equal(12, sized({ detail_height = "0.75" }).height)
    end)

    it("no less than 3 rows high, a row of content within its border", function()
      assert.equal(3, sized({ detail_height = "1" }).height)
      assert.equal(3, sized({ detail_height = "0.05" }).height)
      assert.equal(3, sized({}, { height = 7 }).height)
    end)

    it("leaving rows it has no content for blank", function()
      local host, gin = setup()
      host.settings.detail_height = "12"
      local bufnr = told(host, gin)
      local full = host.details[bufnr]
      move(gin, host, bufnr, 3)
      local quick = host.details[bufnr]
      assert.same({ full.row, full.height, full.width }, { quick.row, quick.height, quick.width })
      assert.same({ "commit zzz", "", "" }, { texts(quick)[1], texts(quick)[6], texts(quick)[10] })
      assert.equal(10, #quick.lines)
    end)

    it("cutting content longer than it, its last row the ellipsis glyph", function()
      local host, gin = setup()
      host.settings.detail_height = "5"
      local bufnr = read(host, gin, COMMITS)
      assert.same({ "commit kkk", "one", "..." }, texts(host.details[bufnr]))
      assert.equal("GinDetailDim", host.details[bufnr].lines[3][1].group)
    end)

    it("and shows none in a window too low for a row of content", function()
      local host, gin = setup()
      local bufnr = host.load(NAME)
      host.windows[bufnr] = { height = 5 }
      view.read(gin, host, bufnr, NAME)
      host.finish(ok(annotation(COMMITS)))
      assert.is_nil(host.details[bufnr])
    end)
  end)

  describe("lies where g:gin_detail_position says", function()
    ---The panel and the room made for it with g:gin_detail_position set to
    ---`position`, in a window `win` with the cursor on the row `row`.
    local function placed(position, win)
      local host, gin = setup()
      host.settings.detail_position = position
      local bufnr = host.load(NAME)
      host.windows[bufnr] = win or {}
      view.read(gin, host, bufnr, NAME)
      host.finish(ok(annotation(COMMITS)))
      local shown = host.details[bufnr]
      return { shown.row, shown.col, shown.width, shown.height }, host.rooms[bufnr], host
    end

    it("docked at the bottom, as wide as the window, by default", function()
      local frame, room = placed(nil, { textoff = 4 })
      assert.same({ 16, 0, 80, 8 }, frame)
      assert.same({ below = 8 }, room)
    end)

    it("docked at the bottom with 'bottom', and for a value it does not know", function()
      assert.same({ 16, 0, 80, 8 }, (placed("bottom")))
      assert.same({ 16, 0, 80, 8 }, (placed("left")))
    end)

    it("docked at the top with 'top'", function()
      local frame, room = placed("top")
      assert.same({ 0, 0, 80, 8 }, frame)
      assert.same({ above = 8 }, room)
    end)

    it("with 'auto', at the bottom or the top, away from the half the cursor is in", function()
      local frame, room = placed("auto", { row = 12 })
      assert.same({ 16, 0, 80, 8 }, frame)
      assert.is_nil(room)
      assert.same({ 0, 0, 80, 8 }, (placed("auto", { row = 13 })))
    end)

    it("with 'right', docked at the right edge, as high as the window", function()
      local frame = placed("right", { width = 120 })
      assert.same({ 0, 70, 50, 24 }, frame)
    end)

    it("with 'right', as wide as g:gin_detail_width says, at most half the text", function()
      local host, gin = setup()
      host.settings.detail_position = "right"
      host.settings.detail_width = "30"
      local bufnr = read(host, gin, COMMITS)
      assert.same({ 50, 30 }, { host.details[bufnr].col, host.details[bufnr].width })
      assert.same({ 0, 42, 38, 24 }, (placed("right", { width = 80, textoff = 4 })))
    end)

    it(
      "with 'right', as wide as the fraction of the text g:gin_detail_width says below 1",
      function()
        local host, gin = setup()
        host.settings.detail_position = "right"
        host.settings.detail_width = "0.25"
        local bufnr = host.load(NAME)
        host.windows[bufnr] = { width = 124, textoff = 4 }
        view.read(gin, host, bufnr, NAME)
        host.finish(ok(annotation(COMMITS)))
        assert.equal(30, host.details[bufnr].width)
      end
    )

    it("with 'right', as wide as g:gin_{view}_detail_width says for its view first", function()
      local host, gin = setup()
      host.settings.detail_position = "right"
      host.settings.detail_width = "30"
      host.settings.lines_detail_width = "20"
      host.settings.log_detail_width = "10"
      local bufnr = read(host, gin, COMMITS)
      assert.equal(20, host.details[bufnr].width)
    end)

    it("with 'right', making room after each line only where lines do not wrap", function()
      local _, room = placed("right", { width = 120, wrap = false })
      assert.same({ right = 50 }, room)
      _, room = placed("right", { width = 120 })
      assert.is_nil(room)
    end)
  end)

  describe("keeps every line able to come out from under it", function()
    it("keeping the cursor out from under it on every move", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      move(gin, host, bufnr, 3)
      assert.same({ window = 1000 + bufnr, room = { below = 8 } }, host.kept[#host.kept])
    end)

    it("keeping the cursor nowhere with 'auto', which moves out of its way", function()
      local host, gin = setup()
      host.settings.detail_position = "auto"
      local bufnr = read(host, gin, COMMITS)
      move(gin, host, bufnr, 3)
      assert.same({}, host.kept)
    end)

    it("making the room again after the view was read again", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      local makes = host.room_makes
      move(gin, host, bufnr, 3)
      assert.equal(makes, host.room_makes)
      view.read(gin, host, bufnr, NAME)
      host.finish(ok(annotation(COMMITS)))
      assert.equal(makes + 1, host.room_makes)
      assert.same({ below = 8 }, host.rooms[bufnr])
    end)

    it("closing the panel and its room when the view read again tells nothing", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      assert.truthy(host.details[bufnr])
      view.read(gin, host, bufnr, NAME)
      -- Lines the annotation cannot be split from leave the view nothing to
      -- tell, so the panel shown before must not stay behind.
      host.finish(ok("plain\n"))
      assert.is_nil(host.details[bufnr])
      assert.is_nil(host.rooms[bufnr])
    end)

    it("and takes the room away once it is hidden or closed", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      detail.toggle(gin, host, bufnr)
      assert.is_nil(host.rooms[bufnr])
      detail.toggle(gin, host, bufnr)
      assert.same({ below = 8 }, host.rooms[bufnr])
      detail.close(host, bufnr)
      assert.is_nil(host.rooms[bufnr])
    end)
  end)

  describe("is shown or hidden per window", function()
    it("by K, which the detail action is mapped to", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      local mapped = false
      for _, key in ipairs(host.keys[bufnr].keys) do
        mapped = mapped or (key[1] == "K" and key[2] == "detail" and key[3] == nil)
      end
      assert.is_true(mapped)
    end)

    it("hidden by the action, it shows no more as the cursor moves or the view is read", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      action.run(gin, host, bufnr, "detail", 1, 1, { key = true })
      assert.is_nil(host.details[bufnr])
      move(gin, host, bufnr, 3)
      host.fire_timers()
      view.read(gin, host, bufnr, NAME)
      host.finish(ok(annotation(COMMITS)))
      assert.is_nil(host.details[bufnr])
      action.run(gin, host, bufnr, "detail", 3, 3, { key = true })
      assert.equal("commit zzz", texts(host.details[bufnr])[1])
    end)

    it("each window keeping its own state", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      host.windows[bufnr] = { id = 1 }
      detail.toggle(gin, host, bufnr)
      host.windows[bufnr] = { id = 2 }
      detail.entered(gin, host, bufnr)
      assert.is_not_nil(host.details[bufnr])
      host.windows[bufnr] = { id = 1 }
      detail.entered(gin, host, bufnr)
      assert.is_nil(host.details[bufnr])
    end)

    it("a window starting hidden with g:gin_detail = 0", function()
      for _, off in ipairs({ "0", "false", "v:false" }) do
        local host, gin = setup()
        host.settings.detail = off
        local bufnr = read(host, gin, COMMITS)
        assert.is_nil(host.details[bufnr])
        detail.toggle(gin, host, bufnr)
        assert.is_not_nil(host.details[bufnr])
      end
    end)

    it("a window closed forgetting its state", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      host.windows[bufnr] = { id = 1 }
      detail.toggle(gin, host, bufnr)
      detail.window_closed(host, 1)
      detail.entered(gin, host, bufnr)
      assert.is_not_nil(host.details[bufnr])
    end)
  end)

  describe("closes", function()
    it("when the window or the buffer is left, and shows again when it is entered", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      detail.close(host, bufnr)
      assert.is_nil(host.details[bufnr])
      assert.same({}, running(host))
      detail.entered(gin, host, bufnr)
      assert.is_not_nil(host.details[bufnr])
    end)

    it("in a window the cursor is not in", function()
      local host, gin = setup()
      local bufnr = host.load(NAME)
      host.windows[bufnr] = { current = false }
      view.read(gin, host, bufnr, NAME)
      host.finish(ok(annotation(COMMITS)))
      assert.is_nil(host.details[bufnr])
    end)

    it("when the buffer is unloaded", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      view.forget(host, bufnr)
      assert.is_nil(host.details[bufnr])
      assert.is_nil(host.rooms[bufnr])
    end)
  end)

  describe("tells, dimmed at its bottom right, the key that hides it", function()
    local PLUG = "<Plug>(gin-action-detail)"

    ---Read with `maps` as the mappings of the buffer, in a host that draws
    ---a footer in the border when `border` is true.
    local function hinted(maps, border)
      local host, gin = setup()
      host.maps = maps
      host.detail_footer = border
      return host, read(host, gin, COMMITS), gin
    end

    it("in the bottom border, where the editor draws a footer there", function()
      local host, bufnr = hinted({ { lhs = "K", rhs = PLUG, mode = "n" } }, true)
      local shown = host.details[bufnr]
      assert.same({ { text = "Press K to hide", group = "GinDetailDim" } }, shown.footer)
      assert.equal(6, #shown.lines)
      assert.equal("", texts(shown)[6])
    end)

    it("on its last row, right-aligned, where the editor draws none", function()
      local host, bufnr = hinted({ { lhs = "K", rhs = PLUG, mode = "n" } }, false)
      local shown = host.details[bufnr]
      assert.is_nil(shown.footer)
      assert.equal(6, #shown.lines)
      assert.same({
        { text = (" "):rep(78 - 15), group = "GinDetailBody" },
        { text = "Press K to hide", group = "GinDetailDim" },
      }, shown.lines[6])
    end)

    it("cutting the content before its last row to make room for it", function()
      local host, gin = setup()
      host.maps = { { lhs = "K", rhs = PLUG, mode = "n" } }
      host.settings.detail_height = "5"
      local bufnr = read(host, gin, COMMITS)
      local lines = texts(host.details[bufnr])
      assert.same({ "commit kkk", "..." }, { lines[1], lines[2] })
      assert.equal("Press K to hide", lines[3]:match("%S.*$"))
    end)

    it("naming the key the user mapped to the action in place of K", function()
      local host, bufnr = hinted({
        { lhs = "<Plug>(gin-action-detail)", rhs = ":call x()<CR>", mode = "n" },
        { lhs = "<Space>d", rhs = PLUG, mode = "n" },
      }, true)
      assert.equal("Press <Space>d to hide", host.details[bufnr].footer[1].text)
    end)

    it("naming K before other keys mapped to it as well", function()
      local host, bufnr = hinted({
        { lhs = "<Space>d", rhs = PLUG, mode = "n" },
        { lhs = "K", rhs = PLUG, mode = " " },
      }, true)
      assert.equal("Press K to hide", host.details[bufnr].footer[1].text)
    end)

    it("and nothing where no key in Normal mode leads to the action", function()
      local host, bufnr = hinted({
        { lhs = "K", rhs = PLUG, mode = "x" },
        { lhs = "K", rhs = "<Plug>(gin-action-help)", mode = "n" },
      }, true)
      assert.is_nil(host.details[bufnr].footer)
      host, bufnr = hinted({}, false)
      assert.equal("", texts(host.details[bufnr])[6])
    end)

    ---The footer of a panel `width` cells wide, `lhs` hiding it.
    local function footer_at(width, lhs)
      local host, gin = setup()
      host.maps = { { lhs = lhs or "K", rhs = PLUG, mode = "n" } }
      host.detail_footer = true
      local bufnr = host.load(NAME)
      host.windows[bufnr] = { width = width }
      view.read(gin, host, bufnr, NAME)
      host.finish(ok(annotation(COMMITS)))
      local footer = host.details[bufnr].footer
      return footer and footer[1].text
    end

    it("in full while it fits beside a corner and a space on either side", function()
      assert.equal("Press K to hide", footer_at(19))
    end)

    it("shortened to the key in brackets where the panel is too narrow for that", function()
      assert.equal("[K] hide", footer_at(18))
      assert.equal("[K] hide", footer_at(12))
    end)

    it("nor where even the shortened one does not fit in the width of the panel", function()
      assert.is_nil(footer_at(11))
      assert.is_nil(footer_at(20, "<Space><Space><Space>d"))
    end)

    it("looking the key up again when the window is entered, not on every move", function()
      local host, bufnr, gin = hinted({ { lhs = "K", rhs = PLUG, mode = "n" } }, true)
      host.maps = { { lhs = "gK", rhs = PLUG, mode = "n" } }
      move(gin, host, bufnr, 3)
      assert.equal("Press K to hide", host.details[bufnr].footer[1].text)
      detail.entered(gin, host, bufnr)
      assert.equal("Press gK to hide", host.details[bufnr].footer[1].text)
    end)
  end)

  describe("draws with the glyphs of g:gin_glyph_preset", function()
    it("its border, clockwise from the top-left corner", function()
      for _, case in ipairs({
        { "nerdfont", { "╭", "─", "╮", "│", "╯", "─", "╰", "│" } },
        { "unicode", { "╭", "─", "╮", "│", "╯", "─", "╰", "│" } },
        { "ascii", { "+", "-", "+", "|", "+", "-", "+", "|" } },
      }) do
        local host, gin = setup()
        host.settings.glyph_preset = case[1]
        local bufnr = read(host, gin, COMMITS)
        assert.same(case[2], host.details[bufnr].border, case[1])
      end
    end)

    it("each glyph g:gin_glyphs sets in place of the preset's", function()
      local host, gin = setup()
      host.dict_settings.glyphs = { border_top_left = "*" }
      local bufnr = read(host, gin, COMMITS)
      assert.equal("*", host.details[bufnr].border[1])
    end)

    it("anew once the glyphs changed, as the cursor moves within the same commit", function()
      local host, gin = setup()
      local bufnr = read(host, gin, COMMITS)
      local draws = host.detail_draws
      host.settings.glyph_preset = "unicode"
      move(gin, host, bufnr, 2)
      assert.equal(draws + 1, host.detail_draws)
      assert.equal("╭", host.details[bufnr].border[1])
    end)
  end)

  it("shows nothing where the view says it has nothing to tell", function()
    local host, gin = setup()
    local bufnr = host.load(NAME)
    view.read(gin, host, bufnr, NAME)
    host.finish(ok("plain\n"))
    host.fire_timers()
    assert.equal(1, #host.runs)
    assert.is_nil(host.details[bufnr])
  end)

  it("shows nothing in a view that tells nothing more", function()
    local host, gin = setup()
    local name = "gin:///repo;view=probe#"
    local bufnr = host.load(name)
    view.read(gin, host, bufnr, name)
    host.finish(ok("kkk\tx\n"))
    detail.cursor_moved(gin, host, bufnr)
    host.fire_timers()
    assert.equal(1, #host.runs)
    assert.is_nil(host.details[bufnr])
  end)
end)
