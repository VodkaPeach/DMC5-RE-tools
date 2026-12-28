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
