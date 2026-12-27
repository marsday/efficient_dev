from grimlock_common_py import multi


def test_multi():
    assert multi(3, 4) == 12
    assert multi(-1.5, 2) == -3.0
    assert multi(0, 7) == 0
