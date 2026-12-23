class_name GameDate
extends RefCounted
## Calendar math on "YYYY-MM-DD" strings (they compare correctly as strings).

const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const WEEKDAYS := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]


static func to_unix(date: String) -> int:
	return Time.get_unix_time_from_datetime_string(date + "T12:00:00")


static func from_unix(t: int) -> String:
	return Time.get_date_string_from_unix_time(t)


static func add_days(date: String, n: int) -> String:
	return from_unix(to_unix(date) + n * 86400)


static func days_between(a: String, b: String) -> int:
	return int(round(float(to_unix(b) - to_unix(a)) / 86400.0))


static func days_in_month(year: int, month: int) -> int:
	if month == 2:
		return 29 if (year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)) else 28
	return 30 if month in [4, 6, 9, 11] else 31


## Adds whole months, clamping the day (Jan 31 + 1 month = Feb 28/29).
static func add_months(date: String, n: int) -> String:
	var p := date.split("-")
	var total := int(p[0]) * 12 + (int(p[1]) - 1) + n
	var y := total / 12
	var m := total % 12 + 1
	return "%04d-%02d-%02d" % [y, m, mini(int(p[2]), days_in_month(y, m))]


static func weekday(date: String) -> int:
	return Time.get_datetime_dict_from_unix_time(to_unix(date))["weekday"]


static func pretty(date: String) -> String:
	var p := date.split("-")
	return "%s %s %d, %s" % [WEEKDAYS[weekday(date)], MONTHS[int(p[1]) - 1], int(p[2]), p[0]]


static func short(date: String) -> String:
	var p := date.split("-")
	return "%s %d '%s" % [MONTHS[int(p[1]) - 1], int(p[2]), p[0].substr(2)]


## Money is stored in cents.
static func money(cents: int) -> String:
	var sign := "-" if cents < 0 else ""
	cents = absi(cents)
	return "%s$%d.%02d" % [sign, cents / 100, cents % 100]
