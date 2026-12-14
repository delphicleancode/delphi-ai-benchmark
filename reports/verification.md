# Verification record

Win32, Delphi compiler 37.0, Firebird 5 embedded. Clean builds exited with code 0. See the [source hashes](reference/SHA256SUMS.txt) for the tested files.

## Independent distribution

| Kit | Local revision | Isolated Git clone | Extracted ZIP | Discount example |
|---|---|---|---|---|
| Delphi Spec-Kit | 77e35cc | Passed | Passed | 3/3 |
| Delphi Superpowers | 2e45ea0 | Passed | Passed | 3/3 |
| Delphi Spec-Driven | 30ef1fd | Passed | Passed | 3/3 |
| Delphi OpenSpec | 6a9e47d | Passed | Passed | 3/3 |

Each checkout ran scripts/Test-Kit.ps1 and scripts/Test-Example.ps1. The former checked local links, adapter names, adapter consistency, simulation, agent selection, existing user instructions and repeat installation. The latter compiled a console project and matched each expected acceptance ID to a fresh passing DUnitX result. A combined installation also kept exactly one shared standards section and one block per framework after two passes. The unchanged FileCopy console runner passed its original nine cases in a fresh Spec-Kit clone.

No remote release was published. Tool adapters were checked as files and instructions. Interactive invocation in every third-party AI client remains unverified.

## FileCopy

| Criterion | Check | Evidence | Status |
|---|---|---|---|
| AC-01 through AC-09 | Original list, copy, overwrite and callback behavior | [Legacy cases](../acceptance-tests/FileCopy.csv) and [NUnit report](reference/FileCopyTests.xml) | Passed |
| AC-10 | Preserve relative paths and match extensions without case sensitivity | Start_RecursiveFilter_PreservesPath | Passed |
| AC-11 | Skip or replace existing files | Start_ExistingTarget_RespectsPolicy | Passed |
| AC-12 | Cancel before processing | Cancel_BeforeStart_CopiesNothing | Passed |
| AC-13 | Continue past a blocked target and report the file | Start_BlockedFile_Continues | Passed |
| AC-14 | Prevent a nested destination | Create_NestedTarget_RejectsPath | Passed |
| AC-15 | Defer form closure while copying | Close_DuringCopy_DefersUntilWorkerFinishes | Passed |
| AC-16 | Cancel an active operation and inspect progress | Cancel_AfterFirstWrite_StopsBeforeSecondFile | Passed |
| UI | Visual layout and manual folder picker interaction | Manual inspection | Pending |

The form test creates an actual VCL form without showing it and drives its close query and timer. The cancellation test pauses an injected writer using events, so the timing of the operating system does not decide the result.

## DelphiOrders

| Criterion | Check | Evidence | Status |
|---|---|---|---|
| AC-01 through AC-06 | Inclusive maximum discount, invalid percentages, empty orders, quantity and active customer | [Fixture mapping](../acceptance-tests/OrdersTests.csv) and [NUnit report](reference/OrdersTests.xml) | Passed |
| AC-07 | Roll back after a second reservation fails | CreateOrder_InsufficientSecondItem_RollsBack | Passed |
| AC-08 | Single inventory restoration | CancelOrder_Repeated_RestoresOnce | Passed |
| HTTP | Six routes, total, validation errors, pagination, transaction rollback and repeated cancellation on temporary data | [HTTP test](../acceptance-tests/Test-Orders.ps1) and [result](reference/http.txt) | Passed |

## Verification controls

The [validator matrix](validators.csv) covers the same reference reports in all four kits. Each kit rejected all six negative controls in both suites. The scoring fixture separately exercises missing output, missing evidence, timeout, compilation and runner errors. The [model comparison](results.md) is a separate experiment and receives no points from these reference tests.
