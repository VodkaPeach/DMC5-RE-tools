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
