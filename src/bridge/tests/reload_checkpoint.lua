local lib = assert(arg[1])
local map = "/Game/Maps/Levels/MapLevel05"
local function obj(address, t)
    t = t or {}
    t.IsValid = function() return true end
    t.GetAddress = function() return address end
    t.GetFullName = t.GetFullName or function() return map .. ".fixture" .. address end
    return t
end
local function str(s) return {ToString = function() return s end} end
local function entries(t)
    function t:ForEach(f)
        for i, v in ipairs(self) do if f(i, {get = function() return v end}) then break end end
    end
    return t
end

local function fixture(is_exit, main_only, duplicate_case)
    local edit = dofile(lib .. "/road_edit.lua")
    local world = obj(100)
    local function get_world() return world end
    local pawn = obj(3, {GetWorld = get_world, GetFullName = function() return map .. ".Pawn" end})
    local level = obj(2, {GetOuter = get_world, GetSelectedActor = function() end, GetGameLevel = function() return 5 end,
        IsCanSave = function() return true end, m_OperationTypeFirst = 8})
    local key, actors, roads = str("test"), {}, entries({})
    local ramp_station = duplicate_case and 239.62383001398 or 159.33057875332
    local function native_ramp(address, id, direction, station)
        return obj(address, {GetWorld = get_world, m_RoadOut = direction, m_RoadSide = -1, m_ConnetData = {
            MainRoadId = {RoadId = 1, DualID = 1}, SubRoadID = {RoadId = id, DualID = id},
            outMainRoadS = station, outIsSubHead = direction}})
    end
    local ramp = native_ramp(70, 2, is_exit, ramp_station)
    local entry = duplicate_case and native_ramp(71, 3, false, 790.12082413344)
    local xodr = '<OpenDRIVE><road id="1"><lanes><laneSection s="0"><right>' ..
        '<lane id="-1" type="driving"><link><successor id="-2"/></link><width sOffset="0" a="3.75"/></lane>' ..
        '</right></laneSection><laneSection s="100"><right><lane id="-2" type="driving"/></right></laneSection></lanes></road></OpenDRIVE>'
    local length_cm = duplicate_case and 100000 or 32000
    for id = 1, 3 do
        local pos = {X = id * 12, Y = 44}
        local geom = {Type = 1, BS = 0, ES = length_cm, BP = {Pos = pos}, EP = {Pos = pos}, DK = 0, DK2 = 0}
        roads[id] = {RoadId = id, CrossSectionKey = key, Geometries = entries({geom}),
            Elevations = {bUseHermite = false,
                ControlPoints = entries({{S = 0, Z = 1000, Tangent = {X = 0, Y = 0}},
                    {S = length_cm, Z = 1200, Tangent = {X = 0, Y = 0}}}),
                Curves = entries({{S = 0, A = 1000, B = 200 / length_cm, C = 0, D = 0}})}}
        local points = entries({{S = 0, T = 0, Point = pos}, {S = length_cm / 100, T = 0, Point = pos}})
        actors[id] = obj(40 + id, {GetWorld = get_world, IsA = function() return true end,
            m_RightRoadID = id, m_LeftRoadID = -1, m_CrossSectionKey = key, m_CrossSectionLaneParam = entries({}),
            m_strOpenDRIVE_Right = str(""), m_strOpenDRIVE_Left = str(""),
            m_RoadCtrParser = {DataRows_Bridge_L = entries({}), DataRows_Bridge_R = entries({}),
                DataRows_Subgrade_L = entries({}), DataRows_Subgrade_R = entries({{X = 0, Y = length_cm / 100}}),
                DataRows_Tunnel = entries({})},
            m_RoadGeomDrawPoints_Right = {RoadGeomDrawPoints_L = points, RoadGeomDrawPoints_R = points}})
    end
    local indexed, busy, physical = true, false, true
    local physical_ramps = {ramp, entry or nil}
    local extra_core, missing_reciprocal = false, false
    local function editor(address)
        local rows = {}
        local function row(id)
            local none = {MainRoadId = -1, RampRoadId = -1}
            rows[id] = rows[id] or {Ramps = entries({}), RampIn = none, RampOut = none}
            return rows[id]
        end
        local ramp_rows = {ForEach = function(_, visit)
            rows = {}
            if indexed then
                for _, object in ipairs({ramp, entry or nil}) do
                    local pair = {MainRoadId = object.m_ConnetData.MainRoadId.RoadId,
                        RampRoadId = object.m_ConnetData.SubRoadID.RoadId, bAsOut = object.m_RoadOut}
                    local list = row(pair.MainRoadId).Ramps
                    list[#list+1] = pair
                    if object == ramp and extra_core then list[#list+1] = pair end
                    if object ~= ramp or not missing_reciprocal then
                        row(pair.RampRoadId)[pair.bAsOut and "RampOut" or "RampIn"] = pair
                    end
                end
            end
            for id, item in pairs(rows) do visit(id, {get = function() return item end}) end
        end}
        return obj(address, {GetWorld = get_world, GetEditRoadId = function() return -1 end, GetEditGeoIndex = function() return -1 end,
            GetOperateType = function() return 1 end, IsDragging = function() return busy end, GetRoadsNeedSync = function() end,
            m_CreateParams = {SelectedCrossSectionKey = key, UsedCrossSectionKey = key},
            m_Core = {Map_Road = roads, EditRoadId = -1, EditGeoIndex = -1, RampManager = {Map_Ramps = ramp_rows}}})
    end
    local builder = editor(10)
    local slots = {}
    for i = 0, 6 do
        slots[i] = obj(80+i, {bValid = false, bAutoSave = false, GameLevel = 5, SlotIndex = i, GameTime = 321,
            FilePath = str("native/test" .. i), ArchiveName = str("save" .. i), SaveTime = {Ticks = 639300000000000031}})
    end
    local archive, saves, loads, selection_calls = obj(6), 0, 0, 0
    function archive:GetGameArchive(auto, lvl, i)
        assert(auto == false and lvl == 5)
        return slots[i]
    end
    local bake = true
    function archive:SaveGameArchive(auto, sandbox, i)
        assert(auto == false and sandbox and not slots[i].bValid)
        saves = saves + 1
        slots[i].bValid = true
        if bake then for _, actor in ipairs(actors) do actor.m_strOpenDRIVE_Right = str(xodr) end end
        return true
    end
    function archive:LoadGameArchive(item)
        assert(item == slots[0])
        loads = loads + 1
        return true
    end
    local resources = obj(9, {GetCrossSections = function() return {{TypeCode = str("target")}} end})
    local engine, road_class = obj(190), obj(191)
    local registry = obj(192, {GetOuter = function() return engine end, m_GameRoad = entries({table.unpack(actors)})})
    local registry_reads = 0
    function FindFirstOf(name)
        if name == "OpenDRIVE_AccessCtrl" then registry_reads = registry_reads + 1 end
        return ({DSGameInstanceSubsystem = archive, ResourceManage = resources, GameEngine = engine,
            OpenDRIVE_AccessCtrl = registry})[name]
    end
    function FindAllOf(name)
        return ({RoadBuildingActor = {builder}, DSGameLevelSubsystem = {level}, DualRoadGeom = actors,
            BaseRampObject = physical and physical_ramps or {}})[name]
    end
    function StaticFindObject(name)
        if name == "/Script/DSGame.DualRoadGeom" then return road_class end
        return {RoadBuilding = function(_, out) out.Result = 0; return builder end}
    end
    local now = 0
    local api = {level_supported = function(s) return s == map end, current_pawn = function() return pawn end,
        clock = function() return now end}
    local function begin(method, params) return edit.begin({method = method, params = params}, pawn, api) end
    local function advance(state, elapsed)
        now = now + (elapsed or 0)
        return edit.advance(state, api)
    end
    local function failure(state, elapsed, reason, saved)
        local ok, err = pcall(advance, state, elapsed)
        assert(not ok and err.code == "E_GAME_STATE", tostring(err))
        edit.complete(state, false, err)
        if reason then assert(err.data.checkpoint.reason == reason and err.data.saved == saved) end
        return err
    end
    local function available() return edit.operation_readback(pawn, "only").available_save_slots end

    local profile = edit.read_profile(pawn, "1").profile
    assert(profile.status == "available" and profile.points[2].z_cm == 1200)
    assert(profile.curves[1].b == 200 / length_cm and profile.radius.status == "unavailable")
    local elevations = roads[1].Elevations
    table.insert(elevations.ControlPoints, 2, {S = 15000, Z = 1110, Tangent = {X = 3600, Y = 3600}})
    function builder:GetElevationPoint_R(id, index, out, range)
        assert(id == 1 and index == 1)
        out.OutR, range.X, range.Y = 149362.35539032, 0, 597449.42156128
    end
    local radius = edit.read_profile(pawn, "1").profile.radius
    assert(radius.status == "available" and radius.points[1].point_index == 1)
    assert(radius.points[1].radius_cm == 149362.35539032 and radius.points[1].min_cm == 0)
    builder.GetElevationPoint_R = nil
    assert(edit.read_profile(pawn, "1").profile.radius.points[1].status == "unavailable")
    table.remove(elevations.ControlPoints, 2)
    elevations.bUseHermite = nil
    assert(edit.read_profile(pawn, "1").profile.status == "unavailable")
    elevations.bUseHermite = false

    if main_only then
        -- WP2 Steam sequence: save only the main road, create an exit,
        -- then rebuild the editor in the same world without retiring its actors.
        local main, exit, extra = table.unpack(actors)
        local main_road, exit_road = roads[1], roads[2]
        actors, roads, indexed, physical = {main}, entries({main_road}), false, false
        registry.m_GameRoad = entries({main})
        builder = editor(10)
        local save = begin("game.save", {capture_checkpoint = true})
        assert(not advance(save))
        local saved = advance(save)
        assert(saved.checkpoint.available)
        local cp = saved._checkpoint
        local function reload(id)
            return begin("game.reload_checkpoint", {checkpoint = cp, save_operation_id = "save", reload_id = id})
        end

        exit.m_strOpenDRIVE_Right = str(xodr)
        actors, roads, indexed, physical = {main, exit}, entries({main_road, exit_road}), true, true
        registry.m_GameRoad = entries({main, exit})
        builder = editor(10)
        local loading = reload("main-only")
        assert(not advance(loading))
        assert(not advance(loading, 500) and registry_reads == 0)

        local replacement = obj(55, setmetatable({}, {__index = main}))
        replacement.GetFullName = function() return map .. ".replacement" end
        actors, roads, indexed = {exit, replacement}, entries({main_road}), false
        registry.m_GameRoad = entries({replacement})
        builder = editor(11)
        local receipt = advance(loading, 500)
        assert(receipt and receipt.reloaded and receipt.topology == "verified" and table.concat(receipt.road_ids) == "1")
        local scoped_reads = registry_reads
        assert(scoped_reads > 0 and #edit.road_actors(nil, nil) == 0 and registry_reads == scoped_reads)
        local readback = edit.operation_readback(pawn, false, "main-only")
        assert(readback.reload_status == "verified" and #readback.roads == 1)
        table.insert(actors, 1, main) -- a retired duplicate of the restored main can also linger
        local visible = edit.road_actors(map, world) -- road.capture / road_list
        assert(#visible == 1 and visible[1] == replacement)
        assert(not next(edit.connections(map, true, world, builder))) -- the retired physical exit is still present
        assert(begin("game.save", {dry_run = true}).ready)
        -- A failed preview can leave the editor core out of sync with the
        -- committed actor even though the checkpoint itself is intact.
        local geometry = main_road.Geometries[1]
        local previous_start = geometry.BP.Pos
        geometry.BP.Pos = {X = previous_start.X + 1000, Y = previous_start.Y}
        builder.GetRoadsNeedSync = function(_, id, flags) flags[1] = {X = id, Y = 1} end
        assert(not pcall(begin, "game.save", {dry_run = true}))
        loading = reload("dirty-core")
        assert(not advance(loading))
        geometry.BP.Pos = previous_start
        builder = editor(111)
        assert(advance(loading, 500).topology == "verified")
        local write = begin("cross_section.select", {template_key = "target"})
        builder.OnCrossSectionKeyChanged = function(_, value)
            selection_calls = selection_calls + 1
            builder.m_CreateParams.SelectedCrossSectionKey = str(value)
        end
        assert(not advance(write))
        assert(advance(write).selected_key == "target" and selection_calls == 1)

        local function expect_scope_error(reason, id)
            local read = edit.operation_readback(pawn, false, "dirty-core")
            local diagnostic = read.topology_differences[1]
            assert(read.reloaded and read.topology == "unverified" and read.readback_error.message:find(reason, 1, true))
            assert(diagnostic.field == "actor_scope" and diagnostic.road_id == id and diagnostic.detail:find(reason, 1, true))
            assert(not pcall(edit.road_actors, map, world))
            assert(not pcall(begin, "game.save", {dry_run = true}))
        end
        registry.m_GameRoad = entries({replacement, exit})
        expect_scope_error("registered_actor_missing_core", "2")
        registry.m_GameRoad = entries({replacement})
        actors[4] = extra
        expect_scope_error("visible_actor_unregistered", "3")
        actors[4] = nil
        local old_name = exit.GetFullName
        exit.GetFullName = function() return map .. ".reused_address" end
        expect_scope_error("visible_actor_unregistered", "2")
        exit.GetFullName = old_name
        registry.m_GameRoad = entries({replacement, extra})
        expect_scope_error("registered_actor_not_visible", "3")
        registry.m_GameRoad = entries({replacement})
        registry.GetOuter = function() return obj(999) end
        expect_scope_error("registry_owner_unavailable")
        registry.GetOuter = function() return engine end

        -- An unrelated interim road reuses the short exit ID, then another
        -- main-only reload retires it too. The old physical exit stays live.
        local interim = obj(56, setmetatable({}, {__index = exit}))
        actors[4], roads[2] = interim, exit_road
        registry.m_GameRoad = entries({replacement, interim})
        assert(#edit.operation_readback(pawn, false).roads == 2)
        local interim_connections = edit.connections(map, true, world, builder)
        loading = reload("main-only-again")
        assert(not advance(loading))
        roads = entries({main_road})
        registry.m_GameRoad = entries({replacement})
        builder = editor(12)
        receipt = advance(loading, 500)
        assert(receipt and receipt.topology == "verified" and #receipt.road_ids == 1)

        -- The new preview claims the same core ID while still unregistered.
        -- The committed reader must reject this transient state, and Submit
        -- must still accept the draft without either surviving old actor.
        local draft = obj(57, setmetatable({}, {__index = exit}))
        actors[5], roads[2] = draft, exit_road
        local ok, diagnostic = pcall(edit.road_actors, map, world)
        assert(not ok and diagnostic.data.reason == "visible_actor_unregistered")
        local preview = edit.road_actors(map, world, false)
        local draft_connections = edit.connections(map, true, world, builder)

        local new_station = ramp_station + 60
        local new_ramp = obj(71, {GetWorld = get_world, m_RoadOut = is_exit, m_ConnetData = {
            MainRoadId = {RoadId = 1}, SubRoadID = {RoadId = 2}, outMainRoadS = new_station, outIsSubHead = is_exit}})
        builder.IsCanPushRoads = function() return true end
        builder.GetRoadsNeedSync = function(_, id, out)
            if id == 2 then out[1] = {get = function() return {X = 2, Y = 1} end} end
        end
        local submitted = 0
        builder.SubmitDualRoads = function(_, flags)
            assert(#flags == 1 and flags[1].X == 2)
            submitted = submitted + 1
            indexed = true
            physical_ramps[2] = new_ramp
            registry.m_GameRoad = entries({replacement, draft})
        end
        local state = {phase = "preview_readback", method = "road.diverge", branch = true, builder = builder,
            pawn = pawn, world = world, level = level, map = map, current_pawn = api.current_pawn,
            before = {[1] = replacement}, stamps = {}, profile = {key = "test"}, params = {parent = 1, side = "Right"}}
        local placed_ok, placed = pcall(advance, state)
        assert(placed_ok, type(placed) == "table" and placed.message or tostring(placed))
        assert(not next(interim_connections), "old ramp leaked when an interim road reused its ID")
        assert(#preview == 2 and preview[2] == draft, "retired actors leaked into the unregistered draft")
        assert(not next(draft_connections))
        assert(submitted == 1 and placed.effect == "applied" and placed.connection_status == "verified")
        assert(#placed.observed_connections == 1 and placed.native_station_m == new_station and placed.ramp_road_id == "2")
        assert(#edit.operation_readback(pawn, false).roads == 2)

        -- A recycled address with a changed identity remains visible and
        -- cannot pass the active topology check as a retired object.
        local old_ramp_name = ramp.GetFullName
        ramp.GetFullName = function() return map .. ".reused_ramp_address" end
        assert(#edit.connections(map, true, world, builder)["1"] == 2)
        ramp.GetFullName = old_ramp_name
        return
    end

    -- Missing roads fail before SaveGameArchive. Lanes may be missing until save bakes them.
    assert(available() == 7)
    actors[1].m_CrossSectionKey = str("inconsistent")
    failure(begin("game.save", {capture_checkpoint = true}), 0, "snapshot_unavailable", false)
    assert(saves == 0 and available() == 7)
    actors[1].m_CrossSectionKey = key
    local save = begin("game.save", {capture_checkpoint = true})
    assert(not advance(save))
    local saved = advance(save)
    assert(saved.saved and saved.checkpoint.available and saved.slot == 1 and available() == 6)
    local cp = assert(saved._checkpoint)
    assert(cp.slot == 0 and cp.identity.ticks == "639300000000000031" and cp.context == "100/10")
    assert(cp.topology.connections["1/2"].station == ramp_station)
    assert(cp.topology.roads["1"].sides.Right.successors == "1:-1:-2")

    local function reload(id)
        return begin("game.reload_checkpoint", {checkpoint = cp, save_operation_id = "save", reload_id = id})
    end
    if duplicate_case then
        local copied_exit = native_ramp(80, 2, true, ramp_station)
        local copied_entry = native_ramp(81, 3, false, 790.12082413344)
        local state = reload("equal-observations")
        assert(not advance(state))
        physical_ramps = {entry, ramp, copied_entry, copied_exit}
        builder = editor(11)
        local loaded = advance(state, 500)
        assert(loaded and loaded.topology == "verified" and #loaded.topology_differences == 0,
            "two persisted ramps with exact duplicate observations must verify")
        local rows = edit.connections(map, false, world, builder)["1"] -- road_get path
        assert(#rows == 2 and rows[1].native_station_m == 790.12082413344 and rows[2].native_station_m == ramp_station)
        assert(#rows[1].core_evidence == 2 and #rows[2].core_evidence == 2)
        assert(#edit.connections(map, true, world, builder)["1"] == 2)
        assert(edit.operation_readback(pawn, false, "equal-observations").reload_status == "verified")
        assert(begin("game.save", {dry_run = true}).ready)

        local address = 11
        local function refuse(label, change, restore)
            state = reload(label)
            assert(not advance(state))
            change()
            address = address + 1
            builder = editor(address)
            local unverified = advance(state, 4000)
            assert(unverified and unverified.reloaded and unverified.topology == "unverified", label)
            local ambiguous
            for _, item in ipairs(unverified.topology_differences) do
                if item.field == "ramp_relationship" and item.ramp_road_id == "2" and item.detail:find("ambiguous") then
                    ambiguous = true
                end
            end
            assert(ambiguous and not pcall(begin, "game.save", {dry_run = true}), label)
            assert(edit.operation_readback(pawn, false, label).topology == "unverified", label)
            restore()
            assert(edit.operation_readback(pawn, false, label).topology == "verified", label)
        end
        refuse("near-station", function() copied_exit.m_ConnetData.outMainRoadS = ramp_station + 1e-9 end,
            function() copied_exit.m_ConnetData.outMainRoadS = ramp_station end)
        refuse("direction", function() copied_exit.m_RoadOut, copied_exit.m_ConnetData.outIsSubHead = false, false end,
            function() copied_exit.m_RoadOut, copied_exit.m_ConnetData.outIsSubHead = true, true end)
        refuse("side", function() copied_exit.m_RoadSide = 1 end, function() copied_exit.m_RoadSide = -1 end)
        refuse("native-index", function() copied_exit.m_ConnetData.SubRoadID.DualID = 999 end,
            function() copied_exit.m_ConnetData.SubRoadID.DualID = 2 end)
        refuse("nonfinite-station", function() copied_exit.m_ConnetData.outMainRoadS = math.huge end,
            function() copied_exit.m_ConnetData.outMainRoadS = ramp_station end)
        refuse("no-reciprocal", function() missing_reciprocal = true end, function() missing_reciprocal = false end)
        refuse("extra-core-row", function() extra_core = true end, function() extra_core = false end)
        return
    end
    local expired = reload("expired")
    slots[0].SaveTime.Ticks = slots[0].SaveTime.Ticks + 1
    assert(failure(expired).data.load_attempted == false and loads == 0)
    slots[0].SaveTime.Ticks = slots[0].SaveTime.Ticks - 1
    local identity = slots[0].SaveTime
    slots[0].SaveTime = nil
    assert(failure(reload("unreadable-slot")).data.load_attempted == false and loads == 0)
    slots[0].SaveTime = identity

    local state = reload("load")
    busy = true
    assert(failure(state).data.load_attempted == false and loads == 0)
    busy = false
    state = reload("load")
    assert(not advance(state) and loads == 1)
    level.m_LoadedGame = {IsValid = function() error("transient loaded object must never be read") end}
    assert(not advance(state, 500)) -- old editor is still active
    assert(not pcall(begin, "game.save", {dry_run = true}))
    builder = editor(11)
    local done = advance(state, 500)
    assert(done.reloaded and done.topology == "verified" and #done.topology_differences == 0 and #done.road_ids == 3)
    assert(done.editor ~= done.previous_editor and done.world == done.previous_world and done.checkpoint_id == "save")
    local persisted = edit.connections(map, true, world, builder)["1"]
    assert(#persisted == 1 and persisted[1].native_station_m == ramp_station) -- saved endpoints and the same physical object survived

    -- Confirmed lane and connection changes report their own differences.
    state = reload("mismatch")
    assert(not advance(state))
    builder = editor(12)
    actors[1].m_strOpenDRIVE_Right = str((xodr:gsub('successor id="%-2"', 'successor id="-3"'):gsub('s="100"', 's="101"')))
    ramp.m_ConnetData.outMainRoadS = ramp_station + 5
    elevations.ControlPoints[2].Tangent.X = 87
    actors[1].m_RoadCtrParser.DataRows_Subgrade_R[1].Y = 27
    assert(not advance(state, 500))
    done = advance(state, 4000)
    assert(done.reloaded and done.topology == "mismatch")
    local fields = {}
    for _, item in ipairs(done.topology_differences) do fields[item.field] = item.kind end
    assert(fields.lane_successors == "mismatch" and fields.cross_section_segments == "mismatch" and fields.ramp_station_m == "mismatch", dofile(lib .. "/json.lua").encode(done.topology_differences))
    assert(fields.longitudinal_profile == "mismatch" and fields.geometry == nil)
    assert(fields.structures == "mismatch")
    assert(edit.operation_readback(pawn, false, "mismatch").topology == "mismatch")
    assert(not pcall(begin, "game.save", {dry_run = true}))

    -- Recovery must be explicit, even after the native data becomes readable.
    actors[1].m_strOpenDRIVE_Right = str(xodr)
    ramp.m_ConnetData.outMainRoadS = ramp_station
    elevations.ControlPoints[2].Tangent.X = 0
    actors[1].m_RoadCtrParser.DataRows_Subgrade_R[1].Y = length_cm / 100
    assert(not pcall(begin, "game.save", {dry_run = true}))
    local recovered = edit.operation_readback(pawn, false, "mismatch")
    assert(recovered.topology == "verified" and recovered.reload_status == "verified")
    assert(begin("game.save", {dry_run = true}).ready)

    state = reload("missing")
    assert(not advance(state))
    builder = editor(13)
    physical = false -- reciprocal direction is still available; the station is not
    actors[1].m_strOpenDRIVE_Right = str("")
    elevations.bUseHermite = nil
    actors[1].m_RoadCtrParser.DataRows_Tunnel = nil
    done = advance(state, 4000)
    assert(done.reloaded and done.topology == "unverified")
    fields = {}
    for _, item in ipairs(done.topology_differences) do fields[item.field] = item.kind end
    assert(fields.ramp_station_m == "unavailable" and fields.opendrive == "unavailable")
    assert(fields.longitudinal_profile == "unavailable")
    assert(fields.structures == "unavailable")
    assert(edit.operation_readback(pawn, false, "missing").topology == "unverified")

    state = reload("retry")
    assert(not advance(state))
    builder = editor(14)
    physical = true
    actors[1].m_strOpenDRIVE_Right = str(xodr)
    elevations.bUseHermite = false
    actors[1].m_RoadCtrParser.DataRows_Tunnel = entries({})
    assert(advance(state, 500).topology == "verified")

    state = reload("opposite-direction")
    assert(not advance(state))
    ramp.m_RoadOut, ramp.m_ConnetData.outIsSubHead = not is_exit, not is_exit
    builder = editor(15)
    done = advance(state, 4000)
    assert(done.topology == "mismatch" and done.topology_differences[1].field == "ramp_direction")

    state = reload("different-parent")
    assert(not advance(state))
    ramp.m_RoadOut, ramp.m_ConnetData.outIsSubHead, ramp.m_ConnetData.MainRoadId.RoadId = is_exit, is_exit, 3
    builder = editor(16)
    done = advance(state, 4000)
    assert(done.topology == "mismatch" and done.topology_differences[1].field == "ramp_relationship")
    ramp.m_ConnetData.MainRoadId.RoadId = 1
    builder = editor(16)
    assert(edit.operation_readback(pawn, false, "different-parent").topology == "verified")

    -- Slot identity and baked readback failure preserve the native save fact.
    slots[1].FilePath = str("")
    save = begin("game.save", {capture_checkpoint = true})
    assert(not advance(save))
    saved = advance(save, 5000)
    assert(saved.saved and saved.slot == 2 and not saved.checkpoint.available and not saved._checkpoint)
    assert(saved.checkpoint.reason == "slot_identity_unverified")
    actors[1].m_strOpenDRIVE_Right, bake = str(""), false
    builder.OnCrossSectionKeyChanged = function() selection_calls = selection_calls + 1 end
    local backup = begin("cross_section.select", {backup = "slot", template_key = "target", capture_checkpoint = true})
    assert(not advance(backup))
    failure(backup, 5000, "saved_topology_unverified", true)
    assert(selection_calls == 0)

    for i = 3, 6 do slots[i].bValid = true end
    assert(available() == 0)
    failure(begin("game.save", {capture_checkpoint = true}))
    failure(begin("cross_section.select", {backup = "slot", template_key = "target", capture_checkpoint = true}))
    assert(selection_calls == 0 and saves == 3 and loads == 6)
end

fixture(true)
fixture(false)
fixture(true, true)
fixture(true, false, true)
