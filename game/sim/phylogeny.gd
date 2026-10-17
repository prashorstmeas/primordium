extends RefCounted
## Phylogeny nodes, prune, MRCA, Newick export (SIM_MODEL §12). Port of phylogeny.py.
## Nodes live in parallel arrays ordered by ascending id. `index` maps id -> position for
## lookups only; nothing iterates over it. Iteration over `names` always goes through sorted keys.

const ROOT := 0
const NO_PARENT := -1

var ids := PackedInt64Array()
var parent := PackedInt64Array()
var birth_tick := PackedInt64Array()
var gen := PackedInt64Array()
# Snapshot of the cell at node birth, for the LUCA card: traits p..m (6 per node), L, n_func.
var traits := PackedFloat64Array()
var L := PackedInt64Array()
var n_func := PackedInt64Array()
var names: Dictionary = {}  # node id -> name
var index: Dictionary = {}  # node id -> position
var next_id := 0
var _unsafe := RegEx.create_from_string("[\\s()\\[\\]':;,]")


func _init() -> void:
	new_node(NO_PARENT, 0, -1, PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0]), 0, 0)  # root


func size() -> int:
	return ids.size()


func new_node(par: int, tick: int, g: int, tr: PackedFloat64Array, l: int, nf: int) -> int:
	var nid := next_id
	next_id += 1
	index[nid] = ids.size()
	ids.append(nid)
	parent.append(par)
	birth_tick.append(tick)
	gen.append(g)
	traits.append_array(tr)
	L.append(l)
	n_func.append(nf)
	return nid


func parent_of(nid: int) -> int:
	return parent[index[nid]]


func gen_of(nid: int) -> int:
	return gen[index[nid]]


func _keep(keep: PackedByteArray) -> void:
	var n := ids.size()
	var j := 0
	for i in n:
		if not keep[i]:
			continue
		if j != i:
			ids[j] = ids[i]
			parent[j] = parent[i]
			birth_tick[j] = birth_tick[i]
			gen[j] = gen[i]
			for t in 6:
				traits[6 * j + t] = traits[6 * i + t]
			L[j] = L[i]
			n_func[j] = n_func[i]
		j += 1
	ids.resize(j)
	parent.resize(j)
	birth_tick.resize(j)
	gen.resize(j)
	traits.resize(6 * j)
	L.resize(j)
	n_func.resize(j)
	index.clear()
	for i in j:
		index[ids[i]] = i


## Drop nodes with no living or named descendant, then collapse unary pass-through nodes.
func prune(living_nodes: PackedInt64Array) -> void:
	var n := ids.size()
	var marked := PackedByteArray()
	marked.resize(n)
	var named := PackedInt64Array(names.keys())
	named.sort()
	var starts := living_nodes.duplicate()
	starts.append_array(named)
	for nid in starts:
		var i: int = index[nid]
		while not marked[i]:
			marked[i] = 1
			var par := parent[i]
			if par == NO_PARENT:
				break
			i = index[par]
	marked[0] = 1
	_keep(marked)

	n = ids.size()
	var n_children := PackedInt64Array()
	n_children.resize(n)
	var only_child := PackedInt64Array()
	only_child.resize(n)
	only_child.fill(-1)
	for i in range(1, n):
		var pi: int = index[parent[i]]
		n_children[pi] += 1
		only_child[pi] = i
	var living: Dictionary = {}
	for nid in living_nodes:
		living[nid] = true
	var keep := PackedByteArray()
	keep.resize(n)
	keep.fill(1)
	for i in range(1, n):
		var nid := ids[i]
		if n_children[i] == 1 and not names.has(nid) and not living.has(nid):
			keep[i] = 0
			parent[only_child[i]] = parent[i]
	_keep(keep)


## Walk up from the lowest-id node, then intersect each other node's path with it.
func mrca(nodes: PackedInt64Array) -> int:
	var path_pos: Dictionary = {}
	var path := PackedInt64Array()
	var x := nodes[0]
	for nid in nodes:
		if nid < x:
			x = nid
	while x != NO_PARENT:
		path_pos[x] = path.size()
		path.append(x)
		x = parent_of(x)
	var best := 0
	for nid in nodes:
		x = nid
		while not path_pos.has(x):
			x = parent_of(x)
		if path_pos[x] > best:
			best = path_pos[x]
	return path[best]


func _label(i: int, children: Array[PackedInt64Array], node_cell: Dictionary) -> String:
	var nid := ids[i]
	if node_cell.has(nid) and children[i].is_empty():
		return "c%d" % node_cell[nid]
	if names.has(nid):
		return _unsafe.sub(names[nid], "_", true)
	return ""


func _suffix(i: int, children: Array[PackedInt64Array], node_cell: Dictionary) -> String:
	if i == 0:
		return _label(i, children, node_cell)
	return "%s:%d" % [_label(i, children, node_cell), gen[i] - gen[index[parent[i]]]]


## Newick of the current (already pruned) tree. `node_cell` maps a living cell's node to its id.
func newick(node_cell: Dictionary) -> String:
	var n := ids.size()
	var children: Array[PackedInt64Array] = []
	children.resize(n)
	for i in n:
		children[i] = PackedInt64Array()
	for i in range(1, n):
		children[index[parent[i]]].append(i)  # ascending, since i ascends
	var out := PackedStringArray()
	var stack: Array[Vector2i] = [Vector2i(0, 0)]  # (node position, next child index); ints only
	while not stack.is_empty():
		var top: Vector2i = stack.pop_back()
		var i := top.x
		var k := top.y
		var kids := children[i]
		if kids.is_empty():
			out.append(_suffix(i, children, node_cell))
			continue
		if k == 0:
			out.append("(")
		elif k < kids.size():
			out.append(",")
		if k < kids.size():
			stack.append(Vector2i(i, k + 1))
			stack.append(Vector2i(kids[k], 0))
		else:
			out.append(")")
			out.append(_suffix(i, children, node_cell))
	out.append(";")
	return "".join(out)
