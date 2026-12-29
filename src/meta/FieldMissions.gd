extends RefCounted

## Calendar and progress rules are independent of the UI and the local clock.
## Save only the latest UTC day and objective counters. A full counter means
## its reward has already been paid.

const DAY_SECONDS := 86400
const DAILY_LIMIT := 3
const DAILY_REWARD := 30
const WEEKLY_REWARD := 100
const DAILY := {
	"play": {"title": "Finish 2 matches", "goal": 2},
	"score": {"title": "Score 10 VP", "goal": 10},
	"deploy": {"title": "Deploy 8 troops", "goal": 8},
	"attack": {"title": "Win 2 attacks", "goal": 2},
}
const WEEKLY := {
	"play": {"title": "Finish 10 matches", "goal": 10},
	"win": {"title": "Win 4 matches", "goal": 4},
}


static func day_at(unix_seconds: float) -> int:
	return floori(unix_seconds / DAY_SECONDS)


static func week_start(day: int) -> int:
	# 1 January 1970 was a Thursday. Each week starts on Monday UTC.
	return day - posmod(day + 3, 7)


static func fresh(day: int) -> Dictionary:
	return {"day": day, "daily": {"play": 0}, "weekly": {"play": 0, "win": 0}}


static func _whole(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value == int(value)


static func valid(board: Dictionary) -> bool:
	if not _whole(board.get("day")) or not board.get("daily") is Dictionary or not board.get("weekly") is Dictionary:
		return false
	if board.daily.is_empty() or board.daily.size() > DAILY_LIMIT or board.weekly.size() != WEEKLY.size():
		return false
	for period in ["daily", "weekly"]:
		var tasks: Dictionary = board[period]
		var rules := DAILY if period == "daily" else WEEKLY
		for id in tasks:
			if not rules.has(id) or not _whole(tasks[id]) or tasks[id] > rules[id].goal:
				return false
	return true


static func refresh(board: Dictionary, day: int) -> bool:
	var last := int(board.day)
	# Clock changes must not reopen a paid day or week.
	if day <= last:
		return false
	if week_start(day) > week_start(last):
		for id in WEEKLY:
			board.weekly[id] = 0
	var daily: Dictionary = board.daily
	for id in daily.keys():
		if daily[id] >= DAILY[id].goal:
			daily.erase(id)
	# Fill empty slots only. A full bank keeps all partial progress.
	var added := mini(day - last, DAILY_LIMIT - daily.size())
	var options := DAILY.keys()
	for i in range(day - added + 1, day + 1):
		var cursor := i % options.size()
		while daily.has(options[cursor]):
			cursor = (cursor + 1) % options.size()
		daily[options[cursor]] = 0
	board.day = day
	return true


## Return one receipt for each objective that moved in this match.
## Unfinished objectives have no payout.
static func advance(board: Dictionary, summary: Dictionary) -> Array[Dictionary]:
	var stats: Dictionary = summary.get("stats", {})
	var gains := {
		"play": 1,
		"score": maxi(0, int(summary.get("vp", 0))),
		"deploy": maxi(0, int(stats.get("units_deployed", 0))),
		"attack": maxi(0, int(stats.get("combats_won", 0))),
		"win": int(bool(summary.get("won", false))),
	}
	var updates: Array[Dictionary] = []
	for period in ["daily", "weekly"]:
		var tasks: Dictionary = board[period]
		var rules := DAILY if period == "daily" else WEEKLY
		for id in tasks:
			var goal: int = rules[id].goal
			var gain := int(gains[id])
			if gain == 0 or tasks[id] >= goal:
				continue
			tasks[id] = mini(goal, int(tasks[id]) + gain)
			var reward := DAILY_REWARD if period == "daily" else WEEKLY_REWARD
			updates.append({
				"period": period, "title": rules[id].title,
				"progress": tasks[id], "goal": goal,
				"reward": reward if tasks[id] == goal else 0,
			})
	return updates
