-- Vietnam Motorcycle Safety & Alley Patch for Valhalla (3.9.2 / 3.9.3) lua/graph.lua
-- Ref: docs/research-vietnam-navigation-core-best-suite.md Section 1.3
-- Parity spec with scripts/poc_d1/vn_pbf_tools.py (used in M2 custom Valhalla build):
--   1. Block motorcycle & moped on ALL highway=motorway / motorway_link / motorroad=yes
--      unless legally permitted motorbike lane (motorcycle=yes AND (motorcycle:lanes has
--      yes|designated token with maxspeed<100 OR 0<eff_speed<=60 with maxspeed<100)),
--      blocking >=100 km/h mis-tagged expressways (e.g. Cao Bo - Mai Son 120 km/h).
--   2. Hard-block banned tunnels (Hai Van, Deo Ca, Cu Mong, Co Ma) and elevated ring roads
--      (Vanh Dai 2/3 tren cao / cau can) incl. *_link ramps regardless of motorcycle=yes.
--   3. Propagate motorcycle=no|private -> moped=no unless explicit moped=yes (no bypass).
--   4. Open car-blocking alley bollards/blocks only when access/motor_vehicle/motorcycle permit;
--      strictly block motorcycle_barrier and cycle_barrier.

local M = {}

local MOTORWAY_HIGHWAYS = { motorway = true, motorway_link = true }
local BAN_ROAD_CLASSES = { motorway = true, motorway_link = true, trunk = true, trunk_link = true, primary = true, primary_link = true }
local ALLEY_BOLLARDS = { bollard = true, block = true }
local STRICT_MOTORCYCLE_BARRIERS = { motorcycle_barrier = true, cycle_barrier = true }

local VN_FOLD_GROUPS = {
  a = {"á","à","ả","ã","ạ","ă","ắ","ằ","ẳ","ẵ","ặ","â","ấ","ầ","ẩ","ẫ","ậ","Á","À","Ả","Ã","Ạ","Ă","Ắ","Ằ","Ẳ","Ẵ","Ặ","Â","Ấ","Ầ","Ẩ","Ẫ","Ậ"},
  d = {"đ","Đ","ð","Ð"},
  e = {"é","è","ẻ","ẽ","ẹ","ê","ế","ề","ể","ễ","ệ","É","È","Ẻ","Ẽ","Ẹ","Ê","Ế","Ề","Ể","Ễ","Ệ"},
  i = {"í","ì","ỉ","ĩ","ị","Í","Ì","Ỉ","Ĩ","Ị"},
  o = {"ó","ò","ỏ","õ","ọ","ô","ố","ồ","ổ","ỗ","ộ","ơ","ớ","ờ","ở","ỡ","ợ","Ó","Ò","Ỏ","Õ","Ọ","Ô","Ố","Ồ","Ổ","Ỗ","Ộ","Ơ","Ớ","Ờ","Ở","Ỡ","Ợ"},
  u = {"ú","ù","ủ","ũ","ụ","ư","ứ","ừ","ử","ữ","ự","Ú","Ù","Ủ","Ũ","Ụ","Ư","Ứ","Ừ","Ử","Ữ","Ự"},
  y = {"ý","ỳ","ỷ","ỹ","ỵ","Ý","Ỳ","Ỷ","Ỹ","Ỵ"},
}
local VN_FOLD_MAP = {}
for ascii_ch, chars in pairs(VN_FOLD_GROUPS) do
  for _, utf8_ch in ipairs(chars) do VN_FOLD_MAP[utf8_ch] = ascii_ch end
end

local function fold_vn_ascii(s)
  if not s or s == "" then return "" end
  local out = s:gsub("[\192-\255][\128-\191]*", function(ch) return VN_FOLD_MAP[ch] or ch end)
  return out:lower():gsub("%s+", " ")
end

local function is_explicit_yes(val)
  return val == "yes" or val == "designated" or val == "permissive"
end

local function is_restricted(val)
  return val == "no" or val == "private" or val == "dismount" or val == "customers" or val == "permit"
end

local function parse_kmh(raw)
  if not raw or raw:lower():find("mph") then return 0 end
  return tonumber(raw:match("%d+")) or 0
end

local function has_dedicated_moto_lane(kv)
  for _, k in ipairs({"motorcycle:lanes", "motorcycle:lanes:forward", "motorcycle:lanes:backward"}) do
    local v = kv[k]
    if v then
      for tok in v:gmatch("[^|]+") do
        local t = tok:match("^%s*(.-)%s*$"):lower()
        if t == "yes" or t == "designated" then return true end
      end
    end
  end
  return false
end

local function is_banned_vn_facility(kv)
  if not BAN_ROAD_CLASSES[kv["highway"]] then return false end
  local raw = fold_vn_ascii((kv["name"] or "") .. " " .. (kv["alt_name"] or "") .. " " .. (kv["official_name"] or "") .. " " .. (kv["name:en"] or ""))
  local is_tunnel = kv["tunnel"] == "yes" and (
    (raw:find("ham") and (raw:find("hai van") or raw:find("deo ca") or raw:find("cu mong") or raw:find("co ma")))
    or raw:find("hai van tunnel") or raw:find("deo ca tunnel")
  )
  local is_elevated = raw:find("vanh dai [23]") and (raw:find("tren cao") or raw:find("cau can"))
  return is_tunnel or is_elevated
end

local function block_two_wheelers(kv)
  kv["motorcycle_forward"], kv["motorcycle_backward"], kv["motorcycle_tag"] = "false", "false", "false"
  kv["moped_forward"], kv["moped_backward"], kv["moped_tag"] = "false", "false", "false"
  return kv
end

function M.apply_vietnam_way_guard(kv)
  local hw, moto = kv["highway"], kv["motorcycle"]
  if is_banned_vn_facility(kv) then return block_two_wheelers(kv) end
  if MOTORWAY_HIGHWAYS[hw] or kv["motorroad"] == "yes" then
    local maxspd = parse_kmh(kv["maxspeed"])
    local mspd = parse_kmh(kv["maxspeed:motorcycle"])
    local eff_spd = (mspd > 0) and mspd or maxspd
    local has_lane = has_dedicated_moto_lane(kv)
    local legal = is_explicit_yes(moto) and (
      (maxspd < 100 and has_lane) or (eff_spd > 0 and eff_spd <= 60 and maxspd < 100)
      or (has_lane and mspd > 0 and mspd <= 60)
    )
    if not legal then return block_two_wheelers(kv) end
    return kv
  end
  if (moto == "no" or moto == "private") and not is_explicit_yes(kv["moped"]) then
    kv["moped_forward"], kv["moped_backward"], kv["moped_tag"] = "false", "false", "false"
  end
  if (hw == "path" or hw == "footway" or hw == "pedestrian") and is_explicit_yes(moto) then
    local ow = kv["oneway"]
    if ow ~= "-1" then kv["motorcycle_forward"] = "true" end
    if ow ~= "yes" and ow ~= "1" and ow ~= "true" then kv["motorcycle_backward"] = "true" end
  end
  return kv
end

function M.apply_vietnam_barrier_guard(kv)
  local barrier = kv["barrier"]
  if STRICT_MOTORCYCLE_BARRIERS[barrier] then
    kv["motorcycle_access"], kv["moped_access"] = "false", "false"
    return kv
  end
  if ALLEY_BOLLARDS[barrier]
    and not is_restricted(kv["motorcycle"])
    and not is_restricted(kv["access"])
    and not is_restricted(kv["motor_vehicle"]) then
    kv["motorcycle_access"], kv["moped_access"] = "true", "true"
  end
  return kv
end

M.fold_vn_ascii = fold_vn_ascii
return M
