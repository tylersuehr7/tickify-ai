---
name: rule-from-a-mistake
description: Turn something that went wrong in tickifyai into a rule a machine checks, so it cannot go wrong the same way twice. Use when a review, a flaky test or a bug shows that a convention was only held by hand, when asked to add a lint or an architecture rule, or before writing a new sentence into AGENTS.md. Says which check owns which kind of rule, and how a rule is added with a case that fails first.
---

# Turn a mistake into a rule

A rule a person has to remember will be forgotten. The order of preference: make the mistake impossible (a type, a
required argument), then make it fail the check, then a sentence in `AGENTS.md`. A sentence is added only when a
reader needs it to understand the tree.

## Which check owns it

| The rule is about | It goes in |
|---|---|
| What `tickify_core` may import or depend on; the length of a core or CLI file | `tickify_core/test/boundary_test.dart` |
| Where the app makes OS calls, what a `*_rules.dart` imports, which folder imports which, a test for every rules file and view model, wall-clock reads, file length, comment width, a test that leaves a repository running | `tickify_app/test/boundary_test.dart` |
| What a workspace on disk may contain (a note's keys, links, IDs, folders) | a lint rule in `tickify_core/lib/src/lint.dart`, with its case under `fixtures/lint/<code>/` (`pass/`, `fail/`, `expected.txt`) and a line in `format/v2.md` |
| What an edit writes to a file, or refuses | a before/after golden under `tickify_core/test/goldens/` (`edits/`, `moves/`, `creates/`, `fixes/`), and a row in `covered` or `excluded` in `tickify_app/test/acceptance_test.dart` |
| What the CLI prints or exits with | `tickify_cli/test/` |
| How a page looks | a golden in `tickify_app/test/goldens/`, looked at with `tool/shot` |
| Style the analyzer can see | `analysis_options.yaml` |

A rule that fits none of these needs a new check only when no existing one can read what it must read. Prefer a
row in a table of an existing check.

## The steps

1. **Write the case that must fail, first.** In a boundary test it is a small package made by `package({...})` with
   the one mistake in it; for lint, a `fail/` workspace; for an edit, a golden with `"expect": "<code>"`. Run it and
   see it pass where it should fail: the rule does not exist yet.
2. **Add the rule.** Its message says what to do instead, not only what is wrong.
3. **Add a case that must pass** where the rule could be too eager: the nearest thing that is allowed.
4. **Run the check on the real tree and fix what it finds.** A rule that arrives with exceptions is half a rule. An
   allow list is for what cannot be fixed, with the reason written beside it, and a baseline only ever goes down.
5. **Say the rule where its check is documented:** the comment above the function in the boundary test,
   `fixtures/README.md`, `tickify_app/test/README.md` for a trap in tests. Add a line to `AGENTS.md` only when
   someone would otherwise be surprised.
6. Run `tool/check`, then commit the rule, its cases and the fixes together.

## What makes a rule good

- **It removes a judgment call.** If two careful people could place the same case differently, the rule is not
  finished: rethink it until a test can decide.
- **It is checked where the mistake is made,** in `tool/check --fast`, not in a review.
- **It names its escape.** When a line must break the rule, the rule says how that is written down and where.
