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
