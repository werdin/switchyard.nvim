local claude = require("switchyard.providers.claude")

local function fixture(name)
  local here = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
  return here .. "/fixtures/" .. name
end

describe("claude.parse_session", function()
  local full

  before_each(function()
    full = claude.parse_session(fixture("session_full.jsonl"))
  end)

  it("takes the last ai-title, not the first", function()
    assert.equals("Add refund type to order widget", full.title)
  end)

  it("takes the first user prompt", function()
    assert.equals("add a refund type to the order widget", full.first_prompt)
  end)

  it("takes the last last-prompt", function()
    assert.equals("check the tests once more", full.last_prompt)
  end)

  it("counts assistant messages", function()
    assert.equals(2, full.message_count)
  end)

  it("collects only files touched by Edit and Write", function()
    assert.same({ "/repo/src/Order.php", "/repo/tests/RefundTest.php" }, full.files)
  end)

  it("computes duration from the first and last system timestamps", function()
    -- 17:02:02 -> 18:22:02 is 4800 seconds
    assert.equals(4800, full.duration_sec)
  end)

  it("reads the agent version", function()
    assert.equals("2.1.214", full.version)
  end)

  it("derives the session id from the file name", function()
    assert.equals("session_full", full.id)
  end)

  describe("with a minimal session", function()
    it("leaves title nil when no ai-title was written", function()
      assert.is_nil(claude.parse_session(fixture("session_minimal.jsonl")).title)
    end)

    it("leaves last_prompt nil when no last-prompt was written", function()
      assert.is_nil(claude.parse_session(fixture("session_minimal.jsonl")).last_prompt)
    end)

    it("still reads the first prompt", function()
      assert.equals(
        "what does this function do?",
        claude.parse_session(fixture("session_minimal.jsonl")).first_prompt
      )
    end)

    it("reports zero duration for a single timestamp", function()
      assert.equals(0, claude.parse_session(fixture("session_minimal.jsonl")).duration_sec)
    end)
  end)

  it("returns nil for a file that does not exist", function()
    assert.is_nil(claude.parse_session("/nonexistent/session.jsonl"))
  end)
end)
