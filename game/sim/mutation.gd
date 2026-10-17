extends RefCounted
## Division and child mutation, in spec draw order (SIM_MODEL §10, §7). Port of mutation.py.


static func mutation_rate(K: Object, r: float) -> float:
	return K.mu_max - r * (K.mu_max - K.mu_min)


static func clamp01(x: float) -> float:
	if x < 0.0:
		return 0.0
	if x > 1.0:
		return 1.0
	return x


## Mutates `traits` (p q h r s m) in place; returns the new [L, loci].
## Draws, in order: one per locus 0..L-1; one for length change, then (if it fires) one
## for duplicate-vs-delete and, on duplicate, one for the source locus; then per trait
## one "mutates?" draw plus four Irwin-Hall draws if it does.
static func mutate_child(K: Object, rng: RefCounted, mu: float, L: int, loci: int,
		traits: PackedFloat64Array) -> PackedInt64Array:
	var back: float = mu * K.back_mut_frac
	for i in L:
		var u: float = rng.uniform()
		if (loci >> i) & 1:
			if u < mu:
				loci &= ~(1 << i)
		elif u < back:
			loci |= 1 << i

	var p_len: float = mu * K.len_mut_scale
	if not p_len < 1.0:
		p_len = 1.0
	if rng.uniform() < p_len:
		var u2: float = rng.uniform()
		if u2 < 0.5 and L < K.L_max:
			var j: int = rng.randint(L)
			loci |= ((loci >> j) & 1) << L
			L += 1
		elif L > K.L_min:
			loci &= ~(1 << (L - 1))
			L -= 1

	var p_trait: float = mu * K.trait_mut_scale
	if not p_trait < 1.0:
		p_trait = 1.0
	for k in 6:
		if rng.uniform() < p_trait:
			traits[k] = clamp01(traits[k] + K.sigma_trait * rng.irwin_hall())
	return PackedInt64Array([L, loci])
