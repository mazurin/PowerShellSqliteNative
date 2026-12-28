@{
    # Корневой файл модуля, который будет загружен при импорте
    RootModule = 'SqliteNative.psm1'

    # Версия модуля (SemVer)
    ModuleVersion = '1.1.0'

    # Уникальный идентификатор модуля
    GUID = '9f4a8b2c-3d1e-4f7a-8c5b-6e2d1a0f9b4c'

    # Автор и метаданные
    Author = 'Alexey Mazurin'
    CompanyName = ''
    Copyright = '(c) 2026. Все права защищены.'
    Description = 'Нативный модуль для прямой работы с базами данных SQLite через sqlite3.dll (P/Invoke) без внешних зависимостей.'

    # Минимальная версия движка PowerShell
    PowerShellVersion = '5.1'

    # Ограничение архитектуры (Amd64 для 64-битной sqlite3.dll).
    # Если используете 32-битную DLL, замените на 'X86' или закомментируйте строку.
    ProcessorArchitecture = 'Amd64'

    # Явный список экспортируемых функций (ускоряет автозагрузку и Tab-дополнение)
    FunctionsToExport = @(
        'Open-SqliteDatabase',
        'Close-SqliteDatabase',
        'Invoke-SqliteQuery',
        'Invoke-SqliteTransaction',
        'Add-SqliteData',
        'Update-SqliteData',
        'Remove-SqliteData',
        'Test-SqliteTable',
        'Get-SqliteTableInfo',
        'New-SqliteTable'
    )

    # Командлеты, переменные и алиасы не экспортируются
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()

    # Дополнительные метаданные (для репозиториев и справки)
    PrivateData = @{
        PSData = @{
            Tags = @('SQLite', 'Database', 'SQL', 'Native', 'PInvoke', 'Windows')
            LicenseUri = 'https://opensource.org'
        }
    }
}
