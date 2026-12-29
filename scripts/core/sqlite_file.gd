class_name SqliteFile
extends RefCounted
## Reads and writes SQLite 3 database files in plain GDScript (D20, answer to O1), so campaign saves
## open in any SQLite tool and the game needs no add-on. It copies whole tables in and out; it runs no
## SQL. Format reference: https://www.sqlite.org/fileformat2.html
##
## A table is {"name": String, "columns": [[name, type], ...], "rows": [[value, ...], ...]}.
## Values may be null, bool, int, float, String or PackedByteArray.

const PAGE: int = 4096
const MAGIC: String = "SQLite format 3"
const APPLICATION_ID: int = 0x4F424C4D # "OBLM", marks the file as an Omne Bellum save
const LEAF: int = 0x0D
const INTERIOR: int = 0x05
const MAX_LOCAL: int = PAGE - 35 # largest payload kept whole in a table leaf
const MIN_LOCAL: int = (PAGE - 12) * 32 / 255 - 23

# ------------------------------------------------------------------ writing

## Writes to a temporary file first and swaps it in, so a crash can never leave half a save behind.
## Returns an empty string, or what went wrong.
static func write(path: String, tables: Array, user_version: int = 1) -> String:
	var bytes := encode(tables, user_version)
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return "Cannot write %s (%s)." % [temp.get_file(), error_string(FileAccess.get_open_error())]
	file.store_buffer(bytes)
	var failed := file.get_error()
	file.close()
	if failed != OK:
		return "The disk refused the save (%s)." % error_string(failed)
	var swapped := DirAccess.rename_absolute(temp, path)
	return "" if swapped == OK else "Cannot replace %s (%s)." % [path.get_file(), error_string(swapped)]

static func encode(tables: Array, user_version: int = 1) -> PackedByteArray:
	var pages: Array[PackedByteArray] = [PackedByteArray()] # page 1 is filled in last
	var schema: Array = []
	for table in tables:
		var root := _write_tree(pages, table["rows"])
		var columns: PackedStringArray = []
		for c in table["columns"]:
			columns.append("\"%s\" %s" % [c[0], c[1]]) # quoted, because many plain words are reserved in SQL
		schema.append(["table", table["name"], table["name"], root, "CREATE TABLE \"%s\" (%s)" % [table["name"], ", ".join(columns)]])
	var first := _leaf_pages(schema, pages, PAGE - 100)
	assert(first.size() == 1, "The table list must fit on the first page.")
	pages[0] = _page_one(first[0]["cells"], pages.size(), user_version)
	var out := PackedByteArray()
	for p in pages:
		out.append_array(p)
	return out

## Lays rows out in leaf pages, then builds interior pages on top until one root is left.
static func _write_tree(pages: Array[PackedByteArray], rows: Array) -> int:
	var level: Array = [] # [page number, largest rowid]
	for leaf in _leaf_pages(rows, pages, PAGE):
		pages.append(_page(LEAF, leaf["cells"], 0, 0))
		level.append([pages.size(), leaf["last"]])
	while level.size() > 1:
		var groups: Array = [[]]
		var used := 12
		for child in level:
			var cost := 6 + _varint(child[1]).size()
			if used + cost > PAGE:
				groups.append([])
				used = 12
			groups[-1].append(child)
			used += cost
		# An interior page needs at least two children, so the last one borrows from its neighbour
		if groups.size() > 1 and groups[-1].size() == 1:
			groups[-1].push_front(groups[-2].pop_back())
		level = []
		for group in groups:
			var cells: Array[PackedByteArray] = []
			for i in range(group.size() - 1): # the last child is the page's right-most pointer
				var cell := _be32(group[i][0])
				cell.append_array(_varint(group[i][1]))
				cells.append(cell)
			pages.append(_page(INTERIOR, cells, group[-1][0], 0))
			level.append([pages.size(), group[-1][1]])
	return level[0][0]

static func _leaf_pages(rows: Array, pages: Array[PackedByteArray], room: int) -> Array:
	var out: Array = []
	var cells: Array[PackedByteArray] = []
	var used := 8
	for i in range(rows.size()):
		var record := encode_record(rows[i])
		var cell := _varint(record.size())
		cell.append_array(_varint(i + 1))
		if record.size() <= MAX_LOCAL:
			cell.append_array(record)
		else:
			var local := MIN_LOCAL + (record.size() - MIN_LOCAL) % (PAGE - 4)
			if local > MAX_LOCAL:
				local = MIN_LOCAL
			cell.append_array(record.slice(0, local))
			cell.append_array(_be32(_write_overflow(pages, record.slice(local))))
		if used + cell.size() + 2 > room and not cells.is_empty():
			out.append({"cells": cells, "last": i})
			cells = []
			used = 8
		used += cell.size() + 2
		cells.append(cell)
	out.append({"cells": cells, "last": rows.size()})
	return out

static func _write_overflow(pages: Array[PackedByteArray], rest: PackedByteArray) -> int:
	var first := pages.size() + 1
	var at := 0
	while at < rest.size():
		var chunk := rest.slice(at, at + PAGE - 4)
		at += chunk.size()
		var page := _be32(pages.size() + 2 if at < rest.size() else 0)
		page.append_array(chunk)
		page.resize(PAGE)
		pages.append(page)
	return first

## `offset` is 100 on page 1, whose first bytes hold the file header.
static func _page(kind: int, cells: Array[PackedByteArray], right_child: int, offset: int) -> PackedByteArray:
	var page := PackedByteArray()
	page.resize(PAGE)
	var end := PAGE
	var pointers := offset + (12 if kind == INTERIOR else 8)
	# Cells fill the page from its end; joining them once is far quicker than copying byte by byte
	var tail := PackedByteArray()
	for i in range(cells.size() - 1, -1, -1):
		tail.append_array(cells[i])
	var start := PAGE - tail.size()
	var at := start
	for i in range(cells.size() - 1, -1, -1):
		_put16(page, pointers + i * 2, at)
		at += cells[i].size()
	end = start
	page[offset] = kind
	_put16(page, offset + 3, cells.size())
	_put16(page, offset + 5, end)
	if kind == INTERIOR:
		var right := _be32(right_child)
		for k in range(4):
			page[offset + 8 + k] = right[k]
	return page.slice(0, start) + tail if tail.size() > 0 else page

static func _page_one(cells: Array, page_count: int, user_version: int) -> PackedByteArray:
	var typed: Array[PackedByteArray] = []
	typed.assign(cells)
	var page := _page(LEAF, typed, 0, 100)
	var magic := MAGIC.to_ascii_buffer()
	for i in range(magic.size()):
		page[i] = magic[i]
	_put16(page, 16, PAGE)
	for pair in [[18, 1], [19, 1], [21, 64], [22, 32], [23, 32]]:
		page[pair[0]] = pair[1]
	for pair in [[24, 1], [28, page_count], [40, 1], [44, 4], [56, 1], [60, user_version], [68, APPLICATION_ID], [92, 1], [96, 3045000]]:
		var b := _be32(pair[1])
		for k in range(4):
			page[pair[0] + k] = b[k]
	return page

static func encode_record(values: Array) -> PackedByteArray:
	var head := PackedByteArray()
	var body := StreamPeerBuffer.new()
	body.big_endian = true
	for v in values:
		match typeof(v):
			TYPE_NIL:
				head.append(0)
			TYPE_BOOL:
				head.append(9 if v else 8)
			TYPE_INT:
				if v == 0 or v == 1:
					head.append(8 + v)
				elif v >= -128 and v <= 127:
					head.append(1)
					body.put_8(v)
				elif v >= -32768 and v <= 32767:
					head.append(2)
					body.put_16(v)
				elif v >= -2147483648 and v <= 2147483647:
					head.append(4)
					body.put_32(v)
				else:
					head.append(6)
					body.put_64(v)
			TYPE_FLOAT:
				head.append(7)
				body.put_double(v)
			TYPE_PACKED_BYTE_ARRAY:
				head.append_array(_varint(12 + v.size() * 2))
				body.put_data(v)
			_:
				var text := str(v).to_utf8_buffer()
				head.append_array(_varint(13 + text.size() * 2))
				body.put_data(text)
	# The header length counts itself, which only matters near 127 bytes
	var size := head.size() + 1
	if size > 127:
		size += 1
	var out := _varint(size)
	out.append_array(head)
	out.append_array(body.data_array)
	return out

static func _varint(value: int) -> PackedByteArray:
	if value >= 0 and value < 128:
		return PackedByteArray([value])
	var out := PackedByteArray([value & 0x7F])
	value = value >> 7
	while value > 0:
		out.append((value & 0x7F) | 0x80)
		value = value >> 7
	out.reverse()
	return out

static func _be32(v: int) -> PackedByteArray:
	return PackedByteArray([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF])

static func _put16(page: PackedByteArray, at: int, v: int) -> void:
	page[at] = (v >> 8) & 0xFF
	page[at + 1] = v & 0xFF

# ------------------------------------------------------------------ reading

## Returns {"error": String, "user_version": int, "tables": {name: {"columns": [...], "rows": [...]}}}.
## Files that another SQLite tool has rewritten load too, whatever page size it chose.
static func read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failed("Cannot open %s." % path.get_file())
	return decode(file.get_buffer(file.get_length()))

static func _failed(why: String) -> Dictionary:
	return {"error": why, "user_version": 0, "tables": {}}

static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 512 or bytes.slice(0, 15).get_string_from_ascii() != MAGIC:
		return _failed("This is not a SQLite file.")
	var page_size := _u16(bytes, 16)
	if page_size == 1:
		page_size = 65536
	if page_size < 512 or bytes.size() < page_size or bytes.size() % page_size != 0:
		return _failed("The save file is damaged.")
	if bytes[18] > 1 or bytes[19] > 1:
		return _failed("Another program left this save in write-ahead mode. Close it there first.")
	var reader := {"bytes": bytes, "page": page_size, "usable": page_size - bytes[20], "pages": bytes.size() / page_size, "bad": false, "seen": {}}
	var tables: Dictionary = {}
	for row in _read_tree(reader, 1):
		if row.size() < 5 or row[0] != "table" or String(row[1]).begins_with("sqlite_"):
			continue
		var columns := _columns_of(String(row[4]))
		tables[row[1]] = {"columns": columns["names"], "rows": _read_tree(reader, int(row[3]), columns["rowid"])}
	if reader["bad"]:
		return _failed("The save file is damaged.")
	return {"error": "", "user_version": _u32(bytes, 60), "tables": tables}

## Column names from the CREATE statement, and which one is SQLite's own row number, if any.
static func _columns_of(sql: String) -> Dictionary:
	var inside := sql.substr(sql.find("(") + 1)
	inside = inside.substr(0, inside.rfind(")"))
	var names: Array[String] = []
	var rowid := -1
	for part in inside.split(","):
		var words := part.strip_edges().replace("\n", " ").split(" ", false)
		if words.is_empty() or words[0].to_upper() in ["PRIMARY", "UNIQUE", "CHECK", "FOREIGN", "CONSTRAINT"]:
			continue
		if part.to_upper().contains("INTEGER PRIMARY KEY"):
			rowid = names.size()
		names.append(words[0].trim_prefix("\"").trim_suffix("\"").trim_prefix("[").trim_suffix("]").trim_prefix("`").trim_suffix("`"))
	return {"names": names, "rowid": rowid}

static func _read_tree(r: Dictionary, root: int, rowid_column: int = -1) -> Array:
	var rows: Array = []
	var stack: Array[int] = [root]
	while not stack.is_empty():
		var number: int = stack.pop_back()
		if number < 1 or number > int(r["pages"]) or r["seen"].has(number):
			r["bad"] = true
			return rows
		r["seen"][number] = true
		var bytes: PackedByteArray = r["bytes"]
		var base := (number - 1) * int(r["page"])
		var head := base + (100 if number == 1 else 0)
		var kind := bytes[head]
		var count := _u16(bytes, head + 3)
		if kind == INTERIOR:
			# Pushed right to left, so rows come out in order
			stack.append(_u32(bytes, head + 8))
			for i in range(count - 1, -1, -1):
				stack.append(_u32(bytes, base + _u16(bytes, head + 12 + i * 2)))
		elif kind == LEAF:
			for i in range(count):
				var at := base + _u16(bytes, head + 8 + i * 2)
				var size := _read_varint(bytes, at)
				var key := _read_varint(bytes, size.y)
				var row := _decode_record(_payload(r, key.y, size.x))
				if rowid_column >= 0 and rowid_column < row.size() and row[rowid_column] == null:
					row[rowid_column] = key.x
				rows.append(row)
		else:
			r["bad"] = true
			return rows
	return rows

static func _payload(r: Dictionary, at: int, size: int) -> PackedByteArray:
	var bytes: PackedByteArray = r["bytes"]
	var usable := int(r["usable"])
	var most := usable - 35
	if size <= most:
		return bytes.slice(at, at + size)
	var least := (usable - 12) * 32 / 255 - 23
	var local := least + (size - least) % (usable - 4)
	if local > most:
		local = least
	var out := bytes.slice(at, at + local)
	var next := _u32(bytes, at + local)
	while out.size() < size:
		if next < 1 or next > int(r["pages"]):
			r["bad"] = true
			return out
		var base := (next - 1) * int(r["page"])
		out.append_array(bytes.slice(base + 4, base + 4 + mini(usable - 4, size - out.size())))
		next = _u32(bytes, base)
	return out

static func _decode_record(b: PackedByteArray) -> Array:
	var out: Array = []
	if b.is_empty():
		return out
	var head := _read_varint(b, 0)
	var at := head.y
	var body := StreamPeerBuffer.new()
	body.big_endian = true
	body.data_array = b
	body.seek(head.x)
	while at < head.x:
		var t := _read_varint(b, at)
		at = t.y
		match t.x:
			0: out.append(null)
			1: out.append(body.get_8())
			2: out.append(body.get_16())
			3:
				var hi := body.get_8()
				out.append(hi * 65536 + body.get_u16())
			4: out.append(body.get_32())
			5:
				var top := body.get_16()
				out.append(top * 4294967296 + body.get_u32())
			6: out.append(body.get_64())
			7: out.append(body.get_double())
			8: out.append(0)
			9: out.append(1)
			_:
				var length := (t.x - 12) / 2
				var chunk := b.slice(body.get_position(), body.get_position() + length)
				body.seek(body.get_position() + length)
				out.append(chunk.get_string_from_utf8() if t.x % 2 == 1 else chunk)
	return out

## x is the value and y the position after it.
static func _read_varint(b: PackedByteArray, at: int) -> Vector2i:
	var v := 0
	for i in range(9):
		if at >= b.size():
			break
		var c := b[at]
		at += 1
		if i == 8:
			v = (v << 8) | c
			break
		v = (v << 7) | (c & 0x7F)
		if c < 0x80:
			break
	return Vector2i(v, at)

static func _u16(b: PackedByteArray, at: int) -> int:
	return (b[at] << 8) | b[at + 1]

static func _u32(b: PackedByteArray, at: int) -> int:
	return (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3]
