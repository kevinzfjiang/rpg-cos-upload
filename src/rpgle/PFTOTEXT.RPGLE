**FREE
//=====================================================================
// Service Program: PFTOTEXT (PF to Text Converter)
// Description: Converts Physical File records to text format
// Created: 2026-03-06
//=====================================================================

CTL-OPT NOMAIN THREAD(*SERIALIZE);

//---------------------------------------------------------------------
// External Prototypes - Logging and Error Handling
//---------------------------------------------------------------------
DCL-PR Log_Write IND EXTPROC(*DCLCASE);
  pSeverity CHAR(10) CONST;
  pMessage CHAR(512) CONST;
END-PR;

DCL-PR Err_Handle IND EXTPROC(*DCLCASE);
  pErrorCode INT(10) CONST;
  pErrorMsg CHAR(256) CONST;
  pComponent CHAR(50) CONST;
END-PR;

//---------------------------------------------------------------------
// Prototypes
//---------------------------------------------------------------------
DCL-PR PF_ConvertToText IND EXTPROC(*DCLCASE);
  pLibrary CHAR(10) CONST;
  pFile CHAR(10) CONST;
  pOutputPath CHAR(256) CONST;
  pRecordCount INT(10);
END-PR;

DCL-PR PF_ReadRecord IND EXTPROC(*DCLCASE);
  pLibrary CHAR(10) CONST;
  pFile CHAR(10) CONST;
  pRecordData CHAR(32766);
  pRecordLen INT(10);
END-PR;

DCL-PR PF_FormatRecord CHAR(32766) EXTPROC(*DCLCASE);
  pRecordData CHAR(32766) CONST;
  pRecordLen INT(10) CONST;
END-PR;

DCL-PR PF_WriteToIFS IND EXTPROC(*DCLCASE);
  pFilePath CHAR(256) CONST;
  pData CHAR(32766) CONST;
  pDataLen INT(10) CONST;
END-PR;

//---------------------------------------------------------------------
// Error Codes
//---------------------------------------------------------------------
DCL-C ERR_PF_OPEN 3001;
DCL-C ERR_PF_READ 3002;
DCL-C ERR_PF_CONVERT 3003;
DCL-C ERR_FILE_WRITE 1004;

//---------------------------------------------------------------------
// IFS File APIs
//---------------------------------------------------------------------
DCL-PR open INT(10) EXTPROC('open');
  *N POINTER VALUE OPTIONS(*STRING);
  *N INT(10) VALUE;
  *N UNS(10) VALUE OPTIONS(*NOPASS);
  *N UNS(10) VALUE OPTIONS(*NOPASS);
END-PR;

DCL-PR write INT(10) EXTPROC('write');
  *N INT(10) VALUE;
  *N POINTER VALUE;
  *N UNS(10) VALUE;
END-PR;

DCL-PR close INT(10) EXTPROC('close');
  *N INT(10) VALUE;
END-PR;

DCL-C O_CREAT 8;
DCL-C O_WRONLY 2;
DCL-C O_TRUNC 64;
DCL-C S_IRWXU 448;

//=====================================================================
// Procedure: PF_ConvertToText
// Description: Convert entire physical file to text format
// Parameters:
//   pLibrary - Library containing the physical file
//   pFile - Physical file name
//   pOutputPath - Full IFS path for output text file
//   pRecordCount - Returns number of records converted
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC PF_ConvertToText EXPORT;
  DCL-PI *N IND;
    pLibrary CHAR(10) CONST;
    pFile CHAR(10) CONST;
    pOutputPath CHAR(256) CONST;
    pRecordCount INT(10);
  END-PI;

  DCL-S lQualifiedFile CHAR(21);
  DCL-S lRecordData CHAR(32766);
  DCL-S lRecordLen INT(10);
  DCL-S lFormattedData CHAR(32766);
  DCL-S lSuccess IND;
  DCL-S lFD INT(10);
  DCL-S lFlags INT(10);
  DCL-S lMode UNS(10);
  DCL-S lMessage CHAR(256);

  pRecordCount = 0;

  // Build qualified file name
  lQualifiedFile = %TRIM(pLibrary) + '/' + %TRIM(pFile);

  Log_Write('INFO': 'Converting PF to text: ' + lQualifiedFile);

  // Open output file (create/truncate)
  lFlags = O_CREAT + O_WRONLY + O_TRUNC;
  lMode = S_IRWXU;
  lFD = open(%TRIM(pOutputPath): lFlags: lMode);

  IF lFD < 0;
    Err_Handle(ERR_FILE_WRITE: 'Cannot create output file': 'PFTOTEXT');
    RETURN *OFF;
  ENDIF;

  // Use embedded SQL to read physical file
  EXEC SQL DECLARE C1 CURSOR FOR
    SELECT * FROM QSYS2.SYSTABLES WHERE 1=0;

  // Build dynamic SQL for the specific file
  EXEC SQL PREPARE S1 FROM
    'SELECT * FROM ' || :lQualifiedFile;

  EXEC SQL DECLARE C2 CURSOR FOR S1;
  EXEC SQL OPEN C2;

  // Process each record
  DOW 1=1;
    // Fetch record using SQL
    // Note: In production, you would fetch into a proper data structure
    // matching the file's record format
    EXEC SQL FETCH C2 INTO :lRecordData;

    IF SQLCODE <> 0;
      LEAVE;
    ENDIF;

    // Get record length (from SQLCODE or file metadata)
    lRecordLen = %LEN(%TRIM(lRecordData));

    // Format record for output
    lFormattedData = PF_FormatRecord(lRecordData: lRecordLen);

    // Write to IFS file
    lSuccess = WriteLineToFile(lFD: lFormattedData: lRecordLen);

    IF NOT lSuccess;
      EXEC SQL CLOSE C2;
      close(lFD);
      Err_Handle(ERR_FILE_WRITE: 'Failed to write record': 'PFTOTEXT');
      RETURN *OFF;
    ENDIF;

    pRecordCount += 1;
  ENDDO;

  EXEC SQL CLOSE C2;
  close(lFD);

  lMessage = 'Converted ' + %CHAR(pRecordCount) + ' records to ' +
             %TRIM(pOutputPath);
  Log_Write('INFO': lMessage);

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: PF_ReadRecord
// Description: Read a single record from physical file
// Parameters:
//   pLibrary - Library containing the physical file
//   pFile - Physical file name
//   pRecordData - Buffer to receive record data
//   pRecordLen - Returns actual record length
// Returns: *ON if record read, *OFF if EOF or error
//=====================================================================
DCL-PROC PF_ReadRecord EXPORT;
  DCL-PI *N IND;
    pLibrary CHAR(10) CONST;
    pFile CHAR(10) CONST;
    pRecordData CHAR(32766);
    pRecordLen INT(10);
  END-PI;

  // This is a simplified version
  // In production, use proper file I/O or SQL cursor
  
  pRecordData = '';
  pRecordLen = 0;

  RETURN *OFF;

END-PROC;

//=====================================================================
// Procedure: PF_FormatRecord
// Description: Format record data for text output
// Parameters:
//   pRecordData - Raw record data
//   pRecordLen - Record length
// Returns: Formatted record string
//=====================================================================
DCL-PROC PF_FormatRecord EXPORT;
  DCL-PI *N CHAR(32766);
    pRecordData CHAR(32766) CONST;
    pRecordLen INT(10) CONST;
  END-PI;

  DCL-S lResult CHAR(32766);

  // For fixed-width format, just return the data as-is
  // In production, you might want to:
  // - Add field delimiters (CSV, tab-delimited, etc.)
  // - Convert EBCDIC to ASCII if needed
  // - Handle special characters
  // - Add record terminator

  lResult = %SUBST(pRecordData: 1: pRecordLen);

  RETURN lResult;

END-PROC;

//=====================================================================
// Procedure: PF_WriteToIFS
// Description: Write data to IFS file
// Parameters:
//   pFilePath - Full IFS path
//   pData - Data to write
//   pDataLen - Length of data
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC PF_WriteToIFS EXPORT;
  DCL-PI *N IND;
    pFilePath CHAR(256) CONST;
    pData CHAR(32766) CONST;
    pDataLen INT(10) CONST;
  END-PI;

  DCL-S lFD INT(10);
  DCL-S lFlags INT(10);
  DCL-S lMode UNS(10);
  DCL-S lBytesWritten INT(10);

  // Open file (create if doesn't exist, append mode)
  lFlags = O_CREAT + O_WRONLY;
  lMode = S_IRWXU;
  lFD = open(%TRIM(pFilePath): lFlags: lMode);

  IF lFD < 0;
    RETURN *OFF;
  ENDIF;

  // Write data
  lBytesWritten = write(lFD: %ADDR(pData): pDataLen);

  close(lFD);

  IF lBytesWritten < 0;
    RETURN *OFF;
  ENDIF;

  RETURN *ON;

END-PROC;

//=====================================================================
// Internal Procedure: WriteLineToFile
// Description: Write a line to an open file descriptor
// Parameters:
//   pFD - File descriptor
//   pData - Data to write
//   pDataLen - Length of data
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC WriteLineToFile;
  DCL-PI *N IND;
    pFD INT(10) CONST;
    pData CHAR(32766) CONST;
    pDataLen INT(10) CONST;
  END-PI;

  DCL-S lBytesWritten INT(10);
  DCL-S lNewline CHAR(1) INZ(x'15');  // Newline character

  // Write data
  lBytesWritten = write(pFD: %ADDR(pData): pDataLen);
  IF lBytesWritten < 0;
    RETURN *OFF;
  ENDIF;

  // Write newline
  lBytesWritten = write(pFD: %ADDR(lNewline): 1);
  IF lBytesWritten < 0;
    RETURN *OFF;
  ENDIF;

  RETURN *ON;

END-PROC;

//=====================================================================
// Alternative Implementation Using OVRDBF and Native I/O
// Description: This approach uses traditional RPG file I/O
//              Uncomment and adapt for specific file formats
//=====================================================================

// DCL-F PFFILE DISK(*EXT) USAGE(*INPUT) KEYED USROPN;
//
// DCL-PROC PF_ConvertToText_Native;
//   DCL-PI *N IND;
//     pLibrary CHAR(10) CONST;
//     pFile CHAR(10) CONST;
//     pOutputPath CHAR(256) CONST;
//     pRecordCount INT(10);
//   END-PI;
//
//   DCL-S lCommand CHAR(256);
//
//   // Override database file to point to the specified file
//   lCommand = 'OVRDBF FILE(PFFILE) TOFILE(' +
//              %TRIM(pLibrary) + '/' + %TRIM(pFile) + ')';
//   
//   // Execute override command
//   // CALL QCMDEXC with lCommand
//
//   // Open file
//   OPEN PFFILE;
//
//   // Read and process records
//   READ PFFILE;
//   DOW NOT %EOF(PFFILE);
//     // Process record
//     pRecordCount += 1;
//     READ PFFILE;
//   ENDDO;
//
//   CLOSE PFFILE;
//
//   RETURN *ON;
//
// END-PROC;