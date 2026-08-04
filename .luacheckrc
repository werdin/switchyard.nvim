std = "luajit"
cache = true

-- `vim` is writable: plugin/ sets vim.g.loaded_switchyard and the specs stub
-- vim.notify. `Snacks` is the global that snacks.nvim installs.
globals = { "vim" }
read_globals = { "Snacks" }

max_line_length = 120

-- Plenary runs the specs through busted, which injects these.
files["tests/"] = {
  -- Fixtures are verbatim captures of git porcelain output; a single status
  -- record can exceed the limit and must not be reflowed.
  max_line_length = false,
  read_globals = {
    "describe",
    "it",
    "before_each",
    "after_each",
    "pending",
    "assert",
  },
}

exclude_files = {
  ".deps/",
}
