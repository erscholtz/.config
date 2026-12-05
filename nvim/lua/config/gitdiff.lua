-- Minimal git change markers in the sign column, same symbols/colors as the
-- oil git_status column (see config/oil.lua):
--   M  line modified or added vs HEAD   (OilGitModified)
--   ?  file is untracked                (OilGitUntracked)
--   !  file is git-ignored              (OilGitIgnored)
-- Diagnostic signs (E, W, ...) use priority 10; these use a lower priority, so
-- with a single-width sign column a diagnostic replaces the git marker.
local ns = vim.api.nvim_create_namespace("gitdiff_signs")
local diff = (vim.text and vim.text.diff) or vim.diff

local PRIORITY = 5

-- per-buffer state: { base = string } | { whole = "?" | "!" } | nil
local state = {}

local whole_hl = { ["?"] = "OilGitUntracked", ["!"] = "OilGitIgnored" }

local function place(buf, lnum, text, hl)
  vim.api.nvim_buf_set_extmark(buf, ns, lnum, 0, {
    sign_text = text,
    sign_hl_group = hl,
    priority = PRIORITY,
  })
end

local function render(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local st = state[buf]
  if not st then
    return
  end

  local line_count = vim.api.nvim_buf_line_count(buf)

  if st.whole then
    for l = 0, line_count - 1 do
      place(buf, l, st.whole, whole_hl[st.whole])
    end
    return
  end

  local current = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
  local hunks = diff(st.base, current, { result_type = "indices", algorithm = "histogram" })

  for _, h in ipairs(hunks) do
    local start_b, count_b = h[3], h[4]
    for i = 0, count_b - 1 do
      place(buf, start_b - 1 + i, "M", "OilGitModified")
    end
  end
end

local function refresh_base(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" or vim.fn.filereadable(path) == 0 then
    state[buf] = nil
    render(buf)
    return
  end
  local dir = vim.fn.fnamemodify(path, ":h")
  local name = vim.fn.fnamemodify(path, ":t")

  local function finish(new_state)
    vim.schedule(function()
      state[buf] = new_state
      render(buf)
    end)
  end

  vim.system({ "git", "-C", dir, "show", "HEAD:./" .. name }, { text = true }, function(res)
    if res.code == 0 then
      return finish({ base = res.stdout })
    end
    -- Not in HEAD: ignored, untracked, or not in a repo at all.
    vim.system({ "git", "-C", dir, "check-ignore", "-q", "--", name }, {}, function(ign)
      if ign.code == 0 then
        return finish({ whole = "!" })
      end
      vim.system(
        { "git", "-C", dir, "ls-files", "--others", "--exclude-standard", "--", name },
        { text = true },
        function(unt)
          local untracked = unt.code == 0 and vim.trim(unt.stdout) ~= ""
          finish(untracked and { whole = "?" } or nil)
        end
      )
    end)
  end)
end

local group = vim.api.nvim_create_augroup("GitDiffSigns", { clear = true })

vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "BufEnter", "FocusGained" }, {
  group = group,
  callback = function(args)
    refresh_base(args.buf)
  end,
})

vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
  group = group,
  callback = function(args)
    if state[args.buf] and state[args.buf].base then
      render(args.buf)
    end
  end,
})

vim.api.nvim_create_autocmd("BufWipeout", {
  group = group,
  callback = function(args)
    state[args.buf] = nil
  end,
})
