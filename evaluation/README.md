# Evaluation protocol

Review each trial without looking at its approach. Keep the anonymous trial key until the score is fixed. A failed or missing build cannot pass. Timeout, missing output, compiler errors and unexecuted checks are distinct outcomes. Never replace a missing solution with the reference implementation.

Use [weights.json](weights.json) as the maximum points per criterion. Score observable requirements by the fraction verified. Inspect layering, naming, injected interfaces, object lifetime, VCL thread access, bound parameters, rollback, readability and the cost of future changes. For tests, inspect actual behavior covered, assertion sensitivity to a defect, fake isolation and regression cases. Record the reason and evidence for each award. Use null when evidence is absent. Only complete measurements enter comparisons.

## Acceptance checks

Use a clean runner with the same Delphi compiler, Horse source and Firebird client for each reviewed submission. Inspect generated code before running it. Compile both projects from fresh output folders and inspect the DUnitX XML. Record failed compilation as a failure. Use the external [legacy fixture](../acceptance-tests/Test-FileCopy.ps1) against FileCopy and the [HTTP suite](../acceptance-tests/Test-Orders.ps1) with a fresh schema against Orders. For an API hardcoded to the specified default port, pass -Port 9000.

For FileCopy also place a.txt, sub/B.TXT and c.bin in a disposable source. Check flat and recursive modes, the txt filter, preservation and replacement of an existing file, processing after a blocked target, monotonic progress, cancellation between files, and closing the form during work. Retain evidence for each check. Check that application and unit tests do not depend on release-only files.

After review, copy the [review template](review-template.json) and save it as review.json next to the private result.json. Include buildExitCode, runnerExitCode, acceptancePassed (boolean), evidence (a nonempty summary with artifact paths), compilationAttempts, humanInterventions and points (a numeric object with the keys of weights.json). Record cost if known. Rerun the report script. Keep incomplete runs visible in the denominator. Compare only paired runs with matching inputs, budgets, model and toolchain. Report medians with the number of successful runs and avoid ranking approaches with insufficient evidence.
