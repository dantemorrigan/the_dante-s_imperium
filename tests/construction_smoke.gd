extends SceneTree
const Sim = preload("res://game/sim.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures+=1

func _run() -> void:
 var game := Sim.new()
 game.configure_map("duel")
 game.start()
 var s: Dictionary = game.s
 s.units.clear()
 s.budget[0]=[900.0,900.0,900.0]
 var yard := Vector2i(8,12)
 var north := Vector2i(8,11)
 var rival := Vector2i(9,12)
 s.owner[game.idx(north)]=-1
 s.owner[game.idx(rival)]=1
 check(game.command(0,"build",yard,"barracks",[]),"can build an infantry barracks")
 check(not game.command(0,"train",yard,"infantry",[]),"cannot recruit in unfinished barracks")
 game.influence(.10)
 check(s.owner[game.idx(north)]==-1,"unfinished barracks cannot expand the base")
 var claim := game.build_at(yard)
 claim.ready=1.0
 game.influence(.10)
 check(s.owner[game.idx(north)]==0,"a completed barracks expands borders into neutral land")
 check(s.owner[game.idx(rival)]==1,"base expansion does not overwrite opponent territory")
 check(game.command(0,"train",yard,"infantry",[]) and game.command(0,"train",yard,"grenadier",[]),"both infantry units recruit at ready barracks")
 check(s.units.is_empty(),"orders enter a queue instead of spawning instantly")
 game._tick_production(3.0)
 game._tick_production(4.0)
 check(s.units.size()==2 and s.units.all(func(u):return Vector2i(u.p.floor())!=yard),"queued infantry spawns outside building footprint")
 var start := Vector2i(4,11)
 var finish := Vector2i(7,14)
 var path := Sim.wall_line_cells(start,finish)
 var contiguous := true
 for i in range(path.size()-1):
  contiguous = contiguous and (path[i+1]-path[i]).abs().x+(path[i+1]-path[i]).abs().y==1
  s.owner[game.idx(path[i])]=0
 s.owner[game.idx(finish)]=0
 check(contiguous and path.front()==start and path.back()==finish,"diagonal wall remains an adjacent staircase")
 s.budget[0]=[20.0,40.0,0.0]
 check(game.command(0,"wall_line",start,"wall",[finish.x,finish.y]),"batched wall command places the affordable prefix")
 var wall_count: int = s.build.filter(func(b):return b.kind=="wall").size()
 check(wall_count==2 and s.budget[0][0]==0.0 and s.budget[0][1]==0.0,"two segments charged once each and no overspend")
 s.budget[0]=[90.0,90.0,0.0]
 check(not game.command(0,"wall_line",start,"wall",[999999,finish.y]),"out-of-map endpoint is rejected")
 quit(failures)
