extends SceneTree
## Creates the starter 16x16 sprites in art/.
## Each letter below is one pixel; "." is transparent.
##
## Run:  godot --headless --path . -s tools/make_sprites.gd
## It never overwrites a picture that already exists, so your edits are safe.

const COLORS := {
	"g": "5a9e4b", "G": "6fb35c", "d": "2f6b35", "D": "244f2a",
	"b": "8a5a32", "B": "5e3b20", "w": "3a78b5", "W": "7fb2e0",
	"s": "8f8f86", "S": "6b6b63", "k": "1c1c1c", "f": "f0c090",
	"y": "e8d36a", "r": "a8442f", "e": "46803a", "h": "8a9456", "c": "e8dcc0", "i": "cfd6dc",
}

const SPRITES := {
	"buildables/farm": [
		"................", "................", "................", ".......rr.......",
		"......rrrr......", ".....rrrrrr.....", "....rrrrrrrr....", "....bccccccb....",
		"....bccBBccb....", "....bccBBccb....", "................", ".y.y.y.y.y.y.y..",
		".y.y.y.y.y.y.y..", "BBBBBBBBBBBBBBBB", ".y.y.y.y.y.y.y..", "BBBBBBBBBBBBBBBB",
	],
	"buildables/gold_mine": [
		"................", ".......ss.......", "......ssSs......", ".....sssSss.....",
		"....sssssSsss...", "...sssbbbbbssss.", "..sssbkkkkkbsss.", "..ssbkkkkkkkbss.",
		".sssbkkkkkkkbsss", ".sssbkkkyykkbsss", "sssSbkkyyykkbSss", "ssSSbbbbbbbbSSss",
		"sSSsssssssssSSss", "..y.yy....y.y...", ".yyyyyy..yyyyyy.", "................",
	],
	"buildables/lumber_camp": [
		"................", "................", "........ii......", ".......iii......",
		"......ib........", ".....b..........", "....b...........", "................",
		"....bbbbbbbb....", "...cbbbbbbbbc...", "....BBBBBBBB....", "..bbbbbbbbbbbb..",
		".cbbbbbbbbbbbbc.", "..BBBBBBBBBBBB..", "................", "................",
	],
	"buildables/quarry": [
		"................", "..bbbbbbbbbb....", "..b.......k.....", "..b.......k.....",
		"..b......sss....", "..b......sss....", "..b.............", "..b.............",
		"..b....sss......", "..b...sssSs.....", ".bbb..sSSSs.....", ".....sssssssss..",
		"....sSSsssSSSs..", "....sSSSssSSSs..", "...ssssssssssss.", "................",
	],
	"terrain/water": [
		"wwwwwwwwwwwwwwww", "wwwwwwwwwwwwwwww", "wwWWwwwwwwwwwwww", "wWwwWwwwwwwwwwww",
		"wwwwwwwwwwwwwwww", "wwwwwwwwwwWWwwww", "wwwwwwwwwWwwWwww", "wwwwwwwwwwwwwwww",
		"wwwwwwwwwwwwwwww", "wwwwWWwwwwwwwwww", "wwwWwwWwwwwwwwww", "wwwwwwwwwwwwwwww",
		"wwwwwwwwwwwWWwww", "wwwwwwwwwwWwwWww", "wwwwwwwwwwwwwwww", "wwwwwwwwwwwwwwww",
	],
	"ui/sun": [
		"................", ".......y........", ".......y........", "..y.........y...",
		"...y..yyy..y....", ".....yyyyy......", "....yyyyyyy.....", ".yy.yyyyyyy.yy..",
		"....yyyyyyy.....", ".....yyyyy......", "...y..yyy..y....", "..y.........y...",
		".......y........", ".......y........", "................", "................",
	],
	"ui/moon": [
		"................", "................", "......iiii......", "....iiii........",
		"...iiii.........", "...iii..........", "..iiii..........", "..iiii..........",
		"..iiiii.........", "...iiiii......i.", "...iiiiiii..iii.", "....iiiiiiiiii..",
		"......iiiiii....", "................", "................", "................",
	],
	"buildables/states/settlement": [
		"................", "................", "................", "................",
		".......kk.......", "......kbbk......", ".....kbbbbk.....", "....kbbbbbbk....",
		"...kbbbbbbbbk...", "..kkkkkkkkkkkk..", "...kcccccccck...", "...kccckkccck...",
		"...kccckBkcck...", "...kkkkkkkkkk...", "................", "................",
	],
	"buildables/states/city": [
		"................", ".......k........", "......krk.......", ".....krrrk......",
		"....krrrrrk.....", "...krrrrrrrk....", "..kkkkkkkkkkk...", "...kccccccckk...",
		"...kcycccycckrk.", "...kcccccccckrrk", "...kccBBBcckkkkk", "...kccBBBcckcck.",
		"...kccBBBcckcyk.", "...kkkkkkkkkkkk.", "................", "................",
	],
	"settler": [
		"................", "................", "......kkk.......", ".....kyyyk......",
		"....kyyyyyk.....", ".....kfffk......", ".....kfffk..kk..", "....kbbbbbkkcck.",
		"...kfbbbbbfkcck.", "....kbbbbbkkkk..", "....kbbbbbk.....", ".....kBkBk......",
		".....kBkBk......", "....kkk.kkk.....", "................", "................",
	],
	"warrior": [
		"................", "................", "......kkk....k..", ".....kiiik..kik.",
		".....kiiik..kik.", ".....kfffk..kik.", "..kk.kfffk..kik.", ".ksskrrrrrkkkik.",
		".ksskrrrrrffkyk.", ".ksskrrrrrk..k..", "..kk.krrrk......", ".....kBkBk......",
		".....kBkBk......", "....kkk.kkk.....", "................", "................",
	],
}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute("res://art/ui")
	DirAccess.make_dir_recursive_absolute("res://art/buildables/states")
	for sprite_name in SPRITES:
		var path: String = "res://art/%s.png" % sprite_name
		if FileAccess.file_exists(path):
			print("kept    ", path)
			continue
		var rows: Array = SPRITES[sprite_name]
		var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				var letter: String = rows[y][x]
				if letter != ".":
					image.set_pixel(x, y, Color(COLORS[letter]))
		image.save_png(path)
		print("created ", path)
	quit()
