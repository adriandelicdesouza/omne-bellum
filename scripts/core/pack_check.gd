class_name PackCheck
extends RefCounted
## Checks an era pack against schemas/era_pack.schema.json (D8). Reads the part of JSON Schema that file
## uses; tools/check_schemas.py is its twin and runs in the repository's gate. Problems come back in
## plain words, so somebody writing a pack can put them right.

const SCHEMA_PATH: String = "res://schemas/era_pack.schema.json"

static var _schema: Dictionary = {}

static func problems(data: Variant) -> PackedStringArray:
	if not data is Dictionary:
		return ["it is not a JSON object"]
	if _schema.is_empty():
		_schema = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))
	var out: PackedStringArray = []
	_check(data, _schema, "", out)
	_check_weapon_names(data, out)
	return out

static func _check(val: Variant, rule: Dictionary, where: String, out: PackedStringArray) -> void:
	match String(rule.get("type", "")):
		"object":
			if not val is Dictionary:
				out.append("'%s' must be an object" % where)
				return
			var prefix := where + "." if not where.is_empty() else ""
			for key in rule.get("required", []):
				if not val.has(key):
					out.append("'%s%s' is missing" % [prefix, key])
			if val.size() < int(rule.get("minProperties", 0)):
				out.append("'%s' must not be empty" % where)
			var known: Dictionary = rule.get("properties", {})
			var extra: Variant = rule.get("additionalProperties", true)
			for key in val:
				if known.has(key):
					_check(val[key], known[key], prefix + String(key), out)
				elif extra is Dictionary:
					_check(val[key], extra, prefix + String(key), out)
				elif not extra:
					out.append("'%s%s' is not a known field" % [prefix, key])
		"array":
			if not val is Array:
				out.append("'%s' must be a list" % where)
				return
			if val.size() < int(rule.get("minItems", 0)) or val.size() > int(rule.get("maxItems", val.size())):
				out.append("'%s' has the wrong number of entries" % where)
			for i in range(val.size()):
				_check(val[i], rule.get("items", {}), "%s[%d]" % [where, i], out)
		"string":
			if not val is String or (val as String).strip_edges().length() < int(rule.get("minLength", 0)):
				out.append("'%s' must be a non-empty string" % where)
			elif rule.has("enum") and not (rule["enum"] as Array).has(val):
				out.append("'%s' must be one of %s" % [where, ", ".join(PackedStringArray(rule["enum"]))])
			elif rule.has("pattern") and RegEx.create_from_string(rule["pattern"]).search(val) == null:
				out.append("'%s' must match %s" % [where, rule["pattern"]])
		"boolean":
			if not val is bool:
				out.append("'%s' must be true or false" % where)
		"number":
			if not (val is float or val is int):
				out.append("'%s' must be a number" % where)
			elif val < float(rule.get("minimum", -INF)) or val > float(rule.get("maximum", INF)):
				out.append("'%s' is out of range" % where)
			elif rule.has("exclusiveMinimum") and val <= float(rule["exclusiveMinimum"]):
				out.append("'%s' must be above %s" % [where, rule["exclusiveMinimum"]])

## What a schema can't say: every weapon that is described or carried is in the pool.
static func _check_weapon_names(data: Dictionary, out: PackedStringArray) -> void:
	var pool: Array = data["weapon_pool"] if data.get("weapon_pool") is Array else []
	if data.get("weapons") is Dictionary:
		for id in data["weapons"]:
			if not pool.has(id):
				out.append("'weapons.%s' is not listed in 'weapon_pool'" % id)
	if data.get("loadout") is Dictionary:
		for side in data["loadout"]:
			if data["loadout"][side] is Dictionary:
				for role in data["loadout"][side]:
					if not pool.has(data["loadout"][side][role]):
						out.append("'loadout.%s.%s' is not listed in 'weapon_pool'" % [side, role])
