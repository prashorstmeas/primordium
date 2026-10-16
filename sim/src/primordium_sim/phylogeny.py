"""Phylogeny nodes, prune, MRCA, Newick export (SIM_MODEL §12).

Nodes live in parallel lists ordered by ascending id (ids only ever grow, and pruning keeps
order). `index` maps id -> position for lookups only; nothing iterates over it.
"""

import re

ROOT = 0
NO_PARENT = -1
NODE_TRAITS = ("p", "q", "h", "r", "s", "m")
_NEWICK_UNSAFE = re.compile(r"[\s()\[\]':;,]")


class Phylogeny:
    def __init__(self) -> None:
        self.ids: list[int] = []
        self.parent: list[int] = []
        self.birth_tick: list[int] = []
        self.gen: list[int] = []
        # Snapshot of the cell at node birth, for the LUCA card: traits p..m, L, n_func.
        self.traits: list[tuple[float, ...]] = []
        self.L: list[int] = []
        self.n_func: list[int] = []
        self.names: dict[int, str] = {}
        self.index: dict[int, int] = {}
        self.next_id = 0
        self.new_node(NO_PARENT, 0, -1, (0.0,) * 6, 0, 0)  # synthetic root, gen -1

    def __len__(self) -> int:
        return len(self.ids)

    def new_node(self, parent: int, tick: int, gen: int, traits: tuple, L: int, n_func: int) -> int:
        nid = self.next_id
        self.next_id += 1
        self.index[nid] = len(self.ids)
        self.ids.append(nid)
        self.parent.append(parent)
        self.birth_tick.append(tick)
        self.gen.append(gen)
        self.traits.append(traits)
        self.L.append(L)
        self.n_func.append(n_func)
        return nid

    def parent_of(self, nid: int) -> int:
        return self.parent[self.index[nid]]

    def gen_of(self, nid: int) -> int:
        return self.gen[self.index[nid]]

    # --- prune -------------------------------------------------------------------------

    def _keep(self, keep: list[bool]) -> None:
        cols = ("ids", "parent", "birth_tick", "gen", "traits", "L", "n_func")
        for c in cols:
            col = getattr(self, c)
            setattr(self, c, [v for v, k in zip(col, keep, strict=True) if k])
        self.index = {nid: i for i, nid in enumerate(self.ids)}

    def prune(self, living_nodes: list[int]) -> None:
        """Drop nodes with no living or named descendant, then collapse unary pass-through nodes."""
        n = len(self.ids)
        marked = [False] * n
        named = sorted(self.names)
        for nid in list(living_nodes) + named:
            i = self.index[nid]
            while not marked[i]:
                marked[i] = True
                par = self.parent[i]
                if par == NO_PARENT:
                    break
                i = self.index[par]
        marked[0] = True
        self._keep(marked)

        n = len(self.ids)
        n_children = [0] * n
        only_child = [-1] * n
        for i in range(1, n):
            pi = self.index[self.parent[i]]
            n_children[pi] += 1
            only_child[pi] = i
        living = set(living_nodes)
        keep = [True] * n
        for i in range(1, n):
            nid = self.ids[i]
            if n_children[i] == 1 and nid not in self.names and nid not in living:
                keep[i] = False
                self.parent[only_child[i]] = self.parent[i]
        self._keep(keep)

    # --- queries -----------------------------------------------------------------------

    def mrca(self, nodes: list[int]) -> int:
        """Walk up from the lowest-id node, then intersect each other node's path with it."""
        path_pos: dict[int, int] = {}
        path: list[int] = []
        x = min(nodes)
        while x != NO_PARENT:
            path_pos[x] = len(path)
            path.append(x)
            x = self.parent_of(x)
        best = 0
        for nid in nodes:
            x = nid
            while x not in path_pos:
                x = self.parent_of(x)
            if path_pos[x] > best:
                best = path_pos[x]
        return path[best]

    def newick(self, node_cell: dict[int, int]) -> str:
        """Newick of the current (already pruned) tree. `node_cell` maps a living cell's node to its id."""
        n = len(self.ids)
        children: list[list[int]] = [[] for _ in range(n)]
        for i in range(1, n):
            children[self.index[self.parent[i]]].append(i)  # ascending, since i ascends

        def label(i: int) -> str:
            nid = self.ids[i]
            if nid in node_cell and not children[i]:
                return f"c{node_cell[nid]}"
            if nid in self.names:
                return _NEWICK_UNSAFE.sub("_", self.names[nid])
            return ""

        def suffix(i: int) -> str:
            if i == 0:
                return label(i)
            return f"{label(i)}:{self.gen[i] - self.gen[self.index[self.parent[i]]]}"

        out: list[str] = []
        stack: list[tuple[int, int]] = [(0, 0)]  # (node position, next child index)
        while stack:
            i, k = stack.pop()
            kids = children[i]
            if not kids:
                out.append(suffix(i))
                continue
            if k == 0:
                out.append("(")
            elif k < len(kids):
                out.append(",")
            if k < len(kids):
                stack.append((i, k + 1))
                stack.append((kids[k], 0))
            else:
                out.append(")")
                out.append(suffix(i))
        out.append(";")
        return "".join(out)
