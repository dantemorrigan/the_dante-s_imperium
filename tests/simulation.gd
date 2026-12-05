extends SceneTree
const Sim = preload("res://game/sim.gd")
var failures := 0

func check(condition: bool, label: String) -> void:
 if condition:
  print("PASS ",label)
 else:
  failures += 1
  printerr("FAIL ",label)

func _initialize() -> void:
 var m = Sim.new()
 var s: Dictionary = m.start()
 check(s.units.size() == 12 and s.sites.size() == 12,"four starts and twelve sites")
 var own := Vector2i(3,4)
 check(not m.command(1,"build",own,"market",[]),"cannot build in rival land")
 check(m.command(0,"build",own,"market",[]),"build on owned land")
 check(not m.command(0,"build",own,"market",[]),"no duplicate building")
 check(not m.command(0,"train",own,"air",[]),"air requires a ready hangar")
 var enemy: Dictionary = s.units[3]
 check(not m.command(0,"order",Vector2i(10,4),"",[enemy.id]),"cannot order rivals")
 var reserve: int = int(s.budget[0][0])
 for i in range(50):
  m.tick(0.1,[])
 check(s.build[0].ready == 1.0 and int(s.budget[0][0]) > reserve,"construction and passive income")
 s.units = []
 m.spawn(0,"armor",Vector2(Sim.SITES[8])+Vector2.ONE*0.5)
 for i in range(27):
  m.tick(0.1,[])
 check(s.sites[8].f == 0,"ground unit captures neutral city")
 var start := Vector2i(10,10)
 var dest := Vector2i(20,10)
 s.units = []
 m.spawn(0,"armor",Vector2(start)+Vector2.ONE*0.5)
 m.route(s.units[0],dest)
 check(s.units[0].path.size() > 0 and not s.units[0].path.any(func(p): return m.terrain[m.idx(p)] == 2),"path avoids water")
 for i in range(1,3):
  s.sites[i].f = 0
 for i in range(462):
  m.tick(0.1,[])
 check(s.winner == 0,"three capitals held deliver victory")
 s = m.start()
 m.spawn(0,"armor",Vector2(12.5,12.5))
 m.spawn(1,"armor",Vector2(13.5,12.5))
 for i in range(65):
  m.tick(0.1,[])
 check(s.units.size()<14,"battle resolves damage and removes defeated units")
 s = m.start()
 for i in range(850):
  m.tick(0.1,[0,1,2,3])
 check(s.time>30 and s.build.size()>0,"bots build and run without clients")
 quit(0 if failures == 0 else 1)
