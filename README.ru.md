[English](README.md) | [Русский](README.ru.md)

# SqliteNative — нативный модуль SQLite для PowerShell 5.1

Легковесный PowerShell-модуль для прямой работы с базами данных SQLite через нативную библиотеку `sqlite3.dll` (механизм C# P/Invoke) **без использования сторонних .NET-сборок** (`System.Data.SQLite`, `Microsoft.Data.Sqlite` и т.д.).

## Особенности

- **Нулевые внешние зависимости:** требуется только сам файл `sqlite3.dll`.
- **Полная поддержка кириллицы:** корректный маршалинг строк в UTF-8 для данных и UTF-16 для имён столбцов.
- **Безопасность:** встроенная параметризация запросов (`?`, `@Name`, `:Name`, `$Name`) для защиты от SQL-инъекций, автоматическое экранирование идентификаторов (имён таблиц и столбцов со спецсимволами) и корректная обработка всех типов SQLite (`INTEGER`, `REAL`, `TEXT`, `BLOB`, `NULL`).
- **Пакетные SQL-скрипты:** выполнение нескольких SQL-запросов, разделённых точкой с запятой (включая триггеры `BEGIN ... END;` и комментарии), за один вызов через `pzTail`.
- **Высокая производительность:** пакетная вставка, обновление и удаление данных через конвейер с переиспользованием скомпилированных выражений (`sqlite3_reset`) внутри единой транзакции.
- **Конкурентный доступ:** поддержка ожидания блокировок (`BusyTimeout`) и режима журналирования `WAL`.

---

## Требования и установка

1. **PowerShell:** Windows PowerShell 5.1 (также совместим с PowerShell 7+).
2. **Библиотека `sqlite3.dll`:**
   - Скачайте архив **Precompiled Binaries for Windows** (`sqlite-dll-win-x64-*.zip`) с официального сайта [sqlite.org](https://sqlite.org).
   - Распакуйте `sqlite3.dll` в папку с модулем `SqliteNative.psm1` или в системный каталог `C:\Windows\System32`.
   - _Важно:_ разрядность `sqlite3.dll` (x64 или x86) должна совпадать с разрядностью запускаемого процесса PowerShell.

### Подключение и установка модуля

**Вариант 1: Локальный импорт из репозитория**
Положите `sqlite3.dll` в папку `SqliteNative\` (рядом с `SqliteNative.psm1`) или в `C:\Windows\System32`, затем импортируйте манифест:

```powershell
Import-Module .\SqliteNative\SqliteNative.psd1
```

**Вариант 2: Установка в систему (для автозагрузки из любого скрипта)**
Скопируйте вложенную папку `SqliteNative` (вместе с `sqlite3.dll`) в один из каталогов `$env:PSModulePath`, например:

```powershell
Copy-Item -Path .\SqliteNative -Destination "$HOME\Documents\WindowsPowerShell\Modules\" -Recurse -Force
```

После этого команды модуля будут доступны автоматически без явного вызова `Import-Module`.

---

## Справочник функций: Подключение и базовые запросы

### 1. `Open-SqliteDatabase`

Открывает существующий файл базы данных или создаёт новый. Также поддерживает создание временной БД в оперативной памяти (`:memory:`).

**Параметры:**

- `-Path <String>` _(обязательный)_ — путь к файлу БД или `:memory:`.
- `-BusyTimeoutMs <Int32>` — время ожидания освобождения заблокированной БД в миллисекундах (по умолчанию `5000`).
- `-EnableWal <Switch>` — включает режим журналирования `PRAGMA journal_mode=WAL;` для одновременного чтения и записи из разных процессов.

**Возвращаемое значение:** объект подключения `SqliteNative.Connection`.

**Пример:**

```powershell
$db = Open-SqliteDatabase -Path ".\app.db" -BusyTimeoutMs 5000 -EnableWal
```

---

### 2. `Close-SqliteDatabase`

Корректно закрывает соединение с базой данных и освобождает неуправляемые ресурсы. Поддерживает передачу объекта подключения по конвейеру.

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.

**Пример:**

```powershell
Close-SqliteDatabase -Connection $db
# Или через конвейер:
$db | Close-SqliteDatabase
```

---

### 3. `Invoke-SqliteQuery`

Универсальная функция для выполнения одиночных SQL-запросов (`CREATE`, `ALTER`, `INSERT`, `UPDATE`, `DELETE`, `SELECT`, `PRAGMA`) и пакетов SQL-инструкций, разделённых точкой с запятой (`pzTail`). Для `SELECT`-запросов возвращает массив объектов `[PSCustomObject]`.

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.
- `-Query <String>` _(обязательный)_ — текст SQL-запроса или многострочного SQL-скрипта.
- `-Parameters <Object[] | IDictionary>` — массив позиционных параметров (подставляются вместо символов `?`) или хэш-таблица (`@{ ... }`) для именованных параметров (`@Name`, `:Name`, `$Name`). Поддерживается только при выполнении одиночного запроса.

**Соответствие типов PowerShell -> SQLite:**

- `[int]`, `[long]`, `[bool]` -> `INTEGER`
- `[double]`, `[float]`, `[decimal]` -> `REAL`
- `[byte[]]` -> `BLOB`
- `$null` -> `NULL`
- Все остальные типы -> `TEXT` (UTF-8)

**Примеры:**

```powershell
# Выборка с позиционными параметрами (?)
$users = Invoke-SqliteQuery -Connection $db `
    -Query "SELECT Id, Name FROM Users WHERE Age >= ? AND Role = ?;" `
    -Parameters @(18, "Admin")

# Выборка с именованными параметрами (@Name, :Name, $Name)
$filtered = Invoke-SqliteQuery -Connection $db `
    -Query "SELECT * FROM Users WHERE Name = @Name AND Age >= :MinAge;" `
    -Parameters @{
        Name   = "Иван"
        MinAge = 25
    }

# Выполнение пакета SQL-запросов за один вызов (pzTail)
$initScript = @"
    CREATE TABLE Logs (Id INTEGER PRIMARY KEY, Message TEXT);
    INSERT INTO Logs (Message) VALUES ('Система запущена; шаг 1');
"@
Invoke-SqliteQuery -Connection $db -Query $initScript

# Запись бинарных данных (BLOB)
[byte[]]$fileBytes = [System.IO.File]::ReadAllBytes(".\icon.png")
Invoke-SqliteQuery -Connection $db `
    -Query "INSERT INTO Files (Name, Data) VALUES (?, ?);" `
    -Parameters @("icon.png", (,$fileBytes))
```

---

## Справочник функций: Транзакции и работа с данными

### 4. `Invoke-SqliteTransaction`

Выполняет блок кода внутри явной транзакции (`BEGIN TRANSACTION`). При успешном завершении автоматически выполняет `COMMIT`, а при возникновении любой ошибки — гарантированно делает `ROLLBACK` и пробрасывает исключение дальше.

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.
- `-ScriptBlock <ScriptBlock>` _(обязательный)_ — блок PowerShell-кода с операциями над БД.

**Пример:**

```powershell
Invoke-SqliteTransaction -Connection $db -ScriptBlock {
    Invoke-SqliteQuery -Connection $db -Query "UPDATE Wallets SET Balance = Balance - 500 WHERE UserId = 1;"
    Invoke-SqliteQuery -Connection $db -Query "UPDATE Wallets SET Balance = Balance + 500 WHERE UserId = 2;"
}
```

---

### 5. `Add-SqliteData`

Выполняет быструю пакетную вставку массива объектов (`[PSCustomObject]`) или хэш-таблиц (`[hashtable]`) в указанную таблицу. Поддерживает приём данных из конвейера. Автоматически оборачивает вставку в транзакцию (если не открыта внешняя) и переиспользует скомпилированный SQL-запрос.

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.
- `-TableName <String>` _(обязательный)_ — имя целевой таблицы.
- `-Data <Object[]>` _(обязательный, из конвейера)_ — массив объектов или словарей. Имена свойств/ключей должны совпадать с именами столбцов таблицы.
- `-OrIgnore <Switch>` — использует `INSERT OR IGNORE` (пропускает строки, нарушающие ограничения уникальности).
- `-OrReplace <Switch>` — использует `INSERT OR REPLACE` (перезаписывает существующие строки при конфликте ключей).

**Примеры:**

```powershell
# Загрузка данных из CSV через конвейер
Import-Csv .\employees.csv | Add-SqliteData -Connection $db -TableName "Employees"

# Вставка массива хэш-таблиц с игнорированием дубликатов
$batch = @(
    @{ Id = 1; Name = "Иван" }
    @{ Id = 2; Name = "Мария" }
)
Add-SqliteData -Connection $db -TableName "Users" -Data $batch -OrIgnore
```

---

### 6. `Update-SqliteData`

Выполняет быстрое пакетное обновление записей из объектов (`[PSCustomObject]`) или хэш-таблиц (`[hashtable]`) по ключевым столбцам (`-KeyColumns`). Поддерживает конвейер и переиспользует скомпилированный запрос `UPDATE` внутри транзакции.

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.
- `-TableName <String>` _(обязательный)_ — имя целевой таблицы.
- `-Data <Object[]>` _(обязательный, из конвейера)_ — массив объектов или словарей с обновляемыми полями и значениями ключевых столбцов.
- `-KeyColumns <String[]>` — массив имён столбцов для условия `WHERE` (по умолчанию `@('Id')`).

**Примеры:**

```powershell
# Обновление записей по ключу Id через конвейер
@(
    [PSCustomObject]@{ Id = 1; Name = "Иван Петров"; Role = "Lead" }
    [PSCustomObject]@{ Id = 2; Name = "Мария Сидорова"; Role = "Architect" }
) | Update-SqliteData -Connection $db -TableName "Users"

# Обновление по составному ключу
Update-SqliteData -Connection $db -TableName "OrderItems" -Data $items -KeyColumns @("OrderId", "ProductId")
```

---

### 7. `Remove-SqliteData`

Удаляет записи из таблицы пакетно по ключевым столбцам объектов (`-Data`) либо по SQL-условию фильтрации (`-Where`) с поддержкой параметров.

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.
- `-TableName <String>` _(обязательный)_ — имя целевой таблицы.
- `-Data <Object[]>` _(обязательный в наборе `ByObject`, из конвейера)_ — массив объектов или словарей со значениями ключевых столбцов для удаления.
- `-KeyColumns <String[]>` — массив имён ключевых столбцов для условия `WHERE` (по умолчанию `@('Id')`).
- `-Where <String>` _(обязательный в наборе `ByFilter`)_ — SQL-условие фильтрации (без ключевого слова `WHERE`).
- `-Parameters <Object[] | IDictionary>` — позиционные (`?`) или именованные (`@Name`) параметры для условия `-Where`.

**Примеры:**

```powershell
# Пакетное удаление по ключу Id через конвейер
@(
    @{ Id = 10 }
    @{ Id = 12 }
) | Remove-SqliteData -Connection $db -TableName "Users" -KeyColumns "Id"

# Удаление строк по параметризованному условию WHERE
Remove-SqliteData -Connection $db -TableName "Logs" `
    -Where "CreatedAt < @Cutoff" `
    -Parameters @{ Cutoff = "2025-01-01" }
```

---

## Справочник функций: Управление схемой и интроспекция

### 8. `New-SqliteTable`

Декларативно создаёт таблицу двумя способами: по явному словарю столбцов (`-Columns`) либо автоматически определяя структуру по образцу объекта (`-SampleObject`).

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.
- `-TableName <String>` _(обязательный)_ — имя создаваемой таблицы.
- `-Columns <IDictionary>` — словарь вида `@{ ИмяСтолбца = "ТИП И ОГРАНИЧЕНИЯ" }`. Рекомендуется использовать `[ordered]@{ ... }`.
- `-SampleObject <Object>` — объект-образец (`PSCustomObject` или `hashtable`), по свойствам которого будут автоматически выбраны типы SQLite.
- `-PrimaryKey <String>` — имя столбца, который нужно сделать первичным ключом (используется вместе с `-SampleObject`).
- `-AutoIncrement <Switch>` — добавляет `AUTOINCREMENT` к первичному ключу типа `INTEGER`.
- `-IfNotExists <Switch>` — добавляет условие `IF NOT EXISTS`.

**Примеры:**

```powershell
# Вариант 1: По явному описанию схемы
New-SqliteTable -Connection $db -TableName "Logs" -IfNotExists -Columns ([ordered]@{
    Id        = "INTEGER PRIMARY KEY AUTOINCREMENT"
    CreatedAt = "TEXT NOT NULL"
    Message   = "TEXT"
})

# Вариант 2: Автоматически по первому объекту из коллекции
$data = Import-Csv .\report.csv
New-SqliteTable -Connection $db -TableName "Report" -SampleObject $data[0] -IfNotExists
$data | Add-SqliteData -Connection $db -TableName "Report"
```

---

### 9. `Test-SqliteTable`

Проверяет существование таблицы с указанным именем в базе данных.

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.
- `-TableName <String>` _(обязательный)_ — имя таблицы.

**Возвращаемое значение:** `[bool]` (`$true` или `$false`).

**Пример:**

```powershell
if (-not (Test-SqliteTable -Connection $db -TableName "Settings")) {
    New-SqliteTable -Connection $db -TableName "Settings" -Columns @{ Key = "TEXT PRIMARY KEY"; Value = "TEXT" }
}
```

---

### 10. `Get-SqliteTableInfo`

Возвращает метаданные о столбцах существующей таблицы (обёртка над `PRAGMA table_info`).

**Параметры:**

- `-Connection <SqliteNative.Connection>` _(обязательный)_ — активный объект подключения.
- `-TableName <String>` _(обязательный)_ — имя таблицы.

**Возвращаемое значение:** массив объектов `SqliteNative.ColumnInfo` со свойствами `ColumnId`, `Name`, `Type`, `NotNull`, `DefaultValue`, `PrimaryKey`.

**Пример:**

```powershell
Get-SqliteTableInfo -Connection $db -TableName "Users" | Format-Table -AutoSize
```

---

## Тестирование

Модуль сопровождается набором автоматических тестов для фреймворка **Pester 3.4+**. Запуск из корня репозитория:

```powershell
Invoke-Pester .\Tests\SqliteNative.Tests.ps1
```

## Примеры использования

Готовый демонстрационный сценарий со всеми функциями модуля находится в папке `Examples`:

```powershell
.\Examples\Examples.ps1
```

## Рекомендации по эксплуатации

- **Всегда закрывайте соединение:** оборачивайте работу с базой в блок `try { ... } finally { Close-SqliteDatabase -Connection $db }`, чтобы файл `.db` не оставался заблокированным при аварийном завершении скрипта.
- **Пакетные операции:** при вставке, обновлении или удалении более 10–20 строк используйте `Add-SqliteData`, `Update-SqliteData`, `Remove-SqliteData` или оборачивайте цикл в `Invoke-SqliteTransaction` — это ускоряет работу в десятки раз.
- **Имена таблиц и столбцов:** функции управления схемой и данными (`New-SqliteTable`, `Add-SqliteData`, `Update-SqliteData`, `Remove-SqliteData`, `Get-SqliteTableInfo`) автоматически экранируют имена таблиц и столбцов двойными кавычками (`"..."`), поэтому пробелы, скобки и спецсимволы в них безопасны. При написании ручных запросов в `Invoke-SqliteQuery` экранируйте такие имена самостоятельно двойными кавычками (например, `SELECT "User [Name]" FROM "My Table";`).
