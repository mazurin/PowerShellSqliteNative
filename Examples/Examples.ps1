# ==============================================================================
# Примеры использования модуля SqliteNative (v1.1.0)
# Демонстрация всех 10 командлетов модуля
# ==============================================================================
$RepoRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $RepoRoot "SqliteNative\SqliteNative.psd1") -Force

$dbPath = Join-Path $RepoRoot "demo_example.db"
# Удаляем старый файл БД, если остался от предыдущего запуска
if (Test-Path $dbPath) { Remove-Item "$dbPath*" -Force }

# ------------------------------------------------------------------------------
# 1. Open-SqliteDatabase: Открытие/создание БД с поддержкой WAL и BusyTimeout
# ------------------------------------------------------------------------------
Write-Host "1. Открываем базу данных (режим WAL + таймаут блокировки 5 сек)..." -ForegroundColor Cyan
$db = Open-SqliteDatabase -Path $dbPath -BusyTimeoutMs 5000 -EnableWal

try {
    # --------------------------------------------------------------------------
    # 2. Test-SqliteTable и New-SqliteTable (способ 1: явная схема)
    # --------------------------------------------------------------------------
    Write-Host "2. Проверяем и создаем таблицу 'Departments' по явной схеме..." -ForegroundColor Cyan
    if (-not (Test-SqliteTable -Connection $db -TableName "Departments")) {
        New-SqliteTable -Connection $db -TableName "Departments" -Columns ([ordered]@{
            Id   = "INTEGER PRIMARY KEY AUTOINCREMENT"
            Name = "TEXT NOT NULL UNIQUE"
        })
    }

    # --------------------------------------------------------------------------
    # 3. Get-SqliteTableInfo: Просмотр структуры созданной таблицы
    # --------------------------------------------------------------------------
    Write-Host "3. Структура таблицы 'Departments':" -ForegroundColor Cyan
    Get-SqliteTableInfo -Connection $db -TableName "Departments" | Format-Table -AutoSize

    # --------------------------------------------------------------------------
    # 4. Invoke-SqliteQuery: Одиночные запросы, именованные параметры и мультизапросы (pzTail)
    # --------------------------------------------------------------------------
    Write-Host "4. Выполняем одиночные запросы (позиционные и именованные параметры)..." -ForegroundColor Cyan
    Invoke-SqliteQuery -Connection $db -Query "INSERT INTO Departments (Name) VALUES (?);" -Parameters @("Разработка")
    Invoke-SqliteQuery -Connection $db -Query "INSERT INTO Departments (Name) VALUES (?);" -Parameters @("Бухгалтерия")

    # Обновление записи (позиционные параметры)
    Invoke-SqliteQuery -Connection $db -Query "UPDATE Departments SET Name = ? WHERE Name = ?;" `
        -Parameters @("Отдел разработки ПО", "Разработка")

    # Выборка с именованными параметрами (@Name, :MinId)
    $foundDept = Invoke-SqliteQuery -Connection $db `
        -Query "SELECT * FROM Departments WHERE Name = @DeptName AND Id >= :MinId;" `
        -Parameters @{
            DeptName = "Бухгалтерия"
            MinId    = 1
        }
    $foundDept | Format-Table -AutoSize

    # Выполнение пакета SQL-запросов в одной строке (pzTail)
    Write-Host "4.1. Выполняем пакет SQL-инструкций за один вызов (pzTail)..." -ForegroundColor Cyan
    $batchSql = @"
        CREATE TABLE AuditLog (Id INTEGER PRIMARY KEY AUTOINCREMENT, Event TEXT NOT NULL);
        INSERT INTO AuditLog (Event) VALUES ('Инициализация базы данных; шаг 1');
        INSERT INTO AuditLog (Event) VALUES ('Проверка мультизапросов; шаг 2');
"@
    Invoke-SqliteQuery -Connection $db -Query $batchSql
    Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM AuditLog;" | Format-Table -AutoSize

    # Выборка всех отделов
    $depts = Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Departments ORDER BY Id;"
    $depts | Format-Table -AutoSize

    # --------------------------------------------------------------------------
    # 5. New-SqliteTable (способ 2: по образцу объекта) + Add-SqliteData (конвейер)
    # --------------------------------------------------------------------------
    Write-Host "5. Автоматически создаем таблицу 'Employees' по образцу и грузим массив..." -ForegroundColor Cyan
    
    # Имитируем бинарные данные (например, аватар или сертификат)
    $sampleBadge = [System.Text.Encoding]::ASCII.GetBytes("CERT_DATA_001")

    $employees = @(
        [PSCustomObject]@{ EmpId = 101; FullName = "Иванов Иван";   Salary = 150000.50; Badge = $sampleBadge }
        [PSCustomObject]@{ EmpId = 102; FullName = "Петрова Анна";  Salary = 135000.00; Badge = $null }
        [PSCustomObject]@{ EmpId = 103; FullName = "Сидоров Павел"; Salary = 120000.75; Badge = $null }
    )

    # Создаём таблицу на основе первого элемента массива (EmpId станет PRIMARY KEY)
    New-SqliteTable -Connection $db -TableName "Employees" -SampleObject $employees[0] -PrimaryKey "EmpId" -IfNotExists

    # Загружаем весь массив через конвейер
    $employees | Add-SqliteData -Connection $db -TableName "Employees"

    # Демонстрация ключа -OrIgnore (дубликат с EmpId = 101 будет пропущен, 104 добавится)
    $moreEmployees = @(
        @{ EmpId = 101; FullName = "Дубликат Иванова"; Salary = 999999; Badge = $null }
        @{ EmpId = 104; FullName = "Смирнова Ольга";  Salary = 142000; Badge = $null }
    )
    Add-SqliteData -Connection $db -TableName "Employees" -Data $moreEmployees -OrIgnore

    Write-Host "Содержимое таблицы 'Employees' после вставки:" -ForegroundColor Green
    Invoke-SqliteQuery -Connection $db -Query "SELECT EmpId, FullName, Salary, length(Badge) AS BadgeBytes FROM Employees ORDER BY EmpId;" | Format-Table -AutoSize

    # --------------------------------------------------------------------------
    # 6. Update-SqliteData и Remove-SqliteData: Обновление и удаление по ключу / условию
    # --------------------------------------------------------------------------
    Write-Host "6. Пакетное обновление (Update-SqliteData) и удаление (Remove-SqliteData)..." -ForegroundColor Cyan

    # Обновляем зарплату и ФИО для двух сотрудников по ключу EmpId
    @(
        @{ EmpId = 101; FullName = "Иванов Иван (Ведущий)"; Salary = 175000.00 }
        @{ EmpId = 104; FullName = "Смирнова Ольга";        Salary = 155000.00 }
    ) | Update-SqliteData -Connection $db -TableName "Employees" -KeyColumns "EmpId"

    # Удаляем одного сотрудника по объекту (ключ EmpId = 103)
    @(
        @{ EmpId = 103 }
    ) | Remove-SqliteData -Connection $db -TableName "Employees" -KeyColumns "EmpId"

    # Удаляем записи из AuditLog по SQL-условию с именованным параметром
    Remove-SqliteData -Connection $db -TableName "AuditLog" -Where "Id = @TargetId" -Parameters @{ TargetId = 1 }

    Write-Host "Содержимое таблицы 'Employees' после обновления и удаления:" -ForegroundColor Green
    Invoke-SqliteQuery -Connection $db -Query "SELECT EmpId, FullName, Salary FROM Employees ORDER BY EmpId;" | Format-Table -AutoSize

    # --------------------------------------------------------------------------
    # 7. Invoke-SqliteTransaction: Безопасные транзакции (COMMIT и ROLLBACK)
    # --------------------------------------------------------------------------
    Write-Host "7. Тестируем транзакции..." -ForegroundColor Cyan

    # А) Успешная транзакция (повышаем зарплату всем на 10%)
    Invoke-SqliteTransaction -Connection $db -ScriptBlock {
        Invoke-SqliteQuery -Connection $db -Query "UPDATE Employees SET Salary = ROUND(Salary * 1.10, 2);"
    }
    Write-Host "Транзакция успешно зафиксирована (COMMIT)." -ForegroundColor Green

    # Б) Неуспешная транзакция (имитируем сбой — изменения должны откатиться)
    try {
        Invoke-SqliteTransaction -Connection $db -ScriptBlock {
            Invoke-SqliteQuery -Connection $db -Query "DELETE FROM Employees;"
            throw "Сбой сети! Отменяем удаление сотрудников."
        }
    }
    catch {
        Write-Host "Поймана ошибка: $($_.Exception.Message) -> Выполнен автоматический ROLLBACK." -ForegroundColor Yellow
    }

    $remaining = (Invoke-SqliteQuery -Connection $db -Query "SELECT COUNT(*) AS Cnt FROM Employees;").Cnt
    Write-Host "Сотрудников в базе после отката транзакции: $remaining" -ForegroundColor Green
}
finally {
    # --------------------------------------------------------------------------
    # 8. Close-SqliteDatabase: Обязательное закрытие соединения
    # --------------------------------------------------------------------------
    Write-Host "8. Закрываем соединение и удаляем временную БД..." -ForegroundColor Cyan
    Close-SqliteDatabase -Connection $db
    Remove-Item "$dbPath*" -Force -ErrorAction SilentlyContinue
}
