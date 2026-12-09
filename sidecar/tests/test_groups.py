"""Optional request field "groups": a fixed count from 2 to 8, or "auto" (chosen per image)."""

import importlib.util

import numpy as np
import pytest

from contract import K, ContractError, parse_request
from processing.grouping import cluster_from, cluster_groups, live_groups
from tests.helpers import metadata, png_bytes, rgb_image


# K-means needs scikit-learn, which CI's light install leaves out (like the other clustering tests).
needs_sklearn = pytest.mark.skipif(importlib.util.find_spec("sklearn") is None, reason="needs scikit-learn")


def _parse(**overrides):
    return parse_request(png_bytes(rgb_image()), metadata(**overrides))


def test_groups_default_to_k():
    assert _parse().groups == K


@pytest.mark.parametrize("value", [2, 5, 8, "auto"])
def test_groups_accepted(value):
    assert _parse(groups=value).groups == value


@pytest.mark.parametrize("value", [1, 9, 0, -3, 4.0, True, "AUTO", None, [3]])
def test_groups_rejected(value):
    with pytest.raises(ContractError) as err:
        _parse(groups=value)
    assert err.value.code == "invalid_input"


def _blobs(count: int, per: int = 30, dim: int = 16, seed: int = 0) -> np.ndarray:
    rng = np.random.default_rng(seed)
    centres = rng.normal(size=(count, dim)) * 10
    return np.concatenate([c + rng.normal(size=(per, dim)) * 0.3 for c in centres]).astype(np.float32)


@needs_sklearn
def test_fixed_count_pads_centroids():
    labels, centroids, k = cluster_groups(_blobs(3), 3)
    assert k == 3 and set(np.unique(labels)) == {0, 1, 2}
    assert centroids.shape == (K, 16) and not centroids[3:].any()


@needs_sklearn
def test_auto_finds_the_number_of_clusters():
    for count in (2, 4, 6):
        labels, centroids, k = cluster_groups(_blobs(count, seed=count), "auto")
        assert k == count, f"{count} blobs gave {k} groups"
        assert labels.max() < count and centroids.shape == (K, 16)


@needs_sklearn
def test_warm_start_keeps_the_groups():
    first = _blobs(4, seed=3)
    labels, centroids, _ = cluster_groups(first, 4)
    # The same scene again, slightly noisier: started from the first probe's groups, every point keeps its group.
    again = first + np.random.default_rng(9).normal(size=first.shape).astype(np.float32) * 0.2
    warm, warm_centroids = cluster_from(again, centroids)
    assert (warm == labels).all()
    assert warm_centroids.shape == (K, 16) and live_groups(warm_centroids) == 4


@needs_sklearn
def test_auto_on_a_blank_image_does_not_fail():
    labels, _, k = cluster_groups(np.zeros((196, 16), dtype=np.float32), "auto")
    assert k == 2 and labels.shape == (196,)
