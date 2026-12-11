"""E3 through RealBackend with a fake encoder: A7 behaviour without downloading a model.

Skipped without torch and scikit-learn (RealBackend imports torch; grouping uses K-means).
"""

import numpy as np
import pytest

pytest.importorskip("torch")
pytest.importorskip("sklearn")

from contract import ProbeRequest  # noqa: E402
from models.base import EncoderOutput  # noqa: E402
from models.dinov2 import RealBackend  # noqa: E402
from processing.grouping import decode_label_png  # noqa: E402
from processing.history import ProbeHistory  # noqa: E402


class FakeEncoder:
    """Each 14x14 patch's red value // 30 is its class; features are one-hot classes,
    attention is (class + 1) / 100, so a class's group and attention are known."""

    grid = 16
    device = "cpu"

    def __init__(self, model_id):
        self.model_id = model_id

    def synchronize(self):
        pass

    def encode(self, image):
        classes = image[::14, ::14, 0] // 30
        features = np.eye(8, dtype=np.float32)[classes.ravel()]
        return EncoderOutput(features, ((classes + 1) / 100).astype(np.float32), 1.0)


def _image(flip=False):
    rows = np.repeat(np.arange(8), 2)  # 16 patch rows, class = band
    classes = np.repeat(rows[:, None], 16, axis=1)
    if flip:
        classes = classes[::-1]
    image = np.zeros((224, 224, 3), dtype=np.uint8)
    image[..., 0] = np.kron(classes * 30, np.ones((14, 14), dtype=int))
    return image


def _req(probe_id, image, match=None, models=("a",), reset=False):
    return ProbeRequest(probe_id, "s", list(models), match or {}, reset, image)


def _class_ids(result, image):
    """Group ID of each class, read at a pixel of that class."""
    labels = decode_label_png(result["cluster_map_png_base64"])
    classes = image[..., 0] // 30
    return [int(labels[classes == c][0]) for c in range(8)]


@pytest.fixture
def backend():
    return RealBackend([FakeEncoder("a"), FakeEncoder("b")], ProbeHistory())


def test_nearby_probe_keeps_group_ids(backend):
    image, flipped = _image(), _image(flip=True)  # height ordering alone renumbers every group
    first = backend.handle(_req("p1", image), "valid")["results"][0]
    unmatched = backend.handle(_req("p2", flipped), "valid")["results"][0]
    assert _class_ids(unmatched, flipped) != _class_ids(first, image)

    matched = backend.handle(_req("p3", flipped, {"a": "p1"}), "valid")["results"][0]
    assert matched["matched_to"] == "p1"
    assert _class_ids(matched, flipped) == _class_ids(first, image)
    assert matched["attention"] == first["attention"]  # attention follows its group
    assert matched["timings_ms"]["match"] is not None


def test_discarded_late_result_does_not_change_colors(backend):
    first = backend.handle(_req("p1", _image()), "valid")["results"][0]
    backend.handle(_req("p2-late", _image(flip=True)), "valid")  # client discards it
    nxt = backend.handle(_req("p3", _image(flip=True), {"a": "p1"}), "valid")["results"][0]
    assert nxt["matched_to"] == "p1"
    assert _class_ids(nxt, _image(flip=True)) == _class_ids(first, _image())


def test_matching_chains_through_applied_probes(backend):
    first = backend.handle(_req("p1", _image()), "valid")["results"][0]
    backend.handle(_req("p2", _image(flip=True), {"a": "p1"}), "valid")
    third = backend.handle(_req("p3", _image(), {"a": "p2"}), "valid")["results"][0]
    assert third["matched_to"] == "p2"
    assert _class_ids(third, _image()) == _class_ids(first, _image())


def test_unknown_probe_is_a_reset(backend):
    result = backend.handle(_req("p1", _image(), {"a": "never-seen"}), "valid")["results"][0]
    assert result["matched_to"] is None
    assert result["timings_ms"]["match"] is None


def test_reset_history_forgets_the_session(backend):
    backend.handle(_req("p1", _image()), "valid")
    result = backend.handle(_req("p2", _image(), {"a": "p1"}, reset=True), "valid")["results"][0]
    assert result["matched_to"] is None


def test_history_is_per_model(backend):
    backend.handle(_req("p1", _image(), models=("a",)), "valid")
    results = backend.handle(_req("p2", _image(), {"a": "p1", "b": "p1"}, models=("a", "b")), "valid")["results"]
    assert [r["matched_to"] for r in results] == ["p1", None]  # p1 never ran model b


def test_warm_up_runs_the_auto_groups_path(backend):
    """The warm-up runs the real probe path ("auto" groups) once per model, so the first real probe is warm."""
    calls = []
    real_handle = backend.handle

    def recording(req, scenario):
        calls.append((tuple(req.models), req.groups, scenario))
        return real_handle(req, scenario)

    backend.handle = recording
    backend.warm_up()
    assert calls == [(("a",), "auto", "valid"), (("b",), "auto", "valid")]
    assert backend.history.get("warm-up", "a", "warm-up-a") is None  # leaves no matching history behind
