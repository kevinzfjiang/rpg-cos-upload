**FREE
//=====================================================================
// Service Program: LOGSVC (Logging Service)
// Description: Centralized logging service for all program components
// Created: 2026-03-06
//=====================================================================

CTL-OPT NOMAIN THREAD(*SERIALIZE);

//---------------------------------------------------------------------
// Prototypes
//---------------------------------------------------------------------
DCL-PR Log_Init IND EXTPROC(*DCLCASE);
  pLogPath CHAR(256) CONST;
  pLogLevel CHAR(10) CONST;
END-PR;

DCL-PR Log_Write IND EXTPROC(*DCLCASE);
  pSeverity CHAR(10) CONST;
  pMessage CHAR(512) CONST;
END-PR;

DCL-PR Log_Close IND EXTPROC(*DCLCASE);
END-PR;

DCL-PR Log_SetLevel IND EXTPROC(*DCLCASE);
  pLogLevel CHAR(10) CONST;
END-PR;

//---------------------------------------------------------------------
// Global Variables
//---------------------------------------------------------------------
DCL-S gLogPath CHAR(256);
DCL-S gLogLevel CHAR(10);
DCL-S gLogFD INT(10);
DCL-S gLogOpen IND INZ(*OFF);

// Log Levels (numeric for comparison)
DCL-C LOG_DEBUG 10;
DCL-C LOG_INFO 20;
DCL-C LOG_WARNING 30;
DCL-C LOG_ERROR 40;
DCL-C LOG_CRITICAL 50;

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

// Open flags
DCL-C O_CREAT 8;
DCL-C O_WRONLY 2;
DCL-C O_APPEND 256;
DCL-C S_IRWXU 448;

//=====================================================================
// Procedure: Log_Init
// Description: Initialize logging service
// Parameters:
//   pLogPath - Full IFS path to log file
//   pLogLevel - Log level (DEBUG, INFO, WARNING, ERROR, CRITICAL)
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC Log_Init EXPORT;
  DCL-PI *N IND;
    pLogPath CHAR(256) CONST;
    pLogLevel CHAR(10) CONST;
  END-PI;

  DCL-S lFlags INT(10);
  DCL-S lMode UNS(10);

  // Close existing log if open
  IF gLogOpen;
    Log_Close();
  ENDIF;

  // Store log path and level
  gLogPath = %TRIM(pLogPath);
  gLogLevel = %TRIM(pLogLevel);

  // Open log file (create if doesn't exist, append mode)
  lFlags = O_CREAT + O_WRONLY + O_APPEND;
  lMode = S_IRWXU;
  gLogFD = open(%TRIM(gLogPath): lFlags: lMode);

  IF gLogFD < 0;
    RETURN *OFF;
  ENDIF;

  gLogOpen = *ON;

  // Write initialization message
  Log_Write('INFO': 'Logging service initialized - Level: ' + 
            %TRIM(gLogLevel));

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: Log_Write
// Description: Write a log entry
// Parameters:
//   pSeverity - Log severity (DEBUG, INFO, WARNING, ERROR, CRITICAL)
//   pMessage - Log message (up to 512 characters)
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC Log_Write EXPORT;
  DCL-PI *N IND;
    pSeverity CHAR(10) CONST;
    pMessage CHAR(512) CONST;
  END-PI;

  DCL-S lLogEntry CHAR(1024);
  DCL-S lTimestamp CHAR(26);
  DCL-S lSeverityNum INT(10);
  DCL-S lLevelNum INT(10);
  DCL-S lBytesWritten INT(10);

  // Check if log is open
  IF NOT gLogOpen;
    RETURN *OFF;
  ENDIF;

  // Get severity level
  lSeverityNum = GetSeverityLevel(%TRIM(pSeverity));
  lLevelNum = GetSeverityLevel(%TRIM(gLogLevel));

  // Only log if severity meets or exceeds configured level
  IF lSeverityNum < lLevelNum;
    RETURN *ON;  // Not an error, just filtered out
  ENDIF;

  // Build log entry with timestamp
  lTimestamp = %CHAR(%TIMESTAMP());
  lLogEntry = %TRIM(lTimestamp) + ' [' + %TRIM(pSeverity) + '] ' +
              %TRIM(pMessage) + x'15';  // x'15' = newline

  // Write to log file
  lBytesWritten = write(gLogFD: %ADDR(lLogEntry): %LEN(%TRIM(lLogEntry)));

  IF lBytesWritten < 0;
    RETURN *OFF;
  ENDIF;

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: Log_Close
// Description: Close the log file
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC Log_Close EXPORT;
  DCL-PI *N IND;
  END-PI;

  DCL-S lRC INT(10);

  IF NOT gLogOpen;
    RETURN *ON;
  ENDIF;

  // Write closing message
  Log_Write('INFO': 'Logging service closing');

  // Close file
  lRC = close(gLogFD);
  gLogOpen = *OFF;

  IF lRC < 0;
    RETURN *OFF;
  ENDIF;

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: Log_SetLevel
// Description: Change the logging level dynamically
// Parameters:
//   pLogLevel - New log level (DEBUG, INFO, WARNING, ERROR, CRITICAL)
// Returns: *ON if successful, *OFF if invalid level
//=====================================================================
DCL-PROC Log_SetLevel EXPORT;
  DCL-PI *N IND;
    pLogLevel CHAR(10) CONST;
  END-PI;

  DCL-S lOldLevel CHAR(10);

  // Validate level
  IF GetSeverityLevel(%TRIM(pLogLevel)) = 0;
    RETURN *OFF;
  ENDIF;

  lOldLevel = gLogLevel;
  gLogLevel = %TRIM(pLogLevel);

  Log_Write('INFO': 'Log level changed from ' + %TRIM(lOldLevel) +
            ' to ' + %TRIM(gLogLevel));

  RETURN *ON;

END-PROC;

//=====================================================================
// Internal Procedure: GetSeverityLevel
// Description: Convert severity string to numeric level
// Parameters:
//   pSeverity - Severity string
// Returns: Numeric level (0 if invalid)
//=====================================================================
DCL-PROC GetSeverityLevel;
  DCL-PI *N INT(10);
    pSeverity CHAR(10) CONST;
  END-PI;

  SELECT;
    WHEN %TRIM(pSeverity) = 'DEBUG';
      RETURN LOG_DEBUG;
    WHEN %TRIM(pSeverity) = 'INFO';
      RETURN LOG_INFO;
    WHEN %TRIM(pSeverity) = 'WARNING';
      RETURN LOG_WARNING;
    WHEN %TRIM(pSeverity) = 'ERROR';
      RETURN LOG_ERROR;
    WHEN %TRIM(pSeverity) = 'CRITICAL';
      RETURN LOG_CRITICAL;
    OTHER;
      RETURN 0;
  ENDSL;

END-PROC;