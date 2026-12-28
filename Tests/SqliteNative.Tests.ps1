$RepoRoot = Split-Path -Parent $PSScriptRoot
$ModulePath = Join-Path $RepoRoot "SqliteNative\SqliteNative.psd1"
Import-Module $ModulePath -Force

Describe "Тестирование модуля SqliteNative (PowerShell 5.1)" {

    Context "Подключение и управление жизненным циклом БД" {
        It "Должен создавать БД в памяти (:memory:) и возвращать валидный объект подключения" {
            $db = Open-SqliteDatabase -Path ":memory:"
            $db.IsOpen | Should Be $true
            $db.Handle | Should Not Be ([IntPtr]::Zero)
            $db.Path | Should Be ":memory:"
            
            Close-SqliteDatabase -Connection $db
            $db.IsOpen | Should Be $false
            $db.Handle | Should Be ([IntPtr]::Zero)
        }

        It "Должен создавать физический файл БД на диске" {
            $tempDb = Join-Path $env:TEMP "pester_test_$(Get-Random).db"
            try {
                $db = Open-SqliteDatabase -Path $tempDb
                Close-SqliteDatabase -Connection $db
                Test-Path $tempDb | Should Be $true
            }
            finally {
                if (Test-Path $tempDb) { Remove-Item $tempDb -Force }
            }
        }

        It "Должен выбрасывать исключение при невозможности открыть БД по некорректному пути" {
            { Open-SqliteDatabase -Path "Z:\NonExistentFolder_999\test.db" } | Should Throw
        }

        It "Должен выбрасывать исключение при попытке выполнить запрос к закрытой БД" {
            $db = Open-SqliteDatabase -Path ":memory:"
            Close-SqliteDatabase -Connection $db
            { Invoke-SqliteQuery -Connection $db -Query "SELECT 1;" } | Should Throw
        }
    }

    Context "DDL-операции (Создание и изменение структуры таблиц)" {
        $db = $null
        BeforeEach {
            $db = Open-SqliteDatabase -Path ":memory:"
        }
        AfterEach {
            if ($db -and $db.IsOpen) {
                Close-SqliteDatabase -Connection $db
            }
        }

        It "Должен создавать новую таблицу" {
            Invoke-SqliteQuery -Connection $db -Query "CREATE TABLE Items (Id INTEGER PRIMARY KEY, Title TEXT);"
            $tables = Invoke-SqliteQuery -Connection $db -Query "SELECT name FROM sqlite_master WHERE type='table' AND name='Items';"
            $tables.name | Should Be "Items"
        }

        It "Должен изменять структуру таблицы через ALTER TABLE" {
            Invoke-SqliteQuery -Connection $db -Query "CREATE TABLE Items (Id INTEGER PRIMARY KEY);"
            Invoke-SqliteQuery -Connection $db -Query "ALTER TABLE Items ADD COLUMN Price REAL;"
            
            $columns = Invoke-SqliteQuery -Connection $db -Query "PRAGMA table_info(Items);"
            $columns.name -contains "Price" | Should Be $true
        }
    }

    Context "Типы данных, кодировка UTF-8 и защита от SQL-инъекций" {
        $db = $null
        BeforeEach {
            $db = Open-SqliteDatabase -Path ":memory:"
            Invoke-SqliteQuery -Connection $db -Query @"
                CREATE TABLE DataTypes (
                    Id INTEGER PRIMARY KEY AUTOINCREMENT,
                    TextVal TEXT,
                    IntVal INTEGER,
                    RealVal REAL,
                    BlobVal BLOB,
                    NullVal TEXT
                );
"@
        }
        AfterEach {
            if ($db -and $db.IsOpen) {
                Close-SqliteDatabase -Connection $db
            }
        }

        It "Должен корректно сохранять и читать кириллицу и спецсимволы (UTF-8)" {
            $cyrillic = "Привет, мир! Проверка ё, ъ, № и спецсимволов: ' `" ; --"
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO DataTypes (TextVal) VALUES (?);" -Parameters @($cyrillic)
            
            $res = Invoke-SqliteQuery -Connection $db -Query "SELECT TextVal FROM DataTypes;"
            $res.TextVal | Should Be $cyrillic
        }

        It "Должен корректно поддерживать кириллические алиасы столбцов (UTF-16)" {
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO DataTypes (TextVal) VALUES ('Тест');"
            $res = Invoke-SqliteQuery -Connection $db -Query "SELECT TextVal AS ТекстовоеПоле FROM DataTypes;"
            $res.ТекстовоеПоле | Should Be "Тест"
        }

        It "Должен корректно обрабатывать числа (Int64, Double), NULL и BLOB" {
            [byte[]]$bytes = @(0x01, 0x02, 0xFE, 0xFF)
            $bigInt = [long]5000000000
            $floatNum = 3.14159

            # Унарная запятая (,$bytes) защищает массив байтов от распаковки в плоский список
            Invoke-SqliteQuery -Connection $db `
                -Query "INSERT INTO DataTypes (IntVal, RealVal, BlobVal, NullVal) VALUES (?, ?, ?, ?);" `
                -Parameters @($bigInt, $floatNum, (,$bytes), $null)

            $res = Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM DataTypes;"
            
            $res.IntVal | Should Be $bigInt
            $res.RealVal | Should Be $floatNum
            $res.NullVal | Should Be $null
            $res.BlobVal.Length | Should Be 4
            $res.BlobVal[2] | Should Be 0xFE
        }

        It "Должен предотвращать SQL-инъекции через параметризацию" {
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO DataTypes (TextVal) VALUES ('SafeData');"
            $maliciousInput = "'; DROP TABLE DataTypes; --"
            
            $res = Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM DataTypes WHERE TextVal = ?;" -Parameters @($maliciousInput)
            $res | Should Be $null

            $check = Invoke-SqliteQuery -Connection $db -Query "SELECT COUNT(*) AS Cnt FROM DataTypes;"
            $check.Cnt | Should Be 1
        }
    }

    Context "CRUD-операции, транзакции и обработка ошибок" {
        $db = $null
        BeforeEach {
            $db = Open-SqliteDatabase -Path ":memory:"
            Invoke-SqliteQuery -Connection $db -Query "CREATE TABLE Users (Id INTEGER PRIMARY KEY, Name TEXT, Active INTEGER);"
        }
        AfterEach {
            if ($db -and $db.IsOpen) {
                Close-SqliteDatabase -Connection $db
            }
        }

        It "Должен выполнять UPDATE и DELETE" {
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO Users (Name, Active) VALUES (?, ?);" -Parameters @("Алексей", 1)
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO Users (Name, Active) VALUES (?, ?);" -Parameters @("Борис", 1)

            Invoke-SqliteQuery -Connection $db -Query "UPDATE Users SET Active = 0 WHERE Name = ?;" -Parameters @("Алексей")
            Invoke-SqliteQuery -Connection $db -Query "DELETE FROM Users WHERE Name = ?;" -Parameters @("Борис")

            $users = @(Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Users;")
            $users.Count | Should Be 1
            $users[0].Name | Should Be "Алексей"
            $users[0].Active | Should Be 0
        }

        It "Должен откатывать изменения при ROLLBACK транзакции" {
            Invoke-SqliteQuery -Connection $db -Query "BEGIN TRANSACTION;"
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO Users (Name, Active) VALUES ('Временный', 1);"
            Invoke-SqliteQuery -Connection $db -Query "ROLLBACK;"

            $count = (Invoke-SqliteQuery -Connection $db -Query "SELECT COUNT(*) AS Cnt FROM Users;").Cnt
            $count | Should Be 0
        }

        It "Должен выбрасывать исключение при синтаксической ошибке в SQL" {
            { Invoke-SqliteQuery -Connection $db -Query "SELEC * FRM Users;" } | Should Throw
        }
    }

    Context "Граничные случаи и стабильность (Edge Cases)" {
        $db = $null
        BeforeEach { $db = Open-SqliteDatabase -Path ":memory:" }
        AfterEach  { if ($db -and $db.IsOpen) { Close-SqliteDatabase -Connection $db } }

        It "Должен корректно различать пустую строку ('') и NULL" {
            Invoke-SqliteQuery -Connection $db -Query "CREATE TABLE Edge (StrVal TEXT, NullVal TEXT);"
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO Edge VALUES (?, ?);" -Parameters @("", $null)
            
            $res = Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Edge;"
            $res.StrVal | Should Be ""
            $res.NullVal | Should Be $null
        }

        It "Должен корректно сохранять пустой BLOB (0 байт)" {
            Invoke-SqliteQuery -Connection $db -Query "CREATE TABLE Blobs (Data BLOB);"
            [byte[]]$emptyBytes = @()
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO Blobs VALUES (?);" -Parameters @(,$emptyBytes)
            
            $res = Invoke-SqliteQuery -Connection $db -Query "SELECT Data FROM Blobs;"
            $res.Data.Length | Should Be 0
        }

        It "Должен создавать БД по пути с кириллицей" {
            $cyrPath = Join-Path $env:TEMP "Тестовая_Папка_$(Get-Random)\база_данных.db"
            $dir = Split-Path -Parent $cyrPath
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            try {
                $fileDb = Open-SqliteDatabase -Path $cyrPath
                Close-SqliteDatabase -Connection $fileDb
                Test-Path $cyrPath | Should Be $true
            }
            finally {
                Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Context "Высокоуровневые функции: Invoke-SqliteTransaction и Add-SqliteData" {
        $db = $null
        BeforeEach {
            $db = Open-SqliteDatabase -Path ":memory:"
            Invoke-SqliteQuery -Connection $db -Query @"
                CREATE TABLE Employees (
                    Id INTEGER PRIMARY KEY,
                    FullName TEXT NOT NULL,
                    Salary REAL,
                    Photo BLOB
                );
"@
        }
        AfterEach {
            if ($db -and $db.IsOpen) {
                Close-SqliteDatabase -Connection $db
            }
        }

        It "Add-SqliteData должен вставлять массив PSCustomObject через конвейер (включая BLOB и NULL)" {
            $avatar = [System.Text.Encoding]::ASCII.GetBytes("PNG!")
            $batch = @(
                [PSCustomObject]@{ Id = 1; FullName = "Смирнов А.А."; Salary = 120000.50; Photo = $avatar }
                [PSCustomObject]@{ Id = 2; FullName = "Кузнецова Е.В."; Salary = 95000.00; Photo = $null }
                [PSCustomObject]@{ Id = 3; FullName = "Попов И.С."; Salary = 110000.00; Photo = $null }
            )

            $batch | Add-SqliteData -Connection $db -TableName "Employees"

            $rows = @(Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Employees ORDER BY Id;")
            $rows.Count | Should Be 3
            $rows[0].FullName | Should Be "Смирнов А.А."
            $rows[0].Salary | Should Be 120000.50
            $rows[0].Photo.Length | Should Be 4
            $rows[1].Photo | Should Be $null
        }

        It "Add-SqliteData должен поддерживать массив хэш-таблиц и ключ -OrIgnore" {
            $initial = @(
                @{ Id = 10; FullName = "Первый"; Salary = 50000 }
            )
            Add-SqliteData -Connection $db -TableName "Employees" -Data $initial

            $duplicateBatch = @(
                @{ Id = 10; FullName = "Дубликат (должен игнорироваться)"; Salary = 99999 }
                @{ Id = 11; FullName = "Второй"; Salary = 60000 }
            )
            Add-SqliteData -Connection $db -TableName "Employees" -Data $duplicateBatch -OrIgnore

            $rows = @(Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Employees ORDER BY Id;")
            $rows.Count | Should Be 2
            $rows[0].FullName | Should Be "Первый"
            $rows[1].FullName | Should Be "Второй"
        }

        It "Invoke-SqliteTransaction должен фиксировать изменения при успешном выполнении" {
            Invoke-SqliteTransaction -Connection $db -ScriptBlock {
                @(
                    @{ Id = 1; FullName = "Тест 1"; Salary = 100 }
                    @{ Id = 2; FullName = "Тест 2"; Salary = 200 }
                ) | Add-SqliteData -Connection $db -TableName "Employees"
            }

            $count = (Invoke-SqliteQuery -Connection $db -Query "SELECT COUNT(*) AS Cnt FROM Employees;").Cnt
            $count | Should Be 2
            $db.InTransaction | Should Be $false
        }

        It "Invoke-SqliteTransaction должен автоматически делать ROLLBACK при ошибке внутри блока" {
            {
                Invoke-SqliteTransaction -Connection $db -ScriptBlock {
                    @{ Id = 1; FullName = "Успешная строка"; Salary = 100 } | Add-SqliteData -Connection $db -TableName "Employees"
                    throw "Искусственный сбой бизнес-логики!"
                }
            } | Should Throw

            $count = (Invoke-SqliteQuery -Connection $db -Query "SELECT COUNT(*) AS Cnt FROM Employees;").Cnt
            $count | Should Be 0
            $db.InTransaction | Should Be $false
        }
    }

    Context "Управление схемой: New-SqliteTable, Test-SqliteTable и Get-SqliteTableInfo" {
        $db = $null
        BeforeEach { $db = Open-SqliteDatabase -Path ":memory:" }
        AfterEach  { if ($db -and $db.IsOpen) { Close-SqliteDatabase -Connection $db } }

        It "Test-SqliteTable должен возвращать false для несуществующей таблицы и true после создания" {
            Test-SqliteTable -Connection $db -TableName "Products" | Should Be $false

            New-SqliteTable -Connection $db -TableName "Products" -Columns ([ordered]@{
                Id    = "INTEGER PRIMARY KEY AUTOINCREMENT"
                Title = "TEXT NOT NULL"
                Price = "REAL DEFAULT 0"
            })

            Test-SqliteTable -Connection $db -TableName "Products" | Should Be $true
        }

        It "Get-SqliteTableInfo должен корректно возвращать структуру и ограничения столбцов" {
            New-SqliteTable -Connection $db -TableName "Products" -Columns ([ordered]@{
                Id    = "INTEGER PRIMARY KEY"
                Title = "TEXT NOT NULL"
                Stock = "INTEGER DEFAULT 10"
            })

            $info = @(Get-SqliteTableInfo -Connection $db -TableName "Products")
            $info.Count | Should Be 3

            $info[0].Name | Should Be "Id"
            $info[0].Type | Should Be "INTEGER"
            $info[0].PrimaryKey | Should Be $true

            $info[1].Name | Should Be "Title"
            $info[1].NotNull | Should Be $true
            $info[1].PrimaryKey | Should Be $false

            $info[2].Name | Should Be "Stock"
            $info[2].DefaultValue | Should Be "10"
        }

        It "Get-SqliteTableInfo должен выбрасывать исключение для несуществующей таблицы" {
            { Get-SqliteTableInfo -Connection $db -TableName "GhostTable" } | Should Throw
        }

        It "New-SqliteTable должен автоматически определять типы по -SampleObject" {
            $sample = [PSCustomObject]@{
                UserId   = 101
                FullName = "Тестов Т.Т."
                Rating   = 4.85
                Avatar   = [System.Text.Encoding]::ASCII.GetBytes("IMG!")
            }

            New-SqliteTable -Connection $db -TableName "AutoUsers" -SampleObject $sample -PrimaryKey "UserId" -AutoIncrement

            $info = @(Get-SqliteTableInfo -Connection $db -TableName "AutoUsers")
            ($info | Where-Object Name -eq "UserId").Type | Should Be "INTEGER"
            ($info | Where-Object Name -eq "UserId").PrimaryKey | Should Be $true
            ($info | Where-Object Name -eq "FullName").Type | Should Be "TEXT"
            ($info | Where-Object Name -eq "Rating").Type | Should Be "REAL"
            ($info | Where-Object Name -eq "Avatar").Type | Should Be "BLOB"

            # Проверяем связку: вставка образца в автоматически созданную таблицу
            $sample | Add-SqliteData -Connection $db -TableName "AutoUsers"
            $saved = Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM AutoUsers;"
            $saved.FullName | Should Be "Тестов Т.Т."
            $saved.Avatar.Length | Should Be 4
        }

        It "New-SqliteTable с флагом -IfNotExists не должен падать при повторном вызове" {
            $schema = @{ Id = "INTEGER PRIMARY KEY"; Val = "TEXT" }
            New-SqliteTable -Connection $db -TableName "SafeTable" -Columns $schema
            { New-SqliteTable -Connection $db -TableName "SafeTable" -Columns $schema -IfNotExists } | Should Not Throw
        }
    }

    Context "Конкурентный доступ: BusyTimeout и режим WAL" {
        It "Должен включать режим журналирования WAL для файловой БД" {
            $tempDb = Join-Path $env:TEMP "pester_wal_$(Get-Random).db"
            try {
                $db = Open-SqliteDatabase -Path $tempDb -EnableWal
                $mode = (Invoke-SqliteQuery -Connection $db -Query "PRAGMA journal_mode;").journal_mode
                Close-SqliteDatabase -Connection $db

                $mode | Should Be "wal"
            }
            finally {
                Remove-Item "$tempDb*" -Force -ErrorAction SilentlyContinue
            }
        }

        It "Должен дожидаться освобождения блокировки благодаря BusyTimeout при конкурентной записи" {
            $tempDb = Join-Path $env:TEMP "pester_busy_$(Get-Random).db"
            
            try {
                # Создаем таблицу в основном процессе
                $db = Open-SqliteDatabase -Path $tempDb -BusyTimeoutMs 5000 -EnableWal
                Invoke-SqliteQuery -Connection $db -Query "CREATE TABLE ConcurrentLog (Source TEXT);"
                Close-SqliteDatabase -Connection $db

                # Запускаем фоновый процесс, который захватит блокировку записи на 800 мс
                $job = Start-Job -ScriptBlock {
                    param($mod, $path)
                    Import-Module $mod -Force
                    $bgDb = Open-SqliteDatabase -Path $path -BusyTimeoutMs 5000
                    Invoke-SqliteQuery -Connection $bgDb -Query "BEGIN IMMEDIATE TRANSACTION;"
                    Invoke-SqliteQuery -Connection $bgDb -Query "INSERT INTO ConcurrentLog (Source) VALUES ('BackgroundJob');"
                    Start-Sleep -Milliseconds 800
                    Invoke-SqliteQuery -Connection $bgDb -Query "COMMIT;"
                    Close-SqliteDatabase -Connection $bgDb
                } -ArgumentList $ModulePath, $tempDb

                # Даем фоновому процессу 200 мс, чтобы он гарантированно успел заблокировать БД
                Start-Sleep -Milliseconds 200

                # Основной процесс пытается записать данные во время активной блокировки (должен подождать и не упасть)
                $mainDb = Open-SqliteDatabase -Path $tempDb -BusyTimeoutMs 5000
                try {
                    { Invoke-SqliteQuery -Connection $mainDb -Query "INSERT INTO ConcurrentLog (Source) VALUES ('MainProcess');" } | Should Not Throw
                    
                    Wait-Job $job | Out-Null
                    Receive-Job $job | Out-Null

                    $rows = @(Invoke-SqliteQuery -Connection $mainDb -Query "SELECT Source FROM ConcurrentLog;")
                    $rows.Count | Should Be 2
                    $rows.Source -contains "BackgroundJob" | Should Be $true
                    $rows.Source -contains "MainProcess" | Should Be $true
                }
                finally {
                    Close-SqliteDatabase -Connection $mainDb
                    Remove-Job $job -Force -ErrorAction SilentlyContinue
                }
            }
            finally {
                Remove-Item "$tempDb*" -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Context "Регрессионные тесты и граничные сценарии (патчи стабильности)" {
        $db = $null
        BeforeEach { $db = Open-SqliteDatabase -Path ":memory:" }
        AfterEach  { if ($db -and $db.IsOpen) { Close-SqliteDatabase -Connection $db } }

        It "Close-SqliteDatabase должен поддерживать передачу соединения по конвейеру" {
            $pipeDb = Open-SqliteDatabase -Path ":memory:"
            $pipeDb | Close-SqliteDatabase
            $pipeDb.IsOpen | Should Be $false
            $pipeDb.Handle | Should Be ([IntPtr]::Zero)
        }

        It "Add-SqliteData должен откатывать транзакцию, сбрасывать InTransaction и освобождать stmt при ошибке вставки" {
            New-SqliteTable -Connection $db -TableName "StrictUsers" -Columns ([ordered]@{
                Id   = "INTEGER PRIMARY KEY"
                Name = "TEXT NOT NULL"
            })

            $badBatch = @(
                @{ Id = 1; Name = "Валидный пользователь" }
                @{ Id = 2; Name = $null } # Нарушение NOT NULL в середине пакета
            )

            { Add-SqliteData -Connection $db -TableName "StrictUsers" -Data $badBatch } | Should Throw

            # Проверяем, что транзакция откатилась и флаг сброшен
            $db.InTransaction | Should Be $false
            $count = (Invoke-SqliteQuery -Connection $db -Query "SELECT COUNT(*) AS Cnt FROM StrictUsers;").Cnt
            $count | Should Be 0

            # Проверяем, что соединение осталось рабочим и допускает новые транзакции
            {
                Invoke-SqliteTransaction -Connection $db -ScriptBlock {
                    @{ Id = 10; Name = "После сбоя" } | Add-SqliteData -Connection $db -TableName "StrictUsers"
                }
            } | Should Not Throw
        }

        It "Add-SqliteData должен поддерживать -OrReplace для перезаписи конфликтующих строк" {
            New-SqliteTable -Connection $db -TableName "Config" -Columns ([ordered]@{
                Key   = "TEXT PRIMARY KEY"
                Value = "TEXT"
            })

            Add-SqliteData -Connection $db -TableName "Config" -Data @(
                @{ Key = "Theme"; Value = "Light" }
            )

            Add-SqliteData -Connection $db -TableName "Config" -OrReplace -Data @(
                @{ Key = "Theme"; Value = "Dark" }
                @{ Key = "Lang";  Value = "RU" }
            )

            $rows = @(Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Config ORDER BY Key;")
            $rows.Count | Should Be 2
            ($rows | Where-Object Key -eq "Theme").Value | Should Be "Dark"
        }

        It "Add-SqliteData должен корректно обрабатывать пустые коллекции без ошибок" {
            New-SqliteTable -Connection $db -TableName "EmptyTest" -Columns @{ Id = "INTEGER" }

            $empty = @()
            { Add-SqliteData -Connection $db -TableName "EmptyTest" -Data $empty } | Should Not Throw
            { $empty | Add-SqliteData -Connection $db -TableName "EmptyTest" } | Should Not Throw
            $db.InTransaction | Should Be $false
        }

        It "Все функции должны корректно работать со спецсимволами и скобками в именах таблиц и столбцов" {
            $trickyTable = "Data [v1.0] - Test"
            $trickyCol   = "User [Name]"

            New-SqliteTable -Connection $db -TableName $trickyTable -Columns ([ordered]@{
                Id         = "INTEGER PRIMARY KEY"
                $trickyCol = "TEXT"
            })

            Test-SqliteTable -Connection $db -TableName $trickyTable | Should Be $true

            $info = @(Get-SqliteTableInfo -Connection $db -TableName $trickyTable)
            $info[1].Name | Should Be $trickyCol

            Add-SqliteData -Connection $db -TableName $trickyTable -Data @(
                @{ Id = 1; $trickyCol = "Иван" }
            )

            $res = Invoke-SqliteQuery -Connection $db -Query 'SELECT "User [Name]" AS UName FROM "Data [v1.0] - Test";'
            $res.UName | Should Be "Иван"
        }

        It "New-SqliteTable не должен принимать обычные строковые массивы за BLOB и должен поддерживать [ordered]@{}" {
            $sample = [ordered]@{
                NullField = $null
                TagsArray = @("tag1", "tag2")
                RawBytes  = [System.Text.Encoding]::ASCII.GetBytes("OK")
            }

            New-SqliteTable -Connection $db -TableName "TypeCheck" -SampleObject $sample

            $info = @(Get-SqliteTableInfo -Connection $db -TableName "TypeCheck")
            ($info | Where-Object Name -eq "NullField").Type | Should Be "TEXT"
            ($info | Where-Object Name -eq "TagsArray").Type | Should Be "TEXT"
            ($info | Where-Object Name -eq "RawBytes").Type  | Should Be "BLOB"
        }

        It "Invoke-SqliteTransaction должен запрещать вложенные транзакции" {
            {
                Invoke-SqliteTransaction -Connection $db -ScriptBlock {
                    Invoke-SqliteTransaction -Connection $db -ScriptBlock {
                        Invoke-SqliteQuery -Connection $db -Query "SELECT 1;"
                    }
                }
            } | Should Throw
            $db.InTransaction | Should Be $false
        }
    }

    Context "Именованные параметры (@Name, :Name, `$Name)" {
        $db = $null
        BeforeEach {
            $db = Open-SqliteDatabase -Path ":memory:"
            Invoke-SqliteQuery -Connection $db -Query @"
                CREATE TABLE NamedTest (
                    Id INTEGER PRIMARY KEY,
                    Name TEXT,
                    Score REAL,
                    RawBlob BLOB
                );
"@
        }
        AfterEach {
            if ($db -and $db.IsOpen) {
                Close-SqliteDatabase -Connection $db
            }
        }

        It "Должен поддерживать именованные параметры с префиксами @, : и `$ без указания префикса в ключе словаря" {
            [byte[]]$blob = @(0xAA, 0xBB, 0xCC)

            Invoke-SqliteQuery -Connection $db `
                -Query "INSERT INTO NamedTest (Id, Name, Score, RawBlob) VALUES (@Id, :Name, `$Score, @Blob);" `
                -Parameters @{
                    Id    = 1
                    Name  = "Елена"
                    Score = 98.5
                    Blob  = $blob
                }

            $res = Invoke-SqliteQuery -Connection $db `
                -Query "SELECT * FROM NamedTest WHERE Name = @Name AND Id = :Id;" `
                -Parameters @{ Name = "Елена"; Id = 1 }

            $res.Id | Should Be 1
            $res.Name | Should Be "Елена"
            $res.Score | Should Be 98.5
            $res.RawBlob.Length | Should Be 3
            $res.RawBlob[1] | Should Be 0xBB
        }

        It "Должен поддерживать передачу ключей с явным префиксом (@Name, :Name) и повторное использование параметра в запросе" {
            Invoke-SqliteQuery -Connection $db -Query "INSERT INTO NamedTest (Id, Name) VALUES (1, 'Анна'), (2, 'Олег');"

            $res = Invoke-SqliteQuery -Connection $db `
                -Query "SELECT * FROM NamedTest WHERE Name = @TargetName OR Name = :AltName ORDER BY Id;" `
                -Parameters @{
                    "@TargetName" = "Олег"
                    ":AltName"    = "Анна"
                }

            $res.Count | Should Be 2
            $res[0].Name | Should Be "Анна"
            $res[1].Name | Should Be "Олег"
        }

        It "Должен поддерживать передачу NULL через именованный параметр" {
            Invoke-SqliteQuery -Connection $db `
                -Query "INSERT INTO NamedTest (Id, Name) VALUES (@Id, @Name);" `
                -Parameters @{ Id = 10; Name = $null }

            $res = Invoke-SqliteQuery -Connection $db -Query "SELECT Name FROM NamedTest WHERE Id = 10;"
            $res.Name | Should Be $null
        }

        It "Должен выбрасывать исключение при передаче несуществующего в запросе именованного параметра" {
            {
                Invoke-SqliteQuery -Connection $db `
                    -Query "SELECT * FROM NamedTest WHERE Id = @Id;" `
                    -Parameters @{ WrongParam = 1 }
            } | Should Throw
        }
    }

    Context "Выполнение нескольких SQL-запросов в одной строке (pzTail)" {
        $db = $null
        BeforeEach { $db = Open-SqliteDatabase -Path ":memory:" }
        AfterEach  { if ($db -and $db.IsOpen) { Close-SqliteDatabase -Connection $db } }

        It "Должен последовательно выполнять пакет DDL и DML запросов из одной строки" {
            $script = @"
                CREATE TABLE Categories (Id INTEGER PRIMARY KEY, Title TEXT);
                CREATE TABLE Notes (Id INTEGER PRIMARY KEY, CatId INTEGER, Body TEXT);
                INSERT INTO Categories (Id, Title) VALUES (1, 'Работа');
                INSERT INTO Notes (Id, CatId, Body) VALUES (10, 1, 'Первая заметка');
                INSERT INTO Notes (Id, CatId, Body) VALUES (20, 1, 'Вторая заметка');
                -- Завершающий комментарий и пробелы
"@
            Invoke-SqliteQuery -Connection $db -Query $script

            $notes = @(Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Notes ORDER BY Id;")
            $notes.Count | Should Be 2
            $notes[0].Body | Should Be "Первая заметка"
            $notes[1].Body | Should Be "Вторая заметка"
        }

        It "Должен корректно обрабатывать точки с запятой внутри строк, комментариев и триггеров BEGIN ... END;" {
            $script = @"
                CREATE TABLE AuditLog (Msg TEXT);
                CREATE TABLE Items (Id INTEGER PRIMARY KEY, Name TEXT);
                CREATE TRIGGER trg_items_insert AFTER INSERT ON Items
                BEGIN
                    INSERT INTO AuditLog (Msg) VALUES ('Добавлен: ' || NEW.Name || '; проверка;');
                END;
                INSERT INTO Items (Id, Name) VALUES (1, 'Товар; с точкой с запятой');
"@
            Invoke-SqliteQuery -Connection $db -Query $script

            $log = Invoke-SqliteQuery -Connection $db -Query "SELECT Msg FROM AuditLog;"
            $log.Msg | Should Be "Добавлен: Товар; с точкой с запятой; проверка;"
        }

        It "Должен возвращать объединенный поток результатов при нескольких SELECT в одной строке" {
            $res = @(Invoke-SqliteQuery -Connection $db -Query "SELECT 1 AS Val; SELECT 2 AS Val;")
            $res.Count | Should Be 2
            $res[0].Val | Should Be 1
            $res[1].Val | Should Be 2
        }

        It "Должен разрешать параметры для одиночного запроса с завершающими комментариями" {
            Invoke-SqliteQuery -Connection $db -Query "CREATE TABLE SingleParam (Id INTEGER, Name TEXT);"
            Invoke-SqliteQuery -Connection $db `
                -Query "INSERT INTO SingleParam VALUES (@Id, @Name); -- хвостовой комментарий" `
                -Parameters @{ Id = 1; Name = "Тест" }

            $row = Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM SingleParam;"
            $row.Name | Should Be "Тест"
        }

        It "Должен выбрасывать исключение при передаче -Parameters для пакета из нескольких запросов" {
            {
                Invoke-SqliteQuery -Connection $db `
                    -Query "SELECT ? AS A; SELECT ? AS B;" `
                    -Parameters @(1, 2)
            } | Should Throw
        }
    }

    Context "Обновление и удаление данных: Update-SqliteData и Remove-SqliteData" {
        $db = $null
        BeforeEach {
            $db = Open-SqliteDatabase -Path ":memory:"
            New-SqliteTable -Connection $db -TableName "Catalog" -Columns ([ordered]@{
                Id       = "INTEGER PRIMARY KEY"
                Category = "TEXT"
                Title    = "TEXT NOT NULL"
                Price    = "REAL"
            })
            @(
                @{ Id = 1; Category = "Books"; Title = "Книга 1"; Price = 500 }
                @{ Id = 2; Category = "Books"; Title = "Книга 2"; Price = 700 }
                @{ Id = 3; Category = "Games"; Title = "Игра 1";  Price = 1500 }
            ) | Add-SqliteData -Connection $db -TableName "Catalog"
        }
        AfterEach {
            if ($db -and $db.IsOpen) { Close-SqliteDatabase -Connection $db }
        }

        It "Update-SqliteData должен обновлять строки по умолчанию по столбцу Id через конвейер" {
            @(
                [PSCustomObject]@{ Id = 1; Title = "Книга 1 (2-е изд.)"; Price = 550 }
                [PSCustomObject]@{ Id = 3; Title = "Игра 1 (GOTY)";      Price = 1990 }
            ) | Update-SqliteData -Connection $db -TableName "Catalog"

            $rows = @(Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Catalog ORDER BY Id;")
            $rows[0].Title | Should Be "Книга 1 (2-е изд.)"
            $rows[0].Price | Should Be 550
            $rows[1].Price | Should Be 700
            $rows[2].Title | Should Be "Игра 1 (GOTY)"
            $rows[2].Price | Should Be 1990
        }

        It "Update-SqliteData должен поддерживать составной ключ (-KeyColumns)" {
            @(
                @{ Category = "Books"; Title = "Книга 2"; Price = 650 }
            ) | Update-SqliteData -Connection $db -TableName "Catalog" -KeyColumns @("Category", "Title")

            $book2 = Invoke-SqliteQuery -Connection $db -Query "SELECT Price FROM Catalog WHERE Id = 2;"
            $book2.Price | Should Be 650
        }

        It "Update-SqliteData должен откатывать транзакцию при ошибке в середине пакета" {
            {
                @(
                    @{ Id = 1; Title = "Валидное обновление"; Price = 100 }
                    @{ Id = 2; Title = $null;                 Price = 200 } # Нарушение NOT NULL
                ) | Update-SqliteData -Connection $db -TableName "Catalog"
            } | Should Throw

            $db.InTransaction | Should Be $false
            $row1 = Invoke-SqliteQuery -Connection $db -Query "SELECT Title FROM Catalog WHERE Id = 1;"
            $row1.Title | Should Be "Книга 1"
        }

        It "Remove-SqliteData должен удалять записи по объектам из конвейера (-KeyColumns)" {
            @(
                @{ Id = 1 }
                @{ Id = 3 }
            ) | Remove-SqliteData -Connection $db -TableName "Catalog"

            $rows = @(Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Catalog;")
            $rows.Count | Should Be 1
            $rows[0].Id | Should Be 2
        }

        It "Remove-SqliteData должен удалять записи по условию -Where с параметрами" {
            Remove-SqliteData -Connection $db -TableName "Catalog" `
                -Where "Category = @Cat AND Price > :MinPrice" `
                -Parameters @{ Cat = "Books"; MinPrice = 600 }

            $rows = @(Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Catalog ORDER BY Id;")
            $rows.Count | Should Be 2
            $rows[0].Id | Should Be 1
            $rows[1].Id | Should Be 3
        }

        It "Remove-SqliteData должен корректно обрабатывать пустые коллекции без ошибок" {
            $empty = @()
            { $empty | Remove-SqliteData -Connection $db -TableName "Catalog" } | Should Not Throw
            $db.InTransaction | Should Be $false
        }
    }
}

