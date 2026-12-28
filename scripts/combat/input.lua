-- REFramework / DMC5. Observe the game's input devices only. No input injection.
-- t is the panel's sample time in ms, not an OS event or game logic timestamp.
local M = {history = {}, status = "Waiting", axes = {}}
local held, axisState, current = {}, {}, "-"
local previousSample
local function event(ctx, text)
    local h = M.history
    table.insert(h, 1, {t=ctx.t, f=ctx.f, text=text})
    if #h > 64 then h[#h] = nil end
    if ctx.emit then ctx.emit("input", text) end
end

function M.summary() return current end

function M.suspend()
    previousSample, current, M.status = nil, "-", "Waiting"
    held, axisState, M.axes = {}, {}, {}
end

function M.reset()
    M.suspend()
    for j=#M.history,1,-1 do M.history[j] = nil end
end

local function consume(ctx, down)
    -- Deterministic ordering for simultaneous inputs. A held key at the first
    -- sample is a baseline, so its later release only gives a lower bound.
    local labels, released, changes = {}, {}, {}
    for key in pairs(held) do
        if not down[key] then released[#released+1]=key end
    end
    for key in pairs(down) do labels[#labels+1]=key end
    table.sort(labels)
    table.sort(released)
    for _,key in ipairs(released) do
        local state = held[key]
        changes[#changes+1] = string.format("-%s(%s%.0fms)",key,state.partial and ">=" or "",ctx.t-state.t)
        held[key] = nil
    end
    for _,key in ipairs(labels) do
        if not held[key] then
            changes[#changes+1] = (previousSample and "+" or "=")..key
            held[key] = {t=ctx.t, partial=not previousSample}
        end
    end
    current = #labels > 0 and table.concat(labels," ") or "-"
    if #changes > 0 then event(ctx,table.concat(changes," ")) end
    previousSample = ctx.t
end

local atan2 = math.atan2 or math.atan
local function axis(down, name, x, y)
    if type(x) ~= "number" or type(y) ~= "number" then return end
    M.axes[name.."x"],M.axes[name.."y"] = x,y
    -- Describe engine axes rather than inferring character-relative left or right.
    local length = math.sqrt(x*x+y*y)
    local last = axisState[name]
    if length < (last and 0.23 or 0.32) then
        axisState[name]=nil
        return
    end
    local angle = atan2(y,x) / (math.pi/4)
    local direction = math.floor(angle+.5)%8
    if last and math.abs((angle-last+4)%8-4)<0.60 then direction=last end
    axisState[name] = direction
    local signs={"X+","X+Y+","Y+","X-Y+","X-","X-Y-","Y-","X+Y-"}
    down[name..":"..signs[direction+1]]=true
end

local padLabels = {
    {"RDown","A"},{"RRight","B"},{"RLeft","X"},{"RUp","Y"},
    {"LTrigTop","LB"},{"RTrigTop","RB"},{"LTrigBottom","LT"},{"RTrigBottom","RT"},
    {"LStickPush","L3"},{"RStickPush","R3"},{"LUp","D-Up"},{"LDown","D-Down"},
    {"LLeft","D-Left"},{"LRight","D-Right"},{"CLeft","View"},{"CRight","Menu"}
}

local function enumButtons(typeName, labels)
    local choices = {}
    local def = sdk.find_type_definition(typeName)
    if def then
        for _,item in ipairs(labels) do
            local field = def:get_field(item[1])
            if field and field:is_static() then
                local val=field:get_data(nil)
                if type(val)=="number" then
                    choices[#choices+1] = {value=val, label=item[2]}
                end
            end
        end
    end
    return choices
end

local padButtons, mouseButtons, keyNames
local function readPad(down, game, player)
    local pad = game and game:get_field("<padInput>k__BackingField")
    if not pad and player then pad=player:get_field("<padInput>k__BackingField") end
    if not pad then return end
    local mask = pad:get_field("<padButton>k__BackingField")
    if type(mask) ~= "number" then return end
    padButtons = padButtons or enumButtons("via.hid.GamePadButton",padLabels)
    if #padButtons==0 then return end
    for _,b in ipairs(padButtons) do
        if math.floor(mask/b.value)%2==1 then down[b.label]=true end
    end
    local left = pad:get_field("<axisRaw_L>k__BackingField")
    local right = pad:get_field("<axisRaw_R>k__BackingField")
    if left then axis(down,"LS",left.x,left.y) end
    if right then axis(down,"RS",right.x,right.y) end
    return true
end

-- Only ask the engine about the current character's gameplay bindings.
-- KeyLink carries a game action and the user's own rebinding for that action.
local bindings,nextRefresh={},nil
local function refresh(game)
    local assignment = game:get_field("<keyboardAssign>k__BackingField") or game:get_field("KeyboardAssign")
    local links = assignment and assignment:get_field("LinkList")
    if not links then return {} end
    local count = links:call("get_Count")
    if not count or count<1 or count>128 then return {} end
    if not keyNames then
        keyNames={}
        local ty=sdk.find_type_definition("via.hid.KeyboardKey")
        for _,field in ipairs(ty:get_fields()) do
            if field:is_static() then
                local id=field:get_data(nil)
                if type(id)=="number" then keyNames[id]=field:get_name():gsub("^Alpha","") end
            end
        end
    end
    local result,seen={},{}
    for idx=0,count-1 do
        local link=links:call("get_Item",idx)
        local id=link and link:get_field("Key")
        -- Mouse buttons 1..6 are sampled separately.
        if id and id>6 and keyNames[id] and not seen[id] then
            seen[id]=true
            result[#result+1]={value=id,label="K:"..keyNames[id]}
        end
    end
    return result
end

local typeCache={}
local function native(name,method)
    local ty=typeCache[name] or sdk.find_type_definition(name)
    if not ty then return end
    typeCache[name]=ty
    local instance=sdk.get_native_singleton(name)
    if instance then return sdk.call_native_func(instance,ty,method) end
end
local function inGame()
    return native("via.Application","get_Active")
end
local function readKeys(down, game, t)
    if not game then return end
    if not nextRefresh or t >= nextRefresh or t < nextRefresh-1500 then
        nextRefresh=t+1500
        bindings={}
        bindings=refresh(game)
    end
    if #bindings==0 then return end
    local keyboard=native("via.hid.Keyboard","get_Device")
    if not keyboard then return end
    for _,b in ipairs(bindings) do
        if keyboard:call("isDown(via.hid.KeyboardKey)",b.value) then down[b.label]=true end
    end
    return true
end
local function readMouse(down)
    local mouse=native("via.hid.Mouse","get_Device")
    if not mouse then return end
    mouseButtons=mouseButtons or enumButtons("via.hid.MouseButton",
        {{"L","M1"},{"R","M2"},{"C","M3"},{"EX0","M4"},{"EX1","M5"}})
    if #mouseButtons==0 then return end
    for _,b in ipairs(mouseButtons) do
        if mouse:call("isDown(via.hid.MouseButton)",b.value) then down[b.label]=true end
    end
    return true
end

function M.sample(ctx)
    if previousSample and (ctx.t < previousSample or ctx.t-previousSample>500) then M.suspend() end
    local focusOK,focused=pcall(inGame)
    if (focusOK and focused==false) or (reframework and reframework:is_drawing_ui()) then
        if previousSample then M.suspend() end
        M.status="Paused"
        return
    end
    local game=sdk.get_managed_singleton("app.GameManager")
    local active,down={},{}
    M.axes={}
    local padOK,pad=pcall(readPad,down,game,ctx.player)
    if padOK and pad then active[#active+1]="PadInput" end
    if focusOK and focused then
        local keyOK,key=pcall(readKeys,down,game,ctx.t)
        local mouseOK,mouse=pcall(readMouse,down)
        if keyOK and key then active[#active+1]="KB" end
        if mouseOK and mouse then active[#active+1]="Mouse" end
    end
    if #active==0 then
        if previousSample then M.suspend() end
        M.status="Waiting for input"
        return
    end
    M.status=table.concat(active,"+")
    consume(ctx,down)
end

return M
