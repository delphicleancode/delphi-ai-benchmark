# Delphi AI Benchmark

This evaluation workspace contains two executable reference applications, the initial requirements, an independent regression fixture, an HTTP acceptance suite and a comparative trial runner. The reference implementations provide verification targets. They are never used as generated submissions.

## Sponsorship

**[Inovefast](https://www.inovefast.com.br/) — Delphi/Lazarus components**

Integrations with payment platforms and services (Asaas, MercadoPago, Cielo, PagSeguro, D4sign, Webstore, MelhorEnvio, Groq)

**[i9DBTools](https://www.inovefast.com.br/i9dbTools/)**

Manage MySQL, PostgreSQL, Firebird and SQLite in one place, with AI to generate and explain SQL in natural language, optimize queries and create Brazilian fake data in seconds.

## Results

- [Pilot findings and limits](reports/pilot.md)
- [Verification record and remaining checks](reports/verification.md)
- [Comparative trials](reports/results.md) and [machine-readable measurements](reports/trials.json)
- [FileCopy DUnitX report](reports/reference/FileCopyTests.xml)
- [Orders DUnitX report](reports/reference/OrdersTests.xml)
- [HTTP acceptance result](reports/reference/http.txt)
- [Reference source hashes](reports/reference/SHA256SUMS.txt)

## Build and verify locally

Use PowerShell 7 on Windows in a RAD Studio environment with dcc32 and DUnitX on the search path. The initial target is Delphi compiler 37.0 for Win32. The HTTP scenario requires Horse with its Jhonson and CORS units, a Win32 Firebird 5 installation with the embedded engine, and its isql.exe on PATH. Dependencies are supplied locally. No database credentials or Delphi packages are distributed.

~~~powershell
$env:HORSE_SOURCE = 'C:\Libraries\Horse'
./scripts/Test-Reference.ps1
~~~

The Horse folder must contain Horse.pas, the provider and supporting Horse units, Horse.WebModule.dfm, Horse.Jhonson.pas and Horse.CORS.pas. The build script copies only Horse units and forms into its temporary output directory to avoid shadowing Delphi WebBroker units. Use the same dependency revision for every comparison.

The verification script builds both applications and both DUnitX programs, checks the nine original FileCopy cases using an external runner, creates a disposable Firebird database, launches the local API on loopback port 19071 and exercises all six endpoints. It stops its own server when finished. Temporary build and database files stay in the printed output directory. Successful checks update the source hashes and reports under reports/reference.

For the FileCopy scenario alone, run the following.

~~~powershell
./scripts/Build.ps1 -Projects FileCopy,FileCopyTests -Test
~~~

## Scenario A — FileCopy

Read the [requirements](requirements/file-copy.md). The [starter](requirements/starter) preserves the existing service and tests. Its project file points to the correct copier unit and omits the unavailable generated resource. The [reference implementation](scenarios/file-copy/FileCopy.Application.Files.Operation.pas) adds a one-shot operation, atomic cancellation and synchronized snapshots. The UI polls through a timer. A close request cancels and defers destruction until completion. Cancellation is cooperative between files. Directory enumeration and the current OS copy can still take time. Use ordinary local folders without junctions.

The sixteen reference checks include nine legacy cases, six operation cases and a hidden form lifecycle test. They use disposable directories. The separate regression script recycles the original nine checks and does not count them twice.

## Scenario B — DelphiOrders

Read the [API contract](requirements/orders-api.md) and [schema](scenarios/orders-api/schema.sql). This local demonstration uses embedded Firebird, SQL dialect 3, UTF8, 16 KB pages and one request-scoped FireDAC connection. The service reserves and releases inventory transactionally. The eight unit tests use a fake store and require no live database.

Run the built DelphiOrders.exe with ORDERS_DB set to a fresh database initialized with schema.sql, ORDERS_USER set to its local Firebird owner and ORDERS_CLIENT set to the absolute Win32 fbclient.dll path. Supply ORDERS_PASSWORD through the process environment if required. ORDERS_PORT defaults to 9000. This loopback demo has no authentication. Use disposable data.

Successful calls return HTTP 200 and JSON. Orders accept a nonempty items array and a discount between zero and ten percent. The list endpoint defaults to page 1 with 20 orders, capped at 100 per page. A repeated cancellation returns 400. A missing order lookup returns 404. A conflicting lock returns 409.

## Check the evaluators

Run scripts/Test-Scoring.ps1 to verify score gates with private synthetic records. Run scripts/Test-Validators.ps1 with -Kits pointing to the parent of the four framework repositories. It tests the same reference XML against all four validators, then checks that a failed case, ignored case, missing case, duplicate case, stale XML and failed build each prevent verification. The [validator results](reports/validators.csv) measure evidence handling only.

## Run the comparison

First inspect the matrix without launching a model.

~~~powershell
./scripts/Invoke-Trials.ps1
~~~

To verify reproducibility without using model quota, run scripts/Invoke-Trials.ps1 -PrepareOnly. This snapshots the input files and checks all three request hashes for each scenario and approach before any live call. The runner stops if the requests differ.

Generation requires a signed-in Codex CLI. Each live batch requests thirty independent turns and consumes quota. Supply the parent directory holding the four checked-out frameworks. Pin a supported model for formal comparisons and choose a time limit that permits complete submissions. Each invocation creates a new batch and preserves earlier results.

~~~powershell
./scripts/Invoke-Trials.ps1 -Kits 'C:\Frameworks' -Model MODEL_ID -Seconds 900 -Run
./scripts/Export-Report.ps1 -Batch '.runs/BATCH_ID'
~~~

There are three rounds for each combination of two scenarios and five conditions. The baseline receives the task and starter alone. Each framework adds its own instructions. The script uses fresh read-only, ephemeral turns and collects complete source files from the answer. It accepts only flat source filenames. This measures single-turn generation with framework instructions. Interactive tool use, iterative compilation and multi-agent review are outside this experiment.

Follow the [evaluation protocol](evaluation/README.md) before compiling any submission. The runner keeps raw requests, code, events and diagnostics private in .runs. The exported report contains aggregate usage per trial and request hashes. Check for differences across repeats before comparing. Token counts and monetary cost remain unavailable when the CLI supplies no completed usage or pricing.

## License

Original material is under the [MIT license](LICENSE). The starting FileCopy sources are adapted from Delphi AI Spec-Kit under the same license. Horse, Firebird and the Delphi toolchain remain separate dependencies.
