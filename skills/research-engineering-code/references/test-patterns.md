# Test patterns for experiment code

Short patterns for the rules in SKILL.md, with Python examples. Write them in the test framework the project already uses; the table at the end maps the main assertions to other ecosystems.

## Known value from an independent source

The expected value comes from reasoning about the case, not from the code under test.

```python
def test_uniform_logits_give_log_num_classes():
    logits = np.zeros((4, 3))            # every class equally likely
    targets = np.array([0, 1, 2, 0])
    assert cross_entropy(logits, targets) == pytest.approx(math.log(3))
```

```python
# Avoid: the test recomputes the answer the way the code does, so it cannot fail.
def test_cross_entropy():
    expected = -np.log(softmax(logits))[np.arange(4), targets].mean()
    assert cross_entropy(logits, targets) == pytest.approx(expected)
```

Other independent sources: a closed-form special case (an ODE with an exact solution, a Gaussian with known moments), a value from a trusted library, a published worked example.

## Properties when no literal is handy

Symmetry, invariance to order or batch split, zero when inputs are equal, outputs summing to one, monotonicity in a parameter, conservation of a quantity, convergence at the expected order when a step size halves. Check it over many seeded random inputs, which reach cases nobody thought of.

## Old against new

For a refactoring, a cache or a faster version, the old or simple version is the reference. Compare on random inputs that reach every branch.

```python
@pytest.mark.parametrize("seed", range(50))
def test_fast_ranking_equals_the_simple_one(seed):
    rows = random_rows(np.random.default_rng(seed))
    assert rank_fast(rows) == rank_simple(rows)
```

## Work at real size

Seconds vary with the machine, counts do not. Profile once at the largest real size, then count the expensive call on an input large enough to repeat it.

```python
def test_projection_builds_the_model_at_most_three_times(monkeypatch):
    build = Mock(wraps=model.build)
    monkeypatch.setattr(model, "build", build)
    project(large_case(rows=300))
    assert build.call_count <= 3
```

## Null control

Where code claims an effect, check a case where the effect must be absent.

```python
def test_smoothing_zero_matches_unsmoothed_loss():
    assert cross_entropy(logits, targets, label_smoothing=0.0) == pytest.approx(
        cross_entropy(logits, targets)
    )
```

## Reproducibility

Pass the generator or seed in, then check that one seed repeats and two seeds differ.

```python
def test_same_seed_gives_same_batches():
    first = list(iterate_batches(data, batch_size=2, rng=np.random.default_rng(7)))
    second = list(iterate_batches(data, batch_size=2, rng=np.random.default_rng(7)))
    for a, b in zip(first, second, strict=True):
        np.testing.assert_array_equal(a, b)
```

A function that draws from a hidden global generator can be neither tested this way nor reproduced. Where bit-exact repetition is impossible, as with some GPU kernels or parallel reductions, compare within a tolerance and say why in the test.

## Loud failure

```python
def test_rejects_targets_outside_class_range():
    with pytest.raises(ValueError, match="target"):
        cross_entropy(np.zeros((2, 3)), np.array([0, 3]))
```

Match on a word from the message, so that another error does not pass. For a command-line tool, assert a non-zero exit status and a message on stderr.

## Restoring global state

Save before the test and restore after it: random generators, loggers, environment variables, the working directory, default dtype, registries, module-level caches. In pytest, `monkeypatch` or a fixture with `yield` does it.

## Files and boundaries

Write to a temporary directory, never the repository or the home directory. For anything that crosses a process or language boundary, test a round trip: what one side writes, the other side reads back unchanged, and a malformed file is rejected with a clear error.

## End-to-end smoke test

Run the real pipeline on tiny input, through its real entry point, and check the outputs.

```python
def test_pipeline_writes_finite_metrics(tmp_path):
    subprocess.run(["./run.sh", str(tmp_path), "--steps", "5"], check=True)
    summary = json.loads((tmp_path / "summary.json").read_text())
    assert set(summary) >= {"final_y", "abs_error"}
    assert math.isfinite(summary["abs_error"])
```

It checks the wiring. Do not assert that a loss decreased unless the setup makes that certain. Where the tiny case has a known answer, assert it; that checks the science as well.

## Slow and hardware-bound tests

Mark them the way the project does and leave them out of the default run, so that it finishes in seconds. Say where they do run.

## Can the test fail?

Break the line it protects in memory, for example swap a sign or two outputs. If the test still passes, choose an input on which right and wrong differ.

## Tolerances

Use a tolerance justified by the arithmetic: float32 around `1e-6`, accumulated sums looser, statistical checks a stated number of standard errors. Widening a tolerance until a failing test passes hides a bug.

## Other ecosystems

| Stack | Approximate equality | Expected error |
| --- | --- | --- |
| Python, pytest | `pytest.approx`, `np.testing.assert_allclose`, `torch.testing.assert_close` | `pytest.raises` |
| C++, GoogleTest or Catch2 | `EXPECT_NEAR`, `Catch::Approx` | `EXPECT_THROW`, `REQUIRE_THROWS` |
| C, plain asserts | `assert(fabs(a - b) < tol)` | check the returned error code |
| Rust | `assert!((a - b).abs() < tol)`, `approx::assert_relative_eq!` | `#[should_panic]`, `is_err()` |
| Julia, Test | `@test a ≈ b atol=tol` | `@test_throws` |
| R, testthat | `expect_equal(a, b, tolerance = tol)` | `expect_error` |
| MATLAB, matlab.unittest | `verifyEqual(a, b, 'AbsTol', tol)` | `verifyError` |
| Shell pipeline | compare outputs with a small script or `diff` | check the exit status |
