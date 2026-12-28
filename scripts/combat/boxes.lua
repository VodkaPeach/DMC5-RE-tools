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
