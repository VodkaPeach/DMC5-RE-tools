-- CombatLab 1.0 | DMC5 | REFramework | UTF-8
local function createPanel()
local A=(function()
-- Native animation and combat signals. No writes to game objects.
local M={}
local function enum(t,k)
    local ty=sdk.find_type_definition(t)
    local field=ty and ty:get_field(k)
    return field and field:get_data(nil)
end
local damageOff=enum("app.character.Character.TempStatus","DamageOff")
local ignoreAttack=enum("app.HitController.TempStatus","IgnoreAttack")
local function check(st,flag)
    if st and flag then return st:call("check",flag) end
end
local function changed(c,k,v)
    local prev=M[k]
    M[k]=v
    if v==nil then M[k.."At"]=nil; return end
    if prev==v then return end
    local at=M[k.."At"]
    if v then
        M[k.."At"]=c.t
        c.emit(k,prev==nil and "observed active" or "on")
    else
        M[k.."At"]=nil
        if at then
            M[k.."Last"]=c.t-at
            c.emit(k,string.format("off (%.0f ms observed)",c.t-at))
        end
    end
end
function M.reset()
    for k,v in pairs(M) do if type(v)~="function" then M[k]=nil end end
end
function M.sample(c)
    local p=c.player
    local full=p:call("get_nowActionNameFull")
    local short=p:call("get_nowActionName")
    local motion=p:call("get_cachedMotion")
    local layer=motion and motion:call("getLayerCount")>0 and motion:call("getLayer",0)
    M.frame=layer and layer:call("get_Frame") or nil
    M.last=layer and layer:call("get_EndFrame") or nil
    M.bank=layer and layer:call("get_MotionBankID") or nil
    M.clip=layer and layer:call("get_MotionID") or nil
    M.name=short and short~="" and short or full or "?"
    full=full and full~="" and full or M.name
    if full~=M.full then
        M.previous,M.previousMs=M.nameLast,M.since and (c.t-M.since)
        c.emit("action",(M.full or "-").." -> "..full)
        M.full,M.since,M.startF,M.nameLast=full,c.t,c.f,M.name
    end
    local id=tostring(M.bank).."/"..tostring(M.clip)
    if M.id~=id then M.id=id; c.emit("motion",id) end
    local w=p:call("get_cachedWorkRate")
    M.stopTimer=w and w:call("get_HitStopTimer")
    M.stopRate=w and w:call("get_HitStopRate")
    M.stopDelay=w and w:call("get_HitStopDelayTimer")
    changed(c,"hitstop",M.stopTimer and M.stopTimer>0)
    local h=p:call("get_cachedHitController")
    M.damageOff=check(p:call("get_tempStatus"),damageOff)
    M.ignoreAttack=check(h and h:call("get_tempStatus"),ignoreAttack)
    M.ignoreHit=h and h:call("get_isIgnoreDamgateHit")
    M.noDamage=h and h:call("get_NoDamageTimer")
    M.ignoreTimer=p:call("get_ignoreDamageTimer")
    M.revive=p:call("get_isReviveInvincible")
    local flags={}
    if M.damageOff then flags[#flags+1]="DamageOff" end
    if M.ignoreAttack then flags[#flags+1]="IgnoreAttack" end
    if M.ignoreHit then flags[#flags+1]="IgnoreHit" end
    if M.revive then flags[#flags+1]="Revive" end
    if (M.ignoreTimer or 0)>0 then flags[#flags+1]="IgnoreTimer" end
    if (M.noDamage or 0)>0 then flags[#flags+1]="NoDamage" end
    local state
    if #flags>0 then state=true
    elseif M.damageOff~=nil and M.ignoreAttack~=nil and M.noDamage~=nil and M.ignoreTimer~=nil then state=false end
    changed(c,"guard",state)
    local reason=table.concat(flags,"+")
    if reason~=M.reason and reason~="" then c.emit("protection",reason) end
    M.reason=reason
end
return M

end)()
local I=(function()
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

end)()
local S=(function()
-- DMC5, read only. All lengths are uncalibrated RE world units.
-- Speed = 3D root displacement / elapsed real seconds, not physics velocity.
local M = {}
local atan2 = math.atan2 or math.atan
local prev, origin, prevTime, owner
local trail, head, count, lastBucket
local CAP, LIFETIME_MS, STEP_MS = 160, 2500, 16

local function finite(n)
    return type(n) == "number" and n == n and math.abs(n) < math.huge
end

local function point(v)
    if v and finite(v.x) and finite(v.y) and finite(v.z) then
        return {x=v.x, y=v.y, z=v.z}
    end
end

local function dist(p, q)
    local x, y, z = p.x-q.x, p.y-q.y, p.z-q.z
    return math.sqrt(x*x + y*y + z*z)
end

local function transform(component)
    local go = component:call("get_GameObject")
    return go and go:call("get_Transform")
end

local function root(ctx)
    local tr = ctx.transform or transform(ctx.player)
    if not tr then return end
    local pos = tr.get_position and tr:get_position() or tr:call("get_Position")
    return point(pos), ctx.player:get_address()
end

local function cameraMatrix(cam)
    return cam:call("get_WorldMatrix")
end

-- Camera local forward = -Z, world up = +Y. Heading increases towards +X.
-- Pitch is elevation, roll is positive when the camera's right axis rises.
local function readCamera()
    local cam = sdk.get_primary_camera()
    if not cam then return end
    local ok, mat = pcall(cameraMatrix, cam)
    local source = "camera"
    if not ok or not mat then
        local view = cam:call("get_ViewMatrix")
        mat, source = view and view:inverse(), "view"
    end
    if not mat then return end
    local p = point(mat[3])
    if not p then return end
    M.cam, M.camSource = p, source
    local r, u, b = mat[0], mat[1], mat[2]
    if not (r and u and b and finite(r.y) and finite(u.y)
        and finite(b.x) and finite(b.y) and finite(b.z)) then return end
    local flat = math.sqrt(b.x*b.x + b.z*b.z)
    if flat < 1e-6 and math.abs(b.y) < 1e-6 then return end
    M.pitch = math.deg(atan2(-b.y, flat))
    -- Exactly vertical views have no unique heading/roll pair.
    if flat >= 1e-6 then
        M.yaw = math.deg(atan2(-b.x, b.z))
        M.roll = math.deg(atan2(r.y, u.y))
    end
end

local function clearTrack()
    M.pos, M.speed, M.offset, M.path, M.distance = nil, nil, nil, nil, nil
    prev, origin, prevTime, owner = nil, nil, nil, nil
    trail, head, count, lastBucket = {}, 0, 0, nil
end

local function clearCamera()
    M.cam, M.camSource, M.yaw, M.pitch, M.roll, M.distance = nil, nil, nil, nil, nil, nil
end

function M.reset()
    clearTrack()
    clearCamera()
end

function M.sample(ctx)
    clearCamera()
    pcall(readCamera)
    local ok, p, id
    if ctx.player then ok, p, id = pcall(root, ctx) end
    if not ok or not p then
        if prev then clearTrack() end
        return
    end
    local now = ctx.t
    local dt = prevTime and now-prevTime
    if prev and (owner ~= id or dt < 0 or dt > 250) then
        clearTrack()
        if ctx.emit then ctx.emit("track", "new origin: player change or sampling gap") end
    end
    M.pos = p
    M.distance = M.cam and dist(M.cam, p) or nil
    if not prev then
        owner, origin, M.path = id, p, 0
        M.speed = nil
    else
        local step = dist(p, prev)
        M.speed = dt > 0 and (step * 1000 / dt) or nil
        M.path = M.path + step
    end
    M.offset = dist(p, origin)
    prev, prevTime = p, now

    -- One world point per time bin at most. Keep raw samples for speed/path.
    local bucket = math.floor(now / STEP_MS)
    if bucket ~= lastBucket then
        head, count, lastBucket = head % CAP + 1, math.min(CAP, count+1), bucket
    end
    local slot = trail[head] or {}
    slot.p, slot.t, slot.v = p, now, nil
    trail[head] = slot
end

-- World-space trail, projected every draw so free-camera changes stay aligned.
-- Black underlay, fading cyan, then an amber dot every ~200 ms.
function M.draw(ctx)
    if not M.cam or not M.pos then return end
    local newer, marker
    for age=0,count-1 do
        local row = trail[(head-1-age) % CAP+1]
        local ms = ctx.t-row.t
        if ms > LIFETIME_MS or ms < 0 then break end
        if not row.v then row.v = Vector3f.new(row.p.x, row.p.y, row.p.z) end
        local s = draw.world_to_screen(row.v)
        local bucket = math.floor(row.t/200)
        if s and finite(s.x) and finite(s.y) then
            local alpha = math.floor(245 - 205 * ms / LIFETIME_MS) * 0x1000000
            if newer and (newer.x ~= s.x or newer.y ~= s.y) then
                draw.line(s.x,s.y+1,newer.x,newer.y+1,alpha+0x1e1008)
                draw.line(s.x,s.y,newer.x,newer.y,alpha+0xffe345)
            end
            if age > 0 and bucket ~= marker then
                draw.filled_circle(s.x,s.y,2.2,alpha+0x60c6ff,8)
            end
            newer = s
        else
            newer = nil
        end
        marker = bucket
    end
    if head > 0 and trail[head].v then
        local s = draw.world_to_screen(trail[head].v)
        if s and finite(s.x) and finite(s.y) then
            draw.filled_circle(s.x,s.y,4,0xff170e09,12)
            draw.filled_circle(s.x,s.y,2.7,0xfffff785,12)
        end
    end
end

M.reset()
return M

end)()
local B=(function()
-- Read-only DMC5 RequestSetCollider viewer. No hit hooks, memory offsets or
-- skeletal stand-ins. Draw the current pose, not the swept path between poses.
local M={enabled=false,enemies=true,status="Off",skipped=0}
local shapes={}
-- ABGR. Attack = coral, player hurt = cyan, enemy hurt = amber.
local colors={attack=0xDB5758FF,hurt=0xCFF7D937,enemy=0xCF44B5FF,check=0xCAFFABE3,just=0xff91ff88}
local fills={attack=0x455758FF,hurt=0x24F7D937,enemy=0x2444B5FF,check=0x20FFABE3,just=0x2491ff88}
local function typeName(x)
    return x and x:get_type_definition():get_full_name()
end
local function valid(v)
    return v and math.abs(v.x)<1e6 and math.abs(v.y)<1e6 and math.abs(v.z)<1e6
end
local function v3(v)
    if valid(v) then return Vector3f.new(v.x,v.y,v.z) end
end

local function geometry(s)
    if not s then return end
    local n=typeName(s)
    if n=="via.physics.BoxShape" or n=="via.physics.AabbShape" then
        local c,x,y,z,e
        if n=="via.physics.BoxShape" then
            local m=s:call("get_Coord")
            e=s:call("get_Extent")
            c,x,y,z=v3(m[3]),v3(m[0]),v3(m[1]),v3(m[2])
        else
            local box=s:call("get_Aabb")
            e=box:call("getExtent")
            c=v3(box:call("getCenter"))
            x,y,z=Vector3f.new(1,0,0),Vector3f.new(0,1,0),Vector3f.new(0,0,1)
        end
        if c and x and y and z and valid(e) then
            return {kind="box",c=c,x=x*e.x,y=y*e.y,z=z*e.z}
        end
        return
    end
    local a,b,r,kind
    if n=="via.physics.SphereShape" or n=="via.physics.ContinuousSphereShape" then
        if n=="via.physics.ContinuousSphereShape" then s=s:call("get_Sphere") end
        a,r,kind=s:call("get_Center"),s:call("get_Radius"),"sphere"
    elseif n=="via.physics.ContinuousCapsuleShape" then
        local v=s:call("get_Capsule")
        a,b,r=v:call("get_StartPosition"),v:call("get_EndPosition"),v:call("get_Radius")
        kind="capsule"
    elseif n=="via.physics.CapsuleShape" or n=="via.physics.CylinderShape" then
        a,b,r=s:call("get_PosA"),s:call("get_PosB"),s:call("get_Radius")
        kind=n=="via.physics.CapsuleShape" and "capsule" or "cylinder"
    end
    if r and r>0 and r<1e4 and valid(a) and (kind=="sphere" or valid(b)) then
        return {kind=kind,a=v3(a),b=v3(b),r=r}
    end
end

local function edge(a,b,color)
    if a and b then draw.line(a.x,a.y,b.x,b.y,color) end
end
local function drawBox(g,c)
    local p={}
    for k=0,7 do
        local world=g.c+g.x*(k%2==0 and -1 or 1)+g.y*(k%4<2 and -1 or 1)+g.z*(k<4 and -1 or 1)
        p[k]=draw.world_to_screen(world)
        if k%2==1 then edge(p[k],p[k-1],c) end
        if k%4>=2 then edge(p[k],p[k-2],c) end
        if k>=4 then edge(p[k],p[k-4],c) end
    end
end
local function sphereRings(p,r,c)
    local xy,xz
    for j=0,20 do
        local angle=j*math.pi/10
        local x=p.x+r*math.cos(angle)
        local d=r*math.sin(angle)
        local a=draw.world_to_screen(Vector3f.new(x,p.y+d,p.z))
        local b=draw.world_to_screen(Vector3f.new(x,p.y,p.z+d))
        edge(xy,a,c)
        edge(xz,b,c)
        xy,xz=a,b
    end
end
local function drawCylinder(g,c)
    local axis=g.b-g.a
    if axis:length()<1e-5 then return sphereRings(g.a,g.r,c) end
    axis=axis:normalized()
    local ref=math.abs(axis.x)<0.8 and Vector3f.new(1,0,0) or Vector3f.new(0,1,0)
    local x=axis:cross(ref):normalized()
    local y=axis:cross(x)
    local prevA,prevB
    for j=0,16 do
        local t=j*math.pi/8
        local off=(x*math.cos(t)+y*math.sin(t))*g.r
        local a,b=draw.world_to_screen(g.a+off),draw.world_to_screen(g.b+off)
        edge(prevA,a,c)
        edge(prevB,b,c)
        if j%4==0 and j<16 then edge(a,b,c) end
        prevA,prevB=a,b
    end
    if g.kind=="capsule" then
        for _,u in ipairs({x,y}) do
            local lastA,lastB
            for i=0,8 do
                local t=i*math.pi/8
                local off=u*(g.r*math.cos(t))
                local ext=axis*(g.r*math.sin(t))
                local a=draw.world_to_screen(g.a+off-ext)
                local b=draw.world_to_screen(g.b+off+ext)
                edge(lastA,a,c)
                edge(lastB,b,c)
                lastA,lastB=a,b
            end
        end
    end
end
function M.draw()
    if not M.enabled then return end
    for _,g in ipairs(shapes) do
        local c=colors[g.role]
        if g.kind=="capsule" then
            draw.capsule(g.a,g.b,g.r,fills[g.role],false)
            drawCylinder(g,c)
        elseif g.kind=="sphere" then
            draw.sphere(g.a,g.r,fills[g.role],false)
            sphereRings(g.a,g.r,c)
        elseif g.kind=="box" then drawBox(g,c)
        elseif g.kind=="cylinder" then drawCylinder(g,c) end
    end
end

-- Inspect the request SET user data. Per-collidable user data in DMC5 can be
-- generic, and even show DamageUserData on attack notices. Ignore those sets,
-- body-push volumes and all unregistered shapes.
local roles={["app.AttackUserData"]="attack",["app.DamageUserData"]="hurt"}
local registered
local normalEnum,checkEnum
local function damageEnums()
    local t=sdk.find_type_definition("app.DamageUserData.DamageTypeEnum")
    normalEnum=t:get_field("Default"):get_data(nil)
    checkEnum=t:get_field("CheckHit"):get_data(nil)
end
local function damageFlags(data)
    return data:get_field("DamageType"),data:call("get_isJustEscape")
end
local function scan(actor,enemy)
    local r=actor:call("get_cachedRequestSetCollider")
    if not r then return end
    if not registered then
        registered=sdk.find_type_definition("via.physics.RequestSetCollider.RequestSetGroup")
                      :get_method("isRegisteredRequestSetFromIndex")
        pcall(damageEnums)
    end
    local n=r:call("get_NumRequestSetGroups")
    if not n or n<1 or n>64 then return end
    local totals={attack=0,hurt=0,normal=0,check=0,just=0,sets={}}
    local budget=4096
    for group=0,n-1 do
        local rg=r:call("getRequestSetGroups",group)
        if not rg then return end
        local count=rg:call("get_NumRequestSets")
        budget=budget-count
        if budget<0 then return end
        for j=0,count-1 do
            if registered:call(rg,j) then
                local data=r:call("getRequestSetUserDataFromIndex(System.UInt32, System.UInt32)",group,j)
                local role=roles[typeName(data)]
                if role then
                    local dtype,just,setid
                    if role=="hurt" then
                        local ok
                        ok,dtype,just=pcall(damageFlags,data)
                        if not ok then dtype,just=nil,nil end
                        if not enemy then setid=rg:call("getRequestSetIdFromIndex",j) end
                    end
                    local check=checkEnum~=nil and dtype==checkEnum
                    local kmax=r:call("getNumCollidablesFromIndex(System.UInt32, System.UInt32)",group,j)
                    if kmax>256 then return end
                    for k=0,kmax-1 do
                        local co=r:call("getCollidableFromIndex(System.UInt32, System.UInt32, System.UInt32)",group,j,k)
                        if co and co:call("get_Enabled") then
                            totals[role]=totals[role]+1
                            if not enemy and role=="hurt" then
                                local normal=normalEnum~=nil and dtype==normalEnum
                                if normal then totals.normal=totals.normal+1 end
                                if check then totals.check=totals.check+1 end
                                if just then totals.just=totals.just+1 end
                                if not normal and not check then totals.unknown=true end
                                if just==nil then totals.unknownJust=true end
                                local flag=normal and "D" or (check and "C" or "?")
                                totals.sets[#totals.sets+1]=("%s.%d:%s%s"):format(tostring(setid),k,flag,just and "+J" or "")
                            end
                            local ok,g=pcall(geometry,co:call("get_TransformedShape"))
                            if ok and g then
                                g.role=check and "check" or (just and "just" or (enemy and role=="hurt" and "enemy" or role))
                                shapes[#shapes+1]=g
                            else
                                M.skipped=M.skipped+1
                            end
                        end
                    end
                end
            end
        end
    end
    return totals
end
local function sampleActor(actor,enemy)
    local initial=#shapes
    local ok,t=pcall(scan,actor,enemy)
    if ok and t then return t end
    for i=#shapes,initial+1,-1 do shapes[i]=nil end
end
local function position(a)
    local go=a:call("get_GameObject")
    local tr=go and go:call("get_Transform")
    return tr and tr:call("get_Position")
end
local function enemies(p)
    local mgr=sdk.get_managed_singleton("app.EnemyManager")
    local list=mgr and mgr:call("get_enemyList")
    if not list then return end
    local origin=position(p)
    if not valid(origin) then return end
    local nearby={}
    for i=0,math.min(64,list:call("get_Count"))-1 do
        local a=list:call("get_Item",i)
        if a then
            local ok,q=pcall(position,a)
            if ok and valid(q) then
                local d=(q.x-origin.x)^2+(q.y-origin.y)^2+(q.z-origin.z)^2
                nearby[#nearby+1]={actor=a,d=d}
            end
        end
    end
    table.sort(nearby,function(a,b) return a.d<b.d end)
    local n,atk,hurt=0,0,0
    for i=1,math.min(3,#nearby) do
        local t=sampleActor(nearby[i].actor,true)
        if t then
            atk,hurt,n=atk+t.attack,hurt+t.hurt,n+1
        end
    end
    if n>0 then M.enemyAttack,M.enemyHurt=atk,hurt end
    M.enemyCount=n
end
function M.reset()
    shapes={}
    M.attack,M.hurt,M.enemyAttack,M.enemyHurt=nil,nil,nil,nil
    M.normalHurt,M.checkHurt,M.justEscape,M.playerSets=nil,nil,nil,""
    M.enemyCount,M.skipped,M.drawn=0,0,0
    M.status=M.enabled and "Waiting for player" or "Off"
end
function M.sample(ctx)
    M.reset()
    if not M.enabled or not ctx.player then return end
    local t=sampleActor(ctx.player)
    if t then
        M.attack,M.hurt=t.attack,t.hurt
        if not t.unknown then M.normalHurt,M.checkHurt=t.normal,t.check end
        if not t.unknownJust then M.justEscape=t.just end
        M.playerSets=table.concat(t.sets," ")
    end
    if M.enemies then pcall(enemies,ctx.player) end
    M.drawn=#shapes
    M.status=t and ("P %d/%d"):format(t.attack,t.hurt) or "P --/--"
    if M.enemyCount>0 then
        M.status=M.status..(" E%d %d/%d"):format(M.enemyCount,M.enemyAttack,M.enemyHurt)
    end
    if M.skipped>0 then M.status=M.status..(" (%d undrawn)"):format(M.skipped) end
end
return M

end)()
local R=(function()
-- Keep local circular buffers. Only persist on an explicit user export.
local M={}
local function ring(cap)
    return {cap=cap,head=0,n=0,total=0}
end
local function add(q,row)
    q.head=q.head%q.cap+1
    q[q.head]=row
    q.n=math.min(q.cap,q.n+1)
    q.total=q.total+1
end
local function at(q,age)
    if age>=q.n then return end
    return q[(q.head-1-age)%q.cap+1]
end
function M.reset()
    M.samples,M.events=ring(7200),ring(4096)
    M.actions=ring(24)
end
M.reset()
function M.emit(c,k,text)
    local e={t=c.t,f=c.f,k=k,text=text}
    add(M.events,e)
    if k=="action" then add(M.actions,e) end
end
function M.action(age) return at(M.actions,age) end
function M.get(age) return at(M.samples,age) end
local function cell(x)
    if x==nil then return "" end
    if type(x)=="number" then
        if x~=x or math.abs(x)==math.huge then return "" end
        if x%1==0 then return tostring(math.floor(x)) end
        return string.format("%.5f",x)
    end
    if type(x)=="boolean" then return x and "1" or "0" end
    local s=tostring(x):gsub("[\r\n]"," ")
    -- Avoid spreadsheet formula interpretation of '+A', '-Y', etc.
    if #s>1 and s:match("^[%s]*[=+@%-]") then s="'"..s end
    return '"'..s:gsub('"','""')..'"'
end
local function csv(...)
    local row={}
    for i=1,select("#",...) do row[i]=cell((select(i,...))) end
    return table.concat(row,",")
end
local header="sample,ms,dt_ms,player,action,action_since_ms,action_age_ms,bank,motion,layer0_frame,layer0_end,input_source,held,LS_x,LS_y,RS_x,RS_y,x,y,z,speed_u_s,offset_u,path_u,cam_x,cam_y,cam_z,yaw_deg,pitch_deg,roll_deg,cam_distance_u,hitstop,timer_raw,rate,delay_raw,protection_flag,reason,damage_off,ignore_attack,ignore_hit,revive,ignore_damage_timer,no_damage_timer,attack,hurt_all,hurt_normal,hurt_check,just_escape,enemy_count,enemy_attack,enemy_hurt,undrawn,hurt_sets"
function M.sample(c,A,I,S,B)
    local p,q,ax=S.pos or {},S.cam or {},I.axes
    local row=csv(c.f,c.t,c.dt,c.actor,A.full,A.since,A.since and c.t-A.since,A.bank,A.clip,A.frame,A.last,
        I.status,I.summary(),ax.LSx,ax.LSy,ax.RSx,ax.RSy,p.x,p.y,p.z,S.speed,S.offset,S.path,
        q.x,q.y,q.z,S.yaw,S.pitch,S.roll,S.distance,A.hitstop,A.stopTimer,A.stopRate,A.stopDelay,A.guard,A.reason,
        A.damageOff,A.ignoreAttack,A.ignoreHit,A.revive,A.ignoreTimer,A.noDamage,B.attack,B.hurt,B.normalHurt,B.checkHurt,
        B.justEscape,B.enabled and B.enemies and B.enemyCount or nil,B.enemyAttack,B.enemyHurt,B.enabled and B.skipped or nil,B.playerSets)
    add(M.samples,{row=row,f=c.f,t=c.t,hit=A.hitstop,guard=A.guard,atk=B.attack,normal=B.normalHurt,speed=S.speed,
        just=B.justEscape,sets=B.playerSets,name=A.full,anim=A.frame,input=I.summary(),pos=S.pos})
end
local seq=0
function M.export()
    if M.samples.n==0 then return false,"暂无可导出的记录" end
    seq=seq+1
    local id=os.date("%Y%m%d_%H%M%S").."_"..seq
    local base="CombatLab/"..id
    local rows={header}
    for i=M.samples.n-1,0,-1 do rows[#rows+1]=at(M.samples,i).row end
    local ev={"sample,ms,event,detail"}
    local first=at(M.samples,M.samples.n-1).f
    for i=M.events.n-1,0,-1 do
        local e=at(M.events,i)
        if e.f>=first then ev[#ev+1]=csv(e.f,e.t,e.k,e.text) end
    end
    local function write(file,r)
        -- REFramework opens fs.write in text mode on Windows.
        local body="\239\187\191"..table.concat(r,"\n").."\n"
        fs.write(file,body)
        return fs.read(file)==body
    end
    if not write(base.."_frames.csv",rows) or not write(base.."_events.csv",ev) then
        return false,"写入未验证，请检查 CombatLab 目录"
    end
    return true,"已导出 "..id
end
return M

end)()
-- CombatLab for Devil May Cry 5 / REFramework. All observed game fields are read-only.
local font=imgui.load_font("CombatLab-CN.ttc",18)
local cfg={hud=true,trace=true,boxes=true,enemies=true,left=false,compact=false,acquire=true,geometry=true}
local ctx={t=0,f=0}
local started=os.clock()
local owner,oldT,lastBoxes,lastNormal,paused,notice,expires,active,lastSets
local cursor=0
local errs,keys={},{}
local function msg(s)
    notice,expires=s,os.clock()+4
end
local function handle(k,fn,...)
    if errs[k] then return end
    local ok,e=pcall(fn,...)
    if not ok then
        errs[k]=tostring(e)
        log.error("[CombatLab] "..k.." "..tostring(e))
        msg("模块暂时停用  /  "..k)
    end
    return ok
end
ctx.emit=function(k,text)
    R.emit(ctx,k,text)
end
local function detach()
    if owner then ctx.emit("session","end") end
    owner,oldT,lastBoxes,lastNormal,ctx.player,ctx.actor,lastSets=nil,nil,nil,nil,nil,nil,nil
    active=false
    A.reset()
    B.reset()
    S.reset()
    I.suspend()
end
local function clear()
    detach()
    I.reset()
    R.reset()
    errs={}
    paused=false
    cursor=0
    started=os.clock()
    ctx.t,ctx.f=0,0
    msg("已清空缓存，重新记录")
end
local function export()
    local ok,success,text=pcall(R.export)
    if not ok then log.error("[CombatLab] "..tostring(success));msg("导出失败，请检查目录权限")
    else msg(text) end
end
local function freeze()
    paused=not paused
    cursor=0
    if paused then ctx.emit("session","hold")
    else detach() end
    msg(paused and "已冻结读数，游戏继续运行" or "已恢复采样")
end
local function toggle()
    cfg.boxes=not cfg.boxes
    msg(cfg.boxes and "已启用碰撞体" or "已停用碰撞体")
end
local function key(code,fn,allowed)
    local down=reframework:is_key_down(code)
    if down and not keys[code] and allowed then fn() end
    keys[code]=down
end
local appTy=sdk.find_type_definition("via.Application")
local function hotkeys()
    local app=sdk.get_native_singleton("via.Application")
    local allowed=app and sdk.call_native_func(app,appTy,"get_Active") and not reframework:is_drawing_ui()
    key(0x75,function() cfg.hud=not cfg.hud end,allowed)
    key(0x76,clear,allowed)
    key(0x77,export,allowed)
    key(0x78,freeze,allowed)
    key(0x79,toggle,allowed)
end
local function sample()
    local pm=sdk.get_managed_singleton("app.PlayerManager")
    local p=pm and pm:call("get_manualPlayer")
    if not p then if owner then detach() end;return end
    local id=p:get_address()
    if id~=owner then
        detach()
        owner=id
        ctx.actor=p:get_type_definition():get_full_name():gsub("^app%.Player","")
    end
    active=true
    ctx.player=p
    ctx.f=ctx.f+1
    ctx.t=math.floor((os.clock()-started)*1000+0.5)
    ctx.dt=oldT and ctx.t-oldT
    if not oldT then ctx.emit("session",ctx.actor) end
    oldT=ctx.t
    if ctx.dt and ctx.dt>250 then
        ctx.emit("gap",tostring(ctx.dt).." ms")
        A.reset()
        I.suspend()
        lastBoxes,lastNormal,lastSets=nil,nil,nil
    end
    handle("input",I.sample,ctx)
    if not handle("action",A.sample,ctx) then A.reset() end
    handle("spatial",S.sample,ctx)
    B.enabled,B.enemies=cfg.boxes,cfg.enemies
    if not handle("colliders",B.sample,ctx) then B.reset() end
    if B.status~=lastBoxes then
        ctx.emit("volumes",B.status)
        lastBoxes=B.status
    end
    if B.playerSets~=lastSets then
        ctx.emit("hurt_sets",B.normalHurt==nil and "unavailable" or (B.playerSets=="" and "none" or B.playerSets))
        lastSets=B.playerSets
    end
    local empty
    if B.normalHurt~=nil then empty=B.normalHurt==0 end
    if empty~=lastNormal then
        if empty or lastNormal then ctx.emit("normal_hurt",empty==nil and "unknown" or (empty and "absent" or "present")) end
        lastNormal=empty
    end
    handle("record",R.sample,ctx,A,I,S,B)
    ctx.player=nil
end

local fmt=string.format
local function val(n,prec)
    if type(n)~="number" then return "—" end
    return fmt("%."..(prec or 0).."f",n)
end
local function xyz(p)
    return p and fmt("%.2f    %.2f    %.2f",p.x,p.y,p.z) or "—"
end
local white,dim,mint,coral,amber,blue,purple=0xfff6f3ec,0xffbaa99e,0xffb8ed63,0xff7874ff,0xff66c7ff,0xffffdc65,0xffffbada
local function flag(x) if x==nil then return "—" end;return x and "有" or "无" end
local function fit(s,width)
    s=tostring(s)
    if #s<width/20 or imgui.calc_text_size(s).x<=width then return s end
    local n=utf8.len(s) or #s
    repeat
        n=n-1
        local str=s:sub(1,(utf8.offset(s,n+1) or #s+1)-1).."…"
        if n<=1 or imgui.calc_text_size(str).x<=width then return str end
    until n<=0
    return ""
end
local function hud()
    local sz=imgui.get_display_size()
    local small=cfg.compact or sz.y<660
    local width=math.min(384,math.floor(sz.x*0.43))
    local x=cfg.left and 24 or math.floor(sz.x-width-24)
    local height=small and 225 or 558
    local y=math.max(10,math.floor(math.min(sz.y*0.185,sz.y-height-12)))
    local function rect(a,b,w,h,c) draw.filled_rect(x+a,y+b,w,h,c) end
    local function txt(a,b,s,c,w) draw.text(w and fit(s,w) or s,x+a,y+b,c or white) end
    local function row(b,title,s,c) txt(15,b,title,dim);txt(100,b,s,c,width-111) end
    local function line(b) rect(15,b,width-30,1,0x554d4137) end
    if notice and os.clock()<expires then
        rect(0,-34,width,30,0xee20160d)
        txt(12,-30,notice,amber,width-22)
    end
    if not cfg.hud or not (active or paused or next(errs)) then return end
    rect(0,0,width,height,0xdd1c140d)
    rect(0,0,width,3,paused and amber or mint)
    rect(0,3,width,35,0xda30241b)
    txt(15,9,"战斗观测   /   "..(ctx.actor or "—"),white,178)
    local status=paused and "冻结" or "实时"
    txt(width-175,9,status.."   #"..ctx.f.."   "..val(ctx.t/1000,2).."s",paused and amber or mint,170)
    local alias={AvoidLeft="左翻",AvoidRight="右翻",JumpUpStart="起跳",JumpUpGround="落地",WaitBase="待机",LockOnWait="锁定待机"}
    row(46,"动作",alias[A.name] and (alias[A.name].."  /  "..A.name) or A.name or "—",mint)
    row(70,"动画帧",val(A.frame,1).." / "..val(A.last,1).."     ID  "..(A.id or "—"))
    rect(15,97,width-30,3,0xff453c37)
    if A.last and A.frame and A.last>0 then rect(15,97,math.floor((width-30)*math.min(1,math.max(0,A.frame/A.last))),3,mint) end
    row(107,"已持续",val(A.since and ctx.t-A.since).." ms    上个  "..(A.previous or "—").."   "..val(A.previousMs).." ms")
    local hs=A.hitstop and ("生效中   "..val(ctx.t-A.hitstopAt).." ms") or ("上次  "..val(A.hitstopLast).." ms")
    row(131,"HitStop",hs.."    倍率  "..val(A.stopRate,2),A.hitstop and coral or white)
    local protect=A.guard and A.reason or (A.guard==false and "未见标志" or "未知")
    local just=(B.justEscape or 0)>0
    local volume=B.normalHurt==nil and "未采样" or (B.normalHurt==0 and "无普通受击体" or ("普通受击体  "..B.normalHurt))
    if just then volume="极限闪避检测 +J" end
    if B.normalHurt==0 and (B.checkHurt or 0)>0 then volume="仅检测体 CheckHit" end
    row(155,"无敌线索",protect.."   /   "..volume,just and mint or ((A.guard or B.normalHurt==0) and amber or dim))
    row(179,"当前输入",I.summary(),blue)
    if small then txt(15,202,"F6 显隐     F8 导出     F9 冻结     F10 判定",dim,width-25); return end
    line(207)
    txt(15,213,"按键历史",white)
    txt(100,213,"采样时间 ms       +按下   −松开",dim)
    if #I.history==0 then txt(100,244,"等待游戏输入…",dim) end
    for i=1,4 do
        local h=I.history[i]
        if h then txt(15,214+22*i,val(h.t),dim,79); txt(100,214+22*i,h.text,i==1 and blue or white,width-111) end
    end
    line(328)
    row(334,"角色 XYZ",xyz(S.pos))
    row(357,"移动",val(S.speed,2).." u/s    位移 "..val(S.offset,2).."    路程 "..val(S.path,2))
    row(380,"镜头 XYZ",xyz(S.cam))
    row(403,"偏 / 俯 / 滚",val(S.yaw,1).."°   "..val(S.pitch,1).."°   "..val(S.roll,1).."°    距离 "..val(S.distance,2))
    line(431)
    txt(15,438,"攻击 "..val(B.attack),coral)
    txt(91,438,"受击 "..val(B.normalHurt),blue)
    txt(169,438,"检测 "..val(B.checkHurt),purple)
    txt(249,438,"敌攻 / 受  "..val(B.enemyAttack).." / "..val(B.enemyHurt),amber)
    local w=width-30
    rect(15,467,w,31,0xff17100a)
    for age=0,math.min(119,R.samples.n-1) do
        local a=R.get(age)
        local xx=15+math.floor(w*(119-age)/120)
        local bar=math.max(1,math.ceil(w/120))
        local h=math.min(17,math.floor((a.speed or 0)*1.4))
        if h>0 then rect(xx,484-h,bar,h,blue) end
        if a.atk and a.atk>0 then rect(xx,485,bar,4,coral) end
        if a.hit then rect(xx,490,bar,4,amber) end
        if a.normal==0 then rect(xx,495,bar,3,purple) end
        if (a.just or 0)>0 then rect(xx,495,bar,3,mint) end
    end
    txt(15,501,"120 样本",dim);txt(92,501,"速度",blue);txt(139,501,"攻击",coral);txt(187,501,"顿帧",amber);txt(232,501,"+J",mint);txt(269,501,"无普通受击",purple)
    local foot=next(errs) and ("异常  "..next(errs).."  /  Insert 查看") or "F6 显隐   F7 清空   F8 导出   F9 冻结   F10 判定"
    txt(15,530,foot,next(errs) and coral or dim,width-23)
end
local function frame()
    handle("keys",hotkeys)
    if cfg.acquire and not paused then handle("player",sample) end
    ctx.player=nil
    if cfg.hud and active and not paused then
        if cfg.trace then handle("trace",S.draw,ctx) end
        if cfg.boxes and cfg.geometry then handle("geometry",B.draw,ctx) end
    end
    imgui.push_font(font)
    handle("hud",hud)
    imgui.pop_font()
end
local function control()
    if not imgui.tree_node("CombatLab  /  战斗观测") then return end
    local function box(k,s)
        local ch,v=imgui.checkbox(s,cfg[k])
        if ch then cfg[k]=v; if k=="acquire" then paused=false;detach() end end
    end
    box("acquire","启用采样")
    box("hud","显示面板和场景标记  F6")
    box("left","面板放到左侧")
    box("compact","精简显示")
    box("trace","显示近 2.5 秒移动轨迹")
    box("boxes","采样攻击和受击体  F10")
    box("enemies","包括附近最多三个敌人")
    box("geometry","绘制判定体")
    if imgui.button(paused and "恢复采样  F9" or "冻结读数  F9") then freeze() end
    if paused and R.samples.n>0 then
        local _,value=imgui.slider_int("回看样本",cursor,0,R.samples.n-1)
        cursor=value
        if imgui.button("上一样本") then cursor=math.min(R.samples.n-1,cursor+1) end
        imgui.same_line()
        if imgui.button("下一样本") then cursor=math.max(0,cursor-1) end
        local a=R.get(cursor)
        imgui.text("#"..a.f.."   "..a.t.." ms    "..val(a.anim,1).." F")
        imgui.text(a.name or "—")
        imgui.text("按住  "..a.input)
        imgui.text("坐标  "..xyz(a.pos))
        imgui.text("命中停顿  "..flag(a.hit).."    攻击体  "..val(a.atk))
        imgui.text("受击组  "..(a.sets or "—"))
    end
    if imgui.button("导出两个 CSV  F8") then export() end
    if imgui.button("清空缓存，重试模块  F7") then clear() end
    if notice then imgui.text(notice) end
    imgui.text("缓存  "..R.samples.n.." / 7200    事件  "..R.events.n.." / 4096")
    imgui.text("输入  "..I.status)
    imgui.text("动作  "..(A.full or "—"))
    imgui.text("受击组  "..(B.playerSets or "—"))
    imgui.text("极限闪避检测体  "..val(B.justEscape).."    未绘制  "..val(B.skipped))
    imgui.text("DamageOff  "..flag(A.damageOff).."   IgnoreAttack  "..flag(A.ignoreAttack))
    imgui.text("忽略命中  "..flag(A.ignoreHit).."   复活保护  "..flag(A.revive))
    imgui.text("伤害计时器  "..val(A.noDamage,2).." / "..val(A.ignoreTimer,2))
    imgui.text("HitStop  "..val(A.stopTimer,2).."   延时  "..val(A.stopDelay,2))
    for k,e in pairs(errs) do imgui.text(k.."  "..e) end
    if imgui.tree_node("最近动作切换  /  ms") then
        for i=0,R.actions.n-1 do local e=R.action(i);imgui.text(val(e.t).."   "..e.text) end
        imgui.tree_pop()
    end
    if imgui.tree_node("输入记录  /  ms") then
        for _,e in ipairs(I.history) do imgui.text(val(e.t).."   "..e.text) end
        imgui.tree_pop()
    end
    imgui.tree_pop()
end
local function ui()
    imgui.push_font(font)
    local ok,e=pcall(control)
    imgui.pop_font()
    if not ok then log.error("[CombatLab] "..tostring(e)) end
end
return {frame=frame,ui=ui}


end
local panel=createPanel()
re.on_frame(panel.frame)
re.on_draw_ui(panel.ui)
