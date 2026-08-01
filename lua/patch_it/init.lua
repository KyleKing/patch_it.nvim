local M = {}

M.config = {
    fuzzy_lines = 50,
    whitespace_trim = true,
}

function M.setup(opts)
    M.config = vim.tbl_deep_extend("force", M.config, opts or {})
    vim.api.nvim_create_user_command("PatchApply", function(cmd_opts) M.apply_buffer(cmd_opts.args) end, {
        nargs = 1,
        complete = "file",
        desc = "Apply current buffer as patch to target file",
    })
end

local function normalize(line)
    if M.config.whitespace_trim then return vim.trim(line) end
    return line
end

local function parse_patch(lines)
    local original = {}
    local replacement = {}
    local has_file_headers = false

    for _, line in ipairs(lines) do
        -- selene: allow(empty_if)
        if line:match("^%-%-%- ") or line:match("^%+%+%+ ") then
            has_file_headers = true
        elseif line:match("^@@") then
        -- skip hunk headers
        elseif line:match("^%+") then
            table.insert(replacement, line:sub(2))
        elseif line:match("^%-") then
            table.insert(original, line:sub(2))
        elseif line:match("^%s") then
            local content = line:sub(2)
            table.insert(original, content)
            table.insert(replacement, content)
        else
            table.insert(original, line)
            table.insert(replacement, line)
        end
    end

    if has_file_headers then
        vim.notify("patch_it: file headers (---/+++) were ignored; target from argument", vim.log.levels.WARN)
    end

    return {
        original = original,
        replacement = replacement,
    }
end

local function find_match(file_lines, hunk)
    local original = hunk.original
    if #original == 0 then return nil, "No original lines to match against" end

    local matches = {}

    for i = 1, #file_lines - #original + 1 do
        local matched = true
        for j, orig_line in ipairs(original) do
            if normalize(file_lines[i + j - 1]) ~= normalize(orig_line) then
                matched = false
                break
            end
        end
        if matched then table.insert(matches, i) end
    end

    if #matches == 0 then
        return nil, "No match found for original lines"
    elseif #matches > 1 then
        return nil, string.format("Ambiguous: %d matches found", #matches)
    end

    return matches[1], nil
end

local function apply_hunk(buf, hunk, match_pos)
    local start_line = match_pos - 1
    local end_line = start_line + #hunk.original

    vim.api.nvim_buf_set_lines(buf, start_line, end_line, false, hunk.replacement)

    return {
        start_line = start_line,
        lines_removed = #hunk.original,
        lines_added = #hunk.replacement,
    }
end

function M.apply(patch_string, target_path, opts)
    opts = opts or {}
    local lines = vim.split(patch_string, "\n", { plain = true })
    local hunk = parse_patch(lines)

    local file_lines
    local buf = vim.fn.bufnr(target_path)
    local buf_loaded = buf ~= -1 and vim.api.nvim_buf_is_loaded(buf)

    if buf_loaded then
        file_lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    else
        local path = vim.fn.expand(target_path)
        if vim.fn.filereadable(path) == 0 then
            return { success = false, error = "Target file not readable: " .. path }
        end
        file_lines = vim.fn.readfile(path)
        buf = vim.fn.bufadd(path)
        vim.fn.bufload(buf)
    end

    local match_pos, err = find_match(file_lines, hunk)
    if not match_pos then return { success = false, error = err } end

    if opts.preview then
        return {
            success = true,
            preview = true,
            buf = buf,
            match_line = match_pos,
            original = hunk.original,
            replacement = hunk.replacement,
        }
    end

    local result = apply_hunk(buf, hunk, match_pos)
    return {
        success = true,
        buf = buf,
        start_line = result.start_line + 1,
        lines_removed = result.lines_removed,
        lines_added = result.lines_added,
    }
end

function M.apply_buffer(target_path, opts)
    local patch_lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local patch_string = table.concat(patch_lines, "\n")
    local result = M.apply(patch_string, target_path, opts)

    if result.success then
        if result.preview then
            vim.notify(
                string.format(
                    "patch_it: Would apply at line %d (-%d/+%d lines)",
                    result.match_line,
                    #result.original,
                    #result.replacement
                ),
                vim.log.levels.INFO
            )
        else
            vim.notify(
                string.format(
                    "patch_it: Applied at line %d (-%d/+%d lines)",
                    result.start_line,
                    result.lines_removed,
                    result.lines_added
                ),
                vim.log.levels.INFO
            )
        end
    else
        vim.notify("patch_it: " .. result.error, vim.log.levels.ERROR)
    end

    return result
end

return M
