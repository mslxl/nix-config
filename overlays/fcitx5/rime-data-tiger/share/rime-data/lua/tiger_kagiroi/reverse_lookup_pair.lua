-- tiger_kagiroi/reverse_lookup_pair.lua
-- In tiger_kagiroi (single-character schema), Rime's built-in reverse_lookup_translator
-- only matches whole strings in tiger.extended.reverse.bin, so 2-character phrases
-- show no Tiger code hints. This filter fills per-character Tiger codes for 2-char
-- reverse_lookup candidates while leaving 1-char and 3+-char candidates untouched.

local M = {}

local function format_codes(raw)
  if not raw or raw == "" then
    return nil
  end
  local trimmed = raw:gsub("^%s+", ""):gsub("%s+$", "")
  if trimmed == "" then
    return nil
  end
  return (trimmed:gsub("%s+", "/"))
end

function M.init(env)
  local dict = env.engine.schema.config:get_string("translator/dictionary") or "tiger.extended"
  env.reverse = ReverseLookup(dict)
end

function M.fini(env)
  env.reverse = nil
end

function M.tags_match(segment, env)
  return segment:has_tag("reverse_lookup")
end

function M.func(input, env)
  for cand in input:iter() do
    local text = cand.text
    if env.reverse and text and utf8.len(text) == 2 and
        (not cand.comment or cand.comment:match("^%s*$")) then
      local split = utf8.offset(text, 2)
      if split then
        local c1 = text:sub(1, split - 1)
        local c2 = text:sub(split)
        local p1 = format_codes(env.reverse:lookup(c1))
        local p2 = format_codes(env.reverse:lookup(c2))
        if p1 or p2 then
          cand:get_genuine().comment = " " .. (p1 or "-") .. " · " .. (p2 or "-")
        end
      end
    end
    yield(cand)
  end
end

return M
