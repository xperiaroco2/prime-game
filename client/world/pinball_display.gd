class_name PinballDisplay
extends Node3D
## The pinball machine's display (#1400; ARCHITECTURE §4.7.63; GDD §3 "The pinball"): this lobby's
## best score and whose it is, and while a game is on its score and balls left, from the own
## ClientModel's ClientPinball alone (PinballState, which everyone gets). PinballViews places it on
## the level's display marker and calls show_state() each step; the text changes only when what it
## shows does (or the language).
##
## - The owner's name is drawn in the owner's body colour (the roster's), found by name:
##   PinballState carries the owner's name, not a peer (kept after the owner left, §7.1.22). Only a
##   name exactly one roster member has gets a colour; an owner gone or a name two members share is
##   drawn in the neutral colour, so no colour is ever a guess.
## - Captions are copy deck keys (`pinball.best`, `pinball.balls`; the raw key
##   shows until the deck has them) with the number after them, never inside a `{placeholder}` a
##   raw key would lose. With no best yet (0: no game scored in this lobby) the top line is
##   `pinball.no_best` alone, never "Best 0" (the engineer's (a) on #1752).
## - The lines fit the art cabinet's screen (SCREEN_M, #1721) and wear the game's UI font and
##   colours (the UI pack's, through the shared theme: BEST_LOOK, LINE_LOOK; the engineer's (a) on
##   #1721), light on the dark screen with no outline. Their sizes' ratio is provisional.
## - The layout (#1760, the decision page's): the best and its owner on top, the big score in the
##   middle, the balls left and the multiplier below; each event's text takes the middle for
##   PinballFeel.TEXT_S (show_moment: the skill shot, the combo, the multiball's launch, the
##   jackpot, a ball saved; from the state: the multiplier's rise, the end-of-ball bonus counting
##   up). Its words are copy deck keys (`pinball.skill_shot`, `.combo`, `.multiball`, `.jackpot`,
##   `.saved`, `.bonus`; raw until the UI lane's rows land) with the number after them.

## The art cabinet's screen, width and height in metres, centred on the Display marker
## (prime-game-art pinball v6 HANDOFF: 66 x 38 cm; its `pinball_screen` surface spans it, #1721).
const SCREEN_M := Vector2(0.66, 0.38)
## The clear border inside the screen's edge, metres: no line reaches the trim.
const SCREEN_MARGIN_M := 0.02
## The lines' largest height in metres per pixel of font, and their font sizes (provisional). The
## four share one pixel size (`shared_pixel`, at most this), so their sizes keep their ratio (only
## a long owner name shrinks alone, _layout).
const PIXEL_M := 0.002
const BEST_SIZE := 44
const NAME_SIZE := 40
const SCORE_SIZE := 80
const GAME_SIZE := 36
## The lines' looks in the shared theme (GameUi.THEME, the UI pack's; the engineer's (a) on
## #1721): the best in the pack's display style, the owner and the game in its line style.
const BEST_LOOK := &"ToyDisplayOnLight"
const LINE_LOOK := &"ToyChipLineOnDarkText"

var best := Label3D.new()
var owner_name := Label3D.new()
## The middle: the score, or an event's text while it shows.
var score := Label3D.new()
## Below: the balls left and the multiplier.
var game := Label3D.new()
## The own mode's goals (PinballRules; the skill shot's and the jackpot's points in their texts),
## or null.
var rules: PinballRules
## The four lines' shared pixel size: PIXEL_M, or less so the four rows fit the screen's height.
var shared_pixel := PIXEL_M

## Each line's row on the screen (metres, the display's plane, y up, centred on the marker),
## best, owner, game, top to bottom: as tall as its line at `shared_pixel`, inside the margin.
var _rows: Array[Rect2] = []

var _model: ClientModel
## What the text shows now: [best, best_name, colour, score, balls_left, multiplier, in_play,
## locale, event text].
var _shown: Array = []
## Seconds since the display began (_process), the event text shown and until when.
var _time := 0.0
var _event := ""
var _event_until := -1.0
## The end-of-ball bonus counting up: its total and when it began (-1: none).
var _bonus := 0
var _bonus_at := -1.0
## The state at the last show_state: [game, multiplier, in_play, balls_left, player]; empty before.
var _last: Array = []


func _init() -> void:
	name = "PinballDisplay"
	var lines: Array[Label3D] = [best, owner_name, score, game]
	var names: Array[String] = ["Best", "Owner", "Score", "Game"]
	var sizes: Array[int] = [BEST_SIZE, NAME_SIZE, SCORE_SIZE, GAME_SIZE]
	for i in lines.size():
		var line := lines[i]
		line.name = names[i]
		line.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		line.pixel_size = PIXEL_M
		line.font_size = sizes[i]
		var look := BEST_LOOK if line == best or line == score else LINE_LOOK
		line.font = ui_font(look)
		line.modulate = GameUi.THEME.get_color(&"font_color", look)
		line.outline_size = 0
		add_child(line)
	_layout()


func _process(delta: float) -> void:
	_time += delta


## Shows `model`'s pinball (null shows nothing), re-texting only on a change. The state's own
## events start their texts here: the multiplier's rise ("x3") and a ball's end (its bonus counting
## up).
func show_state(model: ClientModel) -> void:
	_model = model
	visible = model != null
	if model == null:
		_shown = []
		_last = []
		return
	var pinball := model.pinball
	_state_events(pinball)
	var colour := owner_colour(model, pinball.best_name)
	var now: Array = [
		pinball.best,
		pinball.best_name,
		colour,
		pinball.score,
		pinball.balls_left,
		pinball.multiplier,
		pinball.in_play or pinball.player >= 0,
		TranslationServer.get_locale(),
		event_now(),
	]
	if now == _shown:
		return
	_shown = now
	best.text = best_text(pinball.best)
	owner_name.text = pinball.best_name
	owner_name.modulate = colour
	var playing := now[6] as bool
	var event := now[8] as String
	score.visible = playing or not event.is_empty()
	score.text = event if not event.is_empty() else str(pinball.score)
	game.visible = playing
	game.text = ("%s %d   ×%d" % [tr(&"pinball.balls"), pinball.balls_left, pinball.multiplier])
	_layout()


## Moment `moment` (a decoded PinballMoment, as its ball is drawn there): its text, if it has one,
## takes the middle for TEXT_S. The multiball's launch, then the jackpot, the skill shot, the combo
## and a ball saved; a plain hit has none.
func show_moment(moment: Dictionary) -> void:
	var text := moment_text(moment, rules)
	if text.is_empty():
		return
	_event = text
	_event_until = _time + PinballFeel.TEXT_S
	_bonus_at = -1.0


## The text of `moment` with `goals`' points (null: none shown), or "" for none.
static func moment_text(moment: Dictionary, goals: PinballRules) -> String:
	if moment.get("multiball", false):
		return _words(&"pinball.multiball")
	if moment.get("jackpot", false):
		return _with(_words(&"pinball.jackpot"), goals.jackpot_points if goals else 0, "")
	if moment.get("skill", false):
		return _with(_words(&"pinball.skill_shot"), goals.skill_points if goals else 0, "+")
	if moment.get("combo", false):
		return _words(&"pinball.combo")
	if moment.get("saved", false):
		return _words(&"pinball.saved")
	return ""


## The middle's event text now, or "" for none (the score shows).
func event_now() -> String:
	if _bonus_at >= 0.0:
		var since := _time - _bonus_at
		if since < PinballFeel.TEXT_S:
			var counted := roundi(_bonus * clampf(since / PinballFeel.BONUS_COUNT_S, 0.0, 1.0))
			return "%s %d" % [_words(&"pinball.bonus"), counted]
		_bonus_at = -1.0
	return _event if _time < _event_until else ""


# The state's edges since the last call: the multiplier's rise shows "x<n>"; a ball's end (the
# ball not saved: one ball fewer, or the game over, its bonus added to the score) counts it up.
func _state_events(pinball: ClientPinball) -> void:
	var now: Array = [
		pinball.game_serial(),
		pinball.multiplier,
		pinball.in_play,
		pinball.balls_left,
		pinball.player,
		pinball.score,
	]
	if not _last.is_empty() and now[0] == _last[0]:
		if pinball.multiplier > _last[1]:
			_event = "×%d" % pinball.multiplier
			_event_until = _time + PinballFeel.TEXT_S
			_bonus_at = -1.0
		var ended: bool = _last[4] >= 0 and pinball.player < 0
		if _last[2] and not pinball.in_play and (pinball.balls_left < _last[3] or ended):
			# A ball's end adds its bonus to the score in the same state; a game ended mid-ball (the
			# player walked away) keeps the last ball's bonus but adds nothing: no count.
			var added: int = pinball.score - _last[5]
			if pinball.bonus > 0 and added >= pinball.bonus:
				_bonus = pinball.bonus
				_bonus_at = _time
	_last = now


# Deck key `key`'s words now (the raw key until the deck has it).
static func _words(key: StringName) -> String:
	return String(TranslationServer.translate(key))


static func _with(caption: String, points: int, sign_text: String) -> String:
	return "%s %s%d" % [caption, sign_text, points] if points > 0 else caption


## The top line for the best score `best_score`: the caption and the number, or `pinball.no_best`
## while there is none (0).
static func best_text(best_score: int) -> String:
	if best_score <= 0:
		return _words(&"pinball.no_best")
	return "%s %d" % [_words(&"pinball.best"), best_score]


## Line `index`'s row (0 best, 1 owner, 2 score, 3 game): see _rows.
func row_of(index: int) -> Rect2:
	return _rows[index]


## The screen inside its margin, metres, centred on the marker (y up).
static func inner_screen() -> Rect2:
	var size := SCREEN_M - Vector2.ONE * 2.0 * SCREEN_MARGIN_M
	return Rect2(-size * 0.5, size)


## One row per line, stacked top to bottom and centred, each its line's height (the font's, outline
## included) at `shared_pixel`: the largest pixel size, PIXEL_M at most, at which the stack fits
## the inner screen's height and the best's and the game's texts fit its width, so the four
## shrink together and keep their ratio. Only an owner's name wider than its row shrinks alone.
func _layout() -> void:
	var inner := inner_screen()
	var lines: Array[Label3D] = [best, owner_name, score, game]
	var heights: Array[float] = []
	var total := 0.0
	for line: Label3D in lines:
		var height := font_of(line).get_height(line.font_size) + 2.0 * line.outline_size
		heights.append(height)
		total += height
	shared_pixel = minf(PIXEL_M, inner.size.y / total)
	for line: Label3D in [best, game]:
		var width := text_width(line)
		if width > 0.0:
			shared_pixel = minf(shared_pixel, inner.size.x / width)
	# The score line keeps the shared size for a score; an event text wider than its row shrinks
	# alone, like an owner's name.
	_rows.clear()
	var top := total * shared_pixel * 0.5
	for i in lines.size():
		var height := heights[i] * shared_pixel
		_rows.append(Rect2(inner.position.x, top - height, inner.size.x, height))
		lines[i].position = Vector3(0.0, top - height * 0.5, 0.0)
		lines[i].pixel_size = shared_pixel
		top -= height
	for line: Label3D in [owner_name, score]:
		var width := text_width(line)
		if width > 0.0:
			line.pixel_size = minf(shared_pixel, inner.size.x / width)


## `line`'s text width in font pixels, outline included, as the font Label3D draws with measures it.
static func text_width(line: Label3D) -> float:
	var font := font_of(line)
	var width := font.get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, line.font_size).x
	return width + 2.0 * line.outline_size if not line.text.is_empty() else 0.0


## The font `line` draws with, as Label3D picks it: its own, else the project theme's (a Label3D
## font or the theme's default), else the engine's fallback.
static func font_of(line: Label3D) -> Font:
	if line.font != null:
		return line.font
	var theme := ThemeDB.get_project_theme()
	if theme != null and theme.has_font(&"font", &"Label3D"):
		return theme.get_font(&"font", &"Label3D")
	return ThemeDB.fallback_font


## The colour `best_name` is drawn in: the body colour of the one roster member of that name, else
## neutral() (nobody, an owner gone, or a name two members share).
static func owner_colour(model: ClientModel, best_name: String) -> Color:
	if best_name.is_empty():
		return neutral()
	var found := -1
	for peer: int in model.roster:
		if model.roster[peer].name != best_name:
			continue
		if found >= 0:
			return neutral()
		found = peer
	return BodyColours.of(model.colour_of(found)) if found >= 0 else neutral()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _model != null:
		_shown = []
		show_state(_model)


## The colour of a name nobody's colour belongs to (and of the game line): the line style's text
## colour in the shared theme.
static func neutral() -> Color:
	return GameUi.THEME.get_color(&"font_color", LINE_LOOK)


## The theme's font for `look`, or the engine's fallback when the UI pack's font is CI's Git LFS
## stand-in (a font that maps no character): Label3D then draws the fallback's glyphs, and the
## layout must measure the font it draws with.
static func ui_font(look: StringName) -> Font:
	return GameUi.THEME.get_font(&"font", look) if has_ui_fonts() else ThemeDB.fallback_font


## Whether the UI pack's fonts are here (not CI's Git LFS stand-ins).
static func has_ui_fonts() -> bool:
	return GameUi.THEME.get_font(&"font", BEST_LOOK).has_char("0".unicode_at(0))
