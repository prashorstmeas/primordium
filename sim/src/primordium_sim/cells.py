"""Struct-of-arrays cell storage and compaction (SIM_MODEL §5).

Columns are plain Python lists: the per-cell loop is scalar, and list indexing is much
faster than indexing NumPy arrays one element at a time.
"""

INT_COLS = ("cell_id", "node", "x", "y", "L", "loci", "gen", "shelter_until")
FLOAT_COLS = ("energy", "mass", "p", "q", "h", "r", "s", "m")
COLS = INT_COLS + FLOAT_COLS  # also the canonical per-cell byte order (ARCHITECTURE §4.3)
TRAITS = ("p", "q", "h", "r", "s", "m")


class Cells:
    __slots__ = COLS

    def __init__(self) -> None:
        for c in COLS:
            setattr(self, c, [])

    def __len__(self) -> int:
        return len(self.cell_id)

    def append(self, row: tuple) -> None:
        """Append one cell; `row` is in COLS order."""
        for c, val in zip(COLS, row, strict=True):
            getattr(self, c).append(val)

    def row(self, k: int) -> tuple:
        return tuple(getattr(self, c)[k] for c in COLS)

    def compact(self, dead: list[bool]) -> None:
        """Remove flagged cells, keeping the order of the rest."""
        for c in COLS:
            col = getattr(self, c)
            setattr(self, c, [val for val, d in zip(col, dead, strict=True) if not d])


def popcount(x: int) -> int:
    return x.bit_count()
