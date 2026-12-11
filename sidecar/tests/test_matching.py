"""E3 temporal matching: one-to-one assignment of new groups to the last applied probe's groups."""

import numpy as np
import pytest

from processing.matching import match_groups, match_similarity, remap


def _unit(rng, k=8, dim=16):
    c = rng.normal(size=(k, dim)).astype(np.float32)
    return c / np.linalg.norm(c, axis=1, keepdims=True)


def test_same_centroids_keep_ids():
    previous = _unit(np.random.default_rng(0))
    np.testing.assert_array_equal(match_groups(previous, previous), np.arange(8))


def test_shuffled_centroids_recover_previous_ids():
    rng = np.random.default_rng(1)
    previous = _unit(rng)
    order = rng.permutation(8)
    current = previous[order] + 0.01 * rng.normal(size=(8, 16)).astype(np.float32)
    # current group i is previous group order[i], so it takes that ID
    np.testing.assert_array_equal(match_groups(current, previous), order)


def test_assignment_is_one_to_one():
    rng = np.random.default_rng(2)
    previous = _unit(rng)
    current = previous.copy()
    current[1] = previous[0] + 0.001  # groups 0 and 1 both closest to previous group 0
    perm = match_groups(current, previous)
    assert sorted(perm.tolist()) == list(range(8))


def test_present_groups_pair_with_present_groups():
    rng = np.random.default_rng(3)
    previous = _unit(rng)
    previous[6:] = 0  # previous probe had six groups
    current = -previous  # every cosine is negative or zero
    current[6:] = 0
    perm = match_groups(current, previous)
    assert set(perm[:6].tolist()) == set(range(6))


def test_remap_moves_labels_attention_and_centroids_together():
    perm = np.array([2, 0, 1, 3, 4, 5, 6, 7], dtype=np.uint8)
    labels = np.array([[0, 1], [2, 3]], dtype=np.uint8)
    attention = np.arange(8, dtype=np.float64)
    centroids = np.eye(8, dtype=np.float32)
    new_labels, new_attention, new_centroids = remap(perm, labels, attention, centroids)
    np.testing.assert_array_equal(new_labels, [[2, 0], [1, 3]])
    assert new_labels.dtype == np.uint8
    for old in range(8):  # group `old` is now called perm[old] and keeps its attention and centroid
        assert new_attention[perm[old]] == attention[old]
        np.testing.assert_array_equal(new_centroids[perm[old]], centroids[old])


def test_match_similarity_of_identical_groups_is_one():
    previous = _unit(np.random.default_rng(3))
    perm = match_groups(previous, previous)
    mean, low = match_similarity(previous, previous, perm)
    assert mean == pytest.approx(1.0) and low == pytest.approx(1.0)


def test_match_similarity_follows_the_assignment():
    rng = np.random.default_rng(4)
    previous = _unit(rng)
    order = rng.permutation(8)
    current = previous[order].copy()
    current[0] = -current[0]  # one group turned into its opposite: cosine -1 with whatever it takes
    perm = match_groups(current, previous)
    mean, low = match_similarity(current, previous, perm)
    pairs = [float(current[i] @ previous[perm[i]]) for i in range(8)]
    assert mean == pytest.approx(np.mean(pairs)) and low == pytest.approx(min(pairs))


def test_match_similarity_ignores_empty_groups():
    previous = _unit(np.random.default_rng(5))
    current = previous.copy()
    current[3] = 0  # group 3 is empty in the new probe: its pair does not count
    perm = match_groups(current, previous)
    mean, low = match_similarity(current, previous, perm)
    assert mean == pytest.approx(1.0) and low == pytest.approx(1.0)


def test_match_similarity_without_shared_groups_is_none():
    empty = np.zeros((8, 16), dtype=np.float32)
    assert match_similarity(empty, empty, np.arange(8)) is None
