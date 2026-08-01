local MiniTest = require("mini.test")
local patch_it = require("patch_it")

local function assert_eq(expected, actual, msg)
    if type(expected) == "table" and type(actual) == "table" then
        for k, v in pairs(expected) do
            assert_eq(v, actual[k], msg .. "." .. tostring(k))
        end
        for k, v in pairs(actual) do
            if expected[k] == nil then error(string.format("%s: unexpected key %s = %s", msg, k, vim.inspect(v))) end
        end
    elseif expected ~= actual then
        error(string.format("%s: expected %s, got %s", msg, vim.inspect(expected), vim.inspect(actual)))
    end
end

local function assert_lines(expected, actual, msg)
    if #expected ~= #actual then
        error(
            string.format(
                "%s: expected %d lines, got %d\nExpected:\n%s\nActual:\n%s",
                msg,
                #expected,
                #actual,
                table.concat(expected, "\n"),
                table.concat(actual, "\n")
            )
        )
    end
    for i, line in ipairs(expected) do
        if line ~= actual[i] then
            error(string.format("%s: line %d differs\nExpected: %q\nActual: %q", msg, i, line, actual[i]))
        end
    end
end

local function cleanup_bufs()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_name(buf) ~= "" then
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end
    end
end

local T = MiniTest.new_set({ hooks = { pre_case = cleanup_bufs } })

local function test(name, fn) T[name] = fn end

local function create_temp_file(lines)
    local path = vim.fn.tempname()
    vim.fn.writefile(lines, path)
    return path
end

local function read_buf(buf) return vim.api.nvim_buf_get_lines(buf, 0, -1, false) end

patch_it.setup({})

test("simple import path change", function()
    local original = {
        "import { useTheme } from 'src/common/components/organisms/ThemeToggle/ThemeToggle';",
        "",
        "export function Component() {}",
    }
    local patch = [[
-import { useTheme } from 'src/common/components/organisms/ThemeToggle/ThemeToggle';
+import { useTheme } from '#common/components/organisms/ThemeToggle/ThemeToggle.js';]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "apply should succeed: " .. (result.error or ""))
    assert_eq(1, result.start_line, "start_line")

    local final = read_buf(result.buf)
    assert_lines({
        "import { useTheme } from '#common/components/organisms/ThemeToggle/ThemeToggle.js';",
        "",
        "export function Component() {}",
    }, final, "final content")
end)

test("add nullable=False to Python column", function()
    local original = {
        "class Vendor(Base):",
        "    vendor_id: Mapped[IdType] = mapped_column(",
        '        ForeignKey("cbvendor.id"),',
        "        info=default_info,",
        "    )",
    }
    local patch = [[
     vendor_id: Mapped[IdType] = mapped_column(
         ForeignKey("cbvendor.id"),
+        nullable=False,
         info=default_info,
     )]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "apply should succeed: " .. (result.error or ""))

    local final = read_buf(result.buf)
    assert_lines({
        "class Vendor(Base):",
        "    vendor_id: Mapped[IdType] = mapped_column(",
        '        ForeignKey("cbvendor.id"),',
        "        nullable=False,",
        "        info=default_info,",
        "    )",
    }, final, "final content")
end)

test("add lines before existing line (bash)", function()
    local original = {
        "#!/bin/bash",
        "",
        'export DATABASE_URL="postgresql://${POSTGRES_USER}:${ENCODED_PASSWORD}@postgres.irm.cb.local:${POSTGRES_PORT}/hatchet?sslmode=${DATABASE_POSTGRES_SSL_MODE}"',
    }
    local patch = [[
+# URL-encode password to handle special characters
+ENCODED_PASSWORD=$(printf '%s' "$POSTGRES_PASSWORD" | sed 's/%/%25/g; s/:/%3A/g; s/@/%40/g; s/\//%2F/g; s/?/%3F/g; s/#/%23/g')
 export DATABASE_URL="postgresql://${POSTGRES_USER}:${ENCODED_PASSWORD}@postgres.irm.cb.local:${POSTGRES_PORT}/hatchet?sslmode=${DATABASE_POSTGRES_SSL_MODE}"]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "apply should succeed: " .. (result.error or ""))

    local final = read_buf(result.buf)
    assert_lines({
        "#!/bin/bash",
        "",
        "# URL-encode password to handle special characters",
        "ENCODED_PASSWORD=$(printf '%s' \"$POSTGRES_PASSWORD\" | sed 's/%/%25/g; s/:/%3A/g; s/@/%40/g; s/\\//%2F/g; s/?/%3F/g; s/#/%23/g')",
        'export DATABASE_URL="postgresql://${POSTGRES_USER}:${ENCODED_PASSWORD}@postgres.irm.cb.local:${POSTGRES_PORT}/hatchet?sslmode=${DATABASE_POSTGRES_SSL_MODE}"',
    }, final, "final content")
end)

test("change set -e to set -euo pipefail", function()
    local original = {
        "#!/bin/bash",
        "set -e",
        "",
        'echo "Hello"',
    }
    local patch = [[
 #!/bin/bash
-set -e
+set -euo pipefail]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "apply should succeed: " .. (result.error or ""))

    local final = read_buf(result.buf)
    assert_lines({
        "#!/bin/bash",
        "set -euo pipefail",
        "",
        'echo "Hello"',
    }, final, "final content")
end)

test("interleaved additions and removals (React)", function()
    local original = {
        "import { dark } from '@clerk/themes';",
        "import { type Appearance } from '@clerk/types';",
        "",
        "import { useTheme } from 'src/common/components/organisms/ThemeToggle/ThemeToggle';",
        "",
        "export function useClerkAppearance(): Appearance {",
        "  const [, , effectiveTheme] = useTheme();",
        "",
        "  return {",
        "    baseTheme: effectiveTheme === 'dark' ? dark : undefined,",
        "    variables: baseAppearanceVariables,",
        "    elements: baseAppearanceElements,",
        "  };",
        "}",
    }
    local patch = [[
+import { useMemo } from 'react';
 import { dark } from '@clerk/themes';
 import { type Appearance } from '@clerk/types';

-import { useTheme } from 'src/common/components/organisms/ThemeToggle/ThemeToggle';
+import { useTheme } from '#common/components/organisms/ThemeToggle/ThemeToggle.js';

 export function useClerkAppearance(): Appearance {
   const [, , effectiveTheme] = useTheme();

-  return {
-    baseTheme: effectiveTheme === 'dark' ? dark : undefined,
-    variables: baseAppearanceVariables,
-    elements: baseAppearanceElements,
-  };
+  return useMemo(
+    () => ({
+      baseTheme: effectiveTheme === 'dark' ? dark : undefined,
+      variables: baseAppearanceVariables,
+      elements: baseAppearanceElements,
+    }),
+    [effectiveTheme]
+  );
 }]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "apply should succeed: " .. (result.error or ""))

    local final = read_buf(result.buf)
    assert_lines({
        "import { useMemo } from 'react';",
        "import { dark } from '@clerk/themes';",
        "import { type Appearance } from '@clerk/types';",
        "",
        "import { useTheme } from '#common/components/organisms/ThemeToggle/ThemeToggle.js';",
        "",
        "export function useClerkAppearance(): Appearance {",
        "  const [, , effectiveTheme] = useTheme();",
        "",
        "  return useMemo(",
        "    () => ({",
        "      baseTheme: effectiveTheme === 'dark' ? dark : undefined,",
        "      variables: baseAppearanceVariables,",
        "      elements: baseAppearanceElements,",
        "    }),",
        "    [effectiveTheme]",
        "  );",
        "}",
    }, final, "final content")
end)

test("markdown list with space-prefixed context", function()
    local original = {
        "# Shopping List",
        "",
        "- Apples",
        "- Bananas",
        "- Oranges",
        "",
        "## Notes",
    }
    local patch = [[
 # Shopping List

 - Apples
 - Bananas
+- Grapes
 - Oranges

 ## Notes]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "apply should succeed: " .. (result.error or ""))

    local final = read_buf(result.buf)
    assert_lines({
        "# Shopping List",
        "",
        "- Apples",
        "- Bananas",
        "- Grapes",
        "- Oranges",
        "",
        "## Notes",
    }, final, "final content")
end)

test("preview mode returns expected data", function()
    local original = {
        "function hello()",
        '  print("hello")',
        "end",
    }
    local patch = [[
 function hello()
-  print("hello")
+  print("world")
 end]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path, { preview = true })

    assert(result.success, "preview should succeed: " .. (result.error or ""))
    assert(result.preview, "should be preview mode")
    assert_eq(1, result.match_line, "match_line")
    assert_eq(3, #result.original, "original lines")
    assert_eq(3, #result.replacement, "replacement lines")

    local final = read_buf(result.buf)
    assert_lines(original, final, "buffer should be unchanged")
end)

test("no match returns error", function()
    local original = {
        "line one",
        "line two",
    }
    local patch = [[
 nonexistent line
-old
+new]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(not result.success, "should fail")
    assert(result.error:match("No match"), "should have no match error")
end)

test("ambiguous match returns error", function()
    local original = {
        "duplicate",
        "unique",
        "duplicate",
    }
    local patch = [[
 duplicate
+new line]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(not result.success, "should fail")
    assert(result.error:match("Ambiguous"), "should have ambiguous error")
end)

test("whitespace tolerance in matching", function()
    local original = {
        "function test()  ",
        "  return true",
        "end  ",
    }
    local patch = [[
 function test()
   return true
-end
+end -- modified]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "should succeed with whitespace differences: " .. (result.error or ""))

    local final = read_buf(result.buf)
    assert_lines({
        "function test()",
        "  return true",
        "end -- modified",
    }, final, "final content")
end)

test("no-prefix context lines (forgiving mode)", function()
    local original = {
        "const x = 1;",
        "const y = 2;",
        "const z = 3;",
    }
    local patch = [[
const x = 1;
-const y = 2;
+const y = 42;
const z = 3;]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "should succeed without space prefix: " .. (result.error or ""))

    local final = read_buf(result.buf)
    assert_lines({
        "const x = 1;",
        "const y = 42;",
        "const z = 3;",
    }, final, "final content")
end)

test("file headers are warned and ignored", function()
    local original = {
        "old content",
    }
    local patch = [[
--- a/file.txt
+++ b/file.txt
-old content
+new content]]

    local path = create_temp_file(original)
    local result = patch_it.apply(patch, path)

    assert(result.success, "should succeed: " .. (result.error or ""))

    local final = read_buf(result.buf)
    assert_lines({
        "new content",
    }, final, "final content")
end)

return T
