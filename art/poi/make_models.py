"""Generate original decorative Forma sources for Imperium map landmarks."""
from pathlib import Path
C = {"gravel": (.29,.28,.24), "plinth": (.42,.41,.37), "concrete": (.51,.49,.43),
     "zinc": (.33,.37,.36), "steel": (.20,.24,.23), "glass": (.19,.25,.25),
     "shutter": (.37,.42,.40), "ochre": (.49,.40,.26), "oxide": (.46,.34,.29),
     "timber": (.38,.33,.23), "vent": (.23,.27,.25), "white": (.61,.58,.46)}
ROOT = Path(__file__).parent
def author(name, composition):
    lines=[]
    def add(id, shape, color):
        lines.append(f'{id} = {shape} | mat("{color}",color={C[color]})')
    def box(id, dims, p, color, bv=.0, rot=0):
        expr = f"box{dims}"
        if bv:
            expr += f" | bevel(vertical,{bv})"
        if rot:
            expr += f" | rot{(0,0,rot)}"
        add(id, expr+f" | move{p}", color)
    def cyl(id, r, h, p, color, sides=8, rot=None):
        expr=f"cyl({r},{h},segs={sides})"
        if rot:
            expr+=f" | rot{rot}"
        add(id, expr+f" | move{p}", color)
    def poly(id, points, bottom, top, color):
        add(id, f"extrude2d({points},{bottom},{top})", color)
    poly("recessed_yard",[(-.47,-.32),(-.39,-.44),(.31,-.44),(.47,-.25),(.44,.33),(.31,.43),(-.39,.42),(-.47,.30)],-.033,.024,"gravel")
    composition(box,cyl,poly)
    (ROOT/f'{name}.forma').write_text('\n'.join(lines)+'\n')

def window(b,k,x,y,z,width=.11):
    b(f'window_reveal_{k}',(width+.025,.02,.105),(x,y,z),'steel',.006)
    b(f'window_glass_{k}',(width,.012,.077),(x,y-.009,z),'glass',.004)
    b(f'window_sill_{k}',(width+.026,.035,.012),(x,y-.01,z-.052),'plinth',.003)

def relay(b,c,p):
    b('concrete_slab',(.55,.53,.06),(-.115,.035,.043),'plinth',.045)
    b('relay_hut',(.46,.43,.32),(-.13,.061,.215),'concrete',.029)
    b('roof_flashing',(.515,.485,.057),(-.13,.061,.391),'zinc',.035)
    b('entry_reveal',(.145,.019,.217),(-.232,-.16,.183),'steel',.006)
    b('entry',(.114,.012,.192),(-.232,-.172,.18),'shutter',.007)
    window(b,1,-.027,-.166,.259,.10)
    b('vent',(.113,.080,.066),(-.236,.118,.446),'vent',.01)
    b('mast_slab',(.227,.23,.055),(.265,.175,.038),'plinth',.026)
    c('lower_mast',.020,.38,(.267,.176,.247),'steel',7)
    c('upper_mast',.013,.42,(.267,.176,.618),'zinc',7)
    b('antenna_arm',(.30,.021,.020),(.267,.176,.674),'zinc',.004)
    b('terminal_pole',(.025,.025,.365),(.405,.176,.607),'steel',.005)
    b('terminal_pole_b',(.021,.021,.245),(.118,.176,.622),'steel',.004)
    c('marker_lamp',.022,.025,(.267,.176,.84),'oxide',7)
    b('power_cabinet',(.106,.092,.16),(.279,-.121,.104),'vent',.012)
    b('cabinet_door',(.083,.012,.126),(.279,-.171,.108),'zinc',.005)

def pump(b,c,p):
    b('plinth',(.80,.58,.064),(.005,.028,.049),'plinth',.066)
    b('pump_room',(.385,.342,.26),(-.169,.067,.201),'concrete',.023)
    b('sealed_roof',(.428,.387,.058),(-.169,.067,.343),'zinc',.028)
    b('service_entry',(.101,.020,.183),(-.234,-.113,.171),'steel',.007)
    window(b,1,-.084,-.110,.248,.085)
    for i,x in enumerate((.110,.337)):
        b(f'saddle_{i}',(.093,.20,.09),(x,.076,.114),'steel',.013)
    c('pressure_body',.104,.356,(.222,.076,.234),'shutter',10,(0,90,0))
    c('head_left',.102,.031,(.032,.076,.234),'zinc',10,(0,90,0))
    c('head_right',.102,.031,(.408,.076,.234),'zinc',10,(0,90,0))
    c('neck',.026,.041,(.155,.076,.352),'steel',7)
    c('vent_stem',.020,.109,(.299,.040,.377),'zinc',7)
    b('warning_plate',(.136,.008,.036),(.233,-.030,.25),'ochre',.002)
    b('low_stand',(.232,.111,.035),(.149,-.245,.04),'plinth',.009)
    b('control_housing',(.113,.071,.168),(.13,-.242,.124),'vent',.011)
    b('inspection_panel',(.09,.013,.105),(.131,-.283,.14),'zinc',.004)

def weigh(b,c,p):
    b('office_slab',(.44,.465,.053),(-.198,.099,.037),'plinth',.03)
    b('weigh_office',(.382,.354,.287),(-.204,.128,.203),'concrete',.022)
    b('coping',(.416,.400,.045),(-.204,.128,.364),'zinc',.021)
    b('roller_door',(.131,.019,.168),(-.295,-.056,.191),'shutter',.006)
    window(b,1,-.119,-.058,.257,.098)
    for x,tag in ((-.045,'west'),(.376,'east')):
        for y,side in ((-.218,'south'),(.175,'north')):
            b(f'canopy_post_{tag}_{side}',(.049,.047,.318),(x,y,.185),'steel',.005)
    b('shelter_beam',(.501,.051,.056),(.167,-.221,.344),'steel',.008)
    b('shelter',(.525,.471,.034),(.166,-.020,.392),'zinc',.017)
    for i in range(5):
        b(f'roof_seam_{i}',(.51,.012,.011),(.165,-.216+i*.099,.413),'shutter',.003)
    b('balancer_top',(.323,.128,.032),(.165,-.025,.057),'zinc',.011)
    b('lead_entry',(.339,.088,.024),(.164,-.133,.049),'plinth',.010)
    b('checkpoint_bar',(.219,.025,.028),(.135,-.322,.167),'ochre',.005)
    b('checkpoint_stake',(.027,.031,.147),(.018,-.322,.095),'steel',.004)
    b('spare_crate',(.122,.091,.083),(.361,.277,.064),'timber',.007)
    b('spare_strap',(.018,.094,.084),(.362,.278,.066),'steel',.002)

def depot(b,c,p):
    b('yard_foundation',(.80,.67,.062),(0,.047,.043),'plinth',.05)
    b('warehouse',(.527,.449,.309),(-.086,.096,.212),'concrete',.026)
    b('roof_left',(.485,.288,.053),(-.086,.186,.382),'zinc',.02)
    b('roof_front',(.587,.243,.047),(-.086,.024,.386),'shutter',.018)
    b('door_reveal',(.242,.022,.222),(-.089,-.141,.186),'steel',.01)
    for i in range(7):
        b(f'shutter_tread_{i}',(.218,.014,.021),(-.087,-.154,.102+i*.027),'shutter',.003)
    b('threshold',(.288,.11,.041),(-.084,-.197,.061),'plinth',.016)
    b('annex',(.185,.276,.186),(.261,.095,.134),'vent',.012)
    b('annex_roof',(.214,.304,.033),(.261,.095,.235),'zinc',.014)
    b('cargo_a',(.137,.124,.092),(.267,-.167,.075),'timber',.012)
    b('cargo_b',(.143,.126,.091),(.271,-.175,.166),'oxide',.012)
    b('cargo_c',(.102,.077,.071),(.21,-.292,.058),'timber',.008)
    c('weather_drum',.046,.088,(-.29,-.25,.079),'oxide',8)
    c('drum_band',.048,.013,(-.29,-.25,.081),'steel',8)

for name, design in (('signal_relay',relay),('water_pump',pump),('weigh_station',weigh),('freight_depot',depot)):
    author(name,design)
