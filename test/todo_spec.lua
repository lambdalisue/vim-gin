local todo = require("gin.todo")

local A, B, C = ("a"):rep(40), ("b"):rep(40), ("c"):rep(40)

local function text(...)
  return table.concat({ ... }, "\n") .. "\n"
end

local TODO = text("pick aaaaaaa # one", "pick bbbbbbb # two", "pick ccccccc # three", "", "# help")

describe("gin.todo", function()
  it("does something else with the commits named", function()
    assert.equal(
      text("drop aaaaaaa # one", "pick bbbbbbb # two", "drop ccccccc # three", "", "# help"),
      todo.set(TODO, { C, A }, "drop")
    )
  end)

  it("joins commits to an earlier one in the order they were made", function()
    assert.equal(
      text("pick aaaaaaa # one", "fixup bbbbbbb # two", "fixup ccccccc # three", "", "# help"),
      todo.join(TODO, { C, B }, A, "fixup")
    )
  end)

  it("joins a commit to a later one", function()
    assert.equal(
      text("pick bbbbbbb # two", "pick ccccccc # three", "squash aaaaaaa # one", "", "# help"),
      todo.join(TODO, { A }, C, "squash")
    )
  end)

  it("rewords a merge, and does nothing else with one", function()
    local merge = text("label onto", "pick aaaaaaa # one", "merge -C bbbbbbb side # Merge side")
    assert.equal(
      text("label onto", "pick aaaaaaa # one", "merge -c bbbbbbb side # Merge side"),
      todo.set(merge, { B }, "reword")
    )
    assert.has_error(function()
      todo.set(merge, { B }, "drop")
    end, "gin: a merge can only be reworded")
    assert.has_error(function()
      todo.join(merge, { B }, A, "fixup")
    end, "gin: a merge cannot be joined to another commit")
  end)

  it("refuses a commit the rebase does not go through", function()
    assert.has_error(function()
      todo.set(TODO, { ("d"):rep(40) }, "drop")
    end, "gin: the rebase does not go through ddddddd")
  end)
end)
