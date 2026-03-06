**FREE
//=====================================================================
// Service Program: ERRHDLR (Error Handler)
// Description: Centralized error handling with retry logic
// Created: 2026-03-06
//=====================================================================

CTL-OPT NOMAIN THREAD(*SERIALIZE);

//---------------------------------------------------------------------
// External Prototypes - Logging Service
//---------------------------------------------------------------------
DCL-PR Log_Write IND EXTPROC(*DCLCASE);
  pSeverity CHAR(10) CONST;
  pMessage CHAR(512) CONST;
END-PR;

//---------------------------------------------------------------------
// Prototypes
//---------------------------------------------------------------------
DCL-PR Err_Handle IND EXTPROC(*DCLCASE);
  pErrorCode INT(10) CONST;
  pErrorMsg CHAR(256) CONST;
  pComponent CHAR(50) CONST;
END-PR;

DCL-PR Err_Retry IND EXTPROC(*DCLCASE);
  pAttempt INT(10) CONST;
  pMaxRetries INT(10) CONST;
END-PR;

DCL-PR Err_Log EXTPROC(*DCLCASE);
  pSeverity CHAR(10) CONST;
  pComponent CHAR(50) CONST;
  pMessage CHAR(256) CONST;
  pErrorCode INT(10) CONST;
END-PR;

DCL-PR Err_GetLastError CHAR(512) EXTPROC(*DCLCASE);
END-PR;

//---------------------------------------------------------------------
// Error Code Constants
//---------------------------------------------------------------------
DCL-C ERR_SUCCESS 0;
DCL-C ERR_FILE_NOT_FOUND 1001;
DCL-C ERR_FILE_OPEN 1002;
DCL-C ERR_FILE_READ 1003;
DCL-C ERR_FILE_WRITE 1004;
DCL-C ERR_FILE_CLOSE 1005;
DCL-C ERR_INVALID_PATH 1006;
DCL-C ERR_CONFIG_LOAD 2001;
DCL-C ERR_CONFIG_INVALID 2002;
DCL-C ERR_CONFIG_MISSING 2003;
DCL-C ERR_PF_OPEN 3001;
DCL-C ERR_PF_READ 3002;
DCL-C ERR_PF_CONVERT 3003;
DCL-C ERR_QDLS_CREATE 4001;
DCL-C ERR_QDLS_UPLOAD 4002;
DCL-C ERR_QDLS_VERIFY 4003;
DCL-C ERR_COS_CONNECT 5001;
DCL-C ERR_COS_AUTH 5002;
DCL-C ERR_COS_UPLOAD 5003;
DCL-C ERR_COS_VERIFY 5004;
DCL-C ERR_NETWORK 6001;
DCL-C ERR_TIMEOUT 6002;
DCL-C ERR_MEMORY 7001;
DCL-C ERR_UNKNOWN 9999;

//---------------------------------------------------------------------
// Global Variables
//---------------------------------------------------------------------
DCL-S gLastErrorCode INT(10) INZ(0);
DCL-S gLastErrorMsg CHAR(512) INZ('');
DCL-S gLastComponent CHAR(50) INZ('');

//---------------------------------------------------------------------
// Retry Configuration
//---------------------------------------------------------------------
DCL-C RETRY_BASE_DELAY 1000;  // Base delay in milliseconds
DCL-C RETRY_MAX_DELAY 30000;  // Max delay in milliseconds

//=====================================================================
// Procedure: Err_Handle
// Description: Handle an error condition
// Parameters:
//   pErrorCode - Error code
//   pErrorMsg - Error message
//   pComponent - Component that generated the error
// Returns: *ON if error is recoverable, *OFF if fatal
//=====================================================================
DCL-PROC Err_Handle EXPORT;
  DCL-PI *N IND;
    pErrorCode INT(10) CONST;
    pErrorMsg CHAR(256) CONST;
    pComponent CHAR(50) CONST;
  END-PI;

  DCL-S lRecoverable IND;
  DCL-S lSeverity CHAR(10);

  // Store error information
  gLastErrorCode = pErrorCode;
  gLastErrorMsg = %TRIM(pComponent) + ': ' + %TRIM(pErrorMsg);
  gLastComponent = pComponent;

  // Determine if error is recoverable
  lRecoverable = IsRecoverable(pErrorCode);

  // Determine severity
  IF lRecoverable;
    lSeverity = 'WARNING';
  ELSE;
    lSeverity = 'ERROR';
  ENDIF;

  // Log the error
  Err_Log(lSeverity: pComponent: pErrorMsg: pErrorCode);

  RETURN lRecoverable;

END-PROC;

//=====================================================================
// Procedure: Err_Retry
// Description: Implement retry logic with exponential backoff
// Parameters:
//   pAttempt - Current attempt number (1-based)
//   pMaxRetries - Maximum number of retries
// Returns: *ON if should retry, *OFF if max retries reached
//=====================================================================
DCL-PROC Err_Retry EXPORT;
  DCL-PI *N IND;
    pAttempt INT(10) CONST;
    pMaxRetries INT(10) CONST;
  END-PI;

  DCL-S lDelayMs INT(10);
  DCL-S lMessage CHAR(256);

  // Check if max retries reached
  IF pAttempt > pMaxRetries;
    lMessage = 'Max retries (' + %CHAR(pMaxRetries) + ') reached';
    Log_Write('ERROR': lMessage);
    RETURN *OFF;
  ENDIF;

  // Calculate exponential backoff delay
  // Delay = base * (2 ^ (attempt - 1))
  lDelayMs = RETRY_BASE_DELAY * (%INT(%XFOOT(%ELEM(%RANGE(1:pAttempt-1)))));
  
  // Cap at maximum delay
  IF lDelayMs > RETRY_MAX_DELAY;
    lDelayMs = RETRY_MAX_DELAY;
  ENDIF;

  // Log retry attempt
  lMessage = 'Retry attempt ' + %CHAR(pAttempt) + ' of ' + 
             %CHAR(pMaxRetries) + ' after ' + %CHAR(lDelayMs) + 'ms';
  Log_Write('INFO': lMessage);

  // Sleep for calculated delay
  Sleep(lDelayMs);

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: Err_Log
// Description: Log an error with full context
// Parameters:
//   pSeverity - Log severity
//   pComponent - Component name
//   pMessage - Error message
//   pErrorCode - Error code
//=====================================================================
DCL-PROC Err_Log EXPORT;
  DCL-PI *N;
    pSeverity CHAR(10) CONST;
    pComponent CHAR(50) CONST;
    pMessage CHAR(256) CONST;
    pErrorCode INT(10) CONST;
  END-PI;

  DCL-S lLogMsg CHAR(512);

  // Build comprehensive log message
  lLogMsg = '[' + %TRIM(pComponent) + '] ' +
            'Error ' + %CHAR(pErrorCode) + ': ' +
            %TRIM(pMessage);

  // Write to log
  Log_Write(pSeverity: lLogMsg);

END-PROC;

//=====================================================================
// Procedure: Err_GetLastError
// Description: Get the last error message
// Returns: Last error message with component and code
//=====================================================================
DCL-PROC Err_GetLastError EXPORT;
  DCL-PI *N CHAR(512);
  END-PI;

  DCL-S lResult CHAR(512);

  IF gLastErrorCode = 0;
    RETURN 'No error';
  ENDIF;

  lResult = 'Error ' + %CHAR(gLastErrorCode) + ': ' + 
            %TRIM(gLastErrorMsg);

  RETURN lResult;

END-PROC;

//=====================================================================
// Internal Procedure: IsRecoverable
// Description: Determine if an error is recoverable
// Parameters:
//   pErrorCode - Error code to check
// Returns: *ON if recoverable, *OFF if fatal
//=====================================================================
DCL-PROC IsRecoverable;
  DCL-PI *N IND;
    pErrorCode INT(10) CONST;
  END-PI;

  // Recoverable errors (can retry)
  SELECT;
    WHEN pErrorCode = ERR_NETWORK;
      RETURN *ON;
    WHEN pErrorCode = ERR_TIMEOUT;
      RETURN *ON;
    WHEN pErrorCode = ERR_COS_CONNECT;
      RETURN *ON;
    WHEN pErrorCode = ERR_FILE_WRITE;
      RETURN *ON;
    WHEN pErrorCode = ERR_QDLS_UPLOAD;
      RETURN *ON;
    WHEN pErrorCode = ERR_COS_UPLOAD;
      RETURN *ON;
    OTHER;
      RETURN *OFF;
  ENDSL;

END-PROC;

//=====================================================================
// Internal Procedure: Sleep
// Description: Sleep for specified milliseconds
// Parameters:
//   pMilliseconds - Number of milliseconds to sleep
//=====================================================================
DCL-PROC Sleep;
  DCL-PI *N;
    pMilliseconds INT(10) CONST;
  END-PI;

  DCL-PR usleep INT(10) EXTPROC('usleep');
    *N UNS(10) VALUE;
  END-PR;

  DCL-S lMicroseconds UNS(10);

  // Convert milliseconds to microseconds
  lMicroseconds = pMilliseconds * 1000;

  // Call system sleep function
  usleep(lMicroseconds);

END-PROC;

//=====================================================================
// Procedure: GetErrorMessage
// Description: Get descriptive message for error code
// Parameters:
//   pErrorCode - Error code
// Returns: Descriptive error message
//=====================================================================
DCL-PROC GetErrorMessage;
  DCL-PI *N CHAR(256);
    pErrorCode INT(10) CONST;
  END-PI;

  SELECT;
    // File errors
    WHEN pErrorCode = ERR_FILE_NOT_FOUND;
      RETURN 'File not found';
    WHEN pErrorCode = ERR_FILE_OPEN;
      RETURN 'Failed to open file';
    WHEN pErrorCode = ERR_FILE_READ;
      RETURN 'Failed to read file';
    WHEN pErrorCode = ERR_FILE_WRITE;
      RETURN 'Failed to write file';
    WHEN pErrorCode = ERR_FILE_CLOSE;
      RETURN 'Failed to close file';
    WHEN pErrorCode = ERR_INVALID_PATH;
      RETURN 'Invalid file path';

    // Configuration errors
    WHEN pErrorCode = ERR_CONFIG_LOAD;
      RETURN 'Failed to load configuration';
    WHEN pErrorCode = ERR_CONFIG_INVALID;
      RETURN 'Invalid configuration';
    WHEN pErrorCode = ERR_CONFIG_MISSING;
      RETURN 'Missing required configuration';

    // Physical file errors
    WHEN pErrorCode = ERR_PF_OPEN;
      RETURN 'Failed to open physical file';
    WHEN pErrorCode = ERR_PF_READ;
      RETURN 'Failed to read physical file';
    WHEN pErrorCode = ERR_PF_CONVERT;
      RETURN 'Failed to convert physical file';

    // QDLS errors
    WHEN pErrorCode = ERR_QDLS_CREATE;
      RETURN 'Failed to create QDLS directory';
    WHEN pErrorCode = ERR_QDLS_UPLOAD;
      RETURN 'Failed to upload to QDLS';
    WHEN pErrorCode = ERR_QDLS_VERIFY;
      RETURN 'Failed to verify QDLS file';

    // COS errors
    WHEN pErrorCode = ERR_COS_CONNECT;
      RETURN 'Failed to connect to IBM COS';
    WHEN pErrorCode = ERR_COS_AUTH;
      RETURN 'Failed to authenticate with IBM COS';
    WHEN pErrorCode = ERR_COS_UPLOAD;
      RETURN 'Failed to upload to IBM COS';
    WHEN pErrorCode = ERR_COS_VERIFY;
      RETURN 'Failed to verify COS upload';

    // Network errors
    WHEN pErrorCode = ERR_NETWORK;
      RETURN 'Network error';
    WHEN pErrorCode = ERR_TIMEOUT;
      RETURN 'Operation timeout';

    // System errors
    WHEN pErrorCode = ERR_MEMORY;
      RETURN 'Memory allocation error';

    OTHER;
      RETURN 'Unknown error';
  ENDSL;

END-PROC;