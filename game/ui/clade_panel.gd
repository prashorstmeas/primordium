extends PanelContainer
## Clade panel (MVP_SPEC §9): named clades as rows (colour, name, share of living cells, count,
## mean p/q, bet status) plus the MRCA of all survivors. Also builds the node -> clade map
## that colours cells in the world view.

const WorldView := preload("res://ui/world_view.gd")

var session: RefCounted
var _list := VBoxContainer.new()
var _mrca := Label.new()


func _init() -> void:
	var box := VBoxContainer.new()
	var title := Label.new()
	title.text = "Named clades (your bets)"
	box.add_child(title)
	box.add_child(_list)
	box.add_child(_mrca)
	add_child(box)


## Map each living cell's node to the index of the nearest named ancestor (by naming order).
func clade_map() -> Dictionary:
	var out := {}
	if session == null:
		return out
	var sim: RefCounted = session.sim
	var named: Array = _named_in_order()
	var idx := {}
	for i in named.size():
		idx[named[i]] = i
	var memo := {}
	for k in sim.cells.size():
		var x: int = sim.cells.node[k]
		var path := PackedInt64Array()
		var ci := -1
		while x != -1:
			if memo.has(x):
				ci = memo[x]
				break
			if idx.has(x):
				ci = idx[x]
				break
			path.append(x)
			x = sim.phylo.parent_of(x) if sim.phylo.index.has(x) else -1
		for y in path:
			memo[y] = ci
		out[sim.cells.node[k]] = ci
	return out


func _named_in_order() -> Array:
	var nodes: Array = session.sim.phylo.names.keys()
	nodes.sort()
	return nodes


func refresh(cmap: Dictionary) -> void:
	for ch in _list.get_children():
		ch.queue_free()
	if session == null:
		return
	var sim: RefCounted = session.sim
	var n: int = sim.cells.size()
	var named := _named_in_order()
	var count := PackedInt64Array()
	count.resize(named.size())
	var sum_p := PackedFloat64Array()
	sum_p.resize(named.size())
	var sum_q := PackedFloat64Array()
	sum_q.resize(named.size())
	for k in n:
		var ci: int = cmap.get(sim.cells.node[k], -1)
		if ci >= 0:
			count[ci] += 1
			sum_p[ci] += sim.cells.p[k]
			sum_q[ci] += sim.cells.q[k]
	for i in named.size():
		var row := HBoxContainer.new()
		var sw := ColorRect.new()
		sw.color = WorldView.CLADE_COLOURS[i % WorldView.CLADE_COLOURS.size()]
		sw.custom_minimum_size = Vector2(12, 12)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)
		var lab := Label.new()
		var node: int = named[i]
		var c := count[i]
		var bet: Dictionary = session.bets.get(node, {})
		var bet_text := ""
		if not bet.is_empty():
			bet_text = "   bet at %d%% → pays %d if ≥ 50%%" % [roundi(100.0 * bet["share"]),
					roundi(100.0 * (1.0 - float(bet["share"])))]
		lab.text = "%s   %d cells (%d%%)   p %.2f  q %.2f%s" % [sim.phylo.names[node], c,
				roundi(100.0 * c / maxi(n, 1)), sum_p[i] / maxi(c, 1), sum_q[i] / maxi(c, 1), bet_text]
		row.add_child(lab)
		_list.add_child(row)
	if n > 0:
		var m: int = sim.phylo.mrca(sim.cells.node)
		_mrca.text = "MRCA of all %d survivors: node %d, generation %d" % [n, m, sim.phylo.gen_of(m)]
	else:
		_mrca.text = "No survivors."
