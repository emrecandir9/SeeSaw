from tools.bench_probe import STAGES, summarize


def _record(model, encode, stable):
    record = {stage: None for stage in STAGES}
    record.update(model=model, encode=encode, server_total=encode + 1, client_total=encode + 2, stable=stable)
    return record


def test_cold_probe_is_reported_apart_from_warm_ones():
    records = [_record("a", 500.0, None), _record("a", 10.0, True), _record("a", 30.0, True), _record("a", 20.0, False)]
    table = summarize(records)
    assert "| a | encode | 500.0 | 20.0 | 10.0–30.0 | 3 |" in table
    assert "| a | stable maps | | 2/3 | | |" in table
    assert "featup" not in table  # a stage that never ran is left out
