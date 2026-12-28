# ==============================================================================
# ЧАСТЬ 1: C#-обертка над sqlite3.dll (P/Invoke для PowerShell 5.1)
# ==============================================================================
$CSharpWrapper = @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public class SQLiteNative {
    private const string DllName = "sqlite3.dll";

    [DllImport(DllName, EntryPoint = "sqlite3_open", CallingConvention = CallingConvention.Cdecl)]
    public static extern int Open(byte[] filename, out IntPtr db);

    [DllImport(DllName, EntryPoint = "sqlite3_close", CallingConvention = CallingConvention.Cdecl)]
    public static extern int Close(IntPtr db);

    [DllImport(DllName, EntryPoint = "sqlite3_busy_timeout", CallingConvention = CallingConvention.Cdecl)]
    public static extern int BusyTimeout(IntPtr db, int ms);

    [DllImport(DllName, EntryPoint = "sqlite3_errmsg", CallingConvention = CallingConvention.Cdecl)]
    public static extern IntPtr ErrMsg(IntPtr db);

    [DllImport(DllName, EntryPoint = "sqlite3_prepare_v2", CallingConvention = CallingConvention.Cdecl)]
    public static extern int Prepare(IntPtr db, byte[] sql, int numBytes, out IntPtr stmt, IntPtr pzTail);

    [DllImport(DllName, EntryPoint = "sqlite3_prepare_v2", CallingConvention = CallingConvention.Cdecl)]
    public static extern int Prepare(IntPtr db, IntPtr sql, int numBytes, out IntPtr stmt, out IntPtr pzTail);

    [DllImport(DllName, EntryPoint = "sqlite3_step", CallingConvention = CallingConvention.Cdecl)]
    public static extern int Step(IntPtr stmt);

    [DllImport(DllName, EntryPoint = "sqlite3_reset", CallingConvention = CallingConvention.Cdecl)]
    public static extern int Reset(IntPtr stmt);

    [DllImport(DllName, EntryPoint = "sqlite3_clear_bindings", CallingConvention = CallingConvention.Cdecl)]
    public static extern int ClearBindings(IntPtr stmt);

    [DllImport(DllName, EntryPoint = "sqlite3_finalize", CallingConvention = CallingConvention.Cdecl)]
    public static extern int Finalize(IntPtr stmt);

    [DllImport(DllName, EntryPoint = "sqlite3_bind_parameter_index", CallingConvention = CallingConvention.Cdecl)]
    public static extern int BindParameterIndex(IntPtr stmt, byte[] name);

    [DllImport(DllName, EntryPoint = "sqlite3_bind_text", CallingConvention = CallingConvention.Cdecl)]
    public static extern int BindText(IntPtr stmt, int index, byte[] val, int nBytes, IntPtr freePtr);

    [DllImport(DllName, EntryPoint = "sqlite3_bind_blob", CallingConvention = CallingConvention.Cdecl)]
    public static extern int BindBlob(IntPtr stmt, int index, byte[] val, int nBytes, IntPtr freePtr);

    [DllImport(DllName, EntryPoint = "sqlite3_bind_int64", CallingConvention = CallingConvention.Cdecl)]
    public static extern int BindInt64(IntPtr stmt, int index, long val);

    [DllImport(DllName, EntryPoint = "sqlite3_bind_double", CallingConvention = CallingConvention.Cdecl)]
    public static extern int BindDouble(IntPtr stmt, int index, double val);

    [DllImport(DllName, EntryPoint = "sqlite3_bind_null", CallingConvention = CallingConvention.Cdecl)]
    public static extern int BindNull(IntPtr stmt, int index);

    [DllImport(DllName, EntryPoint = "sqlite3_column_count", CallingConvention = CallingConvention.Cdecl)]
    public static extern int ColumnCount(IntPtr stmt);

    [DllImport(DllName, EntryPoint = "sqlite3_column_name16", CallingConvention = CallingConvention.Cdecl)]
    public static extern IntPtr ColumnName16(IntPtr stmt, int index);

    [DllImport(DllName, EntryPoint = "sqlite3_column_type", CallingConvention = CallingConvention.Cdecl)]
    public static extern int ColumnType(IntPtr stmt, int index);

    [DllImport(DllName, EntryPoint = "sqlite3_column_text", CallingConvention = CallingConvention.Cdecl)]
    public static extern IntPtr ColumnText(IntPtr stmt, int index);

    [DllImport(DllName, EntryPoint = "sqlite3_column_blob", CallingConvention = CallingConvention.Cdecl)]
    public static extern IntPtr ColumnBlob(IntPtr stmt, int index);

    [DllImport(DllName, EntryPoint = "sqlite3_column_bytes", CallingConvention = CallingConvention.Cdecl)]
    public static extern int ColumnBytes(IntPtr stmt, int index);

    [DllImport(DllName, EntryPoint = "sqlite3_column_int64", CallingConvention = CallingConvention.Cdecl)]
    public static extern long ColumnInt64(IntPtr stmt, int index);

    [DllImport(DllName, EntryPoint = "sqlite3_column_double", CallingConvention = CallingConvention.Cdecl)]
    public static extern double ColumnDouble(IntPtr stmt, int index);

    public static byte[] StringToUTF8(string str) {
        if (str == null) return null;
        int byteCount = Encoding.UTF8.GetByteCount(str);
        byte[] buffer = new byte[byteCount + 1];
        Encoding.UTF8.GetBytes(str, 0, str.Length, buffer, 0);
        buffer[byteCount] = 0;
        return buffer;
    }

    public static string PtrToStringUTF8(IntPtr ptr) {
        if (ptr == IntPtr.Zero) return null;
        int len = 0;
        while (Marshal.ReadByte(ptr, len) != 0) len++;
        if (len == 0) return string.Empty;
        byte[] buffer = new byte[len];
        Marshal.Copy(ptr, buffer, 0, len);
        return Encoding.UTF8.GetString(buffer);
    }

    public static byte[] PtrToBytes(IntPtr ptr, int length) {
        if (ptr == IntPtr.Zero || length <= 0) return new byte[0];
        byte[] buffer = new byte[length];
        Marshal.Copy(ptr, buffer, 0, length);
        return buffer;
    }
}
"@

if (-not ([System.Management.Automation.PSTypeName]'SQLiteNative').Type) {
    Add-Type -TypeDefinition $CSharpWrapper
}

$SQLITE_OK   = 0
$SQLITE_ROW  = 100
$SQLITE_DONE = 101

function Test-SqliteByteArray {
    param([object]$Value)

    if ($null -eq $Value -or -not $Value.GetType().IsArray) {
        return $false
    }

    $elemType = $Value.GetType().GetElementType().FullName
    if ($elemType -eq 'System.Byte') {
        return $true
    }

    if ($elemType -eq 'System.Object') {
        if ($Value.Length -eq 0) { return $false }
        foreach ($item in $Value) {
            if (-not ($item -is [byte])) {
                return $false
            }
        }
        return $true
    }

    return $false
}

function Format-SqliteIdentifier {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    return '"' + $Name.Replace('"', '""') + '"'
}

function Assert-SqliteConnection {
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection
    )

    if (-not $Connection.IsOpen -or $Connection.Handle -eq [IntPtr]::Zero) {
        throw "Подключение к базе данных закрыто или недействительно."
    }
}

function New-SqliteException {
    param(
        [Parameter(Mandatory)]
        [IntPtr]$Handle,

        [Parameter(Mandatory)]
        [string]$Message,

        [Parameter(Mandatory)]
        [int]$Code
    )

    $err = [SQLiteNative]::PtrToStringUTF8([SQLiteNative]::ErrMsg($Handle))
    return (New-Object System.Management.Automation.RuntimeException("${Message} (${Code}): ${err}"))
}

function Get-SqliteObjectMap {
    param(
        [Parameter(Mandatory)]
        [object]$InputObject
    )

    $map = [ordered]@{}

    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) {
            $map[$key.ToString()] = $InputObject[$key]
        }
    }
    else {
        foreach ($prop in $InputObject.PSObject.Properties) {
            if ($prop.IsGettable) {
                $map[$prop.Name] = $prop.Value
            }
        }
    }

    return $map
}

function Set-SqliteSingleParameter {
    param(
        [IntPtr]$Statement,
        [int]$Index,
        [object]$Value
    )

    $val = $Value

    # Снимаем все слои PSObject и одноэлементных массивов Object
    while ($null -ne $val) {
        if ($val -is [psobject] -and $null -ne $val.BaseObject -and -not ($val.BaseObject -is [psobject])) {
            if ([object]::ReferenceEquals($val, $val.BaseObject)) { break }
            $val = $val.BaseObject
            continue
        }
        if ($val -is [System.Collections.IList] -and -not ($val -is [byte[]]) -and $val.Count -eq 1) {
            $val = $val[0]
            continue
        }
        break
    }

    if ($null -eq $val) {
        [void][SQLiteNative]::BindNull($Statement, $Index)
    }
    elseif (Test-SqliteByteArray -Value $val) {
        if ($val.GetType().GetElementType().FullName -eq 'System.Byte') {
            [void][SQLiteNative]::BindBlob($Statement, $Index, $val, $val.Length, [IntPtr](-1))
        }
        else {
            $byteArr = [System.Array]::CreateInstance([byte], $val.Length)
            for ($b = 0; $b -lt $val.Length; $b++) {
                $byteArr[$b] = [byte]$val[$b]
            }
            [void][SQLiteNative]::BindBlob($Statement, $Index, $byteArr, $byteArr.Length, [IntPtr](-1))
        }
    }
    elseif ($val.GetType().IsArray -and $val.GetType().GetElementType().FullName -eq 'System.Object') {
        $byteArr = New-Object 'System.Byte[]' $val.Length
        for ($b = 0; $b -lt $val.Length; $b++) {
            $byteArr[$b] = [System.Convert]::ToByte($val[$b])
        }
        [void][SQLiteNative]::BindBlob($Statement, $Index, $byteArr, $byteArr.Length, [IntPtr](-1))
    }
    elseif ($val -is [int] -or $val -is [long] -or $val -is [bool]) {
        [void][SQLiteNative]::BindInt64($Statement, $Index, [long]$val)
    }
    elseif ($val -is [double] -or $val -is [float] -or $val -is [decimal]) {
        [void][SQLiteNative]::BindDouble($Statement, $Index, [double]$val)
    }
    else {
        $strBytes = [SQLiteNative]::StringToUTF8($val.ToString())
        [void][SQLiteNative]::BindText($Statement, $Index, $strBytes, ($strBytes.Length - 1), [IntPtr](-1))
    }
}

function Set-SqliteStatementParameters {
    param(
        [IntPtr]$Statement,
        [object]$Parameters
    )

    if ($null -eq $Parameters) {
        return
    }

    # Режим 1: Именованные параметры (Hashtable / OrderedDictionary)
    if ($Parameters -is [System.Collections.IDictionary]) {
        foreach ($key in $Parameters.Keys) {
            $keyStr = $key.ToString()
            $paramIdx = 0

            # Если ключ уже содержит префикс (@, :, $), ищем напрямую
            if ($keyStr.StartsWith('@') -or $keyStr.StartsWith(':') -or $keyStr.StartsWith('$')) {
                $nameBytes = [SQLiteNative]::StringToUTF8($keyStr)
                $paramIdx = [SQLiteNative]::BindParameterIndex($Statement, $nameBytes)
            }
            else {
                # Пробуем стандартные префиксы SQLite по очереди
                foreach ($prefix in @('@', ':', '$')) {
                    $nameBytes = [SQLiteNative]::StringToUTF8("$prefix$keyStr")
                    $paramIdx = [SQLiteNative]::BindParameterIndex($Statement, $nameBytes)
                    if ($paramIdx -gt 0) { break }
                }
            }

            if ($paramIdx -eq 0) {
                throw "Именованный параметр '$keyStr' не найден в SQL-запросе."
            }

            Set-SqliteSingleParameter -Statement $Statement -Index $paramIdx -Value $Parameters[$key]
        }
        return
    }

    # Режим 2: Позиционные параметры (?)
    if ($Parameters -is [System.Collections.IList] -and -not ($Parameters -is [string]) -and -not (Test-SqliteByteArray -Value $Parameters)) {
        for ($i = 0; $i -lt $Parameters.Count; $i++) {
            Set-SqliteSingleParameter -Statement $Statement -Index ($i + 1) -Value $Parameters[$i]
        }
    }
    else {
        Set-SqliteSingleParameter -Statement $Statement -Index 1 -Value $Parameters
    }


    for ($i = 0; $i -lt $paramList.Count; $i++) {
        Set-SqliteSingleParameter -Statement $Statement -Index ($i + 1) -Value $paramList[$i]
    }
}

# ==============================================================================
# ЧАСТЬ 2: Подключение и выполнение одиночных SQL-запросов
# ==============================================================================

<#
.SYNOPSIS
    Открывает или создаёт базу данных SQLite.
.DESCRIPTION
    Открывает существующий файл базы данных SQLite, создаёт новый файл по указанному пути
    либо инициализирует временную базу в оперативной памяти (:memory:).
    Настраивает время ожидания при блокировке файла и режим журналирования WAL.
.PARAMETER Path
    Путь к файлу базы данных (.db, .sqlite) или специальное значение ':memory:'.
.PARAMETER BusyTimeoutMs
    Время ожидания освобождения заблокированной БД в миллисекундах. По умолчанию 5000 мс.
.PARAMETER EnableWal
    Включает режим Write-Ahead Logging (PRAGMA journal_mode=WAL) для одновременного чтения и записи.
.EXAMPLE
    $db = Open-SqliteDatabase -Path ".\data.db" -EnableWal
    Открывает или создаёт файл data.db с включённым режимом WAL и таймаутом 5 секунд.
.EXAMPLE
    $memDb = Open-SqliteDatabase -Path ":memory:"
    Создаёт временную базу данных в оперативной памяти.
.OUTPUTS
    SqliteNative.Connection
#>
function Open-SqliteDatabase {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [int]$BusyTimeoutMs = 5000,

        [switch]$EnableWal
    )
    
    $dbPtr = [IntPtr]::Zero
    $pathBytes = [SQLiteNative]::StringToUTF8($Path)
    
    $res = [SQLiteNative]::Open($pathBytes, [ref]$dbPtr)
    if ($res -ne $SQLITE_OK) {
        $err = [SQLiteNative]::PtrToStringUTF8([SQLiteNative]::ErrMsg($dbPtr))
        if ($dbPtr -ne [IntPtr]::Zero) {
            [void][SQLiteNative]::Close($dbPtr)
        }
        throw "Ошибка открытия БД ($res): $err"
    }

    if ($BusyTimeoutMs -gt 0) {
        [void][SQLiteNative]::BusyTimeout($dbPtr, $BusyTimeoutMs)
    }

    $conn = [PSCustomObject]@{
        PSTypeName    = 'SqliteNative.Connection'
        Handle        = $dbPtr
        Path          = $Path
        IsOpen        = $true
        InTransaction = $false
    }

    if ($EnableWal -and $Path -ne ':memory:') {
        [void](Invoke-SqliteQuery -Connection $conn -Query "PRAGMA journal_mode=WAL;")
    }

    return $conn
}

<#
.SYNOPSIS
    Закрывает активное соединение с базой данных SQLite.
.DESCRIPTION
    Освобождает неуправляемый указатель (Handle) базы данных sqlite3.dll и снимает блокировку файла.
    Поддерживает передачу объекта подключения по конвейеру.
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection, полученный от Open-SqliteDatabase.
.EXAMPLE
    Close-SqliteDatabase -Connection $db
.EXAMPLE
    $db | Close-SqliteDatabase
#>
function Close-SqliteDatabase {
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [PSTypeName('SqliteNative.Connection')]$Connection
    )
    
    if ($Connection.IsOpen -and $Connection.Handle -ne [IntPtr]::Zero) {
        [void][SQLiteNative]::Close($Connection.Handle)
        $Connection.Handle = [IntPtr]::Zero
        $Connection.IsOpen = $false
        $Connection.InTransaction = $false
    }
}

<#
.SYNOPSIS
    Выполняет один или несколько SQL-запросов к базе данных SQLite с поддержкой параметризации.
.DESCRIPTION
    Компилирует и выполняет одиночный SQL-запрос (DDL, DML или SELECT) либо пакет запросов,
    разделённых точкой с запятой (через указатель pzTail в sqlite3_prepare_v2).
    Для SELECT-запросов возвращает строки результата в виде объектов PSCustomObject.
    Поддерживает позиционные (?) и именованные (@Name, :Name, $Name) параметры для одиночных запросов.
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER Query
    Текст SQL-запроса. Используйте '?' для позиционных параметров или '@Name' / ':Name' / '$Name' для именованных.
.PARAMETER Parameters
    Массив значений для позиционных параметров ('?') или хэш-таблица (@{ Name = "Иван" }) для именованных параметров.
.EXAMPLE
    Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Users WHERE Id = ?;" -Parameters @(42)
.EXAMPLE
    Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Users WHERE Name = @Name AND Active = :Active;" -Parameters @{
        Name   = "Иван"
        Active = 1
    }
.OUTPUTS
    System.Management.Automation.PSCustomObject
#>
function Invoke-SqliteQuery {
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,
        
        [Parameter(Mandatory)]
        [string]$Query,
        
        [object]$Parameters = @()
    )

    Assert-SqliteConnection -Connection $Connection

    $hasParameters = $false
    if ($null -ne $Parameters) {
        if ($Parameters -is [System.Collections.IDictionary]) {
            $hasParameters = ($Parameters.Count -gt 0)
        }
        elseif ($Parameters -is [System.Collections.IList] -and -not ($Parameters -is [string]) -and -not (Test-SqliteByteArray -Value $Parameters)) {
            $hasParameters = ($Parameters.Count -gt 0)
        }
        else {
            $hasParameters = $true
        }
    }

    $queryBytes = [SQLiteNative]::StringToUTF8($Query)
    $rawSqlPtr = [System.Runtime.InteropServices.Marshal]::AllocHGlobal($queryBytes.Length)

    try {
        [System.Runtime.InteropServices.Marshal]::Copy($queryBytes, 0, $rawSqlPtr, $queryBytes.Length)

        $currentPtr = $rawSqlPtr
        $statementIndex = 0

        while ($currentPtr -ne [IntPtr]::Zero) {
            if ([System.Runtime.InteropServices.Marshal]::ReadByte($currentPtr) -eq 0) {
                break
            }

            $stmt = [IntPtr]::Zero
            $tailPtr = [IntPtr]::Zero

            $res = [SQLiteNative]::Prepare($Connection.Handle, $currentPtr, -1, [ref]$stmt, [ref]$tailPtr)
            if ($res -ne $SQLITE_OK) {
                throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка подготовки запроса" -Code $res)
            }

            # Если в остатке строки были только пробелы или комментарии, SQLite вернёт SQLITE_OK и stmt = IntPtr.Zero
            if ($stmt -eq [IntPtr]::Zero) {
                break
            }

            $statementIndex++

            try {
                if ($hasParameters) {
                    if ($statementIndex -gt 1) {
                        throw "Передача -Parameters не поддерживается при выполнении нескольких SQL-запросов в одной строке."
                    }
                    Set-SqliteStatementParameters -Statement $stmt -Parameters $Parameters
                }

                $colCount = [SQLiteNative]::ColumnCount($stmt)
                $colNames = @(for ($c = 0; $c -lt $colCount; $c++) {
                    $namePtr = [SQLiteNative]::ColumnName16($stmt, $c)
                    [System.Runtime.InteropServices.Marshal]::PtrToStringUni($namePtr)
                })

                while (($stepRes = [SQLiteNative]::Step($stmt)) -eq $SQLITE_ROW) {
                    $row = [ordered]@{}
                    for ($c = 0; $c -lt $colCount; $c++) {
                        $colType = [SQLiteNative]::ColumnType($stmt, $c)
                        $val = switch ($colType) {
                            1 { [SQLiteNative]::ColumnInt64($stmt, $c) }
                            2 { [SQLiteNative]::ColumnDouble($stmt, $c) }
                            3 { [SQLiteNative]::PtrToStringUTF8([SQLiteNative]::ColumnText($stmt, $c)) }
                            4 { 
                                $blobPtr = [SQLiteNative]::ColumnBlob($stmt, $c)
                                $blobLen = [SQLiteNative]::ColumnBytes($stmt, $c)
                                [SQLiteNative]::PtrToBytes($blobPtr, $blobLen)
                            }
                            5 { $null }
                        }
                        $row[$colNames[$c]] = $val
                    }
                    [PSCustomObject]$row
                }

                if ($stepRes -ne $SQLITE_DONE) {
                    throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка выполнения запроса" -Code $stepRes)
                }
            }
            finally {
                [void][SQLiteNative]::Finalize($stmt)
            }

            $currentPtr = $tailPtr
        }
    }
    finally {
        [System.Runtime.InteropServices.Marshal]::FreeHGlobal($rawSqlPtr)
    }
}

# ==============================================================================
# ЧАСТЬ 3: Высокоуровневые функции (Транзакции и массовая вставка)
# ==============================================================================

<#
.SYNOPSIS
    Выполняет блок команд внутри транзакции SQLite.
.DESCRIPTION
    Открывает транзакцию (BEGIN TRANSACTION) перед выполнением блока ScriptBlock.
    При успешном завершении фиксирует изменения (COMMIT).
    При возникновении любого исключения автоматически откатывает изменения (ROLLBACK).
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER ScriptBlock
    Блок кода PowerShell, операции внутри которого нужно объединить в транзакцию.
.EXAMPLE
    Invoke-SqliteTransaction -Connection $db -ScriptBlock {
        Invoke-SqliteQuery -Connection $db -Query "UPDATE Accounts SET Balance = Balance - 100 WHERE Id = 1;"
        Invoke-SqliteQuery -Connection $db -Query "UPDATE Accounts SET Balance = Balance + 100 WHERE Id = 2;"
    }
#>
function Invoke-SqliteTransaction {
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,

        [Parameter(Mandatory)]
        [scriptblock]$ScriptBlock
    )

    Assert-SqliteConnection -Connection $Connection

    if ($Connection.InTransaction) {
        throw "Транзакция для данного подключения уже активна. Вложенные транзакции не поддерживаются."
    }

    Invoke-SqliteQuery -Connection $Connection -Query "BEGIN TRANSACTION;"
    $Connection.InTransaction = $true

    try {
        & $ScriptBlock
        Invoke-SqliteQuery -Connection $Connection -Query "COMMIT;"
    }
    catch {
        try {
            Invoke-SqliteQuery -Connection $Connection -Query "ROLLBACK;"
        }
        catch {
            # Игнорируем ошибку отката при разрыве соединения
        }
        throw $_
    }
    finally {
        $Connection.InTransaction = $false
    }
}

<#
.SYNOPSIS
    Выполняет быструю пакетную вставку объектов или хэш-таблиц в таблицу SQLite.
.DESCRIPTION
    Принимает коллекцию PSCustomObject или словарей (в том числе по конвейеру).
    Автоматически оборачивает вставку в транзакцию (если не открыта внешняя) и
    переиспользует один скомпилированный SQL-запрос через sqlite3_reset для максимальной скорости.
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER TableName
    Имя целевой таблицы в базе данных.
.PARAMETER Data
    Массив объектов или хэш-таблиц. Имена свойств должны совпадать со столбцами таблицы.
.PARAMETER OrIgnore
    Добавляет модификатор OR IGNORE (пропускает строки при конфликте уникальных ключей).
.PARAMETER OrReplace
    Добавляет модификатор OR REPLACE (перезаписывает строки при конфликте ключей).
.EXAMPLE
    Import-Csv .\users.csv | Add-SqliteData -Connection $db -TableName "Users"
.EXAMPLE
    Add-SqliteData -Connection $db -TableName "Users" -Data $usersArray -OrIgnore
#>
function Add-SqliteData {
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,

        [Parameter(Mandatory)]
        [string]$TableName,

        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyCollection()]
        [object]$Data,

        [switch]$OrIgnore,
        [switch]$OrReplace
    )

    begin {
        Assert-SqliteConnection -Connection $Connection

        if ($OrIgnore -and $OrReplace) {
            throw "Нельзя одновременно указать -OrIgnore и -OrReplace."
        }

        $stmt = [IntPtr]::Zero
        $columns = $null
        $startedLocalTransaction = $false
        $hasError = $false

        if (-not $Connection.InTransaction) {
            Invoke-SqliteQuery -Connection $Connection -Query "BEGIN TRANSACTION;"
            $Connection.InTransaction = $true
            $startedLocalTransaction = $true
        }
    }

    process {
        try {
            foreach ($item in $Data) {
                if ($null -eq $item) { continue }

                $itemMap = Get-SqliteObjectMap -InputObject $item

                if ($null -eq $columns) {
                    $columns = @($itemMap.Keys)
                    if ($columns.Count -eq 0) {
                        throw "Переданный объект не содержит свойств или ключей для вставки."
                    }

                    $insertModifier = ""
                    if ($OrIgnore)  { $insertModifier = "OR IGNORE " }
                    if ($OrReplace) { $insertModifier = "OR REPLACE " }

                    $safeTable    = Format-SqliteIdentifier -Name $TableName
                    $escapedCols  = ($columns | ForEach-Object { Format-SqliteIdentifier -Name $_ }) -join ", "
                    $placeholders = (@("?") * $columns.Count) -join ", "
                    $sql = "INSERT ${insertModifier}INTO $safeTable ($escapedCols) VALUES ($placeholders);"

                    $sqlBytes = [SQLiteNative]::StringToUTF8($sql)
                    $res = [SQLiteNative]::Prepare($Connection.Handle, $sqlBytes, -1, [ref]$stmt, [IntPtr]::Zero)
                    if ($res -ne $SQLITE_OK) {
                        throw (New-SqliteException  -Handle $Connection.Handle -Message "Ошибка подготовки массовой вставки" -Code $res)
                    }
                }

                $rowValues = New-Object 'System.Collections.Generic.List[object]'
                foreach ($col in $columns) {
                    $rowValues.Add($itemMap[$col])
                }

                [void][SQLiteNative]::Reset($stmt)
                [void][SQLiteNative]::ClearBindings($stmt)
                Set-SqliteStatementParameters -Statement $stmt -Parameters $rowValues

                $stepRes = [SQLiteNative]::Step($stmt)
                if ($stepRes -ne $SQLITE_DONE) {
                    throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка вставки строки" -Code $stepRes)
                }
            }
        }
        catch {
            $hasError = $true
            if ($stmt -ne [IntPtr]::Zero) {
                [void][SQLiteNative]::Finalize($stmt)
                $stmt = [IntPtr]::Zero
            }
            if ($startedLocalTransaction -and $Connection.InTransaction) {
                try { Invoke-SqliteQuery -Connection $Connection -Query "ROLLBACK;" } catch {}
                $Connection.InTransaction = $false
            }
            throw $_
        }
    }

    end {
        try {
            if ($stmt -ne [IntPtr]::Zero) {
                [void][SQLiteNative]::Finalize($stmt)
                $stmt = [IntPtr]::Zero
            }
            if (-not $hasError -and $startedLocalTransaction -and $Connection.InTransaction) {
                Invoke-SqliteQuery -Connection $Connection -Query "COMMIT;"
                $Connection.InTransaction = $false
            }
        }
        catch {
            if ($startedLocalTransaction -and $Connection.InTransaction) {
                try { Invoke-SqliteQuery -Connection $Connection -Query "ROLLBACK;" } catch {}
                $Connection.InTransaction = $false
            }
            throw $_
        }
    }
}

<#
.SYNOPSIS
    Выполняет один или несколько SQL-запросов к базе данных SQLite с поддержкой параметризации.
.DESCRIPTION
    Компилирует и выполняет одиночный SQL-запрос (DDL, DML или SELECT) либо пакет запросов,
    разделённых точкой с запятой (через указатель pzTail в sqlite3_prepare_v2).
    Для SELECT-запросов возвращает строки результата в виде объектов PSCustomObject.
    Поддерживает позиционные (?) и именованные (@Name, :Name, $Name) параметры для одиночных запросов.
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER Query
    Текст SQL-запроса или пакета SQL-запросов, разделённых точкой с запятой.
.PARAMETER Parameters
    Массив значений для позиционных параметров ('?') или хэш-таблица (@{ Name = "Иван" }) для именованных параметров.
    Поддерживается только при выполнении одиночного SQL-запроса.
.EXAMPLE
    Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Users WHERE Id = ?;" -Parameters @(42)
.EXAMPLE
    Invoke-SqliteQuery -Connection $db -Query "SELECT * FROM Users WHERE Name = @Name AND Active = :Active;" -Parameters @{
        Name   = "Иван"
        Active = 1
    }
.OUTPUTS
    System.Management.Automation.PSCustomObject
#>
function Invoke-SqliteQuery {
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,
        
        [Parameter(Mandatory)]
        [string]$Query,
        
        [object]$Parameters = @()
    )

    Assert-SqliteConnection -Connection $Connection

    $hasParameters = $false
    if ($null -ne $Parameters) {
        if ($Parameters -is [System.Collections.IDictionary]) {
            $hasParameters = ($Parameters.Count -gt 0)
        }
        elseif ($Parameters -is [System.Collections.IList] -and -not ($Parameters -is [string]) -and -not (Test-SqliteByteArray -Value $Parameters)) {
            $hasParameters = ($Parameters.Count -gt 0)
        }
        else {
            $hasParameters = $true
        }
    }

    $queryBytes = [SQLiteNative]::StringToUTF8($Query)
    $rawSqlPtr = [System.Runtime.InteropServices.Marshal]::AllocHGlobal($queryBytes.Length)

    try {
        [System.Runtime.InteropServices.Marshal]::Copy($queryBytes, 0, $rawSqlPtr, $queryBytes.Length)

        $currentPtr = $rawSqlPtr
        $statementIndex = 0

        while ($currentPtr -ne [IntPtr]::Zero) {
            if ([System.Runtime.InteropServices.Marshal]::ReadByte($currentPtr) -eq 0) {
                break
            }

            $stmt = [IntPtr]::Zero
            $tailPtr = [IntPtr]::Zero

            $res = [SQLiteNative]::Prepare($Connection.Handle, $currentPtr, -1, [ref]$stmt, [ref]$tailPtr)
            if ($res -ne $SQLITE_OK) {
                throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка подготовки запроса" -Code $res)
            }

            # Если в остатке строки были только пробелы или комментарии, SQLite вернёт SQLITE_OK и stmt = IntPtr.Zero
            if ($stmt -eq [IntPtr]::Zero) {
                break
            }

            $statementIndex++

            try {
                if ($hasParameters) {
                    if ($statementIndex -gt 1) {
                        throw "Передача -Parameters не поддерживается при выполнении нескольких SQL-запросов в одной строке."
                    }
                    Set-SqliteStatementParameters -Statement $stmt -Parameters $Parameters
                }

                $colCount = [SQLiteNative]::ColumnCount($stmt)
                $colNames = @(for ($c = 0; $c -lt $colCount; $c++) {
                    $namePtr = [SQLiteNative]::ColumnName16($stmt, $c)
                    [System.Runtime.InteropServices.Marshal]::PtrToStringUni($namePtr)
                })

                while (($stepRes = [SQLiteNative]::Step($stmt)) -eq $SQLITE_ROW) {
                    $row = [ordered]@{}
                    for ($c = 0; $c -lt $colCount; $c++) {
                        $colType = [SQLiteNative]::ColumnType($stmt, $c)
                        $val = switch ($colType) {
                            1 { [SQLiteNative]::ColumnInt64($stmt, $c) }
                            2 { [SQLiteNative]::ColumnDouble($stmt, $c) }
                            3 { [SQLiteNative]::PtrToStringUTF8([SQLiteNative]::ColumnText($stmt, $c)) }
                            4 { 
                                $blobPtr = [SQLiteNative]::ColumnBlob($stmt, $c)
                                $blobLen = [SQLiteNative]::ColumnBytes($stmt, $c)
                                [SQLiteNative]::PtrToBytes($blobPtr, $blobLen)
                            }
                            5 { $null }
                        }
                        $row[$colNames[$c]] = $val
                    }
                    [PSCustomObject]$row
                }

                if ($stepRes -ne $SQLITE_DONE) {
                    throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка выполнения запроса" -Code $stepRes)
                }
            }
            finally {
                [void][SQLiteNative]::Finalize($stmt)
            }

            $currentPtr = $tailPtr
        }
    }
    finally {
        [System.Runtime.InteropServices.Marshal]::FreeHGlobal($rawSqlPtr)
    }
}

<#
.SYNOPSIS
    Выполняет пакетное обновление записей в таблице SQLite по ключевым столбцам.
.DESCRIPTION
    Принимает коллекцию PSCustomObject или словарей (в том числе по конвейеру).
    Автоматически формирует запрос UPDATE ... SET ... WHERE по указанным ключевым столбцам (-KeyColumns),
    оборачивает операцию в транзакцию (если не открыта внешняя) и переиспользует скомпилированный sqlite3_stmt.
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER TableName
    Имя целевой таблицы в базе данных.
.PARAMETER Data
    Массив объектов или хэш-таблиц с обновляемыми полями и значениями ключевых столбцов.
.PARAMETER KeyColumns
    Массив имён столбцов, используемых в условии WHERE для поиска обновляемой записи. По умолчанию @('Id').
.EXAMPLE
    $updates | Update-SqliteData -Connection $db -TableName "Users" -KeyColumns "Id"
.EXAMPLE
    Update-SqliteData -Connection $db -TableName "OrderItems" -Data $items -KeyColumns @("OrderId", "ProductId")
#>
function Update-SqliteData {
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,

        [Parameter(Mandatory)]
        [string]$TableName,

        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyCollection()]
        [object]$Data,

        [string[]]$KeyColumns = @('Id')
    )

    begin {
        Assert-SqliteConnection -Connection $Connection

        if ($null -eq $KeyColumns -or $KeyColumns.Count -eq 0) {
            throw "Необходимо указать хотя бы один ключевой столбец в параметре -KeyColumns."
        }

        $stmt = [IntPtr]::Zero
        $setColumns = $null
        $resolvedKeyColumns = $null
        $startedLocalTransaction = $false
        $hasError = $false

        if (-not $Connection.InTransaction) {
            Invoke-SqliteQuery -Connection $Connection -Query "BEGIN TRANSACTION;"
            $Connection.InTransaction = $true
            $startedLocalTransaction = $true
        }
    }

    process {
        try {
            foreach ($item in $Data) {
                if ($null -eq $item) { continue }

                $itemMap = Get-SqliteObjectMap -InputObject $item

                if ($null -eq $setColumns) {
                    $allKeys = @($itemMap.Keys)
                    if ($allKeys.Count -eq 0) {
                        throw "Переданный объект не содержит свойств или ключей для обновления."
                    }

                    # Сопоставляем имена ключевых столбцов без учёта регистра
                    $resolvedKeyList = New-Object 'System.Collections.Generic.List[string]'
                    foreach ($reqKey in $KeyColumns) {
                        $matchedKey = $allKeys | Where-Object { $_ -eq $reqKey } | Select-Object -First 1
                        if ($null -eq $matchedKey) {
                            throw "Ключевой столбец '$reqKey' отсутствует в переданном объекте."
                        }
                        $resolvedKeyList.Add($matchedKey)
                    }
                    $resolvedKeyColumns = $resolvedKeyList.ToArray()

                    # Выбираем все неключевые столбцы для блока SET
                    $setList = New-Object 'System.Collections.Generic.List[string]'
                    foreach ($k in $allKeys) {
                        if ($resolvedKeyColumns -notcontains $k) {
                            $setList.Add($k)
                        }
                    }

                    if ($setList.Count -eq 0) {
                        throw "Переданный объект не содержит неключевых столбцов для обновления (блок SET пуст)."
                    }
                    $setColumns = $setList.ToArray()

                    $safeTable   = Format-SqliteIdentifier -Name $TableName
                    $setClause   = ($setColumns | ForEach-Object { "$(Format-SqliteIdentifier -Name $_) = ?" }) -join ", "
                    $whereClause = ($resolvedKeyColumns | ForEach-Object { "$(Format-SqliteIdentifier -Name $_) = ?" }) -join " AND "
                    $sql = "UPDATE $safeTable SET $setClause WHERE $whereClause;"

                    $sqlBytes = [SQLiteNative]::StringToUTF8($sql)
                    $res = [SQLiteNative]::Prepare($Connection.Handle, $sqlBytes, -1, [ref]$stmt, [IntPtr]::Zero)
                    if ($res -ne $SQLITE_OK) {
                        throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка подготовки обновления данных" -Code $res)
                    }
                }

                $rowValues = New-Object 'System.Collections.Generic.List[object]'
                foreach ($col in $setColumns) {
                    $rowValues.Add($itemMap[$col])
                }
                foreach ($keyCol in $resolvedKeyColumns) {
                    $rowValues.Add($itemMap[$keyCol])
                }

                [void][SQLiteNative]::Reset($stmt)
                [void][SQLiteNative]::ClearBindings($stmt)
                Set-SqliteStatementParameters -Statement $stmt -Parameters $rowValues

                $stepRes = [SQLiteNative]::Step($stmt)
                if ($stepRes -ne $SQLITE_DONE) {
                    throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка обновления строки" -Code $stepRes)
                }
            }
        }
        catch {
            $hasError = $true
            if ($stmt -ne [IntPtr]::Zero) {
                [void][SQLiteNative]::Finalize($stmt)
                $stmt = [IntPtr]::Zero
            }
            if ($startedLocalTransaction -and $Connection.InTransaction) {
                try { Invoke-SqliteQuery -Connection $Connection -Query "ROLLBACK;" } catch {}
                $Connection.InTransaction = $false
            }
            throw $_
        }
    }

    end {
        try {
            if ($stmt -ne [IntPtr]::Zero) {
                [void][SQLiteNative]::Finalize($stmt)
                $stmt = [IntPtr]::Zero
            }
            if (-not $hasError -and $startedLocalTransaction -and $Connection.InTransaction) {
                Invoke-SqliteQuery -Connection $Connection -Query "COMMIT;"
                $Connection.InTransaction = $false
            }
        }
        catch {
            if ($startedLocalTransaction -and $Connection.InTransaction) {
                try { Invoke-SqliteQuery -Connection $Connection -Query "ROLLBACK;" } catch {}
                $Connection.InTransaction = $false
            }
            throw $_
        }
    }
}

<#
.SYNOPSIS
    Удаляет записи из таблицы SQLite по ключевым столбцам объектов или по условию WHERE.
.DESCRIPTION
    Поддерживает два режима:
    1) Пакетное удаление по объектам/хэш-таблицам (-Data) с поиском по ключевым столбцам (-KeyColumns).
    2) Удаление по SQL-условию (-Where) с поддержкой позиционных (?) и именованных (@Name) параметров.
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER TableName
    Имя целевой таблицы в базе данных.
.PARAMETER Data
    Массив объектов или хэш-таблиц, содержащих значения ключевых столбцов для удаления.
.PARAMETER KeyColumns
    Массив имён ключевых столбцов для условия WHERE при удалении по объектам. По умолчанию @('Id').
.PARAMETER Where
    SQL-условие фильтрации (без ключевого слова WHERE) для режима удаления по условию.
.PARAMETER Parameters
    Позиционные (?) или именованные (@Name) параметры для условия -Where.
.EXAMPLE
    $usersToDelete | Remove-SqliteData -Connection $db -TableName "Users" -KeyColumns "Id"
.EXAMPLE
    Remove-SqliteData -Connection $db -TableName "Logs" -Where "CreatedAt < @Cutoff" -Parameters @{ Cutoff = "2025-01-01" }
#>
function Remove-SqliteData {
    [CmdletBinding(DefaultParameterSetName = 'ByObject')]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,

        [Parameter(Mandatory)]
        [string]$TableName,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByObject')]
        [AllowEmptyCollection()]
        [object]$Data,

        [Parameter(ParameterSetName = 'ByObject')]
        [string[]]$KeyColumns = @('Id'),

        [Parameter(Mandatory, ParameterSetName = 'ByFilter')]
        [string]$Where,

        [Parameter(ParameterSetName = 'ByFilter')]
        [object]$Parameters = @()
    )

    begin {
        Assert-SqliteConnection -Connection $Connection

        $stmt = [IntPtr]::Zero
        $resolvedKeyColumns = $null
        $startedLocalTransaction = $false
        $hasError = $false

        if ($PSCmdlet.ParameterSetName -eq 'ByObject') {
            if ($null -eq $KeyColumns -or $KeyColumns.Count -eq 0) {
                throw "Необходимо указать хотя бы один ключевой столбец в параметре -KeyColumns."
            }

            if (-not $Connection.InTransaction) {
                Invoke-SqliteQuery -Connection $Connection -Query "BEGIN TRANSACTION;"
                $Connection.InTransaction = $true
                $startedLocalTransaction = $true
            }
        }
    }

    process {
        if ($PSCmdlet.ParameterSetName -eq 'ByFilter') {
            if ([string]::IsNullOrWhiteSpace($Where)) {
                throw "Условие -Where не может быть пустым."
            }
            $safeTable = Format-SqliteIdentifier -Name $TableName
            $sql = "DELETE FROM $safeTable WHERE $Where;"
            Invoke-SqliteQuery -Connection $Connection -Query $sql -Parameters $Parameters
            return
        }

        try {
            foreach ($item in $Data) {
                if ($null -eq $item) { continue }

                $itemMap = Get-SqliteObjectMap -InputObject $item

                if ($null -eq $resolvedKeyColumns) {
                    $allKeys = @($itemMap.Keys)
                    if ($allKeys.Count -eq 0) {
                        throw "Переданный объект не содержит свойств или ключей."
                    }

                    $resolvedKeyList = New-Object 'System.Collections.Generic.List[string]'
                    foreach ($reqKey in $KeyColumns) {
                        $matchedKey = $allKeys | Where-Object { $_ -eq $reqKey } | Select-Object -First 1
                        if ($null -eq $matchedKey) {
                            throw "Ключевой столбец '$reqKey' отсутствует в переданном объекте."
                        }
                        $resolvedKeyList.Add($matchedKey)
                    }
                    $resolvedKeyColumns = $resolvedKeyList.ToArray()

                    $safeTable   = Format-SqliteIdentifier -Name $TableName
                    $whereClause = ($resolvedKeyColumns | ForEach-Object { "$(Format-SqliteIdentifier -Name $_) = ?" }) -join " AND "
                    $sql = "DELETE FROM $safeTable WHERE $whereClause;"

                    $sqlBytes = [SQLiteNative]::StringToUTF8($sql)
                    $res = [SQLiteNative]::Prepare($Connection.Handle, $sqlBytes, -1, [ref]$stmt, [IntPtr]::Zero)
                    if ($res -ne $SQLITE_OK) {
                        throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка подготовки удаления данных" -Code $res)
                    }
                }

                $rowValues = New-Object 'System.Collections.Generic.List[object]'
                foreach ($keyCol in $resolvedKeyColumns) {
                    $rowValues.Add($itemMap[$keyCol])
                }

                [void][SQLiteNative]::Reset($stmt)
                [void][SQLiteNative]::ClearBindings($stmt)
                Set-SqliteStatementParameters -Statement $stmt -Parameters $rowValues

                $stepRes = [SQLiteNative]::Step($stmt)
                if ($stepRes -ne $SQLITE_DONE) {
                    throw (New-SqliteException -Handle $Connection.Handle -Message "Ошибка удаления строки" -Code $stepRes)
                }
            }
        }
        catch {
            $hasError = $true
            if ($stmt -ne [IntPtr]::Zero) {
                [void][SQLiteNative]::Finalize($stmt)
                $stmt = [IntPtr]::Zero
            }
            if ($startedLocalTransaction -and $Connection.InTransaction) {
                try { Invoke-SqliteQuery -Connection $Connection -Query "ROLLBACK;" } catch {}
                $Connection.InTransaction = $false
            }
            throw $_
        }
    }

    end {
        try {
            if ($stmt -ne [IntPtr]::Zero) {
                [void][SQLiteNative]::Finalize($stmt)
                $stmt = [IntPtr]::Zero
            }
            if (-not $hasError -and $startedLocalTransaction -and $Connection.InTransaction) {
                Invoke-SqliteQuery -Connection $Connection -Query "COMMIT;"
                $Connection.InTransaction = $false
            }
        }
        catch {
            if ($startedLocalTransaction -and $Connection.InTransaction) {
                try { Invoke-SqliteQuery -Connection $Connection -Query "ROLLBACK;" } catch {}
                $Connection.InTransaction = $false
            }
            throw $_
        }
    }
}

# ==============================================================================
# ЧАСТЬ 4: Управление схемой и интроспекция таблиц
# ==============================================================================

<#
.SYNOPSIS
    Проверяет существование таблицы в базе данных SQLite.
.DESCRIPTION
    Выполняет поиск таблицы по имени в системном каталоге sqlite_master.
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER TableName
    Имя проверяемой таблицы.
.EXAMPLE
    if (-not (Test-SqliteTable -Connection $db -TableName "Logs")) {
        Write-Host "Таблица не найдена"
    }
.OUTPUTS
    System.Boolean
#>
function Test-SqliteTable {
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,

        [Parameter(Mandatory)]
        [string]$TableName
    )

    $res = Invoke-SqliteQuery -Connection $Connection `
        -Query "SELECT 1 AS Found FROM sqlite_master WHERE type = 'table' AND name = ?;" `
        -Parameters @($TableName)

    return ($null -ne $res -and $res.Found -eq 1)
}

<#
.SYNOPSIS
    Возвращает метаданные о столбцах таблицы SQLite.
.DESCRIPTION
    Выполняет PRAGMA table_info и возвращает описание каждого столбца:
    индекс, имя, тип данных, флаг NOT NULL, значение по умолчанию и флаг Primary Key.
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER TableName
    Имя существующей таблицы.
.EXAMPLE
    Get-SqliteTableInfo -Connection $db -TableName "Users" | Format-Table -AutoSize
.OUTPUTS
    SqliteNative.ColumnInfo
#>
function Get-SqliteTableInfo {
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,

        [Parameter(Mandatory)]
        [string]$TableName
    )

    if (-not (Test-SqliteTable -Connection $Connection -TableName $TableName)) {
        throw "Таблица '$TableName' не найдена в базе данных."
    }

    # Экранируем закрывающую скобку на случай спецсимволов в имени таблицы
    $safeName = Format-SqliteIdentifier -Name $TableName
    $rawInfo  = @(Invoke-SqliteQuery -Connection $Connection -Query "PRAGMA table_info($safeName);")

    foreach ($col in $rawInfo) {
        [PSCustomObject]@{
            PSTypeName   = 'SqliteNative.ColumnInfo'
            ColumnId     = $col.cid
            Name         = $col.name
            Type         = $col.type
            NotNull      = ($col.notnull -eq 1)
            DefaultValue = $col.dflt_value
            PrimaryKey   = ($col.pk -gt 0)
        }
    }
}

<#
.SYNOPSIS
    Создаёт новую таблицу в базе данных SQLite по схеме или по образцу объекта.
.DESCRIPTION
    Генерирует и выполняет запрос CREATE TABLE. Позволяет задать столбцы явно через словарь
    (-Columns) либо автоматически определить типы SQLite по свойствам объекта (-SampleObject).
.PARAMETER Connection
    Активный объект подключения SqliteNative.Connection.
.PARAMETER TableName
    Имя создаваемой таблицы.
.PARAMETER Columns
    Словарь вида @{ ИмяСтолбца = "ТИП И ОГРАНИЧЕНИЯ" }. Рекомендуется использовать [ordered]@{}.
.PARAMETER SampleObject
    Объект-образец (PSCustomObject или hashtable) для автоматического определения столбцов и типов.
.PARAMETER PrimaryKey
    Имя столбца, который будет назначен первичным ключом (используется вместе с -SampleObject).
.PARAMETER AutoIncrement
    Добавляет AUTOINCREMENT к первичному ключу типа INTEGER.
.PARAMETER IfNotExists
    Добавляет условие IF NOT EXISTS, предотвращая ошибку, если таблица уже существует.
.EXAMPLE
    New-SqliteTable -Connection $db -TableName "Logs" -IfNotExists -Columns ([ordered]@{
        Id      = "INTEGER PRIMARY KEY AUTOINCREMENT"
        Message = "TEXT NOT NULL"
    })
.EXAMPLE
    New-SqliteTable -Connection $db -TableName "Items" -SampleObject $items[0] -PrimaryKey "Id"
#>
function New-SqliteTable {
    [CmdletBinding(DefaultParameterSetName = 'BySchema')]
    param(
        [Parameter(Mandatory)]
        [PSTypeName('SqliteNative.Connection')]$Connection,

        [Parameter(Mandatory)]
        [string]$TableName,

        # Режим 1: Словарь @{ ColumnName = "SQL_TYPE_AND_CONSTRAINTS" }
        [Parameter(Mandatory, ParameterSetName = 'BySchema')]
        [System.Collections.IDictionary]$Columns,

        # Режим 2: Автоопределение колонок и типов из PSCustomObject или Hashtable
        [Parameter(Mandatory, ParameterSetName = 'BySample')]
        [object]$SampleObject,

        [string]$PrimaryKey,
        [switch]$AutoIncrement,
        [switch]$IfNotExists
    )

    $colDefinitions = New-Object 'System.Collections.Generic.List[string]'

    if ($PSCmdlet.ParameterSetName -eq 'BySchema') {
        if ($Columns.Count -eq 0) {
            throw "Словарь колонок -Columns не может быть пустым."
        }
        foreach ($key in $Columns.Keys) {
            $safeCol = Format-SqliteIdentifier -Name $key
            $typeDef = $Columns[$key].ToString().Trim()
            $colDefinitions.Add("$safeCol $typeDef")
        }
    }
    else {
        # Автоматический маппинг свойств SampleObject в типы SQLite
        $sampleMap = Get-SqliteObjectMap -InputObject $SampleObject

        if ($sampleMap.Count -eq 0) {
            throw "Объект-образец не содержит свойств или ключей."
        }

        foreach ($name in $sampleMap.Keys) {
            $val = $sampleMap[$name]
            $safeCol = Format-SqliteIdentifier -Name $name

            # Определяем тип SQLite по типу значения .NET
            $sqlType = "TEXT"
            if ($null -ne $val) {
                if ($val -is [psobject] -and $null -ne $val.BaseObject -and -not [object]::ReferenceEquals($val, $val.BaseObject)) {
                    $val = $val.BaseObject
                }

                if (Test-SqliteByteArray -Value $val) {
                    $sqlType = "BLOB"
                }
                elseif ($val -is [int] -or $val -is [long] -or $val -is [bool]) {
                    $sqlType = "INTEGER"
                }
                elseif ($val -is [double] -or $val -is [float] -or $val -is [decimal]) {
                    $sqlType = "REAL"
                }            
            }

            if ($PrimaryKey -and $name -eq $PrimaryKey) {
                $pkClause = if ($AutoIncrement -and $sqlType -eq "INTEGER") { "PRIMARY KEY AUTOINCREMENT" } else { "PRIMARY KEY" }
                $colDefinitions.Add("$safeCol $sqlType $pkClause") 
            }
            else {
                $colDefinitions.Add("$safeCol $sqlType") 
            }
        }
    }

    $existsClause = if ($IfNotExists) { "IF NOT EXISTS " } else { "" }
    $safeTable = Format-SqliteIdentifier -Name $TableName
    $body = $colDefinitions -join ", "
    $sql = "CREATE TABLE ${existsClause}$safeTable ($body);"

    Invoke-SqliteQuery -Connection $Connection -Query $sql
}

Export-ModuleMember -Function Open-SqliteDatabase, Close-SqliteDatabase, Invoke-SqliteQuery, Invoke-SqliteTransaction, Add-SqliteData, Update-SqliteData, Remove-SqliteData, Test-SqliteTable, Get-SqliteTableInfo, New-SqliteTable
