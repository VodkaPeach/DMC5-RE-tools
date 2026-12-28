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

