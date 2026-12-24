-- tiger_kagiroi/menu.lua
-- Two-level settings menu triggered by Control+grave.
-- Groups language-specific options under Tiger, Japanese, English, General, and Schema.

local M = {}

local kRejected = 0
local kAccepted = 1
local kNoop = 2

local MENU_PROP = "tiger_kagiroi_menu"
local MENU_TAG = "tiger_kagiroi_menu"
local MENU_INPUT = ": "

local KANA_OPTIONS = { "hiragana", "katakana", "hw_katakana" }

local SCHEMAS = {
  { id = "tiger_kagiroi", name = "虎码・カギロイ" },
  { id = "tigress_kagiroi", name = "虎词・カギロイ" },
}

local function on_off(value)
  return value and "开" or "关"
end

local function toggle_hint(value, off_label, on_label)
  if value then
    return string.format("〔%s → %s〕", on_label, off_label)
  end
  return string.format("〔%s → %s〕", off_label, on_label)
end

local function active_kana_label(context)
  if context:get_option("katakana") then
    return "カタカナ"
  elseif context:get_option("hw_katakana") then
    return "ｶﾀｶﾅ"
  end
  return "ひらがな"
end

local function current_schema_name(env)
  local current_id = env.engine.schema.schema_id
  for _, item in ipairs(SCHEMAS) do
    if item.id == current_id then
      return item.name
    end
  end
  return env.engine.schema.schema_name or current_id
end

local function set_radio_option(context, options, selected)
  for _, name in ipairs(options) do
    context:set_option(name, name == selected)
  end
end

local function menu_title(page)
  if page == "tiger" then
    return "〔设置 · 虎码〕"
  elseif page == "japanese" then
    return "〔设置 · 日语〕"
  elseif page == "english" then
    return "〔设置 · 英语〕"
  elseif page == "general" then
    return "〔设置 · 通用〕"
  elseif page == "schema" then
    return "〔设置 · 方案〕"
  end
  return "〔设置〕"
end

local function build_items(page, env)
  local context = env.engine.context
  if page == "root" then
    local tiger_on = context:get_option("enable_tiger")
    local simp_label = context:get_option("simplification") and "繁中" or "简中"
    local jp_on = context:get_option("enable_japanese")
    local en_on = context:get_option("enable_english")
    local mode_label = context:get_option("ascii_mode") and "西文" or "中日英"
    local punct_label = context:get_option("ascii_punct") and "．，" or "。，"
    return {
      {
        text = "虎码 ›",
        comment = tiger_on and string.format("〔开 · %s〕", simp_label) or "〔关〕",
        kind = "submenu",
        target = "tiger",
      },
      {
        text = "日语 ›",
        comment = jp_on and string.format("〔开 · %s〕", active_kana_label(context)) or "〔关〕",
        kind = "submenu",
        target = "japanese",
      },
      {
        text = "英语",
        comment = toggle_hint(en_on, "关", "开"),
        kind = "toggle",
        option = "enable_english",
      },
      {
        text = "通用 ›",
        comment = string.format("〔%s · %s〕", mode_label, punct_label),
        kind = "submenu",
        target = "general",
      },
      {
        text = "方案 ›",
        comment = string.format("〔%s〕", current_schema_name(env)),
        kind = "submenu",
        target = "schema",
      },
    }
  elseif page == "tiger" then
    return {
      {
        text = "启用虎码",
        comment = toggle_hint(context:get_option("enable_tiger"), "关", "开"),
        kind = "toggle",
        option = "enable_tiger",
      },
      {
        text = "简繁",
        comment = toggle_hint(context:get_option("simplification"), "简中", "繁中"),
        kind = "toggle",
        option = "simplification",
      },
      {
        text = "拆分提示",
        comment = toggle_hint(context:get_option("chaifen"), "拆隐", "拆显"),
        kind = "toggle",
        option = "chaifen",
      },
      {
        text = "拼音提示",
        comment = toggle_hint(context:get_option("pinyin"), "拼", "pīn"),
        kind = "toggle",
        option = "pinyin",
      },
      {
        text = "Emoji",
        comment = toggle_hint(context:get_option("emoji_cn"), "关", "开"),
        kind = "toggle",
        option = "emoji_cn",
      },
      {
        text = "Unicode 分区",
        comment = toggle_hint(context:get_option("charset_comment_filter"), "关", "开"),
        kind = "toggle",
        option = "charset_comment_filter",
      },
      {
        text = "Unicode 编码",
        comment = toggle_hint(context:get_option("udpf_switch"), "关", "开"),
        kind = "toggle",
        option = "udpf_switch",
      },
      {
        text = "返回上级",
        comment = "〔←〕",
        kind = "back",
      },
    }
  elseif page == "japanese" then
    local is_kata = context:get_option("katakana")
    local is_hw = context:get_option("hw_katakana")
    local is_hira = not is_kata and not is_hw
    return {
      {
        text = "启用日语",
        comment = toggle_hint(context:get_option("enable_japanese"), "关", "开"),
        kind = "toggle",
        option = "enable_japanese",
      },
      {
        text = "ひらがな",
        comment = is_hira and "〔✓〕" or "",
        kind = "radio",
        options = KANA_OPTIONS,
        option = "hiragana",
      },
      {
        text = "カタカナ",
        comment = is_kata and "〔✓〕" or "",
        kind = "radio",
        options = KANA_OPTIONS,
        option = "katakana",
      },
      {
        text = "ｶﾀｶﾅ",
        comment = is_hw and "〔✓〕" or "",
        kind = "radio",
        options = KANA_OPTIONS,
        option = "hw_katakana",
      },
      {
        text = "返回上级",
        comment = "〔←〕",
        kind = "back",
      },
    }
  elseif page == "general" then
    return {
      {
        text = "中西文",
        comment = toggle_hint(context:get_option("ascii_mode"), "中日英", "西文"),
        kind = "toggle",
        option = "ascii_mode",
      },
      {
        text = "中英标点",
        comment = toggle_hint(context:get_option("ascii_punct"), "。，", "．，"),
        kind = "toggle",
        option = "ascii_punct",
      },
      {
        text = "全半角",
        comment = toggle_hint(context:get_option("full_shape"), "半角", "全角"),
        kind = "toggle",
        option = "full_shape",
      },
      {
        text = "返回上级",
        comment = "〔←〕",
        kind = "back",
      },
    }
  elseif page == "schema" then
    local current_id = env.engine.schema.schema_id
    local items = {}
    for _, schema in ipairs(SCHEMAS) do
      items[#items + 1] = {
        text = schema.name,
        comment = schema.id == current_id and "〔✓〕" or "",
        kind = "schema",
        schema_id = schema.id,
      }
    end
    items[#items + 1] = {
      text = "返回上级",
      comment = "〔←〕",
      kind = "back",
    }
    return items
  end
  return {}
end

local function open_page(context, page, highlight_index)
  context:clear()
  context:set_property(MENU_PROP, page)
  context.input = MENU_INPUT
  context.caret_pos = 1
  if highlight_index and highlight_index > 0 then
    context:highlight(highlight_index)
  end
end

local function close_menu(context)
  context:set_property(MENU_PROP, "")
  context:clear()
end

local function execute_item(page, index, env)
  local context = env.engine.context
  local items = build_items(page, env)
  local item = items[index]
  if not item then
    return false
  end

  if item.kind == "submenu" then
    open_page(context, item.target)
    return true
  elseif item.kind == "back" then
    open_page(context, "root")
    return true
  elseif item.kind == "toggle" then
    local next_value = not context:get_option(item.option)
    context:set_option(item.option, next_value)
    open_page(context, page, index - 1)
    return true
  elseif item.kind == "radio" then
    set_radio_option(context, item.options, item.option)
    open_page(context, page, index - 1)
    return true
  elseif item.kind == "schema" then
    local target = item.schema_id
    close_menu(context)
    if target ~= env.engine.schema.schema_id then
      env.engine:apply_schema(Schema(target))
    end
    return true
  end
  return false
end

local function is_ctrl_grave(key_event)
  if key_event:release() then
    return false
  end
  local repr = key_event:repr()
  return repr == "Control+grave" or
    (key_event:ctrl() and not key_event:alt() and not key_event:super() and
      not key_event:shift() and key_event.keycode == 0x60)
end

local function current_selected_index(context)
  local comp = context.composition
  if not comp or comp:empty() then
    return 0
  end
  local seg = comp:back()
  if seg and seg:has_tag(MENU_TAG) then
    return seg.selected_index or 0
  end
  local segmentation = comp:toSegmentation()
  for i = 0, segmentation.size - 1 do
    local s = segmentation:get_at(i)
    if s and s:has_tag(MENU_TAG) then
      return s.selected_index or 0
    end
  end
  return 0
end

local function page_item_index(context, env, slot)
  local page_size = env.engine.schema.page_size or 5
  local selected = current_selected_index(context)
  local page_no = math.floor(selected / page_size)
  return page_no * page_size + slot
end

function M.processor_init(env)
  env.handling_select = false
  env.select_connection = env.engine.context.select_notifier:connect(function(context)
    if env.handling_select then
      return
    end
    local page = context:get_property(MENU_PROP)
    if not page or page == "" then
      return
    end
    local index = current_selected_index(context) + 1
    env.handling_select = true
    execute_item(page, index, env)
    env.handling_select = false
  end)
end

function M.processor_fini(env)
  if env.select_connection then
    env.select_connection:disconnect()
  end
end

function M.processor(key_event, env)
  if key_event:release() then
    return kNoop
  end

  local context = env.engine.context
  local page = context:get_property(MENU_PROP) or ""

  if is_ctrl_grave(key_event) then
    if page ~= "" then
      close_menu(context)
    else
      open_page(context, "root")
    end
    return kAccepted
  end

  if page == "" then
    return kNoop
  end

  local repr = key_event:repr()
  local code = key_event.keycode

  if repr == "Escape" or repr == "Tab" then
    close_menu(context)
    return kAccepted
  end

  if repr == "BackSpace" then
    if page ~= "root" then
      open_page(context, "root")
    else
      close_menu(context)
    end
    return kAccepted
  end

  if repr == "Left" then
    if page ~= "root" then
      open_page(context, "root")
    end
    return kAccepted
  end

  if repr == "Right" then
    local index = current_selected_index(context) + 1
    local items = build_items(page, env)
    local item = items[index]
    if item and item.kind == "submenu" then
      execute_item(page, index, env)
    end
    return kAccepted
  end

  if repr == "space" or repr == "Return" or repr == "KP_Enter" then
    execute_item(page, current_selected_index(context) + 1, env)
    return kAccepted
  end

  if repr == "0" then
    if page ~= "root" then
      open_page(context, "root")
    else
      close_menu(context)
    end
    return kAccepted
  end

  if not key_event:ctrl() and not key_event:alt() and not key_event:super() then
    if code >= 0x31 and code <= 0x39 then
      local slot = code - 0x30
      local page_size = env.engine.schema.page_size or 5
      if slot <= page_size then
        execute_item(page, page_item_index(context, env, slot), env)
      end
      return kAccepted
    elseif repr == "semicolon" then
      execute_item(page, page_item_index(context, env, 2), env)
      return kAccepted
    elseif repr == "apostrophe" then
      execute_item(page, page_item_index(context, env, 3), env)
      return kAccepted
    end
  end

  -- Let key_binder + selector handle candidate navigation and pagination.
  -- Note: librime reports Page_Up / Page_Down as Prior / Next in key_event:repr().
  if repr == "Up" or repr == "Down" or
      repr == "Page_Up" or repr == "Page_Down" or
      repr == "Prior" or repr == "Next" or
      repr == "minus" or repr == "equal" or repr == "comma" or repr == "period" or
      repr == "Control+p" or repr == "Control+n" then
    return kNoop
  end

  -- Swallow other keys while menu is active so they don't mutate the sentinel input.
  return kAccepted
end

function M.segmentor(segmentation, env)
  local context = env.engine.context
  local page = context:get_property(MENU_PROP) or ""
  if page == "" then
    return true
  end
  local start = segmentation:get_current_start_position()
  local input = segmentation.input
  if start >= #input then
    return true
  end
  -- Keep the menu on [0, 1) while input has a 2nd sentinel char so mouse
  -- clicks confirm only [0, 1) and never trigger an accidental Commit() before
  -- our select_notifier handles the action.
  if start == 0 then
    local segment = Segment(0, 1)
    segment.tags = Set({ MENU_TAG })
    segmentation:add_segment(segment)
    segmentation:forward()
  end
  return false
end

function M.translator(input, segment, env)
  if not segment:has_tag(MENU_TAG) then
    return
  end
  local context = env.engine.context
  local page = context:get_property(MENU_PROP) or ""
  if page == "" then
    return
  end
  local title = menu_title(page)
  local items = build_items(page, env)
  for _, item in ipairs(items) do
    local candidate = Candidate(MENU_TAG, segment.start, segment._end,
      item.text, item.comment or "")
    candidate.preedit = title
    candidate.quality = 1000
    yield(candidate)
  end
end

return {
  processor = {
    init = M.processor_init,
    fini = M.processor_fini,
    func = M.processor,
  },
  segmentor = {
    func = M.segmentor,
  },
  translator = {
    func = M.translator,
  },
}
