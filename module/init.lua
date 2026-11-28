-- Spectator Switch
--
-- UCP2's "Spectator mode" (ucp2-legacy o_onlyai) takes the human player out of the game, but it
-- is fixed at launch. This module carries the same five patches and switches them on and off
-- while the game runs: click the eye button (or press the hotkey) in the skirmish setup and the
-- player row goes away (or comes back) at once.
--
-- The five patches, the same bytes UCP2 writes:
--   reset    AskForPlayerSlotAssignment, game mode 0: local player 0, player 1's slot -1
--   start    AskForPlayerSlotAssignment, skirmish: skip giving the human a slot
--   load     loading a save: local player 0, slots -1
--   face     the popularity face reads a fixed happy value instead of player 0's
--   assassin assassins are drawn although the local player has none
--
-- The Spectate button (images/spectate_off.png / spectate_on.png, drawn with Smarter Recruits'
-- picture code) is drawn, and the hotkey and the left mouse button are polled, at the front of
-- the skirmish setup's map description renderer, which runs every frame on that screen only.
-- A key press or a click on the button calls lua once, which rewrites the patch bytes and
-- fixes the lobby on the spot:
--   off -> on  the human leaves: synchrony slot -1, position freed (the game's own
--              removeFromSlot), local player 0, refresh the lobby
--   on -> off  the human comes back: command 4 (AskForPlayerSlotAssignment) is queued, which
--              is what the game itself does when the setup opens, then marked ready. An AI
--              sitting in the human's player number is taken out first, the way the setup
--              removes an AI.

local AOB = {
  reset = "89 3D ? ? ? ? 89 3D ? ? ? ? E8 ? ? ? ? 8B 15 ? ? ? ? 83 C4 0C C7 04 95",
  start = "0F 84 24 01 00 00 83 3D ? ? ? ? 63 75 03 57 EB 07 8B 0D ? ? ? ? 51 B9 ? ? ? ? E8",
  load = "75 07 8B C5 A3 ? ? ? ? 89 2C 85 ? ? ? ? 83 3D ? ? ? ? 63 0F 85 BA 00 00 00 A1",
  face = "8B 8E ? ? ? ? B8 ? ? ? ? F7 E9 C1 FA 05 8B C2 C1 E8 1F 03 C2 B9 64 00 00 00 2B C8 B8 67",
  assassin = "74 ? 8B 8E ? ? ? ? 81 F9 A0 00 00 00 7E ? 0F B7 86 ? ? ? ? 66 3D 6A 00 74 ? 66 3D 6B",
  -- the setup's map description box renderer (OpenSHC: ..._PlayerListAndNpcButtons):
  -- sub esp, 8 / call / test / jne / ... / mov esi, [itemY] (+0x1E) / ... / mov edi, [itemX] (+0x25)
  lobby = "83 EC 08 E8 ? ? ? ? 85 C0 0F 85 ? ? ? ? A1 ? ? ? ? 8B 15 ? ? ? ? 53 55 56 8B 35",
  -- removeFromSlot(player): every position holding this player becomes free (0xF6)
  unslot = "8B 4C 24 04 33 C0 B2 F6 56",
  -- the setup removing an AI: mov eax, [esi*4 + aiTable] / ... / mov [esi*4 + aiTable], 0
  aiRemove = "8B 04 B5 ? ? ? ? 85 C0 74 ? 6A 15 50 E8 ? ? ? ? 56 C7 04 B5 ? ? ? ? 00 00 00 00 E8",
  -- an in-game key handler's prologue; +32 = the open-modal id (-1 = none)
  guard = "F7 C1 00 00 00 40 0F 85 ? ? ? ? B9 ? ? ? ? E8 ? ? ? ? 85 C0 0F 84 ? ? ? ? 83 3D ? ? ? ? FF",
  -- push 0x28 / call [GetAsyncKeyState]
  keyState = "6A 28 FF 15 ? ? ? ? 66 85 C0",
  -- picture drawing: the Save dialog's name box renderer (+0x23 mov ecx, pencil; +0x69 call
  -- drawColourBox), the menu engine's mouse test (+0x19 mov ecx, mouse; +0x1E call
  -- isMouseInside), the pixel format, the game's sprite fading tables
  nameBox = "A1 ? ? ? ? 8B 0D ? ? ? ? 8B 15 ? ? ? ? 56 57 6A 05 03 C8 51 8B 0D ? ? ? ? 03 D1 52 50 51 B9 ? ? ? ?",
  menuItem = "8B 56 10 8B 46 4C 8B 4E 0C 52 8B 50 08 03 56 08 8B 40 04 03 46 04 51 52 50 B9 ? ? ? ? E8",
  pixelFormat = "81 3D ? ? ? 00 65 05 00 00 75 40",
  blend = "66 83 3D ? ? ? ? 00 75 05 E8 ? ? ? ? 8B C3 C1 E0 09 BA ? ? ? ? 2B D0 83 3D ? ? ? ? 00 8D 88",
  -- the menu engine showing a hovered button's help text: push -1 / push 0x32 / push c /
  -- push index / push group / push 0x0D / mov ecx, help (+10) / call queueHelp (+14)
  help = "6A FF 6A 32 52 50 51 6A 0D B9 ? ? ? ? E8",
  -- multiplayer: the start game command (send +0xB5, receive +0x16D), HostShareLobbyState
  -- (receive +0x165), PutPlayerIntoRandomSlot, isAIPlayer
  startCmd = "81 EC D8 07 00 00 A1 ? ? ? ? 33 C4 89 84 24 D4 07 00 00 A1 ? ? ? ? 69 C0 F8 04 00 00 C7 05 ? ? ? ? DC 07 00 00",
  shareCmd = "A1 ? ? ? ? 69 C0 F8 04 00 00 C7 05 ? ? ? ? AA 00 00 00",
  putSlot = "53 8B 5C 24 08 33 C0 8D 4B FF",
  isAI = "8B 44 24 04 83 BC 81 A8 06 00 00 FF 74 05 33 C0 C2 04 00 33 D2 39 94 81 14 07 00 00 0F 95 C2 8B C2 C2 04 00",
  -- the lobby row renderer reading the round table: movsx esi, byte [eax + roundTable] (+3)
  roundRead = "0F BE B0 ? ? ? ? BB 01 00 00 00 3B F3",
  -- checkPlayerSetValid (+0x11B: cmp edi, 2 - "at least two players")
  setValid = "83 EC 30 53 33 D2 55 56 BB",
  -- the lobby row renderer drawing a row's shield: mov eax, [fade] (+1) ... lea eax, [esi +
  -- 0x1D5] (+0x29) / push eax / push 0x2E (+0x30) / mov ecx, drawThis (+0x33) / call drawImage (+0x37)
  -- the player rows' renderer (MenuItemRenderFunction_LobbyMenu_MapSelectHeader in OpenSHC)
  late = "E8 ? ? ? ? 85 C0 0F 85 A5 03 00 00 8B 44 24 04 53 55 33 ED 3B C5",
  shield = "A1 ? ? ? ? 8B 0D ? ? ? ? 83 C0 E0 C1 E0 05 99 83 E2 1F 03 C2 8B 15 ? ? ? ? C1 F8 05 83 C0 20 50 51 83 C2 1E 52 8D 86 D5 01 00 00 50 6A 2E B9 ? ? ? ? E8",
}

-- a row's shield, from the description renderer's item x / y: x - 470, rows 20 apart from y - 203
local SHIELD_LEFT, SHIELD_UP, SHIELD_SIZE = 470, 203, 20
local PICK_STEP = 22         -- the colour picker's shields, starting right of the row's own
local BACKDROP_MARGIN = 2    -- the black box behind them reaches this far past the shields
local LEFT_CLICK = 0x34      -- mouse state: set in the frame the left button went down
local ITEM = 0x50            -- menu item size; +0 type, +0x14 action, +0x1C render
local DESCRIPTION_ITEM, ROWS_ITEM, LAST_ROW_ITEM = 24, 25, 60
local MENU_DATA_FROM, MENU_DATA_TO = 0x5B6000, 0x620000   -- .data's static part, both exes

-- the 8 multiplayer row buttons, from the description renderer's item x / y: in a line just
-- above the player box (its top edge is about y - 218), 53 apart (at the bottom they covered
-- the box's help line)
local ROW_LEFT, ROW_UP, ROW_STEP = 456, 246, 53

-- the help line's text: cr.tex group 8 (where the setup's own help texts are), an entry far
-- past the game's own, filled through the textResourceModifier module
local TIP_GROUP, TIP_ENTRY = 8, 1000
local TIP_TEXT = "Activate or deactivate Spectator mode"

-- offsets inside the "start" site (AskForPlayerSlotAssignment's skirmish branch)
local START = {
  gameMode = 8,       -- cmp dword [gameMode], 0x63
  sync = 26,          -- mov ecx, GameSynchronyState
  getSlot = 30,       -- call getFreeSlot
  ready = 0xD0,       -- mov dword [esi*4 + ready], 0
  skipTo = 0x10E,     -- push 0x34 (where UCP2's jmp lands)
  queue = 0x115,      -- call queueCommand
  refresh = 0x11F,    -- call refreshLobby
  dirty = 0x126,      -- mov [lobbyDirty], edi
}

local KEYS = {
  S = 0x53, P = 0x50, O = 0x4F, K = 0x4B, J = 0x4A, Tab = 0x09,
  F9 = 0x78, F10 = 0x79, F11 = 0x7A, F12 = 0x7B,
}

-- where the button goes, from the description renderer's item x / y: the box is drawn from
-- x - 0x6E, y + 3; the button sits under the box's left end, left of the AI portraits
local BUTTON_DX, BUTTON_DY = -170, 173

local SKIRMISH = 0x63
local NAME = "spectator-switch"
local FOLDER = "ucp/modules/spectator-switch/"   -- UCP maps this to the active version

local templates = require("templates")
local png = require("png")

local M = {}
local G = {}           -- addresses
local patches = {}     -- { address, original bytes, patched bytes }
local spectating = false
local mpSpectator = false

local function scan(name)
  local ok, address = pcall(core.scanForAOB, AOB[name])
  if not ok or address == nil or address == 0 then return nil end
  return address
end

local function callTarget(address)
  return address + 5 + core.readInteger(address + 1)
end

local function bytesAt(address, count)
  local out = {}
  for i = 0, count - 1 do out[#out + 1] = core.readByte(address + i) & 0xFF end
  return out
end

local function matches(address, bytes)
  for i, b in ipairs(bytes) do
    if core.readByte(address + i - 1) & 0xFF ~= b then return false end
  end
  return true
end

local function addPatch(kind, address, patched)
  patches[#patches + 1] = { kind = kind, address = address, original = bytesAt(address, #patched), patched = patched }
end

-- core.allocateAssembly writes every value as a line of hex in front of the script. Only the
-- values the script uses go in: UCP's fasm has 64 KB, and all of them with the lobby script did
-- not fit (fasm -2, "assembling script failed: 4294967294"). A negative value becomes 64-bit
-- hex and fasm stops the game with -121, so say which value it was instead.
local function assemble(script, values, what)
  local used = {}
  for name, value in pairs(values) do
    if script:find("%f[%w_]" .. name .. "%f[^%w_]") then
      if type(value) ~= "number" or value < 0 or value > 0xFFFFFFFF then
        error(string.format("%s: value %s = %s cannot go into the assembly", what or "assembly", name, tostring(value)))
      end
      used[name] = value
    end
  end
  return core.allocateAssembly(script, used)
end

local function signed(v)
  if v >= 0x80000000 then return v - 0x100000000 end
  return v
end

local function readInt(address) return signed(core.readInteger(address) & 0xFFFFFFFF) end

---------------------------------------------------------------------------------------
-- The button pictures
---------------------------------------------------------------------------------------

local function readFile(name)
  local file = io.open(FOLDER .. name, "rb")
  if file == nil then return nil end
  local data = file:read("a")
  file:close()
  return data
end

-- a picture from images/, or a plain box when the file is missing or broken
local function loadPicture(name, colour)
  local data = readFile("images/" .. name .. ".png")
  if data ~= nil then
    local ok, width, height, pixels = pcall(png.decode, data)
    if ok then return width, height, pixels end
    log(WARNING, NAME .. ": images/" .. name .. ".png: " .. tostring(width))
  else
    log(WARNING, NAME .. ": images/" .. name .. ".png not found")
  end
  local pixels = {}
  for y = 0, 31 do
    for x = 0, 45 do
      local edge = x == 0 or y == 0 or x == 45 or y == 31
      pixels[#pixels + 1] = edge and { 230, 210, 170, 255 } or { colour[1], colour[2], colour[3], 200 }
    end
  end
  return 46, 32, pixels
end

local function lighten(pixels)
  local result = {}
  for index, p in ipairs(pixels) do
    result[index] = { p[1] + (255 - p[1]) // 3, p[2] + (255 - p[2]) // 3, p[3] + (255 - p[3]) // 3, p[4] }
  end
  return result
end

-- +0 width, +4 height, +8 RGB565, +0xC RGB555, +0x10 alpha: the layout blit reads
local function storePicture(width, height, pixels)
  local count = width * height
  local base = core.allocate(0x14 + count * 5, true)
  local rgb565, rgb555, mask = {}, {}, {}
  for index = 1, count do
    local p = pixels[index]
    local r, g, b = p[1], p[2], p[3]
    local value565 = ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)
    local value555 = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)
    rgb565[index * 2 - 1], rgb565[index * 2] = value565 & 0xFF, value565 >> 8
    rgb555[index * 2 - 1], rgb555[index * 2] = value555 & 0xFF, value555 >> 8
    mask[index] = p[4]
  end
  core.writeInteger(base, width)
  core.writeInteger(base + 4, height)
  core.writeInteger(base + 8, base + 0x14)
  core.writeInteger(base + 0xC, base + 0x14 + count * 2)
  core.writeInteger(base + 0x10, base + 0x14 + count * 4)
  core.writeBytes(base + 0x14, rgb565)
  core.writeBytes(base + 0x14 + count * 2, rgb555)
  core.writeBytes(base + 0x14 + count * 4, mask)
  return base
end

---------------------------------------------------------------------------------------
-- Per-player data (index = player number = colour)
---------------------------------------------------------------------------------------

-- GameSynchronyState fields indexed by player that are this machine's own (not in the
-- host's lobby update): { offset, bytes per player }
local LOCAL_FIELDS = {
  { 0x6CC, 4 }, { 0x6F0, 4 }, { 0xBB8, 4 }, { 0xC70, 4 }, { 0xC98, 4 },
  { 0x7A83C, 2 }, { 0x7A898, 4 }, { 0x7A8BC, 4 }, { 0x7AA90, 4 }, { 0x7AAB4, 4 },
  { 0x7AAEC, 36 }, { 0x7AC34, 800 }, { 0x101A8C, 4 }, { 0x101AB0, 4 },
  { 0x105C1C, 250 }, { 0x1064E6, 250 }, { 0x106DB0, 4 }, { 0x106DD4, 4 }, { 0x106DF8, 4 },
  { 0x109264, 4 }, { 0x1092D0, 4 }, { 0x1092F4, 80 }, { 0x109D98, 2 }, { 0x109DB0, 4 },
  { 0x109DD4, 4 }, { 0x109DFC, 4 }, { 0x109E20, 4 },
  { 0x765, 1 }, { 0x765 + 9, 1 }, { 0x765 + 18, 1 },
  { 0x109E4D, 1 }, { 0x109E56, 1 }, { 0x109E5F, 1 },
}
-- the ones the host sends in HostShareLobbyState (besides ready and the keep positions)
local SHARED_FIELDS = { { 0x6A8, 4 }, { 0x714, 4 }, { 0x738, 4 }, { 0x75C, 1 }, { 0x109E80, 1 } }
local SWAP_MARK = 0x5357     -- "SW" in the high half of aiVariation[0], which no player uses

-- GameSynchronyState is bigger in the Extreme exe from its hash arrays on: every field from
-- HIGH_FROM up sits G.highShift bytes further than in vanilla (0x5C490). OpenSHC's offsets are
-- the vanilla ones; this turns them into this exe's.
local HIGH_FROM = 0x7C85C
local function field(offset)
  if offset >= HIGH_FROM then return offset + G.highShift end
  return offset
end

local function swapBytes(a, b, size)
  local x, y = core.readBytes(a, size), core.readBytes(b, size)
  core.writeBytes(a, y)
  core.writeBytes(b, x)
end

local function swapFields(fields, a, b)
  for _, f in ipairs(fields) do
    swapBytes(G.sync + field(f[1]) + a * f[2], G.sync + field(f[1]) + b * f[2], f[2])
  end
end

-- byte arrays that hold player numbers as values: swap the values a and b
local function swapValues(address, count, a, b, base)
  for i = 0, count - 1 do
    local v = core.readByte(address + i) & 0xFF
    if v == a - base then core.writeByte(address + i, b - base)
    elseif v == b - base then core.writeByte(address + i, a - base) end
  end
end

-- what every machine does itself: its own per-player data, the round table (row order holds
-- player numbers) and the lord picture blocks of the setup
local function swapLocal(a, b)
  swapFields(LOCAL_FIELDS, a, b)
  swapValues(G.round, 9, a, b, 0)
  swapBytes(G.blockSize + a * 4, G.blockSize + b * 4, 4)
  local blocks = core.readInteger(G.blockBase)
  if blocks ~= 0 then
    swapBytes(blocks + (a + 0x13) * 0x2100, blocks + (b + 0x13) * 0x2100, 0x2100)
  end
end

-- this machine's row: where its network id is (single player: the row holding the human's 1)
local function findSelf()
  local id = readInt(G.sync + 0x6A4)
  for row = 1, 8 do
    local v = readInt(G.slotTable + row * 4)
    if v ~= -1 and ((readInt(G.gameMode) == SKIRMISH and v == 1) or v == id) then return row end
  end
  return 0
end

---------------------------------------------------------------------------------------
-- Taking humans out and putting them back
---------------------------------------------------------------------------------------

-- the network table: [sync + 0x6A8 + row*4] = the network id of the human in that row (-1 =
-- none; 1 in single player). The game uses it for "who is human" and for multiplayer sync.
local function slotAddress(row) return G.slotTable + row * 4 end
local function specAddress(row) return G.spec + row * 4 end
local function aiAddress(row) return G.aiTable + row * 4 end
local function multiplayer() return readInt(G.gameMode) ~= SKIRMISH end

local function setPatches(kind, on)
  for _, p in ipairs(patches) do
    if p.kind == kind then core.writeCode(p.address, on and p.patched or p.original) end
  end
end

-- single player spectating (UCP2's patches) and, for the popularity face / assassins, also
-- watching a multiplayer game as a spectator
local function updatePatches()
  setPatches("sp", spectating)
  setPatches("view", spectating or mpSpectator)
  core.writeInteger(G.state, spectating and 1 or 0)
end

-- where a returning spectator goes: the first row with nobody in it; when there is none, the
-- last row (8, or the last one an AI holds when a human sits in row 8), whose AI then leaves
local function returnRow()
  for row = 1, 8 do
    if readInt(slotAddress(row)) == -1 and readInt(aiAddress(row)) == 0 then return row end
  end
  for row = 8, 1, -1 do
    if readInt(slotAddress(row)) == -1 then return row end
  end
  return nil
end

local function clearRow(row)
  if readInt(aiAddress(row)) ~= 0 then
    core.writeInteger(aiAddress(row), 0)
    G.unslot(row)
  end
end

local function countSpectators()
  local n = 0
  for row = 1, 8 do
    if readInt(G.spec + row * 4) ~= 0 and readInt(G.gameMode) ~= SKIRMISH then n = n + 1 end
  end
  core.writeInteger(G.specCount, n)
end

local function lobbyChanged()
  G.refresh(G.sync)
  core.writeInteger(G.dirty, 1)
end

-- single player
local function removeHuman()
  local row = readInt(G.self)
  if row < 1 or row > 8 then return "no human in the setup" end
  core.writeInteger(slotAddress(row), -1)
  G.unslot(row)
  core.writeInteger(G.self, 0)
  core.writeInteger(G.ready + row * 4, 1)
  core.writeInteger(specAddress(row), 1)
  lobbyChanged()
  return "player " .. row .. " left the setup"
end

local function addHuman()
  if readInt(G.self) ~= 0 then return "the human is already in the setup" end
  local row = returnRow()
  if row == nil then return "no row to return to" end
  for r = 1, 8 do core.writeInteger(specAddress(r), 0) end
  clearRow(row)
  -- the game's slot search takes the row that already holds the human's id (1)
  core.writeInteger(slotAddress(row), 1)
  G.queue(G.sync, 4)
  -- in single player the command runs at once and marks the human "not ready"; the setup's
  -- start button stays grey until every human is ready. Opening the setup sets everyone ready
  -- right after this command, so do the same.
  core.writeInteger(G.ready + row * 4, 1)
  return "the human joins the setup as player " .. row
end

local function toggle()
  spectating = not spectating
  updatePatches()
  local ok, result = pcall(spectating and removeHuman or addHuman)
  log(INFO, NAME .. ": spectator mode " .. (spectating and "on" or "off") .. " - "
    .. (ok and result or ("failed: " .. tostring(result))))
end

-- multiplayer, host: the row's human leaves the network table (the row is free for an AI)
-- and is remembered in SPEC; HostShareLobbyState tells everyone
local function makeSpectator(row)
  local id = readInt(slotAddress(row))
  core.writeInteger(specAddress(row), id)
  G.specReady[row] = readInt(G.ready + row * 4)
  core.writeInteger(slotAddress(row), -1)
  G.unslot(row)
  core.writeInteger(G.ready + row * 4, 1)
  if id == readInt(G.myId) then core.writeInteger(G.self, 0) end
  countSpectators()
  G.queue(G.sync, 6)
  lobbyChanged()
  return "row " .. row .. " (id " .. id .. ") is a spectator"
end

local function bringBack(row)
  local id = readInt(specAddress(row))
  local target = returnRow()
  if target == nil then return "no row to return to" end
  clearRow(target)
  core.writeInteger(slotAddress(target), id)
  G.putSlot(target)
  core.writeInteger(G.ready + target * 4, G.specReady[row] or 0)
  core.writeInteger(specAddress(row), 0)
  if id == readInt(G.myId) then core.writeInteger(G.self, target) end
  countSpectators()
  G.queue(G.sync, 6)
  lobbyChanged()
  return "spectator of row " .. row .. " (id " .. id .. ") plays again as player " .. target
end

local function rowClicked()
  local row = readInt(G.clicked)
  if row < 1 or row > 8 then return end
  local result
  if not multiplayer() then
    if readInt(specAddress(row)) ~= 0 or row == readInt(G.self) then
      toggle()
    end
    return
  end
  if readInt(specAddress(row)) ~= 0 then
    result = bringBack(row)
  elseif readInt(slotAddress(row)) ~= -1 then
    result = makeSpectator(row)
  end
  if result then log(INFO, NAME .. ": " .. result) end
end

-- every machine, multiplayer game start: the spectators the host sent go back into the
-- network table (their old row, or any free one) so the game keeps them in sync; the
-- spectator's own machine plays as player 0, which is watching
local MAGIC = 0x43455053   -- "SPEC"
local startingSpectators = nil

-- before the launch: who watches, and this machine plays as player 0 when it does
local function gameStarts()
  startingSpectators = nil
  local buffer = readInt(G.buffer)
  if readInt(buffer + 0x76C) ~= MAGIC then
    mpSpectator = false
    updatePatches()
    return
  end
  local me = readInt(G.myId)
  local watching = false
  startingSpectators = {}
  for row = 1, 8 do
    local id = readInt(buffer + 0x770 + (row - 1) * 4)
    startingSpectators[row] = id
    if id ~= 0 and id == me then watching = true end
  end
  mpSpectator = watching
  if watching then core.writeInteger(G.self, 0) end
  updatePatches()
end

-- after the launch (keeps and starting troops are given out): the spectators go back into
-- the network table, in their old row (an AI may play there) or any free one
local function gameLaunched()
  if startingSpectators == nil then return end
  local placed = {}
  for row = 1, 8 do
    local id = startingSpectators[row]
    if id ~= 0 then
      local target = readInt(slotAddress(row)) == -1 and row or nil
      if target == nil then
        for r = 1, 8 do
          if readInt(slotAddress(r)) == -1 then target = r break end
        end
      end
      if target ~= nil then
        core.writeInteger(slotAddress(target), id)
        placed[#placed + 1] = id .. " in network slot " .. target
      else
        log(WARNING, NAME .. ": no network slot left for spectator " .. id)
      end
    end
  end
  startingSpectators = nil
  for r = 0, 8 do core.writeInteger(specAddress(r), 0) end
  core.writeInteger(G.specCount, 0)
  core.writeInteger(G.marker, 0)
  core.writeInteger(G.popup, 0)
  if mpSpectator then core.writeInteger(G.self, 0) end
  log(INFO, NAME .. ": multiplayer start - spectators: " .. (#placed > 0 and table.concat(placed, ", ") or "none")
    .. (mpSpectator and "; this machine watches" or ""))
end

-- the host picked colour `b` for player `a`: the two swap everything, the host tells everyone
-- (HostShareLobbyState carries the shared tables, aiVariation[0] the swap for the rest)
local swapSerial = 0
local function colourChosen()
  local a, b = readInt(G.popup), readInt(G.chosen)
  if a < 1 or a > 8 or b < 1 or b > 8 or a == b then return end
  swapFields(SHARED_FIELDS, a, b)
  swapBytes(G.ready + a * 4, G.ready + b * 4, 4)
  swapBytes(G.spec + a * 4, G.spec + b * 4, 4)
  swapValues(G.positions, 8, a, b, 1)
  swapLocal(a, b)
  core.writeInteger(G.self, findSelf())
  if multiplayer() then
    swapSerial = (swapSerial + 1) % 256
    core.writeInteger(G.marker, (SWAP_MARK << 16) | (swapSerial << 8) | (a << 4) | b)
    G.queue(G.sync, 6)
  end
  lobbyChanged()
  log(INFO, NAME .. ": player " .. a .. " and player " .. b .. " swapped colours")
end

-- a multiplayer client received the host's lobby update: do the host's colour swap to this
-- machine's own data too, then find this machine's row again (0 = spectator)
local lastSwap = -1
local function shareReceived()
  if readInt(G.host) ~= 0 or not multiplayer() then return end
  local marker = readInt(G.marker)
  if (marker >> 16) & 0xFFFF == SWAP_MARK then
    local serial = (marker >> 8) & 0xFF
    if serial ~= lastSwap then
      lastSwap = serial
      swapLocal((marker >> 4) & 0xF, marker & 0xF)
      log(INFO, NAME .. ": the host swapped player " .. ((marker >> 4) & 0xF) .. " and " .. (marker & 0xF))
    end
  end
  core.writeInteger(G.self, findSelf())
end

---------------------------------------------------------------------------------------
-- Enable
---------------------------------------------------------------------------------------

function M:enable(config)
  config = config or {}
  local keyName = KEYS[config.key or "S"] and (config.key or "S") or "S"
  local key = KEYS[keyName]

  local found = {}
  for name in pairs(AOB) do
    found[name] = scan(name)
    if found[name] == nil then
      log(WARNING, NAME .. ": " .. name .. " not found - is UCP2's Spectator mode on? Nothing is changed")
      return
    end
  end

  local start, lobby, nameBox = found.start, found.lobby, found.nameBox
  local getSlot = callTarget(start + START.getSlot)
  local checks = {
    { getSlot + 6, { 0x8D, 0xB9 }, "the slot search" },
    { start + START.skipTo, { 0x6A, 0x34 }, "the slot assignment" },
    { start + START.queue, { 0xE8 }, "the slot assignment" },
    { start + START.refresh, { 0xE8 }, "the slot assignment" },
    { lobby + 0x1E, { 0x8B, 0x35 }, "the description renderer" },
    { lobby + 0x25, { 0x8B, 0x3D }, "the description renderer" },
    { nameBox + 0x23, { 0xB9 }, "the Save dialog's name box" },
    { nameBox + 0x69, { 0xE8 }, "the Save dialog's name box" },
    { found.menuItem + 0x19, { 0xB9 }, "the menu mouse test" },
    { found.menuItem + 0x1E, { 0xE8 }, "the menu mouse test" },
    { found.help + 14, { 0xE8 }, "the help line" },
    { found.startCmd + 0xB5, { 0x6A, 0x00, 0x6A, 0x00, 0x68, 0xD0, 0x07, 0x00, 0x00 }, "the start game command" },
    { found.startCmd + 0x16D, { 0x6A, 0x00, 0xE8 }, "the start game command" },
    { found.shareCmd + 0x165, { 0xB9 }, "the lobby sharing" },
    { found.shareCmd + 0x16A, { 0xE8 }, "the lobby sharing" },
    { found.setValid + 0x11B, { 0x83, 0xFF, 0x02, 0x5F, 0x5E }, "the player count check" },
    { found.shield + 0x29, { 0x8D, 0x86 }, "the shield drawing" },
    { found.lobby + 0x64, { 0xB9 }, "the description box darkening" },
    { found.lobby + 0x69, { 0xE8 }, "the description box darkening" },
    { found.shield + 0x30, { 0x6A }, "the shield drawing" },
    { found.shield + 0x32, { 0xB9 }, "the shield drawing" },
    { found.shield + 0x37, { 0xE8 }, "the shield drawing" },
  }
  for _, c in ipairs(checks) do
    if not matches(c[1], c[2]) then
      log(WARNING, NAME .. ": " .. c[3] .. " is not the one this module knows; nothing is changed")
      return
    end
  end

  G.gameMode = core.readInteger(start + START.gameMode)
  G.sync = core.readInteger(start + START.sync)
  G.slotTable = G.sync + core.readInteger(getSlot + 8) - 4
  G.ready = core.readInteger(start + START.ready)
  G.dirty = core.readInteger(start + START.dirty)
  G.queue = core.exposeCode(callTarget(start + START.queue), 2, 1)
  G.refresh = core.exposeCode(callTarget(start + START.refresh), 1, 1)
  G.unslot = core.exposeCode(found.unslot, 1, 0)
  G.aiTable = core.readInteger(found.aiRemove + 3)
  G.self = core.readInteger(found.reset + 2)
  G.state = core.allocate(4, true)
  G.myId = G.sync + 0x6A4          -- DPLAYX_PlayerHandle: this machine's id in the network table
  G.host = G.sync + 0x790          -- 1 on the host (and in single player)
  G.spec = core.allocate(9 * 4, true)
  G.specReady = {}
  G.clicked = core.allocate(4, true)
  G.buffer = core.allocate(4, true)
  G.putSlot = core.exposeCode(found.putSlot, 1, 0)
  G.darkenBox = callTarget(found.lobby + 0x69)   -- darkenBox(this pencil; l, t, r, b, level)
  G.round = core.readInteger(found.roundRead + 3)   -- round table: the player shown in each lobby row
  G.highShift = G.round - G.sync - 0x109E44
  if G.highShift ~= 0 and G.highShift ~= 0x5C490 then
    log(WARNING, string.format("%s: unknown sync layout (shift 0x%X); nothing is changed", NAME, G.highShift))
    return
  end
  G.positions = G.sync + field(0x109E68)   -- keep positions: player number - 1 per keep
  G.marker = G.sync + 0x738         -- aiVariation[0]: carries a colour swap to the clients
  G.blockBase = core.readInteger(start + 0x82)   -- lobby lord pictures, 0x2100 per player
  G.blockSize = core.readInteger(start + 0xB0)
  G.specCount = core.allocate(4, true)
  G.popup = core.allocate(4, true)
  G.chosen = core.allocate(4, true)
  local selfSlot = core.readInteger(found.reset + 8)

  -- picture drawing
  local drawColourBox = callTarget(nameBox + 0x69)
  local blend = found.blend
  local v = {
    PENCIL = core.readInteger(nameBox + 0x24),
    SETUP_SURFACE = callTarget(drawColourBox + 0x03),
    SETUP_PENCIL = callTarget(drawColourBox + 0x23),
    MOUSE = core.readInteger(found.menuItem + 0x1A),
    IS_INSIDE = callTarget(found.menuItem + 0x1E),
    PIXEL_FORMAT = core.readInteger(found.pixelFormat + 2),
    BLEND_READY = core.readInteger(blend + 3),
    BUILD_BLEND = callTarget(blend + 0x0A),
    BLEND_TABLES = core.readInteger(blend + 0x24),
    SCRATCH = core.allocate(64, true),
  }
  if core.readInteger(blend + 0x15) ~= v.BLEND_TABLES + 32 * 0x200 then
    log(WARNING, NAME .. ": the game's blend tables are not the ones this module knows; nothing is changed")
    return
  end
  v.BLIT = assemble(templates.blit, v)
  v.DRAW_BUTTON = assemble(templates.drawButton, v)

  local images, hovers = core.allocate(8, true), core.allocate(8, true)
  local width, height
  for index, spec in ipairs({ { "spectate_off", { 20, 16, 10 } }, { "spectate_on", { 90, 60, 20 } } }) do
    local w, h, pixels = loadPicture(spec[1], spec[2])
    if index == 1 then
      width, height = w, h
    elseif w ~= width or h ~= height then
      log(WARNING, NAME .. ": images/spectate_on.png is not the size of spectate_off.png")
    end
    core.writeInteger(images + (index - 1) * 4, storePicture(w, h, pixels))
    core.writeInteger(hovers + (index - 1) * 4, storePicture(w, h, lighten(pixels)))
  end
  local rect = core.allocate(16, true)
  core.writeInteger(rect + 8, width)
  core.writeInteger(rect + 12, height)
  local rowImages, rowHovers = core.allocate(8, true), core.allocate(8, true)
  local rowWidth, rowHeight
  for index, spec in ipairs({ { "row_off", { 20, 16, 10 } }, { "row_on", { 90, 60, 20 } } }) do
    local w, h, pixels = loadPicture(spec[1], spec[2])
    if index == 1 then rowWidth, rowHeight = w, h end
    core.writeInteger(rowImages + (index - 1) * 4, storePicture(w, h, pixels))
    core.writeInteger(rowHovers + (index - 1) * 4, storePicture(w, h, lighten(pixels)))
  end
  local rowRect = core.allocate(16, true)
  core.writeInteger(rowRect + 8, rowWidth)
  core.writeInteger(rowRect + 12, rowHeight)

  -- the five spectator patches, as UCP2 writes them
  local resetHook = assemble(templates.reset, {
    SELF = G.self, SELF_SLOT = selfSlot, RESUME = found.reset + 12,
  })
  local jump = core.itob(core.getRelativeAddress(found.reset, resetHook, -5))
  addPatch("sp", found.reset, { 0xE9, jump[1], jump[2], jump[3], jump[4], 0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90 })
  addPatch("sp", start, { 0xE9, 0x09, 0x01, 0x00, 0x00, 0x90 })
  local loadSelf = bytesAt(found.load + 5, 4)
  addPatch("sp", found.load, { 0x90, 0x90, 0x90, 0x89, 0x1D, loadSelf[1], loadSelf[2], loadSelf[3], loadSelf[4], 0x89, 0x3C })
  addPatch("view", found.face, { 0xB9, 0xD3, 0x13, 0x00, 0x00, 0x90 })
  addPatch("view", found.assassin, { 0xEB })

  -- the button and the hotkey, while the skirmish setup draws its map description
  local pad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  core.detourCode(function(registers)
    local ok, err = pcall(toggle)
    if not ok then log(ERROR, NAME .. ": " .. tostring(err)) end
    return registers
  end, pad, 5)
  v.GAME_MODE, v.SKIRMISH, v.GUARD = G.gameMode, SKIRMISH, core.readInteger(found.guard + 32)
  v.ITEM_X, v.ITEM_Y = core.readInteger(lobby + 0x27), core.readInteger(lobby + 0x20)
  -- core.assemble writes values as 64-bit hex, so no negatives: subtract the left offset
  v.BUTTON_LEFT, v.BUTTON_DOWN, v.RECT = -BUTTON_DX, BUTTON_DY, rect
  v.STATE, v.IMAGES, v.HOVERS = G.state, images, hovers
  v.KEY, v.KEY_STATE = key, core.readInteger(found.keyState + 4)
  v.PREVIOUS, v.PAD = core.allocate(4, true), pad
  v.ORIGINAL_CALL, v.RESUME = callTarget(lobby + 3), lobby + 8
  -- the help line while hovering; TIP_ON is set once the text is in the game's strings
  local tipOn = core.allocate(4, true)
  v.TIP_ON, v.TIP_GROUP, v.TIP_ENTRY = tipOn, TIP_GROUP, TIP_ENTRY
  v.HELP, v.QUEUE_HELP = core.readInteger(found.help + 10), callTarget(found.help + 14)
  local rowPad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  core.detourCode(function(registers)
    local ok, err = pcall(rowClicked)
    if not ok then log(ERROR, NAME .. ": " .. tostring(err)) end
    return registers
  end, rowPad, 5)
  v.HOST, v.FULL_ID, v.SPEC, v.CLICKED, v.ROW_PAD = G.host, G.slotTable, G.spec, G.clicked, rowPad
  v.FRESH, v.ROW_RECT, v.ROW_IMAGES, v.ROW_HOVERS = core.allocate(4, true), rowRect, rowImages, rowHovers
  v.ROW_LEFT, v.ROW_UP, v.ROW_STEP = ROW_LEFT, ROW_UP, ROW_STEP
  local colourPad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  core.detourCode(function(registers)
    local ok, err = pcall(colourChosen)
    if not ok then log(ERROR, NAME .. ": " .. tostring(err)) end
    return registers
  end, colourPad, 5)
  local shield = found.shield
  v.POPUP, v.CHOSEN, v.COLOUR_PAD, v.AI, v.ROUND = G.popup, G.chosen, colourPad, G.aiTable, G.round
  v.FADE, v.SHIELD_PICTURE = core.readInteger(shield + 1), core.readInteger(shield + 0x2B)
  v.SHIELD_GM = core.readByte(shield + 0x31) & 0xFF
  v.DRAW_THIS, v.DRAW_IMAGE = core.readInteger(shield + 0x33), callTarget(shield + 0x37)
  v.SHIELD_LEFT, v.SHIELD_UP, v.SHIELD_SIZE = SHIELD_LEFT, SHIELD_UP, SHIELD_SIZE
  v.BASE, v.SWALLOW, v.POPUP_ROW = core.allocate(8, true), core.allocate(4, true), core.allocate(4, true)
  v.DARKENED = core.allocate(4, true)
  v.COLOUR_RECTS, v.PICK_STEP, v.LEFT_CLICK = core.allocate(9 * 16, true), PICK_STEP, LEFT_CLICK

  -- the setup's item table: the one item whose renderer is the description renderer (the menu
  -- keeps a pointer to this static table, so changes to it count)
  -- walked with plain reads over the exe's static data only (an AOB scan over all memory hung
  -- the game in 1.0.6)
  local table_ = nil
  for address = MENU_DATA_FROM, MENU_DATA_TO - 4, 4 do
    if core.readInteger(address) == lobby then
      table_ = address - 0x1C - DESCRIPTION_ITEM * ITEM
      break
    end
  end
  local late = found.late
  local lastRow = table_ ~= nil and table_ + LAST_ROW_ITEM * ITEM or 0
  local pickerReady = table_ ~= nil
    and readInt(table_) == 0
    and readInt(table_ + ROWS_ITEM * ITEM + 0x1C) == late
    and (readInt(lastRow + 0x1C) == 0 or readInt(lastRow + 0x1C) == late)
  if pickerReady then
    v.DRAWN = core.allocate(4, true)
    v.BACKDROP_MARGIN = BACKDROP_MARGIN
    -- the box behind the picker: images/picker_back.png (black, 80% see-through)
    local backW, backH, backPixels = loadPicture("picker_back", { 0, 0, 0 })
    v.BACKDROP = storePicture(backW, backH, backPixels)
    local function pad(fn)
      local address = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
      core.detourCode(function(registers)
        local ok, err = pcall(fn)
        if not ok then log(ERROR, NAME .. ": " .. tostring(err)) end
        return registers
      end, address, 5)
      return address
    end
    -- what the picker does, in ucp3.log (only on clicks, never per frame)
    v.OPEN_PAD = pad(function()
      log(INFO, string.format("%s: colour picker opened for player %d (row %d)", NAME,
        readInt(G.popup), readInt(v.POPUP_ROW)))
    end)
    v.DRAWN_PAD = pad(function()
      log(INFO, string.format("%s: colour picker drawn, first shield at %d,%d", NAME,
        readInt(v.COLOUR_RECTS + 16), readInt(v.COLOUR_RECTS + 20)))
    end)
    v.CLOSE_PAD = pad(function()
      log(INFO, NAME .. ": colour picker closed without a colour")
    end)
    v.ORIGINAL_ACTION = readInt(table_ + 0x14)
    local action = assemble(templates.action, v)
    core.writeInteger(table_ + 0x14, action)
    v.ORIGINAL_LATE, v.RESUME_LATE = callTarget(late), late + 5
    local lateHook = assemble(templates.late:gsub("RESUME", "RESUME_LATE"), v)
    local toLate = core.itob(core.getRelativeAddress(late, lateHook, -5))
    core.writeCode(late, { 0xE9, toLate[1], toLate[2], toLate[3], toLate[4] })
    log(INFO, string.format("%s: colour picker ready (setup items at 0x%X)", NAME, table_))
  else
    log(WARNING, NAME .. ": the setup's item table is not the one this module knows; no colour picker")
  end
  -- every left click of the host in the setup, in ucp3.log (to place the shields right)
  local clickPad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  core.detourCode(function(registers)
    pcall(function()
      log(INFO, string.format("%s: click at %d,%d (description item at %d,%d; shield column x %d)", NAME,
        readInt(v.MOUSE + 0x10), readInt(v.MOUSE + 0x14), readInt(v.BASE), readInt(v.BASE + 4),
        readInt(v.BASE) - SHIELD_LEFT))
    end)
    return registers
  end, clickPad, 5)
  v.CLICK_PAD = clickPad
  -- without the picker the lobby code still needs these two
  v.DRAWN = v.DRAWN or core.allocate(4, true)
  v.OPEN_PAD = v.OPEN_PAD or core.allocateCode({ 0xC3 })
  local hook = assemble(templates.lobby, v)
  local toHook = core.itob(core.getRelativeAddress(lobby, hook, -5))
  core.writeCode(lobby, { 0xE9, toHook[1], toHook[2], toHook[3], toHook[4], 0x90, 0x90, 0x90 })

  -- multiplayer: clients find their own row in every lobby update from the host
  local share = found.shareCmd + 0x165
  local sharePad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  core.detourCode(function(registers)
    local ok, err = pcall(shareReceived)
    if not ok then log(ERROR, NAME .. ": " .. tostring(err)) end
    return registers
  end, sharePad, 5)
  local shareHook = assemble(templates.share, {
    SHARE_PAD = sharePad, SYNC = core.readInteger(share + 1), REFRESH = callTarget(share + 5), RESUME = share + 10,
  })
  local toShare = core.itob(core.getRelativeAddress(share, shareHook, -5))
  core.writeCode(share, { 0xE9, toShare[1], toShare[2], toShare[3], toShare[4], 0x90, 0x90, 0x90, 0x90, 0x90 })

  -- multiplayer: the spectators travel in the start game command
  local send = found.startCmd + 0xB5
  local sendHook = assemble(templates.startSend, {
    GAME_MODE = G.gameMode, SKIRMISH = SKIRMISH, MAGIC = MAGIC, SPEC = G.spec, RESUME = send + 9,
  })
  local toSend = core.itob(core.getRelativeAddress(send, sendHook, -5))
  core.writeCode(send, { 0xE9, toSend[1], toSend[2], toSend[3], toSend[4], 0x90, 0x90, 0x90, 0x90 })
  local receive = found.startCmd + 0x16D
  local startPad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  core.detourCode(function(registers)
    local ok, err = pcall(gameStarts)
    if not ok then log(ERROR, NAME .. ": " .. tostring(err)) end
    return registers
  end, startPad, 5)
  local afterPad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  core.detourCode(function(registers)
    local ok, err = pcall(gameLaunched)
    if not ok then log(ERROR, NAME .. ": " .. tostring(err)) end
    return registers
  end, afterPad, 5)
  local receiveHook = assemble(templates.startReceive, {
    GAME_MODE = G.gameMode, SKIRMISH = SKIRMISH, BUFFER = G.buffer, START_PAD = startPad, AFTER_PAD = afterPad,
    LOAD_GAME = callTarget(receive + 2), RESUME = receive + 7,
  })
  local toReceive = core.itob(core.getRelativeAddress(receive, receiveHook, -5))
  core.writeCode(receive, { 0xE9, toReceive[1], toReceive[2], toReceive[3], toReceive[4], 0x90, 0x90 })

  -- at least two players: in multiplayer the spectators count
  local setValid = found.setValid + 0x11B
  local validHook = assemble(templates.setValid, { SPEC_COUNT = G.specCount, RESUME = setValid + 5 })
  local toValid = core.itob(core.getRelativeAddress(setValid, validHook, -5))
  core.writeCode(setValid, { 0xE9, toValid[1], toValid[2], toValid[3], toValid[4] })

  -- isAIPlayer: a row is an AI when it has an AI, even when a spectator's network id shares
  -- the row (in vanilla the two never meet, so nothing else changes)
  core.writeCode(found.isAI, {
    0x8B, 0x44, 0x24, 0x04,                          -- mov eax, [esp+4]
    0x33, 0xD2,                                      -- xor edx, edx
    0x39, 0x94, 0x81, 0x14, 0x07, 0x00, 0x00,        -- cmp [ecx+eax*4+0x714], edx
    0x0F, 0x95, 0xC2,                                -- setne dl
    0x8B, 0xC2,                                      -- mov eax, edx
    0xC2, 0x04, 0x00,                                -- ret 4
  })

  -- cr.tex is loaded at afterInit; only then can textResourceModifier take the text
  hooks.registerHookCallback("afterInit", function()
    local texts = modules ~= nil and modules.textResourceModifier or nil
    local ok, accepted = false, nil
    if texts ~= nil and texts.SetText ~= nil then
      ok, accepted = pcall(function() return texts:SetText(TIP_GROUP, TIP_ENTRY, TIP_TEXT) end)
    end
    if ok and accepted ~= false then
      core.writeInteger(tipOn, 1)
    else
      log(WARNING, NAME .. ": the button's help text could not be added (textResourceModifier: "
        .. tostring(accepted) .. "); the button works without it")
    end
  end)

  if config.start_on then
    spectating = true
    updatePatches()
  end
  log(INFO, NAME .. ": ready - click the eye or press " .. keyName .. " in the skirmish setup; spectator mode "
    .. (spectating and "on" or "off"))
end

function M:disable() end

return M
