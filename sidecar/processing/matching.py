"""Temporal color matching (E3, plan p.9): keep group IDs stable across nearby probes.

The client sends, per model, the probe_id of the last result it applied
(match_against). The new probe's groups are matched one-to-one to that probe's
groups by cosine similarity of their centroids, and take over their IDs.
Numpy only, so CI tests it.
"""

from functools import lru_cache
from itertools import permutations

import numpy as np

# Below any cosine: a group present in both probes pairs with another present group first.
_EMPTY = -2.0


@lru_cache(maxsize=None)
def _permutations(k: int) -> np.ndarray:
    return np.array(list(permutations(range(k))), dtype=np.intp)


def match_groups(current: np.ndarray, previous: np.ndarray) -> np.ndarray:
    """perm[i] = the previous group ID that current group i takes.

    Both are (K, D) centroids indexed by group ID; empty groups are zero rows.
    The assignment maximizes the total cosine similarity (what the Hungarian
    algorithm solves); for K = 8 the 40 320 permutations are checked directly.
    Ties keep the current IDs.
    """
    def unit(c):
        norms = np.linalg.norm(c, axis=1, keepdims=True)
        return c / np.where(norms > 0, norms, 1), norms[:, 0] == 0

    cur, cur_empty = unit(np.asarray(current, dtype=np.float64))
    prev, prev_empty = unit(np.asarray(previous, dtype=np.float64))
    similarity = np.where(cur_empty[:, None] | prev_empty[None, :], _EMPTY, cur @ prev.T)
    perms = _permutations(len(similarity))
    totals = similarity[np.arange(len(similarity)), perms].sum(axis=1)
    return perms[int(totals.argmax())].astype(np.uint8)  # the identity is first, so it wins ties


def match_similarity(current: np.ndarray, previous: np.ndarray, perm: np.ndarray) -> tuple[float, float] | None:
    """Mean and lowest cosine similarity of the matched pairs (current group i, previous group perm[i]).

    Only pairs where both groups are present count; None when there is none. How alike the groups that
    kept a color are: near 1 for the same surfaces, lower when a color moved to different content (A7).
    """
    cur = np.asarray(current, dtype=np.float64)
    prev = np.asarray(previous, dtype=np.float64)[np.asarray(perm, dtype=np.intp)]
    cur_norm = np.linalg.norm(cur, axis=1)
    prev_norm = np.linalg.norm(prev, axis=1)
    live = (cur_norm > 0) & (prev_norm > 0)
    if not live.any():
        return None
    cosines = (cur[live] * prev[live]).sum(axis=1) / (cur_norm[live] * prev_norm[live])
    return float(cosines.mean()), float(cosines.min())


def remap(perm: np.ndarray, labels: np.ndarray, attention: np.ndarray, centroids: np.ndarray):
    """Rename group i to perm[i] in the label map, the attention and the centroids."""
    new_attention = np.zeros_like(attention)
    new_attention[perm] = attention
    new_centroids = np.zeros_like(centroids)
    new_centroids[perm] = centroids
    return perm[labels], new_attention, new_centroids
