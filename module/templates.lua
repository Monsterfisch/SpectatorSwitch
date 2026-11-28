-- Assembly for Spectator Switch. blit and drawButton are Smarter Recruits' picture drawing.
local templates = {}

-- blit(image, x, y), cdecl: copies a picture onto the screen through the game's pencil
-- (which clips it). image: +0 width, +4 height, +8 RGB565 pixels, +0xC RGB555 pixels,
-- +0x10 one alpha byte per pixel: 0 = see-through, 255 = opaque. Pixels in between are
-- mixed with the screen per channel (mix): a pixel of level L (alpha / 8, rounded, 1..31) is
-- (picture * L + screen * (32 - L)) / 32 in red, green and blue. (The game's blend tables, which
-- this used before, are empty in the setup screen - every such pixel came out black.)
-- SCRATCH +20: L, +24: 32 - L, +44: red mask, +48: green mask (by pixel format).
templates.blit = [[
push ebp
push ebx
push esi
push edi
cmp word [BLEND_READY],0
jne blend_ready
call BUILD_BLEND
blend_ready:
mov ecx,PENCIL
call SETUP_SURFACE
mov esi,[esp+0x14]
mov eax,[esp+0x18]
mov edx,[esp+0x1C]
mov ecx,[esi+4]
lea ecx,[edx+ecx-1]
mov ebx,[esi]
lea ebx,[eax+ebx-1]
push 0
push ecx
push ebx
push edx
push eax
mov ecx,PENCIL
call SETUP_PENCIL
test eax,eax
je finished
mov eax,[PENCIL+0x30]
mov edx,[PENCIL+0x38]
cmp eax,edx
jle x_sorted
xchg eax,edx
x_sorted:
mov [SCRATCH],eax
mov [SCRATCH+4],edx
mov eax,[PENCIL+0x34]
mov edx,[PENCIL+0x3C]
cmp eax,edx
jle y_sorted
xchg eax,edx
y_sorted:
mov [SCRATCH+8],eax
mov [SCRATCH+12],edx
mov ebp,[esi+8]
mov dword [SCRATCH+44],0xF800
mov dword [SCRATCH+48],0x07E0
cmp dword [PIXEL_FORMAT],0x565
je format_known
mov ebp,[esi+0xC]
mov dword [SCRATCH+44],0x7C00
mov dword [SCRATCH+48],0x03E0
format_known:
mov ebx,[SCRATCH+8]
next_row:
cmp ebx,[SCRATCH+12]
jg finished
mov edi,ebx
imul edi,[PENCIL+8]
add edi,[PENCIL+4]
mov eax,ebx
sub eax,[esp+0x1C]
imul eax,[esi]
sub eax,[esp+0x18]
mov [SCRATCH+16],eax
mov ecx,[SCRATCH]
next_pixel:
cmp ecx,[SCRATCH+4]
jg row_done
mov eax,[SCRATCH+16]
add eax,ecx
mov edx,[esi+0x10]
movzx edx,byte [edx+eax]
test edx,edx
je skip_pixel
add edx,4
shr edx,3
test edx,edx
je skip_pixel
cmp edx,32
jae opaque
mov [SCRATCH+20],edx
neg edx
add edx,32
mov [SCRATCH+24],edx
movzx eax,word [ebp+eax*2]
movzx edx,word [edi+ecx*2]
call mix
mov [edi+ecx*2],ax
jmp skip_pixel
opaque:
movzx edx,word [ebp+eax*2]
mov [edi+ecx*2],dx
skip_pixel:
inc ecx
jmp next_pixel
row_done:
inc ebx
jmp next_row
finished:
pop edi
pop esi
pop ebx
pop ebp
ret
mix:
push ebx
push esi
push edi
mov esi,eax
mov edi,edx
mov ebx,esi
and ebx,0x1F
imul ebx,[SCRATCH+20]
mov edx,edi
and edx,0x1F
imul edx,[SCRATCH+24]
add ebx,edx
shr ebx,5
and ebx,0x1F
mov eax,ebx
mov ebx,esi
and ebx,[SCRATCH+48]
imul ebx,[SCRATCH+20]
mov edx,edi
and edx,[SCRATCH+48]
imul edx,[SCRATCH+24]
add ebx,edx
shr ebx,5
and ebx,[SCRATCH+48]
or eax,ebx
mov ebx,esi
and ebx,[SCRATCH+44]
imul ebx,[SCRATCH+20]
mov edx,edi
and edx,[SCRATCH+44]
imul edx,[SCRATCH+24]
add ebx,edx
shr ebx,5
and ebx,[SCRATCH+44]
or eax,ebx
pop edi
pop esi
pop ebx
ret
]]

-- drawButton(rect, image, hoverImage), cdecl: draws the hover picture while the mouse is
-- over the rect (x, y, w, h), the normal one otherwise.
templates.drawButton = [[
push esi
mov esi,[esp+8]
push dword [esi+12]
push dword [esi+8]
push dword [esi+4]
push dword [esi]
mov ecx,MOUSE
call IS_INSIDE
mov ecx,[esp+0xC]
test eax,eax
je chosen
mov ecx,[esp+0x10]
chosen:
push dword [esi+4]
push dword [esi]
push ecx
call BLIT
add esp,12
pop esi
ret
]]

-- Front of the skirmish / multiplayer setup's map description renderer (cdecl, runs every
-- frame on that screen only, game mode SKIRMISH, 1 or 2), with no dialog open:
--  * one fresh left click per press (own GetAsyncKeyState edge, so the game's click flag is
--    not needed), kept in FRESH and used by at most one button;
--  * single player: the big Spectate button below the description box (RECT from the item's
--    x / y), its help line while hovered, the hotkey; a key press or click calls PAD;
--  * multiplayer host only (single player has the big button): a small eye under the player list for every row that
--    holds a human (FULL_ID[row] != -1) or a spectator (SPEC[row] != 0), lit for spectators,
--    with the same help line; a click stores the row in CLICKED and calls ROW_PAD;
--  * host only: a click on a row's shield (x - SHIELD_LEFT, rows 20 apart, the row's player
--    from the round table ROUND) opens the colour picker for that player (POPUP, POPUP_ROW);
--    templates.late draws it, templates.action takes its clicks.
-- BASE keeps the item's x / y for templates.late (which runs for another item).
-- The help line is queued the way the menu engine does for its own buttons (kind 0x0D = a
-- cr.tex text, duration -1 = this frame, re-queued every frame, gone when the mouse leaves).
-- Then the renderer's own first two instructions.
templates.lobby = [[
pushad
mov eax,[GAME_MODE]
cmp eax,SKIRMISH
je mode_ok
cmp eax,1
je mode_ok
cmp eax,2
jne done
mode_ok:
cmp dword [GUARD],-1
jne done
push 1
call dword [KEY_STATE]
xor ecx,ecx
test eax,0x8000
setnz cl
movzx edx,byte [PREVIOUS+1]
mov byte [PREVIOUS+1],cl
xor ebx,ebx
test ecx,ecx
jz click_known
test edx,edx
jnz click_known
inc ebx
click_known:
cmp dword [SWALLOW],0
je click_kept
mov dword [SWALLOW],0
xor ebx,ebx
click_kept:
mov [FRESH],ebx
mov dword [DARKENED],0
mov eax,[ITEM_X]
mov [BASE],eax
mov eax,[ITEM_Y]
mov [BASE+4],eax
cmp dword [GAME_MODE],SKIRMISH
jne rows
mov eax,[ITEM_X]
sub eax,BUTTON_LEFT
mov [RECT],eax
mov eax,[ITEM_Y]
add eax,BUTTON_DOWN
mov [RECT+4],eax
mov eax,[STATE]
push dword [HOVERS+eax*4]
push dword [IMAGES+eax*4]
push RECT
call DRAW_BUTTON
add esp,12
push dword [RECT+12]
push dword [RECT+8]
push dword [RECT+4]
push dword [RECT]
mov ecx,MOUSE
call IS_INSIDE
test eax,eax
jz big_key
call queue_tip
cmp dword [FRESH],0
je big_key
mov dword [FRESH],0
call PAD
jmp rows
big_key:
push KEY
call dword [KEY_STATE]
xor ecx,ecx
test eax,0x8000
setnz cl
movzx edx,byte [PREVIOUS]
mov byte [PREVIOUS],cl
test ecx,ecx
jz rows
test edx,edx
jnz rows
call PAD
rows:
cmp dword [HOST],0
je done
no_popup:
cmp dword [FRESH],0
je click_logged
call CLICK_PAD
click_logged:
mov esi,1
shield_loop:
movzx eax,byte [ROUND+esi]
cmp eax,1
jl shield_next
cmp eax,8
jg shield_next
cmp dword [FULL_ID+eax*4],-1
jne shield_shown
cmp dword [AI+eax*4],0
je shield_next
shield_shown:
cmp dword [FRESH],0
je shield_next
mov edi,eax
mov eax,[ITEM_X]
sub eax,SHIELD_LEFT
mov edx,esi
dec edx
imul edx,edx,20
mov ecx,[ITEM_Y]
sub ecx,SHIELD_UP
add ecx,edx
push 18
push 20
push ecx
push eax
mov ecx,MOUSE
call IS_INSIDE
test eax,eax
jz shield_next
mov dword [FRESH],0
mov [POPUP],edi
mov [POPUP_ROW],esi
mov dword [DRAWN],0
call OPEN_PAD
jmp done
shield_next:
inc esi
cmp esi,8
jle shield_loop
eyes:
cmp dword [GAME_MODE],SKIRMISH
je done
mov esi,1
row_loop:
cmp dword [FULL_ID+esi*4],-1
jne row_visible
cmp dword [SPEC+esi*4],0
je row_next
row_visible:
mov eax,[ITEM_X]
sub eax,ROW_LEFT
mov edx,esi
dec edx
imul edx,edx,ROW_STEP
add eax,edx
mov [ROW_RECT],eax
mov eax,[ITEM_Y]
sub eax,ROW_UP
mov [ROW_RECT+4],eax
xor eax,eax
cmp dword [SPEC+esi*4],0
setne al
push dword [ROW_HOVERS+eax*4]
push dword [ROW_IMAGES+eax*4]
push ROW_RECT
call DRAW_BUTTON
add esp,12
push dword [ROW_RECT+12]
push dword [ROW_RECT+8]
push dword [ROW_RECT+4]
push dword [ROW_RECT]
mov ecx,MOUSE
call IS_INSIDE
test eax,eax
jz row_next
call queue_tip
cmp dword [FRESH],0
je row_next
mov dword [FRESH],0
mov [CLICKED],esi
call ROW_PAD
row_next:
inc esi
cmp esi,8
jle row_loop
done:
popad
sub esp,8
call ORIGINAL_CALL
jmp RESUME
queue_tip:
cmp dword [TIP_ON],0
je tip_off
push 0xFFFFFFFF
push 0x32
push 0
push TIP_ENTRY
push TIP_GROUP
push 0x0D
mov ecx,HELP
call QUEUE_HELP
tip_off:
ret
]]

-- HostShareLobbyState, receiving side, where it calls the lobby refresh (10 bytes: mov ecx,
-- sync / call refresh). Lua (SHARE_PAD) follows the host's colour swaps in this machine's own
-- per-player data and finds this machine's row again (0 when it is a spectator).
templates.share = [[
call SHARE_PAD
mov ecx,SYNC
call REFRESH
jmp RESUME
]]

-- Start game command, sending side (host), before the 2000-byte buffer is sent (9 bytes:
-- push 0 / push 0 / push 0x7D0). The buffer is at esp; the map name uses its first 1000
-- bytes. In multiplayer the spectators ride along at +0x76C: MAGIC, then the network id of
-- the spectator of each row 1..8 (0 = none).
templates.startSend = [[
cmp dword [GAME_MODE],SKIRMISH
je send_on
mov dword [esp+0x76C],MAGIC
push esi
push edi
push ecx
lea edi,[esp+0x77C]
mov esi,SPEC+4
mov ecx,8
cld
rep movsd
pop ecx
pop edi
pop esi
send_on:
push 0
push 0
push 0x7D0
jmp RESUME
]]

-- Start game command, receiving side (every machine), around the map load (7 bytes:
-- push 0 / call LaunchSkirmishGame). In multiplayer: before, lua (START_PAD) reads the
-- spectators from the buffer (esp) and makes this machine player 0 when it is one of them;
-- after (AFTER_PAD), when the launch has given every player in the network table a keep and
-- starting troops, the spectators go back into that table so the game keeps them in sync.
templates.startReceive = [[
cmp dword [GAME_MODE],SKIRMISH
je receive_plain
mov [BUFFER],esp
call START_PAD
push 0
call LOAD_GAME
call AFTER_PAD
jmp RESUME
receive_plain:
push 0
call LOAD_GAME
jmp RESUME
]]

-- checkPlayerSetValid, where it asks for at least two players (5 bytes: cmp edi, 2 / pop edi /
-- pop esi). In multiplayer it only counts humans in the network table, so the host's
-- spectators are added back (SPEC_COUNT).
templates.setValid = [[
add edi,[SPEC_COUNT]
cmp edi,2
pop edi
pop esi
jmp RESUME
]]

-- The player rows' renderer (prologue: call 5 bytes; cdecl, param = the item: 1..8 the row's
-- shield and lord name, 0x0B..0x12 its player name). While the picker is open: the clicked row's
-- own items are not drawn (the game draws text after pictures, so the names would cover the
-- picker), its shield is drawn here instead, then - once a frame (DARKENED, cleared by the lobby
-- hook) - the picture images/picker_back.png (BACKDROP) behind the picker, then the picker - the 8 shields (game picture SHIELD_PICTURE + colour, drawn by
-- the game's DRAW_IMAGE) in a line right of the clicked row's shield, over the names. Their
-- rectangles go to COLOUR_RECTS (16 bytes per colour) for templates.action.
templates.late = [[
pushad
cmp dword [POPUP],0
je late_done
cmp dword [GUARD],-1
jne late_done
mov ebx,[BASE+4]
sub ebx,SHIELD_UP
mov edx,[POPUP_ROW]
dec edx
imul edx,edx,20
add ebx,edx
mov eax,[BASE]
sub eax,SHIELD_LEFT
push dword [FADE]
push ebx
push eax
mov eax,[POPUP]
add eax,SHIELD_PICTURE
push eax
push SHIELD_GM
mov ecx,DRAW_THIS
call DRAW_IMAGE
cmp dword [DARKENED],0
jne backdrop_done
mov dword [DARKENED],1
lea eax,[ebx-BACKDROP_MARGIN]
push eax
mov eax,[BASE]
sub eax,SHIELD_LEFT
add eax,PICK_STEP-BACKDROP_MARGIN
push eax
push BACKDROP
call BLIT
add esp,12
backdrop_done:
mov esi,1
late_loop:
mov ebx,esi
shl ebx,4
add ebx,COLOUR_RECTS
mov eax,[BASE]
sub eax,SHIELD_LEFT
mov edx,esi
imul edx,edx,PICK_STEP
add eax,edx
mov [ebx],eax
mov eax,[BASE+4]
sub eax,SHIELD_UP
mov edx,[POPUP_ROW]
dec edx
imul edx,edx,20
add eax,edx
mov [ebx+4],eax
mov dword [ebx+8],SHIELD_SIZE
mov dword [ebx+12],SHIELD_SIZE
push dword [FADE]
push dword [ebx+4]
push dword [ebx]
lea eax,[esi+SHIELD_PICTURE]
push eax
push SHIELD_GM
mov ecx,DRAW_THIS
call DRAW_IMAGE
inc esi
cmp esi,8
jle late_loop
cmp dword [DRAWN],0
jne late_done
mov dword [DRAWN],1
call DRAWN_PAD
late_done:
cmp dword [POPUP],0
je late_original
mov eax,[esp+0x24]
mov edx,[POPUP_ROW]
cmp eax,edx
je late_skip
add edx,0x0A
cmp eax,edx
je late_skip
late_original:
popad
call ORIGINAL_LATE
jmp RESUME
late_skip:
popad
ret
]]

-- The setup's first item, run every frame before any other in the click pass (its own action
-- is ORIGINAL_ACTION, cdecl, one parameter). While the colour picker is open, a left click
-- belongs to it: on a shield it stores the colour in CHOSEN and calls COLOUR_PAD; in the
-- rows' shield column it is left to the lobby hook (same row: stays open, other row: the
-- picker moves there); anywhere else it only closes the picker. Either way the click is taken from the mouse, so the row
-- buttons under the picker do not react, and SWALLOW tells the lobby hook it was used.
templates.action = [[
pushad
cmp dword [POPUP],0
je action_done
cmp dword [MOUSE+LEFT_CLICK],0
je action_done
mov eax,[BASE+4]
sub eax,SHIELD_UP
mov ecx,[BASE]
sub ecx,SHIELD_LEFT
push 160
push 20
push eax
push ecx
mov ecx,MOUSE
call IS_INSIDE
test eax,eax
jnz action_done
mov esi,1
pick_loop:
mov ebx,esi
shl ebx,4
add ebx,COLOUR_RECTS
push dword [ebx+12]
push dword [ebx+8]
push dword [ebx+4]
push dword [ebx]
mov ecx,MOUSE
call IS_INSIDE
test eax,eax
jz pick_next
mov [CHOSEN],esi
call COLOUR_PAD
jmp picked
pick_next:
inc esi
cmp esi,8
jle pick_loop
mov dword [CHOSEN],0
call CLOSE_PAD
picked:
mov dword [POPUP],0
mov dword [MOUSE+LEFT_CLICK],0
mov dword [SWALLOW],1
action_done:
popad
jmp ORIGINAL_ACTION
]]

templates.reset = [[
xor eax,eax
mov dword [SELF],eax
dec eax
mov dword [SELF_SLOT],eax
jmp RESUME
]]

return templates
