# Verification plan

1. Compile `DelphiOrders.dpr` and `OrdersTests.dpr` for Win32. Add Horse, Horse.Jhonson, Horse.CORS and DUnitX to the relevant Delphi search paths.
2. Run `OrdersTests` and check the NUnit XML for all nine cases. The local fake covers a 10 percent discount with four-decimal Currency rounding, inactive customers, empty items, zero quantity, discounts above 10 percent, both rollback paths, repeated cancellation and cancellation of an unknown order.
3. Apply `schema.sql` to an empty Firebird 3 or later database. Make the 32-bit Firebird client available to the server process. Set `ORDERS_DB` to the Firebird connection database value and set `ORDERS_USER` and `ORDERS_PASSWORD` before starting `DelphiOrders` on port 9000.
4. Expect `201` and a numeric `id` from each creation endpoint. Fetch an order and check `id`, `total` and `cancelled`. Check ascending ID order and page boundaries using `page` and `limit`, including an empty result and the defaults of 1 and 20.
5. Probe malformed JSON, non-object bodies, missing fields, wrong types, zero and fractional quantities, inactive and missing customers, insufficient stock, invalid IDs and invalid pagination. Verify 4xx responses and check that failed order creation leaves neither an order header nor a stock change.
6. Cancel an order twice and verify both requests return `200` with its `id`, stock returns to its original quantity once, and subsequent reads show `cancelled: true`. Verify an unknown order returns `404`. Induce a database failure during a second stock restoration and verify the first restoration and cancellation flag roll back.
7. Run competing reservations against the same product and concurrent cancellations against the same order. Verify stock stays nonnegative and cancellation restores stock once. If Firebird reports a record lock conflict, verify the API returns `409` and a retry can observe the committed state.

Prices and starting stock accept zero. Discounts are percentage points, so a value of 10 means 10 percent. Repeated product IDs reserve stock for each submitted line.

Verification is pending.
