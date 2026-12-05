extends RefCounted

const DUEL := {
 "dimensions":Vector2i(26,18),
 "sites":[Vector2i(4,9),Vector2i(21,9),Vector2i(7,5),Vector2i(18,5),Vector2i(8,13),Vector2i(17,13),Vector2i(12,4),Vector2i(13,13)],
 "labels":["Вашингтон","Москва","Балтимор","Тверь","Вестпорт","Южный узел","Северный мост","Южный мост"],
 "starts":[0,1,0,1,-1,-1,-1,-1],
 "roads":[[0,2],[1,3],[0,4],[1,5],[2,6],[3,6],[4,7],[5,7]],
}

const TEAMS := {
 "dimensions":Vector2i(42,28),
 "sites":[Vector2i(5,5),Vector2i(36,5),Vector2i(36,22),Vector2i(5,22),Vector2i(10,8),Vector2i(31,8),Vector2i(31,19),Vector2i(10,19),Vector2i(15,4),Vector2i(26,4),Vector2i(15,23),Vector2i(26,23),Vector2i(17,12),Vector2i(24,12),Vector2i(17,15),Vector2i(24,15),Vector2i(20,7),Vector2i(21,20)],
 "labels":["Вашингтон","Москва","Пекин","Тегеран","Балтимор","Тверь","Тяньцзинь","Кередж","Северный арсенал","Северное депо","Порт Акрей","Порт Ривен","Западный узел","Восточный узел","Западный терминал","Восточный терминал","Перевал Норд","Перевал Зюйд"],
 "starts":[0,1,2,3,0,1,2,3,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1],
 "roads":[[0,4],[1,5],[2,6],[3,7],[4,8],[5,9],[7,10],[6,11],[4,12],[5,13],[7,14],[6,15],[8,16],[9,16],[10,17],[11,17],[12,13],[14,15]],
}

static func terrain_at(kind: String, p: Vector2i) -> int:
 if kind == "duel":
  var x := mini(p.x,25-p.x)
  # Two broad bridges; interior water bends outward between them.
  var inward := 1 if p.y in [7,8,9] else 0
  if x >= 12-inward and p.y not in [3,4,5,12,13,14]:
   return 2
  if (x-6)*(x-6)+(p.y-9)*(p.y-9) < 9:
   return 0
  return 1 if (x*39+p.y*23+x*p.y*9)%21 in [0,1,2,3] else 0
 if kind == "teams":
  var x := mini(p.x,41-p.x)
  var y := mini(p.y,27-p.y)
  # Wide lakes cut the center but leave three distinct entrances.
  if (x >= 19 and y in [0,1,2,3,4,8,9,10]) or (x >= 18 and y in [8,9]):
   return 2
  if ((x-11)*(x-11)*2+(y-4)*(y-4)*5 <= 24) or (x >= 12 and x <= 16 and y in [8,9,10]):
   return 1
  return 1 if (x*13+y*19+x*y*9)%23 < 4 else 0
 return 0
