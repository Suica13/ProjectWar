extends SceneTree
# Run with --headless --path PROJECT --script ABSOLUTE_PATH_TO_THIS_FILE
const Rules = preload("res://scripts/core/map_rules.gd")
const KEY = "ODESSA_TILE"
var failures := 0

func _initialize():
    call_deferred("run")

func check(value, message):
    if not value:
        failures += 1
        print("FAIL ", message)

func clear_lane(map, a: Vector2, b: Vector2) -> bool:
    var probe := PhysicsShapeQueryParameters2D.new()
    var circle := CircleShape2D.new()
    circle.radius = 40.0
    probe.shape = circle
    probe.transform = Transform2D(0.0, a)
    probe.motion = b-a
    probe.collision_mask = 1
    var path = map.get_world_2d().direct_space_state.cast_motion(probe)
    return path.size()==2 and path[0]>=0.999

func check_site(map, bounds: Rect2, label: String):
    # Check collision heights in the actual battle map, including the diagonal neighbors.
    var lo = map.cell_for(bounds.position)
    var hi = map.cell_for(bounds.end-Vector2.ONE*0.01)
    var ground = map.relief.ground(bounds.get_center())
    for y in range(lo.y-1,hi.y+2):
        for x in range(lo.x-1,hi.x+2):
            var z = map.relief.ground(Vector2(x*80+40,y*80+40))
            check(z<60,label+" high ridge beside foundation")
            if lo.x<=x and x<=hi.x and lo.y<=y and y<=hi.y:
                check(z==ground,label+" level footprint and apron")

func test_crest(map, actor):
    var original = actor.position
    var edges := 0
    for y in 100:
        for x in 160:
            var cell := Vector2i(x,y)
            var p := Vector2(x*80+40,y*80+40)
            if map.relief.ground(p)<60: continue
            for axis in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
                if map.relief.ground(p+axis*80)>=60: continue
                check(map.grid.is_point_solid(cell),"AI on steep rim "+str(cell))
                var start = p+axis*42
                actor.position = p+axis*38
                map.relief.after_move(actor,start)
                check(actor.position==start,"ground movement across rim "+str(cell))
                edges+=1
    actor.position = original
    check(edges>300,"ridge perimeter")
    print("Checked ground movement and AI at ",edges," mountain edges")

func run():
    var session = root.get_node("Session")
    session.save_path = "user://odessa-tiles-check.json"
    session.reset_formation()
    session.create_room()
    session.room.team_size = 18
    session.room.enemies = 18
    session.room.faction = false
    check(Rules.catalog(true).any(func(m):return m.id=="ODESSA_01" and m.get("wip",false)),"prior WIP still registered")
    check(Rules.catalog(false).any(func(m):return m.id==KEY),"normal map listing")
    var room = load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate()
    root.add_child(room)
    var menu: OptionButton = room.find_child("MapSelector",true,false)
    var index: int = session.map_catalog.find_custom(func(m):return m.id==KEY)
    if index < 0 or not menu:
        printerr("FAIL no tilemap entry")
        quit(1)
        return
    check("Tilemap" in menu.get_item_text(index),"lobby label")
    menu.select(index)
    menu.item_selected.emit(index)
    var city: Dictionary = session.city
    check(city.id==KEY and session.room.map==KEY and session.room.capacity==18,"select 18v18")
    room.queue_free()
    await process_frame
    check(city.bases.size()==4 and city.points.size()==6 and city.spawns.size()==2,"anchors")
    check(city.terrainChunks.size()==20 and city.sprites.size()==101 and city.obstacles.size()==208,"bake")
    for item in city.terrainChunks + city.sprites:
        var path: String = "res://assets/"+item.file
        check(ResourceLoader.exists(path) and load(path) != null,path)
        if item.has("destroyedFile"):
            check(ResourceLoader.exists("res://assets/"+item.destroyedFile),item.destroyedFile)
    var world = load("res://scripts/battle_world.gd").new()
    root.add_child(world)
    world.set_physics_process(false)
    await physics_frame
    var map = world.city
    check(map.relief != null and map.relief.heights.size()==16000,"elevation field")
    var levels = {}
    for y in 100:
        for x in 160:
            var p := Vector2(x*80+40,y*80+40)
            var z: int = int(map.relief.ground(p))
            levels[z] = levels.get(z,0)+1
            for delta in [Vector2(80,0),Vector2(0,80),Vector2(80,80),Vector2(-80,80)]:
                var other=map.relief.ground(p+delta)
                if max(z,other)<60:check(abs(other-z)<=10,"walkable grade")
    check(levels.size()==6 and levels.has(0) and levels.has(10) and levels.has(20) and levels.has(30) and levels.get(60,0)+levels.get(80,0)==667,"height tiers")
    test_crest(map,world.player)
    for base in city.bases:
        var start = Vector2(base.x + (320 if base.owner == 0 else -320),base.y)
        var key = "hq-"+str(base.id)
        var hq = map.building_sprites[key].sprite
        check((hq.scale*hq.texture.get_size()).is_equal_approx(Vector2(486,486)),"HQ size")
        for flank in [-1,1]:
            var wall = map.building_sprites[key+("-wall-top" if flank < 0 else "-wall-bottom")].sprite
            check(wall.position==Vector2(base.x+(352 if base.owner==0 else -352),base.y+170*flank),"HQ apron "+key)
            check((wall.scale*wall.texture.get_size()).is_equal_approx(Vector2(100,150)),"wall size")
        for target in city.points:
            var pos = Vector2(target.x,target.y)
            check(not map.grid.is_point_solid(map.cell_for(pos)),target.name+" open")
            var route = map.route(start,pos)
            check(not route.is_empty() and route[-1].distance_to(pos)<80,base.name+" to "+target.name)
    for side in [0,1]:
        for i in 18:
            var spawn = world.spawn_position(side,i)
            check(not map.grid.is_point_solid(map.cell_for(spawn)),"spawn "+str(side)+"/"+str(i))
            for target in city.points:
                var pos = Vector2(target.x,target.y)
                var route = map.route(spawn,pos)
                check(not route.is_empty() and route[-1].distance_to(pos)<80,"spawn to "+target.name)
    for deck in [[30,51,15],[115,51,15],[39,93,9],[111,6,9]]:
        for row in [deck[1],deck[1]+1]:
            for col in range(deck[0]-1,deck[0]+deck[2]+1):
                check(not map.grid.is_point_solid(Vector2i(col,row)),"bridge and entrance "+str(Vector2i(col,row)))
    check(map.grid.is_point_solid(map.cell_for(Vector2(6050,4040))),"central massif")
    for pass_cells in [[94,18,94,26],[68,78,68,86]]:
        var a=Vector2i(pass_cells[0],pass_cells[1])
        var b=Vector2i(pass_cells[2],pass_cells[3])
        var route=map.grid.get_id_path(a,b)
        check(not route.is_empty() and route.size()<=11,"open natural pass "+str(a))
    for s in city.sprites:
        var art = map.building_sprites[s.buildingId].sprite
        check(art.position==Vector2(s.x,s.y) and art.rotation==0.0 and (art.scale*art.texture.get_size()).is_equal_approx(Vector2(s.width,s.height)),s.buildingId+" bounds")
        check(map.grid.is_point_solid(map.cell_for(art.position)),s.buildingId+" blocked")
        if s.buildingId.begins_with("wall-"):continue
        var size = Vector2(s.width,s.height)
        check_site(map, Rect2(art.position-size*0.5,size).grow(30),s.buildingId)
    # These two fixed facilities are baked into the ground, outside city.sprites.
    for rect in [Rect2(3726,1267,64,94),Rect2(2386,2458.5,96,99)]:
        check_site(map,Rect2(rect.position*2.5,rect.size*2.5).grow(30),"facility "+str(rect.position))
    var barriers=city.sprites.filter(func(s):return s.buildingId.begins_with("wall-"))
    check(barriers.size()==7,"wall count")
    var destroyed := {}
    for s in barriers:
        var id = s.buildingId
        var item=map.buildings[id]
        for cell in item.nav_cells:
            var loc=Vector2i(cell%160,int(cell/160))
            check(map.relief.ground(map.grid.get_point_position(loc))<60,id+" must not clear the high ridge")
        var left=Vector2(s.x-120,s.y+40)
        var right=Vector2(s.x+120,s.y+40)
        var start=map.cell_for(left)
        var end=map.cell_for(right)
        var closed=map.grid.get_id_path(start,end)
        check(closed.is_empty() or closed.size()>4,id+" closed AI")
        check(item.hp==40000 and not clear_lane(map,left,right),id+" closed physics")
        map.damage_building(item.body,{"type":"shell","damageComponents":{"shell":1000}})
        check(item.hp==39000 and not clear_lane(map,left,right),id+" partial damage")
        map.damage_building(item.body,{"type":"shell","damageComponents":{"shell":39000}})
        await physics_frame
        await physics_frame
        destroyed[id]=true
        check(item.hp==0 and item.body.collision_layer==0 and clear_lane(map,left,right),id+" clear for 80-unit body")
        check(map.grid.get_id_path(start,end).size()==4,id+" direct route after breach")
        check(map.building_sprites[id].sprite.texture==map.props.texture(s.destroyedFile),id+" rubble texture")
        for other in barriers:
            if not destroyed.has(other.buildingId):
                check(map.grid.is_point_solid(map.cell_for(Vector2(other.x,other.y))),"neighbour "+other.buildingId)
        print("BREACH ",id," direct path ",map.grid.get_id_path(start,end).size())
    var count := 0
    for s in city.sprites:
        var key = s.buildingId
        if key.begins_with("wall-"):continue
        var art = map.building_sprites[key].sprite
        map.apply_building_health(key,0)
        check(art.texture==map.props.texture(s.destroyedFile) and (art.scale*art.texture.get_size()).is_equal_approx(Vector2(s.width,s.height)),key+" ruin")
        count+=1
    await physics_frame
    await physics_frame
    for s in city.sprites:
        check(map.buildings[s.buildingId].body.collision_layer==0,s.buildingId+" physics released")
        check(not map.grid.is_point_solid(map.cell_for(Vector2(s.x,s.y))),s.buildingId+" grid released")
    test_crest(map,world.player)
    world.queue_free()
    await process_frame
    session.reset_formation()
    session.create_room()
    session.room.team_size = 18
    session.room.enemies = 18
    session.room.faction = false
    session.select_map(KEY)
    world = load("res://scripts/battle_world.gd").new()
    root.add_child(world)
    world.set_physics_process(false)
    await physics_frame
    check(world.city.buildings["shed-93"].hp>0 and world.city.buildings["wall-S-02"].hp==40000,"clean match")
    world.suspended=false
    for i in 600:
        world._physics_process(1.0/60.0)
    check(world.actors.size()>=36 and world.elapsed>=9.9,"simulation advanced")
    print("ODESSA_TILE_RESULT levels=",levels," buildings=",count," routes=240 bridges=4 actors=",world.actors.size()," seconds=",world.elapsed," failures=",failures)
    world.queue_free()
    await process_frame
    quit(failures)
