[English](README.md) | [Русский](README.ru.md)

# SqliteNative — Native SQLite Module for PowerShell 5.1+

A lightweight PowerShell wrapper that talks directly to `sqlite3.dll` using C# P/Invoke, avoiding external .NET drivers.

## Key Capabilities
- **No external assemblies:** Relies strictly on the native `sqlite3.dll` binary.
- **Unicode ready:** Properly handles UTF-8 text payloads and UTF-16 column headers.
- **Safe execution:** Supports `?` positional placeholders and maps `INTEGER`, `REAL`, `TEXT`, `BLOB`, and `NULL` types cleanly.
- **Fast bulk loading:** Streams pipeline objects into a single transaction while reusing prepared statements.
- **Concurrency:** Supports busy timeouts and WAL mode for multi-process access.

## Setup

Requires Windows PowerShell 5.1 (or PowerShell 7+) and the official `sqlite3.dll` binary matching your process architecture (x64/x86). Place the DLL in the module directory or `System32`.

```powershell
# Import locally
Import-Module .\SqliteNative\SqliteNative.psd1

# Or copy to your PowerShell Modules folder for auto-loading
Copy-Item -Path .\SqliteNative -Destination "$HOME\Documents\WindowsPowerShell\Modules\" -Recurse -Force
```

## Available Commands

### Connection & Queries
- **`Open-SqliteDatabase`** — Opens or creates a database file (or `:memory:`). Accepts `-Path`, `-BusyTimeoutMs` (default `5000`), and `-EnableWal`.
- **`Close-SqliteDatabase`** — Closes an active connection and frees native handles (supports pipeline input).
- **`Invoke-SqliteQuery`** — Runs any SQL statement with optional `-Parameters`. Maps PowerShell ints/bools to `INTEGER`, floats/decimals to `REAL`, byte arrays to `BLOB`, `$null` to `NULL`, and other values to `TEXT`.

### Transactions & Bulk Insert
- **`Invoke-SqliteTransaction`** — Wraps a `-ScriptBlock` inside `BEGIN TRANSACTION`, committing on success or rolling back on errors.
- **`Add-SqliteData`** — Streams `PSCustomObject` or `hashtable` collections into `-TableName` within a transaction. Supports `-OrIgnore` and `-OrReplace`.

### Schema Management
- **`New-SqliteTable`** — Creates a table from an explicit `-Columns` dictionary or infers types from a `-SampleObject`. Supports `-PrimaryKey`, `-AutoIncrement`, and `-IfNotExists`.
- **`Test-SqliteTable`** — Returns `$true` or `$false` indicating whether `-TableName` exists.
- **`Get-SqliteTableInfo`** — Returns column metadata (`ColumnId`, `Name`, `Type`, `NotNull`, `DefaultValue`, `PrimaryKey`) via `PRAGMA table_info`.

## Quick Example

```powershell
$db = Open-SqliteDatabase -Path ".\data.db" -EnableWal
try {
    New-SqliteTable -Connection $db -TableName "Items" -IfNotExists -Columns ([ordered]@{
        Id    = "INTEGER PRIMARY KEY AUTOINCREMENT"
        Title = "TEXT NOT NULL"
    })
    Invoke-SqliteQuery -Connection $db -Query "INSERT INTO Items (Title) VALUES (?);" -Parameters @("Sample")
} finally {
    Close-SqliteDatabase -Connection $db
}
```

## Testing & Demos
Run Pester 3.4+ tests from the root folder with `Invoke-Pester .\Tests\SqliteNative.Tests.ps1`, or explore `.\Examples\Examples.ps1` for full usage scenarios.
