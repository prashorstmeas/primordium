extends RefCounted
## Compiled params (ARCHITECTURE §5). Port of sim/src/primordium_sim/params.py.
## `values` maps key -> int or float (floats decoded from hex, never from decimal text).

const State := preload("res://sim/state.gd")

const FIELD_NAMES: PackedStringArray = ["H2", "CO2", "ALK", "HEAT", "ORG"]
const FORMAT := 1

var values: Dictionary = {}
var minerals := PackedByteArray()  # u8 per site
var fields: Array[PackedFloat64Array] = []  # warmed-up initial fields, f64 per site
var source_sha256 := ""
var compiled_sha256 := ""  # sha256 of the compiled file this was loaded from ("" if built in memory)


static func from_compiled(doc: Dictionary) -> RefCounted:
	assert(int(doc.get("format", -1)) == FORMAT, "unsupported compiled params format")
	var p: RefCounted = load("res://sim/params.gd").new()
	var ints: Dictionary = doc["ints"]
	for k: String in ints:
		p.values[k] = int(ints[k])
	var floats: Dictionary = doc["floats"]
	for k: String in floats:
		p.values[k] = State.hex_to_f64(floats[k])
	p.minerals = Marshalls.base64_to_raw(doc["minerals"])
	var f: Dictionary = doc["fields"]
	for name in FIELD_NAMES:
		p.fields.append(State.b64_to_arr(f[name]))
	p.source_sha256 = String(doc.get("source_sha256", ""))
	return p


static func load_file(path: String) -> RefCounted:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert(doc is Dictionary, "cannot read compiled params at " + path)
	var p: RefCounted = from_compiled(doc)
	p.compiled_sha256 = FileAccess.get_sha256(path)
	return p


static func default_path() -> String:
	return "res://data/params.compiled.json"


## Overrides that don't affect world build (minerals, warm-up). Returns a new object.
func with_values(overrides: Dictionary) -> RefCounted:
	var p: RefCounted = load("res://sim/params.gd").new()
	p.values = values.duplicate()
	for k: String in overrides:
		assert(values.has(k), "unknown params key " + k)
		p.values[k] = overrides[k]
	p.minerals = minerals
	p.fields = fields
	p.source_sha256 = source_sha256
	p.compiled_sha256 = compiled_sha256
	return p
