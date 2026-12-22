-- fzf-selectformat.lua
-- Universal, zero-bug fzf-style quality & track selector for mpv (Desktop, Termux & mpv-android)
-- Architecture: pure forced keybindings + script messages (no mp.input dependency),
-- on-demand async yt-dlp query + instant native HLS/M3U8 track switching.

local mp = require("mp")
local utils = require("mp.utils")
local options = require("mp.options")

local cfg = {
    key_toggle = "Ctrl+f",
    ytdl_path = "yt-dlp",
    fetch_on_start = false,
    max_cache_entries = 200,
    showamount = 14,
    font_size = 20,
    padding_x = 25,
    padding_y = 35,
    curtain_opacity = 0.50,
    color_normal = "DDDDDD",
    color_hover = "55FF55",
    color_active = "55AAFF",
    color_header = "AAAAAA",
}

options.read_options(cfg, "fzf_selectformat")

local overlay = mp.create_osd_overlay("ass-events")
local is_open = false
local cache = {}
local cache_count = 0
local entries = {}
local filtered = {}
local cursor = 1
local query = ""

local function ass_escape(s)
    return (s:gsub("\\", "\\\\"):gsub("{", "\\{"):gsub("}", "\\}"))
end

local function is_url(path)
    return path:match("^%a[%a%d+.-]*://") ~= nil
end

local function cache_put(u, list)
    if not cache[u] then
        if cache_count >= cfg.max_cache_entries then
            cache = {}
            cache_count = 0
        end
        cache_count = cache_count + 1
    end
    cache[u] = list
end

local function short_num(n)
    if not n or n <= 0 then return "-" end
    if n >= 1000 then return string.format("%.1fM", n / 1000) end
    return string.format("%dK", math.floor(n + 0.5))
end

local function clean_codec(c)
    if not c or c == "none" then return "-" end
    return c:gsub("^av01.*", "av1"):gsub("^avc1.*", "h264"):gsub("^hev1.*", "hevc"):gsub("^hvc1.*", "hevc"):gsub("^vp0?9.*", "vp9"):gsub("^mp4a.*", "aac")
end

-- Preserve custom audio selector (e.g. bestaudio[language^=es]) if configured in ytdl-format
local function get_audio_selector()
    local cur = mp.get_property("ytdl-format", "")
    local aud = cur:match("%+(bestaudio[^/]*)")
    if aud and aud ~= "" then
        return aud
    end
    return "bestaudio"
end

local function format_ytdl_entry(f, audio_sel)
    local is_audio = (not f.vcodec or f.vcodec == "none")
    local res = is_audio and "audio-only" or string.format("%sx%s", f.width or "?", f.height or "?")
    local fps = (not is_audio and f.fps) and tostring(math.floor(f.fps + 0.5)) or "-"
    local codec = is_audio and clean_codec(f.acodec) or clean_codec(f.vcodec)
    local br = short_num(is_audio and (f.abr or f.tbr) or (f.vbr or f.tbr))
    local dr = (f.dynamic_range and f.dynamic_range ~= "SDR") and f.dynamic_range or ""
    local proto = f.protocol or ""
    local label = string.format("%-11s %-4s %-6s %-6s %-6s %s", res, fps, codec, br, dr, proto)

    local ytdl_fmt
    if is_audio then
        ytdl_fmt = string.format("%s/%s/bestaudio/best", f.format_id, audio_sel)
    else
        ytdl_fmt = string.format("%s+%s/%s+bestaudio/%s/best", f.format_id, audio_sel, f.format_id, f.format_id)
    end

    return {
        kind = "ytdl",
        id = tostring(f.format_id),
        ytdl_fmt = ytdl_fmt,
        res_score = is_audio and 0 or ((f.width or 0) * (f.height or 0)),
        fps_score = f.fps or 0,
        br_score = f.tbr or f.vbr or f.abr or 0,
        label = label,
        lower = label:lower(),
        escaped = ass_escape(label),
    }
end

local function parse_formats(json_str)
    local data = utils.parse_json(json_str)
    if not data or type(data.formats) ~= "table" then return {} end

    local audio_sel = get_audio_selector()
    local list = {}
    for _, f in ipairs(data.formats) do
        if f.format_id and f.ext ~= "mhtml" and (f.vcodec ~= "none" or f.acodec ~= "none") then
            list[#list + 1] = format_ytdl_entry(f, audio_sel)
        end
    end

    table.sort(list, function(a, b)
        if a.res_score ~= b.res_score then return a.res_score > b.res_score end
        if a.fps_score ~= b.fps_score then return a.fps_score > b.fps_score end
        return a.br_score > b.br_score
    end)

    return list
end

local render

local function apply_filter()
    local q = query:lower()
    filtered = {}
    for i = 1, #entries do
        local ok = true
        for word in q:gmatch("%S+") do
            if not entries[i].lower:find(word, 1, true) then
                ok = false
                break
            end
        end
        if ok then
            filtered[#filtered + 1] = entries[i]
        end
    end
    if cursor > #filtered then
        cursor = math.max(1, #filtered)
    end
    if is_open then
        render()
    end
end

render = function()
    if not is_open then return end
    local cur_fmt = mp.get_property("ytdl-format", "")
    local cur_vid = mp.get_property_number("vid", -1)
    local out = {}

    if cfg.curtain_opacity > 0 then
        local alpha = string.format("%02X", math.floor((1 - math.min(1, cfg.curtain_opacity)) * 255))
        out[#out + 1] = string.format("{\\pos(0,0)\\an7\\1c&H000000&\\alpha&H%s&\\p1}m 0 0 l 2000 0 l 2000 2000 l 0 2000{\\p0}", alpha)
    end

    out[#out + 1] = string.format(
        "{\\pos(%d,%d)\\an7\\fs%d\\c&H%s&}[%d/%d] Quality Filter: %s_\\N{\\fnmonospace\\fs%d}  %-11s %-4s %-6s %-6s %-6s %s\\N",
        cfg.padding_x, cfg.padding_y, cfg.font_size, cfg.color_header,
        #filtered, #entries, ass_escape(query), math.max(12, cfg.font_size - 2),
        "Resolution", "FPS", "Codec", "Bitr", "HDR", "Proto"
    )

    if #entries == 0 then
        out[#out + 1] = string.format("{\\fs%d\\c&HFFFF55&}  Fetching formats via yt-dlp...", cfg.font_size)
    elseif #filtered == 0 then
        out[#out + 1] = string.format("{\\fs%d\\c&H888888&}  (No matching formats)", cfg.font_size)
    else
        local half = math.floor(cfg.showamount / 2)
        local start_i = math.max(1, cursor - half)
        local end_i = math.min(#filtered, start_i + cfg.showamount - 1)
        if end_i - start_i + 1 < cfg.showamount then
            start_i = math.max(1, end_i - cfg.showamount + 1)
        end

        for i = start_i, end_i do
            local e = filtered[i]
            local is_cur = (i == cursor)
            local is_act = (e.kind == "ytdl" and e.ytdl_fmt == cur_fmt) or (e.kind == "track" and e.track_id == cur_vid)
            local color = is_cur and cfg.color_hover or (is_act and cfg.color_active or cfg.color_normal)
            local prefix = is_cur and "> " or (is_act and "* " or "  ")
            out[#out + 1] = string.format("{\\fnmonospace\\fs%d\\c&H%s&}%s%s\\N", math.max(12, cfg.font_size - 2), color, prefix, e.escaped)
        end
    end

    overlay.data = table.concat(out, "\n")
    overlay:update()
end

local close_menu

local function fetch_formats(url)
    if cache[url] then
        entries = cache[url]
        apply_filter()
        return
    end
    mp.command_native_async({
        name = "subprocess",
        args = { cfg.ytdl_path, "--no-playlist", "-J", "--no-warnings", url },
        capture_stdout = true,
        playback_only = false,
    }, function(ok, res)
        if not ok or not res or res.status ~= 0 then
            if is_open then
                mp.osd_message("Failed to fetch formats from yt-dlp")
                close_menu()
            end
            return
        end
        local parsed = parse_formats(res.stdout)
        cache_put(url, parsed)
        if is_open and mp.get_property("path", "") == url then
            entries = parsed
            cursor = 1
            apply_filter()
        end
    end)
end

local function collect_native_video_tracks()
    local tracks = mp.get_property_native("track-list") or {}
    local list = {}
    for _, t in ipairs(tracks) do
        if t.type == "video" then
            local res = string.format("%sx%s", t["demux-w"] or "?", t["demux-h"] or "?")
            local fps = t["demux-fps"] and tostring(math.floor(t["demux-fps"] + 0.5)) or "-"
            local codec = clean_codec(t.codec)
            local br = t["demux-bitrate"] and short_num(t["demux-bitrate"] / 1000) or "-"
            local label = string.format("%-11s %-4s %-6s %-6s %-6s %s", res, fps, codec, br, "", "hls/track")
            list[#list + 1] = {
                kind = "track",
                track_id = t.id,
                label = label,
                lower = label:lower(),
                escaped = ass_escape(label),
            }
        end
    end
    return list
end

local function apply_selection(e)
    if not e then return end
    if e.kind == "track" then
        mp.set_property_number("vid", e.track_id)
        mp.osd_message("Switched video track: " .. e.label)
        return
    end
    local path = mp.get_property("path", "")
    local tpos = mp.get_property_number("time-pos", 0)
    mp.set_property("ytdl-format", e.ytdl_fmt)
    if tpos and tpos > 1 then
        mp.commandv("loadfile", path, "replace", 0, "start=+" .. tostring(tpos))
    else
        mp.commandv("loadfile", path, "replace")
    end
    mp.osd_message("Format set: " .. e.label)
end

local function handle_text_input(info)
    if not info or info.event == "up" then return end
    local kname = info.key_name or ""
    if kname:match("^[Cc]trl%+") or kname:match("^[Aa]lt%+") or kname:match("^[Mm]eta%+") then
        return
    end
    local text = info.key_text
    if text and text ~= "" and text:byte(1) >= 32 then
        query = query .. text
        cursor = 1
        apply_filter()
    end
end

local function backspace_query()
    if #query == 0 then return end
    local len = #query
    while len > 0 do
        local b = query:byte(len)
        len = len - 1
        if b < 128 or b >= 192 then
            break
        end
    end
    query = query:sub(1, len)
    cursor = 1
    apply_filter()
end

local bound_keys = {
    "fzfsf_any", "fzfsf_bs", "fzfsf_ctrlu", "fzfsf_esc", "fzfsf_ctrlc",
    "fzfsf_enter", "fzfsf_up", "fzfsf_dn", "fzfsf_ctrlp", "fzfsf_ctrln"
}

close_menu = function()
    if not is_open then return end
    is_open = false
    for _, name in ipairs(bound_keys) do
        mp.remove_key_binding(name)
    end
    overlay:remove()
    entries = {}
    filtered = {}
    query = ""
end

local function move_cursor(delta)
    if #filtered == 0 then return end
    cursor = ((cursor - 1 + delta) % #filtered) + 1
    render()
end

local function select_current()
    local sel = filtered[cursor]
    close_menu()
    apply_selection(sel)
end

local function open_menu()
    if is_open then
        close_menu()
        return
    end
    local path = mp.get_property("path", "")
    if path == "" then return end

    local native_tracks = collect_native_video_tracks()
    if #native_tracks > 1 then
        entries = native_tracks
    elseif is_url(path) then
        entries = cache[path] or {}
    else
        mp.osd_message("Format selection is only available for network streams or multi-track HLS")
        return
    end

    is_open = true
    query = ""
    cursor = 1
    apply_filter()

    mp.add_forced_key_binding("any_unicode", "fzfsf_any", handle_text_input, { repeatable = true, complex = true })
    mp.add_forced_key_binding("BS", "fzfsf_bs", backspace_query, { repeatable = true })
    mp.add_forced_key_binding("Ctrl+u", "fzfsf_ctrlu", function() query = ""; cursor = 1; apply_filter() end)
    mp.add_forced_key_binding("ESC", "fzfsf_esc", close_menu)
    mp.add_forced_key_binding("Ctrl+c", "fzfsf_ctrlc", close_menu)
    mp.add_forced_key_binding("ENTER", "fzfsf_enter", select_current)
    mp.add_forced_key_binding("UP", "fzfsf_up", function() move_cursor(-1) end, { repeatable = true })
    mp.add_forced_key_binding("DOWN", "fzfsf_dn", function() move_cursor(1) end, { repeatable = true })
    mp.add_forced_key_binding("Ctrl+p", "fzfsf_ctrlp", function() move_cursor(-1) end, { repeatable = true })
    mp.add_forced_key_binding("Ctrl+n", "fzfsf_ctrln", function() move_cursor(1) end, { repeatable = true })

    if #entries == 0 and is_url(path) then
        fetch_formats(path)
    end

    render()
end

mp.add_key_binding(cfg.key_toggle, "toggle", open_menu)
mp.register_script_message("toggle", open_menu)
mp.register_script_message("menu", open_menu)
mp.register_script_message("up", function() if is_open then move_cursor(-1) end end)
mp.register_script_message("down", function() if is_open then move_cursor(1) end end)
mp.register_script_message("select", function() if is_open then select_current() end end)
mp.register_script_message("close", close_menu)

if cfg.fetch_on_start then
    mp.register_event("start-file", function()
        local path = mp.get_property("path", "")
        if is_url(path) and not cache[path] then
            fetch_formats(path)
        end
    end)
end
