
-- ============================================================================
-- 3.1 SETUP: CREATE TEST DATABASE
-- ============================================================================

DROP TABLE IF EXISTS accounts, products CASCADE;

CREATE TABLE accounts (
    id      SERIAL PRIMARY KEY,
    name    VARCHAR(100) NOT NULL,
    balance DECIMAL(10, 2) DEFAULT 0.00
);

CREATE TABLE products (
    id      SERIAL PRIMARY KEY,
    shop    VARCHAR(100) NOT NULL,
    product VARCHAR(100) NOT NULL,
    price   DECIMAL(10, 2) NOT NULL
);

INSERT INTO accounts (name, balance) VALUES
    ('Alice', 1000.00),
    ('Bob',   500.00),
    ('Wally', 750.00);

INSERT INTO products (shop, product, price) VALUES
    ('Joe''s Shop', 'Coke',  2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);


-- ============================================================================
-- 3.2 TASK 1: BASIC TRANSACTION WITH COMMIT
-- ============================================================================

BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
COMMIT;

SELECT * FROM accounts ORDER BY id;

/* Answers to Task 1:
   a) After COMMIT, Alice's balance is 900.00 and Bob's balance is 600.00 (Wally remains 750.00).
   b) Grouping both updates in a single transaction guarantees Atomicity: either both the debit and
      credit succeed together, or neither happens.
   c) Without a transaction, a crash between the two UPDATE statements would deduct $100.00 from
      Alice without crediting Bob, causing $100.00 to vanish and leaving the database inconsistent.
*/


-- ============================================================================
-- 3.3 TASK 2: USING ROLLBACK
-- ============================================================================

BEGIN;
UPDATE accounts SET balance = balance - 500.00 WHERE name = 'Alice';
SELECT * FROM accounts WHERE name = 'Alice'; -- Shows 400.00
-- Oops! Wrong amount, let's undo
ROLLBACK;
SELECT * FROM accounts WHERE name = 'Alice'; -- Shows 900.00

/* Answers to Task 2:
   a) After the UPDATE (before ROLLBACK), Alice's balance inside the transaction was 400.00.
   b) After ROLLBACK, Alice's balance reverted to 900.00.
   c) ROLLBACK is used whenever an error occurs mid-operation (e.g., invalid input, constraint
      violation, insufficient funds, network failure, or user cancellation) to undo partial changes.
*/


-- ============================================================================
-- 3.4 TASK 3: WORKING WITH SAVEPOINTS
-- ============================================================================

BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
SAVEPOINT my_savepoint;
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
-- Oops, should transfer to Wally instead
ROLLBACK TO my_savepoint;
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Wally';
COMMIT;

SELECT * FROM accounts ORDER BY id;

/* Answers to Task 3:
   a) After COMMIT: Alice = 800.00, Bob = 600.00, Wally = 850.00.
   b) Bob's account was temporarily credited to 700.00 inside the uncommitted transaction, but
      `ROLLBACK TO my_savepoint` undid that update before COMMIT, so in the final committed state
      Bob was never credited.
   c) SAVEPOINT lets you undo only the failed/mistaken part of a transaction without discarding earlier
      valid work (like Alice's debit) or paying the overhead of restarting a brand-new transaction.
*/


-- ============================================================================
-- 3.5 TASK 4: ISOLATION LEVEL DEMONSTRATION (TWO TERMINALS)
-- ============================================================================

/*
-- Scenario A: READ COMMITTED
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Returns Coke 2.50, Pepsi 3.00)

-- [Terminal 2] (run while Terminal 1 is still open)
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;

-- [Terminal 1] (re-run before committing)
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Now returns Fanta 3.50)
COMMIT;


-- Scenario B: SERIALIZABLE
-- (Reset products first if re-running: DELETE FROM products; INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Coke', 2.50), ('Joe''s Shop', 'Pepsi', 3.00);)
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Returns initial snapshot)

-- [Terminal 2] (run while Terminal 1 is still open)
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;

-- [Terminal 1] (re-run before committing)
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Still sees the exact same initial snapshot, ignoring Terminal 2's committed changes)
COMMIT;
*/

/* Answers to Task 4:
   a) In Scenario A (READ COMMITTED), before Terminal 2 commits, Terminal 1 sees Coke (2.50) and
      Pepsi (3.00). After Terminal 2 commits, Terminal 1 re-runs the SELECT and sees Fanta (3.50).
   b) In Scenario B (SERIALIZABLE), Terminal 1 continues to see the original snapshot (Coke & Pepsi)
      both before and after Terminal 2 commits.
   c) READ COMMITTED takes a fresh snapshot for every statement, so committed changes from other
      sessions become visible mid-transaction (allowing non-repeatable/phantom reads). SERIALIZABLE
      locks the transaction to a single consistent snapshot from the start and aborts with a
      serialization error if concurrent writes create a conflict.
*/


-- ============================================================================
-- 3.6 TASK 5: PHANTOM READ DEMONSTRATION (TWO TERMINALS)
-- ============================================================================

/*
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
-- (Returns MAX = 3.50, MIN = 3.50)

-- [Terminal 2]
BEGIN;
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Sprite', 4.00);
COMMIT;

-- [Terminal 1]
SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
-- (In PostgreSQL, still returns MAX = 3.50, MIN = 3.50)
COMMIT;
*/

/* Answers to Task 5:
   a) In PostgreSQL, Terminal 1 does NOT see Sprite (4.00) because PostgreSQL's REPEATABLE READ uses
      Snapshot Isolation (MVCC), which already prevents phantom reads (whereas under the ANSI SQL
      standard alone, REPEATABLE READ theoretically permits phantoms).
   b) A phantom read occurs when a transaction re-executes a range query (like `WHERE shop = 'Joe''s Shop'`)
      and sees newly inserted or deleted rows committed by another concurrent transaction.
   c) Under the SQL standard, SERIALIZABLE prevents phantom reads (and in PostgreSQL, both
      REPEATABLE READ and SERIALIZABLE prevent them).
*/


-- ============================================================================
-- 3.7 TASK 6: DIRTY READ DEMONSTRATION (TWO TERMINALS)
-- ============================================================================

/*
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Shows Fanta 3.50, Sprite 4.00)

-- [Terminal 2]
BEGIN;
UPDATE products SET price = 99.99 WHERE product = 'Fanta';
-- (Do NOT commit yet)

-- [Terminal 1]
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (In PostgreSQL, STILL shows Fanta 3.50—NOT 99.99!)

-- [Terminal 2]
ROLLBACK;

-- [Terminal 1]
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Shows Fanta 3.50)
COMMIT;
*/

/* Answers to Task 6:
   a) No—in PostgreSQL, Terminal 1 did NOT see 99.99 because PostgreSQL maps READ UNCOMMITTED to
      READ COMMITTED internally and never allows dirty reads. In DBMSs that do allow it, seeing
      uncommitted data is dangerous because the transaction might roll back, leaving your logic based
      on fake/non-existent data.
   b) A dirty read is reading uncommitted data written by another active transaction that has not
      yet committed and may still roll back.
   c) READ UNCOMMITTED compromises data integrity, causes inconsistent calculations/reports based on
      rolled-back data, and leads to cascading logic bugs.
*/


-- ============================================================================
-- 5. QUESTIONS FOR SELF-ASSESSMENT (1–10)
-- ============================================================================
/*
1. ACID Properties with Practical Examples:
   - Atomicity: All operations in a transaction succeed or all fail (e.g., debiting Alice and crediting
     Bob in a bank transfer; if crediting Bob fails, Alice's debit is rolled back).
   - Consistency: A transaction moves the database from one valid state to another without violating
     constraints or invariants (e.g., total money across accounts remains conserved and CHECK constraints hold).
   - Isolation: Concurrent transactions do not interfere with each other's intermediate states (e.g.,
     two users buying the last concert ticket cannot both succeed).
   - Durability: Once a transaction commits, its changes survive power loss or system crashes because
     they are written to non-volatile storage (Write-Ahead Log).

2. COMMIT vs. ROLLBACK:
   `COMMIT` permanently saves all changes made during the current transaction to the database and
   releases locks. `ROLLBACK` discards all uncommitted changes made since `BEGIN`, restoring the
   database to its state prior to the transaction.

3. When to use SAVEPOINT instead of full ROLLBACK:
   Use a `SAVEPOINT` inside a long or multi-step transaction when a single sub-step fails or needs
   to be undone, allowing you to recover cleanly without losing valid work performed earlier in
   the same transaction.

4. Compare and Contrast the Four SQL Isolation Levels:
   - READ UNCOMMITTED: Lowest isolation; allows dirty reads, non-repeatable reads, and phantom reads
     (in PostgreSQL, behaves identically to READ COMMITTED).
   - READ COMMITTED: Default in PostgreSQL; prevents dirty reads by reading only committed data per
     statement, but allows non-repeatable reads and phantom reads.
   - REPEATABLE READ: Guarantees repeated reads of the same rows see the same snapshot; prevents dirty
     and non-repeatable reads (and phantom reads in PostgreSQL), though write skew is still possible.
   - SERIALIZABLE: Highest isolation; guarantees execution is equivalent to running transactions one
     after another serially, preventing all concurrency anomalies at the cost of potential serialization
     failures requiring retries.

5. Dirty Read:
   A dirty read happens when one transaction reads uncommitted data modified by another active
   transaction that might later roll back. It is allowed only by the `READ UNCOMMITTED` isolation level.

6. Non-Repeatable Read:
   A non-repeatable read occurs when a transaction reads the same row twice and gets different values
   because another transaction updated or deleted that row and committed in between. Example:
   Checking an item's price ($10), another user updates it to $15 and commits, and re-reading it
   in the same transaction now shows $15.

7. Phantom Read:
   A phantom read occurs when a transaction re-runs a query with a `WHERE` condition and gets a
   different set of rows because another transaction inserted or deleted matching rows and committed.
   Under the SQL standard, `SERIALIZABLE` prevents it; in PostgreSQL, both `REPEATABLE READ` and
   `SERIALIZABLE` prevent it.

8. Why Choose READ COMMITTED over SERIALIZABLE in High-Traffic Apps:
   `SERIALIZABLE` tracks read/write dependencies heavily and frequently aborts conflicting transactions
   with serialization errors, forcing application retry loops and lowering throughput. `READ COMMITTED`
   avoids serialization rollbacks and offers much higher concurrency and speed when strict serial
   ordering is unnecessary.

9. How Transactions Maintain Consistency During Concurrent Access:
   Transactions combine isolation snapshots (MVCC) and row/table locks so concurrent users never see
   half-finished updates, preventing race conditions, lost updates, and constraint violations.

10. Uncommitted Changes on System Crash:
    If the database crashes before `COMMIT`, all uncommitted changes are automatically discarded/rolled
    back during crash recovery using the Write-Ahead Log (WAL), leaving the database clean.
*/
```[cite: 13, 14, 15, 16, 17]-- ============================================================================
-- Laboratory Work №10: SQL Transactions and Isolation Levels
-- Complete Executable SQL Script (Setup + Main Tasks 1–6 + Self-Assessment)
-- ============================================================================

-- ============================================================================
-- 3.1 SETUP: CREATE TEST DATABASE
-- ============================================================================

DROP TABLE IF EXISTS accounts, products CASCADE;

CREATE TABLE accounts (
    id      SERIAL PRIMARY KEY,
    name    VARCHAR(100) NOT NULL,
    balance DECIMAL(10, 2) DEFAULT 0.00
);

CREATE TABLE products (
    id      SERIAL PRIMARY KEY,
    shop    VARCHAR(100) NOT NULL,
    product VARCHAR(100) NOT NULL,
    price   DECIMAL(10, 2) NOT NULL
);

INSERT INTO accounts (name, balance) VALUES
    ('Alice', 1000.00),
    ('Bob',   500.00),
    ('Wally', 750.00);

INSERT INTO products (shop, product, price) VALUES
    ('Joe''s Shop', 'Coke',  2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);


-- ============================================================================
-- 3.2 TASK 1: BASIC TRANSACTION WITH COMMIT
-- ============================================================================

BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
COMMIT;

SELECT * FROM accounts ORDER BY id;

/* Answers to Task 1:
   a) After COMMIT, Alice's balance is 900.00 and Bob's balance is 600.00 (Wally remains 750.00).
   b) Grouping both updates in a single transaction guarantees Atomicity: either both the debit and
      credit succeed together, or neither happens.
   c) Without a transaction, a crash between the two UPDATE statements would deduct $100.00 from
      Alice without crediting Bob, causing $100.00 to vanish and leaving the database inconsistent.
*/


-- ============================================================================
-- 3.3 TASK 2: USING ROLLBACK
-- ============================================================================

BEGIN;
UPDATE accounts SET balance = balance - 500.00 WHERE name = 'Alice';
SELECT * FROM accounts WHERE name = 'Alice'; -- Shows 400.00
-- Oops! Wrong amount, let's undo
ROLLBACK;
SELECT * FROM accounts WHERE name = 'Alice'; -- Shows 900.00

/* Answers to Task 2:
   a) After the UPDATE (before ROLLBACK), Alice's balance inside the transaction was 400.00.
   b) After ROLLBACK, Alice's balance reverted to 900.00.
   c) ROLLBACK is used whenever an error occurs mid-operation (e.g., invalid input, constraint
      violation, insufficient funds, network failure, or user cancellation) to undo partial changes.
*/


-- ============================================================================
-- 3.4 TASK 3: WORKING WITH SAVEPOINTS
-- ============================================================================

BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
SAVEPOINT my_savepoint;
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
-- Oops, should transfer to Wally instead
ROLLBACK TO my_savepoint;
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Wally';
COMMIT;

SELECT * FROM accounts ORDER BY id;

/* Answers to Task 3:
   a) After COMMIT: Alice = 800.00, Bob = 600.00, Wally = 850.00.
   b) Bob's account was temporarily credited to 700.00 inside the uncommitted transaction, but
      `ROLLBACK TO my_savepoint` undid that update before COMMIT, so in the final committed state
      Bob was never credited.
   c) SAVEPOINT lets you undo only the failed/mistaken part of a transaction without discarding earlier
      valid work (like Alice's debit) or paying the overhead of restarting a brand-new transaction.
*/


-- ============================================================================
-- 3.5 TASK 4: ISOLATION LEVEL DEMONSTRATION (TWO TERMINALS)
-- ============================================================================

/*
-- Scenario A: READ COMMITTED
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Returns Coke 2.50, Pepsi 3.00)

-- [Terminal 2] (run while Terminal 1 is still open)
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;

-- [Terminal 1] (re-run before committing)
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Now returns Fanta 3.50)
COMMIT;


-- Scenario B: SERIALIZABLE
-- (Reset products first if re-running: DELETE FROM products; INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Coke', 2.50), ('Joe''s Shop', 'Pepsi', 3.00);)
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Returns initial snapshot)

-- [Terminal 2] (run while Terminal 1 is still open)
BEGIN;
DELETE FROM products WHERE shop = 'Joe''s Shop';
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
COMMIT;

-- [Terminal 1] (re-run before committing)
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Still sees the exact same initial snapshot, ignoring Terminal 2's committed changes)
COMMIT;
*/

/* Answers to Task 4:
   a) In Scenario A (READ COMMITTED), before Terminal 2 commits, Terminal 1 sees Coke (2.50) and
      Pepsi (3.00). After Terminal 2 commits, Terminal 1 re-runs the SELECT and sees Fanta (3.50).
   b) In Scenario B (SERIALIZABLE), Terminal 1 continues to see the original snapshot (Coke & Pepsi)
      both before and after Terminal 2 commits.
   c) READ COMMITTED takes a fresh snapshot for every statement, so committed changes from other
      sessions become visible mid-transaction (allowing non-repeatable/phantom reads). SERIALIZABLE
      locks the transaction to a single consistent snapshot from the start and aborts with a
      serialization error if concurrent writes create a conflict.
*/


-- ============================================================================
-- 3.6 TASK 5: PHANTOM READ DEMONSTRATION (TWO TERMINALS)
-- ============================================================================

/*
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
-- (Returns MAX = 3.50, MIN = 3.50)

-- [Terminal 2]
BEGIN;
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Sprite', 4.00);
COMMIT;

-- [Terminal 1]
SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
-- (In PostgreSQL, still returns MAX = 3.50, MIN = 3.50)
COMMIT;
*/

/* Answers to Task 5:
   a) In PostgreSQL, Terminal 1 does NOT see Sprite (4.00) because PostgreSQL's REPEATABLE READ uses
      Snapshot Isolation (MVCC), which already prevents phantom reads (whereas under the ANSI SQL
      standard alone, REPEATABLE READ theoretically permits phantoms).
   b) A phantom read occurs when a transaction re-executes a range query (like `WHERE shop = 'Joe''s Shop'`)
      and sees newly inserted or deleted rows committed by another concurrent transaction.
   c) Under the SQL standard, SERIALIZABLE prevents phantom reads (and in PostgreSQL, both
      REPEATABLE READ and SERIALIZABLE prevent them).
*/


-- ============================================================================
-- 3.7 TASK 6: DIRTY READ DEMONSTRATION (TWO TERMINALS)
-- ============================================================================

/*
-- [Terminal 1]
BEGIN TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Shows Fanta 3.50, Sprite 4.00)

-- [Terminal 2]
BEGIN;
UPDATE products SET price = 99.99 WHERE product = 'Fanta';
-- (Do NOT commit yet)

-- [Terminal 1]
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (In PostgreSQL, STILL shows Fanta 3.50—NOT 99.99!)

-- [Terminal 2]
ROLLBACK;

-- [Terminal 1]
SELECT * FROM products WHERE shop = 'Joe''s Shop';
-- (Shows Fanta 3.50)
COMMIT;
*/

/* Answers to Task 6:
   a) No—in PostgreSQL, Terminal 1 did NOT see 99.99 because PostgreSQL maps READ UNCOMMITTED to
      READ COMMITTED internally and never allows dirty reads. In DBMSs that do allow it, seeing
      uncommitted data is dangerous because the transaction might roll back, leaving your logic based
      on fake/non-existent data.
   b) A dirty read is reading uncommitted data written by another active transaction that has not
      yet committed and may still roll back.
   c) READ UNCOMMITTED compromises data integrity, causes inconsistent calculations/reports based on
      rolled-back data, and leads to cascading logic bugs.
*/


-- ============================================================================
