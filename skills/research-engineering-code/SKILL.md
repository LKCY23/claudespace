---
name: research-engineering-code
description: "Use for any change to research or experiment code in any language: training and evaluation loops, losses, metrics, data loading and splits, simulations and solvers, experiment runners and configs, seeding and reproducibility, or tests for any of these. Covers everyday requests such as 'fix this bug in training', 'add X to the model', 'make runs reproducible', 'check why these results look wrong', 'write tests for the metrics', 'set up experiments from config files', 'refactor train.py without changing results', '给训练加早停', '修一下这个 bug', '重构一下但结果不能变'. Makes the agent work from a short design of the whole, build a thin end-to-end path and grow it, add only what the purpose needs, and verify both the numbers and the pipeline. Skip it for questions with no code change, one-off plots or scripts the user calls throwaway, and dependency or config chores."
---

# Research Engineering Code

Research code has one job and two kinds of reader. The job is to produce a result someone will trust, and wrong research code rarely crashes: it returns a plausible number. The readers are those who will run it and those who will change it later. So the code has to be checkably right and clear enough to maintain.

Both come from a design of the whole, written into the code first. It decides the structure, the order of building, and what the final report is checked against.

Scale it to the change: for a one-line fix the design is one sentence, the rest a test and a run. The project's own language, layout, test framework and commands always win; do not add tooling unasked. Respond in the user's language.

Before anything else, run `grep -ls research-engineering-code CLAUDE.md AGENTS.md` at the repository root. You need its answer at the end (section 6).

## 1. Design the whole first, as your first edit

Read the path the change sits on, from where data enters to where a result comes out. Then put the design down first.

**New module, command or pipeline.** Your first edit creates the entry module with nothing in it but its header docstring (or the language's header comment), and the design goes there:

- **Purpose**: the result this code is for, and what the user will do with it.
- **Outside**: how it is run and what comes out (commands, inputs, outputs). End with one line, `Existing output changed:`, naming every existing command or function whose results would differ after your work, or `none`. The user will see and depend on this part, so it is theirs to decide.
- **Inside**: the parts, one responsibility each, and the file each lives in; how data flows between them; the interfaces where they meet.

No code in that edit. The design stays in the file as the first thing the next reader sees. Keep it to about a dozen lines. If it proves wrong, change it, saying so.

**Change inside existing code.** No new file is needed; go straight to the test (section 4).

Then keep working. Note each choice the request left open as an assumption for the report.

There is one place to stop. If `Existing output changed` is not `none`, ask before making that change, and build the rest so that it does not depend on it. Results someone already has are theirs to change, even when they look wrong or unrepeatable. Beyond that, ask only when a wrong guess is expensive to undo.

Worked designs for a local change and for a new cross-language pipeline are in [references/decomposition-example.md](references/decomposition-example.md).

## 2. Decide what belongs by its purpose

- **A capability** is something the user can newly use: a command, an option, an output, a config key. Build it only if a step of the user's stated workflow fails without it. Otherwise leave it out and suggest it in the report.
- **A protection** is a check, a test, a seed, a comparison. Add it when you can name the wrong result it would otherwise let through silently, for example "a validation fraction of 1.5 leaves the training set empty". If you cannot name the failure, leave it out. Protect most the numbers that reach a result.

Changing what existing code outputs is the user's decision too. Report a bug you find outside the request; fix it only if asked, because a silent fix changes numbers someone may rely on. When the user calls the work throwaway, its purpose is a single use: write the script and nothing else.

## 3. Let the structure mirror the design

Each responsibility of the design has one place in the code, with its tests where the project keeps tests.

- **One module per part.** Each part in the design that you would test on its own (config checking, a numerical routine, file output, aggregation) gets its own module, with a matching test file. The entry module only wires the parts together. Split by responsibility, not by size: a few lines that need no test of their own stay where they are used. No base class, registry or function table for one or two cases.
- **Pure core, thin shell.** Computation takes values and returns values. File and network I/O, argument parsing, device placement and logging sit at the edges.
- **Dependencies are passed in.** Seeds or random generators, configs and paths are arguments, not globals created deep inside.
- **Narrow boundaries** between languages and processes: one documented format or small interface, checked where it is read.
- **Behaviours, not fragments.** Split the work into behaviours a caller can observe, not into as many functions as possible.
- **Names say what; comments say why.**

## 4. Build a thin whole, then grow it

- **New or rewired pipeline.** After the design, your next edit is one end-to-end test: tiny input through the real entry point, checking that the outputs exist and are well formed. Then write the thinnest implementation that makes it pass: each part in its own module, real interfaces, the simplest correct version of each. Run it. The parts now fit before effort goes into any one of them.
- **Then one part per edit.** Each later edit takes one part from the design: its test file, and whatever code those tests show is missing. Run the tests after each. Do not write the tests for several parts in one batch: the whole keeps working after every step.
- **Change inside a working pipeline.** The existing pipeline is the thin whole. Run it before the change, saving its output when numbers must not change, and again after.
- **Bug fix.** First write a test that reproduces the bug and watch it fail.

## 5. Verify by five questions

- **Is it right?** Test each numerical behaviour against an independent expected value: hand-computed, closed form, or a property such as symmetry or conservation over random inputs. Where the code claims an effect, add a null control: a case where it must be absent. Where results must not change, compare old and new on the same inputs, and keep the simple version as the reference for a fast one.
- **Does it fit together?** Run the pipeline end to end on tiny input through its real entry point, and assert the answer where it is known. The same seed and config give the same result, and global random state is left alone. Where that is impossible bit for bit, say so and state a tolerance.
- **Does it work at real size?** Tiny input hides cost. Where code runs per step, row, candidate or round, get it right, then profile it once at the largest real size. Remove repeated work that cannot change the result: compute constants once, keep sparse data sparse, use scaled integers in exact inner loops, skip results nobody reads, use the project's worker pool. Guard a hot path with a test that counts work (builds, solves, calls), never seconds.
- **Does it fail safely?** At the boundaries you touch, raise with a message instead of defaulting, broadcasting or replacing NaN. No leakage between splits. Test bad input once, at the boundary, not again in each internal function.
- **Is it worth keeping?** Test through public interfaces, one behaviour per test, named for it. A key test must fail when its code is broken: break the line in memory and see. A failing test is information: do not delete it, skip it, loosen its tolerance or edit its expected value to make it pass. Retire only a duplicate, or a test of a finished one-off script, with the reason in the report; tests of published numbers, reference values and invariants stay.

Patterns and per-language equivalents are in [references/test-patterns.md](references/test-patterns.md).

## 6. Report against the design

End by checking the result against the design:

- each behaviour you built, with the actual test or run output that shows it, and the cost at real size where section 5 asks for it;
- where the result differs from the design, and why;
- the assumptions you made, so the user can correct them;
- capabilities you left out as suggestions, bugs you found but did not fix, and tests you retired;
- what is still unverified.

Last, the `grep` you ran at the start. If it printed a file name, say nothing about setup. If it printed nothing, close with one line: "This skill is not set up for this project, so it may not load on its own next time; ask me to set it up if you want that." Do not edit either file yourself.

Results come only from real runs. Label smoke-run numbers as such.

## Setting up a project

Do this only when the user asks to set this skill up in a project, and do nothing else in that turn. The project's instruction file is the one your host reads at the repository root: `CLAUDE.md` in Claude Code, `AGENTS.md` in Codex.

1. If that file already mentions `research-engineering-code`, say so and stop.
2. Otherwise append the rule below as its own paragraph, creating the file if it does not exist and leaving every other line as it is.
3. Show the user the lines you added. If the file is tracked in git, add that collaborators without this skill will see the rule too, and that in Claude Code it can live in the untracked `CLAUDE.local.md` instead.

```markdown
Before changing research or experiment code in this repository (training, evaluation, losses, metrics, data, simulations, experiment runners, or their tests), load the research-engineering-code skill and follow it. Not needed for questions with no code change, throwaway scripts, or dependency and config chores.
```

For a Python project with no linter configuration, [assets/python/](assets/python) holds a ruff and pytest snippet to offer when the user wants one.
