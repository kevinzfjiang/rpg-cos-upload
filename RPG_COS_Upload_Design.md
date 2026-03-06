# RPG/LE Program Design: Physical File to IBM Cloud Object Storage

## Document Information
- **Project**: PF to COS Upload System
- **Version**: 1.0
- **Date**: 2026-03-06
- **Target Platform**: IBM i (AS/400)
- **Language**: RPG/LE (ILE RPG)

---

## 1. Executive Summary

This document provides a comprehensive technical design for an RPG/LE program that converts Physical Files (PF) to text format, uploads them to QDLS (Document Library Services), and subsequently uploads them to IBM Cloud Object Storage (COS) using the S3-compatible API.

### Key Design Decisions
- **Batch Processing**: Support for multiple file processing
- **Text Format**: Fixed-width format for large files
- **HTTPAPI**: Leverage Scott Klement's HTTPAPI for HTTP/REST operations
- **Audit Trail**: Retain files in QDLS for audit purposes
- **Modular Design**: Separate service programs for each major function

---

## 2. High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                     MAIN CONTROL PROGRAM                        │
│                      (PFCOSUPLD)                                │
└────────────┬────────────────────────────────────────┬───────────┘
             │                                        │
             ▼                                        ▼
┌────────────────────────┐              ┌────────────────────────┐
│   Configuration        │              │   Logging Service      │
│   Manager (CFGMGR)     │              │   (LOGSVC)             │
│   - Load credentials   │              │   - Write logs         │
│   - Validate settings  │              │   - Error tracking     │
└────────────────────────┘              └────────────────────────┘
             │
             ▼
┌─────────────────────────────────────────────────────────────────┐
│                    BATCH PROCESSOR                              │
│                    (BATCHPRC)                                   │
│   - Read file list                                              │
│   - Iterate through files                                       │
│   - Coordinate module execution                                 │
│   - Handle batch-level errors                                   │
└────────┬────────────────────────────────────────────────────────┘
         │
         ├──────────────┬──────────────┬──────────────┐
         ▼              ▼              ▼              ▼
┌────────────────┐ ┌────────────┐ ┌────────────┐ ┌──────────────┐
│ PF to Text     │ │ QDLS       │ │ COS S3     │ │ Cleanup      │
│ Converter      │ │ Upload     │ │ Upload     │ │ Service      │
│ (PFTOTEXT)     │ │ (QDLSUPLD) │ │ (COSUPLD)  │ │ (CLEANUP)    │
│                │ │            │ │            │ │              │
│ - Read PF      │ │ - Copy to  │ │ - HTTPAPI  │ │ - Archive    │
│ - Format data  │ │   QDLS     │ │ - S3 PUT   │ │ - Delete     │
│ - Write IFS    │ │ - Verify   │ │ - Verify   │ │ - Report     │
└────────────────┘ └────────────┘ └────────────┘ └──────────────┘
         │              │              │              │
         └──────────────┴──────────────┴──────────────┘
                        │
                        ▼
              ┌──────────────────┐
              │  Error Handler   │
              │  (ERRHDLR)       │
              │  - Catch errors  │
              │  - Log details   │
              │  - Notify admin  │
              └──────────────────┘
```

---

## 3. Data Flow Diagram

```
Physical File (QSYS)
        │
        │ [1. Read Records]
        ▼
┌─────────────────┐
│  IFS Text File  │ (Fixed-width format)
│  /tmp/exports/  │
└────────┬────────┘
         │
         │ [2. Copy to QDLS]
         ▼
┌─────────────────┐
│   QDLS Path     │ (Audit retention)
│ /QDLS/EXPORTS/  │
└────────┬────────┘
         │
         │ [3. HTTP PUT via HTTPAPI]
         ▼
┌─────────────────┐
│  IBM COS Bucket │ (S3-compatible)
│  s3://bucket/   │
└─────────────────┘

[Metadata Flow]
Config File → All Modules
Logs ← All Modules → Log File (QSYS/IFS)
```

---

## 4. Program Structure

### 4.1 Main Control Program: PFCOSUPLD

**Purpose**: Orchestrate the entire upload process

**Type**: RPG/LE Program (*PGM)

**Parameters**:
- `pFileList` (CHAR 10 array): List of PF names to process
- `pFileCount` (INT 10): Number of files in list
- `pConfigFile` (CHAR 256): Path to configuration file
- `pBatchMode` (CHAR 1): 'Y' = batch, 'N' = interactive

**Return Values**:
- `0` = Success
- `1` = Partial success (some files failed)
- `2` = Complete failure
- `3` = Configuration error

**Main Logic Flow**:
1. Initialize logging system
2. Load configuration (credentials, paths, settings)
3. Validate prerequisites (HTTPAPI, paths exist)
4. Call batch processor
5. Generate summary report
6. Return status code

---

### 4.2 Service Program: CFGMGR (Configuration Manager)

**Purpose**: Centralized configuration management

**Type**: Service Program (*SRVPGM)

**Procedures**:

#### LoadConfig()
- **Parameters**: `pConfigPath` (CHAR 256)
- **Returns**: Pointer to config structure
- **Description**: Loads configuration from encrypted file or data area

#### GetCOSCredentials()
- **Parameters**: None
- **Returns**: Data structure with Access Key, Secret Key, Endpoint
- **Description**: Retrieves IBM COS HMAC credentials securely

#### GetQDLSPath()
- **Parameters**: None
- **Returns**: CHAR 256 (QDLS base path)
- **Description**: Returns configured QDLS path

#### GetCOSBucket()
- **Parameters**: None
- **Returns**: CHAR 128 (bucket name)
- **Description**: Returns target COS bucket name

#### ValidateConfig()
- **Parameters**: Config structure pointer
- **Returns**: BOOLEAN (valid/invalid)
- **Description**: Validates all configuration settings

**Configuration Structure**:
```
DCL-DS ConfigData QUALIFIED;
  COSEndpoint     CHAR(256);
  COSAccessKey    CHAR(128);
  COSSecretKey    CHAR(128);
  COSBucket       CHAR(128);
  COSRegion       CHAR(64);
  QDLSBasePath    CHAR(256);
  IFSTempPath     CHAR(256);
  LogLevel        INT(10);
  RetryCount      INT(10);
  TimeoutSeconds  INT(10);
  KeepQDLSFiles   CHAR(1);
  KeepIFSFiles    CHAR(1);
END-DS;
```

---

### 4.3 Service Program: PFTOTEXT (PF to Text Converter)

**Purpose**: Convert Physical File to fixed-width text format

**Type**: Service Program (*SRVPGM)

**Procedures**:

#### ConvertPFToText()
- **Parameters**:
  - `pLibrary` (CHAR 10): Library name
  - `pFile` (CHAR 10): PF name
  - `pOutputPath` (CHAR 256): IFS output path
  - `pFormat` (CHAR 10): Format specification
- **Returns**: INT (0=success, error code otherwise)
- **Description**: Main conversion procedure

#### ReadPFRecord()
- **Parameters**:
  - `pFile` (CHAR 10)
  - `pRecordBuffer` (CHAR 32766)
- **Returns**: BOOLEAN (EOF indicator)
- **Description**: Read next record from PF

#### FormatRecord()
- **Parameters**:
  - `pInputBuffer` (CHAR 32766)
  - `pOutputBuffer` (CHAR 32766)
  - `pFieldDefs` (Array of field definitions)
- **Returns**: INT (formatted length)
- **Description**: Format record to fixed-width text

#### WriteIFSLine()
- **Parameters**:
  - `pFileHandle` (INT 10)
  - `pLineData` (CHAR 32766)
  - `pLineLength` (INT 10)
- **Returns**: INT (bytes written)
- **Description**: Write line to IFS file

#### GetPFMetadata()
- **Parameters**: `pFile` (CHAR 10)
- **Returns**: Data structure with field definitions
- **Description**: Retrieve PF field metadata using QDBRTVFD API

**Key IBM i APIs Used**:
- `QDBRTVFD` - Retrieve File Description
- `open()` - Open IFS file
- `write()` - Write to IFS file
- `close()` - Close IFS file

---

### 4.4 Service Program: QDLSUPLD (QDLS Upload)

**Purpose**: Copy IFS file to QDLS path

**Type**: Service Program (*SRVPGM)

**Procedures**:

#### UploadToQDLS()
- **Parameters**:
  - `pSourcePath` (CHAR 256): IFS source file
  - `pQDLSPath` (CHAR 256): QDLS destination
  - `pFileName` (CHAR 128): Target filename
- **Returns**: INT (0=success, error code otherwise)
- **Description**: Copy file to QDLS with verification

#### CreateQDLSFolder()
- **Parameters**: `pFolderPath` (CHAR 256)
- **Returns**: INT (0=success, error code otherwise)
- **Description**: Create QDLS folder if not exists

#### VerifyQDLSFile()
- **Parameters**: `pQDLSPath` (CHAR 256)
- **Returns**: BOOLEAN (exists/not exists)
- **Description**: Verify file was copied successfully

#### GetQDLSFileSize()
- **Parameters**: `pQDLSPath` (CHAR 256)
- **Returns**: INT (file size in bytes)
- **Description**: Get file size for verification

**Key IBM i APIs/Commands Used**:
- `CPYTOSTMF` or `CPYTOIMPF` - Copy to stream file
- `stat()` - Get file information
- `mkdir()` - Create directory

---

### 4.5 Service Program: COSUPLD (COS S3 Upload)

**Purpose**: Upload file to IBM Cloud Object Storage using S3 API

**Type**: Service Program (*SRVPGM)

**Procedures**:

#### UploadToCOS()
- **Parameters**:
  - `pSourcePath` (CHAR 256): Local file path
  - `pBucket` (CHAR 128): COS bucket name
  - `pObjectKey` (CHAR 256): S3 object key
  - `pCredentials` (Pointer): COS credentials structure
- **Returns**: INT (0=success, HTTP error code otherwise)
- **Description**: Main upload procedure using HTTPAPI

#### GenerateS3Signature()
- **Parameters**:
  - `pMethod` (CHAR 10): HTTP method (PUT)
  - `pBucket` (CHAR 128)
  - `pObjectKey` (CHAR 256)
  - `pCredentials` (Pointer)
- **Returns**: CHAR 512 (Authorization header)
- **Description**: Generate AWS Signature Version 4

#### BuildS3URL()
- **Parameters**:
  - `pEndpoint` (CHAR 256)
  - `pBucket` (CHAR 128)
  - `pObjectKey` (CHAR 256)
- **Returns**: CHAR 512 (Complete S3 URL)
- **Description**: Construct S3-compatible URL

#### UploadWithRetry()
- **Parameters**:
  - `pURL` (CHAR 512)
  - `pFilePath` (CHAR 256)
  - `pHeaders` (Array of headers)
  - `pRetryCount` (INT 10)
- **Returns**: INT (HTTP status code)
- **Description**: Upload with automatic retry logic

#### VerifyCOSUpload()
- **Parameters**:
  - `pBucket` (CHAR 128)
  - `pObjectKey` (CHAR 256)
  - `pCredentials` (Pointer)
- **Returns**: BOOLEAN (exists/not exists)
- **Description**: Verify upload using HEAD request

**HTTPAPI Procedures Used**:
- `http_url_post_stmf()` or `http_url_put_stmf()` - Upload file
- `http_setauth()` - Set authentication
- `http_header()` - Add custom headers
- `http_string()` - For verification requests

**S3 API Endpoints**:
- PUT: `https://{bucket}.{endpoint}/{object-key}`
- HEAD: `https://{bucket}.{endpoint}/{object-key}` (verification)

---

### 4.6 Service Program: BATCHPRC (Batch Processor)

**Purpose**: Coordinate batch processing of multiple files

**Type**: Service Program (*SRVPGM)

**Procedures**:

#### ProcessBatch()
- **Parameters**:
  - `pFileList` (Array of file names)
  - `pFileCount` (INT 10)
  - `pConfig` (Pointer to config)
- **Returns**: Data structure with batch results
- **Description**: Process all files in batch

#### ProcessSingleFile()
- **Parameters**:
  - `pLibrary` (CHAR 10)
  - `pFile` (CHAR 10)
  - `pConfig` (Pointer)
- **Returns**: INT (0=success, error code otherwise)
- **Description**: Process one file through all stages

#### GenerateBatchReport()
- **Parameters**: `pResults` (Array of file results)
- **Returns**: CHAR 32766 (Report text)
- **Description**: Generate summary report

**Batch Result Structure**:
```
DCL-DS BatchResult QUALIFIED;
  TotalFiles      INT(10);
  SuccessCount    INT(10);
  FailureCount    INT(10);
  PartialCount    INT(10);
  StartTime       TIMESTAMP;
  EndTime         TIMESTAMP;
  FileResults     LIKEDS(FileResult) DIM(100);
END-DS;

DCL-DS FileResult QUALIFIED;
  FileName        CHAR(10);
  Status          CHAR(10);  // SUCCESS, FAILED, PARTIAL
  ErrorCode       INT(10);
  ErrorMessage    CHAR(256);
  PFToTextTime    INT(10);   // milliseconds
  QDLSUploadTime  INT(10);
  COSUploadTime   INT(10);
  FileSize        INT(10);   // bytes
END-DS;
```

---

### 4.7 Service Program: LOGSVC (Logging Service)

**Purpose**: Centralized logging and audit trail

**Type**: Service Program (*SRVPGM)

**Procedures**:

#### InitLog()
- **Parameters**: `pLogPath` (CHAR 256)
- **Returns**: INT (log handle)
- **Description**: Initialize logging system

#### WriteLog()
- **Parameters**:
  - `pLevel` (CHAR 10): INFO, WARN, ERROR, DEBUG
  - `pModule` (CHAR 20): Module name
  - `pMessage` (CHAR 512): Log message
- **Returns**: None
- **Description**: Write log entry

#### WriteError()
- **Parameters**:
  - `pModule` (CHAR 20)
  - `pErrorCode` (INT 10)
  - `pErrorMsg` (CHAR 512)
  - `pStackTrace` (CHAR 2048)
- **Returns**: None
- **Description**: Write detailed error log

#### CloseLog()
- **Parameters**: None
- **Returns**: None
- **Description**: Close log file and cleanup

**Log Format**:
```
YYYY-MM-DD HH:MM:SS.mmm | LEVEL | MODULE | MESSAGE
```

**Log Levels**:
- `DEBUG`: Detailed diagnostic information
- `INFO`: General informational messages
- `WARN`: Warning messages (non-critical)
- `ERROR`: Error messages (operation failed)

---

### 4.8 Service Program: ERRHDLR (Error Handler)

**Purpose**: Centralized error handling and recovery

**Type**: Service Program (*SRVPGM)

**Procedures**:

#### HandleError()
- **Parameters**:
  - `pErrorCode` (INT 10)
  - `pModule` (CHAR 20)
  - `pContext` (CHAR 512)
- **Returns**: INT (recovery action code)
- **Description**: Central error handling logic

#### GetErrorMessage()
- **Parameters**: `pErrorCode` (INT 10)
- **Returns**: CHAR 256 (error description)
- **Description**: Translate error code to message

#### ShouldRetry()
- **Parameters**: `pErrorCode` (INT 10)
- **Returns**: BOOLEAN
- **Description**: Determine if operation should be retried

#### NotifyAdmin()
- **Parameters**:
  - `pSeverity` (CHAR 10)
  - `pMessage` (CHAR 512)
- **Returns**: None
- **Description**: Send notification (message queue, email, etc.)

**Error Code Ranges**:
- `1000-1999`: Configuration errors
- `2000-2999`: PF conversion errors
- `3000-3999`: QDLS upload errors
- `4000-4999`: COS upload errors
- `5000-5999`: Network/HTTP errors
- `9000-9999`: System errors

---

### 4.9 Service Program: CLEANUP (Cleanup Service)

**Purpose**: File cleanup and archival operations

**Type**: Service Program (*SRVPGM)

**Procedures**:

#### CleanupIFSFiles()
- **Parameters**: `pFilePath` (CHAR 256)
- **Returns**: INT (0=success)
- **Description**: Delete temporary IFS files

#### ArchiveQDLSFile()
- **Parameters**:
  - `pSourcePath` (CHAR 256)
  - `pArchivePath` (CHAR 256)
- **Returns**: INT (0=success)
- **Description**: Move QDLS file to archive location

#### PurgeOldFiles()
- **Parameters**:
  - `pPath` (CHAR 256)
  - `pDaysOld` (INT 10)
- **Returns**: INT (files deleted count)
- **Description**: Delete files older than specified days

---

## 5. Configuration Management

### 5.1 Configuration File Location

**Primary**: `/etc/pfcosupld/config.ini`

**Backup**: Data Area `PFCOSUPLD/CFGDA`

### 5.2 Configuration File Format (INI Style)

```ini
[COS]
Endpoint=s3.us-south.cloud-object-storage.appdomain.cloud
AccessKey=<HMAC_ACCESS_KEY>
SecretKey=<HMAC_SECRET_KEY>
Bucket=ibmi-exports
Region=us-south

[QDLS]
BasePath=/QDLS/EXPORTS
RetainFiles=Y
ArchivePath=/QDLS/ARCHIVE

[IFS]
TempPath=/tmp/pfcosupld
RetainFiles=N

[Processing]
BatchSize=10
RetryCount=3
TimeoutSeconds=300

[Logging]
LogPath=/var/log/pfcosupld
LogLevel=INFO
MaxLogSize=10485760
RotateLogs=Y
```

### 5.3 Credential Storage

**Option 1: Encrypted Configuration File**
- Use IBM i encryption APIs (Qc3EncryptData)
- Store encrypted config in IFS
- Decrypt at runtime using system key

**Option 2: IBM i Validation List**
- Store credentials in validation list object
- Use QSYGETPH/QSYRLSPH APIs
- More secure, requires QSECOFR authority

**Recommended**: Validation List for production, encrypted file for development

---

## 6. Error Handling Strategy

### 6.1 Error Handling Levels

#### Level 1: Procedure-Level Error Handling
- Each procedure has try-catch equivalent using MONITOR/ON-ERROR
- Return error codes to caller
- Log errors locally

#### Level 2: Module-Level Error Handling
- Service programs catch procedure errors
- Implement retry logic where appropriate
- Escalate to main program if unrecoverable

#### Level 3: Program-Level Error Handling
- Main program catches all errors
- Determines if batch should continue or abort
- Generates error reports

### 6.2 Error Recovery Actions

```
┌─────────────────┐
│  Error Occurs   │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ Log Error       │
└────────┬────────┘
         │
         ▼
┌─────────────────┐     Yes    ┌──────────────┐
│ Retryable?      ├───────────→│ Retry Logic  │
└────────┬────────┘             └──────┬───────┘
         │ No                          │
         │                             │ Max retries?
         ▼                             ▼
┌─────────────────┐             ┌──────────────┐
│ Critical?       │             │ Mark Failed  │
└────────┬────────┘             └──────────────┘
         │
    Yes  │  No
    ┌────┴────┐
    ▼         ▼
┌────────┐ ┌──────────┐
│ Abort  │ │ Continue │
└────────┘ └──────────┘
```

### 6.3 Retry Logic

**Retryable Errors**:
- Network timeouts (HTTP 408, 504)
- Temporary service unavailable (HTTP 503)
- Rate limiting (HTTP 429)
- Connection failures

**Non-Retryable Errors**:
- Authentication failures (HTTP 401, 403)
- Invalid request (HTTP 400)
- File not found (HTTP 404)
- Configuration errors

**Retry Strategy**:
- Exponential backoff: 1s, 2s, 4s, 8s
- Maximum 3 retries per operation
- Log each retry attempt

---

## 7. Security Considerations

### 7.1 Credential Security

**Storage**:
- Never store credentials in source code
- Use IBM i validation lists or encrypted files
- Restrict file permissions (owner read-only)

**Transmission**:
- Always use HTTPS/TLS for COS communication
- HTTPAPI configured with SSL/TLS verification
- Certificate validation enabled

**Access Control**:
- Program adopts authority of owner
- Restrict program authority to specific users/groups
- Audit credential access

### 7.2 File Permissions

**IFS Temporary Files**:
- Owner: QSECOFR or service account
- Permissions: 600 (owner read/write only)
- Delete after successful upload

**QDLS Files**:
- Owner: Service account
- Permissions: 644 (owner read/write, others read)
- Retain for audit (configurable retention period)

**Log Files**:
- Owner: Service account
- Permissions: 640 (owner read/write, group read)
- Rotate and archive regularly

### 7.3 Network Security

**Firewall Rules**:
- Outbound HTTPS (443) to IBM COS endpoints
- Restrict to specific COS endpoint IPs if possible

**TLS Configuration**:
- Minimum TLS 1.2
- Strong cipher suites only
- Certificate validation enabled

---

## 8. File Naming Conventions

### 8.1 IFS Temporary Files

**Format**: `{LIBRARY}_{FILE}_{YYYYMMDD}_{HHMMSS}_{JOBID}.txt`

**Example**: `MYLIB_CUSTOMER_20260306_143022_123456.txt`

**Components**:
- Library name (10 chars)
- File name (10 chars)
- Date (8 chars)
- Time (6 chars)
- Job ID (6 chars)
- Extension (.txt)

### 8.2 QDLS Files

**Format**: `{LIBRARY}_{FILE}_{YYYYMMDD}.txt`

**Example**: `MYLIB_CUSTOMER_20260306.txt`

**Path Structure**: `/QDLS/EXPORTS/{YEAR}/{MONTH}/{filename}`

**Full Example**: `/QDLS/EXPORTS/2026/03/MYLIB_CUSTOMER_20260306.txt`

### 8.3 COS Object Keys

**Format**: `{environment}/{library}/{file}/{YYYY}/{MM}/{DD}/{filename}`

**Example**: `production/mylib/customer/2026/03/06/MYLIB_CUSTOMER_20260306_143022.txt`

**Benefits**:
- Organized by environment (dev/test/prod)
- Easy to browse and search
- Supports lifecycle policies
- Enables partitioning for analytics

---

## 9. QDLS Path Structure

### 9.1 Directory Organization

```
/QDLS/
└── EXPORTS/
    ├── 2026/
    │   ├── 01/
    │   ├── 02/
    │   └── 03/
    │       ├── MYLIB_CUSTOMER_20260306.txt
    │       ├── MYLIB_ORDERS_20260306.txt
    │       └── ...
    ├── ARCHIVE/
    │   └── 2025/
    │       └── ...
    └── FAILED/
        └── 2026/
            └── 03/
                └── MYLIB_BADFILE_20260306.txt
```

### 9.2 Retention Policy

**Active Files**: `/QDLS/EXPORTS/{YEAR}/{MONTH}/`
- Retention: 90 days
- Purpose: Audit and recovery

**Archived Files**: `/QDLS/ARCHIVE/{YEAR}/{MONTH}/`
- Retention: 7 years
- Purpose: Long-term audit

**Failed Files**: `/QDLS/FAILED/{YEAR}/{MONTH}/`
- Retention: 30 days
- Purpose: Troubleshooting and reprocessing

---

## 10. Dependencies and Prerequisites

### 10.1 Required Software

**HTTPAPI Service Program**:
- Version: 1.42 or later
- Source: https://www.scottklement.com/httpapi/
- Installation: Follow HTTPAPI installation guide
- License: Open source (BSD-style)

**IBM i Operating System**:
- Minimum: IBM i 7.3
- Recommended: IBM i 7.4 or later
- PTFs: Latest HTTP and security PTFs applied

**ILE RPG Compiler**:
- Version: V7R3M0 or later
- Required for free-form RPG syntax

### 10.2 Required IBM i APIs

**File Operations**:
- `QDBRTVFD` - Retrieve File Description
- `open()`, `read()`, `write()`, `close()` - IFS operations
- `stat()` - File information
- `mkdir()` - Create directories

**Security**:
- `Qc3EncryptData` - Data encryption
- `Qc3DecryptData` - Data decryption
- `QSYGETPH` - Get profile handle (for validation lists)

**System**:
- `QCMDEXC` - Execute CL commands
- `QtmhWrStout` - Write to stdout (for logging)

### 10.3 System Configuration

**IFS Directories**:
- `/tmp/pfcosupld` - Temporary file storage
- `/etc/pfcosupld` - Configuration files
- `/var/log/pfcosupld` - Log files

**QDLS Setup**:
- QDLS file system mounted
- `/QDLS/EXPORTS` directory created
- Appropriate permissions set

**Network**:
- Outbound HTTPS (port 443) allowed
- DNS resolution for COS endpoints
- Proxy configuration (if required)

### 10.4 IBM Cloud Object Storage Setup

**COS Instance**:
- IBM COS instance created
- Bucket created with appropriate region
- HMAC credentials generated

**Bucket Configuration**:
- Public access: Disabled
- Versioning: Enabled (recommended)
- Lifecycle policies: Configured as needed
- CORS: Not required for server-side uploads

**Credentials**:
- Access Key ID (HMAC)
- Secret Access Key (HMAC)
- Endpoint URL (region-specific)

---

## 11. Detailed Procedure Specifications

### 11.1 PF to Text Conversion Procedure

**Procedure**: `ConvertPFToText()`

**Input Parameters**:
```
DCL-PI ConvertPFToText INT(10);
  pLibrary    CHAR(10)   CONST;
  pFile       CHAR(10)   CONST;
  pOutputPath CHAR(256)  CONST;
  pFormat     CHAR(10)   CONST OPTIONS(*NOPASS);
END-PI;
```

**Processing Steps**:
1. Validate input parameters
2. Retrieve PF metadata using QDBRTVFD
3. Open PF for reading
4. Open IFS file for writing
5. For each record:
   - Read record from PF
   - Format to fixed-width text
   - Write to IFS file
   - Update progress counter
6. Close both files
7. Verify output file size
8. Return status code

**Error Handling**:
- File not found: Return error code 2001
- Authority error: Return error code 2002
- I/O error: Return error code 2003
- Format error: Return error code 2004

**Performance Considerations**:
- Buffer size: 32KB for IFS writes
- Commit interval: Every 1000 records
- Progress logging: Every 10000 records

---

### 11.2 QDLS Upload Procedure

**Procedure**: `UploadToQDLS()`

**Input Parameters**:
```
DCL-PI UploadToQDLS INT(10);
  pSourcePath CHAR(256) CONST;
  pQDLSPath   CHAR(256) CONST;
  pFileName   CHAR(128) CONST;
END-PI;
```

**Processing Steps**:
1. Validate source file exists
2. Create QDLS directory structure if needed
3. Build full QDLS destination path
4. Copy file using CPYTOSTMF or system API
5. Verify file was copied successfully
6. Compare file sizes (source vs destination)
7. Set file permissions
8. Return status code

**Error Handling**:
- Source not found: Return error code 3001
- QDLS path invalid: Return error code 3002
- Copy failed: Return error code 3003
- Verification failed: Return error code 3004

---

### 11.3 COS Upload Procedure

**Procedure**: `UploadToCOS()`

**Input Parameters**:
```
DCL-PI UploadToCOS INT(10);
  pSourcePath   CHAR(256)  CONST;
  pBucket       CHAR(128)  CONST;
  pObjectKey    CHAR(256)  CONST;
  pCredentials  POINTER    CONST;
END-PI;
```

**Processing Steps**:
1. Validate source file exists and is readable
2. Build S3-compatible URL
3. Generate AWS Signature Version 4
4. Prepare HTTP headers:
   - Authorization header with signature
   - Content-Type: text/plain
   - Content-Length: file size
   - x-amz-date: current timestamp
5. Call HTTPAPI to upload file
6. Check HTTP response code
7. If success (200-299), verify upload with HEAD request
8. Return HTTP status code

**Error Handling**:
- Authentication failed (401): Return 4001
- Forbidden (403): Return 4002
- Network timeout: Retry up to 3 times
- Server error (5xx): Retry with backoff
- Success (200-299): Return 0

**HTTPAPI Integration**:
```
// Pseudo-code for HTTPAPI usage
http_debug(*ON);  // Enable for troubleshooting
http_setauth(HTTP_AUTH_AWS4: accessKey: secretKey: region: 's3');
http_header('Content-Type': 'text/plain');
http_header('x-amz-date': timestamp);
rc = http_url_put_stmf(url: sourceFile);
```

---

## 12. Step-by-Step Implementation Plan

### Phase 1: Foundation (Week 1)

**Step 1.1**: Environment Setup
- Install HTTPAPI service program
- Create IFS directory structure
- Create QDLS directory structure
- Set up development library

**Step 1.2**: Configuration Management
- Create configuration file structure
- Implement CFGMGR service program
- Create credential storage mechanism
- Test configuration loading

**Step 1.3**: Logging Infrastructure
- Implement LOGSVC service program
- Create log file rotation mechanism
- Test logging at all levels

### Phase 2: Core Modules (Week 2-3)

**Step 2.1**: PF to Text Converter
- Implement PFTOTEXT service program
- Create metadata retrieval logic
- Implement record formatting
- Test with sample PF files
- Performance testing with large files

**Step 2.2**: QDLS Upload Module
- Implement QDLSUPLD service program
- Create directory creation logic
- Implement file copy and verification
- Test with various file sizes

**Step 2.3**: Error Handler
- Implement ERRHDLR service program
- Create error code mapping
- Implement retry logic
- Test error scenarios

### Phase 3: COS Integration (Week 4)

**Step 3.1**: S3 Signature Generation
- Implement AWS Signature Version 4 algorithm
- Test signature generation
- Validate against AWS documentation

**Step 3.2**: COS Upload Module
- Implement COSUPLD service program
- Integrate HTTPAPI
- Implement upload with retry
- Test with IBM COS sandbox

**Step 3.3**: Upload Verification
- Implement HEAD request verification
- Test verification logic
- Handle verification failures

### Phase 4: Batch Processing (Week 5)

**Step 4.1**: Batch Processor
- Implement BATCHPRC service program
- Create file list processing logic
- Implement progress tracking
- Test with multiple files

**Step 4.2**: Main Control Program
- Implement PFCOSUPLD main program
- Integrate all modules
- Implement parameter handling
- Create summary reporting

**Step 4.3**: Cleanup Service
- Implement CLEANUP service program
- Create file cleanup logic
- Implement archival process
- Test cleanup scenarios

### Phase 5: Testing and Validation (Week 6)

**Step 5.1**: Unit Testing
- Test each service program independently
- Validate error handling
- Test edge cases

**Step 5.2**: Integration Testing
- Test complete workflow
- Test with various file sizes
- Test batch processing
- Test error recovery

**Step 5.3**: Performance Testing
- Test with large files (>100MB)
- Test batch processing performance
- Identify bottlenecks
- Optimize as needed

### Phase 6: Documentation and Deployment (Week 7)

**Step 6.1**: Documentation
- Create user guide
- Create operations manual
- Document troubleshooting procedures
- Create runbook

**Step 6.2**: Deployment Preparation
- Create deployment scripts
- Prepare production configuration
- Create backup procedures
- Plan rollback strategy

**Step 6.3**: Production Deployment
- Deploy to production
- Monitor initial runs
- Gather feedback
- Make adjustments as needed

---

## 13. Testing Strategy

### 13.1 Unit Testing

**Test Cases for PFTOTEXT**:
- Small file (< 1MB)
- Medium file (1-10MB)
- Large file (> 100MB)
- File with special characters
- File with null values
- Empty file
- File with maximum record length

**Test Cases for QDLSUPLD**:
- New directory creation
- Existing directory
- File overwrite
- Permission errors
- Disk space errors

**Test Cases for COSUPLD**:
- Successful upload
- Authentication failure
- Network timeout
- Large file upload
- Retry scenarios
- Verification failure

### 13.2 Integration Testing

**End-to-End Scenarios**:
1. Single file, all steps successful
2. Batch of 10 files, all successful
3. Batch with some failures
4. Network interruption during upload
5. Disk space exhaustion
6. Configuration errors
7. Credential expiration

### 13.3 Performance Testing

**Metrics to Measure**:
- PF to text conversion time
- QDLS upload time
- COS upload time
- Total processing time per file
- Throughput (files per hour)
- Memory usage
- CPU usage

**Performance Targets**:
- 100MB file: < 5 minutes total
- 10 files batch: < 30 minutes
- Memory usage: < 500MB
- CPU usage: < 50% average

---

## 14. Monitoring and Maintenance

### 14.1 Operational Monitoring

**Key Metrics**:
- Files processed per day
- Success rate
- Average processing time
- Error rate by type
- COS upload bandwidth usage

**Monitoring Tools**:
- Log file analysis
- IBM i system monitoring (WRKSYSSTS)
- Custom dashboard (if available)

### 14.2 Maintenance Tasks

**Daily**:
- Review error logs
- Check disk space
- Verify COS connectivity

**Weekly**:
- Analyze performance trends
- Review failed files
- Clean up old temporary files

**Monthly**:
- Archive old QDLS files
- Review and update configuration
- Performance optimization review

**Quarterly**:
- Security audit
- Credential rotation
- Disaster recovery test

---

## 15. Disaster Recovery and Business Continuity

### 15.1 Backup Strategy

**Configuration Backup**:
- Daily backup of configuration files
- Store in separate location
- Encrypt sensitive data

**Code Backup**:
- Source code in version control
- Compiled objects backed up daily
- Deployment scripts versioned

**Data Backup**:
- QDLS files backed up per retention policy
- Log files archived monthly
- Failed files retained for 30 days

### 15.2 Recovery Procedures

**Configuration Loss**:
1. Restore from backup
2. Validate credentials
3. Test connectivity
4. Resume operations

**Program Failure**:
1. Identify failed component
2. Restore from backup or recompile
3. Test in development
4. Deploy to production

**COS Connectivity Loss**:
1. Queue files locally
2. Monitor COS status
3. Resume uploads when available
4. Verify queued files uploaded

---

## 16. Future Enhancements

### 16.1 Potential Improvements

**Phase 2 Features**:
- Support for additional file formats (CSV, JSON, XML)
- Parallel processing for batch operations
- Web-based monitoring dashboard
- Email notifications for failures
- Automatic file compression before upload

**Phase 3 Features**:
- Support for other cloud providers (AWS S3, Azure Blob)
- Incremental file uploads (delta changes only)
- Real-time streaming to COS
- Integration with IBM i job scheduler
- RESTful API for external triggering

### 16.2 Scalability Considerations

**Horizontal Scaling**:
- Multiple job instances for parallel processing
- Load balancing across multiple IBM i systems
- Distributed file processing

**Vertical Scaling**:
- Optimize buffer sizes
- Implement multi-threading where possible
- Use memory-mapped files for large files

---

## 17. Appendices

### Appendix A: Error Code Reference

| Code Range | Category | Description |
|------------|----------|-------------|
| 1000-1999 | Configuration | Config file errors, missing settings |
| 2000-2999 | PF Conversion | File access, format, I/O errors |
| 3000-3999 | QDLS Upload | Path errors, copy failures |
| 4000-4999 | COS Upload | HTTP errors, authentication |
| 5000-5999 | Network | Timeouts, connectivity issues |
| 9000-9999 | System | Memory, CPU, disk errors |

### Appendix B: HTTPAPI Configuration

**Installation Steps**:
1. Download HTTPAPI from scottklement.com
2. Upload to IBM i
3. Run installation script
4. Verify installation with test program
5. Configure SSL/TLS certificates

**Key Configuration Settings**:
- HTTP timeout: 300 seconds
- SSL/TLS version: TLS 1.2 minimum
- Certificate validation: Enabled
- Debug mode: Disabled in production

### Appendix C: IBM COS Endpoint Reference

**US Regions**:
- us-south: `s3.us-south.cloud-object-storage.appdomain.cloud`
- us-east: `s3.us-east.cloud-object-storage.appdomain.cloud`

**EU Regions**:
- eu-gb: `s3.eu-gb.cloud-object-storage.appdomain.cloud`
- eu-de: `s3.eu-de.cloud-object-storage.appdomain.cloud`

**AP Regions**:
- ap-south: `s3.ap-south.cloud-object-storage.appdomain.cloud`
- ap-north: `s3.ap-north.cloud-object-storage.appdomain.cloud`

### Appendix D: Sample Configuration File

```ini
[COS]
Endpoint=s3.us-south.cloud-object-storage.appdomain.cloud
AccessKey=1234567890abcdef1234567890abcdef
SecretKey=abcdef1234567890abcdef1234567890abcdef12
Bucket=ibmi-production-exports
Region=us-south

[QDLS]
BasePath=/QDLS/EXPORTS
RetainFiles=Y
ArchivePath=/QDLS/ARCHIVE
RetentionDays=90

[IFS]
TempPath=/tmp/pfcosupld
RetainFiles=N

[Processing]
BatchSize=10
RetryCount=3
TimeoutSeconds=300
ParallelJobs=1

[Logging]
LogPath=/var/log/pfcosupld
LogLevel=INFO
MaxLogSize=10485760
RotateLogs=Y
RetainDays=30

[Notifications]
EnableEmail=N
AdminEmail=admin@example.com
NotifyOnError=Y
NotifyOnSuccess=N
```

### Appendix E: Glossary

- **COS**: Cloud Object Storage
- **HMAC**: Hash-based Message Authentication Code
- **HTTPAPI**: HTTP API service program by Scott Klement
- **IFS**: Integrated File System
- **PF**: Physical File
- **QDLS**: Document Library Services
- **S3**: Simple Storage Service (AWS API standard)
- **Service Program**: Reusable code module in IBM i

---

## Document Revision History

| Version | Date | Author | Changes |
|---------|------|--------|---------|
| 1.0 | 2026-03-06 | IBM Bob | Initial design document |

---

**End of Design Document**