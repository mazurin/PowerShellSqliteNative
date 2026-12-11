# Контекст разработки проекта: Модуль `SqliteNative` для PowerShell 5.1

## 1. Цель и архитектура проекта
* **Назначение:** Нативный модуль PowerShell для прямой работы с базами данных SQLite через неуправляемую библиотеку `sqlite3.dll` (P/Invoke через C# `Add-Type`) **без зависимости от сторонних .NET-сборок** (`System.Data.SQLite`, `Microsoft.Data.Sqlite`).
* **Целевая среда:** Windows PowerShell 5.1 (.NET Framework 4.x), архитектура x64 (`Amd64`), тестирование на Pester 3.4.0+.
* **Лицензия:** MIT.

## 2. Структура файлов проекта
```text
SqliteNative/                  # Корень Git-репозитория (релиз v1.0.0)
├── SqliteNative/              # Пакет модуля (для копирования в \$env:PSModulePath)
│   ├── SqliteNative.psd1      # Манифест модуля (v1.0.0, PowerShellVersion 5.1, Amd64)
│   ├── SqliteNative.psm1      # Основной код (C#-обертка + 8 публичных функций + Comment-Based Help)
│   └── sqlite3.dll            # Нативная библиотека SQLite (x64, в .gitignore, скачивается отдельно)
├── Tests/
│   └── SqliteNative.Tests.ps1 # Модульные и интеграционные тесты (Pester 3.4+)
├── Examples/
│   └── Examples.ps1           # Исполняемый сценарий с примерами использования всех функций
├── .gitignore                 # Исключения Git (*.dll, временные *.db, *.wal, *.shm)
├── LICENSE                    # Текст лицензии MIT
├── README.md                  # Документация для пользователей
└── CONTEXT.md                 # Этот файл с техническим контекстом для ИИ-ассистента
```

## 3. Реализованный функционал (8 экспортируемых функций)
1. `Open-SqliteDatabase`: открывает/создаёт БД (файл или `:memory:`), настраивает `sqlite3_busy_timeout` (по умолчанию 5000 мс) и режим `PRAGMA journal_mode=WAL` (`-EnableWal`). Возвращает типизированный `[PSCustomObject]` с именем типа `SqliteNative.Connection` (свойства: `Handle`, `Path`, `IsOpen`, `InTransaction`).
2. `Close-SqliteDatabase`: закрывает соединение (поддерживает конвейер), сбрасывает `Handle` и флаги.
3. `Invoke-SqliteQuery`: выполняет одиночный SQL-запрос (`DDL`, `DML`, `SELECT`, `PRAGMA`) с позиционными параметрами (`?`). Возвращает `[PSCustomObject]` для выборок.
4. `Invoke-SqliteTransaction`: принимает `[scriptblock]`, открывает `BEGIN TRANSACTION`, делает `COMMIT` при успехе или гарантированный `ROLLBACK` при любой ошибке. Отслеживает флаг `$Connection.InTransaction`.
5. `Add-SqliteData`: быстрая пакетная вставка массива `[PSCustomObject]` или `[IDictionary]` (поддерживает конвейер `ValueFromPipeline`, ключи `-OrIgnore` и `-OrReplace`). Оборачивает вставку в локальную транзакцию (если не открыта внешняя) и переиспользует один скомпилированный `sqlite3_stmt` через `sqlite3_reset` + `sqlite3_clear_bindings`.
6. `New-SqliteTable`: создаёт таблицу декларативно по словарю `-Columns` (`@{ Col = "TYPE" }`) или автоматически по образцу объекта `-SampleObject` (с автоопределением типов SQLite и поддержкой `-PrimaryKey`, `-AutoIncrement`, `-IfNotExists`).
7. `Test-SqliteTable`: проверяет наличие таблицы в `sqlite_master` (`[bool]`).
8. `Get-SqliteTableInfo`: обёртка над `PRAGMA table_info`, возвращает объекты `SqliteNative.ColumnInfo`.

## 4. Критические технические решения и обойдённые баги PowerShell 5.1
При дальнейшей доработке модуля **обязательно учитывать** следующие особенности, выявленные и решённые в ходе разработки:

1. **Кодировка UTF-8 в .NET Framework (PS 5.1):**
   * В .NET Framework для PS 5.1 нет `UnmanagedType.LPUTF8Str`. Все строки (пути к файлам, SQL-текст, текстовые параметры) конвертируются в `byte[]` в кодировке UTF-8 с завершающим нулевым байтом `\0` через `SQLiteNative.StringToUTF8()`. При вызове `sqlite3_bind_text` передаётся длина `($strBytes.Length - 1)`.
2. **Имена столбцов в UTF-16:**
   * Для чтения имён столбцов используется `sqlite3_column_name16` + `[System.Runtime.InteropServices.Marshal]::PtrToStringUni()`, чтобы избежать проблем с кодировкой и обрезкой строк.
3. **Массив из 1 элемента в PowerShell:**
   * Цикл сбора имён столбцов обёрнут в `@(for (...) { ... })`, иначе при `ColumnCount == 1` возвращается `[string]` вместо массива, и обращение `$colNames[0]` берёт только первую букву имени столбца.
4. **Авто-распаковка и переупаковка `byte[]` (BLOB) в PS 5.1:**
   * При передаче `byte[]` через параметры или свойства `PSCustomObject` PowerShell оборачивает его в `PSObject` или конвертирует в `Object[]` из элементов `[byte]`.
   * Внутренняя функция `Set-SqliteStatementParameters` снимает слои `PSObject` / одноэлементных коллекций и обрабатывает как нативный `System.Byte[]`, так и `System.Object[]` (пересобирая его в нативный массив через `[System.Array]::CreateInstance([byte], $val.Length)` перед вызовом `sqlite3_bind_blob`).
5. **Кэширование C#-типа в AppDomain:**
   * Перед вызовом `Add-Type` стоит проверка `if (-not ([System.Management.Automation.PSTypeName]'SQLiteNative').Type)`. При изменении C#-кода в `SqliteNative.psm1` требуется перезапуск процесса PowerShell для выгрузки старого класса из памяти.
6. **Ограничение рендеринга при генерации кода в чате:**
   * В примерах и коде избегать написания пустых пар квадратных скобок подряд в тексте, либо использовать Reflection (`IsArray`, `GetElementType().FullName`, `[System.Array]::CreateInstance`), чтобы при копировании кода из интерфейса не терялись символы массива.

## 5. Потенциальные точки развития (Backlog)
* Поддержка именованных параметров в `Invoke-SqliteQuery` (передача `[hashtable]` вида `@{ Name = "Иван" }` для запросов с `@Name` / `:Name` через `sqlite3_bind_parameter_index`).
* Поддержка выполнения нескольких SQL-запросов в одной строке через цикл по указателю `pzTail` в `sqlite3_prepare_v2`.
* Командлеты `Update-SqliteData` / `Remove-SqliteData` по ключу.
