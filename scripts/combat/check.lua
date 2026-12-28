-- Run from the project root with Lua 5.1+ (stubbed REFramework).
local frame,control
re={on_frame=function(f)frame=f end,on_draw_ui=function(f)control=f end}
local buttons,files={},{}
local function noop() end
local lines={}
imgui=setmetatable({
    tree_node=function()return true end,
    checkbox=function(_,v)return false,v end,
    button=function(n)return buttons[n] end,
    text=function(s)lines[#lines+1]=s end,
    get_display_size=function() return {x=1920,y=1080} end,
    slider_int=function(_,v)return false,v end,
    calc_text_size=function(s)return {x=#s*5} end
},{__index=function()return noop end})
draw=setmetatable({},{__index=function()return noop end})
local tick,ts=0,0
os.clock=function()return ts/1000 end
log={error=function(s)error(s)end}
local function getter(_,k,flag)
    local v={get_manualPlayer=_G.pl,get_nowActionNameFull=tick<10 and "Wait" or "Move",
    get_nowActionName="Base",get_cachedMotion=_G.pl,getLayerCount=1,getLayer=_G.pl,
    get_Frame=tick%100,get_EndFrame=100,get_MotionBankID=1,get_MotionID=2,get_cachedWorkRate=_G.pl,
    get_HitStopTimer=tick==11 and 2 or 0,get_HitStopRate=1,get_HitStopDelayTimer=0,
    get_tempStatus=_G.pl,get_cachedHitController=_G.pl,check=false,get_isIgnoreDamgateHit=false,
    get_NoDamageTimer=0,get_ignoreDamageTimer=0,get_isReviveInvincible=false}
    return v[k]
end
pl={call=getter,get_address=function()return 1 end,get_field=noop,get_type_definition=function()
    return {get_full_name=function()return "app.PlayerNero" end}end}
sdk={find_type_definition=function()return {get_field=noop}end,
get_managed_singleton=function()return pl end,get_native_singleton=function(t)return t=="via.Application" and pl end,
call_native_func=function()return true end}
fs={write=function(k,v)files[k]=v end,read=function(k)return files[k] end}
reframework={is_key_down=function(_,k)return buttons[k] end,is_drawing_ui=function()return false end}
dofile("output/CombatLab/CombatLab.lua")
local function step(key)
    tick=tick+1
    ts=ts+16
    if key then buttons[key]=true end
    frame()
    buttons={}
end
for i=1,38 do step() end
step(0x78)
step()
control()
assert(table.concat(lines," "):find("#38 "), "freeze at 38")
step(0x77)
local n=0
for file,v in pairs(files)do
    n=n+1
    if file:match("frames.csv")then
        local _,num=v:gsub("\n","")
        assert(num==39)
        for x in v:gmatch("[^\n]+")do local _,d=x:gsub(",","");assert(d==51) end
    else
        assert(v:find("Wait %-> Move") and v:find("16 ms observed"))
    end
end
assert(n==2)
step(0x78)
step()
step(0x76)
lines={}
control()
assert(table.concat(lines," "):find("1 / 7200"))
print("OK: install, samples, transition, hitstop, freeze, review, 52 columns, export, resume, clear")
