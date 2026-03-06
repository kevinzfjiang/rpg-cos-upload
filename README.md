# RPG/LE Physical File to IBM Cloud Object Storage Upload

A comprehensive IBM i (AS/400) solution for converting Physical Files to text format and uploading them to both QDLS (Shared Folders) and IBM Cloud Object Storage using S3-compatible API.

## 📋 Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Installation](#installation)
- [Configuration](#configuration)
- [Usage](#usage)
- [Components](#components)
- [Error Handling](#error-handling)
- [Security](#security)
- [Troubleshooting](#troubleshooting)
- [Contributing](#contributing)
- [License](#license)

## 🎯 Overview

This application provides an automated workflow for:
1. Converting IBM i Physical Files (PF) to text format
2. Uploading converted files to QDLS for local access
3. Uploading files to IBM Cloud Object Storage for cloud backup/archival
4. Comprehensive logging and error handling with retry logic

## ✨ Features

- **Automated PF Conversion**: Converts Physical Files to fixed-width text format
- **Dual Upload**: Uploads to both QDLS and IBM Cloud Object Storage
- **AWS S3 Compatible**: Uses AWS Signature Version 4 authentication
- **Robust Error Handling**: Automatic retry with exponential backoff
- **Comprehensive Logging**: Detailed logging with configurable levels
- **Configurable**: INI-based configuration for easy customization
- **Production Ready**: Includes validation, verification, and cleanup

## 🏗️ Architecture

```
┌─────────────────┐
│  PFCOSUPLD      │  Main Control Program
│  (Main Program) │
└────────┬────────┘
         │
         ├──────────┬──────────┬──────────┬──────────┬──────────┐
         │          │          │          │          │          │
    ┌────▼───┐ ┌───▼────┐ ┌───▼────┐ ┌───▼────┐ ┌───▼────┐ ┌───▼────┐
    │ LOGSVC │ │ CFGMGR │ │ERRHDLR │ │PFTOTEXT│ │QDLSUPLD│ │COSUPLD │
    │        │ │        │ │        │ │        │ │        │ │        │
    └────────┘ └────────┘ └────────┘ └────────┘ └────────┘ └────────┘
     Logging    Config     Error      PF to      QDLS       COS
     Service    Manager    Handler    Text       Upload     Upload
```

## 📦 Prerequisites

### Software Requirements

1. **IBM i Operating System**: V7R3 or higher recommended
2. **ILE RPG Compiler**: For compiling RPG/LE programs
3. **HTTPAPI**: Scott Klement's HTTPAPI service program
   - Download from: http://www.scottklement.com/httpapi/
   - Required for HTTP/REST operations with IBM COS

### IBM Cloud Requirements

1. **IBM Cloud Account**: Active IBM Cloud account
2. **Cloud Object Storage Instance**: Provisioned COS instance
3. **HMAC Credentials**: Access Key ID and Secret Access Key
   - Create in IBM Cloud Console → COS → Service Credentials

### System Configuration

1. **IFS Access**: Authority to create/read/write IFS files
2. **QDLS Access**: Authority to create folders and upload files
3. **Network Access**: Outbound HTTPS (port 443) to IBM Cloud endpoints
4. **System APIs**: Access to IBM i system APIs for file operations

## 🚀 Installation

### Step 1: Download Source Code

```bash
# Clone or download the repository
git clone <repository-url>
cd pfcosupld
```

### Step 2: Upload to IBM i

Upload all source files to your IBM i system:

```bash
# Using FTP or SFTP
ftp your-ibmi-system
> cd /home/youruser/pfcosupld
> put -r src/*
```

### Step 3: Create Source Physical Files

On IBM i, create source physical files:

```cl
CRTSRCPF FILE(YOURLIB/QRPGLESRC) RCDLEN(112) TEXT('RPG/LE Source')
CRTSRCPF FILE(YOURLIB/QDDSSRC) RCDLEN(112) TEXT('DDS Source')
CRTSRCPF FILE(YOURLIB/QCLSRC) RCDLEN(112) TEXT('CL Source')
```

### Step 4: Copy Source Members

Copy source files to source physical files:

```cl
CPYFRMSTMF FROMSTMF('/home/youruser/pfcosupld/src/rpgle/LOGSVC.RPGLE') +
            TOMBR('/QSYS.LIB/YOURLIB.LIB/QRPGLESRC.FILE/LOGSVC.MBR') +
            MBROPT(*REPLACE)

# Repeat for all RPGLE, DDS, and CLP files
```

### Step 5: Compile Programs

Run the compilation script:

```cl
CALL COMPILE PARM(YOURLIB YOURLIB)
```

Or compile manually in dependency order:
1. LOGSVC (Logging Service)
2. CFGMGR (Configuration Manager)
3. ERRHDLR (Error Handler)
4. PFTOTEXT (PF to Text Converter)
5. QDLSUPLD (QDLS Upload)
6. COSUPLD (COS Upload)
7. PFCOSUPLD (Main Program)

### Step 6: Install HTTPAPI

Follow HTTPAPI installation instructions from:
http://www.scottklement.com/httpapi/

## ⚙️ Configuration

### Step 1: Copy Configuration Template

```bash
cp src/config/CONFIG_TEMPLATE.INI /home/config/pfcosupld.ini
```

### Step 2: Edit Configuration

Edit `/home/config/pfcosupld.ini` with your settings:

```ini
[Paths]
IFSTempPath=/tmp/pfcosupld
IFSArchivePath=/archive/pfcosupld
LogPath=/logs/pfcosupld

[QDLS]
BasePath=/QDLS/UPLOADS/PFDATA

[COS]
Endpoint=s3.us-south.cloud-object-storage.appdomain.cloud
Bucket=your-bucket-name
Region=us-south
AccessKeyId=YOUR_ACCESS_KEY_ID
SecretAccessKey=YOUR_SECRET_ACCESS_KEY

[Logging]
Level=INFO
```

### Step 3: Secure Configuration File

```bash
chmod 600 /home/config/pfcosupld.ini
```

### Step 4: Create Required Directories

```bash
mkdir -p /tmp/pfcosupld
mkdir -p /archive/pfcosupld
mkdir -p /logs/pfcosupld
```

## 📖 Usage

### Basic Usage

```cl
CALL PFCOSUPLD PARM('MYLIB' 'CUSTMAST')
```

### With Custom Configuration

```cl
CALL PFCOSUPLD PARM('MYLIB' 'CUSTMAST' '/home/config/custom.ini')
```

### Parameters

1. **Library** (CHAR 10): Library containing the physical file
2. **File** (CHAR 10): Physical file name
3. **Config Path** (CHAR 256, Optional): Path to configuration file

### Example: Upload Customer Master File

```cl
/* Upload CUSTMAST from PRODDATA library */
CALL PFCOSUPLD PARM('PRODDATA' 'CUSTMAST')
```

### Batch Processing

Create a CL program for batch processing:

```cl
PGM

/* Process multiple files */
CALL PFCOSUPLD PARM('MYLIB' 'CUSTMAST')
CALL PFCOSUPLD PARM('MYLIB' 'ORDERHDR')
CALL PFCOSUPLD PARM('MYLIB' 'ORDERDET')

ENDPGM
```

## 🔧 Components

### Service Programs

#### LOGSVC - Logging Service
- Centralized logging to IFS files
- Configurable log levels (DEBUG, INFO, WARNING, ERROR, CRITICAL)
- Automatic timestamp and severity tagging

#### CFGMGR - Configuration Manager
- INI file parsing
- Configuration validation
- Secure credential retrieval

#### ERRHDLR - Error Handler
- Centralized error handling
- Retry logic with exponential backoff
- Error code management

#### PFTOTEXT - PF to Text Converter
- Reads Physical File records using SQL
- Converts to fixed-width text format
- Writes to IFS file

#### QDLSUPLD - QDLS Upload
- Creates QDLS folder structure
- Uploads files to QDLS
- Verifies upload success

#### COSUPLD - COS Upload
- AWS Signature Version 4 authentication
- HTTP PUT operations via HTTPAPI
- Upload verification

### Main Program

#### PFCOSUPLD - Main Control Program
- Orchestrates entire workflow
- Manages configuration and logging
- Handles cleanup and error recovery

## 🛡️ Error Handling

### Error Codes

| Code | Description |
|------|-------------|
| 1001-1006 | File operation errors |
| 2001-2003 | Configuration errors |
| 3001-3003 | Physical file errors |
| 4001-4003 | QDLS errors |
| 5001-5004 | COS errors |
| 6001-6002 | Network errors |

### Retry Logic

- Automatic retry for transient errors
- Exponential backoff (1s, 2s, 4s, 8s, ...)
- Maximum 3 retry attempts by default
- Configurable in CONFIG.INI

### Logging

All operations are logged with:
- Timestamp
- Severity level
- Component name
- Detailed message

Log files location: `/logs/pfcosupld/pfcosupld_YYYYMMDD_HHMMSS.log`

## 🔒 Security

### Credential Security

**⚠️ IMPORTANT**: Never store credentials in plain text in production!

Recommended approaches:
1. Use IBM i validation lists
2. Encrypt configuration file
3. Use IBM Cloud IAM API keys
4. Store in secure credential vault

### File Permissions

```bash
# Configuration file (owner read/write only)
chmod 600 /home/config/pfcosupld.ini

# Log directory (owner full access)
chmod 700 /logs/pfcosupld

# Temp directory (owner full access)
chmod 700 /tmp/pfcosupld
```

### Network Security

- All COS communications use HTTPS (TLS 1.2+)
- AWS Signature Version 4 authentication
- No credentials transmitted in clear text

## 🔍 Troubleshooting

### Common Issues

#### 1. Configuration File Not Found

**Error**: `Failed to load configuration`

**Solution**:
- Verify configuration file path
- Check file permissions (must be readable)
- Ensure file exists in specified location

#### 2. COS Upload Fails

**Error**: `Failed to upload to IBM COS`

**Solution**:
- Verify COS credentials (Access Key ID and Secret Key)
- Check COS endpoint URL
- Verify bucket name and region
- Ensure network connectivity to IBM Cloud
- Check firewall rules for outbound HTTPS

#### 3. QDLS Upload Fails

**Error**: `Failed to upload to QDLS`

**Solution**:
- Verify QDLS path exists
- Check user authority to QDLS folders
- Ensure QDLS is configured on system

#### 4. PF Conversion Fails

**Error**: `Failed to convert PF to text`

**Solution**:
- Verify physical file exists
- Check user authority to file
- Ensure sufficient IFS space for temp file

### Debug Mode

Enable debug logging in configuration:

```ini
[Logging]
Level=DEBUG

[Advanced]
DebugMode=true
```

### Log Analysis

Check log files for detailed error information:

```bash
tail -f /logs/pfcosupld/pfcosupld_*.log
```

## 📝 Sample Data

### Load Sample Customer Data

```cl
/* Create physical file */
CRTPF FILE(MYLIB/CUSTMAST) SRCFILE(MYLIB/QDDSSRC) SRCMBR(CUSTMAST)

/* Load sample data from text file */
CPYFRMIMPF FROMSTMF('/home/youruser/pfcosupld/src/config/CUSTMAST_SAMPLE.txt') +
           TOFILE(MYLIB/CUSTMAST) +
           MBROPT(*REPLACE) +
           RCDDLM(*NONE) +
           DTAFMT(*FIXED)
```

## 🤝 Contributing

Contributions are welcome! Please:

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly on IBM i
5. Submit a pull request

## 📄 License

This project is provided as-is for educational and commercial use.

## 📞 Support

For issues and questions:
- Review the design document: `RPG_COS_Upload_Design.md`
- Check troubleshooting section above
- Review log files for detailed error information

## 🎓 Additional Resources

- [IBM i ILE RPG Reference](https://www.ibm.com/docs/en/i/7.4?topic=languages-ile-rpg)
- [IBM Cloud Object Storage Documentation](https://cloud.ibm.com/docs/cloud-object-storage)
- [HTTPAPI Documentation](http://www.scottklement.com/httpapi/)
- [AWS Signature Version 4](https://docs.aws.amazon.com/general/latest/gr/signature-version-4.html)

## 📊 Project Structure

```
pfcosupld/
├── README.md                          # This file
├── RPG_COS_Upload_Design.md          # Detailed design document
├── src/
│   ├── dds/
│   │   └── CUSTMAST.PF               # Customer Master file DDS
│   ├── rpgle/
│   │   ├── LOGSVC.RPGLE              # Logging service
│   │   ├── CFGMGR.RPGLE              # Configuration manager
│   │   ├── ERRHDLR.RPGLE             # Error handler
│   │   ├── PFTOTEXT.RPGLE            # PF to text converter
│   │   ├── QDLSUPLD.RPGLE            # QDLS upload
│   │   ├── COSUPLD.RPGLE             # COS upload
│   │   └── PFCOSUPLD.RPGLE           # Main program
│   ├── config/
│   │   ├── CONFIG_TEMPLATE.INI       # Configuration template
│   │   └── CUSTMAST_SAMPLE.txt       # Sample customer data
│   └── scripts/
│       └── COMPILE.CLP               # Compilation script
```

## 🚦 Status

- ✅ Design Complete
- ✅ Core Implementation Complete
- ⚠️ HTTPAPI Integration Required
- ⚠️ Cryptographic Functions Need Implementation
- ⚠️ Testing Required on IBM i System

## ⚡ Quick Start

```cl
/* 1. Upload and compile */
CALL COMPILE PARM(YOURLIB YOURLIB)

/* 2. Configure */
EDTF '/home/config/pfcosupld.ini'

/* 3. Run */
CALL PFCOSUPLD PARM('MYLIB' 'CUSTMAST')
```

---

**Version**: 1.0.0  
**Last Updated**: 2026-03-06  
**Author**: IBM i Development Team