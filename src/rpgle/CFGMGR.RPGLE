**FREE
//=====================================================================
// Service Program: CFGMGR (Configuration Manager)
// Description: Manages application configuration from INI file
// Created: 2026-03-06
//=====================================================================

CTL-OPT NOMAIN THREAD(*SERIALIZE);

//---------------------------------------------------------------------
// Prototypes
//---------------------------------------------------------------------
DCL-PR Cfg_Load IND EXTPROC(*DCLCASE);
  pConfigPath CHAR(256) CONST;
END-PR;

DCL-PR Cfg_Get CHAR(256) EXTPROC(*DCLCASE);
  pSection CHAR(50) CONST;
  pKey CHAR(50) CONST;
END-PR;

DCL-PR Cfg_GetSecure CHAR(256) EXTPROC(*DCLCASE);
  pSection CHAR(50) CONST;
  pKey CHAR(50) CONST;
END-PR;

DCL-PR Cfg_Validate IND EXTPROC(*DCLCASE);
END-PR;

//---------------------------------------------------------------------
// Configuration Storage Structure
//---------------------------------------------------------------------
DCL-DS ConfigEntry_t QUALIFIED TEMPLATE;
  Section CHAR(50);
  Key CHAR(50);
  Value CHAR(256);
END-DS;

DCL-S gConfigEntries LIKEDS(ConfigEntry_t) DIM(100);
DCL-S gConfigCount INT(10) INZ(0);
DCL-S gConfigLoaded IND INZ(*OFF);

//---------------------------------------------------------------------
// IFS File APIs
//---------------------------------------------------------------------
DCL-PR open INT(10) EXTPROC('open');
  *N POINTER VALUE OPTIONS(*STRING);
  *N INT(10) VALUE;
  *N UNS(10) VALUE OPTIONS(*NOPASS);
END-PR;

DCL-PR read INT(10) EXTPROC('read');
  *N INT(10) VALUE;
  *N POINTER VALUE;
  *N UNS(10) VALUE;
END-PR;

DCL-PR close INT(10) EXTPROC('close');
  *N INT(10) VALUE;
END-PR;

DCL-C O_RDONLY 1;

//=====================================================================
// Procedure: Cfg_Load
// Description: Load configuration from INI file
// Parameters:
//   pConfigPath - Full IFS path to configuration file
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC Cfg_Load EXPORT;
  DCL-PI *N IND;
    pConfigPath CHAR(256) CONST;
  END-PI;

  DCL-S lFD INT(10);
  DCL-S lBuffer CHAR(32768);
  DCL-S lBytesRead INT(10);
  DCL-S lCurrentSection CHAR(50);
  DCL-S lLine CHAR(256);
  DCL-S lPos INT(10);
  DCL-S lLineStart INT(10);
  DCL-S lLineEnd INT(10);

  // Reset configuration
  gConfigCount = 0;
  gConfigLoaded = *OFF;

  // Open configuration file
  lFD = open(%TRIM(pConfigPath): O_RDONLY);
  IF lFD < 0;
    RETURN *OFF;
  ENDIF;

  // Read entire file into buffer
  lBytesRead = read(lFD: %ADDR(lBuffer): %SIZE(lBuffer));
  close(lFD);

  IF lBytesRead <= 0;
    RETURN *OFF;
  ENDIF;

  // Parse configuration line by line
  lLineStart = 1;
  lCurrentSection = '';

  DOW lLineStart <= lBytesRead;
    // Find end of line
    lLineEnd = %SCAN(x'15': lBuffer: lLineStart);  // x'15' = newline
    IF lLineEnd = 0;
      lLineEnd = %SCAN(x'25': lBuffer: lLineStart);  // x'25' = LF
    ENDIF;
    IF lLineEnd = 0;
      lLineEnd = lBytesRead + 1;
    ENDIF;

    // Extract line
    lLine = %SUBST(lBuffer: lLineStart: lLineEnd - lLineStart);
    lLine = %TRIM(lLine);

    // Process line
    IF %LEN(lLine) > 0 AND %SUBST(lLine: 1: 1) <> ';' AND
       %SUBST(lLine: 1: 1) <> '#';
      
      // Check for section header [Section]
      IF %SUBST(lLine: 1: 1) = '[';
        lPos = %SCAN(']': lLine);
        IF lPos > 0;
          lCurrentSection = %SUBST(lLine: 2: lPos - 2);
        ENDIF;
      ELSE;
        // Parse key=value
        lPos = %SCAN('=': lLine);
        IF lPos > 0 AND lCurrentSection <> '';
          IF gConfigCount < %ELEM(gConfigEntries);
            gConfigCount += 1;
            gConfigEntries(gConfigCount).Section = lCurrentSection;
            gConfigEntries(gConfigCount).Key = 
              %TRIM(%SUBST(lLine: 1: lPos - 1));
            gConfigEntries(gConfigCount).Value = 
              %TRIM(%SUBST(lLine: lPos + 1));
          ENDIF;
        ENDIF;
      ENDIF;
    ENDIF;

    lLineStart = lLineEnd + 1;
  ENDDO;

  gConfigLoaded = *ON;
  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: Cfg_Get
// Description: Get configuration value
// Parameters:
//   pSection - Configuration section name
//   pKey - Configuration key name
// Returns: Configuration value or blank if not found
//=====================================================================
DCL-PROC Cfg_Get EXPORT;
  DCL-PI *N CHAR(256);
    pSection CHAR(50) CONST;
    pKey CHAR(50) CONST;
  END-PI;

  DCL-S lIdx INT(10);

  IF NOT gConfigLoaded;
    RETURN '';
  ENDIF;

  // Search for matching section and key
  FOR lIdx = 1 TO gConfigCount;
    IF %TRIM(gConfigEntries(lIdx).Section) = %TRIM(pSection) AND
       %TRIM(gConfigEntries(lIdx).Key) = %TRIM(pKey);
      RETURN gConfigEntries(lIdx).Value;
    ENDIF;
  ENDFOR;

  RETURN '';

END-PROC;

//=====================================================================
// Procedure: Cfg_GetSecure
// Description: Get secure configuration value (e.g., passwords)
//              In production, this would decrypt or retrieve from
//              secure storage. For now, returns plain value.
// Parameters:
//   pSection - Configuration section name
//   pKey - Configuration key name
// Returns: Configuration value or blank if not found
//=====================================================================
DCL-PROC Cfg_GetSecure EXPORT;
  DCL-PI *N CHAR(256);
    pSection CHAR(50) CONST;
    pKey CHAR(50) CONST;
  END-PI;

  // TODO: In production, implement secure credential retrieval
  // Options:
  // 1. Use IBM i password special value encryption
  // 2. Retrieve from IBM i validation list
  // 3. Use external key management system
  // 4. Decrypt using system API

  // For now, return plain value (NOT SECURE - FOR DEVELOPMENT ONLY)
  RETURN Cfg_Get(pSection: pKey);

END-PROC;

//=====================================================================
// Procedure: Cfg_Validate
// Description: Validate that all required configuration is present
// Returns: *ON if valid, *OFF if missing required config
//=====================================================================
DCL-PROC Cfg_Validate EXPORT;
  DCL-PI *N IND;
  END-PI;

  DCL-S lValue CHAR(256);

  IF NOT gConfigLoaded;
    RETURN *OFF;
  ENDIF;

  // Validate required IFS paths
  lValue = Cfg_Get('Paths': 'IFSTempPath');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  lValue = Cfg_Get('Paths': 'IFSArchivePath');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  lValue = Cfg_Get('Paths': 'LogPath');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  // Validate QDLS configuration
  lValue = Cfg_Get('QDLS': 'BasePath');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  // Validate IBM COS configuration
  lValue = Cfg_Get('COS': 'Endpoint');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  lValue = Cfg_Get('COS': 'Bucket');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  lValue = Cfg_Get('COS': 'AccessKeyId');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  lValue = Cfg_GetSecure('COS': 'SecretAccessKey');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  lValue = Cfg_Get('COS': 'Region');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  // Validate logging configuration
  lValue = Cfg_Get('Logging': 'Level');
  IF %TRIM(lValue) = '';
    RETURN *OFF;
  ENDIF;

  // All required configuration present
  RETURN *ON;

END-PROC;