-- FL26 BAL Injury Suppressor for SP Football Life 2026 / Sider 7.3.3
--
-- This is a runtime-only patch. It does not modify the FL_2026.exe file on
-- disk or any save file.
-- Supported executable:
--   FL_2026.exe 26.2.0.3
--   SHA-256 9EE0C30651E5E3C37E3D308FB8224F5FEA135CD8E929DEE2CDDCA6E041836281

local m = {}

local VERSION = "0.9.0-beta"
local MODULE_NAME = "FL26 BAL Injury Suppressor"

local SERIOUS_RVA = 0x481A83
local RECOVERABLE_RVA = 0x481F89

-- An absolute RIP-indirect jump takes 14 bytes. We therefore replay all
-- complete game instructions covered by the stolen spans in our trampolines.
local SERIOUS_STOLEN_LEN = 15
local RECOVERABLE_STOLEN_LEN = 19
local SERIOUS_RETURN_RVA = SERIOUS_RVA + SERIOUS_STOLEN_LEN
local RECOVERABLE_RETURN_RVA = RECOVERABLE_RVA + RECOVERABLE_STOLEN_LEN
local CAVE_SIZE = 0x400
local SERIOUS_STUB_OFFSET = 0x000
local RECOVERABLE_STUB_OFFSET = 0x080
local ROLL_HELPER_OFFSET = 0x100
local DATA_OFFSET = 0x300
local RNG_STATE_OFFSET = DATA_OFFSET + 0x00
local LAST_ROLL_OFFSET = DATA_OFFSET + 0x04
local EVENT_COUNT_OFFSET = DATA_OFFSET + 0x08
local PASSED_COUNT_OFFSET = DATA_OFFSET + 0x0c
local SUPPRESSED_COUNT_OFFSET = DATA_OFFSET + 0x10
local PASS_PERCENT_OFFSET = DATA_OFFSET + 0x14
local SERIOUS_RETURN_OFFSET = DATA_OFFSET + 0x18
local RECOVERABLE_RETURN_OFFSET = DATA_OFFSET + 0x20
local MARKER_OFFSET = 0x340
local MARKER = "FL26BIS1"

local ABS_JUMP_PREFIX = "\xff\x25\x00\x00\x00\x00"

local function from_hex(value)
    value = value:gsub("%s+", "")
    assert(#value % 2 == 0, "hex string must contain whole bytes")
    return (value:gsub("%x%x", function(pair)
        return string.char(tonumber(pair, 16))
    end))
end

-- Generated and independently disassembled as x86-64. All RIP-relative
-- references assume the fixed offsets above, so the entire cave can be placed
-- anywhere in the process address space.
local SERIOUS_CODE = from_hex([[
    9c e8 fa 00 00 00 72 1c ff 05 02 03 00 00 9d
    c7 84 d3 e0 0d 00 00 00 00 00 00 8b 44 cb 10
    ff 25 f4 02 00 00 ff 05 e2 02 00 00 9d
    c7 84 d3 e0 0d 00 00 01 00 00 00 8b 44 cb 10
    ff 25 d8 02 00 00
]])

local RECOVERABLE_CODE = from_hex([[
    9c e8 7a 00 00 00 72 20 ff 05 82 02 00 00 9d
    c6 84 fb dc 0d 00 00 00 8b 44 f3 10
    89 84 fb e4 0d 00 00 ff 25 78 02 00 00
    ff 05 5e 02 00 00 9d c6 84 fb dc 0d 00 00 01
    8b 44 f3 10 89 84 fb e4 0d 00 00
    ff 25 58 02 00 00
]])

local ROLL_HELPER_CODE = from_hex([[
    50 51 52 8b 05 f7 01 00 00 85 c0 75 07 0f 31
    31 d0 83 c8 01 89 c2 c1 e2 0d 31 d0 89 c2
    c1 ea 11 31 d0 89 c2 c1 e2 05 31 d0
    89 05 d1 01 00 00 31 d2 b9 64 00 00 00 f7 f1
    89 15 c6 01 00 00 ff 05 c4 01 00 00
    8b 0d ca 01 00 00 39 ca 5a 59 58 c3
]])

-- Wider guards make the module fail closed if the executable changes or
-- another module has touched either area.
local SERIOUS_CONTEXT = from_hex([[
    83 bc d3 cc 0d 00 00 03 75 5d 4b 8d 0c 40
    c7 84 d3 e0 0d 00 00 01 00 00 00
    8b 44 cb 10 89 84 d3 e4 0d 00 00
]])
local RECOVERABLE_CONTEXT = from_hex([[
    45 33 c0 8b d0 e8 8b 33 44 00 85 c0 74 34
    c6 84 fb dc 0d 00 00 01
    8b 44 f3 10 89 84 fb e4 0d 00 00
]])

local state = {
    cave = nil,
    installed = false,
    bypassed = false,
    pass_percent = 10,
    show_overlay = true,
    status = "not initialized",
}

local function module_log(message)
    log(string.format("[%s %s] %s", MODULE_NAME, VERSION, message))
end

local function parse_bool(name, value, default_value)
    if value == nil then return default_value end
    value = tostring(value):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if value == "1" or value == "true" or value == "yes" or value == "on" then return true end
    if value == "0" or value == "false" or value == "no" or value == "off" then return false end
    error(string.format("invalid %s value: %s", name, value))
end

local function config_path(ctx)
    local root = ctx.sider_dir or "."
    if root:sub(-1) ~= "\\" and root:sub(-1) ~= "/" then
        root = root .. "\\"
    end
    return root .. "modules\\FL26-BAL-Injury-Suppressor\\FL26-BAL-Injury-Suppressor.ini"
end

local function load_config(ctx)
    local values = {}
    local path = config_path(ctx)
    local handle = io.open(path, "r")
    if handle then
        for line in handle:lines() do
            local without_comment = line:gsub("[;#].*$", "")
            local key, value = without_comment:match("^%s*([%w_%-]+)%s*=%s*(.-)%s*$")
            if key and value and value ~= "" then
                values[key:lower()] = value
            end
        end
        handle:close()
    else
        module_log("config not found; using defaults: " .. path)
    end

    local percent = 10
    if values.pass_percent ~= nil then
        percent = tonumber(values.pass_percent)
        if percent == nil or percent ~= percent
                or percent == math.huge or percent == -math.huge then
            error("invalid pass_percent value: " .. tostring(values.pass_percent))
        end
        if percent ~= math.floor(percent) or percent < 0 or percent > 100 then
            error("pass_percent must be an integer from 0 to 100")
        end
    end

    return {
        enabled = parse_bool("enabled", values.enabled, true),
        pass_percent = percent,
        show_overlay = parse_bool("show_overlay", values.show_overlay, true),
    }
end

local function make_absolute_jump(target, total_length)
    assert(total_length >= 14, "absolute jump span must be at least 14 bytes")
    return ABS_JUMP_PREFIX
        .. memory.pack("u64", target)
        .. string.rep("\x90", total_length - 14)
end

local function guard_supported_build(serious_site, recoverable_site)
    if RECOVERABLE_RVA - SERIOUS_RVA ~= 0x506 then
        error("internal hook-distance guard failed")
    end

    local serious_context = memory.read(serious_site - 14, #SERIOUS_CONTEXT)
    local recoverable_context = memory.read(recoverable_site - 14, #RECOVERABLE_CONTEXT)
    if serious_context ~= SERIOUS_CONTEXT then
        error(string.format(
            "serious-injury signature mismatch at %s; this initialization made no changes",
            memory.hex(serious_site)))
    end
    if recoverable_context ~= RECOVERABLE_CONTEXT then
        error(string.format(
            "recoverable-injury signature mismatch at %s; this initialization made no changes",
            memory.hex(recoverable_site)))
    end
end

local function restore_hook_sites(
        serious_site, serious_original, recoverable_site, recoverable_original)
    local problems = {}

    local serious_ok, serious_error = pcall(memory.write, serious_site, serious_original)
    if not serious_ok then
        problems[#problems + 1] = "serious restore write failed: " .. tostring(serious_error)
    end

    local recoverable_ok, recoverable_error =
        pcall(memory.write, recoverable_site, recoverable_original)
    if not recoverable_ok then
        problems[#problems + 1] =
            "recoverable restore write failed: " .. tostring(recoverable_error)
    end

    local verify_ok, verify_error = pcall(function()
        if memory.read(serious_site, #serious_original) ~= serious_original then
            error("serious bytes did not restore")
        end
        if memory.read(recoverable_site, #recoverable_original) ~= recoverable_original then
            error("recoverable bytes did not restore")
        end
    end)
    if not verify_ok then
        problems[#problems + 1] = "restore verification failed: " .. tostring(verify_error)
    end

    return #problems == 0, table.concat(problems, "; ")
end

local function initialize_cave(cave, pass_percent, serious_return, recoverable_return)
    memory.write(cave, string.rep("\x90", CAVE_SIZE))
    memory.write(cave + SERIOUS_STUB_OFFSET, SERIOUS_CODE)
    memory.write(cave + RECOVERABLE_STUB_OFFSET, RECOVERABLE_CODE)
    memory.write(cave + ROLL_HELPER_OFFSET, ROLL_HELPER_CODE)

    memory.write(cave + RNG_STATE_OFFSET, memory.pack("u32", 0))
    memory.write(cave + LAST_ROLL_OFFSET, memory.pack("u32", 0xffffffff))
    memory.write(cave + EVENT_COUNT_OFFSET, memory.pack("u32", 0))
    memory.write(cave + PASSED_COUNT_OFFSET, memory.pack("u32", 0))
    memory.write(cave + SUPPRESSED_COUNT_OFFSET, memory.pack("u32", 0))
    memory.write(cave + PASS_PERCENT_OFFSET, memory.pack("u32", pass_percent))
    memory.write(cave + SERIOUS_RETURN_OFFSET, memory.pack("u64", serious_return))
    memory.write(cave + RECOVERABLE_RETURN_OFFSET, memory.pack("u64", recoverable_return))
    memory.write(cave + MARKER_OFFSET, MARKER)
end

local function install_hooks(base, serious_site, recoverable_site, pass_percent)
    guard_supported_build(serious_site, recoverable_site)

    local cave = memory.allocate_codecave(CAVE_SIZE)
    local serious_return = base + SERIOUS_RETURN_RVA
    local recoverable_return = base + RECOVERABLE_RETURN_RVA
    initialize_cave(cave, pass_percent, serious_return, recoverable_return)

    local serious_patch = make_absolute_jump(cave + SERIOUS_STUB_OFFSET, SERIOUS_STOLEN_LEN)
    local recoverable_patch = make_absolute_jump(cave + RECOVERABLE_STUB_OFFSET, RECOVERABLE_STOLEN_LEN)
    -- Recheck after cave construction, immediately before touching game code.
    -- Snapshot both instruction-aligned spans, install them with protected
    -- writes, and restore both originals if either write or verification fails.
    guard_supported_build(serious_site, recoverable_site)
    local serious_original = memory.read(serious_site, SERIOUS_STOLEN_LEN)
    local recoverable_original = memory.read(recoverable_site, RECOVERABLE_STOLEN_LEN)

    local serious_ok, serious_error = pcall(memory.write, serious_site, serious_patch)
    if not serious_ok then
        local restored, restore_error = restore_hook_sites(
            serious_site, serious_original, recoverable_site, recoverable_original)
        error(string.format(
            "serious hook write failed; rollback %s: %s%s",
            restored and "verified" or "FAILED",
            tostring(serious_error),
            restored and "" or "; " .. restore_error))
    end

    local recoverable_ok, recoverable_error =
        pcall(memory.write, recoverable_site, recoverable_patch)
    if not recoverable_ok then
        local restored, restore_error = restore_hook_sites(
            serious_site, serious_original, recoverable_site, recoverable_original)
        error(string.format(
            "recoverable hook write failed; rollback %s: %s%s",
            restored and "verified" or "FAILED",
            tostring(recoverable_error),
            restored and "" or "; " .. restore_error))
    end

    local verify_ok, verified_or_error = pcall(function()
        return memory.read(serious_site, SERIOUS_STOLEN_LEN) == serious_patch
            and memory.read(recoverable_site, RECOVERABLE_STOLEN_LEN) == recoverable_patch
    end)
    if not verify_ok or not verified_or_error then
        local restored, restore_error = restore_hook_sites(
            serious_site, serious_original, recoverable_site, recoverable_original)
        error(string.format(
            "hook verification failed; rollback %s%s",
            restored and "verified" or "FAILED",
            restored and "" or ": " .. restore_error))
    end

    return cave
end

local function read_u32(address)
    return memory.unpack("u32", memory.read(address, 4))
end

function m.overlay_on(ctx)
    if state.cave == nil then
        return string.format("%s | %s", MODULE_NAME, state.status)
    end

    local events = read_u32(state.cave + EVENT_COUNT_OFFSET)
    local passed = read_u32(state.cave + PASSED_COUNT_OFFSET)
    local suppressed = read_u32(state.cave + SUPPRESSED_COUNT_OFFSET)
    local last_roll = read_u32(state.cave + LAST_ROLL_OFFSET)
    local last_text = last_roll == 0xffffffff and "none" or tostring(last_roll)
    local mode = state.bypassed
        and "BYPASS (stock injuries)"
        or string.format("%d%% pass / %d%% suppress", state.pass_percent, 100 - state.pass_percent)

    return string.format(
        "%s | %s | events:%d passed:%d suppressed:%d last-roll:%s",
        MODULE_NAME, mode, events, passed, suppressed, last_text)
end

function m.init(ctx)
    local config = load_config(ctx)
    state.show_overlay = config.show_overlay

    local process_info = memory.get_process_info()
    local base = process_info.base
    local serious_site = base + SERIOUS_RVA
    local recoverable_site = base + RECOVERABLE_RVA

    -- Run this even when disabled so Shift+R cannot replace the old Lua state
    -- while native hooks from the previous load remain resident.
    guard_supported_build(serious_site, recoverable_site)

    if not config.enabled then
        state.status = "disabled; no hooks installed"
        state.bypassed = true
        module_log(state.status)
    else
        local cave = install_hooks(base, serious_site, recoverable_site, config.pass_percent)
        state.cave = cave
        state.installed = true
        state.bypassed = false
        state.pass_percent = config.pass_percent
        state.status = "active"
        module_log(string.format(
            "active: base=%s, cave=%s, serious=%s, recoverable=%s, pass gate=%d%%",
            memory.hex(base), memory.hex(cave), memory.hex(serious_site),
            memory.hex(recoverable_site), state.pass_percent))
    end

    if state.show_overlay then
        ctx.register("overlay_on", m.overlay_on)
    end
end

return m
