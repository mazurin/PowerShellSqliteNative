[English](README.md) | [Русский](README.ru.md)

# SqliteNative — Native SQLite Module for PowerShell 5.1

A lightweight PowerShell module for working directly with SQLite databases via the native `sqlite3.dll` library (C# P/Invoke) **without external .NET assemblies** (`System.Data.SQLite`, `Microsoft.Data.Sqlite`, etc.).

## Key Capabilities

- **Zero external dependencies:** Requires only the `sqlite3.dll` binary itself.
- **Full Unicode support:** Proper UTF-8 marshaling for data payloads and UTF-16 for column headers.
- **Safe execution:** Built-in query parameterization (`?`, `@Name`, `:Name`, `$Name`) to prevent SQL injection, automatic identifier quoting (`"..."`) for table and column names with special characters, and clean mapping for all SQLite types (`INTEGER`, `REAL`, `TEXT`, `BLOB`, `NULL`).
- **Multi-statement scripts:** Executes semicolon-separated SQL batches (including `BEGIN ... END;` triggers and comments) in a single call via `pzTail`.
- **High performance:** Pipeline bulk insert, update, and delete operations that reuse compiled statements (`sqlite3_reset`) inside a single transaction.
- **Concurrent access:** Supports lock wait timeouts (`BusyTimeout`) and `WAL` journaling mode.

---

## Requirements and Installation

1. **PowerShell:** Windows PowerShell 5.1 (also compatible with PowerShell 7+).
2. **`sqlite3.dll` library:**
   - Download the **Precompiled Binaries for Windows** archive (`sqlite-dll-win-x64-*.zip`) from the official [sqlite.org](https://sqlite.org) website.
   - Extract `sqlite3.dll` into the module folder alongside `SqliteNative.psm1` or into the `C:\Windows\System32` directory.
   - _Important:_ The architecture of `sqlite3.dll` (x64 or x86) must match the architecture of your PowerShell process.

### Importing and Installing the Module

**Option 1: Local import from the repository**
Place `sqlite3.dll` in the `SqliteNative\` folder (next to `SqliteNative.psm1`) or in `C:\Windows\System32`, then import the manifest:

```powershell
Import-Module .\SqliteNative\SqliteNative.psd1
```

**Option 2: System-wide installation (auto-loading in any script)**
Copy the inner `SqliteNative` folder (including `sqlite3.dll`) into one of your `$env:PSModulePath` directories, for example:

```powershell
Copy-Item -Path .\SqliteNative -Destination "$HOME\Documents\WindowsPowerShell\Modules\" -Recurse -Force
```

After that, module commands will be available automatically without explicitly calling `Import-Module`.

---

## Command Reference: Connection and Basic Queries

### 1. `Open-SqliteDatabase`

Opens an existing database file or creates a new one. Also supports creating a temporary in-memory database (`:memory:`).

**Parameters:**

- `-Path <String>` _(mandatory)_ — path to the database file or `:memory:`.
- `-BusyTimeoutMs <Int32>` — timeout in milliseconds to wait when the database is locked (default `5000`).
- `-EnableWal <Switch>` — enables `PRAGMA journal_mode=WAL;` journaling mode for concurrent reads and writes across processes.

**Return value:** `SqliteNative.Connection` connection object.

**Example:**

```powershell
$db = Open-SqliteDatabase -Path ".\app.db" -BusyTimeoutMs 5000 -EnableWal
```

---

### 2. `Close-SqliteDatabase`

Properly closes the database connection and frees unmanaged resources. Supports passing the connection object via the pipeline.

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.

**Example:**

```powershell
Close-SqliteDatabase -Connection $db
# Or via pipeline:
$db | Close-SqliteDatabase
```

---

### 3. `Invoke-SqliteQuery`

General-purpose function for executing single SQL statements (`CREATE`, `ALTER`, `INSERT`, `UPDATE`, `DELETE`, `SELECT`, `PRAGMA`) or multi-statement SQL scripts separated by semicolons (`pzTail`). For `SELECT` queries, returns an array of `[PSCustomObject]` items.

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.
- `-Query <String>` _(mandatory)_ — SQL query text or multi-statement SQL script.
- `-Parameters <Object[] | IDictionary>` — array of positional parameters (substituted for `?` placeholders) or a hashtable (`@{ ... }`) for named parameters (`@Name`, `:Name`, `$Name`). Supported only for single-statement queries.

**PowerShell -> SQLite Type Mapping:**

- `[int]`, `[long]`, `[bool]` -> `INTEGER`
- `[double]`, `[float]`, `[decimal]` -> `REAL`
- `[byte[]]` -> `BLOB`
- `$null` -> `NULL`
- All other types -> `TEXT` (UTF-8)

**Examples:**

```powershell
# Parameterized SELECT query (positional)
$users = Invoke-SqliteQuery -Connection $db `
    -Query "SELECT Id, Name FROM Users WHERE Age >= ? AND Role = ?;" `
    -Parameters @(18, "Admin")

# Parameterized SELECT query (named: @Name, :Name, $Name)
$filtered = Invoke-SqliteQuery -Connection $db `
    -Query "SELECT * FROM Users WHERE Name = @Name AND Age >= :MinAge;" `
    -Parameters @{
        Name   = "John"
        MinAge = 25
    }

# Multi-statement SQL script in a single call (pzTail)
$initScript = @"
    CREATE TABLE Logs (Id INTEGER PRIMARY KEY, Message TEXT);
    INSERT INTO Logs (Message) VALUES ('System initialized; step 1');
"@
Invoke-SqliteQuery -Connection $db -Query $initScript

# Writing binary data (BLOB)
[byte[]]$fileBytes = [System.IO.File]::ReadAllBytes(".\icon.png")
Invoke-SqliteQuery -Connection $db `
    -Query "INSERT INTO Files (Name, Data) VALUES (?, ?);" `
    -Parameters @("icon.png", (,$fileBytes))
```

---

## Command Reference: Transactions and Data Manipulation

### 4. `Invoke-SqliteTransaction`

Executes a script block inside an explicit transaction (`BEGIN TRANSACTION`). Automatically runs `COMMIT` upon success, or guarantees a `ROLLBACK` and rethrows the exception if any error occurs.

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.
- `-ScriptBlock <ScriptBlock>` _(mandatory)_ — PowerShell script block containing database operations.

**Example:**

```powershell
Invoke-SqliteTransaction -Connection $db -ScriptBlock {
    Invoke-SqliteQuery -Connection $db -Query "UPDATE Wallets SET Balance = Balance - 500 WHERE UserId = 1;"
    Invoke-SqliteQuery -Connection $db -Query "UPDATE Wallets SET Balance = Balance + 500 WHERE UserId = 2;"
}
```

---

### 5. `Add-SqliteData`

Performs fast batch insertion of `[PSCustomObject]` or `[hashtable]` arrays into the specified table. Supports pipeline input. Automatically wraps the operation in a transaction (unless an outer transaction is already open) and reuses a compiled SQL statement.

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.
- `-TableName <String>` _(mandatory)_ — target table name.
- `-Data <Object[]>` _(mandatory, pipeline)_ — array of objects or dictionaries. Property/key names must match table column names.
- `-OrIgnore <Switch>` — uses `INSERT OR IGNORE` (skips rows that violate unique constraints).
- `-OrReplace <Switch>` — uses `INSERT OR REPLACE` (overwrites existing rows on key conflicts).

**Examples:**

```powershell
# Load data from CSV via pipeline
Import-Csv .\employees.csv | Add-SqliteData -Connection $db -TableName "Employees"

# Insert an array of hashtables while ignoring duplicates
$batch = @(
    @{ Id = 1; Name = "John" }
    @{ Id = 2; Name = "Jane" }
)
Add-SqliteData -Connection $db -TableName "Users" -Data $batch -OrIgnore
```

---

### 6. `Update-SqliteData`

Performs fast batch updates of `[PSCustomObject]` or `[hashtable]` arrays by matching key columns (`-KeyColumns`). Supports pipeline input and reuses a compiled `UPDATE` statement inside a transaction.

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.
- `-TableName <String>` _(mandatory)_ — target table name.
- `-Data <Object[]>` _(mandatory, pipeline)_ — array of objects or dictionaries containing columns to update and key values.
- `-KeyColumns <String[]>` — array of column names used in the `WHERE` clause (defaults to `@('Id')`).

**Examples:**

```powershell
# Update rows by default 'Id' key via pipeline
@(
    [PSCustomObject]@{ Id = 1; Name = "John Doe"; Role = "Lead" }
    [PSCustomObject]@{ Id = 2; Name = "Jane Doe"; Role = "Architect" }
) | Update-SqliteData -Connection $db -TableName "Users"

# Update rows using a composite key
Update-SqliteData -Connection $db -TableName "OrderItems" -Data $items -KeyColumns @("OrderId", "ProductId")
```

---

### 7. `Remove-SqliteData`

Deletes rows from a table either in batches by matching key columns from objects/hashtables (`-Data`) or by a SQL filter expression (`-Where`) with parameters.

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.
- `-TableName <String>` _(mandatory)_ — target table name.
- `-Data <Object[]>` _(mandatory in `ByObject` set, pipeline)_ — array of objects or dictionaries containing key column values to delete.
- `-KeyColumns <String[]>` — array of key column names for the `WHERE` clause (defaults to `@('Id')`).
- `-Where <String>` _(mandatory in `ByFilter` set)_ — SQL filter condition (without the `WHERE` keyword).
- `-Parameters <Object[] | IDictionary>` — positional (`?`) or named (`@Name`) parameters for the `-Where` condition.

**Examples:**

```powershell
# Batch delete by key column via pipeline
@(
    @{ Id = 10 }
    @{ Id = 12 }
) | Remove-SqliteData -Connection $db -TableName "Users" -KeyColumns "Id"

# Delete rows matching a parameterized WHERE condition
Remove-SqliteData -Connection $db -TableName "Logs" `
    -Where "CreatedAt < @Cutoff" `
    -Parameters @{ Cutoff = "2025-01-01" }
```

---

## Command Reference: Schema Management and Introspection

### 8. `New-SqliteTable`

Declaratively creates a table in two ways: from an explicit column dictionary (`-Columns`) or by automatically inferring structure from a sample object (`-SampleObject`).

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.
- `-TableName <String>` _(mandatory)_ — name of the table to create.
- `-Columns <IDictionary>` — dictionary formatted as `@{ ColumnName = "TYPE AND CONSTRAINTS" }`. Using `[ordered]@{ ... }` is recommended.
- `-SampleObject <Object>` — sample object (`PSCustomObject` or `hashtable`) used to automatically infer SQLite column types.
- `-PrimaryKey <String>` — name of the column to designate as the primary key (used with `-SampleObject`).
- `-AutoIncrement <Switch>` — adds `AUTOINCREMENT` to an `INTEGER` primary key.
- `-IfNotExists <Switch>` — adds the `IF NOT EXISTS` clause.

**Examples:**

```powershell
# Option 1: Using an explicit schema definition
New-SqliteTable -Connection $db -TableName "Logs" -IfNotExists -Columns ([ordered]@{
    Id        = "INTEGER PRIMARY KEY AUTOINCREMENT"
    CreatedAt = "TEXT NOT NULL"
    Message   = "TEXT"
})

# Option 2: Automatically inferred from the first object in a collection
$data = Import-Csv .\report.csv
New-SqliteTable -Connection $db -TableName "Report" -SampleObject $data[0] -IfNotExists
$data | Add-SqliteData -Connection $db -TableName "Report"
```

---

### 9. `Test-SqliteTable`

Checks whether a table with the specified name exists in the database.

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.
- `-TableName <String>` _(mandatory)_ — table name.

**Return value:** `[bool]` (`$true` or `$false`).

**Example:**

```powershell
if (-not (Test-SqliteTable -Connection $db -TableName "Settings")) {
    New-SqliteTable -Connection $db -TableName "Settings" -Columns @{ Key = "TEXT PRIMARY KEY"; Value = "TEXT" }
}
```

---

### 10. `Get-SqliteTableInfo`

Returns column metadata for an existing table (wrapper around `PRAGMA table_info`).

**Parameters:**

- `-Connection <SqliteNative.Connection>` _(mandatory)_ — active connection object.
- `-TableName <String>` _(mandatory)_ — table name.

**Return value:** array of `SqliteNative.ColumnInfo` objects with properties `ColumnId`, `Name`, `Type`, `NotNull`, `DefaultValue`, and `PrimaryKey`.

**Example:**

```powershell
Get-SqliteTableInfo -Connection $db -TableName "Users" | Format-Table -AutoSize
```

---

## Testing

The module includes an automated test suite for **Pester 3.4+**. Run from the repository root:

```powershell
Invoke-Pester .\Tests\SqliteNative.Tests.ps1
```

## Usage Examples

A complete demonstration script covering all module functions is available in the `Examples` folder:

```powershell
.\Examples\Examples.ps1
```

## Best Practices

- **Always close connections:** Wrap database operations in a `try { ... } finally { Close-SqliteDatabase -Connection $db }` block so the `.db` file does not remain locked if a script terminates unexpectedly.
- **Batch writes:** When inserting, updating, or deleting more than 10–20 rows, use `Add-SqliteData`, `Update-SqliteData`, or `Remove-SqliteData`, or wrap your loop in `Invoke-SqliteTransaction` — this speeds up writes by orders of magnitude.
- **Table and column names:** Schema and data cmdlets (`New-SqliteTable`, `Add-SqliteData`, `Update-SqliteData`, `Remove-SqliteData`, `Get-SqliteTableInfo`) automatically quote table and column names with double quotes (`"..."`), making spaces, brackets, and special characters safe. When writing raw queries in `Invoke-SqliteQuery`, quote special identifiers manually using double quotes (e.g., `SELECT "User [Name]" FROM "My Table";`).
