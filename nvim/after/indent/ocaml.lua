-- A new line after a blank line starts a new top-level definition: column 0.
-- ponytail: also dedents after a blank line inside a function body (Ctrl-T to indent).
-- Only empty lines are affected, so `=` reindenting of existing code is unchanged.
vim.bo.indentexpr = [[getline(v:lnum) =~ '^\s*$' && getline(v:lnum - 1) =~ '^\s*$' ? 0 : GetOCamlIndent()]]
