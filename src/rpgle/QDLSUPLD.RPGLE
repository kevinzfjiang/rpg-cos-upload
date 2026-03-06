**FREE
//=====================================================================
// Service Program: QDLSUPLD (QDLS Upload)
// Description: Upload files to QDLS (Shared Folders)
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

DCL-PR Err_Retry IND EXTPROC(*DCLCASE);
  pAttempt INT(10) CONST;
  pMaxRetries INT(10) CONST;
END-PR;

//---------------------------------------------------------------------
// Prototypes
//---------------------------------------------------------------------
DCL-PR QDLS_Upload IND EXTPROC(*DCLCASE);
  pSourcePath CHAR(256) CONST;
  pQDLSPath CHAR(256) CONST;
  pFileName CHAR(50) CONST;
END-PR;

DCL-PR QDLS_CreatePath IND EXTPROC(*DCLCASE);
  pQDLSPath CHAR(256) CONST;
END-PR;

DCL-PR QDLS_Verify IND EXTPROC(*DCLCASE);
  pQDLSPath CHAR(256) CONST;
  pFileName CHAR(50) CONST;
  pFileSize INT(10);
END-PR;

DCL-PR QDLS_Archive IND EXTPROC(*DCLCASE);
  pQDLSPath CHAR(256) CONST;
  pFileName CHAR(50) CONST;
  pArchivePath CHAR(256) CONST;
END-PR;

//---------------------------------------------------------------------
// Error Codes
//---------------------------------------------------------------------
DCL-C ERR_QDLS_CREATE 4001;
DCL-C ERR_QDLS_UPLOAD 4002;
DCL-C ERR_QDLS_VERIFY 4003;

//---------------------------------------------------------------------
// System Command APIs
//---------------------------------------------------------------------
DCL-PR QCMDEXC EXTPGM('QCMDEXC');
  *N CHAR(512) CONST;
  *N PACKED(15:5) CONST;
END-PR;

//---------------------------------------------------------------------
// IFS APIs
//---------------------------------------------------------------------
DCL-PR stat INT(10) EXTPROC('stat');
  *N POINTER VALUE OPTIONS(*STRING);
  *N POINTER VALUE;
END-PR;

DCL-PR access INT(10) EXTPROC('access');
  *N POINTER VALUE OPTIONS(*STRING);
  *N INT(10) VALUE;
END-PR;

DCL-C F_OK 0;  // File exists

// stat structure (simplified)
DCL-DS stat_t QUALIFIED;
  st_mode UNS(10);
  st_ino UNS(10);
  st_nlink UNS(10);
  st_pad1 UNS(5);
  st_uid UNS(10);
  st_gid UNS(10);
  st_size INT(10);
  st_atime INT(10);
  st_mtime INT(10);
  st_ctime INT(10);
END-DS;

//=====================================================================
// Procedure: QDLS_Upload
// Description: Upload file to QDLS
// Parameters:
//   pSourcePath - Source IFS file path
//   pQDLSPath - Target QDLS path (e.g., /QDLS/FOLDER1/FOLDER2)
//   pFileName - Target file name
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC QDLS_Upload EXPORT;
  DCL-PI *N IND;
    pSourcePath CHAR(256) CONST;
    pQDLSPath CHAR(256) CONST;
    pFileName CHAR(50) CONST;
  END-PI;

  DCL-S lCommand CHAR(512);
  DCL-S lTargetPath CHAR(256);
  DCL-S lAttempt INT(10);
  DCL-S lMaxRetries INT(10) INZ(3);
  DCL-S lSuccess IND;
  DCL-S lMessage CHAR(256);

  lMessage = 'Uploading to QDLS: ' + %TRIM(pSourcePath) + ' -> ' +
             %TRIM(pQDLSPath) + '/' + %TRIM(pFileName);
  Log_Write('INFO': lMessage);

  // Ensure QDLS path exists
  IF NOT QDLS_CreatePath(pQDLSPath);
    Err_Handle(ERR_QDLS_CREATE: 'Failed to create QDLS path': 'QDLSUPLD');
    RETURN *OFF;
  ENDIF;

  // Build target path
  lTargetPath = %TRIM(pQDLSPath) + '/' + %TRIM(pFileName);

  // Retry loop for upload
  FOR lAttempt = 1 TO lMaxRetries;
    lSuccess = CopyToQDLS(pSourcePath: lTargetPath);

    IF lSuccess;
      // Verify upload
      IF QDLS_Verify(pQDLSPath: pFileName: 0);
        Log_Write('INFO': 'QDLS upload successful');
        RETURN *ON;
      ENDIF;
    ENDIF;

    // Retry if not last attempt
    IF lAttempt < lMaxRetries;
      Err_Retry(lAttempt: lMaxRetries);
    ENDIF;
  ENDFOR;

  Err_Handle(ERR_QDLS_UPLOAD: 'Failed after retries': 'QDLSUPLD');
  RETURN *OFF;

END-PROC;

//=====================================================================
// Procedure: QDLS_CreatePath
// Description: Create QDLS directory path if it doesn't exist
// Parameters:
//   pQDLSPath - QDLS path to create
// Returns: *ON if successful or already exists, *OFF if failed
//=====================================================================
DCL-PROC QDLS_CreatePath EXPORT;
  DCL-PI *N IND;
    pQDLSPath CHAR(256) CONST;
  END-PI;

  DCL-S lCommand CHAR(512);
  DCL-S lPath CHAR(256);
  DCL-S lPathPart CHAR(50);
  DCL-S lCurrentPath CHAR(256);
  DCL-S lPos INT(10);
  DCL-S lStart INT(10);

  lPath = %TRIM(pQDLSPath);

  // Check if path already exists
  IF access(%TRIM(lPath): F_OK) = 0;
    RETURN *ON;
  ENDIF;

  // Build path incrementally
  // QDLS paths are like: /QDLS/FOLDER1/FOLDER2
  lCurrentPath = '/QDLS';
  lStart = 7;  // Start after '/QDLS/'

  DOW lStart <= %LEN(lPath);
    lPos = %SCAN('/': lPath: lStart);
    IF lPos = 0;
      lPos = %LEN(lPath) + 1;
    ENDIF;

    IF lPos > lStart;
      lPathPart = %SUBST(lPath: lStart: lPos - lStart);
      lCurrentPath = %TRIM(lCurrentPath) + '/' + %TRIM(lPathPart);

      // Create folder if it doesn't exist
      IF access(%TRIM(lCurrentPath): F_OK) <> 0;
        IF NOT CreateQDLSFolder(lCurrentPath);
          RETURN *OFF;
        ENDIF;
      ENDIF;
    ENDIF;

    lStart = lPos + 1;
  ENDDO;

  RETURN *ON;

END-PROC;

//=====================================================================
// Procedure: QDLS_Verify
// Description: Verify that file exists in QDLS
// Parameters:
//   pQDLSPath - QDLS path
//   pFileName - File name
//   pFileSize - Returns file size (0 if not checking size)
// Returns: *ON if file exists, *OFF if not found
//=====================================================================
DCL-PROC QDLS_Verify EXPORT;
  DCL-PI *N IND;
    pQDLSPath CHAR(256) CONST;
    pFileName CHAR(50) CONST;
    pFileSize INT(10);
  END-PI;

  DCL-S lFullPath CHAR(256);
  DCL-S lStatBuf LIKEDS(stat_t);
  DCL-S lRC INT(10);

  pFileSize = 0;

  // Build full path
  lFullPath = %TRIM(pQDLSPath) + '/' + %TRIM(pFileName);

  // Check if file exists
  lRC = stat(%TRIM(lFullPath): %ADDR(lStatBuf));

  IF lRC = 0;
    pFileSize = lStatBuf.st_size;
    RETURN *ON;
  ENDIF;

  RETURN *OFF;

END-PROC;

//=====================================================================
// Procedure: QDLS_Archive
// Description: Archive (move) file from QDLS to archive location
// Parameters:
//   pQDLSPath - Source QDLS path
//   pFileName - File name
//   pArchivePath - Archive destination path
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC QDLS_Archive EXPORT;
  DCL-PI *N IND;
    pQDLSPath CHAR(256) CONST;
    pFileName CHAR(50) CONST;
    pArchivePath CHAR(256) CONST;
  END-PI;

  DCL-S lCommand CHAR(512);
  DCL-S lSourcePath CHAR(256);
  DCL-S lTargetPath CHAR(256);
  DCL-S lMessage CHAR(256);

  // Build paths
  lSourcePath = %TRIM(pQDLSPath) + '/' + %TRIM(pFileName);
  lTargetPath = %TRIM(pArchivePath) + '/' + %TRIM(pFileName);

  lMessage = 'Archiving QDLS file: ' + %TRIM(lSourcePath) + ' -> ' +
             %TRIM(lTargetPath);
  Log_Write('INFO': lMessage);

  // Use CPY command to copy, then delete original
  lCommand = 'CPY OBJ(''' + %TRIM(lSourcePath) + ''') ' +
             'TOOBJ(''' + %TRIM(lTargetPath) + ''') REPLACE(*YES)';

  MONITOR;
    QCMDEXC(lCommand: %LEN(%TRIM(lCommand)));
  ON-ERROR;
    Err_Handle(ERR_QDLS_UPLOAD: 'Archive copy failed': 'QDLSUPLD');
    RETURN *OFF;
  ENDMON;

  // Delete original
  lCommand = 'RMVDOC DOC(''' + %TRIM(lSourcePath) + ''')';

  MONITOR;
    QCMDEXC(lCommand: %LEN(%TRIM(lCommand)));
  ON-ERROR;
    Log_Write('WARNING': 'Failed to delete original after archive');
  ENDMON;

  RETURN *ON;

END-PROC;

//=====================================================================
// Internal Procedure: CopyToQDLS
// Description: Copy file to QDLS using system command
// Parameters:
//   pSourcePath - Source IFS path
//   pTargetPath - Target QDLS path
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC CopyToQDLS;
  DCL-PI *N IND;
    pSourcePath CHAR(256) CONST;
    pTargetPath CHAR(256) CONST;
  END-PI;

  DCL-S lCommand CHAR(512);

  // Use CPYTOFLR (Copy To Folder) command
  // Alternative: Use CPY command with IFS paths
  lCommand = 'CPY OBJ(''' + %TRIM(pSourcePath) + ''') ' +
             'TOOBJ(''' + %TRIM(pTargetPath) + ''') REPLACE(*YES)';

  MONITOR;
    QCMDEXC(lCommand: %LEN(%TRIM(lCommand)));
    RETURN *ON;
  ON-ERROR;
    RETURN *OFF;
  ENDMON;

END-PROC;

//=====================================================================
// Internal Procedure: CreateQDLSFolder
// Description: Create a QDLS folder
// Parameters:
//   pFolderPath - Full QDLS folder path
// Returns: *ON if successful, *OFF if failed
//=====================================================================
DCL-PROC CreateQDLSFolder;
  DCL-PI *N IND;
    pFolderPath CHAR(256) CONST;
  END-PI;

  DCL-S lCommand CHAR(512);
  DCL-S lFolderName CHAR(50);
  DCL-S lParentPath CHAR(256);
  DCL-S lPos INT(10);

  // Extract folder name from path
  lPos = %SCANR('/': pFolderPath);
  IF lPos > 0;
    lFolderName = %SUBST(pFolderPath: lPos + 1);
    lParentPath = %SUBST(pFolderPath: 1: lPos - 1);
  ELSE;
    RETURN *OFF;
  ENDIF;

  // Use CRTFLR (Create Folder) command
  lCommand = 'CRTFLR FLR(''' + %TRIM(pFolderPath) + ''')';

  MONITOR;
    QCMDEXC(lCommand: %LEN(%TRIM(lCommand)));
    RETURN *ON;
  ON-ERROR;
    // Folder might already exist, check
    IF access(%TRIM(pFolderPath): F_OK) = 0;
      RETURN *ON;
    ENDIF;
    RETURN *OFF;
  ENDMON;

END-PROC;