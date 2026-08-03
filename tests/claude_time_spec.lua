local claude = require("switchyard.providers.claude")

describe("claude.iso_to_epoch", function()
  it("matches the true UTC epoch for a known timestamp", function()
    -- Verified independently: date -u -d '2026-07-27T17:02:02.945Z' +%s => 1785171722
    assert.equals(1785171722, claude.iso_to_epoch("2026-07-27T17:02:02.945Z"))
  end)

  it("computes exactly 86400s across the autumn DST transition in Europe/Kyiv", function()
    -- date -u -d '2026-10-24T10:00:00Z' +%s => 1792836000
    -- date -u -d '2026-10-25T10:00:00Z' +%s => 1792922400
    local before = claude.iso_to_epoch("2026-10-24T10:00:00.000Z")
    local after = claude.iso_to_epoch("2026-10-25T10:00:00.000Z")
    assert.equals(1792836000, before)
    assert.equals(1792922400, after)
    assert.equals(86400, after - before)
  end)

  it("computes exactly 86400s across the spring DST transition in Europe/Kyiv", function()
    -- date -u -d '2026-03-28T10:00:00Z' +%s => 1774692000
    -- date -u -d '2026-03-29T10:00:00Z' +%s => 1774778400
    local before = claude.iso_to_epoch("2026-03-28T10:00:00.000Z")
    local after = claude.iso_to_epoch("2026-03-29T10:00:00.000Z")
    assert.equals(1774692000, before)
    assert.equals(1774778400, after)
    assert.equals(86400, after - before)
  end)

  it("handles a leap day", function()
    -- date -u -d '2024-02-29T12:00:00Z' +%s => 1709208000
    assert.equals(1709208000, claude.iso_to_epoch("2024-02-29T12:00:00.000Z"))
  end)

  it("handles a year boundary", function()
    -- date -u -d '2025-12-31T23:59:59Z' +%s => 1767225599
    -- date -u -d '2026-01-01T00:00:01Z' +%s => 1767225601
    local before = claude.iso_to_epoch("2025-12-31T23:59:59.000Z")
    local after = claude.iso_to_epoch("2026-01-01T00:00:01.000Z")
    assert.equals(1767225599, before)
    assert.equals(1767225601, after)
    assert.equals(2, after - before)
  end)

  it("returns nil for a malformed string", function()
    assert.is_nil(claude.iso_to_epoch("not-a-timestamp"))
  end)
end)
