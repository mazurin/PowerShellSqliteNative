# Контекст разработки проекта: Модуль SqliteNative для PowerShell 5.1

## 1. Цель и архитектура проекта

- **Назначение:** Нативный модуль PowerShell для прямой работы с базами данных SQLite через неуправляемую библиотеку `sqlite3.dll` (P/Invoke через C# `Add-Type`) **без зависимости от сторонних .NET-сборок** (`System.Data.SQLite`, `Microsoft.Data.Sqlite`).
- **Целевая среда:** Windows PowerShell 5.1 (.NET Framework 4.x), архитектура x64 (`Amd64`), тестирование на Pester 3.4.0+.
- **Лицензия:** MIT.

## 2. Структура файлов проекта

```text
SqliteNative/                  # Корень Git-репозитория (актуальное состояние v1.1.0)
├── SqliteNative/              # Пакет модуля (для копирования в $env:PSModulePath)
│   ├── SqliteNative.psd1      # Манифест модуля (PowerShellVersion 5.1, Amd64)
│   ├── SqliteNative.psm1      # Основной код (C#-обертка + внутренние хелперы + 10 публичных функций + Comment-Based Help)
│   └── sqlite3.dll            # Нативная библиотека SQLite (x64, в .gitignore, скачивается отдельно)
├── Tests/
│   └── SqliteNative.Tests.ps1 # Модульные и интеграционные тесты (Pester 3.4+)
├── Examples/
│   └── Examples.ps1           # Исполняемый сценарий с примерами использования всех функций
├── .gitignore                 # Исключения Git (*.dll, временные *.db, *.wal, *.shm)
├── LICENSE                    # Текст лицензии MIT
├── README.md                  # Документация для пользователей (EN)
├── README.ru.md               # Документация для пользователей (RU)
└── CONTEXT.md                 # Этот файл с техническим контекстом для ИИ-ассистента
```

## 3. Реализованный функционал (8 экспортируемых функций + внутренние хелперы)

1. `Open-SqliteDatabase`: открывает/создаёт БД (файл или `:memory:`), настраивает `sqlite3_busy_timeout` (по умолчанию 5000 мс) и режим `PRAGMA journal_mode=WAL` (`-EnableWal`). Возвращает типизированный `[PSCustomObject]` с именем типа `SqliteNative.Connection` (свойства: `Handle`, `Path`, `IsOpen`, `InTransaction`).
2. `Close-SqliteDatabase`: закрывает соединение (поддерживает конвейер `ValueFromPipeline`), сбрасывает `Handle` и флаги.
3. `Invoke-SqliteQuery` : выполняет одиночный SQL-запрос ( `DDL` , `DML` , `SELECT` , `PRAGMA` ) с поддержкой как позиционных параметров ( ? — передаётся массив или скаляр), так и именованных параметров ( `@Name` , `:Name` , `$Name` — передаётся `[IDictionary]` через `sqlite3_bind_parameter_index` ). Возвращает `[PSCustomObject]` для выборок.
4. `Invoke-SqliteTransaction`: принимает `[scriptblock]`, открывает `BEGIN TRANSACTION`, делает `COMMIT` при успехе или гарантированный `ROLLBACK` при любой ошибке. Отслеживает флаг `$Connection.InTransaction` и запрещает вложенные транзакции.
5. `Add-SqliteData`: быстрая пакетная вставка массива `[PSCustomObject]` или `[IDictionary]` (поддерживает конвейер `ValueFromPipeline` и `[AllowEmptyCollection()]`, ключи `-OrIgnore` и `-OrReplace`). Оборачивает вставку в локальную транзакцию (если не открыта внешняя), переиспользует скомпилированный `sqlite3_stmt` через `sqlite3_reset` + `sqlite3_clear_bindings` и гарантированно освобождает `stmt` и делает `ROLLBACK` при ошибке в блоке `process`.
6. `New-SqliteTable`: создаёт таблицу декларативно по словарю `-Columns` (`@{ Col = "TYPE" }`) или автоматически по образцу объекта `-SampleObject` (с автоопределением типов SQLite и поддержкой `-PrimaryKey`, `-AutoIncrement`, `-IfNotExists`).
7. `Test-SqliteTable`: проверяет наличие таблицы в `sqlite_master` (`[bool]`).
8. `Get-SqliteTableInfo`: обёртка над `PRAGMA table_info`, возвращает объекты `SqliteNative.ColumnInfo`.
9. `Invoke-SqliteQuery`: выполняет одиночный запрос или пакет инструкций через `pzTail`; поддерживает позиционные (?) и именованные (`@Name`, `:Name`, `$Name`) параметры (только для одиночных запросов).
10. `Update-SqliteData`: пакетное обновление записей из объектов или словарей по ключевым столбцам (`-KeyColumns`) с переиспользованием `sqlite3_stmt` внутри транзакции.
11. `Remove-SqliteData`: удаление записей в двух режимах — пакетно по ключевым столбцам объектов из конвейера (`-Data`, `-KeyColumns`) или по условию фильтрации (`-Where`, `-Parameters`).

**Внутренние хелперы (не экспортируются, соблюдают одобренные глаголы `Get-Verb`):**

- `Format-SqliteIdentifier`: экранирование идентификаторов двойными кавычками (`"` -> `""`).
- `Test-SqliteByteArray`: строгая проверка `byte[]` и `Object[]`, состоящего исключительно из `[byte]` (исключает ложное определение строковых/числовых массивов как `BLOB`).
- `Assert-SqliteConnection`: валидация активности соединения (`IsOpen` и `Handle`).
- `New-SqliteException`: формирование `RuntimeException` с текстом из `sqlite3_errmsg`.
- `Get-SqliteObjectMap`: унифицированное извлечение ключей и значений из `[IDictionary]` и `[PSCustomObject]`.
- `Set-SqliteSingleParameter` / `Set-SqliteStatementParameters` : привязка значений (`NULL`, `BLOB`, `Int64`, `Double`, `Text`) по индексу, разрешение имён параметров через `sqlite3_bind_parameter_index` и защита от авто-распаковки массивов PowerShell 5.1.

## 4. Критические технические решения и обойдённые баги PowerShell 5.1

При дальнейшей доработке модуля **обязательно учитывать** следующие особенности, выявленные и решённые в ходе разработки:

1. **Кодировка UTF-8 в .NET Framework (PS 5.1):**
   - В .NET Framework для PS 5.1 нет `UnmanagedType.LPUTF8Str`. Все строки (пути к файлам, SQL-текст, текстовые параметры) конвертируются в `byte[]` в кодировке UTF-8 с завершающим нулевым байтом `\0` через `SQLiteNative.StringToUTF8()`. При вызове `sqlite3_bind_text` передаётся длина `($strBytes.Length - 1)`.
2. **Имена столбцов в UTF-16:**
   - Для чтения имён столбцов используется `sqlite3_column_name16` + `[System.Runtime.InteropServices.Marshal]::PtrToStringUni()`, чтобы избежать проблем с кодировкой и обрезкой строк.
3. **Массив из 1 элемента в PowerShell:**
   - Цикл сбора имён столбцов обёрнут в `@(for (...) { ... })`, иначе при `ColumnCount == 1` возвращается `[string]` вместо массива, и обращение `$colNames[0]` берёт только первую букву имени столбца.
4. **Авто-распаковка и переупаковка `byte[]` (BLOB) в PS 5.1:**
   - При передаче `byte[]` через параметры или свойства `PSCustomObject` PowerShell оборачивает его в `PSObject` или конвертирует в `Object[]` из элементов `[byte]`.
   - `Test-SqliteByteArray` и `Set-SqliteStatementParameters` снимают слои `PSObject` / одноэлементных коллекций и проверяют, что все элементы `Object[]` имеют тип `[byte]`, пересобирая массив через `[System.Array]::CreateInstance([byte], $val.Length)` перед вызовом `sqlite3_bind_blob`.
5. **Экранирование идентификаторов в SQLite:**
   - SQLite не поддерживает экранирование закрывающей квадратной скобки через `]]` внутри `[...]`. Все динамически подставляемые имена таблиц и столбцов экранируются стандартными двойными кавычками `"..."` с удвоением `"` -> `""` через `Format-SqliteIdentifier`.
6. **Обработка ошибок в конвейерных функциях (`process`/`end`):**
   - При возникновении ошибки внутри блока `process` PowerShell прерывает конвейер и не выполняет блок `end`. Очистка неуправляемых ресурсов (`Finalize($stmt)`) и откат локальной транзакции (`ROLLBACK` + сброс `$Connection.InTransaction = $false`) обязательно дублируются в `catch` блока `process`.
7. **Области видимости в Pester 3.4 и PSScriptAnalyzer:**
   - В тестах Pester 3.4 переменные из `BeforeEach`/`AfterEach` должны объявляться через `$script:db`, иначе создаётся локальная переменная внутри хука, а анализатор выдаёт `PSUseDeclaredVarsMoreThanAssignments`.
   - Имена всех функций модуля (включая приватные) должны использовать только одобренные глаголы из `Get-Verb` (правило `PSUseApprovedVerbs`).
8. **Кэширование C#-типа в AppDomain:**
   - Перед вызовом `Add-Type` стоит проверка `if (-not ([System.Management.Automation.PSTypeName]'SQLiteNative').Type)`. При изменении C#-кода в `SqliteNative.psm1` требуется перезапуск процесса PowerShell для выгрузки старого класса из памяти.
9. **Ограничение рендеринга при генерации кода в чате:**
   - В примерах и коде избегать написания пустых пар квадратных скобок подряд в тексте, либо использовать Reflection (`IsArray`, `GetElementType().FullName`, `[System.Array]::CreateInstance`), чтобы при копировании кода из интерфейса не терялись символы массива.
10. **Особенности распаковки массивов и строк в PS 5.1 при типе `[object]`:**
    - В PowerShell `[string]` реализует `System.Collections.IList`, поэтому при проверке позиционных параметров обязательно исключать `-not ($Parameters -is [string])`, иначе строка итерируется посимвольно.
    - Присваивание массива через конструкцию `$x = if (...) { @($val) }` пропускает результат через конвейер и автоматически разворачивает 1-элементный массив обратно в скаляр (вплоть до индексации первого символа строки). Ветвление для коллекций и одиночных значений выполняется напрямую без промежуточного оборачивания в `@(...)`.
11. **Маршалинг памяти для pzTail:** буфер UTF-8 выделяется один раз через `Marshal.AllocHGlobal` и освобождается в `finally` через `Marshal`. `FreeHGlobal`; цикл завершается, когда следующий байт равен `0` или `Prepare` возвращает `IntPtr.Zero` для хвостовых пробелов и комментариев.

## 5. Потенциальные точки развития (Backlog)

- поддержка SQLITE_BUSY_RECOVERY
