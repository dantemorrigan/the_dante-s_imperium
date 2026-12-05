extends SceneTree
const Sim = preload("res://game/sim.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ") + label)
 if not ok:
  failures += 1

func reachable(sim, start: Vector2i) -> bool:
 return sim.sites.all(func(p): return start == p or not sim.astar.get_id_path(start,p).is_empty())

func _run() -> void:
 var sim := Sim.new()
 check(sim.configure_map("duel"),"duel map ID accepted")
 check(sim.width == 40 and sim.height == 28 ,"compact 40x28 arena")
 var s: Dictionary = sim.start()
 check(s.map_id == "duel" and s.units.size() == 6 and sim.active_factions == [0,1],"1v1 starts only two factions")
 check(not s.owner.has(2) and not s.owner.has(3) and s.budget[2] == [0.0,0.0,0.0],"inactive factions own no territory and earn no income")
 check(not sim.command(2,"train",sim.capitals[1],"armor",[]),"inactive faction has no command authority")
 check(reachable(sim,sim.capitals[0]) and reachable(sim,sim.capitals[1]),"every duel city reachable over bridges")
 for i in range(32):
  sim.tick(0.1,[2,3])
 check(s.units.size() == 6 and s.budget[3] == [0.0,0.0,0.0],"inactive slots cannot run as bots")
 s.units.clear()
 sim.spawn(0,"infantry",Vector2(s.sites[1].p)+Vector2(.5,.5))
 for i in range(451):
  sim.influence(.1)
 check(s.sites[1].f==1 and s.winner_team<0,"standing on a headquarters cannot capture it or win")
 s.sites[1].hp=0.0
 sim.tick(.10,[])
 check(s.winner_team==0 and s.ended and s.ruins.any(func(r):return r.kind=="capital"),"destroying the enemy headquarters wins the duel")
 check(not sim.configure_map("invalid") and sim.map_id == "duel","invalid map ID cannot change current map")
 check(sim.configure_map("teams"),"teams map ID accepted")
 check(sim.width == 62 and sim.height == 42 ,"2v2 has larger 62x42 map")
 check(sim.allied(0,3) and sim.allied(1,2) and not sim.allied(0,1),"side assignments are co-located")
 s = sim.start()
 check(s.map_id == "teams" and s.units.size() == 12 and s.sites.size() == 18,"four teams-mode seats spawn on larger distinct terrain")
 check(sim.capitals.all(func(p): return reachable(sim,p)),"all four capitals can reach every city")
 s.time = 26.0
 var site: Dictionary = s.sites[8]
 var center := Vector2(site.p) + Vector2(0.5,0.5)
 s.units.clear()
 sim.spawn(0,"armor",center)
 sim.spawn(3,"armor",center+Vector2(0.2,0))
 for i in range(15):
  sim.tick(0.1,[])
 check(s.units[0].hp == 85 and s.units[1].hp == 85,"allies don't attack each other")
 check(site.prog > 1.0 and site.claim_team == 0,"allies don't contest each other when capturing")
 sim.spawn(1,"armor",center)
 var before: float = site.prog
 sim.influence(0.1)
 check(site.prog < before,"opposing side contests capture")
 s.units.pop_back()
 s.units.remove_at(0)
 for i in range(28):
  sim.tick(0.1,[])
 check(site.f == 3,"allied handover preserves capture progress")
 var allied_hp: int = s.units[0].hp
 s.budget[0] = [400,100,100]
 var operating := {"p":sim.capitals[0]+Vector2i(-1,0),"kind":"silo","f":0,"hp":Sim.BUILD.silo[3],"ready":1.0,"cool":0.0}
 s.build.append(operating)
 check(sim.command(0,"pulse",site.p,"",[]),"ultimate accepts healthy launch center")
 s.time += Sim.ULTIMATE_COUNTDOWN+0.1
 sim._resolve_ultimates()
 check(s.units[0].hp == allied_hp,"ultimate does not damage allies in 2v2")
 s.sites[1].hp=0.0
 sim.tick(.1,[])
 check(not s.ended and s.base_counts[1]==1,"one enemy headquarters remaining keeps team match live")
 s.sites[2].hp=0.0
 sim.tick(.1,[])
 check(s.ended and s.winner_team==0 and s.base_counts[1]==0,"destroying both enemy headquarters wins the team match")
 quit(0 if failures == 0 else 1)
