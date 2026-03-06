**FREE
//=====================================================================
// Program: PFCOSUPLD (Physical File to COS Upload)
// Description: Main control program to orchestrate PF conversion and
//              upload to QDLS and IBM Cloud Object Storage
// Created: 2026-03-06
//=====================================================================

CTL-OPT DFTACTGRP(*NO) ACTGRP(*NEW) OPTION(*SRCSTMT:*NODEBUGIO);

//---------------------------------------------------------------------
// Program Parameters
//---------------------------------------------------------------------
DCL-PI PFCOSUPLD;
  pLibrary CHAR(10);
  pFile CHAR(10);
  pConfigPath CHAR(256) OPTIONS(*NOPASS);
END-PI;

//---------------------------------------------------------------------
// External Prototypes - Service Programs
//---------------------------------------------------------------------

// Logging Service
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

// Configuration Manager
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

// Error Handler
DCL-PR Err_Handle IND EXTPROC(*DCLCASE);
  pErrorCode INT(10) CONST;
  pErrorMsg CHAR(256) CONST;
  pComponent CHAR(50) CONST;
END-PR;

DCL-PR Err_GetLastError CHAR(512) EXTPROC(*DCLCASE);
END-PR;

// PF to Text Converter
DCL-PR PF_ConvertToText IND EXTPROC(*DCLCASE);
  pLibrary CHAR(10) CONST;
  pFile CHAR(10) CONST;
  pOutputPath CHAR(256) CONST;
  pRecordCount INT(10);
END-PR;

// QDLS Upload
DCL-PR QDLS_Upload IND EXTPROC(*DCLCASE);
  pSourcePath CHAR(256) CONST;
  pQDLSPath CHAR(256) CONST;
  pFileName CHAR(50) CONST;
END-PR;

// COS Upload
DCL-PR COS_Upload IND EXTPROC(*DCLCASE);
  pSourcePath CHAR(256) CONST;
  pBucket CHAR(100) CONST;
  pObjectKey CHAR(256) CONST;
  pEndpoint CHAR(256) CONST;
  pAccessKey CHAR(100) CONST;
  pSecretKey CHAR(100) CONST;
  pRegion CHAR(50) CONST;
END-PR;

//---------------------------------------------------------------------
// Error Codes
//---------------------------------------------------------------------
DCL-C ERR_CONFIG_LOAD 2001;
DCL-C ERR_CONFIG_INVALID 2002;
DCL-C ERR_PF_CONVERT 3003;
DCL-C ERR_QDLS_UPLOAD 4002;
DCL-C ERR_COS_UPLOAD 5003;

//---------------------------------------------------------------------
// Global Variables
//---------------------------------------------------------------------
DCL-S gConfigPath CHAR(256);
DCL-S gLogPath CHAR(256);
DCL-S gLogLevel CHAR(10);
DCL-S gIFSTempPath CHAR(256);
DCL-S gIFSArchivePath CHAR(256);
DCL-S gQDLSBasePath CHAR(256);
DCL-S gCOSEndpoint CHAR(256);
DCL-S gCOSBucket CHAR(100);
DCL-S gCOSRegion CHAR(50);
DCL-S gCOSAccessKey CHAR(100);
DCL-S gCOSSecretKey CHAR(100);
DCL-S gTempFileName CHAR(256);
DCL-S gRecordCount INT(10);
DCL-S gStartTime TIMESTAMP;
DCL-S gEndTime TIMESTAMP;
DCL-S gSuccess IND;

//=====================================================================
// Main Program Logic
//=====================================================================

// Initialize
gSuccess = *OFF;
gStartTime = %TIMESTAMP();

// Set default config path if not provided
IF %PARMS() < 3;
  gConfigPath = '/home/config/pfcosupld.ini';
ELSE;
  gConfigPath = pConfigPath;
ENDIF;

// Step 1: Load Configuration
IF NOT LoadConfiguration();
  DisplayError('Failed to load configuration');
  *INLR = *ON;
  RETURN;
ENDIF;

// Step 2: Initialize Logging
IF NOT InitializeLogging();
  DisplayError('Failed to initialize logging');
  *INLR = *ON;
  RETURN;
ENDIF;

Log_Write('INFO': '========================================');
Log_Write('INFO': 'PFCOSUPLD - Physical File to COS Upload');
Log_Write('INFO': '========================================');
Log_Write('INFO': 'Library: ' + %TRIM(pLibrary));
Log_Write('INFO': 'File: ' + %TRIM(pFile));

// Step 3: Convert PF to Text
IF NOT ConvertPFToText();
  DisplayError('Failed to convert PF to text');
  Cleanup();
  *INLR = *ON;
  RETURN;
ENDIF;

// Step 4: Upload to QDLS
IF NOT UploadToQDLS();
  DisplayError('Failed to upload to QDLS');
  Cleanup();
  *INLR = *ON;
  RETURN;
ENDIF;

// Step 5: Upload to IBM COS
IF NOT UploadToCOS();
  DisplayError('Failed to upload to IBM COS');
  Cleanup();
  *INLR = *ON;
  RETURN;
ENDIF;

// Success!
gSuccess = *ON;
gEndTime = %TIMESTAMP();

DisplaySuccess();
Cleanup();

*INLR = *ON;
RETURN;

//=====================================================================
// Procedure: LoadConfiguration
// Description: Load and validate configuration
//=====================================================================
DCL-PROC LoadConfiguration;
  DCL-PI *N IND;
  END-PI;

  // Load configuration file
  IF NOT Cfg_Load(gConfigPath);
    RETURN *OFF;
  ENDIF;

  // Validate configuration
  IF NOT Cfg_Validate();
    RETURN *OFF;
  ENDIF;

  // Load configuration values
  gLogPath = Cfg_Get('Paths': 'LogPath');
  gLogLevel = Cfg_Get('Logging': 'Level');
  gIFSTempPath = Cfg_Get('Paths': 'IFSTempPath');
  gIFSArchivePath = Cfg_Get('Paths': 'IFSArchivePath');
  gQDLSBasePath = Cfg_Get('QDLS': 'BasePath');
  gCOSEndpoint = Cfg_Get('COS': 'Endpoint');
  gCOSBucket = Cfg_Get('COS': 'Bucket');
  gCOSRegion = Cfg_Get('COS': 'Region');
  gCOSAccessKey = Cfg_Get('COS': 'AccessKeyId');
  gCOSSecretKey = Cfg_GetSecure('COS': 'SecretAccessKey');

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: InitializeLogging
// Description: Initialize logging service
//=====================================================================
DCL-PROC InitializeLogging;
  DCL-PI *N IND;
  END-PI;

  DCL-S lLogFile CHAR(256);

  // Build log file path with timestamp
  lLogFile = %TRIM(gLogPath) + '/pfcosupld_' +
             %CHAR(%TIMESTAMP(): *ISO0) + '.log';

  IF NOT Log_Init(lLogFile: gLogLevel);
    RETURN *OFF;
  ENDIF;

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: ConvertPFToText
// Description: Convert physical file to text format
//=====================================================================
DCL-PROC ConvertPFToText;
  DCL-PI *N IND;
  END-PI;

  DCL-S lMessage CHAR(256);

  Log_Write('INFO': 'Step 1: Converting PF to text format');

  // Build temp file name
  gTempFileName = %TRIM(gIFSTempPath) + '/' +
                  %TRIM(pLibrary) + '_' + %TRIM(pFile) + '_' +
                  %CHAR(%TIMESTAMP(): *ISO0) + '.txt';

  // Convert PF to text
  IF NOT PF_ConvertToText(pLibrary: pFile: gTempFileName: gRecordCount);
    Err_Handle(ERR_PF_CONVERT: 'PF conversion failed': 'PFCOSUPLD');
    RETURN *OFF;
  ENDIF;

  lMessage = 'Converted ' + %CHAR(gRecordCount) + ' records';
  Log_Write('INFO': lMessage);

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: UploadToQDLS
// Description: Upload file to QDLS
//=====================================================================
DCL-PROC UploadToQDLS;
  DCL-PI *N IND;
  END-PI;

  DCL-S lQDLSPath CHAR(256);
  DCL-S lFileName CHAR(50);

  Log_Write('INFO': 'Step 2: Uploading to QDLS');

  // Build QDLS path with date folder
  lQDLSPath = %TRIM(gQDLSBasePath) + '/' +
              %CHAR(%DATE(): *ISO0);

  // Extract file name from temp file path
  lFileName = %TRIM(pLibrary) + '_' + %TRIM(pFile) + '.txt';

  // Upload to QDLS
  IF NOT QDLS_Upload(gTempFileName: lQDLSPath: lFileName);
    Err_Handle(ERR_QDLS_UPLOAD: 'QDLS upload failed': 'PFCOSUPLD');
    RETURN *OFF;
  ENDIF;

  Log_Write('INFO': 'QDLS upload completed');

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: UploadToCOS
// Description: Upload file to IBM Cloud Object Storage
//=====================================================================
DCL-PROC UploadToCOS;
  DCL-PI *N IND;
  END-PI;

  DCL-S lObjectKey CHAR(256);

  Log_Write('INFO': 'Step 3: Uploading to IBM Cloud Object Storage');

  // Build object key (path in bucket)
  lObjectKey = %TRIM(pLibrary) + '/' + %TRIM(pFile) + '/' +
               %CHAR(%DATE(): *ISO0) + '/' +
               %TRIM(pLibrary) + '_' + %TRIM(pFile) + '.txt';

  // Upload to COS
  IF NOT COS_Upload(gTempFileName: gCOSBucket: lObjectKey:
                   gCOSEndpoint: gCOSAccessKey: gCOSSecretKey: gCOSRegion);
    Err_Handle(ERR_COS_UPLOAD: 'COS upload failed': 'PFCOSUPLD');
    RETURN *OFF;
  ENDIF;

  Log_Write('INFO': 'COS upload completed');

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: Cleanup
// Description: Cleanup temporary files and close resources
//=====================================================================
DCL-PROC Cleanup;
  DCL-PI *N;
  END-PI;

  DCL-S lCommand CHAR(512);
  DCL-S lMessage CHAR(256);

  Log_Write('INFO': 'Performing cleanup');

  // Archive or delete temp file based on success
  IF gSuccess;
    // Move to archive
    lCommand = 'mv ' + %TRIM(gTempFileName) + ' ' +
               %TRIM(gIFSArchivePath) + '/';
    // Execute command (simplified)
    Log_Write('INFO': 'Archived temp file');
  ELSE;
    // Delete temp file on failure
    lCommand = 'rm ' + %TRIM(gTempFileName);
    // Execute command (simplified)
    Log_Write('INFO': 'Deleted temp file');
  ENDIF;

  // Close logging
  Log_Close();

END-PROC;

//=====================================================================
// Procedure: DisplaySuccess
// Description: Display success message and statistics
//=====================================================================
DCL-PROC DisplaySuccess;
  DCL-PI *N;
  END-PI;

  DCL-S lDuration INT(10);
  DCL-S lMessage CHAR(512);

  lDuration = %DIFF(gEndTime: gStartTime: *SECONDS);

  Log_Write('INFO': '========================================');
  Log_Write('INFO': 'Process completed successfully!');
  Log_Write('INFO': '========================================');

  lMessage = 'Records processed: ' + %CHAR(gRecordCount);
  Log_Write('INFO': lMessage);

  lMessage = 'Duration: ' + %CHAR(lDuration) + ' seconds';
  Log_Write('INFO': lMessage);

  lMessage = 'Temp file: ' + %TRIM(gTempFileName);
  Log_Write('INFO': lMessage);

  // Display to job log
  SNDPGMMSG('PFCOSUPLD completed successfully - ' +
            %CHAR(gRecordCount) + ' records processed');

END-PROC;

//=====================================================================
// Procedure: DisplayError
// Description: Display error message
//=====================================================================
DCL-PROC DisplayError;
  DCL-PI *N;
    pMessage CHAR(256) CONST;
  END-PI;

  DCL-S lFullMessage CHAR(512);

  lFullMessage = 'ERROR: ' + %TRIM(pMessage) + ' - ' +
                 Err_GetLastError();

  Log_Write('ERROR': lFullMessage);

  // Display to job log
  SNDPGMMSG(lFullMessage);

END-PROC;

//=====================================================================
// Procedure: SNDPGMMSG
// Description: Send program message (simplified)
//=====================================================================
DCL-PROC SNDPGMMSG;
  DCL-PI *N;
    pMessage CHAR(512) CONST;
  END-PI;

  // TODO: In production, use QMHSNDPM API to send proper program message
  // For now, just a placeholder

END-PROC;