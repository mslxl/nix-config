-- tiger_kagiroi/mixed.lua
-- Heuristic Tiger + Kagiroi + EasyEnglish mixed input.
-- Keep raw alphabetic input in the composition and query all three input methods on demand.

local viterbi = require("kagiroi/kagiroi_viterbi")
local romaji = require("tiger_kagiroi/romaji")

local M = {}
local kAccepted = 1
local kNoop = 2

local function append_unique(result, seen, candidate)
  local key = candidate and (candidate.text .. "\0" .. candidate._end) or ""
  if candidate and candidate.text ~= "" and not seen[key] then
    seen[key] = true
    result[#result + 1] = candidate
  end
end

local function tagged(candidate, kind, comment)
  return ShadowCandidate(
    candidate,
    kind,
    candidate.text,
    comment .. (candidate.comment or "")
  )
end

local function tiger_candidates(input, segment, env)
  if #input > 4 then
    return {}
  end
  local translation = env.tiger_translator:query(input, segment)
  if not translation then
    return {}
  end
  local result = {}
  local next_candidate, iterator = translation:iter()
  while #result < env.tiger_candidate_count do
    local candidate = next_candidate(iterator)
    if not candidate then
      break
    end
    if candidate._end == segment._end and candidate.type ~= "sentence" then
      result[#result + 1] = candidate
    end
  end
  return result
end

local function empty_english()
  return {
    candidates = {},
    exact_count = 0,
    best_exact_quality = nil,
    has_completion = false,
  }
end

local function enabled_languages(context)
  return context:get_option("enable_tiger"),
    context:get_option("enable_japanese"),
    context:get_option("enable_english")
end

local function english_candidates(input, segment, env, mode, english_only)
  local empty = empty_english()
  local prefer_english = mode == "english" or english_only
  if not prefer_english and #input < 2 then
    return empty
  end

  local english_segment = Segment(segment.start, segment._end)
  english_segment.tags = Set({ "abc" })
  local translation = env.english_translator:query(input, english_segment)
  if not translation then
    return empty
  end

  local limit = env.english_candidate_count
  local allow_completion = prefer_english or #input >= 3
  local exact, completions = {}, {}
  local seen = {}
  local best_exact_quality = nil
  local scanned = 0
  local max_scan = math.max(limit * 4, 16)

  local next_candidate, iterator = translation:iter()
  while scanned < max_scan do
    local candidate = next_candidate(iterator)
    if not candidate then
      break
    end
    scanned = scanned + 1
    if candidate._end == segment._end and candidate.type ~= "sentence" then
      if candidate.type == "completion" then
        if not allow_completion then
          break
        end
        if #exact + #completions >= limit then
          break
        end
        append_unique(completions, seen, candidate)
      else
        if not best_exact_quality or candidate.quality > best_exact_quality then
          best_exact_quality = candidate.quality
        end
        if #exact < limit then
          append_unique(exact, seen, candidate)
        end
      end
    end
  end

  local result = {}
  for _, candidate in ipairs(exact) do
    result[#result + 1] = candidate
  end
  for _, candidate in ipairs(completions) do
    if #result >= limit then
      break
    end
    result[#result + 1] = candidate
  end

  return {
    candidates = result,
    exact_count = #exact,
    best_exact_quality = best_exact_quality,
    has_completion = #completions > 0,
  }
end

local function has_english_continuation(prefix, env)
  local segment = Segment(0, #prefix)
  segment.tags = Set({ "abc" })
  local translation = env.english_translator:query(prefix, segment)
  if not translation then
    return false
  end
  local next_candidate, iterator = translation:iter()
  local candidate = next_candidate(iterator)
  return candidate ~= nil and candidate._end == #prefix and
    candidate.type ~= "sentence"
end

local function raw_end_for_surface(parsed, surface)
  local kana_length = utf8.len(surface)
  return parsed.raw_for_kana[kana_length]
end

local function japanese_candidate(kind, segment, raw_end, text, comment)
  if not raw_end or raw_end <= 0 then return nil end
  local candidate = Candidate(kind, segment.start, segment.start + raw_end, text, comment or "")
  candidate.quality = 100
  return candidate
end

local function utf8_prefix(text, length)
  local next_offset = utf8.offset(text, length + 1)
  return next_offset and text:sub(1, next_offset - 1) or text
end

local function japanese_candidates(input, parsed, segment, env)
  if not parsed or parsed.hiragana == "" then return {}, nil end

  local hiragana = parsed.hiragana
  local result, seen = {}, {}
  local best_cost = nil
  local function append_phrase(phrase)
    local raw_end = raw_end_for_surface(parsed, phrase.surface)
    if not raw_end then return end
    local partial = raw_end < #input
    append_unique(result, seen, japanese_candidate(
      partial and "tiger_kagiroi_japanese_prefix" or
        "tiger_kagiroi_japanese",
      segment, raw_end, phrase.candidate, partial and "〔部分〕" or ""))
  end

  local kana = hiragana
  local kana_type = "tiger_kagiroi_kana"
  local context = env.engine.context
  if context:get_option("katakana") then
    kana = env.hira2kata:convert(hiragana)
    kana_type = "tiger_kagiroi_katakana"
  elseif context:get_option("hw_katakana") then
    kana = env.hira2kata_halfwidth:convert(hiragana)
    kana_type = "tiger_kagiroi_katakana"
  end
  local kana_candidate = japanese_candidate(
    kana_type, segment, parsed.raw_consumed, kana,
    parsed.complete and "" or "〔部分〕")

  -- Kagiroi yields katakana before conversion candidates when that mode is on.
  if kana_type == "tiger_kagiroi_katakana" then
    append_unique(result, seen, kana_candidate)
  end

  env.viterbi:clear()
  env.viterbi:analyze(hiragana)

  -- Match Kagiroi's configured sentence size instead of imposing a separate
  -- jufufu candidate limit.
  if parsed.complete then
    local sentences = env.viterbi:best_n()
    for _ = 1, env.sentence_size do
      local sentence = sentences()
      if not sentence then break end
      if not best_cost then
        best_cost = sentence.cost
      end
      append_phrase(sentence)
    end
  end

  -- Match Kagiroi's cost-based merge of Viterbi prefixes and dictionary
  -- candidates. This keeps kaomoji and symbols in their native order.
  local kanji_segment = Segment(0, #hiragana)
  kanji_segment.tags = Set({ "abc", "kagiroi" })
  local translation = parsed.complete and
    env.kanji_translator:query(hiragana, kanji_segment) or nil
  local next_kanji, kanji_iterator
  if translation then
    next_kanji, kanji_iterator = translation:iter()
  end
  local function take_kanji()
    while next_kanji do
      local candidate = next_kanji(kanji_iterator)
      if not candidate then return nil end
      if candidate.type ~= "sentence" then return candidate end
    end
  end

  local kanji = take_kanji()
  local prefixes = env.viterbi:best_n_prefix()
  local threshold_0, threshold_1 = 10000, 245546
  for phrase in prefixes do
    while kanji do
      if phrase.cost > threshold_1 or
          (phrase.cost > threshold_0 and kanji.preedit == hiragana and
            phrase.surface ~= hiragana) then
        append_unique(result, seen, japanese_candidate(
          "tiger_kagiroi_japanese", segment, #input, kanji.text))
        kanji = take_kanji()
      else
        break
      end
    end
    append_phrase(phrase)
  end
  while kanji do
    append_unique(result, seen, japanese_candidate(
      "tiger_kagiroi_japanese", segment, #input, kanji.text))
    kanji = take_kanji()
  end

  -- jufufu additionally checks every safe romaji boundary because Kagiroi's
  -- preferred linguistic boundaries do not always expose useful selections
  -- such as gakkou|desu -> 学校|desu.
  for kana_length = 2, parsed.kana_length do
    local raw_end = parsed.raw_for_kana[kana_length]
    if raw_end and raw_end < #input then
      local surface = utf8_prefix(hiragana, kana_length)
      env.viterbi:analyze(surface)
      local sentence = env.viterbi:best_n()()
      if sentence then
        append_unique(result, seen, japanese_candidate(
          "tiger_kagiroi_japanese_prefix", segment, raw_end,
          sentence.candidate, "〔部分〕"))
      end
    end
  end

  -- Hiragana is normally present in Kagiroi's own stream. Keep an
  -- unconditional fallback for parsable romaji without changing native order.
  append_unique(result, seen, kana_candidate)
  return result, best_cost
end

local function score(input, tiger, japanese, english, hiragana, japanese_complete, japanese_cost, mode, tiger_enabled, japanese_enabled, english_enabled, env)
  if mode == "tiger" and tiger_enabled then
    return 1000, -1000, -1000
  elseif mode == "japanese" and japanese_enabled then
    return -1000, 1000, -1000
  elseif mode == "english" and english_enabled then
    return -1000, -1000, 1000
  end

  local en_exact = english.exact_count > 0
  local en_has_any = #english.candidates > 0
  local en_common = en_exact and
    english.best_exact_quality ~= nil and
    english.best_exact_quality > env.english_common_quality
  local jp_has_word = #japanese >= 2 and japanese[1].text ~= hiragana
  -- Ordinary Japanese romaji uses r rather than l; l+vowel only produces
  -- manual small kana (ぁぃぅぇぉ), whereas English uses it constantly
  -- (like, live, love, delete, linux).
  local jp_uses_l_small_kana = input:find("l[aiueo]") ~= nil
  -- Mozc Viterbi cost cleanly separates real Japanese words (~3500-6500)
  -- from accidental English-as-romaji splits like have/time/remote/remove (>=8400).
  local jp_natural = japanese_complete and
    japanese_cost ~= nil and
    japanese_cost <= env.japanese_natural_cost and
    not jp_uses_l_small_kana

  local tiger_score = #tiger > 0 and 4 or -4
  local japanese_score = #japanese > 1 and 3 or -3
  local english_score = -10
  if en_exact then
    english_score = en_common and 4 or 1
  elseif en_has_any then
    english_score = -2
  end

  local length = #input

  if length == 1 then
    tiger_score = tiger_score + 9
    japanese_score = japanese_score - 4
    english_score = english_score - 10
  elseif length <= 3 then
    -- Tiger short codes are intentional high-frequency abbreviations. When a
    -- complete Tiger candidate exists, it must precede Japanese and English;
    -- users can still force the current segment with Ctrl+Shift+J / Ctrl+Shift+E.
    tiger_score = tiger_score + 10
    japanese_score = japanese_score - 2
    if not en_exact then
      english_score = english_score - 4
    end
  elseif length == 4 then
    -- A complete four-code Tiger character must not be buried by candidates
    -- generated only from an incomplete romaji prefix (for example ennw → 框,
    -- where the trailing w is still pending in Japanese). Complete Japanese
    -- readings keep Kagiroi's normal priority and can still win heuristically.
    if #tiger > 0 and not japanese_complete then
      tiger_score = tiger_score + 10
      japanese_score = japanese_score - 4
    else
      tiger_score = tiger_score + 1
      if jp_natural then
        japanese_score = japanese_score + 4
      end
    end

    if en_exact then
      if #tiger == 0 then
        if not jp_natural then
          english_score = english_score + 8
        else
          english_score = english_score + 4
        end
      else
        english_score = english_score + 2
      end
    end
  else
    tiger_score = tiger_score - 8
    if japanese_complete then
      japanese_score = japanese_score + (jp_natural and 7 or 2)
    elseif not jp_uses_l_small_kana then
      japanese_score = japanese_score + 1
    end

    if en_exact then
      english_score = english_score + 10
      if not jp_natural then
        english_score = english_score + 4
      end
    elseif en_has_any then
      english_score = english_score + 6
    end
  end

  if hiragana and not hiragana:match("[a-z]") and
      (japanese_complete or not en_exact) and not jp_uses_l_small_kana then
    japanese_score = japanese_score + 3
  end
  if jp_has_word and (japanese_complete or not en_exact) and
      not jp_uses_l_small_kana then
    japanese_score = japanese_score + 3
  end

  local previous = env.engine.context:get_property("tiger_kagiroi_previous")
  if previous == "tiger" then
    tiger_score = tiger_score + env.language_stickiness
  elseif previous == "japanese" then
    japanese_score = japanese_score + env.language_stickiness
  elseif previous == "english" then
    english_score = english_score + env.language_stickiness
  end

  if not tiger_enabled then
    tiger_score = -10000
  end
  if not japanese_enabled then
    japanese_score = -10000
  end
  if not english_enabled then
    english_score = -10000
  end

  return tiger_score, japanese_score, english_score
end

local function analyze(input, segment, env)
  local context = env.engine.context
  local tiger_enabled, japanese_enabled, english_enabled = enabled_languages(context)
  local mode = context:get_property("tiger_kagiroi_force")
  local tiger = tiger_enabled and tiger_candidates(input, segment, env) or {}
  local parsed = japanese_enabled and romaji.parse_detailed(input, true) or nil
  local hiragana = parsed and parsed.hiragana or nil
  local japanese, japanese_cost = {}, nil
  if japanese_enabled then
    japanese, japanese_cost = japanese_candidates(input, parsed, segment, env)
  end
  local english_only = english_enabled and not tiger_enabled and not japanese_enabled
  local english = english_enabled and
    english_candidates(input, segment, env, mode, english_only) or
    empty_english()
  local tiger_score, japanese_score, english_score = score(
    input, tiger, japanese, english, hiragana, parsed and parsed.complete,
    japanese_cost, mode, tiger_enabled, japanese_enabled, english_enabled, env)
  return tiger, japanese, english, hiragana, tiger_score, japanese_score, english_score
end

local function should_commit_tiger(input, next_character, context, env)
  local tiger_enabled, japanese_enabled, english_enabled = enabled_languages(context)
  local force = context:get_property("tiger_kagiroi_force")
  if not tiger_enabled or #input ~= 4 or
      force == "japanese" or force == "english" then
    return false
  end
  local segment = Segment(0, #input)
  segment.tags = Set({ "abc", "tiger_kagiroi" })
  local tiger, japanese, _, _, tiger_score, japanese_score, english_score =
    analyze(input, segment, env)
  if #tiger == 0 then
    return false
  end
  local other_score = math.max(japanese_score, english_score)
  local margin = tiger_score - other_score
  local japanese_word = japanese_enabled and #japanese > 1 and
    not japanese[1].type:match("^tiger_kagiroi_kana") and
    not japanese[1].type:match("^tiger_kagiroi_katakana")
  local extended = input .. next_character
  local may_continue_japanese = japanese_enabled and romaji.is_prefix(extended)
  local may_continue_english = english_enabled and has_english_continuation(extended, env)
  return margin >= env.auto_commit_margin and not japanese_word and
    not may_continue_japanese and not may_continue_english
end

function M.processor_init(env)
  M.translator_init(env)
  env.commit_connection = env.engine.context.commit_notifier:connect(function(context)
    local candidate = context:get_selected_candidate()
    if candidate then
      if candidate.type:match("^tiger_kagiroi_japanese") or
          candidate.type:match("^tiger_kagiroi_kana") or
          candidate.type:match("^tiger_kagiroi_katakana") then
        context:set_property("tiger_kagiroi_previous", "japanese")
      elseif candidate.type:match("^tiger_kagiroi_english") then
        context:set_property("tiger_kagiroi_previous", "english")
      elseif candidate.type:match("^tiger_kagiroi_tiger") then
        context:set_property("tiger_kagiroi_previous", "tiger")
      end
    end
    if not context:is_composing() then
      context:set_property("tiger_kagiroi_force", "")
    end
  end)
  env.update_connection = env.engine.context.update_notifier:connect(function(context)
    if not context:is_composing() and
        context:get_property("tiger_kagiroi_force") ~= "" then
      context:set_property("tiger_kagiroi_force", "")
    end
  end)
end

function M.processor_fini(env)
  if env.update_connection then
    env.update_connection:disconnect()
  end
  if env.commit_connection then
    env.commit_connection:disconnect()
  end
  M.translator_fini(env)
end

function M.processor(key_event, env)
  if key_event:release() then
    return kNoop
  end
  local representation = key_event:repr()
  local mode = nil
  if representation:match("Control%+Shift%+[jJ]") or
      representation:match("Control%+[jJ]") and key_event:shift() then
    mode = "japanese"
  elseif representation:match("Control%+Shift%+[tT]") or
      representation:match("Control%+[tT]") and key_event:shift() then
    mode = "tiger"
  elseif representation:match("Control%+Shift%+[eE]") or
      representation:match("Control%+[eE]") and key_event:shift() then
    mode = "english"
  end
  local context = env.engine.context
  if mode then
    if not context:is_composing() then
      return kNoop
    end
    local tiger_enabled, japanese_enabled, english_enabled = enabled_languages(context)
    if (mode == "tiger" and not tiger_enabled) or
        (mode == "japanese" and not japanese_enabled) or
        (mode == "english" and not english_enabled) then
      return kNoop
    end
    context:set_property("tiger_kagiroi_force", mode)
    context:refresh_non_confirmed_composition()
    return kAccepted
  end

  if key_event:ctrl() or key_event:alt() or key_event:super() or
      key_event.keycode < 0x61 or key_event.keycode > 0x7a then
    return kNoop
  end
  local input = context.input
  local next_character = string.char(key_event.keycode)
  if not should_commit_tiger(input, next_character, context, env) then
    return kNoop
  end

  local candidate = context:get_selected_candidate()
  if not candidate or not candidate.type:match("^tiger_kagiroi_tiger") then
    return kNoop
  end
  env.engine:commit_text(candidate.text)
  context:clear()
  context:set_property("tiger_kagiroi_previous", "tiger")
  context:push_input(next_character)
  return kAccepted
end

function M.translator_init(env)
  local config = env.engine.schema.config
  env.tiger_candidate_count = config:get_int("tiger_kagiroi/tiger_candidate_count") or 4
  env.english_candidate_count = config:get_int("tiger_kagiroi/english_candidate_count") or 4
  env.english_common_quality = config:get_double("tiger_kagiroi/english_common_quality") or 0.001
  env.japanese_natural_cost = config:get_int("tiger_kagiroi/japanese_natural_cost") or 7500
  env.sentence_size = config:get_int("kagiroi/translator/sentence/size") or 2
  env.language_stickiness = config:get_int("tiger_kagiroi/language_stickiness") or 1
  env.auto_commit_margin = config:get_int("tiger_kagiroi/auto_commit_margin") or 8
  env.tiger_schema = config:get_string("tiger_kagiroi/tiger_schema") or "tiger"

  env.tiger_translator = Component.Translator(
    env.engine, Schema(env.tiger_schema), "translator", "table_translator")
  env.english_translator = Component.Translator(
    env.engine, env.engine.schema, "easy_english", "table_translator")
  env.kanji_translator = Component.Translator(
    env.engine, Schema("kagiroi_kanji"), "translator", "script_translator")
  env.hira2kata = Opencc("kagiroi_h2k.json")
  env.hira2kata_halfwidth = Opencc("kagiroi_h2kh.json")
  env.mem = Memory(env.engine, Schema("kagiroi"))
  env.matrix_lookup = ReverseLookup("kagiroi_matrix")
  env.viterbi = viterbi.new(env)
end

function M.translator_fini(env)
  env.viterbi = nil
  env.matrix_lookup = nil
  env.mem = nil
  env.hira2kata_halfwidth = nil
  env.hira2kata = nil
  env.kanji_translator = nil
  env.english_translator = nil
  env.tiger_translator = nil
  collectgarbage()
end

function M.translator(input, segment, env)
  if segment:has_tag("reverse_lookup") or segment:has_tag("tiger_kagiroi_menu") or
      input == "" or not input:match("^[a-z]+$") then
    return
  end

  local tiger, japanese, english, _, tiger_score, japanese_score, english_score =
    analyze(input, segment, env)
  -- Keep incomplete input in the composition instead of letting speller
  -- clear it when no dictionary has a candidate yet.
  if #tiger == 0 and #japanese == 0 and #english.candidates == 0 then
    yield(Candidate("tiger_kagiroi_pending", segment.start, segment._end,
      input, "〔待〕"))
    return
  end

  local function yield_tiger()
    for _, candidate in ipairs(tiger) do
      yield(tagged(candidate, "tiger_kagiroi_tiger", ""))
    end
  end

  local function yield_japanese()
    for _, candidate in ipairs(japanese) do
      yield(tagged(candidate, candidate.type, ""))
    end
  end

  local function yield_english()
    for _, candidate in ipairs(english.candidates) do
      yield(tagged(candidate, "tiger_kagiroi_english", ""))
    end
  end

  local groups = {
    { score = tiger_score, order = 1, emit = yield_tiger },
    { score = japanese_score, order = 2, emit = yield_japanese },
    { score = english_score, order = 3, emit = yield_english },
  }
  table.sort(groups, function(a, b)
    if a.score ~= b.score then
      return a.score > b.score
    end
    return a.order < b.order
  end)

  for _, group in ipairs(groups) do
    group.emit()
  end
end

return {
  processor = {
    init = M.processor_init,
    fini = M.processor_fini,
    func = M.processor,
  },
  translator = {
    init = M.translator_init,
    fini = M.translator_fini,
    func = M.translator,
  },
}
