extends RefCounted

const DUEL := {
 "dimensions":Vector2i(40,28),
 "sites":[Vector2i(6,13),Vector2i(33,13),Vector2i(10,8),Vector2i(29,8),Vector2i(13,20),Vector2i(26,20),Vector2i(19,6),Vector2i(20,21)],
 "labels":["Вашингтон","Москва","Балтимор","Тверь","Вестпорт","Южный узел","Северный мост","Южный мост"],
 "starts":[0,1,0,1,-1,-1,-1,-1],
 "roads":[[0,2],[1,3],[0,4],[1,5],[2,6],[3,6],[4,7],[5,7]],
 "resources":[
  {"p":Vector2i(15,9),"kind":"credits"},{"p":Vector2i(24,9),"kind":"credits"},
  {"p":Vector2i(15,18),"kind":"alloy"},{"p":Vector2i(24,18),"kind":"alloy"},
  {"p":Vector2i(18,21),"kind":"fuel"},{"p":Vector2i(21,21),"kind":"fuel"},
 ],
}

const TEAMS := {
 "dimensions":Vector2i(62,42),
 "sites":[Vector2i(6,7),Vector2i(55,7),Vector2i(55,34),Vector2i(6,34),Vector2i(13,11),Vector2i(48,11),Vector2i(48,30),Vector2i(13,30),Vector2i(23,6),Vector2i(38,6),Vector2i(23,35),Vector2i(38,35),Vector2i(25,17),Vector2i(36,17),Vector2i(25,24),Vector2i(36,24),Vector2i(30,8),Vector2i(31,33)],
 "labels":["Вашингтон","Москва","Пекин","Тегеран","Балтимор","Тверь","Тяньцзинь","Кередж","Северный арсенал","Северное депо","Порт Акрей","Порт Ривен","Западный узел","Восточный узел","Западный терминал","Восточный терминал","Перевал Норд","Перевал Зюйд"],
 "starts":[0,1,2,3,0,1,2,3,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1],
 "roads":[[0,4],[1,5],[2,6],[3,7],[4,8],[5,9],[7,10],[6,11],[4,12],[5,13],[7,14],[6,15],[8,16],[9,16],[10,17],[11,17],[12,13],[14,15]],
 "resources":[
  {"p":Vector2i(19,12),"kind":"credits"},{"p":Vector2i(42,12),"kind":"credits"},
  {"p":Vector2i(19,29),"kind":"credits"},{"p":Vector2i(42,29),"kind":"credits"},
  {"p":Vector2i(25,9),"kind":"alloy"},{"p":Vector2i(36,9),"kind":"alloy"},
  {"p":Vector2i(25,32),"kind":"alloy"},{"p":Vector2i(36,32),"kind":"alloy"},
  {"p":Vector2i(29,20),"kind":"fuel"},{"p":Vector2i(32,21),"kind":"fuel"},
 ],
}

static func terrain_at(kind: String, p: Vector2i) -> int:
 if kind == "duel":
  var x := mini(p.x,39-p.x)
  # Two broad bridges across the river, and dry side lanes for flanking.
  var inward := 1 if p.y in [11,12,13,14,15,16] else 0
  if x >= 18-inward and p.y not in [5,6,7,20,21,22]:
   return 2
  if (x-7)*(x-7)+(p.y-13)*(p.y-13) < 14:
   return 0
  return 1 if (x*39+p.y*23+x*p.y*9)%21 in [0,1,2,3] else 0
 if kind == "teams":
  var x := mini(p.x,61-p.x)
  var y := mini(p.y,41-p.y)
  # The northern, southern, and center corridors have room for different fights.
  if (x >= 28 and ((y <= 5) or (y >= 11 and y <= 18))) or (x >= 27 and y >= 13 and y <= 16):
   return 2
  if ((x-15)*(x-15)*2+(y-6)*(y-6)*4 <= 38) or (x >= 18 and x <= 23 and y in [12,13,14]):
   return 1
  return 1 if (x*13+y*19+x*y*9)%23 < 4 else 0
 return 0
